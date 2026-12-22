program Aefos.PureLogic.Fpc.Tests;
{$mode delphiunicode}
{$APPTYPE CONSOLE}

{
  FPC-side seed of the pure-logic suite (Aefos -> Lazarus port, Milestone 1 /
  Phase B, Gate 2). A plain console EXE, built by scripts\build-fpc.ps1 under
  FPC 3.2.2. This is NOT a port of the 660-assertion Delphi suite — it exercises
  the compat shims and a representative slice of the swept RTL-only core to prove
  they run (not just compile) under FPC:

    - SHA-256 known-answer vectors (Aefos.Compat.Sha256).
    - JSON shim round-trip: build -> ToJSON, parse -> read/enumerate, malformed
      -> nil (Aefos.Compat.Json over fpjson).
    - PasParser smoke: tokenize a snippet and find a class method.
    - IntentGuard / FlowGuide pure decisions (RTL-only, identical logic to Delphi).
    - The shared models.json store (Aefos.Executor.Models) + the shim members it
      newly depends on: TJSONObject.RemovePair, TFile.WriteAllText and
      TPath.GetHomePath. The store's pure surface is asserted against the SAME
      expected values the Delphi suite pins, which is what proves the two IDEs
      cannot drift apart over the user's models.

  Exit code: 0 = all passed, 1 = a failure (same contract as the Delphi suite).
}

uses
  SysUtils,
  Aefos.Compat.Sha256,
  Aefos.Compat.Json,
  Aefos.Compat.IO,
  Aefos.MCP.PasParser,
  Aefos.MCP.IntentGuard,
  Aefos.MCP.ReadOnlyTools,
  Aefos.MCP.FlowGuide,
  Aefos.Provider.Types,
  Aefos.Executor.Models;

var
  GPass: Integer = 0;
  GFail: Integer = 0;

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

