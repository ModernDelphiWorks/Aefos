unit Aefos.Comp.MCP.Guards;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  SyncObjs,
  Generics.Collections,
  {$IFDEF FPC}
  Windows,
  {$ELSE}
  Winapi.Windows,
  {$ENDIF}
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Server;

type
  TAefosMCPRequirePriorToolGuard = class(TInterfacedObject, IAefosMCPToolGuard)
  private
    FLock: SyncObjs.TCriticalSection;
    FName: string;
    FTargetTool: string;
    FRequiredPriorTool: string;
    FMaxAgeSeconds: Integer;
    FInstruction: string;
    FRecoveryHint: string;
    FHistoryCheck: TAefosMCPToolHistoryCheck;
    FLocalHistory: TDictionary<string, UInt64>;
  private const
    CMaxLocalHistory = 4096;
  public
    constructor Create(const AName, ATargetTool, ARequiredPriorTool: string;
      const AHistoryCheck: TAefosMCPToolHistoryCheck = nil;
      AMaxAgeSeconds: Integer = 0; const AInstruction: string = '';
      const ARecoveryHint: string = '');
    destructor Destroy; override;
    procedure NotifyToolExecuted(const AToolName: string;
      const AContext: IAefosMCPToolContext = nil);
    function GetName: string;
    function GetTargetTool: string;
    function GetInstruction: string;
    function Check(const AToolName: string; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext): TAefosMCPGuardResult;
  end;

  TAefosMCPStateGuard = class(TInterfacedObject, IAefosMCPToolGuard)
  private
    FSender: TObject;
    FName: string;
    FTargetTool: string;
    FInstruction: string;
    FDefaultRecoveryHint: string;
    FDefaultSuggestedTool: string;
    FMarshalToMainThread: Boolean;
    FOnCheck: TAefosMCPGuardCheckEvent;
  public
    constructor Create(ASender: TObject; const AName, ATargetTool,
      AInstruction: string; const AOnCheck: TAefosMCPGuardCheckEvent;
      const ADefaultRecoveryHint: string = '';
      const ADefaultSuggestedTool: string = '';
      AMarshalToMainThread: Boolean = True);
    function GetName: string;
    function GetTargetTool: string;
    function GetInstruction: string;
    function Check(const AToolName: string; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext): TAefosMCPGuardResult;
  end;

  TAefosMCPRateLimitGuard = class(TInterfacedObject, IAefosMCPToolGuard)
  private
    FLock: SyncObjs.TCriticalSection;
    FName: string;
    FTargetTool: string;
    FMaxCalls: Integer;
    FWindowSeconds: Integer;
    FInstruction: string;
    FRecoveryHint: string;
    FCallTimes: TObjectDictionary<string, TList<UInt64>>;
  public
    constructor Create(const AName, ATargetTool: string;
      AMaxCalls, AWindowSeconds: Integer;
      const AInstruction: string = ''; const ARecoveryHint: string = '');
    destructor Destroy; override;
    procedure Reset;
    function GetName: string;
    function GetTargetTool: string;
    function GetInstruction: string;
    function Check(const AToolName: string; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext): TAefosMCPGuardResult;
  end;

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

  TAefosMCPGuardSet = class;

  TAefosMCPGuardKind = (
    mgkCustom,
    mgkRequirePriorTool,
    mgkRateLimit
  );

  TAefosMCPGuardItem = class(TCollectionItem)
  private
    FName: string;
    FTargetTool: string;
    FGuardKind: TAefosMCPGuardKind;
    FRequiredPriorTool: string;
    FMaxAgeSeconds: Integer;
    FMaxCalls: Integer;
    FWindowSeconds: Integer;
    FInstruction: string;
    FRecoveryHint: string;
    FSuggestedTool: string;
    FEnabled: Boolean;
    FOnCheck: TAefosMCPGuardCheckEvent;
    procedure SetName(const AValue: string);
    procedure SetTargetTool(const AValue: string);
    procedure SetGuardKind(AValue: TAefosMCPGuardKind);
    procedure SetRequiredPriorTool(const AValue: string);
    procedure SetMaxAgeSeconds(AValue: Integer);
    procedure SetMaxCalls(AValue: Integer);
    procedure SetWindowSeconds(AValue: Integer);
    procedure SetInstruction(const AValue: string);
    procedure SetEnabled(AValue: Boolean);
  protected
    // FPC's RTL is built with string = AnsiString; our units use
    // {$mode delphiunicode} where string = UnicodeString. An override must
    // match the ancestor's signature exactly, so the type is named here.
    {$IFDEF FPC}
    function GetDisplayName: AnsiString; override;
    {$ELSE}
    function GetDisplayName: string; override;
    {$ENDIF}
  public
    constructor Create(Collection: TCollection); override;
    procedure Assign(Source: TPersistent); override;
  published
    property Name: string read FName write SetName;
    property TargetTool: string read FTargetTool write SetTargetTool;
    property GuardKind: TAefosMCPGuardKind read FGuardKind write SetGuardKind default mgkCustom;
    property RequiredPriorTool: string read FRequiredPriorTool write SetRequiredPriorTool;
    property MaxAgeSeconds: Integer read FMaxAgeSeconds write SetMaxAgeSeconds default 0;
    property MaxCalls: Integer read FMaxCalls write SetMaxCalls default 10;
    property WindowSeconds: Integer read FWindowSeconds write SetWindowSeconds default 60;
    property Instruction: string read FInstruction write SetInstruction;
    property RecoveryHint: string read FRecoveryHint write FRecoveryHint;
    property SuggestedTool: string read FSuggestedTool write FSuggestedTool;
    property Enabled: Boolean read FEnabled write SetEnabled default True;
    property OnCheck: TAefosMCPGuardCheckEvent read FOnCheck write FOnCheck;
  end;

  TAefosMCPGuardCollection = class(TOwnedCollection)
  private
    function GetItem(Index: Integer): TAefosMCPGuardItem;
    procedure SetItem(Index: Integer; const AValue: TAefosMCPGuardItem);
  protected
    procedure Update(Item: TCollectionItem); override;
  public
    constructor Create(AOwner: TAefosMCPGuardSet);
    function Add: TAefosMCPGuardItem;
    function FindByName(const AName: string): TAefosMCPGuardItem;
    property Items[Index: Integer]: TAefosMCPGuardItem read GetItem write SetItem; default;
  end;

  TAefosMCPGuardSet = class(TComponent)
  private
    FServer: TAefosMCPServer;
    FGuards: TAefosMCPGuardCollection;
    FRegisteredNames: TList<string>;
    procedure SetServer(const AValue: TAefosMCPServer);
    procedure SetGuards(const AValue: TAefosMCPGuardCollection);
    procedure UnregisterAll;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Loaded; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SyncGuards;
  published
    property Server: TAefosMCPServer read FServer write SetServer;
    property Guards: TAefosMCPGuardCollection read FGuards write SetGuards;
  end;

