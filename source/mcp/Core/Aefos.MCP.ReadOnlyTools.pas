unit Aefos.MCP.ReadOnlyTools;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

{
  Explicit allowlist of read-only MCP tool names.

  Used by TMCPServer._BuildToolDescriptorJson to emit
  "annotations":{"readOnlyHint":true} in tools/list so MCP clients can run
  read-only calls concurrently instead of serializing them. Any name not
  present in this list is treated as non-read-only (safe default). Pure RTL,
  Delphi + FPC 3.2.2.
}

interface

type
  TMCPReadOnlyTools = class
  public
    class function IsReadOnly(const AName: string): Boolean; static;
    class function AllNames: TArray<string>; static;
  end;

implementation

uses
  SysUtils;

const
  CReadOnlyToolNames: array[0..66] of string = (
    'FindInEditor',
    'FindInProject',
    'FindSymbolUsages',
    'GetActiveConfiguration',
    'GetActiveProject',
    'GetActiveProjectPlatform',
    'GetBuildStatus',
    'GetCallStack',
    'GetChatPanelHTML',
    'GetClassMembers',
    'GetCompilerErrors',
    'GetComponentProperties',
    'GetConditionalDefines',
    'GetCursorPosition',
    'GetDCUOutputDir',
    'GetDebugState',
    'GetDFMContent',
    'GetDPRContent',
    'GetDPRUsedForms',
    'GetEditorActiveFile',
    'GetEditorFullContent',
    'GetFileDiff',
    'GetFormProperties',
    'GetGitCurrentBranch',
    'GetGitLog',
    'GetGitStatus',
    'GetIDETheme',
    'GetIDEVersion',
    'GetInheritanceChain',
    'GetLibraryPath',
    'GetMainForm',
    'GetMethodBody',
    'GetOpenEditorFiles',
    'GetPendingReviews',
    'GetProjectConfigurations',
    'GetProjectDescription',
    'GetProjectFilePath',
    'GetProjectGroupName',
    'GetProjectGUID',
    'GetProjectManagerTree',
    'GetProjectName',
    'GetProjectOutputDir',
    'GetProjectPath',
    'GetProjectPlatforms',
    'GetProjectType',
    'GetProjectVersion',
    'GetRecentFiles',
    'GetSearchPath',
    'GetSelection',
    'GetSymbolsInUnit',
    'GetUnitFilePath',
    'GetUnitUses',
    'IsUnitOpen',
    'ListBreakpoints',
    'ListFormComponents',
    'ListIDEActions',
    'ListProjectForms',
    'ListProjectImages',
    'ListProjectPackages',
    'ListProjectResources',
    'ListProjectsInGroup',
    'ListProjectTemplates',
    'ListSkills',
    'ListThreads',
    'QueryAuditLog',
    'ReadSkill',
    'ReadUnit'
  );

class function TMCPReadOnlyTools.IsReadOnly(const AName: string): Boolean;
var
  LIndex: Integer;
begin
  Result := False;
  if AName = '' then
    Exit;
  for LIndex := Low(CReadOnlyToolNames) to High(CReadOnlyToolNames) do
    if SameText(CReadOnlyToolNames[LIndex], AName) then
      Exit(True);
end;

class function TMCPReadOnlyTools.AllNames: TArray<string>;
var
  LIndex: Integer;
begin
  SetLength(Result, Length(CReadOnlyToolNames));
  for LIndex := Low(CReadOnlyToolNames) to High(CReadOnlyToolNames) do
    Result[LIndex] := CReadOnlyToolNames[LIndex];
end;

end.
