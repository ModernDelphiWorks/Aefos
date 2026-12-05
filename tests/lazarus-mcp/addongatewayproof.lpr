program addongatewayproof;

{$mode delphiunicode}{$H+}

{
  Headless runtime proof of the addon-MCP GATEWAY (Aefos.MCP.AddonGateway) and
  its TMCPServer wiring -- the ESP "aefos install <mcp> -> every agent gets the
  tools" core. No LCL, no IDE, no pipe: it spawns a REAL child MCP server
  (fakeaddon.exe) over stdio and asserts the gateway discovers, namespaces,
  routes, and -- critically -- KILLS the child at teardown (no orphan).

  A throwaway %USERPROFILE% (set by the runner) hosts the aggregate
  .aefos\addons\mcp-servers.json so the developer's real config is never touched.

  Proves:
    1. ListToolsJson spawns the child, discovers `ping`, and namespaces it
       as `faketool__ping`.
    2. OwnsTool routes only the namespaced name.
    3. CallTool forwards to the child and returns its verbatim result (pong).
    4. Shutdown terminates the child process (proven by PID -> not alive).
    5. Through TMCPServer: tools/list splices the namespaced addon tool, and
       tools/call routes to the child.
    6. TMCPServer.Stop drives the gateway Shutdown -> the second child dies too.
}

uses
  Windows,
  SysUtils,
  Classes,
  Aefos.Compat.Json,
  Aefos.MCP.Types,
  Aefos.MCP.Server,
  Aefos.MCP.AddonGateway;

var
  GFailures: Integer = 0;
  GLastFrame: string = '';

procedure Check(const ACond: Boolean; const AWhat: string);
begin
  if ACond then
    WriteLn('  OK    ', AWhat)
  else
  begin
    WriteLn('  FAIL  ', AWhat);
    Inc(GFailures);
  end;
end;

function Has(const AHaystack, ANeedle: string): Boolean;
begin
  Result := Pos(ANeedle, AHaystack) > 0;
end;

function ReadPid(const APidFile: string): DWORD;
var
  LList: TStringList;
begin
  Result := 0;
  if not FileExists(APidFile) then
    Exit;
  LList := TStringList.Create;
  try
    LList.LoadFromFile(APidFile);
    if LList.Count > 0 then
      Result := StrToIntDef(Trim(LList[0]), 0);
  finally
    LList.Free;
  end;
end;

// True when the process with AProcessId is still running.
function ProcessAlive(const AProcessId: DWORD): Boolean;
var
  LHandle: THandle;
  LExit: DWORD;
begin
  Result := False;
  if AProcessId = 0 then
    Exit;
  LHandle := OpenProcess(PROCESS_QUERY_INFORMATION or SYNCHRONIZE, False,
    AProcessId);
  if LHandle = 0 then
    Exit; // gone (or never existed)
  try
    if WaitForSingleObject(LHandle, 0) = WAIT_OBJECT_0 then
      Exit; // signalled = exited
    if GetExitCodeProcess(LHandle, LExit) then
      Result := LExit = STILL_ACTIVE;
  finally
    CloseHandle(LHandle);
  end;
end;

// Polls until AProcessId is dead or the deadline elapses.
function WaitProcessDead(const AProcessId: DWORD; const ATimeoutMs: Cardinal): Boolean;
var
  LDeadline: UInt64;
begin
  LDeadline := GetTickCount64 + ATimeoutMs;
  while ProcessAlive(AProcessId) do
  begin
    if GetTickCount64 >= LDeadline then
      Exit(False);
    Sleep(20);
  end;
  Result := True;
end;

type
  // Capture transport + of-object composition-root seams for TMCPServer (FPC has
  // no closures; the McpHost pattern -- bound methods on a host -- is mirrored).
  TCaptureTransport = class(TInterfacedObject, IMCPTransport)
  public
    procedure Start(const APipeName: string);
    procedure Stop;
    procedure Send(const AFrame: string);
    procedure SetOnFrame(const ACallback: TMCPFrameCallback);
  end;

  THost = class
  public
    function MakeTransport: IMCPTransport;
    procedure Marshal(const AProc: TThreadProcedure);
  end;

procedure TCaptureTransport.Start(const APipeName: string); begin end;
procedure TCaptureTransport.Stop; begin end;
procedure TCaptureTransport.Send(const AFrame: string); begin GLastFrame := AFrame; end;
procedure TCaptureTransport.SetOnFrame(const ACallback: TMCPFrameCallback); begin end;

function THost.MakeTransport: IMCPTransport;
begin
  Result := TCaptureTransport.Create;
end;

procedure THost.Marshal(const AProc: TThreadProcedure);
begin
  if Assigned(AProc) then
    AProc();
end;

// %USERPROFILE%\.aefos\addons\mcp-servers.json
function AggregatePath: string;
begin
  Result := IncludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('USERPROFILE')) +
    '.aefos' + PathDelim + 'addons' + PathDelim + 'mcp-servers.json';
end;

// Writes the aggregate pointing `faketool` at AFakeExe, args=[pidfile]. JSON
// backslashes doubled so the path stays a valid JSON string.
procedure WriteAggregate(const AFakeExe, APidFile: string);
var
  LList: TStringList;
  LExe, LPid: string;
