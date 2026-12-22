unit Tests.Cpp.LiveFixes;

{ Pure tests for C++ live-test fixes:
  - ModulePickPolicy.PickModule (every branch)
  - CppBuildEnvironment.ExpandIdeMacros (mixed case)
  - CppBuildEnvironment.BuildCppEnvironment (Win32/Win64/Win64x, defaults without duplicates, LinkPackageImports)
  - Delphi VCL/FMX templates agreeing on MainForm
  - Skill line limit (< 150 lines) and RunBuild "build" guidance }

interface

type
  TCheckProc = procedure(const AName: string; const AOk: Boolean);

procedure RunCppLiveFixesTests(const ACheck: TCheckProc);

implementation

uses
  System.SysUtils,
  System.IOUtils,
  System.Generics.Collections,
  Aefos.Compat.IO,
  Aefos.Tools.Templates,
  Aefos.Tools.Files,
  Aefos.Tools.Project,
  Aefos.MCP.Types,
  Aefos.MCP.Manual,
  Aefos.MCP.OTA.ModulePickPolicy,
  Aefos.MCP.OTA.ReviewGate,
  Aefos.MCP.OTA.CppBuildEnvironment;

var
  GCheck: TCheckProc;

procedure AssertTrue(const ACond: Boolean; const AMsg: string);
begin
  GCheck('cpp live fixes: ' + AMsg, ACond);
end;

procedure AssertEq(const AExpected, AActual, AMsg: string);
begin
  GCheck('cpp live fixes: ' + AMsg + ' [' + AActual + ']', AExpected = AActual);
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
      if TDirectory.Exists(TPath.Combine(LCand, 'vcl')) then
        Exit(LCand);
      LDir := ExtractFileDir(LDir);
    end;
  end;
  Result := '';
end;

function _FindEnvVar(const AEnv: TArray<TPair<string, string>>;
  const AName: string; out AValue: string): Boolean;
var
  LPair: TPair<string, string>;
begin
  AValue := '';
  for LPair in AEnv do
    if SameText(LPair.Key, AName) then
    begin
      AValue := LPair.Value;
      Exit(True);
    end;
  Result := False;
end;

procedure TestPickModule;
var
  LOpen, LActive: TArray<string>;
  LIndex: Integer;
  LAmbiguous: TArray<string>;
