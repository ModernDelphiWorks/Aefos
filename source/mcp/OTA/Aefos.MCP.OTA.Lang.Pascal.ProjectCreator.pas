unit Aefos.MCP.OTA.Lang.Pascal.ProjectCreator;

{
  Pascal implementation of IProjectCreator: creates a Delphi project via OTA
  CreateModule, optional MainForm/DUnitX unit, and scrubs inherited
  DCC_UsePackage entries.
}

interface

uses
  Aefos.MCP.OTA.NewProjectPolicy,
  Aefos.MCP.OTA.Lang.Contracts;

function NewPascalProjectCreator(
  const ACreateUnitEx: TCreateNewUnitExProc): IProjectCreator;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Aefos.Compat.IO,
  ToolsAPI,
  Aefos.Harness.View,
  Aefos.MCP.OTA.FacadeShared;

type
  TProjectSourceFile = class(TInterfacedObject, IOTAFile)
  private
    FSource: string;
  public
    constructor Create(const ASource: string);
    function GetSource: string;
    function GetAge: TDateTime;
  end;

  TNewProjectCreator = class(TInterfacedObject, IOTACreator,
    IOTAProjectCreator, IOTAProjectCreator50, IOTAProjectCreator80,
    IOTAProjectCreator160)
  private
    FKind    : TNewProjectKind;
    FFileName: string;
    FSource  : string;
  public
    constructor Create(const AKind: TNewProjectKind;
      const AFileName, ASource: string);
    function  GetCreatorType: string;
    function  GetExisting: Boolean;
    function  GetFileSystem: string;
    function  GetOwner: IOTAModule;
    function  GetUnnamed: Boolean;
    function  GetFileName: string;
    function  GetOptionFileName: string;
    function  GetShowSource: Boolean;
    procedure NewDefaultModule;
    function  NewOptionSource(const AProjectName: string): IOTAFile;
    procedure NewProjectResource(const AProject: IOTAProject);
    function  NewProjectSource(const AProjectName: string): IOTAFile;
    procedure NewDefaultProjectModule(const AProject: IOTAProject);
    function  GetProjectPersonality: string;
    function  GetFrameworkType: string;
    function  GetPlatforms: TArray<string>;
    function  GetPreferredPlatform: string;
    procedure SetInitialOptions(const ANewProject: IOTAProject);
  end;

  TPascalProjectCreator = class(TInterfacedObject, IProjectCreator)
  private
    FCreateUnitEx: TCreateNewUnitExProc;
  public
    constructor Create(const ACreateUnitEx: TCreateNewUnitExProc);
    function CreateProject(const AName, AProjectType, ADirectory: string;
      out AProjectPath, AReason: string): Boolean;
  end;

const
  PROJ_OTA_PERSONALITY = 'Delphi.Personality';
  PROJ_PLATFORM_WIN32  = 'Win32';

{ TProjectSourceFile }

constructor TProjectSourceFile.Create(const ASource: string);
begin
  inherited Create;
  FSource := ASource;
end;

function TProjectSourceFile.GetSource: string;
begin
  Result := FSource;
end;

function TProjectSourceFile.GetAge: TDateTime;
begin
  Result := -1;
end;

{ TNewProjectCreator }

constructor TNewProjectCreator.Create(const AKind: TNewProjectKind;
  const AFileName, ASource: string);
begin
  inherited Create;
  FKind     := AKind;
  FFileName := AFileName;
  FSource   := ASource;
end;

function TNewProjectCreator.GetCreatorType: string;
begin
  case FKind of
    npkVCL, npkFMX: Result := 'Application';
    npkConsole:     Result := 'Console';
    npkPackage:     Result := 'Package';
    npkLibrary:     Result := 'Library';
  else
    Result := 'Application';
  end;
end;

function TNewProjectCreator.GetExisting: Boolean;
begin
  Result := False;
end;

function TNewProjectCreator.GetFileSystem: string;
begin
  Result := '';
end;

function TNewProjectCreator.GetOwner: IOTAModule;
begin
  Result := nil;
end;

function TNewProjectCreator.GetUnnamed: Boolean;
begin
  Result := False;
end;

