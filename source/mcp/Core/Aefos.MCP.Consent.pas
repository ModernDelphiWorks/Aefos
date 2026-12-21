unit Aefos.MCP.Consent;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

{
  Session-scoped consent registry (ESP-002, Epic 3/5 Demand 3/5).

  Destructive-action gating (ADR-064):
    - The first invocation of each destructive tool shows a confirmation
      modal. When the user picks "Allow for this session", the tool's consent
      kind is recorded here so subsequent calls of the same kind skip the
      modal.
    - Buffer-only code edits share the 'code-edit' kind and live designer
      actions share the 'form-design' kind. Tools that delete, rename, or
      overwrite files on disk are never grouped — they map to their own
      exact tool name, so a grant for one never suppresses the prompt for
      another.

  Lifetime (ADR-056): one registry per TMCPServer session, created with the
  tools registrar and discarded when the server stops. No grant survives a
  /agentname re-invocation.

  Threading (BR-12): the registry is consulted on the MCP worker thread; it
  carries no OTA / VCL dependency and is guarded by a critical section.
}

interface

const
  CONSENT_KIND_FORM_DESIGN = 'form-design';
  CONSENT_KIND_CODE_EDIT   = 'code-edit';

// Maps a tool name to its session-consent kind:
//   - 'form-design' for live Form Designer actions
//   - 'code-edit'   for buffer-only source edits
//   - AToolName     for everything else (including file delete/rename/overwrite)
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
  // Live Form Designer tools: switching to Design and manipulating the
  // in-memory form/components. SetDFMContent is excluded (overwrites .dfm on
  // disk).
  CFormDesignTools: array[0..5] of string = (
    'OpenFormDesigner',
    'AddComponent',
    'SetComponentProperty',
    'SetFormProperty',
    'AddEventHandler',
    'RemoveComponent'
  );

  // Buffer-only code edits: mutate the IDE editor buffer in memory without
  // writing files on disk (OverwriteFile, DeleteUnit, AddUnit, SaveActiveFile,
  // SaveAllFiles, SetDPRContent, Rename*, ReplaceInProject, FixEncoding stay
  // ungrouped).
  CCodeEditTools: array[0..9] of string = (
    'InsertMethod',
    'EditUnit',
    'ApplyTextEdits',
    'ReplaceInEditor',
    'SetEditorFullContent',
    'InsertCodeAtCursor',
    'AddToUses',
    'RemoveFromUses',
    'ReplaceEditorSelection',
    'UndoEditor'
  );

function MCPConsentKind(const AToolName: string): string;
var
  LI: Integer;
begin
  for LI := Low(CFormDesignTools) to High(CFormDesignTools) do
    if AToolName = CFormDesignTools[LI] then
      Exit(CONSENT_KIND_FORM_DESIGN);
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
