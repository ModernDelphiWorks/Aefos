unit Aefos.Db.Connections;

{
  The IDE's FireDAC connection-def store, read from OUTSIDE the IDE
  (feat/ota-db-tools).

  The whole reason this server is a separate .exe: a native database driver
  loaded into the RAD Studio process can take the IDE down with it (an AV in a
  vendor client library) or freeze it (a slow query on the main thread). Aefos
  ACTS inside the IDE; this process merely KNOWS. So we read the very same
  FDConnectionDefs.ini the Data Explorer writes, and open connections BY NAME —
  we never hold the user's credentials ourselves.

  Secrets: a connection def routinely carries a password. It must NEVER reach the
  agent. DbIsSecretParam is the single choke point, applied when building the
  params map — see the deny-list, and note it errs toward hiding.
}

interface

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  FireDAC.Stan.Intf,
  FireDAC.Stan.Def,
  FireDAC.Stan.Option,
  FireDAC.Stan.Error,
  FireDAC.Comp.Client,
  Aefos.Db.Types;

const
  // Hard bound on TFDConnection.Open. A dead/firewalled host can otherwise hang
  // the driver's native connect for its own (long or effectively infinite)
  // default, freezing the agent — which is the exact thing this out-of-process
  // design promises NOT to do.
  DB_DEFAULT_CONNECT_TIMEOUT_SECONDS = 15;

type
  EDbConnectTimeout = class(Exception);

  TDbConnections = class
  private
    FDefsFile: string;
    FLoaded: Boolean;
    FConnectTimeoutSeconds: Integer;
    procedure _EnsureLoaded;
    function _FilteredParams(
      const ADef: IFDStanConnectionDef): TArray<TDbNameValue>;
  public
    // ADefsFile = '' -> use FireDAC's own resolution (the IDE's file, found via
    // the FireDAC registry key). A non-empty path overrides it, which is how the
    // headless test points the server at a throwaway ini.
    constructor Create(const ADefsFile: string = '');
    // The file we are actually reading. Empty when FireDAC resolves to nothing.
    function DefsFilePath: string;
    function DefsFileExists: Boolean;
    function List: TArray<TDbConnectionInfo>;
    function Exists(const AName: string): Boolean;
    // Opens by def NAME. The caller owns the returned connection. Raises
    // EDbConnectTimeout when the open does not complete within the bound.
    function Open(const AName: string): TFDConnection;
    property ConnectTimeoutSeconds: Integer
      read FConnectTimeoutSeconds write FConnectTimeoutSeconds;
  end;

// True when AKey names a credential/secret that must not leave this process.
function DbIsSecretParam(const AKey: string): Boolean;

const
  // Returned to the agent when there is nothing configured — actionable, not a
  // stack trace (this is a normal state on a fresh machine, not an error).
  DB_NO_CONNECTIONS_HINT =
    'no FireDAC connection is configured; add one in the IDE''s Data Explorer ' +
    '(View > Tool Windows > Data Explorer), then retry.';

implementation

const
  CSecretKeys: array[0..7] of string = (
    'PASSWORD', 'PWD', 'PASS', 'OLDPASSWORD', 'NEWPASSWORD',
    'SECRET', 'TOKEN', 'APIKEY');

function DbIsSecretParam(const AKey: string): Boolean;
var
  LKey: string;
  LIndex: Integer;
begin
  Result := False;
  LKey := UpperCase(Trim(AKey));
  for LIndex := Low(CSecretKeys) to High(CSecretKeys) do
    if LKey = CSecretKeys[LIndex] then
      Exit(True);
  // Belt and braces: anything that merely CONTAINS 'PASSWORD' is hidden too.
  if Pos('PASSWORD', LKey) > 0 then
    Result := True;
end;

{ TDbConnections }

constructor TDbConnections.Create(const ADefsFile: string);
begin
  inherited Create;
  FDefsFile := ADefsFile;
  FLoaded := False;
  FConnectTimeoutSeconds := DB_DEFAULT_CONNECT_TIMEOUT_SECONDS;
end;

