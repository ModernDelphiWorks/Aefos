program cliprobe;

{$mode delphi}{$H+}
{$APPTYPE CONSOLE}

{ Headless RUNTIME PROOF of the external-CLI chat dispatch under FPC 3.2.2.

  The Lazarus twin of transportprobe (which does this for the Ollama path). It
  drives the REAL shared chain the Lazarus chat dispatches through -- nothing
  here is a fake or a mock of the transport:

    the shared global config (%APPDATA%\Aefos\.aefos\config.json shape, written
    to a TEMP root)
      -> TProviderRegistry.ResolveExecutorProfile   (the driver)
      -> ResolveCLIBinary                           (the resolver ladder)
      -> IExecutorProfile.BuildDispatchArgs         (the driver's flag dialect)
      -> TCLIDispatcher.Dispatch                    (the shared transport)
      -> TWin32ProcessRunner                        (a REAL CreateProcessW)
      -> the UTF-8 carry decode + main-thread marshalling
      -> the of-object sink                         (the shape the controller uses)

  The only stand-in is the executor BINARY itself: echocli.exe, which echoes its
  last argument (the prompt). That keeps the probe deterministic and offline
  while still proving the part this slice actually built -- that a turn reaches a
  real child process and its stdout streams back. It deliberately does NOT prove
  any real CLI's flag dialect (that is the driver's, shared with and already
  exercised by the RAD Studio side).

  What it asserts:
    1. the executor resolves off the shared ladder from config.executor_path;
    2. the driver's args are built and the PROMPT arrives at the child intact
       (round-tripped back through stdout, so the command-line quoting, the
       spawn, the pipe and the decode all held);
    3. chunks arrive on the MAIN thread (asserted, not assumed);
    4. exactly one completion fires, with exit code 0;
    5. a non-existent executor is reported, not crashed on.

  Mirrors the controller's threading contract exactly: an of-object sink plus an
  explicit CheckSynchronize pump (the dispatcher marshals via TThread.Queue; in
  the IDE the LCL main loop services that -- here the pump stands in for it).

  Exit code: 0 = every assertion passed, 1 = a failure. }

uses
  Classes, SysUtils, Windows,
  Aefos.Provider.Types,
  Aefos.Provider.Registry,
  Aefos.OTA.Chat.Core.Config,
  Aefos.OTA.Chat.Core.Config.Types,
  Aefos.OTA.Chat.Core.CLIBinaryResolver,
  Aefos.OTA.Chat.Core.Dispatcher.Types,
  Aefos.OTA.Chat.Core.CLIDispatcher;

type
  // The probe's stand-in for TAefosCliSink: same `of object` shape, same
  // main-thread expectation.
  TProbeSink = class
  private
    FMainThread: TThreadID;
  public
    Output: UnicodeString;
    ErrorText: UnicodeString;
    Completes: Integer;
    ExitCode: Integer;
    OffMainThread: Boolean;
    constructor Create;
    procedure OnChunk(const AChunk: UnicodeString);
    procedure OnError(const AMessage: UnicodeString);
    procedure OnComplete(const AExitCode: Integer; const ADurationMs: Cardinal);
  end;

var
  GFailures: Integer = 0;

procedure Check(const AName: string; const ACondition: Boolean);
begin
  if ACondition then
    Writeln('  [PASS] ', AName)
  else
  begin
    Writeln('  [FAIL] ', AName);
    Inc(GFailures);
  end;
end;

constructor TProbeSink.Create;
begin
  inherited Create;
  FMainThread := GetCurrentThreadId;
end;

procedure TProbeSink.OnChunk(const AChunk: UnicodeString);
begin
  if GetCurrentThreadId <> FMainThread then
    OffMainThread := True;
  Output := Output + AChunk;
end;

procedure TProbeSink.OnError(const AMessage: UnicodeString);
begin
  if GetCurrentThreadId <> FMainThread then
    OffMainThread := True;
  ErrorText := ErrorText + AMessage;
end;

procedure TProbeSink.OnComplete(const AExitCode: Integer;
  const ADurationMs: Cardinal);
begin
  if GetCurrentThreadId <> FMainThread then
    OffMainThread := True;
  Inc(Completes);
  ExitCode := AExitCode;
end;

// Writes the SHARED config shape to a temp root, exactly as the Options page
// would: the probe never touches the developer's real %APPDATA%\Aefos.
procedure WriteConfig(const ARoot, AExecutor, APath: string);
var
  LDir: string;
  LFile: TextFile;
