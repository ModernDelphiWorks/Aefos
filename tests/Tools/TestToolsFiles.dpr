program TestToolsFiles;

{$APPTYPE CONSOLE}

(*
  Standalone validation of Aefos.Tools.Files — disk IO with BOM/EOL
  preservation, atomic write, hash read-before-write, and the edit-on-disk
  wrappers. Writes to a scratch dir under tests\Tools\__tmp.

  Non-ASCII is built from char codes (#$00E9 = e-acute) so the test source
  needs no BOM of its own.

  ExitCode = number of failed assertions.
*)

uses
  System.SysUtils,
  System.IOUtils,
  Tests.Tools.Framework,
  Aefos.Tools.Text,
  Aefos.Tools.Files;

const
  TMP = 'tests\Tools\__tmp';
  CRLF = #13#10;

function P(const AName: string): string;
begin
  Result := TPath.Combine(TMP, AName);
end;

procedure TestRoundTrip;
var
  LInfo: TToolFileInfo;
begin
  Writeln('-- Load/Save round-trip + BOM --');
  Check(TFileIO.Save(P('utf8.pas'), 'unit A;' + CRLF, fbUtf8) = tfApplied,
    'Save utf8 ok');
  Check(TFileIO.Load(P('utf8.pas'), LInfo) = tfApplied, 'Load utf8 ok');
  Check(LInfo.Bom = fbUtf8, 'BOM detected = utf8');
  CheckEqualStr('unit A;' + CRLF, LInfo.Content, 'Content round-trips (no BOM in text)');
  CheckEqualStr(CRLF, LInfo.Eol, 'EOL detected CRLF');

  Check(TFileIO.Save(P('nobom.txt'), 'plain', fbNone) = tfApplied, 'Save no-bom ok');
  Check(TFileIO.Load(P('nobom.txt'), LInfo) = tfApplied, 'Load no-bom ok');
  Check(LInfo.Bom = fbNone, 'BOM detected = none');

  Check(TFileIO.Load(P('ghost.pas'), LInfo) = tfNotFound, 'Load missing = not-found');
end;

procedure TestNonAscii;
var
  LInfo: TToolFileInfo;
  LText: string;
begin
  Writeln('-- Non-ASCII survives UTF-8 BOM --');
  LText := 'caf' + #$00E9 + ' ' + #$00E1 + 'gua';  // "café água"
  Check(TFileIO.Save(P('accents.pas'), LText, fbUtf8) = tfApplied, 'Save accented ok');
  Check(TFileIO.Load(P('accents.pas'), LInfo) = tfApplied, 'Load accented ok');
  CheckEqualStr(LText, LInfo.Content, 'Accented content identical after round-trip');
end;

procedure TestEditOnDisk;
var
  LInfo: TToolFileInfo;
  LRes: TToolFileResult;
begin
  Writeln('-- Edit on disk (BOM preserved) --');
  TFileIO.Save(P('edit.pas'), 'a' + CRLF + 'b' + CRLF + 'c', fbUtf8);
  TFileIO.Load(P('edit.pas'), LInfo);

  LRes := TFileIO.InsertLine(P('edit.pas'), LInfo.Hash, 2, 'X');
  Check(LRes.Ok, 'FileInsertLine ok');
  Check(LRes.Bom = fbUtf8, 'BOM preserved on edit');
  TFileIO.Load(P('edit.pas'), LInfo);
  CheckEqualStr('a' + CRLF + 'X' + CRLF + 'b' + CRLF + 'c', LInfo.Content,
    'Disk content reflects inserted line');

  LRes := TFileIO.InsertAt(P('edit.pas'), LInfo.Hash, 1, 2, '!');
  Check(LRes.Ok, 'FileInsertAt ok');
  TFileIO.Load(P('edit.pas'), LInfo);
  Check(Pos('a!', LInfo.Content) = 1, 'Column insert landed at line1 col2');
end;

procedure TestHashGuard;
var
  LInfo: TToolFileInfo;
  LRes: TToolFileResult;
begin
  Writeln('-- Read-before-write hash guard --');
  TFileIO.Save(P('guard.pas'), 'one' + CRLF + 'two', fbNone);
  TFileIO.Load(P('guard.pas'), LInfo);

  LRes := TFileIO.ReplaceLine(P('guard.pas'), 'deadbeef-not-the-hash', 1, 'ONE');
  Check(LRes.Outcome = tfStaleHash, 'Stale hash rejected');

  LRes := TFileIO.ReplaceLine(P('guard.pas'), LInfo.Hash, 1, 'ONE');
  Check(LRes.Ok, 'Correct hash accepted');

  LRes := TFileIO.RemoveLine(P('guard.pas'), '', 99);
  Check(LRes.Outcome = tfTextError, 'Text error surfaced (line OOR)');
  Check(LRes.TextOutcome = ttLineOutOfRange, 'TextOutcome = line-out-of-range');
end;

procedure TestBomConvert;
var
  LInfo: TToolFileInfo;
  LRes: TToolFileResult;
begin
  Writeln('-- BOM conversion (mojibake fix) --');
  TFileIO.Save(P('mojibake.pas'), 'unit X;', fbNone);
  TFileIO.Load(P('mojibake.pas'), LInfo);
  Check(LInfo.Bom = fbNone, 'starts without BOM');

  LRes := TFileIO.ConvertBom(P('mojibake.pas'), LInfo.Hash, fbUtf8);
  Check(LRes.Ok, 'ConvertBom ok');
  Check(LRes.Bom = fbUtf8, 'result bom = utf8');

  TFileIO.Load(P('mojibake.pas'), LInfo);
  Check(LInfo.Bom = fbUtf8, 'file now carries UTF-8 BOM');
  CheckEqualStr('unit X;', LInfo.Content, 'content unchanged by BOM convert');

  LRes := TFileIO.ConvertBom(P('mojibake.pas'), 'wrong-hash', fbNone);
  Check(LRes.Outcome = tfStaleHash, 'ConvertBom honours hash guard');
end;

begin
  try
    Writeln('=== Aefos.Tools.Files ===');
    if TDirectory.Exists(TMP) then
      TDirectory.Delete(TMP, True);
    TDirectory.CreateDirectory(TMP);
    TestRoundTrip;
    TestNonAscii;
    TestEditOnDisk;
    TestHashGuard;
    TestBomConvert;
    PrintSummary('Tools.Files');
    if TDirectory.Exists(TMP) then
      TDirectory.Delete(TMP, True);
    ExitCode := FailureCount;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ' + E.ClassName + ': ' + E.Message);
      ExitCode := 255;
    end;
  end;
end.
