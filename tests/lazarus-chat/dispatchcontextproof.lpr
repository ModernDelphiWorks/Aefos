program dispatchcontextproof;

{$mode delphi}{$H+}
{$APPTYPE CONSOLE}

{ Headless proof of the EXTERNAL-CLI agent-mode dispatch context wiring
  (Aefos.Lazarus.ChatController._BuildDispatchContext + the desktop-MCP splice).

  It drives the REAL controller path -- a fresh TAefosLazChatController per case,
  nil WebView, a FAKE MCP host provider injected via
  TAefosLazAgentGate.InstallMcpHostProvider, and a FAKE ICLIDispatcher that
  captures the TDispatchRequest the controller built. The captured Args are what a
  real CLI would receive, so asserting on them proves the private context builder
  end to end (nothing here reimplements its logic).

  Sandboxed: %APPDATA% and GEMINI_HOME are repointed at a temp dir BEFORE anything
  runs, and a verify-gate Halts if the repoint did not take -- so the proof never
  reads or writes the developer's real %APPDATA%\Aefos or ~/.gemini.

  Cases:
    (a) Claude + Agent + host UP   -> args carry --mcp-config <...aefos-mcp.json>,
        the DYNAMIC --allowedTools mcp__aefos-lazarus (the DISTINCT built-in key,
        owner rule 2026-07-18), and the user extra mcp__my-extra; the generated
        aefos-mcp.json carries -Session (McpSession non-empty); NO "local models"
        notice.
    (b) Claude + Agent + host DOWN -> args carry NO --mcp-config and the plain-chat
        --disallowedTools mcp__aefos-lazarus (AgentMode=False, honest degrade); the
        notice DID appear.
    (c) Gemini + Agent + host UP   -> args carry --allowed-mcp-server-names
        aefos-lazarus AND ~/.gemini/settings.json (sandboxed) gained the
        'aefos-lazarus' MCP server pointed at the bridge (the false-success fix).
    (d) Codex + Agent + host UP    -> args carry --sandbox danger-full-access and
        the per-invocation -c mcp_servers.aefos-lazarus.command/.args pointing the
        bridge at -Session lazarus (the ORIGINAL Codex-zero-tools path).

  Exit code: 0 = every assertion passed, 1 = a failure. }

uses
  Interfaces,   // the LCL widgetset (nogui in this headless build)
  Windows,
  SysUtils,
  Classes,
  Aefos.Compat.IO,
  Aefos.OTA.Chat.Core.Dispatcher.Types,
  Aefos.OTA.Chat.Core.CLIDispatcher,
  Aefos.Lazarus.ChatAgent,
  Aefos.Lazarus.McpAddonMerge,
  Aefos.Lazarus.ChatController;

type
  // Captures the args the controller built; returns a no-op run handle so the
  // send settles without a real child.
  TFakeRun = class(TInterfacedObject, IDispatcherRunHandle)
  public
    function IsRunning: Boolean;
    procedure Cancel;
    function WaitFor(const ATimeoutMs: Cardinal): Boolean;
    function RunId: TGUID;
  end;

  TFakeDispatcher = class(TInterfacedObject, ICLIDispatcher)
  public
    LastArgs: TArray<UnicodeString>;
    Dispatched: Boolean;
    function Dispatch(const ARequest: TDispatchRequest;
      const AOnOutput: TDispatcherChunkCallback;
      const AOnComplete: TDispatcherCompleteCallback;
      const AOnError: TDispatcherErrorCallback): IDispatcherRunHandle;
  end;

  // The fake IDE host: EnsureStarted returns FUp + a pipe. Idempotent, never
  // raises -- the IAefosAgentMcpHostProvider contract.
  TFakeHost = class(TInterfacedObject, IAefosAgentMcpHostProvider)
  public
    Up: Boolean;
    function EnsureStarted(out APipeName: UnicodeString): Boolean;
  end;

  // OnScript sink -- captures the dsXxx render calls so the "no tools" notice can
  // be asserted present/absent.
  TScriptCapture = class
    Scripts: TStringList;
    constructor Create;
    destructor Destroy; override;
    procedure OnScript(const AScript: string);
    function Has(const ANeedle: string): Boolean;
  end;

