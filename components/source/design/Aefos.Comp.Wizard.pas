unit Aefos.Comp.Wizard;

interface

uses
  System.SysUtils,
  System.Classes,
  ToolsAPI;

type
  TAefosMCPProjectWizard = class(TNotifierObject,
    IOTAWizard,
    IOTARepositoryWizard,
    IOTARepositoryWizard60,
    IOTARepositoryWizard80,
    IOTAProjectWizard)
  public
    { IOTAWizard }
    function GetIDString: string;
    function GetName: string;
    function GetState: TWizardState;
    procedure Execute;
    { IOTARepositoryWizard }
    function GetAuthor: string;
    function GetComment: string;
    function GetPage: string;
    function GetGlyph: THandle;
    { IOTARepositoryWizard60 }
    function GetDesigner: string;
    { IOTARepositoryWizard80 }
    function GetGalleryCategory: IOTAGalleryCategory;
    function GetPersonality: string;
  end;

procedure Register;

implementation

uses
  System.IOUtils,
  System.Variants,
  Vcl.Dialogs,
  Aefos.Comp.Wizard.Generator,
  Aefos.Comp.Wizard.Dialog;

const
  CAefosCategoryID = 'Aefos.AI.Category';
  CAefosCategoryName = 'Aefos AI';

var
  GAddedCategoryID: string = '';

function GetOrCreateAefosCategory: IOTAGalleryCategory;
var
  LCatMgr: IOTAGalleryCategoryManager;
  LRoot: IOTAGalleryCategory;
begin
  Result := nil;
  if not Supports(BorlandIDEServices, IOTAGalleryCategoryManager, LCatMgr) then
    Exit;

  Result := LCatMgr.FindCategory(CAefosCategoryID);
  if Result <> nil then
    Exit;

  LRoot := LCatMgr.FindCategory(sCategoryRoot);
  Result := LCatMgr.AddCategory(LRoot, CAefosCategoryID, CAefosCategoryName);
  if Result <> nil then
    GAddedCategoryID := CAefosCategoryID;
end;

procedure CleanupGalleryCategory;
var
  LCatMgr: IOTAGalleryCategoryManager;
  LCat: IOTAGalleryCategory;
begin
  if GAddedCategoryID = '' then
    Exit;
  try
    if Supports(BorlandIDEServices, IOTAGalleryCategoryManager, LCatMgr) then
    begin
      LCat := LCatMgr.FindCategory(GAddedCategoryID);
      if LCat <> nil then
        LCatMgr.DeleteCategory(LCat);
    end;
  except
    // Never raise during package unload.
  end;
  GAddedCategoryID := '';
end;

function MergeSearchPaths(const AExisting: string; const AAdded: TArray<string>): string;
var
  LParts: TStringList;
  LIdx: Integer;
  LPath: string;
  LExists: Boolean;
  LJ: Integer;
begin
  LParts := TStringList.Create;
  try
    LParts.StrictDelimiter := True;
    LParts.Delimiter := ';';
    LParts.DelimitedText := AExisting;

    for LIdx := LParts.Count - 1 downto 0 do
    begin
      if Trim(LParts[LIdx]) = '' then
        LParts.Delete(LIdx);
    end;

    for LIdx := 0 to High(AAdded) do
    begin
      LPath := Trim(AAdded[LIdx]);
      if LPath = '' then
        Continue;
      LExists := False;
      for LJ := 0 to LParts.Count - 1 do
      begin
        if SameText(ExcludeTrailingPathDelimiter(Trim(LParts[LJ])),
           ExcludeTrailingPathDelimiter(LPath)) then
        begin
          LExists := True;
          Break;
        end;
      end;
      if not LExists then
        LParts.Add(LPath);
    end;

    Result := LParts.DelimitedText;
  finally
    LParts.Free;
  end;
end;

procedure AddProjectSearchPaths(const AProject: IOTAProject;
  const APaths: TArray<string>);
var
  LConfigs: IOTAProjectOptionsConfigurations;
  LBaseConfig: IOTABuildConfiguration;
  LCurrent: string;
  LMerged: string;
begin
  if (AProject = nil) or (AProject.ProjectOptions = nil) then
    Exit;

  if Supports(AProject.ProjectOptions, IOTAProjectOptionsConfigurations, LConfigs) then
  begin
    LBaseConfig := LConfigs.BaseConfiguration;
    if LBaseConfig <> nil then
    begin
      LCurrent := LBaseConfig.Value['DCC_UnitSearchPath'];
      LMerged := MergeSearchPaths(LCurrent, APaths);
      LBaseConfig.Value['DCC_UnitSearchPath'] := LMerged;
      Exit;
    end;
  end;

  LCurrent := VarToStr(AProject.ProjectOptions.Values['DCC_UnitSearchPath']);
  LMerged := MergeSearchPaths(LCurrent, APaths);
  AProject.ProjectOptions.Values['DCC_UnitSearchPath'] := LMerged;
