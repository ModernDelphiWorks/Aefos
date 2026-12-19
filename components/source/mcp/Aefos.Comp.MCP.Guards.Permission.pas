unit Aefos.Comp.MCP.Guards.Permission;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

// Kept in its own unit so Aefos.Comp.MCP.Server can use TAefosMCPPermissionGuard
// without a circular dependency with Aefos.Comp.MCP.Guards (which uses Server
// in its interface).

interface

uses
  SysUtils,
  Classes,
  SyncObjs,
  Generics.Collections,
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types;

type
  TAefosMCPPermissionGuard = class(TInterfacedObject, IAefosMCPToolGuard)
  private
    FLock: SyncObjs.TCriticalSection;
    FSender: TObject;
    FPolicy: TAefosMCPPermissionPolicy;
    FRiskLevels: TDictionary<string, TAefosMCPRiskLevel>;
    FSessionApprovals: TDictionary<string, Boolean>;
    FOnLookupRisk: TAefosMCPRiskLevelLookup;
    FOnRequestPermission: TAefosMCPRequestPermissionEvent;
    function GetPolicy: TAefosMCPPermissionPolicy;
    procedure SetPolicy(AValue: TAefosMCPPermissionPolicy);
    function GetOnRequestPermission: TAefosMCPRequestPermissionEvent;
    procedure SetOnRequestPermission(const AValue: TAefosMCPRequestPermissionEvent);
  public
    constructor Create(ASender: TObject; const AOnLookupRisk: TAefosMCPRiskLevelLookup = nil);
    destructor Destroy; override;
    procedure Detach;
    procedure SetToolRiskLevel(const AToolName: string; ARiskLevel: TAefosMCPRiskLevel);
    function GetToolRiskLevel(const AToolName: string): TAefosMCPRiskLevel;
    procedure ResetSessionApprovals;
    function GetName: string;
    function GetTargetTool: string;
    function GetInstruction: string;
    function Check(const AToolName: string; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext): TAefosMCPGuardResult;
    property Policy: TAefosMCPPermissionPolicy read GetPolicy write SetPolicy;
    property OnRequestPermission: TAefosMCPRequestPermissionEvent read GetOnRequestPermission write SetOnRequestPermission;
  end;

implementation

type
  TPermissionCarrier = class
  public
    Sender: TObject;
    ToolName: string;
    RiskLevel: TAefosMCPRiskLevel;
    Params: TJSONObject;
    Context: IAefosMCPToolContext;
    OnRequest: TAefosMCPRequestPermissionEvent;
    Decision: TAefosMCPPermissionDecision;
    procedure InvokeOnMainThread;
  end;

{ TPermissionCarrier }

procedure TPermissionCarrier.InvokeOnMainThread;
begin
  Decision := mpdDeny;
  if Assigned(OnRequest) then
    OnRequest(Sender, ToolName, RiskLevel, Params, Context, Decision);
end;

function BuildApprovalKey(const AToolName: string;
  const AContext: IAefosMCPToolContext): string;
var
  LTool: string;
begin
  LTool := LowerCase(Trim(AToolName));
  Result := IntToStr(Length(LTool)) + ':' + LTool + '|' + AefosMCPCallerKey(AContext);
end;

{ TAefosMCPPermissionGuard }

constructor TAefosMCPPermissionGuard.Create(ASender: TObject;
  const AOnLookupRisk: TAefosMCPRiskLevelLookup);
begin
  inherited Create;
  FLock := SyncObjs.TCriticalSection.Create;
  FSender := ASender;
  FPolicy := mppAllowAll;
  FRiskLevels := TDictionary<string, TAefosMCPRiskLevel>.Create;
  FSessionApprovals := TDictionary<string, Boolean>.Create;
  FOnLookupRisk := AOnLookupRisk;
end;

destructor TAefosMCPPermissionGuard.Destroy;
begin
  FreeAndNil(FSessionApprovals);
  FreeAndNil(FRiskLevels);
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TAefosMCPPermissionGuard.Detach;
begin
  FLock.Enter;
  try
    FSender := nil;
    FOnLookupRisk := nil;
    FOnRequestPermission := nil;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPPermissionGuard.GetPolicy: TAefosMCPPermissionPolicy;
begin
  FLock.Enter;
  try
    Result := FPolicy;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPPermissionGuard.SetPolicy(AValue: TAefosMCPPermissionPolicy);
begin
  FLock.Enter;
  try
    FPolicy := AValue;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPPermissionGuard.GetOnRequestPermission: TAefosMCPRequestPermissionEvent;
begin
  FLock.Enter;
  try
    Result := FOnRequestPermission;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPPermissionGuard.SetOnRequestPermission(
  const AValue: TAefosMCPRequestPermissionEvent);
begin
  FLock.Enter;
  try
    FOnRequestPermission := AValue;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPPermissionGuard.SetToolRiskLevel(const AToolName: string;
  ARiskLevel: TAefosMCPRiskLevel);
