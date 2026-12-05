program Aefos.Desktop.CaptureProbe;

{$APPTYPE CONSOLE}

{
  LIVE PROBE for the Aefos Desktop MCP window capture (PHASE 4b).

  SAFE BY CONSTRUCTION: the probe creates its OWN Win32 window, paints known
  content into it, and captures THAT. It never touches, focuses, types into or
  closes any window of the operator's — the standing rule after the Notepad
  incident (a desktop probe runs against a sacrificial target, never the live
  machine). It performs no mutation at all: capture is PrintWindow-only.

  WHAT IT PROVES (finding C3 of the security review — "screen_capture is NOT free
  read", because the obvious BitBlt implementation calls SetForegroundWindow and
  therefore MUTATES the desktop from inside a 'read' tool):

    1. A window can be captured to a real PNG with PrintWindow.
    2. THE HEADLINE: the FOREGROUND WINDOW IS UNCHANGED across the capture — the
       probe deliberately leaves the console (not the target) in the foreground,
       captures the BACKGROUND target window, and asserts GetForegroundWindow()
       is identical before and after. No focus steal, no z-order change.
    3. The captured window is captured even though it is NOT the foreground and
       may be occluded — the content is the window's own, not screen pixels.
    4. Downscaling honours the max-dimension budget and preserves aspect.
    5. The honest-failure paths report kebab codes instead of emitting a blank
       image (hwnd gone; minimised window).

  It writes the PNG to %TEMP% so a human can open it and SEE that the capture is
  the real window content, not a black rectangle.
}

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.ActiveX,
  System.Types,
  System.SysUtils,
  System.IOUtils,
  System.NetEncoding,
  Aefos.Desktop.ReadShape in '..\..\mcps\desktop\Aefos.Desktop.ReadShape.pas',
  Aefos.Desktop.Capture in '..\..\mcps\desktop\Aefos.Desktop.Capture.pas';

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

// --- the sacrificial target window -------------------------------------------

const
  TARGET_CLASS = 'AefosCaptureProbeTarget';
  TARGET_W = 640;
  TARGET_H = 480;

// Paints deterministic, clearly NON-uniform content: three filled bars plus text.
// A uniform window would (correctly) be reported as desktop-capture-unavailable,
// so the target must have real content for the positive path to mean anything.
procedure _PaintTarget(AHwnd: HWND; ADC: HDC);
var
  LRect: TRect;
  LBrush: HBRUSH;
  LText: string;
begin
  GetClientRect(AHwnd, LRect);

  LBrush := CreateSolidBrush(RGB(250, 250, 250));
  FillRect(ADC, LRect, LBrush);
  DeleteObject(LBrush);

  LBrush := CreateSolidBrush(RGB(220, 40, 40));
  LRect := Rect(20, 20, 200, 120);
  FillRect(ADC, LRect, LBrush);
  DeleteObject(LBrush);

  LBrush := CreateSolidBrush(RGB(40, 160, 220));
  LRect := Rect(220, 20, 400, 120);
  FillRect(ADC, LRect, LBrush);
  DeleteObject(LBrush);

  LBrush := CreateSolidBrush(RGB(40, 200, 90));
  LRect := Rect(420, 20, 600, 120);
  FillRect(ADC, LRect, LBrush);
  DeleteObject(LBrush);

  SetBkMode(ADC, TRANSPARENT);
  SetTextColor(ADC, RGB(10, 10, 10));
  LText := 'AEFOS DESKTOP CAPTURE PROBE - if you can read this, PrintWindow works';
  LRect := Rect(20, 160, TARGET_W - 20, 220);
  DrawText(ADC, PChar(LText), Length(LText), LRect, DT_WORDBREAK);
end;

function _TargetWndProc(AHwnd: HWND; AMsg: UINT; AWParam: WPARAM;
  ALParam: LPARAM): LRESULT; stdcall;
var
  LPaint: TPaintStruct;
  LDC: HDC;
begin
  case AMsg of
    WM_PAINT:
      begin
        LDC := BeginPaint(AHwnd, LPaint);
        try
          _PaintTarget(AHwnd, LDC);
        finally
          EndPaint(AHwnd, LPaint);
        end;
        Exit(0);
      end;
    // PrintWindow drives WM_PRINT/WM_PRINTCLIENT for a classic GDI window; honour
    // it explicitly so the render path is deterministic rather than relying on
    // DefWindowProc's WM_PAINT forwarding.
    WM_PRINTCLIENT:
      begin
        _PaintTarget(AHwnd, HDC(AWParam));
        Exit(0);
      end;
  end;
  Result := DefWindowProc(AHwnd, AMsg, AWParam, ALParam);
end;

function _CreateTarget: HWND;
var
  LClass: TWndClass;
begin
  FillChar(LClass, SizeOf(LClass), 0);
  LClass.lpfnWndProc := @_TargetWndProc;
  LClass.hInstance := HInstance;
  LClass.hCursor := LoadCursor(0, IDC_ARROW);
  LClass.hbrBackground := 0;
  LClass.lpszClassName := TARGET_CLASS;
  Winapi.Windows.RegisterClass(LClass);

  // WS_VISIBLE but deliberately NOT activated: SW_SHOWNOACTIVATE keeps the
  // console in the foreground, which is exactly the state the focus-steal
  // assertion needs (the target is a BACKGROUND window).
  Result := CreateWindowEx(WS_EX_NOACTIVATE, TARGET_CLASS,
    'Aefos Capture Probe Target', WS_OVERLAPPEDWINDOW,
    80, 80, TARGET_W, TARGET_H, 0, 0, HInstance, nil);
  if Result <> 0 then
  begin
    ShowWindow(Result, SW_SHOWNOACTIVATE);
    UpdateWindow(Result);
  end;
