library AefosMcpIsapi;

uses
  Winapi.ActiveX,
  System.Win.ComObj,
  Web.WebBroker,
  Web.Win.ISAPIApp,
  Web.Win.ISAPIThreadPool,
  Aefos.Comp.MCP.WebBroker.Isapi,
  Aefos.Demo.MCP.ServerModule in 'Aefos.Demo.MCP.ServerModule.pas' {MCPServerModule: TDataModule},
  Aefos.Demo.MCP.WebModule in 'Aefos.Demo.MCP.WebModule.pas' {MCPWebModule: TWebModule};


exports
  GetExtensionVersion,
  HttpExtensionProc,
  TerminateExtension;

begin
  CoInitFlags := COINIT_MULTITHREADED;
  Application.Initialize;
  Application.WebModuleClass := WebModuleClass;
  Application.Run;
end.
