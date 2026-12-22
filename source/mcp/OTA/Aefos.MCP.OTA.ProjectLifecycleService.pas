unit Aefos.MCP.OTA.ProjectLifecycleService;

{
  Project / unit creation domain, extracted from the TMCPWorkspaceFacade
  god-object as a focused service of the SOLID split (audit S6 / facade split).

  Owns the OTA-backed "make something new" surface — AddUnit (the first confined,
  no-silent-overwrite IOTAProject.AddFile write gated by the pure UnitCreatePolicy
  seam), CreateNewUnit (optionally a paired VCL/FMX form), CreateNewProject (a full
  OTA CreateModule of a VCL/FMX/Console/Package/Library/DUnit/DUnitX project, with
  the inherited-design-package scrub) and CloseAllProjects. The framework-aware
  worker CreateNewUnitEx (private) and every source/.dfm/.fmx/.dpr generator, the
  project classifier/validator and the .dproj DCC_UsePackage strip move with the
  slice — they are used ONLY here. Every other dependency comes from FacadeShared
  (TryProject / FirstSourceEditor / ReadBytes / WriteUnitSource) and the pure
  UnitCreatePolicy. The service is stateless. Bodies moved VERBATIM (only the class
  qualifier changes on the methods); GetDPRContent's body became the free function
  _ReadActiveDprContent so CreateNewProject reads the live .dpr without a facade
  hop. The facade delegates the frozen IMCPWorkspaceFacade methods to a refcounted
  FProjectLifecycle field.
}

interface

uses
  Aefos.MCP.Types;

type
  IMCPProjectLifecycleService = interface
    ['{6F2B1D08-7C44-4A91-9E5D-1B3A82F6C7E2}']
    function AddUnit(const AUnitPath, AContent: string;
      out AError: string): TMCPFileActionOutcome;
    function CreateNewUnit(const AUnitName: string; AWithForm: Boolean;
      out AFilePath: string): Boolean;
    function CreateNewProject(const AName, AProjectType, ADirectory: string;
      out ADProjPath: string; out AReason: string;
      const ALanguage: string = ''): Boolean;
    function CloseAllProjects: Boolean;
  end;

// Factory — the facade calls this once in its constructor.
function NewMCPProjectLifecycleService: IMCPProjectLifecycleService;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  ToolsAPI,
  Aefos.MCP.SourceLanguage,
  Aefos.MCP.UnitGenerators,
  Aefos.MCP.OTA.Lang.Contracts,
  Aefos.MCP.OTA.Lang.Registry,
  Aefos.Harness.View,
  Aefos.MCP.OTA.FacadeShared,
  Aefos.MCP.OTA.UnitCreatePolicy;

type
  TMCPProjectLifecycleService = class(TInterfacedObject,
    IMCPProjectLifecycleService)
  private
    function CreateNewUnitEx(const AUnitName: string; AWithForm: Boolean;
      const AFrameworkOverride: string; out AFilePath: string): Boolean;
  public
    function AddUnit(const AUnitPath, AContent: string;
      out AError: string): TMCPFileActionOutcome;
    function CreateNewUnit(const AUnitName: string; AWithForm: Boolean;
      out AFilePath: string): Boolean;
    function CreateNewProject(const AName, AProjectType, ADirectory: string;
      out ADProjPath: string; out AReason: string;
      const ALanguage: string = ''): Boolean;
    function CloseAllProjects: Boolean;
  end;

{ ── TMCPProjectLifecycleService ──────────────────────────────────────────── }

// ESP-073 (S2): the first real OTA-backed mutation. All OTA-free decision
// logic lives in the pure UnitCreatePolicy seam (BR23); this caller marshals to
// the IDE main thread (BR7) and performs the confined IOTAProject.AddFile
// write. Sentinel-degrades — faNoActiveProject / faAccessError / faAlreadyExists
// with no partial write (BR21) — on any policy rejection or OTA failure. Every
// other mutation method below stays an honest sentinel (BR20).
function TMCPProjectLifecycleService.AddUnit(const AUnitPath,
  AContent: string; out AError: string): TMCPFileActionOutcome;
var
  LOutcome: TMCPFileActionOutcome;
  LError: string;
begin
  LOutcome := faAccessError;
  LError   := '';
  try
    TThread.Synchronize(nil, procedure
    var
      LProject: IOTAProject;
      LRoot, LCreatedHeader: string;
      LPlan: TUnitCreatePlan;
    begin
      if not TFacadeShared.TryProject(LProject) then
      begin
        LOutcome := faNoActiveProject;
        Exit;
      end;
      LRoot := TPath.GetDirectoryName(LProject.FileName);
      // AddUnit's Core tool schema exposes no overwrite arg (frozen, BR1/BR24),
      // so the create always refuses to clobber an existing file (safe default).
      LPlan := TUnitCreatePolicy.ResolveUnitCreate(AUnitPath, LRoot, False,
        function(const APath: string): Boolean
        begin
          Result := TFile.Exists(APath);
        end,
        TFacadeShared.ProjectLanguage(LProject));
      if not LPlan.Accepted then
      begin
        LOutcome := LPlan.Outcome;
        LError   := LPlan.Reason;
        Exit;
      end;
      try
        LCreatedHeader := '';
        TFile.WriteAllText(LPlan.FullPath, AContent, TEncoding.UTF8);
        if SameText(ExtractFileExt(LPlan.FullPath), '.cpp') then
        begin
          if (not TFile.Exists(ChangeFileExt(LPlan.FullPath, '.h'))) and
             (not TFile.Exists(ChangeFileExt(LPlan.FullPath, '.hpp'))) then
          begin
            LCreatedHeader := ChangeFileExt(LPlan.FullPath, '.h');
            TFile.WriteAllText(LCreatedHeader,
              GenerateCppPlainHeader(LPlan.UnitName), TEncoding.UTF8);
          end;
        end;
        try
          LProject.AddFile(LPlan.FullPath, True);
        except
          // No partial write (BR21/R1): if the project add fails, roll back the
          // file(s) we just created, then surface the access error.
          if TFile.Exists(LPlan.FullPath) then
            TFile.Delete(LPlan.FullPath);
          if (LCreatedHeader <> '') and TFile.Exists(LCreatedHeader) then
            TFile.Delete(LCreatedHeader);
          raise;
        end;
        LOutcome := faApplied;
      except
        on E: Exception do
        begin
          LOutcome := faAccessError;
          LError   := E.Message;
        end;
      end;
    end);
  except
    on E: Exception do
    begin
      LOutcome := faAccessError;
      LError   := E.Message;
    end;
  end;
  AError := LError;
  Result := LOutcome;
