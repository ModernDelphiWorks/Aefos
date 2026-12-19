library AefosMcpApache;

uses
  Web.WebBroker,
  Web.ApacheApp,
  Web.HTTPD24Impl,
  Aefos.Demo.MCP.ServerModule in 'Aefos.Demo.MCP.ServerModule.pas' {MCPServerModule: TDataModule},
  Aefos.Demo.MCP.WebModule in 'Aefos.Demo.MCP.WebModule.pas' {MCPWebModule: TWebModule};


var
  GModuleData: TApacheModuleData;

exports
  GModuleData name 'aefos_mcp_module';

begin
  Web.ApacheApp.InitApplication(@GModuleData, 'aefos-mcp-handler');
  Application.Initialize;
  Application.WebModuleClass := WebModuleClass;
  Application.Run;
end.
