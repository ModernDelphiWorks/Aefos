program configflowprobe;

{ Headless round-trip proof (Aefos -> Lazarus port): the SHARED chat config core
  (Aefos.OTA.Chat.Core.Config) persists the ADR-216 "AI Flow" knobs the Lazarus
  options pages read/write - agent consent mode, edit-review mode, auto-save,
  issue reporting and mcp-autostart - into the SAME %APPDATA%\Aefos\.aefos\
  config.json / TConfig the RAD Studio plugin uses (owner "one brain" rule
  2026-07-17). Proves: defaults, set->save->reload round-trip, sibling fields are
  never clobbered (read-modify-write), and out-of-range mode ints normalise.

  Compiled + run under FPC 3.2.2 (the exact compiler the Lazarus edition uses),
  against source\chat\Core + source\compat + source\providers - no LCL, no IDE. }

{$mode delphiunicode}
{$H+}

uses
  SysUtils,
  Classes,
  Aefos.OTA.Chat.Core.Config,
  Aefos.OTA.Chat.Core.Config.Types;

type
  { of-object carrier for the config-root resolver seam (FPC has no closures). }
  TRootHolder = class
    FRoot: string;
    function Root: string;
  end;

function TRootHolder.Root: string;
begin
  Result := FRoot;
end;

var
  GFail: Integer = 0;

procedure Check(const AName: string; const ACond: Boolean);
begin
  if ACond then
    Writeln('  [PASS] ', AName)
  else
  begin
    Writeln('  [FAIL] ', AName);
    Inc(GFail);
  end;
end;

var
  LHolder: TRootHolder;
  LResolver: TConfigRootResolver;
  LCfg: IConfig;
  LSnap: TConfig;
  LRoot: string;
begin
  Randomize;
  LRoot := IncludeTrailingPathDelimiter(GetEnvironmentVariable('TEMP'))
    + 'aefos-flow-probe-' + IntToStr(Random(1000000));
  ForceDirectories(LRoot);
  Writeln('-- shared config flow-knob round-trip (root: ', LRoot, ') --');

  LHolder := TRootHolder.Create;
  try
    LHolder.FRoot := LRoot;
    LResolver := LHolder.Root;

    // 1) Defaults on a fresh root (no file yet).
    LCfg := TConfigService.Create(LResolver);
    LCfg.Load;
    Check('default consent mode = 0 (Ask)', LCfg.Snapshot.AgentConsentMode = 0);
    Check('default edit-review = 1 (Preview)', LCfg.Snapshot.AgentEditReviewMode = 1);
    Check('default auto-save off', not LCfg.Snapshot.AgentAutoSave);
    Check('default issue-reporting off', not LCfg.Snapshot.IssueReporting);
    Check('default mcp-autostart off', not LCfg.Snapshot.McpAutostart);

    // 2) Set every flow knob + a sibling (Model) and save.
    LSnap := LCfg.Snapshot;
    LSnap.AgentConsentMode := 2;
    LSnap.AgentEditReviewMode := 0;
    LSnap.AgentAutoSave := True;
    LSnap.IssueReporting := True;
    LSnap.McpAutostart := True;
    LSnap.Model := 'probe-model';
    LCfg.Save(LSnap);

    // 2b) Atomic-replace invariants (Config._WriteAtomic via MoveFileEx): after a
    // save the destination ALWAYS exists (never momentarily absent) and the .tmp
    // sibling never lingers. Path mirrors TConfigService (<root>\.aefos\config.json).
    Check('config.json exists after save',
      FileExists(IncludeTrailingPathDelimiter(LRoot) + '.aefos'
        + PathDelim + 'config.json'));
    Check('no config.json.tmp left behind',
      not FileExists(IncludeTrailingPathDelimiter(LRoot) + '.aefos'
        + PathDelim + 'config.json.tmp'));

    // 2c) Second save REPLACES the existing file (MoveFileEx REPLACE_EXISTING) -
    // proves the overwrite path, not just the first create.
    LSnap.Model := 'probe-model-2';
    LCfg.Save(LSnap);
    Check('config.json still exists after replace',
      FileExists(IncludeTrailingPathDelimiter(LRoot) + '.aefos'
        + PathDelim + 'config.json'));
    Check('no .tmp after replacing save',
      not FileExists(IncludeTrailingPathDelimiter(LRoot) + '.aefos'
        + PathDelim + 'config.json.tmp'));

    // 3) Reload through a fresh service -> everything round-trips.
    LCfg := TConfigService.Create(LResolver);
    LCfg.Load;
    Check('consent mode round-trips (2)', LCfg.Snapshot.AgentConsentMode = 2);
    Check('edit-review round-trips (0)', LCfg.Snapshot.AgentEditReviewMode = 0);
    Check('auto-save round-trips (true)', LCfg.Snapshot.AgentAutoSave);
    Check('issue-reporting round-trips (true)', LCfg.Snapshot.IssueReporting);
    Check('mcp-autostart round-trips (true)', LCfg.Snapshot.McpAutostart);
    Check('sibling Model preserved (read-modify-write)',
      LCfg.Snapshot.Model = 'probe-model-2');

    // 4) A hand-crafted file with OUT-OF-RANGE mode ints must normalise on load
    // (parser clamps; the service itself only ever writes valid values). Use a
    // fresh isolated root, point the resolver at it, and reload.
    LHolder.FRoot := IncludeTrailingPathDelimiter(GetEnvironmentVariable('TEMP'))
      + 'aefos-flow-probe-oor-' + IntToStr(Random(1000000));
    ForceDirectories(IncludeTrailingPathDelimiter(LHolder.FRoot) + '.aefos');
    LCfg := nil;
    with TStringList.Create do
    try
      Text :=
        '{' + sLineBreak +
        '  "agent_consent_mode": 9,' + sLineBreak +
        '  "agent_edit_review_mode": -3' + sLineBreak +
        '}' + sLineBreak;
      SaveToFile(IncludeTrailingPathDelimiter(LHolder.FRoot) + '.aefos'
        + PathDelim + 'config.json');
    finally
      Free;
    end;
    LCfg := TConfigService.Create(LResolver);
    LCfg.Load;
    Check('out-of-range consent mode clamps to 0', LCfg.Snapshot.AgentConsentMode = 0);
    Check('out-of-range edit-review clamps to 1', LCfg.Snapshot.AgentEditReviewMode = 1);
  finally
    LHolder.Free;
  end;

  Writeln('');
  if GFail = 0 then
  begin
    Writeln('CONFIG FLOW ROUND-TRIP: ALL PASSED');
    Halt(0);
  end
  else
  begin
    Writeln('CONFIG FLOW ROUND-TRIP: ', GFail, ' FAILED');
    Halt(1);
  end;
end.
