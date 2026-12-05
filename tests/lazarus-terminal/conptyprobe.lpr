{ conptyprobe - the terminal engine end to end under FPC: spawn a REAL shell
  through a Windows pseudo-console (ConPTY), pipe its output into libvterm, and
  read the echoed text back out of the rendered cell grid.

  Proves the whole chain the Lazarus terminal will run: ConPTY (Win32) +
  Aefos.OTA.Terminal.Core.ConPTY (swept) + the libvterm binding (swept, PR 257).
  Requires Windows 10 1809+ (ConPTY). UI is a later slice.

  ⚠️ MUST run with a REAL console. ConPTY needs the host process to own a console;
  if stdout is a redirected PIPE (a shell/CI that captures output) the child never
  attaches and its echo leaks to the console - only ConPTY's init sequence arrives.
  (An identical minimal C program on the same toolchain behaves the same way, so
  this is a ConPTY-under-redirected-stdout fact, not an FPC issue.) The result is
  therefore written to conptyprobe-result.txt beside the exe as well as stdout.

  BUILD + RUN (repo root, after building libvterm for FPC):
    fpc -Mdelphi -O2 -Fu source\terminal\Core -Fl"<mingw>\i686-w64-mingw32\lib" tests\lazarus-terminal\conptyprobe.lpr
    powershell Start-Process tests\lazarus-terminal\conptyprobe.exe -Wait -WindowStyle Hidden
    type tests\lazarus-terminal\conptyprobe-result.txt   ->  AEFOS_CONPTY_OK grid ... saw "AEFOSVT" }
program conptyprobe;
{$mode delphi}{$H+}
uses
  Windows, SysUtils, Classes,
  Aefos.OTA.Terminal.Core.ConPTY,
  Aefos.OTA.Terminal.Core.LibVTerm;
{$LINKLIB mingwex}
{$LINKLIB ucrt}

