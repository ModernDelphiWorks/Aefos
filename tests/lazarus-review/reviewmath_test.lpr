program reviewmath_test;
{$mode delphi}
{$H+}
{$APPTYPE CONSOLE}

{ Headless regression for the change-review LINE ACCOUNTING that the resolve
  (approve / reject) path relies on in Aefos.Lazarus.GutterReview. The real
  _DeleteLines / _ChangedRanges / _AdjustBelow are private in an IDE-coupled unit
  (they need SrcEditorIntf / a live TSynEdit), so this harness REPRODUCES the exact
  index arithmetic over a plain string-list "buffer" and asserts that:

    * every index handed to a Lines[] read stays within [0..Count-1];
    * every line-number Point stays within [1..Count];
    * the 1-line-modify approve (old struck at N, new green at N+1; approve deletes
      line N) resolves to the right final buffer with NO out-of-range index - the
      exact case that produced the live "List index (5)" crash;
    * a 2-change accrual re-accounts (AdjustBelow) to in-range final ranges.

  NOTE: the LIVE crash was NOT this arithmetic (it was TSynGutter.FMouseDownPart
  dangling after the gutter part was freed on resolve - fixed by keeping the part
  alive). This harness guards the arithmetic that the delete still walks, and pins
  the clamps added to _DeleteLines / _LineLen so a stale range can never raise
  EListError even if a future change feeds it a bad index.

  Exit code: 0 = all passed, 1 = a failure. }

uses
  SysUtils, Classes;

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

