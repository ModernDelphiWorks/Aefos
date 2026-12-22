unit Tests.Build.Background;

{
  Pure headless tests for background build, wait helper, process cancellation,
  build manager startup race, and pure-insertion line range calculation.
}

interface

type
  TCheckProc = procedure(const AName: string; const AOk: Boolean);

procedure RunBuildBackgroundTests(const ACheck: TCheckProc);

implementation

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Winapi.Windows,
  Aefos.MCP.Types,
  Aefos.MCP.BuildWait,
  Aefos.MCP.BuildManager,
  Aefos.MCP.ReviewText,
  Aefos.Tools.Process,
  Aefos.MCP.OTA.BuildJob;

var
  GCheck: TCheckProc;

procedure AssertTrue(const ACond: Boolean; const AMsg: string);
begin
  GCheck('build background: ' + AMsg, ACond);
end;

procedure TestWaitHelper;
var
  LClockMs: UInt64;
  LQueryCount: Integer;
  LStopping: Boolean;
  LState: TMCPBuildState;
  LClock: TBuildClockFunc;
  LSleep: TBuildSleepProc;
begin
  LClock :=
    function: UInt64
    begin
      Result := LClockMs;
    end;
  LSleep :=
    procedure(const AMs: Cardinal)
    begin
      Inc(LClockMs, AMs);
    end;

  // Finishes early when query transitions to bsSucceeded
  LClockMs := 0;
  LQueryCount := 0;
  LStopping := False;
  LState := WaitForBuildCompletion(
    function: TMCPBuildState
    begin
      Inc(LQueryCount);
      if LQueryCount >= 3 then
        Result := bsSucceeded
      else
        Result := bsRunning;
    end,
    function: Boolean
    begin
      Result := LStopping;
    end,
    False, 20000, 50, LClock, LSleep);
  AssertTrue((LState = bsSucceeded) and (LQueryCount = 3) and (LClockMs = 100),
    'WaitForBuildCompletion finishes early on completion');

  // Times out at 20 s returning bsRunning
  LClockMs := 0;
  LQueryCount := 0;
  LState := WaitForBuildCompletion(
    function: TMCPBuildState
    begin
      Inc(LQueryCount);
      Result := bsRunning;
    end,
    function: Boolean
    begin
      Result := False;
    end,
    False, 20000, 50, LClock, LSleep);
  AssertTrue((LState = bsRunning) and (LClockMs = 20000),
    'WaitForBuildCompletion times out at 20 s with bsRunning');

  // Stops immediately when IsStopping returns True
  LClockMs := 0;
  LQueryCount := 0;
  LStopping := True;
  LState := WaitForBuildCompletion(
    function: TMCPBuildState
    begin
      Inc(LQueryCount);
      Result := bsRunning;
    end,
    function: Boolean
    begin
      Result := LStopping;
    end,
    False, 20000, 50, LClock, LSleep);
  AssertTrue((LState = bsRunning) and (LQueryCount = 1) and (LClockMs = 0),
    'WaitForBuildCompletion exits immediately when IsStopping is True');

  // Main thread does not wait
  LClockMs := 0;
  LQueryCount := 0;
  LState := WaitForBuildCompletion(
    function: TMCPBuildState
    begin
      Inc(LQueryCount);
      Result := bsRunning;
    end,
    function: Boolean
    begin
      Result := False;
    end,
    True, 20000, 50, LClock, LSleep);
  AssertTrue((LState = bsRunning) and (LQueryCount = 1) and (LClockMs = 0),
    'WaitForBuildCompletion does not wait on main thread');
end;

procedure TestBuildManagerStartRace;
var
  LMgr: IMCPBuildManager;
  LId: string;
  LState: TMCPBuildState;
  LOldFacadeState, LQueried: TMCPBuildState;
