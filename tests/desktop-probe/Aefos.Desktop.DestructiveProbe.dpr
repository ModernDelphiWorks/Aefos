program Aefos.Desktop.DestructiveProbe;

{$APPTYPE CONSOLE}

{
  LIVE PROBE for the Aefos Desktop MCP DESTRUCTIVE pack (PHASE 6).

  SAFE BY CONSTRUCTION: this probe never touches a window of the operator's. It
  spawns its OWN sacrificial process — a second copy of THIS exe launched with
  the '--sacrifice' switch, which just opens a plain top-level window and pumps
  messages — and drives ONLY that, identified by the pid/hwnd it got back from
  CreateProcess (never attach-by-name). Every sacrifice it spawns is terminated
  before the probe exits.

  WHAT IT PROVES — the destructive MECHANISM + the guard leg of the KEY-4 gate:

    1. GUARD LEG. TDesktopGuard.Decide('window_close', ...) with scope + host consent but
       AConfirmed=False => desktop-requires-confirmation. The destructive tier is
       refused until a human confirms — the guard never lets it through on scope
       alone.
    2. KILL (mechanism). TDesktopActions.KillProcess on a sacrifice the probe owns (by its
       known hwnd + pid) actually TERMINATES it — proven by the process handle
       going signalled (WaitForSingleObject => WAIT_OBJECT_0).
    3. CLOSE (mechanism). TDesktopActions.CloseWindow posts WM_CLOSE to a sacrifice's
       window; the window's own WM_DESTROY quits its loop and the process exits.
    4. TOCTOU (H4). TDesktopActions.KillProcess with a WRONG/stale expected pid =>
       desktop-target-changed and NO kill (the sacrifice survives) — a recycled
       pid can never be terminated.

  This exercises the mechanism DIRECTLY (bypassing the consent window, which by
  design needs a real physical human keypress and so cannot run in an unattended
  probe). The FULL tool-layer path (trusted consent window -> confirm -> kill) is
  covered COMPOSED: the consent unit's injected-input rejection is proven by the
  Phase-3 injected-input proof + the pure TDesktopConsent.ConfirmKeyDecision truth table
  (tests\pure), and the act it authorises is proven here. Together they cover the
  end-to-end destructive path without requiring a human in this run.
}

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  Aefos.Desktop.Guard in '..\..\mcps\desktop\Aefos.Desktop.Guard.pas',
  Aefos.Desktop.ReadShape in '..\..\mcps\desktop\Aefos.Desktop.ReadShape.pas',
  Aefos.Desktop.Actions in '..\..\mcps\desktop\Aefos.Desktop.Actions.pas';

const
  SAC_CLASS = 'AefosDestructiveProbeSacrifice';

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

// --- the sacrificial child (a second copy of this exe, --sacrifice) ----------

function _SacrificeWndProc(AHwnd: HWND; AMsg: UINT; AWParam: WPARAM;
  ALParam: LPARAM): LRESULT; stdcall;
begin
  case AMsg of
    WM_DESTROY:
      begin
        // WM_CLOSE (DefWindowProc) destroys the window; we quit the loop here so
        // the sacrificial PROCESS then exits cleanly.
        PostQuitMessage(0);
        Exit(0);
      end;
  end;
  Result := DefWindowProc(AHwnd, AMsg, AWParam, ALParam);
end;

// Runs the sacrifice: a plain visible top-level window with a message loop. Ends
// when its window is closed (WM_CLOSE -> WM_DESTROY -> WM_QUIT) or the process is
// terminated from outside.
procedure _RunSacrifice;
var
  LClass: TWndClass;
  LWnd: HWND;
  LMsg: TMsg;
begin
  FillChar(LClass, SizeOf(LClass), 0);
  LClass.lpfnWndProc := @_SacrificeWndProc;
  LClass.hInstance := HInstance;
  LClass.hCursor := LoadCursor(0, IDC_ARROW);
  LClass.hbrBackground := HBRUSH(COLOR_WINDOW + 1);
  LClass.lpszClassName := SAC_CLASS;
  Winapi.Windows.RegisterClass(LClass);

  LWnd := CreateWindowEx(0, SAC_CLASS,
    'Aefos Destructive Probe SACRIFICE', WS_OVERLAPPEDWINDOW,
    140, 140, 360, 220, 0, 0, HInstance, nil);
  if LWnd = 0 then
    Halt(3);
  ShowWindow(LWnd, SW_SHOW);
  UpdateWindow(LWnd);

  while GetMessage(LMsg, 0, 0, 0) do
  begin
    TranslateMessage(LMsg);
    DispatchMessage(LMsg);
  end;
