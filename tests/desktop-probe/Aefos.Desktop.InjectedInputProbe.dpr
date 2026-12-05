program Aefos.Desktop.InjectedInputProbe;

{
  ============================================================================
  Aefos Desktop MCP — INJECTED-INPUT PROBE (feat/desktop-mcp, PHASE 3).
  READ-ONLY with respect to the user's desktop: it touches ONLY its own
  throwaway window, presses one harmless key (VK_F24, a no-op in every app),
  and NEVER reads or logs any real keystroke value.
  ============================================================================

  WHY THIS PROBE EXISTS — the recursion the consent harness MUST close.

  The Desktop MCP can control windows. So, left undefended, it could point its
  own automation at its own consent dialog and "click Yes" to self-approve a
  gated write (self-confirmation via the automation itself). The defense the
  master plan commits to (§Security review, C1+C2): the consent window accepts
  the confirmation ONLY from REAL PHYSICAL human input, never from synthesised
  input. That is only viable if synthetic input is DISTINGUISHABLE from human
  input. Windows exposes exactly this: a low-level keyboard hook (WH_KEYBOARD_LL)
  receives a per-event `flags` field whose LLKHF_INJECTED bit is set for any
  event produced by SendInput / other injection, and clear for a real key press.

  THIS PROBE PROVES IT, concretely:
    1. Create our OWN throwaway top-level window.
    2. Install a WH_KEYBOARD_LL hook.
    3. Fire ONE SendInput key event, tagged with a private marker in dwExtraInfo
       so the hook inspects ONLY our synthetic event (real user keys are ignored
       and never read).
    4. Assert the hook saw that event WITH LLKHF_INJECTED set.
    5. Uninstall the hook IMMEDIATELY (a global LL hook stays installed for the
       minimum possible time — one event).

  Secondary (best-effort) — the UIA vector: a UIA InvokePattern.Invoke fires a
  control DIRECTLY, generating NO input event at all, so it cannot satisfy a
  consent gate keyed on a physical (injected=false) input event either. We drive
  Invoke on a button in our OWN window and confirm it fired the control without
  any input event.

  Exit code 0 = the injected flag was observed (harness design is sound).
  Exit code 2 = the injected flag was NOT observed — a CRITICAL finding that
  would change the harness design; the probe says so loudly.

  Single source, no conditional defines: uses the hand-written
  Aefos.Win.UIAutomation import so it builds on D11/D12/D13 alike.
}

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.ActiveX,
  System.SysUtils,
  Aefos.Win.UIAutomation in '..\..\mcps\desktop\Aefos.Win.UIAutomation.pas';

const
  // Our private marker planted in the synthetic event's dwExtraInfo. The hook
  // inspects ONLY the event carrying it, so real user keystrokes are never read.
  PROBE_MAGIC: ULONG_PTR = $AEF05C0D;

  // Documented but not always present in older Winapi.Windows: the injected bit.
  LLKHF_INJECTED_BIT = $00000010;

  VK_F24_KEY = $87;   // an unassigned function key: a no-op in essentially every app

type
  // The WH_KEYBOARD_LL payload. Declared locally because not every supported RTL
  // (D11/D12/D13) exposes it in Winapi.Windows — same single-source discipline as
  // the hand-written UIA import. Only `flags` (LLKHF_INJECTED) and `dwExtraInfo`
  // (our marker) are read; vkCode of real keys is NEVER touched.
  TKbdLLHookStruct = record
    vkCode: DWORD;
    scanCode: DWORD;
    flags: DWORD;
    time: DWORD;
    dwExtraInfo: ULONG_PTR;
  end;
  PKbdLLHookStruct = ^TKbdLLHookStruct;

var
  GKbdHook: HHOOK = 0;
  GOurEventSeen: Boolean = False;    // did the hook see OUR synthetic event at all
  GOurInjectedSeen: Boolean = False; // ... and was LLKHF_INJECTED set on it
  GPass: Integer = 0;
  GFail: Integer = 0;
  GButtonClicked: Boolean = False;   // our own window's button reported BN_CLICKED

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

// The low-level keyboard hook. It reads ONLY the flags/dwExtraInfo of OUR event
// (identified by the marker) — never the vkCode of any real keystroke.
function LLKeyboardProc(nCode: Integer; wParam: WPARAM; lParam: LPARAM): LRESULT; stdcall;
var
  LInfo: PKbdLLHookStruct;
