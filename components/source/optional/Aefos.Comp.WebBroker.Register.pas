unit Aefos.Comp.WebBroker.Register;

interface

uses
  System.Classes,
  Aefos.Comp.MCP.WebBroker;

procedure Register;

implementation

procedure Register;
begin
  RegisterComponents('Aefos AI', [
    TAefosMCPWebBrokerDispatcher
  ]);
end;

end.
