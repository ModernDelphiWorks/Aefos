program Aefos.Desktop.UiaProbe;

{
  ============================================================================
  ⚠️  DANGER — DESTRUCTIVE PROBE. DO NOT RUN ON A LIVE / WORKING MACHINE.  ⚠️
  ----------------------------------------------------------------------------
  This probe MUTATES the desktop: it types into an editor via ValuePattern,
  invokes buttons, and KILLS windows/processes at teardown. Its "attach to the
  window I just launched" safety is NOT reliable — modern Notepad is tabbed, so
  launching notepad.exe opens a TAB in the user's EXISTING window and this probe
  attached to, overwrote, and killed a real open Notepad (2026-07-13 incident).

  It is kept ONLY as evidence that the WRITE capabilities (type / invoke /
  capture) work. For any routine verification use the READ-ONLY probe instead:
  Aefos.Desktop.UiaProbeRO.dpr (enumerate + inspect, zero mutation).

  If you ever must run this: use a SACRIFICIAL, throwaway target and a machine
  with nothing open you care about. The lesson it taught is the security model
  the real Desktop MCP MUST enforce: a human allow-list + explicit target +
  confirmation, and NEVER attach-by-name or kill a window it did not create.
  ============================================================================

  Headless probe for the "Desktop MCP" frontier (viability study).

  It answers the one risky question the desktop-automation idea rests on:
    can a plain Delphi Win32 console EXE drive a REAL application's UI through
    Windows UI Automation (the IUIAutomation COM API) plus Win32 + SendInput —
    with NO IDE, NO harness, and against an app it did not write?

  If yes, the whole desktop.* tool surface (list_windows / wait / inspect / find
  / type / get_property / invoke / capture) has a proven engine underneath, and
  the "Desktop Core + Windows Provider" can be built as an AefosDbMcp clone: same
  TMCPServer core, stdio transport, out of process so a UIA hang never freezes
  the IDE.

  Each capability is ONE check. Exit code 0 = every check passed. A FAIL is a
  valid finding, not a crash — the probe prints the real HRESULT / value it saw.

  The engine is Winapi.UIAutomation, the full UIA type-library import that ships
  WITH RAD Studio (source: <BDS>\source\rtl\win\Winapi.UIAutomation.pas; compiled
  Winapi.UIAutomation.dcu on the default win32 lib path). That means ZERO
  hand-declared vtables — the single biggest de-risking of this study.

  Target app: Notepad (launched by us) for windows/wait/inspect/find/type/get/
  capture; Calculator for the strong, verifiable Invoke proof (press a digit
  button, read the display back). Both are closed at the end.

  Build/run: scripts\run-desktop-probe.ps1  (dcc32 from RAD Studio 37.0).
}

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.ActiveX,
  System.SysUtils,
  System.Variants,
  System.Classes,
  System.IOUtils,
  System.Win.ComObj,
  Vcl.Graphics,
  Vcl.Imaging.pngimage,
  Winapi.UIAutomation;

const
  PW_RENDERFULLCONTENT = $00000002;   // PrintWindow flag for DWM/D2D content

// PrintWindow is not surfaced by this RTL's Winapi.Windows; bind it directly.
function PrintWindow(AHwnd: HWND; AHdc: HDC; AFlags: UINT): BOOL; stdcall;
  external user32 name 'PrintWindow';

var
  GFailures: Integer = 0;
  GWorkDir: string;

function FileSizeOf(const APath: string): Int64;
begin
  Result := -1;
  if TFile.Exists(APath) then
    Result := TFile.GetSize(APath);
end;

procedure Check(const AName: string; ACondition: Boolean; const ADetail: string);
var
  LSuffix: string;
begin
  if ADetail = '' then
    LSuffix := ''
  else
    LSuffix := ' -> ' + ADetail;
  if ACondition then
    Writeln('  PASS  ', AName, LSuffix)
  else
  begin
    Writeln('  FAIL  ', AName, LSuffix);
    Inc(GFailures);
  end;
end;

// --- small UIA read helpers (OleVariant path: no manual BSTR frees) ----------

function ElName(const AEl: IUIAutomationElement): string;
var
  LVar: OleVariant;
