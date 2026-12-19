unit Aefos.Comp.Register;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  Classes,
  Aefos.Comp.MCP.Server,
  Aefos.Comp.MCP.ToolSet,
  Aefos.Comp.MCP.Resources,
  Aefos.Comp.MCP.Prompts,
  Aefos.Comp.MCP.Guards,
  Aefos.Comp.MCP.Client,
  Aefos.Comp.AI.Connection,
  Aefos.Comp.AI.Provider.Ollama,
  Aefos.Comp.AI.Provider.OpenAI,
  Aefos.Comp.AI.Provider.ACP;

procedure Register;

implementation

procedure Register;
begin
  RegisterComponents('Aefos AI', [
    TAefosMCPServer,
    TAefosMCPToolSet,
    TAefosMCPResourceSet,
    TAefosMCPPromptSet,
    TAefosMCPGuardSet,
    TAefosMCPClient,
    TAefosAIConnection,
    TAefosAIOllamaLink,
    TAefosAIOpenAILink,
    TAefosAIACPLink
  ]);
end;

end.