end;

procedure Register;
begin
  GetOrCreateAefosCategory;
  RegisterPackageWizard(TAefosMCPProjectWizard.Create);
end;

{ TAefosMCPProjectWizard }

function TAefosMCPProjectWizard.GetIDString: string;
begin
  Result := 'Aefos.AI.MCPServerProjectWizard';
end;

function TAefosMCPProjectWizard.GetName: string;
begin
  Result := 'MCP Server Project';
end;

function TAefosMCPProjectWizard.GetState: TWizardState;
begin
  Result := [wsEnabled];
end;

function TAefosMCPProjectWizard.GetAuthor: string;
begin
  Result := 'Aefos AI';
end;

function TAefosMCPProjectWizard.GetComment: string;
begin
  Result := 'Creates a ready-to-run Aefos MCP server project or data module.';
end;

function TAefosMCPProjectWizard.GetPage: string;
begin
  Result := CAefosCategoryName;
end;

function TAefosMCPProjectWizard.GetGlyph: THandle;
begin
  Result := 0;
end;

function TAefosMCPProjectWizard.GetDesigner: string;
begin
  Result := dVCL;
end;

function TAefosMCPProjectWizard.GetGalleryCategory: IOTAGalleryCategory;
begin
  Result := GetOrCreateAefosCategory;
end;

function TAefosMCPProjectWizard.GetPersonality: string;
begin
  Result := sDelphiPersonality;
end;

procedure TAefosMCPProjectWizard.Execute;
var
  LModSvc: IOTAModuleServices;
  LActionSvc: IOTAActionServices;
  LActiveProject: IOTAProject;
  LActiveProjectName: string;
  LOptions: TAefosWizardOptions;
  LFiles: TAefosWizardGeneratedFiles;
  LTargetFolder: string;
  LIdx: Integer;
  LFullPath: string;
  LDprPath: string;
  LSearchPaths: TArray<string>;
begin
  try
    LActiveProject := nil;
    LActiveProjectName := '';
    if Supports(BorlandIDEServices, IOTAModuleServices, LModSvc) then
    begin
      LActiveProject := LModSvc.GetActiveProject;
      if LActiveProject <> nil then
        LActiveProjectName := ChangeFileExt(ExtractFileName(LActiveProject.FileName), '');
    end;

    if not TAefosWizardDialog.Execute(LActiveProject <> nil, LActiveProjectName, LOptions) then
      Exit;

    LFiles := GenerateAefosWizardFiles(LOptions);

    if LOptions.ProjectKind = wpkDataModule then
    begin
      if LActiveProject = nil then
      begin
        MessageDlg('No active project is open.', mtError, [mbOK], 0);
        Exit;
      end;
      LTargetFolder := ExtractFilePath(LActiveProject.FileName);
    end
    else
      LTargetFolder := LOptions.ProjectFolder;

    for LIdx := 0 to High(LFiles) do
    begin
      LFullPath := TPath.Combine(LTargetFolder, LFiles[LIdx].RelativePath);
      if TFile.Exists(LFullPath) then
      begin
        MessageDlg(Format('Refusing to overwrite existing file: %s', [LFullPath]),
          mtError, [mbOK], 0);
        Exit;
      end;
    end;

    if not TDirectory.Exists(LTargetFolder) then
      TDirectory.CreateDirectory(LTargetFolder);

    LDprPath := '';
    for LIdx := 0 to High(LFiles) do
    begin
      LFullPath := TPath.Combine(LTargetFolder, LFiles[LIdx].RelativePath);
      TFile.WriteAllText(LFullPath, LFiles[LIdx].Content, TEncoding.UTF8);
      if SameText(ExtractFileExt(LFullPath), '.dpr') then
        LDprPath := LFullPath;
    end;

    LSearchPaths := GetAefosWizardSearchPaths(LOptions);

    if LOptions.ProjectKind = wpkDataModule then
    begin
      for LIdx := 0 to High(LFiles) do
      begin
        LFullPath := TPath.Combine(LTargetFolder, LFiles[LIdx].RelativePath);
        if SameText(ExtractFileExt(LFullPath), '.pas') then
          LActiveProject.AddFile(LFullPath, True);
      end;
      AddProjectSearchPaths(LActiveProject, LSearchPaths);
    end
    else if LDprPath <> '' then
    begin
      if Supports(BorlandIDEServices, IOTAActionServices, LActionSvc) then
      begin
        if LActionSvc.OpenProject(LDprPath, True) and (LModSvc <> nil) then
        begin
          LActiveProject := LModSvc.GetActiveProject;
          if LActiveProject <> nil then
            AddProjectSearchPaths(LActiveProject, LSearchPaths);
        end;
      end;
    end;
  except
    on E: Exception do
      MessageDlg(Format('Aefos MCP Wizard error: %s', [E.Message]),
        mtError, [mbOK], 0);
  end;
end;

initialization

finalization
  CleanupGalleryCategory;

end.