begin
  LMgr := TMCPBuildManager.Create;
  LId := LMgr.NewBuildId;
  LMgr.Register(LId);

  // Before MarkStarted: treated as running even when facade still holds old result
  LOldFacadeState := bsSucceeded;
  AssertTrue(not LMgr.IsStarted(LId), 'job is not started right after Register');
  AssertTrue(LMgr.HasUnstartedBuild, 'HasUnstartedBuild is True before MarkStarted');
  AssertTrue(LMgr.HasActiveBuild, 'HasActiveBuild is True for unstarted job');

  if not LMgr.IsStarted(LId) then
    LQueried := bsRunning
  else
    LQueried := LOldFacadeState;
  AssertTrue(LQueried = bsRunning,
    'query before MarkStarted returns bsRunning despite stale facade result');

  // SyncActiveBuilds does not touch an unstarted job
  LMgr.SyncActiveBuilds(bsSucceeded);
  AssertTrue(LMgr.GetState(LId, LState) and (LState = bsRunning),
    'SyncActiveBuilds leaves unstarted job as bsRunning');
  AssertTrue(LMgr.HasActiveBuild,
    'HasActiveBuild remains True after SyncActiveBuilds on unstarted job');

  // After MarkStarted: SyncActiveBuilds transitions it
  LMgr.MarkStarted(LId);
  AssertTrue(LMgr.IsStarted(LId), 'IsStarted is True after MarkStarted');
  AssertTrue(not LMgr.HasUnstartedBuild, 'HasUnstartedBuild is False after MarkStarted');
  LMgr.SyncActiveBuilds(bsSucceeded);
  AssertTrue(LMgr.GetState(LId, LState) and (LState = bsSucceeded),
    'SyncActiveBuilds updates started job to bsSucceeded');
  AssertTrue(not LMgr.HasActiveBuild,
    'HasActiveBuild is False after started job completes');
end;

type
  TDelayedCancelThread = class(TThread)
  private
    FEvent: THandle;
    FDelayMs: Cardinal;
  protected
    procedure Execute; override;
  public
    constructor Create(const AEvent: THandle; const ADelayMs: Cardinal);
  end;

constructor TDelayedCancelThread.Create(const AEvent: THandle;
  const ADelayMs: Cardinal);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FEvent := AEvent;
  FDelayMs := ADelayMs;
end;

procedure TDelayedCancelThread.Execute;
begin
  Sleep(FDelayMs);
  SetEvent(FEvent);
end;

procedure TestProcessRunnerCancellation;
var
  LCancelEvent: THandle;
  LTrigger: TDelayedCancelThread;
  LStart: UInt64;
  LElapsed: UInt64;
  LRes: TToolProcessResult;
  LComSpec: string;
begin
  LComSpec := GetEnvironmentVariable('ComSpec');
  if LComSpec = '' then
    LComSpec := 'cmd.exe';
  LCancelEvent := CreateEvent(nil, True, False, nil);
  AssertTrue(LCancelEvent <> 0, 'CreateEvent succeeded');
  if LCancelEvent = 0 then
    Exit;
  LTrigger := TDelayedCancelThread.Create(LCancelEvent, 200);
  try
    LStart := GetTickCount64;
    LTrigger.Start;
    LRes := TProcessRunner.Run(LComSpec, '/c ping -n 30 127.0.0.1', '', '',
      15000, nil, LCancelEvent);
    LElapsed := GetTickCount64 - LStart;
    LTrigger.WaitFor;
    AssertTrue(LRes.Outcome = poCancelled,
      'TProcessRunner real cancellation returns poCancelled');
    AssertTrue(LElapsed < 3000,
      'TProcessRunner real cancellation returns in under 3 s (' +
      IntToStr(LElapsed) + ' ms)');
  finally
    LTrigger.Free;
    CloseHandle(LCancelEvent);
  end;
end;

// The compiler is a grandchild (cmd -> msbuild -> compiler): cancelling must
// kill the whole tree, not only the shell that was started.
procedure TestCancelKillsTheTree;
var
  LParams: TMCPBuildJobParams;
  LJob: TMCPBuildJob;
  LMark, LBat: string;