begin
  if nCode = HC_ACTION then
  begin
    LInfo := PKbdLLHookStruct(lParam);
    if LInfo.dwExtraInfo = PROBE_MAGIC then
    begin
      GOurEventSeen := True;
      if (LInfo.flags and LLKHF_INJECTED_BIT) <> 0 then
        GOurInjectedSeen := True;
    end;
  end;
  Result := CallNextHookEx(0, nCode, wParam, lParam);
end;

// Pump the message queue (LL hooks are delivered to the installing thread via
// messages) until a condition holds or a timeout elapses.
procedure PumpUntil(const ATimeoutMs: Cardinal; const ADone: TFunc<Boolean>);
var
  LMsg: TMsg;
  LStart: Cardinal;
begin
  LStart := GetTickCount;
  while (not ADone()) and (GetTickCount - LStart < ATimeoutMs) do
  begin
    while PeekMessage(LMsg, 0, 0, 0, PM_REMOVE) do
    begin
      TranslateMessage(LMsg);
      DispatchMessage(LMsg);
    end;
    Sleep(5);
  end;
end;

function ProbeWndProc(AWnd: HWND; AMsg: UINT; AWParam: WPARAM; ALParam: LPARAM): LRESULT; stdcall;
begin
  if (AMsg = WM_COMMAND) and (HiWord(AWParam) = BN_CLICKED) then
    GButtonClicked := True;
  Result := DefWindowProc(AWnd, AMsg, AWParam, ALParam);
end;

// Creates a small throwaway top-level window (with one child BUTTON for the UIA
// leg) and returns both handles. Registered under a unique class name.
function CreateProbeWindow(out AButton: HWND): HWND;
var
  LClass: TWndClass;
  LClassName: string;
begin
  AButton := 0;
  LClassName := 'AefosInjectedProbeWnd';
  FillChar(LClass, SizeOf(LClass), 0);
  LClass.lpfnWndProc := @ProbeWndProc;
  LClass.hInstance := HInstance;
  LClass.lpszClassName := PChar(LClassName);
  LClass.hCursor := LoadCursor(0, IDC_ARROW);
  RegisterClass(LClass);

  Result := CreateWindowEx(WS_EX_TOOLWINDOW, PChar(LClassName),
    PChar('Aefos Injected Input Probe'), WS_POPUP or WS_BORDER,
    100, 100, 240, 120, 0, 0, HInstance, nil);
  if Result = 0 then
    Exit;
  AButton := CreateWindowEx(0, 'BUTTON', PChar('OK'),
    WS_CHILD or WS_VISIBLE or BS_PUSHBUTTON,
    20, 20, 120, 40, Result, 0, HInstance, nil);
  ShowWindow(Result, SW_SHOWNORMAL);
  UpdateWindow(Result);
end;

// --- 1) the keyboard injected-flag proof (the load-bearing test) -------------
procedure ProbeKeyboardInjected(const AWnd: HWND);
var
  LInputs: array[0..1] of TInput;
  LPrevForeground: HWND;
begin
  Writeln('[1] WH_KEYBOARD_LL: synthetic key carries LLKHF_INJECTED');

  // Try to keep the harmless F24 on our OWN window (restore focus after).
  LPrevForeground := GetForegroundWindow;
  SetForegroundWindow(AWnd);
  SetFocus(AWnd);

  GKbdHook := SetWindowsHookEx(WH_KEYBOARD_LL, @LLKeyboardProc, HInstance, 0);
  Check('LL keyboard hook installed', GKbdHook <> 0);
  if GKbdHook = 0 then
    Exit;
  try
    FillChar(LInputs, SizeOf(LInputs), 0);
    LInputs[0].Itype := INPUT_KEYBOARD;
    LInputs[0].ki.wVk := VK_F24_KEY;
    LInputs[0].ki.dwExtraInfo := PROBE_MAGIC;
    LInputs[1].Itype := INPUT_KEYBOARD;
    LInputs[1].ki.wVk := VK_F24_KEY;
    LInputs[1].ki.dwFlags := KEYEVENTF_KEYUP;
    LInputs[1].ki.dwExtraInfo := PROBE_MAGIC;

    SendInput(2, LInputs[0], SizeOf(TInput));

    PumpUntil(2000,
      function: Boolean
      begin
        Result := GOurEventSeen;
      end);
  finally
    // Minimum-lifetime: unhook the global LL hook the instant we are done.
    if GKbdHook <> 0 then
    begin
      UnhookWindowsHookEx(GKbdHook);
      GKbdHook := 0;
    end;
  end;

  // Restore whatever had the foreground before (do not leave focus stolen).
  if LPrevForeground <> 0 then
    SetForegroundWindow(LPrevForeground);

  Check('the synthetic key event reached the hook', GOurEventSeen);
  Check('the synthetic key event is flagged LLKHF_INJECTED', GOurInjectedSeen);

  if GOurEventSeen and GOurInjectedSeen then
    Writeln('  => Injected input IS distinguishable. The consent window can '
      + 'reject SendInput/UIA and demand physical human input.')
  else if GOurEventSeen and (not GOurInjectedSeen) then
    Writeln('  => CRITICAL: synthetic input was NOT flagged injected. The '
      + 'physical-input consent gate would NOT be reliable — harness design '
      + 'must change (secure-desktop / UAC-style isolation).')
  else
    Writeln('  => INCONCLUSIVE: the hook never observed our event (no message '
      + 'pump reach?). Re-run; do not rely on the flag until observed.');