implementation

{$IF not Declared(GetTickCount64)}
function GetTickCount64: UInt64; stdcall; external 'kernel32.dll' name 'GetTickCount64';
{$IFEND}

type
  TStateGuardCarrier = class
  public
    Sender: TObject;
    ToolName: string;
    Params: TJSONObject;
    Context: IAefosMCPToolContext;
    OnCheck: TAefosMCPGuardCheckEvent;
    ResultVal: TAefosMCPGuardResult;
    HasError: Boolean;
    ErrorMsg: string;
    procedure InvokeOnMainThread;
  end;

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

{ TStateGuardCarrier }

procedure TStateGuardCarrier.InvokeOnMainThread;
begin
  HasError := False;
  ErrorMsg := '';
  ResultVal := TAefosMCPGuardResult.Allow;
  try
    if Assigned(OnCheck) then
      OnCheck(Sender, ToolName, Params, Context, ResultVal);
  except
    on E: Exception do
    begin
      HasError := True;
      ErrorMsg := E.Message;
    end;
  end;
end;

{ TPermissionCarrier }

procedure TPermissionCarrier.InvokeOnMainThread;
begin
  Decision := mpdDeny;
  if Assigned(OnRequest) then
    OnRequest(Sender, ToolName, RiskLevel, Params, Context, Decision);