procedure TDbConnections._EnsureLoaded;
begin
  if FLoaded then
    Exit;
  FDManager.Close;
  if FDefsFile <> '' then
    FDManager.ConnectionDefFileName := FDefsFile;
  FDManager.ConnectionDefFileAutoLoad := False;
  FDManager.ConnectionDefs.Clear;
  // A missing file is NOT an error — it is an unconfigured machine. Degrade to
  // an empty list; the tool layer turns that into the actionable hint.
  if TFile.Exists(DefsFilePath) then
    FDManager.LoadConnectionDefFile;
  FLoaded := True;
end;

function TDbConnections.DefsFilePath: string;
begin
  if FDefsFile <> '' then
    Result := FDefsFile
  else
    Result := FDManager.ActualConnectionDefFileName;
end;

function TDbConnections.DefsFileExists: Boolean;
begin
  Result := TFile.Exists(DefsFilePath);
end;

function TDbConnections.List: TArray<TDbConnectionInfo>;
var
  LNames: TStringList;
  LIndex: Integer;
  LDef: IFDStanConnectionDef;
  LInfo: TDbConnectionInfo;
begin
  Result := nil;
  _EnsureLoaded;
  LNames := TStringList.Create;
  try
    FDManager.GetConnectionNames(LNames);
    for LIndex := 0 to LNames.Count - 1 do
    begin
      LDef := FDManager.ConnectionDefs.FindConnectionDef(LNames[LIndex]);
      if LDef = nil then
        Continue;
      LInfo := Default(TDbConnectionInfo);
      LInfo.Name := LDef.Name;
      LInfo.DriverID := LDef.Params.DriverID;
      LInfo.Database := LDef.Params.Database;
      LInfo.Server := LDef.Params.Values['Server'];
      LInfo.UserName := LDef.Params.UserName;
      // Persistence is exposed as a style, not a flag: atPersistent = saved in
      // the ini (what the Data Explorer writes); atPrivate/atTemporary are not.
      LInfo.Persistent := LDef.Style = atPersistent;
      // The full param set, MINUS secrets. This is the live use of the secret
      // filter: db_list_connections surfaces these, so DbIsSecretParam is the
      // one thing standing between the def's password and the agent.
      LInfo.Params := _FilteredParams(LDef);
      Result := Result + [LInfo];
    end;
  finally
    LNames.Free;
  end;
end;

function TDbConnections.Exists(const AName: string): Boolean;
begin
  _EnsureLoaded;
  Result := FDManager.ConnectionDefs.FindConnectionDef(AName) <> nil;
end;

function TDbConnections._FilteredParams(
  const ADef: IFDStanConnectionDef): TArray<TDbNameValue>;
var
  LIndex: Integer;
  LKey: string;
  LPair: TDbNameValue;
begin
  Result := nil;
  for LIndex := 0 to ADef.Params.Count - 1 do
  begin
    LKey := ADef.Params.Names[LIndex];
    if LKey = '' then
      Continue;
    if DbIsSecretParam(LKey) then
      Continue;   // the secret never leaves this process
    LPair.Name := LKey;
    LPair.Value := ADef.Params.ValueFromIndex[LIndex];
    Result := Result + [LPair];
  end;
end;

type
  // Runs TFDConnection.Open on its own thread so the caller can BOUND the wait.
  // A native driver's connect against a dead host cannot be interrupted, so on
  // timeout we walk away and let the thread free the connection when it finally
  // returns — ownership handed off under a lock so neither side double-frees and
  // neither side leaks (see the state handshake below).
  TDbOpenThread = class(TThread)
  private
    FConn: TFDConnection;
    FError: string;
    FSucceeded: Boolean;
    FLock: TRTLCriticalSection;
    FThreadDone: Boolean;
    FMainGaveUp: Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(const AConn: TFDConnection);
    destructor Destroy; override;
    // Called by the caller after a timeout. Returns True when the CALLER now owns
    // both FConn and this thread object (the thread had already finished); False
    // when the THREAD will free both itself (FreeOnTerminate) and FConn.
    function MainGiveUp: Boolean;
    property Conn: TFDConnection read FConn;
    property Error: string read FError;
    property Succeeded: Boolean read FSucceeded;
  end;

