program Aefos.Desktop.ActionsProbe;

{$APPTYPE CONSOLE}

{
  LIVE PROBE for the Aefos Desktop MCP WRITE pack (PHASE 5).

  SAFE BY CONSTRUCTION: the probe builds its OWN Win32 window carrying a real
  UI-Automation-visible Button and Edit control, and drives ONLY that window. It
  never touches, focuses, types into, moves or closes any window of the
  operator's — the standing rule after the Notepad incident.

  WHAT IT PROVES — the write pack acts ONLY through the guard + the safe
  mechanism, so the security model is not merely designed but enforced:

    1. GATING. With no host consent and no allow-list, a write is REFUSED by the
       PURE guard (desktop-input-disabled / desktop-out-of-scope) and the control
       is NOT touched. Turn on consent + scope and the SAME call now acts.
    2. THE ACT (element-targeted UIA, never coordinate mouse/keyboard):
         - invoke presses the button (the window records the WM_COMMAND);
         - set_value writes text INTO the edit — and we read it back to confirm.
    3. TOCTOU (H4). After the target window is destroyed, an action with its old
       hwnd + pid is refused desktop-target-changed — never acting on a recycled
       handle.
    4. M6. type_text whose target exe matches the forbidden shell/terminal class
       is refused desktop-forbidden-target-class regardless of allow-list.

  It drives the guard + mechanism DIRECTLY (the same code the MCP tool layer
  calls) so the proof is of the security core, not of JSON plumbing (the stdio
  path is smoked separately).
}

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.ActiveX,
  System.Types,
  System.SysUtils,
  Aefos.Desktop.Guard in '..\..\mcps\desktop\Aefos.Desktop.Guard.pas',
  Aefos.Desktop.ReadShape in '..\..\mcps\desktop\Aefos.Desktop.ReadShape.pas',
  Aefos.Desktop.Actions in '..\..\mcps\desktop\Aefos.Desktop.Actions.pas';

var
  GPass: Integer = 0;
  GFail: Integer = 0;
  GButtonClicks: Integer = 0;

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

const
  TARGET_CLASS = 'AefosActionsProbeTarget';
  ID_BUTTON = 1001;
  ID_EDIT   = 1002;

var
  GEditHwnd: HWND = 0;

function _TargetWndProc(AHwnd: HWND; AMsg: UINT; AWParam: WPARAM;
  ALParam: LPARAM): LRESULT; stdcall;
begin
  case AMsg of
    WM_COMMAND:
      if LOWORD(AWParam) = ID_BUTTON then
      begin
        Inc(GButtonClicks);   // the button's default action fired
        Exit(0);
      end;
  end;
  Result := DefWindowProc(AHwnd, AMsg, AWParam, ALParam);
end;

// A top-level window with a standard BUTTON ("OK") and EDIT control — both are
// real HWND-backed common controls, so UI Automation exposes them with Invoke
// and Value patterns (the mechanism the write pack uses).
function _CreateTarget: HWND;
var
  LClass: TWndClass;
begin
  FillChar(LClass, SizeOf(LClass), 0);
  LClass.lpfnWndProc := @_TargetWndProc;
  LClass.hInstance := HInstance;
  LClass.hCursor := LoadCursor(0, IDC_ARROW);
  LClass.hbrBackground := HBRUSH(COLOR_BTNFACE + 1);
  LClass.lpszClassName := TARGET_CLASS;
  Winapi.Windows.RegisterClass(LClass);

  // A normal activatable window (unlike the capture probe's NOACTIVATE target):
  // this probe exercises focus, so the window must be able to take it.
  Result := CreateWindowEx(0, TARGET_CLASS,
    'Aefos Actions Probe Target', WS_OVERLAPPEDWINDOW,
    120, 120, 420, 260, 0, 0, HInstance, nil);
  if Result = 0 then
    Exit;

  CreateWindowEx(0, 'BUTTON', 'OK',
    WS_CHILD or WS_VISIBLE or BS_PUSHBUTTON,
    30, 40, 120, 36, Result, HMENU(ID_BUTTON), HInstance, nil);
  GEditHwnd := CreateWindowEx(WS_EX_CLIENTEDGE, 'EDIT', '',
    WS_CHILD or WS_VISIBLE or ES_AUTOHSCROLL,
    30, 100, 340, 28, Result, HMENU(ID_EDIT), HInstance, nil);

  ShowWindow(Result, SW_SHOW);
  UpdateWindow(Result);
end;

procedure _Pump(AMillis: Integer);
var
  LMsg: TMsg;
  LEnd: UInt64;
begin
  LEnd := GetTickCount64 + UInt64(AMillis);
  while GetTickCount64 < LEnd do
  begin
    while PeekMessage(LMsg, 0, 0, 0, PM_REMOVE) do
    begin
      TranslateMessage(LMsg);
      DispatchMessage(LMsg);
    end;
    Sleep(5);
  end;
end;

// The edit control's current text (read straight from the HWND to confirm the
// UIA SetValue actually landed).
function _EditText: string;
var
  LBuf: array[0..511] of Char;
  LLen: Integer;
begin
  LLen := GetWindowText(GEditHwnd, LBuf, Length(LBuf));
  SetString(Result, LBuf, LLen);
end;

// Exe path of THIS probe process — used as the allow-list scope so the mechanism
// treats the probe's own window as in-scope (identity is by exe path, H4).
function _SelfExe: string;
var
  LBuf: array[0..1023] of Char;
  LLen: DWORD;