begin
  // Empty target
  AssertTrue(not PickModule('', ['C:\A\MainForm.pas'], ['C:\A\MainForm.pas'], '', LIndex, LAmbiguous),
    'empty target -> False');

  // Full path matches ONLY that exact path (even with forward slashes)
  LOpen := ['C:\ProjA\MainForm.pas', 'C:\ProjB\MainForm.pas'];
  LActive := ['C:\ProjA\MainForm.pas'];
  AssertTrue(PickModule('C:\ProjB\MainForm.pas', LOpen, LActive, 'C:\ProjA\MainForm.pas', LIndex, LAmbiguous) and
    (LIndex = 1) and (Length(LAmbiguous) = 0),
    'full path matches ProjB even when ProjA is active');
  AssertTrue(PickModule('C:/ProjB/MainForm.pas', LOpen, LActive, '', LIndex, LAmbiguous) and
    (LIndex = 1),
    'full path with forward slashes matches');
  AssertTrue((not PickModule('C:\ProjC\MainForm.pas', LOpen, LActive, '', LIndex, LAmbiguous)) and
    (LIndex = -1) and (Length(LAmbiguous) = 0),
    'missing full path -> False, not ambiguous');

  // Bare name prefers active project
  AssertTrue(PickModule('MainForm', LOpen, ['C:\ProjB\MainForm.pas'], 'C:\ProjA\MainForm.pas', LIndex, LAmbiguous) and
    (LIndex = 1),
    'bare name prefers active project over current module');
  AssertTrue(PickModule('MainForm.pas', LOpen, ['C:\ProjB\MainForm.pas'], 'C:\ProjA\MainForm.pas', LIndex, LAmbiguous) and
    (LIndex = 1),
    'bare name with .pas prefers active project');

  // Bare name prefers current module when neither is in active project
  AssertTrue(PickModule('MainForm', LOpen, ['C:\ProjA\Other.pas'], 'C:\ProjB\MainForm.pas', LIndex, LAmbiguous) and
    (LIndex = 1),
    'bare name prefers current module when active project has no match');

  // Single match anywhere
  AssertTrue(PickModule('OnlyHere', ['C:\ProjA\MainForm.pas', 'C:\ProjB\OnlyHere.cpp'], [], '', LIndex, LAmbiguous) and
    (LIndex = 1),
    'single match anywhere (.cpp)');

  // .pas before .cpp when bare name without extension
  AssertTrue(PickModule('MainForm', ['C:\ProjA\MainForm.cpp', 'C:\ProjB\MainForm.pas'], [], '', LIndex, LAmbiguous) and
    (LIndex = 1),
    'bare name prefers .pas before .cpp');

  // The active project owns the file but it is closed: never the other project's
  AssertTrue((not PickModule('MainForm', ['C:\ProjB\MainForm.cpp'],
    ['C:\ProjA\MainForm.pas'], 'C:\ProjB\MainForm.cpp', LIndex, LAmbiguous)) and
    (LIndex = -1) and (Length(LAmbiguous) = 0),
    'closed file of the active project is not replaced by another project');
  AssertEq('C:\ProjA\MainForm.pas',
    ActiveProjectFileFor('MainForm', ['C:\ProjA\X.pas', 'C:\ProjA\MainForm.pas']),
    'active project file for a bare name');
  AssertEq('', ActiveProjectFileFor('Other', ['C:\ProjA\MainForm.pas']),
    'no active project file for another name');

  // Two or more matches with none preferred -> False + ambiguous paths
  AssertTrue((not PickModule('MainForm', LOpen, [], '', LIndex, LAmbiguous)) and
    (LIndex = -1) and (Length(LAmbiguous) = 2) and
    SameText(LAmbiguous[0], 'C:\ProjA\MainForm.pas') and
    SameText(LAmbiguous[1], 'C:\ProjB\MainForm.pas'),
    'two matches none preferred -> False + candidate paths');
end;

procedure TestRepeatedAnchor;
const
  COld = 'void A()'#13#10'{'#13#10'}'#13#10'void B()'#13#10'{'#13#10'}';
var
  LOldSpan, LNewSpan: string;
