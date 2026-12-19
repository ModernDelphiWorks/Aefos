program AefosMcpAppsDemo;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

{$APPTYPE CONSOLE}

uses
  SysUtils,
  Classes,
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Server,
  Aefos.Comp.MCP.ToolSet,
  Aefos.Comp.MCP.Fluent,
  Aefos.Comp.MCP.Resources;

type
  TStockDemoHost = class
  public
    procedure OnStockChart(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
  end;

procedure TStockDemoHost.OnStockChart(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LProduct: string;
  LObj: TJSONObject;
  LBranches: TJSONArray;

  procedure AddBranch(const AName: string; AQty: Integer);
  var
    LItem: TJSONObject;
  begin
    LItem := TJSONObject.Create;
    LItem.AddPair('name', AName);
    LItem.AddPair('qty', TJSONNumber.Create(AQty));
    LBranches.AddElement(LItem);
  end;

begin
  LProduct := Trim(AContext.StringOr('product', 'Notebook Pro'));
  if LProduct = '' then
    LProduct := 'Notebook Pro';

  LObj := TJSONObject.Create;
  try
    LObj.AddPair('product', LProduct);
    LBranches := TJSONArray.Create;
    AddBranch('Matriz SP', 142);
    AddBranch('Filial RJ', 87);
    AddBranch('Filial MG', 54);
    AddBranch('Filial PR', 119);
    LObj.AddPair('branches', LBranches);
    AResult := TAefosMCPToolResult.Structured(LObj, True);
  except
    LObj.Free;
    raise;
  end;
  AResult.Content := Format(
    'Stock for %s: Matriz SP (142), Filial RJ (87), Filial MG (54), Filial PR (119). Total: 402 units.',
    [LProduct]);
end;

var
  LHost: TStockDemoHost;
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LResSet: TAefosMCPResourceSet;
  LUiRes: TAefosMCPResourceItem;
begin
  LHost := TStockDemoHost.Create;
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LResSet := TAefosMCPResourceSet.Create(nil);
  try
    LServer.ServerName := 'Aefos-MCP-Apps-Demo';
    LServer.ServerVersion := '1.0.0';
    LServer.Host := '127.0.0.1';
    LServer.Port := 8766;
    LServer.AuthToken := 'demo-token';

    LToolSet.Server := LServer;
    LResSet.Server := LServer;

    LUiRes := LResSet.Resources.Add;
    LUiRes.Uri := 'ui://aefos-demo/stock-chart';
    LUiRes.Name := 'Stock Chart UI';
    LUiRes.Title := 'Stock by Branch Chart';
    LUiRes.Description := 'Interactive bar chart of product stock across branches';
    LUiRes.MimeType := AEFOS_MCP_APP_MIME_TYPE;
    LUiRes.FileName := 'stock-chart.html';
    LUiRes.Ui.PrefersBorder := mubYes;

    LToolSet.Fluent
      .Add('stock_chart', 'Returns stock quantities across branches with an interactive bar chart UI')
      .Title('Stock Chart')
      .Param('product', 'Product name or SKU').AsString.Optional.DefaultValue('Notebook Pro')
      .Ui('ui://aefos-demo/stock-chart')
      .Risk(mrlReadOnly)
      .Execute(LHost.OnStockChart);

    LServer.Start;
    WriteLn('Aefos MCP Apps Demo running at ', LServer.GetEndpointUrl);
    WriteLn('Auth token: demo-token');
    WriteLn('Press Ctrl+C to stop.');
    LServer.RunUntilClosed;
  finally
    LResSet.Free;
    LToolSet.Free;
    LServer.Free;
    LHost.Free;
  end;
end.
