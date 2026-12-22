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
    'description: Operating rules and field guide for the Aefos AI RAD Studio MCP server.' + #10 +
    'when_to_use: Call first after connecting to the Aefos AI RAD Studio MCP server, before any design or code mutation.' + #10 +
    '---' + #10 + #10 +
    '# Aefos AI RAD Studio MCP' + #10 + #10 +
    'Server: `' + MCP_SERVER_NAME + '` | Version: `' + AServerVersion + '` | ' +
    'Registered tools: ' + IntToStr(Length(ATools)) + #10 + #10 +
    '## Operating Rules' + #10 + #10 +
    '1. **View affinity:** Design mutators (`AddComponent`, `RemoveComponent`, ' +
    '`SetComponentProperty`, `SetFormProperty`, `AddEventHandler`) need Design ' +
    '(`OpenFormDesigner`); Code mutators (`EditUnit`, `ApplyTextEdits`, ' +
    '`InsertMethod`, `ReplaceInEditor`, `SetEditorFullContent`, `InsertCodeAtCursor`, ' +
    '`AddToUses`, `RemoveFromUses`) need Code (`OpenUnitInEditor`, `OpenDFMTextEditor`).' + #10 +
    '2. **Mismatch codes:** Wrong view rejects without mutating: `wrong-view-design` -> ' +
    'call `OpenUnitInEditor` and resend; `wrong-view-code` -> call `OpenFormDesigner` and resend.' + #10 +
    '3. **Atomic events:** Use `AddEventHandler` (declares handler + wires `.dfm`/`.fmx` ' +
    '+ optional `Body` in one step) instead of `InsertMethod` + `SetComponentProperty`.' + #10 +
    '4. **Static UI state:** Set static properties (`Caption`/`Text`, `Font.*`, ' +
    '`Fill`/`Stroke`, bounds, `Align`, `Visible`) via `SetComponentProperty`/`SetFormProperty`, ' +
    'never in `FormCreate`.' + #10 +
    '5. **Read & neutral tools:** Read, build, git, search, and skill tools never move ' +
    'the active IDE view.' + #10 + #10 +
    '## Task Recipes' + #10 + #10 +
    '- **New screen:** 1. `CreateNewUnit` (or open form) -> 2. `OpenFormDesigner` -> ' +
    '3. `AddComponent` (always pass `Parent`) -> 4. `SetComponentProperty` -> ' +
    '5. `CaptureForm` to inspect -> 6. `AddEventHandler` (with `Body` ends in Code; ' +
    'call `OpenFormDesigner` before more design edits).' + #10 +
    '- **Change code:** 1. `ReadUnit` (returns `content_hash`) -> 2. `EditUnit` with ' +
    '`base_hash`: `content_hash` -> 3. Chain the next `EditUnit` with the new ' +
    '`content_hash` returned by the previous `EditUnit`.' + #10 +
    '- **Build-fix loop:** 1. `RunBuild` (returns immediately; IDE stays free) -> ' +
    '2. `GetBuildStatus` (waits up to 20 s; repeat if `running`) -> ' +
    '3. `GetCompilerErrors` -> 4. Fix with `EditUnit` -> 5. `RunBuild`.' + #10 +
    '- **After `RenameUnit`:** Run `RunBuild` with `mode: "build"` (not `"make"`) so broken `#include`/`uses` references are caught.' + #10 +
    '- **Run and stop:** 1. `RunBuild` + empty `GetCompilerErrors` -> 2. `RunProject` ' +
    '(runs under debugger; `applied: true` confirms launch) -> 3. `StopRunningApp` ' +
    '(or `StopProject`) before rebuilding (cannot stop `RunWithoutDebugger`).' + #10 + #10 +
    '## Pending Review' + #10 + #10 +
    '- The user sees red (old, struck-out) lines above green (new) lines; agent reads ' +
    '(`ReadUnit`, `GetEditorFullContent`, `GetClassMembers`) strip pending red blocks and see ' +
    'only the new text. Never delete "duplicates" by hand.' + #10 +
    '- Red appears only where existing code was replaced: a new event handler shows ' +
    'green only. You cannot see the gutter, so ask the user about colours.' + #10 +
    '- Editing again over a pending unit (`EditUnit` matching accepted text, ' +
    '`AddEventHandler`, `InsertMethod`, `InsertCodeAtCursor`, `AddToUses`, ' +
    '`RemoveFromUses`) auto-accepts that unit''s prior review first.' + #10 +
    '- `GetPendingReviews` line numbers are `ReadUnit` line numbers (red lines above are excluded).' + #10 +
    '- **Save vs AI Flow auto-save:** With auto-save ON, `SaveAllFiles`/`SaveActiveFile` ' +
    'succeeds and auto-accepts all pending reviews: tell the user which pending changes ' +
    'your save approved. `GetPendingReviews` returns the setting as `auto_save`. ' +
    'With auto-save OFF, both refuse with ' +
    '`save-blocked` (`-32008`) while any review is pending (manual Ctrl+S strips red for ' +
    'a clean disk write but keeps green pending).' + #10 +
    '- `UndoEditor` refuses while a review is pending on the active unit ' +
    '(`changed: false`, `reason: "review-pending: approve or reject the change first"`).' + #10 + #10 +
    '## C++Builder Projects' + #10 + #10 +
    'Everything else in this guide applies to Delphi and C++Builder alike. This ' +
    'section lists only what differs in C++; in a Delphi project, skip it.' + #10 + #10 +
    '- A C++ module has `.cpp` + `.h`/`.hpp` + `.dfm`/`.fmx`. Pass the file with its ' +
    'explicit extension (`.cpp` or `.h`) to `ReadUnit`/`EditUnit` (bare names prefer ' +
    '`.pas`, then `.cpp`).' + #10 +
    '- `AddEventHandler` works on C++ forms: the IDE declares the handler in `.h` and ' +
    'creates the definition in `.cpp`, then splices `Body` into `.cpp` via review.' + #10 +
    '- `InsertMethod` declares in `.h` (`private:`/`protected:`/`public:`, default `public:`, ' +
    'never `__published:`) and defines `Class::Method` in `.cpp` via review.' + #10 +
    '- `GetUnitUses`, `AddToUses`, `RemoveFromUses` manage `#include`s (`interface` -> `.h`, ' +
    '`implementation` -> `.cpp`, default when no section is given; refuses unit `.h`/`<vcl.h>`/`<fmx.h>` with `required-include`).' + #10 +
    '- `GetSymbolsInUnit`, `GetClassMembers`, `GetMethodBody`, `GetInheritanceChain` parse ' +
    '`.h`/`.cpp` declarations, members (including overloads), method bodies, and base classes.' + #10 +
    '- The active project (`.dproj` or `.cbproj`) decides the language of a new unit (`CreateNewUnit` creates `.cpp` + `.h` + `.dfm`/`.fmx` in `.cbproj`; `AddUnit` accepts `.cpp`/`.h`/`.pas`; `RenameUnit`/`MoveUnitToFolder`/`DeleteUnit` act on the full `.cpp` + `.h`/`.hpp` + `.dfm`/`.fmx` set).' + #10 +
    '- `CreateProjectVCL`, `CreateProjectFMX`, `CreateProjectConsole` accept `Language: "cpp"` (creates `.cbproj`; `CreateProjectPackage`, `CreateProjectLibrary`, `CreateProjectDUnitX` return `cpp-not-supported-yet`).' + #10 + #10 +
    '## Unsaved Projects' + #10 + #10 +
    '- Brand-new unsaved units/forms exist only in memory, not on disk. ' +
    '`GetOpenEditorFiles` reports `modified: true` for any dirty buffer or file not yet on disk.' + #10 +
    '- `SaveActiveFile` / `SaveAllFiles` write only modules with edited buffers: a new ' +
    'module nobody edited is skipped. Ask the user to save a new project once, so its ' +
    'name and folder are their choice.' + #10 + #10 +
    '## Unexpected State Changes' + #10 + #10 +
    '- If code or form state changed without an agent call, the user may have approved, ' +
    'rejected, or annotated in the gutter, or clicked Undo/Redo on the chat form-changes ' +
    'card. Before assuming a defect, call `GetReviewFeedback`: it returns and clears ' +
    '`[undone]` / `[redone]` lines, and `[approved]` / `[rejected]` only when the user ' +
    'left a note. An approval or rejection without a note is silent: `ReadUnit` shows ' +
    'the result.' + #10 +
    '- The user may click Undo or Redo between two of your reads (both write the source ' +
    'and the form to disk). If source, header and form disagree, call `GetReviewFeedback` ' +
    'and read all of them again before reporting a defect.' + #10 + #10 +
    '## Reason Codes' + #10 + #10 +
    '| Code | What happened | Next call |' + #10 +
    '| --- | --- | --- |' + #10 +
    '| `wrong-view-design` | Code command sent in Design view | `OpenUnitInEditor` then resend |' + #10 +
    '| `wrong-view-code` | Design command sent in Code view | `OpenFormDesigner` then resend |' + #10 +
    '| `-32002` | `EditUnit`/`ApplyTextEdits` before `ReadUnit` | `ReadUnit` first |' + #10 +
    '| `-32001` | Stale `base_hash` | `ReadUnit` (or use last `EditUnit` hash) |' + #10 +
    '| `save-blocked` | Pending review (auto-save off) or dangling `.dfm` event | Resolve gutter / add handler, then save |' + #10 +
    '| `pas-dfm-desync` | `SetDFMContent`/`SetEditorFullContent` desyncs fields & `.dfm` | `AddComponent` / `RemoveComponent` / `EditUnit` |' + #10 +
    '| `code-builds-ui` | `.pas` write creates & parents standard control in code | `OpenFormDesigner` -> `AddComponent` |' + #10 +
    '| `review-pending` | `UndoEditor` while unit has pending review | User must approve/reject gutter first |' + #10 +
    '| `nothing-to-undo` | `UndoEditor` has no undo history | No-op |' + #10 +
    '| `component-not-found` / `parent-not-found` | Missing component or `Parent` | `ListFormComponents` |' + #10 +
    '| `event-property-needs-AddEventHandler` | Event prop passed to `SetComponentProperty` | `AddEventHandler` |' + #10 +
    '| `unit-not-resolved` / `form-not-found` | Unit is not an open form | Open form or omit `UnitName` |' + #10 +
    '| `cpp-needs-cbproj` | `.cpp`/`.h` unit added to a `.dproj` | Open a `.cbproj` or pass `.pas` |' + #10 +
    '| `unsupported-extension` | `AddUnit` given an extension other than `.pas`/`.cpp`/`.h` | Pass a supported unit extension |' + #10 +
    '| `cpp-not-supported-yet` | `Language: "cpp"` on Package/Library/DUnitX | Use Delphi or create in IDE |' + #10 +
    '| `invalid-language` | Unknown language value | Pass `"delphi"` or `"cpp"` |' + #10 +
    '| `template-missing` | C++ project template folder missing | Check `%APPDATA%\Aefos\templates` |' + #10 +
    '| `-32004` | `RunBuild` while build is running | Poll `GetBuildStatus` |' + #10 + #10 +
    '## Supporting Tool Catalogue' + #10 + #10 +
    'Full tool descriptions and JSON schemas live in `references/tools.md` ' +
    '(via `ReadSkill` with `name: "aefos-mcp"`, `file: "references/tools.md"`).' + #10;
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