{ FPC's friendly CreateProcessA takes `const lpStartupInfo: TStartupInfo`, and a
  const record parameter may be passed BY VALUE - copying only the 68-byte base
  STARTUPINFO, WITHOUT the STARTUPINFOEX's trailing lpAttributeList. With
  EXTENDED_STARTUPINFO_PRESENT the kernel then reads garbage for the attribute
  list and the child never attaches to the pseudoconsole (its output leaks to the
  real console; the pipe carries only ConPTY's own init sequence). Declaring the
  raw API with a Pointer for lpStartupInfo lets us pass @LStartup so the real,
  contiguous EX struct reaches the kernel. }
function CreateProcessEx(lpApplicationName: Pointer; lpCommandLine: Pointer;
  lpProcessAttributes, lpThreadAttributes: Pointer; bInheritHandles: BOOL;
  dwCreationFlags: DWORD; lpEnvironment, lpCurrentDirectory: Pointer;
  lpStartupInfo: Pointer; lpProcessInformation: Pointer): BOOL; stdcall;
  external 'kernel32' name 'CreateProcessW';

const
  CNeedle = 'AEFOSVT';
  CRows   = 25;
  CCols   = 80;

function GridText(AVt: PVTerm; ARow: Integer): AnsiString;
var
  LScr: PVTermScreen;
  LCell: TVTermScreenCell;
  LPos: TVTermPos;
  LCol: Integer;
  LCh: LongWord;
begin
  Result := '';
  LScr := vterm_obtain_screen(AVt);
  for LCol := 0 to CCols - 1 do
  begin
    LPos.row := ARow; LPos.col := LCol;
    FillChar(LCell, SizeOf(LCell), 0);
    vterm_screen_get_cell(LScr, LPos, @LCell);
    LCh := LCell.chars[0];
    if (LCh >= 32) and (LCh < 127) then
      Result := Result + AnsiChar(LCh);
  end;
end;

var
  LConPTY: TConPTY;
  LSize: TCoord;
  LPtyIn, LPtyOut, LWritePipe, LReadPipe: THandle;
  LHPC: HPCON;
  LStartup: TStartupInfoEx;
  LAttrSize: NativeUInt;
  LProcInfo: TProcessInformation;
  LCmd: WideString;
  LVt: PVTerm;
  LScr: PVTermScreen;
  LBuf: array[0..4095] of Byte;
  LAvail, LRead: DWORD;
  LDeadline: QWord;
  LRow, LFound: Integer;
  LText: AnsiString;
  LOk: Boolean;
  LTotal: Integer;
  LChildGone: Boolean;
  LGraceUntil: QWord;
begin
  LConPTY := TConPTY.Instance;
  if not LConPTY.IsAvailable then
  begin
    WriteLn('AEFOS_CONPTY_SKIP ConPTY not available (needs Windows 10 1809+)');
    Halt(2);
  end;

  // Two anonymous pipes: one carries our input to the PTY, one carries the PTY's
  // output back. CreatePseudoConsole takes the PTY-side ends.
  if not CreatePipe(LPtyIn, LWritePipe, nil, 0) then RaiseLastOSError;
  if not CreatePipe(LReadPipe, LPtyOut, nil, 0) then RaiseLastOSError;

  LSize.X := CCols; LSize.Y := CRows;
  if LConPTY.CreatePseudoConsole(LSize, LPtyIn, LPtyOut, 0, LHPC) <> S_OK then
    raise Exception.Create('CreatePseudoConsole failed');
  // The pseudo-console duplicated the PTY-side handles; drop our copies.
  CloseHandle(LPtyIn);
  CloseHandle(LPtyOut);

  // STARTUPINFOEX with the PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE attribute pointing
  // at the HPCON value - the standard ConPTY spawn dance (mirrors TerminalHost).
  LAttrSize := 0;
  LConPTY.InitializeProcThreadAttributeList(nil, 1, 0, LAttrSize);
  FillChar(LStartup, SizeOf(TStartupInfoEx), 0);
  LStartup.StartupInfo.cb := SizeOf(TStartupInfoEx);
  LStartup.lpAttributeList := AllocMem(LAttrSize);
  try
    if not LConPTY.InitializeProcThreadAttributeList(LStartup.lpAttributeList, 1, 0, LAttrSize) then
      RaiseLastOSError;
    if not LConPTY.UpdateProcThreadAttribute(LStartup.lpAttributeList, 0,
      PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE, Pointer(LHPC), SizeOf(LHPC), nil, nil) then
      RaiseLastOSError;

    FillChar(LProcInfo, SizeOf(LProcInfo), 0);
    // Echo, then linger ~1s: ConPTY renders the frame incrementally, and a child
    // that exits instantly can be gone before conhost paints the echo. The ping
    // keeps the pseudo-console alive long enough for the render to reach the pipe.
    LCmd := 'cmd.exe /c echo ' + WideString(CNeedle) +
      ' & ping -n 2 127.0.0.1 > nul';
    if not CreateProcessEx(nil, PWideChar(LCmd), nil, nil, False,
      EXTENDED_STARTUPINFO_PRESENT, nil, nil,
      @LStartup, @LProcInfo) then
      RaiseLastOSError;
  finally
    if LStartup.lpAttributeList <> nil then
    begin
      LConPTY.DeleteProcThreadAttributeList(LStartup.lpAttributeList);
      FreeMem(LStartup.lpAttributeList);
    end;
  end;

  // Feed the PTY output into libvterm until the child exits (or a 5s budget).
  LVt := vterm_new(CRows, CCols);
  vterm_set_utf8(LVt, 1);
  LScr := vterm_obtain_screen(LVt);
  vterm_screen_reset(LScr, 1);
  // Read the PTY output DURING the run (conhost streams incrementally and blocks
  // if the pipe fills), feeding vterm, until the child exits plus a short grace.
  // We scan the grid HERE - BEFORE ClosePseudoConsole, whose teardown emits
  // \x1b[2J and would wipe the very frame we are looking for.
  LTotal := 0;
  LChildGone := False;
  LGraceUntil := 0;
  LDeadline := GetTickCount64 + 6000;
  while GetTickCount64 < LDeadline do
  begin
    LAvail := 0;
    if PeekNamedPipe(LReadPipe, nil, 0, nil, @LAvail, nil) and (LAvail > 0) then
    begin
      if ReadFile(LReadPipe, LBuf[0], SizeOf(LBuf), LRead, nil) and (LRead > 0) then
      begin
        vterm_input_write(LVt, PAnsiChar(@LBuf[0]), LRead);
        Inc(LTotal, LRead);
      end;
    end
    else
    begin
      if (not LChildGone) and
         (WaitForSingleObject(LProcInfo.hProcess, 0) = WAIT_OBJECT_0) then
      begin
        LChildGone := True;
        LGraceUntil := GetTickCount64 + 250;
      end;
      if LChildGone and (GetTickCount64 > LGraceUntil) then Break;
      Sleep(10);
    end;
  end;

  // Scan the LIVE grid for the echoed needle (before the teardown clear).
  LOk := False; LFound := -1; LText := '';
  for LRow := 0 to CRows - 1 do
  begin
    LText := GridText(LVt, LRow);
    if Pos(CNeedle, LText) > 0 then begin LOk := True; LFound := LRow; Break; end;
  end;

  vterm_free(LVt);
  LConPTY.ClosePseudoConsole(LHPC);
  CloseHandle(LReadPipe);
  CloseHandle(LWritePipe);
  CloseHandle(LProcInfo.hThread);
  CloseHandle(LProcInfo.hProcess);

  // Result goes to BOTH stdout (interactive) and a file next to the exe. The file
  // matters because this probe MUST run with a REAL console: ConPTY needs the host
  // process to own a console, and if stdout is a redirected PIPE (a CI capture, a
  // shell that pipes output) the child never attaches - its echo leaks to the
  // console and only ConPTY's own init sequence reaches us. Launch it detached
  // (Start-Process / start) and read conptyprobe-result.txt.
  if LOk then
    LText := 'AEFOS_CONPTY_OK grid row ' + IntToStr(LFound) + ' saw "' + CNeedle + '"'
  else
    LText := 'AEFOS_CONPTY_FAIL bytes=' + IntToStr(LTotal) + ' needle "' + CNeedle +
      '" not in grid (run with a REAL console, not piped stdout)';
  WriteLn(LText);
  with TStringList.Create do
  try
    Add(LText);
    SaveToFile(ExtractFilePath(ParamStr(0)) + 'conptyprobe-result.txt');
  finally
    Free;
  end;
end.
