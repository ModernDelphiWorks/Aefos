{ controllerprobe - end-to-end proof of the HEADLESS terminal controller under
  FPC (Aefos.Lazarus.TerminalController). Drives the full chain the Lazarus
  terminal will run, THROUGH the controller:

    controller.Start(cmd.exe)        -> ConPTY spawns a real shell
    controller.WriteInput('echo ..') -> keystrokes reach the PTY stdin
    reader thread + Synchronize      -> PTY output feeds the TVTermBuffer
    buffer.RowText                   -> the echoed text is read back off the grid

  Proves the controller ties ConPTY (#258) + a reader thread + TVTermBuffer (#259)
  together AND that write-input works (the command is TYPED over stdin, not passed
  as cmd /c). Requires Windows 10 1809+ (ConPTY).

  This is a plain console app with no message loop, so it must pump the reader
  thread's Synchronize calls itself via CheckSynchronize - without that the reader
  blocks on its first marshaled feed and the buffer never fills.

  MUST run with a REAL console. ConPTY needs the host process to own a console; if
  stdout is a redirected PIPE (a CI/shell capture) the child never attaches and its
  echo leaks to the console - only ConPTY's init sequence arrives. The verdict is
  therefore written to controllerprobe-result.txt beside the exe as well as stdout.

  libvterm is now a RUNTIME DLL (Aefos.OTA.Terminal.Core.LibVTerm imports it via
  external 'libvterm.dll'), so no static object link / mingw import libs are needed
  to build; libvterm.dll must sit beside the exe at RUN time.

  BUILD + RUN (repo root, after scripts\build-libvterm-fpc.ps1 produced the DLL):
    fpc -Mdelphi -O2 -Fu source\compat -Fu source\terminal\Core \
      -Fu source\lazarus\terminal -FU <tempdir> \
      tests\lazarus-terminal\controllerprobe.lpr
    copy source\terminal\ThirdParty\libvterm\obj\libvterm.dll tests\lazarus-terminal\
    powershell Start-Process tests\lazarus-terminal\controllerprobe.exe -Wait -WindowStyle Hidden
    type tests\lazarus-terminal\controllerprobe-result.txt
      ->  AEFOS_CTRL_OK grid row N saw "AEFOSVT" (typed over stdin) }
program controllerprobe;
{$mode delphi}{$H+}
uses
  Windows, SysUtils, Classes,
  Aefos.OTA.Terminal.Core.ConPTY,
  Aefos.OTA.Terminal.Core.VTermBuffer,
  Aefos.Lazarus.TerminalController;

const
  CNeedle = 'AEFOSVT';
  CCols   = 80;
  CRows   = 25;

procedure Emit(const AMsg: string);
begin
  WriteLn(AMsg);
  with TStringList.Create do
  try
    Add(AMsg);
    SaveToFile(ExtractFilePath(ParamStr(0)) + 'controllerprobe-result.txt');
  finally
    Free;
  end;
end;

// Pump the reader thread's marshaled feeds for roughly AMillis while checking
// whether the needle has landed on the grid yet. Returns the row it was found
// on, or -1.
function PumpUntil(ABuffer: TVTermBuffer; ACtl: TAefosTerminalController;
  AMillis: Integer): Integer;
var
  LDeadline: QWord;
  LRow: Integer;
begin
  Result := -1;
  LDeadline := GetTickCount64 + QWord(AMillis);
  while GetTickCount64 < LDeadline do
  begin
    CheckSynchronize(50); // service the reader thread's FeedBytes -> buffer
    for LRow := 0 to CRows - 1 do
      if Pos(CNeedle, ABuffer.RowText(LRow)) > 0 then
        Exit(LRow);
    if not ACtl.IsProcessAlive then
    begin
      // Child gone; drain a last round of marshaled output, then re-scan once.
      CheckSynchronize(100);
      for LRow := 0 to CRows - 1 do
        if Pos(CNeedle, ABuffer.RowText(LRow)) > 0 then
          Exit(LRow);
      Break;
    end;
  end;
end;

var
  LBuffer: TVTermBuffer;
  LCtl: TAefosTerminalController;
  LFound: Integer;
begin
  if not TConPTY.Instance.IsAvailable then
  begin
    Emit('AEFOS_CTRL_SKIP ConPTY not available (needs Windows 10 1809+)');
    Halt(2);
  end;

  LBuffer := TVTermBuffer.Create(CCols, CRows);
  try
    LCtl := TAefosTerminalController.Create(LBuffer);
    try
      LCtl.Start('cmd.exe');

      // Let the shell print its banner and first prompt, then TYPE the command
      // over stdin through the controller (proves write-input), then ask it to
      // exit so the run completes deterministically.
      PumpUntil(LBuffer, LCtl, 600);
      LCtl.WriteInput('echo ' + CNeedle + #13#10);
      PumpUntil(LBuffer, LCtl, 400);
      LCtl.WriteInput('exit'#13#10);

      // Scan the LIVE grid (before Stop, whose teardown could clear the frame).
      LFound := PumpUntil(LBuffer, LCtl, 4000);

      if LFound >= 0 then
        Emit('AEFOS_CTRL_OK grid row ' + IntToStr(LFound) + ' saw "' + CNeedle +
          '" (typed over stdin)')
      else
        Emit('AEFOS_CTRL_FAIL needle "' + CNeedle +
          '" not in grid (run with a REAL console, not piped stdout)');
    finally
      LCtl.Free;
    end;
  finally
    LBuffer.Free;
  end;
end.
