unit Aefos.MCP.Consent;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

{
  Session-scoped consent registry (ESP-002, Epic 3/5 Demand 3/5).

  Destructive-action gating (ADR-064):
    - The first invocation of each gated tool shows a confirmation card. When
      the user picks "Allow for this session" (or "Allow routine actions for this
      session"), the tool's consent kind is recorded here so subsequent calls
      of the same kind skip the prompt.
    - Routine IDE actions (form design, buffer edits, navigation, unit/project
      creation, save/close, build/run/stop, platform/config switches, project
      manager refresh) share the 'routine' kind via an explicit allowlist.
    - SetEditorFullContent keeps its own 'code-edit' kind.
    - Tools that delete, overwrite, rename, move, remove from project/group,
      clean, replace across a project, close all projects, rewrite .dpr/.dfm,
      manage packages or library/search paths, run IDE actions or external/
      Python tools map to their own exact tool name, so a grant for one never
      suppresses the prompt for another.

  Lifetime (ADR-056): one registry per TMCPServer session, created with the
  tools registrar and discarded when the server stops. No grant survives a
  /agentname re-invocation.

  Threading (BR-12): the registry is consulted on the MCP worker thread; it
  carries no OTA / VCL dependency and is guarded by a critical section.
}

interface

const
  CONSENT_KIND_ROUTINE     = 'routine';
  CONSENT_KIND_FORM_DESIGN = 'form-design';
  CONSENT_KIND_CODE_EDIT   = 'code-edit';

// Maps a tool name to its session-consent kind:
//   - 'routine'    for allowlisted routine IDE actions
//   - 'code-edit'  for SetEditorFullContent
//   - AToolName    for everything else (delete/rename/overwrite/etc.)
function MCPConsentKind(const AToolName: string): string;

type
  // Session-scoped set of consent kinds (or exact tool names) that hold a
  // "for this session" grant.
  IMCPConsentRegistry = interface
    ['{1F6B4D29-3A57-4C8E-9B02-6D8E1A3F7C45}']
    function IsSessionAllowed(const AToolName: string): Boolean;
    procedure GrantSession(const AToolName: string);
    procedure Revoke(const AToolName: string);
  end;

  TMCPConsentRegistry = class(TInterfacedObject, IMCPConsentRegistry)
  private
    FLock: TObject;
    FGranted: TObject; // TDictionary<string, Boolean>; opaque to keep uses lean
  public
    class function ConsentKind(const AToolName: string): string; static;
    constructor Create;
    destructor Destroy; override;
    // IMCPConsentRegistry
    function IsSessionAllowed(const AToolName: string): Boolean;
    procedure GrantSession(const AToolName: string);
    procedure Revoke(const AToolName: string);
  end;

implementation

uses
  SyncObjs,
  Generics.Collections;

const
  // Explicit allowlist of routine IDE actions that share CONSENT_KIND_ROUTINE.
  // Everything else (including SetEditorFullContent, DeleteUnit, OverwriteFile,
  // Rename*, Move*, Remove*, CleanProject, ReplaceInProject, CloseAllProjects,
  // SetDPRContent, SetDFMContent, packages, library/search path, IDE actions,
  // external/Python tools) stays separate.
  CRoutineTools: array[0..33] of string = (
    'OpenFormDesigner',
    'AddComponent',
    'SetComponentProperty',
    'SetFormProperty',
    'AddEventHandler',
    'RemoveComponent',
    'InsertMethod',
    'EditUnit',
    'ApplyTextEdits',
    'ReplaceInEditor',
    'InsertCodeAtCursor',
    'AddToUses',
    'RemoveFromUses',
    'ReplaceEditorSelection',
    'UndoEditor',
    'OpenUnitInEditor',
    'OpenDFMTextEditor',
    'CreateNewUnit',
    'AddUnitToProject',
    'CreateProjectVCL',
    'CreateProjectFMX',
    'CreateProjectConsole',
    'CreateProjectLibrary',
    'CreateProjectPackage',
    'CreateProjectDUnitX',
    'SaveActiveFile',
    'SaveAllFiles',
    'CloseFile',
    'RunBuild',
    'RunProject',
    'StopProject',
    'SetActiveProjectPlatform',
    'SetActiveConfiguration',
    'RefreshProjectManager'
  );

  // Wholesale buffer replacement keeps its own consent kind.
  CCodeEditTools: array[0..0] of string = (
    'SetEditorFullContent'
  );

function MCPConsentKind(const AToolName: string): string;
var
  LI: Integer;
begin
  for LI := Low(CRoutineTools) to High(CRoutineTools) do
    if AToolName = CRoutineTools[LI] then
      Exit(CONSENT_KIND_ROUTINE);
  for LI := Low(CCodeEditTools) to High(CCodeEditTools) do
    if AToolName = CCodeEditTools[LI] then
      Exit(CONSENT_KIND_CODE_EDIT);
  Result := AToolName;
end;

type
  TGrantMap = TDictionary<string, Boolean>;

{ TMCPConsentRegistry }

class function TMCPConsentRegistry.ConsentKind(const AToolName: string): string;
begin
  Result := MCPConsentKind(AToolName);
end;

constructor TMCPConsentRegistry.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FGranted := TGrantMap.Create;
end;

destructor TMCPConsentRegistry.Destroy;
begin
  FGranted.Free;
  FLock.Free;
  inherited;
end;

function TMCPConsentRegistry.IsSessionAllowed(const AToolName: string): Boolean;
var
  LKind: string;
begin
  LKind := MCPConsentKind(AToolName);
  TCriticalSection(FLock).Enter;
  try
    Result := TGrantMap(FGranted).ContainsKey(LKind);
  finally
    TCriticalSection(FLock).Leave;
  end;
end;

procedure TMCPConsentRegistry.GrantSession(const AToolName: string);
var
  LKind: string;
begin
  LKind := MCPConsentKind(AToolName);
  TCriticalSection(FLock).Enter;
  try
    TGrantMap(FGranted).AddOrSetValue(LKind, True);
  finally
    TCriticalSection(FLock).Leave;
  end;
end;

procedure TMCPConsentRegistry.Revoke(const AToolName: string);
var
  LKind: string;
begin
  LKind := MCPConsentKind(AToolName);
  TCriticalSection(FLock).Enter;
  try
    TGrantMap(FGranted).Remove(LKind);
  finally
    TCriticalSection(FLock).Leave;
  end;
end;

end.