function TFakeRun.IsRunning: Boolean;
begin
  Result := False;
end;

procedure TFakeRun.Cancel;
begin
end;

function TFakeRun.WaitFor(const ATimeoutMs: Cardinal): Boolean;
begin
  Result := True;
end;

function TFakeRun.RunId: TGUID;
begin
  Result := Default(TGUID);
end;

function TFakeDispatcher.Dispatch(const ARequest: TDispatchRequest;
  const AOnOutput: TDispatcherChunkCallback;
  const AOnComplete: TDispatcherCompleteCallback;
  const AOnError: TDispatcherErrorCallback): IDispatcherRunHandle;
var
  LI: Integer;
begin
  // Element-wise copy: the two TArray<string> specializations (this program's
  // mode-delphi AnsiString vs the dispatcher unit's delphiunicode UnicodeString)
  // are distinct named types under FPC, so copy the strings rather than assign
  // the whole array.
  SetLength(LastArgs, Length(ARequest.Args));
  for LI := 0 to High(ARequest.Args) do
    LastArgs[LI] := ARequest.Args[LI];
  Dispatched := True;
  Result := TFakeRun.Create;
end;

function TFakeHost.EnsureStarted(out APipeName: UnicodeString): Boolean;
begin
  Result := Up;
  if Up then
    APipeName := 'aefos-mcp-lazarus'  // the fallback session 'lazarus' path
  else
    APipeName := '';
end;

constructor TScriptCapture.Create;
begin
  inherited Create;
  Scripts := TStringList.Create;
end;

destructor TScriptCapture.Destroy;
begin
  Scripts.Free;
  inherited Destroy;
end;

procedure TScriptCapture.OnScript(const AScript: string);
begin
  Scripts.Add(AScript);
end;

function TScriptCapture.Has(const ANeedle: string): Boolean;
var
  LI: Integer;
begin
  Result := False;
  for LI := 0 to Scripts.Count - 1 do
    if Pos(ANeedle, Scripts[LI]) > 0 then
      Exit(True);
end;

var
  GFailures: Integer = 0;

procedure Check(const AOk: Boolean; const AWhat: string);
begin
  if AOk then
    Writeln('  ok   : ', AWhat)
  else
  begin
    Writeln('  FAIL : ', AWhat);
    Inc(GFailures);
  end;
end;

// True when the flat arg list contains ANeedle (exact element match).
function ArgsHave(const AArgs: TArray<UnicodeString>; const ANeedle: UnicodeString): Boolean;
var
  LI: Integer;
begin
  Result := False;
  for LI := 0 to High(AArgs) do
    if AArgs[LI] = ANeedle then
      Exit(True);
end;

// True when some arg element CONTAINS ASub (for the aefos-mcp.json path).
function ArgsContain(const AArgs: TArray<UnicodeString>; const ASub: UnicodeString): Boolean;
var
  LI: Integer;
begin
  Result := False;
  for LI := 0 to High(AArgs) do
    if Pos(ASub, AArgs[LI]) > 0 then
      Exit(True);
end;

procedure SetEnv(const AName, AValue: string);
begin
  SetEnvironmentVariableW(PWideChar(WideString(AName)),
    PWideChar(WideString(AValue)));
end;

// Writes <root>\.aefos\config.json with the given executor + a real (existing)
// executor_path so ResolveCLIBinary succeeds and the dispatch reaches the fake.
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

var
  // The one installed fake host, hoisted so RunSend can flip its Up flag per case.
  GFakeHost: TFakeHost;
  GFakeHostRef: IAefosAgentMcpHostProvider;

// Runs one send through a fresh controller and returns the captured args.
function RunSend(const AConfigRoot: UnicodeString; const AHostUp: Boolean;
  const ACap: TScriptCapture): TArray<UnicodeString>;
var
  LCtrl: TAefosLazChatController;
  LDisp: TFakeDispatcher;
  LOnScript: TAefosChatScriptEvent;
begin
  LDisp := TFakeDispatcher.Create;
  GFakeHost.Up := AHostUp;
  LCtrl := TAefosLazChatController.Create(nil);
  try
    LCtrl.ConfigRoot := AConfigRoot;
    LOnScript := ACap.OnScript;
    LCtrl.OnScript := LOnScript;
    LCtrl.TestCliDispatcher := LDisp;   // hold the interface via the property
    LCtrl.HandleHostMessage('send:hello there');
    Result := LDisp.LastArgs;
    Check(LDisp.Dispatched, 'the send reached the CLI dispatcher');
  finally
    LCtrl.TestCliDispatcher := nil;
    LCtrl.Free;
  end;