function TNewProjectCreator.GetFileName: string;
begin
  Result := FFileName;
end;

function TNewProjectCreator.GetOptionFileName: string;
begin
  Result := '';
end;

function TNewProjectCreator.GetShowSource: Boolean;
begin
  Result := False;
end;

procedure TNewProjectCreator.NewDefaultModule;
begin
end;

function TNewProjectCreator.NewOptionSource(const AProjectName: string): IOTAFile;
begin
  Result := nil;
end;

procedure TNewProjectCreator.NewProjectResource(const AProject: IOTAProject);
begin
end;

function TNewProjectCreator.NewProjectSource(const AProjectName: string): IOTAFile;
begin
  Result := TProjectSourceFile.Create(FSource);
end;

procedure TNewProjectCreator.NewDefaultProjectModule(const AProject: IOTAProject);
begin
end;

function TNewProjectCreator.GetProjectPersonality: string;
begin
  Result := PROJ_OTA_PERSONALITY;
end;

function TNewProjectCreator.GetFrameworkType: string;
begin
  case FKind of
    npkVCL: Result := 'VCL';
    npkFMX: Result := 'FMX';
  else
    Result := '';
  end;
end;

function TNewProjectCreator.GetPlatforms: TArray<string>;
begin
  Result := [PROJ_PLATFORM_WIN32];
end;

function TNewProjectCreator.GetPreferredPlatform: string;
begin
  Result := PROJ_PLATFORM_WIN32;
end;

procedure TNewProjectCreator.SetInitialOptions(const ANewProject: IOTAProject);
begin
end;

{ .dproj design-package scrub helpers }

// Removes property AProp from ACfg and every descendant build configuration.
// Used to scrub the design-package list a freshly OTA-created project inherits
// from the IDE's currently-loaded design BPLs (C4). Pure ToolsAPI (no xmlrtl).
// Each node is guarded: a config that lacks the property or rejects Remove is
// simply skipped — never raises across the boundary (BR-3).
procedure _RemovePropRecursive(const ACfg: IOTABuildConfiguration;
  const AProp: string);
var
  LChild: Integer;
begin
  if not Assigned(ACfg) then Exit;
  try
    if ACfg.PropertyExists(AProp) then
      ACfg.Remove(AProp);
  except
  end;
  try
    for LChild := 0 to ACfg.ChildCount - 1 do
      _RemovePropRecursive(ACfg.Children[LChild], AProp);
  except
  end;
end;

// C4: a project made via OTA CreateModule bakes the IDE's currently-loaded
// design BPLs into DCC_UsePackage (e.g. a bare console lists Aefos.MCP.Core;
// Aefos.OTA.Chat;...). Harmless at design time but noisy/unprofessional in the
// generated .dproj. Remove it from the in-memory project options across the
// whole configuration tree so a later user-initiated project save stays clean
// (no Save here — the disk artifact is cleaned separately by the textual strip
// below, which avoids any risk of regenerating/clobbering the .dpr).
procedure _ClearInheritedUsePackages(const AModule: IOTAModule);
var
  LProject: IOTAProject;
  LOptions: IOTAProjectOptions;
  LConfigs: IOTAProjectOptionsConfigurations;
begin
  if not Assigned(AModule) then Exit;
  if not Supports(AModule, IOTAProject, LProject) then Exit;
  LOptions := LProject.ProjectOptions;
  if not Assigned(LOptions) then Exit;
  if not Supports(LOptions, IOTAProjectOptionsConfigurations, LConfigs) then Exit;
  // The base configuration is the root of the whole tree (Debug/Release and
  // their platform children all descend from it); recursing it covers every
  // node where the inherited literal could live.
  _RemovePropRecursive(LConfigs.BaseConfiguration, 'DCC_UsePackage');
end;

// Textually strips every <DCC_UsePackage>...</DCC_UsePackage> element from the
// .dproj on disk (C4), including the element's leading indentation and trailing
// line break so no blank line is left behind. Pure string surgery — same
// deliberate "no Xml.XMLDoc / no xmlrtl dependency" choice as _ScanUsePackages,
// and it never touches the .dpr. Returns True when the file was rewritten.
function _StripUsePackagesFromDproj(const ADProjPath: string): Boolean;
const
  COpen  = '<DCC_UsePackage>';
  CClose = '</DCC_UsePackage>';
