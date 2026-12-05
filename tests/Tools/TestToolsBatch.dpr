program TestToolsBatch;

{$APPTYPE CONSOLE}

(*
  Standalone validation of Aefos.Tools.Batch — multi-file fan-out over
  the disk layer. Writes to a scratch dir under tests\Tools\__tmpb.

  ExitCode = number of failed assertions.
*)

uses
  System.SysUtils,
  System.IOUtils,
  Tests.Tools.Framework,
  Aefos.Tools.Files,
  Aefos.Tools.Batch;

const
  TMP = 'tests\Tools\__tmpb';

function P(const AName: string): string;
begin
  Result := TPath.Combine(TMP, AName);
end;

procedure Seed;
begin
  TFileIO.Save(P('a.pas'), 'uses FooOld;', fbNone);
  TFileIO.Save(P('b.pas'), 'uses FooOld, Bar;', fbNone);
  TFileIO.Save(P('c.pas'), 'no match here', fbNone);
  TFileIO.Save(P('readme.txt'), 'FooOld in txt', fbNone);
end;

procedure TestListFiles;
var
  LPas: TArray<string>;
begin
  Writeln('-- ListFiles (glob) --');
  LPas := TFileBatch.ListFiles(TMP, '*.pas', False);
  CheckEqualInt(3, Length(LPas), 'ListFiles *.pas finds 3');
  CheckEqualInt(4, Length(TFileBatch.ListFiles(TMP, '*.*', False)),
    'ListFiles *.* finds 4');
  CheckEqualInt(0, Length(TFileBatch.ListFiles('tests\Tools\__nope', '*.*', False)),
    'ListFiles missing dir = empty');
end;

procedure TestReplaceAll;
var
  R: TToolBatchResult;
  LInfo: TToolFileInfo;
begin
  Writeln('-- TFileBatch.ReplaceAll --');
  R := TFileBatch.ReplaceAll(TFileBatch.ListFiles(TMP, '*.pas', False),
    'FooOld', 'FooNew', True);
  CheckEqualInt(3, R.Total, 'ReplaceAll visited 3 .pas');
  CheckEqualInt(2, R.Changed, 'ReplaceAll changed only the 2 that matched');
  CheckEqualInt(0, R.Failed, 'ReplaceAll no failures');

  TFileIO.Load(P('a.pas'), LInfo);
  CheckEqualStr('uses FooNew;', LInfo.Content, 'a.pas replaced on disk');
  TFileIO.Load(P('c.pas'), LInfo);
  CheckEqualStr('no match here', LInfo.Content, 'c.pas left untouched');
end;

procedure TestConvertBom;
var
  R: TToolBatchResult;
  LInfo: TToolFileInfo;
begin
  Writeln('-- TFileBatch.ConvertBom (idempotent) --');
  R := TFileBatch.ConvertBom(TFileBatch.ListFiles(TMP, '*.pas', False), fbUtf8);
  CheckEqualInt(3, R.Changed, 'ConvertBom adds BOM to all 3');
  TFileIO.Load(P('a.pas'), LInfo);
  Check(LInfo.Bom = fbUtf8, 'a.pas now has UTF-8 BOM');

  R := TFileBatch.ConvertBom(TFileBatch.ListFiles(TMP, '*.pas', False), fbUtf8);
  CheckEqualInt(0, R.Changed, 'ConvertBom second run is a no-op (idempotent)');
end;

begin
  try
    Writeln('=== Aefos.Tools.Batch ===');
    if TDirectory.Exists(TMP) then
      TDirectory.Delete(TMP, True);
    TDirectory.CreateDirectory(TMP);
    Seed;
    TestListFiles;
    TestReplaceAll;
    TestConvertBom;
    PrintSummary('Tools.Batch');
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
