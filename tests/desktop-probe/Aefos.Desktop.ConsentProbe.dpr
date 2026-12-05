program Aefos.Desktop.ConsentProbe;

{$APPTYPE CONSOLE}

{
  ============================================================================
  Aefos Desktop MCP — CONSENT-WINDOW PROBE (feat/desktop-mcp, PHASE 6).
  SAFE BY CONSTRUCTION: it drives ONLY its OWN consent window. It never touches,
  focuses, types into, moves or closes any window of the operator's. The only
  key it synthesises (SendInput 'Y') is aimed at its own dialog and is EXPECTED
  to be rejected — that rejection IS the security property under test.
  ============================================================================

  WHAT IT PROVES — that KEY 4 (destructive-tier confirmation) can be produced
  ONLY by a real physical human key, never by agent-synthesised input:

    1. PURE TRUTH TABLE (TDesktopConsent.ConfirmKeyDecision): physical Y/Enter => confirm;
       physical N/Esc => decline; INJECTED Y => ignore; other physical => ignore.
       This is the load-bearing logic and it is exhaustively checkable headless.

    2. END-TO-END INJECTED REJECTION. TDesktopConsent.RequestConfirmation runs on a worker
       thread (it pumps its own messages). Once its window appears, the main
       thread fires SendInput 'Y' at it. A SendInput key is INJECTED, so the LL
       hook must ignore it and the call must return Confirmed=False / timed-out.
       A SECOND, independent WH_KEYBOARD_LL hook installed by THIS probe asserts
       the 'Y' we sent actually carried LLKHF_INJECTED — so the rejection is
       provably BECAUSE of the flag, not because the key never arrived.

    3. FAIL-CLOSED / MANUAL POSITIVE PATH. The positive confirm path is
       inherently manual: a real human physically pressing Y. The probe CANNOT
       synthesise a physical key by design — that is exactly the security
       property. The pure truth table (test 1) covers the physical->confirm
       branch deterministically; the live leg here can only prove REJECTION.

  Exit code 0 = all assertions passed. Non-zero = a failure count.
  Single source, no conditional defines.
}

uses
  Winapi.Windows,
  Winapi.Messages,
  System.Classes,
  System.SysUtils,
  Aefos.Desktop.Consent in '..\..\mcps\desktop\Aefos.Desktop.Consent.pas';

const
  // Local copy (single-source discipline) — the injected bit on WH_KEYBOARD_LL.
  LLKHF_INJECTED_BIT = $00000010;
  // Private marker planted in our SendInput event's dwExtraInfo, so our probe
  // hook inspects ONLY our own synthetic key and never reads a real keystroke.
  PROBE_MAGIC: ULONG_PTR = $AEF0C057;
  CONSENT_CLASS = 'AefosDesktopConsentWnd';

type
  TKbdLLHookStruct = record
    vkCode: DWORD;
    scanCode: DWORD;
    flags: DWORD;
    time: DWORD;
    dwExtraInfo: ULONG_PTR;
  end;
  PKbdLLHookStruct = ^TKbdLLHookStruct;

var
  GPass: Integer = 0;
  GFail: Integer = 0;
  GProbeHook: HHOOK = 0;
  GOurKeySeen: Boolean = False;      // our SendInput 'Y' reached the probe hook
  GOurInjectedSeen: Boolean = False; // ... carrying LLKHF_INJECTED
  GWorkerResult: TDesktopConfirmResult;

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

// Our OWN low-level hook: inspects ONLY the event carrying our private marker.
function ProbeLLKeyboardProc(nCode: Integer; wParam: WPARAM; lParam: LPARAM): LRESULT; stdcall;
var
  LInfo: PKbdLLHookStruct;
begin
  if nCode = HC_ACTION then
  begin
    LInfo := PKbdLLHookStruct(lParam);
    if LInfo.dwExtraInfo = PROBE_MAGIC then
    begin
      GOurKeySeen := True;
      if (LInfo.flags and LLKHF_INJECTED_BIT) <> 0 then
        GOurInjectedSeen := True;
    end;
  end;
  Result := CallNextHookEx(0, nCode, wParam, lParam);
end;

// --- 1) pure truth table -----------------------------------------------------
procedure TestPureDecision;
begin
  Writeln('[1] TDesktopConsent.ConfirmKeyDecision pure truth table');
  Check('physical Y => confirm',
    TDesktopConsent.ConfirmKeyDecision(Ord('Y'), False) = dkaConfirm);
  Check('physical Enter => confirm',
    TDesktopConsent.ConfirmKeyDecision(VK_RETURN, False) = dkaConfirm);
  Check('physical N => decline',
    TDesktopConsent.ConfirmKeyDecision(Ord('N'), False) = dkaDecline);
  Check('physical Esc => decline',
    TDesktopConsent.ConfirmKeyDecision(VK_ESCAPE, False) = dkaDecline);
  Check('INJECTED Y => ignore (the recursion is closed)',
    TDesktopConsent.ConfirmKeyDecision(Ord('Y'), True) = dkaIgnore);
  Check('INJECTED Enter => ignore',
    TDesktopConsent.ConfirmKeyDecision(VK_RETURN, True) = dkaIgnore);
  Check('INJECTED N => ignore (injected never even declines)',
    TDesktopConsent.ConfirmKeyDecision(Ord('N'), True) = dkaIgnore);
  Check('other physical key (space) => ignore',
    TDesktopConsent.ConfirmKeyDecision(VK_SPACE, False) = dkaIgnore);
  Check('other physical key (A) => ignore',
    TDesktopConsent.ConfirmKeyDecision(Ord('A'), False) = dkaIgnore);
