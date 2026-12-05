program commandsurface_test;

{$mode delphi}{$H+}
{$APPTYPE CONSOLE}

{ Headless proof of the Lazarus chat COMMAND SURFACE wiring
  (Aefos.Lazarus.ChatController), driven exactly as the WebView2 bridge would --
  HandleHostMessage('<msg>') -- with a nil WebView and the OnScript capture seam
  (the diagnostic hook the proof form uses). No LCL widgetset, no WebView2, no
  network: it asserts the Pascal->JS render protocol each header icon / chip /
  picker / MCP message produces, so the owner's "the icons do nothing" complaint
  is proven fixed at the wire level (the DOM effect is his visual live-verify).

  Asserted, per surface item:
    * cmd:picker      -> dsSetCommands with a NON-EMPTY built-in list.
    * action:explain  -> dsPrefillInput('/explain ').
    * hdr:settings    -> the composed OnOpenSettings fires (IDE Options deep-link).
    * hdr:sessions    -> dsShowSessions carrying a pre-seeded session's title.
    * session:resume: -> dsReplay carrying that session's message text.
    * hdr:newsession  -> dsResetThread (fresh session).
    * mcp:open        -> dsShowMcp (the servers modal).

  The store is pointed at a temp root (never the user's %APPDATA%\Aefos), pre-seeded
  through the same store the controller reads. Exit 0 = all pass. }

uses
  Interfaces,   // the LCL widgetset (nogui in this headless build) -- satisfies
                // the WSRegister* the LCL controls the controller references pull
                // in; no window is ever created (the WebView is nil).
  SysUtils,
  Classes,
  LazUTF8,
  Aefos.Compat.IO,
  Aefos.Lazarus.SessionStore,
  Aefos.Lazarus.ChatController;

type
  // OnScript / OnOpenSettings sinks must be `of object` (FPC: no closures).
  TCapture = class
    Scripts: TStringList;
    SettingsFired: Boolean;
    constructor Create;
    destructor Destroy; override;
    procedure OnScript(const AScript: string);
    procedure OnSettings;
    function Has(const ANeedle: string): Boolean;
    procedure Clear;
  end;

constructor TCapture.Create;
begin
  inherited Create;
  Scripts := TStringList.Create;
end;

destructor TCapture.Destroy;
begin
  Scripts.Free;
  inherited Destroy;
end;

procedure TCapture.OnScript(const AScript: string);
begin
  Scripts.Add(AScript);
end;

procedure TCapture.OnSettings;
begin
  SettingsFired := True;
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

var
  LRoot: UnicodeString;
  LCtrl: TAefosLazChatController;
  LCap: TCapture;
  LSeedStore: IAefosLazSessionStore;
  LSeed: TAefosSessionEntry;
  LSeedId: UnicodeString;

begin
  LRoot := TPath.Combine(TPath.GetTempPath,
    'aefos-cmdtest-' + FormatDateTime('hhnnsszzz', Now));
  ForceDirectories(UTF8Encode(LRoot));
  Writeln('== Aefos Lazarus command-surface proof ==');
  Writeln('root: ', UTF8Encode(LRoot));

  // Pre-seed one session through the SAME store the controller reads.
  LSeedId := NewSessionId;
  LSeed := Default(TAefosSessionEntry);
  LSeed.Id := LSeedId;
  LSeed.Title := 'Seeded conversation';
  LSeed.Created := Now;
  LSeed.Updated := Now;
  LSeed.Count := 1;
  LSeed.Messages := [TAefosSessionMessage.New('user', 'remember this line')];
  LSeedStore := TAefosLazJsonSessionStore.Create(LRoot);
  LSeedStore.Save(LSeed);

  LCap := TCapture.Create;
  // nil WebView: the controller's _Run still fires OnScript (the capture seam),
  // and every command-surface handler guards the (nil) FWeb via _Run -- so the
  // whole JS render protocol is asserted without a DOM.
  LCtrl := TAefosLazChatController.Create(nil);
  try
    LCtrl.ConfigRoot := LRoot;
    LCtrl.OnScript := LCap.OnScript;
    LCtrl.OnOpenSettings := LCap.OnSettings;

    // cmd:picker -> non-empty dsSetCommands from the shared built-ins.
    LCap.Clear;
    LCtrl.HandleHostMessage('cmd:picker');
    Check(LCap.Has('dsSetCommands'), 'cmd:picker emits dsSetCommands');
    Check(LCap.Has('new-project') and LCap.Has('explain'),
      'picker list carries the built-ins (non-empty)');

    // action:explain -> dsPrefillInput('/explain ').
    LCap.Clear;
    LCtrl.HandleHostMessage('action:explain');
    Check(LCap.Has('dsPrefillInput') and LCap.Has('/explain '),
      'action:explain prefills the composer with /explain');

    // hdr:settings -> the composed callback fires.
    LCap.SettingsFired := False;
    LCtrl.HandleHostMessage('hdr:settings');
    Check(LCap.SettingsFired, 'hdr:settings fires OnOpenSettings');

    // hdr:sessions -> dsShowSessions carrying the seeded title.
    LCap.Clear;
    LCtrl.HandleHostMessage('hdr:sessions');
    Check(LCap.Has('dsShowSessions'), 'hdr:sessions emits dsShowSessions');
    Check(LCap.Has('Seeded conversation'),
      'sessions panel lists the seeded session');

    // session:resume:<id> -> dsReplay carrying the seeded message.
    LCap.Clear;
    LCtrl.HandleHostMessage('session:resume:' + UTF16ToUTF8(LSeedId));
    Check(LCap.Has('dsReplay'), 'session:resume emits dsReplay');
    Check(LCap.Has('remember this line'),
      'resume replays the stored conversation');

    // hdr:newsession -> dsResetThread (fresh session).
    LCap.Clear;
    LCtrl.HandleHostMessage('hdr:newsession');
    Check(LCap.Has('dsResetThread'), 'hdr:newsession resets the thread');

    // mcp:open -> dsShowMcp (the servers modal).
    LCap.Clear;
    LCtrl.HandleHostMessage('mcp:open');
    Check(LCap.Has('dsShowMcp'), 'mcp:open shows the MCP servers modal');

    // /mcp typed as a send -> intercepted to the modal (not dispatched).
    LCap.Clear;
    LCtrl.HandleHostMessage('send:/mcp');
    Check(LCap.Has('dsShowMcp') and (not LCap.Has('dsUser')),
      'the /mcp built-in opens the modal instead of sending a chat turn');
  finally
    LCtrl.Free;
    LCap.Free;
  end;

  try
    TDirectory.Delete(LRoot, True);
  except
  end;

  Writeln('');
  if GFailures = 0 then
  begin
    Writeln('RESULT: PASS (all checks)');
    Halt(0);
  end
  else
  begin
    Writeln('RESULT: FAIL (', GFailures, ' check(s))');
    Halt(1);
  end;
end.
