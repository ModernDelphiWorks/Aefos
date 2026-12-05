program TestToolsText;

{$APPTYPE CONSOLE}

{
  Standalone validation of Aefos.Tools.Text — the pure line/column
  manipulation engine. Build + run with dcc32 37.0:

    dcc32 -B "-NSSystem;System.Win;Winapi" -U"<rtl>" TestToolsText.dpr

  ExitCode = number of failed assertions (0 = all green).
}

uses
  System.SysUtils,
  Tests.Tools.Framework,
  Aefos.Tools.Text;

const
  CR = #13;
  LF = #10;
  CRLF = #13#10;

procedure TestQueries;
begin
  Writeln('-- Queries --');
  CheckEqualInt(1, TTextEditor.CountLines(''), 'CountLines empty = 1');
  CheckEqualInt(1, TTextEditor.CountLines('a'), 'CountLines single = 1');
  CheckEqualInt(2, TTextEditor.CountLines('a' + CRLF + 'b'), 'CountLines two = 2');
  CheckEqualInt(2, TTextEditor.CountLines('a' + CRLF), 'CountLines trailing newline = 2');
  CheckEqualStr('b', TTextEditor.GetLine('a' + CRLF + 'b', 2), 'GetLine 2 = b');
  CheckEqualStr('', TTextEditor.GetLine('a' + CRLF + 'b', 99), 'GetLine OOR = empty');
  CheckEqualStr(CRLF, TTextEditor.DetectEol('a' + CRLF + 'b'), 'DetectEol CRLF');
  CheckEqualStr(LF, TTextEditor.DetectEol('a' + LF + 'b'), 'DetectEol LF');
  CheckEqualStr(CRLF, TTextEditor.DetectEol('abc'), 'DetectEol default CRLF');
end;

procedure TestInsertLine;
var
  R: TToolTextResult;
begin
  Writeln('-- InsertLine --');
  R := TTextEditor.InsertLine('a' + CRLF + 'b', 2, 'X');
  Check(R.Ok, 'InsertLine ok');
  CheckEqualStr('a' + CRLF + 'X' + CRLF + 'b', R.Content, 'InsertLine middle');
  CheckEqualInt(1, R.LinesAffected, 'InsertLine 1 line affected');

  R := TTextEditor.InsertLine('a', 2, 'X');
  CheckEqualStr('a' + CRLF + 'X', R.Content, 'InsertLine at count+1 appends');

  R := TTextEditor.InsertLine('a', 5, 'X');
  Check(R.Outcome = ttLineOutOfRange, 'InsertLine OOR');

  R := TTextEditor.InsertLine('a' + CRLF + 'b', 2, 'X' + LF + 'Y');
  CheckEqualStr('a' + CRLF + 'X' + CRLF + 'Y' + CRLF + 'b', R.Content,
    'InsertLine multiline normalised to CRLF');
  CheckEqualInt(2, R.LinesAffected, 'InsertLine 2 lines affected');
end;

procedure TestReplaceRemove;
var
  R: TToolTextResult;
begin
  Writeln('-- Replace / Remove line --');
  R := TTextEditor.ReplaceLine('a' + CRLF + 'b', 1, 'X');
  CheckEqualStr('X' + CRLF + 'b', R.Content, 'ReplaceLine 1');

  R := TTextEditor.ReplaceLine('a', 9, 'X');
  Check(R.Outcome = ttLineOutOfRange, 'ReplaceLine OOR');

  R := TTextEditor.RemoveLine('a' + CRLF + 'b' + CRLF + 'c', 2);
  CheckEqualStr('a' + CRLF + 'c', R.Content, 'RemoveLine middle');

  R := TTextEditor.RemoveLines('a' + CRLF + 'b' + CRLF + 'c', 1, 2);
  CheckEqualStr('c', R.Content, 'RemoveLines 1..2');

  R := TTextEditor.RemoveLines('a' + CRLF + 'b', 2, 1);
  Check(R.Outcome = ttInvalidArgument, 'RemoveLines from>to invalid');
end;

procedure TestAppendLine;
var
  R: TToolTextResult;
