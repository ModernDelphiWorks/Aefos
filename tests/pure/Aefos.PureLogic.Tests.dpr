program Aefos.PureLogic.Tests;

{$APPTYPE CONSOLE}

{
  Headless unit tests for the OTA-FREE pure logic shipped in the FlowGuide / save-guard /
  advisory / review-coverage work. No ToolsAPI, no IDE — a plain console EXE compiled with
  dcc32. Asserts the pure decision/phrasing/diff functions directly.
}

uses
  System.SysUtils,
  System.IOUtils,
  System.Classes,
  System.TypInfo,
  System.JSON,
  System.StrUtils,
  Aefos.MCP.Types,
  Aefos.MCP.SourceLanguage,
  Aefos.MCP.Cpp.Lexer,
  Aefos.MCP.Cpp.Classes,
  Aefos.MCP.Cpp.Includes,
  Aefos.MCP.Cpp.Methods,
  Aefos.MCP.ReviewText,
  Aefos.MCP.BuildDiagnostics,
  Aefos.MCP.OTA.ContentWritePolicy,
  Aefos.MCP.Consent,
  Aefos.MCP.Tools.Common,
  Aefos.MCP.IntentGuard,
  Aefos.MCP.ReadOnlyTools,
  Aefos.MCP.FlowGuide,
  Aefos.MCP.OTA.FormUsesWritePolicy,
  Aefos.MCP.OTA.ReviewGate,
  Aefos.Provider.Types,
  Aefos.Provider.Registry,
  Aefos.Provider.Base,
  Aefos.Provider.Codex,
  Aefos.Provider.Ollama.Profile,
  Aefos.Provider.Ollama.Core,
  // Compile-check only (no runtime use here): the HTTP transport is pure RTL
  // (System.Net + threading), so including it verifies it builds without a
  // BPL pass. Its shutdown guards are inert in this console process.
  Aefos.Provider.Ollama,
  Aefos.OTA.Chat.Core.Dispatcher.Types,
  Aefos.OTA.Chat.Core.CLIDispatcher,
  Aefos.OTA.Chat.Core.OllamaDispatcher,
  Aefos.OTA.Chat.Core.ModelFallbackPolicy,
  // Pure surface of the Options binding: per-executor model/effort store helpers,
  // the reasoning-effort vocabulary, executor capabilities, and the retired-seed
  // migration predicate. Vcl-free — compiles headless off the UI folder.
  Aefos.OTA.Chat.UI.Options.Binding,
  // The SHARED models.json store the binding's TExecutorModels is now a 1:1 face
  // over (and which the Lazarus edition consumes directly). Delphi-side proof
  // that the extraction changed nothing: face and store must agree exactly.
  Aefos.Executor.Models,
  // THE shared, CLI-agnostic dispatch harness -- the ONE owner of the final-prompt
  // + dispatch-request rule that BOTH the RAD Studio TCommandExecutor and the
  // Lazarus controller now delegate to. Headless-testable (no ToolsAPI/Vcl).
  Aefos.Chat.Core.CliHarness,
  // Visual Scanner stage 1: the pure session state machine. Kept honest HERE so
  // no UI can animate a step that never happened.
  Aefos.Chat.Core.VisualSession,
  Aefos.Chat.Core.FormChanges,
  Aefos.Chat.Core.ToolCallLine,
  Aefos.MCP.Server,
  Aefos.Chat.Core.VisualBroadcast,
  Aefos.Chat.Core.VisualToolMap,
  Aefos.Chat.Core.VisualReporter,
  // The read-before-edit gate EditUnit/ApplyTextEdits refuse on. It had NO test
  // at all, and the one line it turned on -- LowerCase(Trim(path)) -- let every
  // difference of path FORM key a different unit, so an agent that read with
  // 'C:/P/U.pas' and edited with 'C:\P\U.pas' was told -32002 "unit not read
  // this session" forever. RTL-only, so it tests headless.
  Aefos.MCP.EditTracker,
  Aefos.MCP.DFMParser,
  Aefos.OTA.Chat.Core.OutputPanel.RenderProtocol,
  // The panel's embedded stylesheet. It is a const-only unit (no Vcl, no uses),
  // so the CSS the scanner card is drawn with can be checked headless -- see
  // Test_PanelCss for why a string constant needs a test at all.
  Aefos.OTA.Chat.UI.OutputPanel.Assets,
  // The shared consent model: what every permission surface must say, and now
  // also WHERE the card is drawn. RTL-only, so it tests headless.
  Aefos.MCP.ConsentView,
  // Inline completion (ghost text): the window around the caret + the shapes a
  // model reply must survive before anything is painted.
  Aefos.Chat.Core.InlineCompletion,
  Aefos.OTA.Chat.Core.SessionStore,
  // Compile-check: the config service carries the ollama_base_url key.
  Aefos.OTA.Chat.Core.Config,
  // TConfig + DefaultConfig, for the shared CLI-harness test below.
  Aefos.OTA.Chat.Core.Config.Types,
  // Shared-config accessor + registry-migration decision for the RAD "AI Flow"
  // agent knobs (consent/edit-review/auto-save/issue-reporting). RTL + System.JSON
  // only, so the JSON read-modify-write and migration truth table test headless.
  Aefos.OTA.Options.AIFlow.Store,
  // Aefos Agent CLI (cli\): pure arg grammar + file-backed session store +
  // MCP client core (frames/parsers/catalog + scripted-transport client).
  Aefos.Agent.Args,
  Aefos.Agent.Session,
  Aefos.Agent.MCP.Core,
  Aefos.Agent.Capability,
  Aefos.Agent.Catalog,
  Aefos.Agent.Attachments,
  Aefos.Agent.Compaction,
  Aefos.Agent.Orientation,
  Aefos.Agent.Loop,
  // Aefos addon manager (cli\): the ${ADDON_ROOT} -> absolute-path rewrite that
  // makes an installed MCP server.json spawnable by a raw (shell-less) client,
  // plus the evergreen decision (DecideUpdate) + version-optional registry parse.
  Aefos.Addons.McpRewrite,
  Aefos.Addons.Types,
  Aefos.Addons.Manifest,
  Aefos.Addons.Ledger,
  Aefos.MCP.OTA.DebugPolicy,
  Aefos.MCP.OTA.DebugLocals,
  Aefos.MCP.UnifiedDiff,
  Aefos.MCP.GitFacade,
  Aefos.MCP.ServerMerge,
  // Desktop MCP security core (feat/desktop-mcp, PHASE 3): the pure policy guard
  // + the append-only write audit. Both RTL-only, so they compile into this
  // headless suite with no UIA/Winapi pass.
  Aefos.Desktop.Guard,
  Aefos.Desktop.Audit,
  Aefos.Desktop.ReadShape,
  // PHASE 6: the KEY-4 consent unit's PURE decision (TDesktopConsent.ConfirmKeyDecision) is
  // RTL-only, so the physical-vs-injected truth table is unit-testable headless.
  Aefos.Desktop.Consent,
  Aefos.OTA.Chat.Core.BuiltInCommands,
  // Wave 2 record factories: the terminal test-contract records
  // (TTestSummary.Create / TTestContractDoc.ToJson) are RTL+JSON only, so they
  // unit-test headless here alongside the MCP Types factories.
  Aefos.OTA.Terminal.Core.TestContract,
  Aefos.OTA.Terminal.Core.CellColor,
  Tests.Cpp.ProjectUnits in 'Tests.Cpp.ProjectUnits.pas',
  Tests.Cpp.NewProject in 'Tests.Cpp.NewProject.pas',
  Tests.Cpp.LiveFixes in 'Tests.Cpp.LiveFixes.pas',
  Tests.Build.Background in 'Tests.Build.Background.pas',
  Tests.MCP.ReadOnlyTools in 'Tests.MCP.ReadOnlyTools.pas',
  Tests.MCP.Skills in 'Tests.MCP.Skills.pas';

var
  GPass: Integer = 0;
  GFail: Integer = 0;

type
  // Scripted stand-in for the HTTP transport: fires its chunks synchronously
  // on the calling thread, so the whole dispatcher bridge runs headless.
  TFakeOllamaTransport = class(TInterfacedObject, IOllamaTransport)
  public
    Script: TArray<TOllamaChunk>;
    CancelCount: Integer;
    LastUrl: string;
    LastBody: string;
    procedure ChatStream(const ABaseUrl, ARequestBody: string;
      const AOnChunk: TOllamaChunkEvent);
    procedure FetchModels(const ABaseUrl: string;
      const AOnModels: TOllamaModelsEvent);
    procedure Cancel;
    function Busy: Boolean;
  end;

procedure TFakeOllamaTransport.ChatStream(const ABaseUrl, ARequestBody: string;
  const AOnChunk: TOllamaChunkEvent);
var
  LChunk: TOllamaChunk;
begin
  LastUrl := ABaseUrl;
  LastBody := ARequestBody;
  for LChunk in Script do
    AOnChunk(LChunk);
end;

procedure TFakeOllamaTransport.FetchModels(const ABaseUrl: string;
  const AOnModels: TOllamaModelsEvent);
begin
  AOnModels(nil, '');
end;

procedure TFakeOllamaTransport.Cancel;
begin
  Inc(CancelCount);
end;

function TFakeOllamaTransport.Busy: Boolean;
begin
  Result := False;
end;

function MkDelta(const AContent: string): TOllamaChunk;
begin
  Result := Default(TOllamaChunk);
  Result.Content := AContent;
end;

function MkDone(const APrompt, ACompletion: Integer): TOllamaChunk;
begin
  Result := Default(TOllamaChunk);
  Result.Done := True;
  Result.PromptTokens := APrompt;
  Result.CompletionTokens := ACompletion;
end;

function MkError(const AError: string): TOllamaChunk;
begin
  Result := Default(TOllamaChunk);
  Result.Error := AError;
  Result.Done := True;
end;

procedure Check(const AName: string; const ACond: Boolean);
begin
  if ACond then
  begin
    Inc(GPass);
    Writeln('  [PASS] ', AName);
  end
  else
  begin
    Inc(GFail);
    Writeln('  [FAIL] ', AName);
  end;
end;

procedure Test_AIFlowSharedConfigStore;
var
  LOut: string;
  LRoot: TJSONValue;
  LObj: TJSONObject;
  LField: TJSONValue;
begin
  Writeln('-- TAefosFlowConfigStore (shared config.json read-modify-write) --');

  // (a) getter reads the knob from the shared config JSON
  Check('ReadInt reads agent_consent_mode from JSON',
    TAefosFlowConfigStore.ReadIntFromJson(
      '{"agent_consent_mode": 2}', TAefosFlowConfigStore.KEY_AGENT_CONSENT_MODE, 0) = 2);
  Check('ReadInt edit_review from JSON',
    TAefosFlowConfigStore.ReadIntFromJson(
      '{"agent_edit_review_mode": 0}', TAefosFlowConfigStore.KEY_AGENT_EDIT_REVIEW_MODE, 1) = 0);
  Check('ReadBool auto_save true from JSON',
    TAefosFlowConfigStore.ReadBoolFromJson(
      '{"agent_auto_save": true}', TAefosFlowConfigStore.KEY_AGENT_AUTO_SAVE, False) = True);
  Check('ReadBool issue_reporting true from JSON',
    TAefosFlowConfigStore.ReadBoolFromJson(
      '{"issue_reporting": true}', TAefosFlowConfigStore.KEY_ISSUE_REPORTING, False) = True);

  // missing key / malformed / empty -> default, never raises
  Check('ReadInt missing key -> default',
    TAefosFlowConfigStore.ReadIntFromJson('{"model":"x"}',
      TAefosFlowConfigStore.KEY_AGENT_CONSENT_MODE, 0) = 0);
  Check('ReadBool malformed JSON -> default',
    TAefosFlowConfigStore.ReadBoolFromJson('not json',
      TAefosFlowConfigStore.KEY_AGENT_AUTO_SAVE, False) = False);
  Check('ReadInt empty JSON -> default',
    TAefosFlowConfigStore.ReadIntFromJson('',
      TAefosFlowConfigStore.KEY_AGENT_CONSENT_MODE, 1) = 1);

  // (b) setter writes the knob WITHOUT clobbering sibling keys (read-modify-write)
  LOut := TAefosFlowConfigStore.SetIntInJson(
    '{"model":"gpt","executor":"codex","agent_consent_mode":0}',
    TAefosFlowConfigStore.KEY_AGENT_CONSENT_MODE, 2);
  LRoot := TJSONObject.ParseJSONValue(LOut);
  try
    Check('SetInt output parses to an object', LRoot is TJSONObject);
    if LRoot is TJSONObject then
    begin
      LObj := TJSONObject(LRoot);
      LField := LObj.GetValue('model');
      Check('SetInt preserves sibling "model"',
        (LField is TJSONString) and (TJSONString(LField).Value = 'gpt'));
      LField := LObj.GetValue('executor');
      Check('SetInt preserves sibling "executor"',
        (LField is TJSONString) and (TJSONString(LField).Value = 'codex'));
      LField := LObj.GetValue(TAefosFlowConfigStore.KEY_AGENT_CONSENT_MODE);
      Check('SetInt updated agent_consent_mode to 2',
        (LField is TJSONNumber) and (TJSONNumber(LField).AsInt = 2));
    end;
  finally
    LRoot.Free;
  end;

  // setter on an object WITHOUT the key -> adds it, keeps siblings
  LOut := TAefosFlowConfigStore.SetBoolInJson(
    '{"model":"y"}', TAefosFlowConfigStore.KEY_AGENT_AUTO_SAVE, True);
  Check('SetBool adds key, keeps sibling',
    (TAefosFlowConfigStore.ReadBoolFromJson(LOut,
       TAefosFlowConfigStore.KEY_AGENT_AUTO_SAVE, False) = True) and
    (Pos('"model"', LOut) > 0) and (Pos('"y"', LOut) > 0));

  // setter on empty/malformed -> fresh one-key object
  LOut := TAefosFlowConfigStore.SetIntInJson('',
    TAefosFlowConfigStore.KEY_AGENT_EDIT_REVIEW_MODE, 2);
  Check('SetInt on empty -> fresh one-key object',
    TAefosFlowConfigStore.ReadIntFromJson(LOut,
      TAefosFlowConfigStore.KEY_AGENT_EDIT_REVIEW_MODE, 0) = 2);

  // round-trip: read what we just wrote
  LOut := TAefosFlowConfigStore.SetBoolInJson('{}',
    TAefosFlowConfigStore.KEY_ISSUE_REPORTING, True);
  Check('round-trip write->read issue_reporting',
    TAefosFlowConfigStore.ReadBoolFromJson(LOut,
      TAefosFlowConfigStore.KEY_ISSUE_REPORTING, False) = True);

  // (e) BATCH primitive: all four knobs land in ONE serialise, siblings preserved.
  LOut := TAefosFlowConfigStore.SetFlowKnobsInJson(
    '{"model":"gpt","executor":"codex","inspector":{"enabled":true}}',
    2, 0, True, True);
  Check('batch: consent_mode written',
    TAefosFlowConfigStore.ReadIntFromJson(LOut,
      TAefosFlowConfigStore.KEY_AGENT_CONSENT_MODE, -1) = 2);
  Check('batch: edit_review_mode written',
    TAefosFlowConfigStore.ReadIntFromJson(LOut,
      TAefosFlowConfigStore.KEY_AGENT_EDIT_REVIEW_MODE, -1) = 0);
  Check('batch: auto_save written',
    TAefosFlowConfigStore.ReadBoolFromJson(LOut,
      TAefosFlowConfigStore.KEY_AGENT_AUTO_SAVE, False) = True);
  Check('batch: issue_reporting written',
    TAefosFlowConfigStore.ReadBoolFromJson(LOut,
      TAefosFlowConfigStore.KEY_ISSUE_REPORTING, False) = True);
  LRoot := TJSONObject.ParseJSONValue(LOut);
  try
    Check('batch: output still an object', LRoot is TJSONObject);
    if LRoot is TJSONObject then
    begin
      LObj := TJSONObject(LRoot);
      LField := LObj.GetValue('model');
      Check('batch: sibling "model" preserved',
        (LField is TJSONString) and (TJSONString(LField).Value = 'gpt'));
      LField := LObj.GetValue('executor');
      Check('batch: sibling "executor" preserved',
        (LField is TJSONString) and (TJSONString(LField).Value = 'codex'));
      LField := LObj.GetValue('inspector');
      Check('batch: nested sibling "inspector" preserved', LField is TJSONObject);
    end;
  finally
    LRoot.Free;
  end;

  // (g) The inline-completion knobs. Same file, same one-brain rule. Automatic
  // mode was removed (owner, 2026-08-04), so what persists is the switch and the
  // key that invokes it -- there is no delay left to clamp.
  LOut := TAefosFlowConfigStore.SetInlineKnobsInJson(
    '{"model":"gpt","agent_auto_save":true}', True, 'Ctrl+Space');
  Check('inline batch: enabled written',
    TAefosFlowConfigStore.ReadBoolFromJson(LOut,
      TAefosFlowConfigStore.KEY_INLINE_ENABLED, False) = True);
  Check('inline batch: shortcut written as TEXT (a number would mean nothing '
    + 'to the Lazarus edition or to a human reading the file)',
    TAefosFlowConfigStore.ReadStringFromJson(LOut,
      TAefosFlowConfigStore.KEY_INLINE_SHORTCUT, '') = 'Ctrl+Space');
  Check('inline batch: unrelated knobs survive',
    (TAefosFlowConfigStore.ReadBoolFromJson(LOut,
       TAefosFlowConfigStore.KEY_AGENT_AUTO_SAVE, False) = True) and
    (Pos('"gpt"', LOut) > 0));
  // An empty shortcut would leave the feature with no way to be invoked at all,
  // which reads to the user as a dead feature rather than as a bad setting.
  Check('inline: a blank shortcut falls back to the default on write',
    TAefosFlowConfigStore.ReadStringFromJson(
      TAefosFlowConfigStore.SetInlineKnobsInJson('{}', True, '   '),
      TAefosFlowConfigStore.KEY_INLINE_SHORTCUT, '') =
        TAefosFlowConfigStore.INLINE_DEFAULT_SHORTCUT);
  Check('inline: a blank shortcut in the FILE falls back on read too',
    TAefosFlowConfigStore.ReadStringFromJson('{"inline_completion_shortcut":""}',
      TAefosFlowConfigStore.KEY_INLINE_SHORTCUT,
      TAefosFlowConfigStore.INLINE_DEFAULT_SHORTCUT) =
        TAefosFlowConfigStore.INLINE_DEFAULT_SHORTCUT);
  Check('inline: a wrong-typed shortcut falls back, never raises',
    TAefosFlowConfigStore.ReadStringFromJson('{"inline_completion_shortcut":42}',
      TAefosFlowConfigStore.KEY_INLINE_SHORTCUT, 'Ctrl+Alt+Space') =
        'Ctrl+Alt+Space');
  Check('inline: SetString on empty input -> fresh one-key object',
    TAefosFlowConfigStore.ReadStringFromJson(
      TAefosFlowConfigStore.SetStringInJson('', 'k', 'v'), 'k', '') = 'v');
end;

// (f) The file-backed atomic writer: after a write the destination ALWAYS exists
// with the new content (never momentarily absent/empty), the .tmp never lingers,
// and a second write REPLACES an existing file (MoveFileEx REPLACE_EXISTING) - the
// mechanism that closes the delete-then-move TOCTOU. Proved against a temp file so
// the real user config is never touched.
procedure Test_AIFlowAtomicWrite;
var
  LDir: string;
  LPath: string;
begin
  Writeln('-- TAefosFlowConfigStore.WriteAllTextAtomic (atomic replace) --');
  LDir := TPath.Combine(TPath.GetTempPath,
    'aefos-atomic-' + TGuid.NewGuid.ToString);
  LPath := TPath.Combine(LDir, 'config.json');
  try
    // First write into a not-yet-existing directory.
    TAefosFlowConfigStore.WriteAllTextAtomic(LPath, '{"model":"one"}');
    Check('atomic: file exists after first write', TFile.Exists(LPath));
    Check('atomic: content is the new bytes',
      TFile.ReadAllText(LPath, TEncoding.UTF8) = '{"model":"one"}');
    Check('atomic: no .tmp left behind', not TFile.Exists(LPath + '.tmp'));
    // Second write REPLACES the existing destination.
    TAefosFlowConfigStore.WriteAllTextAtomic(LPath, '{"model":"two"}');
    Check('atomic: file still exists after replace', TFile.Exists(LPath));
    Check('atomic: content replaced',
      TFile.ReadAllText(LPath, TEncoding.UTF8) = '{"model":"two"}');
    Check('atomic: no .tmp after replace', not TFile.Exists(LPath + '.tmp'));
  finally
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure Test_AIFlowRegistryMigration;
begin
  Writeln('-- TAefosFlowMigration (one-time registry->shared-config decision) --');

  // (c) migration pending only while the marker is unset
  Check('MigrationPending when marker unset',
    TAefosFlowMigration.MigrationPending(False) = True);
  Check('MigrationPending False when marker set',
    TAefosFlowMigration.MigrationPending(True) = False);

  // import a knob only when pending AND the registry holds an explicit value
  Check('import: marker unset + registry has value -> True',
    TAefosFlowMigration.ShouldImportKnob(False, True) = True);
  Check('no import: marker unset + registry EMPTY -> False',
    TAefosFlowMigration.ShouldImportKnob(False, False) = False);
  Check('no import: marker SET (already migrated) -> False',
    TAefosFlowMigration.ShouldImportKnob(True, True) = False);
  Check('no import: marker set + registry empty -> False',
    TAefosFlowMigration.ShouldImportKnob(True, False) = False);

  // (d) Lazarus / no-registry: every knob reports "no registry value", so nothing
  // is imported even though migration is pending (the marker gets set, migration
  // becomes a no-op). Modelled by ARegistryHasValue=False for all knobs.
  Check('Lazarus (no registry) imports nothing',
    (TAefosFlowMigration.ShouldImportKnob(False, False) = False) and
    (TAefosFlowMigration.MigrationPending(False) = True));
end;

// Non-overlapping count of ASub in AStr (test helper).
function CountSub(const AStr, ASub: string): Integer;
var
  LPos: Integer;
begin
  Result := 0;
  if ASub = '' then
    Exit;
  LPos := Pos(ASub, AStr);
  while LPos > 0 do
  begin
    Inc(Result);
    LPos := PosEx(ASub, AStr, LPos + Length(ASub));
  end;
end;

procedure Test_NextPrompts;
begin
  Writeln('-- TFlowGuide.NextPromptFor (advisory next-prompts) --');
  Check('AddComponent non-empty', TFlowGuide.NextPromptFor('AddComponent') <> '');
  Check('AddComponent suggests AddEventHandler',
    Pos('AddEventHandler', TFlowGuide.NextPromptFor('AddComponent')) > 0);
  Check('AddComponent never says SaveAllFiles',
    Pos('SaveAllFiles', TFlowGuide.NextPromptFor('AddComponent')) = 0);
  Check('AddComponent reminds about Parent',
    Pos('Parent', TFlowGuide.NextPromptFor('AddComponent')) > 0);
  Check('CreateProjectVCL reminds about Parent',
    Pos('Parent', TFlowGuide.NextPromptFor('CreateProjectVCL')) > 0);
  Check('AddEventHandler does not ask to write a body twice',
    Pos('already written', TFlowGuide.NextPromptFor('AddEventHandler')) > 0);
  Check('AddEventHandler suggests EditUnit',
    Pos('EditUnit', TFlowGuide.NextPromptFor('AddEventHandler')) > 0);
  Check('CreateProjectVCL suggests AddComponent',
    Pos('AddComponent', TFlowGuide.NextPromptFor('CreateProjectVCL')) > 0);
  Check('CreateProjectFMX suggests AddComponent',
    Pos('AddComponent', TFlowGuide.NextPromptFor('CreateProjectFMX')) > 0);
  Check('case-insensitive (addcomponent)', TFlowGuide.NextPromptFor('addcomponent') <> '');
  Check('unknown tool => empty', TFlowGuide.NextPromptFor('GetActiveProject') = '');
  Check('no hint ever mentions SaveAllFiles (AddEventHandler)',
    Pos('SaveAllFiles', TFlowGuide.NextPromptFor('AddEventHandler')) = 0);

  // Debugger navigation hints: teach HOW to walk a session (which key when + the
  // async-poll contract + condition/passCount to reach a state fast).
  Check('SetBreakpoint teaches the condition strategy',
    Pos('condition', TFlowGuide.NextPromptFor('SetBreakpoint')) > 0);
  Check('SetBreakpoint points to RunProject',
    Pos('RunProject', TFlowGuide.NextPromptFor('SetBreakpoint')) > 0);
  Check('RunProject spells out the step keys',
    (Pos('StepInto', TFlowGuide.NextPromptFor('RunProject')) > 0) and
    (Pos('StepOver', TFlowGuide.NextPromptFor('RunProject')) > 0) and
    (Pos('ContinueRun', TFlowGuide.NextPromptFor('RunProject')) > 0));
  Check('RunProject tells it to poll GetDebugState',
    Pos('GetDebugState', TFlowGuide.NextPromptFor('RunProject')) > 0);
  Check('ContinueRun carries the same navigation cheat-sheet',
    Pos('StepInto', TFlowGuide.NextPromptFor('ContinueRun')) > 0);
  Check('StepOver warns the step is async + poll',
    (Pos('ASYNC', TFlowGuide.NextPromptFor('StepOver')) > 0) and
    (Pos('GetDebugState', TFlowGuide.NextPromptFor('StepOver')) > 0));
  Check('StepInto also carries the async-poll reminder',
    Pos('GetDebugState', TFlowGuide.NextPromptFor('StepInto')) > 0);
  Check('GetDebugState suggests inspect/step moves',
    (Pos('InspectLocals', TFlowGuide.NextPromptFor('GetDebugState')) > 0) and
    (Pos('StepOver', TFlowGuide.NextPromptFor('GetDebugState')) > 0));
end;

procedure Test_SaveGuardPhrasing;
begin
  Writeln('-- TFlowGuide.SavePendingReviewMessage (save-guard V1) --');
  Check('non-empty', TFlowGuide.SavePendingReviewMessage <> '');
  Check('carries the save-blocked reason code',
    Pos(MCP_REASON_SAVE_BLOCKED, TFlowGuide.SavePendingReviewMessage) > 0);
  Check('never tells the agent to SaveAllFiles',
    Pos('SaveAllFiles', TFlowGuide.SavePendingReviewMessage) = 0);
end;

procedure Test_IntentGuard;
begin
  Writeln('-- TIntentGuard.WrongViewReason (RULE #1) --');
  // intent=Code while the IDE is in Design => wrong-view-design
  Check('code cmd in Design rejected',
    TIntentGuard.WrongViewReason(tiCode, tiDesign) = 'wrong-view-design');
  // intent=Design while the IDE is in Code => wrong-view-code
  Check('design cmd in Code rejected',
    TIntentGuard.WrongViewReason(tiDesign, tiCode) = 'wrong-view-code');
  Check('code cmd in Code allowed', TIntentGuard.WrongViewReason(tiCode, tiCode) = '');
  Check('design cmd in Design allowed', TIntentGuard.WrongViewReason(tiDesign, tiDesign) = '');
  Check('neutral cmd never rejected (vs Design)',
    TIntentGuard.WrongViewReason(tiNeutral, tiDesign) = '');
  Check('neutral cmd never rejected (vs Code)',
    TIntentGuard.WrongViewReason(tiNeutral, tiCode) = '');
  // TIntentGuard.MutatingNameNeedsIntent: the DEBUG self-test oracle. A mutating-prefix
  // tool that declares tiNeutral and is NOT allowlisted must be flagged (True);
  // an allowlisted view-neutral mutator must NOT (False). R5 fix: the 3 package
  // tools are genuinely view-neutral and are now in CNeutralMutators.
  Writeln('-- TIntentGuard.MutatingNameNeedsIntent (intent self-test) --');
  Check('R5: AddPackageToProject is allowlisted (neutral, not flagged)',
    TIntentGuard.MutatingNameNeedsIntent('AddPackageToProject', tiNeutral) = False);
  Check('R5: RemovePackageFromProject is allowlisted',
    TIntentGuard.MutatingNameNeedsIntent('RemovePackageFromProject', tiNeutral) = False);
  Check('R5: AddToLibraryPath is allowlisted',
    TIntentGuard.MutatingNameNeedsIntent('AddToLibraryPath', tiNeutral) = False);
  Check('a real design mutator with no intent is still flagged',
    TIntentGuard.MutatingNameNeedsIntent('AddComponent', tiNeutral) = True);
  Check('a tool that declares an intent is never flagged',
    TIntentGuard.MutatingNameNeedsIntent('AddComponent', tiDesign) = False);
  Check('a read/neutral name is never flagged',
    TIntentGuard.MutatingNameNeedsIntent('GetActiveProject', tiNeutral) = False);
  // R9: the oracle now screens Overwrite/Delete/Rename/Move/Fix; the 7 real tools
  // are view-neutral and allowlisted, but a NEW verb-prefixed tool must be flagged.
  Check('R9: OverwriteFile is screened + allowlisted (not flagged)',
    TIntentGuard.MutatingNameNeedsIntent('OverwriteFile', tiNeutral) = False);
  Check('R9: DeleteUnit allowlisted', TIntentGuard.MutatingNameNeedsIntent('DeleteUnit', tiNeutral) = False);
  Check('R9: RenameUnit allowlisted', TIntentGuard.MutatingNameNeedsIntent('RenameUnit', tiNeutral) = False);
  Check('R9: MoveUnitToFolder allowlisted', TIntentGuard.MutatingNameNeedsIntent('MoveUnitToFolder', tiNeutral) = False);
  Check('R9: FixEncoding allowlisted', TIntentGuard.MutatingNameNeedsIntent('FixEncoding', tiNeutral) = False);
  Check('R9: a NEW Delete* tool with no intent IS now flagged (oracle covers the verb)',
    TIntentGuard.MutatingNameNeedsIntent('DeleteProjectForever', tiNeutral) = True);
  Check('R9: a NEW Overwrite* tool with no intent IS flagged',
    TIntentGuard.MutatingNameNeedsIntent('OverwriteEverything', tiNeutral) = True);
  // Debug family: breakpoints + current-thread selection mutate DEBUGGER
  // state, not the Design/Code view - allowlisted so a DEBUG-build
  // RegisterTool does not raise on them.
  Check('debug: SetBreakpoint allowlisted (view-neutral)',
    TIntentGuard.MutatingNameNeedsIntent('SetBreakpoint', tiNeutral) = False);
  Check('debug: RemoveBreakpoint allowlisted',
    TIntentGuard.MutatingNameNeedsIntent('RemoveBreakpoint', tiNeutral) = False);
  Check('debug: SetCurrentThread allowlisted',
    TIntentGuard.MutatingNameNeedsIntent('SetCurrentThread', tiNeutral) = False);
  Check('debug: SetTracepoint allowlisted (view-neutral, Set-prefixed)',
    TIntentGuard.MutatingNameNeedsIntent('SetTracepoint', tiNeutral) = False);
  Check('debug: RunToLine never screened (no mutating prefix)',
    TIntentGuard.MutatingNameNeedsIntent('RunToLine', tiNeutral) = False);
  Check('debug: GetExceptionInfo never screened (read name)',
    TIntentGuard.MutatingNameNeedsIntent('GetExceptionInfo', tiNeutral) = False);
end;

procedure Test_UsesPolicy;
var
  LNew: TArray<string>;
  LMerged, LDropped: Boolean;
begin
  Writeln('-- MergeUsesUnit / RemoveUsesUnit (review-coverage pure core) --');
  Check('add new unit merges',
    TFormUsesWritePolicy.MergeUsesUnit(['System.Classes', 'Vcl.Forms'], 'Vcl.Imaging.pngimage', LNew, LMerged)
    and LMerged and (Length(LNew) = 3));
  Check('add existing unit is a no-op (no dup)',
    TFormUsesWritePolicy.MergeUsesUnit(['System.Classes', 'Vcl.Forms'], 'Vcl.Forms', LNew, LMerged)
    and not LMerged);
  Check('remove present unit drops it',
    TFormUsesWritePolicy.RemoveUsesUnit(['System.Classes', 'Vcl.Forms'], 'Vcl.Forms', LNew, LDropped)
    and LDropped and (Length(LNew) = 1));
  Check('remove absent unit is a no-op',
    TFormUsesWritePolicy.RemoveUsesUnit(['System.Classes'], 'Vcl.Forms', LNew, LDropped)
    and not LDropped);
end;

procedure Test_ChangedSpan;
const
  // A real "add a uses clause in the implementation" insertion (the calha case).
  COldUses = 'implementation'#13#10#13#10'{$R *.dfm}'#13#10#13#10'end.'#13#10;
  CNewUses = 'implementation'#13#10#13#10'uses'#13#10'  Vcl.Imaging.pngimage;'#13#10 +
             #13#10'{$R *.dfm}'#13#10#13#10'end.'#13#10;
var
  LOldSpan, LNewSpan: string;
  LOk: Boolean;
begin
  Writeln('-- TReviewGate.ChangedSpan (insertion-anchor fix) --');

  // PURE INSERTION: must localize (NOT fall back to whole-buffer) => Result True,
  // old span is the small anchor (not the whole old text), new span carries the insert.
  LOk := TReviewGate.ChangedSpan(COldUses, CNewUses, LOldSpan, LNewSpan);
  Check('pure insertion is localized (Result=True)', LOk);
  Check('pure insertion old span is SMALL (not whole buffer)',
    Length(LOldSpan) < Length(COldUses));
  Check('pure insertion old span anchors on a real line',
    Pos('{$R *.dfm}', LOldSpan) > 0);
  Check('pure insertion new span carries the inserted uses',
    (Pos('uses', LNewSpan) > 0) and (Pos('pngimage', LNewSpan) > 0));

  // REPLACEMENT (non-regression): localized, old/new spans are the changed lines.
  LOk := TReviewGate.ChangedSpan('  X := 1;'#13#10, '  X := 2;'#13#10, LOldSpan, LNewSpan);
  Check('replacement still localizes (Result=True)', LOk);
  Check('replacement old span has the old line', Pos('X := 1', LOldSpan) > 0);
  Check('replacement new span has the new line', Pos('X := 2', LNewSpan) > 0);

  // Identical content => not a change.
  Check('identical content => Result=False',
    not TReviewGate.ChangedSpan('abc'#13#10, 'abc'#13#10, LOldSpan, LNewSpan));
end;

procedure Test_V2DanglingHandler;
const
  // A real form .dfm: 2 wired events + a literal property + an "On"+lowercase decoy.
  CDfm =
    'object MainForm: TMainForm'#13#10 +
    '  Caption = ''Test'''#13#10 +
    '  OnlyTest = True'#13#10 +                 // "On"+lowercase => NOT an event wire
    '  object btnTest: TButton'#13#10 +
    '    OnClick = btnTestClick'#13#10 +
    '  end'#13#10 +
    '  object edtName: TEdit'#13#10 +
    '    OnChange = edtNameChange'#13#10 +
    '  end'#13#10 +
    'end'#13#10;
  // A .pas that declares + implements ONLY btnTestClick (edtNameChange is missing).
  CPasOne =
    'type'#13#10 +
    '  TMainForm = class(TForm)'#13#10 +
    '    btnTest: TButton;'#13#10 +
    '    procedure btnTestClick(Sender: TObject);'#13#10 +
    '  end;'#13#10 +
    'implementation'#13#10 +
    'procedure TMainForm.btnTestClick(Sender: TObject);'#13#10 +
    'begin'#13#10'end;'#13#10;
  CPasBoth = CPasOne +
    'procedure TMainForm.edtNameChange(Sender: TObject);'#13#10'begin'#13#10'end;'#13#10;
var
  LEvents: TArray<string>;
begin
  Writeln('-- V2: ExtractWiredEvents / HasHandlerMethod / DanglingReason --');
  LEvents := TFlowGuide.ExtractWiredEvents(CDfm);
  Check('extracts exactly 2 real events (literal + On-lowercase ignored)',
    Length(LEvents) = 2);
  Check('extracts btnTestClick', (Length(LEvents) >= 1) and (LEvents[0] = 'btnTestClick'));
  Check('extracts edtNameChange', (Length(LEvents) >= 2) and (LEvents[1] = 'edtNameChange'));

  Check('handler present in .pas => found',
    TFlowGuide.HasHandlerMethod(CPasOne, 'btnTestClick'));
  Check('handler absent in .pas => not found',
    not TFlowGuide.HasHandlerMethod(CPasOne, 'edtNameChange'));
  Check('whole-word: btnTestClick not matched inside btnTestClickX',
    not TFlowGuide.HasHandlerMethod('procedure btnTestClickX(Sender: TObject);', 'btnTestClick'));

  Check('dangling handler => reason non-empty',
    TFlowGuide.DanglingHandlerReason(CDfm, CPasOne) <> '');
  Check('dangling reason names the missing handler',
    Pos('edtNameChange', TFlowGuide.DanglingHandlerReason(CDfm, CPasOne)) > 0);
  Check('dangling reason never says SaveAllFiles',
    Pos('SaveAllFiles', TFlowGuide.DanglingHandlerReason(CDfm, CPasOne)) = 0);
  Check('all handlers present => empty reason',
    TFlowGuide.DanglingHandlerReason(CDfm, CPasBoth) = '');
end;

procedure Test_PasDfmDesyncGuard;
const
  // A form DFM the bulk-writer shape produces: nested containers + an inline frame
  // whose inherited child must NOT be demanded from THIS unit's class.
  CDfm =
    'object MainForm: TMainForm'#13#10 +
    '  Caption = ''Test'''#13#10 +
    '  object pnlCard: TPanel'#13#10 +
    '    object edtEmail: TEdit'#13#10 +
    '      Text = ''object decoy: TDecoy'''#13#10 +  // string value must not parse as a block
    '    end'#13#10 +
    '  end'#13#10 +
    '  inline frmHeader: THeaderFrame'#13#10 +
    '    inherited lblTitle: TLabel'#13#10 +
    '    end'#13#10 +
    '  end'#13#10 +
    'end'#13#10;
  // The class declares BOTH real components (the frame inner is the frame's own).
  CPasAll =
    'type'#13#10 +
    '  TMainForm = class(TForm)'#13#10 +
    '    pnlCard: TPanel;'#13#10 +
    '    edtEmail: TEdit;'#13#10 +
    '  end;'#13#10;
  // The class the failed live-test produced: edtEmail was never declared.
  CPasMissing =
    'type'#13#10 +
    '  TMainForm = class(TForm)'#13#10 +
    '    pnlCard: TPanel;'#13#10 +
    '  end;'#13#10;
var
  LComps: TArray<string>;
begin
  Writeln('-- PAS<->DFM desync guard (SetDFMContent / SetEditorFullContent) --');
  LComps := TFlowGuide.ExtractDfmComponents(CDfm);
  Check('extracts exactly the 2 object components (root/inline/inherited skipped)',
    Length(LComps) = 2);
  Check('extracts pnlCard', (Length(LComps) >= 1) and (LComps[0] = 'pnlCard'));
  Check('extracts nested edtEmail', (Length(LComps) >= 2) and (LComps[1] = 'edtEmail'));
  Check('empty dfm => no components', Length(TFlowGuide.ExtractDfmComponents('')) = 0);

  // SetDFMContent direction: new DFM vs the form class source.
  Check('all components declared => empty reason',
    TFlowGuide.DfmUndeclaredComponentsReason(CDfm, CPasAll) = '');
  Check('undeclared component => refusal', TFlowGuide.DfmUndeclaredComponentsReason(CDfm, CPasMissing) <> '');
  Check('refusal carries the reason code',
    Pos(MCP_REASON_PAS_DFM_DESYNC, TFlowGuide.DfmUndeclaredComponentsReason(CDfm, CPasMissing)) > 0);
  Check('refusal names the undeclared component',
    Pos('edtEmail', TFlowGuide.DfmUndeclaredComponentsReason(CDfm, CPasMissing)) > 0);
  Check('refusal does not blame the declared one',
    Pos('pnlCard', TFlowGuide.DfmUndeclaredComponentsReason(CDfm, CPasMissing)) = 0);
  Check('refusal steers to AddComponent',
    Pos('AddComponent', TFlowGuide.DfmUndeclaredComponentsReason(CDfm, CPasMissing)) > 0);
  Check('frame inner (lblTitle) never demanded',
    Pos('lblTitle', TFlowGuide.DfmUndeclaredComponentsReason(CDfm, CPasMissing)) = 0);

  // SetEditorFullContent direction: live DFM vs the NEW source.
  Check('source keeps all fields => empty reason',
    TFlowGuide.SourceDropsComponentsReason(CDfm, CPasAll) = '');
  Check('source drops a field => refusal', TFlowGuide.SourceDropsComponentsReason(CDfm, CPasMissing) <> '');
  Check('drop refusal carries the reason code',
    Pos(MCP_REASON_PAS_DFM_DESYNC, TFlowGuide.SourceDropsComponentsReason(CDfm, CPasMissing)) > 0);
  Check('drop refusal names the dropped field',
    Pos('edtEmail', TFlowGuide.SourceDropsComponentsReason(CDfm, CPasMissing)) > 0);
  Check('drop refusal steers to RemoveComponent',
    Pos('RemoveComponent', TFlowGuide.SourceDropsComponentsReason(CDfm, CPasMissing)) > 0);
  Check('a formless write is never refused (empty dfm)',
    TFlowGuide.SourceDropsComponentsReason('', CPasMissing) = '');
end;

procedure Test_CodeBuildsUiGuard;
const
  // (1) The RULE #1 abuse: a form that BUILDS its UI in FormCreate with standard
  // LCL controls (created + parented in code). This MUST be refused.
  CFormBuildsUi =
    'unit Unit1;'#13#10 +
    'interface'#13#10 +
    'type'#13#10 +
    '  TForm1 = class(TForm)'#13#10 +
    '    procedure FormCreate(Sender: TObject);'#13#10 +
    '  private'#13#10 +
    '    FEdit: TEdit;'#13#10 +
    '  end;'#13#10 +
    'implementation'#13#10 +
    'procedure TForm1.FormCreate(Sender: TObject);'#13#10 +
    'begin'#13#10 +
    '  FEdit := TEdit.Create(Self);'#13#10 +
    '  FEdit.Parent := Self;'#13#10 +
    'end;'#13#10 +
    'end.'#13#10;
  // (2) The legitimate custom-painted mockup (the shape of the agent''s real
  // unit1.pas): custom controls declared locally; the internal TEdit is composed
  // INSIDE a TCustomControl''s own method. This MUST be permitted.
  CCustomControls =
    'unit Unit1;'#13#10 +
    'interface'#13#10 +
    'type'#13#10 +
    '  TIconButton = class(TCustomControl)'#13#10 +
    '  protected'#13#10 +
    '    procedure Paint; override;'#13#10 +
    '  end;'#13#10 +
    '  TFieldBox = class(TCustomControl)'#13#10 +
    '  private'#13#10 +
    '    FEdit: TEdit;'#13#10 +
    '  public'#13#10 +
    '    constructor Create(AOwner: TComponent); override;'#13#10 +
    '  end;'#13#10 +
    '  TForm1 = class(TForm)'#13#10 +
    '    procedure FormCreate(Sender: TObject);'#13#10 +
    '  private'#13#10 +
    '    FBox: TFieldBox;'#13#10 +
    '    FBtn: TIconButton;'#13#10 +
    '  end;'#13#10 +
    'implementation'#13#10 +
    'constructor TFieldBox.Create(AOwner: TComponent);'#13#10 +
    'begin'#13#10 +
    '  inherited Create(AOwner);'#13#10 +
    '  FEdit := TEdit.Create(Self);'#13#10 +
    '  FEdit.Parent := Self;'#13#10 +   // composing a custom control''s internals: OK
    'end;'#13#10 +
    'procedure TIconButton.Paint;'#13#10 +
    'begin'#13#10 +
    'end;'#13#10 +
    'procedure TForm1.FormCreate(Sender: TObject);'#13#10 +
    'begin'#13#10 +
    '  FBox := TFieldBox.Create(Self);'#13#10 +   // custom control (local): OK
    '  FBox.Parent := Self;'#13#10 +
    '  FBtn := TIconButton.Create(Self);'#13#10 +
    '  FBtn.Parent := Self;'#13#10 +
    'end;'#13#10 +
    'end.'#13#10;
  // (3) A legitimate runtime-logic rewrite with NO control construction at all.
  CRuntimeLogic =
    'unit Unit1;'#13#10 +
    'implementation'#13#10 +
    'procedure TForm1.Button1Click(Sender: TObject);'#13#10 +
    'var LList: TStringList;'#13#10 +
    'begin'#13#10 +
    '  LList := TStringList.Create;'#13#10 +
    '  try LList.Add(''x''); finally LList.Free; end;'#13#10 +
    'end;'#13#10 +
    'end.'#13#10;
  // (4) A control created but NEVER parented (e.g. a dialog owned elsewhere):
  // the create+parent pair is the signature; a lone create does not fire.
  CCreateNoParent =
    'procedure TForm1.FormCreate(Sender: TObject);'#13#10 +
    'begin'#13#10 +
    '  FMemo := TMemo.Create(Self);'#13#10 +
    'end;'#13#10;
  // (5) A private field declaration alone is not a construction.
  CFieldOnly =
    'type TForm1 = class(TForm) private FEdit: TEdit; end;'#13#10;
begin
  Writeln('-- code-builds-ui guard (SourceBuildsStandardControlsInCodeReason) --');
  // (1) HARD-BLOCK the standard-control-in-code build.
  Check('form building UI in code => refusal',
    TFlowGuide.SourceBuildsStandardControlsInCodeReason(CFormBuildsUi) <> '');
  Check('refusal carries the reason code',
    Pos(MCP_REASON_CODE_BUILDS_UI,
      TFlowGuide.SourceBuildsStandardControlsInCodeReason(CFormBuildsUi)) > 0);
  Check('refusal names the offending control type',
    Pos('TEdit', TFlowGuide.SourceBuildsStandardControlsInCodeReason(CFormBuildsUi)) > 0);
  Check('refusal steers to the Designer flow (AddComponent)',
    Pos('AddComponent', TFlowGuide.SourceBuildsStandardControlsInCodeReason(CFormBuildsUi)) > 0);
  // (2) PERMIT the genuinely-custom mockup (the documented unit1.pas verdict).
  Check('custom-painted controls + composed internals => permitted (no reason)',
    TFlowGuide.SourceBuildsStandardControlsInCodeReason(CCustomControls) = '');
  // (3) PERMIT pure runtime logic.
  Check('runtime logic with no control construction => permitted',
    TFlowGuide.SourceBuildsStandardControlsInCodeReason(CRuntimeLogic) = '');
  // (4) create-without-parent is not the abuse signature.
  Check('a create with no .Parent => permitted',
    TFlowGuide.SourceBuildsStandardControlsInCodeReason(CCreateNoParent) = '');
  // (5) a field declaration alone is not a construction.
  Check('a bare field declaration => permitted',
    TFlowGuide.SourceBuildsStandardControlsInCodeReason(CFieldOnly) = '');
  // (6) empty source never fires.
  Check('empty source => permitted',
    TFlowGuide.SourceBuildsStandardControlsInCodeReason('') = '');
  // (7) inline create+parent on one line still fires.
  Check('inline TPanel.Create(Self).Parent := X in a form => refusal',
    TFlowGuide.SourceBuildsStandardControlsInCodeReason(
      'procedure TForm1.FormCreate(Sender: TObject);'#13#10 +
      'begin'#13#10 +
      '  TPanel.Create(Self).Parent := Self;'#13#10 +
      'end;'#13#10) <> '');
  // (8) a standard type NAME that is shadowed by a local declaration is trusted as
  // local (not blocklisted) — the local decl wins.
  Check('locally-declared type shadowing a standard name => permitted',
    TFlowGuide.SourceBuildsStandardControlsInCodeReason(
      'type TPanel = class(TCustomControl) end;'#13#10 +
      'procedure TForm1.FormCreate(Sender: TObject);'#13#10 +
      'begin'#13#10 +
      '  FP := TPanel.Create(Self);'#13#10 +
      '  FP.Parent := Self;'#13#10 +
      'end;'#13#10) = '');
end;

procedure Test_Utf8SafeLen;
var
  LB: TBytes;
begin
  Writeln('-- TMCPUtf8Utils.SafeLen (R1: UTF-8 boundary truncation) --');
  LB := TBytes.Create($61, $62, $63, $C3, $A7); // 'abc' + 'ç' (C3 A7)
  Check('cut mid 2-byte char recedes to boundary (4 -> 3)',
    TMCPUtf8Utils.SafeLen(LB, 0, 4) = 3);
  Check('cut right after a full char keeps it (5 -> 5)',
    TMCPUtf8Utils.SafeLen(LB, 0, 5) = 5);
  Check('cut on an ASCII boundary is unchanged (3 -> 3)',
    TMCPUtf8Utils.SafeLen(LB, 0, 3) = 3);
  Check('budget beyond buffer clamps to length',
    TMCPUtf8Utils.SafeLen(LB, 0, 100) = 5);
  Check('GetString on the safe length never raises (mid-char)',
    TEncoding.UTF8.GetString(LB, 0, TMCPUtf8Utils.SafeLen(LB, 0, 4)) = 'abc');
  LB := TBytes.Create($E2, $82, $AC); // 3-byte euro U+20AC
  Check('3-byte char cut at 1 recedes to 0', TMCPUtf8Utils.SafeLen(LB, 0, 1) = 0);
  Check('3-byte char cut at 2 recedes to 0', TMCPUtf8Utils.SafeLen(LB, 0, 2) = 0);
  Check('3-byte char whole kept (3)', TMCPUtf8Utils.SafeLen(LB, 0, 3) = 3);
  LB := TBytes.Create($61, $C3, $A7, $62); // a ç b — paging from a boundary offset
  Check('offset paging: split 2-byte from offset recedes to 0',
    TMCPUtf8Utils.SafeLen(LB, 1, 1) = 0);
  Check('offset paging: full char from a boundary offset kept',
    TMCPUtf8Utils.SafeLen(LB, 1, 2) = 2);
end;

procedure Test_IsInterpreter;
begin
  Writeln('-- TMCPProcessGuard.IsInterpreterExe (R11: interpreter awareness) --');
  Check('powershell => True', TMCPProcessGuard.IsInterpreterExe('powershell'));
  Check('powershell.exe => True', TMCPProcessGuard.IsInterpreterExe('powershell.exe'));
  Check('full path cmd.exe => True (path stripped)',
    TMCPProcessGuard.IsInterpreterExe('C:\Windows\System32\cmd.exe'));
  Check('case-insensitive PowerShell.EXE => True',
    TMCPProcessGuard.IsInterpreterExe('PowerShell.EXE'));
  Check('python3 => True', TMCPProcessGuard.IsInterpreterExe('python3'));
  Check('a normal tool (git) => False', not TMCPProcessGuard.IsInterpreterExe('git'));
  Check('a normal tool (msbuild) => False', not TMCPProcessGuard.IsInterpreterExe('msbuild.exe'));
  Check('empty => False', not TMCPProcessGuard.IsInterpreterExe(''));
end;

procedure Test_OllamaCore;
var
  LReq: string;
  LChunk: TOllamaChunk;
  LBuffer: string;
  LLines: TArray<string>;
  LModels: TArray<string>;
begin
  Writeln('-- Ollama provider pure core (request/stream/tags) --');

  // Endpoint normalization: trailing slash tolerated, blank => default base.
  Check('chat endpoint from plain base',
    OllamaChatEndpoint('http://localhost:11434') = 'http://localhost:11434/api/chat');
  Check('chat endpoint strips trailing slash',
    OllamaChatEndpoint('http://box:11434/') = 'http://box:11434/api/chat');
  Check('blank base falls back to default',
    OllamaTagsEndpoint('') = COllamaDefaultBaseUrl + '/api/tags');
  Check('scheme-less host gets http:// prepended',
    OllamaChatEndpoint('localhost:11434') = 'http://localhost:11434/api/chat');
  Check('scheme-less host with trailing slash normalizes',
    OllamaTagsEndpoint('localhost:11434/') = 'http://localhost:11434/api/tags');

  // Request body: model + stream + ordered history; options only when set.
  LReq := OllamaBuildChatRequest('llama3:latest',
    [TOllamaMessage.New('system', 'be brief'),
     TOllamaMessage.New('user', 'hi')], True);
  Check('request carries the model', Pos('"model":"llama3:latest"', LReq) > 0);
  Check('request carries stream=true', Pos('"stream":true', LReq) > 0);
  Check('request has no options when none set', Pos('"options"', LReq) = 0);
  Check('request keeps history order',
    Pos('be brief', LReq) < Pos('"content":"hi"', LReq));
  LReq := OllamaBuildChatRequest('m', [], False, 0.2, 512);
  Check('temperature lands in options', Pos('"temperature":0.2', LReq) > 0);
  Check('max tokens lands as num_predict', Pos('"num_predict":512', LReq) > 0);
  Check('stream=false emitted', Pos('"stream":false', LReq) > 0);

  // Stream chunk parsing: delta, terminal line with counters, error, garbage.
  Check('delta chunk parses',
    OllamaParseChunk('{"message":{"content":"Hel"},"done":false}', LChunk)
    and (LChunk.Content = 'Hel') and not LChunk.Done);
  Check('terminal chunk carries counters',
    OllamaParseChunk('{"message":{"content":""},"done":true,' +
      '"prompt_eval_count":7,"eval_count":42}', LChunk)
    and LChunk.Done and (LChunk.PromptTokens = 7)
    and (LChunk.CompletionTokens = 42));
  Check('error chunk surfaces the message and terminates',
    OllamaParseChunk('{"error":"model not found"}', LChunk)
    and (LChunk.Error = 'model not found') and LChunk.Done);
  Check('non-JSON line rejected', not OllamaParseChunk('data: ping', LChunk));

  // NDJSON buffer split: complete lines out, partial tail stays.
  LBuffer := '{"a":1}'#10'{"b":2}'#13#10'{"par';
  LLines := OllamaSplitBufferLines(LBuffer);
  Check('two complete lines extracted', Length(LLines) = 2);
  Check('CR stripped from CRLF line',
    (Length(LLines) = 2) and (LLines[1] = '{"b":2}'));
  Check('partial tail preserved in buffer', LBuffer = '{"par');

  // /api/tags parsing: names collected + sorted; malformed => empty.
  LModels := OllamaParseTagsModels(
    '{"models":[{"name":"qwen2.5-coder:7b"},{"name":"llama3:latest"}]}');
  Check('tags parsed (2 models)', Length(LModels) = 2);
  Check('tags sorted case-insensitively',
    (Length(LModels) = 2) and (LModels[0] = 'llama3:latest'));
  Check('malformed tags => empty array',
    Length(OllamaParseTagsModels('not json')) = 0);
end;

procedure Test_OllamaUtf8Decoder;
var
  LDecoder: TOllamaUtf8StreamDecoder;
  LOut: string;
begin
  Writeln('-- Ollama streamed UTF-8 decoder (split multibyte chars) --');
  LDecoder := TOllamaUtf8StreamDecoder.Create;
  try
    // ASCII passes straight through.
    Check('ascii passthrough', LDecoder.Decode(TBytes.Create($68, $69)) = 'hi');

    // 2-byte char split across two reads: first call holds the lead byte.
    Check('split 2-byte: lead alone yields nothing',
      LDecoder.Decode(TBytes.Create($C3)) = '');
    Check('split 2-byte: continuation completes the char',
      LDecoder.Decode(TBytes.Create($A7)) =
      TEncoding.UTF8.GetString(TBytes.Create($C3, $A7)));

    // Mixed chunk: ASCII decodes now, the trailing lead byte is carried.
    Check('mixed chunk decodes ascii and carries the tail',
      LDecoder.Decode(TBytes.Create($61, $C3)) = 'a');
    Check('carried tail completes on the next chunk',
      LDecoder.Decode(TBytes.Create($A7)) =
      TEncoding.UTF8.GetString(TBytes.Create($C3, $A7)));

    // 4-byte emoji split 2+2: nothing until the sequence is whole.
    Check('split 4-byte: first half yields nothing',
      LDecoder.Decode(TBytes.Create($F0, $9F)) = '');
    LOut := LDecoder.Decode(TBytes.Create($98, $80));
    Check('split 4-byte: completed char is a surrogate pair',
      (Length(LOut) = 2) and
      (LOut = TEncoding.UTF8.GetString(TBytes.Create($F0, $9F, $98, $80))));

    // Empty chunk is a no-op.
    Check('empty chunk yields nothing', LDecoder.Decode(nil) = '');
  finally
    LDecoder.Free;
  end;
end;

function _ArgsHave(const AArgs: TArray<string>; const AFlag: string): Boolean;
var
  S: string;
begin
  Result := False;
  for S in AArgs do
    if S = AFlag then
      Exit(True);
end;

// Whole-list equality: used to prove a setting does NOT change a driver's args.
function _ArgsEqual(const A, B: TArray<string>): Boolean;
var
  I: Integer;
begin
  Result := Length(A) = Length(B);
  if not Result then
    Exit;
  for I := 0 to High(A) do
    if A[I] <> B[I] then
      Exit(False);
end;

function _ArgsHavePair(const AArgs: TArray<string>;
  const AFlag, AValue: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(AArgs) - 1 do
    if (AArgs[I] = AFlag) and (AArgs[I + 1] = AValue) then
      Exit(True);
end;

procedure Test_OllamaExecutorKind;
var
  LProfile: IExecutorProfile;
  LCtx: TProviderDispatchContext;
  LArgs: TArray<string>;
begin
  Writeln('-- ekOllama registry round-trip + profile contract --');
  Check('parse ollama token', TProviderRegistry.ParseExecutorKind('ollama') = ekOllama);
  Check('parse is case-insensitive', TProviderRegistry.ParseExecutorKind('OLLAMA') = ekOllama);
  Check('token round-trips', TProviderRegistry.ExecutorKindToString(ekOllama) = 'ollama');
  Check('display name approved by maintainer',
    TProviderRegistry.ExecutorKindDisplayName(ekOllama) = 'Local models (Ollama)');
  Check('unknown token still defaults to claude',
    TProviderRegistry.ParseExecutorKind('mystery') = ekClaude);

  LProfile := TProviderRegistry.ResolveExecutorProfile(ekOllama);
  Check('registry resolves the ollama profile', LProfile.Kind = ekOllama);
  // Phase D: ekOllama is a REAL CLI profile now (AefosAgent.exe + native MCP).
  Check('ships the agent CLI', LProfile.BinaryName = 'AefosAgent.exe');
  Check('MCP supported (native pipe)', LProfile.McpSupport = msSupported);
  Check('continuity is captured (the CLI mints the id)',
    LProfile.SessionSupport = ssCaptured);

  // Agent mode: model + endpoint + the pipe the chat host serves + permission.
  LCtx := Default(TProviderDispatchContext);
  LCtx.Model := 'qwen2.5-coder:7b';
  LCtx.Endpoint := 'http://box:11434';
  LCtx.McpSession := 'plugin';
  LCtx.AgentMode := True;
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('agent args carry --model',
    (LArgs[0] = '--model') and (LArgs[1] = 'qwen2.5-coder:7b'));
  Check('agent args carry --endpoint',
    _ArgsHavePair(LArgs, '--endpoint', 'http://box:11434'));
  Check('agent args wire the aefos-mcp-plugin pipe',
    _ArgsHavePair(LArgs, '--mcp-pipe', 'aefos-mcp-plugin'));
  Check('agent args set a permission mode',
    _ArgsHavePair(LArgs, '--permission-mode', 'auto-edits'));

  // Chat mode: NO pipe (conversation-only), but endpoint still flows.
  LCtx.AgentMode := False;
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('chat mode omits the mcp pipe', not _ArgsHave(LArgs, '--mcp-pipe'));
  Check('chat mode keeps --endpoint',
    _ArgsHavePair(LArgs, '--endpoint', 'http://box:11434'));

  // No model / no endpoint => those flags simply absent.
  LCtx := Default(TProviderDispatchContext);
  LCtx.AgentMode := False;
  Check('no model, no endpoint => no args',
    Length(LProfile.BuildDispatchArgs(LCtx)) = 0);
  Check('replication root is global (never the project)',
    Pos('.aefos', LProfile.ResolveReplicationRoot('C:\proj')) > 0);
end;

// The regression this file did NOT have on 2026-08-03, which is exactly why the
// defect shipped: only Claude carried conversation continuity, so on every other
// executor each turn was a fresh stateless process while the chat panel kept
// rendering the whole conversation -- the chat looked continuous and the model
// had amnesia. The FIRST check below is the load-bearing one: a driver may
// choose its dialect, but "no continuity at all" is not a dialect.
procedure Test_SessionContinuityEveryExecutor;
var
  LKind: TExecutorKind;
  LProfile: IExecutorProfile;
  LCtx: TProviderDispatchContext;
  LArgs: TArray<string>;
  LId: string;
  LSandboxAt: Integer;
  LMcpAt: Integer;
  LSessionAt: Integer;
  I: Integer;
begin
  Writeln('-- conversation continuity: EVERY executor, not just Claude --');
  for LKind := Low(TExecutorKind) to High(TExecutorKind) do
  begin
    LProfile := TProviderRegistry.ResolveExecutorProfile(LKind);
    Check('continuity declared for ' +
      TProviderRegistry.ExecutorKindToString(LKind),
      LProfile.SessionSupport <> ssNone);
  end;

  // --- Claude: --session-id on turn 1, --resume after -------------------------
  LProfile := TProviderRegistry.ResolveExecutorProfile(ekClaude);
  LCtx := Default(TProviderDispatchContext);
  LCtx.SessionId := 'sid-claude';
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('claude turn 1 opens the session',
    _ArgsHavePair(LArgs, '--session-id', 'sid-claude'));
  LCtx.SessionStarted := True;
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('claude turn 2 resumes it',
    _ArgsHavePair(LArgs, '--resume', 'sid-claude'));

  // --- Tool permissions: ONE setting, honoured where the CLI has a lever -----
  //
  // The complaint that started this: the allowlist was hard-coded AND existed
  // only in the Claude driver, so a legitimate agent setup could not write a
  // file -- and the product's security posture silently differed per vendor.
  LProfile := TProviderRegistry.ResolveExecutorProfile(ekClaude);
  LCtx := Default(TProviderDispatchContext);
  LCtx.AgentMode := True;
  LCtx.SessionId := 'sid';
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('default: reading is allowed',
    _ArgsHave(LArgs, 'Read') and _ArgsHave(LArgs, 'Grep'));
  Check('default: the CLI may NOT write -- mutation goes through our MCP tools, '
    + 'which is where the consent modal is',
    (not _ArgsHave(LArgs, 'Write')) and (not _ArgsHave(LArgs, 'Edit')) and
    (not _ArgsHave(LArgs, 'Bash')));
  LCtx.AllowNativeTools := True;
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('turned on: the CLI gets its own file and shell tools',
    _ArgsHave(LArgs, 'Write') and _ArgsHave(LArgs, 'Edit') and
    _ArgsHave(LArgs, 'Bash'));
  Check('turned on: our MCP server is still pre-authorised',
    _ArgsHave(LArgs, 'mcp__aefos'));
  Check('turned on: --allowedTools is still not the LAST flag (it is variadic; '
    + 'last, it would swallow the prompt)',
    LArgs[High(LArgs)] <> '--allowedTools');
  // The other three have no per-tool lever in non-interactive mode, so the
  // setting must not silently change their args -- that would be the same
  // vendor-specific behaviour wearing a checkbox.
  LCtx := Default(TProviderDispatchContext);
  LCtx.AgentMode := True;
  LCtx.SessionId := 'sid';
  for LKind in [ekCodex, ekCopilot, ekGemini] do
  begin
    LProfile := TProviderRegistry.ResolveExecutorProfile(LKind);
    LCtx.AllowNativeTools := False;
    LArgs := LProfile.BuildDispatchArgs(LCtx);
    LCtx.AllowNativeTools := True;
    Check('the setting does not alter ' +
      TProviderRegistry.ExecutorKindToString(LKind) + ' (it has no lever)',
      _ArgsEqual(LArgs, LProfile.BuildDispatchArgs(LCtx)));
  end;

  // --- Copilot: ONE flag, `=` form, both turns --------------------------------
  LProfile := TProviderRegistry.ResolveExecutorProfile(ekCopilot);
  LCtx := Default(TProviderDispatchContext);
  LCtx.SessionId := 'sid-copilot';
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('copilot turn 1 carries --session-id=<id>',
    _ArgsHave(LArgs, '--session-id=sid-copilot'));
  LCtx.SessionStarted := True;
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('copilot turn 2 carries the SAME flag (create-or-resume)',
    _ArgsHave(LArgs, '--session-id=sid-copilot'));

  // --- Gemini: pair, and it MUST precede the variadic MCP flag ---------------
  LProfile := TProviderRegistry.ResolveExecutorProfile(ekGemini);
  LCtx := Default(TProviderDispatchContext);
  LCtx.SessionId := 'sid-gemini';
  LCtx.AgentMode := True;
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('gemini turn 1 opens the session',
    _ArgsHavePair(LArgs, '--session-id', 'sid-gemini'));
  LSessionAt := -1;
  LMcpAt := -1;
  for I := 0 to High(LArgs) do
  begin
    if LArgs[I] = '--session-id' then
      LSessionAt := I;
    if LArgs[I] = '--allowed-mcp-server-names' then
      LMcpAt := I;
  end;
  // Ordering is not cosmetics: --allowed-mcp-server-names is VARIADIC and only
  // stops at -p, so a session flag placed after it is swallowed as two more
  // server names and continuity dies SILENTLY.
  Check('gemini session flag precedes the variadic mcp flag',
    (LSessionAt >= 0) and (LMcpAt >= 0) and (LSessionAt < LMcpAt));
  LCtx.SessionStarted := True;
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('gemini turn 2 resumes it',
    _ArgsHavePair(LArgs, '--resume', 'sid-gemini'));

  // --- Codex: exec -> exec resume, and the sandbox lift changes SPELLING ------
  LProfile := TProviderRegistry.ResolveExecutorProfile(ekCodex);
  LCtx := Default(TProviderDispatchContext);
  LCtx.AgentMode := True;
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('codex turn 1 is a plain exec',
    (Length(LArgs) > 1) and (LArgs[0] = 'exec') and (LArgs[1] <> 'resume'));
  Check('codex turn 1 lifts the sandbox with --sandbox',
    _ArgsHavePair(LArgs, '--sandbox', 'danger-full-access'));
  LCtx.SessionId := 'sid-codex';
  LCtx.SessionStarted := True;
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('codex turn 2 resumes by id',
    (Length(LArgs) > 2) and (LArgs[0] = 'exec') and (LArgs[1] = 'resume') and
    (LArgs[2] = 'sid-codex'));
  // `exec resume` does NOT expose --sandbox at all; passing it would abort the
  // turn. The -c TOML override is the accepted (and honoured) equivalent.
  LSandboxAt := -1;
  for I := 0 to High(LArgs) do
    if LArgs[I] = '--sandbox' then
      LSandboxAt := I;
  Check('codex resume never passes --sandbox', LSandboxAt = -1);
  Check('codex resume lifts the sandbox via -c instead',
    _ArgsHavePair(LArgs, '-c', 'sandbox_mode="danger-full-access"'));

  // --- Ollama (the Aefos agent CLI): --resume only once an id EXISTS ----------
  LProfile := TProviderRegistry.ResolveExecutorProfile(ekOllama);
  LCtx := Default(TProviderDispatchContext);
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  // `--resume <unknown-id>` is FATAL there (AefosAgent halts with exit 2), so an
  // un-started conversation must carry no flag at all.
  Check('agent CLI turn 1 sends no --resume', not _ArgsHave(LArgs, '--resume'));
  LCtx.SessionId := 'sid-agent';
  LCtx.SessionStarted := True;
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('agent CLI turn 2 resumes by id',
    _ArgsHavePair(LArgs, '--resume', 'sid-agent'));

  // --- the capture side: real header shapes, not invented ones ----------------
  LProfile := TProviderRegistry.ResolveExecutorProfile(ekCodex);
  Check('codex id scraped from its real header',
    LProfile.TryCaptureSessionId(
      'OpenAI Codex v0.144.4'#13#10'--------'#13#10 +
      'model: gpt-5.6-sol'#13#10 +
      'session id: 019fc959-ba88-7ce2-9bf7-00f399db3093'#13#10'--------'#13#10,
      LId) and (LId = '019fc959-ba88-7ce2-9bf7-00f399db3093'));
  // A run the model-fallback self-heal re-dispatched carries TWO headers; the
  // conversation to resume is the LAST one.
  Check('codex capture keeps the LAST header',
    LProfile.TryCaptureSessionId(
      'session id: 11111111-1111-1111-1111-111111111111'#13#10 +
      'session id: 22222222-2222-2222-2222-222222222222'#13#10, LId) and
    (LId = '22222222-2222-2222-2222-222222222222'));
  Check('codex capture fails honestly when the marker is absent',
    not LProfile.TryCaptureSessionId('no header here at all', LId));
  Check('a pinned driver never claims a captured id',
    not TProviderRegistry.ResolveExecutorProfile(ekClaude)
      .TryCaptureSessionId('session id: 019fc959-ba88', LId));

  LProfile := TProviderRegistry.ResolveExecutorProfile(ekOllama);
  Check('agent CLI id scraped from its stderr line',
    LProfile.TryCaptureSessionId(
      'session: 4a1b2c3d-5e6f-7a8b-9c0d-1e2f3a4b5c6d'#13#10 +
      'note: progress saved'#13#10, LId) and
    (LId = '4a1b2c3d-5e6f-7a8b-9c0d-1e2f3a4b5c6d'));
  // The scan stops at the first non-hex/non-dash char, so the CR never sticks.
  Check('captured id carries no line ending',
    (Pos(#13, LId) = 0) and (Pos(#10, LId) = 0));
end;

// Dispatcher-bridge run state. Globals + a TOP-LEVEL runner on purpose:
// anonymous methods declared inside NESTED procedures cannot capture outer
// locals (E2555), so the closures here touch only globals.
var
  GDispFake: TFakeOllamaTransport;
  GDispFakeIntf: IOllamaTransport;
  GDispHandle: IDispatcherRunHandle;
  GDispSettingsModel: string;
  GDispOut: string;
  GDispError: string;
  GDispExitCode: Integer;
  GDispCompleteCount: Integer;

procedure DispatchRun(const ASettingsModel: string;
  const AScript: TArray<TOllamaChunk>; const AArgs: TArray<string>);
var
  LDispatcher: ICLIDispatcher;
  LReq: TDispatchRequest;
begin
  GDispFake := TFakeOllamaTransport.Create;
  GDispFakeIntf := GDispFake;
  GDispFake.Script := AScript;
  GDispSettingsModel := ASettingsModel;
  GDispOut := '';
  GDispError := '';
  GDispExitCode := -1;
  GDispCompleteCount := 0;
  GDispHandle := nil;
  LDispatcher := TOllamaDispatcher.Create(
    function: TOllamaDispatchSettings
    begin
      Result.BaseUrl := 'http://box:11434';
      Result.Model := GDispSettingsModel;
    end,
    function: IOllamaTransport
    begin
      Result := GDispFakeIntf;
    end);
  LReq := Default(TDispatchRequest);
  LReq.Prompt := 'say pong';
  LReq.Args := AArgs;
  GDispHandle := LDispatcher.Dispatch(LReq,
    procedure(const AChunk: string)
    begin
      GDispOut := GDispOut + AChunk;
    end,
    procedure(const AExitCode: Integer; const ADurationMs: Cardinal)
    begin
      GDispExitCode := AExitCode;
      Inc(GDispCompleteCount);
    end,
    procedure(const AMessage: string)
    begin
      GDispError := AMessage;
    end);
end;

procedure Test_OllamaDispatcher;
begin
  Writeln('-- Ollama dispatcher bridge (ICLIDispatcher over the transport) --');

  // Happy path: deltas stream to output, done completes with exit 0.
  DispatchRun('llama3:latest',
    [MkDelta('Hel'), MkDelta('lo'), MkDone(7, 42)], nil);
  Check('happy: output assembled from deltas', GDispOut = 'Hello');
  Check('happy: completed once with exit 0',
    (GDispCompleteCount = 1) and (GDispExitCode = 0));
  Check('happy: no error', GDispError = '');
  Check('happy: handle not running after done', not GDispHandle.IsRunning);
  Check('happy: body carries the prompt',
    Pos('say pong', GDispFake.LastBody) > 0);
  Check('happy: body carries the settings model',
    Pos('"model":"llama3:latest"', GDispFake.LastBody) > 0);
  Check('happy: stream requested',
    Pos('"stream":true', GDispFake.LastBody) > 0);
  Check('happy: base url reached the transport',
    GDispFake.LastUrl = 'http://box:11434');

  // Args ['--model', X] (what CommandExecutor emits) beats the settings model.
  DispatchRun('llama3:latest', [MkDone(0, 0)],
    TArray<string>.Create('--model', 'qwen2.5-coder:7b'));
  Check('args --model overrides the settings model',
    Pos('"model":"qwen2.5-coder:7b"', GDispFake.LastBody) > 0);

  // No model anywhere: fail fast, never reach the transport.
  DispatchRun('', [MkDone(0, 0)], nil);
  Check('no model: error fired', Pos('No local model', GDispError) > 0);
  Check('no model: never completed', GDispCompleteCount = 0);
  Check('no model: transport never called', GDispFake.LastBody = '');
  Check('no model: handle not running', not GDispHandle.IsRunning);

  // Error chunk: AOnError, no completion after.
  DispatchRun('m', [MkDelta('par'), MkError('model not found')], nil);
  Check('error: partial output kept', GDispOut = 'par');
  Check('error: message surfaced', GDispError = 'model not found');
  Check('error: no completion after error', GDispCompleteCount = 0);
  Check('error: handle not running', not GDispHandle.IsRunning);

  // Chunks after the terminal are ignored (single-terminal discipline).
  DispatchRun('m', [MkDone(0, 0), MkDelta('late')], nil);
  Check('post-terminal chunk ignored', GDispOut = '');
  Check('post-terminal: still one completion', GDispCompleteCount = 1);

  // Cancel reaches the transport.
  DispatchRun('m', [MkDone(0, 0)], nil);
  GDispHandle.Cancel;
  Check('cancel forwards to the transport', GDispFake.CancelCount = 1);

  // Release the run globals (interface refs) before the program ends.
  GDispHandle := nil;
  GDispFakeIntf := nil;
  GDispFake := nil;
end;

procedure Test_ModelFallbackPolicy;
begin
  Writeln('-- ModelNotSupported (model-fallback self-heal detector) --');
  // The live Codex/ChatGPT-account message that motivated the feature.
  Check('codex retired-slug message detected', ModelNotSupported(
    'The ''gpt-5'' model is not supported when using Codex with a ChatGPT ' +
    'account. Run codex models to list available models.'));
  Check('unknown model detected (case-insensitive)',
    ModelNotSupported('ERROR: Unknown Model: gpt-9-turbo'));
  Check('model not found detected',
    ModelNotSupported('error: model not found, try pulling it first'));
  Check('unsupported model detected',
    ModelNotSupported('API error 400: unsupported model "o9-preview"'));
  Check('generic phrase counts when model is named just before it',
    ModelNotSupported(
      'The model ''sonnet-2'' is not supported when using this account tier.'));
  Check('generic phrase WITHOUT a nearby model word is ignored',
    not ModelNotSupported(
      'The --resume flag is not supported when using this CLI version.'));
  Check('unrelated not-supported noise is ignored',
    not ModelNotSupported('Streaming output is not supported on this OS.'));
  Check('plain output mentioning model is ignored',
    not ModelNotSupported('Here is a summary of your data model.'));
  Check('empty output is ignored', not ModelNotSupported(''));
end;

procedure Test_CodexModelsCache;
var
  LModels: TArray<string>;
begin
  Writeln('-- ParseCodexModelsCache (per-account model discovery) --');
  // Shape observed live 2026-07-08 (codex 0.114.0): models[] with slug /
  // visibility / priority; 'hide' entries are internal.
  LModels := ParseCodexModelsCache(
    '{"fetched_at":"2026-07-08","models":[' +
    '{"slug":"codex-auto-review","visibility":"hide","priority":43},' +
    '{"slug":"gpt-5.5","visibility":"list","priority":10},' +
    '{"slug":"gpt-5.4-mini","visibility":"list","priority":23}]}');
  Check('hidden entries are filtered out', Length(LModels) = 2);
  Check('ordered by ascending priority (recommended first)',
    (Length(LModels) = 2) and (LModels[0] = 'gpt-5.5') and
    (LModels[1] = 'gpt-5.4-mini'));
  LModels := ParseCodexModelsCache(
    '{"models":[{"slug":"gpt-5.5"}]}');
  Check('missing visibility/priority still lists (older cache layouts)',
    (Length(LModels) = 1) and (LModels[0] = 'gpt-5.5'));
  Check('malformed JSON yields empty (seeds stay)',
    Length(ParseCodexModelsCache('not json {')) = 0);
  Check('no models key yields empty',
    Length(ParseCodexModelsCache('{"fetched_at":"x"}')) = 0);
  Check('empty slug entries are skipped',
    Length(ParseCodexModelsCache(
      '{"models":[{"slug":"","visibility":"list"}]}')) = 0);
end;

procedure Test_CodexModelsAndEffort;
var
  LProfile: IExecutorProfile;
  LCtx: TProviderDispatchContext;
  LArgs: TArray<string>;
  LSeed: TArray<string>;
  LStoreSeed: TArray<string>;
  LKind: TExecutorKind;
  LSeedsMatch: Boolean;
  LFor: Integer;
  LDir: string;
begin
  Writeln('-- Codex model normalisation + seed migration + reasoning effort --');

  // Slug normalisation: a typed/labelled id folds to its canonical lowercase
  // slug; an off-list slug passes through verbatim.
  Check('label GPT-5.5 -> gpt-5.5', NormalizeCodexModel('GPT-5.5') = 'gpt-5.5');
  Check('already-canonical untouched',
    NormalizeCodexModel('gpt-5.5') = 'gpt-5.5');
  Check('mixed case + annotation -> canonical slug',
    NormalizeCodexModel('Gpt-5.4-Mini (Low)') = 'gpt-5.4-mini');
  Check('the -codex variant is a known slug (case-folded)',
    NormalizeCodexModel('GPT-5.5-Codex') = 'gpt-5.5-codex');
  Check('off-list slug passes through verbatim',
    NormalizeCodexModel('my-tuned-model') = 'my-tuned-model');
  Check('empty stays empty', NormalizeCodexModel('') = '');

  // Seed: the shipped Codex seed is the PROVEN-valid set (all answer on a
  // ChatGPT account, verified live 2026-07-14).
  LSeed := TExecutorModels.SuggestedModels(ekCodex);
  Check('codex seed is the proven trio',
    (Length(LSeed) = 3) and (LSeed[0] = 'gpt-5.5') and
    (LSeed[1] = 'gpt-5.4') and (LSeed[2] = 'gpt-5.4-mini'));

  // One-shot migration predicate (pure, no I/O): only the exact retired 2025
  // Codex pair re-seeds; anything else (the current seed, another kind) is kept.
  Check('retired 2025 codex seed is flagged',
    TExecutorModels.IsRetiredCodexSeed(ekCodex, ['gpt-5-codex', 'gpt-5']));
  Check('retired match is case-insensitive',
    TExecutorModels.IsRetiredCodexSeed(ekCodex, ['GPT-5-Codex', 'GPT-5']));
  Check('the current valid seed is NOT flagged',
    not TExecutorModels.IsRetiredCodexSeed(ekCodex,
      ['gpt-5.5', 'gpt-5.4', 'gpt-5.4-mini']));
  Check('a customised codex list is NOT flagged',
    not TExecutorModels.IsRetiredCodexSeed(ekCodex, ['gpt-5-codex']));
  Check('same pair under another executor is NOT flagged',
    not TExecutorModels.IsRetiredCodexSeed(ekClaude, ['gpt-5-codex', 'gpt-5']));

  // --- The extraction contract (Aefos.Executor.Models) --------------------
  // TExecutorModels is now a THIN FACE over the shared TExecutorModelStore, so
  // the Lazarus edition reads the SAME %APPDATA%\Aefos\models.json. These assert
  // the face adds nothing: every pure member must agree with the store exactly.
  // A divergence here is the two IDEs disagreeing about the user's models.
  for LKind := Low(TExecutorKind) to High(TExecutorKind) do
  begin
    Check('face/store agree on the kind key (' +
      TExecutorModels.ExecutorKindKey(LKind) + ')',
      TExecutorModels.ExecutorKindKey(LKind) =
        TExecutorModelStore.ExecutorKindKey(LKind));
    LSeed := TExecutorModels.SuggestedModels(LKind);
    LStoreSeed := TExecutorModelStore.SuggestedModels(LKind);
    Check('face/store agree on the seed length (' +
      TExecutorModelStore.ExecutorKindKey(LKind) + ')',
      Length(LSeed) = Length(LStoreSeed));
    LSeedsMatch := True;
    for LFor := 0 to High(LSeed) do
      if LSeed[LFor] <> LStoreSeed[LFor] then
        LSeedsMatch := False;
    Check('face/store agree on every seed entry (' +
      TExecutorModelStore.ExecutorKindKey(LKind) + ')', LSeedsMatch);
    Check('face/store agree on the retired-seed predicate (' +
      TExecutorModelStore.ExecutorKindKey(LKind) + ')',
      TExecutorModels.IsRetiredCodexSeed(LKind, ['gpt-5-codex', 'gpt-5']) =
        TExecutorModelStore.IsRetiredCodexSeed(LKind, ['gpt-5-codex', 'gpt-5']));
  end;
  // The kind keys ARE the models.json member names — a rename would silently
  // orphan every existing user's saved list, so pin them literally.
  Check('kind key: claude', TExecutorModelStore.ExecutorKindKey(ekClaude) = 'claude');
  Check('kind key: codex', TExecutorModelStore.ExecutorKindKey(ekCodex) = 'codex');
  Check('kind key: copilot', TExecutorModelStore.ExecutorKindKey(ekCopilot) = 'copilot');
  Check('kind key: gemini', TExecutorModelStore.ExecutorKindKey(ekGemini) = 'gemini');
  Check('kind key: ollama', TExecutorModelStore.ExecutorKindKey(ekOllama) = 'ollama');

  // --- models.json FILE behaviour, on a temp root via the test seam ---------
  // Never the developer's real %APPDATA%\Aefos. The FPC suite runs the SAME
  // assertions against the SAME store, which is what proves the two IDEs read
  // and write this file identically.
  LDir := TPath.Combine(TPath.GetTempPath, 'aefos-delphi-modelstore-probe');
  TDirectory.CreateDirectory(LDir);
  TExecutorModelStore.RootOverride := LDir;
  try
    LSeed := TExecutorModelStore.ModelsForKind(ekCodex);
    Check('fresh root seeds the codex list',
      (Length(LSeed) = 3) and (LSeed[0] = 'gpt-5.5'));
    Check('seeding actually wrote models.json',
      TFile.Exists(TPath.Combine(LDir, 'models.json')));

    // The face must reach the SAME file, not a second store.
    TExecutorModels.AddModelForKind(ekCodex, 'face-added-model');
    Check('a write through the FACE is visible through the STORE',
      TExecutorModelStore.ModelsForKind(ekCodex)[3] = 'face-added-model');
    TExecutorModelStore.RemoveModelForKind(ekCodex, 'face-added-model');
    Check('a write through the STORE is visible through the FACE',
      Length(TExecutorModels.ModelsForKind(ekCodex)) = 3);

    // The per-kind pick — the value the chat header shows as "current".
    TExecutorModels.SetSelectedModelForKind(ekCodex, 'gpt-5.4');
    Check('selected model round-trips through the face',
      TExecutorModels.SelectedModelForKind(ekCodex) = 'gpt-5.4');
    Check('face and store agree on the selection',
      TExecutorModelStore.SelectedModelForKind(ekCodex) = 'gpt-5.4');
    Check('selection does NOT leak to another executor',
      TExecutorModels.SelectedModelForKind(ekGemini) = '');

    // The one-shot retired-seed migration, exercised for real: a codex list that
    // is EXACTLY the dead 2025 pair is re-seeded, and the remembered pick is
    // moved off the dead slug rather than left dangling.
    TFile.WriteAllText(TPath.Combine(LDir, 'models.json'),
      '{"codex":["gpt-5-codex","gpt-5"],"__selected__":{"codex":"gpt-5"}}',
      TEncoding.UTF8);
    LSeed := TExecutorModelStore.ModelsForKind(ekCodex);
    Check('the retired 2025 seed is migrated to the current one',
      (Length(LSeed) = 3) and (LSeed[0] = 'gpt-5.5'));
    Check('the remembered pick is moved off the retired slug',
      TExecutorModelStore.SelectedModelForKind(ekCodex) = 'gpt-5.5');

    // A CUSTOMISED list is the user's and must survive untouched.
    TFile.WriteAllText(TPath.Combine(LDir, 'models.json'),
      '{"codex":["my-own-model"]}', TEncoding.UTF8);
    LSeed := TExecutorModelStore.ModelsForKind(ekCodex);
    Check('a customised list is never re-seeded',
      (Length(LSeed) = 1) and (LSeed[0] = 'my-own-model'));

    // Malformed JSON must degrade to a fresh seed, never raise.
    TFile.WriteAllText(TPath.Combine(LDir, 'models.json'), 'not json at all',
      TEncoding.UTF8);
    LSeed := TExecutorModelStore.ModelsForKind(ekCodex);
    Check('a malformed models.json degrades to the seed instead of raising',
      (Length(LSeed) = 3) and (LSeed[0] = 'gpt-5.5'));
  finally
    TExecutorModelStore.RootOverride := '';   // never leave the seam armed
    TDirectory.Delete(LDir, True);
  end;

  // Reasoning-effort vocabulary round-trips (CLI token <-> enum <-> label).
  Check('token: default is empty', TReasoningEfforts.CliToken(reDefault) = '');
  Check('token: high', TReasoningEfforts.CliToken(reHigh) = 'high');
  Check('token: xhigh', TReasoningEfforts.CliToken(reXHigh) = 'xhigh');
  Check('label: default', TReasoningEfforts.DisplayLabel(reDefault) = 'Default');
  Check('label: xhigh', TReasoningEfforts.DisplayLabel(reXHigh) = 'XHigh');
  Check('parse high (case-insensitive)',
    TReasoningEfforts.FromCliToken('HIGH') = reHigh);
  Check('parse medium', TReasoningEfforts.FromCliToken('medium') = reMedium);
  Check('parse empty -> default',
    TReasoningEfforts.FromCliToken('') = reDefault);
  Check('parse unknown -> default',
    TReasoningEfforts.FromCliToken('bananas') = reDefault);
  Check('parse "default" token -> default (clears via the round-trip)',
    TReasoningEfforts.CliToken(TReasoningEfforts.FromCliToken('default')) = '');

  // Capability is enum-driven: Codex exposes effort; the others do not.
  Check('codex supports reasoning effort',
    TExecutorCapabilities.SupportsReasoningEffort(ekCodex));
  Check('claude does not', not TExecutorCapabilities.SupportsReasoningEffort(ekClaude));
  Check('gemini does not', not TExecutorCapabilities.SupportsReasoningEffort(ekGemini));

  // Dispatch-arg assembly (Codex): effort injected as a -c override only when
  // non-empty; the model is normalised on the way to the CLI.
  LProfile := TProviderRegistry.ResolveExecutorProfile(ekCodex);
  LCtx := Default(TProviderDispatchContext);
  LCtx.AgentMode := False;
  LCtx.Model := 'GPT-5.5';
  LCtx.ReasoningEffort := 'high';
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('exec subcommand comes first', LArgs[0] = 'exec');
  Check('typed label normalised to slug in --model',
    _ArgsHavePair(LArgs, '--model', 'gpt-5.5'));
  Check('effort injected as -c model_reasoning_effort',
    _ArgsHavePair(LArgs, '-c', 'model_reasoning_effort="high"'));

  // Default effort ('') => NO reasoning-effort flag at all.
  LCtx.ReasoningEffort := '';
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('no effort flag when Default',
    not _ArgsHavePair(LArgs, '-c', 'model_reasoning_effort="high"'));
  // Chat mode (no MCP wired) keeps Codex at its safe read-only default: the
  // sandbox lift MUST NOT appear.
  Check('chat mode does not lift the sandbox',
    not _ArgsHave(LArgs, '--sandbox'));

  // Agent mode: the aefos MCP is wired AND the sandbox is lifted to
  // danger-full-access. Field bug 2026-07-15 proven headless: `codex exec` forces
  // approval=never and, under sandbox=read-only, AUTO-DENIES every MCP tool call
  // ("user cancelled MCP tool call"); danger-full-access is the only sandbox exec
  // lets through that permits the call. The lift moves ONLY the sandbox (approval
  // is untouched — no interactive prompts) and is finer than
  // --dangerously-bypass-approvals-and-sandbox.
  LCtx.AgentMode := True;
  LCtx.McpBridgePath := 'C:\Users\U\AppData\Roaming\Aefos\mcp-bridge.ps1';
  LCtx.McpSession := 'plugin';
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('agent mode lifts the sandbox to danger-full-access',
    _ArgsHavePair(LArgs, '--sandbox', 'danger-full-access'));
  Check('agent mode wires the aefos MCP command (default server name)',
    _ArgsHavePair(LArgs, '-c', 'mcp_servers.aefos.command="powershell"'));
  Check('agent mode never bypasses approvals (approval stays never via exec)',
    not _ArgsHave(LArgs, '--dangerously-bypass-approvals-and-sandbox'));

  // Dynamic MCP server key (owner decision 2026-07-18): the driver namespaces the
  // -c overrides under the context's McpServerName, so the Delphi executor
  // ('aefos-delphi') and the Lazarus editor ('aefos-lazarus') address DISTINCT
  // hosts when both IDEs are open. '' preserves the legacy 'aefos' (asserted above).
  LCtx.McpServerName := 'aefos-delphi';
  LArgs := LProfile.BuildDispatchArgs(LCtx);
  Check('server-name override namespaces the -c command key',
    _ArgsHavePair(LArgs, '-c', 'mcp_servers.aefos-delphi.command="powershell"'));
  Check('server-name override drops the bare mcp_servers.aefos key',
    not _ArgsHavePair(LArgs, '-c', 'mcp_servers.aefos.command="powershell"'));

  // The failure hint is executor-aware: the example slug is the one passed in.
  Check('model-rejected hint uses the executor example',
    Pos('gpt-5.5', ClassifyCliFailure(
      'Error: unknown model "gpt-9"', 'gpt-5.5')) > 0);
  Check('quota hint uses the executor example',
    Pos('gpt-5.5', ClassifyCliFailure(
      'API Error: You have exhausted your daily quota.', 'gpt-5.5')) > 0);
  Check('no example given -> historical gemini fallback stays',
    Pos('gemini', ClassifyCliFailure('Error: unknown model "x"')) > 0);
end;

procedure Test_ExecutorDownloads;
var
  LKind: TExecutorKind;
  LUrl: string;
begin
  Writeln('-- TExecutorDownloads.DownloadUrlForKind (Options "Download..." button) --');

  // Every shipping executor kind has an official download/release page —
  // Aefos bundles none of them (product decision), so the button just points
  // at the vendor's own page.
  for LKind := Low(TExecutorKind) to High(TExecutorKind) do
  begin
    LUrl := TExecutorDownloads.DownloadUrlForKind(LKind);
    Check('kind ' + IntToStr(Ord(LKind)) + ' has a non-empty URL', LUrl <> '');
    Check('kind ' + IntToStr(Ord(LKind)) + ' URL starts with https',
      Copy(LUrl, 1, 8) = 'https://');
  end;

  Check('claude -> claude.com/claude-code',
    TExecutorDownloads.DownloadUrlForKind(ekClaude) = 'https://claude.com/claude-code');
  Check('codex -> github releases',
    TExecutorDownloads.DownloadUrlForKind(ekCodex) =
      'https://github.com/openai/codex/releases');
  Check('copilot -> github copilot-cli',
    TExecutorDownloads.DownloadUrlForKind(ekCopilot) =
      'https://github.com/github/copilot-cli');
  Check('gemini -> github gemini-cli',
    TExecutorDownloads.DownloadUrlForKind(ekGemini) =
      'https://github.com/google-gemini/gemini-cli');
  Check('ollama -> ollama.com/download',
    TExecutorDownloads.DownloadUrlForKind(ekOllama) = 'https://ollama.com/download');
end;

procedure Test_AgentCliArgs;
var
  A: TAgentArgs;
begin
  Writeln('-- Agent CLI arg grammar --');
  A := TAgentArgs.Parse(['Crie', 'um', 'form', '--model', 'minimax-m3:cloud']);
  Check('positional tokens join into the prompt', A.Prompt = 'Crie um form');
  Check('--model captured', A.Model = 'minimax-m3:cloud');
  Check('clean parse has no error', A.Error = '');
  A := TAgentArgs.Parse(['-m', 'x', '-p', 'oi']);
  Check('-m alias works', A.Model = 'x');
  Check('-p sets print mode', A.PrintMode);
  Check('prompt after flags still lands', A.Prompt = 'oi');
  A := TAgentArgs.Parse(['--endpoint', 'http://box:11434', 'hi']);
  Check('--endpoint captured', A.Endpoint = 'http://box:11434');
  A := TAgentArgs.Parse(['--resume', 'abc-123', 'hi']);
  Check('--resume captures a valid id', A.SessionId = 'abc-123');
  A := TAgentArgs.Parse(['--resume', '..\evil', 'hi']);
  Check('path-traversal session id is rejected', A.Error <> '');
  A := TAgentArgs.Parse(['--permission-mode', 'auto-edits', 'hi']);
  Check('permission mode auto-edits', A.PermissionMode = pmAutoEdits);
  A := TAgentArgs.Parse(['--permission-mode', 'auto-all', 'hi']);
  Check('permission mode auto-all', A.PermissionMode = pmAutoAll);
  A := TAgentArgs.Parse(['--permission-mode', 'yolo', 'hi']);
  Check('unknown permission mode errors', A.Error <> '');
  A := TAgentArgs.Parse(['--model']);
  Check('flag without value errors', A.Error <> '');
  A := TAgentArgs.Parse(['--frobnicate', 'hi']);
  Check('unknown flag errors', A.Error <> '');
  A := TAgentArgs.Parse(['--turn-timeout', '30', 'hi']);
  Check('--turn-timeout captured', A.TurnTimeoutSec = 30);
  A := TAgentArgs.Parse(['--turn-timeout', 'abc', 'hi']);
  Check('non-numeric turn-timeout errors', A.Error <> '');
  A := TAgentArgs.Parse(['--turn-timeout', '999999999', 'hi']);
  Check('absurd turn-timeout clamped, not wrapped (S4/L1)',
    (A.Error = '') and (A.TurnTimeoutSec = 86400));
  // -- ends options: a prompt starting with '-' must survive (S6).
  A := TAgentArgs.Parse(['--model', 'm', '--', '-1', 'means', 'EOF?']);
  Check('-- ends options: dash-prompt kept', A.Prompt = '-1 means EOF?');
  Check('-- ends options: flags before it still parse', A.Model = 'm');
  Check('-- ends options: no error', A.Error = '');
  A := TAgentArgs.Parse(['--sessions-root', 'C:\tmp\s', 'hi']);
  Check('--sessions-root captured', A.SessionsRoot = 'C:\tmp\s');
  A := TAgentArgs.Parse(['--help']);
  Check('--help flags help', A.ShowHelp);
  A := TAgentArgs.Parse(['-v']);
  Check('-v flags version', A.ShowVersion);
  A := TAgentArgs.Parse([]);
  Check('empty argv parses clean (usage handled by caller)',
    (A.Error = '') and (A.Prompt = ''));
  Check('session id charset guard', TAgentArgs.IsValidSessionId('a1-B2') and
    (not TAgentArgs.IsValidSessionId('a b')) and (not TAgentArgs.IsValidSessionId('')));
end;

procedure Test_AgentCliSession;
var
  LRoot, LId, LErr: string;
  LMsgs, LLoaded: TArray<TOllamaMessage>;
  LOk: Boolean;
begin
  Writeln('-- Agent CLI session store --');
  LRoot := IncludeTrailingPathDelimiter(
    GetEnvironmentVariable('TEMP')) + 'aefos-agent-tests';
  LId := TAgentSession.NewId;
  Check('new session id is valid for the store', TAgentArgs.IsValidSessionId(LId));
  LMsgs := [TOllamaMessage.New('user', 'ola "com aspas" e acentuacao'),
    TOllamaMessage.New('assistant', 'linha1' + sLineBreak + 'linha2')];
  TAgentSession.SaveMessages(LRoot, LId, LMsgs);
  LOk := TAgentSession.LoadMessages(LRoot, LId, LLoaded, LErr);
  Check('round-trip loads', LOk and (LErr = ''));
  Check('round-trip count', Length(LLoaded) = 2);
  Check('round-trip role order',
    (LLoaded[0].Role = 'user') and (LLoaded[1].Role = 'assistant'));
  Check('round-trip content survives quoting/newlines',
    (LLoaded[0].Content = LMsgs[0].Content) and
    (LLoaded[1].Content = LMsgs[1].Content));
  LOk := TAgentSession.LoadMessages(LRoot, 'never-existed', LLoaded, LErr);
  Check('missing session reports, not raises', (not LOk) and (LErr <> ''));

  // Tool fields survive the round trip (review S1): a resumed agent turn must
  // keep tool_name and the assistant's tool_calls, else the replayed history
  // orphans tool results.
  LId := TAgentSession.NewId;
  LMsgs := [TOllamaMessage.New('user', 'soma 1+2'),
    TOllamaMessage.NewAssistantToolCalls('',
      '[{"function":{"name":"Add","arguments":{"a":1,"b":2}}}]'),
    TOllamaMessage.NewToolResult('Add', '3'),
    TOllamaMessage.New('assistant', 'da 3')];
  TAgentSession.SaveMessages(LRoot, LId, LMsgs);
  LOk := TAgentSession.LoadMessages(LRoot, LId, LLoaded, LErr);
  Check('tool round-trip loads 4', LOk and (Length(LLoaded) = 4));
  Check('assistant tool_calls preserved',
    Pos('"name":"Add"', LLoaded[1].ToolCallsJson) > 0);
  Check('tool result keeps role + tool_name',
    (LLoaded[2].Role = 'tool') and (LLoaded[2].ToolName = 'Add') and
    (LLoaded[2].Content = '3'));
  Check('plain assistant carries no tool fields',
    (LLoaded[3].ToolName = '') and (LLoaded[3].ToolCallsJson = ''));

  // Non-array "messages" reports cleanly instead of raising EInvalidCast (S8).
  TAgentSession.SaveMessages(LRoot, 'badshape', nil);
  TFile.WriteAllText(TAgentSession.FilePath(LRoot, 'badshape'),
    '{"messages":"not an array"}');
  LOk := TAgentSession.LoadMessages(LRoot, 'badshape', LLoaded, LErr);
  Check('non-array messages -> clean error, no raise',
    (not LOk) and (LErr <> ''));
end;

type
  // Scripted MCP line transport: canned response per sent frame, recorded
  // sends - the whole client conversation runs headless.
  TFakeMcpTransport = class(TInterfacedObject, IAgentFrameTransport)
  public
    Responses: TArray<string>;
    Sent: TArray<string>;
    NextResponse: Integer;
    function SendLine(const ALine: string): Boolean;
    function ReadLine(out ALine: string): Boolean;
  end;

function TFakeMcpTransport.SendLine(const ALine: string): Boolean;
begin
  Sent := Sent + [ALine];
  Result := True;
end;

function TFakeMcpTransport.ReadLine(out ALine: string): Boolean;
begin
  Result := NextResponse <= High(Responses);
  if Result then
  begin
    ALine := Responses[NextResponse];
    Inc(NextResponse);
  end;
end;

procedure Test_AgentMcpCore;
var
  LFrame, LResult, LError, LText: string;
  LTools: TArray<TMcpToolDef>;
  LIsError: Boolean;
  LFake: TFakeMcpTransport;
  LFakeIntf: IAgentFrameTransport;
  LClient: TAgentMcpClient;
begin
  Writeln('-- Agent CLI MCP core (frames/parsers/catalog/client) --');

  LFrame := TMcpWire.InitializeFrame(1);
  Check('initialize carries the pinned protocol version',
    Pos('"protocolVersion":"2025-06-18"', LFrame) > 0);
  Check('initialize identifies the client',
    Pos('"name":"aefos-agent"', LFrame) > 0);
  LFrame := TMcpWire.ToolsCallFrame(7, 'AddComponent', '{"unit":"U1","x":10}');
  Check('tools/call embeds arguments as an object',
    Pos('"arguments":{"unit":"U1","x":10}', LFrame) > 0);
  LFrame := TMcpWire.ToolsCallFrame(8, 'X', 'not json');
  Check('broken arguments degrade to an empty object',
    Pos('"arguments":{}', LFrame) > 0);

  Check('response: result extracted', TMcpWire.ParseResponse(
    '{"jsonrpc":"2.0","id":3,"result":{"ok":true}}', 3, LResult, LError) and
    (LResult = '{"ok":true}') and (LError = ''));
  Check('response: id mismatch rejected', not TMcpWire.ParseResponse(
    '{"jsonrpc":"2.0","id":4,"result":{}}', 3, LResult, LError));
  Check('response: error message surfaced', TMcpWire.ParseResponse(
    '{"jsonrpc":"2.0","id":5,"error":{"code":-32006,"message":"wrong view"}}',
    5, LResult, LError) and (LError = 'wrong view'));

  LTools := TMcpWire.ParseToolsList(
    '{"tools":[{"name":"GetIDEVersion","description":"ide ver",' +
    '"inputSchema":{"type":"object","properties":{}}},' +
    '{"name":"AddComponent","description":"adds","inputSchema":' +
    '{"type":"object","properties":{"unit":{"type":"string"}}}}]}');
  Check('tools/list parses both defs', Length(LTools) = 2);
  Check('tool def carries the schema verbatim',
    Pos('"unit":{"type":"string"}', LTools[1].InputSchemaJson) > 0);
  LFrame := TMcpWire.OllamaToolsJson(LTools);
  Check('catalog: OpenAI-function shape',
    Pos('"type":"function"', LFrame) > 0);
  Check('catalog: schema lands under parameters',
    Pos('"parameters":{"type":"object","properties":{"unit"', LFrame) > 0);

  Check('tool result: text concatenated + isError', TMcpWire.ParseToolCallResult(
    '{"content":[{"type":"text","text":"line1"},{"type":"text","text":"line2"}],' +
    '"isError":true}', LText, LIsError) and LIsError and
    (Pos('line1', LText) > 0) and (Pos('line2', LText) > 0));

  // Whole conversation over the scripted transport.
  LFake := TFakeMcpTransport.Create;
  LFakeIntf := LFake;
  LFake.Responses := [
    '{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":"2025-06-18",' +
    '"serverInfo":{"name":"aefos-mcp","version":"0.6.0"}}}',
    '{"jsonrpc":"2.0","id":2,"result":{"tools":[{"name":"Echo",' +
    '"description":"echoes","inputSchema":{"type":"object"}}]}}',
    '{"jsonrpc":"2.0","id":3,"result":{"content":[{"type":"text",' +
    '"text":"pong"}],"isError":false}}'];
  LClient := TAgentMcpClient.Create(LFakeIntf);
  try
    Check('client: initialize ok + server name captured',
      LClient.Initialize(LError) and (LClient.ServerName = 'aefos-mcp'));
    Check('client: initialized notification was fired',
      (Length(LFake.Sent) = 2) and
      (Pos('notifications/initialized', LFake.Sent[1]) > 0));
    Check('client: tools listed',
      LClient.ListTools(LTools, LError) and (Length(LTools) = 1));
    Check('client: tool call round-trips',
      LClient.CallTool('Echo', '{"text":"ping"}', LText, LIsError, LError) and
      (LText = 'pong') and (not LIsError));
    Check('client: dead transport reports, not raises',
      (not LClient.CallTool('Echo', '{}', LText, LIsError, LError)) and
      (LError <> ''));
  finally
    LClient.Free;
  end;
  LFakeIntf := nil;

  // Notification frames are detected and SKIPPED (review S3): a server broadcast
  // arriving between a request and its response must not be mistaken for it.
  Check('notification detected',
    TMcpWire.IsNotificationFrame('{"jsonrpc":"2.0","method":"notifications/x"}'));
  Check('response is NOT a notification',
    not TMcpWire.IsNotificationFrame('{"jsonrpc":"2.0","id":1,"result":{}}'));
  LFake := TFakeMcpTransport.Create;
  LFakeIntf := LFake;
  // A resources/updated notification lands BEFORE the tools/call response.
  LFake.Responses := [
    '{"jsonrpc":"2.0","id":1,"result":{"serverInfo":{"name":"x"}}}',
    '{"jsonrpc":"2.0","method":"notifications/resources/updated",' +
    '"params":{"uri":"aefos://active-unit"}}',
    '{"jsonrpc":"2.0","id":2,"result":{"content":[{"type":"text",' +
    '"text":"pong"}],"isError":false}}'];
  LClient := TAgentMcpClient.Create(LFakeIntf);
  try
    Check('client: init ok before the interleaved notification',
      LClient.Initialize(LError));
    Check('client: skips the notification and reads the real response',
      LClient.CallTool('Echo', '{}', LText, LIsError, LError) and
      (LText = 'pong') and (LError = ''));
  finally
    LClient.Free;
  end;
  LFakeIntf := nil;

  // A JSON-RPC ERROR response to tools/call is TOOL FEEDBACK, not a dead pipe
  // (field report 2026-07-10: '-32000 no active project' killed the turn
  // instead of letting the model create the project). CallTool returns True
  // with isError + the message, so the loop feeds it back to the model. The
  // handshake, by contrast, still treats an error response as failure.
  LFake := TFakeMcpTransport.Create;
  LFakeIntf := LFake;
  LFake.Responses := [
    '{"jsonrpc":"2.0","id":1,"result":{"serverInfo":{"name":"x"}}}',
    '{"jsonrpc":"2.0","id":2,"error":{"code":-32000,' +
    '"message":"no active project"}}'];
  LClient := TAgentMcpClient.Create(LFakeIntf);
  try
    Check('client: init ok', LClient.Initialize(LError));
    Check('client: tools/call error response is tool feedback, not fatal',
      LClient.CallTool('GetActiveProject', '{}', LText, LIsError, LError) and
      LIsError and (Pos('no active project', LText) > 0) and (LError = ''));
  finally
    LClient.Free;
  end;
  LFakeIntf := nil;

  LFake := TFakeMcpTransport.Create;
  LFakeIntf := LFake;
  LFake.Responses := [
    '{"jsonrpc":"2.0","id":1,"error":{"code":-32602,' +
    '"message":"unsupported protocol"}}'];
  LClient := TAgentMcpClient.Create(LFakeIntf);
  try
    Check('client: an ERROR to initialize still fails the handshake',
      (not LClient.Initialize(LError)) and (Pos('unsupported', LError) > 0));
  finally
    LClient.Free;
  end;
  LFakeIntf := nil;
end;

procedure Test_OllamaToolCore;
var
  LReq: string;
  LCalls: TArray<TOllamaToolCall>;
  LChunk: TOllamaChunk;
begin
  Writeln('-- Ollama core: tools in request, tool_calls in stream --');
  // No tools + plain message => byte-identical to the pre-loop shape.
  Check('no tools => no tools member',
    Pos('"tools"', OllamaBuildChatRequest('m',
      [TOllamaMessage.New('user', 'hi')], True, '', -1.0, 0)) = 0);
  LReq := OllamaBuildChatRequest('m', [TOllamaMessage.New('user', 'hi')], True,
    '[{"type":"function","function":{"name":"Echo"}}]', -1.0, 0);
  Check('catalog rides the request', Pos('"tools":[', LReq) > 0);
  Check('malformed catalog is dropped, not embedded',
    Pos('"tools"', OllamaBuildChatRequest('m',
      [TOllamaMessage.New('user', 'hi')], True, 'not json', -1.0, 0)) = 0);

  // Tool-result + assistant-with-tool_calls messages carry their members.
  LReq := OllamaBuildChatRequest('m',
    [TOllamaMessage.NewAssistantToolCalls('',
       '[{"function":{"name":"Add","arguments":{"a":1}}}]'),
     TOllamaMessage.NewToolResult('Add', '3')], True, '', -1.0, 0);
  Check('assistant message echoes tool_calls', Pos('"tool_calls":[', LReq) > 0);
  Check('tool result carries role + tool_name',
    (Pos('"role":"tool"', LReq) > 0) and (Pos('"tool_name":"Add"', LReq) > 0));

  // Parse tool_calls from a streamed chunk.
  Check('chunk parses tool_calls array', OllamaParseChunk(
    '{"message":{"role":"assistant","content":"",' +
    '"tool_calls":[{"function":{"name":"Echo","arguments":{"text":"hi"}}}]},' +
    '"done":false}', LChunk) and (LChunk.ToolCallsJson <> ''));
  LCalls := OllamaParseToolCalls(LChunk.ToolCallsJson);
  Check('tool_calls split: one call', Length(LCalls) = 1);
  Check('tool_calls split: name + object args',
    (LCalls[0].Name = 'Echo') and (LCalls[0].ArgumentsJson = '{"text":"hi"}'));
  Check('empty/bad tool_calls => empty array',
    Length(OllamaParseToolCalls('not json')) = 0);
  Check('absent arguments => empty object (S)',
    (Length(OllamaParseToolCalls('[{"function":{"name":"Echo"}}]')) = 1) and
    (OllamaParseToolCalls('[{"function":{"name":"Echo"}}]')[0].ArgumentsJson
      = '{}'));

  // Serialize round-trips parse (review S2: accumulated multi-chunk calls are
  // re-serialized for the replayed assistant message).
  LCalls := OllamaParseToolCalls(
    '[{"function":{"name":"A","arguments":{"x":1}}},' +
    '{"function":{"name":"B","arguments":{}}}]');
  LReq := OllamaSerializeToolCalls(LCalls);
  LCalls := OllamaParseToolCalls(LReq);
  Check('serialize->parse keeps both calls in order',
    (Length(LCalls) = 2) and (LCalls[0].Name = 'A') and (LCalls[1].Name = 'B'));
  Check('serialize keeps object args',
    LCalls[0].ArgumentsJson = '{"x":1}');

  // Capability probe (/api/show) parsing + the tools gate.
  Check('show endpoint built',
    OllamaShowEndpoint('http://box:11434') = 'http://box:11434/api/show');
  Check('show request carries the model',
    Pos('"model":"minimax-m3:cloud"', OllamaShowRequest('minimax-m3:cloud')) > 0);
  Check('capabilities parsed + tools detected',
    OllamaCapabilitiesHaveTools(OllamaParseCapabilities(
      '{"capabilities":["completion","tools","thinking","vision"]}')));
  Check('tool-less model detected',
    not OllamaCapabilitiesHaveTools(OllamaParseCapabilities(
      '{"capabilities":["completion"]}')));
  Check('missing capabilities => no tools',
    not OllamaCapabilitiesHaveTools(OllamaParseCapabilities('{"other":1}')));
end;

// A scripted chat transport for the loop: returns a queued script per call,
// so a whole multi-hop turn runs deterministically.
type
  TLoopScriptStep = record
    Content: string;
    ToolCallsJson: string;  // '' => terminating hop (final answer)
    ToolCallsJson2: string; // a SECOND tool_calls chunk in the same hop (S2)
    Error: string;
  end;

var
  GLoopScript: TArray<TLoopScriptStep>;
  GLoopHop: Integer;
  GLoopSentRequests: TArray<string>;
  GToolCancelAt: Integer;   // set FCancelled when this tool index runs (-1 off)
  GLoopCancelFlag: Integer;

procedure LoopStream(const ARequestBody: string;
  const AOnChunk: TAgentChunkEvent);
var
  LChunk: TOllamaChunk;
  LStep: TLoopScriptStep;
begin
  GLoopSentRequests := GLoopSentRequests + [ARequestBody];
  LStep := GLoopScript[GLoopHop];
  Inc(GLoopHop);
  if LStep.Content <> '' then
  begin
    LChunk := Default(TOllamaChunk);
    LChunk.Content := LStep.Content;
    AOnChunk(LChunk);
  end;
  // tool_calls ride their own non-terminal chunk(s), like real streaming
  // Ollama; a hop can carry two so the accumulation path is exercised (S2).
  if LStep.ToolCallsJson <> '' then
  begin
    LChunk := Default(TOllamaChunk);
    LChunk.ToolCallsJson := LStep.ToolCallsJson;
    AOnChunk(LChunk);
  end;
  if LStep.ToolCallsJson2 <> '' then
  begin
    LChunk := Default(TOllamaChunk);
    LChunk.ToolCallsJson := LStep.ToolCallsJson2;
    AOnChunk(LChunk);
  end;
  LChunk := Default(TOllamaChunk);
  LChunk.Error := LStep.Error;
  LChunk.Done := True;
  AOnChunk(LChunk);
end;

function LoopExec(const AName, AArgumentsJson: string; out AResultText: string;
  out AIsError: Boolean; out AError: string): Boolean;
begin
  AError := '';
  AIsError := False;
  AResultText := 'ran ' + AName;
  Result := True;
  if AName = 'BadTool' then
  begin
    AIsError := True;
    AResultText := 'tool blew up';
  end
  else if AName = 'DeadPipe' then
  begin
    Result := False;
    AError := 'The aefos MCP connection is closed.';
  end;
  if GToolCancelAt >= 0 then
    GLoopCancelFlag := 1; // simulate a Stop arriving during tool execution
end;

function MakeStep(const AContent, ATools, AError: string): TLoopScriptStep;
begin
  Result := Default(TLoopScriptStep);
  Result.Content := AContent;
  Result.ToolCallsJson := ATools;
  Result.Error := AError;
end;

procedure Test_AgentLoop;
var
  LLoop: TAgentLoop;
  LMsgs: TArray<TOllamaMessage>;
  LCfg: TAgentLoopConfig;
  LRes: TAgentLoopResult;
  LDeltas: string;
  I: Integer;
begin
  Writeln('-- Agent loop (multi-hop / cancel / budget / tool-error) --');
  LCfg := Default(TAgentLoopConfig);
  LCfg.Model := 'm';
  LCfg.ToolsJson := '[{"type":"function","function":{"name":"Echo"}}]';

  // Happy multi-hop: call Echo, then answer.
  GLoopHop := 0; GLoopSentRequests := nil; GToolCancelAt := -1;
  GLoopCancelFlag := 0; LDeltas := '';
  GLoopScript := [
    MakeStep('', '[{"function":{"name":"Echo","arguments":{"t":"x"}}}]', ''),
    MakeStep('all done', '', '')];
  LMsgs := [TOllamaMessage.New('user', 'go')];
  LLoop := TAgentLoop.Create(LoopStream, LoopExec,
    procedure(S: string) begin LDeltas := LDeltas + S; end, nil,
    @GLoopCancelFlag);
  try
    LRes := LLoop.Run(LMsgs, LCfg);
    Check('multi-hop: ok', LRes.Ok and (LRes.Error = ''));
    Check('multi-hop: final content', LRes.FinalContent = 'all done');
    Check('multi-hop: two iterations', LRes.Iterations = 2);
    Check('multi-hop: one tool executed', LRes.ToolCallCount = 1);
    Check('multi-hop: streamed the final answer', LDeltas = 'all done');
    // history: user, assistant(tool_calls), tool, assistant(final)
    Check('multi-hop: history has 4 messages', Length(LMsgs) = 4);
    Check('multi-hop: tool result recorded',
      (LMsgs[2].Role = 'tool') and (LMsgs[2].ToolName = 'Echo'));
    // second request must carry the tool result back
    Check('multi-hop: 2nd request replays the tool result',
      Pos('"role":"tool"', GLoopSentRequests[1]) > 0);
  finally
    LLoop.Free;
  end;

  // S2: two tool_calls delivered as SEPARATE chunks in one hop -> BOTH run.
  GLoopHop := 0; GLoopSentRequests := nil; GToolCancelAt := -1;
  GLoopCancelFlag := 0;
  SetLength(GLoopScript, 2);
  GLoopScript[0] := Default(TLoopScriptStep);
  GLoopScript[0].ToolCallsJson := '[{"function":{"name":"Echo","arguments":{}}}]';
  GLoopScript[0].ToolCallsJson2 := '[{"function":{"name":"Add","arguments":{}}}]';
  GLoopScript[1] := MakeStep('both ran', '', '');
  LMsgs := [TOllamaMessage.New('user', 'go')];
  LLoop := TAgentLoop.Create(LoopStream, LoopExec, nil, nil, @GLoopCancelFlag);
  try
    LRes := LLoop.Run(LMsgs, LCfg);
    Check('multi-chunk: both tools executed (not last-wins)',
      LRes.Ok and (LRes.ToolCallCount = 2));
    // user, assistant(2 tool_calls), tool(Echo), tool(Add), assistant(final)
    Check('multi-chunk: history has both tool results',
      (Length(LMsgs) = 5) and (LMsgs[2].ToolName = 'Echo') and
      (LMsgs[3].ToolName = 'Add'));
    Check('multi-chunk: replayed assistant carries both calls',
      (Pos('"name":"Echo"', LMsgs[1].ToolCallsJson) > 0) and
      (Pos('"name":"Add"', LMsgs[1].ToolCallsJson) > 0));
  finally
    LLoop.Free;
  end;

  // tool_calls chunk present but every entry unparseable -> diagnostic, not a
  // silent empty answer (spot-check nit).
  GLoopHop := 0; GLoopSentRequests := nil; GToolCancelAt := -1;
  GLoopCancelFlag := 0;
  GLoopScript := [MakeStep('', '[{"noFunctionKey":true}]', '')];
  LMsgs := [TOllamaMessage.New('user', 'go')];
  LLoop := TAgentLoop.Create(LoopStream, LoopExec, nil, nil, @GLoopCancelFlag);
  try
    LRes := LLoop.Run(LMsgs, LCfg);
    Check('unparseable tool_calls -> diagnostic, not silent answer',
      (not LRes.Ok) and (Pos('unreadable form', LRes.Error) > 0));
  finally
    LLoop.Free;
  end;

  // Tool-reported error feeds back and the model still finishes.
  GLoopHop := 0; GLoopSentRequests := nil; GToolCancelAt := -1;
  GLoopCancelFlag := 0;
  GLoopScript := [
    MakeStep('', '[{"function":{"name":"BadTool","arguments":{}}}]', ''),
    MakeStep('recovered', '', '')];
  LMsgs := [TOllamaMessage.New('user', 'go')];
  LLoop := TAgentLoop.Create(LoopStream, LoopExec, nil, nil, @GLoopCancelFlag);
  try
    LRes := LLoop.Run(LMsgs, LCfg);
    Check('tool-error: turn still succeeds', LRes.Ok);
    Check('tool-error: error text fed back as the tool result',
      Pos('tool blew up', GLoopSentRequests[1]) > 0);
  finally
    LLoop.Free;
  end;

  // Dead pipe during a tool => turn ends with the transport error.
  GLoopHop := 0; GLoopSentRequests := nil; GToolCancelAt := -1;
  GLoopCancelFlag := 0;
  GLoopScript := [
    MakeStep('', '[{"function":{"name":"DeadPipe","arguments":{}}}]', ''),
    MakeStep('never reached', '', '')];
  LMsgs := [TOllamaMessage.New('user', 'go')];
  LLoop := TAgentLoop.Create(LoopStream, LoopExec, nil, nil, @GLoopCancelFlag);
  try
    LRes := LLoop.Run(LMsgs, LCfg);
    Check('dead-pipe: not ok', not LRes.Ok);
    Check('dead-pipe: surfaces the transport error',
      Pos('connection is closed', LRes.Error) > 0);
  finally
    LLoop.Free;
  end;

  // Stream error mid-turn ends it.
  GLoopHop := 0; GLoopSentRequests := nil; GLoopCancelFlag := 0;
  GLoopScript := [MakeStep('partial', '', 'server exploded')];
  LMsgs := [TOllamaMessage.New('user', 'go')];
  LLoop := TAgentLoop.Create(LoopStream, LoopExec, nil, nil, @GLoopCancelFlag);
  try
    LRes := LLoop.Run(LMsgs, LCfg);
    Check('stream-error: not ok, message surfaced',
      (not LRes.Ok) and (LRes.Error = 'server exploded'));
  finally
    LLoop.Free;
  end;

  // Cancel during a tool: no further send.
  GLoopHop := 0; GLoopSentRequests := nil; GToolCancelAt := 0;
  GLoopCancelFlag := 0;
  GLoopScript := [
    MakeStep('', '[{"function":{"name":"Echo","arguments":{}}}]', ''),
    MakeStep('should not run', '', '')];
  LMsgs := [TOllamaMessage.New('user', 'go')];
  LLoop := TAgentLoop.Create(LoopStream, LoopExec, nil, nil, @GLoopCancelFlag);
  try
    LRes := LLoop.Run(LMsgs, LCfg);
    Check('cancel: not ok', not LRes.Ok);
    Check('cancel: only the first request went out',
      Length(GLoopSentRequests) = 1);
  finally
    LLoop.Free;
  end;

  // Iteration cap: model keeps asking for tools forever.
  GLoopHop := 0; GLoopSentRequests := nil; GToolCancelAt := -1;
  GLoopCancelFlag := 0;
  SetLength(GLoopScript, 10);
  for I := 0 to 9 do
    GLoopScript[I] := MakeStep('',
      '[{"function":{"name":"Echo","arguments":{}}}]', '');
  LCfg.MaxIterations := 3;
  LMsgs := [TOllamaMessage.New('user', 'go')];
  LLoop := TAgentLoop.Create(LoopStream, LoopExec, nil, nil, @GLoopCancelFlag);
  try
    LRes := LLoop.Run(LMsgs, LCfg);
    Check('budget: stops at the cap', (not LRes.Ok) and (LRes.Iterations = 3));
    Check('budget: message names the limit',
      Pos('budget exhausted', LRes.Error) > 0);
    Check('budget: flagged for session persistence', LRes.BudgetExhausted);
    Check('budget: tiny caps get no nudge (noise guard)',
      Pos('[budget]', GLoopSentRequests[High(GLoopSentRequests)]) = 0);
  finally
    LLoop.Free;
  end;

  // Half-budget nudge: with a cap >= 8 the loop injects ONE system line at
  // the halfway hop telling the model to batch and converge.
  GLoopHop := 0; GLoopSentRequests := nil; GToolCancelAt := -1;
  GLoopCancelFlag := 0;
  SetLength(GLoopScript, 10);
  for I := 0 to 9 do
    GLoopScript[I] := MakeStep('',
      '[{"function":{"name":"Echo","arguments":{}}}]', '');
  LCfg.MaxIterations := 8;
  LMsgs := [TOllamaMessage.New('user', 'go')];
  LLoop := TAgentLoop.Create(LoopStream, LoopExec, nil, nil, @GLoopCancelFlag);
  try
    LRes := LLoop.Run(LMsgs, LCfg);
    Check('nudge: budget still exhausts at 8',
      (not LRes.Ok) and LRes.BudgetExhausted and (LRes.Iterations = 8));
    Check('nudge: the halfway request carries the [budget] line',
      Pos('[budget]', GLoopSentRequests[4]) > 0);
    Check('nudge: injected exactly once',
      Pos('[budget]', GLoopSentRequests[3]) = 0);
  finally
    LLoop.Free;
  end;
end;

procedure Test_DebugPolicy;
var
  LState: TDebugState;
  LReason: string;
begin
  Writeln('-- DebugPolicy (guard / state vocab / breakable snap) --');

  // Guard: dpNone always passes (SetBreakpoint works design-time).
  LState := Default(TDebugState);
  Check('dpNone passes with no session',
    TDebugPolicy.DebugGuard(LState, dpNone, LReason) and (LReason = ''));

  // dpSession needs a debugged process.
  Check('dpSession without session -> no-debug-session',
    (not TDebugPolicy.DebugGuard(LState, dpSession, LReason)) and
    (LReason = 'no-debug-session'));
  LState.HasSession := True;
  Check('dpSession with session passes',
    TDebugPolicy.DebugGuard(LState, dpSession, LReason));

  // dpStopped needs the process STOPPED; session missing wins first.
  LState := Default(TDebugState);
  Check('dpStopped without session -> no-debug-session (session wins)',
    (not TDebugPolicy.DebugGuard(LState, dpStopped, LReason)) and
    (LReason = 'no-debug-session'));
  LState.HasSession := True;
  LState.Stopped := False;
  Check('dpStopped while running -> process-running',
    (not TDebugPolicy.DebugGuard(LState, dpStopped, LReason)) and
    (LReason = 'process-running'));
  LState.Stopped := True;
  Check('dpStopped while stopped passes',
    TDebugPolicy.DebugGuard(LState, dpStopped, LReason) and (LReason = ''));

  // State vocabulary the FlowGuide loop chains on.
  LState := Default(TDebugState);
  Check('format: no session', TDebugPolicy.FormatDebugState(LState) = 'no-debug-session');
  LState.HasSession := True;
  Check('format: running', TDebugPolicy.FormatDebugState(LState) = 'running');
  LState.Stopped := True;
  LState.StopFile := 'Unit1.pas';
  LState.StopLine := 42;
  LState.ThreadId := 1234;
  Check('format: stopped-at with source',
    TDebugPolicy.FormatDebugState(LState) = 'stopped-at Unit1.pas:42 (thread 1234)');
  LState.StopFile := '';
  Check('format: stopped with no source',
    TDebugPolicy.FormatDebugState(LState) = 'stopped (no source; thread 1234)');

  // Breakable-line snapping.
  Check('snap: empty set keeps the requested line',
    TDebugPolicy.SnapBreakableLine(10, []) = 10);
  Check('snap: already breakable is unchanged',
    TDebugPolicy.SnapBreakableLine(10, [5, 10, 15]) = 10);
  Check('snap: moves to the nearest breakable line',
    TDebugPolicy.SnapBreakableLine(11, [5, 10, 15]) = 10);
  Check('snap: tie resolves to the lower line',
    TDebugPolicy.SnapBreakableLine(12, [10, 14]) = 10);
  Check('snap: unsorted input still finds the nearest',
    TDebugPolicy.SnapBreakableLine(11, [15, 5, 10]) = 10);

  // Evaluate-result cleanup (the CnPack CropDebugQuotaStr caveat: a quota-
  // cropped value can carry an unbalanced trailing quote).
  Writeln('-- NormalizeEvalResult (deferred-eval cleanup) --');
  Check('plain value untouched', TDebugPolicy.NormalizeEvalResult('42') = '42');
  Check('balanced quotes untouched',
    TDebugPolicy.NormalizeEvalResult(#39'abc'#39) = #39'abc'#39);
  Check('unbalanced trailing quote dropped',
    TDebugPolicy.NormalizeEvalResult(#39'abc'#39#39) = #39'abc'#39);
  Check('odd quotes but no trailing quote untouched',
    TDebugPolicy.NormalizeEvalResult(#39'abc') = #39'abc');
  Check('trailing NULs + blanks trimmed',
    TDebugPolicy.NormalizeEvalResult('42  '#0#0) = '42');
  Check('empty stays empty', TDebugPolicy.NormalizeEvalResult('') = '');

  // Call-stack frame rendering.
  Writeln('-- FormatCallFrame (GetCallStack frames) --');
  Check('frame with source = header  file:line',
    TDebugPolicy.FormatCallFrame('TFoo.Bar', 'C:\p\Unit1.pas', 10) =
      'TFoo.Bar  C:\p\Unit1.pas:10');
  Check('frame without source = header only (FileName empty per ToolsAPI)',
    TDebugPolicy.FormatCallFrame('ntdll.KiUserCallbackDispatcher', '', 0) =
      'ntdll.KiUserCallbackDispatcher');

  // Thread-line rendering.
  Writeln('-- FormatThreadLine (ListThreads lines) --');
  Check('full line: id state name at file:line (current)',
    TDebugPolicy.FormatThreadLine(1234, 'Main', 'stopped', 'U1.pas', 42, True) =
      'thread 1234 stopped name="Main" at U1.pas:42 (current)');
  Check('minimal line: id + state only',
    TDebugPolicy.FormatThreadLine(8, '', 'blocked', '', 0, False) = 'thread 8 blocked');
  Check('no source keeps name, drops at-part',
    TDebugPolicy.FormatThreadLine(9, 'Worker', 'runnable', '', 0, False) =
      'thread 9 runnable name="Worker"');

  // Breakpoint identity (GExperts rule: full path FIRST, basename fallback).
  Writeln('-- MatchBreakpointFile (breakpoint identity) --');
  Check('identical full paths -> bfmFullPath',
    TDebugPolicy.MatchBreakpointFile('C:\p\Unit1.pas', 'C:\p\Unit1.pas') = bfmFullPath);
  Check('case-different full paths -> bfmFullPath (SameFileName)',
    TDebugPolicy.MatchBreakpointFile('C:\P\UNIT1.PAS', 'c:\p\unit1.pas') = bfmFullPath);
  Check('same basename, different dirs -> bfmBaseName only',
    TDebugPolicy.MatchBreakpointFile('C:\a\Unit1.pas', 'C:\b\Unit1.pas') = bfmBaseName);
  Check('bare unit name vs full path -> bfmBaseName',
    TDebugPolicy.MatchBreakpointFile('C:\p\Unit1.pas', 'Unit1.pas') = bfmBaseName);
  Check('different names -> bfmNone',
    TDebugPolicy.MatchBreakpointFile('C:\p\Unit1.pas', 'C:\p\Unit2.pas') = bfmNone);

  // Breakpoint-line rendering (ListBreakpoints vocabulary, tracepoint-aware).
  Writeln('-- FormatBreakpointLine (ListBreakpoints lines) --');
  Check('plain enabled breakpoint = file:line only',
    TDebugPolicy.FormatBreakpointLine('Unit1.pas', 42, True, '', 0, True, '') =
      'Unit1.pas:42');
  Check('disabled marker',
    TDebugPolicy.FormatBreakpointLine('Unit1.pas', 42, False, '', 0, True, '') =
      'Unit1.pas:42 disabled');
  Check('condition + pass count render in order',
    TDebugPolicy.FormatBreakpointLine('Unit1.pas', 42, True, 'I > 5', 3, True, '') =
      'Unit1.pas:42 if I > 5 pass 3');
  Check('zero pass count renders nothing',
    TDebugPolicy.FormatBreakpointLine('Unit1.pas', 42, True, '', 0, True, '') =
      'Unit1.pas:42');
  Check('tracepoint = log message + (tracepoint) marker',
    TDebugPolicy.FormatBreakpointLine('Unit1.pas', 42, True, '', 0, False, 'hit here') =
      'Unit1.pas:42 log "hit here" (tracepoint)');
  Check('full line: disabled + if + pass + log + tracepoint',
    TDebugPolicy.FormatBreakpointLine('U.pas', 7, False, 'X = 1', 2, False, 'm') =
      'U.pas:7 disabled if X = 1 pass 2 log "m" (tracepoint)');

  // Evaluator string unquoting (GetExceptionInfo class/message cleanup).
  Writeln('-- UnquoteEvalString (evaluator string values) --');
  Check('quoted value unquoted',
    TDebugPolicy.UnquoteEvalString(#39'EAbort'#39) = 'EAbort');
  Check('embedded doubled quotes un-doubled',
    TDebugPolicy.UnquoteEvalString(#39'it'#39#39's'#39) = 'it'#39's');
  Check('unquoted value untouched', TDebugPolicy.UnquoteEvalString('42') = '42');
  Check('single lone quote untouched', TDebugPolicy.UnquoteEvalString(#39) = #39);
  Check('empty quoted -> empty', TDebugPolicy.UnquoteEvalString(#39#39) = '');
  Check('empty stays empty', TDebugPolicy.UnquoteEvalString('') = '');

  // FormatSourceContext: the code AT the stop (current line marked, context).
  Writeln('-- FormatSourceContext (agent sees the line it is on) --');
  // 5-line source; stop on line 3, radius 1 -> lines 2,3,4; line 3 marked '>'.
  Check('marks the current line',
    Pos('> 3: three', TDebugPolicy.FormatSourceContext(
      'one'#10'two'#10'three'#10'four'#10'five', 3, 1)) > 0);
  Check('includes the neighbour lines',
    (Pos('  2: two', TDebugPolicy.FormatSourceContext(
      'one'#10'two'#10'three'#10'four'#10'five', 3, 1)) > 0) and
    (Pos('  4: four', TDebugPolicy.FormatSourceContext(
      'one'#10'two'#10'three'#10'four'#10'five', 3, 1)) > 0));
  Check('does NOT reach beyond the radius',
    Pos('1: one', TDebugPolicy.FormatSourceContext(
      'one'#10'two'#10'three'#10'four'#10'five', 3, 1)) = 0);
  Check('clamps at the first line',
    Pos('> 1: one', TDebugPolicy.FormatSourceContext(
      'one'#10'two'#10'three', 1, 3)) > 0);
  Check('handles CRLF sources',
    Pos('> 2: two', TDebugPolicy.FormatSourceContext(
      'one'#13#10'two'#13#10'three', 2, 1)) > 0);
  Check('line beyond EOF -> empty',
    TDebugPolicy.FormatSourceContext('one'#10'two', 9, 2) = '');
  Check('empty source -> empty', TDebugPolicy.FormatSourceContext('', 1, 2) = '');
end;

function _HasLocal(const ALocals: TArray<TDebugLocal>;
  const AName: string; const AKind: TDebugLocalKind): Boolean;
var
  L: TDebugLocal;
begin
  Result := False;
  for L in ALocals do
    if SameText(L.Name, AName) and (L.Kind = AKind) then
      Exit(True);
end;

// Builds a synthetic file of N numbered lines with one line changed at AChange
// (1-based), then diffs the two — proving the prefix/suffix trim keeps a
// deep-in-a-large-file edit cheap AND that it renders as ONE tiny hunk.
procedure DiffLargeOneLineEdit;
const
  N = 8000;
var
  LOldB, LNewB: TStringBuilder;
  LFor: Integer;
  LOld, LNew, LPatch: string;
begin
  LOldB := TStringBuilder.Create;
  LNewB := TStringBuilder.Create;
  try
    for LFor := 1 to N do
    begin
      LOldB.Append('line ').Append(LFor).Append(#10);
      if LFor = 4000 then
        LNewB.Append('CHANGED ').Append(LFor).Append(#10)
      else
        LNewB.Append('line ').Append(LFor).Append(#10);
    end;
    LOld := LOldB.ToString;
    LNew := LNewB.ToString;
  finally
    LOldB.Free;
    LNewB.Free;
  end;
  LPatch := BuildUnifiedDiff(LOld, LNew, 'HEAD', 'BUF', 3);
  Check('large: one-line edit in 8000 lines is one small hunk',
    (Pos('@@ -3997,7 +3997,7 @@', LPatch) > 0)
    and (Pos('-line 4000'#10, LPatch) > 0)
    and (Pos('+CHANGED 4000'#10, LPatch) > 0));
  // Exactly one hunk header — the trim must not fragment it, and the patch stays
  // tiny (a few context lines) rather than echoing the whole 8000-line file.
  Check('large: exactly one small hunk (trim kept it cheap)',
    (Length(LPatch) < 2000) and (CountSub(LPatch, '@@ -') = 1));
end;

// REGRESSION (audit bug 5): only the trailing newline changed.
procedure DiffFinalNewline;
var
  LPatch: string;
  LEndsNL: Boolean;
begin
  Check('split: text without trailing newline reports it',
    (SplitTextLinesEx('a'#10'b', LEndsNL) <> nil) and (not LEndsNL));
  Check('split: text with trailing newline reports it',
    (SplitTextLinesEx('a'#10'b'#10, LEndsNL) <> nil) and LEndsNL);
  LPatch := BuildUnifiedDiff('a'#10'b'#10'c'#10, 'a'#10'b'#10'c', 'L', 'R', 3);
  Check('final-newline-only change is NOT invisible', LPatch <> '');
  Check('final-newline change carries the no-newline marker',
    Pos(NO_NEWLINE_MARKER, LPatch) > 0);
  Check('final-newline change shows c on both sides',
    (Pos('-c'#10, LPatch) > 0) and (Pos('+c'#10, LPatch) > 0));
end;

// REGRESSION (audit bug 2): a pathological all-lines-differ input must REFUSE
// with 'diff-too-large' — never OOM, never a raw exception.
procedure DiffHardCap;
var
  LOldB, LNewB: TStringBuilder;
  LFor: Integer;
  LPatch, LReason: string;
  LOk: Boolean;
begin
  LOldB := TStringBuilder.Create;
  LNewB := TStringBuilder.Create;
  try
    // 4000 lines, EVERY one different -> edit distance 8000 > MAX_EDIT_DISTANCE.
    for LFor := 1 to 4000 do
    begin
      LOldB.Append('old-').Append(LFor).Append(#10);
      LNewB.Append('new-').Append(LFor).Append(#10);
    end;
    LOk := TryBuildUnifiedDiff(LOldB.ToString, LNewB.ToString,
      'L', 'R', 3, LPatch, LReason);
  finally
    LOldB.Free;
    LNewB.Free;
  end;
  Check('hard-cap: pathological diff refuses instead of OOM', not LOk);
  Check('hard-cap: reason is the machine-actionable diff-too-large',
    LReason = 'diff-too-large');
  Check('hard-cap: no partial patch leaks out', LPatch = '');
end;

// --- Unified diff (Aefos.MCP.UnifiedDiff) -----------------------------------
// The pure half of the IDE-only VCS group: the buffer-vs-HEAD patch is rendered
// here, so every hunk-boundary decision is asserted headless.
procedure Test_UnifiedDiff;
var
  LLines: TArray<string>;
  LPatch: string;
  LOps: TArray<TDiffOp>;
begin
  Writeln('-- UnifiedDiff --');

  LLines := SplitTextLines('a'#10'b'#10'c');
  Check('split: 3 lines', (Length(LLines) = 3) and (LLines[2] = 'c'));
  LLines := SplitTextLines('a'#10);
  Check('split: trailing newline is not a phantom line', Length(LLines) = 1);
  Check('split: empty text has no lines', Length(SplitTextLines('')) = 0);
  LLines := SplitTextLines('a'#13#10'b'#13'c');
  Check('split: CRLF + lone CR normalize', (Length(LLines) = 3)
    and (LLines[0] = 'a') and (LLines[1] = 'b') and (LLines[2] = 'c'));

  LOps := DiffLines(SplitTextLines('a'#10'b'), SplitTextLines('a'#10'b'));
  Check('diff: identical -> all equal', (Length(LOps) = 2)
    and (LOps[0].Kind = dokEqual) and (LOps[1].Kind = dokEqual));

  Check('patch: identical -> empty',
    BuildUnifiedDiff('a'#10'b'#10, 'a'#10'b'#10, 'L', 'R', 3) = '');
  Check('patch: line-ending-only change -> empty',
    BuildUnifiedDiff('a'#13#10'b'#13#10, 'a'#10'b'#10, 'L', 'R', 3) = '');

  LPatch := BuildUnifiedDiff('a'#10'b'#10'c'#10, 'a'#10'B'#10'c'#10,
    'HEAD:u.pas', 'BUFFER:u.pas', 1);
  Check('patch: headers', Pos('--- HEAD:u.pas'#10'+++ BUFFER:u.pas'#10,
    LPatch) = 1);
  Check('patch: single substitution hunk',
    LPatch = '--- HEAD:u.pas'#10 +
             '+++ BUFFER:u.pas'#10 +
             '@@ -1,3 +1,3 @@'#10 +
             ' a'#10 +
             '-b'#10 +
             '+B'#10 +
             ' c'#10);

  LPatch := BuildUnifiedDiff('b'#10, 'a'#10'b'#10, 'L', 'R', 0);
  Check('patch: insert at start anchors the old side at 0',
    Pos('@@ -0,0 +1,1 @@'#10'+a'#10, LPatch) > 0);

  LPatch := BuildUnifiedDiff('a'#10, '', 'L', 'R', 0);
  Check('patch: delete-everything anchors the new side at 0',
    Pos('@@ -1,1 +0,0 @@'#10'-a'#10, LPatch) > 0);

  LPatch := BuildUnifiedDiff('', 'a'#10, 'L', 'R', 3);
  Check('patch: create-from-empty is one insert hunk',
    Pos('@@ -0,0 +1,1 @@'#10'+a'#10, LPatch) > 0);

  // Two changes far apart (10 equal lines between them) with context 1 must
  // become TWO hunks and must never emit the same context line twice.
  LPatch := BuildUnifiedDiff(
    'x1'#10'e1'#10'e2'#10'e3'#10'e4'#10'e5'#10'e6'#10'e7'#10'e8'#10'e9'#10'x2'#10,
    'y1'#10'e1'#10'e2'#10'e3'#10'e4'#10'e5'#10'e6'#10'e7'#10'e8'#10'e9'#10'y2'#10,
    'L', 'R', 1);
  Check('patch: distant changes split into two hunks',
    (Pos('@@ -1,2 +1,2 @@', LPatch) > 0)
    and (Pos('@@ -10,2 +10,2 @@', LPatch) > 0));
  Check('patch: no duplicated context line across hunks',
    (Pos(' e1', LPatch) > 0) and (Pos(' e9', LPatch) > 0)
    and (Pos(' e5', LPatch) = 0));

  // Adjacent changes (gap <= 2*context) stay in ONE hunk — otherwise their
  // context windows would overlap and repeat lines.
  LPatch := BuildUnifiedDiff('a'#10'k'#10'b'#10, 'A'#10'k'#10'B'#10,
    'L', 'R', 3);
  Check('patch: near changes share one hunk',
    (Pos('@@ -1,3 +1,3 @@', LPatch) > 0) and (Pos('@@ -3', LPatch) = 0));

  // A one-line edit deep inside a large file must stay cheap after the
  // prefix/suffix trim — and must be exactly one small hunk, not a rewrite.
  DiffLargeOneLineEdit;

  // REGRESSION (audit bug 5): a change that ONLY drops the final newline must
  // produce a patch (with the marker), not a silent empty "not dirty".
  DiffFinalNewline;

  // REGRESSION (audit bug 2): a pathological all-lines-differ input must REFUSE
  // with 'diff-too-large', never OOM and never a raw exception.
  DiffHardCap;

  // REGRESSION (audit bug 3): the new file the agent just wrote (empty HEAD)
  // renders as one whole-file addition, exactly like `git diff` would show it.
  LPatch := BuildUnifiedDiff('', 'line1'#10'line2'#10'line3'#10,
    'HEAD (new file)', 'BUFFER:new.pas', 3);
  Check('patch: new file (empty HEAD) is one whole-file addition',
    (Pos('@@ -0,0 +1,3 @@'#10, LPatch) > 0)
    and (Pos('+line1'#10, LPatch) > 0) and (Pos('+line3'#10, LPatch) > 0)
    and (Pos(#10'-', LPatch) = 0));  // no deletion body lines (only the --- hdr)
end;

// REGRESSION (audit bug 1): `git show` returns the COMMITTED BYTES of a file.
// A legacy cp1252 `.pas` with no BOM must decode to correct text, not mojibake,
// or every accented line diffs as changed against the correctly-loaded buffer.
procedure Test_DecodeSourceBytes;
var
  LBytes: TBytes;
begin
  Writeln('-- DecodeSourceBytes (git show bytes) --');

  // 'Ação' in cp1252: A(41) c-cedilla(E7) a-tilde(E3) o(6F).
  LBytes := TBytes.Create($2F, $2F, $20, $41, $E7, $E3, $6F);  // "// Ação"
  Check('cp1252 no-BOM decodes to correct accents',
    DecodeSourceBytes(LBytes) = '// A' + #$00E7 + #$00E3 + 'o');
  Check('cp1252 does NOT mojibake into U+FFFD',
    Pos(#$FFFD, DecodeSourceBytes(LBytes)) = 0);

  // The SAME text as UTF-8 (no BOM): c-cedilla=C3A7, a-tilde=C3A3.
  LBytes := TBytes.Create($2F, $2F, $20, $41, $C3, $A7, $C3, $A3, $6F);
  Check('valid UTF-8 no-BOM stays UTF-8',
    DecodeSourceBytes(LBytes) = '// A' + #$00E7 + #$00E3 + 'o');

  // UTF-8 with BOM — BOM stripped, no phantom U+FEFF on line 1.
  LBytes := TBytes.Create($EF, $BB, $BF, $41, $42);
  Check('UTF-8 BOM stripped', DecodeSourceBytes(LBytes) = 'AB');

  // UTF-16 LE BOM.
  LBytes := TBytes.Create($FF, $FE, $41, $00, $42, $00);
  Check('UTF-16 LE BOM decodes', DecodeSourceBytes(LBytes) = 'AB');

  Check('empty bytes -> empty', DecodeSourceBytes(nil) = '');

  // Pure ASCII is valid UTF-8 and must round-trip untouched.
  LBytes := TBytes.Create($68, $69);
  Check('ascii round-trips', DecodeSourceBytes(LBytes) = 'hi');
end;


procedure Test_DebugLocals;
const
  CSrc =
    'unit U1;'#10 +
    'interface'#10 +
    'procedure Standalone(const A: Integer; var B: string);'#10 +
    'implementation'#10 +
    ''#10 +
    'procedure Standalone(const A: Integer; var B: string);'#10 +  // line 6
    'var'#10 +
    '  I, J: Integer;'#10 +
    '  S: string; // trailing comment'#10 +
    'begin'#10 +
    '  I := A;'#10 +                                                // line 11
    'end;'#10 +
    ''#10 +
    'function TFoo.Calc(X: Double): Double;'#10 +                   // line 14
    'const'#10 +
    '  CMax = 10;'#10 +
    'var'#10 +
    '  LTotal: Double;'#10 +
    'begin'#10 +
    '  LTotal := X * CMax;'#10 +                                    // line 20
    '  Result := LTotal;'#10 +
    'end;'#10;
var
  LLocals: TArray<TDebugLocal>;
begin
  Writeln('-- DebugLocals (locals-from-source, the OTA locals GAP) --');

  // Standalone procedure at line 11: params + vars, NO Self.
  LLocals := ExtractLocalsAtLine(CSrc, 11);
  Check('standalone: param A found', _HasLocal(LLocals, 'A', dlParam));
  Check('standalone: var param B found', _HasLocal(LLocals, 'B', dlParam));
  Check('standalone: vars I,J,S found',
    _HasLocal(LLocals, 'I', dlVar) and _HasLocal(LLocals, 'J', dlVar) and
    _HasLocal(LLocals, 'S', dlVar));
  Check('standalone: no Self', not _HasLocal(LLocals, 'Self', dlSelf));

  // Method at line 20: Self + param + const + var + implicit Result.
  LLocals := ExtractLocalsAtLine(CSrc, 20);
  Check('method: implicit Self', _HasLocal(LLocals, 'Self', dlSelf));
  Check('method: param X', _HasLocal(LLocals, 'X', dlParam));
  Check('method: const CMax', _HasLocal(LLocals, 'CMax', dlVar));
  Check('method: var LTotal', _HasLocal(LLocals, 'LTotal', dlVar));
  Check('method: implicit Result', _HasLocal(LLocals, 'Result', dlVar));
  Check('method: does NOT leak the other routine''s locals',
    not _HasLocal(LLocals, 'I', dlVar));

  // Degradation: line outside any body / bad input.
  Check('line 1 (unit head) yields empty',
    Length(ExtractLocalsAtLine(CSrc, 1)) = 0);
  Check('empty source yields empty',
    Length(ExtractLocalsAtLine('', 5)) = 0);
  Check('line beyond EOF yields empty',
    Length(ExtractLocalsAtLine(CSrc, 999)) = 0);
end;

procedure Test_BuiltInCommands;
var
  LCmd: TBuiltInCommand;
  LArgs: string;
  LFound: Boolean;
  LEntry: TBuiltInCommand;
  LHasModernize: Boolean;
begin
  Writeln('-- BuiltInCommands (/modernize drives the live designer) --');

  // /modernize is registered, agentic, forces Agent, and carries a guide.
  LFound := FindBuiltInCommand('modernize', LCmd, LArgs);
  Check('modernize is a known built-in', LFound);
  Check('modernize is agentic', LCmd.Kind = bikAgentic);
  Check('modernize forces Agent', LCmd.ForcesAgent);
  Check('modernize carries a non-empty guide', LCmd.Guide <> '');

  // The guide must steer the agent to APPLY in the designer (the edge over
  // suggest-only assistants), not to hand-write the form or use FormCreate.
  Check('guide drives the designer (SetComponentProperty)',
    Pos('SetComponentProperty', LCmd.Guide) > 0);
  Check('guide opens the designer first',
    Pos('OpenFormDesigner', LCmd.Guide) > 0);
  Check('guide forbids static look in FormCreate',
    Pos('FormCreate', LCmd.Guide) > 0);
  Check('guide preserves behaviour (no rename/remove)',
    Pos('do NOT rename', LCmd.Guide) > 0);

  // Trailing args after the name are captured (parity with the other commands).
  Check('modernize with trailing text parses',
    FindBuiltInCommand('modernize make it flat', LCmd, LArgs) and
    (LArgs = 'make it flat'));

  // The table stays self-consistent: exactly one 'modernize', and every agentic
  // entry that forces Agent has a guide body.
  LHasModernize := False;
  for LEntry in BuiltInCommands do
  begin
    if SameText(LEntry.Name, 'modernize') then
      LHasModernize := True;
    if (LEntry.Kind = bikAgentic) and LEntry.ForcesAgent then
      Check('agentic+forces-agent entry "' + LEntry.Name + '" has a guide',
        LEntry.Guide <> '');
  end;
  Check('exactly the modernize entry is present', LHasModernize);
end;

procedure Test_CliFailureHints;
begin
  Writeln('-- Cli failure hints + model sanitise (stability guard) --');

  // SanitizeModelForCli: strips a trailing " (annotation)" that would reach the
  // CLI verbatim (the "gemini-3.5-flash (Low)" 400).
  Check('strips " (Low)" annotation',
    SanitizeModelForCli('gemini-3.5-flash (Low)') = 'gemini-3.5-flash');
  Check('strips " (High)" annotation',
    SanitizeModelForCli('gemini-2.5-pro (High)') = 'gemini-2.5-pro');
  Check('plain model untouched',
    SanitizeModelForCli('gemini-2.5-flash') = 'gemini-2.5-flash');
  Check('ollama-style tag untouched',
    SanitizeModelForCli('minimax-m3:cloud') = 'minimax-m3:cloud');
  Check('empty stays empty', SanitizeModelForCli('') = '');
  Check('outer whitespace trimmed',
    SanitizeModelForCli('  gpt-5.4-mini  ') = 'gpt-5.4-mini');
  Check('only the LAST annotation is stripped',
    SanitizeModelForCli('weird (a) (b)') = 'weird (a)');

  // ClassifyCliFailure: cryptic provider dumps -> one actionable English line.
  Check('quota wall -> hint',
    Pos('quota', LowerCase(ClassifyCliFailure(
      'X [API Error: You have exhausted your daily quota on this model.]'))) > 0);
  Check('dead OAuth -> points to API key',
    Pos('api key', LowerCase(ClassifyCliFailure(
      'This client is no longer supported for Gemini Code Assist for individuals.'))) > 0);
  Check('invalid model -> hint',
    ClassifyCliFailure('Error: unknown model "gemini-3.5-flash"') <> '');
  Check('auth 403 -> hint',
    ClassifyCliFailure('request failed { status: 403 } permission_denied') <> '');
  Check('benign output -> no hint (no false alarm)',
    ClassifyCliFailure('Build succeeded. 0 errors.') = '');
  Check('empty output -> no hint', ClassifyCliFailure('') = '');
end;

procedure Test_SessionSaveGuard;
begin
  Writeln('-- SessionSaveWouldClobber (resume-then-save corruption guard) --');
  // The corruption case: a real conversation (count>0) but an empty record.
  Check('count>0 + "[]" would clobber',
    SessionSaveWouldClobber('[]', 4));
  Check('count>0 + "" would clobber',
    SessionSaveWouldClobber('', 1));
  Check('count>0 + whitespace-only would clobber',
    SessionSaveWouldClobber('   ', 2));
  // Safe cases: real messages, or a genuinely-empty new session (count 0).
  Check('count>0 + real messages is safe',
    not SessionSaveWouldClobber('[{"role":"user","text":"hi"}]', 1));
  Check('count 0 + "[]" is safe (blank new session)',
    not SessionSaveWouldClobber('[]', 0));
  Check('count 0 + "" is safe',
    not SessionSaveWouldClobber('', 0));
end;

procedure Test_AgentCatalog;
var
  LTools: TArray<TMcpToolDef>;
  LExpanded: TArray<string>;
  LText, LJson, LPre: string;
  LIsErr: Boolean;
begin
  Writeln('-- Agent catalog economy (schema-on-demand, harness P0-1) --');
  SetLength(LTools, 3);
  LTools[0].Name := 'AddComponent';
  LTools[0].Description := 'Adds a component to the live form. Much more prose follows here.';
  LTools[0].InputSchemaJson := '{"type":"object","properties":{"unit":{"type":"string"}}}';
  LTools[1].Name := 'ReadUnit';
  LTools[1].Description := 'Reads the source of a Delphi unit.';
  LTools[1].InputSchemaJson := '{"type":"object"}';
  LTools[2].Name := 'RunBuild';
  LTools[2].Description := 'Builds the active project.';
  LTools[2].InputSchemaJson := '{"type":"object"}';

  LPre := TAgentCatalog.BuildPreamble(LTools);
  Check('preamble opens with the marker', Pos(TAgentCatalog.PreambleMarker, LPre) = 1);
  Check('preamble lists every tool',
    (Pos('AddComponent', LPre) > 0) and (Pos('ReadUnit', LPre) > 0) and
    (Pos('RunBuild', LPre) > 0));
  Check('preamble teaches load-then-call', Pos(CGetToolSchemaName, LPre) > 0);
  Check('summary cut at first sentence', Pos('more prose', LPre) = 0);

  LExpanded := nil;
  LJson := TAgentCatalog.BuildCompactToolsJson(LTools, LExpanded);
  Check('compact json carries ONLY the meta-tool',
    (Pos(CGetToolSchemaName, LJson) > 0) and (Pos('AddComponent', LJson) = 0));

  LIsErr := TAgentCatalog.HandleGetToolSchema(LTools, '{"name":"AddComponent"}', LExpanded, LText);
  Check('exact load succeeds', not LIsErr);
  Check('exact load returns the schema', Pos('"unit"', LText) > 0);
  Check('exact load expands the set',
    (Length(LExpanded) = 1) and (LExpanded[0] = 'AddComponent'));
  LJson := TAgentCatalog.BuildCompactToolsJson(LTools, LExpanded);
  Check('loaded tool joins the tools array', Pos('AddComponent', LJson) > 0);
  Check('unloaded ones still absent', Pos('RunBuild', LJson) = 0);

  LIsErr := TAgentCatalog.HandleGetToolSchema(LTools, '{"name":"addcomponent"}', LExpanded, LText);
  Check('re-load (case-insensitive) dedups', (not LIsErr) and (Length(LExpanded) = 1));

  LIsErr := TAgentCatalog.HandleGetToolSchema(LTools, '{"query":"build"}', LExpanded, LText);
  Check('query search finds by name', (not LIsErr) and (Pos('RunBuild', LText) > 0));
  Check('query does NOT expand', Length(LExpanded) = 1);
  LIsErr := TAgentCatalog.HandleGetToolSchema(LTools, '{"name":"NoSuchTool"}', LExpanded, LText);
  Check('unknown name errors with guidance', LIsErr and (Pos('query', LText) > 0));
  LIsErr := TAgentCatalog.HandleGetToolSchema(LTools, '{}', LExpanded, LText);
  Check('no args is an actionable error', LIsErr);
end;

procedure Test_AgentCompaction;
var
  LMsgs, LLead, LHead, LTail, LReq: TArray<TOllamaMessage>;
  I: Integer;
  LSum: TOllamaMessage;
begin
  Writeln('-- Agent context compaction (harness P0-3) --');
  Check('tokens ~ chars/4', TAgentCompaction.ApproxMessagesTokens(
    [TOllamaMessage.New('user', StringOfChar('a', 400))]) >= 100);
  Check('no window => never needed', not TAgentCompaction.IsNeeded(1000000, 0));
  Check('below threshold => not needed', not TAgentCompaction.IsNeeded(69, 100));
  Check('at threshold => needed', TAgentCompaction.IsNeeded(70, 100));

  LMsgs := [TOllamaMessage.New('system', 'sys prompt')];
  for I := 1 to 10 do
    LMsgs := LMsgs + [TOllamaMessage.New('user', 'u' + IntToStr(I)),
      TOllamaMessage.New('assistant', 'a' + IntToStr(I))];
  Check('split succeeds on a long history',
    TAgentCompaction.Split(LMsgs, 4, LLead, LHead, LTail));
  Check('leading system preserved',
    (Length(LLead) = 1) and (LLead[0].Role = 'system'));
  Check('tail is the last 4',
    (Length(LTail) = 4) and (LTail[3].Content = 'a10'));
  Check('head is the middle', Length(LHead) = Length(LMsgs) - 1 - 4);

  LMsgs := [TOllamaMessage.New('system', 's')];
  for I := 1 to 8 do
    LMsgs := LMsgs + [TOllamaMessage.New('user', 'u'),
      TOllamaMessage.New('assistant', 'a')];
  LMsgs := LMsgs + [TOllamaMessage.NewAssistantToolCalls('',
    '[{"function":{"name":"X","arguments":{}}}]'),
    TOllamaMessage.NewToolResult('X', 'result'),
    TOllamaMessage.New('assistant', 'done')];
  Check('split ok around a tool pair',
    TAgentCompaction.Split(LMsgs, 2, LLead, LHead, LTail));
  Check('tail never opens on a tool result', not SameText(LTail[0].Role, 'tool'));

  Check('small history not compacted', not TAgentCompaction.Split(
    [TOllamaMessage.New('system', 's'), TOllamaMessage.New('user', 'u'),
     TOllamaMessage.New('assistant', 'a')], 8, LLead, LHead, LTail));

  LReq := TAgentCompaction.BuildRequestMessages(
    [TOllamaMessage.New('user', 'fix the bug'),
     TOllamaMessage.NewToolResult('ReadUnit', 'unit source')]);
  Check('summary request is one user message',
    (Length(LReq) = 1) and (LReq[0].Role = 'user'));
  Check('summary request carries the transcript',
    (Pos('fix the bug', LReq[0].Content) > 0) and
    (Pos('[tool:ReadUnit]', LReq[0].Content) > 0));
  LSum := TAgentCompaction.MakeSummaryMessage('the brief');
  Check('summary message is system + marked',
    (LSum.Role = 'system') and (Pos(TAgentCompaction.SummaryMessageMarker, LSum.Content) = 1) and
    (Pos('the brief', LSum.Content) > 0));

  // Capability: the /api/show window parse feeding auto-compaction.
  Check('context window parsed from model_info',
    TAgentCapabilityProbe.ParseContextWindow('{"model_info":{"llama.context_length":131072}}') = 131072);
  Check('no model_info => 0', TAgentCapabilityProbe.ParseContextWindow('{}') = 0);
  Check('garbage body => 0', TAgentCapabilityProbe.ParseContextWindow('nope') = 0);
end;

procedure Test_AgentOrientation;
begin
  Writeln('-- Agent orientation snapshot (harness P0-2) --');
  Check('full line renders every part',
    TAgentOrientation.BuildLine(
      '{"project_name":"App1","project_path":"C:\\x","target_platform":"Win32"}',
      '{"name":"MainForm.pas","path":"C:\\x\\MainForm.pas"}',
      '{"state":"no-debug-session","hasSession":false,"stopped":false}',
      '{"branch":"main"}') =
    TAgentOrientation.Marker + ' project=App1 (Win32) | active file=MainForm.pas | ' +
    'debugger=no-debug-session | branch=main');
  Check('partial inputs degrade to omission',
    (Pos('project=', TAgentOrientation.BuildLine('', '{"name":"A.pas"}', '', '')) = 0) and
    (Pos('active file=A.pas', TAgentOrientation.BuildLine('', '{"name":"A.pas"}', '', '')) > 0));
  Check('branch accepts the value shape',
    Pos('branch=dev', TAgentOrientation.BuildLine('', '', '', '{"value":"dev"}')) > 0);
  Check('all empty => empty line', TAgentOrientation.BuildLine('', '', '', '') = '');
  Check('garbage json tolerated', TAgentOrientation.BuildLine('not json', '', '', '') = '');
end;

procedure Test_AgentHarnessLoop;
var
  LLoop: TAgentLoop;
  LMsgs: TArray<TOllamaMessage>;
  LCfg: TAgentLoopConfig;
  LRes: TAgentLoopResult;
  LTools: TArray<TMcpToolDef>;
  LExpanded: TArray<string>;
  I: Integer;
begin
  Writeln('-- Agent harness loop (provider re-eval + in-loop compaction) --');
  // P0-1 at loop level: the provider is re-read every hop, so a schema loaded
  // during hop 1 is offered in hop 2's request.
  SetLength(LTools, 2);
  LTools[0].Name := 'Alpha';
  LTools[0].Description := 'First tool.';
  LTools[0].InputSchemaJson := '{"type":"object"}';
  LTools[1].Name := 'Beta';
  LTools[1].Description := 'Second tool.';
  LTools[1].InputSchemaJson := '{"type":"object"}';
  LExpanded := nil;
  GLoopHop := 0; GLoopSentRequests := nil; GToolCancelAt := -1;
  GLoopCancelFlag := 0;
  GLoopScript := [
    MakeStep('', '[{"function":{"name":"GetToolSchema","arguments":{"name":"Alpha"}}}]', ''),
    MakeStep('done', '', '')];
  LCfg := Default(TAgentLoopConfig);
  LCfg.Model := 'm';
  LCfg.ToolsJsonProvider :=
    function: string
    begin
      Result := TAgentCatalog.BuildCompactToolsJson(LTools, LExpanded);
    end;
  LMsgs := [TOllamaMessage.New('user', 'go')];
  LLoop := TAgentLoop.Create(LoopStream,
    function(const AName, AArgumentsJson: string; out AResultText: string;
      out AIsError: Boolean; out AError: string): Boolean
    begin
      AError := '';
      if SameText(AName, CGetToolSchemaName) then
      begin
        AIsError := TAgentCatalog.HandleGetToolSchema(LTools, AArgumentsJson, LExpanded,
          AResultText);
        Result := True;
      end
      else
      begin
        AResultText := 'ran';
        AIsError := False;
        Result := True;
      end;
    end,
    nil, nil, @GLoopCancelFlag);
  try
    LRes := LLoop.Run(LMsgs, LCfg);
    Check('harness loop: ok', LRes.Ok);
    Check('hop1 offered only the meta-tool',
      (Pos(CGetToolSchemaName, GLoopSentRequests[0]) > 0) and
      (Pos('Alpha', GLoopSentRequests[0]) = 0));
    Check('hop2 carries the loaded schema',
      Pos('"Alpha"', GLoopSentRequests[1]) > 0);
  finally
    LLoop.Free;
  end;

  // P0-3 at loop level: an over-window history is summarized IN the loop; the
  // FIRST scripted stream answers the summary request, the SECOND the turn.
  GLoopHop := 0; GLoopSentRequests := nil; GLoopCancelFlag := 0;
  GLoopScript := [
    MakeStep('THE-BRIEF', '', ''),
    MakeStep('final', '', '')];
  LCfg := Default(TAgentLoopConfig);
  LCfg.Model := 'm';
  LCfg.CtxWindow := 50; // tiny: the history below is far past 70% of it
  LMsgs := [TOllamaMessage.New('system', 'sys')];
  for I := 1 to 10 do
    LMsgs := LMsgs + [TOllamaMessage.New('user', StringOfChar('u', 40)),
      TOllamaMessage.New('assistant', StringOfChar('a', 40))];
  LMsgs := LMsgs + [TOllamaMessage.New('user', 'now finish')];
  LLoop := TAgentLoop.Create(LoopStream, LoopExec, nil, nil, @GLoopCancelFlag);
  try
    LRes := LLoop.Run(LMsgs, LCfg);
    Check('compaction loop: ok + final', LRes.Ok and (LRes.FinalContent = 'final'));
    Check('compaction is an EXTRA stream, not an iteration', LRes.Iterations = 1);
    Check('summary request went out first',
      Pos('Summarize the following', GLoopSentRequests[0]) > 0);
    Check('summary message landed after the leading system',
      (LMsgs[0].Content = 'sys') and (LMsgs[1].Role = 'system') and
      (Pos(TAgentCompaction.SummaryMessageMarker, LMsgs[1].Content) = 1));
    Check('summary carries the brief', Pos('THE-BRIEF', LMsgs[1].Content) > 0);
  finally
    LLoop.Free;
  end;
end;

procedure Test_AgentAttachments;
var
  LPaths: TArray<string>;
  LMsg: TOllamaMessage;
  LReq, LB64, LTmp: string;
begin
  Writeln('-- Agent vision attachments (eyes for local models) --');
  LPaths := TAgentAttachments.ExtractImagePaths(
    'build this UI' + sLineBreak + sLineBreak + CAttachedFilesMarker +
    sLineBreak + 'C:\x\ds_paste_1.png' + sLineBreak + 'C:\x\shot.JPG' +
    sLineBreak + sLineBreak + 'trailing prose');
  Check('marker block yields both image paths',
    (Length(LPaths) = 2) and LPaths[0].EndsWith('.png') and
    (LowerCase(LPaths[1]).EndsWith('.jpg')));
  Check('no marker => none',
    Length(TAgentAttachments.ExtractImagePaths('plain prompt C:\a.png')) = 0);
  Check('non-image lines end the block',
    Length(TAgentAttachments.ExtractImagePaths(CAttachedFilesMarker + sLineBreak +
      'C:\x\a.txt' + sLineBreak + 'C:\x\b.png')) = 0);
  Check('image extension gate', TAgentAttachments.IsImagePath('C:\a\b.webp') and
    (not TAgentAttachments.IsImagePath('C:\a\b.pas')));

  // Loader round-trip via a real temp file.
  LTmp := TPath.Combine(TPath.GetTempPath,
    'aefos-attach-test.png');
  TFile.WriteAllBytes(LTmp, TBytes.Create($89, $50, $4E, $47));
  try
    Check('loader: file -> base64', TAgentAttachments.LoadImageBase64(LTmp, LB64) and
      (LB64 = 'iVBORw=='));
  finally
    TFile.Delete(LTmp);
  end;
  Check('loader: missing file is honest', not TAgentAttachments.LoadImageBase64(
    'C:\definitely\not\here.png', LB64));

  // Request builder rides the images member only when carried.
  LMsg := TOllamaMessage.New('user', 'look');
  LMsg.Images := ['QUJD'];
  LReq := OllamaBuildChatRequest('m', [LMsg], True, '', -1.0, 0);
  Check('request carries images', Pos('"images":["QUJD"]', LReq) > 0);
  LReq := OllamaBuildChatRequest('m',
    [TOllamaMessage.New('user', 'plain')], True, '', -1.0, 0);
  Check('plain message has no images member', Pos('"images"', LReq) = 0);
end;

procedure Test_McpServerMerge;
const
  CUser =
    '{"mcpServers":{"desktop-user":{"command":"pwsh","args":["-x"]},' +
    '"shared":{"command":"USER-WINS"}}}';
  CAddon =
    '{"mcpServers":{"desktop":{"command":"node","args":["d.js"]},' +
    '"shared":{"command":"ADDON-LOSES"}}}';
var
  LMerged: string;
  LKeys: TArray<string>;
begin
  Writeln('-- TMCPServerMerge.MergeServers / ServerKeysOf (FASE 0 addon MCP merge) --');

  // User-only: the addon aggregate is absent ('') => just the user's servers.
  LMerged := TMCPServerMerge.MergeServers(CUser, '');
  LKeys := TMCPServerMerge.ServerKeysOf(LMerged);
  Check('user-only: both user servers present',
    _ArgsHave(LKeys, 'desktop-user') and _ArgsHave(LKeys, 'shared'));
  Check('user-only: no addon server leaked', not _ArgsHave(LKeys, 'desktop'));

  // Addon-only: the user config is absent ('') => just the addon's servers.
  LMerged := TMCPServerMerge.MergeServers('', CAddon);
  LKeys := TMCPServerMerge.ServerKeysOf(LMerged);
  Check('addon-only: addon server present', _ArgsHave(LKeys, 'desktop'));
  Check('addon-only: exactly 2 keys (desktop + shared)', Length(LKeys) = 2);

  // Both sides, with a name collision on "shared": the USER wins.
  LMerged := TMCPServerMerge.MergeServers(CUser, CAddon);
  LKeys := TMCPServerMerge.ServerKeysOf(LMerged);
  Check('union: all three distinct names present',
    _ArgsHave(LKeys, 'desktop-user') and _ArgsHave(LKeys, 'desktop') and
    _ArgsHave(LKeys, 'shared'));
  Check('union: the collision key is not duplicated', Length(LKeys) = 3);
  Check('collision: USER value wins over the addon value',
    (Pos('USER-WINS', LMerged) > 0) and (Pos('ADDON-LOSES', LMerged) = 0));

  // Invalid addon aggregate => falls back to the user config; never raises.
  LMerged := TMCPServerMerge.MergeServers(CUser, 'not json {');
  LKeys := TMCPServerMerge.ServerKeysOf(LMerged);
  Check('invalid addon: user servers survive',
    _ArgsHave(LKeys, 'desktop-user') and _ArgsHave(LKeys, 'shared'));
  Check('invalid addon: no addon key sneaks in', not _ArgsHave(LKeys, 'desktop'));

  // Invalid USER config => falls back to the addon aggregate.
  LMerged := TMCPServerMerge.MergeServers('garbage', CAddon);
  Check('invalid user: addon servers survive',
    _ArgsHave(TMCPServerMerge.ServerKeysOf(LMerged), 'desktop'));

  // Both empty => the canonical empty doc, zero keys.
  LMerged := TMCPServerMerge.MergeServers('', '');
  Check('both empty: still a well-formed mcpServers doc',
    Pos('"mcpServers"', LMerged) > 0);
  Check('both empty: zero server keys', Length(TMCPServerMerge.ServerKeysOf(LMerged)) = 0);

  // A doc lacking an mcpServers object, or a non-object doc, contributes nothing.
  Check('doc missing mcpServers => no keys',
    Length(TMCPServerMerge.ServerKeysOf('{"other":1}')) = 0);
  Check('non-object json => no keys', Length(TMCPServerMerge.ServerKeysOf('[1,2,3]')) = 0);
end;

procedure Test_MergeAddonServersIntoDoc;
const
  // A realistic project .mcp.json: the aefos entry + a hand-written server that
  // collides with an addon's, plus an unrelated top-level key that MUST survive.
  CDoc =
    '{"other":{"keep":true},"mcpServers":{"aefos":{"command":"powershell"},' +
    '"shared":{"command":"DOC-WINS"}}}';
  CAddon =
    '{"mcpServers":{"aefos-desktop":{"command":"C:\\x\\AefosDesktopMcp.exe"},' +
    '"shared":{"command":"ADDON-LOSES"}}}';
var
  LMerged: string;
  LKeys: TArray<string>;
begin
  Writeln('-- TMCPServerMerge.MergeAddonServersIntoDoc (project .mcp.json addon leg) --');

  // Union into an existing doc: the live-test 2026-07-13 bug — aefos-desktop
  // must land in the project doc while everything already there survives.
  LMerged := TMCPServerMerge.MergeAddonServersIntoDoc(CDoc, CAddon);
  LKeys := TMCPServerMerge.ServerKeysOf(LMerged);
  Check('doc+addon: addon server merged in', _ArgsHave(LKeys, 'aefos-desktop'));
  Check('doc+addon: existing servers kept',
    _ArgsHave(LKeys, 'aefos') and _ArgsHave(LKeys, 'shared'));
  Check('doc+addon: collision key not duplicated', Length(LKeys) = 3);
  Check('doc+addon: the DOC value wins the collision',
    (Pos('DOC-WINS', LMerged) > 0) and (Pos('ADDON-LOSES', LMerged) = 0));
  Check('doc+addon: unrelated top-level key preserved',
    Pos('"other":{"keep":true}', LMerged) > 0);

  // Empty/malformed doc counts as the empty doc; the addon still lands.
  LMerged := TMCPServerMerge.MergeAddonServersIntoDoc('', CAddon);
  Check('empty doc: addon server present',
    _ArgsHave(TMCPServerMerge.ServerKeysOf(LMerged), 'aefos-desktop'));
  LMerged := TMCPServerMerge.MergeAddonServersIntoDoc('not json {', CAddon);
  Check('malformed doc: addon server present',
    _ArgsHave(TMCPServerMerge.ServerKeysOf(LMerged), 'aefos-desktop'));

  // Empty/malformed aggregate contributes nothing; the doc passes through.
  LMerged := TMCPServerMerge.MergeAddonServersIntoDoc(CDoc, '');
  LKeys := TMCPServerMerge.ServerKeysOf(LMerged);
  Check('empty addon: doc servers intact',
    _ArgsHave(LKeys, 'aefos') and _ArgsHave(LKeys, 'shared') and
    (Length(LKeys) = 2));
  LMerged := TMCPServerMerge.MergeAddonServersIntoDoc(CDoc, '[broken');
  Check('malformed addon: doc servers intact',
    Length(TMCPServerMerge.ServerKeysOf(LMerged)) = 2);

  // A non-object mcpServers value in the doc is replaced by a real object.
  LMerged := TMCPServerMerge.MergeAddonServersIntoDoc('{"mcpServers":5}', CAddon);
  Check('non-object mcpServers: replaced and addon absorbed',
    _ArgsHave(TMCPServerMerge.ServerKeysOf(LMerged), 'aefos-desktop'));

  // Both empty => still a valid doc carrying an (empty) mcpServers object.
  LMerged := TMCPServerMerge.MergeAddonServersIntoDoc('', '');
  Check('both empty: well-formed mcpServers doc',
    Pos('"mcpServers"', LMerged) > 0);
  Check('both empty: zero server keys', Length(TMCPServerMerge.ServerKeysOf(LMerged)) = 0);
end;

// -- Desktop MCP guard/audit helpers (PHASE 3) --------------------------------

function _MkTarget(const AExePath: string): TDesktopTarget;
begin
  Result := TDesktopTarget.Create(12345, 4242, AExePath);
end;

// A config that allow-lists Calculator, deny-lists KeePass + anything "bank".
function _MkConfig: TDesktopPolicyConfig;
begin
  Result := Default(TDesktopPolicyConfig);
  Result.AllowList := ['*\calc.exe', '*\calculatorapp.exe', '*\myapp.exe'];
  Result.DenyList := ['*keepass*', '*bank*'];
  Result.ForbiddenTypeTargets := nil;
  Result.AllowUnscopedRead := False;
end;

procedure Test_DesktopGuardClassify;
begin
  Writeln('-- TDesktopGuard.ToolTier / normalize / typing (PHASE 3 tool table) --');
  Check('list_windows => read', TDesktopGuard.ToolTier('list_windows') = dtRead);
  Check('desktop_ prefix stripped (desktop_window_tree => read)',
    TDesktopGuard.ToolTier('desktop_window_tree') = dtRead);
  // PHASE 4b: pixel reads are their OWN tier (C3), not free read.
  Check('window_capture => capture', TDesktopGuard.ToolTier('window_capture') = dtCapture);
  Check('screen_capture => capture', TDesktopGuard.ToolTier('screen_capture') = dtCapture);
  Check('ocr_read => capture', TDesktopGuard.ToolTier('ocr_read') = dtCapture);
  Check('desktop_window_capture => capture',
    TDesktopGuard.ToolTier('desktop_window_capture') = dtCapture);
  Check('click => write', TDesktopGuard.ToolTier('click') = dtWrite);
  Check('type_text => write', TDesktopGuard.ToolTier('type_text') = dtWrite);
  Check('window_focus => write', TDesktopGuard.ToolTier('window_focus') = dtWrite);
  Check('window_move => write', TDesktopGuard.ToolTier('window_move') = dtWrite);
  Check('window_close => destructive', TDesktopGuard.ToolTier('window_close') = dtDestructive);
  Check('process_kill => destructive', TDesktopGuard.ToolTier('process_kill') = dtDestructive);
  Check('confirm_dialog => destructive', TDesktopGuard.ToolTier('confirm_dialog') = dtDestructive);
  Check('case-insensitive (TYPE_TEXT => write)', TDesktopGuard.ToolTier('TYPE_TEXT') = dtWrite);
  Check('unknown tool => dtUnknown', TDesktopGuard.ToolTier('frobnicate') = dtUnknown);

  Check('type_text types text', TDesktopGuard.ToolTypesText('type_text'));
  Check('set_value types text', TDesktopGuard.ToolTypesText('set_value'));
  Check('click does NOT type text', not TDesktopGuard.ToolTypesText('click'));
  Check('window_move does NOT type text', not TDesktopGuard.ToolTypesText('window_move'));
end;

procedure Test_DesktopGuardGlob;
begin
  Writeln('-- TDesktopGuard.GlobMatch / MatchesAny / ParseList (exe-path matching) --');
  Check('*keepass* matches a full path',
    TDesktopGuard.GlobMatch('*keepass*', 'C:\Program Files\KeePass\KeePass.exe'));
  Check('glob is case-insensitive',
    TDesktopGuard.GlobMatch('*KEEPASS*', 'c:\apps\keepass.exe'));
  Check('*\cmd.exe matches a path but not a look-alike',
    TDesktopGuard.GlobMatch('*\cmd.exe', 'C:\Windows\System32\cmd.exe') and
    not TDesktopGuard.GlobMatch('*\cmd.exe', 'C:\tools\notcmd.exe'));
  Check('? matches exactly one char',
    TDesktopGuard.GlobMatch('a?c', 'abc') and not TDesktopGuard.GlobMatch('a?c', 'ac'));
  Check('no wildcard is an exact (ci) match',
    TDesktopGuard.GlobMatch('c:\a.exe', 'C:\A.EXE') and not TDesktopGuard.GlobMatch('c:\a.exe', 'c:\b.exe'));
  Check('MatchesAny: hit in the list',
    TDesktopGuard.MatchesAny('C:\x\bank2.exe', ['*keepass*', '*bank*']));
  Check('MatchesAny: empty path never matches',
    not TDesktopGuard.MatchesAny('', ['*']));
  Check('MatchesAny: empty list never matches',
    not TDesktopGuard.MatchesAny('C:\x.exe', []));

  Check('ParseList splits ; and trims',
    (Length(TDesktopGuard.ParseList(' *keepass* ; *bank* ')) = 2) and
    (TDesktopGuard.ParseList(' *keepass* ; *bank* ')[0] = '*keepass*'));
  Check('ParseList drops empties', Length(TDesktopGuard.ParseList(';;')) = 0);
  Check('ParseList of blank => empty', Length(TDesktopGuard.ParseList('   ')) = 0);
end;

procedure Test_DesktopGuardDecide;
var
  LCfg: TDesktopPolicyConfig;
  LV: TDesktopVerdict;
begin
  Writeln('-- TDesktopGuard.Decide (the write/destructive gate) --');
  LCfg := _MkConfig;

  // Allow-listed target, host consent given: a plain write passes.
  LV := TDesktopGuard.Decide('click', _MkTarget('C:\Windows\System32\calc.exe'), LCfg, True, False);
  Check('write on allow-listed app with consent => allowed',
    LV.Allowed and (LV.Reason = ''));

  // Same target but host consent NOT given: refused with input-disabled.
  LV := TDesktopGuard.Decide('click', _MkTarget('C:\Windows\System32\calc.exe'), LCfg, False, False);
  Check('write without host consent => desktop-input-disabled',
    (not LV.Allowed) and (LV.Reason = DESKTOP_REASON_INPUT_DISABLED));

  // A target that is not in the allow-list: out of scope even WITH consent.
  LV := TDesktopGuard.Decide('click', _MkTarget('C:\apps\random.exe'), LCfg, True, False);
  Check('write on non-allow-listed app => desktop-out-of-scope',
    (not LV.Allowed) and (LV.Reason = DESKTOP_REASON_OUT_OF_SCOPE));

  // DENY WINS: even if the exe were also allow-listed, deny refuses first.
  LCfg.AllowList := LCfg.AllowList + ['*keepass*'];   // deliberately also allow it
  LV := TDesktopGuard.Decide('click', _MkTarget('C:\Program Files\KeePass\KeePass.exe'),
    LCfg, True, False);
  Check('deny-list beats allow-list => desktop-denied-app',
    (not LV.Allowed) and (LV.Reason = DESKTOP_REASON_DENIED_APP));
  LCfg := _MkConfig;   // restore

  // Destructive without confirmation: refused even with scope + consent.
  LV := TDesktopGuard.Decide('window_close', _MkTarget('C:\x\myapp.exe'), LCfg, True, False);
  Check('destructive without confirm => desktop-requires-confirmation',
    (not LV.Allowed) and (LV.Reason = DESKTOP_REASON_REQUIRES_CONFIRM));
  // Destructive WITH confirmation: passes.
  LV := TDesktopGuard.Decide('window_close', _MkTarget('C:\x\myapp.exe'), LCfg, True, True);
  Check('destructive with confirm + consent + scope => allowed', LV.Allowed);
  // Destructive with confirm but NO consent: consent still required first.
  LV := TDesktopGuard.Decide('process_kill', _MkTarget('C:\x\myapp.exe'), LCfg, False, True);
  Check('destructive with confirm but no consent => input-disabled',
    (not LV.Allowed) and (LV.Reason = DESKTOP_REASON_INPUT_DISABLED));

  // M6: typing into a shell is refused as a forbidden target class, even if it
  // were allow-listed and consent given. A CLICK on the same shell is NOT a type
  // action, so it falls through to the scope check instead.
  LCfg.AllowList := LCfg.AllowList + ['*\cmd.exe'];   // pretend a user allow-listed cmd
  LV := TDesktopGuard.Decide('type_text', _MkTarget('C:\Windows\System32\cmd.exe'),
    LCfg, True, False);
  Check('type_text into cmd.exe => desktop-forbidden-target-class',
    (not LV.Allowed) and (LV.Reason = DESKTOP_REASON_FORBIDDEN_CLASS));
  LV := TDesktopGuard.Decide('type_text', _MkTarget('C:\x\pwsh.exe'), LCfg, True, False);
  Check('type_text into pwsh (not even allow-listed) => forbidden-target-class',
    (not LV.Allowed) and (LV.Reason = DESKTOP_REASON_FORBIDDEN_CLASS));
  LV := TDesktopGuard.Decide('type_text', _MkTarget('C:\Program Files\Google\Chrome\chrome.exe'),
    LCfg, True, False);
  Check('type_text into a browser => forbidden-target-class',
    (not LV.Allowed) and (LV.Reason = DESKTOP_REASON_FORBIDDEN_CLASS));
  // A click on cmd.exe is not typing; with cmd allow-listed + consent it passes
  // (proves the ban is scoped to text input, not all input).
  LV := TDesktopGuard.Decide('click', _MkTarget('C:\Windows\System32\cmd.exe'), LCfg, True, False);
  Check('click on cmd.exe is not a typing action => not forbidden-class',
    LV.Allowed);
  LCfg := _MkConfig;   // restore

  // Config-supplied forbidden target (on top of the built-in class).
  LCfg.AllowList := LCfg.AllowList + ['*\securepad.exe'];
  LCfg.ForbiddenTypeTargets := ['*\securepad.exe'];
  LV := TDesktopGuard.Decide('type_text', _MkTarget('C:\x\securepad.exe'), LCfg, True, False);
  Check('config forbidden target also blocks typing => forbidden-target-class',
    (not LV.Allowed) and (LV.Reason = DESKTOP_REASON_FORBIDDEN_CLASS));
  LCfg := _MkConfig;   // restore

  // No exe path resolved: a write cannot verify identity => out of scope (H4).
  LV := TDesktopGuard.Decide('click', _MkTarget(''), LCfg, True, False);
  Check('write with no exe path => desktop-out-of-scope (H4)',
    (not LV.Allowed) and (LV.Reason = DESKTOP_REASON_OUT_OF_SCOPE));

  // Unknown tool name => refused, never silently allowed.
  LV := TDesktopGuard.Decide('frobnicate', _MkTarget('C:\x\myapp.exe'), LCfg, True, True);
  Check('unknown tool => desktop-unknown-tool',
    (not LV.Allowed) and (LV.Reason = DESKTOP_REASON_UNKNOWN_TOOL));
end;

procedure Test_DesktopGuardRead;
var
  LCfg: TDesktopPolicyConfig;
  LV: TDesktopVerdict;
begin
  Writeln('-- TDesktopGuard.Decide/ClassifyRead (read privacy, M7) --');
  LCfg := _MkConfig;

  // In-scope (allow-listed) window: read allowed, title NOT redacted.
  LV := TDesktopGuard.Decide('list_windows', _MkTarget('C:\Windows\System32\calc.exe'),
    LCfg, False, False);
  Check('read of an in-scope window is allowed, title kept',
    LV.Allowed and (not LV.RedactTitle));

  // Non-target window without whole-desktop read consent: allowed but REDACTED.
  LV := TDesktopGuard.Decide('list_windows', _MkTarget('C:\apps\private.exe'),
    LCfg, False, False);
  Check('read of a non-target window is allowed but title redacted (M7)',
    LV.Allowed and LV.RedactTitle);

  // Deny-listed window: read allowed (handle/type only) but ALWAYS redacted.
  LV := TDesktopGuard.Decide('window_tree', _MkTarget('C:\x\KeePass.exe'), LCfg, False, False);
  Check('read of a deny-listed window is redacted',
    LV.Allowed and LV.RedactTitle and (LV.Tier = dtRead));

  // Whole-desktop read consent flips non-target titles back on — but a deny-listed
  // window STAYS redacted regardless.
  LCfg.AllowUnscopedRead := True;
  LV := TDesktopGuard.Decide('list_windows', _MkTarget('C:\apps\private.exe'),
    LCfg, False, False);
  Check('with whole-desktop read consent, a non-target title is not redacted',
    LV.Allowed and (not LV.RedactTitle));
  LV := TDesktopGuard.Decide('list_windows', _MkTarget('C:\x\bank-app.exe'),
    LCfg, False, False);
  Check('even with read consent, a deny-listed title stays redacted',
    LV.Allowed and LV.RedactTitle);

  // A read never depends on host consent / confirmation for ACCESS.
  LV := TDesktopGuard.Decide('list_windows', _MkTarget('C:\Windows\System32\calc.exe'),
    LCfg, False, False);
  Check('read never blocked by missing host consent', LV.Allowed);
end;

procedure Test_DesktopGuardCapture;
var
  LCfg: TDesktopPolicyConfig;
  LV: TDesktopVerdict;
begin
  Writeln('-- TDesktopGuard.Decide/ClassifyCapture (pixels are scope-gated, C3) --');
  LCfg := _MkConfig;   // allow calc/myapp; deny keepass/bank; no unscoped read

  // In-scope window: capture ALLOWED, and never flagged for (impossible) redaction.
  LV := TDesktopGuard.Decide('window_capture', _MkTarget('C:\Windows\System32\calc.exe'),
    LCfg, False, False);
  Check('capture of an in-scope window is allowed',
    LV.Allowed and (LV.Tier = dtCapture) and (LV.Reason = ''));
  Check('capture never sets RedactTitle (pixels cannot be redacted)',
    not LV.RedactTitle);

  // Out-of-scope window: unlike a text read (allowed+redacted), capture is REFUSED.
  LV := TDesktopGuard.Decide('screen_capture', _MkTarget('C:\apps\private.exe'),
    LCfg, False, False);
  Check('capture of an out-of-scope window is REFUSED (not redacted)',
    (not LV.Allowed) and (LV.Reason = DESKTOP_REASON_OUT_OF_SCOPE));

  // Deny-listed window: refused as denied-app (deny wins for pixels too).
  LV := TDesktopGuard.Decide('window_capture', _MkTarget('C:\x\KeePass.exe'),
    LCfg, False, False);
  Check('capture of a deny-listed window => desktop-denied-app',
    (not LV.Allowed) and (LV.Reason = DESKTOP_REASON_DENIED_APP));

  // No exe path resolved (H4): cannot honour the deny-list => refuse out-of-scope.
  LV := TDesktopGuard.Decide('window_capture', _MkTarget(''), LCfg, False, False);
  Check('capture with no exe path => desktop-out-of-scope',
    (not LV.Allowed) and (LV.Reason = DESKTOP_REASON_OUT_OF_SCOPE));

  // Whole-desktop read consent lets an out-of-scope window be captured — but a
  // deny-listed one STAYS refused.
  LCfg.AllowUnscopedRead := True;
  LV := TDesktopGuard.Decide('screen_capture', _MkTarget('C:\apps\private.exe'),
    LCfg, False, False);
  Check('with whole-desktop read consent, an out-of-scope capture is allowed',
    LV.Allowed);
  LV := TDesktopGuard.Decide('window_capture', _MkTarget('C:\x\bank-app.exe'),
    LCfg, False, False);
  Check('even with read consent, a deny-listed capture stays refused',
    (not LV.Allowed) and (LV.Reason = DESKTOP_REASON_DENIED_APP));

  // Capture needs NO host consent and NO confirmation (it mutates nothing): an
  // in-scope capture passes with both keys off.
  LCfg := _MkConfig;
  LV := TDesktopGuard.Decide('window_capture', _MkTarget('C:\x\myapp.exe'), LCfg, False, False);
  Check('capture needs no host consent / confirmation', LV.Allowed);
end;

procedure Test_EditTracker;
var
  LTracker: IMCPEditTracker;
  LBody, LHash, LCanonical: string;
begin
  Writeln('-- MCP EditTracker (read-before-edit gate) --');
  LCanonical := 'C:\Proj\Src\Unit1.pas';
  LBody := 'unit Unit1;' + sLineBreak + 'interface' + sLineBreak + 'end.';
  LTracker := TMCPEditTracker.Create;
  LTracker.&Record(LCanonical, LBody);

  // The forms that always worked.
  Check('EditTracker: same string pairs',
    LTracker.WasRead(LCanonical));
  Check('EditTracker: case folds',
    LTracker.WasRead('c:\proj\src\unit1.pas'));
  Check('EditTracker: surrounding space trimmed',
    LTracker.WasRead('  C:\Proj\Src\Unit1.pas  '));

  // THE REGRESSION. An agent writes forward slashes in JSON by habit, and every
  // one of these used to key a different unit and earn -32002.
  Check('EditTracker: forward slashes pair',
    LTracker.WasRead('C:/Proj/Src/Unit1.pas'));
  Check('EditTracker: mixed slashes pair',
    LTracker.WasRead('C:\Proj/Src/Unit1.pas'));
  Check('EditTracker: dot segment pairs',
    LTracker.WasRead('C:\Proj\Src\.\Unit1.pas'));
  Check('EditTracker: parent segment pairs',
    LTracker.WasRead('C:\Proj\Src\..\Src\Unit1.pas'));
  Check('EditTracker: doubled separator pairs',
    LTracker.WasRead('C:\Proj\\Src\Unit1.pas'));

  // Out of contract by design: a bare relative name cannot be paired with the
  // absolute path the IDE holds, because nothing here knows the project folder.
  // Both tool schemas now demand an ABSOLUTE path for exactly this reason, so
  // the gate must REFUSE the relative form rather than appear to accept it.
  Check('EditTracker: relative path stays unpaired (schema demands absolute)',
    not LTracker.WasRead('Unit1.pas'));

  // The hash chain itself.
  Check('EditTracker: hash recorded',
    LTracker.TryGetHash(LCanonical, LHash));
  Check('EditTracker: hash is 64 hex chars', Length(LHash) = 64);
  Check('EditTracker: hash matches HashContent',
    LHash = TMCPEditTracker.HashContent(LBody));
  Check('EditTracker: a changed body changes the hash',
    TMCPEditTracker.HashContent(LBody) <> TMCPEditTracker.HashContent(LBody + ' '));

  // Forget must use the same key, or an edit stays allowed after a close.
  LTracker.Forget('C:/Proj/Src/Unit1.pas');
  Check('EditTracker: Forget normalizes its key too',
    not LTracker.WasRead(LCanonical));
end;

procedure Test_DesktopAudit;
var
  LPath, LContent: string;
begin
  Writeln('-- TDesktopAudit.AuditWrite (append-only, executed writes only) --');
  LPath := IncludeTrailingPathDelimiter(GetEnvironmentVariable('TEMP')) +
    'aefos-desktop-actions-test.log';
  if TFile.Exists(LPath) then
    TFile.Delete(LPath);
  GDesktopAuditPathOverride := LPath;
  try
    TDesktopAudit.AuditWrite('type_text', 'C:\x\myapp.exe', 'typed "hello"');
    TDesktopAudit.AuditWrite('window_close', 'C:\x\myapp.exe',
      'closed the'#13#10'main window');   // embedded newline must collapse
    Check('log file created', TFile.Exists(LPath));
    LContent := TFile.ReadAllText(LPath, TEncoding.UTF8);
    Check('records the first write', Pos('typed "hello"', LContent) > 0);
    Check('records the target exe path', Pos('C:\x\myapp.exe', LContent) > 0);
    Check('records the tool name', Pos('window_close', LContent) > 0);
    Check('exactly two lines (one per executed write)',
      (Length(LContent.Split([sLineBreak])) - 1) = 2);
    Check('newline in a summary is collapsed to one line',
      Pos('closed the main window', LContent) > 0);
  finally
    GDesktopAuditPathOverride := '';
    if TFile.Exists(LPath) then
      TFile.Delete(LPath);
  end;
end;

// PHASE 6 KEY 4: the pure heart of the human-consent window. Injected input is
// NEVER a valid confirmation (that is what stops the agent approving itself); only
// a physical Y/Enter confirms and physical N/Esc declines; everything else ignores.
procedure Test_DesktopConsentKeyDecision;
const
  VK_RETURN_ = 13;   // Winapi VK_RETURN, inlined to keep this suite RTL-only
  VK_ESCAPE_ = 27;   // Winapi VK_ESCAPE
begin
  Writeln('-- TDesktopConsent.ConfirmKeyDecision (KEY-4 physical-vs-injected truth table) --');
  // Physical confirm keys.
  Check('physical Y => confirm',
    TDesktopConsent.ConfirmKeyDecision(Ord('Y'), False) = dkaConfirm);
  Check('physical Enter => confirm',
    TDesktopConsent.ConfirmKeyDecision(VK_RETURN_, False) = dkaConfirm);
  // Physical decline keys.
  Check('physical N => decline',
    TDesktopConsent.ConfirmKeyDecision(Ord('N'), False) = dkaDecline);
  Check('physical Esc => decline',
    TDesktopConsent.ConfirmKeyDecision(VK_ESCAPE_, False) = dkaDecline);
  // INJECTED keys are ALWAYS ignored — the recursion the whole KEY-4 closes.
  Check('injected Y => ignore (self-confirm blocked)',
    TDesktopConsent.ConfirmKeyDecision(Ord('Y'), True) = dkaIgnore);
  Check('injected Enter => ignore',
    TDesktopConsent.ConfirmKeyDecision(VK_RETURN_, True) = dkaIgnore);
  Check('injected N => ignore',
    TDesktopConsent.ConfirmKeyDecision(Ord('N'), True) = dkaIgnore);
  Check('injected Esc => ignore',
    TDesktopConsent.ConfirmKeyDecision(VK_ESCAPE_, True) = dkaIgnore);
  // Any OTHER physical key resolves nothing (neither confirm nor decline).
  Check('physical other key (A) => ignore',
    TDesktopConsent.ConfirmKeyDecision(Ord('A'), False) = dkaIgnore);
  Check('physical space => ignore',
    TDesktopConsent.ConfirmKeyDecision(32, False) = dkaIgnore);
end;

procedure Test_DesktopReadShape;
var
  LLimits: TDesktopTreeLimits;
  LId: Integer;
  LSize: TDesktopCaptureSize;
begin
  Writeln('-- DesktopReadShape (tree/find caps + control-type mapping, PHASE 4) --');

  // Depth clamp: <=0 => default, in-range kept, above ceiling => ceiling.
  Check('depth 0 => default', TDesktopReadShape.ClampDepth(0) = DESKTOP_TREE_DEFAULT_DEPTH);
  Check('depth -5 => default', TDesktopReadShape.ClampDepth(-5) = DESKTOP_TREE_DEFAULT_DEPTH);
  Check('depth 3 kept', TDesktopReadShape.ClampDepth(3) = 3);
  Check('depth 999 => ceiling', TDesktopReadShape.ClampDepth(999) = DESKTOP_TREE_MAX_DEPTH);

  // Node clamp.
  Check('nodes 0 => default', TDesktopReadShape.ClampNodes(0) = DESKTOP_TREE_DEFAULT_NODES);
  Check('nodes 42 kept', TDesktopReadShape.ClampNodes(42) = 42);
  Check('nodes 1e6 => ceiling', TDesktopReadShape.ClampNodes(1000000) = DESKTOP_TREE_MAX_NODES);

  // Both at once.
  LLimits := TDesktopReadShape.ClampTreeLimits(0, 999999);
  Check('tree limits: depth default + nodes ceiling',
    (LLimits.MaxDepth = DESKTOP_TREE_DEFAULT_DEPTH) and
    (LLimits.MaxNodes = DESKTOP_TREE_MAX_NODES));

  // Find cap.
  Check('find max 0 => default', TDesktopReadShape.ClampFindMax(0) = DESKTOP_FIND_DEFAULT_MAX);
  Check('find max 5 kept', TDesktopReadShape.ClampFindMax(5) = 5);
  Check('find max huge => ceiling', TDesktopReadShape.ClampFindMax(99999) = DESKTOP_FIND_MAX);

  // Id -> name.
  Check('id 50000 => Button', TDesktopReadShape.ControlTypeName(50000) = 'Button');
  Check('id 50004 => Edit', TDesktopReadShape.ControlTypeName(50004) = 'Edit');
  Check('id 50032 => Window', TDesktopReadShape.ControlTypeName(50032) = 'Window');
  Check('unknown id => Ct#', TDesktopReadShape.ControlTypeName(12345) = 'Ct#12345');

  // Name -> id: readable (case-insensitive), decorated, and numeric forms.
  Check('name Button => 50000',
    TDesktopReadShape.ControlTypeIdFromName('Button', LId) and (LId = 50000));
  Check('name lower "edit" => 50004',
    TDesktopReadShape.ControlTypeIdFromName('edit', LId) and (LId = 50004));
  Check('decorated UIA_ButtonControlTypeId => 50000',
    TDesktopReadShape.ControlTypeIdFromName('UIA_ButtonControlTypeId', LId) and (LId = 50000));
  Check('numeric "50032" => 50032',
    TDesktopReadShape.ControlTypeIdFromName('50032', LId) and (LId = 50032));
  Check('unknown name => false',
    not TDesktopReadShape.ControlTypeIdFromName('Frobnicate', LId));
  Check('blank => false', not TDesktopReadShape.ControlTypeIdFromName('   ', LId));

  // PHASE 4b: capture max-dim clamp (default / floor / ceiling).
  Check('capture dim 0 => default',
    TDesktopReadShape.ClampCaptureDim(0) = DESKTOP_CAPTURE_DEFAULT_MAX_DIM);
  Check('capture dim 900 kept', TDesktopReadShape.ClampCaptureDim(900) = 900);
  Check('capture dim tiny => floor',
    TDesktopReadShape.ClampCaptureDim(3) = DESKTOP_CAPTURE_MIN_DIM);
  Check('capture dim huge => ceiling',
    TDesktopReadShape.ClampCaptureDim(99999) = DESKTOP_CAPTURE_MAX_DIM);

  // Capture size: downscale-to-fit, aspect preserved, never scaled up.
  LSize := TDesktopReadShape.CaptureSizeFor(1920, 1080, 1280);
  Check('landscape downscaled to the box on the long edge',
    (LSize.Width = 1280) and LSize.Scaled);
  Check('landscape height scaled proportionally (aspect kept)',
    LSize.Height = 720);
  LSize := TDesktopReadShape.CaptureSizeFor(1080, 1920, 1280);
  Check('portrait downscaled on the long (height) edge',
    (LSize.Height = 1280) and (LSize.Width = 720) and LSize.Scaled);
  LSize := TDesktopReadShape.CaptureSizeFor(640, 480, 1280);
  Check('a window smaller than the box is emitted 1:1 (never scaled up)',
    (LSize.Width = 640) and (LSize.Height = 480) and (not LSize.Scaled));
  LSize := TDesktopReadShape.CaptureSizeFor(1280, 720, 0);
  Check('req 0 uses the default box (1280) — exact-fit long edge unscaled',
    (LSize.Width = 1280) and (LSize.Height = 720) and (not LSize.Scaled));
  LSize := TDesktopReadShape.CaptureSizeFor(0, 0, 1280);
  Check('degenerate 0x0 source => 0x0 (never divides by zero)',
    (LSize.Width = 0) and (LSize.Height = 0));
  LSize := TDesktopReadShape.CaptureSizeFor(4000, 10, 1280);
  Check('extreme aspect: long edge capped, short edge floored to >=1',
    (LSize.Width = 1280) and (LSize.Height >= 1) and LSize.Scaled);
end;

procedure Test_McpRewrite;
const
  // The desktop addon's shape: ${ADDON_ROOT} + JSON-escaped backslashes.
  CWithToken =
    '{'#10'  "aefos-desktop": {'#10 +
    '    "command": "${ADDON_ROOT}\\tools\\AefosDesktopMcp.exe",'#10 +
    '    "args": [],'#10'    "env": {}'#10'  }'#10'}'#10;
  // An existing npx-style addon: no token anywhere.
  CNpx =
    '{'#10'  "some-addon": {'#10'    "command": "npx",'#10 +
    '    "args": ["-y", "@scope/mcp-server"]'#10'  }'#10'}'#10;
  CRoot = 'C:\Users\Dev\.aefos\addons\desktop';
var
  LOut: string;
  LVal: TJSONValue;
begin
  Writeln('-- RewriteRootToken (${ADDON_ROOT} -> absolute path) --');

  LOut := TAddonMcpRewrite.RewriteRootToken(CWithToken, CRoot);
  Check('token is gone after rewrite',
    Pos(ADDON_ROOT_TOKEN, LOut) = 0);
  Check('command now carries the absolute, JSON-escaped path',
    Pos('"command": "C:\\Users\\Dev\\.aefos\\addons\\desktop\\tools\\AefosDesktopMcp.exe"', LOut) > 0);
  LVal := TJSONObject.ParseJSONValue(LOut);
  try
    Check('rewritten fragment is still valid JSON', LVal <> nil);
    Check('decoded command is a single-separator absolute path',
      (LVal is TJSONObject) and
      ((LVal as TJSONObject).GetValue<TJSONObject>('aefos-desktop')
        .GetValue<string>('command') =
        'C:\Users\Dev\.aefos\addons\desktop\tools\AefosDesktopMcp.exe'));
  finally
    LVal.Free;
  end;

  // The 9 existing addons: no token => byte-for-byte identical (true no-op).
  Check('npx addon returned byte-for-byte unchanged',
    TAddonMcpRewrite.RewriteRootToken(CNpx, CRoot) = CNpx);
  Check('empty input returned unchanged',
    TAddonMcpRewrite.RewriteRootToken('', CRoot) = '');

  // A trailing path delimiter on the root is dropped (exactly one separator).
  LOut := TAddonMcpRewrite.RewriteRootToken(CWithToken, CRoot + '\');
  Check('trailing separator on root does not double the separator',
    Pos('desktop\\tools', LOut) > 0);
  Check('trailing separator: no triple separator leaked',
    Pos('desktop\\\\tools', LOut) = 0);

  // Multiple occurrences all get replaced.
  LOut := TAddonMcpRewrite.RewriteRootToken(
    '{"a":"${ADDON_ROOT}\\x","b":"${ADDON_ROOT}\\y"}', CRoot);
  Check('every token occurrence is replaced',
    (Pos(ADDON_ROOT_TOKEN, LOut) = 0) and
    (Pos('\\x', LOut) > 0) and (Pos('\\y', LOut) > 0));
end;

procedure Test_AddonEvergreen;
var
  LInstalled: TInstalledAddon;
  LEntry: TAddonRegistryEntry;
  LReg: TArray<TAddonRegistryEntry>;
  LRaised: Boolean;
begin
  Writeln('-- Addon evergreen: DecideUpdate + version-optional registry parse --');

  // DecideUpdate: the sha256 is the identity (ADR-0001 Decision 2).
  LInstalled := Default(TInstalledAddon);
  LInstalled.Slug := 'x';
  LInstalled.Sha256 := 'abc123';
  LEntry := Default(TAddonRegistryEntry);
  LEntry.Slug := 'x';
  LEntry.Sha256 := 'abc123';
  Check('same sha => up to date', LInstalled.DecideUpdate(LEntry) = uaUpToDate);
  LEntry.Sha256 := 'ABC123';
  Check('same sha (case-insensitive) => up to date',
    LInstalled.DecideUpdate(LEntry) = uaUpToDate);
  LEntry.Sha256 := 'def456';
  Check('different sha => update', LInstalled.DecideUpdate(LEntry) = uaUpdate);

  // ParseRegistry: an entry with NO "version" is valid (evergreen).
  LReg := TAddonManifestParser.ParseRegistry(
    '{"addons":[{"slug":"ever","url":"http://x/e.zip","sha256":"AABBCC"}]}');
  Check('no-version entry parses (evergreen, no raise)',
    (Length(LReg) = 1) and (LReg[0].Slug = 'ever') and (LReg[0].Version = ''));
  Check('sha lowercased on parse', LReg[0].Sha256 = 'aabbcc');

  // sha256 is STILL required.
  LRaised := False;
  try
    TAddonManifestParser.ParseRegistry('{"addons":[{"slug":"nosha","url":"http://x/e.zip"}]}');
  except
    on EAddonManifest do
      LRaised := True;
  end;
  Check('missing sha256 still raises', LRaised);

  // url is STILL required.
  LRaised := False;
  try
    TAddonManifestParser.ParseRegistry('{"addons":[{"slug":"nourl","sha256":"aa"}]}');
  except
    on EAddonManifest do
      LRaised := True;
  end;
  Check('missing url still raises', LRaised);

  // slug is STILL required.
  LRaised := False;
  try
    TAddonManifestParser.ParseRegistry('{"addons":[{"url":"http://x/e.zip","sha256":"aa"}]}');
  except
    on EAddonManifest do
      LRaised := True;
  end;
  Check('missing slug still raises', LRaised);
end;

procedure Test_AddonTemplatesArtifact;
var
  LMan: TAddonManifest;
  LItem: TInstalledAddon;
  LRound: TArray<TInstalledAddon>;
begin
  Writeln('-- Addon templates: optional artifact parses + ledger round-trips (ADR-0001) --');

  // ParseManifest: "templates" is an optional artifact, read like the others.
  LMan := TAddonManifestParser.ParseManifest(
    '{"slug":"s","version":"1","name":"n","description":"d",' +
    '"artifacts":{"command":true,"templates":true}}');
  Check('templates artifact => HasTemplates (alongside command)',
    LMan.Artifacts.HasTemplates and LMan.Artifacts.HasCommand);

  // Absent "templates" => False (never a separate type, just a carry-along flag).
  LMan := TAddonManifestParser.ParseManifest(
    '{"slug":"s","version":"1","name":"n","description":"d",' +
    '"artifacts":{"command":true}}');
  Check('absent templates => HasTemplates false', not LMan.Artifacts.HasTemplates);

  // Ledger round-trips the flag so uninstall/list/update see it.
  LItem := Default(TInstalledAddon);
  LItem.Slug := 't';
  LItem.Sha256 := 'aa';
  LItem.Artifacts.HasTemplates := True;
  LRound := TAddonLedger.Deserialize(TAddonLedger.Serialize([LItem]));
  Check('ledger round-trips HasTemplates',
    (Length(LRound) = 1) and LRound[0].Artifacts.HasTemplates);
end;

procedure Test_McpRecordFactories;
var
  LRes: TMCPToolResult;
  LDesc: TMCPToolDescriptor;
begin
  Writeln('-- TMCPToolResult / TMCPToolDescriptor factories (Wave 2) --');
  LRes := TMCPToolResult.Text('{"ok":true}');
  Check('Text sets content', LRes.Content = '{"ok":true}');
  Check('Text leaves hash empty by default', LRes.ContentHash = '');
  Check('Text has no paging', (not LRes.HasMore) and (LRes.NextCursor = ''));
  Check('Text has no image', (LRes.ImageBase64 = '') and (LRes.ImageMimeType = ''));
  LRes := TMCPToolResult.Text('body', 'deadbeef');
  Check('Text carries the content hash when given', LRes.ContentHash = 'deadbeef');
  LRes := TMCPToolResult.Image('QUJD', 'image/png', 'see this');
  Check('Image sets base64', LRes.ImageBase64 = 'QUJD');
  Check('Image sets mime type', LRes.ImageMimeType = 'image/png');
  Check('Image carries the accompanying text', LRes.Content = 'see this');

  LDesc := TMCPToolDescriptor.Create('ReadUnit', 'Read', 'reads a unit',
    nil, nil, nil);
  Check('Create sets name/title/description',
    (LDesc.Name = 'ReadUnit') and (LDesc.Title = 'Read') and
    (LDesc.Description = 'reads a unit'));
  Check('Create defaults intent to neutral', LDesc.Intent = tiNeutral);
  LDesc := TMCPToolDescriptor.Create('EditUnit', 'Edit', 'edits', nil, nil,
    nil, tiCode);
  Check('Create carries an explicit intent', LDesc.Intent = tiCode);
end;

procedure Test_TestSummaryContract;
var
  LSum: TTestSummary;
  LDoc: TTestContractDoc;
  LJson: string;
begin
  Writeln('-- TTestSummary.Create Total invariant + TTestContractDoc.ToJson (Wave 2) --');
  LSum := TTestSummary.Create(3, 2, 0);
  Check('Total = passed+failed when there are no skips', LSum.Total = 5);
  // Latent-bug guard: a non-zero Skipped MUST land in Total. The old hand-set
  // "Total := Passed + Failed" silently dropped it (SelfTest.pas behavior-fix).
  LSum := TTestSummary.Create(3, 2, 4);
  Check('Total counts skipped too (Skipped-bug guard)', LSum.Total = 9);
  Check('parts are preserved verbatim',
    (LSum.Passed = 3) and (LSum.Failed = 2) and (LSum.Skipped = 4));

  LDoc := Default(TTestContractDoc);
  LDoc.Schema  := DELPHI_TEST_SCHEMA;
  LDoc.Summary := TTestSummary.Create(1, 0, 0);
  LJson := LDoc.ToJson;
  Check('ToJson equals BuildContractJson(Self)', LJson = TTestContractBuilder.BuildContractJson(LDoc));
  Check('ToJson emits the summary block', Pos('"total"', LJson) > 0);
end;

type
  // A scripted IAefosCliHarnessInputs so the shared harness assembles a prompt +
  // request WITHOUT any OTA collaborator or file I/O. ResolveMcpWiring returns an
  // empty (tool-less) wiring, so BuildDispatchRequest exercises the real driver
  // arg build with no MCP provisioning.
  TFakeHarnessInputs = class(TInterfacedObject, IAefosCliHarnessInputs)
  public
    FAgent: Boolean;
    FMemory: UnicodeString;
    FContext: UnicodeString;
    FBody: UnicodeString;
    FSelection: UnicodeString;
    FWorkDir: UnicodeString;
    FModel: UnicodeString;
    FConversationId: UnicodeString;
    FVocab: TAefosIdeVocabulary;
    function AgentMode: Boolean;
    function Vocabulary: TAefosIdeVocabulary;
    function MemoryText: UnicodeString;
    function RenderedContext: UnicodeString;
    function CommandBody: UnicodeString;
    function Selection: UnicodeString;
    function WorkingDirectory: UnicodeString;
    function DispatchModel: UnicodeString;
    procedure ResolveMcpWiring(const AProfileKind: TExecutorKind;
      var AWiring: TAefosCliMcpWiring);
    function EnsureSessionId: UnicodeString;
    function SessionStarted: Boolean;
    function ConversationId: UnicodeString;
  end;

function TFakeHarnessInputs.AgentMode: Boolean;
begin
  Result := FAgent;
end;

function TFakeHarnessInputs.Vocabulary: TAefosIdeVocabulary;
begin
  Result := FVocab;
end;

function TFakeHarnessInputs.MemoryText: UnicodeString;
begin
  Result := FMemory;
end;

function TFakeHarnessInputs.RenderedContext: UnicodeString;
begin
  Result := FContext;
end;

function TFakeHarnessInputs.CommandBody: UnicodeString;
begin
  Result := FBody;
end;

function TFakeHarnessInputs.Selection: UnicodeString;
begin
  Result := FSelection;
end;

function TFakeHarnessInputs.WorkingDirectory: UnicodeString;
begin
  Result := FWorkDir;
end;

function TFakeHarnessInputs.DispatchModel: UnicodeString;
begin
  Result := FModel;
end;

procedure TFakeHarnessInputs.ResolveMcpWiring(const AProfileKind: TExecutorKind;
  var AWiring: TAefosCliMcpWiring);
begin
  AWiring.AgentToolingActive := False;
end;

function TFakeHarnessInputs.EnsureSessionId: UnicodeString;
begin
  Result := '';
end;

function TFakeHarnessInputs.ConversationId: UnicodeString;
begin
  Result := FConversationId;
end;

function TFakeHarnessInputs.SessionStarted: Boolean;
begin
  Result := False;
end;

// Visual Scanner stage 1. The acceptance criterion this file exists to defend:
// "o scanner comeca SOMENTE apos uma captura ou analise real". A state machine is
// the only place that can be enforced -- a UI test would be checking pixels for a
// property that belongs to the protocol.
procedure Test_VisualSession;
var
  LS: TAefosVisualSession;
  LWhy: string;

  function Ok(const AEvent: TAefosVisualEvent): Boolean;
  begin
    Result := LS.Apply(AEvent, LWhy);
  end;

begin
  Writeln('-- Visual Scanner: the session state machine (stage 1) --');

  // (a) THE rule: nothing reaches Scanning without a capture AND an analysis.
  LS := TAefosVisualSession.Create('visual-1');
  try
    Check('a fresh session is idle', LS.State = vsIdle);
    Check('scanning cannot start out of nowhere',
      (not Ok(VisualEvent(veAnalysisStarted))) and
      (LWhy = 'visual-analysis-out-of-order'));
    Check('the refused event changed NOTHING', LS.State = vsIdle);
    Check('capture starts', Ok(VisualCaptureEvent(veCaptureStarted, vpBefore)));
    Check('state is capturing', LS.State = vsCapturingBefore);
    // Capture STARTED is not capture LANDED: analysing a capture that never
    // arrived is exactly the fake the spec forbids.
    Check('analysis still refused while the image has not landed',
      (not Ok(VisualEvent(veAnalysisStarted))) and
      (LWhy = 'visual-analysis-without-capture'));
    Check('a completed capture must carry its image id',
      (not Ok(VisualCaptureEvent(veCaptureCompleted, vpBefore, ''))) and
      (LWhy = 'visual-capture-without-image'));
    Check('capture lands',
      Ok(VisualCaptureEvent(veCaptureCompleted, vpBefore, 'img-before')));
    Check('the before image is remembered', LS.BeforeImageId = 'img-before');
    Check('the overlay may NOT animate yet', not LS.IsAnalysing);
    Check('now analysis may start', Ok(VisualEvent(veAnalysisStarted)));
    Check('state is scanning', LS.State = vsScanning);
    Check('only NOW is the overlay entitled to animate', LS.IsAnalysing);
  finally
    LS.Free;
  end;

  // (b) The full operation path, in order, ending in a comparison.
  LS := TAefosVisualSession.Create('visual-2');
  try
    Ok(VisualCaptureEvent(veCaptureStarted, vpBefore));
    Ok(VisualCaptureEvent(veCaptureCompleted, vpBefore, 'b'));
    Ok(VisualEvent(veAnalysisStarted));
    Check('operating cannot begin mid-analysis',
      (not Ok(VisualEvent(veOperationStarted))) and
      (LWhy = 'visual-operation-out-of-order'));
    Ok(VisualEvent(veAnalysisCompleted));
    Check('analysis done => ready to operate', LS.State = vsReadyToOperate);
    Check('the sweep stops when the analysis stops', not LS.IsAnalysing);
    Ok(VisualEvent(veOperationStarted));
    Check('a step is counted', Ok(VisualEvent(veOperationStep, 'clicked Save')));
    Check('step detail kept', (LS.StepCount = 1) and (LS.LastDetail = 'clicked Save'));
    Check('operating shows its own indicator, not the scanner',
      (LS.State = vsOperating) and (not LS.IsAnalysing));
    Ok(VisualEvent(veOperationCompleted));
    Check('operation completed stays in Operating (the after capture is still due)',
      LS.State = vsOperating);
    Ok(VisualCaptureEvent(veCaptureStarted, vpAfter));
    Ok(VisualCaptureEvent(veCaptureCompleted, vpAfter, 'a'));
    Ok(VisualEvent(veVerificationStarted));
    Check('verifying animates too', LS.IsAnalysing);
    Ok(VisualEvent(veVerificationCompleted));
    Check('comparison ready => showing comparison',
      Ok(VisualEvent(veComparisonReady)) and (LS.State = vsShowingComparison));
    Check('the pair belongs to ONE session', LS.HasComparisonPair);
    Check('session completes', Ok(VisualEvent(veSessionCompleted)));
    Check('completed is terminal', LS.IsTerminal);
    Check('a late event cannot resurrect a finished card',
      (not Ok(VisualEvent(veAnalysisStarted))) and
      (LWhy = 'visual-session-already-terminal'));
  finally
    LS.Free;
  end;

  // (c) An AFTER capture with nothing operated would show a change the agent
  // never made.
  LS := TAefosVisualSession.Create('visual-3');
  try
    Ok(VisualCaptureEvent(veCaptureStarted, vpBefore));
    Ok(VisualCaptureEvent(veCaptureCompleted, vpBefore, 'b'));
    Ok(VisualEvent(veAnalysisStarted));
    Ok(VisualEvent(veAnalysisCompleted));
    Check('no after capture before an operation',
      (not Ok(VisualCaptureEvent(veCaptureStarted, vpAfter))) and
      (LWhy = 'visual-capture-start-out-of-order'));
    // Observation mode: analyse and stop. No operation, no after image.
    Check('observation mode may complete straight from ready',
      Ok(VisualEvent(veSessionCompleted)));
    Check('and offers NO comparison', not LS.HasComparisonPair);
  finally
    LS.Free;
  end;

  // (d) Permission is a real fork, not decoration.
  LS := TAefosVisualSession.Create('visual-4');
  try
    Ok(VisualCaptureEvent(veCaptureStarted, vpBefore));
    Ok(VisualCaptureEvent(veCaptureCompleted, vpBefore, 'b'));
    Ok(VisualEvent(veAnalysisStarted));
    Ok(VisualEvent(veAnalysisCompleted));
    Ok(VisualEvent(vePermissionRequired));
    Check('waiting for the human', LS.State = vsWaitingPermission);
    Check('operating is refused while permission is pending',
      (not Ok(VisualEvent(veOperationStarted))) and
      (LWhy = 'visual-operation-out-of-order'));
    Check('granted returns to ready', Ok(VisualEvent(vePermissionGranted)) and
      (LS.State = vsReadyToOperate));
  finally
    LS.Free;
  end;

  LS := TAefosVisualSession.Create('visual-5');
  try
    Ok(VisualCaptureEvent(veCaptureStarted, vpBefore));
    Ok(VisualCaptureEvent(veCaptureCompleted, vpBefore, 'b'));
    Ok(VisualEvent(veAnalysisStarted));
    Ok(VisualEvent(veAnalysisCompleted));
    Ok(VisualEvent(vePermissionRequired));
    // A human saying no is not a malfunction.
    Check('denied cancels, it does not fail',
      Ok(VisualEvent(vePermissionDenied)) and (LS.State = vsCancelled));
  finally
    LS.Free;
  end;

  // (e) Cancel / timeout / failure land from ANY live state -- the spec requires
  // cancellation to work during each one.
  LS := TAefosVisualSession.Create('visual-6');
  try
    Ok(VisualCaptureEvent(veCaptureStarted, vpBefore));
    Check('cancel lands mid-capture',
      Ok(VisualEvent(veSessionCancelled)) and (LS.State = vsCancelled));
  finally
    LS.Free;
  end;

  LS := TAefosVisualSession.Create('visual-7');
  try
    Ok(VisualCaptureEvent(veCaptureStarted, vpBefore));
    Ok(VisualCaptureEvent(veCaptureCompleted, vpBefore, 'b'));
    Ok(VisualEvent(veAnalysisStarted));
    Check('timeout lands mid-analysis',
      Ok(VisualEvent(veSessionTimedOut)) and (LS.State = vsTimedOut));
    Check('a timed-out session never animates', not LS.IsAnalysing);
    Check('and keeps the capture it did get', LS.BeforeImageId = 'b');
  finally
    LS.Free;
  end;

  LS := TAefosVisualSession.Create('visual-8');
  try
    Ok(VisualCaptureEvent(veCaptureStarted, vpBefore));
    Ok(VisualCaptureEvent(veCaptureCompleted, vpBefore, 'b'));
    Ok(VisualEvent(veAnalysisStarted));
    Check('failure carries its reason to the card',
      Ok(VisualEvent(veSessionFailed, 'capture tool disconnected')) and
      (LS.State = vsFailed) and (LS.LastDetail = 'capture tool disconnected'));
  finally
    LS.Free;
  end;

  // (f) A capture event with no phase is a caller bug, never a silent "before".
  LS := TAefosVisualSession.Create('visual-9');
  try
    Check('a phaseless capture is refused',
      (not Ok(VisualCaptureEvent(veCaptureStarted, vpNone))) and
      (LWhy = 'visual-capture-without-phase'));
    Check('every state has a status label',
      (TAefosVisualSession.StatusText(vsScanning) <> '') and
      (TAefosVisualSession.StatusText(vsWaitingPermission) <> '') and
      (TAefosVisualSession.StatusText(vsOperating) <> '') and
      (TAefosVisualSession.StatusText(vsFailed) <> ''));
  finally
    LS.Free;
  end;
end;

// The shared config.json has MORE THAN ONE WRITER: the chat saves TConfig, and
// the Tools > Options page writes its own keys straight into the same file. The
// chat serialises from its own fields, so without a merge every save destroys
// every key it does not model -- which is exactly what happened: the inline
// completion settings were written correctly and then erased by the next chat
// save, and the Options page looked like it was "not saving" (2026-08-04).
procedure Test_ConfigUnknownKeysSurvive;
var
  LOut: string;
begin
  Writeln('-- Shared config: keys this unit does not model must survive a save --');

  // The real case, with the real key names.
  LOut := TConfigService._MergeUnknownKeys(
    '{"model":"gpt-5.6-sol","executor":"codex"}',
    '{"model":"old","executor":"claude","inline_completion_enabled":true,' +
    '"inline_completion_auto":true,"inline_completion_delay_ms":600,' +
    '"inline_completion_shortcut":"Ctrl+Alt+Space"}');
  Check('a foreign key survives the save',
    Pos('"inline_completion_auto"', LOut) > 0);
  Check('all four foreign keys survive, not just the first',
    (Pos('"inline_completion_enabled"', LOut) > 0) and
    (Pos('"inline_completion_delay_ms"', LOut) > 0) and
    (Pos('"inline_completion_shortcut"', LOut) > 0));
  Check('the value written by the OTHER writer is preserved, not defaulted',
    Pos('600', LOut) > 0);
  // The whole point of saving: OUR keys win. A merge that let the disk copy
  // override the save would be a different bug with the same symptom.
  Check('our own keys keep the values we are writing',
    (Pos('"gpt-5.6-sol"', LOut) > 0) and (Pos('"old"', LOut) = 0) and
    (Pos('"codex"', LOut) > 0) and (Pos('"claude"', LOut) = 0));

  // Nested values are carried whole, not flattened or stringified.
  LOut := TConfigService._MergeUnknownKeys('{"model":"x"}',
    '{"inspector":{"enabled":true},"pytools":{"paths":["a","b"]}}');
  Check('a nested object survives intact',
    (Pos('"inspector"', LOut) > 0) and (Pos('"enabled"', LOut) > 0));
  Check('a nested array survives intact',
    (Pos('"pytools"', LOut) > 0) and (Pos('"a"', LOut) > 0) and
    (Pos('"b"', LOut) > 0));

  // Degenerate inputs must never lose what we were about to write.
  Check('no file on disk yet -> the serialised text is used as is',
    TConfigService._MergeUnknownKeys('{"model":"x"}', '') = '{"model":"x"}');
  Check('an unreadable file on disk -> the serialised text is used as is',
    TConfigService._MergeUnknownKeys('{"model":"x"}', 'not json at all') =
      '{"model":"x"}');
  Check('a disk file that is not an object -> the serialised text is used as is',
    TConfigService._MergeUnknownKeys('{"model":"x"}', '[1,2,3]') =
      '{"model":"x"}');
  Check('nothing foreign on disk -> the text is returned untouched',
    TConfigService._MergeUnknownKeys('{"model":"x"}', '{"model":"y"}') =
      '{"model":"x"}');
end;

// What a terminal cell is allowed to hold.
//
// The field report: the Claude CLI opened fine, Codex threw "Invalid UTF32
// character value" out of a WM_PAINT and put an IDE-wide error dialog over the
// whole terminal. Codex prints a double-width glyph; libvterm marks the column
// BEHIND one with chars[0] = (uint32_t)-1 (screen.c:191), which is not a
// codepoint at all. Storing it raw pushed the problem onto every consumer, and
// they disagreed: the copy path truncated it to U+FFFF, the painter raised.
procedure Test_TerminalCellScalar;
var
  LCell: TTerminalCell;
begin
  Writeln('-- Terminal cell: only paintable scalars get stored --');

  Check('the gap behind a double-width glyph is a blank, not a codepoint',
    TTerminalCell.ScalarFromVTerm($FFFFFFFF) = UCS4Char(32));
  Check('an erased cell is still a blank (libvterm reports it as 0)',
    TTerminalCell.ScalarFromVTerm(0) = UCS4Char(32));
  Check('a lone surrogate can never be a scalar, so it does not get stored',
    (TTerminalCell.ScalarFromVTerm($D800) = UCS4Char(32)) and
    (TTerminalCell.ScalarFromVTerm($DFFF) = UCS4Char(32)));
  Check('nor can anything above the last plane',
    TTerminalCell.ScalarFromVTerm($110000) = UCS4Char(32));
  Check('ordinary text passes through untouched',
    TTerminalCell.ScalarFromVTerm(Ord('A')) = UCS4Char(Ord('A')));
  Check('and so does an astral glyph -- that is why the field is 4 bytes',
    TTerminalCell.ScalarFromVTerm($1F680) = UCS4Char($1F680));
  Check('the surrogate REJECTION is a range, not two endpoints',
    TTerminalCell.ScalarFromVTerm($DC00) = UCS4Char(32));
  Check('U+10FFFF itself is legal -- the limit is inclusive',
    TTerminalCell.ScalarFromVTerm($10FFFF) = UCS4Char($10FFFF));

  // The draw boundary. This runs inside a paint handler, so "returns nothing"
  // is the only acceptable behaviour for a value it cannot render.
  LCell.Ch := UCS4Char(Ord('A'));
  Check('a BMP glyph draws as one UTF-16 unit', LCell.GlyphText = 'A');
  LCell.Ch := UCS4Char($1F680);
  Check('an astral glyph draws as a surrogate PAIR, not a narrowed one',
    (Length(LCell.GlyphText) = 2) and (Ord(LCell.GlyphText[1]) = $D83D)
    and (Ord(LCell.GlyphText[2]) = $DE80));
  LCell.Ch := UCS4Char($FFFFFFFF);
  Check('a painter handed a non-scalar draws NOTHING and does not raise',
    LCell.GlyphText = '');
  LCell.Ch := UCS4Char($D800);
  Check('same for a lone surrogate arriving from a restored grid',
    LCell.GlyphText = '');

  // The gap is BLANKED as a value but still has to be RECOGNISABLE, or the
  // painter cannot tell it from a real space -- and it paints its background
  // over the right half of the glyph next door. That was the clipped-emoji
  // artifact left standing after the crash was fixed.
  Check('the double-width marker is identifiable, not just neutralised',
    TTerminalCell.IsWideGap($FFFFFFFF));
  Check('an ordinary character is not mistaken for one',
    (not TTerminalCell.IsWideGap(Ord('A')))
    and (not TTerminalCell.IsWideGap(0))
    and (not TTerminalCell.IsWideGap($1F680)));
  Check('a blanked gap is indistinguishable from a space by VALUE alone -- '
    + 'which is exactly why the flag has to travel separately',
    TTerminalCell.ScalarFromVTerm($FFFFFFFF) = UCS4Char(32));
end;

// The Codex session id, scraped from the stream it is ACTUALLY printed on.
//
// Field report: the agent answered "o contexto que recebi nao contem a mensagem
// anterior". Every turn was starting a brand-new session. Measured against the
// real binary (codex-cli 0.144.4): the `session id:` header goes to STDERR, and
// stdout carries only the model's answer. Our dispatcher forwards stderr solely
// when the process FAILED, so on a good turn the id was thrown away before
// anything could read it.
procedure Test_CodexSessionScrape;
var
  LProfile: IExecutorProfile;
  LId: string;
  LStdout, LStderr: string;
begin
  Writeln('-- Codex: the session id lives on stderr --');
  LProfile := TProviderRegistry.ResolveExecutorProfile(ekCodex);

  // Verbatim shape of a real run, split the way the process splits it.
  LStdout := 'ok' + sLineBreak;
  LStderr := 'OpenAI Codex v0.144.4' + sLineBreak +
    '--------' + sLineBreak +
    'workdir: D:\Ecossistema-Delphi\Aefos-AI' + sLineBreak +
    'model: gpt-5.6-sol' + sLineBreak +
    'reasoning summaries: none' + sLineBreak +
    'session id: 019fd1b0-41f0-7c51-bdf6-22a7ea494953' + sLineBreak +
    '--------' + sLineBreak;

  Check('stdout ALONE carries no id -- this is what shipped, and why the '
    + 'conversation restarted on every message',
    not LProfile.TryCaptureSessionId(LStdout, LId));
  Check('stderr carries it',
    LProfile.TryCaptureSessionId(LStderr, LId));
  Check('and it is the whole uuid, not a prefix',
    LId = '019fd1b0-41f0-7c51-bdf6-22a7ea494953');
  Check('the two streams together are what the executor now reads',
    LProfile.TryCaptureSessionId(LStdout + LStderr, LId)
    and (LId = '019fd1b0-41f0-7c51-bdf6-22a7ea494953'));
  Check('a run that printed no header yields nothing, never a junk id',
    not LProfile.TryCaptureSessionId(LStdout, LId));
end;

// Reading a form: what is ON it, not just what hangs directly off the root.
//
// The field report that produced this: a form whose controls all live inside a
// TPageControl was reported as having exactly ONE component, so an agent reading
// it against a .pas full of fields concluded the two were desynced. They were
// not -- the reader stopped at depth 2 while the write guard walked the whole
// tree, and two of our own surfaces disagreeing about the same form is what made
// the wrong conclusion so convincing.
procedure Test_DfmEnumerateAll;
const
  DFM =
    'object MainForm: TMainForm'#10 +
    '  Caption = ''Main'''#10 +
    '  object PageControlMain: TPageControl'#10 +
    '    object TabEnv: TTabSheet'#10 +
    '      object EdtFilter: TEdit'#10 +
    '      end'#10 +
    '      object BtnLoad: TButton'#10 +
    '      end'#10 +
    '    end'#10 +
    '  end'#10 +
    '  object StatusBarMain: TStatusBar'#10 +
    '  end'#10 +
    'end'#10;
var
  LAll: TArray<TDFMComponentRef>;
  LTop: TArray<TDFMComponentRef>;
  LFor: Integer;
  LNames, LOwnerOfEdit: string;
begin
  Writeln('-- Reading a form: every component, at every depth --');

  LTop := TDFMParser.EnumerateImmediateChildren(DFM);
  Check('the immediate-children reader still reports exactly the direct '
    + 'children (2) -- other callers depend on that meaning',
    Length(LTop) = 2);

  LAll := TDFMParser.EnumerateAllComponents(DFM);
  LNames := '';
  LOwnerOfEdit := '<none>';
  for LFor := 0 to High(LAll) do
  begin
    LNames := LNames + LAll[LFor].Name + ' ';
    if LAll[LFor].Name = 'EdtFilter' then
      LOwnerOfEdit := LAll[LFor].Owner;
  end;
  Check('every component is reported, however deeply nested',
    Length(LAll) = 5);
  Check('including the ones the old reader hid inside the page control',
    (Pos('EdtFilter', LNames) > 0) and (Pos('BtnLoad', LNames) > 0) and
    (Pos('TabEnv', LNames) > 0));
  Check('the form root itself is NOT a component of the form',
    Pos('MainForm', LNames) = 0);
  Check('each one says what contains it, so the nesting is in the answer',
    LOwnerOfEdit = 'TabEnv');
  Check('a direct child reports the FORM as its owner',
    (LAll[0].Name = 'PageControlMain') and (LAll[0].Owner = 'MainForm'));
  Check('types survive the walk',
    (LAll[0].TypeName = 'TPageControl'));
  Check('an empty form yields nothing, never a phantom',
    Length(TDFMParser.EnumerateAllComponents('object F: TF'#10'end'#10)) = 0);
end;

// The Visual Scanner's producer: a desktop tool call becoming reported facts.
//
// I had recorded that no producer was possible -- the desktop MCP is a separate
// process, so "its tool calls never reach the IDE". Wrong: the addon gateway
// routes every namespaced call through THIS process, so the IDE already sees
// name, arguments and result. What follows is the translation, and the point of
// testing it here is that a wrong mapping must show up as a REFUSED event, never
// as a card that animates over something that did not happen.
procedure Test_VisualToolMap;
var
  LEv: TArray<TAefosVisualEvent>;
  LHandle: Int64;
begin
  Writeln('-- Visual Scanner: what a desktop tool call means --');

  Check('a screenshot is a capture',
    TAefosVisualToolMap.RoleOf('desktop_window_capture') = trCapture);
  Check('reading the tree is analysis, not an operation -- it changes nothing',
    TAefosVisualToolMap.RoleOf('desktop_window_tree') = trAnalyse);
  Check('clicking something IS an operation',
    TAefosVisualToolMap.RoleOf('desktop_invoke') = trOperate);
  Check('the namespace the server adds does not hide the tool',
    TAefosVisualToolMap.RoleOf('desktop__desktop_invoke') = trOperate);
  Check('a shared prefix does not make two tools the same: capture vs close',
    (TAefosVisualToolMap.RoleOf('desktop_window_capture') = trCapture)
    and (TAefosVisualToolMap.RoleOf('desktop_window_close') = trOperate));
  Check('a tool nobody taught this map about draws NOTHING',
    (TAefosVisualToolMap.RoleOf('desktop_ping') = trIgnored)
    and (TAefosVisualToolMap.RoleOf('desktop_future_thing') = trIgnored));

  // The session key. One card per window, or none at all.
  Check('the target window keys the card',
    TAefosVisualToolMap.SessionKeyOf('{"hwnd":12345}') = 'win-12345');
  Check('a process-addressed tool keys by process',
    TAefosVisualToolMap.SessionKeyOf('{"pid":42}') = 'pid-42');
  Check('arguments naming no target yield NO key -- never an invented one',
    TAefosVisualToolMap.SessionKeyOf('{"text":"hello"}') = '');
  Check('an hwnd that is not a number is not an hwnd',
    TAefosVisualToolMap.SessionKeyOf('{"hwnd":"12345"}') = '');
  Check('and hwnd 0 addresses nothing',
    TAefosVisualToolMap.SessionKeyOf('{"hwnd":0}') = '');
  Check('whitespace around the value does not defeat the read',
    TAefosVisualToolMap.TryReadIntProperty('{ "hwnd" :  777 }', 'hwnd', LHandle)
    and (LHandle = 777));

  // The same tool means different things at different points of a session --
  // which is why the state is an input and not something the map remembers.
  LEv := TAefosVisualToolMap.EventsFor(trCapture, toSucceeded, vsIdle,
    'img-1', 'capture');
  Check('the first screenshot is the BEFORE picture',
    (Length(LEv) = 2) and (LEv[0].Kind = veCaptureStarted)
    and (LEv[0].Phase = vpBefore) and (LEv[1].ImageId = 'img-1'));
  LEv := TAefosVisualToolMap.EventsFor(trCapture, toSucceeded, vsOperating,
    'img-2', 'capture');
  Check('the SAME tool after an operation is the AFTER picture',
    (Length(LEv) >= 2) and (LEv[0].Phase = vpAfter));
  // Caught live: the card sat on "Capture the result" forever while the agent
  // finished and answered. Nothing else in the tool stream could ever move it --
  // no desktop tool MEANS "verify" or "compare" -- so the after-capture has to
  // carry the session home. Everything it asserts is already true by then.
  Check('the after-capture FINISHES the session instead of stranding it',
    (Length(LEv) = 6) and (LEv[5].Kind = veSessionCompleted));
  Check('and it goes through verify and compare, not straight to done',
    (LEv[2].Kind = veVerificationStarted) and (LEv[3].Kind = veVerificationCompleted)
    and (LEv[4].Kind = veComparisonReady));
  LEv := TAefosVisualToolMap.EventsFor(trCapture, toSucceeded, vsScanning,
    'img-3', 'capture');
  Check('a screenshot mid-analysis is neither -- so nothing is reported',
    Length(LEv) = 0);
  LEv := TAefosVisualToolMap.EventsFor(trCapture, toSucceeded, vsIdle, '', 'x');
  Check('a capture that produced no image is not a capture',
    Length(LEv) = 0);

  LEv := TAefosVisualToolMap.EventsFor(trOperate, toSucceeded, vsReadyToOperate,
    '', 'click');
  Check('the first operation starts one', (Length(LEv) = 2)
    and (LEv[0].Kind = veOperationStarted));
  LEv := TAefosVisualToolMap.EventsFor(trOperate, toSucceeded, vsOperating,
    '', 'type');
  Check('a run of operations is ONE operation with steps, not many operations',
    (Length(LEv) = 1) and (LEv[0].Kind = veOperationStep));
  LEv := TAefosVisualToolMap.EventsFor(trOperate, toSucceeded, vsIdle, '', 'c');
  Check('operating before anything was looked at reports nothing',
    Length(LEv) = 0);

  LEv := TAefosVisualToolMap.EventsFor(trOperate, toFailed, vsOperating,
    '', 'access denied');
  Check('a failed tool ends the session and carries WHY',
    (Length(LEv) = 1) and (LEv[0].Kind = veSessionFailed)
    and (LEv[0].Detail = 'access denied'));
  LEv := TAefosVisualToolMap.EventsFor(trIgnored, toFailed, vsOperating,
    '', 'boom');
  Check('but a tool we do not draw cannot fail a card either',
    Length(LEv) = 0);

  // The image identity: enough to pair a before with an after, small enough to
  // re-send on every step.
  Check('a capture result yields an id',
    TAefosVisualToolMap.ImageIdOf(
      '{"content":[{"type":"image","data":"QUJDREVGR0hJSktMTU5PUFE=",'
      + '"mimeType":"image/png"}]}') <> '');
  Check('two different pictures get two different ids',
    TAefosVisualToolMap.ImageIdOf('{"data":"AAAAAAAAAAAAAAAAAAAAAAAA"}')
    <> TAefosVisualToolMap.ImageIdOf('{"data":"BBBBBBBBBBBBBBBBBBBBBBBB"}'));
  Check('the same picture gets the same id',
    TAefosVisualToolMap.ImageIdOf('{"data":"AAAAAAAAAAAAAAAAAAAAAAAA"}')
    = TAefosVisualToolMap.ImageIdOf('{"data":"AAAAAAAAAAAAAAAAAAAAAAAA"}'));
  Check('the id is SHORT -- it must not drag the screenshot through every push',
    Length(TAefosVisualToolMap.ImageIdOf(
      '{"data":"' + StringOfChar('Q', 40000) + '"}')) < 40);
  Check('a result with no image yields no id',
    TAefosVisualToolMap.ImageIdOf('{"content":[{"type":"text","text":"ok"}]}')
    = '');

  // The picture itself, on its own channel. The id names it; this IS it.
  Check('the capture becomes something an <img src> can render',
    TAefosVisualToolMap.ImageDataUriOf(
      '{"content":[{"type":"image","data":"QUJDREVGR0hJSktMTU5PUFE=",'
      + '"mimeType":"image/png"}]}')
    = 'data:image/png;base64,QUJDREVGR0hJSktMTU5PUFE=');
  Check('a result with no image yields no picture either',
    TAefosVisualToolMap.ImageDataUriOf('{"content":[]}') = '');
  Check('a missing mime type falls back to PNG rather than to nothing -- a '
    + 'missing comparison is worse than a guessed content type',
    Pos('data:image/png;base64,',
      TAefosVisualToolMap.ImageDataUriOf(
        '{"data":"QUJDREVGR0hJSktMTU5PUFE="}')) = 1);
  Check('and so does a mime type that is not an image at all',
    Pos('data:image/png;base64,',
      TAefosVisualToolMap.ImageDataUriOf(
        '{"data":"QUJDREVGR0hJSktMTU5PUFE=","mimeType":"text/html"}')) = 1);
end;

// The producer end to end: MCP report in, card payload out.
procedure Test_VisualReporter;
var
  LBroadcast: TAefosVisualBroadcast;
  LReporter: TAefosVisualReporter;
  LPushes: Integer;
  LImages: Integer;
  LImageArrivedFirst: Boolean;
  LLast: string;
  LLastImage: string;
  LCapture, LCaptureB: string;
begin
  Writeln('-- Visual Scanner: the whole producer, report to card --');
  LPushes := 0;
  LImages := 0;
  LImageArrivedFirst := False;
  LLast := '';
  LLastImage := '';
  LCapture := '{"content":[{"type":"image","data":"'
    + StringOfChar('Q', 400) + '","mimeType":"image/png"}]}';
  // A DIFFERENT picture on purpose: an after-image identical to the before one
  // would pair by accident and hide a broken id.
  LCaptureB := '{"content":[{"type":"image","data":"'
    + StringOfChar('Z', 512) + '","mimeType":"image/png"}]}';

  LBroadcast := TAefosVisualBroadcast.Create(
    procedure(const APayloadJson: string)
    begin
      Inc(LPushes);
      LLast := APayloadJson;
    end);
  LReporter := TAefosVisualReporter.Create(LBroadcast, True);
  LReporter.ImagePush :=
    procedure(const AImageId, ADataUri: string)
    begin
      // Ordering matters: the card renders from its store, so a picture that
      // lands after the card it belongs to would leave the comparison blank
      // until something else moved.
      if LPushes = 0 then
        LImageArrivedFirst := True;
      Inc(LImages);
      LLastImage := ADataUri;
    end;
  try
    Check('a tool with no visual meaning moves nothing at all',
      (LReporter.Report('desktop__desktop_ping', '{}', '{}', False) = 0)
      and (LPushes = 0));
    Check('and neither does a real tool with no window to key a card by',
      (LReporter.Report('desktop__desktop_invoke', '{}', '{}', False) = 0)
      and (LPushes = 0));

    Check('the screenshot opens the session',
      LReporter.Report('desktop__desktop_window_capture', '{"hwnd":99}',
        LCapture, False) = 2);
    Check('and the picture itself reached the viewer, exactly once',
      (LImages = 1) and (Pos('data:image/png;base64,', LLastImage) = 1));
    Check('the picture arrived BEFORE the card that names it',
      LImageArrivedFirst);
    Check('reading the window is the analysis step',
      LReporter.Report('desktop__desktop_window_tree', '{"hwnd":99}',
        '{"content":[]}', False) = 2);
    Check('and the click is the operation',
      LReporter.Report('desktop__desktop_invoke', '{"hwnd":99}',
        '{"content":[]}', False) = 2);
    Check('every accepted event painted the card exactly once',
      LPushes = 6);
    Check('the card says it is operating',
      Pos('"state":"operating"', LLast) > 0);

    // The order guard. An operation reported against a window nobody looked at
    // must be REFUSED, not drawn -- this is the whole reason the machine and the
    // map judge independently.
    LPushes := 0;
    Check('a click on an unseen window is refused, not animated',
      LReporter.Report('desktop__desktop_invoke', '{"hwnd":7}',
        '{"content":[]}', False) = 0);
    Check('and refusing means the panel heard NOTHING',
      LPushes = 0);
    // Refused by the MAP -- an operation makes no sense for a window nothing has
    // looked at, so no event is produced and the broadcaster is never touched.
    // Which means the refusal costs no session either: a window an agent merely
    // poked at does not leave a card behind waiting to be drawn. The machine is
    // still the second line of defence, and it refuses independently.
    Check('a refused call leaves NO session behind, not even an empty one',
      LBroadcast.Count = 1);

    // A second window is a second card, not a fight over the first.
    Check('another window opens its own session',
      LReporter.Report('desktop__desktop_window_capture', '{"hwnd":1234}',
        LCapture, False) = 2);
    Check('so two windows are two cards',
      LBroadcast.Count = 2);
    Check('the first card is untouched by the second window',
      Pos('"state":"operating"', LBroadcast.PayloadFor('win-99')) > 0);

    LPushes := 0;
    Check('a failure ends its own session',
      LReporter.Report('desktop__desktop_type_text', '{"hwnd":99}',
        '', True) = 1);
    Check('and the card carries the failure',
      Pos('"state":"failed"', LBroadcast.PayloadFor('win-99')) > 0);

    // THE WHOLE ARC, on a window of its own. Caught live: the card sat on
    // "Capture the result" while the agent finished and answered, because the
    // after-capture was the last event anything could produce -- no desktop tool
    // MEANS "verify" or "compare". Driving the four real calls end to end is the
    // only way to prove the card can actually reach done.
    Check('screenshot opens it',
      LReporter.Report('desktop__desktop_window_capture', '{"hwnd":777}',
        LCapture, False) = 2);
    Check('reading it is the scan',
      LReporter.Report('desktop__desktop_window_tree', '{"hwnd":777}',
        '{"content":[]}', False) = 2);
    Check('the click operates it',
      LReporter.Report('desktop__desktop_invoke', '{"hwnd":777}',
        '{"content":[]}', False) = 2);
    Check('and the SECOND screenshot carries it all the way home',
      LReporter.Report('desktop__desktop_window_capture', '{"hwnd":777}',
        LCaptureB, False) = 6);
    Check('the card reaches completed, not a spinner nobody can stop',
      Pos('"state":"completed"', LBroadcast.PayloadFor('win-777')) > 0);
    Check('with both pictures paired for the comparison',
      Pos('"pair":true', LBroadcast.PayloadFor('win-777')) > 0);
  finally
    LReporter.Free;   // owns the broadcast
  end;
end;

// The scanner's timeline. The spec's first rule is "the animation follows a REAL
// EVENT, never a timer" -- so a viewer must be unable to draw a step that did not
// happen, unable to leave one spinning after the session died, and unable to show
// the comparison before both captures landed.
procedure Test_VisualTimeline;
var
  LS: TAefosVisualSession;
  LWhy: string;

  procedure _Fire(const AKind: TAefosVisualEventKind);
  begin
    LS.Apply(VisualEvent(AKind), LWhy);
  end;

  procedure _Capture(const APhase: TAefosVisualPhase; const AId: string);
  begin
    LS.Apply(VisualCaptureEvent(veCaptureStarted, APhase), LWhy);
    LS.Apply(VisualCaptureEvent(veCaptureCompleted, APhase, AId), LWhy);
  end;

begin
  Writeln('-- Visual Scanner: the timeline a viewer draws --');

  // (a) A fresh session has run nothing. Every step is still coming.
  LS := TAefosVisualSession.Create('t-1');
  try
    Check('nothing has happened yet, so nothing is done',
      (LS.StepStatus(vstCaptureBefore) = vssPending) and
      (LS.StepStatus(vstCompare) = vssPending));
    _Fire(veSessionStarted);
    _Capture(vpBefore, 'img-before');
    Check('during the capture, the capture is the ACTIVE step',
      LS.StepStatus(vstCaptureBefore) = vssActive);
    Check('and nothing after it has started',
      LS.StepStatus(vstScan) = vssPending);
    _Fire(veAnalysisStarted);
    Check('scanning: the capture is done, the scan is active',
      (LS.StepStatus(vstCaptureBefore) = vssDone) and
      (LS.StepStatus(vstScan) = vssActive));
  finally
    LS.Free;
  end;

  // (b) THE case the high-water mark exists for. After a failure the state is
  // Failed and every step would look equally un-run -- so the user would lose
  // the record of what the agent actually did before it broke.
  LS := TAefosVisualSession.Create('t-2');
  try
    _Fire(veSessionStarted);
    _Capture(vpBefore, 'img-before');
    _Fire(veAnalysisStarted);
    _Fire(veAnalysisCompleted);
    _Fire(veOperationStarted);
    _Fire(veSessionFailed);
    Check('a failed session still shows what DID happen',
      (LS.StepStatus(vstCaptureBefore) = vssDone) and
      (LS.StepStatus(vstScan) = vssDone));
    Check('the step it died on is marked failed, not pending',
      LS.StepStatus(vstOperate) = vssFailed);
    Check('what will never run says SKIPPED, not "still coming"',
      (LS.StepStatus(vstCaptureAfter) = vssSkipped) and
      (LS.StepStatus(vstVerify) = vssSkipped) and
      (LS.StepStatus(vstCompare) = vssSkipped));
  finally
    LS.Free;
  end;

  // (c) The comparison has a harder gate than "we got there": BOTH captures of
  // THIS session must exist. A viewer renders this answer directly.
  LS := TAefosVisualSession.Create('t-3');
  try
    _Fire(veSessionStarted);
    _Capture(vpBefore, 'img-before');
    _Fire(veAnalysisStarted);
    _Fire(veAnalysisCompleted);
    _Fire(veOperationStarted);
    _Fire(veOperationCompleted);
    _Capture(vpAfter, 'img-after');
    _Fire(veVerificationStarted);
    _Fire(veVerificationCompleted);
    _Fire(veComparisonReady);
    Check('with both captures, the comparison is the active step',
      LS.HasComparisonPair and (LS.StepStatus(vstCompare) = vssActive));
    _Fire(veSessionCompleted);
    Check('a completed session has every step done',
      (LS.StepStatus(vstCaptureBefore) = vssDone) and
      (LS.StepStatus(vstOperate) = vssDone) and
      (LS.StepStatus(vstVerify) = vssDone) and
      (LS.StepStatus(vstCompare) = vssDone));
  finally
    LS.Free;
  end;

  // (d) Cancelled is not failed. The step it stopped on did not break.
  LS := TAefosVisualSession.Create('t-4');
  try
    _Fire(veSessionStarted);
    _Capture(vpBefore, 'img');
    _Fire(veAnalysisStarted);
    _Fire(veSessionCancelled);
    Check('cancelling does not mark the running step as FAILED',
      LS.StepStatus(vstScan) = vssSkipped);
  finally
    LS.Free;
  end;

  // (e) Waiting for permission is not a step, and must not make one spin.
  LS := TAefosVisualSession.Create('t-5');
  try
    _Fire(veSessionStarted);
    _Capture(vpBefore, 'img');
    _Fire(veAnalysisStarted);
    _Fire(veAnalysisCompleted);
    _Fire(vePermissionRequired);
    Check('waiting for permission leaves NO step active',
      (LS.StepStatus(vstScan) = vssDone) and
      (LS.StepStatus(vstOperate) = vssPending));
    Check('every step has a label',
      (TAefosVisualSession.StepText(vstCaptureBefore) <> '') and
      (TAefosVisualSession.StepText(vstCompare) <> ''));
  finally
    LS.Free;
  end;

  // (f) THE CONTRACT with the panel's JS. The viewer reads exactly these keys,
  // so the shape is asserted here rather than discovered in a screenshot.
  LS := TAefosVisualSession.Create('s-json');
  try
    _Fire(veSessionStarted);
    _Capture(vpBefore, 'img-1');
    _Fire(veAnalysisStarted);
    LWhy := LS.ToJson;
    Check('payload carries the session id and the state token',
      (Pos('"id":"s-json"', LWhy) > 0) and (Pos('"state":"scanning"', LWhy) > 0));
    Check('payload carries a human status next to the token',
      Pos('"status":"', LWhy) > 0);
    Check('payload answers "is something really running" so the viewer never '
      + 'has to decide that for itself',
      Pos('"analysing":true', LWhy) > 0);
    Check('payload reports the comparison pair as NOT ready with one capture',
      Pos('"pair":false', LWhy) > 0);
    Check('payload carries every step, with token, label and status',
      (Pos('"k":"capture-before"', LWhy) > 0) and
      (Pos('"k":"compare"', LWhy) > 0) and
      (Pos('"s":"active"', LWhy) > 0) and
      (Pos('"s":"pending"', LWhy) > 0));
    Check('the capture that landed is in the payload',
      Pos('"before":"img-1"', LWhy) > 0);
  finally
    LS.Free;
  end;

  // Free text is the ONE arbitrary value in the payload, and it goes through a
  // quote. Unescaped, a failure message with a quote in it breaks the whole
  // card -- the viewer would get invalid JSON and render nothing at all.
  LS := TAefosVisualSession.Create('s-esc');
  try
    _Fire(veSessionStarted);
    LS.Apply(VisualEvent(veSessionFailed, 'he said "no" \ then left'), LWhy);
    LWhy := LS.ToJson;
    Check('a quote in the detail is escaped, not emitted raw',
      Pos('\"no\"', LWhy) > 0);
    Check('a backslash is escaped too',
      Pos('\', LWhy) > 0);
    Check('a terminal session says so in the payload',
      (Pos('"terminal":true', LWhy) > 0) and (Pos('"state":"failed"', LWhy) > 0));
  finally
    LS.Free;
  end;
end;

// The card's STYLESHEET, checked as a structure instead of as a wall of string
// literals. PR #400 deleted two selector lines and left their declaration bodies
// behind, so PANEL_CSS emitted an orphan `overflow: hidden; ... }` at top level.
// A browser does not stop there: consuming a qualified rule, it swallows tokens
// until the next `{` -- which belonged to `.vs-live-shot`. That rule was dropped
// whole, so the frame lost `position: relative` and `.vs-sweep` (absolute)
// anchored to the PAGE. The scan line then swept the entire card, and the frame
// had no border. Two symptoms, one deleted line, and every compiler stayed green
// because a Pascal string constant cannot be wrong.
procedure Test_PanelCss;
var
  LCss, LPrelude, LSel: string;
  LDepth, LI, LOrphans, LStart, LN: Integer;
  LC: Char;
  LSelectors, LBodies: TArray<string>;
  LLiveShot: string;

  // Comments are not tokens for this purpose; drop them first so a `}` inside
  // prose cannot be mistaken for structure (and vice versa).
  function _StripComments(const AText: string): string;
  var
    LPos, LEnd: Integer;
    LOut: string;
  begin
    LOut := AText;
    repeat
      LPos := Pos('/*', LOut);
      if LPos = 0 then
        Break;
      LEnd := PosEx('*/', LOut, LPos + 2);
      if LEnd = 0 then
      begin
        LOut := Copy(LOut, 1, LPos - 1);
        Break;
      end;
      Delete(LOut, LPos, LEnd + 2 - LPos);
    until False;
    Result := LOut;
  end;

  function _Norm(const AText: string): string;
  begin
    Result := StringReplace(AText, #13, ' ', [rfReplaceAll]);
    Result := StringReplace(Result, #10, ' ', [rfReplaceAll]);
    while Pos('  ', Result) > 0 do
      Result := StringReplace(Result, '  ', ' ', [rfReplaceAll]);
    Result := Trim(Result);
  end;

  // The body of a rule, looked up among the rules the WALK actually recognised
  // -- deliberately NOT a substring search for '.foo {'. The bug being guarded
  // against leaves the text of the rule perfectly intact in the file while a
  // browser throws it away, so a grep-shaped assertion would pass on a
  // stylesheet that renders wrong. Absence here means the parser lost the rule.
  function _RuleOf(const ASelector: string): string;
  var
    LK: Integer;
  begin
    Result := '';
    for LK := 0 to High(LSelectors) do
      if LSelectors[LK] = ASelector then
        Exit(LBodies[LK]);
  end;

begin
  Writeln('-- Visual Scanner: the card stylesheet is structurally sound --');

  LCss := _StripComments(PANEL_CSS);

  // Walk it the way a CSS parser does: at nesting level 0 everything before a
  // `{` is a selector. A selector that contains `;` or `}` is not a selector --
  // it is the wreckage of a half-deleted rule, and it takes the NEXT rule with it.
  LDepth := 0;
  LPrelude := '';
  LSel := '';
  LOrphans := 0;
  LStart := 0;
  LSelectors := nil;
  LBodies := nil;
  for LI := 1 to Length(LCss) do
  begin
    LC := LCss[LI];
    if LDepth = 0 then
    begin
      if LC = '{' then
      begin
        LSel := _Norm(LPrelude);
        if (LSel = '') or (Pos(';', LSel) > 0) or (Pos('}', LSel) > 0) then
        begin
          Inc(LOrphans);
          Writeln('   orphan rule body before selector: ',
            Copy(LSel, 1, 90));
          LSel := '';  // not a selector, so no rule is recorded under it
        end;
        LPrelude := '';
        LStart := LI + 1;
        LDepth := 1;
      end
      else
        LPrelude := LPrelude + LC;
    end
    else if LC = '{' then
      Inc(LDepth)
    else if LC = '}' then
    begin
      Dec(LDepth);
      if (LDepth = 0) and (LSel <> '') then
      begin
        LN := Length(LSelectors);
        SetLength(LSelectors, LN + 1);
        SetLength(LBodies, LN + 1);
        LSelectors[LN] := LSel;
        LBodies[LN] := Copy(LCss, LStart, LI - LStart);
      end;
    end;
  end;

  Check('every rule in PANEL_CSS has a real selector (no orphan bodies)',
    LOrphans = 0);
  Check('PANEL_CSS closes every block it opens', LDepth = 0);
  Check('nothing dangles after the last rule', Trim(LPrelude) = '');

  // The specific rule the orphans killed. Assert the containment contract by
  // its CONSEQUENCE, not by grepping the file: the sweep is absolutely
  // positioned, so its frame MUST establish a positioning context.
  LLiveShot := _RuleOf('.vs-live-shot');
  Check('.vs-live-shot survives parsing as its own rule', LLiveShot <> '');
  Check('the sweep is contained: .vs-live-shot is a positioning context',
    Pos('position: relative', LLiveShot) > 0);
  Check('the frame clips the sweep at its edges',
    Pos('overflow: hidden', LLiveShot) > 0);
  Check('the scan line is absolute, hence needs that context',
    Pos('position: absolute', _RuleOf('.vs-sweep')) > 0);
end;

// One permission card, two containers.
//
// The prompt appears inside the chat panel and, when no panel is open, in a
// borderless window of its own. The owner asked for one look and had to ask
// more than once, because "the same design" built twice is two designs that
// happen to agree today.
//
// The first attempt at the second container pointed it at the panel's shell and
// opened the ENTIRE CHAT in a frameless window (PR #390). So this checks both
// halves of the contract: the standalone document IS the card, and it is ONLY
// the card.
procedure Test_ConsentDocument;
var
  LShell, LDoc: string;
begin
  Writeln('-- Permission card: one renderer, two containers --');

  LShell := TRenderProtocol.BuildShell(TPanelTheme.Dark);
  LDoc := TRenderProtocol.BuildConsentDocument(TPanelTheme.Dark);

  // Containment, not resemblance. Both documents are built by splicing the same
  // constants, so each must contain them BYTE FOR BYTE. Someone who edits one
  // copy of the card can only do it by editing the constant, which moves both --
  // and if they reintroduce a private copy anywhere, this stops holding.
  Check('the panel embeds the shared card CSS verbatim',
    (PERMISSION_CSS <> '') and (Pos(PERMISSION_CSS, LShell) > 0));
  Check('and so does the standalone document',
    Pos(PERMISSION_CSS, LDoc) > 0);
  Check('the panel embeds the shared card markup verbatim',
    (PERMISSION_HTML <> '') and (Pos(PERMISSION_HTML, LShell) > 0));
  Check('and so does the standalone document',
    Pos(PERMISSION_HTML, LDoc) > 0);
  Check('the panel embeds the shared card script verbatim',
    (PERMISSION_JS <> '') and (Pos(PERMISSION_JS, LShell) > 0));
  Check('and so does the standalone document',
    Pos(PERMISSION_JS, LDoc) > 0);

  // The half that PR #390 got wrong. A frameless window is a fine container for
  // a card and a terrible one for a chat.
  Check('THE #390 BUG: the standalone document has no composer',
    Pos('ds-input', LDoc) = 0);
  Check('...no chat header',
    (Pos('ds-header', LDoc) = 0) and (Pos('ds-model-pill', LDoc) = 0));
  Check('...no welcome screen',
    Pos('ds-welcome', LDoc) = 0);
  Check('...and no transcript to append to',
    (Pos('dsAppend', LDoc) = 0) and (Pos('ds-log', LDoc) = 0));
  // Those are all present in the shell, so the checks above are testing the
  // difference between the documents and not the absence of the strings.
  Check('the panel shell DOES have all of that (so the checks mean something)',
    (Pos('ds-input', LShell) > 0) and (Pos('ds-header', LShell) > 0) and
    (Pos('dsAppend', LShell) > 0));

  // Weight: the shell drags marked + highlight.js. A card that waits on those
  // to parse is a card that appears late for no reason.
  Check('the standalone document does not carry the markdown/highlight bundles',
    (Pos('marked', LDoc) = 0) and (Pos('hljs', LDoc) = 0));
  Check('and is a small fraction of the shell',
    (Length(LDoc) > 0) and (Length(LDoc) < Length(LShell) div 10));

  // It still has to WORK: the host calls the same entry point and listens for
  // the same three messages, in the same order on screen.
  Check('the host''s entry point is there',
    Pos('window.dsShowPermission', LDoc) > 0);
  Check('all three decisions can be posted',
    (Pos('ds-perm-deny', LDoc) > 0) and (Pos('ds-perm-session', LDoc) > 0) and
    (Pos('ds-perm-once', LDoc) > 0));
  Check('Deny comes first -- reversing the buttons alone made it read as a '
    + 'different screen',
    (Pos('ds-perm-deny', LDoc) < Pos('ds-perm-session', LDoc)) and
    (Pos('ds-perm-session', LDoc) < Pos('ds-perm-once', LDoc)));
  Check('it is a complete document, not a fragment',
    (Pos('<!DOCTYPE html>', LDoc) = 1) and (Pos('</html>', LDoc) > 0));
  Check('the theme variables are injected, so it is not unstyled',
    (Pos('--ds-warn-rgb', LDoc) > 0) and (Pos('--ds-primary-hi', LDoc) > 0));
  Check('the card''s animation comes with it',
    Pos('@keyframes ds-mem-pop', LDoc) > 0);

  // Sizing the window to the card, and the loop that lurks in it. The card is
  // min(560px, 94vw) wide with a 56vh body -- correct inside a panel, and a
  // feedback loop in a window that resizes to fit it: the window shrinks to the
  // card, the card shrinks because the viewport did, and so on down. The
  // standalone document pins both in pixels.
  Check('the standalone card is pinned in px, so fitting cannot chase itself',
    Pos('#ds-perm-modal { width: 560px; }', LDoc) > 0);
  Check('and its body is capped in px, not in vh',
    Pos('#ds-perm-modal .ds-perm-body { max-height: 420px; }', LDoc) > 0);
  Check('the override comes AFTER the shared rule, or the cascade ignores it',
    Pos('#ds-perm-modal { width: 560px; }', LDoc) > Pos(PERMISSION_CSS, LDoc));
  Check('the page reports its size so the window can fit it',
    Pos('card:size:', LDoc) > 0);
  Check('the size message is NOT under the perm: prefix, where anything '
    + 'unrecognised counts as a denial',
    Pos('perm:size', LDoc) = 0);
  Check('and the shared card does not carry it -- only this container has a '
    + 'window to fit',
    (Pos('card:size:', PERMISSION_JS) = 0) and
    (Pos('card:size:', LShell) = 0));

  // WHERE the card goes. The rule looked obvious and was wrong: the global
  // holding the chat panel is set on first creation and never returns to nil,
  // so "is there a panel" stayed TRUE for a user who had closed the chat. The
  // card then rendered into a hidden window and reported success -- the request
  // was never seen, and five minutes later the timeout denied it for them.
  Check('a panel that is on screen keeps the card',
    not TAefosConsentModel.RoutesToOwnWindow(True, True));
  Check('THE TRAP: a panel that EXISTS but is not on screen does not',
    TAefosConsentModel.RoutesToOwnWindow(True, False));
  Check('no panel at all routes to the standalone window',
    TAefosConsentModel.RoutesToOwnWindow(False, False));
  Check('and a claim of being on screen without a panel is not trusted either',
    TAefosConsentModel.RoutesToOwnWindow(False, True));
end;

// The two writers of the shared config, taking turns.
//
// %APPDATA%\Aefos\.aefos\config.json is the "one brain" file and it has TWO
// writers: the chat (TConfigService) and the Tools > Options page
// (TAefosFlowConfigStore). Each is already tested on its own, and each is
// correct on its own -- that was true on the day the bug shipped too. The chat
// serialised the document from scratch, so every key it did not model vanished
// on the next save, and the symptom reached the owner as "Options is not
// saving". Options WAS saving. The chat was deleting it afterwards.
//
// So the interesting property is not "writer X preserves foreign keys". It is
// that A-then-B-then-A loses NOTHING, which is the only thing a user ever
// experiences, and which no single-writer test can see.
procedure Test_SharedConfigTwoWriters;
var
  LDisk: string;

  // What the chat's serialiser produces: ONLY the keys TConfig models. Written
  // out here rather than mocked, because this shape IS the hazard -- the save
  // path starts from a document that has never heard of the other writer.
  function _ChatSerialised(const AModel: string): string;
  begin
    Result := '{"model":"' + AModel + '","executor":"codex","timeout_ms":120000}';
  end;

  // Assertions read PARSED VALUES, never substrings. The two writers do not
  // even format alike -- one emits indented JSON, the other compact -- so a
  // grep-shaped check would be measuring whitespace and would pass or fail for
  // reasons that have nothing to do with whether a setting survived.
  function _Str(const AJson, AName: string): string;
  var
    LVal: TJSONValue;
  begin
    Result := #0;  // distinguishable from a legitimately empty string
    LVal := TJSONObject.ParseJSONValue(AJson);
    try
      if LVal is TJSONObject then
        if not TJSONObject(LVal).TryGetValue<string>(AName, Result) then
          Result := #0;
    finally
      LVal.Free;
    end;
  end;

  function _Int(const AJson, AName: string): Integer;
  var
    LVal: TJSONValue;
  begin
    Result := MaxInt;  // "absent", and never a value a knob can hold
    LVal := TJSONObject.ParseJSONValue(AJson);
    try
      if LVal is TJSONObject then
        if not TJSONObject(LVal).TryGetValue<Integer>(AName, Result) then
          Result := MaxInt;
    finally
      LVal.Free;
    end;
  end;

  // Boolean absence has to be tellable from False -- the bug DELETED keys, and
  // a missing key read as False would look exactly like a saved False.
  function _BoolIs(const AJson, AName: string; const AExpected: Boolean): Boolean;
  var
    LVal: TJSONValue;
    LGot: Boolean;
  begin
    Result := False;
    LVal := TJSONObject.ParseJSONValue(AJson);
    try
      if LVal is TJSONObject then
        if TJSONObject(LVal).TryGetValue<Boolean>(AName, LGot) then
          Result := LGot = AExpected;
    finally
      LVal.Free;
    end;
  end;

  function _Has(const AJson, AName: string): Boolean;
  var
    LVal: TJSONValue;
  begin
    Result := False;
    LVal := TJSONObject.ParseJSONValue(AJson);
    try
      if LVal is TJSONObject then
        Result := TJSONObject(LVal).GetValue(AName) <> nil;
    finally
      LVal.Free;
    end;
  end;

begin
  Writeln('-- Shared config: the two writers take turns and nothing is lost --');

  // A realistic file: chat keys, the Options page's four agent knobs, the
  // inline-completion knobs, and a key belonging to neither -- standing in for
  // the third writer the next feature will add.
  LDisk :=
    '{"model":"gpt-5.6-sol","executor":"codex","timeout_ms":120000,' +
    '"agent_consent_mode":0,"agent_edit_review_mode":0,"agent_auto_save":false,' +
    '"issue_reporting":false,' +
    '"inline_completion_enabled":true,' +
    '"inline_completion_shortcut":"Ctrl+Alt+Space",' +
    '"some_future_feature":{"kept":true,"list":[1,2]}}';

  // 1. The user changes the four knobs on the Options page.
  LDisk := TAefosFlowConfigStore.SetFlowKnobsInJson(LDisk, 2, 1, True, True);
  Check('Options wrote its own knobs',
    _BoolIs(LDisk, 'agent_auto_save', True) and
    (_Int(LDisk, 'agent_consent_mode') = 2));
  Check('...without touching the chat''s keys',
    (_Str(LDisk, 'model') = 'gpt-5.6-sol') and
    (_Int(LDisk, 'timeout_ms') = 120000));
  Check('...or the inline-completion keys',
    _Str(LDisk, 'inline_completion_shortcut') = 'Ctrl+Alt+Space');
  Check('...or a key belonging to neither writer',
    _Has(LDisk, 'some_future_feature'));

  // 2. The user then picks a different model in the chat. THIS is the step that
  // used to wipe step 1: the chat rebuilt the file from its own fields alone.
  LDisk := TConfigService._MergeUnknownKeys(_ChatSerialised('gpt-6'), LDisk);
  Check('the chat''s own change landed', _Str(LDisk, 'model') = 'gpt-6');
  Check('THE BUG: the knobs Options just saved are still there, still true',
    _BoolIs(LDisk, 'agent_auto_save', True) and
    _BoolIs(LDisk, 'issue_reporting', True) and
    (_Int(LDisk, 'agent_consent_mode') = 2) and
    (_Int(LDisk, 'agent_edit_review_mode') = 1));
  Check('and so is everything neither writer models',
    _Has(LDisk, 'some_future_feature'));

  // 3. Back to Options, on top of the chat's write. The symmetric direction:
  // Options must not revert the model the chat just chose.
  LDisk := TAefosFlowConfigStore.SetInlineKnobsInJson(LDisk, False, 'Ctrl+J');
  Check('Options wrote the inline knobs',
    _BoolIs(LDisk, 'inline_completion_enabled', False) and
    (_Str(LDisk, 'inline_completion_shortcut') = 'Ctrl+J'));
  Check('and did NOT revert the model the chat had just chosen',
    _Str(LDisk, 'model') = 'gpt-6');
  Check('the agent knobs survived a third write too',
    _BoolIs(LDisk, 'agent_auto_save', True));
  Check('and so did the key nobody owns',
    _Has(LDisk, 'some_future_feature'));

  // 4. A save that changes nothing must still not be a way to lose something,
  // and a knob saved as FALSE must not read as "absent" on the way back --
  // deleting a key and storing false look identical to any careless check.
  LDisk := TConfigService._MergeUnknownKeys(_ChatSerialised('gpt-6'), LDisk);
  Check('an idempotent save keeps every foreign key',
    _Has(LDisk, 'some_future_feature') and
    (_Int(LDisk, 'agent_consent_mode') = 2));
  Check('a knob whose value is FALSE is still present, not deleted',
    _BoolIs(LDisk, 'inline_completion_enabled', False));
  Check('and the shortcut the other writer set is untouched',
    _Str(LDisk, 'inline_completion_shortcut') = 'Ctrl+J');
end;

// A card must not outlive the turn that drew it.
//
// The card only moves when a desktop tool reports a fact. So when the agent read
// the control tree, worked the answer out in its head and replied WITHOUT
// operating the app, nothing ever told the card the story was over: four pending
// steps and a scan line sweeping over a screenshot of a program nobody was
// touching, under a conversation that had already printed its answer. No tool
// call was coming to end it, because the agent had stopped making them.
procedure Test_VisualTurnEnd;
var
  LS: TAefosVisualSession;
  LB: TAefosVisualBroadcast;
  LWhy: string;
  LPushes: Integer;
  LLast: string;
begin
  Writeln('-- Visual Scanner: the turn ending closes the card --');

  // (a) Abandoned is its OWN terminal state, not cancelled. Cancelled means
  // somebody said no; this means nobody said anything. One label for both would
  // blame the user for the agent's shortcut.
  LS := TAefosVisualSession.Create('t-abandon');
  try
    LS.Apply(VisualEvent(veSessionStarted), LWhy);
    LS.Apply(VisualCaptureEvent(veCaptureStarted, vpBefore), LWhy);
    LS.Apply(VisualCaptureEvent(veCaptureCompleted, vpBefore, 'img-b'), LWhy);
    LS.Apply(VisualEvent(veAnalysisStarted), LWhy);
    LS.Apply(VisualEvent(veAnalysisCompleted), LWhy);
    // Exactly where the live run stopped: analysed, never operated.
    Check('before the turn ends the session is still live',
      not LS.IsTerminal);
    Check('the turn ending is accepted from mid-flight',
      LS.Apply(VisualEvent(veSessionAbandoned), LWhy));
    Check('and the session is now terminal', LS.IsTerminal);
    Check('it says the turn ended, not that anyone cancelled',
      (TAefosVisualSession.StateToken(vsAbandoned) = 'abandoned') and
      (TAefosVisualSession.StatusText(vsAbandoned) =
        'Stopped when the turn ended'));
    Check('the payload marks it terminal, so the sweep stops',
      Pos('"terminal":true', LS.ToJson) > 0);

    // What the user watched really happen is preserved; what never ran says so.
    Check('the work that DID happen is still shown as done',
      (LS.StepStatus(vstCaptureBefore) = vssDone) and
      (LS.StepStatus(vstScan) = vssDone));
    Check('the steps that never ran say SKIPPED, not "still coming"',
      (LS.StepStatus(vstOperate) = vssSkipped) and
      (LS.StepStatus(vstCaptureAfter) = vssSkipped) and
      (LS.StepStatus(vstVerify) = vssSkipped) and
      (LS.StepStatus(vstCompare) = vssSkipped));
    Check('nothing marks a step FAILED -- nothing failed',
      (LS.StepStatus(vstOperate) <> vssFailed) and
      (LS.StepStatus(vstScan) <> vssFailed));
    Check('a late event cannot resurrect it',
      not LS.Apply(VisualEvent(veOperationStarted), LWhy));
  finally
    LS.Free;
  end;

  // (b) The broadcaster ends every live session at the turn boundary -- and
  // FORGETS them, so the next turn on the same window gets a fresh card instead
  // of being refused by a terminal one.
  LPushes := 0;
  LLast := '';
  LB := TAefosVisualBroadcast.Create(
    procedure(const APayloadJson: string)
    begin
      Inc(LPushes);
      LLast := APayloadJson;
    end);
  try
    LB.Report('win-a', VisualEvent(veSessionStarted), LWhy);
    LB.Report('win-a', VisualCaptureEvent(veCaptureStarted, vpBefore), LWhy);
    LB.Report('win-b', VisualCaptureEvent(veCaptureStarted, vpBefore), LWhy);
    // One already finished on its own: closing must not touch it.
    LB.Report('win-c', VisualCaptureEvent(veCaptureStarted, vpBefore), LWhy);
    LB.Report('win-c', VisualEvent(veSessionFailed, 'boom'), LWhy);
    Check('three sessions are being tracked', LB.Count = 3);

    LPushes := 0;
    Check('closing ends exactly the two live ones', LB.CloseLive = 2);
    Check('each one repainted, so no card is left looking live',
      LPushes = 2);
    Check('and they are forgotten, so the next turn starts clean',
      LB.Count = 1);
    Check('the one that had already finished survives untouched',
      LB.StateOf('win-c') = vsFailed);

    Check('closing again ends nothing', LB.CloseLive = 0);

    // The reason forgetting matters: the card is keyed by the WINDOW, so a
    // terminal leftover would make the machine refuse the next turn's work on
    // that same window and no card would appear at all.
    Check('the same window can host a brand-new card next turn',
      LB.Report('win-a', VisualCaptureEvent(veCaptureStarted, vpBefore), LWhy));
    Check('and it starts from the beginning',
      LB.StateOf('win-a') = vsCapturingBefore);
  finally
    LB.Free;
  end;
end;

// The label on a stored session row. The panel used to write a hard-coded
// 'claude' into every session it saved, so a conversation held with Codex --
// the FACTORY DEFAULT executor -- was filed under a CLI that never saw it. The
// panel now asks the executor, and this covers the other half: turning what was
// stored into what the row shows, WITHOUT inventing an answer.
procedure Test_SessionExecutorLabel;
var
  LKind: TExecutorKind;
  LToken: string;
begin
  Writeln('-- Sessions: the row names the executor that actually ran it --');

  // The trap this function exists for. ParseExecutorKind degrades anything it
  // does not recognise to ekClaude, which is correct for config.json (a typo
  // must still boot the chat) and a lie for a label.
  Check('ParseExecutorKind still degrades an unknown token to ekClaude',
    TProviderRegistry.ParseExecutorKind('nonsense') = ekClaude);
  Check('...and an EMPTY token degrades the same way',
    TProviderRegistry.ParseExecutorKind('') = ekClaude);
  Check('so a session with no executor recorded is labelled with NOTHING',
    TProviderRegistry.TokenDisplayName('') = '');
  Check('and neither is a token the mapping does not own',
    TProviderRegistry.TokenDisplayName('nonsense') = '');

  // The reported symptom: a conversation run on gpt-5.6-sol (Codex) listed as
  // "claude". A MODEL name is not an executor token and must not resolve to one.
  Check('a model name is not an executor and gets no label',
    TProviderRegistry.TokenDisplayName('gpt-5.6-sol') = '');

  Check('codex reads as Codex, not as the default',
    TProviderRegistry.TokenDisplayName('codex') = 'Codex');
  Check('claude still reads as Claude Code',
    TProviderRegistry.TokenDisplayName('claude') = 'Claude Code');
  Check('the local runtime keeps its vendor-neutral name',
    TProviderRegistry.TokenDisplayName('ollama') = 'Local models (Ollama)');
  Check('case and stray spaces do not lose the label',
    (TProviderRegistry.TokenDisplayName('CODEX') = 'Codex') and
    (TProviderRegistry.TokenDisplayName('  codex  ') = 'Codex'));

  // Every executor we ship must survive the round trip the panel performs:
  // store the token on save, resolve it back to a name on display. A kind added
  // later without a token or a name fails here instead of showing up blank.
  for LKind := Low(TExecutorKind) to High(TExecutorKind) do
  begin
    LToken := TProviderRegistry.ExecutorKindToString(LKind);
    Check('token "' + LToken + '" round-trips to its display name',
      TProviderRegistry.TokenDisplayName(LToken) =
        TProviderRegistry.ExecutorKindDisplayName(LKind));
    Check('token "' + LToken + '" is never blank',
      Trim(LToken) <> '');
  end;
end;

// The broadcaster: what the panel is told, and -- more importantly -- what it is
// NOT told. A UI that redraws on a refused event is a UI that hides the bug that
// produced it.
procedure Test_VisualBroadcast;
var
  LB: TAefosVisualBroadcast;
  LSent: TArray<string>;
  LWhy: string;
  LOk: Boolean;
begin
  Writeln('-- Visual Scanner: what reaches the panel --');
  LSent := nil;
  LB := TAefosVisualBroadcast.Create(
    procedure(const APayload: string)
    begin
      SetLength(LSent, Length(LSent) + 1);
      LSent[High(LSent)] := APayload;
    end);
  try
    LOk := LB.Report('s1', VisualEvent(veSessionStarted), LWhy);
    Check('a real move reaches the panel', LOk and (Length(LSent) = 1));
    Check('and it carries the session id, so the card can be keyed',
      Pos('"id":"s1"', LSent[0]) > 0);

    // THE case this class exists for. The machine refuses an event that does
    // not belong; pushing anyway would paint a convincing animation over a bug.
    LOk := LB.Report('s1', VisualEvent(veOperationStarted), LWhy);
    Check('an event that does not belong is refused',
      (not LOk) and (LWhy <> ''));
    Check('and NOTHING is sent to the panel', Length(LSent) = 1);

    // One card, many updates.
    LB.Report('s1', VisualCaptureEvent(veCaptureStarted, vpBefore), LWhy);
    LB.Report('s1', VisualCaptureEvent(veCaptureCompleted, vpBefore, 'img'), LWhy);
    LB.Report('s1', VisualEvent(veAnalysisStarted), LWhy);
    Check('every real move is one more update of the SAME session',
      (Length(LSent) = 4) and (Pos('"id":"s1"', LSent[3]) > 0));
    Check('the last payload reflects the newest state',
      Pos('"state":"scanning"', LSent[3]) > 0);
    Check('one session tracked, not one per event', LB.Count = 1);

    // A second session is a second card.
    LB.Report('s2', VisualEvent(veSessionStarted), LWhy);
    Check('a different id is a different session', LB.Count = 2);
    Check('and the payload says which one', Pos('"id":"s2"', LSent[4]) > 0);

    // An id-less report cannot be addressed by the panel, ever.
    LOk := LB.Report('   ', VisualEvent(veSessionStarted), LWhy);
    Check('a session with no id is refused rather than minted anonymously',
      (not LOk) and (LWhy = 'visual-no-session-id') and (LB.Count = 2));

    // Repaint after the WebView reloads: the DOM is gone, the sessions are not.
    Check('a tracked session can be re-rendered from out here',
      Pos('"id":"s1"', LB.PayloadFor('s1')) > 0);
    Check('an unknown session yields nothing, never a bogus card',
      LB.PayloadFor('nope') = '');

    // The bridge call the panel actually receives. The payload is handed over
    // as a JSON STRING for the viewer to parse -- NOT spliced in raw. Spliced,
    // one unescaped quote inside a failure message becomes a syntax error that
    // kills every later bridge call on the same page, not just this card.
    LWhy := TRenderProtocol.ScannerScript(LB.PayloadFor('s1'));
    Check('the script guards on the function existing, like every other bridge '
      + 'call (the shell defines it only after load)',
      Pos('window.dsScanner && window.dsScanner(', LWhy) > 0);
    Check('the payload travels as an ENCODED string, not as a raw object',
      (Pos('("{', LWhy) > 0) and (Pos('({"', LWhy) = 0));
    Check('the quotes inside the payload are escaped, so one failure message '
      + 'cannot break the whole script',
      Pos('\"id\"', LWhy) > 0);

    LB.Forget('s1');
    Check('forgetting really forgets',
      (LB.Count = 1) and (LB.PayloadFor('s1') = ''));
  finally
    LB.Free;
  end;
end;

// Inline completion policy. Every rejection asserted here is a shape a real
// completion model produces and that would otherwise be painted into the editor.
procedure Test_InlineCompletion;
var
  LDoc: string;
  LSug: TInlineSuggestion;
  LPrefix: string;
  LSuffix: string;
  LBody: string;
  LOut: string;
  LErr: string;
  LRaw: string;
  LIdx: Integer;
begin
  Writeln('-- Inline completion (ghost text) policy --');

  // (a) The window around the caret never starts or ends mid-line: a prefix cut
  // through an identifier makes the model complete the fragment, not the code.
  LDoc := 'unit A;'#10'interface'#10'procedure P;'#10'implementation'#10 +
          'procedure P;'#10'begin'#10'  X := 1;'#10'end;'#10;
  LPrefix := TAefosInlineCompletion.BuildPrefix(LDoc, Pos('  X := 1;', LDoc));
  Check('prefix stops at the caret', Pos('X := 1;', LPrefix) = 0);
  Check('prefix keeps the routine the caret is inside',
    Pos('procedure P;'#10'begin', LPrefix) > 0);
  LSuffix := TAefosInlineCompletion.BuildSuffix(LDoc, Pos('  X := 1;', LDoc));
  Check('suffix starts at the caret', Copy(LSuffix, 1, 3) = '  X');
  Check('suffix carries the code that follows', Pos('end;', LSuffix) > 0);
  Check('an empty document yields an empty window',
    (TAefosInlineCompletion.BuildPrefix('', 1) = '') and
    (TAefosInlineCompletion.BuildSuffix('', 1) = ''));

  // (b) A plain, useful suggestion survives.
  LSug := TAefosInlineCompletion.Sanitize('    Exit;', '  if X = 0 then', 17, '');
  Check('a good one-line suggestion is accepted',
    LSug.Accepted and (TAefosInlineCompletion.FirstLine(LSug) = '    Exit;') and
    (TAefosInlineCompletion.LineCount(LSug) = 1));

  // (c) The shapes a model really returns, each refused for its own reason.
  LSug := TAefosInlineCompletion.Sanitize('', '  if X = 0 then', 17, '');
  Check('empty reply refused', (not LSug.Accepted) and (LSug.Reason = irEmpty));
  LSug := TAefosInlineCompletion.Sanitize('     ', '  if X = 0 then', 17, '');
  Check('whitespace-only reply refused',
    (not LSug.Accepted) and (LSug.Reason = irOnlyWhitespace));
  // Fenced code: strip the fence rather than paint backticks in the editor.
  LSug := TAefosInlineCompletion.Sanitize('```pascal'#10'    Exit;'#10'```',
    '  if X = 0 then', 17, '');
  Check('a fenced reply is unwrapped, not painted verbatim',
    LSug.Accepted and (TAefosInlineCompletion.FirstLine(LSug) = '    Exit;') and
    (TAefosInlineCompletion.LineCount(LSug) = 1));
  LSug := TAefosInlineCompletion.Sanitize('    Exit;   ', '  if X = 0 then', 17, '');
  Check('trailing whitespace is dropped (invisible in a ghost, real on accept)',
    LSug.Accepted and (TAefosInlineCompletion.FirstLine(LSug) = '    Exit;'));

  // (c1) THE BLOCK. One line was not convincing and it was never a model limit:
  // the same prompt returns a whole try/finally. Every line is kept now, in
  // order, and the IDE layer paints them over the lines below the caret.
  LSug := TAefosInlineCompletion.Sanitize(
    '  try'#10'    LS.LoadFromFile(AName);'#10'  finally'#10'    LS.Free;'#10'  end;',
    '  LS := TStringList.Create;', 28, '');
  Check('a multi-line block is kept whole, in order',
    LSug.Accepted and (TAefosInlineCompletion.LineCount(LSug) = 5) and
    (LSug.Lines[0] = '  try') and (LSug.Lines[4] = '  end;'));
  Check('the block joins with the caller''s line break',
    TAefosInlineCompletion.JoinLines(LSug, '|') =
      '  try|    LS.LoadFromFile(AName);|  finally|    LS.Free;|  end;');
  // A preview may not hide more of the file than a preview should, so the block
  // is capped -- and says so, because a preview that silently loses its ending
  // is a preview that lies.
  LRaw := '';
  for LIdx := 1 to INLINE_MAX_LINES + 4 do
    LRaw := LRaw + Format('  A%d := %d;', [LIdx, LIdx]) + #10;
  LSug := TAefosInlineCompletion.Sanitize(LRaw, '  begin', 10, '');
  Check('a block longer than the paint cap is FLAGGED but NOT cut',
    LSug.Accepted and LSug.Truncated and
    (TAefosInlineCompletion.LineCount(LSug) = INLINE_MAX_LINES + 4));
  Check('a block within the cap is NOT flagged',
    TAefosInlineCompletion.Sanitize('  A := 1;'#10'  B := 2;', '  begin', 10, '')
      .Truncated = False);
  // THE reason the cap may not touch the content. A block whose tail was thrown
  // away is accepted as broken code: this one lost its `end;` and the unit
  // stopped compiling (owner screenshot, 2026-08-04). INLINE_MAX_LINES limits
  // what is PAINTED; Tab always inserts the whole thing.
  LSug := TAefosInlineCompletion.Sanitize(
    '  if X = 1 then'#10'  begin'#10'    A := 1;'#10'    B := 2;'#10'    C := 3;'#10 +
    '    D := 4;'#10'    E := 5;'#10'    F := 6;'#10'  end;', '  begin', 10, '');
  Check('the closing end; of an over-long block survives to be inserted',
    LSug.Accepted and LSug.Truncated and
    (LSug.Lines[High(LSug.Lines)] = '  end;'));
  Check('an interior blank line is KEPT (only trailing ones go)',
    TAefosInlineCompletion.LineCount(
      TAefosInlineCompletion.Sanitize('  A := 1;'#10#10'  B := 2;', '  begin', 10, '')) = 3);
  // Trailing blank lines are invisible in a ghost and become real on accept.
  LSug := TAefosInlineCompletion.Sanitize('  A := 1;'#10#10'   '#10, '  begin', 10, '');
  Check('trailing blank lines are dropped from the block',
    LSug.Accepted and (TAefosInlineCompletion.LineCount(LSug) = 1));

  // (c2) Where a block stops being a suggestion. Seen live (2026-08-03): with
  // room to talk, the model walks past the end of the routine and keeps going,
  // emitting `end.` and a closing fence.
  LSug := TAefosInlineCompletion.Sanitize(
    '  A := 1;'#10'end;'#10#10'end.'#10, '  begin', 10, '');
  Check('the block is cut where the model leaves the unit',
    LSug.Accepted and (TAefosInlineCompletion.LineCount(LSug) = 2) and
    (LSug.Lines[1] = 'end;'));
  // ... and where it stops inventing and starts reproducing the file. TWO
  // consecutive matches, never one: a block that ends in `end;` is closing
  // ITSELF, and the routine below ends in `end;` too -- cutting there would
  // amputate the suggestion and leave the file uncompilable.
  LSug := TAefosInlineCompletion.Sanitize(
    '  A := 1;'#10'  LS.Free;'#10'end;', '  begin', 10,
    #10'  LS.Free;'#10'end;'#10);
  Check('a block is cut where it starts reproducing the code below',
    LSug.Accepted and (TAefosInlineCompletion.LineCount(LSug) = 1) and
    (LSug.Lines[0] = '  A := 1;'));
  LSug := TAefosInlineCompletion.Sanitize(
    '  try'#10'    A := 1;'#10'  finally'#10'    LS.Free;'#10'  end;', '  begin',
    10, #10'end;'#10);
  Check('a block keeps the end; that closes ITSELF',
    LSug.Accepted and (TAefosInlineCompletion.LineCount(LSug) = 5) and
    (LSug.Lines[4] = '  end;'));
  // (c3) THE MEASURED REPLY. qwen2.5-coder:14b, 2026-08-04, caret after
  // "LS := TStringList.Create;" with "end;" / blank / "end." below it. It closed
  // its own try/finally, then closed the ROUTINE with an end; the file already
  // had, then started writing a second procedure. Both end;-s trim to the same
  // string, so only the indentation tells them apart -- which is exactly what
  // the cut compares. Cutting one line too early would drop the try's own end;
  // and leave the unit uncompilable; cutting too late would duplicate the
  // routine's end; and do the same.
  LSug := TAefosInlineCompletion.Sanitize(
    '  try'#10'    LS.LoadFromFile(AName);'#10'  finally'#10'    LS.Free;'#10 +
    '  end;'#10'end;'#10#10'procedure TForm1.Button1Click(Sender: TObject);'#10 +
    'begin'#10'  LoadFile(''example.txt'');',
    '  LS := TStringList.Create;', 28, 'end;'#10#10'end.'#10);
  Check('the measured overrun is cut at the file''s own end;, not before it',
    LSug.Accepted and (TAefosInlineCompletion.LineCount(LSug) = 5) and
    (LSug.Lines[0] = '  try') and (LSug.Lines[4] = '  end;'));

  // (c2) THE case that nearly killed the feature. When the caret line is already
  // complete -- most of real code -- the model answers with a LEADING newline:
  // "what comes next goes on a new line". Measured live at the same caret:
  // stop=newline gave '', no stop gave '\n    Exit;'. So the break must be
  // understood, not truncated and not treated as an empty reply.
  // Column 22, not 21: the line is 21 characters, so the caret is AT ITS END
  // only at 22. (21 sits before the last character, which the policy rightly
  // refuses -- the user's own text would be under the ghost.)
  LSug := TAefosInlineCompletion.Sanitize(#10'    Exit;', '    ShowMessage(''x'');',
    22, '');
  Check('a leading break marks the suggestion as next-line',
    LSug.Accepted and LSug.NewLine and
    (TAefosInlineCompletion.FirstLine(LSug) = '    Exit;'));
  Check('a same-line suggestion is NOT marked next-line',
    TAefosInlineCompletion.Sanitize('    Exit;', '  if X = 0 then', 17, '')
      .NewLine = False);
  // CRLF, since that is what a Windows editor round-trips.
  LSug := TAefosInlineCompletion.Sanitize(#13#10'  end;', '  if X = 0 then', 17, '');
  Check('CRLF is understood the same way',
    LSug.Accepted and LSug.NewLine and
    (TAefosInlineCompletion.FirstLine(LSug) = '  end;'));
  // A break that leads to nothing is still nothing.
  LSug := TAefosInlineCompletion.Sanitize(#10, '  if X = 0 then', 17, '');
  Check('a bare line break is still an empty reply',
    (not LSug.Accepted) and (LSug.Reason = irEmpty));

  // (d) THE worst failure mode: a ghost identical to what is already written.
  // It looks like a real suggestion and Tab appears to do nothing.
  LSug := TAefosInlineCompletion.Sanitize('  if X = 0 then', '  if X = 0 then',
    17, '');
  Check('a suggestion equal to the caret line is refused',
    (not LSug.Accepted) and (LSug.Reason = irDuplicatesLine));

  // (e) ... and the same for the line that already follows the caret:
  // accepting it would duplicate the statement.
  LSug := TAefosInlineCompletion.Sanitize('  Edit1.SetFocus;', '  if X = 0 then',
    17, #10'  Edit1.SetFocus;'#10'end;');
  Check('a suggestion equal to the next real line is refused',
    (not LSug.Accepted) and (LSug.Reason = irDuplicatesSuffix));

  // (f) The caret must be at the end of its line: anywhere else the user's own
  // text occupies the space where the ghost would be drawn.
  LSug := TAefosInlineCompletion.Sanitize('Exit;', '  if X = 0 then begin', 8, '');
  Check('a caret mid-line is refused',
    (not LSug.Accepted) and (LSug.Reason = irNoRoomOnLine));
  Check('every rejection has a kebab token',
    (TAefosInlineCompletion.ReasonToken(irDuplicatesLine) = 'inline-duplicates-line') and
    (TAefosInlineCompletion.ReasonToken(irNoRoomOnLine) = 'inline-no-room-on-line'));

  // (f2) THE CLI PATH. Without a local model the feature was inert for nearly
  // every user, so the shortcut also asks whatever agentic CLI is configured.
  // That is an INSTRUCT model behind a command line: it has never heard of
  // fill-in-the-middle and it answers in prose unless stopped.
  LRaw := TAefosInlineCompletion.BuildInstructPrompt('begin'#10, 'end;'#10);
  Check('the instruct prompt carries both sides of the cursor',
    (Pos('BEFORE THE CURSOR', LRaw) > 0) and (Pos('AFTER THE CURSOR', LRaw) > 0)
    and (Pos('begin', LRaw) > 0) and (Pos('end;', LRaw) > 0));
  Check('the instruct prompt forbids the four things instruct models do anyway',
    (Pos('no' + #10 + 'explanation', LRaw) > 0) and (Pos('fence', LRaw) > 0));

  // A fenced block wins outright: when a model fences anything, that is the code.
  Check('a fenced answer yields only what is inside the fence',
    TAefosInlineCompletion.StripProse(
      'Sure! Here is the completion:'#10'```pascal'#10'  Exit;'#10'```'#10 +
      'Let me know if you need anything else.') = '  Exit;');
  // Unfenced: prose comes off both ends and only both ends.
  Check('a lead-in sentence is dropped',
    TAefosInlineCompletion.StripProse(
      'Here is the code:'#10'  Result := 1;') = '  Result := 1;');
  Check('a sign-off is dropped',
    TAefosInlineCompletion.StripProse(
      '  Result := 1;'#10'Hope this helps.') = '  Result := 1;');
  // THE case that decides how conservative the prose test may be. Code with no
  // punctuation still has to survive, or the paste comes out broken.
  Check('bare code keywords are NOT mistaken for prose',
    TAefosInlineCompletion.StripProse('begin'#10'  A := 1;'#10'end') =
      'begin'#10'  A := 1;'#10'end');
  Check('a comment line survives (it has code punctuation)',
    TAefosInlineCompletion.StripProse('  // set it up'#10'  A := 1;') =
      '  // set it up'#10'  A := 1;');
  Check('a sentence BETWEEN two lines of code is kept, not cut out',
    TAefosInlineCompletion.StripProse(
      '  A := 1;'#10'then we do this'#10'  B := 2;') =
      '  A := 1;'#10'then we do this'#10'  B := 2;');
  Check('an answer that is nothing but prose comes back empty',
    Trim(TAefosInlineCompletion.StripProse(
      'I am sorry, I cannot help with that.')) = '');
  Check('an empty answer stays empty',
    TAefosInlineCompletion.StripProse('') = '');

  // (g) The wire shape. The suffix member IS the FIM switch and must be emitted
  // even when empty, or the request silently degrades to plain continuation.
  LBody := OllamaBuildGenerateRequest('qwen2.5-coder:14b', 'begin'#10, '',
    INLINE_MAX_TOKENS, INLINE_TEMPERATURE, True, INLINE_KEEP_ALIVE_SECONDS);
  Check('the body carries the FIM suffix member even when empty',
    Pos('"suffix"', LBody) > 0);
  Check('inline completion never streams', Pos('"stream":false', LBody) > 0);
  Check('keep_alive is sent (a cold 14B load measured 99s)',
    Pos('"keep_alive":1800', LBody) > 0);
  Check('the server is told to stop at the newline', Pos('"stop"', LBody) > 0);
  Check('endpoint is /api/generate, not /api/chat',
    OllamaGenerateEndpoint('http://localhost:11434/') =
    'http://localhost:11434/api/generate');

  // (h) A model without FIM answers HTTP 200 with an "error" member. Reading
  // that as "no suggestion" would hide a misconfigured model forever.
  Check('a FIM-less model surfaces the server error, not silence',
    (not OllamaParseGenerateResponse(
      '{"error":"qwen2.5:0.5b does not support insert"}', LOut, LErr)) and
    (Pos('does not support insert', LErr) > 0));
  Check('a good reply parses',
    OllamaParseGenerateResponse('{"response":"    Exit;","done":true}', LOut, LErr)
    and (LOut = '    Exit;') and (LErr = ''));
  Check('garbage is refused, not guessed',
    not OllamaParseGenerateResponse('not json at all', LOut, LErr));
end;

procedure Test_CliHarness;
var
  LInputs: TFakeHarnessInputs;
  LRef: IAefosCliHarnessInputs;
  LPrompt: string;
  LId: string;
  LRequest: TDispatchRequest;
  LProfile: IExecutorProfile;
  LConfig: TConfig;
begin
  Writeln('-- TAefosCliHarness (the ONE shared final-prompt + request rule) --');

  // (a) Agent-mode prompt: preamble + memory + context + body + selection.
  LInputs := TFakeHarnessInputs.Create;
  LRef := LInputs;
  LInputs.FAgent := True;
  LInputs.FVocab := TAefosCliHarness.RadStudioVocabulary;
  LInputs.FMemory := 'BE TERSE';
  LInputs.FContext := '## Project context'#10'Proj';
  LInputs.FBody := 'do the thing';
  LInputs.FSelection := 'X := 1;';
  LPrompt := TAefosCliHarness.AssembleFinalPrompt(LRef);
  Check('agent prompt leads with the aefos-first marker',
    Pos('# IDE tools: ALWAYS use the Aefos IDE MCP first', LPrompt) = 1);
  Check('agent prompt carries the PACING block (not the drifted Lazarus copy)',
    Pos('PACING: act, do not deliberate', LPrompt) > 0);
  Check('agent prompt carries the memory standing-instructions block',
    (Pos('# Standing instructions (always apply)', LPrompt) > 0)
    and (Pos('BE TERSE', LPrompt) > 0));
  Check('agent prompt carries the rendered context', Pos('## Project context', LPrompt) > 0);
  Check('agent prompt carries the command body', Pos('do the thing', LPrompt) > 0);
  Check('agent prompt carries the selection block',
    (Pos('## User selection', LPrompt) > 0) and (Pos('X := 1;', LPrompt) > 0));
  Check('agent prompt is NOT the Chat-mode preamble',
    Pos('# Current mode: Chat', LPrompt) = 0);

  // (a2) Session self-awareness. The owner asked the chat for "this
  // conversation's id" and it had no way to answer -- nothing in the prompt
  // carried one. These checks are what keeps that answerable.
  Check('prompt states the conversation is CONTINUING',
    Pos('This is a CONTINUING conversation', LPrompt) > 0);
  Check('with no id yet, the prompt says so instead of inventing one',
    (Pos('not assigned yet', LPrompt) > 0) and
    (Pos('Conversation id: not assigned', LPrompt) > 0));
  LInputs.FConversationId := '019fc959-ba88-7ce2-9bf7-00f399db3093';
  LPrompt := TAefosCliHarness.AssembleFinalPrompt(LRef);
  Check('a known id reaches the prompt verbatim',
    Pos('Conversation id: 019fc959-ba88-7ce2-9bf7-00f399db3093', LPrompt) > 0);
  // Both of the next two ALSO assert the block is present. Without that they
  // pass vacuously when the block is missing entirely (Pos(...) = 0 is trivially
  // true, and 0 < anything) -- caught by mutating the block out and watching
  // them stay green while their siblings failed. A check that survives the
  // deletion of the thing it checks is decoration.
  Check('a known id replaces the not-assigned wording',
    (Pos('# This conversation', LPrompt) > 0) and
    (Pos('not assigned yet', LPrompt) = 0));
  // The block frames everything after it, so it must precede the standing
  // instructions rather than trail the prompt where it reads as an afterthought.
  Check('the conversation block precedes the standing instructions',
    (Pos('# This conversation', LPrompt) > 0) and
    (Pos('# This conversation', LPrompt) <
     Pos('# Standing instructions (always apply)', LPrompt)));
  // Chat mode is a conversation too -- the block is not agent-only.
  LInputs.FAgent := False;
  LPrompt := TAefosCliHarness.AssembleFinalPrompt(LRef);
  Check('chat mode gets the conversation block as well',
    (Pos('# This conversation', LPrompt) > 0) and
    (Pos('019fc959-ba88-7ce2-9bf7-00f399db3093', LPrompt) > 0));
  LInputs.FAgent := True;
  LInputs.FConversationId := '';

  // (b) Chat-mode prompt: the Chat preamble, never the agent one.
  LInputs.FAgent := False;
  LPrompt := TAefosCliHarness.AssembleFinalPrompt(LRef);
  Check('chat prompt leads with the Chat-mode preamble',
    Pos('# Current mode: Chat (conversation + reading)', LPrompt) = 1);
  Check('chat prompt does not carry the agent marker',
    Pos('IDE tools: ALWAYS use the Aefos IDE MCP first', LPrompt) = 0);

  // (c) Empty memory omits the standing-instructions block.
  LInputs.FMemory := '';
  LPrompt := TAefosCliHarness.AssembleFinalPrompt(LRef);
  Check('empty memory omits the standing-instructions header',
    Pos('# Standing instructions', LPrompt) = 0);

  // (d) NewSessionId: a bare lowercase UUID (no braces).
  LId := TAefosCliHarness.NewSessionId;
  Check('session id is a bare 36-char uuid (no braces)',
    (Length(LId) = 36) and (Pos('{', LId) = 0) and (LId = LowerCase(LId)));

  // (e) BuildDispatchRequest maps prompt/executor tag/timeout/filter + builds args.
  LConfig := DefaultConfig;
  LConfig.Executor := ekCodex;
  LConfig.TimeoutSeconds := 5;
  LInputs.FModel := '';
  LProfile := TProviderRegistry.ResolveExecutorProfile(ekCodex);
  LRequest := TAefosCliHarness.BuildDispatchRequest(LRef, LConfig, LProfile,
    'C:\bin\codex.exe', 'PROMPT-TEXT');
  Check('request carries the executor path', LRequest.ExecutorPath = 'C:\bin\codex.exe');
  Check('request carries the assembled prompt', LRequest.Prompt = 'PROMPT-TEXT');
  Check('request tags the executor for the per-executor log', LRequest.Executor = 'codex');
  Check('request maps timeout seconds -> ms', LRequest.TimeoutMs = 5000);
  Check('request built the driver args', Length(LRequest.Args) > 0);

  // (f) IDE vocabulary injection: ONE preamble text, per-edition nouns. The RAD
  // Studio vocab must name RAD Studio + .dfm/SetDFMContent; the Lazarus vocab must
  // name Lazarus + .lfm and NEVER the Delphi tool that does not exist there.
  LInputs.FAgent := True;
  LInputs.FVocab := TAefosCliHarness.RadStudioVocabulary;
  LPrompt := TAefosCliHarness.AssembleFinalPrompt(LRef);
  Check('RAD Studio vocab names the RAD Studio IDE',
    Pos('INSIDE the RAD Studio (Delphi) IDE', LPrompt) > 0);
  Check('RAD Studio vocab names .dfm (SetDFMContent)',
    Pos('a whole .dfm (SetDFMContent)', LPrompt) > 0);
  LInputs.FVocab := TAefosCliHarness.LazarusVocabulary;
  LPrompt := TAefosCliHarness.AssembleFinalPrompt(LRef);
  Check('Lazarus vocab names the Lazarus IDE',
    Pos('INSIDE the Lazarus IDE', LPrompt) > 0);
  Check('Lazarus vocab names .lfm', Pos('a whole .lfm ', LPrompt) > 0);
  Check('Lazarus prompt NEVER says RAD Studio',
    Pos('RAD Studio', LPrompt) = 0);
  Check('Lazarus prompt NEVER names the Delphi-only SetDFMContent',
    Pos('SetDFMContent', LPrompt) = 0);
  Check('Lazarus prompt names the pas-lfm desync guard',
    Pos('pas-lfm-desync', LPrompt) > 0);
end;

procedure Test_ConsentKinds;
var
  LReg: IMCPConsentRegistry;
  LFormTools: array[0..5] of string;
  LCodeTools: array[0..9] of string;
  LExactTools: array[0..14] of string;
  LI: Integer;
begin
  Writeln('-- TMCPConsentRegistry (consent kinds + remembered tokens) --');

  LFormTools[0] := 'OpenFormDesigner';
  LFormTools[1] := 'AddComponent';
  LFormTools[2] := 'SetComponentProperty';
  LFormTools[3] := 'SetFormProperty';
  LFormTools[4] := 'AddEventHandler';
  LFormTools[5] := 'RemoveComponent';

  LCodeTools[0] := 'InsertMethod';
  LCodeTools[1] := 'EditUnit';
  LCodeTools[2] := 'ApplyTextEdits';
  LCodeTools[3] := 'ReplaceInEditor';
  LCodeTools[4] := 'SetEditorFullContent';
  LCodeTools[5] := 'InsertCodeAtCursor';
  LCodeTools[6] := 'AddToUses';
  LCodeTools[7] := 'RemoveFromUses';
  LCodeTools[8] := 'ReplaceEditorSelection';
  LCodeTools[9] := 'UndoEditor';

  LExactTools[0] := 'OverwriteFile';
  LExactTools[1] := 'DeleteUnit';
  LExactTools[2] := 'AddUnit';
  LExactTools[3] := 'SetDFMContent';
  LExactTools[4] := 'SetDPRContent';
  LExactTools[5] := 'RenameDPR';
  LExactTools[6] := 'SetMainForm';
  LExactTools[7] := 'RenameProject';
  LExactTools[8] := 'RenameUnit';
  LExactTools[9] := 'MoveUnitToFolder';
  LExactTools[10] := 'SaveActiveFile';
  LExactTools[11] := 'SaveAllFiles';
  LExactTools[12] := 'CloseFile';
  LExactTools[13] := 'RunExternalTool';
  LExactTools[14] := 'EvalChatPanelScript';

  for LI := Low(LFormTools) to High(LFormTools) do
    Check('kind(form-design): ' + LFormTools[LI],
      MCPConsentKind(LFormTools[LI]) = CONSENT_KIND_FORM_DESIGN);

  for LI := Low(LCodeTools) to High(LCodeTools) do
    Check('kind(code-edit): ' + LCodeTools[LI],
      MCPConsentKind(LCodeTools[LI]) = CONSENT_KIND_CODE_EDIT);

  for LI := Low(LExactTools) to High(LExactTools) do
    Check('kind(exact): ' + LExactTools[LI],
      MCPConsentKind(LExactTools[LI]) = LExactTools[LI]);

  LReg := TMCPConsentRegistry.Create;
  LReg.GrantSession('AddComponent');
  Check('grant AddComponent allows SetComponentProperty',
    LReg.IsSessionAllowed('SetComponentProperty'));
  Check('grant AddComponent allows OpenFormDesigner',
    LReg.IsSessionAllowed('OpenFormDesigner'));
  Check('grant AddComponent allows AddEventHandler',
    LReg.IsSessionAllowed('AddEventHandler'));
  Check('grant AddComponent allows RemoveComponent',
    LReg.IsSessionAllowed('RemoveComponent'));
  Check('grant AddComponent does NOT allow InsertMethod',
    not LReg.IsSessionAllowed('InsertMethod'));
  Check('grant AddComponent does NOT allow SetDFMContent',
    not LReg.IsSessionAllowed('SetDFMContent'));
  Check('grant AddComponent does NOT allow OverwriteFile',
    not LReg.IsSessionAllowed('OverwriteFile'));
  Check('grant AddComponent does NOT allow DeleteUnit',
    not LReg.IsSessionAllowed('DeleteUnit'));

  LReg.GrantSession('InsertMethod');
  Check('grant InsertMethod allows EditUnit',
    LReg.IsSessionAllowed('EditUnit'));
  Check('grant InsertMethod allows ReplaceInEditor',
    LReg.IsSessionAllowed('ReplaceInEditor'));
  Check('grant InsertMethod allows SetEditorFullContent',
    LReg.IsSessionAllowed('SetEditorFullContent'));
  Check('grant InsertMethod allows InsertCodeAtCursor',
    LReg.IsSessionAllowed('InsertCodeAtCursor'));
  Check('grant InsertMethod allows AddToUses',
    LReg.IsSessionAllowed('AddToUses'));
  Check('grant InsertMethod allows ReplaceEditorSelection',
    LReg.IsSessionAllowed('ReplaceEditorSelection'));
  Check('grant InsertMethod does NOT allow OverwriteFile',
    not LReg.IsSessionAllowed('OverwriteFile'));
  Check('grant InsertMethod does NOT allow DeleteUnit',
    not LReg.IsSessionAllowed('DeleteUnit'));

  LReg.Revoke('AddComponent');
  Check('revoke AddComponent revokes form-design kind',
    not LReg.IsSessionAllowed('SetComponentProperty'));

  LReg.GrantSession('DeleteUnit');
  Check('exact tool: DeleteUnit allowed after grant',
    LReg.IsSessionAllowed('DeleteUnit'));
  Check('exact tool: OverwriteFile still denied after DeleteUnit grant',
    not LReg.IsSessionAllowed('OverwriteFile'));

  Check('token: asked session -> "session"',
    TMCPConsentToken.Token(cdAllowSession) = 'session');
  Check('token: remembered session -> "session-remembered"',
    TMCPConsentToken.Token(cdAllowSessionRemembered) = 'session-remembered');
  Check('token: once -> "once"',
    TMCPConsentToken.Token(cdAllowOnce) = 'once');
  Check('token: denied -> "denied"',
    TMCPConsentToken.Token(cdDenied) = 'denied');

  Check('dialog text: form-design',
    TAefosConsentModel.ForTool('AddComponent', 's').AllowSession =
    'Allow form design for this session');
  Check('dialog text: code-edit',
    TAefosConsentModel.ForTool('InsertMethod', 's').AllowSession =
    'Allow code edits for this session');
  Check('dialog text: ungrouped tool',
    TAefosConsentModel.ForTool('OverwriteFile', 's').AllowSession =
    'Allow for this session');
end;

procedure Test_FormChanges;
var
  LP: TDfmParseResult;
  LD: TFormDiffResult;
  LT: TAefosFormChangesTurn;
  LBeforeDfm, LAfterDfm, LJson, LLongVal, LManyB, LManyA: string;
  LI: Integer;
  LVal: TJSONValue;
  LObj: TJSONObject;
  LStore: TAefosFormChangeCardStore;
  LSnap, LOutSnap: TFormChangeSnapshot;
  LDec: TFormChangeDecision;
  LParsedAct: TFormChangeActionKind;
  LParsedForced: Boolean;
  LParsedId: string;
begin
  Writeln('-- Aefos.Chat.Core.FormChanges (DFM parser, diff, turn, JSON) --');

  // Parser: nesting, collections, binary, lists, multi-line strings, "object" in string
  LBeforeDfm :=
    'object MainForm: TMainForm' + sLineBreak +
    '  Caption = ''An object inside a string''' + sLineBreak +
    '  Hint = ''Line1 '' +' + sLineBreak +
    '    ''Line2''' + sLineBreak +
    '  Icon.Data = {' + sLineBreak +
    '    00010203' + sLineBreak +
    '  }' + sLineBreak +
    '  inherited Panel1: TPanel' + sLineBreak +
    '    Left = 10' + sLineBreak +
    '    Top = 20' + sLineBreak +
    '    inline Frame1: TFrame1' + sLineBreak +
    '      Columns = <' + sLineBreak +
    '        item' + sLineBreak +
    '          Title.Caption = ''Col1''' + sLineBreak +
    '        end>' + sLineBreak +
    '      Items.Strings = (' + sLineBreak +
    '        ''object Fake: TFake''' + sLineBreak +
    '        ''Two'')' + sLineBreak +
    '    end' + sLineBreak +
    '  end' + sLineBreak +
    'end';
  LP := ParseTextDfm(LBeforeDfm);
  Check('parser: valid nested DFM parses Ok', LP.Ok and (Length(LP.Components) = 3));
  Check('parser: root has no parent', LP.Components[0].ParentName = '');
  Check('parser: inherited child has parent MainForm',
    (LP.Components[1].Name = 'Panel1') and (LP.Components[1].ParentName = 'MainForm'));
  Check('parser: inline grandchild has parent Panel1',
    (LP.Components[2].Name = 'Frame1') and (LP.Components[2].ParentName = 'Panel1'));
  Check('parser: empty input -> not Ok', not ParseTextDfm('').Ok);
  Check('parser: malformed unclosed object -> not comparable',
    (not ParseTextDfm('object Foo: TFoo' + sLineBreak + '  Caption = ''x''').Ok) and
    (ParseTextDfm('object Foo: TFoo').Reason = 'not comparable'));
  LP := ParseTextDfm('object F: TF' + sLineBreak + 'end' + sLineBreak + 'end');
  Check('parser: surplus end line -> not Ok', not LP.Ok);

  // Diff: identical -> 0 entries
  LD := DiffTextDfms(LBeforeDfm, LBeforeDfm);
  Check('diff: identical DFMs -> 0 entries', LD.Comparable and (LD.TotalCount = 0));

  // Diff: added, removed, class changed, parent changed, prop added/removed/changed, geometry grouping
  LLongVal := '''' + StringOfChar('A', 80) + '''';
  LAfterDfm :=
    'object MainForm: TMainForm' + sLineBreak +
    '  Caption = ''<script>alert("x")</script>''' + sLineBreak +
    '  Hint = ''SingleLine''' + sLineBreak +
    '  Tag = 42' + sLineBreak +
    '  Icon.Data = {' + sLineBreak +
    '    FFFEFDFC' + sLineBreak +
    '  }' + sLineBreak +
    '  object Panel1: TPanelEx' + sLineBreak +
    '    Left = 50' + sLineBreak +
    '    Top = 20' + sLineBreak +
    '    Width = 200' + sLineBreak +
    '  end' + sLineBreak +
    '  object NewBtn: TButton' + sLineBreak +
    '    Caption = ' + LLongVal + sLineBreak +
    '  end' + sLineBreak +
    'end';
  LD := DiffTextDfms(LBeforeDfm, LAfterDfm);
  Check('diff: comparable with changes', LD.Comparable and (LD.TotalCount > 0));
  Check('diff: geometry Left+Width grouped into one entry on Panel1',
    (function: Boolean
     var K, GeomCnt: Integer;
     begin
       GeomCnt := 0;
       for K := 0 to High(LD.Entries) do
         if (LD.Entries[K].ComponentName = 'Panel1')
           and (LD.Entries[K].Kind = fckGeometryChanged) then
           Inc(GeomCnt);
       Result := GeomCnt = 1;
     end)());
  Check('diff: opaque binary/multiline says changed without dumping hex',
    (function: Boolean
     var K: Integer;
     begin
       Result := False;
       for K := 0 to High(LD.Entries) do
         if (LD.Entries[K].LabelText = 'Icon.Data') and LD.Entries[K].IsOpaque
           and (Pos('FFFE', LD.Entries[K].AfterValue) = 0) then
           Exit(True);
     end)());
  // Opaque added / changed / removed for {binary}, (list), <collection>, multiline
  Check('diff: removed component Frame1 is last',
    (Length(LD.Entries) > 0) and
    (LD.Entries[High(LD.Entries)].ComponentName = 'Frame1') and
    (LD.Entries[High(LD.Entries)].Kind = fckRemoved));

  // Diff: changed 80-char Caption truncated to 60 ending '...'
  LD := DiffTextDfms(
    'object F: TF' + sLineBreak +
    '  object Button1: TButton' + sLineBreak +
    '    Caption = ''Short''' + sLineBreak +
    '  end' + sLineBreak +
    'end',
    'object F: TF' + sLineBreak +
    '  object Button1: TButton' + sLineBreak +
    '    Caption = ' + LLongVal + sLineBreak +
    '  end' + sLineBreak +
    'end');
  Check('diff: changed 80-char Caption -> AfterValue length 60 ending ...',
    LD.Comparable and (Length(LD.Entries) = 1) and
    (LD.Entries[0].ComponentName = 'Button1') and
    (LD.Entries[0].Kind = fckPropChanged) and
    (LD.Entries[0].LabelText = 'Caption') and
    (Length(LD.Entries[0].AfterValue) = 60) and
    (Copy(LD.Entries[0].AfterValue, 58, 3) = '...'));

  // Diff: class change Button1: TButton -> TBitBtn
  LD := DiffTextDfms(
    'object F: TF' + sLineBreak +
    '  object Button1: TButton' + sLineBreak +
    '  end' + sLineBreak +
    'end',
    'object F: TF' + sLineBreak +
    '  object Button1: TBitBtn' + sLineBreak +
    '  end' + sLineBreak +
    'end');
  Check('diff: Button1 TButton -> TBitBtn gives one fckClassChanged',
    LD.Comparable and (Length(LD.Entries) = 1) and
    (LD.Entries[0].ComponentName = 'Button1') and
    (LD.Entries[0].Kind = fckClassChanged) and
    (LD.Entries[0].BeforeValue = 'TButton') and
    (LD.Entries[0].AfterValue = 'TBitBtn'));

  // Diff: parent change Edit1 moved from Panel1 to Panel2
  LD := DiffTextDfms(
    'object F: TF' + sLineBreak +
    '  object Panel1: TPanel' + sLineBreak +
    '    object Edit1: TEdit' + sLineBreak +
    '    end' + sLineBreak +
    '  end' + sLineBreak +
    '  object Panel2: TPanel' + sLineBreak +
    '  end' + sLineBreak +
    'end',
    'object F: TF' + sLineBreak +
    '  object Panel1: TPanel' + sLineBreak +
    '  end' + sLineBreak +
    '  object Panel2: TPanel' + sLineBreak +
    '    object Edit1: TEdit' + sLineBreak +
    '    end' + sLineBreak +
    '  end' + sLineBreak +
    'end');
  Check('diff: Edit1 moved Panel1 -> Panel2 gives fckParentChanged',
    LD.Comparable and (Length(LD.Entries) = 1) and
    (LD.Entries[0].ComponentName = 'Edit1') and
    (LD.Entries[0].Kind = fckParentChanged) and
    (LD.Entries[0].BeforeValue = 'Panel1') and
    (LD.Entries[0].AfterValue = 'Panel2'));
  LD := DiffTextDfms(
    'object F: TF' + sLineBreak +
    '  OldBin = {AABB}' + sLineBreak +
    '  OldList = (' + sLineBreak +
    '    ''a'')' + sLineBreak +
    '  OldCol = <' + sLineBreak +
    '    item' + sLineBreak +
    '    end>' + sLineBreak +
    '  OldMulti = ''m1 '' +' + sLineBreak +
    '    ''m2''' + sLineBreak +
    '  ChgList = (' + sLineBreak +
    '    ''x'')' + sLineBreak +
    '  ChgCol = <' + sLineBreak +
    '    item' + sLineBreak +
    '      A = 1' + sLineBreak +
    '    end>' + sLineBreak +
    'end',
    'object F: TF' + sLineBreak +
    '  NewBin = {CCDD}' + sLineBreak +
    '  NewList = (' + sLineBreak +
    '    ''b'')' + sLineBreak +
    '  NewCol = <' + sLineBreak +
    '    item' + sLineBreak +
    '    end>' + sLineBreak +
    '  NewMulti = ''n1 '' +' + sLineBreak +
    '    ''n2''' + sLineBreak +
    '  ChgList = (' + sLineBreak +
    '    ''y'')' + sLineBreak +
    '  ChgCol = <' + sLineBreak +
    '    item' + sLineBreak +
    '      A = 2' + sLineBreak +
    '    end>' + sLineBreak +
    'end');
  Check('diff: opaque added/changed/removed hide content and mark IsOpaque',
    (function: Boolean
     var K, Seen: Integer;
     begin
       Seen := 0;
       for K := 0 to High(LD.Entries) do
       begin
         if not LD.Entries[K].IsOpaque then
           Exit(False);
         if (Pos('AABB', LD.Entries[K].BeforeValue) > 0) or
            (Pos('CCDD', LD.Entries[K].AfterValue) > 0) or
            (Pos('m1', LD.Entries[K].BeforeValue) > 0) or
            (Pos('n1', LD.Entries[K].AfterValue) > 0) then
           Exit(False);
         if (LD.Entries[K].Kind = fckPropRemoved) and
            (LD.Entries[K].BeforeValue <> 'changed') then
           Exit(False);
         if (LD.Entries[K].Kind in [fckPropAdded, fckPropChanged]) and
            (LD.Entries[K].AfterValue <> 'changed') then
           Exit(False);
         Inc(Seen);
       end;
       Result := Seen = 10;
     end)());

  // Diff: cap at 200 entries + MoreCount
  LManyB := 'object F: TF' + sLineBreak;
  LManyA := 'object F: TF' + sLineBreak;
  for LI := 1 to 210 do
  begin
    LManyB := LManyB + '  object B' + IntToStr(LI) + ': TButton' + sLineBreak + '  end' + sLineBreak;
    LManyA := LManyA + '  object A' + IntToStr(LI) + ': TButton' + sLineBreak + '  end' + sLineBreak;
  end;
  LManyB := LManyB + 'end';
  LManyA := LManyA + 'end';
  LD := DiffTextDfms(LManyB, LManyA);
  Check('diff: entries capped at 200 with MoreCount > 0',
    (Length(LD.Entries) = 200) and (LD.TotalCount = 420) and (LD.MoreCount = 220));

  // Turn + JSON escaping
  Check('json: JsonEscapeString escapes #10 as \n',
    JsonEscapeString('a'#10'b') = 'a\nb');
  LT := TAefosFormChangesTurn.Create;
  try
    Check('turn: finish without begin -> empty',
      LT.Finish('u1.pas', LAfterDfm, 'img2') = '');
    LT.BeginTurn;
    Check('turn: HasNote false before NoteBefore', not LT.HasNote('u1.pas'));
    LT.NoteBefore('u1.pas', 'Main"Form\1', LBeforeDfm, 'img1');
    Check('turn: HasNote true after NoteBefore', LT.HasNote('u1.pas'));
    LT.NoteBefore('u1.pas', 'IgnoredSecond', LAfterDfm, 'imgX');
    Check('turn: HasNote true after two NoteBefore; first DFM kept',
      LT.HasNote('u1.pas'));
    LT.NoteBefore('u2.pas', 'OtherForm', LBeforeDfm, 'imgA');
    Check('turn: two forms tracked', Length(LT.Forms) = 2);
    // Equal image IDs -> pictureState=unchanged, before/after empty, changes kept
    LJson := LT.Finish('u1.pas', LAfterDfm, 'img1');
    Check('turn: non-empty JSON emitted', LJson <> '');
    LVal := TJSONObject.ParseJSONValue(LJson);
    try
      Check('turn: JSON parses cleanly even with quotes/backslash/<script>',
        LVal is TJSONObject);
      if LVal is TJSONObject then
      begin
        LObj := TJSONObject(LVal);
        Check('turn: first note title won',
          LObj.GetValue<string>('title', '') = 'Main"Form\1');
        Check('turn: equal image ids -> empty before/after',
          (LObj.GetValue<string>('before', 'x') = '') and
          (LObj.GetValue<string>('after', 'x') = '') and
          (LObj.GetValue<string>('pictureState', '') = 'unchanged'));
        Check('turn: changes array present',
          LObj.GetValue<Integer>('count', 0) > 0);
        Check('turn: cardId present in payload JSON and matches id',
          (LObj.GetValue<string>('cardId', '') <> '') and
          (LObj.GetValue<string>('cardId', '') = LObj.GetValue<string>('id', '')));
      end;
    finally
      LVal.Free;
    end;
    Check('turn: identical form u2 -> empty JSON',
      LT.Finish('u2.pas', LBeforeDfm, 'imgB') = '');
    LT.NoteBefore('u3.pas', 'Cap'#10'Title',
      'object F: TF' + sLineBreak + '  Caption = ''One''' + sLineBreak + 'end', 'imgC');
    LJson := LT.Finish('u3.pas',
      'object F: TF' + sLineBreak + '  Caption = ''Line1' + #10 + 'Line2''' + sLineBreak + 'end', 'imgC');
    Check('turn: Finish payload for Caption with line break holds no #10/#13',
      (LJson <> '') and (Pos(#10, LJson) = 0) and (Pos(#13, LJson) = 0));
  finally
    LT.Free;
  end;

  // Normaliser: CRLF vs LF + trailing whitespace equal; real edit differs
  Check('normaliser: CRLF vs LF and trailing whitespace equal',
    NormalizeFormText('line1'#13#10'line2  '#13#10) =
    NormalizeFormText('line1'#10'line2'));
  Check('normaliser: real edit differs',
    NormalizeFormText('line1'#13#10'line2') <>
    NormalizeFormText('line1'#10'line3'));

  // Undo/Redo decision + card store cap + expired
  LStore := TAefosFormChangeCardStore.Create(FORM_CHANGES_MAX_CARDS);
  try
    LSnap := Default(TFormChangeSnapshot);
    LSnap.CardId := '1-1';
    LSnap.ModuleFileName := 'C:\proj\Unit1.pas';
    SetLength(LSnap.SourceFiles, 1);
    LSnap.SourceFiles[0].FileName := 'C:\proj\Unit1.pas';
    LSnap.SourceFiles[0].BeforeText := 'unit Unit1; // before'#13#10;
    LSnap.SourceFiles[0].AfterText := 'unit Unit1; // after'#13#10;
    LSnap.DfmBefore := 'object F: TF'#13#10'  Caption = ''B'''#13#10'end'#13#10;
    LSnap.DfmAfter := 'object F: TF'#13#10'  Caption = ''A'''#13#10'end'#13#10;
    LStore.Add(LSnap);

    // Undo unchanged (CRLF vs LF difference ignored) -> write before
    LDec := DecideFormChangeForCard(LStore, '1-1', fcaUndo, False,
      ['unit Unit1; // after'#10], 'object F: TF'#10'  Caption = ''A'''#10'end',
      LOutSnap);
    Check('undo unchanged -> fcdsWrite with before texts',
      (LDec.Status = fcdsWrite) and
      (Length(LDec.TargetSourceFiles) = 1) and
      (LDec.TargetSourceFiles[0].FileName = 'C:\proj\Unit1.pas') and
      (LDec.TargetSourceFiles[0].Text = LSnap.SourceFiles[0].BeforeText) and
      (LDec.TargetDfm = LSnap.DfmBefore));

    // Redo unchanged -> write after
    LDec := DecideFormChangeForCard(LStore, '1-1', fcaRedo, False,
      [LSnap.SourceFiles[0].BeforeText], LSnap.DfmBefore, LOutSnap);
    Check('redo unchanged -> fcdsWrite with after texts',
      (LDec.Status = fcdsWrite) and
      (Length(LDec.TargetSourceFiles) = 1) and
      (LDec.TargetSourceFiles[0].Text = LSnap.SourceFiles[0].AfterText) and
      (LDec.TargetDfm = LSnap.DfmAfter));

    // Changed -> fcdsChanged
    LDec := DecideFormChangeForCard(LStore, '1-1', fcaUndo, False,
      ['unit Unit1; // hand-edited'], LSnap.DfmAfter, LOutSnap);
    Check('undo changed -> fcdsChanged', LDec.Status = fcdsChanged);
    // Only the form changed (unit text identical) -> still fcdsChanged
    LDec := DecideFormChangeForCard(LStore, '1-1', fcaUndo, False,
      [LSnap.SourceFiles[0].AfterText], LSnap.DfmAfter + #13#10 + 'object X: TButton end', LOutSnap);
    Check('undo with only the form edited -> fcdsChanged', LDec.Status = fcdsChanged);

    // Forced -> fcdsWrite
    LDec := DecideFormChangeForCard(LStore, '1-1', fcaUndo, True,
      ['unit Unit1; // hand-edited'], LSnap.DfmAfter, LOutSnap);
    Check('undo forced -> fcdsWrite with before texts',
      (LDec.Status = fcdsWrite) and
      (Length(LDec.TargetSourceFiles) = 1) and
      (LDec.TargetSourceFiles[0].Text = LSnap.SourceFiles[0].BeforeText) and
      (LDec.TargetDfm = LSnap.DfmBefore));

    // Unknown card id -> error "card-expired"
    LDec := DecideFormChangeForCard(LStore, '99-9', fcaUndo, False,
      nil, '', LOutSnap);
    Check('unknown card id -> fcdsError card-expired',
      (LDec.Status = fcdsError) and (LDec.ErrorMessage = 'card-expired'));

    // C++ 2-file shape (.cpp + .h)
    LSnap := Default(TFormChangeSnapshot);
    LSnap.CardId := 'cpp-1';
    LSnap.ModuleFileName := 'C:\proj\Unit1.cpp';
    SetLength(LSnap.SourceFiles, 2);
    LSnap.SourceFiles[0].FileName := 'C:\proj\Unit1.cpp';
    LSnap.SourceFiles[0].BeforeText := '// cpp before'#13#10;
    LSnap.SourceFiles[0].AfterText := '// cpp after'#13#10;
    LSnap.SourceFiles[1].FileName := 'C:\proj\Unit1.h';
    LSnap.SourceFiles[1].BeforeText := '// h before'#13#10;
    LSnap.SourceFiles[1].AfterText := '// h after'#13#10;
    LSnap.DfmBefore := 'object F: TF'#13#10'  Caption = ''B'''#13#10'end'#13#10;
    LSnap.DfmAfter := 'object F: TF'#13#10'  Caption = ''A'''#13#10'end'#13#10;
    LStore.Add(LSnap);

    // C++ undo unchanged -> writes both .cpp and .h + .dfm
    LDec := DecideFormChangeForCard(LStore, 'cpp-1', fcaUndo, False,
      ['// cpp after'#10, '// h after'#10], 'object F: TF'#10'  Caption = ''A'''#10'end',
      LOutSnap);
    Check('cpp undo unchanged -> fcdsWrite with both .cpp and .h before texts',
      (LDec.Status = fcdsWrite) and
      (Length(LDec.TargetSourceFiles) = 2) and
      (LDec.TargetSourceFiles[0].FileName = 'C:\proj\Unit1.cpp') and
      (LDec.TargetSourceFiles[0].Text = '// cpp before'#13#10) and
      (LDec.TargetSourceFiles[1].FileName = 'C:\proj\Unit1.h') and
      (LDec.TargetSourceFiles[1].Text = '// h before'#13#10) and
      (LDec.TargetDfm = LSnap.DfmBefore));

    // C++ header-only edit -> counts as fcdsChanged
    LDec := DecideFormChangeForCard(LStore, 'cpp-1', fcaUndo, False,
      ['// cpp after'#13#10, '// h hand-edited'#13#10], LSnap.DfmAfter, LOutSnap);
    Check('cpp header-only edit -> fcdsChanged', LDec.Status = fcdsChanged);
    // Header no longer readable (only the .cpp came back) -> fcdsChanged, never a write
    LDec := DecideFormChangeForCard(LStore, 'cpp-1', fcaUndo, False,
      ['// cpp after'#13#10], LSnap.DfmAfter, LOutSnap);
    Check('cpp undo with a missing header -> fcdsChanged', LDec.Status = fcdsChanged);

    // C++ forced undo -> restores both .cpp and .h
    LDec := DecideFormChangeForCard(LStore, 'cpp-1', fcaUndo, True,
      ['// cpp after'#13#10, '// h hand-edited'#13#10], LSnap.DfmAfter, LOutSnap);
    Check('cpp forced undo -> fcdsWrite restores both .cpp and .h',
      (LDec.Status = fcdsWrite) and
      (Length(LDec.TargetSourceFiles) = 2) and
      (LDec.TargetSourceFiles[1].Text = '// h before'#13#10));

    // Cap at 20 drops oldest
    for LI := 2 to 21 do
    begin
      LSnap.CardId := IntToStr(LI) + '-1';
      LStore.Add(LSnap);
    end;
    Check('card store: cap stays at 20', LStore.Count = 20);
    Check('card store: oldest (1-1) dropped', not LStore.TryFind('1-1', LOutSnap));
    Check('card store: second (2-1) kept', LStore.TryFind('2-1', LOutSnap));
    Check('card store: newest (21-1) kept', LStore.TryFind('21-1', LOutSnap));

    // Message parser
    Check('message parser: fc:undo:1-1',
      TryParseFormChangeMessage('fc:undo:1-1', LParsedAct, LParsedForced, LParsedId) and
      (LParsedAct = fcaUndo) and (not LParsedForced) and (LParsedId = '1-1'));
    Check('message parser: fc:redo-force:2-3',
      TryParseFormChangeMessage('fc:redo-force:2-3', LParsedAct, LParsedForced, LParsedId) and
      (LParsedAct = fcaRedo) and LParsedForced and (LParsedId = '2-3'));
  finally
    LStore.Free;
  end;
end;

type
  TFakeServerTransport = class(TInterfacedObject, IMCPTransport)
  public
    procedure Start(const APipeName: string);
    procedure Stop;
    procedure Send(const AFrame: string);
    procedure SetOnFrame(const ACallback: TMCPFrameCallback);
  end;

  TFakeAddonGateway = class(TInterfacedObject, IMCPToolGateway)
  public
    NextRaw: string;
    function ListToolsJson: string;
    function OwnsTool(const AToolName: string): Boolean;
    function CallTool(const AToolName, AArgumentsJson: string): string;
    procedure Shutdown;
  end;

procedure TFakeServerTransport.Start(const APipeName: string);
begin
end;

procedure TFakeServerTransport.Stop;
begin
end;

procedure TFakeServerTransport.Send(const AFrame: string);
begin
end;

procedure TFakeServerTransport.SetOnFrame(const ACallback: TMCPFrameCallback);
begin
end;

function TFakeAddonGateway.ListToolsJson: string;
begin
  Result := '[]';
end;

function TFakeAddonGateway.OwnsTool(const AToolName: string): Boolean;
begin
  Result := Pos('addon__', AToolName) = 1;
end;

function TFakeAddonGateway.CallTool(const AToolName,
  AArgumentsJson: string): string;
begin
  Result := NextRaw;
end;

procedure TFakeAddonGateway.Shutdown;
begin
end;

procedure Test_ToolCallLine;
var
  LLong, LJson, LLongMsg: string;
  LVal: TJSONValue;
  LObj: TJSONObject;
begin
  Writeln('-- Test_ToolCallLine --');

  // Target summaries (using real MCP InputSchema argument names)
  Check('target: SetComponentProperty -> lblEmail.FocusControl = edtEmail',
    SummarizeToolTarget('SetComponentProperty',
      '{"UnitName":"Unit5","CompName":"lblEmail","Prop":"FocusControl","Value":"edtEmail"}') =
      'lblEmail.FocusControl = edtEmail');
  Check('target: SetComponentProperty -> value cut <= 60',
    (Length(SummarizeToolTarget('SetComponentProperty',
      '{"UnitName":"Unit5","CompName":"lblEmail","Prop":"Caption","Value":"' +
      StringOfChar('x', 80) + '"}')) = TOOL_LINE_TARGET_MAX) and
    EndsText('...', SummarizeToolTarget('SetComponentProperty',
      '{"UnitName":"Unit5","CompName":"lblEmail","Prop":"Caption","Value":"' +
      StringOfChar('x', 80) + '"}')));
  Check('target: AddComponent -> TEdit -> edtEmail',
    SummarizeToolTarget('AddComponent',
      '{"UnitName":"Unit5","ComponentClass":"TEdit","ComponentName":"edtEmail","Parent":"Form5"}') =
      'TEdit ' + #$2192 + ' edtEmail');
  Check('target: AddComponent without name -> TEdit',
    SummarizeToolTarget('AddComponent',
      '{"UnitName":"Unit5","ComponentClass":"TEdit","Parent":"Form5"}') =
      'TEdit');
  Check('target: RemoveComponent -> edtEmail',
    SummarizeToolTarget('RemoveComponent',
      '{"UnitName":"Unit5","ComponentName":"edtEmail"}') =
      'edtEmail');
  Check('target: AddEventHandler -> btnCancelar.OnClick',
    SummarizeToolTarget('AddEventHandler',
      '{"UnitName":"Unit5","ComponentName":"btnCancelar","EventName":"OnClick","HandlerName":"","Body":""}') =
      'btnCancelar.OnClick');
  Check('target: SetFormProperty -> Form.Caption = Login',
    SummarizeToolTarget('SetFormProperty',
      '{"UnitName":"Unit5","Prop":"Caption","Value":"Login"}') =
      'Form.Caption = Login');
  Check('target: OpenFormDesigner / OpenUnitInEditor -> unit',
    (SummarizeToolTarget('OpenFormDesigner', '{"UnitName":"Unit5"}') = 'Unit5') and
    (SummarizeToolTarget('OpenUnitInEditor', '{"UnitName":"Unit5"}') = 'Unit5'));
  Check('target: file tools -> basename only',
    (SummarizeToolTarget('ReadUnit', '{"unit_path":"D:\\src\\MainForm.pas"}') = 'MainForm.pas') and
    (SummarizeToolTarget('OverwriteFile', '{"file_path":"D:\\src\\Config.json","content":"{}"}') = 'Config.json') and
    (SummarizeToolTarget('AddUnitToProject', '{"FilePath":"D:\\src\\Helpers.pas"}') = 'Helpers.pas') and
    (SummarizeToolTarget('GetFileDiff', '{"filePath":"D:\\src\\Unit1.pas"}') = 'Unit1.pas') and
    (SummarizeToolTarget('SetActiveProject', '{"ProjectPath":"D:\\proj\\App.dproj"}') = 'App.dproj'));
  Check('target: code tools -> Unit5 · <method/unit>',
    (SummarizeToolTarget('InsertMethod',
      '{"UnitName":"Unit5","ClassName":"TForm5","Signature":"procedure DoSave;"}') =
      'Unit5 ' + #$00B7 + ' procedure DoSave;') and
    (SummarizeToolTarget('AddToUses',
      '{"TargetUnit":"Unit5","UnitToAdd":"System.JSON","Section":"implementation"}') =
      'Unit5 ' + #$00B7 + ' System.JSON') and
    (SummarizeToolTarget('EditUnit',
      '{"unit_path":"D:\\src\\Unit5.pas","old_text":"a","new_text":"b","base_hash":"h"}') =
      'Unit5'));
  Check('target: unknown tool generic fallback',
    (SummarizeToolTarget('CustomTool', '{}') = '') and
    (Length(SummarizeToolTarget('CustomTool',
      '{"path":"' + StringOfChar('a', 120) + '.pas"}')) <= TOOL_LINE_TARGET_MAX) and
    (SummarizeToolTarget('CustomTool',
      '{"unit_name":"C:\\proj\\Unit5.pas","component_name":"edtEmail","property_name":"TextHint"}') =
      'Unit5 ' + #$00B7 + ' edtEmail.TextHint'));

  // Outcome kinds and labels
  Check('kind/label: ok',
    (ToolOutcomeKind(tcoOk) = 'ok') and (ToolOutcomeLabel(tcoOk, 'x') = ''));
  Check('kind/label: bad-params',
    (ToolOutcomeKind(tcoBadParams) = 'bad-params') and
    (ToolOutcomeLabel(tcoBadParams, 'missing field') = 'Agent sent a wrong parameter: missing field'));
  Check('kind/label: wrong-view',
    (ToolOutcomeKind(tcoWrongView) = 'wrong-view') and
    (ToolOutcomeLabel(tcoWrongView, 'open designer') = 'Wrong view: open designer'));
  Check('kind/label: unknown-tool',
    (ToolOutcomeKind(tcoUnknownTool) = 'unknown-tool') and
    (ToolOutcomeLabel(tcoUnknownTool, 'x') = 'Unknown tool'));
  Check('kind/label: denied',
    (ToolOutcomeKind(tcoDenied) = 'denied') and
    (ToolOutcomeLabel(tcoDenied, 'x') = 'Denied by you'));
  Check('kind/label: tool-error',
    (ToolOutcomeKind(tcoToolError) = 'tool-error') and
    (ToolOutcomeLabel(tcoToolError, 'disk full') = 'Tool failed: disk full'));
  Check('kind/label: tool-reported-error',
    (ToolOutcomeKind(tcoToolReportedError) = 'tool-reported-error') and
    (ToolOutcomeLabel(tcoToolReportedError, 'bad window') = 'Tool reported an error: bad window'));

  // Label message truncation at 160 chars
  LLongMsg := StringOfChar('x', 220);
  Check('label: message cut at 160',
    Length(ToolOutcomeLabel(tcoToolError, LLongMsg)) <= Length('Tool failed: ') + TOOL_LINE_MSG_MAX);

  // Sent / returned truncation at 4000 chars
  LLong := StringOfChar('z', 4500);
  Check('detail: cut at 4000 with suffix',
    (Length(TruncateToolDetail(LLong)) = TOOL_LINE_DETAIL_MAX) and
    EndsText('... (truncated)', TruncateToolDetail(LLong)));

  // JSON escaping: quotes, backslash, line breaks, <script>
  LJson := BuildToolCallLineJson('id"1', False, 'Read\Tool',
    '{"a":"b\\c\n<script>alert(1)</script>"}', tcoToolError, 240,
    'line1'#13#10'line2"<script>');
  Check('json: no raw <script> or raw line breaks',
    (Pos('<script>', LJson) = 0) and (Pos(#10, LJson) = 0) and (Pos(#13, LJson) = 0));
  LVal := TJSONObject.ParseJSONValue(LJson);
  try
    Check('json: parses cleanly', LVal is TJSONObject);
    if LVal is TJSONObject then
    begin
      LObj := TJSONObject(LVal);
      Check('json: phase=end, kind=tool-error, ms=240',
        (LObj.GetValue<string>('phase', '') = 'end') and
        (LObj.GetValue<string>('kind', '') = 'tool-error') and
        (LObj.GetValue<Integer>('ms', -1) = 240) and
        (Pos('<script>', LObj.GetValue<string>('returned', '')) > 0));
    end;
  finally
    LVal.Free;
  end;
end;

procedure Test_MCPServerToolObserver;
var
  LServer: TMCPServer;
  LGateway: TFakeAddonGateway;
  LGatewayRef: IMCPToolGateway;
  LStartCount, LEndCount: Integer;
  LLastCallIdStart, LLastCallIdEnd: string;
  LLastOutcome: TMCPToolCallOutcome;
  LRespNoObs, LRespWithObs: string;
  LSchema: TJSONObject;

  function MakeTool(const AName: string; const AIntent: TMCPToolIntent;
    const AHandler: TMCPToolHandler): TMCPToolDescriptor;
  begin
    LSchema := TJSONObject.Create;
    Result := TMCPToolDescriptor.Create(AName, AName, AName, LSchema, nil,
      AHandler, AIntent);
  end;

begin
  Writeln('-- Test_MCPServerToolObserver --');
  LGateway := TFakeAddonGateway.Create;
  LGatewayRef := LGateway;
  LServer := TMCPServer.Create(
    function: IMCPTransport
    begin
      Result := TFakeServerTransport.Create;
    end,
    procedure(const AProc: TThreadProcedure)
    begin
      AProc;
    end,
    '0.1.0');
  try
    LServer.SetToolGateway(LGatewayRef);
    LServer.SetViewProvider(
      function: TMCPToolIntent
      begin
        Result := tiCode;
      end);
    LServer.RegisterTool(MakeTool('OkTool', tiNeutral,
      function(const AParams: TJSONObject; const AContext: IMCPToolContext): TMCPToolResult
      begin
        Result := TMCPToolResult.Text('ok-body');
      end));
    LServer.RegisterTool(MakeTool('DesignTool', tiDesign,
      function(const AParams: TJSONObject; const AContext: IMCPToolContext): TMCPToolResult
      begin
        Result := TMCPToolResult.Text('should-not-run');
      end));
    LServer.RegisterTool(MakeTool('BadParamsTool', tiNeutral,
      function(const AParams: TJSONObject; const AContext: IMCPToolContext): TMCPToolResult
      begin
        raise EMCPInvalidParams.Create('bad arg');
      end));
    LServer.RegisterTool(MakeTool('DeniedTool', tiNeutral,
      function(const AParams: TJSONObject; const AContext: IMCPToolContext): TMCPToolResult
      begin
        raise EMCPUserDenied.Create('denied');
      end));
    LServer.RegisterTool(MakeTool('CrashTool', tiNeutral,
      function(const AParams: TJSONObject; const AContext: IMCPToolContext): TMCPToolResult
      begin
        raise Exception.Create('boom');
      end));

    // Byte-identical response without vs with throwing observer
    LRespNoObs := LServer.DispatchInspectorFrame(
      '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"OkTool","arguments":{}}}');

    LStartCount := 0;
    LEndCount := 0;
    LLastOutcome := tcoToolError;
    LServer.SetToolCallObserver(
      procedure(const ACallId: string; const AStarted: Boolean;
        const AToolName, AArgumentsJson: string;
        const AOutcome: TMCPToolCallOutcome; const ADurationMs: Int64;
        const AReturnedText: string)
      begin
        if AStarted then
        begin
          Inc(LStartCount);
          LLastCallIdStart := ACallId;
        end
        else
        begin
          Inc(LEndCount);
          LLastCallIdEnd := ACallId;
          LLastOutcome := AOutcome;
        end;
        raise Exception.Create('observer failure must be swallowed');
      end);

    LRespWithObs := LServer.DispatchInspectorFrame(
      '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"OkTool","arguments":{}}}');
    Check('server observer: response byte-identical with throwing observer',
      LRespNoObs = LRespWithObs);
    Check('server observer: OkTool start+end matching id and tcoOk',
      (LStartCount = 1) and (LEndCount = 1) and
      (LLastCallIdStart = LLastCallIdEnd) and (LLastOutcome = tcoOk));

    LServer.DispatchInspectorFrame(
      '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"BadParamsTool","arguments":{}}}');
    Check('server observer: EMCPInvalidParams -> tcoBadParams',
      LLastOutcome = tcoBadParams);

    LServer.DispatchInspectorFrame(
      '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"DesignTool","arguments":{}}}');
    Check('server observer: EMCPWrongView -> tcoWrongView',
      LLastOutcome = tcoWrongView);

    LServer.DispatchInspectorFrame(
      '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"NoSuchTool","arguments":{}}}');
    Check('server observer: EMCPMethodNotFound -> tcoUnknownTool',
      LLastOutcome = tcoUnknownTool);

    LServer.DispatchInspectorFrame(
      '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"DeniedTool","arguments":{}}}');
    Check('server observer: EMCPUserDenied -> tcoDenied',
      LLastOutcome = tcoDenied);

    LServer.DispatchInspectorFrame(
      '{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"CrashTool","arguments":{}}}');
    Check('server observer: generic Exception -> tcoToolError',
      LLastOutcome = tcoToolError);

    LGateway.NextRaw := '{"content":[{"type":"text","text":"addon failed"}],"isError":true}';
    LServer.DispatchInspectorFrame(
      '{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"addon__act","arguments":{}}}');
    Check('server observer: addon isError=true -> tcoToolReportedError',
      LLastOutcome = tcoToolReportedError);

    LServer.SetToolCallObserver(nil);
  finally
    LServer.Free;
  end;
end;

type
  TTestRefEdit = class(TComponent)
  end;

  TTestRefOther = class(TComponent)
  end;

  TTestRefLabel = class(TComponent)
  private
    FFocusControl: TTestRefEdit;
  published
    property FocusControl: TTestRefEdit read FFocusControl write FFocusControl;
  end;

procedure Test_ComponentRefResolution;
var
  LRoot, LResolved: TComponent;
  LLabel: TTestRefLabel;
  LEdit: TTestRefEdit;
  LOther: TTestRefOther;
  LPropInfo: PPropInfo;
  LPropClass: TClass;
  LReason: string;
  LOk: Boolean;
begin
  Writeln('-- TFormUsesWritePolicy.TryResolveComponentRef --');
  LRoot := TComponent.Create(nil);
  try
    LRoot.Name := 'Form5';
    LLabel := TTestRefLabel.Create(LRoot);
    LLabel.Name := 'lblEmail';
    LEdit := TTestRefEdit.Create(LRoot);
    LEdit.Name := 'edtEmail';
    LOther := TTestRefOther.Create(LRoot);
    LOther.Name := 'btnSave';

    LPropInfo := GetPropInfo(LLabel, 'FocusControl');
    LPropClass := GetTypeData(LPropInfo^.PropType^)^.ClassType;

    // 1. Found by child name (walking Owner up to LRoot when ARoot = nil)
    LOk := TFormUsesWritePolicy.TryResolveComponentRef(nil, LLabel,
      'FocusControl', LPropClass, 'edtEmail', LResolved, LReason);
    Check('TryResolveComponentRef found by name',
      LOk and (LResolved = LEdit) and (LReason = ''));
    SetObjectProp(LLabel, LPropInfo, LResolved);
    Check('SetObjectProp assigns resolved FocusControl',
      LLabel.FocusControl = LEdit);

    // 2. Found by Root.Name qualified form
    LOk := TFormUsesWritePolicy.TryResolveComponentRef(LRoot, LLabel,
      'FocusControl', LPropClass, 'Form5.edtEmail', LResolved, LReason);
    Check('TryResolveComponentRef found by Root.Name',
      LOk and (LResolved = LEdit) and (LReason = ''));

    // 3. Found root itself by root own name
    LOk := TFormUsesWritePolicy.TryResolveComponentRef(LRoot, LLabel,
      'Owner', TComponent, 'Form5', LResolved, LReason);
    Check('TryResolveComponentRef found root by own name',
      LOk and (LResolved = LRoot) and (LReason = ''));

    // 4. Not found
    LOk := TFormUsesWritePolicy.TryResolveComponentRef(LRoot, LLabel,
      'FocusControl', LPropClass, 'edtMissing', LResolved, LReason);
    Check('TryResolveComponentRef not found returns False + reason',
      (not LOk) and (LResolved = nil) and
      (LReason = 'component-not-found: edtMissing'));

    // 5. Incompatible component class
    LOk := TFormUsesWritePolicy.TryResolveComponentRef(LRoot, LLabel,
      'FocusControl', LPropClass, 'btnSave', LResolved, LReason);
    Check('TryResolveComponentRef incompatible returns False + reason',
      (not LOk) and (LResolved = nil) and
      (LReason = 'incompatible-component: btnSave is TTestRefOther, FocusControl needs TTestRefEdit'));

    // 6. Clear with empty string
    LOk := TFormUsesWritePolicy.TryResolveComponentRef(LRoot, LLabel,
      'FocusControl', LPropClass, '', LResolved, LReason);
    Check('TryResolveComponentRef empty string clears',
      LOk and (LResolved = nil) and (LReason = ''));
    SetObjectProp(LLabel, LPropInfo, LResolved);
    Check('SetObjectProp clears FocusControl to nil',
      LLabel.FocusControl = nil);

    // 7. Clear with case-insensitive 'NIL'
    LOk := TFormUsesWritePolicy.TryResolveComponentRef(LRoot, LLabel,
      'FocusControl', LPropClass, 'NIL', LResolved, LReason);
    Check('TryResolveComponentRef NIL clears',
      LOk and (LResolved = nil) and (LReason = ''));
  finally
    LRoot.Free;
  end;
end;

procedure Test_SourceLanguage;
var
  LCands, LCompanions: TArray<string>;
begin
  Writeln('-- Aefos.MCP.SourceLanguage (Pascal + C++ classification) --');

  // LanguageOfFile
  Check('LanguageOfFile: .pas -> slPascal',
    LanguageOfFile('C:\proj\Unit1.pas') = slPascal);
  Check('LanguageOfFile: .PAS uppercase -> slPascal',
    LanguageOfFile('Unit1.PAS') = slPascal);
  Check('LanguageOfFile: .dpr -> slPascal',
    LanguageOfFile('App.dpr') = slPascal);
  Check('LanguageOfFile: .dpk -> slPascal',
    LanguageOfFile('Pkg.dpk') = slPascal);
  Check('LanguageOfFile: .cpp -> slCpp',
    LanguageOfFile('Unit1.cpp') = slCpp);
  Check('LanguageOfFile: .cc -> slCpp',
    LanguageOfFile('Unit1.cc') = slCpp);
  Check('LanguageOfFile: .cxx -> slCpp',
    LanguageOfFile('Unit1.cxx') = slCpp);
  Check('LanguageOfFile: .c -> slCpp',
    LanguageOfFile('Unit1.c') = slCpp);
  Check('LanguageOfFile: .h -> slCpp',
    LanguageOfFile('Unit1.h') = slCpp);
  Check('LanguageOfFile: .hpp -> slCpp',
    LanguageOfFile('Unit1.hpp') = slCpp);
  Check('LanguageOfFile: .dfm -> slUnknown',
    LanguageOfFile('Unit1.dfm') = slUnknown);
  Check('LanguageOfFile: empty -> slUnknown',
    LanguageOfFile('') = slUnknown);

  // UnitSourceCandidates
  LCands := UnitSourceCandidates('Unit1');
  Check('UnitSourceCandidates: Pascal first, then C++',
    (Length(LCands) = 2) and (LCands[0] = 'Unit1.pas') and (LCands[1] = 'Unit1.cpp'));
  Check('UnitSourceCandidates: empty -> empty array',
    Length(UnitSourceCandidates('')) = 0);

  // IsUnitSourceFile
  Check('IsUnitSourceFile: .pas -> True', IsUnitSourceFile('C:\p\Unit1.pas'));
  Check('IsUnitSourceFile: .cpp -> True', IsUnitSourceFile('C:\p\Unit1.cpp'));
  Check('IsUnitSourceFile: .h -> False', not IsUnitSourceFile('C:\p\Unit1.h'));
  Check('IsUnitSourceFile: .dfm -> False', not IsUnitSourceFile('C:\p\Unit1.dfm'));
  Check('IsUnitSourceFile: .dpr -> False', not IsUnitSourceFile('C:\p\App.dpr'));

  // CompanionSourceFiles
  LCompanions := CompanionSourceFiles('C:\p\Unit1.pas',
    function(const P: string): Boolean
    begin
      Result := True;
    end);
  Check('CompanionSourceFiles: Pascal -> [Unit1.pas]',
    (Length(LCompanions) = 1) and (LCompanions[0] = 'C:\p\Unit1.pas'));

  LCompanions := CompanionSourceFiles('C:\p\Unit1.cpp',
    function(const P: string): Boolean
    begin
      Result := SameText(P, 'C:\p\Unit1.h') or SameText(P, 'C:\p\Unit1.hpp');
    end);
  Check('CompanionSourceFiles: C++ prefers .h when both .h and .hpp exist',
    (Length(LCompanions) = 2) and (LCompanions[0] = 'C:\p\Unit1.cpp') and
    (LCompanions[1] = 'C:\p\Unit1.h'));

  LCompanions := CompanionSourceFiles('C:\p\Unit1.cpp',
    function(const P: string): Boolean
    begin
      Result := SameText(P, 'C:\p\Unit1.hpp');
    end);
  Check('CompanionSourceFiles: C++ falls back to .hpp when only .hpp exists',
    (Length(LCompanions) = 2) and (LCompanions[0] = 'C:\p\Unit1.cpp') and
    (LCompanions[1] = 'C:\p\Unit1.hpp'));

  LCompanions := CompanionSourceFiles('C:\p\Unit1.cpp',
    function(const P: string): Boolean
    begin
      Result := False;
    end);
  Check('CompanionSourceFiles: C++ defaults to .h when neither exists',
    (Length(LCompanions) = 2) and (LCompanions[0] = 'C:\p\Unit1.cpp') and
    (LCompanions[1] = 'C:\p\Unit1.h'));

  Check('CompanionSourceFiles: unknown -> empty',
    Length(CompanionSourceFiles('C:\p\Unit1.txt',
      function(const P: string): Boolean
      begin
        Result := True;
      end)) = 0);

  // DesignFileFor
  Check('DesignFileFor: .dfm when .dfm exists',
    DesignFileFor('C:\p\Unit1.cpp',
      function(const P: string): Boolean
      begin
        Result := SameText(P, 'C:\p\Unit1.dfm') or SameText(P, 'C:\p\Unit1.fmx');
      end) = 'C:\p\Unit1.dfm');
  Check('DesignFileFor: .fmx when only .fmx exists',
    DesignFileFor('C:\p\Unit1.cpp',
      function(const P: string): Boolean
      begin
        Result := SameText(P, 'C:\p\Unit1.fmx');
      end) = 'C:\p\Unit1.fmx');
  Check('DesignFileFor: defaults to .dfm when neither exists',
    DesignFileFor('C:\p\Unit1.pas',
      function(const P: string): Boolean
      begin
        Result := False;
      end) = 'C:\p\Unit1.dfm');

  // SourceForDesignFile
  Check('SourceForDesignFile: .pas when .pas exists',
    SourceForDesignFile('C:\p\Unit1.dfm',
      function(const P: string): Boolean
      begin
        Result := SameText(P, 'C:\p\Unit1.pas') or SameText(P, 'C:\p\Unit1.cpp');
      end) = 'C:\p\Unit1.pas');
  Check('SourceForDesignFile: .cpp when only .cpp exists',
    SourceForDesignFile('C:\p\Unit1.fmx',
      function(const P: string): Boolean
      begin
        Result := SameText(P, 'C:\p\Unit1.cpp');
      end) = 'C:\p\Unit1.cpp');
  Check('SourceForDesignFile: defaults to .pas when neither exists',
    SourceForDesignFile('C:\p\Unit1.dfm',
      function(const P: string): Boolean
      begin
        Result := False;
      end) = 'C:\p\Unit1.pas');
end;

procedure Test_CppSource;
var
  LSrc, LOld, LNew: string;
  LInfo: TCppMethodInfo;
begin
  Writeln('-- Aefos.MCP.CppSource --');

  // 1. IDE-style stub
  LSrc :=
    '//---------------------------------------------------------------------------'#13#10 +
    '#include <vcl.h>'#13#10 +
    'void __fastcall TForm1::Button1Click(TObject *Sender)'#13#10 +
    '{'#13#10 +
    '}'#13#10;
  Check('CppSource: finds IDE-style stub',
    FindCppMethodDefinition(LSrc, 'TForm1', 'Button1Click', LInfo) and
    (LInfo.Line = 3) and
    (Copy(LSrc, LInfo.HeaderStart, 15) = 'void __fastcall') and
    (LSrc[LInfo.OpenBrace] = '{') and
    (LSrc[LInfo.CloseBrace] = '}') and
    IsCppBodyEmpty(LSrc, LInfo));

  // 1b. Digit separators, prefixed char literals and stray quotes before the
  // definition must not swallow it
  LSrc :=
    '#error don''t panic'#13#10 +
    'int a = 1''000''000; int b = 1''000; wchar_t c = L''{'';'#13#10 +
    'void __fastcall TForm1::Button1Click(TObject *Sender)'#13#10 +
    '{ int d = 2''000; char e = ''}''; }'#13#10 +
    'int z;'#13#10;
  Check('CppSource: digit separator / stray quote do not swallow the file',
    FindCppMethodDefinition(LSrc, 'TForm1', 'Button1Click', LInfo) and
    (LInfo.Line = 3) and
    (Copy(LSrc, LInfo.CloseBrace, 8) = '}'#13#10'int z') and
    not IsCppBodyEmpty(LSrc, LInfo));

  // 1c. A single stray quote ends at its line
  LSrc := '#error don''t'#13#10 + 'void TForm1::Go() {}'#13#10;
  Check('CppSource: a stray quote ends at its own line',
    FindCppMethodDefinition(LSrc, 'TForm1', 'Go', LInfo) and (LInfo.Line = 2));

  // 1d. A raw string with quotes inside is one literal
  LSrc :=
    'const char *s = R"x(a " void TForm1::Go() { } )x";'#13#10 +
    'void TForm1::Go() {}'#13#10;
  Check('CppSource: raw string with inner quotes is skipped whole',
    FindCppMethodDefinition(LSrc, 'TForm1', 'Go', LInfo) and (LInfo.Line = 2));

  // 1e. Two sibling blocks are not one outer pair
  LSrc := 'void TForm1::Go()'#10 + '{'#10 + '}'#10;
  Check('CppSource: two sibling blocks keep their braces',
    FindCppMethodDefinition(LSrc, 'TForm1', 'Go', LInfo));
  PlanCppBody(LSrc, LInfo, '{ a(); } { b(); }', LOld, LNew);
  Check('CppSource: sibling blocks planned verbatim',
    LNew = 'void TForm1::Go()'#10 + '{'#10 + '    { a(); } { b(); }'#10 + '}');

  // 1f. A tab-indented file gets a tab-indented body
  LSrc := 'void f()'#10 + '{'#10 + #9'g();'#10 + '}'#10 +
    'void TForm1::Go()'#10 + '{'#10 + '}'#10;
  Check('CppSource: tab file parsed',
    FindCppMethodDefinition(LSrc, 'TForm1', 'Go', LInfo));
  PlanCppBody(LSrc, LInfo, 'Close();', LOld, LNew);
  Check('CppSource: body follows the file''s tab indentation',
    LNew = 'void TForm1::Go()'#10 + '{'#10 + #9'Close();'#10 + '}');

  // 2. Similar names (Button1ClickEx, MyTForm1)
  LSrc :=
    'void __fastcall MyTForm1::Button1Click(TObject *Sender) {}'#13#10 +
    'void __fastcall TForm1::Button1ClickEx(TObject *Sender) {}'#13#10 +
    'void __fastcall TForm1::Button1Click(TObject *Sender)'#13#10 +
    '{'#13#10 +
    '}'#13#10;
  Check('CppSource: whole-identifier match skips MyTForm1 and Button1ClickEx',
    FindCppMethodDefinition(LSrc, 'TForm1', 'Button1Click', LInfo) and
    (LInfo.Line = 3));

  // 3. Name in comment / string / raw string
  LSrc :=
    '// TForm1::Button1Click(TObject *Sender) {}'#10 +
    '/* void __fastcall TForm1::Button1Click(TObject *Sender) {} */'#10 +
    'const char* S = "TForm1::Button1Click(TObject *Sender) {}";'#10 +
    'const char* R = R"delim(TForm1::Button1Click(TObject *Sender) {})delim";'#10 +
    'void __fastcall TForm1::Button1Click(TObject *Sender)'#10 +
    '{'#10 +
    '}'#10;
  Check('CppSource: skips comments, strings, and raw strings',
    FindCppMethodDefinition(LSrc, 'TForm1', 'Button1Click', LInfo) and
    (LInfo.Line = 5));

  // 4. Declaration vs definition & call
  LSrc :=
    'void __fastcall TForm1::Button1Click(TObject *Sender);'#10 +
    'void Test() { if (TForm1::Button1Click(nullptr)) { int x = 1; } }'#10;
  Check('CppSource: declaration and call are not definitions',
    not FindCppMethodDefinition(LSrc, 'TForm1', 'Button1Click', LInfo));

  // 5. Braces inside strings and comments
  LSrc :=
    'void __fastcall TForm1::Button1Click(TObject *Sender)'#10 +
    '{'#10 +
    '    const char* s = "} { \" }";'#10 +
    '    // } unbalanced in line comment'#10 +
    '    /* } unbalanced in block comment */'#10 +
    '    const char* r = R"x( } )x";'#10 +
    '}'#10;
  Check('CppSource: balances braces ignoring strings and comments',
    FindCppMethodDefinition(LSrc, 'TForm1', 'Button1Click', LInfo) and
    (LInfo.CloseBrace = Length(LSrc) - 1) and
    not IsCppBodyEmpty(LSrc, LInfo));

  // 6. Unbalanced source -> not found
  LSrc :=
    'void __fastcall TForm1::Button1Click(TObject *Sender)'#10 +
    '{'#10 +
    '    if (true) {'#10 +
    '}'#10;
  Check('CppSource: unbalanced braces returns False',
    not FindCppMethodDefinition(LSrc, 'TForm1', 'Button1Click', LInfo));

  // 7. Empty vs comment vs code body
  LSrc := 'void __fastcall TForm1::Button1Click(TObject *Sender) {   '#9' '#10' }';
  Check('CppSource: whitespace-only body is empty',
    FindCppMethodDefinition(LSrc, 'TForm1', 'Button1Click', LInfo) and
    IsCppBodyEmpty(LSrc, LInfo));
  LSrc := 'void __fastcall TForm1::Button1Click(TObject *Sender) { // todo'#10'}';
  Check('CppSource: comment in body is NOT empty',
    FindCppMethodDefinition(LSrc, 'TForm1', 'Button1Click', LInfo) and
    not IsCppBodyEmpty(LSrc, LInfo));

  // 8. Wrapped body stripped + CRLF kept
  LSrc :=
    'void __fastcall TForm1::Button1Click(TObject *Sender)'#13#10 +
    '{'#13#10 +
    '}'#13#10;
  Check('CppSource: PlanCppBody setup',
    FindCppMethodDefinition(LSrc, 'TForm1', 'Button1Click', LInfo));
  PlanCppBody(LSrc, LInfo, '{'#10'  ShowMessage("hi");'#10'}', LOld, LNew);
  Check('CppSource: PlanCppBody keeps CRLF and strips outer braces',
    (LOld = 'void __fastcall TForm1::Button1Click(TObject *Sender)'#13#10'{'#13#10'}') and
    (LNew = 'void __fastcall TForm1::Button1Click(TObject *Sender)'#13#10'{'#13#10'    ShowMessage("hi");'#13#10'}'));

  // 9. LF kept + file indentation detected (2 spaces)
  LSrc :=
    'void Helper()'#10 +
    '{'#10 +
    '  int a = 1;'#10 +
    '}'#10 +
    'void __fastcall TForm1::Button1Click(TObject *Sender)'#10 +
    '{'#10 +
    '}'#10;
  Check('CppSource: finds definition in LF file',
    FindCppMethodDefinition(LSrc, 'TForm1', 'Button1Click', LInfo));
  PlanCppBody(LSrc, LInfo, 'ShowMessage("hi");', LOld, LNew);
  Check('CppSource: PlanCppBody keeps LF and detects 2-space indent',
    LNew = 'void __fastcall TForm1::Button1Click(TObject *Sender)'#10'{'#10'  ShowMessage("hi");'#10'}');

  // 10. Multi-line parameter list
  LSrc :=
    'void __fastcall TForm1::FormKeyDown('#13#10 +
    '    TObject *Sender,'#13#10 +
    '    WORD &Key,'#13#10 +
    '    TShiftState Shift)'#13#10 +
    '{'#13#10 +
    '}'#13#10;
  Check('CppSource: multi-line parameter list',
    FindCppMethodDefinition(LSrc, 'TForm1', 'FormKeyDown', LInfo) and
    (LInfo.Line = 1) and
    IsCppBodyEmpty(LSrc, LInfo));

  // 11. Namespace-qualified Unit1::TForm1::Button1Click
  LSrc :=
    'void __fastcall Unit1::TForm1::Button1Click(TObject *Sender)'#13#10 +
    '{'#13#10 +
    '}'#13#10;
  Check('CppSource: namespace-qualified Unit1::TForm1::Button1Click',
    FindCppMethodDefinition(LSrc, 'TForm1', 'Button1Click', LInfo) and
    (LInfo.Line = 1) and
    (Copy(LSrc, LInfo.HeaderStart, 15) = 'void __fastcall'));
end;

procedure Test_ReviewText;
var
  LRaw, LExpected, LOldLines, LNewLines: string;
  LBlk1, LBlk2: TReviewTextBlock;
  LRedFrom, LRedTo, LGreenFrom, LGreenTo, LFrom, LTo: Integer;
begin
  Writeln('--- Test_ReviewText ---');

  // 1. Empty block list -> identical string
  LRaw := 'line1'#13#10'line2'#13#10;
  Check('ReviewText: empty list returns identical string',
    AcceptedText(LRaw, []) = LRaw);

  // 2. One block at stored range (CRLF preserved)
  LRaw := 'unit U1;'#13#10'  old1;'#13#10'  new1;'#13#10'end.'#13#10;
  LBlk1.OldFrom := 2;
  LBlk1.OldTo := 2;
  LBlk1.OldText := '  old1;';
  LBlk1.NewText := '  new1;';
  Check('ReviewText: LocateReview finds at stored range',
    LocateReview(LRaw, LBlk1, LRedFrom, LRedTo, LGreenFrom, LGreenTo) and
    (LRedFrom = 2) and (LRedTo = 2) and (LGreenFrom = 3) and (LGreenTo = 3));
  Check('ReviewText: one block removed, CRLF preserved',
    AcceptedText(LRaw, [LBlk1]) = 'unit U1;'#13#10'  new1;'#13#10'end.'#13#10);

  // 3. Two blocks (order independent) + adjacent red+green
  LRaw :=
    'a'#13#10 +
    'red1'#13#10 +
    'green1'#13#10 +
    'b'#13#10 +
    'red2a'#13#10 +
    'red2b'#13#10 +
    'green2'#13#10 +
    'c'#13#10;
  LBlk1.OldFrom := 2; LBlk1.OldTo := 2; LBlk1.OldText := 'red1'; LBlk1.NewText := 'green1';
  LBlk2.OldFrom := 5; LBlk2.OldTo := 6; LBlk2.OldText := 'red2a'#10'red2b'; LBlk2.NewText := 'green2';
  LExpected := 'a'#13#10'green1'#13#10'b'#13#10'green2'#13#10'c'#13#10;
  Check('ReviewText: two blocks order A,B',
    AcceptedText(LRaw, [LBlk1, LBlk2]) = LExpected);
  Check('ReviewText: two blocks order B,A',
    AcceptedText(LRaw, [LBlk2, LBlk1]) = LExpected);

  // 4. Red already deleted -> unchanged and green kept
  LRaw := 'a'#13#10'green1'#13#10'b'#13#10;
  LBlk1.OldFrom := 2; LBlk1.OldTo := 2; LBlk1.OldText := 'red1'; LBlk1.NewText := 'green1';
  Check('ReviewText: red already deleted -> LocateReview False',
    not LocateReview(LRaw, LBlk1, LRedFrom, LRedTo, LGreenFrom, LGreenTo));
  Check('ReviewText: red already deleted -> unchanged, green kept',
    AcceptedText(LRaw, [LBlk1]) = LRaw);

  // 5. Shifted by lines inserted above (Rule b)
  LRaw := 'top1'#10'top2'#10'a'#10'red1'#10'green1'#10'b'#10;
  LBlk1.OldFrom := 2; LBlk1.OldTo := 2; LBlk1.OldText := 'red1'; LBlk1.NewText := 'green1';
  Check('ReviewText: shifted by lines above -> relocated',
    LocateReview(LRaw, LBlk1, LRedFrom, LRedTo, LGreenFrom, LGreenTo) and
    (LRedFrom = 4) and (LRedTo = 4) and (LGreenFrom = 5) and (LGreenTo = 5));
  Check('ReviewText: shifted block removed, LF preserved',
    AcceptedText(LRaw, [LBlk1]) = 'top1'#10'top2'#10'a'#10'green1'#10'b'#10);

  // 6. Two identical pairs: stored position wrong -> False, right -> that one
  LRaw := 'hdr'#10'dup'#10'g'#10'mid'#10'dup'#10'g'#10'end'#10;
  LBlk1.OldFrom := 1; LBlk1.OldTo := 1; LBlk1.OldText := 'dup'; LBlk1.NewText := 'g';
  Check('ReviewText: two identical pairs, wrong stored pos -> False',
    not LocateReview(LRaw, LBlk1, LRedFrom, LRedTo, LGreenFrom, LGreenTo));
  Check('ReviewText: two identical pairs, wrong stored pos -> untouched',
    AcceptedText(LRaw, [LBlk1]) = LRaw);
  LBlk1.OldFrom := 5; LBlk1.OldTo := 5; LBlk1.OldText := 'dup'; LBlk1.NewText := 'g';
  Check('ReviewText: two identical pairs, right stored pos -> that one (Rule a)',
    LocateReview(LRaw, LBlk1, LRedFrom, LRedTo, LGreenFrom, LGreenTo) and
    (LRedFrom = 5) and (LRedTo = 5) and (LGreenFrom = 6) and (LGreenTo = 6));

  // 7. Block at file start and block at file end (no trailing EOL)
  LRaw := 'redStart'#13#10'mid'#13#10'redEnd';
  LBlk1.OldFrom := 1; LBlk1.OldTo := 1; LBlk1.OldText := 'redStart'; LBlk1.NewText := '';
  LBlk2.OldFrom := 3; LBlk2.OldTo := 3; LBlk2.OldText := 'redEnd'; LBlk2.NewText := '';
  Check('ReviewText: block at file start and end',
    AcceptedText(LRaw, [LBlk1, LBlk2]) = 'mid'#13#10);

  // 8. Indentation differences as the gutter tolerates them
  LRaw := 'begin'#13#10'    ShowMessage(''hi'');'#13#10'    Close;'#13#10'end;'#13#10;
  LBlk1.OldFrom := 2; LBlk1.OldTo := 2; LBlk1.OldText := 'ShowMessage(''hi'');'; LBlk1.NewText := 'Close;';
  Check('ReviewText: indentation difference tolerated',
    AcceptedText(LRaw, [LBlk1]) = 'begin'#13#10'    Close;'#13#10'end;'#13#10);

  // 9. Exact live case: C++ stub red + green with Close();
  LRaw :=
    'void __fastcall TForm1::Button1Click(TObject *Sender)'#13#10 +
    '{'#13#10 +
    '}'#13#10 +
    'void __fastcall TForm1::Button1Click(TObject *Sender)'#13#10 +
    '{'#13#10 +
    '  Close();'#13#10 +
    '}'#13#10;
  LBlk1.OldFrom := 1;
  LBlk1.OldTo := 3;
  LBlk1.OldText :=
    'void __fastcall TForm1::Button1Click(TObject *Sender)'#13#10 +
    '{'#13#10 +
    '}';
  LBlk1.NewText :=
    'void __fastcall TForm1::Button1Click(TObject *Sender)'#13#10 +
    '{'#13#10 +
    '  Close();'#13#10 +
    '}';
  Check('ReviewText: C++ live stub red + green Close();',
    AcceptedText(LRaw, [LBlk1]) =
    'void __fastcall TForm1::Button1Click(TObject *Sender)'#13#10 +
    '{'#13#10 +
    '  Close();'#13#10 +
    '}'#13#10);

  // 10. Rule c: red deleted by agent while green contains red line (LF and CRLF)
  LRaw := 'begin'#10'  x := 1;'#10'  y := 2;'#10'end;'#10;
  LBlk1.OldFrom := 2; LBlk1.OldTo := 2; LBlk1.OldText := '  x := 1;'; LBlk1.NewText := '  x := 1;'#10'  y := 2;';
  Check('ReviewText: Rule c (LF) -> LocateReview False',
    not LocateReview(LRaw, LBlk1, LRedFrom, LRedTo, LGreenFrom, LGreenTo));
  Check('ReviewText: Rule c (LF) -> AcceptedText unchanged',
    AcceptedText(LRaw, [LBlk1]) = LRaw);

  LRaw := 'begin'#13#10'  x := 1;'#13#10'  y := 2;'#13#10'end;'#13#10;
  LBlk1.OldFrom := 2; LBlk1.OldTo := 2; LBlk1.OldText := '  x := 1;'; LBlk1.NewText := '  x := 1;'#13#10'  y := 2;';
  Check('ReviewText: Rule c (CRLF) -> LocateReview False',
    not LocateReview(LRaw, LBlk1, LRedFrom, LRedTo, LGreenFrom, LGreenTo));
  Check('ReviewText: Rule c (CRLF) -> AcceptedText unchanged',
    AcceptedText(LRaw, [LBlk1]) = LRaw);

  // 11. Rule d: user-edited green -> red found, green 0,0
  LRaw := 'begin'#10'  oldLine;'#10'  userEdited;'#10'end;'#10;
  LBlk1.OldFrom := 2; LBlk1.OldTo := 2; LBlk1.OldText := '  oldLine;'; LBlk1.NewText := '  newLine;';
  Check('ReviewText: Rule d (user-edited green) -> red found, green 0,0',
    LocateReview(LRaw, LBlk1, LRedFrom, LRedTo, LGreenFrom, LGreenTo) and
    (LRedFrom = 2) and (LRedTo = 2) and (LGreenFrom = 0) and (LGreenTo = 0));

  // 12. Pure deletion
  LRaw := 'a'#10'del1'#10'del2'#10'b'#10;
  LBlk1.OldFrom := 2; LBlk1.OldTo := 3; LBlk1.OldText := 'del1'#10'del2'; LBlk1.NewText := '';
  Check('ReviewText: pure deletion -> LocateReview finds red, green 0,0',
    LocateReview(LRaw, LBlk1, LRedFrom, LRedTo, LGreenFrom, LGreenTo) and
    (LRedFrom = 2) and (LRedTo = 3) and (LGreenFrom = 0) and (LGreenTo = 0));
  Check('ReviewText: pure deletion -> AcceptedText removes red',
    AcceptedText(LRaw, [LBlk1]) = 'a'#10'b'#10);

  // 13. Green with a blank first and a blank last line
  LRaw := 'old;'#10''#10'  mid;'#10''#10'after;'#10;
  LBlk1.OldFrom := 1; LBlk1.OldTo := 1; LBlk1.OldText := 'old;'; LBlk1.NewText := #10'  mid;'#10#10#10;
  Check('ReviewText: green with blank first and last line',
    LocateReview(LRaw, LBlk1, LRedFrom, LRedTo, LGreenFrom, LGreenTo) and
    (LRedFrom = 1) and (LRedTo = 1) and (LGreenFrom = 2) and (LGreenTo = 4) and
    (AcceptedText(LRaw, [LBlk1]) = #10'  mid;'#10#10'after;'#10));

  // 14. ExpandToLines: middle of a line
  Check('ExpandToLines: middle of a line',
    ExpandToLines('  Width := 100;', '100', '200', LFrom, LTo, LOldLines, LNewLines) and
    (LFrom = 1) and (LTo = 1) and
    (LOldLines = '  Width := 100;') and (LNewLines = '  Width := 200;'));

  // 15. ExpandToLines: partial at both ends over 2+ lines
  Check('ExpandToLines: partial at both ends over 2+ lines',
    ExpandToLines('  if A then'#10'    Foo(1);', 'A then'#10'    Foo', 'B then'#10'    Bar',
      LFrom, LTo, LOldLines, LNewLines) and
    (LFrom = 1) and (LTo = 2) and
    (LOldLines = '  if A then'#10'    Foo(1);') and
    (LNewLines = '  if B then'#10'    Bar(1);'));

  // 16. ExpandToLines: whole lines
  Check('ExpandToLines: whole lines',
    ExpandToLines('a'#10'b'#10'c'#10'd', 'b'#10'c', 'B'#10'C',
      LFrom, LTo, LOldLines, LNewLines) and
    (LFrom = 2) and (LTo = 3) and (LOldLines = 'b'#10'c') and (LNewLines = 'B'#10'C'));

  // 17. ExpandToLines: trailing newline in oldText does not drag next line
  Check('ExpandToLines: trailing newline does not drag next line',
    ExpandToLines('a'#10'b'#10'c', 'b'#10, 'B',
      LFrom, LTo, LOldLines, LNewLines) and
    (LFrom = 2) and (LTo = 2) and (LOldLines = 'b') and (LNewLines = 'B'));

  // 18. ExpandToLines: duplicate -> False
  Check('ExpandToLines: duplicate -> False',
    not ExpandToLines('x'#10'dup'#10'y'#10'dup', 'dup', 'z',
      LFrom, LTo, LOldLines, LNewLines));

  // 19. ExpandToLines: absent -> False
  Check('ExpandToLines: absent -> False',
    not ExpandToLines('x'#10'y', 'missing', 'z',
      LFrom, LTo, LOldLines, LNewLines));

  // 20. ExpandToLines: LF anchor in a CRLF buffer
  Check('ExpandToLines: LF anchor in CRLF buffer',
    ExpandToLines('a'#13#10'b'#13#10'c'#13#10, 'b'#10'c', 'B'#10'C',
      LFrom, LTo, LOldLines, LNewLines) and
    (LFrom = 2) and (LTo = 3) and (LOldLines = 'b'#10'c') and (LNewLines = 'B'#10'C'));

  // 21. ExpandToLines: first line
  Check('ExpandToLines: first line',
    ExpandToLines('first'#10'second', 'first', 'FIRST',
      LFrom, LTo, LOldLines, LNewLines) and
    (LFrom = 1) and (LTo = 1) and (LOldLines = 'first') and (LNewLines = 'FIRST'));

  // 22. ExpandToLines: last line without EOL
  Check('ExpandToLines: last line without EOL',
    ExpandToLines('first'#10'last', 'last', 'LAST',
      LFrom, LTo, LOldLines, LNewLines) and
    (LFrom = 2) and (LTo = 2) and (LOldLines = 'last') and (LNewLines = 'LAST'));

  // 23. ExpandToLines: empty newText for whole lines -> newLines empty
  Check('ExpandToLines: empty newText for whole lines -> newLines empty',
    ExpandToLines('a'#10'del'#10'b', 'del', '',
      LFrom, LTo, LOldLines, LNewLines) and
    (LFrom = 2) and (LTo = 2) and (LOldLines = 'del') and (LNewLines = ''));

  // 24. ExpandToLines: trimmed retry preserves buffer indentation without doubling
  Check('ExpandToLines: trimmed retry does not double indentation',
    ExpandToLines('  Foo;', #10'    Foo;'#10, #10'    Bar;'#10,
      LFrom, LTo, LOldLines, LNewLines) and
    (LFrom = 1) and (LTo = 1) and (LOldLines = '  Foo;') and (LNewLines = '  Bar;'));

  // 25. LocateGreen: stored position, shifted, not found, ambiguous, empty
  LRaw := 'g1'#10'g2'#10'sep'#10'g1'#10'g2'#10;
  Check('LocateGreen: stored position matches even when duplicated',
    LocateGreen(LRaw, 4, 5, 'g1'#10'g2', LFrom, LTo) and
    (LFrom = 4) and (LTo = 5));
  Check('LocateGreen: ambiguous when stored position wrong -> False',
    not LocateGreen(LRaw, 2, 3, 'g1'#10'g2', LFrom, LTo));
  Check('LocateGreen: shifted unique match',
    LocateGreen('top'#10'g1'#10'g2'#10, 1, 2, 'g1'#10'g2', LFrom, LTo) and
    (LFrom = 2) and (LTo = 3));
  Check('LocateGreen: absent -> False',
    not LocateGreen(LRaw, 1, 1, 'missing', LFrom, LTo));
  Check('LocateGreen: empty newText -> False',
    not LocateGreen(LRaw, 1, 1, '', LFrom, LTo));

  // 26. HasEmptyRoutineBody (C++)
  Check('HasEmptyRoutineBody C++: a quote inside a char literal opens no string',
    HasEmptyRoutineBody('{ a = ''"''; } void g() { }', True));
  Check('HasEmptyRoutineBody(C++): live stub with blank line',
    HasEmptyRoutineBody(
      'void __fastcall TForm1::Button1Click(TObject *Sender)'#13#10 +
      '{'#13#10 +
      #13#10 +
      '}', True));
  Check('HasEmptyRoutineBody(C++): {} on one line',
    HasEmptyRoutineBody('void f() {}', True));
  Check('HasEmptyRoutineBody(C++): non-empty body -> False',
    not HasEmptyRoutineBody('void f() { Close(); }', True));
  Check('HasEmptyRoutineBody(C++): comment-only body',
    HasEmptyRoutineBody('void f() { // todo'#10' /* nothing */ }', True));
  Check('HasEmptyRoutineBody(C++): braces inside string -> False',
    not HasEmptyRoutineBody('const char* s = "{}";', True));
  Check('HasEmptyRoutineBody(C++): braces inside char literal -> False',
    not HasEmptyRoutineBody('char a = ''{''; char b = ''}'';', True));
  Check('HasEmptyRoutineBody(C++): initialiser {} -> True (harmless)',
    HasEmptyRoutineBody('int a[] = {};', True));

  // 27. HasEmptyRoutineBody (Pascal)
  Check('HasEmptyRoutineBody(Pascal): stub',
    HasEmptyRoutineBody(
      'procedure TForm1.Button1Click(Sender: TObject);'#13#10 +
      'begin'#13#10 +
      #13#10 +
      'end;', False));
  Check('HasEmptyRoutineBody(Pascal): BEGIN/END upper case',
    HasEmptyRoutineBody('BEGIN END;', False));
  Check('HasEmptyRoutineBody(Pascal): begin Foo; end -> False',
    not HasEmptyRoutineBody('begin Foo; end;', False));
  Check('HasEmptyRoutineBody(Pascal): comment-only body',
    HasEmptyRoutineBody('begin // todo'#10' { brace } (* paren *) end;', False));
  Check('HasEmptyRoutineBody(Pascal): { } comment with real body -> False',
    not HasEmptyRoutineBody('procedure P; { } begin Foo; end;', False));
  Check('HasEmptyRoutineBody(Pascal): BeginUpdate/EndUpdate -> False',
    not HasEmptyRoutineBody('begin BeginUpdate; EndUpdate; end;', False));
  Check('HasEmptyRoutineBody(Pascal): text inside string -> False',
    not HasEmptyRoutineBody('S := ''begin end'';', False));
  Check('HasEmptyRoutineBody(Pascal): compiler directive counts as code -> False',
    not HasEmptyRoutineBody('begin {$IFDEF DEBUG} {$ENDIF} end;', False));
end;

procedure Test_BuildDiagnostics;
var
  LMsg: TMCPCompilerMessage;
  LLog: string;
  LMsgs: TArray<TMCPCompilerMessage>;
  LI: Integer;
begin
  Writeln('-- Aefos.MCP.BuildDiagnostics --');

  // 1. Real Delphi 13 C++Builder ld.lld linker line
  Check('C++ ld.lld linker line parses',
    TryParseDiagnosticLine(
      'C:\...\Bin\CodeGear.Cpp.Targets(4659,5): error : ld.lld: error: undefined symbol: TForm5::btnCancelarClick(System::TObject*) [C:\p\Project5.cbproj]',
      'C:\p', LMsg) and
    (LMsg.Path = 'C:\p\Project5.cbproj') and
    (LMsg.Line = 0) and (LMsg.Column = 0) and
    (LMsg.Severity = csError) and
    (LMsg.Text = 'undefined symbol: TForm5::btnCancelarClick(System::TObject*)'));

  // 2. Real Delphi 13 C++Builder ilink Error: Unresolved external line
  Check('C++ ilink Unresolved external line parses',
    TryParseDiagnosticLine(
      'C:\...\Bin\CodeGear.Cpp.Targets(4417,5): error : Error: Unresolved external ''__fastcall TForm5::btnCancelarClick(System::TObject *)'' referenced from C:\...\UNIT5.OBJ [C:\p\Project5.cbproj]',
      'C:\p', LMsg) and
    (LMsg.Path = 'C:\p\Project5.cbproj') and
    (LMsg.Line = 0) and (LMsg.Column = 0) and
    (LMsg.Severity = csError) and
    (LMsg.Text = 'Unresolved external ''__fastcall TForm5::btnCancelarClick(System::TObject *)'' referenced from C:\...\UNIT5.OBJ'));

  // 3. C++ compiler error with code
  Check('C++ compiler error F2110 parses',
    TryParseDiagnosticLine(
      'C:\inc\fmx.h(25,10): error F2110: ''System.hpp'' file not found [C:\p\X.cbproj]',
      'C:\p', LMsg) and
    (LMsg.Path = 'C:\inc\fmx.h') and
    (LMsg.Line = 25) and (LMsg.Column = 10) and
    (LMsg.Severity = csError) and
    (LMsg.Text = 'F2110: ''System.hpp'' file not found'));

  // 4. Delphi E2003 with column, relative path
  Check('Delphi E2003 with column resolves relative path',
    TryParseDiagnosticLine(
      'Unit1.pas(42,5): error E2003: Undeclared identifier: ''x'' [C:\p\Proj.dproj]',
      'C:\p', LMsg) and
    (LMsg.Path = 'C:\p\Unit1.pas') and
    (LMsg.Line = 42) and (LMsg.Column = 5) and
    (LMsg.Severity = csError) and
    (LMsg.Text = 'E2003: Undeclared identifier: ''x'''));

  // 5. Delphi W1010 without column
  Check('Delphi W1010 without column parses',
    TryParseDiagnosticLine(
      'C:\p\Unit1.pas(15): warning W1010: Method ''Foo'' hides virtual method',
      'C:\p', LMsg) and
    (LMsg.Path = 'C:\p\Unit1.pas') and
    (LMsg.Line = 15) and (LMsg.Column = 0) and
    (LMsg.Severity = csWarning) and
    (LMsg.Text = 'W1010: Method ''Foo'' hides virtual method'));

  // 6. Delphi F2063 fatal error without column
  Check('Delphi F2063 without column parses',
    TryParseDiagnosticLine(
      'Unit1.pas(8): fatal error F2063: Could not compile used unit ''Missing.pas''',
      'C:\p', LMsg) and
    (LMsg.Line = 8) and (LMsg.Column = 0) and
    (LMsg.Severity = csError) and
    (LMsg.Text = 'F2063: Could not compile used unit ''Missing.pas'''));

  // 7. Delphi H-hint with column
  Check('Delphi H2164 hint with column parses',
    TryParseDiagnosticLine(
      'Unit1.pas(18,3): hint H2164: Variable ''LUnused'' is declared but never used',
      'C:\p', LMsg) and
    (LMsg.Line = 18) and (LMsg.Column = 3) and
    (LMsg.Severity = csHint) and
    (LMsg.Text = 'H2164: Variable ''LUnused'' is declared but never used'));

  // 8. Duplicate removal across inline + msbuild summary
  LLog :=
    'C:\...\Bin\CodeGear.Cpp.Targets(4659,5): error : ld.lld: error: undefined symbol: Foo [C:\p\Project5.cbproj]'#13#10 +
    'Build FAILED.'#13#10 +
    'C:\...\Bin\CodeGear.Cpp.Targets(4659,5): error : ld.lld: error: undefined symbol: Foo [C:\p\Project5.cbproj]'#13#10;
  LMsgs := ParseBuildDiagnostics(LLog, 'C:\p', True);
  Check('Duplicate diagnostic lines are deduplicated', Length(LMsgs) = 1);

  // 9. Failed build with no structured diagnostic -> fallback entry (max 20 error lines)
  LLog := 'Build started.'#13#10;
  for LI := 1 to 25 do
    LLog := LLog + Format('linker error line %d', [LI]) + #13#10;
  LMsgs := ParseBuildDiagnostics(LLog, 'C:\p', True);
  Check('Failed build with no structured match returns 1 fallback entry',
    (Length(LMsgs) = 1) and (LMsgs[0].Severity = csError) and
    (Pos('linker error line 25', LMsgs[0].Text) > 0) and
    (Pos('linker error line 6', LMsgs[0].Text) > 0) and
    (Pos('linker error line 5', LMsgs[0].Text) = 0));

  // 9b. Failed build that only yielded a warning still reports the failure
  LLog := 'Unit1.pas(3): warning W1010: Method hides [C:\p\Proj.dproj]'#13#10 +
    'MSBUILD : error MSB1009: Project file does not exist.'#13#10;
  LMsgs := ParseBuildDiagnostics(LLog, 'C:\p', True);
  Check('Failed build with warnings only appends the failure entry',
    (Length(LMsgs) = 2) and (LMsgs[0].Severity = csWarning) and
    (LMsgs[1].Severity = csError) and (Pos('MSB1009', LMsgs[1].Text) > 0));

  // 10. Succeeded build with no diagnostic -> empty array
  LMsgs := ParseBuildDiagnostics('Build succeeded.', 'C:\p', False);
  Check('Succeeded build with no diagnostic returns empty array', Length(LMsgs) = 0);
end;

procedure Test_SelectSourceEditorIndex;
begin
  Writeln('-- Aefos.MCP.SourceLanguage.SelectSourceEditorIndex --');
  Check('Unit5.h selects Unit5.h over Unit5.cpp',
    SelectSourceEditorIndex('Unit5.h', ['C:\p\Unit5.cpp', 'C:\p\Unit5.h']) = 1);
  Check('Full path C:\p\Unit5.h selects Unit5.h',
    SelectSourceEditorIndex('C:\p\Unit5.h', ['C:\p\Unit5.cpp', 'C:\p\Unit5.h']) = 1);
  Check('Missing Unit5.h returns -1 instead of falling back to Unit5.cpp',
    SelectSourceEditorIndex('Unit5.h', ['C:\p\Unit5.cpp']) = -1);
  Check('Unit5.cpp selects Unit5.cpp even when Unit5.h is first',
    SelectSourceEditorIndex('Unit5.cpp', ['C:\p\Unit5.h', 'C:\p\Unit5.cpp']) = 1);
  Check('Bare Unit5 prefers .cpp over .h',
    SelectSourceEditorIndex('Unit5', ['C:\p\Unit5.h', 'C:\p\Unit5.cpp']) = 1);
  Check('Bare Unit1 selects Unit1.pas',
    SelectSourceEditorIndex('Unit1', ['C:\p\Unit1.pas']) = 0);
  Check('Dotted bare name Aefos.MCP.AuditLog selects Aefos.MCP.AuditLog.pas',
    SelectSourceEditorIndex('Aefos.MCP.AuditLog', ['C:\p\Aefos.MCP.AuditLog.pas']) = 0);
  Check('Full path of another folder does not match a same-named file',
    SelectSourceEditorIndex('C:\other\Unit5.h', ['C:\p\Unit5.h']) = -1);
  Check('Empty editor list returns -1',
    SelectSourceEditorIndex('Unit5.h', []) = -1);
end;

procedure Test_ReplaceInBufferEol;
var
  LBuf, LNew: string;
  LCount: Integer;
begin
  Writeln('-- Aefos.MCP.OTA.ContentWritePolicy.ReplaceInBuffer (EOL) --');

  // 1. LF anchor in CRLF buffer -> matches once and writes CRLF
  LBuf := 'line1'#13#10'line2'#13#10'line3'#13#10;
  Check('LF anchor in CRLF buffer matches once and writes CRLF',
    TContentWritePolicy.ReplaceInBuffer(LBuf, 'line1'#10'line2', 'A'#10'B', False, LNew, LCount) and
    (LCount = 1) and (LNew = 'A'#13#10'B'#13#10'line3'#13#10));

  // 2. CRLF anchor in LF buffer -> matches once and writes LF
  LBuf := 'line1'#10'line2'#10'line3'#10;
  Check('CRLF anchor in LF buffer matches once and writes LF',
    TContentWritePolicy.ReplaceInBuffer(LBuf, 'line1'#13#10'line2', 'A'#13#10'B', False, LNew, LCount) and
    (LCount = 1) and (LNew = 'A'#10'B'#10'line3'#10));

  // 3. Ambiguous LF anchor in CRLF buffer remains ambiguous
  LBuf := 'a'#13#10'b'#13#10'x'#13#10'a'#13#10'b'#13#10;
  Check('Ambiguous LF anchor in CRLF buffer reports count 2',
    TContentWritePolicy.ReplaceInBuffer(LBuf, 'a'#10'b', 'c', True, LNew, LCount) and
    (LCount = 2));

  // 3b. One-line anchor, multi-line LF replacement -> the buffer's CRLF
  Check('One-line anchor writes an LF replacement with the buffer CRLF',
    TContentWritePolicy.ReplaceInBuffer('a'#13#10'b'#13#10, 'a', 'x'#10'y', False, LNew, LCount) and
    (LCount = 1) and (LNew = 'x'#13#10'y'#13#10'b'#13#10));

  // 4. Mixed-EOL buffer tries raw text first
  LBuf := 'a'#13#10'b'#10'c'#13#10;
  Check('Mixed-EOL buffer matches raw text first verbatim',
    TContentWritePolicy.ReplaceInBuffer(LBuf, 'a'#13#10'b'#10'c', 'Z', False, LNew, LCount) and
    (LCount = 1) and (LNew = 'Z'#13#10));
end;

procedure Test_EditTrackerPriorHash;
var
  LTracker: IMCPEditTracker;
  LH1, LH2: string;
begin
  Writeln('-- Aefos.MCP.EditTracker (WasPriorHash) --');
  LTracker := TMCPEditTracker.Create;
  LH1 := TMCPEditTracker.HashContent('v1');
  LH2 := TMCPEditTracker.HashContent('v2');
  LTracker.&Record('C:\p\Unit1.pas', 'v1');
  LTracker.&Record('C:\p\Unit1.pas', 'v2');
  Check('Earlier hash is recognized by WasPriorHash',
    LTracker.WasPriorHash('C:/p/Unit1.pas', LH1));
  Check('Current hash is not in WasPriorHash',
    not LTracker.WasPriorHash('C:\p\Unit1.pas', LH2));
  Check('Unknown hash is not in WasPriorHash',
    not LTracker.WasPriorHash('C:\p\Unit1.pas', 'deadbeef'));
  LTracker.Forget('C:\p\Unit1.pas');
  Check('Forget clears prior hashes',
    not LTracker.WasPriorHash('C:\p\Unit1.pas', LH1));
end;

procedure Test_CppPhase3CodeTools;
var
  LH, LCpp, LNewH, LNewCpp, LMethod, LReason, LInc, LBody: string;
  LChanged: Boolean;
  LIncludes: TArray<string>;
  LSymbols: TArray<TCppSymbolRef>;
  LMembers: TArray<TCppMemberRef>;
begin
  Writeln('-- Aefos.MCP.CppSource (Phase 3 code tools) --');

  // Real C++Builder form unit fixture (CRLF, spaces, guard, __published,
  // private, public, __fastcall ctor, extern PACKAGE, forward decl, nested
  // class, second class, inline method, comments/strings with class/}/#include)
  LH :=
    '//---------------------------------------------------------------------------'#13#10 +
    '#ifndef Unit1H'#13#10 +
    '#define Unit1H'#13#10 +
    '#include <System.Classes.hpp>'#13#10 +
    '#include <Vcl.Controls.hpp>'#13#10 +
    '#include <Vcl.Forms.hpp>'#13#10 +
    '#ifdef USE_EXTRA'#13#10 +
    '#include "Extra.h"'#13#10 +
    '#endif'#13#10 +
    '// class TFake { }; #include "Fake.h"'#13#10 +
    'class TForm1;'#13#10 +
    'class TForm1 : public TForm'#13#10 +
    '{'#13#10 +
    '__published:'#13#10 +
    '    TButton *Button1;'#13#10 +
    '    void __fastcall Button1Click(TObject *Sender);'#13#10 +
    'private:'#13#10 +
    '    int FCount;'#13#10 +
    '    class TNested { public: int X; };'#13#10 +
    '    const char* FStr = "class } #include \"Nope.h\"";'#13#10 +
    'public:'#13#10 +
    '    __fastcall TForm1(TComponent* Owner);'#13#10 +
    '    int GetCount() const { return FCount; }'#13#10 +
    '    void DoWork(int A);'#13#10 +
    '    void DoWork(double A);'#13#10 +
    '};'#13#10 +
    'class THelper : public TObject'#13#10 +
    '{'#13#10 +
    'public:'#13#10 +
    '    void Assist();'#13#10 +
    '};'#13#10 +
    'extern PACKAGE TForm1 *Form1;'#13#10 +
    '#endif'#13#10;

  LCpp :=
    '//---------------------------------------------------------------------------'#13#10 +
    '#include <vcl.h>'#13#10 +
    '#pragma hdrstop'#13#10 +
    '#include "Unit1.h"'#13#10 +
    '#pragma package(smart_init)'#13#10 +
    '#pragma resource "*.dfm"'#13#10 +
    'TForm1 *Form1;'#13#10 +
    '__fastcall TForm1::TForm1(TComponent* Owner) : TForm(Owner)'#13#10 +
    '{'#13#10 +
    '}'#13#10 +
    'void __fastcall TForm1::Button1Click(TObject *Sender)'#13#10 +
    '{'#13#10 +
    '    FCount++;'#13#10 +
    '}'#13#10;

  // 1. InsertMethod default public:, drops virtual/override/default args, keeps __fastcall & const
  Check('InsertMethod C++: virtual/override/default arg in public:',
    PlanCppMethodInsertion(LH, LCpp, 'TForm1',
      'virtual void __fastcall RefreshView(int Mode = 0) const override',
      'FCount = Mode;', LNewH, LNewCpp, LMethod, LReason) and
    (LMethod = 'RefreshView') and
    (Pos('    virtual void __fastcall RefreshView(int Mode = 0) const override;'#13#10'};', LNewH) > 0) and
    (Pos('void __fastcall TForm1::RefreshView(int Mode) const'#13#10'{'#13#10'    FCount = Mode;'#13#10'}', LNewCpp) > 0));

  // 2. InsertMethod into missing protected: section creates it before '}'
  Check('InsertMethod C++: creates missing protected: section',
    PlanCppMethodInsertion(LH, LCpp, 'TForm1',
      'protected: static int Compute(int X)', 'return X + 1;',
      LNewH, LNewCpp, LMethod, LReason) and
    (Pos('protected:'#13#10'    static int Compute(int X);'#13#10'};', LNewH) > 0) and
    (Pos('int TForm1::Compute(int X)'#13#10'{'#13#10'    return X + 1;'#13#10'}', LNewCpp) > 0));

  // 3. InsertMethod into private: lands at end of private:, never __published:
  Check('InsertMethod C++: private: lands before public:',
    PlanCppMethodInsertion(LH, LCpp, 'TForm1',
      'private: void Reset()', 'FCount = 0;',
      LNewH, LNewCpp, LMethod, LReason) and
    (Pos('    void Reset();'#13#10'public:', LNewH) > 0));

  // 4. InsertMethod rejects __published:
  Check('InsertMethod C++: __published: rejected as malformed-signature',
    (not PlanCppMethodInsertion(LH, LCpp, 'TForm1',
      '__published: void Bad()', '', LNewH, LNewCpp, LMethod, LReason)) and
    (LReason = 'malformed-signature'));

  // 5. Overloads allowed, duplicate param types rejected
  Check('InsertMethod C++: overload with different param type allowed',
    PlanCppMethodInsertion(LH, LCpp, 'TForm1',
      'void DoWork(const UnicodeString& S)', '', LNewH, LNewCpp, LMethod, LReason));
  Check('InsertMethod C++: duplicate param types rejected as method-exists',
    (not PlanCppMethodInsertion(LH, LCpp, 'TForm1',
      'void DoWork(int OtherName)', '', LNewH, LNewCpp, LMethod, LReason)) and
    (LReason = 'method-exists'));

  // 6. Nested class / forward decl / missing class -> class-not-found
  Check('InsertMethod C++: nested class ignored -> class-not-found',
    (not PlanCppMethodInsertion(LH, LCpp, 'TNested',
      'void Foo()', '', LNewH, LNewCpp, LMethod, LReason)) and
    (LReason = 'class-not-found'));
  Check('InsertMethod C++: unknown class -> class-not-found',
    (not PlanCppMethodInsertion(LH, LCpp, 'TNoSuchClass',
      'void Foo()', '', LNewH, LNewCpp, LMethod, LReason)) and
    (LReason = 'class-not-found'));

  // 7. Unbalanced source & malformed signature
  Check('InsertMethod C++: unbalanced header -> unbalanced-source',
    (not PlanCppMethodInsertion(LH + '{', LCpp, 'TForm1',
      'void Foo()', '', LNewH, LNewCpp, LMethod, LReason)) and
    (LReason = 'unbalanced-source'));
  Check('InsertMethod C++: missing parens -> malformed-signature',
    (not PlanCppMethodInsertion(LH, LCpp, 'TForm1',
      'void Foo', '', LNewH, LNewCpp, LMethod, LReason)) and
    (LReason = 'malformed-signature'));

  // 8. LF + tab-indented files preserve LF and tabs
  Check('InsertMethod C++: LF + tab indentation preserved',
    PlanCppMethodInsertion(
      'class TTab {'#10'public:'#10#9'void A();'#10'};'#10,
      'void TTab::A()'#10'{'#10#9'int x = 1;'#10'}'#10,
      'TTab', 'void B()', 'return;', LNewH, LNewCpp, LMethod, LReason) and
    (Pos(#13, LNewH) = 0) and (Pos(#13, LNewCpp) = 0) and
    (Pos(#9'void B();'#10'};', LNewH) > 0) and
    (Pos('void TTab::B()'#10'{'#10#9'return;'#10'}', LNewCpp) > 0));

  // 9. Uses / #include tools
  LIncludes := ParseCppIncludes(LH);
  Check('ParseCppIncludes: skips comment/string includes, strips <> and ""',
    (Length(LIncludes) = 4) and
    (LIncludes[0] = 'System.Classes.hpp') and
    (LIncludes[3] = 'Extra.h'));

  Check('FormatCppInclude: keeps <> and "" when given',
    (FormatCppInclude('<vector>', ['C:\p\Foo.cpp']) = '<vector>') and
    (FormatCppInclude('"Custom.h"', ['C:\p\Foo.cpp']) = '"Custom.h"'));
  Check('FormatCppInclude: project unit -> "Foo.h", dotted RTL -> <System.JSON.hpp>',
    (FormatCppInclude('Foo', ['C:\p\Foo.cpp']) = '"Foo.h"') and
    (FormatCppInclude('System.JSON', ['C:\p\Foo.cpp']) = '<System.JSON.hpp>'));

  // AddToUses .cpp: after last #include after #pragma hdrstop
  LInc := FormatCppInclude('System.JSON', ['C:\p\Unit1.cpp']);
  Check('PlanCppAddInclude .cpp: inserts after #include after hdrstop',
    PlanCppAddInclude(LCpp, LInc, False, LNewCpp, LChanged) and LChanged and
    (Pos('#include "Unit1.h"'#13#10'#include <System.JSON.hpp>'#13#10, LNewCpp) > 0));
  // Already present in either form -> changed=false
  Check('PlanCppAddInclude: already present in <> or "" -> changed=false',
    PlanCppAddInclude(LCpp, '<Unit1.h>', False, LNewCpp, LChanged) and (not LChanged));

  // AddToUses .h: inside guard, NEVER inside #ifdef USE_EXTRA opened after guard
  Check('PlanCppAddInclude .h: inside guard, before #ifdef block',
    PlanCppAddInclude(LH, '<Vcl.Dialogs.hpp>', True, LNewH, LChanged) and LChanged and
    (Pos('#include <Vcl.Forms.hpp>'#13#10'#include <Vcl.Dialogs.hpp>'#13#10'#ifdef USE_EXTRA', LNewH) > 0));

  // RemoveFromUses: required-include check and whole-line removal
  Check('IsCppRequiredInclude: unit header, vcl.h, fmx.h are required',
    IsCppRequiredInclude('C:\p\Unit1.cpp', '"Unit1.h"') and
    IsCppRequiredInclude('C:\p\Unit1.cpp', '<vcl.h>') and
    IsCppRequiredInclude('C:\p\Unit1.cpp', 'fmx.h') and
    not IsCppRequiredInclude('C:\p\Unit1.cpp', 'Extra.h'));
  Check('PlanCppRemoveInclude: removes whole line only',
    PlanCppRemoveInclude(LH, 'Extra.h', LNewH, LChanged) and LChanged and
    (Pos('Extra.h', LNewH) = 0) and
    (Pos('#ifdef USE_EXTRA'#13#10'#endif', LNewH) > 0));

  // 10. Read tools: symbols, class members (with overloads), method body, inheritance
  LSymbols := FindCppSymbolsInUnit(LH);
  Check('FindCppSymbolsInUnit: finds TForm1, THelper, Form1',
    (Length(LSymbols) >= 3) and
    (LSymbols[0].Name = 'TForm1') and (LSymbols[0].Kind = 'class') and
    (LSymbols[1].Name = 'THelper') and (LSymbols[1].Kind = 'class'));

  LMembers := FindCppClassMembers(LH, 'TForm1');
  Check('FindCppClassMembers: finds published/private/public, inline method, and both overloads in order',
    (Length(LMembers) >= 8) and
    (LMembers[0].Name = 'Button1') and (LMembers[0].Visibility = 'published') and
    (LMembers[2].Name = 'FCount') and (LMembers[2].Visibility = 'private') and
    (LMembers[6].Name = 'GetCount') and (LMembers[6].Kind = 'method') and
    (LMembers[7].Name = 'DoWork') and (LMembers[8].Name = 'DoWork'));

  LBody := FindCppMethodBody(LCpp, 'TForm1::Button1Click');
  Check('FindCppMethodBody: extracts Class::Method body from .cpp',
    LBody = 'FCount++;');

  Check('FindCppParentClassName: extracts base class from : public TForm',
    (FindCppParentClassName(LH, 'TForm1') = 'TForm') and
    (FindCppParentClassName(LH, 'THelper') = 'TObject'));
end;

// Audit of phase 3: ordinary C++Builder code the first round got wrong.
procedure Test_CppPhase3Audit;
const
  CTplCpp = '//---------------------------------------------------------------------------'#13#10 +
    #13#10'#include <vcl.h>'#13#10'#pragma hdrstop'#13#10#13#10'#include "Unit1.h"'#13#10 +
    '//---------------------------------------------------------------------------'#13#10 +
    '#pragma package(smart_init)'#13#10'#pragma resource "*.dfm"'#13#10'TForm1 *Form1;'#13#10 +
    '//---------------------------------------------------------------------------'#13#10 +
    '__fastcall TForm1::TForm1(TComponent* Owner)'#13#10#9': TForm(Owner), FCount(0)'#13#10'{'#13#10#9'FCount = 1;'#13#10'}'#13#10 +
    '//---------------------------------------------------------------------------'#13#10;
  CTplH = '//---------------------------------------------------------------------------'#13#10#13#10 +
    '#ifndef Unit1H'#13#10'#define Unit1H'#13#10 +
    '//---------------------------------------------------------------------------'#13#10 +
    '#include <System.Classes.hpp>'#13#10'//----'#13#10'class TForm1 : public TForm'#13#10'{'#13#10 +
    '__published:'#9'// IDE-managed Components'#13#10#9'TButton *Button1;'#13#10 +
    'private:'#9'// User declarations'#13#10 +
    'public:'#9#9'// User declarations'#13#10#9'__fastcall TForm1(TComponent* Owner);'#13#10'};'#13#10 +
    '//---'#13#10'extern PACKAGE TForm1 *Form1;'#13#10'//---'#13#10'#endif'#13#10;
  CDirty = 'class TA'#13#10'{'#13#10'  private:'#13#10'    int A, B;'#13#10'    int FArr[10];'#13#10'    int FInit = 5;'#13#10 +
    '    typedef int TNumber;'#13#10'    friend class TB;'#13#10'    __property int Items[int I] = {read=GetItem};'#13#10 +
    '    int Get() { return 1; }'#13#10'    // keep me'#13#10'  public:'#13#10'    void Z();'#13#10'#ifdef EXTRA'#13#10'    void Y();'#13#10'#endif'#13#10'};'#13#10;
var
  LH, LC, LH2, LC2, LM, LR, LNames: string;
  LChanged: Boolean;
  LMembers: TArray<TCppMemberRef>;
  LSyms: TArray<TCppSymbolRef>;
  LInc: TArray<string>;
  I: Integer;
  LOk: Boolean;
begin
  Writeln('-- Aefos.MCP.CppSource (phase 3 audit) --');
  LOk := PlanCppMethodInsertion(CTplH, CTplCpp, 'TForm1', 'private: void __fastcall Foo(int A)', 'A++;', LH, LC, LM, LR);
  Check('audit insert: empty private section of the IDE template', LOk and
    (Pos('private:'#9'// User declarations'#13#10#9'void __fastcall Foo(int A);'#13#10'public:', LH) > 0));
  Check('audit insert: after a constructor with two initialisers', LOk and
    (Pos('void __fastcall TForm1::Foo', LC) > Pos('FCount = 1;', LC)) and (Pos('FCount = 1;'#13#10'}'#13#10#13#10'void', LC) > 0));
  LOk := PlanCppMethodInsertion(CTplH, CTplCpp, 'TForm1', 'void __fastcall TForm1::Foo()', '', LH, LC, LM, LR);
  Check('audit insert: a signature already qualified with the class', LOk and
    (Pos(#9'void __fastcall Foo();', LH) > 0) and (Pos('void __fastcall TForm1::Foo()', LC) > 0) and (Pos('TForm1:: ', LC) = 0));
  LOk := PlanCppMethodInsertion(CTplH, CTplCpp, 'TForm1', 'explicit TForm1(int A)', '', LH, LC, LM, LR);
  Check('audit insert: static and virtual stay out of the definition',
    PlanCppMethodInsertion(CTplH, CTplCpp, 'TForm1', 'static int Sum(int A)', '', LH2, LC2, LM, LR) and (Pos('static', LC2) = 0) and
    PlanCppMethodInsertion(CTplH, CTplCpp, 'TForm1', 'virtual int Sum(int A)', '', LH2, LC2, LM, LR) and (Pos('virtual', LC2) = 0));
  Check('audit insert: explicit stays out of the definition', LOk and (Pos('explicit', LC) = 0) and (Pos('explicit TForm1(int A);', LH) > 0));
  Check('audit insert: = default, = delete and a body in the signature are malformed',
    (not PlanCppMethodInsertion(CTplH, CTplCpp, 'TForm1', 'TForm1() = default', '', LH, LC, LM, LR)) and (LR = 'malformed-signature') and
    (not PlanCppMethodInsertion(CTplH, CTplCpp, 'TForm1', 'void Foo() { int a; }', '', LH, LC, LM, LR)) and (LR = 'malformed-signature'));
  LOk := PlanCppMethodInsertion(CTplH, CTplCpp, 'TForm1', 'int Get() const', 'return 1;', LH, LC, LM, LR) and
    PlanCppMethodInsertion(LH, LC, 'TForm1', 'int Get()', 'return 1;', LH2, LC2, LM, LR);
  Check('audit insert: a const and a non-const overload may coexist', LOk);
  LOk := PlanCppMethodInsertion(CDirty, '', 'TA', 'void New1()', '', LH, LC, LM, LR);
  Check('audit insert: never inside an #ifdef of the section', LOk and (Pos('#endif'#13#10'    void New1();'#13#10'};', LH) > 0));
  LOk := PlanCppMethodInsertion(CDirty, '', 'TA', 'private: void New2()', '', LH, LC, LM, LR);
  Check('audit insert: after an inline method, on a line of its own', LOk and
    (Pos('{ return 1; }'#13#10'    void New2();'#13#10'    // keep me'#13#10'  public:', LH) > 0));

  LOk := PlanCppAddInclude(CTplCpp, '<vector>', False, LC, LChanged);
  Check('audit include: .cpp of the IDE template', LOk and LChanged and (Pos('#include "Unit1.h"'#13#10'#include <vector>'#13#10, LC) > 0));
  LOk := PlanCppAddInclude(CTplH, '<vector>', True, LH, LChanged);
  Check('audit include: .h of the IDE template', LOk and LChanged and (Pos('#include <System.Classes.hpp>'#13#10'#include <vector>'#13#10, LH) > 0));
  LOk := PlanCppAddInclude('#include "a.h"'#13#10'#ifdef X'#13#10'#include "b.h"'#13#10'#endif'#13#10'int x;'#13#10, '<vector>', False, LC, LChanged);
  Check('audit include: .cpp without hdrstop, never inside #ifdef', LOk and (Pos('"a.h"'#13#10'#include <vector>'#13#10'#ifdef', LC) > 0));
  LOk := PlanCppAddInclude('#include <vcl.h>'#13#10'#ifdef __BORLANDC__'#13#10'#pragma hdrstop'#13#10'#endif'#13#10'int x;'#13#10, '<vector>', False, LC, LChanged);
  Check('audit include: hdrstop inside an #ifdef', LOk and (Pos('#endif'#13#10'#include <vector>'#13#10'int x;', LC) > 0));
  LOk := PlanCppAddInclude('#include "a.h"', '<vector>', False, LC, LChanged);
  Check('audit include: last line without an EOL', LOk and (Pos('"a.h"#', LC) = 0) and (Pos('#include <vector>', LC) > 0));
  Check('audit include: a dotted project unit, and a Pascal unit of the project',
    (FormatCppInclude('My.Data', ['C:\p\My.Data.cpp']) = '"My.Data.h"') and (FormatCppInclude('Calc', ['C:\p\Calc.pas']) = '"Calc.hpp"'));
  LOk := PlanCppRemoveInclude('#include <System.JSON.hpp>'#13#10'#include "Foo.h"'#13#10, 'System.JSON', LC, LChanged) and LChanged and
    PlanCppRemoveInclude(LC, 'Foo', LC2, LChanged) and LChanged;
  Check('audit include: removed by the name it was added with', LOk and (LC2 = ''));
  Check('audit include: own unit by bare name is required', IsCppRequiredInclude('C:\p\Unit1.cpp', 'Unit1') and
    IsCppRequiredInclude('C:\p\Unit1.cpp', 'vcl'));
  LInc := ParseCppIncludes(CTplCpp);
  Check('audit include: list of the IDE template', (Length(LInc) = 2) and (LInc[0] = 'vcl.h') and (LInc[1] = 'Unit1.h'));

  LMembers := FindCppClassMembers(CDirty, 'TA');
  LNames := '';
  for I := 0 to High(LMembers) do
    LNames := LNames + LMembers[I].Kind[1] + ':' + LMembers[I].Name + ' ';
  Check('audit members: lists, arrays, initialisers, typedef, friend, property [' + LNames + ']',
    LNames = 'f:A f:B f:FArr f:FInit t:TNumber p:Items m:Get m:Z m:Y ');
  LSyms := FindCppSymbolsInUnit(CTplCpp);
  LNames := '';
  for I := 0 to High(LSyms) do
    LNames := LNames + LSyms[I].Name + '@' + IntToStr(LSyms[I].Line) + ' ';
  Check('audit symbols: names and lines of the IDE template [' + LNames + ']', LNames = 'Form1@10 TForm1::TForm1@12 ');
  Check('audit body: constructor with two initialisers', FindCppMethodBody(CTplCpp, 'TForm1::TForm1') = 'FCount = 1;');
  Check('audit body: destructor, and the Class.Method spelling',
    (FindCppMethodBody('TA::~TA()'#10'{'#10' x();'#10'}'#10, 'TA::~TA') = 'x();') and
    (FindCppMethodBody('void TA::Go()'#10'{'#10' x();'#10'}'#10, 'TA.Go') = 'x();'));
end;

begin
  try
    Writeln('=== Aefos pure-logic headless tests ===');
    Test_SourceLanguage;
    Test_CppSource;
    Test_ComponentRefResolution;
    Test_ConsentKinds;
    Test_CliHarness;
    Test_VisualSession;
    Test_FormChanges;
    Test_ToolCallLine;
    Test_MCPServerToolObserver;
    Test_ConfigUnknownKeysSurvive;
    Test_TerminalCellScalar;
    Test_DfmEnumerateAll;
    Test_CodexSessionScrape;
    Test_VisualToolMap;
    Test_VisualReporter;
    Test_VisualTimeline;
    Test_ConsentDocument;
    Test_SharedConfigTwoWriters;
    Test_VisualTurnEnd;
    Test_PanelCss;
    Test_SessionExecutorLabel;
    Test_VisualBroadcast;
    Test_InlineCompletion;
    Test_AIFlowSharedConfigStore;
    Test_AIFlowAtomicWrite;
    Test_AIFlowRegistryMigration;
    Test_McpRecordFactories;
    Test_TestSummaryContract;
    Test_McpRewrite;
    Test_AddonEvergreen;
    Test_AddonTemplatesArtifact;
    Test_NextPrompts;
    Test_SaveGuardPhrasing;
    Test_IntentGuard;
    Test_UsesPolicy;
    Test_ChangedSpan;
    Test_V2DanglingHandler;
    Test_PasDfmDesyncGuard;
    Test_CodeBuildsUiGuard;
    Test_Utf8SafeLen;
    Test_IsInterpreter;
    Test_ModelFallbackPolicy;
    Test_CodexModelsCache;
    Test_CodexModelsAndEffort;
    Test_ExecutorDownloads;
    Test_OllamaCore;
    Test_OllamaUtf8Decoder;
    Test_OllamaDispatcher;
    Test_OllamaExecutorKind;
    Test_SessionContinuityEveryExecutor;
    Test_AgentCliArgs;
    Test_AgentCliSession;
    Test_AgentMcpCore;
    Test_OllamaToolCore;
    Test_AgentLoop;
    Test_DebugPolicy;
    Test_DebugLocals;
    Test_UnifiedDiff;
    Test_DecodeSourceBytes;
    Test_BuiltInCommands;
    Test_CliFailureHints;
    Test_SessionSaveGuard;
    Test_AgentCatalog;
    Test_AgentCompaction;
    Test_AgentOrientation;
    Test_AgentHarnessLoop;
    Test_AgentAttachments;
    Test_McpServerMerge;
    Test_MergeAddonServersIntoDoc;
    Test_DesktopGuardClassify;
    Test_DesktopGuardGlob;
    Test_DesktopGuardDecide;
    Test_DesktopGuardRead;
    Test_DesktopGuardCapture;
    Test_DesktopConsentKeyDecision;
    Test_DesktopReadShape;
    Test_DesktopAudit;
    Test_EditTracker;
    Test_ReviewText;
    Test_BuildDiagnostics;
    Test_SelectSourceEditorIndex;
    Test_ReplaceInBufferEol;
    Test_EditTrackerPriorHash;
    Test_CppPhase3CodeTools;
    Test_CppPhase3Audit;
    RunSkillsCatalogueTests(Check);
    RunCppProjectUnitsTests(Check);
    RunCppNewProjectTests(Check);
    RunCppLiveFixesTests(Check);
    RunBuildBackgroundTests(Check);
    RunReadOnlyToolsTests(Check);
    Writeln('');
    Writeln(Format('=== %d passed, %d failed ===', [GPass, GFail]));
    if GFail > 0 then
      Halt(1);
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ', E.ClassName, ': ', E.Message);
      Halt(2);
    end;
  end;
end.
