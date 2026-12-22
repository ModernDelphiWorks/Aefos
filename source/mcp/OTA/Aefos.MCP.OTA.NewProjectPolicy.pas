unit Aefos.MCP.OTA.NewProjectPolicy;

{
  Pure rules shared by every project creator (no ToolsAPI): valid name, kind
  words and target folder.
}

interface

type
  TNewProjectKind = (npkUnsupported, npkVCL, npkFMX, npkConsole, npkPackage,
    npkLibrary, npkDUnit, npkDUnitX);

function IsValidProjectName(const AName: string): Boolean;
function ClassifyProjectKind(const ATypeName: string): TNewProjectKind;
function ResolveProjectDirectory(const ADirectory, AName: string;
  out ATargetDir: string): Boolean;

implementation

uses
  System.SysUtils,
  System.IOUtils;

const
  PROJ_SCRATCH_SUBDIR = 'Aefos';

function IsValidProjectName(const AName: string): Boolean;
var
  LI: Integer;
begin
  Result := False;
  if AName = '' then
    Exit;
  if not CharInSet(AName[1], ['A'..'Z', 'a'..'z', '_']) then
    Exit;
  for LI := 2 to Length(AName) do
    if not CharInSet(AName[LI], ['A'..'Z', 'a'..'z', '0'..'9', '_']) then
      Exit;
  Result := True;
end;

function ClassifyProjectKind(const ATypeName: string): TNewProjectKind;
type
  TKindAlias = record
    Token: string;
    Kind: TNewProjectKind;
  end;
const
  ALIASES: array[0..19] of TKindAlias = (
    (Token: 'vcl';            Kind: npkVCL),
    (Token: 'vclapp';         Kind: npkVCL),
    (Token: 'vclapplication'; Kind: npkVCL),
    (Token: 'fmx';            Kind: npkFMX),
    (Token: 'firemonkey';     Kind: npkFMX),
    (Token: 'fmxapp';         Kind: npkFMX),
    (Token: 'console';        Kind: npkConsole),
    (Token: 'consoleapp';     Kind: npkConsole),
    (Token: 'package';        Kind: npkPackage),
    (Token: 'pkg';            Kind: npkPackage),
    (Token: 'bpl';            Kind: npkPackage),
    (Token: 'library';        Kind: npkLibrary),
    (Token: 'lib';            Kind: npkLibrary),
    (Token: 'dll';            Kind: npkLibrary),
    (Token: 'dunit';          Kind: npkDUnit),
    (Token: 'dunit2';         Kind: npkDUnit),
    (Token: 'nunit';          Kind: npkDUnit),
    (Token: 'dunitx';         Kind: npkDUnitX),
    (Token: 'dunitx2';        Kind: npkDUnitX),
    (Token: 'testproject';    Kind: npkDUnitX));
var
  LToken: string;
  LI: Integer;
begin
  LToken := LowerCase(Trim(ATypeName));
  for LI := 0 to High(ALIASES) do
    if SameText(LToken, ALIASES[LI].Token) then
      Exit(ALIASES[LI].Kind);
  Result := npkUnsupported;
end;

function ResolveProjectDirectory(const ADirectory, AName: string;
  out ATargetDir: string): Boolean;
var
  LScratchRoot, LDir: string;
begin
  ATargetDir := '';
  LScratchRoot := TPath.Combine(TPath.GetTempPath, PROJ_SCRATCH_SUBDIR);
  if Trim(ADirectory) = '' then
    LDir := TPath.Combine(LScratchRoot, AName)
  else if TPath.IsPathRooted(ADirectory) then
    LDir := ADirectory
  else
    LDir := TPath.Combine(LScratchRoot, ADirectory);
  if not LDir.StartsWith(LScratchRoot, True) then
    Exit(False);
  ATargetDir := LDir;
  Result := True;
end;

end.
