{ vtprobe - keystone proof of the libvterm engine under FPC via the REAL binding
  unit (Aefos.OTA.Terminal.Core.LibVTerm). Proves the FPC (IFDEF) sweep of the
  binding compiles and links, and that bytes render into the cell grid.

  BUILD + RUN (repo root): build libvterm first, then:
    <fpc>\fpc.exe -Mdelphi -O2 -Fu source\terminal\Core -Fl"<mingw>\i686-w64-mingw32\lib" tests\lazarus-terminal\vtprobe.lpr
    tests\lazarus-terminal\vtprobe.exe  ->  AEFOS_VT_OK grid row0="AEFOS" }
program vtprobe;
{$mode delphi}{$H+}
uses Aefos.OTA.Terminal.Core.LibVTerm;
{$LINKLIB mingwex}
{$LINKLIB ucrt}
var
  LVt: PVTerm;
  LScr: PVTermScreen;
  LCell: TVTermScreenCell;
  LPos: TVTermPos;
  LInput: AnsiString;
  LOk: Boolean;
  LI: Integer;
  LGot: AnsiString;
begin
  LVt := vterm_new(25, 80);
  if LVt = nil then begin WriteLn('AEFOS_VT_FAIL new nil'); Halt(1); end;
  vterm_set_utf8(LVt, 1);
  LScr := vterm_obtain_screen(LVt);
  vterm_screen_reset(LScr, 1);
  LInput := 'AEFOS';
  vterm_input_write(LVt, PAnsiChar(LInput), Length(LInput));
  LGot := ''; LOk := True;
  for LI := 0 to Length(LInput) - 1 do
  begin
    LPos.row := 0; LPos.col := LI;
    FillChar(LCell, SizeOf(LCell), 0);
    vterm_screen_get_cell(LScr, LPos, @LCell);
    LGot := LGot + AnsiChar(LCell.chars[0]);
    if LCell.chars[0] <> LongWord(Ord(LInput[LI + 1])) then LOk := False;
  end;
  vterm_free(LVt);
  if LOk then WriteLn('AEFOS_VT_OK grid row0="', LGot, '" (fed "', LInput, '")')
  else WriteLn('AEFOS_VT_FAIL grid mismatch got="', LGot, '"');
end.
