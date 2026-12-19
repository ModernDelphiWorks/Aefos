unit Aefos.Demo.MCP.ServerModule;

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Server,
  Aefos.Comp.MCP.ToolSet;

type
  TMCPServerModule = class(TDataModule)
    MCPServer: TAefosMCPServer;
    MCPToolSet: TAefosMCPToolSet;
    procedure MCPToolSetTools0Execute(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure MCPToolSetTools1Execute(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
  end;

function GetSharedMCPServer: TAefosMCPServer;

implementation

{%CLASSGROUP 'System.Classes.TPersistent'}

{$R *.dfm}

var
  GLock: TCriticalSection = nil;
  GServerModule: TMCPServerModule = nil;

{ WebBroker pools TWebModule instances across concurrent worker threads in
  ISAPI and Apache. Calling Start inside WebModule.OnCreate would start a
  separate server per pooled module and split sessions. Instead, one
  TMCPServerModule is created and started once per process on first use
  under GLock, and stopped and freed in finalization. }
function GetSharedMCPServer: TAefosMCPServer;
begin
  GLock.Enter;
  try
    if GServerModule = nil then
    begin
      GServerModule := TMCPServerModule.Create(nil);
      GServerModule.MCPServer.Start;
    end;
    Result := GServerModule.MCPServer;
  finally
    GLock.Leave;
  end;
end;

{ TMCPServerModule }

procedure TMCPServerModule.MCPToolSetTools0Execute(Sender: TObject;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text('pong');
end;

procedure TMCPServerModule.MCPToolSetTools1Execute(Sender: TObject;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text(AContext.StringOr('message', ''));
end;

initialization
  GLock := TCriticalSection.Create;

finalization
  if Assigned(GLock) then
  begin
    GLock.Enter;
    try
      if Assigned(GServerModule) then
      begin
        if GServerModule.MCPServer.Active then
          GServerModule.MCPServer.Stop;
        FreeAndNil(GServerModule);
      end;
    finally
      GLock.Leave;
    end;
    FreeAndNil(GLock);
  end;

end.