begin
  LMark := IncludeTrailingPathDelimiter(GetEnvironmentVariable('TEMP')) +
    'aefos-tree-' + IntToStr(GetCurrentProcessId);
  LBat := LMark + '.cmd';
  LMark := LMark + '.txt';
  TFile.WriteAllText(LBat, '@ping -n 3 127.0.0.1 >nul'#13#10'@echo alive> "' +
    LMark + '"'#13#10);
  try
    LParams := Default(TMCPBuildJobParams);
    LParams.ComSpec := GetEnvironmentVariable('ComSpec');
    LParams.Args := '/c cmd /c "' + LBat + '"';
    LParams.TimeoutMs := 15000;
    LJob := TMCPBuildJob.Create(LParams);
    try
      Sleep(400);
      LJob.Cancel;
      while LJob.IsRunning do
        Sleep(20);
      AssertTrue(LJob.State = bsCancelled, 'a cancelled job reports cancelled');
    finally
      LJob.Free;
    end;
    Sleep(3000);
    AssertTrue(not TFile.Exists(LMark), 'cancel kills the grandchildren too');
  finally
    System.SysUtils.DeleteFile(LBat);
    System.SysUtils.DeleteFile(LMark);
  end;
end;

procedure TestBuildJobLifecycle;
var
  LComSpec: string;
  LParams: TMCPBuildJobParams;
  LJob: TMCPBuildJob;
  LStart: UInt64;
begin
  LComSpec := GetEnvironmentVariable('ComSpec');
  if LComSpec = '' then
    LComSpec := 'cmd.exe';

  // Quick command completes with bsSucceeded
  LParams := Default(TMCPBuildJobParams);
  LParams.ComSpec := LComSpec;
  LParams.Args := '/c echo ok';
  LParams.TimeoutMs := 5000;
  LJob := TMCPBuildJob.Create(LParams);
  try
    LStart := GetTickCount64;
    while LJob.IsRunning and (GetTickCount64 - LStart < 5000) do
      Sleep(20);
    AssertTrue((not LJob.IsRunning) and (LJob.State = bsSucceeded),
      'TMCPBuildJob runs quick command to bsSucceeded');
  finally
    LJob.Free;
  end;

  // Long command: IsRunning is True while running, Cancel + Destroy do not hang
  LParams := Default(TMCPBuildJobParams);
  LParams.ComSpec := LComSpec;
  LParams.Args := '/c ping -n 30 127.0.0.1';
  LParams.TimeoutMs := 15000;
  LJob := TMCPBuildJob.Create(LParams);
  LStart := GetTickCount64;
  try
    Sleep(150);
    AssertTrue(LJob.IsRunning, 'TMCPBuildJob IsRunning is True while active');
    LJob.Cancel;
  finally
    LJob.Free;
  end;
  AssertTrue(GetTickCount64 - LStart < 3000,
    'TMCPBuildJob Cancel + Destroy joins quickly (< 3 s)');
end;

procedure TestPureInsertionAddedRange;
var
  LFrom, LTo: Integer;
begin
  AssertTrue(
    PureInsertionAddedRange('a'#13#10'b'#13#10'c',
      'a'#13#10'x'#13#10'y'#13#10'b'#13#10'c', LFrom, LTo) and
    (LFrom = 2) and (LTo = 3),
    'PureInsertionAddedRange middle insertion (2..3)');

  AssertTrue(
    PureInsertionAddedRange('a'#13#10'b',
      'x'#13#10'a'#13#10'b', LFrom, LTo) and
    (LFrom = 1) and (LTo = 1),
    'PureInsertionAddedRange top insertion (1..1)');

  AssertTrue(
    PureInsertionAddedRange('a'#13#10'b',
      'a'#13#10'b'#13#10'x', LFrom, LTo) and
    (LFrom = 3) and (LTo = 3),
    'PureInsertionAddedRange bottom insertion (3..3)');

  AssertTrue(
    PureInsertionAddedRange('a'#13#10'a',
      'a'#13#10'a'#13#10'a', LFrom, LTo) and
    (LFrom = 3) and (LTo = 3),
    'PureInsertionAddedRange repeated line (3..3)');

  AssertTrue(
    not PureInsertionAddedRange('a'#13#10'b'#13#10'c',
      'a'#13#10'x'#13#10'c', LFrom, LTo),
    'PureInsertionAddedRange replacement/removal returns False');

  AssertTrue(
    not PureInsertionAddedRange('a'#13#10'b'#13#10'c',
      'a'#13#10'x'#13#10'y'#13#10'c', LFrom, LTo),
    'a replacement that grows is not a pure insertion');
end;

procedure RunBuildBackgroundTests(const ACheck: TCheckProc);
begin
  GCheck := ACheck;
  Writeln('-- Build background, wait helper, process cancel, pure insertion --');
  TestWaitHelper;
  TestBuildManagerStartRace;
  TestProcessRunnerCancellation;
  TestBuildJobLifecycle;
  TestCancelKillsTheTree;
  TestPureInsertionAddedRange;
end;

end.