end;

// Create a new unit (optionally a paired VCL form) in the active project,
// confined to the project root via the pure UnitCreatePolicy (no clobber), then
// add it as a member. Rolls back the written file(s) if the project add fails
// (no partial write, BR21). The with-form variant is a hand-authored .pas+.dfm
// pair (R6 — verified live; degrades to the form-less unit if the IDE rejects
// the pairing).
// Public interface method — unchanged contract. Always emits a VCL form so the
// well-trained VCL behaviour is byte-identical; the framework-aware path is
// reached only via CreateNewUnitEx (CreateNewProject).
function TMCPProjectLifecycleService.CreateNewUnit(const AUnitName: string;
  AWithForm: Boolean; out AFilePath: string): Boolean;
begin
  Result := CreateNewUnitEx(AUnitName, AWithForm, '', AFilePath);
end;

function TMCPProjectLifecycleService.CreateNewUnitEx(const AUnitName: string;
  AWithForm: Boolean; const AFrameworkOverride: string;
  out AFilePath: string): Boolean;
var
  LResult: Boolean;
  LPath: string;
begin
  LResult := False;
  LPath   := '';
  try
    TThread.Synchronize(nil, procedure
    var
      LProject: IOTAProject;
      LRoot, LFramework: string;
      LPlan: TUnitCreatePlan;
      LFactory: IUnitFactory;
      LFiles: TArray<TGeneratedUnitFile>;
      LFile: TGeneratedUnitFile;
      LWritten: TList<string>;
      LIdx: Integer;
    begin
      if not TFacadeShared.TryProject(LProject) then Exit;
      LRoot := TPath.GetDirectoryName(LProject.FileName);
      LFactory := TLangRegistry.UnitFactoryFor(TFacadeShared.ProjectLanguage(LProject));
      LPlan := TUnitCreatePolicy.ResolveUnitCreate(
        AUnitName + LFactory.PrimaryExtension, LRoot, False,
        function(const APath: string): Boolean
        begin
          Result := TFile.Exists(APath);
        end,
        TFacadeShared.ProjectLanguage(LProject));
      if not LPlan.Accepted then Exit;
      if Trim(AFrameworkOverride) <> '' then
        LFramework := Trim(AFrameworkOverride)
      else
        LFramework := TFacadeShared.ProjectFramework(LProject);
      LFiles := LFactory.BuildUnitFiles(LPlan.UnitName, LPlan.FullPath,
        AWithForm, LFramework);
      // Refuse if ANY file of the set already exists on disk.
      for LFile in LFiles do
        if TFile.Exists(LFile.FilePath) then
          Exit;
      LWritten := TList<string>.Create;
      try
        try
          for LFile in LFiles do
          begin
            LWritten.Add(LFile.FilePath);
            TFile.WriteAllText(LFile.FilePath, LFile.Content, TEncoding.UTF8);
          end;
          for LFile in LFiles do
            if LFile.AddToProject then
              LProject.AddFile(LFile.FilePath, True);
          LProject.Save(False, True);
          LPath   := LPlan.FullPath;
          LResult := True;
        except
          for LIdx := LWritten.Count - 1 downto 0 do
            if TFile.Exists(LWritten[LIdx]) then
              TFile.Delete(LWritten[LIdx]);
          LResult := False;
          LPath   := '';
        end;
      finally
        LWritten.Free;
      end;
    end);
  except
    LResult := False;
    LPath   := '';
  end;
  AFilePath := LPath;
  Result    := LResult;
end;

function TMCPProjectLifecycleService.CreateNewProject(const AName,
  AProjectType, ADirectory: string; out ADProjPath: string;
  out AReason: string; const ALanguage: string): Boolean;
var
  LLang: TSourceLanguage;
begin
  if not TryParseLanguageName(ALanguage, LLang) then
  begin
    ADProjPath := '';
    AReason := 'invalid-language';
    Exit(False);
  end;
  Result := TLangRegistry.ProjectCreatorFor(LLang, CreateNewUnitEx).CreateProject(
    AName, AProjectType, ADirectory, ADProjPath, AReason);
end;

function TMCPProjectLifecycleService.CloseAllProjects: Boolean;
var
  LDone: Boolean;
begin
  LDone := False;
  try
    TThread.Synchronize(nil, procedure
    var
      LMS: IOTAModuleServices;
    begin
      try
        if Supports(BorlandIDEServices, IOTAModuleServices, LMS) then
        begin
          THarnessView.NotifyBeforeModuleClose('');
          LDone := LMS.CloseAll;
        end;
      except
        LDone := False;
      end;
    end);
  except
    LDone := False;
  end;
  Result := LDone;
end;

function NewMCPProjectLifecycleService: IMCPProjectLifecycleService;
begin
  Result := TMCPProjectLifecycleService.Create;
end;

end.