begin
  // InsertMethod in C++ lands after the last brace, and braces repeat.
  AssertTrue(TReviewGate.ChangedSpan(COld, COld + #13#10'void C() {}',
    LOldSpan, LNewSpan), 'insertion after a repeated brace has a span');
  AssertTrue((Pos(LOldSpan, COld) > 0) and
    (Pos(LOldSpan, COld, Pos(LOldSpan, COld) + 1) = 0) and (LOldSpan <> COld),
    'the review anchor is unique and is not the whole file');
  AssertTrue((Pos(LOldSpan, LNewSpan) = 1) and (Pos('void C() {}', LNewSpan) > 0),
    'the new block is the anchor plus the inserted lines');
  AssertTrue(TReviewGate.ChangedSpan('a'#10'x'#10'b'#10'x', 'a'#10'x'#10'b'#10'y',
    LOldSpan, LNewSpan) and (LOldSpan = 'b'#10'x') and (LNewSpan = 'b'#10'y'),
    'a changed repeated line takes the line above and keeps LF');
end;

procedure TestExpandIdeMacros;
var
  LExpanded: string;
begin
  LExpanded := ExpandIdeMacros(
    '$(bds)\bin;$(BDSLIB)\$(platform)\$(Config);$(BdsInclude);$(bdscommondir)\hpp\$(PLATFORM)',
    'C:\Studio\23.0\',
    'C:\Users\Public\Documents\Embarcadero\Studio\23.0\',
    'Win64x',
    'Release');
  AssertEq(
    'C:\Studio\23.0\bin;C:\Studio\23.0\lib\Win64x\Release;C:\Studio\23.0\include;C:\Users\Public\Documents\Embarcadero\Studio\23.0\hpp\Win64x',
    LExpanded,
    'mixed-case macro expansion');
  AssertEq('$(BDSCOMMONDIR)\Dcp\Win32',
    ExpandIdeMacros('$(BDSCOMMONDIR)\Dcp\$(Platform)', 'C:\B', '', 'Win32', 'Debug'),
    'unknown common dir is left for msbuild');
end;

procedure TestBuildCppEnvironmentPlatformsAndDefaults;
var
  LPaths: TCppIdePaths;
  LEnv: TArray<TPair<string, string>>;
  LVal: string;
  LParts: TArray<string>;
begin
  LPaths.IncludePath := '$(BDSINCLUDE)\windows\vcl;$(PLATFORM)';
  LPaths.LibraryPath := '$(BDSLIB)\$(Platform)\$(Config)';
  LPaths.Clang32IncludePath := '$(BDSINCLUDE)\windows\crtl';
  // Include a duplicate default folder (with trailing slash and different case) plus a custom folder
  LPaths.Clang32LibraryPath := 'C:\BDS\lib\win32c\release\;C:\Custom\Lib;$(BDSLIB)\win32\release\psdk';

  // Win32
  LEnv := BuildCppEnvironment('Win32', 'Debug', 'C:\BDS', 'C:\Common', 'vcl', LPaths);
  AssertTrue(_FindEnvVar(LEnv, 'CBuilderIncludePath_Clang32', LVal) and
    (LVal = 'C:\BDS\include\windows\crtl'),
    'Win32 CBuilderIncludePath_Clang32');
  AssertTrue(_FindEnvVar(LEnv, 'CBuilderWin32IncludePath', LVal) and
    (LVal = 'C:\BDS\include\windows\vcl;Win32'),
    'Win32 CBuilderWin32IncludePath');
  AssertTrue(_FindEnvVar(LEnv, 'CBuilderWin32LibraryPath', LVal) and
    (LVal = 'C:\BDS\lib\Win32\Debug'),
    'Win32 CBuilderWin32LibraryPath');
  AssertTrue(_FindEnvVar(LEnv, 'CBuilderLibraryPath_Clang32', LVal),
    'Win32 CBuilderLibraryPath_Clang32 present');
  LParts := LVal.Split([';']);
  AssertTrue((Length(LParts) = 5) and
    SameText(LParts[0], 'C:\BDS\lib\win32c\release') and
    SameText(LParts[1], 'C:\BDS\lib\win32c\release\psdk') and
    SameText(LParts[2], 'C:\BDS\lib\win32\release') and
    SameText(LParts[3], 'C:\BDS\lib\win32\release\psdk') and
    SameText(LParts[4], 'C:\Custom\Lib'),
    'Win32 Clang32 library path starts with 4 defaults without duplicates');
  AssertTrue(_FindEnvVar(LEnv, 'LinkPackageImports', LVal) and
    (LVal = 'rtl.bpi;vcl.bpi'),
    'VCL LinkPackageImports');

  // Win64
  LEnv := BuildCppEnvironment('Win64', 'Release', 'C:\BDS', 'C:\Common', 'fmx', LPaths);
  AssertTrue(_FindEnvVar(LEnv, 'CBuilderIncludePath', LVal) and
    (LVal = 'C:\BDS\include\windows\vcl;Win64'),
    'Win64 CBuilderIncludePath');
  AssertTrue(_FindEnvVar(LEnv, 'CBuilderLibraryPath', LVal) and
    (LVal = 'C:\BDS\lib\Win64\Release'),
    'Win64 CBuilderLibraryPath');
  AssertTrue(not _FindEnvVar(LEnv, 'CBuilderLibraryPath_Clang32', LVal),
    'Win64 omits Clang32 vars');
  AssertTrue(_FindEnvVar(LEnv, 'LinkPackageImports', LVal) and
    (LVal = 'rtl.bpi;fmx.bpi'),
    'FMX LinkPackageImports');

  // Win64x + console/none framework
  LEnv := BuildCppEnvironment('Win64x', 'Debug', 'C:\BDS', 'C:\Common', 'none', LPaths);
  AssertTrue(_FindEnvVar(LEnv, 'CBuilderIncludePath', LVal) and
    (LVal = 'C:\BDS\include\windows\vcl;Win64x'),
    'Win64x CBuilderIncludePath');
  AssertTrue(_FindEnvVar(LEnv, 'CBuilderLibraryPath', LVal) and
    (LVal = 'C:\BDS\lib\Win64x\Debug'),
    'Win64x CBuilderLibraryPath');
  AssertTrue(_FindEnvVar(LEnv, 'LinkPackageImports', LVal) and
    (LVal = 'rtl.bpi'),
    'non-VCL/FMX LinkPackageImports = rtl.bpi');
end;

procedure TestDelphiTemplatesMainForm;
const
  CTemplates: array[0..1] of string = ('vcl', 'fmx');
var
  LRoot, LId, LTempBase, LOutDir, LDpr, LPas, LFormFile: string;
  LRes: TToolScaffoldFolderResult;
  LI: Integer;
begin
  LRoot := _FindTemplatesRoot;
  AssertTrue(LRoot <> '', 'templates root found');
  if LRoot = '' then
    Exit;

  LTempBase := TPath.Combine(TPath.GetTempPath,
    'aefos_delphi_tpl_test_' + TGUID.NewGuid.ToString);
  try
    for LI := Low(CTemplates) to High(CTemplates) do
    begin
      LId := CTemplates[LI];
      LOutDir := TPath.Combine(LTempBase, LId);
      LRes := TProjectOps.ScaffoldFolder(TPath.Combine(LRoot, LId), LOutDir,
        [TToolTemplateVar.Make('Name', 'Demo')], fbUtf8, False);
      AssertTrue(LRes.Ok, LId + ': ScaffoldFolder Ok');
      LDpr := TAefosText.ReadAllUtf8(TPath.Combine(LOutDir, 'Demo.dpr'));
      LPas := TAefosText.ReadAllUtf8(TPath.Combine(LOutDir, 'MainForm.pas'));
      if LId = 'fmx' then
        LFormFile := TAefosText.ReadAllUtf8(TPath.Combine(LOutDir, 'MainForm.fmx'))
      else
        LFormFile := TAefosText.ReadAllUtf8(TPath.Combine(LOutDir, 'MainForm.dfm'));
      // Not "MainForm": in Delphi a unit cannot declare a variable of its own name.
      AssertTrue(Pos('object frmMain: TfrmMain', LFormFile) > 0,
        LId + ': form object is frmMain');
      AssertTrue((Pos('  TfrmMain = class(TForm)', LPas) > 0) and
        (Pos('  frmMain: TfrmMain;', LPas) > 0),
        LId + ': class and variable match the form object');
      AssertTrue(Pos('Application.CreateForm(TfrmMain, frmMain);', LDpr) > 0,
        LId + ': .dpr creates the same form');
    end;
  finally
    if TDirectory.Exists(LTempBase) then
      TDirectory.Delete(LTempBase, True);
  end;
end;

procedure TestSkillLineLimitAndRenameGuidance;
var
  LSkill: string;
  LLines: TArray<string>;
begin
  LSkill := TMCPManual.RenderSkillMarkdown([], '1.0.0');
  LLines := LSkill.Split([#10]);
  AssertTrue(Length(LLines) < 150,
    'SKILL.md stays under 150 lines (' + IntToStr(Length(LLines)) + ')');
  AssertTrue((Pos('RenameUnit', LSkill) > 0) and (Pos('mode: "build"', LSkill) > 0),
    'SKILL.md mentions RunBuild mode: "build" after RenameUnit');
end;

procedure RunCppLiveFixesTests(const ACheck: TCheckProc);
begin
  GCheck := ACheck;
  Writeln('-- C++ live fixes --');
  TestPickModule;
  TestRepeatedAnchor;
  TestExpandIdeMacros;
  TestBuildCppEnvironmentPlatformsAndDefaults;
  TestDelphiTemplatesMainForm;
  TestSkillLineLimitAndRenameGuidance;
end;

end.