constructor TDbOpenThread.Create(const AConn: TFDConnection);
begin
  FConn := AConn;
  InitializeCriticalSection(FLock);
  inherited Create(False);   // start at once
end;

destructor TDbOpenThread.Destroy;
begin
  inherited;
  DeleteCriticalSection(FLock);
end;

procedure TDbOpenThread.Execute;
var
  LGaveUp: Boolean;
begin
  try
    FConn.Open;
    FSucceeded := True;
  except
    on E: Exception do
      FError := E.Message;
  end;
  EnterCriticalSection(FLock);
  try
    FThreadDone := True;
    LGaveUp := FMainGaveUp;   // did the caller already time out and walk away?
  finally
    LeaveCriticalSection(FLock);
  end;
  // If the caller gave up before we finished, WE own the connection now.
  if LGaveUp then
    FConn.Free;
end;

function TDbOpenThread.MainGiveUp: Boolean;
begin
  EnterCriticalSection(FLock);
  try
    FMainGaveUp := True;
    if FThreadDone then
      // The thread already finished; it saw FMainGaveUp=False and freed nothing.
      // The caller owns both the connection and this thread object.
      Result := True
    else
    begin
      // Still running inside the native open. It will free FConn (Execute sees
      // FMainGaveUp) and free ITSELF once it terminates.
      Result := False;
      FreeOnTerminate := True;
    end;
  finally
    LeaveCriticalSection(FLock);
  end;
end;

function TDbConnections.Open(const AName: string): TFDConnection;
var
  LConn: TFDConnection;
  LThread: TDbOpenThread;
  LTimeoutMs: Cardinal;
  LWait: DWORD;
  LError: string;
  LCallerOwns: Boolean;
begin
  _EnsureLoaded;
  LConn := TFDConnection.Create(nil);
  LConn.ConnectionDefName := AName;
  // Never prompt: there is no UI in this process, and a prompt would hang the
  // stdio pump forever with the agent waiting on a frame that never comes.
  LConn.LoginPrompt := False;
  // Best-effort NATIVE bound: drivers that honour the common LoginTimeout param
  // (PG/MySQL/MSSQL/IB...) fail fast on their own. SQLite and some clients ignore
  // it — which is why the thread bound below is the real guarantee.
  if FConnectTimeoutSeconds > 0 then
    LConn.Params.Values['LoginTimeout'] := IntToStr(FConnectTimeoutSeconds);

  if FConnectTimeoutSeconds <= 0 then
  begin
    // Timeout disabled: open inline (used only where a bound is not wanted).
    try
      LConn.Open;
      Exit(LConn);
    except
      LConn.Free;
      raise;
    end;
  end;

  LTimeoutMs := Cardinal(FConnectTimeoutSeconds) * 1000;
  LThread := TDbOpenThread.Create(LConn);
  try
    LWait := WaitForSingleObject(LThread.Handle, LTimeoutMs);
    if LWait = WAIT_OBJECT_0 then
    begin
      LThread.WaitFor;   // Execute has returned; result fields are settled
      if LThread.Succeeded then
        Result := LConn
      else
      begin
        LError := LThread.Error;
        LConn.Free;
        raise Exception.Create(LError);
      end;
    end
    else
    begin
      // Timed out: the native open is still running and cannot be interrupted.
      // Hand ownership off. MainGiveUp returns whether the caller must clean up
      // (thread already finished) or the thread self-cleans (still running).
      LCallerOwns := LThread.MainGiveUp;
      if LCallerOwns then
      begin
        LThread.WaitFor;
        LConn.Free;
        LThread.Free;
      end;
      LThread := nil;   // either freed above, or the thread will free itself
      raise EDbConnectTimeout.CreateFmt(
        'connection "%s" did not open within %d s (the database host may be ' +
        'unreachable). Check the host/port and firewall, then retry.',
        [AName, FConnectTimeoutSeconds]);
    end;
  finally
    if LThread <> nil then
      LThread.Free;   // non-timeout success/error paths own the thread object
  end;
end;

end.