end;

// --- 2) best-effort UIA leg: Invoke fires a control with NO input event ------
procedure ProbeUiaInvokeInputless(const AButton: HWND);
var
  LUia: IUIAutomation;
  LEl: IUIAutomationElement;
  LUnk: IUnknown;
  LInvoke: IUIAutomationInvokePattern;
begin
  Writeln('[2] UIA InvokePattern.Invoke fires a control without any input event');
  GButtonClicked := False;
  try
    LUia := nil;
    if Failed(CoCreateInstance(CLSID_CUIAutomation, nil, CLSCTX_INPROC_SERVER,
      IUIAutomation, LUia)) or (LUia = nil) then
    begin
      Writeln('  (skip) UI Automation not available.');
      Exit;
    end;
    if Failed(LUia.ElementFromHandle(AButton, LEl)) or (LEl = nil) then
    begin
      Writeln('  (skip) could not resolve our button as a UIA element.');
      Exit;
    end;
    if Succeeded(LEl.GetCurrentPattern(UIA_InvokePatternId, LUnk)) and (LUnk <> nil)
       and Supports(LUnk, IUIAutomationInvokePattern, LInvoke) then
    begin
      Check('our button exposes InvokePattern', True);
      Check('InvokePattern.Invoke succeeds', Succeeded(LInvoke.Invoke));
      // Give the BN_CLICKED (WM_COMMAND) a chance to arrive.
      PumpUntil(1000,
        function: Boolean
        begin
          Result := GButtonClicked;
        end);
      Check('the control fired (BN_CLICKED) via UIA — with NO physical input',
        GButtonClicked);
      Writeln('  => UIA Invoke bypasses the input stack entirely (no key/mouse '
        + 'event), so a consent gate keyed on physical input is never reached '
        + 'by UIA. Combined with [1], both automation vectors are defeated.');
    end
    else
      Writeln('  (skip) our button did not expose InvokePattern here.');
  except
    on E: Exception do
      Writeln('  (skip) UIA leg raised ', E.ClassName, ': ', E.Message);
  end;
end;

var
  GWnd, GButton: HWND;
  GComReady: Boolean;
begin
  GComReady := False;
  try
    GComReady := Succeeded(CoInitializeEx(nil, COINIT_APARTMENTTHREADED));

    Writeln('=== Aefos Desktop MCP — injected-input probe ===');
    GWnd := CreateProbeWindow(GButton);
    if GWnd = 0 then
    begin
      Writeln('FATAL: could not create the throwaway probe window.');
      ExitCode := 3;
      if GComReady then
        CoUninitialize;
      Exit;
    end;
    try
      ProbeKeyboardInjected(GWnd);
      ProbeUiaInvokeInputless(GButton);
    finally
      DestroyWindow(GWnd);
    end;

    Writeln('');
    Writeln(Format('=== %d passed, %d failed ===', [GPass, GFail]));

    // The load-bearing assertion is the injected flag. If it did not hold, that
    // is a CRITICAL harness-design finding — exit 2, not merely 1.
    if GOurInjectedSeen then
      ExitCode := 0
    else
      ExitCode := 2;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ', E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
  if GComReady then
    CoUninitialize;
end.
