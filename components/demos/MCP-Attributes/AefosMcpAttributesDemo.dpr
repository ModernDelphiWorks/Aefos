program AefosMcpAttributesDemo;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  Winapi.Windows,
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Server,
  Aefos.Comp.MCP.ToolSet,
  Aefos.Comp.MCP.Attributes;

type
  TStockBalanceRecord = record
    FProductId: Integer;
    FBranchId: Integer;
    FQuantity: Double;
    FAvailable: Boolean;
  end;

  TStockTools = class
  public
    [MCPTool('stock_balance', 'Balance of a product in a branch', mrlReadOnly)]
    [MCPTitle('Stock Balance')]
    [MCPIdempotent]
    [MCPClosedWorld]
    function StockBalance(
      [MCPParam('Product code')] AProduct: Integer;
      [MCPParam('branch', 'Branch code')] [MCPOptional('1')] ABranchId: Integer): TStockBalanceRecord;

    [MCPTool('stock_reserve', 'Reserve stock quantity for an order', mrlWrite)]
    function StockReserve(
      [MCPParam('Product code')] AProduct: Integer;
      [MCPParam('Quantity to reserve')] AQty: Double;
      [MCPParam('branch', 'Branch code')] [MCPOptional('1')] ABranchId: Integer): string;
  end;

{ TStockTools }

function TStockTools.StockBalance(AProduct, ABranchId: Integer): TStockBalanceRecord;
begin
  Result.FProductId := AProduct;
  Result.FBranchId := ABranchId;
  Result.FQuantity := 125.5;
  Result.FAvailable := True;
end;

function TStockTools.StockReserve(AProduct: Integer; AQty: Double;
  ABranchId: Integer): string;
begin
  if AQty <= 0 then
    raise EAefosMCPInvalidParams.Create('Quantity must be greater than zero');
  Result := Format('Reserved %.2f of product %d in branch %d',
    [AQty, AProduct, ABranchId]);
end;

function EnterPressedOnConsole: Boolean;
var
  LInput: THandle;
  LCount: DWORD;
  LRec: TInputRecord;
  LRead: DWORD;
begin
  Result := False;
  LInput := GetStdHandle(STD_INPUT_HANDLE);
  if (LInput = INVALID_HANDLE_VALUE) or (not GetNumberOfConsoleInputEvents(LInput, LCount)) then
    Exit;
  while LCount > 0 do
  begin
    if not ReadConsoleInput(LInput, LRec, 1, LRead) then
      Break;
    if (LRec.EventType = KEY_EVENT) and LRec.Event.KeyEvent.bKeyDown and
       (LRec.Event.KeyEvent.wVirtualKeyCode = VK_RETURN) then
      Exit(True);
    Dec(LCount);
  end;
end;

var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LStockTools: TStockTools;
  LStdioMode: Boolean;
begin
  LStdioMode := SameText(ParamStr(1), '--stdio');
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LStockTools := TStockTools.Create;
  try
    LServer.ServerName := 'AefosAttributesDemo';
    LServer.ServerVersion := '1.0.0';
    LServer.Host := '127.0.0.1';
    LServer.Port := 8765;
    LServer.EndpointPath := '/mcp';
    if LStdioMode then
      LServer.TransportKind := mtkStdio
    else
    begin
      LServer.TransportKind := mtkHttp;
      LServer.AuthToken := 'demo-token';
    end;

    LToolSet.Server := LServer;
    TAefosMCPAttributeTools.Register(LToolSet, LStockTools);

    if LStdioMode then
    begin
      LServer.Start;
      LServer.RunUntilClosed;
      LServer.Stop;
    end
    else
    begin
      WriteLn('Aefos MCP Attributes Demo');
      WriteLn(Format('  Endpoint: http://%s:%d%s', [LServer.Host, LServer.Port, LServer.EndpointPath]));
      WriteLn(Format('  Tools   : %d registered', [LToolSet.Tools.Count]));
      WriteLn('');
      WriteLn('Sample tools/call (stock_balance):');
      WriteLn(LServer.ProcessFrame(
        '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"stock_balance","arguments":{"product":42}}}'));
      WriteLn('');
      WriteLn('Sample tools/call (stock_reserve):');
      WriteLn(LServer.ProcessFrame(
        '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"stock_reserve","arguments":{"product":42,"qty":5,"branch":2}}}'));

      if SameText(ParamStr(1), '--serve') then
      begin
        LServer.Start;
        WriteLn('');
        WriteLn('HTTP server listening. Press ENTER to stop...');
        while not EnterPressedOnConsole do
          CheckSynchronize(50);
        LServer.Stop;
      end;
    end;
  finally
    LToolSet.Free;
    LServer.Free;
    LStockTools.Free;
  end;
end.
