unit Aefos.MCP.Manual;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

{
  Aefos MCP protocol briefing (`initialize` -> `instructions`) and on-disk
  tool manual generator (Issue #424).

  Why a separate on-disk manual: MCP clients truncate `initialize.instructions`
  at ~4 KB. A truncated briefing loses its pointer and then nothing is found.
  So `instructions` carries the non-negotiable operational rules, directs the
  client to call `ListSkills` and `ReadSkill` first to read this server's own
  skill (`aefos-mcp`), and keeps the full on-disk manual generated from live
  registered tool descriptors as the fallback for clients without skill tools.
}

interface

uses
  Aefos.MCP.Types;

const
  // Hard ceiling measured against MCP clients that truncate initialize instructions
  // at ~4 KB. Tests assert UTF-8 byte length strictly below this limit.
  MCP_INSTRUCTIONS_MAX_BYTES = 4096;

type
  TMCPManual = class sealed
  public
    { Default on-disk path for the generated tool manual (%APPDATA%\Aefos\mcp-manual.md). }
    class function DefaultManualPath: string; static;

    { Default on-disk directory for the server's own skill (%APPDATA%\Aefos\skills\aefos-mcp). }
    class function DefaultSkillDir: string; static;

    { Builds the concise MCP initialize `instructions` briefing (English, < 4 KB). }
    class function BuildServerInstructions(const AManualPath: string = ''): string; static;

    { Renders the full Markdown manual from the server's live registered tools. }
    class function RenderManualMarkdown(const ATools: TArray<TMCPToolDescriptor>;
      const AServerVersion: string): string; static;

    { Renders the server's own SKILL.md (frontmatter + operating rules + pointer
      to references/tools.md; never embeds the full tool catalogue). }
    class function RenderSkillMarkdown(const ATools: TArray<TMCPToolDescriptor>;
      const AServerVersion: string): string; static;

    { Writes the rendered manual atomically to APath (UTF-8 without BOM). }
    class procedure WriteManualFile(const APath: string;
      const ATools: TArray<TMCPToolDescriptor>;
      const AServerVersion: string); static;

    { Writes SKILL.md and references/tools.md atomically into ASkillDir (UTF-8 without BOM). }
    class procedure WriteSkillFiles(const ASkillDir: string;
      const ATools: TArray<TMCPToolDescriptor>;
      const AServerVersion: string); static;
  end;

implementation

uses
  SysUtils,
  Classes,
  Aefos.Compat.IO,
  Aefos.Compat.Json;

procedure _WriteUtf8Atomic(const APath, AText: string);
var
  LDir, LTemp: string;
  LBytes: TBytes;
  LStream: TFileStream;
begin
  if Trim(APath) = '' then
    Exit;
  LDir := ExtractFileDir(APath);
  if (LDir <> '') and (not TDirectory.Exists(LDir)) then
    TDirectory.CreateDirectory(LDir);
  LBytes := TEncoding.UTF8.GetBytes(AText);
  LTemp := APath + '.tmp';
  LStream := TFileStream.Create(LTemp, fmCreate);
  try
    if Length(LBytes) > 0 then
      LStream.WriteBuffer(LBytes[0], Length(LBytes));
  finally
    LStream.Free;
  end;
  if TFile.Exists(APath) then
    TFile.Delete(APath);
  TFile.Move(LTemp, APath);
end;

class function TMCPManual.DefaultManualPath: string;
var
  LHome: string;
begin
  LHome := TPath.GetHomePath;
  if LHome = '' then
    LHome := TPath.GetTempPath;
  Result := TPath.Combine(TPath.Combine(LHome, 'Aefos'), 'mcp-manual.md');
end;

class function TMCPManual.DefaultSkillDir: string;
var
  LHome: string;
begin
  LHome := TPath.GetHomePath;
  if LHome = '' then
    LHome := TPath.GetTempPath;
  Result := TPath.Combine(
    TPath.Combine(TPath.Combine(LHome, 'Aefos'), 'skills'),
    'aefos-mcp');
end;

class function TMCPManual.BuildServerInstructions(const AManualPath: string): string;
var
  LPath: string;
begin
  LPath := Trim(AManualPath);
  if LPath = '' then
    LPath := DefaultManualPath;

  Result :=
    '# Aefos AI RAD Studio MCP Briefing' + #10 + #10 +
    'This MCP server drives a live RAD Studio Delphi IDE with both a visual ' +
    'Form Designer and a Code Editor.' + #10 + #10 +
    '## Start Here: Read This Server''s Skill First' + #10 + #10 +
    'Before calling any design or code tool, call `ListSkills` and then ' +
    '`ReadSkill` (name: `aefos-mcp`) to read this server''s own skill and ' +
    'become expert in its workflow. To inspect the full live tool catalogue, ' +
    'call `ReadSkill` with `name: "aefos-mcp"` and `file: "references/tools.md"`.' + #10 + #10 +
    '## Non-Negotiable Rules' + #10 + #10 +
    '- View guard: Design commands require the Form Designer view; Code ' +
    'commands require the Code Editor view. On mismatch the server refuses ' +
    'without mutating and returns `wrong-view-design` (call `OpenUnitInEditor` ' +
    'and resend) or `wrong-view-code` (call `OpenFormDesigner` and resend).' + #10 +
    '- Atomic events: Use `AddEventHandler` to declare a published handler and ' +
    'wire the `.dfm`/`.fmx` event in one atomic step instead of the ' +
    '`InsertMethod` + `SetComponentProperty` two-step.' + #10 +
    '- State placement: Static design-time UI state (`Caption`/`Text`, `Font`, ' +
    '`Fill`/`Stroke`/colors, geometry, `Align`, `Visible`) belongs in the ' +
    '`.dfm`/`.fmx` via `SetComponentProperty`, not assigned imperatively in ' +
    '`FormCreate`.' + #10 + #10 +
    '## Fallback Manual (Clients Without Skill Tools)' + #10 + #10 +
    'If your client has no skill tool support, the complete tool surface and ' +
    'parameter schemas for this build are written to disk at:' + #10 +
    LPath + #10;
end;

class function TMCPManual.RenderManualMarkdown(
  const ATools: TArray<TMCPToolDescriptor>; const AServerVersion: string): string;
var
  LBuilder: TStringBuilder;
  LIndex: Integer;
  LTool: TMCPToolDescriptor;
begin
  LBuilder := TStringBuilder.Create;
  try
    LBuilder.Append('# Aefos AI MCP Tool Manual').Append(#10).Append(#10);
    LBuilder.Append('Server: `').Append(MCP_SERVER_NAME).Append('` ');
    LBuilder.Append('Version: `').Append(AServerVersion).Append('`').Append(#10);
    LBuilder.Append('Protocol: `').Append(MCP_PROTOCOL_VERSION).Append('`').Append(#10);
    LBuilder.Append('Registered tools: ').Append(IntToStr(Length(ATools))).Append(#10).Append(#10);

    for LIndex := 0 to High(ATools) do
    begin
      LTool := ATools[LIndex];
      LBuilder.Append('## ').Append(LTool.Name).Append(#10).Append(#10);
      if LTool.Title <> '' then
        LBuilder.Append('**Title:** ').Append(LTool.Title).Append(#10).Append(#10);
      if LTool.Description <> '' then
        LBuilder.Append(LTool.Description).Append(#10).Append(#10);
      if Assigned(LTool.InputSchema) then
      begin
        LBuilder.Append('```json').Append(#10);
        LBuilder.Append(LTool.InputSchema.ToJSON).Append(#10);
        LBuilder.Append('```').Append(#10).Append(#10);
      end;
    end;
    Result := LBuilder.ToString;
  finally
    LBuilder.Free;
  end;
end;

class function TMCPManual.RenderSkillMarkdown(
  const ATools: TArray<TMCPToolDescriptor>; const AServerVersion: string): string;
begin
  Result :=
    '---' + #10 +
    'name: aefos-mcp' + #10 +
    'description: Operating rules and workflow guide for the Aefos AI RAD Studio Delphi MCP server.' + #10 +
    'when_to_use: Call first after connecting to the Aefos AI RAD Studio MCP server, before any design or code mutation.' + #10 +
    '---' + #10 + #10 +
    '# Aefos AI RAD Studio MCP' + #10 + #10 +
    'Server: `' + MCP_SERVER_NAME + '` | Version: `' + AServerVersion + '` | ' +
    'Registered tools: ' + IntToStr(Length(ATools)) + #10 + #10 +
    'This MCP server operates a live RAD Studio Delphi IDE. Every module is modal ' +
    'and displays either the **Form Designer** (Design view) or the **Code Editor** ' +
    '(Code view). Follow these operating rules on every call.' + #10 + #10 +
    '## Operating Rules' + #10 + #10 +
    '### 1. View Affinity (Guard Enforced by Server)' + #10 + #10 +
    '- **DESIGN-intent commands** (such as `AddComponent`, `RemoveComponent`, ' +
    '`SetComponentProperty`, `SetFormProperty`, `AddEventHandler`) require the ' +
    'active module to be in the **Form Designer** view.' + #10 +
    '- **CODE-intent commands** (such as `InsertMethod`, `EditUnit`, ' +
    '`ReplaceInEditor`, `SetEditorFullContent`, `InsertCodeAtCursor`, `AddToUses`) ' +
    'require the active module to be in the **Code Editor** view.' + #10 +
    '- **View-switch tools are exempt** because they change the view: ' +
    '`OpenFormDesigner` switches to Design; `OpenUnitInEditor` and ' +
    '`OpenDFMTextEditor` switch to Code.' + #10 + #10 +
    '### 2. Mismatch Reason Codes and Self-Correction' + #10 + #10 +
    'If the active IDE view does not match the command''s intent, the server ' +
    'rejects the call **without mutating** and returns a machine-actionable reason code:' + #10 + #10 +
    '- `wrong-view-design` -- the IDE is in Design view, but a CODE-intent command ' +
    'was sent. Call `OpenUnitInEditor` and resend the command.' + #10 +
    '- `wrong-view-code` -- the IDE is in Code view, but a DESIGN-intent command ' +
    'was sent. Call `OpenFormDesigner` and resend the command.' + #10 + #10 +
    '### 3. Atomic Event Handlers' + #10 + #10 +
    'Always prefer `AddEventHandler` over the `InsertMethod` + `SetComponentProperty` ' +
    'two-step. `AddEventHandler` is atomic: it declares the handler in the form''s ' +
    '`published` auto-managed section and wires the `.dfm`/`.fmx` event in one step, ' +
    'avoiding unsaved-buffer and disk-refresh conflicts.' + #10 + #10 +
    '### 4. Static Design-Time State Placement' + #10 + #10 +
    'Static design-time UI state (`Caption`/`Text`, `Font.*`, `Fill`/`Stroke`/colors, ' +
    '`XRadius`, `TextPrompt`, geometry, `Align`, `Visible`, dialog `Filter`, default ' +
    '`IsChecked`) belongs in the `.dfm`/`.fmx` via `SetComponentProperty` -- never ' +
    'assigned imperatively in `FormCreate`. Keep `FormCreate` and `AfterConstruction` ' +
    'strictly for dynamic runtime behavior.' + #10 + #10 +
    '### 5. Read and Neutral Tools Never Move the View' + #10 + #10 +
    'Read and neutral tools (design-read, code-read, build, git, search, and skill ' +
    'tools) never switch or move the active IDE view. Only mutating intent requires ' +
    'and reflects view alignment.' + #10 + #10 +
    '## Supporting Tool Catalogue' + #10 + #10 +
    'This skill intentionally omits the full tool catalogue and JSON schemas to stay concise. ' +
    'For every live registered tool, description, and input schema, read the supporting ' +
    'catalogue at `references/tools.md` (via `ReadSkill` with `name: "aefos-mcp"` and ' +
    '`file: "references/tools.md"`).' + #10;
end;

class procedure TMCPManual.WriteManualFile(const APath: string;
  const ATools: TArray<TMCPToolDescriptor>; const AServerVersion: string);
begin
  if Trim(APath) = '' then
    Exit;
  _WriteUtf8Atomic(APath, RenderManualMarkdown(ATools, AServerVersion));
end;

class procedure TMCPManual.WriteSkillFiles(const ASkillDir: string;
  const ATools: TArray<TMCPToolDescriptor>; const AServerVersion: string);
var
  LSkillPath, LToolsPath: string;
begin
  if Trim(ASkillDir) = '' then
    Exit;
  LSkillPath := TPath.Combine(ASkillDir, 'SKILL.md');
  LToolsPath := TPath.Combine(TPath.Combine(ASkillDir, 'references'), 'tools.md');
  _WriteUtf8Atomic(LSkillPath, RenderSkillMarkdown(ATools, AServerVersion));
  _WriteUtf8Atomic(LToolsPath, RenderManualMarkdown(ATools, AServerVersion));
end;

end.
