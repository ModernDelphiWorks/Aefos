{ bufprobe - keystone proof of the BUFFER LAYER under FPC via the real
  screen-model adapter (Aefos.OTA.Terminal.Core.VTermBuffer). Proves the FPC
  (IFDEF) sweep of the buffer layer - VTermBuffer + its CellColor / Hyperlink
  / Reflow / SixelDecode deps + the Aefos.Compat.Json shim - compiles, links the
  libvterm FPC object, and that shell-style bytes feed through into the
  high-level TTerminalCell grid AND survive a JSON save/restore round-trip.

  No ConPTY here: a pure in-process buffer feed, so (unlike conptyprobe) it needs
  no real console and runs fine under captured/piped stdout. The verdict is still
  written to bufprobe-result.txt beside the exe for convenience.

  BUILD + RUN (repo root, after building libvterm for FPC):
    <fpc>\fpc.exe -Mdelphi -O2 -Fu source\compat -Fu source\terminal\Core \
      -Fl"<mingw>\i686-w64-mingw32\lib" tests\lazarus-terminal\bufprobe.lpr
    tests\lazarus-terminal\bufprobe.exe
      ->  AEFOS_BUF_OK grid row0="AEFOS" colored+restored "OK" }
program bufprobe;
{$mode delphi}{$H+}
uses
  SysUtils, Classes,
  Aefos.Compat.Json,
  Aefos.OTA.Terminal.Core.CellColor,
  Aefos.OTA.Terminal.Core.VTermBuffer;
{$LINKLIB mingwex}
{$LINKLIB ucrt}

const
  CCols = 80;
  CRows = 25;

var
  LBuf: TVTermBuffer;
  LRow0: string;
  LCellA: TTerminalCell;
  LColoredOk: Boolean;
  LSaved: string;
  LRestored: TVTermBuffer;
  LRestoredRow: string;
  LRestoredCell: TTerminalCell;
  LText: string;
  LOk: Boolean;

  procedure Emit(const AMsg: string);
  begin
    WriteLn(AMsg);
    with TStringList.Create do
    try
      Add(AMsg);
      SaveToFile(ExtractFilePath(ParamStr(0)) + 'bufprobe-result.txt');
    finally
      Free;
    end;
  end;

begin
  LOk := True;

  LBuf := TVTermBuffer.Create(CCols, CRows);
  try
    // 1) plain shell-style bytes -> high-level cell grid.
    LBuf.Feed('AEFOS'#13#10);
    LRow0 := LBuf.RowText(0);
    LCellA := LBuf.Cell(0, 0);
    if Pos('AEFOS', LRow0) <> 1 then
    begin
      Emit('AEFOS_BUF_FAIL row0 text mismatch got="' + LRow0 + '"');
      Halt(1);
    end;
    // Ch is a UCS4Char codepoint now — compare and render via its ordinal.
    if LCellA.Ch <> Ord('A') then
    begin
      Emit('AEFOS_BUF_FAIL cell(0,0) char mismatch got=' + IntToStr(LCellA.Ch));
      Halt(1);
    end;

    // 2) an ANSI-colored run: SGR 31 (red fg) then "RED". The cell must carry a
    // non-default foreground color so the color path (CellColor) is exercised.
    LBuf.Feed(#27'[31mRED'#27'[0m');
    LColoredOk := False;
    LText := LBuf.RowText(1);
    if Pos('RED', LText) = 1 then
    begin
      LCellA := LBuf.Cell(0, 1);
      // Red is SGR index 1; libvterm reports it as an indexed color. We only
      // assert the foreground is no longer the default kind.
      LColoredOk := (LCellA.Ch = Ord('R')) and (LCellA.Fg.Kind <> ckDefault);
    end;
    if not LColoredOk then
      LOk := False;

    // 3) JSON save/restore round-trip - the block this branch fixed. Save the
    // live grid, rebuild a fresh buffer from the payload, and re-read the grid.
    LSaved := LBuf.SaveStateJSON;
  finally
    LBuf.Free;
  end;

  LRestored := TVTermBuffer.Create(CCols, CRows);
  try
    if not LRestored.LoadStateJSON(LSaved) then
    begin
      Emit('AEFOS_BUF_FAIL LoadStateJSON returned False');
      Halt(1);
    end;
    LRestoredRow := LRestored.RowText(0);
    LRestoredCell := LRestored.Cell(0, 1);
    if Pos('AEFOS', LRestoredRow) <> 1 then
      LOk := False;
    // The restored red cell must still carry a non-default fg (proves the color
    // fields survived the number-array serialize/deserialize).
    if (LRestoredCell.Ch <> Ord('R')) or (LRestoredCell.Fg.Kind = ckDefault) then
      LOk := False;
  finally
    LRestored.Free;
  end;

  if LOk then
    Emit('AEFOS_BUF_OK grid row0="' + LRow0 + '" colored+restored "OK" ' +
      '(saved ' + IntToStr(Length(LSaved)) + ' bytes JSON)')
  else
    Emit('AEFOS_BUF_FAIL round-trip/colored check failed ' +
      '(row0="' + LRow0 + '" restoredRow0="' + LRestoredRow + '")');
end.