end;

// --- driver-side helpers -----------------------------------------------------

function _SelfExe: string;
var
  LBuf: array[0..1023] of Char;
  LLen: DWORD;
begin
  LLen := GetModuleFileName(0, LBuf, Length(LBuf));
  SetString(Result, LBuf, LLen);
end;

var
  GEnumPid: DWORD;
  GEnumHwnd: HWND;

function _EnumProc(AWnd: HWND; AParam: LPARAM): BOOL; stdcall;
var
  LPid: DWORD;
begin
  LPid := 0;
  GetWindowThreadProcessId(AWnd, @LPid);
  if (LPid = GEnumPid) and IsWindowVisible(AWnd) and
     (GetWindow(AWnd, GW_OWNER) = 0) then
  begin
    GEnumHwnd := AWnd;
    Exit(False);   // found it — stop enumerating
  end;
  Result := True;
end;

// The visible top-level window owned by APid (polls: the child may take a moment
// to create it). 0 if none appears in time.
function _FindTopWindowForPid(APid: DWORD): HWND;
var
  LTry: Integer;
begin
  Result := 0;
  for LTry := 0 to 40 do
  begin
    GEnumPid := APid;
    GEnumHwnd := 0;
    EnumWindows(@_EnumProc, 0);
    if GEnumHwnd <> 0 then
      Exit(GEnumHwnd);
    Sleep(100);
  end;
end;

// Spawns a sacrifice (a --sacrifice copy of this exe) and resolves its pid, a
// live process handle, and its top-level window. False if anything failed.
function _SpawnSacrifice(out APid: DWORD; out AProc: THandle;
  out AHwnd: HWND): Boolean;
var
  LSi: TStartupInfo;
  LPi: TProcessInformation;
  LCmd: string;
begin
  Result := False;
  APid := 0;
  AProc := 0;
  AHwnd := 0;
  FillChar(LSi, SizeOf(LSi), 0);
  LSi.cb := SizeOf(LSi);
  FillChar(LPi, SizeOf(LPi), 0);
  LCmd := '"' + _SelfExe + '" --sacrifice';
  if not CreateProcess(nil, PChar(LCmd), nil, nil, False, 0, nil, nil, LSi, LPi) then
    Exit;
  APid := LPi.dwProcessId;
  AProc := LPi.hProcess;
  CloseHandle(LPi.hThread);
  WaitForInputIdle(AProc, 5000);
  AHwnd := _FindTopWindowForPid(APid);
  Result := AHwnd <> 0;
end;

// True while AProc is still running.
function _StillAlive(AProc: THandle): Boolean;
begin
  Result := WaitForSingleObject(AProc, 0) = WAIT_TIMEOUT;
end;

// Best-effort teardown for a sacrifice that outlived a test (e.g. after a FAIL).
procedure _KillIfAlive(AProc: THandle);
begin
  if AProc = 0 then
    Exit;
  if _StillAlive(AProc) then
    TerminateProcess(AProc, 2);
  CloseHandle(AProc);
end;

var
  GExe: string;
  GCfg: TDesktopPolicyConfig;
  GTgt: TDesktopTarget;
  GV: TDesktopVerdict;
  GAct: TDesktopActionResult;
  GPid1, GPid2: DWORD;
  GProc1, GProc2: THandle;
  GHwnd1, GHwnd2: HWND;