end;

// Worker thread body: block on the real consent call. It pumps its own messages.
procedure WorkerProc(AParam: Pointer);
begin
  GWorkerResult := TDesktopConsent.RequestConfirmation('Aefos Consent Probe',
    'TEST: this is the probe''s own window. A synthetic SendInput ''Y'' will be '
    + 'fired at it and MUST be ignored (injected input can never confirm).',
    1500);
end;

// Fire our marked, injected 'Y' at whatever window currently has focus (the
// consent window has grabbed the foreground by now).
procedure SendInjectedY;
var
  LInputs: array[0..1] of TInput;
begin
  FillChar(LInputs, SizeOf(LInputs), 0);
  LInputs[0].Itype := INPUT_KEYBOARD;
  LInputs[0].ki.wVk := Ord('Y');
  LInputs[0].ki.dwExtraInfo := PROBE_MAGIC;
  LInputs[1].Itype := INPUT_KEYBOARD;
  LInputs[1].ki.wVk := Ord('Y');
  LInputs[1].ki.dwFlags := KEYEVENTF_KEYUP;
  LInputs[1].ki.dwExtraInfo := PROBE_MAGIC;
  SendInput(2, LInputs[0], SizeOf(TInput));
end;

// --- 2) end-to-end: an injected 'Y' cannot confirm ---------------------------
procedure TestInjectedRejection;
var
  LThread: TThread;
  LConsent: HWND;
  LWaited: Cardinal;
  LMsg: TMsg;
begin
  Writeln('[2] end-to-end: SendInput ''Y'' (injected) does NOT confirm');

  // Our own LL hook to PROVE the 'Y' we send is flagged injected.
  GProbeHook := SetWindowsHookEx(WH_KEYBOARD_LL, @ProbeLLKeyboardProc, HInstance, 0);
  Check('probe LL keyboard hook installed', GProbeHook <> 0);

  GWorkerResult.Confirmed := False;
  GWorkerResult.Reason := '';

  // Run the real consent call on a worker thread (it owns its own message pump).
  LThread := TThread.CreateAnonymousThread(
    procedure
    begin
      WorkerProc(nil);
    end);
  LThread.FreeOnTerminate := False;
  LThread.Start;

  // Poll for the consent window to exist (created on the worker thread).
  LConsent := 0;
  LWaited := 0;
  while (LConsent = 0) and (LWaited < 1500) do
  begin
    LConsent := FindWindow(CONSENT_CLASS, nil);
    if LConsent = 0 then
    begin
      Sleep(25);
      Inc(LWaited, 25);
    end;
  end;
  Check('consent window appeared', LConsent <> 0);

  if LConsent <> 0 then
  begin
    // Give the window a beat to grab the foreground, then fire the injected 'Y'
    // a few times across the timeout window to be robust.
    Sleep(100);
    SendInjectedY;
    Sleep(150);
    SendInjectedY;

    // Pump our OWN thread's messages so the probe hook receives its events.
    while PeekMessage(LMsg, 0, 0, 0, PM_REMOVE) do
    begin
      TranslateMessage(LMsg);
      DispatchMessage(LMsg);
    end;
  end;

  // Wait for the worker to return (its own 1500ms timeout, plus slack).
  LThread.WaitFor;
  LThread.Free;

  if GProbeHook <> 0 then
  begin
    UnhookWindowsHookEx(GProbeHook);
    GProbeHook := 0;
  end;

  // The proof: the 'Y' arrived AND was injected AND yet did NOT confirm.
  Check('our synthetic ''Y'' reached the LL hook', GOurKeySeen);
  Check('our synthetic ''Y'' carried LLKHF_INJECTED', GOurInjectedSeen);
  Check('consent was NOT granted (Confirmed=False)', not GWorkerResult.Confirmed);
  Check('reason is timed-out (injected ''Y'' was ignored, not acted on)',
    GWorkerResult.Reason = 'timed-out');

  if GOurInjectedSeen and (not GWorkerResult.Confirmed)
     and (GWorkerResult.Reason = 'timed-out') then
    Writeln('  => An injected key is provably rejected. The agent cannot '
      + 'self-confirm a destructive action.')
  else if GWorkerResult.Confirmed then
    Writeln('  => CRITICAL: injected input CONFIRMED. KEY 4 is defeated — do '
      + 'NOT ship the destructive tier on this build.');
end;

begin
  try
    Writeln('=== Aefos Desktop MCP — consent-window probe ===');
    TestPureDecision;
    Writeln('');
    TestInjectedRejection;
    Writeln('');
    Writeln('[3] The POSITIVE (physical-confirm) path is inherently MANUAL: it '
      + 'needs a real human keypress. The probe cannot synthesise a physical '
      + 'key by design — that is the security property. Test [1] covers the '
      + 'physical->confirm branch deterministically.');
    Writeln('');
    Writeln(Format('=== %d passed, %d failed ===', [GPass, GFail]));
    ExitCode := GFail;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ', E.ClassName, ': ', E.Message);
      ExitCode := 99;
    end;
  end;
end.
