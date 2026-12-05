program TestToolsProject;

{$APPTYPE CONSOLE}

(*
  Standalone validation of Aefos.Tools.Project — the project-wide seams
  (replace / convert-bom across a glob, scaffold from template to disk).
  Writes to a scratch dir under tests\Tools\__tmpp.

  ExitCode = number of failed assertions.
*)

uses
  System.SysUtils,
  System.IOUtils,
  Tests.Tools.Framework,
  Aefos.Tools.Files,
  Aefos.Tools.Batch,
  Aefos.Tools.Templates,
  Aefos.Tools.Project;

const
  TMP = 'tests\Tools\__tmpp';
  TPLROOT = 'tests\Tools\__tmpp\tpl';

function P(const AName: string): string;
begin
  Result := TPath.Combine(TMP, AName);
end;

procedure Seed;
begin
  TFileIO.Save(P('a.pas'), 'uses FooOld;', fbNone);
  TFileIO.Save(P('b.pas'), 'uses FooOld, Bar;', fbNone);
  TFileIO.Save(P('c.pas'), 'no match here', fbNone);
  // A template addressed by id 'vcl/program' under TPLROOT.
  TFileIO.Save(TPath.Combine(TPLROOT, 'vcl' + PathDelim + 'program.tpl'),
    'program {{Name}};'#13#10'begin'#13#10'end.', fbNone);
end;

procedure TestReplaceText;
var
  R: TToolBatchResult;
  LInfo: TToolFileInfo;
begin
  Writeln('-- TProjectOps.ReplaceText --');
  R := TProjectOps.ReplaceText(TMP, '*.pas', False, 'FooOld', 'FooNew', True);
  CheckEqualInt(3, R.Total, 'ReplaceText visited 3 .pas');
  CheckEqualInt(2, R.Changed, 'ReplaceText changed only the 2 that matched');
  CheckEqualInt(0, R.Failed, 'ReplaceText no failures');
  TFileIO.Load(P('a.pas'), LInfo);
  CheckEqualStr('uses FooNew;', LInfo.Content, 'a.pas replaced on disk');
end;

procedure TestConvertBom;
var
  R: TToolBatchResult;
  LInfo: TToolFileInfo;
begin
  Writeln('-- TProjectOps.ConvertBom (idempotent) --');
  R := TProjectOps.ConvertBom(TMP, '*.pas', False, fbUtf8);
  CheckEqualInt(3, R.Changed, 'ConvertBom adds BOM to all 3');
  TFileIO.Load(P('a.pas'), LInfo);
  Check(LInfo.Bom = fbUtf8, 'a.pas now has UTF-8 BOM');
  R := TProjectOps.ConvertBom(TMP, '*.pas', False, fbUtf8);
  CheckEqualInt(0, R.Changed, 'ConvertBom second run is a no-op');
end;

procedure TestScaffold;
var
  LRes: TToolScaffoldResult;
  LInfo: TToolFileInfo;
  LDest: string;
begin
  Writeln('-- TProjectOps.ScaffoldFile --');
  LDest := P('out' + PathDelim + 'MyApp.dpr');
  LRes := TProjectOps.ScaffoldFile(TPLROOT, 'vcl/program',
    [TToolTemplateVar.Make('Name', 'MyApp')], LDest, fbUtf8, False);
  Check(LRes.Ok, 'Scaffold applied');
  CheckEqualInt(0, Length(LRes.Unresolved), 'no unresolved placeholders');
  TFileIO.Load(LDest, LInfo);
  CheckEqualStr('program MyApp;'#13#10'begin'#13#10'end.', LInfo.Content,
    'rendered content written to disk');
  Check(LInfo.Bom = fbUtf8, 'scaffold wrote requested UTF-8 BOM');

  // Refuses to clobber unless allowed.
  LRes := TProjectOps.ScaffoldFile(TPLROOT, 'vcl/program',
    [TToolTemplateVar.Make('Name', 'Other')], LDest, fbUtf8, False);
  Check(not LRes.Ok, 'Scaffold refused (no overwrite)');
  Check(LRes.DestExists, 'DestExists flagged');
  CheckEqualStr('dest-exists', LRes.OutcomeText, 'OutcomeText = dest-exists');

  // Overwrite when explicitly allowed.
  LRes := TProjectOps.ScaffoldFile(TPLROOT, 'vcl/program',
    [TToolTemplateVar.Make('Name', 'Other')], LDest, fbUtf8, True);
  Check(LRes.Ok, 'Scaffold overwrote when allowed');
  TFileIO.Load(LDest, LInfo);
  CheckEqualStr('program Other;'#13#10'begin'#13#10'end.', LInfo.Content,
    'overwrite replaced content');

  // Unknown template id surfaces a template outcome, not a crash.
  LRes := TProjectOps.ScaffoldFile(TPLROOT, 'nope/missing',
    [], P('out' + PathDelim + 'X.dpr'), fbNone, False);
  Check(not LRes.Ok, 'Scaffold of unknown template fails');
  Check(LRes.TemplateOutcome = tplUnknownTemplate, 'tplUnknownTemplate surfaced');
end;

begin
  try
    Writeln('=== Aefos.Tools.Project ===');
    if TDirectory.Exists(TMP) then
      TDirectory.Delete(TMP, True);
    TDirectory.CreateDirectory(TMP);
    Seed;
    TestReplaceText;
    TestConvertBom;
    TestScaffold;
    PrintSummary('Tools.Project');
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