begin
  Result := '';
  if AEl = nil then
    Exit;
  if Succeeded(AEl.GetCurrentPropertyValue(UIA_NamePropertyId, LVar)) then
    if not VarIsNull(LVar) and not VarIsEmpty(LVar) then
      Result := VarToStr(LVar);
end;

function ElAutoId(const AEl: IUIAutomationElement): string;
var
  LVar: OleVariant;
begin
  Result := '';
  if AEl = nil then
    Exit;
  if Succeeded(AEl.GetCurrentPropertyValue(UIA_AutomationIdPropertyId, LVar)) then
    if not VarIsNull(LVar) and not VarIsEmpty(LVar) then
      Result := VarToStr(LVar);
end;

function ElControlType(const AEl: IUIAutomationElement): Integer;
var
  LVar: OleVariant;
begin
  Result := 0;
  if AEl = nil then
    Exit;
  if Succeeded(AEl.GetCurrentPropertyValue(UIA_ControlTypePropertyId, LVar)) then
    if not VarIsNull(LVar) and not VarIsEmpty(LVar) then
      Result := LVar;
end;

function CtName(ACt: Integer): string;
begin
  case ACt of
    UIA_ButtonControlTypeId:   Result := 'Button';
    UIA_EditControlTypeId:     Result := 'Edit';
    UIA_MenuItemControlTypeId: Result := 'MenuItem';
    UIA_MenuBarControlTypeId:  Result := 'MenuBar';
    UIA_WindowControlTypeId:   Result := 'Window';
    UIA_TextControlTypeId:     Result := 'Text';
    UIA_ToolBarControlTypeId:  Result := 'ToolBar';
    UIA_GroupControlTypeId:    Result := 'Group';
    UIA_DocumentControlTypeId: Result := 'Document';
    UIA_PaneControlTypeId:     Result := 'Pane';
    UIA_TitleBarControlTypeId: Result := 'TitleBar';
  else
    Result := 'Ct#' + IntToStr(ACt);
  end;
end;

// --- Win32 window discovery (bridges HWND <-> UIA element) --------------------

// Terminate the process that OWNS a window. For a packaged app (Win11 Notepad /
// Calculator) that is NOT the launcher stub we started — the window handle is
// the only reliable route to the real process. TerminateProcess discards
// unsaved changes without popping a "save?" dialog, so teardown never blocks.
procedure KillByHwnd(AHwnd: HWND);
var
  LPid: DWORD;
  LHandle: THandle;
begin
  if AHwnd = 0 then
    Exit;
  LPid := 0;
  GetWindowThreadProcessId(AHwnd, LPid);
  if LPid = 0 then
    Exit;
  LHandle := OpenProcess(PROCESS_TERMINATE, False, LPid);
  if LHandle <> 0 then
  try
    TerminateProcess(LHandle, 0);
  finally
    CloseHandle(LHandle);
  end;
end;

// --- launch helpers ----------------------------------------------------------

function LaunchProcess(const ACmd: string; out AProcess: THandle): DWORD;
var
  LSi: TStartupInfo;
  LPi: TProcessInformation;
  LMutable: string;
begin
  Result := 0;
  AProcess := 0;
  FillChar(LSi, SizeOf(LSi), 0);
  LSi.cb := SizeOf(LSi);
  FillChar(LPi, SizeOf(LPi), 0);
  LMutable := ACmd;
  UniqueString(LMutable);
  if CreateProcess(nil, PChar(LMutable), nil, nil, False, 0, nil, nil, LSi, LPi) then
  begin
    WaitForInputIdle(LPi.hProcess, 5000);
    Result := LPi.dwProcessId;
    AProcess := LPi.hProcess;
    CloseHandle(LPi.hThread);
  end;
end;

// --- checks ------------------------------------------------------------------

// 1) list_windows: enumerate top-level windows from the UIA root.
procedure ProbeListWindows(const AUia: IUIAutomation);
var
  LRoot, LChild: IUIAutomationElement;
  LTrue: IUIAutomationCondition;
  LArr: IUIAutomationElementArray;
  LCount, LIndex, LShown: Integer;
  LName: string;