end;

{ TAefosMCPRequirePriorToolGuard }

constructor TAefosMCPRequirePriorToolGuard.Create(const AName, ATargetTool,
  ARequiredPriorTool: string; const AHistoryCheck: TAefosMCPToolHistoryCheck;
  AMaxAgeSeconds: Integer; const AInstruction, ARecoveryHint: string);
begin
  inherited Create;
  FLock := SyncObjs.TCriticalSection.Create;
  FLocalHistory := TDictionary<string, UInt64>.Create;
  FName := AName;
  if ATargetTool <> '' then
    FTargetTool := ATargetTool
  else
    FTargetTool := '*';
  FRequiredPriorTool := ARequiredPriorTool;
  FHistoryCheck := AHistoryCheck;
  FMaxAgeSeconds := AMaxAgeSeconds;
  FInstruction := AInstruction;
  FRecoveryHint := ARecoveryHint;
end;

destructor TAefosMCPRequirePriorToolGuard.Destroy;
begin
  FreeAndNil(FLocalHistory);
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TAefosMCPRequirePriorToolGuard.NotifyToolExecuted(const AToolName: string;
  const AContext: IAefosMCPToolContext);
var
  LTool: string;
  LKey: string;
  LPair: TPair<string, UInt64>;
  LOldestKey: string;
  LOldestTick: UInt64;
  LHasOldest: Boolean;
begin
  LTool := LowerCase(Trim(AToolName));
  if LTool = '' then
    Exit;
  LKey := IntToStr(Length(LTool)) + ':' + LTool + '|' + AefosMCPCallerKey(AContext);
  FLock.Enter;
  try
    if (not FLocalHistory.ContainsKey(LKey)) and
       (FLocalHistory.Count >= CMaxLocalHistory) then
    begin
      LHasOldest := False;
      LOldestKey := '';
      LOldestTick := 0;
      for LPair in FLocalHistory do
      begin
        if (not LHasOldest) or (LPair.Value < LOldestTick) then
        begin
          LHasOldest := True;
          LOldestKey := LPair.Key;
          LOldestTick := LPair.Value;
        end;
      end;
      if LHasOldest then
        FLocalHistory.Remove(LOldestKey);
    end;
    FLocalHistory.AddOrSetValue(LKey, GetTickCount64);
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPRequirePriorToolGuard.GetName: string;
begin
  Result := FName;
end;

function TAefosMCPRequirePriorToolGuard.GetTargetTool: string;
begin
  Result := FTargetTool;
end;

function TAefosMCPRequirePriorToolGuard.GetInstruction: string;
begin
  if Trim(FInstruction) <> '' then
    Result := FInstruction
  else
    Result := Format('PRECONDITION: You must call "%s" before calling "%s".',
      [FRequiredPriorTool, FTargetTool]);
end;

function TAefosMCPRequirePriorToolGuard.Check(const AToolName: string;
  const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext): TAefosMCPGuardResult;
var
  LExecuted: Boolean;
  LTool: string;
  LKey: string;
  LLastTick: UInt64;
  LNowTick: UInt64;
  LHint: string;
