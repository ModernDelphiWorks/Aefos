unit Aefos.MCP.OTA.Lang.Cpp.ProjectCreator;

{
  C++Builder implementation of IProjectCreator: scaffolds cpp-vcl / cpp-fmx /
  cpp-console templates via TProjectOps.ScaffoldFolder and opens main_file.
}

interface

uses
  Aefos.MCP.OTA.NewProjectPolicy,
  Aefos.MCP.OTA.Lang.Contracts;

function NewCppProjectCreator: IProjectCreator;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  ToolsAPI,

  Aefos.Harness.View,  Aefos.Tools.Templates,
  Aefos.Tools.Files,
  Aefos.Tools.Project,
  Aefos.MCP.Tools.Scaffold;

type
  TCppProjectCreator = class(TInterfacedObject, IProjectCreator)
  public
    function CreateProject(const AName, AProjectType, ADirectory: string;
      out AProjectPath, AReason: string): Boolean;
  end;

function _TemplateIdForKind(const AKind: TNewProjectKind): string;
begin
  case AKind of
    npkVCL:     Result := 'cpp-vcl';
    npkFMX:     Result := 'cpp-fmx';
    npkConsole: Result := 'cpp-console';
  else
    Result := '';
  end;
end;

function TCppProjectCreator.CreateProject(const AName, AProjectType,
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
      LTemplateId, LDir, LTemplateDir: string;
      LCbProj, LDProj, LCpp: string;
      LRes: TToolScaffoldFolderResult;
      LOpenAct: IOTAActionServices;
    begin
      try
        // MainForm.cpp is the main form of the template.
        if (not IsValidProjectName(AName)) or SameText(AName, 'MainForm') then
        begin
          LReason := 'invalid-project-name';
          Exit;
        end;
        LKind := ClassifyProjectKind(AProjectType);
        if LKind = npkUnsupported then
          Exit;
        LTemplateId := _TemplateIdForKind(LKind);
        if LTemplateId = '' then
        begin
          LReason := 'cpp-not-supported-yet';
          Exit;
        end;
        if not ResolveProjectDirectory(ADirectory, AName, LDir) then
          Exit;

        LCbProj := TPath.Combine(LDir, AName + '.cbproj');
        LDProj  := TPath.Combine(LDir, AName + '.dproj');
        LCpp    := TPath.Combine(LDir, AName + '.cpp');
        if TFile.Exists(LCbProj) then
        begin
          LProjPath := LCbProj;
          LReason := 'project-already-exists';
          Exit;
        end;
        if TFile.Exists(LDProj) then
        begin
          LProjPath := LDProj;
          LReason := 'project-already-exists';
          Exit;
        end;
        if TFile.Exists(LCpp) then
        begin
          LProjPath := LCpp;
          LReason := 'project-already-exists';
          Exit;
        end;

        LTemplateDir := TPath.Combine(DefaultProjectTemplatesRoot, LTemplateId);
        if not TDirectory.Exists(LTemplateDir) then
        begin
          LReason := 'template-missing';
          Exit;
        end;

        LRes := TProjectOps.ScaffoldFolder(LTemplateDir, LDir,
          [TToolTemplateVar.Make('Name', AName)], fbUtf8, False);
        if LRes.TemplateMissing then
        begin
          LReason := 'template-missing';
          Exit;
        end;
        if LRes.DestExists then
        begin
          LProjPath := LDir;
          LReason := 'project-already-exists';
          Exit;
        end;
        if not LRes.Ok then
        begin
          LReason := LRes.OutcomeText;
          Exit;
        end;

        if LRes.MainFile <> '' then
          LProjPath := TPath.Combine(LDir, LRes.MainFile)
        else
          LProjPath := LDir;
        if (LRes.MainFile <> '') and
           Supports(BorlandIDEServices, IOTAActionServices, LOpenAct) then
        begin
          THarnessView.NotifyBeforeModuleClose('');
          LOpenAct.OpenFile(LProjPath);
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

function NewCppProjectCreator: IProjectCreator;
begin
  Result := TCppProjectCreator.Create;
end;

end.