begin
  Writeln('[1] list_windows  (UIA root -> top-level windows)');
  Check('GetRootElement', Succeeded(AUia.GetRootElement(LRoot)) and (LRoot <> nil), '');
  if LRoot = nil then Exit;
  Check('CreateTrueCondition', Succeeded(AUia.CreateTrueCondition(LTrue)), '');
  Check('root.FindAll(Children)', Succeeded(LRoot.FindAll(TreeScope_Children, LTrue, LArr)) and (LArr <> nil), '');
  if LArr = nil then Exit;
  LArr.get_Length(LCount);
  Check('at least one top-level window', LCount > 0, Format('%d element(s)', [LCount]));
  LShown := 0;
  for LIndex := 0 to LCount - 1 do
  begin
    if Failed(LArr.GetElement(LIndex, LChild)) or (LChild = nil) then
      Continue;
    LName := ElName(LChild);
    if (LName <> '') and (LShown < 8) then
    begin
      Writeln('        - [', CtName(ElControlType(LChild)), '] ', LName);
      Inc(LShown);
    end;
  end;
  Writeln;
end;

// Depth-first tree dump via the control-view walker (inspect / find).
procedure DumpTree(const AUia: IUIAutomation; const AEl: IUIAutomationElement;
  ADepth, AMaxDepth: Integer; var ACount: Integer);
var
  LWalker: IUIAutomationTreeWalker;
  LChild, LNext: IUIAutomationElement;
  LPad, LAuto: string;
begin
  if (AEl = nil) or (ADepth > AMaxDepth) or (ACount > 40) then
    Exit;
  if Failed(AUia.get_ControlViewWalker(LWalker)) or (LWalker = nil) then
    Exit;
  if Failed(LWalker.GetFirstChildElement(AEl, LChild)) then
    Exit;
  while (LChild <> nil) and (ACount <= 40) do
  begin
    Inc(ACount);
    LPad := StringOfChar(' ', 8 + ADepth * 2);
    LAuto := ElAutoId(LChild);
    if LAuto <> '' then
      LAuto := '  (autoId=' + LAuto + ')';
    Writeln(LPad, '[', CtName(ElControlType(LChild)), '] "', ElName(LChild), '"', LAuto);
    DumpTree(AUia, LChild, ADepth + 1, AMaxDepth, ACount);
    if Failed(LWalker.GetNextSiblingElement(LChild, LNext)) then
      Break;
    LChild := LNext;
  end;
end;

// Find first descendant of a given ControlType.
function FindByControlType(const AUia: IUIAutomation; const ARoot: IUIAutomationElement;
  AControlType: Integer): IUIAutomationElement;
var
  LCond: IUIAutomationCondition;
  LFound: IUIAutomationElement;
begin
  Result := nil;
  if Failed(AUia.CreatePropertyCondition(UIA_ControlTypePropertyId, AControlType, LCond)) then
    Exit;
  if Succeeded(ARoot.FindFirst(TreeScope_Descendants, LCond, LFound)) then
    Result := LFound;
end;

// Find first descendant by AutomationId.
function FindByAutomationId(const AUia: IUIAutomation; const ARoot: IUIAutomationElement;
  const AAutoId: string): IUIAutomationElement;
var
  LCond: IUIAutomationCondition;
  LFound: IUIAutomationElement;
begin
  Result := nil;
  if Failed(AUia.CreatePropertyCondition(UIA_AutomationIdPropertyId, AAutoId, LCond)) then
    Exit;
  if Succeeded(ARoot.FindFirst(TreeScope_Descendants, LCond, LFound)) then
    Result := LFound;
end;

function ElHwnd(const AEl: IUIAutomationElement): HWND;
begin
  Result := 0;
  if AEl <> nil then
    AEl.get_CurrentNativeWindowHandle(Result);
end;

function HwndInArray(AHwnd: HWND; const ABaseline: array of HWND): Boolean;
var
  LIndex: Integer;
begin
  Result := False;
  for LIndex := Low(ABaseline) to High(ABaseline) do
    if ABaseline[LIndex] = AHwnd then
      Exit(True);
end;

// Snapshot the HWNDs of every top-level window whose Name contains ASub. Taken
// BEFORE we launch, so we can later tell OUR new window apart from any the user
// already had open — critical safety: the probe must never type into or kill a
// pre-existing user window (it once grabbed a user's open Notepad).
function SnapshotWindows(const AUia: IUIAutomation; const ASub: string): TArray<HWND>;
var
  LRoot, LChild: IUIAutomationElement;
  LTrue: IUIAutomationCondition;
  LArr: IUIAutomationElementArray;
  LCount, LIndex: Integer;