begin
  if Trim(FRequiredPriorTool) = '' then
    Exit(TAefosMCPGuardResult.Allow);

  if Assigned(FHistoryCheck) then
    LExecuted := FHistoryCheck(FRequiredPriorTool, FMaxAgeSeconds, AContext)
  else
  begin
    LTool := LowerCase(Trim(FRequiredPriorTool));
    LKey := IntToStr(Length(LTool)) + ':' + LTool + '|' + AefosMCPCallerKey(AContext);
    LExecuted := False;
    FLock.Enter;
    try
      if FLocalHistory.TryGetValue(LKey, LLastTick) then
      begin
        if FMaxAgeSeconds <= 0 then
          LExecuted := True
        else
        begin
          LNowTick := GetTickCount64;
          LExecuted := (LNowTick < LLastTick) or
            ((LNowTick - LLastTick) <= UInt64(FMaxAgeSeconds) * 1000);
        end;
      end;
    finally
      FLock.Leave;
    end;
  end;

  if LExecuted then
    Exit(TAefosMCPGuardResult.Allow);

  LHint := Trim(FRecoveryHint);
  if LHint = '' then
    LHint := Format('Call "%s" first, then retry "%s".', [FRequiredPriorTool, AToolName]);

  Result := TAefosMCPGuardResult.Deny(
    'prerequisite-missing',
    Format('Tool "%s" requires calling "%s" first.', [AToolName, FRequiredPriorTool]),
    LHint,
    FRequiredPriorTool);
end;

{ TAefosMCPStateGuard }

constructor TAefosMCPStateGuard.Create(ASender: TObject; const AName,
  ATargetTool, AInstruction: string; const AOnCheck: TAefosMCPGuardCheckEvent;
  const ADefaultRecoveryHint, ADefaultSuggestedTool: string;
  AMarshalToMainThread: Boolean);
begin
  inherited Create;
  FSender := ASender;
  FName := AName;
  if ATargetTool <> '' then
    FTargetTool := ATargetTool
  else
    FTargetTool := '*';
  FInstruction := AInstruction;
  FOnCheck := AOnCheck;
  FDefaultRecoveryHint := ADefaultRecoveryHint;
  FDefaultSuggestedTool := ADefaultSuggestedTool;
  FMarshalToMainThread := AMarshalToMainThread;
end;

function TAefosMCPStateGuard.GetName: string;
begin
  Result := FName;
end;

function TAefosMCPStateGuard.GetTargetTool: string;
begin
  Result := FTargetTool;
end;

function TAefosMCPStateGuard.GetInstruction: string;
begin
  Result := FInstruction;
end;

function TAefosMCPStateGuard.Check(const AToolName: string;
  const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext): TAefosMCPGuardResult;
var
  LCarrier: TStateGuardCarrier;
begin
  if not Assigned(FOnCheck) then
    Exit(TAefosMCPGuardResult.Allow);

  LCarrier := TStateGuardCarrier.Create;
  try
    LCarrier.Sender := FSender;
    LCarrier.ToolName := AToolName;
    LCarrier.Params := AParams;
    LCarrier.Context := AContext;
    LCarrier.OnCheck := FOnCheck;

    if FMarshalToMainThread and Assigned(AContext) then
      AContext.MarshalToMainThread(LCarrier.InvokeOnMainThread)
    else
      LCarrier.InvokeOnMainThread;

    if LCarrier.HasError then
      Exit(TAefosMCPGuardResult.Deny('guard-error', LCarrier.ErrorMsg,
        FDefaultRecoveryHint, FDefaultSuggestedTool));

    Result := LCarrier.ResultVal;
    if not Result.Allowed then
    begin
      if Result.ReasonCode = '' then
        Result.ReasonCode := 'wrong-state';
      if Result.RecoveryHint = '' then
        Result.RecoveryHint := FDefaultRecoveryHint;
      if Result.SuggestedTool = '' then
        Result.SuggestedTool := FDefaultSuggestedTool;
    end;
  finally
    LCarrier.Free;
  end;
end;

{ TAefosMCPRateLimitGuard }