end;

// Lets the target window process its creation/paint messages.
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
    Sleep(10);
  end;
end;

// --- the probe ---------------------------------------------------------------

var
  GTarget: HWND;
  GFgBefore, GFgAfter: HWND;
  GRes: TDesktopCaptureResult;
  GPngPath: string;
  GBytes: TBytes;
  GRatioSrc, GRatioOut: Double;

begin
  Writeln('=== Aefos Desktop MCP - window capture probe (PHASE 4b) ===');
  Writeln('SAFE: captures only a window this probe creates. No mutation, no focus steal.');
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

    Writeln('-- 1. capture a BACKGROUND window (PrintWindow) --');
    // The console is in the foreground; the target is not. Record it, capture,
    // and prove the foreground did not move.
    GFgBefore := GetForegroundWindow;
    GRes := TDesktopCapture.CaptureWindow(NativeInt(GTarget), 0);
    GFgAfter := GetForegroundWindow;

    Check('capture succeeded (ok=true)', GRes.Ok);
    Check('no kebab reason on success', GRes.Reason = '');
    Check('source size is the window size',
      (GRes.SourceWidth = TARGET_W) and (GRes.SourceHeight = TARGET_H));
    Check('emitted a non-empty base64 png', Length(GRes.PngBase64) > 1000);

    Writeln;
    Writeln('-- 2. THE C3 PROOF: the foreground did NOT change --');
    Writeln(Format('   foreground before=%d  after=%d  (target=%d)',
      [NativeInt(GFgBefore), NativeInt(GFgAfter), NativeInt(GTarget)]));
    Check('*** capture did NOT steal the foreground ***', GFgBefore = GFgAfter);
    Check('*** the captured window was NOT brought to the foreground ***',
      GFgAfter <> GTarget);

    Writeln;
    Writeln('-- 3. the bytes really are a PNG (and a real image, not a blank) --');
    GBytes := TNetEncoding.Base64.DecodeStringToBytes(GRes.PngBase64);
    Check('decodes to bytes', Length(GBytes) > 500);
    // PNG magic: 89 50 4E 47 0D 0A 1A 0A
    Check('starts with the PNG signature',
      (Length(GBytes) > 8) and (GBytes[0] = $89) and (GBytes[1] = $50) and
      (GBytes[2] = $4E) and (GBytes[3] = $47) and (GBytes[4] = $0D) and
      (GBytes[5] = $0A) and (GBytes[6] = $1A) and (GBytes[7] = $0A));
    GPngPath := TPath.Combine(TPath.GetTempPath, 'aefos-capture-probe.png');
    TFile.WriteAllBytes(GPngPath, GBytes);
    Writeln('   wrote ', GPngPath, ' (', Length(GBytes), ' bytes) - open it to SEE the capture');

    Writeln;
    Writeln('-- 4. downscale honours the budget and keeps the aspect ratio --');
    GRes := TDesktopCapture.CaptureWindow(NativeInt(GTarget), 320);
    Check('scaled capture succeeded', GRes.Ok);
    Check('marked as scaled', GRes.Scaled);
    Check('longest edge == the requested budget',
      (GRes.Width = 320) or (GRes.Height = 320));
    Check('never larger than the budget',
      (GRes.Width <= 320) and (GRes.Height <= 320));
    GRatioSrc := TARGET_W / TARGET_H;
    GRatioOut := GRes.Width / GRes.Height;
    Check('aspect ratio preserved (within 1%)',
      Abs(GRatioSrc - GRatioOut) < 0.01);
    Writeln(Format('   %dx%d -> %dx%d', [GRes.SourceWidth, GRes.SourceHeight,
      GRes.Width, GRes.Height]));

    Writeln;
    Writeln('-- 5. a small window is emitted 1:1 (never scaled UP) --');
    GRes := TDesktopCapture.CaptureWindow(NativeInt(GTarget), 2560);
    Check('unscaled capture succeeded', GRes.Ok);
    Check('not marked as scaled', not GRes.Scaled);
    Check('emitted at the source size',
      (GRes.Width = TARGET_W) and (GRes.Height = TARGET_H));

    Writeln;
    Writeln('-- 6. honest failures (kebab codes, never a blank image) --');
    GRes := TDesktopCapture.CaptureWindow(0, 0);
    Check('hwnd 0 => not ok', not GRes.Ok);
    Check('hwnd 0 => desktop-capture-window-gone',
      GRes.Reason = DESKTOP_CAPTURE_WINDOW_GONE);
    Check('hwnd 0 => no image emitted', GRes.PngBase64 = '');

    GRes := TDesktopCapture.CaptureWindow(NativeInt(HWND($7FFFFFF0)), 0);
    Check('dead hwnd => desktop-capture-window-gone',
      (not GRes.Ok) and (GRes.Reason = DESKTOP_CAPTURE_WINDOW_GONE));

    ShowWindow(GTarget, SW_MINIMIZE);
    _Pump(300);
    GRes := TDesktopCapture.CaptureWindow(NativeInt(GTarget), 0);
    Check('minimised window => not ok', not GRes.Ok);
    Check('minimised window => desktop-capture-minimized',
      GRes.Reason = DESKTOP_CAPTURE_MINIMIZED);
    Check('minimised window => no image emitted', GRes.PngBase64 = '');

    DestroyWindow(GTarget);
    _Pump(100);
  finally
    CoUninitialize;
  end;

  Writeln;
  Writeln(Format('=== %d passed, %d failed ===', [GPass, GFail]));
  if GFail > 0 then
    Halt(1);
end.