begin
  SetLength(Result, 0);
  if Failed(AUia.GetRootElement(LRoot)) or (LRoot = nil) then Exit;
  if Failed(AUia.CreateTrueCondition(LTrue)) then Exit;
  if Failed(LRoot.FindAll(TreeScope_Children, LTrue, LArr)) or (LArr = nil) then Exit;
  LArr.get_Length(LCount);
  for LIndex := 0 to LCount - 1 do
    if Succeeded(LArr.GetElement(LIndex, LChild)) and (LChild <> nil) then
      if Pos(LowerCase(ASub), LowerCase(ElName(LChild))) > 0 then
      begin
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := ElHwnd(LChild);
      end;
end;

// Poll for a top-level window matching ASub whose HWND is NOT in ABaseline —
// i.e. the instance WE just launched, never one that was already open.
function WaitForNewWindow(const AUia: IUIAutomation; const ASub: string;
  const ABaseline: array of HWND; ATimeoutMs: Cardinal): IUIAutomationElement;
var
  LRoot, LChild: IUIAutomationElement;
  LTrue: IUIAutomationCondition;
  LArr: IUIAutomationElementArray;
  LCount, LIndex: Integer;
  LStart: Cardinal;
begin
  Result := nil;
  LStart := GetTickCount;
  repeat
    if Succeeded(AUia.GetRootElement(LRoot)) and (LRoot <> nil) and
       Succeeded(AUia.CreateTrueCondition(LTrue)) and
       Succeeded(LRoot.FindAll(TreeScope_Children, LTrue, LArr)) and (LArr <> nil) then
    begin
      LArr.get_Length(LCount);
      for LIndex := 0 to LCount - 1 do
        if Succeeded(LArr.GetElement(LIndex, LChild)) and (LChild <> nil) then
          if (Pos(LowerCase(ASub), LowerCase(ElName(LChild))) > 0) and
             not HwndInArray(ElHwnd(LChild), ABaseline) then
            Exit(LChild);
    end;
    Sleep(200);
  until GetTickCount - LStart > ATimeoutMs;
end;

procedure DumpTopLevelNames(const AUia: IUIAutomation);
var
  LRoot, LChild: IUIAutomationElement;
  LTrue: IUIAutomationCondition;
  LArr: IUIAutomationElementArray;
  LCount, LIndex: Integer;
begin
  if Failed(AUia.GetRootElement(LRoot)) or (LRoot = nil) then Exit;
  if Failed(AUia.CreateTrueCondition(LTrue)) then Exit;
  if Failed(LRoot.FindAll(TreeScope_Children, LTrue, LArr)) or (LArr = nil) then Exit;
  LArr.get_Length(LCount);
  for LIndex := 0 to LCount - 1 do
    if Succeeded(LArr.GetElement(LIndex, LChild)) and (LChild <> nil) then
      Writeln('          top-level: [', CtName(ElControlType(LChild)), '] "', ElName(LChild), '"');
end;

// 5+6) type into the edit + read it back (ValuePattern, then WM_GETTEXT).
procedure ProbeTypeAndRead(const AMain: IUIAutomationElement; const AUia: IUIAutomation;
  AHwnd: HWND);
const
  SAMPLE = 'Aefos Desktop MCP probe 12345';
var
  LEdit: IUIAutomationElement;
  LUnk: IUnknown;
  LValue: IUIAutomationValuePattern;
  LReadVar: OleVariant;
  LEditHwnd: HWND;
  LBuf: array[0..1023] of Char;
  LReadBack, LWmText: string;
  LFoundBy: string;