constructor TAefosMCPRateLimitGuard.Create(const AName, ATargetTool: string;
  AMaxCalls, AWindowSeconds: Integer; const AInstruction,
  ARecoveryHint: string);
begin
  inherited Create;
  FLock := SyncObjs.TCriticalSection.Create;
  FCallTimes := TObjectDictionary<string, TList<UInt64>>.Create([doOwnsValues]);
  FName := AName;
  if ATargetTool <> '' then
    FTargetTool := ATargetTool
  else
    FTargetTool := '*';
  if AMaxCalls > 0 then
    FMaxCalls := AMaxCalls
  else
    FMaxCalls := 1;
  if AWindowSeconds > 0 then
    FWindowSeconds := AWindowSeconds
  else
    FWindowSeconds := 60;
  FInstruction := AInstruction;
  FRecoveryHint := ARecoveryHint;
end;

destructor TAefosMCPRateLimitGuard.Destroy;
begin
  FreeAndNil(FCallTimes);
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TAefosMCPRateLimitGuard.Reset;
begin
  FLock.Enter;
  try
    FCallTimes.Clear;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPRateLimitGuard.GetName: string;
begin
  Result := FName;
end;

function TAefosMCPRateLimitGuard.GetTargetTool: string;
begin
  Result := FTargetTool;
end;

function TAefosMCPRateLimitGuard.GetInstruction: string;
begin
  if Trim(FInstruction) <> '' then
    Result := FInstruction
  else
    Result := Format('RATE LIMIT: Max %d calls per %d seconds.',
      [FMaxCalls, FWindowSeconds]);
end;

function TAefosMCPRateLimitGuard.Check(const AToolName: string;
  const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext): TAefosMCPGuardResult;
var
  LKey: string;
  LList: TList<UInt64>;
  LNow: UInt64;
  LWindowMs: UInt64;
  LIdx: Integer;
  LHint: string;
begin
  // Rate limit is intentionally server-wide: a per-session limit can be bypassed by omitting the session header.
  LKey := LowerCase(Trim(AToolName));
  LNow := GetTickCount64;
  LWindowMs := UInt64(FWindowSeconds) * 1000;

  FLock.Enter;
  try
    if not FCallTimes.TryGetValue(LKey, LList) then
    begin
      LList := TList<UInt64>.Create;
      FCallTimes.Add(LKey, LList);
    end;

    for LIdx := LList.Count - 1 downto 0 do
    begin
      if (LNow >= LList[LIdx]) and ((LNow - LList[LIdx]) >= LWindowMs) then
        LList.Delete(LIdx);
    end;

    if LList.Count >= FMaxCalls then
    begin
      LHint := Trim(FRecoveryHint);
      if LHint = '' then
        LHint := 'Wait before retrying this tool.';
      Exit(TAefosMCPGuardResult.Deny(
        'rate-limited',
        Format('Rate limit exceeded for "%s": max %d calls in %ds.',
          [AToolName, FMaxCalls, FWindowSeconds]),
        LHint,
        ''));
    end;

    LList.Add(LNow);
  finally
    FLock.Leave;
  end;

  Result := TAefosMCPGuardResult.Allow;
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

{ TAefosMCPGuardItem }

constructor TAefosMCPGuardItem.Create(Collection: TCollection);
begin
  inherited Create(Collection);
  FTargetTool := '*';
  FGuardKind := mgkCustom;
  FMaxAgeSeconds := 0;
  FMaxCalls := 10;
  FWindowSeconds := 60;
  FEnabled := True;
end;

procedure TAefosMCPGuardItem.Assign(Source: TPersistent);
var
  LSrc: TAefosMCPGuardItem;
