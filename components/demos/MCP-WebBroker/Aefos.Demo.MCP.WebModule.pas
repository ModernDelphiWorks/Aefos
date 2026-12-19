unit Aefos.Demo.MCP.WebModule;

interface

uses
  System.SysUtils,
  System.Classes,
  Web.HTTPApp,
  Aefos.Comp.MCP.WebBroker;

type
  TMCPWebModule = class(TWebModule)
    MCPDispatcher: TAefosMCPWebBrokerDispatcher;
    procedure WebModuleCreate(Sender: TObject);
  end;

var
  WebModuleClass: TComponentClass = TMCPWebModule;

implementation

uses
  Aefos.Demo.MCP.ServerModule;

{%CLASSGROUP 'System.Classes.TPersistent'}

{$R *.dfm}

{ TMCPWebModule }

procedure TMCPWebModule.WebModuleCreate(Sender: TObject);
begin
  MCPDispatcher.Server := GetSharedMCPServer;
end;

end.