end;

var
  GTempRoot: string;
  GAppData: string;       // <temp>\appdata  -> %APPDATA%; Aefos root = <this>\Aefos
  GGeminiHome: string;    // <temp>\gemini   -> GEMINI_HOME
  GEchoPath: string;
  GAefosDir: string;
  GCap: TScriptCapture;
  GArgs: TArray<UnicodeString>;
  GSettings: string;
  GGlobalCfg: string;
  GExtra: TStringList;

begin
  Writeln('== Aefos Lazarus dispatch-context proof ==');
  GEchoPath := ExtractFilePath(ParamStr(0)) + 'echocli.exe';
  if not FileExists(GEchoPath) then
  begin
    // Any existing file works as the resolvable executor_path; fall back to self.
    GEchoPath := ParamStr(0);
  end;

  GTempRoot := IncludeTrailingPathDelimiter(GetTempDir) + 'aefos-dctx-'
    + IntToStr(GetCurrentProcessId);
  GAppData := IncludeTrailingPathDelimiter(GTempRoot) + 'appdata';
  GGeminiHome := IncludeTrailingPathDelimiter(GTempRoot) + 'gemini';
  ForceDirectories(GAppData);
  ForceDirectories(GGeminiHome);

  // --- Sandbox + verify-gate (protect the real dirs) -----------------------
  SetEnv('APPDATA', GAppData);
  SetEnv('GEMINI_HOME', GGeminiHome);
  if SysUtils.GetEnvironmentVariable('APPDATA') <> GAppData then
  begin
    Writeln('FATAL: could not repoint %APPDATA% for the sandbox; aborting so the ',
      'real dir is never touched.');
    Halt(2);
  end;
  if TPath.GetHomePath <> GAppData then
  begin
    Writeln('FATAL: TPath.GetHomePath did not follow the sandbox; aborting.');
    Halt(2);
  end;

  GAefosDir := IncludeTrailingPathDelimiter(GAppData) + 'Aefos';
  ForceDirectories(GAefosDir);

  // Seed ONE user extra server so ExtraMcpNames is non-empty and observable.
  GExtra := TStringList.Create;
  try
    GExtra.Text :=
      '{"mcpServers":{"my-extra":{"command":"node","args":["x.js"]}}}';
    GExtra.SaveToFile(IncludeTrailingPathDelimiter(GAefosDir) + 'mcp-servers.json');
  finally
    GExtra.Free;
  end;

  GFakeHost := TFakeHost.Create;
  GFakeHostRef := GFakeHost;   // keep the interface alive for the whole run
  TAefosLazAgentGate.InstallMcpHostProvider(GFakeHostRef);

  GGlobalCfg := IncludeTrailingPathDelimiter(GAefosDir) + 'aefos-mcp.json';
  GSettings := IncludeTrailingPathDelimiter(GGeminiHome) + 'settings.json';

  try
    // === (a) Claude + Agent + host UP =====================================
    Writeln('-- (a) Claude + Agent, host UP --');
    WriteConfig(GAppData + '\Aefos', 'claude', GEchoPath);
    GCap := TScriptCapture.Create;
    try
      GArgs := RunSend(UTF8Decode(GAefosDir), True, GCap);
      Check(ArgsHave(GArgs, '--mcp-config'),
        'agent+host wires --mcp-config (McpConfigPath non-empty)');
      Check(ArgsContain(GArgs, 'aefos-mcp.json'),
        'the --mcp-config path is the generated aefos-mcp.json');
      Check(ArgsHave(GArgs, 'mcp__aefos-lazarus'),
        'AgentMode routed: dynamic --allowedTools authorizes mcp__aefos-lazarus');
      Check(not ArgsHave(GArgs, 'mcp__aefos'),
        'the legacy bare mcp__aefos is NOT emitted (distinct-name rename)');
      Check(ArgsHave(GArgs, 'mcp__my-extra'),
        'ExtraMcpNames threaded: the user extra is pre-authorized');
      Check(FileExists(GGlobalCfg)
        and (Pos('-Session', TFile.ReadAllText(GGlobalCfg, TEncoding.UTF8)) > 0),
        'aefos-mcp.json written with a -Session (McpSession non-empty)');
      Check(not GCap.Has('local models'),
        'no "local models only" notice when the CLI is genuinely agentic');
    finally
      GCap.Free;
    end;

    // === (b) Claude + Agent + host DOWN (honest degrade) ==================
    Writeln('-- (b) Claude + Agent, host DOWN --');
    GCap := TScriptCapture.Create;
    try
      GArgs := RunSend(UTF8Decode(GAefosDir), False, GCap);
      Check(not ArgsHave(GArgs, '--mcp-config'),
        'host down: NO --mcp-config (McpConfigPath empty)');
      Check(ArgsHave(GArgs, '--disallowedTools')
        and ArgsHave(GArgs, 'mcp__aefos-lazarus'),
        'host down: plain-chat branch (AgentMode=False, mcp__aefos-lazarus disallowed)');
      Check(GCap.Has('local models'),
        'host down: the honest "local models only" notice DID appear');
    finally
      GCap.Free;
    end;

    // === (c) Gemini + Agent + host UP (false-success fix) =================
    Writeln('-- (c) Gemini + Agent, host UP --');
    if FileExists(GSettings) then
      SysUtils.DeleteFile(GSettings);
    WriteConfig(GAppData + '\Aefos', 'gemini', GEchoPath);
    GCap := TScriptCapture.Create;
    try
      GArgs := RunSend(UTF8Decode(GAefosDir), True, GCap);
      Check(ArgsHave(GArgs, '--allowed-mcp-server-names')
        and ArgsHave(GArgs, 'aefos-lazarus'),
        'Gemini driver emits --allowed-mcp-server-names aefos-lazarus');
      Check(FileExists(GSettings),
        'EnsureGeminiConfig wrote ~/.gemini/settings.json (sandboxed)');
      if FileExists(GSettings) then
      begin
        GSettings := TFile.ReadAllText(GSettings, TEncoding.UTF8);
        Check((Pos('"aefos-lazarus"', GSettings) > 0)
          and (Pos('mcpServers', GSettings) > 0),
          'settings.json declares the aefos-lazarus MCP server under mcpServers');
        Check(Pos('mcp-bridge', GSettings) > 0,
          'the aefos-lazarus server points at the shared bridge (no false-success)');
      end;
    finally
      GCap.Free;
    end;

    // === (d) Codex + Agent + host UP (the original Codex-zero-tools path) ==
    Writeln('-- (d) Codex + Agent, host UP --');
    WriteConfig(GAppData + '\Aefos', 'codex', GEchoPath);
    GCap := TScriptCapture.Create;
    try
      GArgs := RunSend(UTF8Decode(GAefosDir), True, GCap);
      Check(ArgsHave(GArgs, '--sandbox') and ArgsHave(GArgs, 'danger-full-access'),
        'Codex lifts the sandbox so the MCP tool call is not auto-denied');
      Check(ArgsContain(GArgs, 'mcp_servers.aefos-lazarus.command'),
        'Codex -c names the DISTINCT server key mcp_servers.aefos-lazarus');
      Check(not ArgsContain(GArgs, 'mcp_servers.aefos.command'),
        'the legacy bare mcp_servers.aefos is NOT emitted');
      Check(ArgsContain(GArgs, 'mcp-bridge') and ArgsContain(GArgs, '-Session'),
        'Codex -c args point powershell at the bridge with a -Session');
      Check(ArgsContain(GArgs, '"-Session","lazarus"'),
        'the -c bridge session is lazarus (the host pipe the bridge dials)');
    finally
      GCap.Free;
    end;
  finally
    TAefosLazAgentGate.InstallMcpHostProvider(nil);
    GFakeHostRef := nil;
  end;

  Writeln;
  if GFailures = 0 then
  begin
    Writeln('DISPATCH-CONTEXT PROOF: ALL PASSED');
    Halt(0);
  end;
  Writeln('DISPATCH-CONTEXT PROOF: ', GFailures, ' FAILED');
  Halt(1);
end.