begin
  if Source is TAefosMCPGuardItem then
  begin
    LSrc := TAefosMCPGuardItem(Source);
    FName := LSrc.Name;
    FTargetTool := LSrc.TargetTool;
    FGuardKind := LSrc.GuardKind;
    FRequiredPriorTool := LSrc.RequiredPriorTool;
    FMaxAgeSeconds := LSrc.MaxAgeSeconds;
    FMaxCalls := LSrc.MaxCalls;
    FWindowSeconds := LSrc.WindowSeconds;
    FInstruction := LSrc.Instruction;
    FRecoveryHint := LSrc.RecoveryHint;
    FSuggestedTool := LSrc.SuggestedTool;
    FEnabled := LSrc.Enabled;
    FOnCheck := LSrc.OnCheck;
    Changed(False);
  end
  else
    inherited Assign(Source);
end;

{$IFDEF FPC}
function TAefosMCPGuardItem.GetDisplayName: AnsiString;
{$ELSE}
function TAefosMCPGuardItem.GetDisplayName: string;
{$ENDIF}
begin
  if FName <> '' then
    Result := FName
  else
    Result := inherited GetDisplayName;
end;

procedure TAefosMCPGuardItem.SetName(const AValue: string);
begin
  if FName <> AValue then
  begin
    FName := AValue;
    Changed(False);
  end;
end;

procedure TAefosMCPGuardItem.SetTargetTool(const AValue: string);
begin
  if FTargetTool <> AValue then
  begin
    FTargetTool := AValue;
    Changed(False);
  end;
end;

procedure TAefosMCPGuardItem.SetGuardKind(AValue: TAefosMCPGuardKind);
begin
  if FGuardKind <> AValue then
  begin
    FGuardKind := AValue;
    Changed(False);
  end;
end;

procedure TAefosMCPGuardItem.SetRequiredPriorTool(const AValue: string);
begin
  if FRequiredPriorTool <> AValue then
  begin
    FRequiredPriorTool := AValue;
    Changed(False);
  end;
end;

procedure TAefosMCPGuardItem.SetMaxAgeSeconds(AValue: Integer);
begin
  if FMaxAgeSeconds <> AValue then
  begin
    FMaxAgeSeconds := AValue;
    Changed(False);
  end;
end;

procedure TAefosMCPGuardItem.SetMaxCalls(AValue: Integer);
begin
  if FMaxCalls <> AValue then
  begin
    FMaxCalls := AValue;
    Changed(False);
  end;
end;

procedure TAefosMCPGuardItem.SetWindowSeconds(AValue: Integer);
begin
  if FWindowSeconds <> AValue then
  begin
    FWindowSeconds := AValue;
    Changed(False);
  end;
end;

procedure TAefosMCPGuardItem.SetInstruction(const AValue: string);
begin
  if FInstruction <> AValue then
  begin
    FInstruction := AValue;
    Changed(False);
  end;
end;

procedure TAefosMCPGuardItem.SetEnabled(AValue: Boolean);
begin
  if FEnabled <> AValue then
  begin
    FEnabled := AValue;
    Changed(False);
  end;
end;

{ TAefosMCPGuardCollection }

constructor TAefosMCPGuardCollection.Create(AOwner: TAefosMCPGuardSet);
begin
  inherited Create(AOwner, TAefosMCPGuardItem);
end;

function TAefosMCPGuardCollection.Add: TAefosMCPGuardItem;
begin
  Result := TAefosMCPGuardItem(inherited Add);
end;

function TAefosMCPGuardCollection.FindByName(const AName: string): TAefosMCPGuardItem;
var
  LIdx: Integer;
begin
  Result := nil;
  for LIdx := 0 to Count - 1 do
  begin
    if SameText(Items[LIdx].Name, AName) then
      Exit(Items[LIdx]);
  end;
end;

function TAefosMCPGuardCollection.GetItem(Index: Integer): TAefosMCPGuardItem;
begin
  Result := TAefosMCPGuardItem(inherited GetItem(Index));
end;

procedure TAefosMCPGuardCollection.SetItem(Index: Integer;
  const AValue: TAefosMCPGuardItem);
begin
  inherited SetItem(Index, AValue);
end;

