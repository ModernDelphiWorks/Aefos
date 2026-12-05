program commandsystem_test;

{$mode delphi}{$H+}
{$APPTYPE CONSOLE}

{ Headless proof of the Lazarus USER-COMMAND system (/command):
  Aefos.Lazarus.CommandRegistry (the .aefos\commands store, shared byte-compatibly
  with the RAD Studio plugin) + its wiring in Aefos.Lazarus.ChatController.

  Two layers, all sandboxed to a temp dir so the user's real project / %USERPROFILE%
  catalogue is NEVER touched:

    1. REGISTRY (pure): SaveCommand(global) -> the on-disk COMMAND.md exists at
       <root>\.aefos\commands\<name>\COMMAND.md, is UTF-8 with NO BOM and the exact
       frontmatter+body the Delphi registry writes; List surfaces it; LoadBody
       returns the prompt (what /name expands to).

    2. CONTROLLER (the wire the WebView2 bridge drives -- HandleHostMessage):
       * send:/command   -> dsShowCommandEditor (isNew), NOT a chat turn (no dsUser).
       * command:save:<json> (global scope, sandboxed) -> the registry file is
         written and a confirmation renders.
       * cmd:picker      -> dsSetCommands lists the built-ins AND the saved command
         (badge "command").
       * command:list    -> dsSetCommandList carries the saved command.
       * command:load:<n>-> dsShowCommandEditor prefilled with the saved prompt.
       * send:/<name>    -> NOT a modal; a real turn whose DISPATCHED PROMPT is the
         command's body (the /name expansion), while the user bubble keeps /name.

  The controller's catalogue roots are pointed at the sandbox via the test-only
  CommandGlobalRoot / CommandProjectRoot overrides. A fake ICLIDispatcher captures
  the TDispatchRequest.Prompt the controller built, so the expansion is asserted end
  to end. Exit 0 = all pass. }

uses
  Interfaces,   // the LCL widgetset (nogui) -- the controller's LCL refs need it
  SysUtils,
  Classes,
  LazUTF8,
  Aefos.Compat.IO,
  Aefos.OTA.Chat.Core.Dispatcher.Types,
  Aefos.OTA.Chat.Core.CLIDispatcher,
  Aefos.Lazarus.CommandRegistry,
  Aefos.Lazarus.ChatController;

type
  // Catalogue-root resolvers for the direct registry test (of object -- no closures).
  TRoots = class
    ProjectRoot: string;
    GlobalRoot: string;
    function Project: string;
    function Global: string;
  end;

  // Captures the dsXxx render calls (Pascal -> JS) so the modal/picker wire can be
  // asserted without a DOM.
  TCapture = class
    Scripts: TStringList;
    Sends: TStringList;
    constructor Create;
    destructor Destroy; override;
    procedure OnScript(const AScript: string);
    procedure OnSend(const AText: string);
    function Has(const ANeedle: string): Boolean;
    procedure Clear;
  end;

  // No-op run handle so a send settles without a real child.
  TFakeRun = class(TInterfacedObject, IDispatcherRunHandle)
  public
    function IsRunning: Boolean;
    procedure Cancel;
    function WaitFor(const ATimeoutMs: Cardinal): Boolean;
    function RunId: TGUID;
  end;

  // Captures the prompt the controller dispatched (the expansion under test).
  TFakeDispatcher = class(TInterfacedObject, ICLIDispatcher)
  public
    LastPrompt: UnicodeString;
    Dispatched: Boolean;
    function Dispatch(const ARequest: TDispatchRequest;
      const AOnOutput: TDispatcherChunkCallback;
      const AOnComplete: TDispatcherCompleteCallback;
      const AOnError: TDispatcherErrorCallback): IDispatcherRunHandle;
  end;

function TRoots.Project: string;
begin
  Result := ProjectRoot;
end;

function TRoots.Global: string;
begin
  Result := GlobalRoot;
end;

constructor TCapture.Create;
begin
  inherited Create;
  Scripts := TStringList.Create;
  Sends := TStringList.Create;
end;

destructor TCapture.Destroy;
begin
  Scripts.Free;
  Sends.Free;
  inherited Destroy;
end;

procedure TCapture.OnScript(const AScript: string);
begin
  Scripts.Add(AScript);
end;

procedure TCapture.OnSend(const AText: string);
begin
  Sends.Add(AText);
end;

function TCapture.Has(const ANeedle: string): Boolean;
var
  LI: Integer;
begin
  Result := False;
  for LI := 0 to Scripts.Count - 1 do
    if Pos(ANeedle, Scripts[LI]) > 0 then
      Exit(True);
end;

procedure TCapture.Clear;
begin
  Scripts.Clear;
  Sends.Clear;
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
begin
  LastPrompt := ARequest.Prompt;
  Dispatched := True;
  Result := TFakeRun.Create;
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

// Writes <root>\.aefos\config.json with an executor + a real (existing) path so
// ResolveCLIBinary succeeds and the dispatch reaches the fake dispatcher.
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

