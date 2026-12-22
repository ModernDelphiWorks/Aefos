unit Tests.Cpp.NewProject;

{ Pure tests for C++Builder phase 4b: PickProjectMainFile, TryParseLanguageName,
  and rendering each cpp-* template with TProjectOps.ScaffoldFolder. }

interface

type
  TCheckProc = procedure(const AName: string; const AOk: Boolean);

procedure RunCppNewProjectTests(const ACheck: TCheckProc);

implementation

uses
  Aefos.MCP.OTA.NewProjectPolicy,
  System.SysUtils,
  System.IOUtils,
  Aefos.Compat.IO,
  Aefos.MCP.SourceLanguage,
  Aefos.Tools.Templates,
  Aefos.Tools.Files,
  Aefos.Tools.Project;

var
  GCheck: TCheckProc;

procedure AssertTrue(const ACond: Boolean; const AMsg: string);
begin
  GCheck('cpp new project: ' + AMsg, ACond);
end;

procedure AssertEq(const AExpected, AActual, AMsg: string);
begin
  GCheck('cpp new project: ' + AMsg + ' [' + AActual + ']', AExpected = AActual);
end;

function _FindTemplatesRoot: string;
var
  LStarts: array[0..1] of string;
  LDir, LCand: string;
  LI, LDepth: Integer;
begin
  LStarts[0] := ExtractFileDir(ParamStr(0));
  LStarts[1] := GetCurrentDir;
  for LI := Low(LStarts) to High(LStarts) do
  begin
    LDir := LStarts[LI];
    for LDepth := 0 to 6 do
    begin
      if LDir = '' then
        Break;
      LCand := TPath.Combine(LDir,
        'source' + PathDelim + 'mcp' + PathDelim + 'Tools' + PathDelim + 'templates');
      if TDirectory.Exists(TPath.Combine(LCand, 'cpp-vcl')) then
        Exit(LCand);
      LDir := ExtractFileDir(LDir);
    end;
  end;
  Result := '';
end;

procedure TestPickProjectMainFile;
begin
  AssertEq('', PickProjectMainFile([]), 'empty list');
  AssertEq('', PickProjectMainFile(['Unit1.pas', 'README.md']), 'no project files');
  AssertEq('App.dpr', PickProjectMainFile(['Unit1.pas', 'App.dpr']), 'dpr only');
  AssertEq('Pkg.dpk', PickProjectMainFile(['Pkg.dpk', 'Unit1.pas']), 'dpk only');
  AssertEq('App.dproj', PickProjectMainFile(['App.dpr', 'App.dproj']), 'dproj beats dpr');
  AssertEq('App.cbproj', PickProjectMainFile(['Main.cpp', 'App.cbproj']), 'cbproj picked');
  AssertEq('App.cbproj', PickProjectMainFile(['App.dpr', 'App.cbproj']), 'cbproj beats dpr');
  AssertEq('Suite.groupproj',
    PickProjectMainFile(['App.dpr', 'App.dproj', 'CppApp.cbproj', 'Suite.groupproj']),
    'groupproj beats dproj and cbproj');
end;

procedure TestTryParseLanguageName;
var
  LLang: TSourceLanguage;
begin
  AssertTrue(TryParseLanguageName('', LLang) and (LLang = slPascal),
    'empty -> slPascal');
  AssertTrue(TryParseLanguageName('delphi', LLang) and (LLang = slPascal),
    'delphi -> slPascal');
  AssertTrue(TryParseLanguageName(' Delphi ', LLang) and (LLang = slPascal),
    'trimmed Delphi -> slPascal');
  AssertTrue(TryParseLanguageName('cpp', LLang) and (LLang = slCpp),
    'cpp -> slCpp');
  AssertTrue(TryParseLanguageName('C++', LLang) and (LLang = slCpp),
    'C++ -> slCpp');
  AssertTrue(TryParseLanguageName('cppbuilder', LLang) and (LLang = slCpp),
    'cppbuilder -> slCpp');
  AssertTrue((not TryParseLanguageName('rust', LLang)) and (LLang = slUnknown),
    'rust -> False / slUnknown');
end;

procedure TestCppTemplatesScaffold;
const
  CTemplates: array[0..2] of string = ('cpp-vcl', 'cpp-fmx', 'cpp-console');
var
  LRoot, LId, LTemplateDir, LTempBase, LOutDir, LRel, LFull, LText: string;
  LRes: TToolScaffoldFolderResult;
  LI: Integer;
begin
  LRoot := _FindTemplatesRoot;
  AssertTrue(LRoot <> '', 'templates root found');
  if LRoot = '' then
    Exit;

  LTempBase := TPath.Combine(TPath.GetTempPath,
    'aefos_cpp_tpl_test_' + TGUID.NewGuid.ToString);
  try
    for LI := Low(CTemplates) to High(CTemplates) do
    begin
      LId := CTemplates[LI];
      LTemplateDir := TPath.Combine(LRoot, LId);
      LOutDir := TPath.Combine(LTempBase, LId);
      LRes := TProjectOps.ScaffoldFolder(LTemplateDir, LOutDir,
        [TToolTemplateVar.Make('Name', 'Demo')], fbUtf8, False);
      AssertTrue(LRes.Ok, LId + ': ScaffoldFolder Ok');
      AssertEq('Demo.cbproj', LRes.MainFile, LId + ': MainFile = Demo.cbproj');
      for LRel in LRes.Written do
      begin
        LFull := TPath.Combine(LOutDir, LRel);
        LText := TAefosText.ReadAllUtf8(LFull);
        AssertTrue(Pos('{{', LText) = 0, LId + '/' + LRel + ': no {{ left');
        AssertTrue(Pos(':\', LText) = 0, LId + '/' + LRel + ': no :\ drive path');
      end;
    end;
  finally
    if TDirectory.Exists(LTempBase) then
      TDirectory.Delete(LTempBase, True);
  end;
end;

procedure TestNewProjectPolicy;
var
  LDir: string;
begin
  AssertTrue(IsValidProjectName('App_1') and (not IsValidProjectName('1App')) and
    (not IsValidProjectName('My App')) and (not IsValidProjectName('')), 'project names');
  AssertTrue((ClassifyProjectKind(' VCL ') = npkVCL) and
    (ClassifyProjectKind('firemonkey') = npkFMX) and
    (ClassifyProjectKind('dll') = npkLibrary) and
    (ClassifyProjectKind('x') = npkUnsupported), 'project kinds');
  AssertTrue(ResolveProjectDirectory('', 'App', LDir) and
    SameText(LDir, TPath.Combine(TPath.Combine(TPath.GetTempPath, 'Aefos'), 'App')),
    'default folder');
  AssertTrue(not ResolveProjectDirectory('C:\Windows', 'App', LDir),
    'folder outside the scratch root');
end;

procedure RunCppNewProjectTests(const ACheck: TCheckProc);
begin
  GCheck := ACheck;
  Writeln('-- C++Builder new project (phase 4b) --');
  TestPickProjectMainFile;
  TestNewProjectPolicy;
  TestTryParseLanguageName;
  TestCppTemplatesScaffold;
end;

end.