procedure TAefosMCPGuardCollection.Update(Item: TCollectionItem);
var
  LOwner: TPersistent;
begin
  inherited Update(Item);
  LOwner := GetOwner;
  if LOwner is TAefosMCPGuardSet then
    TAefosMCPGuardSet(LOwner).SyncGuards;
end;

{ TAefosMCPGuardSet }

constructor TAefosMCPGuardSet.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FGuards := TAefosMCPGuardCollection.Create(Self);
  FRegisteredNames := TList<string>.Create;
end;

destructor TAefosMCPGuardSet.Destroy;
begin
  UnregisterAll;
  if Assigned(FServer) then
  begin
    FServer.RemoveFreeNotification(Self);
    FServer := nil;
  end;
  FreeAndNil(FGuards);
  FreeAndNil(FRegisteredNames);
  inherited Destroy;
end;

procedure TAefosMCPGuardSet.Loaded;
begin
  inherited Loaded;
  SyncGuards;
end;

procedure TAefosMCPGuardSet.Notification(AComponent: TComponent;
  Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FServer) then
  begin
    if Assigned(FRegisteredNames) then
      FRegisteredNames.Clear;
    FServer := nil;
  end;
end;

procedure TAefosMCPGuardSet.SetServer(const AValue: TAefosMCPServer);
begin
  if FServer = AValue then
    Exit;
  UnregisterAll;
  if Assigned(FServer) then
    FServer.RemoveFreeNotification(Self);
  FServer := AValue;
  if Assigned(FServer) then
    FServer.FreeNotification(Self);
  SyncGuards;
end;

procedure TAefosMCPGuardSet.SetGuards(const AValue: TAefosMCPGuardCollection);
begin
  FGuards.Assign(AValue);
  SyncGuards;
end;

procedure TAefosMCPGuardSet.UnregisterAll;
var
  LIdx: Integer;
begin
  if not Assigned(FRegisteredNames) then
    Exit;
  if Assigned(FServer) then
  begin
    for LIdx := 0 to FRegisteredNames.Count - 1 do
      FServer.RemoveGuard(FRegisteredNames[LIdx]);
  end;
  FRegisteredNames.Clear;
end;

procedure TAefosMCPGuardSet.SyncGuards;
var
  LIdx: Integer;
  LItem: TAefosMCPGuardItem;
  LName: string;
  LGuard: IAefosMCPToolGuard;
begin
  if csLoading in ComponentState then
    Exit;
  if csDesigning in ComponentState then
    Exit;
  if not Assigned(FServer) then
    Exit;

  UnregisterAll;
  for LIdx := 0 to FGuards.Count - 1 do
  begin
    LItem := FGuards[LIdx];
    if not LItem.Enabled then
      Continue;

    LName := Trim(LItem.Name);
    if LName = '' then
      LName := 'guard_' + IntToStr(LIdx);

    case LItem.GuardKind of
      mgkRequirePriorTool:
        LGuard := TAefosMCPRequirePriorToolGuard.Create(
          LName,
          LItem.TargetTool,
          LItem.RequiredPriorTool,
          FServer.Engine.HasToolBeenExecutedByCaller,
          LItem.MaxAgeSeconds,
          LItem.Instruction,
          LItem.RecoveryHint);
      mgkRateLimit:
        LGuard := TAefosMCPRateLimitGuard.Create(
          LName,
          LItem.TargetTool,
          LItem.MaxCalls,
          LItem.WindowSeconds,
          LItem.Instruction,
          LItem.RecoveryHint);
    else
      LGuard := TAefosMCPStateGuard.Create(
        Self,
        LName,
        LItem.TargetTool,
        LItem.Instruction,
        LItem.OnCheck,
        LItem.RecoveryHint,
        LItem.SuggestedTool,
        FServer.MarshalToMainThread);
    end;

    FServer.AddGuard(LGuard);
    FRegisteredNames.Add(LName);
  end;
end;

end.