begin
  Writeln('-- AppendLine --');
  R := TTextEditor.AppendLine('a', 'b');
  CheckEqualStr('a' + CRLF + 'b', R.Content, 'AppendLine no trailing');

  R := TTextEditor.AppendLine('a' + CRLF, 'b');
  CheckEqualStr('a' + CRLF + 'b' + CRLF, R.Content,
    'AppendLine respects trailing newline');

  R := TTextEditor.AppendLine('', 'x');
  CheckEqualStr('x' + CRLF, R.Content, 'AppendLine to empty doc');
end;

procedure TestInsertAt;
var
  R: TToolTextResult;
begin
  Writeln('-- InsertAt (column) --');
  R := TTextEditor.InsertAt('hello', 1, 6, '!');
  CheckEqualStr('hello!', R.Content, 'InsertAt end of line');

  R := TTextEditor.InsertAt('hello', 1, 1, '>>');
  CheckEqualStr('>>hello', R.Content, 'InsertAt start of line');

  R := TTextEditor.InsertAt('hello', 1, 3, 'X');
  CheckEqualStr('heXllo', R.Content, 'InsertAt mid line');

  R := TTextEditor.InsertAt('hello', 1, 99, 'x');
  Check(R.Outcome = ttColumnOutOfRange, 'InsertAt col OOR');

  R := TTextEditor.InsertAt('hello', 2, 1, 'x');
  Check(R.Outcome = ttLineOutOfRange, 'InsertAt line OOR');

  R := TTextEditor.InsertAt('abcd', 1, 3, 'X' + LF + 'Y');
  CheckEqualStr('abX' + CRLF + 'Ycd', R.Content, 'InsertAt multiline splits line');
end;

procedure TestRanges;
var
  R: TToolTextResult;
begin
  Writeln('-- Delete / Replace range --');
  R := TTextEditor.DeleteRange('hello', 1, 2, 1, 4);
  CheckEqualStr('hlo', R.Content, 'DeleteRange within line');

  R := TTextEditor.DeleteRange('ab' + CRLF + 'cd', 1, 2, 2, 2);
  CheckEqualStr('ad', R.Content, 'DeleteRange across lines');

  R := TTextEditor.DeleteRange('hello', 1, 4, 1, 2);
  Check(R.Outcome = ttInvalidArgument, 'DeleteRange start>end invalid');

  R := TTextEditor.ReplaceRange('hello', 1, 2, 1, 4, 'XY');
  CheckEqualStr('hXYlo', R.Content, 'ReplaceRange within line');
end;

procedure TestSearch;
var
  M: TArray<TToolTextMatch>;
  R: TToolTextResult;
begin
  Writeln('-- Search / ReplaceAll --');
  M := TTextEditor.FindAll('foo bar foo', 'foo', True);
  CheckEqualInt(2, Length(M), 'FindAll 2 occurrences');
  if Length(M) = 2 then
  begin
    CheckEqualInt(1, M[0].Column, 'FindAll first col 1');
    CheckEqualInt(9, M[1].Column, 'FindAll second col 9');
  end;
  M := TTextEditor.FindAll('Foo foo', 'FOO', False);
  CheckEqualInt(2, Length(M), 'FindAll case-insensitive 2');
  M := TTextEditor.FindAll('a' + CRLF + 'xax', 'a', True);
  CheckEqualInt(2, Length(M), 'FindAll across lines');

  R := TTextEditor.ReplaceAll('a.b.c', '.', '-', True);
  CheckEqualStr('a-b-c', R.Content, 'ReplaceAll dots');
  CheckEqualInt(2, R.LinesAffected, 'ReplaceAll count = 2');
  R := TTextEditor.ReplaceAll('Foo foo', 'foo', 'X', False);
  CheckEqualStr('X X', R.Content, 'ReplaceAll case-insensitive');
  R := TTextEditor.ReplaceAll('x', '', 'y', True);
  Check(R.Outcome = ttInvalidArgument, 'ReplaceAll empty find invalid');
end;

begin
  try
    Writeln('=== Aefos.Tools.Text ===');
    TestQueries;
    TestInsertLine;
    TestReplaceRemove;
    TestAppendLine;
    TestInsertAt;
    TestRanges;
    TestSearch;
    PrintSummary('Tools.Text');
    ExitCode := FailureCount;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ' + E.ClassName + ': ' + E.Message);
      ExitCode := 255;
    end;
  end;
end.
