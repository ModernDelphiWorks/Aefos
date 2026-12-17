program ErpMcpDemo;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

{$APPTYPE CONSOLE}

uses
  SysUtils,
  Classes,
  {$IFDEF FPC}
  Windows,
  {$ELSE}
  Winapi.Windows,
  {$ENDIF}
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Engine,
  Aefos.Comp.MCP.Transport.Http,
  Aefos.Comp.MCP.Server,
  Aefos.Comp.MCP.ToolSet,
  Aefos.Comp.MCP.Fluent,
  Aefos.Comp.MCP.Resources,
  Aefos.Comp.MCP.Prompts;

type
  { Business service exposing ERP actions as standard MCP handlers }
  TErpBackend = class
  public
    procedure GetCustomer(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure CreateQuote(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure ReadCatalogSummary(Sender: TObject;
      const AContext: IAefosMCPToolContext; var AContent: string);
    procedure ReadCustomerResource(Sender: TObject; const AUri: string;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPResourceResult);
    procedure ReadLogoResource(Sender: TObject; const AUri: string;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPResourceResult);
    procedure GetCustomerSummaryPrompt(Sender: TObject;
      const AArguments: TJSONObject; const AContext: IAefosMCPToolContext;
      var AResult: TAefosMCPPromptResult);
  end;

  TDemoHost = class
  public
    procedure OnPingInventory(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnAuthorizeTool(Sender: TObject; const AToolName: string;
      const AContext: IAefosMCPToolContext; var AAllowed: Boolean;
      var AReason: string);
    procedure OnAudit(Sender: TObject; const AEntry: TAefosMCPAuditEntry);
  end;

{ TErpBackend }

procedure TErpBackend.GetCustomer(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LCustomerId: Integer;
begin
  // Read strongly-typed parameter from context (raises -32602 if missing or invalid)
  LCustomerId := AContext.AsInteger('customer_id');

  AResult := TAefosMCPToolResult.Text(
    Format('{"id":%d,"name":"Acme Industria Ltda","status":"active","creditLimit":50000}',
      [LCustomerId]));
end;

procedure TErpBackend.CreateQuote(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LCustomerId: Integer;
  LSku: string;
  LQty: Integer;
  LIssuedAt: TDateTime;
  LObj: TJSONObject;
begin
  // Read parameters using typed accessors
  LCustomerId := AContext.AsInteger('customer_id');
  LSku := AContext.AsString('sku');
  LQty := AContext.AsInteger('qty');
  LIssuedAt := AContext.AsDate('issued_at');

  if LQty <= 0 then
  begin
    AResult := TAefosMCPToolResult.Error('Quantity must be greater than zero');
    Exit;
  end;

  LObj := TJSONObject.Create;
  LObj.AddPair('quoteId', TJSONNumber.Create(1042));
  LObj.AddPair('customerId', TJSONNumber.Create(LCustomerId));
  LObj.AddPair('sku', LSku);
  LObj.AddPair('qty', TJSONNumber.Create(LQty));
  LObj.AddPair('issuedAt', FormatDateTime('yyyy-mm-dd', LIssuedAt));
  LObj.AddPair('total', TJSONNumber.Create(LQty * 125.50));
  AResult := TAefosMCPToolResult.Json(LObj, True);
end;

procedure TErpBackend.ReadCatalogSummary(Sender: TObject;
  const AContext: IAefosMCPToolContext; var AContent: string);
begin
  AContent := '{"skus":["SKU-100","SKU-200","SKU-300"],"warehouseCount":3}';
end;

procedure TErpBackend.ReadCustomerResource(Sender: TObject; const AUri: string;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPResourceResult);
var
  LIdStr: string;
  LId: Integer;
begin
  LIdStr := AContext.AsString('id');
  if (not TryStrToInt(LIdStr, LId)) or (LId <= 0) or (LId > 100) then
    raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_RESOURCE_NOT_FOUND,
      'Customer not found: %s', [LIdStr]);

  AResult.SetText(
    Format('{"id":%d,"name":"Acme Industria Ltda","status":"active","creditLimit":50000}', [LId]),
    'application/json');
end;

procedure TErpBackend.ReadLogoResource(Sender: TObject; const AUri: string;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPResourceResult);
const
  CPngBytes: array[0..66] of Byte = (
    $89, $50, $4E, $47, $0D, $0A, $1A, $0A,
    $00, $00, $00, $0D, $49, $48, $44, $52,
    $00, $00, $00, $01, $00, $00, $00, $01,
    $08, $06, $00, $00, $00, $1F, $15, $C4, $89,
    $00, $00, $00, $0A, $49, $44, $41, $54,
    $78, $9C, $63, $00, $01, $00, $00, $05, $00, $01,
    $0D, $0A, $2D, $B4,
    $00, $00, $00, $00, $49, $45, $4E, $44,
    $AE, $42, $60, $82
  );
var
  LBytes: TBytes;
begin
  SetLength(LBytes, Length(CPngBytes));
  Move(CPngBytes[0], LBytes[0], Length(CPngBytes));
  AResult.SetBytes(LBytes, 'image/png');
end;

procedure TErpBackend.GetCustomerSummaryPrompt(Sender: TObject;
  const AArguments: TJSONObject; const AContext: IAefosMCPToolContext;
  var AResult: TAefosMCPPromptResult);
var
  LClienteId: Integer;
  LJson: string;
begin
  LClienteId := StrToIntDef(AContext.AsString('cliente_id'), 1);
  LJson := Format('{"id":%d,"name":"Acme Industria Ltda","status":"active","creditLimit":50000}',
    [LClienteId]);
  AResult.AddEmbeddedText(mprUser, Format('erp://customers/%d', [LClienteId]),
    LJson, 'application/json');
  AResult.AddUserText(Format('Resuma a situacao comercial e limite de credito do cliente %d.', [LClienteId]));
end;

{ TDemoHost }

procedure TDemoHost.OnPingInventory(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LWarehouse: string;
begin
  LWarehouse := AContext.StringOr('warehouse', 'MAIN');
  AResult := TAefosMCPToolResult.Text(
    Format('Warehouse "%s" online (server=%s)', [LWarehouse, AContext.GetServerName]));
end;

procedure TDemoHost.OnAuthorizeTool(Sender: TObject; const AToolName: string;
  const AContext: IAefosMCPToolContext; var AAllowed: Boolean; var AReason: string);
begin
  AAllowed := True;
end;

procedure TDemoHost.OnAudit(Sender: TObject; const AEntry: TAefosMCPAuditEntry);
begin
  WriteLn(Format('[AUDIT] tool=%s ok=%s ms=%d',
    [AEntry.ToolName, BoolToStr(AEntry.Success, True), AEntry.DurationMs]));
end;

function EnterPressedOnConsole: Boolean;
var
  LHandle: THandle;
  LRec: TInputRecord;
  LCount: DWORD;
begin
  Result := False;
  LHandle := GetStdHandle(STD_INPUT_HANDLE);
  if LHandle = INVALID_HANDLE_VALUE then
    Exit;
  while PeekConsoleInput(LHandle, LRec, 1, LCount) and (LCount > 0) do
  begin
    ReadConsoleInput(LHandle, LRec, 1, LCount);
    if (LRec.EventType = KEY_EVENT) and LRec.Event.KeyEvent.bKeyDown and
       (LRec.Event.KeyEvent.wVirtualKeyCode = VK_RETURN) then
      Exit(True);
  end;
end;

var
  GServer: TAefosMCPServer;
  GToolSet: TAefosMCPToolSet;
  GResSet: TAefosMCPResourceSet;
  GPromptSet: TAefosMCPPromptSet;
  GBackend: TErpBackend;
  GHost: TDemoHost;
  LRes: TAefosMCPResourceItem;
  LPort: Word;
  LStdioMode: Boolean;
begin
  {$IFNDEF FPC}
  ReportMemoryLeaksOnShutdown := True;
  {$ENDIF}
  LStdioMode := SameText(ParamStr(1), '--stdio');
  GServer := TAefosMCPServer.Create(nil);
  GToolSet := TAefosMCPToolSet.Create(nil);
  GResSet := TAefosMCPResourceSet.Create(nil);
  GPromptSet := TAefosMCPPromptSet.Create(nil);
  GBackend := TErpBackend.Create;
  GHost := TDemoHost.Create;
  try
    GServer.ServerName := 'Acme-ERP-MCP';
    GServer.ServerVersion := '1.0.0';
    if LStdioMode then
    begin
      GServer.TransportKind := mtkStdio;
      GServer.AuthToken := '';
    end
    else
    begin
      LPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
      if LPort = 0 then
        LPort := 8765;
      GServer.Host := '127.0.0.1';
      GServer.Port := LPort;
      GServer.EndpointPath := '/mcp';
      GServer.AuthToken := 'demo-erp-token';
    end;
    GServer.OnAuthorizeTool := GHost.OnAuthorizeTool;
    GServer.OnAudit := GHost.OnAudit;

    // 1. Fluent tool registration: typed parameters, risk levels and execution handlers
    GToolSet.Server := GServer;
    GToolSet.Fluent
      .Add('inventory_ping', 'Check ERP warehouse inventory service health')
        .Param('warehouse', 'Warehouse code').AsString.Optional
        .Risk(mrlReadOnly)
        .Execute(GHost.OnPingInventory)
      .Add('get_customer', 'Fetch customer record by ID')
        .Param('customer_id', 'Numeric customer ID').AsInteger.Required
        .Risk(mrlReadOnly)
        .Execute(GBackend.GetCustomer)
      .Add('create_quote', 'Create a sales quote for a customer')
        .Param('customer_id', 'Numeric customer ID').AsInteger.Required
        .Param('sku', 'Product SKU code').AsString.Required
        .Param('qty', 'Order quantity').AsInteger.Required
        .Param('issued_at', 'Quote issue date (ISO 8601)').AsDate.Required
        .Risk(mrlWrite)
        .Execute(GBackend.CreateQuote);

    // 2. Register static and dynamic resources via TAefosMCPResourceSet
    GResSet.Server := GServer;
    LRes := GResSet.Resources.Add;
    LRes.Uri := 'erp://system/version';
    LRes.Name := 'ERP System Version';
    LRes.MimeType := 'application/json';
    LRes.StaticContent := '{"erp":"Acme ERP","mcp":"2025-06-18"}';

    LRes := GResSet.Resources.Add;
    LRes.Uri := 'erp://catalog/summary';
    LRes.Name := 'Catalog Summary';
    LRes.MimeType := 'application/json';
    LRes.OnRead := GBackend.ReadCatalogSummary;

    LRes := GResSet.Resources.Add;
    LRes.Uri := 'erp://customers/{id}';
    LRes.Name := 'Customer Record';
    LRes.Title := 'ERP Customer by ID';
    LRes.MimeType := 'application/json';
    LRes.OnReadContent := GBackend.ReadCustomerResource;

    LRes := GResSet.Resources.Add;
    LRes.Uri := 'erp://logo.png';
    LRes.Name := 'ERP Logo';
    LRes.Title := 'Acme ERP Logo';
    LRes.MimeType := 'image/png';
    LRes.OnReadContent := GBackend.ReadLogoResource;

    // 3. Register prompts via TAefosMCPPromptSet (available in both HTTP and --stdio)
    GPromptSet.Server := GServer;
    GPromptSet.Fluent
      .Add('resumo_cliente', 'Resumo comercial do cliente ERP')
        .Title('Resumo de Cliente')
        .Arg('cliente_id', 'ID numerico do cliente', True)
        .OnGet(GBackend.GetCustomerSummaryPrompt)
      .Add('relatorio_estoque', 'Relatorio de estoque por armazem')
        .Title('Relatorio de Estoque')
        .Arg('armazem', 'Codigo opcional do armazem', False)
        .Template('Gere um relatorio consolidado de estoque para o armazem "{{armazem}}" (deixe em branco para todos).');

    if LStdioMode then
    begin
      GServer.Start;
      GServer.RunUntilClosed;
      GServer.Stop;
    end
    else
    begin
      WriteLn('Aefos ERP-MCP Demo');
      WriteLn(Format('  Endpoint : http://%s:%d%s', [GServer.Host, GServer.Port, GServer.EndpointPath]));
      WriteLn(Format('  Token    : %s', [GServer.AuthToken]));
      WriteLn(Format('  Tools    : %d registered', [GToolSet.Tools.Count]));
      WriteLn(Format('  Resources: %d registered', [GResSet.Resources.Count]));
      WriteLn(Format('  Prompts  : %d registered', [GPromptSet.Prompts.Count]));
      WriteLn('');
      WriteLn('Sample initialize response:');
      WriteLn(GServer.ProcessFrame('{"jsonrpc":"2.0","id":1,"method":"initialize"}'));
      WriteLn('');
      WriteLn('Sample tools/call (inventory_ping):');
      WriteLn(GServer.ProcessFrame(
        '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"inventory_ping","arguments":{"warehouse":"SP-01"}}}'));
      WriteLn('');
      WriteLn('Sample tools/call (create_quote with typed AsInteger and AsDate):');
      WriteLn(GServer.ProcessFrame(
        '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"create_quote","arguments":{"customer_id":10,"sku":"SKU-100","qty":5,"issued_at":"2026-11-26"}}}'));

      if SameText(ParamStr(1), '--serve') then
      begin
        GServer.Start;
        WriteLn('');
        WriteLn('HTTP server listening. Press ENTER to stop...');
        while not EnterPressedOnConsole do
          CheckSynchronize(50);
        GServer.Stop;
      end;
    end;
  finally
    GHost.Free;
    GBackend.Free;
    GPromptSet.Free;
    GResSet.Free;
    GToolSet.Free;
    GServer.Free;
  end;
end.
