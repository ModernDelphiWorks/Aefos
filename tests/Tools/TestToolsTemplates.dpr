program TestToolsTemplates;

{$APPTYPE CONSOLE}

{
  Standalone validation of Aefos.Tools.Templates — pure render + the
  file-based template library. Run from the repo root so the relative
  templates path resolves.

  ExitCode = number of failed assertions.
}

uses
  System.SysUtils,
  Tests.Tools.Framework,
  Aefos.Tools.Templates;

const
  // Relative to the repo root (the CWD used to launch the test).
  TPL_ROOT = 'source\mcp\Tools\templates';

function V(const AKey, AValue: string): TToolTemplateVar;
begin
  Result := TToolTemplateVar.Make(AKey, AValue);
end;

procedure TestRenderPure;
var
  R: TToolTemplateResult;
begin
  Writeln('-- Render (pure) --');
  R := TTemplateEngine.Render('program {{Name}};', [V('Name', 'MyApp')]);
  Check(R.Ok, 'Render single var ok');
  CheckEqualStr('program MyApp;', R.Content, 'Render substitutes {{Name}}');

  R := TTemplateEngine.Render('{{A}}-{{B}}-{{A}}', [V('A', 'x'), V('B', 'y')]);
  CheckEqualStr('x-y-x', R.Content, 'Render multiple + repeated vars');

  R := TTemplateEngine.Render('unit {{FormUnit}}; // {{Missing}}', [V('FormUnit', 'U1')]);
  Check(R.Outcome = tplMissingVar, 'Render flags missing var');
  CheckEqualInt(1, Length(R.Unresolved), 'Render lists 1 unresolved');
  if Length(R.Unresolved) = 1 then
    CheckEqualStr('Missing', R.Unresolved[0], 'Render unresolved key name');

  R := TTemplateEngine.Render('no placeholders here', []);
  Check(R.Ok, 'Render no placeholders ok');
end;

procedure TestLibrary;
var
  R: TToolTemplateResult;
  LRaw: string;
  LTypes: TArray<string>;
begin
  Writeln('-- Library (file-based) --');
  CheckEqualInt(7, Length(TTemplateEngine.ProjectTypes), 'ProjectTypes covers 7 (VCL..library)');
  LTypes := TTemplateEngine.ProjectTypes;
  Check((Length(LTypes) > 0) and (LTypes[0] = 'vcl'), 'ProjectTypes[0] = vcl');

  Check(TTemplateEngine.Load(TPL_ROOT, 'vcl/program', LRaw) = tplApplied,
    'Load vcl/program found');
  Check(Pos('{{Name}}', LRaw) > 0, 'vcl/program raw has {{Name}}');

  Check(TTemplateEngine.Load(TPL_ROOT, 'does/not/exist', LRaw) = tplUnknownTemplate,
    'Load unknown id = unknown-template');

  R := TTemplateEngine.RenderFile(TPL_ROOT, 'vcl/program', [V('Name', 'Calc')]);
  Check(R.Ok, 'RenderFile vcl/program ok');
  Check(Pos('program Calc;', R.Content) > 0, 'RenderFile produced program Calc;');
  Check(Pos('{{', R.Content) = 0, 'RenderFile left no placeholder');

  R := TTemplateEngine.RenderFile(TPL_ROOT, 'vcl/mainform.pas',
    [V('FormUnit', 'Main'), V('FormClass', 'TMainForm'), V('FormVar', 'MainForm')]);
  Check(R.Ok, 'RenderFile vcl/mainform.pas ok');
  Check(Pos('TMainForm = class(TForm)', R.Content) > 0,
    'RenderFile form class rendered');
end;

procedure TestAllTypesPresent;
var
  LType: string;
  LRaw: string;
  LId: string;
begin
  Writeln('-- All 7 project types have a template --');
  for LType in TTemplateEngine.ProjectTypes do
  begin
    if LType = 'package' then
      LId := 'package/dpk'
    else
      LId := LType + '/program';
    Check(TTemplateEngine.Load(TPL_ROOT, LId, LRaw) = tplApplied,
      'template present: ' + LId);
  end;
end;

begin
  try
    Writeln('=== Aefos.Tools.Templates ===');
    TestRenderPure;
    TestLibrary;
    TestAllTypesPresent;
    PrintSummary('Tools.Templates');
    ExitCode := FailureCount;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ' + E.ClassName + ': ' + E.Message);
      ExitCode := 255;
    end;
  end;
end.