// Raw bytes of a file (for the no-BOM assertion).
function ReadBytes(const APath: string): TBytes;
var
  LStream: TFileStream;
begin
  LStream := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, LStream.Size);
    if LStream.Size > 0 then
      LStream.ReadBuffer(Result[0], LStream.Size);
  finally
    LStream.Free;
  end;
end;

function ReadText(const APath: string): string;
var
  LB: TBytes;
begin
  LB := ReadBytes(APath);
  SetLength(Result, Length(LB));
  if Length(LB) > 0 then
    Move(LB[0], Result[1], Length(LB));
end;

var
  GTempRoot: string;
  GGlobalRoot: string;    // stands in for %USERPROFILE% (the global catalogue root)
  GAppData: string;       // the controller ConfigRoot (config.json + aefos.db)
  GEchoPath: string;
  GRoots: TRoots;
  GReg: TAefosLazCommandRegistry;
  GList: TArray<TAefosLazCommandMeta>;
  GBody: string;
  GCmdFile: string;
  GBytes: TBytes;
  GContent: string;
  GErr: string;
  GOk: Boolean;
  GCap: TCapture;
  GCtrl: TAefosLazChatController;
  GDisp: TFakeDispatcher;
  GOnScript: TAefosChatScriptEvent;
  GOnSend: TAefosChatSendEvent;