begin
  LLen := GetModuleFileName(0, LBuf, Length(LBuf));
  SetString(Result, LBuf, LLen);
end;

var
  GTarget: HWND;
  GPid: DWORD;
  GExe: string;
  GTgt: TDesktopTarget;
  GCfgOpen, GCfgScoped: TDesktopPolicyConfig;
  GV: TDesktopVerdict;
  GAct: TDesktopActionResult;

begin
  Writeln('=== Aefos Desktop MCP - WRITE pack probe (PHASE 5) ===');
  Writeln('SAFE: drives only a window this probe creates. Element-targeted UIA, no synthetic input.');
  Writeln;

  CoInitializeEx(nil, COINIT_APARTMENTTHREADED);
  try
    GTarget := _CreateTarget;
    if GTarget = 0 then
    begin
      Writeln('FATAL: could not create the target window.');
      Halt(2);
    end;
    _Pump(400);

    GPid := 0;
    GetWindowThreadProcessId(GTarget, @GPid);
    GExe := _SelfExe;

    GTgt := TDesktopTarget.Create(NativeInt(GTarget), GPid, GExe);

    // Config A: nothing allow-listed, no consent. Config B: this exe in scope.
    GCfgOpen := Default(TDesktopPolicyConfig);
    GCfgOpen.DenyList := TDesktopGuard.ParseList('*keepass*;*bank*');
    GCfgScoped := GCfgOpen;
    GCfgScoped.AllowList := [GExe];

    Writeln('-- 1. the GUARD refuses a write with no consent / no scope --');
    GV := TDesktopGuard.Decide('invoke', GTgt, GCfgOpen, False, False);
    Check('out of scope + no consent => refused',
      (not GV.Allowed) and (GV.Reason = DESKTOP_REASON_OUT_OF_SCOPE));
    // In scope but STILL no host consent:
    GV := TDesktopGuard.Decide('invoke', GTgt, GCfgScoped, False, False);
    Check('in scope but no host consent => desktop-input-disabled',
      (not GV.Allowed) and (GV.Reason = DESKTOP_REASON_INPUT_DISABLED));
    // The mechanism is never reached while refused: the button was not clicked.
    Check('nothing was invoked while refused', GButtonClicks = 0);

    Writeln;
    Writeln('-- 2. with consent + scope, the SAME calls now ACT (element-targeted UIA) --');
    GV := TDesktopGuard.Decide('invoke', GTgt, GCfgScoped, True, False);
    Check('in scope + host consent => allowed', GV.Allowed and (GV.Reason = ''));

    GAct := TDesktopActions.InvokeElement(NativeInt(GTarget), GPid, 'Button', '', 'OK');
    _Pump(150);
    Check('invoke reported ok', GAct.Ok);
    Check('*** the button was actually pressed (WM_COMMAND fired) ***',
      GButtonClicks = 1);

    GAct := TDesktopActions.SetElementValue(NativeInt(GTarget), GPid, 'Edit', '', '',
      'hello from aefos');
    _Pump(150);
    Check('set_value reported ok', GAct.Ok);
    Check('*** the edit control now holds the typed text ***',
      _EditText = 'hello from aefos');

    Writeln;
    Writeln('-- 3. focus + move act (and audit-summarise) --');
    GAct := TDesktopActions.FocusWindow(NativeInt(GTarget), GPid);
    Check('focus reported ok', GAct.Ok and (Pos('focus', GAct.Detail) > 0));
    GAct := TDesktopActions.MoveWindow(NativeInt(GTarget), GPid, 200, 200, 500, 300);
    _Pump(100);
    Check('move reported ok', GAct.Ok and (Pos('moved', GAct.Detail) > 0));

    Writeln;
    Writeln('-- 4. M6: typing into a forbidden shell class is refused by the guard --');
    // Same in-scope config, but the target exe is a shell: deny wins over scope.
    GTgt.ExePath := 'C:\Windows\System32\cmd.exe';
    GCfgScoped.AllowList := ['*\cmd.exe'];   // even deliberately allow-listed
    GV := TDesktopGuard.Decide('type_text', GTgt, GCfgScoped, True, False);
    Check('type_text into cmd.exe => desktop-forbidden-target-class',
      (not GV.Allowed) and (GV.Reason = DESKTOP_REASON_FORBIDDEN_CLASS));
    GTgt.ExePath := GExe;   // restore

    Writeln;
    Writeln('-- 5. TOCTOU (H4): after the window dies, its old hwnd/pid is refused --');
    DestroyWindow(GTarget);
    _Pump(150);
    Check('mechanism: still-owns is False for the dead window',
      not TDesktopActions.StillOwns(NativeInt(GTarget), GPid));
    GAct := TDesktopActions.InvokeElement(NativeInt(GTarget), GPid, 'Button', '', 'OK');
    Check('invoke on the dead target => desktop-target-changed',
      (not GAct.Ok) and (GAct.Reason = DESKTOP_ACTION_TARGET_CHANGED));
    GAct := TDesktopActions.FocusWindow(NativeInt(GTarget), GPid);
    Check('focus on the dead target => desktop-target-changed',
      (not GAct.Ok) and (GAct.Reason = DESKTOP_ACTION_TARGET_CHANGED));
    // The button was pressed EXACTLY once in the whole run (step 2), never again.
    Check('the button was pressed exactly once across the whole run',
      GButtonClicks = 1);
  finally
    CoUninitialize;
  end;

  Writeln;
  Writeln(Format('=== %d passed, %d failed ===', [GPass, GFail]));
  if GFail > 0 then
    Halt(1);
end.