var
  LKey: string;
begin
  LKey := LowerCase(Trim(AToolName));
  if LKey = '' then
    Exit;
  FLock.Enter;
  try
    FRiskLevels.AddOrSetValue(LKey, ARiskLevel);
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPPermissionGuard.GetToolRiskLevel(
  const AToolName: string): TAefosMCPRiskLevel;
var
  LKey: string;
  LLookup: TAefosMCPRiskLevelLookup;
begin
  LKey := LowerCase(Trim(AToolName));
  Result := mrlReadOnly;
  if LKey = '' then
    Exit;
  FLock.Enter;
  try
    if FRiskLevels.TryGetValue(LKey, Result) then
      Exit;
    LLookup := FOnLookupRisk;
  finally
    FLock.Leave;
  end;

  if Assigned(LLookup) then
    Result := LLookup(AToolName);
end;

procedure TAefosMCPPermissionGuard.ResetSessionApprovals;
begin
  FLock.Enter;
  try
    FSessionApprovals.Clear;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPPermissionGuard.GetName: string;
begin
  Result := 'permission_guard';
end;

function TAefosMCPPermissionGuard.GetTargetTool: string;
begin
  Result := '*';
end;

function TAefosMCPPermissionGuard.GetInstruction: string;
begin
  Result := '';
end;

function TAefosMCPPermissionGuard.Check(const AToolName: string;
  const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext): TAefosMCPGuardResult;
var
  LPolicy: TAefosMCPPermissionPolicy;
  LRisk: TAefosMCPRiskLevel;
  LNeedsPrompt: Boolean;
  LKey: string;
  LApproved: Boolean;
  LSender: TObject;
  LOnReq: TAefosMCPRequestPermissionEvent;
  LCarrier: TPermissionCarrier;
begin
  LRisk := GetToolRiskLevel(AToolName);

  FLock.Enter;
  try
    LPolicy := FPolicy;
    LSender := FSender;
    LOnReq := FOnRequestPermission;
  finally
    FLock.Leave;
  end;

  if LPolicy = mppAllowAll then
    Exit(TAefosMCPGuardResult.Allow);

  if LPolicy = mppReadOnlyOnly then
  begin
    if LRisk = mrlReadOnly then
      Exit(TAefosMCPGuardResult.Allow);
    Exit(TAefosMCPGuardResult.Deny(
      'permission-denied',
      Format('Tool "%s" blocked: server policy is ReadOnlyOnly.', [AToolName]),
      'Switch server PermissionPolicy or call a read-only tool.',
      ''));
  end;

  LNeedsPrompt := False;
  case LPolicy of
    mppAskOnDestructive:
      LNeedsPrompt := LRisk in [mrlDestructive, mrlAdmin];
    mppAskOnWrite:
      LNeedsPrompt := LRisk in [mrlWrite, mrlDestructive, mrlAdmin];
    mppAskAll:
      LNeedsPrompt := True;
  end;

  if not LNeedsPrompt then
    Exit(TAefosMCPGuardResult.Allow);

  LKey := BuildApprovalKey(AToolName, AContext);
  FLock.Enter;
  try
    if FSessionApprovals.TryGetValue(LKey, LApproved) and LApproved then
      Exit(TAefosMCPGuardResult.Allow);
  finally
    FLock.Leave;
  end;

  if not Assigned(LOnReq) then
    Exit(TAefosMCPGuardResult.Deny(
      'permission-denied',
      Format('Permission required for tool "%s" but no OnRequestPermission handler is assigned.', [AToolName]),
      'Assign OnRequestPermission or lower PermissionPolicy.',
      ''));

  LCarrier := TPermissionCarrier.Create;
  try
    LCarrier.Sender := LSender;
    LCarrier.ToolName := AToolName;
    LCarrier.RiskLevel := LRisk;
    LCarrier.Params := AParams;
    LCarrier.Context := AContext;
    LCarrier.OnRequest := LOnReq;

    if Assigned(AContext) then
      AContext.MarshalToMainThread(LCarrier.InvokeOnMainThread)
    else
      LCarrier.InvokeOnMainThread;

    case LCarrier.Decision of
      mpdAllowOnce:
        Result := TAefosMCPGuardResult.Allow;
      mpdAllowSession:
        begin
          FLock.Enter;
          try
            FSessionApprovals.AddOrSetValue(LKey, True);
          finally
            FLock.Leave;
          end;
          Result := TAefosMCPGuardResult.Allow;
        end;
    else
      Result := TAefosMCPGuardResult.Deny(
        'permission-denied',
        Format('Execution of tool "%s" was denied by permission handler.', [AToolName]),
        'Obtain user approval before retrying this operation.',
        '');
    end;
  finally
    LCarrier.Free;
  end;
end;

end.