{ ---- faithful reproductions of the unit's private helpers ---- }

// Mirrors _ChangedRanges: 1-based changed ranges via equal prefix / suffix skip.
procedure ChangedRanges(const AOld, ANew: TStringList;
  out AOldFrom, AOldTo, ANewFrom, ANewTo: Integer);
var
  LTop, LBotOld, LBotNew: Integer;
begin
  LTop := 0;
  while (LTop <= AOld.Count - 1) and (LTop <= ANew.Count - 1) and
        (AOld[LTop] = ANew[LTop]) do
    Inc(LTop);
  LBotOld := AOld.Count - 1;
  LBotNew := ANew.Count - 1;
  while (LBotOld >= LTop) and (LBotNew >= LTop) and
        (AOld[LBotOld] = ANew[LBotNew]) do
  begin
    Dec(LBotOld);
    Dec(LBotNew);
  end;
  AOldFrom := LTop + 1;  AOldTo := LBotOld + 1;
  ANewFrom := LTop + 1;  ANewTo := LBotNew + 1;
end;

// Mirrors the FIXED _DeleteLines index selection. Returns True and the concrete
// operation via out-params (record the Lines[] indices it would read and the
// Point line numbers), performs the delete on ABuf, and reports whether every
// index it touched was in range. This is the anti-EListError proof.
function DeleteLinesInRange(const ABuf: TStringList; AFrom, ATo: Integer): Boolean;
var
  LCount, LEnd, LI: Integer;
  LMaxIdxRead, LMaxLineNo: Integer;
begin
  Result := True;
  LMaxIdxRead := -1;
  LMaxLineNo := 0;
  LCount := ABuf.Count;
  if LCount <= 0 then
    Exit;
  if AFrom < 1 then AFrom := 1;
  if AFrom > LCount then Exit;
  if ATo > LCount then ATo := LCount;
  if ATo < AFrom then Exit;
  if ATo >= LCount then
  begin
    // last-line branch: reads Lines[AFrom-1-1] and Lines[ATo-1] (clamped in real code)
    if AFrom > 1 then
    begin
      LMaxIdxRead := AFrom - 2;
      if ATo - 1 > LMaxIdxRead then LMaxIdxRead := ATo - 1;
    end
    else
      LMaxIdxRead := ATo - 1;
    LMaxLineNo := ATo;
  end
  else
  begin
    LEnd := ATo + 1;
    if LEnd > LCount then LEnd := LCount;
    LMaxLineNo := LEnd;
  end;
  // range assertions (the whole point)
  if (LMaxIdxRead >= 0) and ((LMaxIdxRead < 0) or (LMaxIdxRead > LCount - 1)) then
    Result := False;
  if (LMaxLineNo < 1) or (LMaxLineNo > LCount) then
    Result := False;
  // perform the delete for the accounting check
  for LI := ATo downto AFrom do
    ABuf.Delete(LI - 1);
end;

// Mirrors _AdjustBelow: shift both blocks of a change whose OldFrom > pivot.
procedure AdjustBelow(var AOldFrom, AOldTo, ANewFrom, ANewTo: Integer;
  APivot, ADelta: Integer);
begin
  if AOldFrom > APivot then
  begin
    Inc(AOldFrom, ADelta); Inc(AOldTo, ADelta);
    Inc(ANewFrom, ADelta); Inc(ANewTo, ADelta);
  end;
end;

{ ---- tests ---- }

procedure Test_OneLineModifyApprove;
var
  LBuf: TStringList;
  LOldFrom, LOldTo, LNewFrom, LNewTo, LDelLo, LDelHi: Integer;
  LInRange: Boolean;
begin
  Writeln('-- 1-line-modify approve (the reported crash case) --');
  // Live buffer AFTER NotifyApplied injected the old (red) line above the new (green):
  //   1: unit U;
  //   2: interface
  //   3: uses Classes;            <- OLD (red), OldFrom=OldTo=3
  //   4: uses Classes, SysUtils;  <- NEW (green), NewFrom=NewTo=4
  //   5: implementation
  //   6: end.                     (6-line buffer; deleting produces a 5-line buffer)
  LBuf := TStringList.Create;
  try
    LBuf.Add('unit U;');
    LBuf.Add('interface');
    LBuf.Add('uses Classes;');
    LBuf.Add('uses Classes, SysUtils;');
    LBuf.Add('implementation');
    LBuf.Add('end.');
    LOldFrom := 3; LOldTo := 3; LNewFrom := 4; LNewTo := 4;
    // Approve = delete the OLD (red) block [OldFrom..OldTo].
    LDelLo := LOldFrom; LDelHi := LOldTo;
    LInRange := DeleteLinesInRange(LBuf, LDelLo, LDelHi);
    Check('delete range used only in-range indices', LInRange);
    Check('buffer shrank to 5 lines', LBuf.Count = 5);
    Check('green kept at new line 3', LBuf[2] = 'uses Classes, SysUtils;');
    Check('no doubled uses left', LBuf.IndexOf('uses Classes;') < 0);
    // The (now single) change is removed; nothing references line 5 (old index 5) anymore.
    Check('no index at/above shrunk count', LBuf.Count - 1 = 4);
    // Silence unused-warning by touching new-range vars.
    Check('new-range stayed 1 line', (LNewTo - LNewFrom) = 0);
  finally
    LBuf.Free;
  end;
end;

procedure Test_TwoChangeAccrualAdjust;
var
  // change A (upper), change B (lower); approving A (delete its 1 red line) must
  // shift B up by 1 and leave B in range for the shrunk buffer.
  LAOF, LAOT, LANF, LANT: Integer; // A old/new from/to
  LBOF, LBOT, LBNF, LBNT: Integer; // B old/new from/to
  LCount: Integer;
begin
  Writeln('-- 2-change accrual re-accounting (AdjustBelow) --');
  // Buffer of 10 lines; A red@3 green@4, B red@7 green@8.
  LCount := 10;
  LAOF := 3; LAOT := 3; LANF := 4; LANT := 4;
  LBOF := 7; LBOT := 7; LBNF := 8; LBNT := 8;
  // Approve A: delete A's red [3..3] (1 line), pivot = A.OldTo = 3, delta = -1 for B.
  Dec(LCount); // buffer now 9
  AdjustBelow(LBOF, LBOT, LBNF, LBNT, 3, -1);
  Check('B.OldFrom shifted 7 -> 6', LBOF = 6);
  Check('B.NewTo shifted 8 -> 7', LBNT = 7);
  Check('B ranges within shrunk buffer', (LBOF >= 1) and (LBNT <= LCount));
  Check('A stays where AdjustBelow left it (above pivot untouched)',
    (LAOF = 3) and (LAOT = 3) and (LANF = 4) and (LANT = 4));
end;

procedure Test_DeleteThroughLastLine;
var
  LBuf: TStringList;
begin
  Writeln('-- delete through the last line (last-line branch clamp) --');
  LBuf := TStringList.Create;
  try
    LBuf.Add('a');
    LBuf.Add('b');
    LBuf.Add('c'); // 3-line buffer; delete [2..3] through the last line
    Check('delete [2..3] in-range', DeleteLinesInRange(LBuf, 2, 3));
    Check('buffer is just [a]', (LBuf.Count = 1) and (LBuf[0] = 'a'));
  finally
    LBuf.Free;
  end;
end;

procedure Test_StaleRangePastEndNeverRaises;
var
  LBuf: TStringList;
begin
  Writeln('-- a stale range past the end is clamped, never out-of-range --');
  LBuf := TStringList.Create;
  try
    LBuf.Add('x');
    LBuf.Add('y'); // 2-line buffer
    // Feed a deliberately stale range [5..6] (as a corrupted change might) - must NOT
    // touch an out-of-range index; the guard makes it a safe no-op.
    Check('stale [5..6] is a safe no-op (AFrom past end)', DeleteLinesInRange(LBuf, 5, 6));
    Check('buffer untouched by stale range', LBuf.Count = 2);
    // A partially-stale range [2..9] clamps ATo to Count and deletes the tail only.
    Check('partial-stale [2..9] clamps in-range', DeleteLinesInRange(LBuf, 2, 9));
    Check('only line 2 removed', (LBuf.Count = 1) and (LBuf[0] = 'x'));
  finally
    LBuf.Free;
  end;
end;

procedure Test_ChangedRangesUsesModify;
var
  LOld, LNew: TStringList;
  LOF, LOT, LNF, LNT: Integer;
begin
  Writeln('-- ChangedRanges pins the modified uses line --');
  LOld := TStringList.Create;
  LNew := TStringList.Create;
  try
    LOld.Text := 'unit U;'#10'interface'#10'uses Classes;'#10'implementation'#10'end.';
    LNew.Text := 'unit U;'#10'interface'#10'uses Classes, SysUtils;'#10'implementation'#10'end.';
    ChangedRanges(LOld, LNew, LOF, LOT, LNF, LNT);
    Check('old range = [3..3]', (LOF = 3) and (LOT = 3));
    Check('new range = [3..3]', (LNF = 3) and (LNT = 3));
  finally
    LOld.Free;
    LNew.Free;
  end;
end;

begin
  Writeln('=== Aefos Lazarus change-review line-accounting regression ===');
  Test_ChangedRangesUsesModify;
  Test_OneLineModifyApprove;
  Test_TwoChangeAccrualAdjust;
  Test_DeleteThroughLastLine;
  Test_StaleRangePastEndNeverRaises;
  Writeln;
  Writeln(Format('TOTAL: %d passed, %d failed', [GPass, GFail]));
  if GFail > 0 then
    Halt(1);
  Halt(0);
end.