begin
  Writeln('[4/5/6] find edit + type + read back');
  LEdit := FindByControlType(AUia, AMain, UIA_EditControlTypeId);
  LFoundBy := 'ControlType=Edit';
  if LEdit = nil then
  begin
    LEdit := FindByControlType(AUia, AMain, UIA_DocumentControlTypeId);
    LFoundBy := 'ControlType=Document';
  end;
  Check('find the text control', LEdit <> nil, LFoundBy);
  if LEdit = nil then
  begin
    Writeln;
    Exit;
  end;
  Writeln('        edit: [', CtName(ElControlType(LEdit)), '] "', ElName(LEdit), '"');

  // Preferred mechanism: ValuePattern.SetValue (programmatic, no focus needed).
  if Succeeded(LEdit.GetCurrentPattern(UIA_ValuePatternId, LUnk)) and (LUnk <> nil)
     and Supports(LUnk, IUIAutomationValuePattern, LValue) then
  begin
    Check('edit exposes ValuePattern', True, '');
    Check('ValuePattern.SetValue succeeds', Succeeded(LValue.SetValue(PChar(SAMPLE))), '');
    // Read back through the SAME engine: ValueValue property.
    if Succeeded(LEdit.GetCurrentPropertyValue(UIA_ValueValuePropertyId, LReadVar))
       and not VarIsNull(LReadVar) then
      LReadBack := VarToStr(LReadVar);
    Check('read back via ValueValue property matches', LReadBack = SAMPLE,
      '"' + LReadBack + '"');
  end
  else
    Check('edit exposes ValuePattern', False, 'ValuePattern not supported by this control');

  // Independent cross-check through pure Win32: WM_GETTEXT on the native HWND.
  LEditHwnd := 0;
  LEdit.get_CurrentNativeWindowHandle(LEditHwnd);
  if LEditHwnd = 0 then
    LEditHwnd := AHwnd;   // new Notepad hangs text on the top window handle
  FillChar(LBuf, SizeOf(LBuf), 0);
  SendMessage(LEditHwnd, WM_GETTEXT, Length(LBuf), LPARAM(@LBuf[0]));
  LWmText := LBuf;
  Check('read back via WM_GETTEXT (Win32) is non-empty', LWmText <> '',
    '"' + Copy(LWmText, 1, 40) + '"');
  Writeln;
end;

// True if every sampled pixel is identical (a blank / single-colour capture).
function BitmapIsBlank(const ABmp: TBitmap): Boolean;
var
  LX, LY: Integer;
  LFirst, LPix: TColor;
begin
  Result := True;
  if (ABmp.Width < 2) or (ABmp.Height < 2) then
    Exit;
  LFirst := ABmp.Canvas.Pixels[0, 0];
  LY := 0;
  while LY < ABmp.Height do
  begin
    LX := 0;
    while LX < ABmp.Width do
    begin
      LPix := ABmp.Canvas.Pixels[LX, LY];
      if LPix <> LFirst then
        Exit(False);
      Inc(LX, 16);
    end;
    Inc(LY, 16);
  end;
end;

procedure SavePng(const ABmp: TBitmap; const APath: string);
var
  LPng: TPngImage;
begin
  LPng := TPngImage.Create;
  try
    LPng.Assign(ABmp);
    LPng.SaveToFile(APath);
  finally
    LPng.Free;
  end;
end;

// 7) capture: two mechanisms compared honestly.
//   a) PrintWindow  — works for classic GDI windows, BLANK for WinUI3/D2D/DWM.
//   b) screen BitBlt — copies the composited pixels; works regardless of the
//      app's render stack, as long as the window is on-screen and unoccluded.
// A real desktop.capture uses (b) (foreground + screen copy) or the
// Windows.Graphics.Capture API for occlusion-independent capture.
procedure ProbeCapture(AHwnd: HWND; const APngPath: string);
var
  LRect: TRect;
  LPwBmp, LScrBmp: TBitmap;
  LScreenDC: HDC;
  LOk: BOOL;
  LW, LH: Integer;
  LPwBlank, LScrBlank: Boolean;