begin
  LExe := StringReplace(AFakeExe, '\', '\\', [rfReplaceAll]);
  LPid := StringReplace(APidFile, '\', '\\', [rfReplaceAll]);
  ForceDirectories(ExtractFilePath(AggregatePath));
  LList := TStringList.Create;
  try
    LList.Text := '{"mcpServers":{"faketool":{"command":"' + LExe +
      '","args":["' + LPid + '"]}}}';
    LList.SaveToFile(AggregatePath);
  finally
    LList.Free;
  end;
end;

var
  LFakeExe, LPidFile, LJson, LRes: string;
  LGateway: IMCPToolGateway;
  LPid1, LPid2: DWORD;
  LHost: THost;
  LFactory: TMCPTransportFactory;
  LMarshal: TMCPMainThreadMarshal;
  LServerObj: TMCPServer;
  LServer: IMCPServer;
begin
  LFakeExe := SysUtils.GetEnvironmentVariable('AEFOS_FAKE_ADDON');
  if (LFakeExe = '') or (not FileExists(LFakeExe)) then
  begin
    WriteLn('FATAL: AEFOS_FAKE_ADDON not set or missing: ', LFakeExe);
    Halt(2);
  end;
  LPidFile := IncludeTrailingPathDelimiter(GetTempDir) +
    'aefos-fakeaddon-' + IntToStr(GetCurrentProcessId) + '.pid';
  DeleteFile(LPidFile);
  WriteAggregate(LFakeExe, LPidFile);

  WriteLn('== Aefos.MCP.AddonGateway proof ==');
  WriteLn('  fake addon = ', LFakeExe);
  WriteLn('  aggregate  = ', AggregatePath);

  // ---- Part 1: the gateway in isolation --------------------------------------
  WriteLn('-- Part 1: gateway direct --');
  LGateway := TMCPAddonGateway.Create;
  LJson := LGateway.ListToolsJson;
  WriteLn('  tools/list json = ', LJson);
  Check(Has(LJson, '"faketool__ping"'), 'namespaced tool faketool__ping listed');
  Check(Has(LJson, 'Ping tool from the fake addon'), 'addon description carried through');
  Check(LGateway.OwnsTool('faketool__ping'), 'OwnsTool routes the namespaced name');
  Check(not LGateway.OwnsTool('ping'), 'OwnsTool does NOT claim the bare name');
  Check(not LGateway.OwnsTool('AddComponent'), 'OwnsTool does NOT claim an OTA tool');

  LPid1 := ReadPid(LPidFile);
  Check(LPid1 <> 0, 'child wrote its PID (it was spawned)');
  Check(ProcessAlive(LPid1), 'child is alive after discovery');

  LRes := LGateway.CallTool('faketool__ping', '{"msg":"hi"}');
  WriteLn('  tools/call result = ', LRes);
  Check(Has(LRes, '"pong"'), 'CallTool routed to the child and returned pong');
  Check(Has(LRes, '"isError":false') or Has(LRes, '"isError" : false'),
    'child result envelope preserved (isError:false)');
  Check(LGateway.CallTool('faketool__nope', '{}') = '',
    'CallTool of an unknown namespaced tool returns empty');

  LGateway.Shutdown;
  Check(WaitProcessDead(LPid1, 4000), 'Shutdown TERMINATED the child (no orphan)');
  LGateway := nil;

  // ---- Part 2: through TMCPServer (splice + route + Stop-driven teardown) -----
  WriteLn('-- Part 2: through TMCPServer --');
  DeleteFile(LPidFile);
  LHost := THost.Create;
  try
    LFactory := LHost.MakeTransport;
    LMarshal := LHost.Marshal;
    // Object ref for InjectFrameForTests (a public class method, not on the
    // interface); the interface ref owns the lifetime -- release via LServer:=nil.
    LServerObj := TMCPServer.Create(LFactory, LMarshal, '0.1.0');
    LServer := LServerObj;
    LServer.SetToolGateway(TMCPAddonGateway.Create);
    LServer.Start('proof'); // sets the capture transport (no real pipe)

    GLastFrame := '';
    LServerObj.InjectFrameForTests(
      '{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}');
    Check(Has(GLastFrame, '"faketool__ping"'),
      'server tools/list splices the namespaced addon tool');

    LPid2 := ReadPid(LPidFile);
    Check(LPid2 <> 0, 'server spawned a child on tools/list');
    Check(ProcessAlive(LPid2), 'server-side child alive');

    GLastFrame := '';
    LServerObj.InjectFrameForTests(
      '{"jsonrpc":"2.0","id":2,"method":"tools/call",' +
      '"params":{"name":"faketool__ping","arguments":{"msg":"hi"}}}');
    Check(Has(GLastFrame, '"pong"'),
      'server tools/call routes the namespaced call to the child');

    LServer.Stop; // must drive the gateway Shutdown
    Check(WaitProcessDead(LPid2, 4000),
      'TMCPServer.Stop killed the addon child (no orphan)');
    LServer := nil;
  finally
    LHost.Free;
  end;

  WriteLn;
  if GFailures = 0 then
  begin
    WriteLn('ADDON-GATEWAY PROOF: ALL PASSED');
    ExitCode := 0;
  end
  else
  begin
    WriteLn('ADDON-GATEWAY PROOF: ', GFailures, ' FAILURE(S)');
    ExitCode := 1;
  end;
end.