var
  LText: string;
  LOpen, LClose, LLineStart, LLineEnd: Integer;
  LChanged: Boolean;
begin
  Result := False;
  if not TFile.Exists(ADProjPath) then Exit;
  try
    LText := TAefosText.ReadAllUtf8(ADProjPath);
  except
    Exit;
  end;
  LChanged := False;
  repeat
    LOpen := Pos(COpen, LText);
    if LOpen = 0 then Break;
    LClose := Pos(CClose, LText, LOpen);
    if LClose = 0 then Break;
    LClose := LClose + Length(CClose) - 1;
    // Extend left over the leading spaces/tabs on the element's own line.
    LLineStart := LOpen;
    while (LLineStart > 1) and CharInSet(LText[LLineStart - 1], [' ', #9]) do
      Dec(LLineStart);
    // Extend right over the trailing CR/LF so the line is removed whole.
    LLineEnd := LClose;
    while (LLineEnd < Length(LText)) and
          CharInSet(LText[LLineEnd + 1], [#13, #10]) do
      Inc(LLineEnd);
    Delete(LText, LLineStart, LLineEnd - LLineStart + 1);
    LChanged := True;
  until False;
  if not LChanged then Exit;
  try
    TFile.WriteAllText(ADProjPath, LText, TEncoding.UTF8);
    Result := True;
  except
    Result := False;
  end;
end;

// Sample DUnitX test fixture — mirrors the official DUnitX wizard's starter unit
// so a freshly created DUnitX project discovers a real, passing fixture via RTTI
// instead of running zero tests. AUnitName must equal the .pas file name (the
// `unit X;` clause), so the caller derives it from the created file path.
function _NewDUnitXTestUnitSource(const AUnitName: string): string;
const
  NL = sLineBreak;
begin
  Result :=
    'unit ' + AUnitName + ';' + NL + NL +
    'interface' + NL + NL +
    'uses' + NL +
    '  DUnitX.TestFramework;' + NL + NL +
    'type' + NL +
    '  [TestFixture]' + NL +
    '  TSampleTest = class' + NL +
    '  public' + NL +
    '    [Setup]' + NL +
    '    procedure Setup;' + NL +
    '    [TearDown]' + NL +
    '    procedure TearDown;' + NL +
    '    [Test]' + NL +
    '    procedure TestPasses;' + NL +
    '    [Test]' + NL +
    '    [TestCase(''Sum 1+2'', ''1,2,3'')]' + NL +
    '    [TestCase(''Sum 3+4'', ''3,4,7'')]' + NL +
    '    procedure TestSum(const A, B, Expected: Integer);' + NL +
    '  end;' + NL + NL +
    'implementation' + NL + NL +
    'procedure TSampleTest.Setup;' + NL +
    'begin' + NL +
    'end;' + NL + NL +
    'procedure TSampleTest.TearDown;' + NL +
    'begin' + NL +
    'end;' + NL + NL +
    'procedure TSampleTest.TestPasses;' + NL +
    'begin' + NL +
    '  Assert.AreEqual(4, 2 + 2);' + NL +
    'end;' + NL + NL +
    'procedure TSampleTest.TestSum(const A, B, Expected: Integer);' + NL +
    'begin' + NL +
    '  Assert.AreEqual(Expected, A + B);' + NL +
    'end;' + NL + NL +
    'initialization' + NL +
    '  TDUnitX.RegisterTestFixture(TSampleTest);' + NL + NL +
    'end.' + NL;
end;

function _ProjSource(const AName: string; const AKind: TNewProjectKind): string;
const
  NL = sLineBreak;
begin
  case AKind of
    npkVCL:
      Result := 'program ' + AName + ';' + NL + NL +
                'uses' + NL + '  Vcl.Forms;' + NL + NL +
                '{$R *.res}' + NL + NL +
                'begin' + NL +
                '  Application.Initialize;' + NL +
                '  Application.MainFormOnTaskbar := True;' + NL +
                '  Application.Run;' + NL +
                'end.' + NL;
    npkFMX:
      Result := 'program ' + AName + ';' + NL + NL +
                'uses' + NL + '  FMX.Forms;' + NL + NL +
                '{$R *.res}' + NL + NL +
                'begin' + NL +
                '  Application.Initialize;' + NL +
                '  Application.Run;' + NL +
                'end.' + NL;
    npkConsole:
      Result := 'program ' + AName + ';' + NL + NL +
                '{$APPTYPE CONSOLE}' + NL + NL +
                'uses' + NL + '  System.SysUtils;' + NL + NL +
                'begin' + NL + 'end.' + NL;
    npkPackage:
      Result := 'package ' + AName + ';' + NL + NL +
                '{$IMPLICITBUILD ON}' + NL + NL +
                'requires' + NL + '  rtl;' + NL + NL +
                'end.' + NL;
    npkLibrary:
      Result := 'library ' + AName + ';' + NL + NL +
                'uses' + NL + '  System.SysUtils;' + NL + NL +
                '{$R *.res}' + NL + NL +
                'begin' + NL + 'end.' + NL;
    npkDUnit:
      Result := 'program ' + AName + ';' + NL + NL +
                '{$IFDEF CONSOLE_TESTRUNNER}' + NL +
                '{$APPTYPE CONSOLE}' + NL +
                '{$ENDIF}' + NL + NL +
                'uses' + NL + '  DUnitTestRunner;' + NL + NL +
                '{$R *.RES}' + NL + NL +
                'begin' + NL +
                '  DUnitTestRunner.RunRegisteredTests;' + NL +
                'end.' + NL;
      // Canonical DUnitX runner — mirrors the official DUnitX New Project wizard
      // (TestInsight gate, command-line check, RTTI fixture discovery, console +
      // NUnit-XML loggers, EXIT_ERRORS exit code, CI-safe pause). Paired with the
      // sample [TestFixture] unit created in CreateNewProject so the project runs
      // a real (passing) test out of the box instead of discovering nothing.
    npkDUnitX:
      Result := 'program ' + AName + ';' + NL + NL +
                '{$IFNDEF TESTINSIGHT}' + NL +
                '{$APPTYPE CONSOLE}' + NL +
                '{$ENDIF}' + NL +
                '{$STRONGLINKTYPES ON}' + NL + NL +
                'uses' + NL +
                '  System.SysUtils,' + NL +
                '  {$IFDEF TESTINSIGHT}' + NL +
                '  TestInsight.DUnitX,' + NL +
                '  {$ENDIF}' + NL +
                '  DUnitX.Loggers.Console,' + NL +
                '  DUnitX.Loggers.Xml.NUnit,' + NL +
                '  DUnitX.TestFramework;' + NL + NL +
                '{$R *.RES}' + NL + NL +
                'var' + NL +
                '  LRunner: ITestRunner;' + NL +
                '  LResults: IRunResults;' + NL +
                '  LLogger: ITestLogger;' + NL +
                '  LNUnitLogger: ITestLogger;' + NL +
                'begin' + NL +
                '{$IFDEF TESTINSIGHT}' + NL +
                '  TestInsight.DUnitX.RunRegisteredTests;' + NL +
                '{$ELSE}' + NL +
                '  try' + NL +
                '    TDUnitX.CheckCommandLine;' + NL +
                '    LRunner := TDUnitX.CreateRunner;' + NL +
                '    LRunner.UseRTTI := True;' + NL +
                '    LRunner.FailsOnNoAsserts := False;' + NL +
                '    if TDUnitX.Options.ConsoleMode <> TDunitXConsoleMode.Off then' + NL +
                '    begin' + NL +
                '      LLogger := TDUnitXConsoleLogger.Create(' + NL +
                '        TDUnitX.Options.ConsoleMode = TDunitXConsoleMode.Quiet);' + NL +
                '      LRunner.AddLogger(LLogger);' + NL +
                '    end;' + NL +
                '    LNUnitLogger := TDUnitXXMLNUnitFileLogger.Create(' + NL +
                '      TDUnitX.Options.XMLOutputFile);' + NL +
                '    LRunner.AddLogger(LNUnitLogger);' + NL +
                '    LResults := LRunner.Execute;' + NL +
                '    if not LResults.AllPassed then' + NL +
                '      System.ExitCode := EXIT_ERRORS;' + NL +
                '    {$IFNDEF CI}' + NL +
                '    if TDUnitX.Options.ExitBehavior = TDUnitXExitBehavior.Pause then' + NL +
                '    begin' + NL +
                '      System.Write(''Done.. press <Enter> key to quit.'');' + NL +
                '      System.Readln;' + NL +
                '    end;' + NL +
                '    {$ENDIF}' + NL +
                '  except' + NL +
                '    on E: Exception do' + NL +
                '      System.Writeln(E.ClassName, '': '', E.Message);' + NL +
                '  end;' + NL +
                '{$ENDIF}' + NL +
                'end.' + NL;
  else
    Result := '';
  end;
end;

// Reads the active project's .dpr source from the project module's source editor
// (live buffer) on the OTA main thread. '' only when no project is open or it has
// no source editor. Verbatim copy of the facade's GetDPRContent body, kept local
// so CreateNewProject reads the live .dpr without a facade round-trip.
function _ReadActiveDprContent: string;
var
  LContent: string;
begin
  LContent := '';
  try
    TThread.Synchronize(nil, procedure
    var
      LMS: IOTAModuleServices;
      LProject: IOTAProject;
      LSource: IOTASourceEditor;
    begin
      try
        if not Supports(BorlandIDEServices, IOTAModuleServices, LMS) then Exit;
        LProject := LMS.GetActiveProject;
        if not Assigned(LProject) then Exit;
        LSource := TFacadeShared.FirstSourceEditor(LProject);
        if Assigned(LSource) then LContent := TFacadeShared.ReadBytes(LSource.CreateReader);
      except
        LContent := '';
      end;
    end);
  except
    LContent := '';
  end;
  Result := LContent;
end;

{ TPascalProjectCreator }

constructor TPascalProjectCreator.Create(
  const ACreateUnitEx: TCreateNewUnitExProc);
begin
  inherited Create;
  FCreateUnitEx := ACreateUnitEx;
end;

function TPascalProjectCreator.CreateProject(const AName, AProjectType,
  ADirectory: string; out AProjectPath, AReason: string): Boolean;
var
  LApplied: Boolean;
  LProjPath, LReason: string;
begin
  LApplied  := False;
  LProjPath := '';
  LReason   := '';
  try
    TThread.Synchronize(nil, procedure
    var
      LKind: TNewProjectKind;
      LDir, LSourceExt, LSourcePath, LSource: string;
      LServices: IOTAModuleServices;
      LModule: IOTAModule;
      LFormPath: string;
      LDpr: string;
      LRunAt: Integer;
      LOpenAct: IOTAActionServices;
      LTestPath: string;
    begin
      try
        if not IsValidProjectName(AName) then
          Exit;
        LKind := ClassifyProjectKind(AProjectType);
        if LKind = npkUnsupported then
          Exit;
        if not ResolveProjectDirectory(ADirectory, AName, LDir) then
          Exit;
        if LKind = npkPackage then
          LSourceExt := '.dpk'
        else
          LSourceExt := '.dpr';
        LSourcePath := TPath.Combine(LDir, AName + LSourceExt);
        LProjPath   := TPath.Combine(LDir, AName + '.dproj');
        if TFile.Exists(LSourcePath) or TFile.Exists(LProjPath) then
        begin
          // Keep LProjPath pointing at the file that actually exists so the
          // caller can report WHERE the colliding project lives; signal the
          // distinct 'project-already-exists' reason so the handler raises a
          // clear structured error instead of an opaque applied:false (a name
          // collision is indistinguishable from a real failure otherwise).
          if not TFile.Exists(LProjPath) then
            LProjPath := LSourcePath;
          LReason := 'project-already-exists';
          Exit;
        end;
        if not Supports(BorlandIDEServices, IOTAModuleServices, LServices) then
          Exit;
        LSource := _ProjSource(AName, LKind);
        TDirectory.CreateDirectory(LDir);
        THarnessView.NotifyBeforeModuleClose('');
        LModule := LServices.CreateModule(
          TNewProjectCreator.Create(LKind, LSourcePath, LSource));
        if not Assigned(LModule) then
        begin
          LProjPath := '';
          Exit;
        end;
        LModule.Save(False, True);
        if not TFile.Exists(LProjPath) then
        begin
          LProjPath := '';
          Exit;
        end;
        if LKind in [npkVCL, npkFMX] then
        begin
          if Assigned(FCreateUnitEx) then
          begin
            if LKind = npkFMX then
              FCreateUnitEx('MainForm', True, 'fmx', LFormPath)
            else
              FCreateUnitEx('MainForm', True, 'vcl', LFormPath);
          end;
          if LFormPath <> '' then
          begin
            if Supports(BorlandIDEServices, IOTAActionServices, LOpenAct) then
              LOpenAct.OpenFile(LFormPath);
            // CreateNewUnit's LProject.AddFile wires the form into the .dpr
            // `uses`, but the IDE never inserts the matching
            // Application.CreateForm statement — so the project would start with
            // no main form and Application.Run would exit immediately. Inject it
            // through the live buffer (never a raw disk write: the .dpr is an
            // open module now and disk would be clobbered). CreateNewUnit always
            // creates unit 'MainForm' => class TfrmMain + var frmMain, so the
            // names are fixed for both VCL and FMX.
            LDpr := _ReadActiveDprContent;
            if (LDpr <> '') and (Pos('Application.CreateForm', LDpr) = 0) then
            begin
              LRunAt := Pos('Application.Run;', LDpr);
              if LRunAt > 0 then
              begin
                LDpr := Copy(LDpr, 1, LRunAt - 1) +
                  'Application.CreateForm(TfrmMain, frmMain);' + sLineBreak +
                  '  ' + Copy(LDpr, LRunAt, MaxInt);
                TFacadeShared.WriteUnitSource(LSourcePath, LDpr);
              end;
            end;
          end;
        end;
        if LKind = npkDUnitX then
        begin
          // Ship a sample [TestFixture] unit (like the official DUnitX wizard) so
          // the runner has something to discover via RTTI. CreateNewUnitEx writes a
          // plain unit AND wires it into the .dpr `uses` (so its initialization /
          // RTTI registration is linked); we then replace its body with the fixture
          // source on disk (it is not open in an editor yet) and open it. The unit
          // name must match the .pas file, so it is derived from the created path.
          if Assigned(FCreateUnitEx) and
             FCreateUnitEx(AName + 'Tests', False, '', LTestPath) and
             (LTestPath <> '') then
          begin
            TFacadeShared.WriteUnitSource(LTestPath,
              _NewDUnitXTestUnitSource(
                TPath.GetFileNameWithoutExtension(LTestPath)));
            if Supports(BorlandIDEServices, IOTAActionServices, LOpenAct) then
              LOpenAct.OpenFile(LTestPath);
          end;
        end;
        // C4: scrub the inherited design-package list LAST — after the form/
        // DUnitX unit creation above (whose saves rewrite the noisy
        // DCC_UsePackage onto disk). Two prongs, both side-effect-free for the
        // .dpr: (1) Remove it from the in-memory project options so a later
        // user-initiated project save stays clean; (2) strip it textually from
        // the .dproj already on disk so the generated artifact is clean NOW.
        // Deliberately NO LModule.Save here — saving the project module could
        // regenerate the .dpr and clobber the Application.CreateForm injection
        // above when the .dpr is not buffer-backed.
        try
          _ClearInheritedUsePackages(LModule);
        except
        end;
        try
          _StripUsePackagesFromDproj(LProjPath);
        except
        end;
        LApplied := True;
      except
        on E: Exception do
        begin
          LProjPath := '';
          LApplied  := False;
        end;
      end;
    end);
  except
    LApplied  := False;
    LProjPath := '';
  end;
  AProjectPath := LProjPath;
  AReason      := LReason;
  Result       := LApplied;
end;

function NewPascalProjectCreator(
  const ACreateUnitEx: TCreateNewUnitExProc): IProjectCreator;
begin
  Result := TPascalProjectCreator.Create(ACreateUnitEx);
end;

end.