begin
  Writeln('[7] capture window -> PNG');
  if not GetWindowRect(AHwnd, LRect) then
  begin
    Check('GetWindowRect', False, '');
    Writeln;
    Exit;
  end;
  LW := LRect.Right - LRect.Left;
  LH := LRect.Bottom - LRect.Top;

  // (a) PrintWindow.
  LPwBmp := TBitmap.Create;
  LScrBmp := TBitmap.Create;
  try
    LPwBmp.PixelFormat := pf24bit;
    LPwBmp.SetSize(LW, LH);
    LOk := PrintWindow(AHwnd, LPwBmp.Canvas.Handle, PW_RENDERFULLCONTENT);
    if not LOk then
      LOk := PrintWindow(AHwnd, LPwBmp.Canvas.Handle, 0);
    LPwBlank := BitmapIsBlank(LPwBmp);
    Writeln(Format('        PrintWindow: ok=%s, blank=%s  (blank => WinUI3/DWM, expected)',
      [BoolToStr(LOk, True), BoolToStr(LPwBlank, True)]));

    // (b) screen BitBlt over the window rect — bring it forward first.
    SetForegroundWindow(AHwnd);
    BringWindowToTop(AHwnd);
    Sleep(500);
    GetWindowRect(AHwnd, LRect);
    LW := LRect.Right - LRect.Left;
    LH := LRect.Bottom - LRect.Top;
    LScrBmp.PixelFormat := pf24bit;
    LScrBmp.SetSize(LW, LH);
    LScreenDC := GetDC(0);
    try
      BitBlt(LScrBmp.Canvas.Handle, 0, 0, LW, LH, LScreenDC, LRect.Left, LRect.Top, SRCCOPY);
    finally
      ReleaseDC(0, LScreenDC);
    end;
    LScrBlank := BitmapIsBlank(LScrBmp);
    Check('screen BitBlt produced a NON-blank capture', not LScrBlank,
      Format('%dx%d', [LW, LH]));

    // Save whichever is non-blank (prefer the screen copy) as the deliverable.
    if not LScrBlank then
      SavePng(LScrBmp, APngPath)
    else
      SavePng(LPwBmp, APngPath);
    Check('PNG written (feeds the agent vision channel)',
      FileSizeOf(APngPath) > 1000,
      APngPath + Format(' (%d bytes)', [FileSizeOf(APngPath)]));
  finally
    LPwBmp.Free;
    LScrBmp.Free;
  end;
  Writeln;
end;

// 6-strong) Calculator: find a digit button by AutomationId, Invoke it, read
// the result display back — a verifiable invoke that proves find + invoke + get.
procedure ProbeInvokeCalculator(const AUia: IUIAutomation);
var
  LProc: THandle;
  LCalc, LSeven, LResult: IUIAutomationElement;
  LUnk: IUnknown;
  LInvoke: IUIAutomationInvokePattern;
  LDisplay: string;
  LCalcHwnd: HWND;
  LBaseline: TArray<HWND>;
begin
  Writeln('[6-strong] Calculator: find digit -> Invoke -> read display');
  LBaseline := SnapshotWindows(AUia, 'Calculator');
  if Length(LBaseline) = 0 then
    LBaseline := SnapshotWindows(AUia, 'Calculadora');
  LaunchProcess('calc.exe', LProc);
  LCalc := WaitForNewWindow(AUia, 'Calculator', LBaseline, 15000);
  if LCalc = nil then
    LCalc := WaitForNewWindow(AUia, 'Calculadora', LBaseline, 4000);  // pt-BR label
  Check('attach to a NEW Calculator window', LCalc <> nil, '');
  if LCalc = nil then
  begin
    Writeln('        (Calculator not found — dumping current top-level windows)');
    DumpTopLevelNames(AUia);
    Writeln;
    Exit;
  end;
  LCalcHwnd := ElHwnd(LCalc);   // remember OUR window so teardown kills only it

  // Modern Calculator digit buttons have stable AutomationIds: num7Button, etc.
  LSeven := FindByAutomationId(AUia, LCalc, 'num7Button');
  Check('find digit button by AutomationId (num7Button)', LSeven <> nil, '');
  if LSeven <> nil then
  begin
    if Succeeded(LSeven.GetCurrentPattern(UIA_InvokePatternId, LUnk)) and (LUnk <> nil)
       and Supports(LUnk, IUIAutomationInvokePattern, LInvoke) then
    begin
      Check('button exposes InvokePattern', True, '');
      Check('InvokePattern.Invoke succeeds', Succeeded(LInvoke.Invoke), '');
      Sleep(400);
      // Read the result display back (proves get_property on a real value).
      LResult := FindByAutomationId(AUia, LCalc, 'CalculatorResults');
      if LResult <> nil then
        LDisplay := ElName(LResult);
      Check('display reflects the click (contains 7)', Pos('7', LDisplay) > 0,
        '"' + LDisplay + '"');
    end
    else
      Check('button exposes InvokePattern', False, '');
  end;

  // Close ONLY the Calculator we launched.
  KillByHwnd(LCalcHwnd);
  Writeln;