begin
  Writeln('== Aefos Lazarus user-command (/command) proof ==');
  GEchoPath := ExtractFilePath(ParamStr(0)) + 'echocli.exe';
  if not FileExists(GEchoPath) then
    GEchoPath := ParamStr(0);   // any existing file resolves as executor_path

  GTempRoot := IncludeTrailingPathDelimiter(GetTempDir) + 'aefos-cmdsys-'
    + IntToStr(GetProcessID);
  GGlobalRoot := IncludeTrailingPathDelimiter(GTempRoot) + 'global';
  GAppData := IncludeTrailingPathDelimiter(GTempRoot) + 'appdata';
  ForceDirectories(GGlobalRoot);
  ForceDirectories(GAppData);
  Writeln('sandbox: ', GTempRoot);

  // === 1. REGISTRY (pure) ================================================
  Writeln('-- registry: save -> list -> loadbody, byte format --');
  GRoots := TRoots.Create;
  GRoots.ProjectRoot := '';          // no project in this layer -> global only
  GRoots.GlobalRoot := GGlobalRoot;
  GReg := TAefosLazCommandRegistry.Create(GRoots.Project, GRoots.Global);
  try
    GOk := GReg.SaveCommand('greet', 'Say hello to the user',
      'Greet the developer warmly and offer help.', lcsGlobal, GErr);
    Check(GOk, 'SaveCommand(global) succeeds (' + GErr + ')');

    GCmdFile := IncludeTrailingPathDelimiter(GGlobalRoot)
      + '.aefos\commands\greet\COMMAND.md';
    Check(FileExists(GCmdFile),
      'COMMAND.md is at <root>\.aefos\commands\greet\ (Delphi-compatible path)');

    if FileExists(GCmdFile) then
    begin
      GBytes := ReadBytes(GCmdFile);
      Check((Length(GBytes) < 3) or not ((GBytes[0] = $EF)
        and (GBytes[1] = $BB) and (GBytes[2] = $BF)),
        'COMMAND.md has NO UTF-8 BOM (byte-compatible with the Delphi registry)');
      GContent := ReadText(GCmdFile);
      Check((Pos('name: greet', GContent) > 0)
        and (Pos('description: Say hello to the user', GContent) > 0),
        'frontmatter carries name + description');
      Check(Pos('Greet the developer warmly', GContent) > 0,
        'the body carries the prompt instructions');
      Check((Length(GContent) >= 4) and (Copy(GContent, 1, 4) = '---' + #10),
        'file opens with the --- frontmatter delimiter + LF');
    end;

    GList := GReg.List;
    Check((Length(GList) = 1) and (GList[0].Name = 'greet')
      and (GList[0].Scope = lcsGlobal), 'List surfaces the saved global command');

    GBody := '';
    Check(GReg.LoadBody('greet', GBody)
      and (Pos('Greet the developer warmly', GBody) > 0),
      'LoadBody returns the prompt body (what /greet expands to)');

    GBody := '';
    Check(not GReg.LoadBody('does-not-exist', GBody),
      'LoadBody(unknown) reports not-found');

    // Invalid name is rejected before any file is written.
    Check(not GReg.SaveCommand('Bad Name!', 'x', 'y', lcsGlobal, GErr),
      'SaveCommand rejects an invalid slug');
    // Project scope with no project root is rejected honestly.
    Check(not GReg.SaveCommand('proj', 'x', 'y', lcsProject, GErr),
      'SaveCommand(project) with no project root is rejected');
  finally
    GReg.Free;
    GRoots.Free;
  end;

  // Fresh catalogue for the controller layer so its own saved command is the
  // observable one (delete the registry-layer file first).
  try
    TDirectory.Delete(IncludeTrailingPathDelimiter(GGlobalRoot) + '.aefos', True);
  except
  end;

  // === 2. CONTROLLER (the WebView2 wire) =================================
  Writeln('-- controller: /command modal + save + picker + list + load --');
  WriteConfig(GAppData, 'claude', GEchoPath);
  GCap := TCapture.Create;
  GCtrl := TAefosLazChatController.Create(nil);
  try
    GCtrl.ConfigRoot := UTF8Decode(GAppData);
    GCtrl.CommandGlobalRoot := UTF8Decode(GGlobalRoot);
    GCtrl.CommandProjectRoot := '';   // no project -> "This project" unavailable
    GOnScript := GCap.OnScript;
    GCtrl.OnScript := GOnScript;
    GOnSend := GCap.OnSend;
    GCtrl.OnSend := GOnSend;

    // /command -> the editor modal, NOT a chat turn.
    GCap.Clear;
    GCtrl.HandleHostMessage('send:/command');
    Check(GCap.Has('dsShowCommandEditor') and GCap.Has('"isNew":true'),
      'send:/command opens the command editor (isNew)');
    Check(not GCap.Has('dsUser'),
      '/command is intercepted, never echoed as a chat turn');

    // /prompt alias -> same modal.
    GCap.Clear;
    GCtrl.HandleHostMessage('send:/prompt');
    Check(GCap.Has('dsShowCommandEditor'), 'the /prompt alias opens the editor too');

    // command:save (global) -> the registry writes it.
    GCap.Clear;
    GCtrl.HandleHostMessage('command:save:'
      + '{"name":"deploy","description":"Deploy steps",'
      + '"prompt":"List the deploy steps in order.","scope":"global"}');
    Check(FileExists(IncludeTrailingPathDelimiter(GGlobalRoot)
      + '.aefos\commands\deploy\COMMAND.md'),
      'command:save persisted the command through the registry');
    Check(GCap.Has('saved'), 'the save renders a confirmation line');

    // cmd:picker -> built-ins PLUS the saved command (badge "command").
    GCap.Clear;
    GCtrl.HandleHostMessage('cmd:picker');
    Check(GCap.Has('dsSetCommands'), 'cmd:picker emits dsSetCommands');
    Check(GCap.Has('new-project'), 'picker still lists the built-ins');
    Check(GCap.Has('deploy') and GCap.Has('"badge":"command"'),
      'picker now lists the saved user command (badge "command")');

    // command:list -> the edit-existing dropdown carries it.
    GCap.Clear;
    GCtrl.HandleHostMessage('command:list');
    Check(GCap.Has('dsSetCommandList') and GCap.Has('deploy'),
      'command:list feeds the "Edit existing" dropdown with the saved command');

    // command:load -> re-open the editor prefilled with the saved prompt.
    GCap.Clear;
    GCtrl.HandleHostMessage('command:load:deploy');
    Check(GCap.Has('dsShowCommandEditor') and GCap.Has('"isNew":false'),
      'command:load re-opens the editor for editing');
    Check(GCap.Has('List the deploy steps'),
      'the editor is prefilled with the stored prompt');
  finally
    GCtrl.Free;
    GCap.Free;
  end;

  // === 3. /name EXPANSION at dispatch ====================================
  Writeln('-- controller: /name dispatches the command body --');
  GCap := TCapture.Create;
  GDisp := TFakeDispatcher.Create;
  GCtrl := TAefosLazChatController.Create(nil);
  try
    GCtrl.ConfigRoot := UTF8Decode(GAppData);
    GCtrl.CommandGlobalRoot := UTF8Decode(GGlobalRoot);
    GOnScript := GCap.OnScript;
    GCtrl.OnScript := GOnScript;
    GOnSend := GCap.OnSend;
    GCtrl.OnSend := GOnSend;
    GCtrl.TestCliDispatcher := GDisp;

    GCtrl.HandleHostMessage('send:/deploy');
    Check(GDisp.Dispatched, '/deploy reached the CLI dispatcher (a real turn)');
    Check(Pos('List the deploy steps', UTF16ToUTF8(GDisp.LastPrompt)) > 0,
      'the DISPATCHED prompt is the command body (the /name expansion)');
    Check(Pos('/deploy', UTF16ToUTF8(GDisp.LastPrompt)) = 0,
      'the raw /deploy is NOT sent as the prompt');
    Check(GCap.Sends.IndexOf('/deploy') >= 0,
      'the user bubble/history keeps the raw /deploy (OnSend saw it)');
  finally
    GCtrl.TestCliDispatcher := nil;
    GCtrl.Free;
    GCap.Free;
  end;

  try
    TDirectory.Delete(GTempRoot, True);
  except
  end;

  Writeln;
  if GFailures = 0 then
  begin
    Writeln('COMMAND-SYSTEM PROOF: ALL PASSED');
    Halt(0);
  end;
  Writeln('COMMAND-SYSTEM PROOF: ', GFailures, ' FAILED');
  Halt(1);
end.