begin
  // Re-exec mode: BE the sacrificial target and nothing else.
  if (ParamCount >= 1) and SameText(ParamStr(1), '--sacrifice') then
  begin
    _RunSacrifice;
    Halt(0);
  end;

  Writeln('=== Aefos Desktop MCP - DESTRUCTIVE pack probe (PHASE 6) ===');
  Writeln('SAFE: drives only sacrificial processes THIS probe spawns (by pid/hwnd). No operator window is touched.');
  Writeln;

  GExe := _SelfExe;
  // In scope (this exe allow-listed) + a representative deny-list. The sacrifice
  // is the SAME exe, so its exe-path identity matches the allow-list.
  GCfg := Default(TDesktopPolicyConfig);
  GCfg.DenyList := TDesktopGuard.ParseList('*keepass*;*bank*');
  GCfg.AllowList := [GExe];

  GProc1 := 0;
  GProc2 := 0;
  try
    Writeln('-- 1. GUARD LEG: destructive is refused until a human confirms --');
    if not _SpawnSacrifice(GPid1, GProc1, GHwnd1) then
    begin
      Writeln('FATAL: could not spawn / locate the first sacrifice.');
      Halt(2);
    end;
    GTgt := TDesktopTarget.Create(NativeInt(GHwnd1), GPid1, GExe);

    // Scope + host consent granted, but AConfirmed=False => requires-confirmation.
    GV := TDesktopGuard.Decide('window_close', GTgt, GCfg, True, False);
    Check('window_close with scope+consent but not confirmed => desktop-requires-confirmation',
      (not GV.Allowed) and (GV.Reason = DESKTOP_REASON_REQUIRES_CONFIRM));
    // process_kill is likewise gated.
    GV := TDesktopGuard.Decide('process_kill', GTgt, GCfg, True, False);
    Check('process_kill with scope+consent but not confirmed => desktop-requires-confirmation',
      (not GV.Allowed) and (GV.Reason = DESKTOP_REASON_REQUIRES_CONFIRM));
    // Only with confirmation would the guard allow it.
    GV := TDesktopGuard.Decide('window_close', GTgt, GCfg, True, True);
    Check('window_close with scope+consent+confirm => allowed', GV.Allowed);

    Writeln;
    Writeln('-- 2. TOCTOU (H4): kill with a WRONG expected pid does nothing --');
    // The driver's OWN pid does not own the sacrifice's hwnd => still-owns False.
    Check('mechanism: still-owns is False for a wrong pid',
      not TDesktopActions.StillOwns(NativeInt(GHwnd1), GetCurrentProcessId));
    GAct := TDesktopActions.KillProcess(NativeInt(GHwnd1), GetCurrentProcessId);
    Check('kill with wrong/stale pid => desktop-target-changed',
      (not GAct.Ok) and (GAct.Reason = DESKTOP_ACTION_TARGET_CHANGED));
    Check('*** the sacrifice SURVIVED the wrong-pid kill attempt ***',
      _StillAlive(GProc1));

    Writeln;
    Writeln('-- 3. KILL (mechanism): the correct pid actually terminates it --');
    Check('mechanism: still-owns is True for the real pid',
      TDesktopActions.StillOwns(NativeInt(GHwnd1), GPid1));
    GAct := TDesktopActions.KillProcess(NativeInt(GHwnd1), GPid1);
    Check('kill reported ok', GAct.Ok and (Pos('terminated', GAct.Detail) > 0));
    Check('*** the sacrificial process actually EXITED ***',
      WaitForSingleObject(GProc1, 5000) = WAIT_OBJECT_0);
    CloseHandle(GProc1);
    GProc1 := 0;

    Writeln;
    Writeln('-- 4. CLOSE (mechanism): WM_CLOSE makes the window''s process exit --');
    if not _SpawnSacrifice(GPid2, GProc2, GHwnd2) then
    begin
      Writeln('FATAL: could not spawn / locate the second sacrifice.');
      Halt(2);
    end;
    Check('mechanism: still-owns is True for the fresh sacrifice',
      TDesktopActions.StillOwns(NativeInt(GHwnd2), GPid2));
    GAct := TDesktopActions.CloseWindow(NativeInt(GHwnd2), GPid2);
    Check('close reported ok', GAct.Ok and (Pos('close', GAct.Detail) > 0));
    Check('*** the window closed and its process EXITED ***',
      WaitForSingleObject(GProc2, 5000) = WAIT_OBJECT_0);
    CloseHandle(GProc2);
    GProc2 := 0;

    Writeln;
    Writeln('-- 5. TOCTOU on the now-dead target => target-changed --');
    GAct := TDesktopActions.KillProcess(NativeInt(GHwnd2), GPid2);
    Check('kill on the dead/closed target => desktop-target-changed',
      (not GAct.Ok) and (GAct.Reason = DESKTOP_ACTION_TARGET_CHANGED));
    GAct := TDesktopActions.CloseWindow(NativeInt(GHwnd2), GPid2);
    Check('close on the dead/closed target => desktop-target-changed',
      (not GAct.Ok) and (GAct.Reason = DESKTOP_ACTION_TARGET_CHANGED));
  finally
    // Never leave a sacrifice running, whatever happened above.
    _KillIfAlive(GProc1);
    _KillIfAlive(GProc2);
  end;

  Writeln;
  Writeln(Format('=== %d passed, %d failed ===', [GPass, GFail]));
  if GFail > 0 then
    Halt(1);
end.