end;

// --- main --------------------------------------------------------------------

var
  LUia: IUIAutomation;
  LPid: DWORD;
  LProc: THandle;
  LHwnd: HWND;
  LMain: IUIAutomationElement;
  LCount: Integer;
  LPngPath: string;
  LNpBaseline: TArray<HWND>;
begin
  try
    GWorkDir := IncludeTrailingPathDelimiter(TPath.GetTempPath);
    LPngPath := GWorkDir + 'aefos-desktop-probe.png';

    Writeln('Aefos Desktop probe — can a Delphi console drive a REAL app via UIA?');
    Writeln('engine: Winapi.UIAutomation (ships with RAD Studio)');
    Writeln('workdir: ', GWorkDir);
    Writeln;

    CoInitializeEx(nil, COINIT_MULTITHREADED);
    try
      LUia := CreateComObject(CLSID_CUIAutomation) as IUIAutomation;
      Check('CoCreateInstance(CLSID_CUIAutomation) as IUIAutomation', LUia <> nil, '');
      Writeln;

      // 1) list_windows.
      ProbeListWindows(LUia);

      // 2) wait/launch: start Notepad, wait for its window BY NAME (PID-agnostic
      // — Win11 Notepad is a packaged app whose window runs under another
      // process). Snapshot existing Notepad windows FIRST, then wait for a NEW
      // one, so the probe never hijacks a Notepad the user already has open.
      Writeln('[2] launch + wait + attach (Notepad)');
      LNpBaseline := SnapshotWindows(LUia, 'Notepad');
      if Length(LNpBaseline) = 0 then
        LNpBaseline := SnapshotWindows(LUia, 'Bloco de notas');
      LPid := LaunchProcess('notepad.exe', LProc);
      Check('CreateProcess(notepad.exe)', LPid <> 0, Format('pid=%d', [LPid]));
      LMain := WaitForNewWindow(LUia, 'Notepad', LNpBaseline, 15000);
      if LMain = nil then
        LMain := WaitForNewWindow(LUia, 'Bloco de notas', LNpBaseline, 4000);  // pt-BR
      Check('a NEW Notepad window appeared within 15s (attached by Name)', LMain <> nil, '');
      if LMain = nil then
        DumpTopLevelNames(LUia);
      LHwnd := 0;
      if LMain <> nil then
      begin
        Writeln('        attached: [', CtName(ElControlType(LMain)), '] "', ElName(LMain), '"');
        LMain.get_CurrentNativeWindowHandle(LHwnd);
        Check('element -> native HWND', LHwnd <> 0, Format('hwnd=$%x', [LHwnd]));
        // Prove the reverse bridge too: HWND -> element via ElementFromHandle.
        if LHwnd <> 0 then
          Check('UIA ElementFromHandle (HWND -> element)',
            Succeeded(LUia.ElementFromHandle(LHwnd, LMain)) and (LMain <> nil), '');
      end;
      Writeln;

      if LMain <> nil then
      begin
        // 3) inspect: dump the element tree.
        Writeln('[3] inspect element tree (control view, depth<=3)');
        LCount := 0;
        DumpTree(LUia, LMain, 0, 3, LCount);
        Check('tree walk yielded elements', LCount > 0, Format('%d node(s)', [LCount]));
        Writeln;

        // 4/5/6) find edit, type, read back.
        ProbeTypeAndRead(LMain, LUia, LHwnd);

        // 7) capture.
        ProbeCapture(LHwnd, LPngPath);
      end;

      // 6-strong) verifiable invoke against Calculator.
      ProbeInvokeCalculator(LUia);

      // Close Notepad, discarding the unsaved probe text (terminate the REAL
      // owning process — a WM_CLOSE would pop a blocking "save changes?" dialog).
      KillByHwnd(LHwnd);
    finally
      LUia := nil;
      CoUninitialize;
    end;

    Writeln;
    if GFailures = 0 then
    begin
      Writeln('ALL PASS — the Desktop MCP engine is viable from a plain Delphi console.');
      ExitCode := 0;
    end
    else
    begin
      Writeln(Format('%d CHECK(S) FAILED (see above — each is a real finding).', [GFailures]));
      ExitCode := 1;
    end;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ', E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
