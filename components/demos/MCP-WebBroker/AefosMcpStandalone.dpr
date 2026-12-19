program AefosMcpStandalone;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  IdContext,
  IdHTTPWebBrokerBridge,
  Web.WebReq,
  Aefos.Demo.MCP.ServerModule in 'Aefos.Demo.MCP.ServerModule.pas' {MCPServerModule: TDataModule},
  Aefos.Demo.MCP.WebModule in 'Aefos.Demo.MCP.WebModule.pas' {MCPWebModule: TWebModule};

type
  // Indy answers 401 by itself for any Authorization scheme other than Basic
  // unless this handler accepts it; the MCP server checks the Bearer token.
  TBridgeAuthPassThrough = class
  public
    procedure ParseAuthentication(AContext: TIdContext; const AAuthType,
      AAuthData: string; var VUsername, VPassword: string; var VHandled: Boolean);
  end;

procedure TBridgeAuthPassThrough.ParseAuthentication(AContext: TIdContext;
  const AAuthType, AAuthData: string; var VUsername, VPassword: string;
  var VHandled: Boolean);
begin
  VHandled := True;
end;

var
  LPort: Integer;
  LAuthPass: TBridgeAuthPassThrough;
  LBridge: TIdHTTPWebBrokerBridge;
begin
  LPort := 8080;
  if ParamCount >= 1 then
    LPort := StrToIntDef(ParamStr(1), 8080);

  if WebRequestHandler <> nil then
    WebRequestHandler.WebModuleClass := WebModuleClass;

  LAuthPass := TBridgeAuthPassThrough.Create;
  LBridge := TIdHTTPWebBrokerBridge.Create(nil);
  try
    LBridge.OnParseAuthentication := LAuthPass.ParseAuthentication;
    LBridge.DefaultPort := LPort;
    LBridge.Active := True;
    WriteLn(Format('Aefos MCP WebBroker Standalone listening on http://127.0.0.1:%d/mcp', [LPort]));
    WriteLn('Press Enter to stop...');
    ReadLn;
    LBridge.Active := False;
  finally
    LBridge.Free;
    LAuthPass.Free;
  end;
end.