procedure Test_Sha256;
begin
  Writeln('-- Aefos.Compat.Sha256 (FIPS 180-4 known-answer vectors) --');
  Check('empty string vector',
    TAefosSha256.HexDigest('') =
    'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
  Check('"abc" vector',
    TAefosSha256.HexDigest('abc') =
    'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  Check('quick-brown-fox vector',
    TAefosSha256.HexDigest('The quick brown fox jumps over the lazy dog') =
    'd7a8fbb307d7809469ca9abcb0082e4f8d5651e46d3cdb762d02d0bf37c9e592');
  Check('digest is lowercase 64 hex chars',
    Length(TAefosSha256.HexDigest('x')) = 64);
end;

procedure Test_JsonRoundTrip;
var
  LObj: TJSONObject;
  LArr: TJSONArray;
  LParsed, LVal: TJSONValue;
  LJson: string;
  LPair: TJSONPair;
  LPairCount: Integer;
begin
  Writeln('-- Aefos.Compat.Json (build / parse / read / enumerate) --');

  // Build -> ToJSON.
  LObj := TJSONObject.Create;
  LObj.AddPair('name', 'aefos');
  LObj.AddPair('count', TJSONNumber.Create(Int64(3)));
  LArr := TJSONArray.Create;
  LArr.Add('x');
  LArr.AddElement(TJSONString.Create('y'));
  LObj.AddPair('items', LArr);
  LJson := LObj.ToJSON;
  Check('built JSON carries the string pair', Pos('"aefos"', LJson) > 0);
  Check('built JSON carries the numeric pair', Pos('3', LJson) > 0);
  Check('built JSON carries both array elements',
    (Pos('"x"', LJson) > 0) and (Pos('"y"', LJson) > 0));
  LObj.Free;

  // Parse -> read.
  LParsed := TJSONObject.ParseJSONValue('{"a":"1","b":["p","q"]}');
  Check('parsed root is an object', LParsed is TJSONObject);
  LVal := TJSONObject(LParsed).GetValue('a');
  Check('string field reads back', (LVal is TJSONString) and (LVal.Value = '1'));
  LVal := TJSONObject(LParsed).GetValue('b');
  Check('array field reads back', LVal is TJSONArray);
  Check('array has two items', TJSONArray(LVal).Count = 2);
  Check('array item 0 value', TJSONArray(LVal).Items[0].Value = 'p');
  Check('missing key returns nil', TJSONObject(LParsed).GetValue('zzz') = nil);
  LParsed.Free;

  // Enumerate object pairs.
  LParsed := TJSONObject.ParseJSONValue('{"one":1,"two":2,"three":3}');
  LPairCount := 0;
  for LPair in TJSONObject(LParsed) do
  begin
    Inc(LPairCount);
    Check('pair name non-empty', LPair.JsonString.Value <> '');
  end;
  Check('enumerated all three pairs', LPairCount = 3);
  LParsed.Free;

  // Malformed -> nil (never raises).
  Check('malformed input parses to nil',
    TJSONObject.ParseJSONValue('not json {') = nil);
end;

procedure Test_PasParserSmoke;
const
  CSource =
    'unit Demo;'#13#10 +
    'interface'#13#10 +
    'type'#13#10 +
    '  TWidget = class'#13#10 +
    '    procedure Refresh;'#13#10 +
    '    function Caption: string;'#13#10 +
    '  end;'#13#10 +
    'implementation'#13#10 +
    'procedure TWidget.Refresh;'#13#10 +
    'begin'#13#10 +
    'end;'#13#10 +
    'end.'#13#10;
var
  LTokens: TArray<TPasToken>;
  LMembers: TArray<TPasMemberRef>;
  LIndex: Integer;
  LFoundRefresh, LFoundCaption: Boolean;
  LBody: string;
begin
  Writeln('-- Aefos.MCP.PasParser (tokenize + find members/body) --');
  LTokens := TPasParser.Tokenize(CSource);
  Check('tokenizer produced tokens', Length(LTokens) > 0);

  LMembers := TPasParser.FindClassMembers(LTokens, 'TWidget');
  LFoundRefresh := False;
  LFoundCaption := False;
  for LIndex := 0 to High(LMembers) do
  begin
    if LMembers[LIndex].Name = 'Refresh' then
      LFoundRefresh := True;
    if LMembers[LIndex].Name = 'Caption' then
      LFoundCaption := True;
  end;
  Check('finds the Refresh method', LFoundRefresh);
  Check('finds the Caption method', LFoundCaption);

  LBody := TPasParser.FindMethodBody(CSource, LTokens, 'Refresh');
  Check('resolves the Refresh method body', Pos('begin', LBody) > 0);
end;

procedure Test_IntentAndFlow;
begin
  Writeln('-- IntentGuard / FlowGuide pure decisions (same logic as Delphi) --');
  Check('code cmd in Design rejected',
    TIntentGuard.WrongViewReason(tiCode, tiDesign) = 'wrong-view-design');
  Check('design cmd in Code rejected',
    TIntentGuard.WrongViewReason(tiDesign, tiCode) = 'wrong-view-code');
  Check('matching view allowed',
    TIntentGuard.WrongViewReason(tiCode, tiCode) = '');
  Check('AddComponent with no intent is flagged',
    TIntentGuard.MutatingNameNeedsIntent('AddComponent', tiNeutral) = True);
  Check('read name never flagged',
    TIntentGuard.MutatingNameNeedsIntent('GetActiveProject', tiNeutral) = False);

  Check('AddComponent next-prompt suggests AddEventHandler',
    Pos('AddEventHandler', TFlowGuide.NextPromptFor('AddComponent')) > 0);
  Check('unknown tool yields empty next-prompt',
    TFlowGuide.NextPromptFor('GetActiveProject') = '');
  Check('extracts a wired event from a .dfm',
    Length(TFlowGuide.ExtractWiredEvents(
      'object F: TF'#13#10'  OnClick = FClick'#13#10'end'#13#10)) = 1);
end;

// The three shim members Aefos.Executor.Models newly leans on. They are the only
// NEW FPC code paths this port slice adds under the store, so they get run — not
// just compiled — before the store is trusted with the user's real models.json.
procedure Test_IoAndJsonShimAdditions;
var
  LDir, LPath, LRead: string;
  LRoot: TJSONObject;
  LBytes: TBytes;
begin
  Writeln('-- Compat shim additions (TPath.GetHomePath / TFile.WriteAllText / RemovePair) --');

  // GetHomePath must be %APPDATA% (System.IOUtils' WINDOWS semantics), because
  // that is the anchor of every shared Aefos root.
  Check('GetHomePath is %APPDATA%',
    TPath.GetHomePath = GetEnvironmentVariable('APPDATA'));
  Check('GetHomePath is non-empty', TPath.GetHomePath <> '');

  LDir := TPath.Combine(TPath.GetTempPath, 'aefos-fpc-shim-probe');
  TDirectory.CreateDirectory(LDir);
  LPath := TPath.Combine(LDir, 'probe.json');
  try
    // WriteAllText must emit the UTF-8 BOM (System.IOUtils parity) and
    // ReadAllText must strip it again — that BOM is what makes a file written
    // here byte-compatible with one the Delphi plugin wrote.
    TFile.WriteAllText(LPath, '{"a":"b"}', TEncoding.UTF8);
    LBytes := TFile.ReadAllBytes(LPath);
    Check('WriteAllText emits the UTF-8 BOM',
      (Length(LBytes) > 3) and (LBytes[0] = $EF) and (LBytes[1] = $BB) and
      (LBytes[2] = $BF));
    LRead := TFile.ReadAllText(LPath, TEncoding.UTF8);
    Check('ReadAllText strips it back off', LRead = '{"a":"b"}');
    // Overwrite must truncate, not append a second BOM.
    TFile.WriteAllText(LPath, '{"a":"c"}', TEncoding.UTF8);
    Check('WriteAllText truncates on overwrite',
      TFile.ReadAllText(LPath, TEncoding.UTF8) = '{"a":"c"}');
  finally
    TDirectory.Delete(LDir, True);
  end;

  // RemovePair: detaches and hands ownership over; nil on a miss (so the
  // shipped `RemovePair(k).Free` idiom is a no-op); the rest of the tree lives.
  LRoot := TJSONObject(TJSONObject.ParseJSONValue('{"x":"1","y":"2"}'));
  try
    Check('RemovePair on a missing member is nil', LRoot.RemovePair('zz') = nil);
    LRoot.RemovePair('x').Free;
    Check('RemovePair detached the member', LRoot.GetValue('x') = nil);
    Check('RemovePair left the siblings intact',
      (LRoot.GetValue('y') <> nil) and (LRoot.GetValue('y').Value = '2'));
    Check('RemovePair dropped the count', LRoot.Count = 1);
    // Re-adding the same name after a remove is the store's update idiom.
    LRoot.AddPair('x', '9');
    Check('re-added member reads back', LRoot.GetValue('x').Value = '9');
  finally
    LRoot.Free;   // must not double-free the detached pair
  end;
end;

// The store's PURE surface, pinned to the SAME values the Delphi suite pins.
// Both suites asserting one set of expectations is the mechanism that keeps the
// two IDEs from drifting apart over models.json.
procedure Test_ExecutorModelStore;
var
  LSeed: TArray<string>;
begin
  Writeln('-- Aefos.Executor.Models (shared models.json store, pure surface) --');

  // The kind keys ARE the models.json member names: a change orphans every
  // existing user's saved list.
  Check('kind key: claude', TExecutorModelStore.ExecutorKindKey(ekClaude) = 'claude');
  Check('kind key: codex', TExecutorModelStore.ExecutorKindKey(ekCodex) = 'codex');
  Check('kind key: copilot', TExecutorModelStore.ExecutorKindKey(ekCopilot) = 'copilot');
  Check('kind key: gemini', TExecutorModelStore.ExecutorKindKey(ekGemini) = 'gemini');
  Check('kind key: ollama', TExecutorModelStore.ExecutorKindKey(ekOllama) = 'ollama');

  LSeed := TExecutorModelStore.SuggestedModels(ekCodex);
  Check('codex seed is the proven trio (same as the Delphi suite pins)',
    (Length(LSeed) = 3) and (LSeed[0] = 'gpt-5.5') and
    (LSeed[1] = 'gpt-5.4') and (LSeed[2] = 'gpt-5.4-mini'));
  Check('every kind seeds something',
    (Length(TExecutorModelStore.SuggestedModels(ekClaude)) > 0) and
    (Length(TExecutorModelStore.SuggestedModels(ekCopilot)) > 0) and
    (Length(TExecutorModelStore.SuggestedModels(ekGemini)) > 0) and
    (Length(TExecutorModelStore.SuggestedModels(ekOllama)) > 0));

  // The one-shot retired-Codex-seed migration predicate.
  Check('retired 2025 codex seed is flagged',
    TExecutorModelStore.IsRetiredCodexSeed(ekCodex, ['gpt-5-codex', 'gpt-5']));
  Check('retired match is case-insensitive',
    TExecutorModelStore.IsRetiredCodexSeed(ekCodex, ['GPT-5-Codex', 'GPT-5']));
  Check('the current valid seed is NOT flagged',
    not TExecutorModelStore.IsRetiredCodexSeed(ekCodex,
      ['gpt-5.5', 'gpt-5.4', 'gpt-5.4-mini']));
  Check('a partial list is NOT flagged',
    not TExecutorModelStore.IsRetiredCodexSeed(ekCodex, ['gpt-5-codex']));
  Check('same pair under another executor is NOT flagged',
    not TExecutorModelStore.IsRetiredCodexSeed(ekClaude, ['gpt-5-codex', 'gpt-5']));
end;

// The store's FILE behaviour, run against a temp root via the test seam (never
// the developer's real %APPDATA%\Aefos). This is the half that actually reads and
// writes models.json under FPC -- i.e. the half the Lazarus chat's model selector
// depends on -- so it must be proven to RUN, not merely to compile.
procedure Test_ExecutorModelStoreIo;
var
  LDir: string;
  LList: TArray<string>;
begin
  Writeln('-- Aefos.Executor.Models (models.json round-trip on a temp root) --');
  LDir := TPath.Combine(TPath.GetTempPath, 'aefos-fpc-modelstore-probe');
  TDirectory.CreateDirectory(LDir);
  TExecutorModelStore.RootOverride := LDir;
  try
    // First read of a fresh root seeds from the curated defaults and persists.
    LList := TExecutorModelStore.ModelsForKind(ekCodex);
    Check('fresh root seeds the codex list',
      (Length(LList) = 3) and (LList[0] = 'gpt-5.5'));
    Check('seeding actually wrote models.json',
      TFile.Exists(TPath.Combine(LDir, 'models.json')));
    // The seed must now be READ BACK from disk, not re-derived.
    LList := TExecutorModelStore.ModelsForKind(ekCodex);
    Check('second read is stable', (Length(LList) = 3) and (LList[0] = 'gpt-5.5'));

    // Add / remove round-trip through the file.
    TExecutorModelStore.AddModelForKind(ekCodex, 'my-tuned-model');
    LList := TExecutorModelStore.ModelsForKind(ekCodex);
    Check('added model persists',
      (Length(LList) = 4) and (LList[3] = 'my-tuned-model'));
    TExecutorModelStore.AddModelForKind(ekCodex, 'MY-TUNED-MODEL');
    Check('adding a case-variant duplicate is a no-op',
      Length(TExecutorModelStore.ModelsForKind(ekCodex)) = 4);
    TExecutorModelStore.RemoveModelForKind(ekCodex, 'my-tuned-model');
    Check('removed model is gone',
      Length(TExecutorModelStore.ModelsForKind(ekCodex)) = 3);

    // The per-kind SELECTED model: the field bug is the chat header not knowing
    // this value. It must round-trip, and must NOT leak across executors.
    Check('nothing remembered on a fresh root',
      TExecutorModelStore.SelectedModelForKind(ekCodex) = '');
    TExecutorModelStore.SetSelectedModelForKind(ekCodex, 'gpt-5.4');
    Check('selected model round-trips',
      TExecutorModelStore.SelectedModelForKind(ekCodex) = 'gpt-5.4');
    Check('selection does NOT leak to another executor',
      TExecutorModelStore.SelectedModelForKind(ekGemini) = '');
    TExecutorModelStore.SetSelectedModelForKind(ekCodex, 'gpt-5.5');
    Check('selected model can be changed',
      TExecutorModelStore.SelectedModelForKind(ekCodex) = 'gpt-5.5');
    TExecutorModelStore.SetSelectedModelForKind(ekGemini, 'gemini-2.5-pro');
    Check('a second executor keeps its own pick',
      (TExecutorModelStore.SelectedModelForKind(ekGemini) = 'gemini-2.5-pro') and
      (TExecutorModelStore.SelectedModelForKind(ekCodex) = 'gpt-5.5'));

    // The per-kind effort token uses the same map/pattern.
    Check('no effort remembered on a fresh root',
      TExecutorModelStore.SelectedEffortForKind(ekCodex) = '');
    TExecutorModelStore.SetSelectedEffortForKind(ekCodex, 'high');
    Check('effort token round-trips',
      TExecutorModelStore.SelectedEffortForKind(ekCodex) = 'high');
    Check('effort did not disturb the model pick',
      TExecutorModelStore.SelectedModelForKind(ekCodex) = 'gpt-5.5');
  finally
    TExecutorModelStore.RootOverride := '';   // never leave the seam armed
    TDirectory.Delete(LDir, True);
  end;
end;

begin
  Writeln('=== Aefos pure-logic FPC seed suite ===');
  Test_Sha256;
  Test_JsonRoundTrip;
  Test_PasParserSmoke;
  Test_IntentAndFlow;
  Test_IoAndJsonShimAdditions;
  Test_ExecutorModelStore;
  Test_ExecutorModelStoreIo;
  Writeln;
  Writeln(Format('=== %d passed, %d failed ===', [GPass, GFail]));
  if GFail > 0 then
    Halt(1);
end.