begin
  LDir := IncludeTrailingPathDelimiter(ARoot) + '.aefos';
  ForceDirectories(LDir);
  AssignFile(LFile, IncludeTrailingPathDelimiter(LDir) + 'config.json');
  Rewrite(LFile);
  try
    Writeln(LFile, '{');
    Writeln(LFile, '  "executor": "', AExecutor, '",');
    Writeln(LFile, '  "executor_path": "',
      StringReplace(APath, '\', '\\', [rfReplaceAll]), '",');
    Writeln(LFile, '  "model": ""');
    Writeln(LFile, '}');
  finally
    CloseFile(LFile);
  end;
end;

type
  // The config core takes an `of object` root resolver on FPC
  // (TConfigRootResolver), so the probe needs an instance to bind.
  TRootHolder = class
    Root: UnicodeString;
    function Resolve: UnicodeString;
  end;

function TRootHolder.Resolve: UnicodeString;
begin
  Result := Root;
end;

var
  GTempRoot: string;
  GEchoPath: string;
  GHolder: TRootHolder;
  GResolver: TConfigRootResolver;
  GConfigSvc: IConfig;
  GConfig: TConfig;
  GProfile: IExecutorProfile;
  GResolved: UnicodeString;
  GRequest: TDispatchRequest;
  GDispatcher: ICLIDispatcher;
  GRun: IDispatcherRunHandle;
  GSink: TProbeSink;
  GOnChunk: TDispatcherChunkCallback;
  GOnComplete: TDispatcherCompleteCallback;
  GOnError: TDispatcherErrorCallback;
  GCtx: TProviderDispatchContext;
  GSpins: Integer;
  GPrompt: UnicodeString;
  GRaised: Boolean;

begin
  Writeln('=== Aefos external-CLI dispatch probe (FPC) ===');
  GEchoPath := ExtractFilePath(ParamStr(0)) + 'echocli.exe';
  if not FileExists(GEchoPath) then
  begin
    Writeln('FATAL: echocli.exe not found beside the probe: ', GEchoPath);
    Halt(1);
  end;
  GTempRoot := IncludeTrailingPathDelimiter(GetTempDir) + 'aefos-cliprobe-'
    + IntToStr(GetCurrentProcessId);
  ForceDirectories(GTempRoot);

  // A non-ASCII prompt on purpose: it must survive the UTF-16 command line, the
  // CreateProcessW spawn and the child's UTF-8 stdout + the carry decoder.
  GPrompt := 'ping ' + WideChar($00E7) + WideChar($00E3) + 'o';

  try
    // --- The real config -> driver -> binary chain -------------------------
    WriteConfig(GTempRoot, 'codex', GEchoPath);
    GHolder := TRootHolder.Create;
    GHolder.Root := UTF8Decode(GTempRoot);
    GResolver := GHolder.Resolve;
    GConfigSvc := TConfigService.Create(GResolver);
    GConfigSvc.Load;
    GConfig := GConfigSvc.Snapshot;
    Check('config round-trips the executor', GConfig.Executor = ekCodex);

    GProfile := TProviderRegistry.ResolveExecutorProfile(GConfig.Executor);
    Check('registry resolved the driver for the configured executor',
      GProfile.Kind = ekCodex);

    GResolved := ResolveCLIBinary(GConfig.ExecutorPath, GProfile.BinaryName);
    Check('resolver ladder found the configured executor path',
      SameText(GResolved, UTF8Decode(GEchoPath)));

    // --- Build the request exactly as the controller does ------------------
    GCtx := Default(TProviderDispatchContext);
    GCtx.AgentMode := False;   // no MCP in this slice; the driver must not emit any
    GRequest := Default(TDispatchRequest);
    GRequest.ExecutorPath := GResolved;
    GRequest.Prompt := GPrompt;
    GRequest.Executor := TProviderRegistry.ExecutorKindToString(GConfig.Executor);
    GRequest.Args := GProfile.BuildDispatchArgs(GCtx);
    GRequest.OutputFilter := GConfig.OutputFilter;
    Check('driver built dispatch args', Length(GRequest.Args) > 0);

    // --- The REAL transport: a real child process -------------------------
    GSink := TProbeSink.Create;
    GDispatcher := TCLIDispatcher.Create;
    GOnChunk := GSink.OnChunk;
    GOnComplete := GSink.OnComplete;
    GOnError := GSink.OnError;
    GRun := GDispatcher.Dispatch(GRequest, GOnChunk, GOnComplete, GOnError);

    // Pump the synchronize queue: the dispatcher marshals every callback to the
    // main thread via TThread.Queue, which only runs under CheckSynchronize (the
    // LCL main loop does this in the IDE). ~5s ceiling; fails rather than hangs.
    GSpins := 0;
    while (GSink.Completes = 0) and (GSpins < 250) do
    begin
      CheckSynchronize(20);
      Inc(GSpins);
    end;

    Check('the run completed (a real child process was spawned and reaped)',
      GSink.Completes = 1);
    Check('exit code 0', GSink.ExitCode = 0);
    Check('every callback arrived on the MAIN thread', not GSink.OffMainThread);
    // THE payoff: what the chat sent is what the child got, byte for byte,
    // through the arg quoting + spawn + pipe + UTF-8 carry decode.
    if Trim(GSink.Output) <> GPrompt then
      Writeln('    sent=[', UTF8Encode(GPrompt), '] got=[',
        UTF8Encode(Trim(GSink.Output)), ']');
    Check('the prompt round-tripped through the real child''s stdout',
      Trim(GSink.Output) = GPrompt);
    Check('a stderr write on a successful run is not surfaced as an error',
      GSink.ErrorText = '');
    Check('the run reports itself finished', not GRun.IsRunning);
    GRun := nil;

    // --- A missing executor is reported, not crashed on -------------------
    GRaised := False;
    GRequest.ExecutorPath := 'aefos-no-such-cli-'
      + IntToStr(GetCurrentProcessId) + '.exe';
    try
      GDispatcher.Dispatch(GRequest, GOnChunk, GOnComplete, GOnError);
    except
      on E: EDispatcherExecutorNotFound do
        GRaised := True;
    end;
    Check('a missing executor raises the typed not-found error', GRaised);
  finally
    try
      if DirectoryExists(GTempRoot) then
      begin
        // Qualified: `uses Windows` exports a PChar DeleteFile that SHADOWS the
        // string-taking SysUtils one (the same shadowing trap as
        // GetEnvironmentVariable).
        SysUtils.DeleteFile(GTempRoot + '\.aefos\config.json');
        RemoveDir(GTempRoot + '\.aefos');
        RemoveDir(GTempRoot);
      end;
    except
      // best-effort cleanup
    end;
  end;

  Writeln;
  if GFailures = 0 then
  begin
    Writeln('EXTERNAL-CLI DISPATCH PROBE: ALL PASSED');
    Halt(0);
  end;
  Writeln('EXTERNAL-CLI DISPATCH PROBE: ', GFailures, ' FAILED');
  Halt(1);
end.
