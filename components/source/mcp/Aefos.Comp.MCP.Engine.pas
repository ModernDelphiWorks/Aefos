unit Aefos.Comp.MCP.Engine;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  SyncObjs,
  Generics.Collections,
  DateUtils,
  {$IFDEF FPC}
  Windows,
  {$ELSE}
  Winapi.Windows,
  {$ENDIF}
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Metrics;

type
  TAefosMCPMarshalCallback = procedure(const AProc: TAefosMCPMainThreadProc) of object;

  TAefosMCPToolCacheEntry = record
    Key: string;
    ToolName: string;
    ResultJson: string;
    CreatedTick: UInt64;
    TtlMs: UInt64;
  end;

  TAefosMCPEngine = class
  private
    FLock: SyncObjs.TCriticalSection;
    FTools: TDictionary<string, IAefosMCPTool>;
    FToolOrder: TList<string>;
    FResources: TDictionary<string, IAefosMCPResource>;
    FResourceOrder: TList<string>;
    FResourceTemplates: TDictionary<string, IAefosMCPResourceTemplate>;
    FResourceTemplateOrder: TList<string>;
    FPrompts: TDictionary<string, IAefosMCPPrompt>;
    FPromptOrder: TList<string>;
    FServerName: string;
    FServerVersion: string;
    FInstructions: string;
    FCacheTtlMs: Integer;
    FCachePublic: Boolean;
    FAuthorizer: IAefosMCPAuthorizer;
    FAuditSink: IAefosMCPAuditSink;
    FOnMarshalToMainThread: TAefosMCPMarshalCallback;
    FGuards: TList<IAefosMCPToolGuard>;
    FPermissionGuard: IAefosMCPToolGuard;
    FExecutedTools: TDictionary<string, UInt64>;
    FExecutedToolsByCaller: TDictionary<string, UInt64>;
    FToolRiskLevels: TDictionary<string, TAefosMCPRiskLevel>;
    FToolCacheLock: SyncObjs.TCriticalSection;
    FToolCache: TDictionary<string, TAefosMCPToolCacheEntry>;
    FToolCacheOrder: TList<string>;
    FToolCacheMaxEntries: Integer;
    FMetrics: TAefosMCPMetrics;
    FMetricsEnabled: Boolean;
  private const
    CMaxCallerHistory = 4096;
  private
    function GetServerName: string;
    procedure SetServerName(const AValue: string);
    function GetServerVersion: string;
    procedure SetServerVersion(const AValue: string);
    function GetInstructions: string;
    procedure SetInstructions(const AValue: string);
    function GetCacheTtlMs: Integer;
    procedure SetCacheTtlMs(AValue: Integer);
    function GetCachePublic: Boolean;
    procedure SetCachePublic(AValue: Boolean);
    function GetToolCacheMaxEntries: Integer;
    procedure SetToolCacheMaxEntries(AValue: Integer);
    function GetMetricsEnabled: Boolean;
    procedure SetMetricsEnabled(AValue: Boolean);
    function ElapsedMs(AStartTick: UInt64): Int64;
    function CanonicalizeJsonValue(const AValue: TJSONValue): TJSONValue;
    function CanonicalizeJsonObject(const AObj: TJSONObject): string;
    function BuildToolCacheKey(const AToolName: string; const AArgs: TJSONObject;
      const APrincipal: string): string;
    function TryGetCachedToolResult(const AKey: string; out AResultJson: string): Boolean;
    procedure StoreCachedToolResult(const AKey, AToolName, AResultJson: string;
      ATtlSeconds: Integer);
    function GetAuthorizer: IAefosMCPAuthorizer;
    procedure SetAuthorizer(const AValue: IAefosMCPAuthorizer);
    function GetAuditSink: IAefosMCPAuditSink;
    procedure SetAuditSink(const AValue: IAefosMCPAuditSink);
    function GetOnMarshalToMainThread: TAefosMCPMarshalCallback;
    procedure SetOnMarshalToMainThread(const AValue: TAefosMCPMarshalCallback);
    function GetPermissionGuard: IAefosMCPToolGuard;
    procedure SetPermissionGuard(const AValue: IAefosMCPToolGuard);
    function GuardMatchesTool(const AGuard: IAefosMCPToolGuard; const AToolName: string): Boolean;
    function BuildToolCallerKey(const AToolName: string; const AContext: IAefosMCPToolContext): string;
    function HasExecutedEntry(ADict: TDictionary<string, UInt64>; const AKey: string;
      AMaxAgeSeconds: Integer): Boolean;
    procedure AddBoundedCallerHistory(const AKey: string; ANowTick: UInt64);
    function UtcNow: TDateTime;
    function CloneJsonId(const AIdValue: TJSONValue): TJSONValue;
    function BuildCapabilitiesJson: TJSONObject;
    function HasAnyScopedItemLocked: Boolean;
    function ItemAllowedByScopes(const AItem: IInterface; const AHeldScopes: string): Boolean;
    procedure AttachResourceUiMeta(const ATarget: TJSONObject; const ASource: IInterface);
    function BuildResultResponse(const AIdValue: TJSONValue; const AResult: TJSONObject;
      AIsModern: Boolean = False; ACacheable: Boolean = False): string;
    function BuildErrorResponse(const AIdValue: TJSONValue; ACode: Integer;
      const AMessage: string; const AData: TJSONObject = nil): string;
    function BuildErrorResponseEx(const AIdValue: TJSONValue; ACode: Integer;
      const AMessage: string; const AData: TJSONObject; AIsModern: Boolean;
      out AFinalCode: Integer): string;
    function BuildToolContext(const ARequest: TAefosMCPRequestContext;
      const AParams: TJSONObject = nil): IAefosMCPToolContext;
    procedure RecordAudit(const ASink: IAefosMCPAuditSink; const AToolName: string;
      const AContext: IAefosMCPToolContext; const AArgsJson: string;
      ASuccess: Boolean; const AErrorMessage: string; AStartTick: UInt64);
    function TryGetDeclaredRiskLevel(const AToolName: string; out ARiskLevel: TAefosMCPRiskLevel): Boolean;
    function BuildContentItemJson(const AItem: TAefosMCPContentItem): TJSONObject;
    function BuildContentArray(const AResult: TAefosMCPToolResult): TJSONArray;
    function ExtractErrorAuditMessage(const AResult: TAefosMCPToolResult): string;
    function JsonTypeMatches(const AExpectedType: string; const AValue: TJSONValue): Boolean;
    function ValidateEnumMatch(const AValue: TJSONValue; const AEnumArr: TJSONArray;
      const AFieldLabel, APath: string; out AErrorMsg: string): Boolean;
    function ValidateValueAgainstSchema(const AValue: TJSONValue; const ASchema: TJSONObject;
      const AFieldLabel, APath: string; ADepth: Integer; out AErrorMsg: string): Boolean;
    function ValidateObjectAtPath(const AObj, ASchema: TJSONObject;
      const AFieldLabel, ABasePath: string; ADepth: Integer; out AErrorMsg: string): Boolean;
    function ValidateObjectAgainstSchema(const AObj, ASchema: TJSONObject;
      const AFieldLabel: string; out AErrorMsg: string): Boolean;
    function ValidateArguments(const AArgs: TJSONObject; const ASchema: TJSONObject;
      out AErrorMsg: string): Boolean;
    function HandleInitialize(const AIdValue: TJSONValue; const AParams: TJSONObject): string;
    function HandleServerDiscover(const AIdValue: TJSONValue): string;
    function HandlePing(const AIdValue: TJSONValue): string;
    function HandleToolsList(const AIdValue: TJSONValue;
      const ARequest: TAefosMCPRequestContext; AIsModern: Boolean = False): string;
    function HandleToolsCall(const AIdValue: TJSONValue; const AParams: TJSONObject;
      const ARequest: TAefosMCPRequestContext; AIsModern: Boolean;
      out AErrorCode: Integer): string;
    function HandleResourcesList(const AIdValue: TJSONValue;
      const ARequest: TAefosMCPRequestContext; AIsModern: Boolean = False): string;
    function HandleResourcesTemplatesList(const AIdValue: TJSONValue;
      const ARequest: TAefosMCPRequestContext; AIsModern: Boolean = False): string;
    function HandleResourcesRead(const AIdValue: TJSONValue; const AParams: TJSONObject;
      const ARequest: TAefosMCPRequestContext; AIsModern: Boolean;
      out AErrorCode: Integer): string;
    function HandlePromptsList(const AIdValue: TJSONValue;
      const ARequest: TAefosMCPRequestContext; AIsModern: Boolean = False): string;
    function HandlePromptsGet(const AIdValue: TJSONValue; const AParams: TJSONObject;
      const ARequest: TAefosMCPRequestContext; AIsModern: Boolean;
      out AErrorCode: Integer): string;
  public
    constructor Create(const AServerName: string = 'Aefos-ERP-MCP';
      const AServerVersion: string = '1.0.0');
    destructor Destroy; override;
    procedure RegisterTool(const ATool: IAefosMCPTool);
    procedure UnregisterTool(const AName: string);
    function HasTool(const AName: string): Boolean;
    function GetRegisteredTools: TList<IAefosMCPTool>;
    procedure RegisterResource(const AResource: IAefosMCPResource);
    procedure UnregisterResource(const AUri: string);
    function HasResource(const AUri: string): Boolean;
    procedure RegisterResourceTemplate(const ATemplate: IAefosMCPResourceTemplate);
    procedure UnregisterResourceTemplate(const AUriTemplate: string);
    function HasResourceTemplate(const AUriTemplate: string): Boolean;
    procedure RegisterPrompt(const APrompt: IAefosMCPPrompt);
    procedure UnregisterPrompt(const AName: string);
    function HasPrompt(const AName: string): Boolean;
    procedure AddGuard(const AGuard: IAefosMCPToolGuard);
    procedure RemoveGuard(const AName: string);
    procedure ClearGuards;
    function GuardCount: Integer;
    function HasToolBeenExecuted(const AToolName: string; AMaxAgeSeconds: Integer = 0): Boolean;
    function HasToolBeenExecutedByCaller(const AToolName: string; AMaxAgeSeconds: Integer;
      const AContext: IAefosMCPToolContext): Boolean;
    procedure ResetExecutionHistory;
    procedure SetToolRiskLevel(const AToolName: string; ARiskLevel: TAefosMCPRiskLevel);
    function GetToolRiskLevel(const AToolName: string): TAefosMCPRiskLevel;
    procedure ClearToolCache;
    procedure InvalidateToolCache(const AToolName: string);
    function ProcessFrameStatus(const AFrame: string; const ARequest: TAefosMCPRequestContext;
      out AHttpStatus: Integer): string;
    function ProcessFrame(const AFrame: string; const ARequest: TAefosMCPRequestContext): string;
    property ServerName: string read GetServerName write SetServerName;
    property ServerVersion: string read GetServerVersion write SetServerVersion;
    property Instructions: string read GetInstructions write SetInstructions;
    property CacheTtlMs: Integer read GetCacheTtlMs write SetCacheTtlMs;
    property CachePublic: Boolean read GetCachePublic write SetCachePublic;
    property ToolCacheMaxEntries: Integer read GetToolCacheMaxEntries write SetToolCacheMaxEntries;
    property Authorizer: IAefosMCPAuthorizer read GetAuthorizer write SetAuthorizer;
    property AuditSink: IAefosMCPAuditSink read GetAuditSink write SetAuditSink;
    property PermissionGuard: IAefosMCPToolGuard read GetPermissionGuard write SetPermissionGuard;
    property OnMarshalToMainThread: TAefosMCPMarshalCallback read GetOnMarshalToMainThread write SetOnMarshalToMainThread;
    property MetricsEnabled: Boolean read GetMetricsEnabled write SetMetricsEnabled;
    property Metrics: TAefosMCPMetrics read FMetrics;
  end;

implementation

{$IF not Declared(GetTickCount64)}
function GetTickCount64: UInt64; stdcall; external 'kernel32.dll' name 'GetTickCount64';
{$IFEND}

type
  TAefosMCPToolContextImpl = TAefosMCPToolContext;

{ TAefosMCPEngine }

constructor TAefosMCPEngine.Create(const AServerName: string;
  const AServerVersion: string);
begin
  inherited Create;
  FLock := SyncObjs.TCriticalSection.Create;
  FTools := TDictionary<string, IAefosMCPTool>.Create;
  FToolOrder := TList<string>.Create;
  FResources := TDictionary<string, IAefosMCPResource>.Create;
  FResourceOrder := TList<string>.Create;
  FResourceTemplates := TDictionary<string, IAefosMCPResourceTemplate>.Create;
  FResourceTemplateOrder := TList<string>.Create;
  FPrompts := TDictionary<string, IAefosMCPPrompt>.Create;
  FPromptOrder := TList<string>.Create;
  FGuards := TList<IAefosMCPToolGuard>.Create;
  FExecutedTools := TDictionary<string, UInt64>.Create;
  FExecutedToolsByCaller := TDictionary<string, UInt64>.Create;
  FToolRiskLevels := TDictionary<string, TAefosMCPRiskLevel>.Create;
  FToolCacheLock := SyncObjs.TCriticalSection.Create;
  FToolCache := TDictionary<string, TAefosMCPToolCacheEntry>.Create;
  FToolCacheOrder := TList<string>.Create;
  FToolCacheMaxEntries := 1000;
  FMetrics := TAefosMCPMetrics.Create;
  FMetricsEnabled := False;
  FServerName := AServerName;
  FServerVersion := AServerVersion;
  FInstructions := '';
  FCacheTtlMs := 0;
  FCachePublic := False;
end;

destructor TAefosMCPEngine.Destroy;
begin
  FLock.Enter;
  try
    FTools.Clear;
    FToolOrder.Clear;
    FResources.Clear;
    FResourceOrder.Clear;
    FResourceTemplates.Clear;
    FResourceTemplateOrder.Clear;
    FPrompts.Clear;
    FPromptOrder.Clear;
    FGuards.Clear;
    FExecutedTools.Clear;
    FExecutedToolsByCaller.Clear;
    FToolRiskLevels.Clear;
    FPermissionGuard := nil;
    FAuthorizer := nil;
    FAuditSink := nil;
    FOnMarshalToMainThread := nil;
  finally
    FLock.Leave;
  end;
  FToolCacheLock.Enter;
  try
    FToolCache.Clear;
    FToolCacheOrder.Clear;
  finally
    FToolCacheLock.Leave;
  end;
  FreeAndNil(FToolCacheOrder);
  FreeAndNil(FToolCache);
  FreeAndNil(FToolCacheLock);
  FreeAndNil(FToolRiskLevels);
  FreeAndNil(FExecutedToolsByCaller);
  FreeAndNil(FExecutedTools);
  FreeAndNil(FGuards);
  FreeAndNil(FToolOrder);
  FreeAndNil(FTools);
  FreeAndNil(FPromptOrder);
  FreeAndNil(FPrompts);
  FreeAndNil(FResourceTemplateOrder);
  FreeAndNil(FResourceTemplates);
  FreeAndNil(FResourceOrder);
  FreeAndNil(FResources);
  FreeAndNil(FMetrics);
  FreeAndNil(FLock);
  inherited Destroy;
end;

function TAefosMCPEngine.GetServerName: string;
begin
  FLock.Enter;
  try
    Result := FServerName;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.SetServerName(const AValue: string);
begin
  FLock.Enter;
  try
    FServerName := AValue;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.GetServerVersion: string;
begin
  FLock.Enter;
  try
    Result := FServerVersion;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.SetServerVersion(const AValue: string);
begin
  FLock.Enter;
  try
    FServerVersion := AValue;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.GetInstructions: string;
begin
  FLock.Enter;
  try
    Result := FInstructions;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.SetInstructions(const AValue: string);
begin
  FLock.Enter;
  try
    FInstructions := AValue;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.GetCacheTtlMs: Integer;
begin
  FLock.Enter;
  try
    Result := FCacheTtlMs;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.SetCacheTtlMs(AValue: Integer);
begin
  FLock.Enter;
  try
    FCacheTtlMs := AValue;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.GetCachePublic: Boolean;
begin
  FLock.Enter;
  try
    Result := FCachePublic;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.SetCachePublic(AValue: Boolean);
begin
  FLock.Enter;
  try
    FCachePublic := AValue;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.GetToolCacheMaxEntries: Integer;
begin
  FToolCacheLock.Enter;
  try
    Result := FToolCacheMaxEntries;
  finally
    FToolCacheLock.Leave;
  end;
end;

function TAefosMCPEngine.GetMetricsEnabled: Boolean;
begin
  FLock.Enter;
  try
    Result := FMetricsEnabled;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.SetMetricsEnabled(AValue: Boolean);
begin
  FLock.Enter;
  try
    FMetricsEnabled := AValue;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.ElapsedMs(AStartTick: UInt64): Int64;
var
  LEndTick: UInt64;
begin
  LEndTick := GetTickCount64;
  if LEndTick >= AStartTick then
    Result := Int64(LEndTick - AStartTick)
  else
    Result := 0;
end;

procedure TAefosMCPEngine.SetToolCacheMaxEntries(AValue: Integer);
var
  LOldestKey: string;
begin
  if AValue < 0 then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
      'ToolCacheMaxEntries cannot be negative');
  FToolCacheLock.Enter;
  try
    FToolCacheMaxEntries := AValue;
    if FToolCacheMaxEntries = 0 then
    begin
      FToolCache.Clear;
      FToolCacheOrder.Clear;
    end
    else
    begin
      while (FToolCache.Count > FToolCacheMaxEntries) and (FToolCacheOrder.Count > 0) do
      begin
        LOldestKey := FToolCacheOrder[0];
        FToolCacheOrder.Delete(0);
        FToolCache.Remove(LOldestKey);
      end;
    end;
  finally
    FToolCacheLock.Leave;
  end;
end;

function TAefosMCPEngine.CanonicalizeJsonValue(const AValue: TJSONValue): TJSONValue;
var
  LSrcObj: TJSONObject;
  LDstObj: TJSONObject;
  LPair: TJSONPair;
  LPairs: array of TJSONPair;
  LCount: Integer;
  LIdx: Integer;
  LJ: Integer;
  LTemp: TJSONPair;
  LSrcArr: TJSONArray;
  LDstArr: TJSONArray;
begin
  if not Assigned(AValue) then
    Exit(TJSONNull.Create);

  if AValue is TJSONObject then
  begin
    LSrcObj := TJSONObject(AValue);
    LCount := LSrcObj.Count;
    SetLength(LPairs, LCount);
    LIdx := 0;
    for LPair in LSrcObj do
    begin
      if LIdx < LCount then
      begin
        LPairs[LIdx] := LPair;
        Inc(LIdx);
      end;
    end;
    LCount := LIdx;
    for LIdx := 1 to LCount - 1 do
    begin
      LTemp := LPairs[LIdx];
      LJ := LIdx - 1;
      while (LJ >= 0) and (CompareStr(LPairs[LJ].JsonString.Value, LTemp.JsonString.Value) > 0) do
      begin
        LPairs[LJ + 1] := LPairs[LJ];
        Dec(LJ);
      end;
      LPairs[LJ + 1] := LTemp;
    end;
    LDstObj := TJSONObject.Create;
    try
      for LIdx := 0 to LCount - 1 do
        LDstObj.AddPair(LPairs[LIdx].JsonString.Value,
          CanonicalizeJsonValue(LPairs[LIdx].JsonValue));
    except
      LDstObj.Free;
      raise;
    end;
    Result := LDstObj;
  end
  else if AValue is TJSONArray then
  begin
    LSrcArr := TJSONArray(AValue);
    LDstArr := TJSONArray.Create;
    try
      for LIdx := 0 to LSrcArr.Count - 1 do
        LDstArr.AddElement(CanonicalizeJsonValue(LSrcArr.Items[LIdx]));
    except
      LDstArr.Free;
      raise;
    end;
    Result := LDstArr;
  end
  else
    Result := TJSONValue(AValue.Clone);
end;

function TAefosMCPEngine.CanonicalizeJsonObject(const AObj: TJSONObject): string;
var
  LCanon: TJSONValue;
begin
  if not Assigned(AObj) then
    Exit('{}');
  LCanon := CanonicalizeJsonValue(AObj);
  try
    Result := LCanon.ToJSON;
  finally
    LCanon.Free;
  end;
end;

function TAefosMCPEngine.BuildToolCacheKey(const AToolName: string;
  const AArgs: TJSONObject; const APrincipal: string): string;
var
  LTool: string;
  LCanonArgs: string;
begin
  LTool := Trim(AToolName);
  LCanonArgs := CanonicalizeJsonObject(AArgs);
  Result := IntToStr(Length(LTool)) + ':' + LTool + '|' +
    IntToStr(Length(APrincipal)) + ':' + APrincipal + '|' + LCanonArgs;
end;

function TAefosMCPEngine.TryGetCachedToolResult(const AKey: string;
  out AResultJson: string): Boolean;
var
  LEntry: TAefosMCPToolCacheEntry;
  LNowTick: UInt64;
  LIdx: Integer;
begin
  Result := False;
  AResultJson := '';
  FToolCacheLock.Enter;
  try
    if FToolCacheMaxEntries <= 0 then
      Exit(False);
    if not FToolCache.TryGetValue(AKey, LEntry) then
      Exit(False);
    LNowTick := GetTickCount64;
    if (LNowTick >= LEntry.CreatedTick) and ((LNowTick - LEntry.CreatedTick) >= LEntry.TtlMs) then
    begin
      FToolCache.Remove(AKey);
      LIdx := FToolCacheOrder.IndexOf(AKey);
      if LIdx >= 0 then
        FToolCacheOrder.Delete(LIdx);
      Exit(False);
    end;
    AResultJson := LEntry.ResultJson;
    Result := True;
  finally
    FToolCacheLock.Leave;
  end;
end;

procedure TAefosMCPEngine.StoreCachedToolResult(const AKey, AToolName,
  AResultJson: string; ATtlSeconds: Integer);
var
  LEntry: TAefosMCPToolCacheEntry;
  LIdx: Integer;
  LOldestKey: string;
begin
  if (ATtlSeconds <= 0) or (AKey = '') then
    Exit;
  LEntry.Key := AKey;
  LEntry.ToolName := Trim(AToolName);
  LEntry.ResultJson := AResultJson;
  LEntry.CreatedTick := GetTickCount64;
  LEntry.TtlMs := UInt64(ATtlSeconds) * 1000;

  FToolCacheLock.Enter;
  try
    if FToolCacheMaxEntries <= 0 then
      Exit;
    if FToolCache.ContainsKey(AKey) then
    begin
      LIdx := FToolCacheOrder.IndexOf(AKey);
      if LIdx >= 0 then
        FToolCacheOrder.Delete(LIdx);
    end
    else
    begin
      while (FToolCache.Count >= FToolCacheMaxEntries) and (FToolCacheOrder.Count > 0) do
      begin
        LOldestKey := FToolCacheOrder[0];
        FToolCacheOrder.Delete(0);
        FToolCache.Remove(LOldestKey);
      end;
    end;
    FToolCacheOrder.Add(AKey);
    FToolCache.AddOrSetValue(AKey, LEntry);
  finally
    FToolCacheLock.Leave;
  end;
end;

procedure TAefosMCPEngine.ClearToolCache;
begin
  FToolCacheLock.Enter;
  try
    FToolCache.Clear;
    FToolCacheOrder.Clear;
  finally
    FToolCacheLock.Leave;
  end;
end;

procedure TAefosMCPEngine.InvalidateToolCache(const AToolName: string);
var
  LTarget: string;
  LIdx: Integer;
  LKey: string;
  LEntry: TAefosMCPToolCacheEntry;
begin
  LTarget := Trim(AToolName);
  if LTarget = '' then
    Exit;
  FToolCacheLock.Enter;
  try
    for LIdx := FToolCacheOrder.Count - 1 downto 0 do
    begin
      LKey := FToolCacheOrder[LIdx];
      if FToolCache.TryGetValue(LKey, LEntry) and SameText(LEntry.ToolName, LTarget) then
      begin
        FToolCache.Remove(LKey);
        FToolCacheOrder.Delete(LIdx);
      end;
    end;
  finally
    FToolCacheLock.Leave;
  end;
end;

function TAefosMCPEngine.GetAuthorizer: IAefosMCPAuthorizer;
begin
  FLock.Enter;
  try
    Result := FAuthorizer;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.SetAuthorizer(const AValue: IAefosMCPAuthorizer);
begin
  FLock.Enter;
  try
    FAuthorizer := AValue;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.GetAuditSink: IAefosMCPAuditSink;
begin
  FLock.Enter;
  try
    Result := FAuditSink;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.SetAuditSink(const AValue: IAefosMCPAuditSink);
begin
  FLock.Enter;
  try
    FAuditSink := AValue;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.GetOnMarshalToMainThread: TAefosMCPMarshalCallback;
begin
  FLock.Enter;
  try
    Result := FOnMarshalToMainThread;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.SetOnMarshalToMainThread(const AValue: TAefosMCPMarshalCallback);
begin
  FLock.Enter;
  try
    FOnMarshalToMainThread := AValue;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.RegisterTool(const ATool: IAefosMCPTool);
var
  LName: string;
begin
  if not Assigned(ATool) then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INTERNAL, 'Cannot register nil tool');
  LName := Trim(ATool.GetName);
  if LName = '' then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS, 'Tool name cannot be empty');

  FLock.Enter;
  try
    if not FTools.ContainsKey(LName) then
      FToolOrder.Add(LName);
    FTools.AddOrSetValue(LName, ATool);
  finally
    FLock.Leave;
  end;
  InvalidateToolCache(LName);
end;

procedure TAefosMCPEngine.UnregisterTool(const AName: string);
var
  LIdx: Integer;
begin
  FLock.Enter;
  try
    if FTools.ContainsKey(AName) then
      FTools.Remove(AName);
    for LIdx := FToolOrder.Count - 1 downto 0 do
      if FToolOrder[LIdx] = AName then
        FToolOrder.Delete(LIdx);
  finally
    FLock.Leave;
  end;
  InvalidateToolCache(AName);
end;

function TAefosMCPEngine.HasTool(const AName: string): Boolean;
begin
  FLock.Enter;
  try
    Result := FTools.ContainsKey(AName);
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.GetRegisteredTools: TList<IAefosMCPTool>;
var
  LIdx: Integer;
  LTool: IAefosMCPTool;
begin
  Result := TList<IAefosMCPTool>.Create;
  FLock.Enter;
  try
    for LIdx := 0 to FToolOrder.Count - 1 do
    begin
      if FTools.TryGetValue(FToolOrder[LIdx], LTool) then
        Result.Add(LTool);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.RegisterResource(const AResource: IAefosMCPResource);
var
  LUri: string;
begin
  if not Assigned(AResource) then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INTERNAL, 'Cannot register nil resource');
  LUri := Trim(AResource.GetUri);
  if LUri = '' then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS, 'Resource URI cannot be empty');

  FLock.Enter;
  try
    if not FResources.ContainsKey(LUri) then
      FResourceOrder.Add(LUri);
    FResources.AddOrSetValue(LUri, AResource);
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.UnregisterResource(const AUri: string);
var
  LIdx: Integer;
begin
  FLock.Enter;
  try
    if FResources.ContainsKey(AUri) then
      FResources.Remove(AUri);
    for LIdx := FResourceOrder.Count - 1 downto 0 do
      if FResourceOrder[LIdx] = AUri then
        FResourceOrder.Delete(LIdx);
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.HasResource(const AUri: string): Boolean;
begin
  FLock.Enter;
  try
    Result := FResources.ContainsKey(AUri);
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.RegisterResourceTemplate(const ATemplate: IAefosMCPResourceTemplate);
var
  LUriTemplate: string;
  LErr: string;
begin
  if not Assigned(ATemplate) then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INTERNAL, 'Cannot register nil resource template');
  LUriTemplate := Trim(ATemplate.GetUriTemplate);
  if not AefosMCPValidateUriTemplate(LUriTemplate, LErr) then
    raise EAefosMCPInvalidParams.Create(LErr);

  FLock.Enter;
  try
    if not FResourceTemplates.ContainsKey(LUriTemplate) then
      FResourceTemplateOrder.Add(LUriTemplate);
    FResourceTemplates.AddOrSetValue(LUriTemplate, ATemplate);
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.UnregisterResourceTemplate(const AUriTemplate: string);
var
  LIdx: Integer;
begin
  FLock.Enter;
  try
    if FResourceTemplates.ContainsKey(AUriTemplate) then
      FResourceTemplates.Remove(AUriTemplate);
    for LIdx := FResourceTemplateOrder.Count - 1 downto 0 do
      if FResourceTemplateOrder[LIdx] = AUriTemplate then
        FResourceTemplateOrder.Delete(LIdx);
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.HasResourceTemplate(const AUriTemplate: string): Boolean;
begin
  FLock.Enter;
  try
    Result := FResourceTemplates.ContainsKey(AUriTemplate);
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.RegisterPrompt(const APrompt: IAefosMCPPrompt);
var
  LName: string;
begin
  if not Assigned(APrompt) then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INTERNAL, 'Cannot register nil prompt');
  LName := Trim(APrompt.GetName);
  if LName = '' then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS, 'Prompt name cannot be empty');

  FLock.Enter;
  try
    if not FPrompts.ContainsKey(LName) then
      FPromptOrder.Add(LName);
    FPrompts.AddOrSetValue(LName, APrompt);
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.UnregisterPrompt(const AName: string);
var
  LIdx: Integer;
begin
  FLock.Enter;
  try
    if FPrompts.ContainsKey(AName) then
      FPrompts.Remove(AName);
    for LIdx := FPromptOrder.Count - 1 downto 0 do
      if FPromptOrder[LIdx] = AName then
        FPromptOrder.Delete(LIdx);
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.HasPrompt(const AName: string): Boolean;
begin
  FLock.Enter;
  try
    Result := FPrompts.ContainsKey(AName);
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.UtcNow: TDateTime;
var
  LSysTime: TSystemTime;
begin
  GetSystemTime(LSysTime);
  Result := SystemTimeToDateTime(LSysTime);
end;

function TAefosMCPEngine.CloneJsonId(const AIdValue: TJSONValue): TJSONValue;
begin
  if not Assigned(AIdValue) then
    Result := TJSONNull.Create
  else
    Result := TJSONValue(AIdValue.Clone);
end;

function TAefosMCPEngine.BuildCapabilitiesJson: TJSONObject;
var
  LToolsCap: TJSONObject;
  LResourcesCap: TJSONObject;
  LPromptsCap: TJSONObject;
begin
  LToolsCap := TJSONObject.Create;
  LToolsCap.AddPair('listChanged', TJSONBool.Create(False));

  LResourcesCap := TJSONObject.Create;
  LResourcesCap.AddPair('subscribe', TJSONBool.Create(False));
  LResourcesCap.AddPair('listChanged', TJSONBool.Create(False));

  LPromptsCap := TJSONObject.Create;
  LPromptsCap.AddPair('listChanged', TJSONBool.Create(False));

  Result := TJSONObject.Create;
  Result.AddPair('tools', LToolsCap);
  Result.AddPair('resources', LResourcesCap);
  Result.AddPair('prompts', LPromptsCap);
end;

function TAefosMCPEngine.HasAnyScopedItemLocked: Boolean;
var
  LTool: IAefosMCPTool;
  LRes: IAefosMCPResource;
  LTpl: IAefosMCPResourceTemplate;
  LPrompt: IAefosMCPPrompt;
  LScoped: IAefosMCPScoped;
begin
  for LTool in FTools.Values do
  begin
    if Supports(LTool, IAefosMCPScoped, LScoped) and (Trim(LScoped.GetRequiredScopes) <> '') then
      Exit(True);
  end;
  for LRes in FResources.Values do
  begin
    if Supports(LRes, IAefosMCPScoped, LScoped) and (Trim(LScoped.GetRequiredScopes) <> '') then
      Exit(True);
  end;
  for LTpl in FResourceTemplates.Values do
  begin
    if Supports(LTpl, IAefosMCPScoped, LScoped) and (Trim(LScoped.GetRequiredScopes) <> '') then
      Exit(True);
  end;
  for LPrompt in FPrompts.Values do
  begin
    if Supports(LPrompt, IAefosMCPScoped, LScoped) and (Trim(LScoped.GetRequiredScopes) <> '') then
      Exit(True);
  end;
  Result := False;
end;

function TAefosMCPEngine.ItemAllowedByScopes(const AItem: IInterface;
  const AHeldScopes: string): Boolean;
var
  LScoped: IAefosMCPScoped;
begin
  if Supports(AItem, IAefosMCPScoped, LScoped) then
    Result := AefosMCPScopesSatisfied(AHeldScopes, LScoped.GetRequiredScopes)
  else
    Result := True;
end;

procedure TAefosMCPEngine.AttachResourceUiMeta(const ATarget: TJSONObject;
  const ASource: IInterface);
var
  LResUi: IAefosMCPResourceUi;
  LUiObj: TJSONObject;
  LMetaObj: TJSONObject;
begin
  if not Supports(ASource, IAefosMCPResourceUi, LResUi) then
    Exit;
  LUiObj := LResUi.BuildUiMeta;
  if not Assigned(LUiObj) then
    Exit;
  LMetaObj := TJSONObject.Create;
  try
    LMetaObj.AddPair('ui', LUiObj);
    LUiObj := nil;
    ATarget.AddPair('_meta', LMetaObj);
    LMetaObj := nil;
  finally
    LUiObj.Free;
    LMetaObj.Free;
  end;
end;

function TAefosMCPEngine.BuildResultResponse(const AIdValue: TJSONValue;
  const AResult: TJSONObject; AIsModern: Boolean; ACacheable: Boolean): string;
var
  LResp: TJSONObject;
  LResultObj: TJSONObject;
  LName: string;
  LVersion: string;
  LCacheTtl: Integer;
  LCachePublic: Boolean;
  LHasScoped: Boolean;
  LServerInfo: TJSONObject;
  LMetaVal: TJSONValue;
  LMetaObj: TJSONObject;
begin
  if Assigned(AResult) then
    LResultObj := AResult
  else
    LResultObj := TJSONObject.Create;

  if AIsModern then
  begin
    LHasScoped := False;
    FLock.Enter;
    try
      LName := FServerName;
      LVersion := FServerVersion;
      LCacheTtl := FCacheTtlMs;
      LCachePublic := FCachePublic;
      if ACacheable and LCachePublic then
        LHasScoped := HasAnyScopedItemLocked;
    finally
      FLock.Leave;
    end;

    LResultObj.AddPair('resultType', 'complete');
    if ACacheable then
    begin
      if LCacheTtl < 0 then
        LCacheTtl := 0;
      LResultObj.AddPair('ttlMs', TJSONNumber.Create(LCacheTtl));
      if LCachePublic and (not LHasScoped) then
        LResultObj.AddPair('cacheScope', 'public')
      else
        LResultObj.AddPair('cacheScope', 'private');
    end;

    LServerInfo := TJSONObject.Create;
    LServerInfo.AddPair('name', LName);
    LServerInfo.AddPair('version', LVersion);

    LMetaVal := LResultObj.GetValue('_meta');
    if Assigned(LMetaVal) and (LMetaVal is TJSONObject) then
      TJSONObject(LMetaVal).AddPair('io.modelcontextprotocol/serverInfo', LServerInfo)
    else
    begin
      LMetaObj := TJSONObject.Create;
      LMetaObj.AddPair('io.modelcontextprotocol/serverInfo', LServerInfo);
      LResultObj.AddPair('_meta', LMetaObj);
    end;
  end;

  LResp := TJSONObject.Create;
  try
    LResp.AddPair('jsonrpc', '2.0');
    LResp.AddPair('id', CloneJsonId(AIdValue));
    LResp.AddPair('result', LResultObj);
    Result := LResp.ToJSON;
  finally
    LResp.Free;
  end;
end;

function TAefosMCPEngine.GetPermissionGuard: IAefosMCPToolGuard;
begin
  FLock.Enter;
  try
    Result := FPermissionGuard;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.SetPermissionGuard(const AValue: IAefosMCPToolGuard);
begin
  FLock.Enter;
  try
    FPermissionGuard := AValue;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.GuardMatchesTool(const AGuard: IAefosMCPToolGuard;
  const AToolName: string): Boolean;
var
  LTarget: string;
begin
  if not Assigned(AGuard) then
    Exit(False);
  LTarget := Trim(AGuard.GetTargetTool);
  Result := (LTarget = '') or (LTarget = '*') or SameText(LTarget, AToolName);
end;

procedure TAefosMCPEngine.AddGuard(const AGuard: IAefosMCPToolGuard);
var
  LName: string;
  LIdx: Integer;
begin
  if not Assigned(AGuard) then
    Exit;
  LName := Trim(AGuard.GetName);
  FLock.Enter;
  try
    if LName <> '' then
    begin
      for LIdx := 0 to FGuards.Count - 1 do
      begin
        if SameText(FGuards[LIdx].GetName, LName) then
        begin
          FGuards[LIdx] := AGuard;
          Exit;
        end;
      end;
    end;
    FGuards.Add(AGuard);
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.RemoveGuard(const AName: string);
var
  LIdx: Integer;
begin
  FLock.Enter;
  try
    for LIdx := FGuards.Count - 1 downto 0 do
    begin
      if SameText(FGuards[LIdx].GetName, AName) then
        FGuards.Delete(LIdx);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.ClearGuards;
begin
  FLock.Enter;
  try
    FGuards.Clear;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.GuardCount: Integer;
begin
  FLock.Enter;
  try
    Result := FGuards.Count;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.BuildToolCallerKey(const AToolName: string;
  const AContext: IAefosMCPToolContext): string;
var
  LTool: string;
begin
  LTool := LowerCase(Trim(AToolName));
  if LTool = '' then
    Exit('');
  Result := IntToStr(Length(LTool)) + ':' + LTool + '|' + AefosMCPCallerKey(AContext);
end;

function TAefosMCPEngine.HasExecutedEntry(ADict: TDictionary<string, UInt64>;
  const AKey: string; AMaxAgeSeconds: Integer): Boolean;
var
  LLastTick: UInt64;
  LNowTick: UInt64;
begin
  if AKey = '' then
    Exit(False);

  FLock.Enter;
  try
    if not ADict.TryGetValue(AKey, LLastTick) then
      Exit(False);
  finally
    FLock.Leave;
  end;

  if AMaxAgeSeconds <= 0 then
    Exit(True);

  LNowTick := GetTickCount64;
  if LNowTick >= LLastTick then
    Result := (LNowTick - LLastTick) <= (UInt64(AMaxAgeSeconds) * 1000)
  else
    Result := True;
end;

procedure TAefosMCPEngine.AddBoundedCallerHistory(const AKey: string; ANowTick: UInt64);
var
  LPair: TPair<string, UInt64>;
  LOldestKey: string;
  LOldestTick: UInt64;
  LHasOldest: Boolean;
begin
  if (not FExecutedToolsByCaller.ContainsKey(AKey)) and
     (FExecutedToolsByCaller.Count >= CMaxCallerHistory) then
  begin
    LHasOldest := False;
    LOldestKey := '';
    LOldestTick := 0;
    for LPair in FExecutedToolsByCaller do
    begin
      if (not LHasOldest) or (LPair.Value < LOldestTick) then
      begin
        LHasOldest := True;
        LOldestKey := LPair.Key;
        LOldestTick := LPair.Value;
      end;
    end;
    if LHasOldest then
      FExecutedToolsByCaller.Remove(LOldestKey);
  end;
  FExecutedToolsByCaller.AddOrSetValue(AKey, ANowTick);
end;

function TAefosMCPEngine.HasToolBeenExecuted(const AToolName: string;
  AMaxAgeSeconds: Integer): Boolean;
begin
  Result := HasExecutedEntry(FExecutedTools, LowerCase(Trim(AToolName)), AMaxAgeSeconds);
end;

function TAefosMCPEngine.HasToolBeenExecutedByCaller(const AToolName: string;
  AMaxAgeSeconds: Integer; const AContext: IAefosMCPToolContext): Boolean;
begin
  Result := HasExecutedEntry(FExecutedToolsByCaller,
    BuildToolCallerKey(AToolName, AContext), AMaxAgeSeconds);
end;

procedure TAefosMCPEngine.ResetExecutionHistory;
begin
  FLock.Enter;
  try
    FExecutedTools.Clear;
    FExecutedToolsByCaller.Clear;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPEngine.SetToolRiskLevel(const AToolName: string;
  ARiskLevel: TAefosMCPRiskLevel);
var
  LKey: string;
begin
  LKey := LowerCase(Trim(AToolName));
  if LKey = '' then
    Exit;
  FLock.Enter;
  try
    FToolRiskLevels.AddOrSetValue(LKey, ARiskLevel);
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.GetToolRiskLevel(const AToolName: string): TAefosMCPRiskLevel;
var
  LKey: string;
begin
  LKey := LowerCase(Trim(AToolName));
  Result := mrlReadOnly;
  if LKey = '' then
    Exit;
  FLock.Enter;
  try
    if not FToolRiskLevels.TryGetValue(LKey, Result) then
      Result := mrlReadOnly;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.TryGetDeclaredRiskLevel(const AToolName: string;
  out ARiskLevel: TAefosMCPRiskLevel): Boolean;
var
  LKey: string;
begin
  LKey := LowerCase(Trim(AToolName));
  ARiskLevel := mrlReadOnly;
  if LKey = '' then
    Exit(False);
  FLock.Enter;
  try
    Result := FToolRiskLevels.TryGetValue(LKey, ARiskLevel);
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPEngine.BuildContentItemJson(const AItem: TAefosMCPContentItem): TJSONObject;
var
  LMime: string;
  LResObj: TJSONObject;
begin
  Result := TJSONObject.Create;
  case AItem.Kind of
    mckText:
      begin
        Result.AddPair('type', 'text');
        Result.AddPair('text', AItem.Text);
      end;
    mckImage:
      begin
        LMime := AItem.MimeType;
        if LMime = '' then
          LMime := 'image/png';
        Result.AddPair('type', 'image');
        Result.AddPair('data', AItem.Data);
        Result.AddPair('mimeType', LMime);
      end;
    mckAudio:
      begin
        LMime := AItem.MimeType;
        if LMime = '' then
          LMime := 'audio/wav';
        Result.AddPair('type', 'audio');
        Result.AddPair('data', AItem.Data);
        Result.AddPair('mimeType', LMime);
      end;
    mckResourceLink:
      begin
        Result.AddPair('type', 'resource_link');
        Result.AddPair('uri', AItem.Uri);
        Result.AddPair('name', AItem.Name);
        if AItem.Title <> '' then
          Result.AddPair('title', AItem.Title);
        if AItem.Description <> '' then
          Result.AddPair('description', AItem.Description);
        if AItem.MimeType <> '' then
          Result.AddPair('mimeType', AItem.MimeType);
      end;
    mckEmbeddedText:
      begin
        LMime := AItem.MimeType;
        if LMime = '' then
          LMime := 'text/plain';
        Result.AddPair('type', 'resource');
        LResObj := TJSONObject.Create;
        LResObj.AddPair('uri', AItem.Uri);
        LResObj.AddPair('mimeType', LMime);
        LResObj.AddPair('text', AItem.Text);
        Result.AddPair('resource', LResObj);
      end;
    mckEmbeddedBlob:
      begin
        LMime := AItem.MimeType;
        if LMime = '' then
          LMime := 'application/octet-stream';
        Result.AddPair('type', 'resource');
        LResObj := TJSONObject.Create;
        LResObj.AddPair('uri', AItem.Uri);
        LResObj.AddPair('mimeType', LMime);
        LResObj.AddPair('blob', AItem.Data);
        Result.AddPair('resource', LResObj);
      end;
  end;
end;

function TAefosMCPEngine.BuildContentArray(const AResult: TAefosMCPToolResult): TJSONArray;
var
  LIdx: Integer;
  LContentItem: TJSONObject;
  LMime: string;
begin
  Result := TJSONArray.Create;
  if AResult.ImageBase64 <> '' then
  begin
    LMime := AResult.ImageMimeType;
    if LMime = '' then
      LMime := 'image/png';
    LContentItem := TJSONObject.Create;
    LContentItem.AddPair('type', 'image');
    LContentItem.AddPair('data', AResult.ImageBase64);
    LContentItem.AddPair('mimeType', LMime);
    Result.AddElement(LContentItem);
  end;
  if AResult.Content <> '' then
  begin
    LContentItem := TJSONObject.Create;
    LContentItem.AddPair('type', 'text');
    LContentItem.AddPair('text', AResult.Content);
    Result.AddElement(LContentItem);
  end;
  for LIdx := 0 to Length(AResult.Items) - 1 do
    Result.AddElement(BuildContentItemJson(AResult.Items[LIdx]));
  if Result.Count = 0 then
  begin
    LContentItem := TJSONObject.Create;
    LContentItem.AddPair('type', 'text');
    LContentItem.AddPair('text', '');
    Result.AddElement(LContentItem);
  end;
end;

function TAefosMCPEngine.ExtractErrorAuditMessage(const AResult: TAefosMCPToolResult): string;
var
  LIdx: Integer;
begin
  if AResult.Content <> '' then
    Exit(AResult.Content);
  for LIdx := 0 to Length(AResult.Items) - 1 do
  begin
    if AResult.Items[LIdx].Kind = mckText then
      Exit(AResult.Items[LIdx].Text);
  end;
  Result := '';
end;

function TAefosMCPEngine.BuildErrorResponse(const AIdValue: TJSONValue;
  ACode: Integer; const AMessage: string; const AData: TJSONObject): string;
var
  LUnusedCode: Integer;
begin
  Result := BuildErrorResponseEx(AIdValue, ACode, AMessage, AData, False, LUnusedCode);
end;

function TAefosMCPEngine.BuildErrorResponseEx(const AIdValue: TJSONValue;
  ACode: Integer; const AMessage: string; const AData: TJSONObject;
  AIsModern: Boolean; out AFinalCode: Integer): string;
var
  LResp: TJSONObject;
  LError: TJSONObject;
begin
  if AIsModern then
  begin
    if ACode = AEFOS_MCP_ERR_FORBIDDEN then
      ACode := AEFOS_MCP_ERR_ACCESS_DENIED
    else if ACode = AEFOS_MCP_ERR_RESOURCE_NOT_FOUND then
      ACode := AEFOS_MCP_ERR_INVALID_PARAMS;
  end;
  AFinalCode := ACode;

  LResp := TJSONObject.Create;
  try
    LResp.AddPair('jsonrpc', '2.0');
    LResp.AddPair('id', CloneJsonId(AIdValue));
    LError := TJSONObject.Create;
    LError.AddPair('code', TJSONNumber.Create(ACode));
    LError.AddPair('message', AMessage);
    if Assigned(AData) then
      LError.AddPair('data', AData);
    LResp.AddPair('error', LError);
    Result := LResp.ToJSON;
  finally
    LResp.Free;
  end;
end;

function TAefosMCPEngine.BuildToolContext(const ARequest: TAefosMCPRequestContext;
  const AParams: TJSONObject): IAefosMCPToolContext;
var
  LToken: string;
  LServerName: string;
  LMarshal: TAefosMCPMarshalCallback;
begin
  if ARequest.BearerToken <> '' then
    LToken := ARequest.BearerToken
  else
    LToken := ARequest.ApiKey;

  FLock.Enter;
  try
    LServerName := FServerName;
    LMarshal := FOnMarshalToMainThread;
  finally
    FLock.Leave;
  end;

  Result := TAefosMCPToolContext.Create(
    AParams, LToken, ARequest.RemoteAddress, LServerName,
    ARequest.Principal, ARequest.SessionId, ARequest.Scopes, LMarshal);
end;

procedure TAefosMCPEngine.RecordAudit(const ASink: IAefosMCPAuditSink;
  const AToolName: string; const AContext: IAefosMCPToolContext;
  const AArgsJson: string; ASuccess: Boolean; const AErrorMessage: string;
  AStartTick: UInt64);
var
  LEntry: TAefosMCPAuditEntry;
  LEndTick: UInt64;
begin
  if not Assigned(ASink) then
    Exit;
  LEndTick := GetTickCount64;
  LEntry.TimestampUtc := UtcNow;
  LEntry.ToolName := AToolName;
  if Assigned(AContext) then
  begin
    LEntry.CallerToken := AContext.GetCallerToken;
    LEntry.RemoteAddress := AContext.GetRemoteAddress;
    LEntry.Principal := AContext.GetPrincipal;
  end
  else
  begin
    LEntry.CallerToken := '';
    LEntry.RemoteAddress := '';
    LEntry.Principal := '';
  end;
  LEntry.ArgumentsJson := AArgsJson;
  LEntry.Success := ASuccess;
  LEntry.ErrorMessage := AErrorMessage;
  if LEndTick >= AStartTick then
    LEntry.DurationMs := Int64(LEndTick - AStartTick)
  else
    LEntry.DurationMs := 0;
  try
    ASink.RecordCall(LEntry);
  except
    // Audit sink failures must not mask tool execution or crash the server.
  end;
end;

function TAefosMCPEngine.JsonTypeMatches(const AExpectedType: string;
  const AValue: TJSONValue): Boolean;
begin
  if AExpectedType = 'string' then
    Result := AefosMCPIsJsonString(AValue)
  else if AExpectedType = 'integer' then
    Result := (AValue is TJSONNumber) and (Frac(TJSONNumber(AValue).AsDouble) = 0)
  else if AExpectedType = 'number' then
    Result := AValue is TJSONNumber
  else if AExpectedType = 'boolean' then
    Result := AValue is TJSONBool
  else if AExpectedType = 'object' then
    Result := AValue is TJSONObject
  else if AExpectedType = 'array' then
    Result := AValue is TJSONArray
  else
    Result := True;
end;

function TAefosMCPEngine.ValidateEnumMatch(const AValue: TJSONValue;
  const AEnumArr: TJSONArray; const AFieldLabel, APath: string;
  out AErrorMsg: string): Boolean;
var
  LIdx: Integer;
  LElem: TJSONValue;
  LAllowed: string;
  LItemText: string;
begin
  Result := False;
  AErrorMsg := '';
  LAllowed := '';
  for LIdx := 0 to AEnumArr.Count - 1 do
  begin
    LElem := AEnumArr.Items[LIdx];
    if AefosMCPIsJsonString(AValue) and AefosMCPIsJsonString(LElem) then
    begin
      if TJSONString(AValue).Value = TJSONString(LElem).Value then
        Exit(True);
    end
    else if (AValue is TJSONNumber) and (LElem is TJSONNumber) then
    begin
      if TJSONNumber(AValue).AsDouble = TJSONNumber(LElem).AsDouble then
        Exit(True);
    end
    else if (AValue is TJSONBool) and (LElem is TJSONBool) then
    begin
      if TJSONBool(AValue).AsBoolean = TJSONBool(LElem).AsBoolean then
        Exit(True);
    end
    else if (AValue is TJSONNull) and (LElem is TJSONNull) then
      Exit(True);

    if AefosMCPIsJsonString(LElem) then
      LItemText := TJSONString(LElem).Value
    else
      LItemText := LElem.ToJSON;
    if LAllowed <> '' then
      LAllowed := LAllowed + ', ';
    LAllowed := LAllowed + LItemText;
  end;

  AErrorMsg := Format('Invalid value for %s "%s": expected one of %s',
    [AFieldLabel, APath, LAllowed]);
end;

function TAefosMCPEngine.ValidateValueAgainstSchema(const AValue: TJSONValue;
  const ASchema: TJSONObject; const AFieldLabel, APath: string;
  ADepth: Integer; out AErrorMsg: string): Boolean;
var
  LExpectedType: string;
  LEnumVal: TJSONValue;
  LItemsVal: TJSONValue;
  LArr: TJSONArray;
  LIdx: Integer;
  LElemPath: string;
begin
  Result := True;
  AErrorMsg := '';
  if ADepth > 32 then
  begin
    AErrorMsg := 'Value nested too deeply';
    Exit(False);
  end;
  if not Assigned(ASchema) then
    Exit;

  if ASchema.TryGetString('type', LExpectedType) then
  begin
    if not JsonTypeMatches(LExpectedType, AValue) then
    begin
      AErrorMsg := Format('Invalid type for %s "%s": expected %s',
        [AFieldLabel, APath, LExpectedType]);
      Exit(False);
    end;
  end;

  LEnumVal := ASchema.GetValue('enum');
  if LEnumVal is TJSONArray then
  begin
    if not ValidateEnumMatch(AValue, TJSONArray(LEnumVal), AFieldLabel, APath, AErrorMsg) then
      Exit(False);
  end;

  if AValue is TJSONObject then
  begin
    if not ValidateObjectAtPath(TJSONObject(AValue), ASchema, AFieldLabel,
      APath, ADepth, AErrorMsg) then
      Exit(False);
  end
  else if AValue is TJSONArray then
  begin
    LItemsVal := ASchema.GetValue('items');
    if LItemsVal is TJSONObject then
    begin
      LArr := TJSONArray(AValue);
      for LIdx := 0 to LArr.Count - 1 do
      begin
        LElemPath := Format('%s[%d]', [APath, LIdx]);
        if not ValidateValueAgainstSchema(LArr.Items[LIdx], TJSONObject(LItemsVal),
          AFieldLabel, LElemPath, ADepth + 1, AErrorMsg) then
          Exit(False);
      end;
    end;
  end;
end;

function TAefosMCPEngine.ValidateObjectAtPath(const AObj, ASchema: TJSONObject;
  const AFieldLabel, ABasePath: string; ADepth: Integer; out AErrorMsg: string): Boolean;
var
  LRequiredVal: TJSONValue;
  LRequiredArr: TJSONArray;
  LPropsVal: TJSONValue;
  LPropsObj: TJSONObject;
  LIdx: Integer;
  LFieldName: string;
  LChildPath: string;
  LArgVal: TJSONValue;
  LPair: TJSONPair;
  LPropVal: TJSONValue;
begin
  Result := True;
  AErrorMsg := '';
  if ADepth > 32 then
  begin
    AErrorMsg := 'Value nested too deeply';
    Exit(False);
  end;
  if not Assigned(ASchema) then
    Exit;

  LRequiredVal := ASchema.GetValue('required');
  if LRequiredVal is TJSONArray then
  begin
    LRequiredArr := TJSONArray(LRequiredVal);
    for LIdx := 0 to LRequiredArr.Count - 1 do
    begin
      if not AefosMCPIsJsonString(LRequiredArr.Items[LIdx]) then
        Continue;
      LFieldName := TJSONString(LRequiredArr.Items[LIdx]).Value;
      LArgVal := nil;
      if Assigned(AObj) then
        LArgVal := AObj.GetValue(LFieldName);
      if (not Assigned(LArgVal)) or (LArgVal is TJSONNull) then
      begin
        if ABasePath <> '' then
          LChildPath := ABasePath + '.' + LFieldName
        else
          LChildPath := LFieldName;
        AErrorMsg := Format('Missing required %s: %s', [AFieldLabel, LChildPath]);
        Exit(False);
      end;
    end;
  end;

  if not Assigned(AObj) then
    Exit;

  LPropsVal := ASchema.GetValue('properties');
  if LPropsVal is TJSONObject then
  begin
    LPropsObj := TJSONObject(LPropsVal);
    for LPair in AObj do
    begin
      LFieldName := LPair.JsonString.Value;
      LPropVal := LPropsObj.GetValue(LFieldName);
      if LPropVal is TJSONObject then
      begin
        if ABasePath <> '' then
          LChildPath := ABasePath + '.' + LFieldName
        else
          LChildPath := LFieldName;
        if not ValidateValueAgainstSchema(LPair.JsonValue, TJSONObject(LPropVal),
          AFieldLabel, LChildPath, ADepth + 1, AErrorMsg) then
          Exit(False);
      end;
    end;
  end;
end;

function TAefosMCPEngine.ValidateObjectAgainstSchema(const AObj, ASchema: TJSONObject;
  const AFieldLabel: string; out AErrorMsg: string): Boolean;
begin
  Result := ValidateObjectAtPath(AObj, ASchema, AFieldLabel, '', 0, AErrorMsg);
end;

function TAefosMCPEngine.ValidateArguments(const AArgs: TJSONObject;
  const ASchema: TJSONObject; out AErrorMsg: string): Boolean;
begin
  Result := ValidateObjectAgainstSchema(AArgs, ASchema, 'parameter', AErrorMsg);
end;

function TAefosMCPEngine.HandleInitialize(const AIdValue: TJSONValue;
  const AParams: TJSONObject): string;
var
  LResult: TJSONObject;
  LServerInfo: TJSONObject;
  LName: string;
  LVersion: string;
  LInstructions: string;
begin
  FLock.Enter;
  try
    LName := FServerName;
    LVersion := FServerVersion;
    LInstructions := FInstructions;
  finally
    FLock.Leave;
  end;

  LServerInfo := TJSONObject.Create;
  LServerInfo.AddPair('name', LName);
  LServerInfo.AddPair('version', LVersion);

  LResult := TJSONObject.Create;
  LResult.AddPair('protocolVersion', AEFOS_MCP_PROTOCOL_VERSION);
  LResult.AddPair('capabilities', BuildCapabilitiesJson);
  LResult.AddPair('serverInfo', LServerInfo);
  if LInstructions <> '' then
    LResult.AddPair('instructions', LInstructions);

  Result := BuildResultResponse(AIdValue, LResult);
end;

function TAefosMCPEngine.HandleServerDiscover(const AIdValue: TJSONValue): string;
var
  LResult: TJSONObject;
  LSupported: TJSONArray;
  LInstructions: string;
begin
  FLock.Enter;
  try
    LInstructions := FInstructions;
  finally
    FLock.Leave;
  end;

  LSupported := TJSONArray.Create;
  LSupported.Add(AEFOS_MCP_PROTOCOL_VERSION_2026);
  LSupported.Add(AEFOS_MCP_PROTOCOL_VERSION);

  LResult := TJSONObject.Create;
  LResult.AddPair('supportedVersions', LSupported);
  LResult.AddPair('capabilities', BuildCapabilitiesJson);
  if LInstructions <> '' then
    LResult.AddPair('instructions', LInstructions);

  Result := BuildResultResponse(AIdValue, LResult, True, True);
end;

function TAefosMCPEngine.HandlePing(const AIdValue: TJSONValue): string;
begin
  Result := BuildResultResponse(AIdValue, TJSONObject.Create);
end;

function TAefosMCPEngine.HandleToolsList(const AIdValue: TJSONValue;
  const ARequest: TAefosMCPRequestContext; AIsModern: Boolean): string;
var
  LSnapshot: TList<IAefosMCPTool>;
  LGuardsSnapshot: TList<IAefosMCPToolGuard>;
  LIdx: Integer;
  LGIdx: Integer;
  LName: string;
  LToolName: string;
  LTool: IAefosMCPTool;
  LMeta: IAefosMCPToolMetadata;
  LGuard: IAefosMCPToolGuard;
  LTitle: string;
  LDesc: string;
  LInstr: string;
  LToolsArr: TJSONArray;
  LToolObj: TJSONObject;
  LSchema: TJSONObject;
  LOutputSchema: TJSONObject;
  LAnnotations: TJSONObject;
  LRisk: TAefosMCPRiskLevel;
  LToolUi: IAefosMCPToolUi;
  LUiUri: string;
  LVisibility: TAefosMCPUiVisibility;
  LMetaObj: TJSONObject;
  LUiObj: TJSONObject;
  LVisArr: TJSONArray;
  LResult: TJSONObject;
begin
  LSnapshot := TList<IAefosMCPTool>.Create;
  LGuardsSnapshot := TList<IAefosMCPToolGuard>.Create;
  try
    FLock.Enter;
    try
      for LIdx := 0 to FToolOrder.Count - 1 do
      begin
        LName := FToolOrder[LIdx];
        if FTools.TryGetValue(LName, LTool) then
          LSnapshot.Add(LTool);
      end;
      for LIdx := 0 to FGuards.Count - 1 do
        LGuardsSnapshot.Add(FGuards[LIdx]);
      if Assigned(FPermissionGuard) then
        LGuardsSnapshot.Add(FPermissionGuard);
    finally
      FLock.Leave;
    end;

    LToolsArr := TJSONArray.Create;
    for LIdx := 0 to LSnapshot.Count - 1 do
    begin
      LTool := LSnapshot[LIdx];
      if not ItemAllowedByScopes(LTool, ARequest.Scopes) then
        Continue;
      LToolName := LTool.GetName;
      LDesc := LTool.GetDescription;
      for LGIdx := 0 to LGuardsSnapshot.Count - 1 do
      begin
        LGuard := LGuardsSnapshot[LGIdx];
        if GuardMatchesTool(LGuard, LToolName) then
        begin
          LInstr := Trim(LGuard.GetInstruction);
          if LInstr <> '' then
          begin
            if LDesc <> '' then
              LDesc := LDesc + #10 + '[GUARD] ' + LInstr
            else
              LDesc := '[GUARD] ' + LInstr;
          end;
        end;
      end;

      LToolObj := TJSONObject.Create;
      LToolObj.AddPair('name', LToolName);
      LToolObj.AddPair('description', LDesc);
      LSchema := LTool.BuildInputSchema;
      if not Assigned(LSchema) then
      begin
        LSchema := TJSONObject.Create;
        LSchema.AddPair('type', 'object');
        LSchema.AddPair('properties', TJSONObject.Create);
      end;
      LToolObj.AddPair('inputSchema', LSchema);

      LAnnotations := TJSONObject.Create;
      try
        if Supports(LTool, IAefosMCPToolMetadata, LMeta) then
        begin
          LTitle := LMeta.GetTitle;
          if LTitle <> '' then
            LToolObj.AddPair('title', LTitle);

          LOutputSchema := LMeta.BuildOutputSchema;
          if Assigned(LOutputSchema) then
            LToolObj.AddPair('outputSchema', LOutputSchema);

          if LMeta.RiskDeclared then
          begin
            LRisk := GetToolRiskLevel(LToolName);
            LAnnotations.AddPair('readOnlyHint', TJSONBool.Create(LRisk = mrlReadOnly));
            LAnnotations.AddPair('destructiveHint', TJSONBool.Create(LRisk in [mrlDestructive, mrlAdmin]));
          end;
          if LMeta.IsIdempotent then
            LAnnotations.AddPair('idempotentHint', TJSONBool.Create(True));
          if not LMeta.IsOpenWorld then
            LAnnotations.AddPair('openWorldHint', TJSONBool.Create(False));
        end
        else if TryGetDeclaredRiskLevel(LToolName, LRisk) then
        begin
          LAnnotations.AddPair('readOnlyHint', TJSONBool.Create(LRisk = mrlReadOnly));
          LAnnotations.AddPair('destructiveHint', TJSONBool.Create(LRisk in [mrlDestructive, mrlAdmin]));
        end;

        if LAnnotations.Count > 0 then
        begin
          LToolObj.AddPair('annotations', LAnnotations);
          LAnnotations := nil;
        end;
      finally
        LAnnotations.Free;
      end;

      if Supports(LTool, IAefosMCPToolUi, LToolUi) then
      begin
        LUiUri := Trim(LToolUi.GetUiResourceUri);
        if LUiUri <> '' then
        begin
          LMetaObj := TJSONObject.Create;
          LUiObj := TJSONObject.Create;
          try
            LUiObj.AddPair('resourceUri', LUiUri);
            LVisibility := LToolUi.GetUiVisibility;
            if (LVisibility <> []) and (LVisibility <> [muvModel, muvApp]) then
            begin
              LVisArr := TJSONArray.Create;
              if muvModel in LVisibility then
                LVisArr.Add('model');
              if muvApp in LVisibility then
                LVisArr.Add('app');
              LUiObj.AddPair('visibility', LVisArr);
            end;
            LMetaObj.AddPair('ui', LUiObj);
            LUiObj := nil;
            LMetaObj.AddPair('ui/resourceUri', LUiUri);
            LToolObj.AddPair('_meta', LMetaObj);
            LMetaObj := nil;
          finally
            LUiObj.Free;
            LMetaObj.Free;
          end;
        end;
      end;

      LToolsArr.AddElement(LToolObj);
    end;

    LResult := TJSONObject.Create;
    LResult.AddPair('tools', LToolsArr);
    Result := BuildResultResponse(AIdValue, LResult, AIsModern, True);
  finally
    LGuardsSnapshot.Free;
    LSnapshot.Free;
  end;
end;

function TAefosMCPEngine.HandleToolsCall(const AIdValue: TJSONValue;
  const AParams: TJSONObject; const ARequest: TAefosMCPRequestContext;
  AIsModern: Boolean; out AErrorCode: Integer): string;
var
  LToolName: string;
  LArgsVal: TJSONValue;
  LArgs: TJSONObject;
  LOwnsArgs: Boolean;
  LArgsJson: string;
  LTool: IAefosMCPTool;
  LAuthorizer: IAefosMCPAuthorizer;
  LAuditSink: IAefosMCPAuditSink;
  LGuardsSnapshot: TList<IAefosMCPToolGuard>;
  LIdx: Integer;
  LGuard: IAefosMCPToolGuard;
  LGuardRes: TAefosMCPGuardResult;
  LGuardData: TJSONObject;
  LContext: IAefosMCPToolContext;
  LSchema: TJSONObject;
  LValidationMsg: string;
  LDenyReason: string;
  LStartTick: UInt64;
  LNowTick: UInt64;
  LCallerKey: string;
  LToolResult: TAefosMCPToolResult;
  LMeta: IAefosMCPToolMetadata;
  LOutputSchema: TJSONObject;
  LStructuredVal: TJSONValue;
  LStructuredObj: TJSONObject;
  LResultObj: TJSONObject;
  LToolCache: IAefosMCPToolCache;
  LCacheTtlSeconds: Integer;
  LCacheKey: string;
  LCachedResultJson: string;
  LCachedVal: TJSONValue;
begin
  AErrorCode := 0;
  if not Assigned(AParams) then
    Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INVALID_PARAMS, 'tools/call requires params object', nil, AIsModern, AErrorCode));

  if (not AParams.TryGetString('name', LToolName)) or (Trim(LToolName) = '') then
    Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INVALID_PARAMS, 'tools/call requires non-empty "name"', nil, AIsModern, AErrorCode));

  LOwnsArgs := False;
  LArgsVal := AParams.GetValue('arguments');
  if Assigned(LArgsVal) and (not (LArgsVal is TJSONNull)) then
  begin
    if not (LArgsVal is TJSONObject) then
      Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INVALID_PARAMS, 'tools/call "arguments" must be an object', nil, AIsModern, AErrorCode));
    LArgs := TJSONObject(LArgsVal);
    LArgsJson := LArgs.ToJSON;
  end
  else
  begin
    LArgs := TJSONObject.Create;
    LOwnsArgs := True;
    LArgsJson := '{}';
  end;

  LGuardsSnapshot := TList<IAefosMCPToolGuard>.Create;
  try
    FLock.Enter;
    try
      if not FTools.TryGetValue(LToolName, LTool) then
        LTool := nil;
      LAuthorizer := FAuthorizer;
      LAuditSink := FAuditSink;
      for LIdx := 0 to FGuards.Count - 1 do
      begin
        if GuardMatchesTool(FGuards[LIdx], LToolName) then
          LGuardsSnapshot.Add(FGuards[LIdx]);
      end;
      if Assigned(FPermissionGuard) and GuardMatchesTool(FPermissionGuard, LToolName) then
        LGuardsSnapshot.Add(FPermissionGuard);
    finally
      FLock.Leave;
    end;

    if not Assigned(LTool) then
    begin
      if GetMetricsEnabled then
        FMetrics.RecordUnknownTool;
      Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INVALID_PARAMS,
        Format('Unknown tool: %s', [LToolName]), nil, AIsModern, AErrorCode));
    end;

    LContext := BuildToolContext(ARequest, LArgs);
    LStartTick := GetTickCount64;

    if not ItemAllowedByScopes(LTool, ARequest.Scopes) then
    begin
      if GetMetricsEnabled then
        FMetrics.RecordToolDenied(LToolName);
      RecordAudit(LAuditSink, LToolName, LContext, LArgsJson, False, 'Insufficient scope', LStartTick);
      Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INVALID_PARAMS,
        Format('Unknown tool: %s', [LToolName]), nil, AIsModern, AErrorCode));
    end;

    LSchema := LTool.BuildInputSchema;
    try
      if not ValidateArguments(LArgs, LSchema, LValidationMsg) then
      begin
        if GetMetricsEnabled then
          FMetrics.RecordToolError(LToolName, 0, False);
        RecordAudit(LAuditSink, LToolName, LContext, LArgsJson, False, LValidationMsg, LStartTick);
        Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INVALID_PARAMS, LValidationMsg, nil, AIsModern, AErrorCode));
      end;
    finally
      LSchema.Free;
    end;

    if Assigned(LAuthorizer) then
    begin
      LDenyReason := '';
      if not LAuthorizer.AuthorizeTool(LToolName, LContext, LDenyReason) then
      begin
        if LDenyReason = '' then
          LDenyReason := Format('Tool "%s" execution is forbidden', [LToolName]);
        if GetMetricsEnabled then
          FMetrics.RecordToolDenied(LToolName);
        RecordAudit(LAuditSink, LToolName, LContext, LArgsJson, False, LDenyReason, LStartTick);
        Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_FORBIDDEN, LDenyReason, nil, AIsModern, AErrorCode));
      end;
    end;

    for LIdx := 0 to LGuardsSnapshot.Count - 1 do
    begin
      LGuard := LGuardsSnapshot[LIdx];
      LGuardRes := LGuard.Check(LToolName, LArgs, LContext);
      if not LGuardRes.Allowed then
      begin
        if GetMetricsEnabled then
          FMetrics.RecordToolDenied(LToolName);
        RecordAudit(LAuditSink, LToolName, LContext, LArgsJson, False, LGuardRes.Message, LStartTick);
        LGuardData := TJSONObject.Create;
        LGuardData.AddPair('reason_code', LGuardRes.ReasonCode);
        LGuardData.AddPair('recovery_hint', LGuardRes.RecoveryHint);
        LGuardData.AddPair('suggested_tool', LGuardRes.SuggestedTool);
        LGuardData.AddPair('guard', LGuard.GetName);
        Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_GUARD_BLOCKED,
          LGuardRes.Message, LGuardData, AIsModern, AErrorCode));
      end;
    end;

    LCacheTtlSeconds := 0;
    LCacheKey := '';
    if Supports(LTool, IAefosMCPToolCache, LToolCache) then
      LCacheTtlSeconds := LToolCache.GetCacheTtlSeconds;
    if (LCacheTtlSeconds > 0) and (GetToolCacheMaxEntries > 0) then
    begin
      LCacheKey := BuildToolCacheKey(LToolName, LArgs, ARequest.Principal);
      if TryGetCachedToolResult(LCacheKey, LCachedResultJson) then
      begin
        LCachedVal := TJSONObject.ParseJSONValue(LCachedResultJson);
        if Assigned(LCachedVal) and (LCachedVal is TJSONObject) then
        begin
          if GetMetricsEnabled then
            FMetrics.RecordToolSuccess(LToolName, ElapsedMs(LStartTick), True);
          RecordAudit(LAuditSink, LToolName, LContext, LArgsJson, True, '', LStartTick);
          Exit(BuildResultResponse(AIdValue, TJSONObject(LCachedVal), AIsModern, False));
        end;
        LCachedVal.Free;
      end;
    end;

    try
      LToolResult := LTool.Execute(LArgs, LContext);
    except
      on E: EAefosMCPError do
      begin
        if GetMetricsEnabled then
          FMetrics.RecordToolError(LToolName, ElapsedMs(LStartTick), True);
        RecordAudit(LAuditSink, LToolName, LContext, LArgsJson, False, E.Message, LStartTick);
        Exit(BuildErrorResponseEx(AIdValue, E.Code, E.Message, nil, AIsModern, AErrorCode));
      end;
      on E: Exception do
      begin
        if GetMetricsEnabled then
          FMetrics.RecordToolError(LToolName, ElapsedMs(LStartTick), True);
        RecordAudit(LAuditSink, LToolName, LContext, LArgsJson, False, E.Message, LStartTick);
        Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INTERNAL,
          Format('Tool execution failed: %s', [E.Message]), nil, AIsModern, AErrorCode));
      end;
    end;

    if not LToolResult.IsError then
    begin
      LNowTick := GetTickCount64;
      LCallerKey := BuildToolCallerKey(LToolName, LContext);
      FLock.Enter;
      try
        FExecutedTools.AddOrSetValue(LowerCase(Trim(LToolName)), LNowTick);
        if LCallerKey <> '' then
          AddBoundedCallerHistory(LCallerKey, LNowTick);
      finally
        FLock.Leave;
      end;
    end;

    LOutputSchema := nil;
    LStructuredObj := nil;
    try
      if LToolResult.StructuredJson <> '' then
      begin
        LStructuredVal := TJSONObject.ParseJSONValue(LToolResult.StructuredJson);
        if (not Assigned(LStructuredVal)) or (not (LStructuredVal is TJSONObject)) then
        begin
          LStructuredVal.Free;
          LValidationMsg := Format(
            'Tool "%s" was executed, but its answer does not match its output schema: structured content must be a JSON object',
            [LToolName]);
          if GetMetricsEnabled then
            FMetrics.RecordToolError(LToolName, ElapsedMs(LStartTick), True);
          RecordAudit(LAuditSink, LToolName, LContext, LArgsJson, False, LValidationMsg, LStartTick);
          Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INTERNAL, LValidationMsg, nil, AIsModern, AErrorCode));
        end;
        LStructuredObj := TJSONObject(LStructuredVal);
      end;

      if not LToolResult.IsError then
      begin
        if Supports(LTool, IAefosMCPToolMetadata, LMeta) then
          LOutputSchema := LMeta.BuildOutputSchema;

        if Assigned(LOutputSchema) then
        begin
          if (not Assigned(LStructuredObj)) and (Trim(LToolResult.Content) <> '') then
          begin
            LStructuredVal := TJSONObject.ParseJSONValue(LToolResult.Content);
            if Assigned(LStructuredVal) and (LStructuredVal is TJSONObject) then
              LStructuredObj := TJSONObject(LStructuredVal)
            else
              LStructuredVal.Free;
          end;

          if not Assigned(LStructuredObj) then
          begin
            LValidationMsg := Format(
              'Tool "%s" was executed, but its answer does not match its output schema: structured content must be a JSON object',
              [LToolName]);
            if GetMetricsEnabled then
              FMetrics.RecordToolError(LToolName, ElapsedMs(LStartTick), True);
            RecordAudit(LAuditSink, LToolName, LContext, LArgsJson, False, LValidationMsg, LStartTick);
            Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INTERNAL, LValidationMsg, nil, AIsModern, AErrorCode));
          end;

          if not ValidateObjectAgainstSchema(LStructuredObj, LOutputSchema, 'output field', LValidationMsg) then
          begin
            LValidationMsg := Format(
              'Tool "%s" was executed, but its answer does not match its output schema: %s',
              [LToolName, LValidationMsg]);
            if GetMetricsEnabled then
              FMetrics.RecordToolError(LToolName, ElapsedMs(LStartTick), True);
            RecordAudit(LAuditSink, LToolName, LContext, LArgsJson, False, LValidationMsg, LStartTick);
            Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INTERNAL, LValidationMsg, nil, AIsModern, AErrorCode));
          end;
        end;
      end;

      if LToolResult.IsError then
      begin
        if GetMetricsEnabled then
          FMetrics.RecordToolError(LToolName, ElapsedMs(LStartTick), True);
        RecordAudit(LAuditSink, LToolName, LContext, LArgsJson, False,
          ExtractErrorAuditMessage(LToolResult), LStartTick);
      end
      else
      begin
        if GetMetricsEnabled then
          FMetrics.RecordToolSuccess(LToolName, ElapsedMs(LStartTick), False);
        RecordAudit(LAuditSink, LToolName, LContext, LArgsJson, True, '', LStartTick);
      end;

      LResultObj := TJSONObject.Create;
      try
        LResultObj.AddPair('content', BuildContentArray(LToolResult));
        if Assigned(LStructuredObj) then
        begin
          LResultObj.AddPair('structuredContent', LStructuredObj);
          LStructuredObj := nil;
        end;
        LResultObj.AddPair('isError', TJSONBool.Create(LToolResult.IsError));
        if (LCacheTtlSeconds > 0) and (not LToolResult.IsError) and (GetToolCacheMaxEntries > 0) then
          StoreCachedToolResult(LCacheKey, LToolName, LResultObj.ToJSON, LCacheTtlSeconds);
      except
        LResultObj.Free;
        raise;
      end;
      Result := BuildResultResponse(AIdValue, LResultObj, AIsModern, False);
    finally
      LStructuredObj.Free;
      LOutputSchema.Free;
    end;
  finally
    LGuardsSnapshot.Free;
    if LOwnsArgs then
      LArgs.Free;
  end;
end;

function TAefosMCPEngine.HandleResourcesList(const AIdValue: TJSONValue;
  const ARequest: TAefosMCPRequestContext; AIsModern: Boolean): string;
var
  LSnapshot: TList<IAefosMCPResource>;
  LIdx: Integer;
  LUri: string;
  LRes: IAefosMCPResource;
  LResEx: IAefosMCPResourceEx;
  LTitle: string;
  LSize: Int64;
  LResArr: TJSONArray;
  LResObj: TJSONObject;
  LResult: TJSONObject;
begin
  LSnapshot := TList<IAefosMCPResource>.Create;
  try
    FLock.Enter;
    try
      for LIdx := 0 to FResourceOrder.Count - 1 do
      begin
        LUri := FResourceOrder[LIdx];
        if FResources.TryGetValue(LUri, LRes) then
          LSnapshot.Add(LRes);
      end;
    finally
      FLock.Leave;
    end;

    LResArr := TJSONArray.Create;
    for LIdx := 0 to LSnapshot.Count - 1 do
    begin
      LRes := LSnapshot[LIdx];
      if not ItemAllowedByScopes(LRes, ARequest.Scopes) then
        Continue;
      LResObj := TJSONObject.Create;
      LResObj.AddPair('uri', LRes.GetUri);
      LResObj.AddPair('name', LRes.GetName);
      if LRes.GetDescription <> '' then
        LResObj.AddPair('description', LRes.GetDescription);
      if LRes.GetMimeType <> '' then
        LResObj.AddPair('mimeType', LRes.GetMimeType)
      else
        LResObj.AddPair('mimeType', 'text/plain');
      if Supports(LRes, IAefosMCPResourceEx, LResEx) then
      begin
        LTitle := LResEx.GetTitle;
        if LTitle <> '' then
          LResObj.AddPair('title', LTitle);
        LSize := LResEx.GetSize;
        if LSize >= 0 then
          LResObj.AddPair('size', TJSONNumber.Create(LSize));
      end;
      AttachResourceUiMeta(LResObj, LRes);
      LResArr.AddElement(LResObj);
    end;

    LResult := TJSONObject.Create;
    LResult.AddPair('resources', LResArr);
    Result := BuildResultResponse(AIdValue, LResult, AIsModern, True);
  finally
    LSnapshot.Free;
  end;
end;

function TAefosMCPEngine.HandleResourcesTemplatesList(const AIdValue: TJSONValue;
  const ARequest: TAefosMCPRequestContext; AIsModern: Boolean): string;
var
  LSnapshot: TList<IAefosMCPResourceTemplate>;
  LIdx: Integer;
  LUriTpl: string;
  LTpl: IAefosMCPResourceTemplate;
  LTitle: string;
  LDesc: string;
  LMime: string;
  LTplArr: TJSONArray;
  LTplObj: TJSONObject;
  LResult: TJSONObject;
begin
  LSnapshot := TList<IAefosMCPResourceTemplate>.Create;
  try
    FLock.Enter;
    try
      for LIdx := 0 to FResourceTemplateOrder.Count - 1 do
      begin
        LUriTpl := FResourceTemplateOrder[LIdx];
        if FResourceTemplates.TryGetValue(LUriTpl, LTpl) then
          LSnapshot.Add(LTpl);
      end;
    finally
      FLock.Leave;
    end;

    LTplArr := TJSONArray.Create;
    for LIdx := 0 to LSnapshot.Count - 1 do
    begin
      LTpl := LSnapshot[LIdx];
      if not ItemAllowedByScopes(LTpl, ARequest.Scopes) then
        Continue;
      LTplObj := TJSONObject.Create;
      LTplObj.AddPair('uriTemplate', LTpl.GetUriTemplate);
      LTplObj.AddPair('name', LTpl.GetName);
      LTitle := LTpl.GetTitle;
      if LTitle <> '' then
        LTplObj.AddPair('title', LTitle);
      LDesc := LTpl.GetDescription;
      if LDesc <> '' then
        LTplObj.AddPair('description', LDesc);
      LMime := LTpl.GetMimeType;
      if LMime <> '' then
        LTplObj.AddPair('mimeType', LMime);
      LTplArr.AddElement(LTplObj);
    end;

    LResult := TJSONObject.Create;
    LResult.AddPair('resourceTemplates', LTplArr);
    Result := BuildResultResponse(AIdValue, LResult, AIsModern, True);
  finally
    LSnapshot.Free;
  end;
end;

function TAefosMCPEngine.HandleResourcesRead(const AIdValue: TJSONValue;
  const AParams: TJSONObject; const ARequest: TAefosMCPRequestContext;
  AIsModern: Boolean; out AErrorCode: Integer): string;
var
  LUri: string;
  LRes: IAefosMCPResource;
  LResEx: IAefosMCPResourceEx;
  LMatchedTpl: IAefosMCPResourceTemplate;
  LTplSnapshot: TList<IAefosMCPResourceTemplate>;
  LTpl: IAefosMCPResourceTemplate;
  LIdx: Integer;
  LAuthorizer: IAefosMCPAuthorizer;
  LDenyReason: string;
  LVars: TJSONObject;
  LContext: IAefosMCPToolContext;
  LResResult: TAefosMCPResourceResult;
  LDeclaredMime: string;
  LMime: string;
  LContents: TJSONArray;
  LItem: TJSONObject;
  LResult: TJSONObject;
begin
  AErrorCode := 0;
  if not Assigned(AParams) then
    Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INVALID_PARAMS, 'resources/read requires params object', nil, AIsModern, AErrorCode));

  if (not AParams.TryGetString('uri', LUri)) or (Trim(LUri) = '') then
    Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INVALID_PARAMS, 'resources/read requires non-empty "uri"', nil, AIsModern, AErrorCode));

  LRes := nil;
  LMatchedTpl := nil;
  LTplSnapshot := nil;
  FLock.Enter;
  try
    LAuthorizer := FAuthorizer;
    if (not FResources.TryGetValue(LUri, LRes)) or
       (not ItemAllowedByScopes(LRes, ARequest.Scopes)) then
    begin
      LRes := nil;
      if FResourceTemplateOrder.Count > 0 then
      begin
        LTplSnapshot := TList<IAefosMCPResourceTemplate>.Create;
        for LIdx := 0 to FResourceTemplateOrder.Count - 1 do
        begin
          if FResourceTemplates.TryGetValue(FResourceTemplateOrder[LIdx], LTpl) then
            LTplSnapshot.Add(LTpl);
        end;
      end;
    end;
  finally
    FLock.Leave;
  end;

  LVars := TJSONObject.Create;
  try
    try
      if (not Assigned(LRes)) and Assigned(LTplSnapshot) then
      begin
        for LIdx := 0 to LTplSnapshot.Count - 1 do
        begin
          LTpl := LTplSnapshot[LIdx];
          if not ItemAllowedByScopes(LTpl, ARequest.Scopes) then
            Continue;
          if AefosMCPMatchUriTemplate(LTpl.GetUriTemplate, LUri, LVars) then
          begin
            LMatchedTpl := LTpl;
            Break;
          end;
        end;
      end;
    finally
      LTplSnapshot.Free;
    end;

    if (not Assigned(LRes)) and (not Assigned(LMatchedTpl)) then
      Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_RESOURCE_NOT_FOUND,
        Format('Resource not found: %s', [LUri]), nil, AIsModern, AErrorCode));

    LContext := BuildToolContext(ARequest, LVars);

    if Assigned(LAuthorizer) then
    begin
      LDenyReason := '';
      if not LAuthorizer.AuthorizeTool('resource:' + LUri, LContext, LDenyReason) then
      begin
        if LDenyReason = '' then
          LDenyReason := Format('Resource "%s" access is forbidden', [LUri]);
        Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_FORBIDDEN, LDenyReason, nil, AIsModern, AErrorCode));
      end;
    end;

    LResResult.Text := '';
    LResResult.Blob := '';
    LResResult.MimeType := '';
    LResResult.IsBinary := False;
    try
      if Assigned(LRes) then
      begin
        LDeclaredMime := LRes.GetMimeType;
        if Supports(LRes, IAefosMCPResourceEx, LResEx) then
          LResResult := LResEx.ReadContent(LUri, LContext)
        else
          LResResult.SetText(LRes.Read(LContext));
      end
      else
      begin
        LDeclaredMime := LMatchedTpl.GetMimeType;
        LResResult := LMatchedTpl.ReadContent(LUri, LContext);
      end;
    except
      on E: EAefosMCPError do
        Exit(BuildErrorResponseEx(AIdValue, E.Code, E.Message, nil, AIsModern, AErrorCode));
      on E: Exception do
        Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INTERNAL,
          Format('Resource read failed: %s', [E.Message]), nil, AIsModern, AErrorCode));
    end;

    LMime := LResResult.MimeType;
    if LMime = '' then
      LMime := LDeclaredMime;
    if LMime = '' then
    begin
      if LResResult.IsBinary then
        LMime := 'application/octet-stream'
      else
        LMime := 'text/plain';
    end;

    LItem := TJSONObject.Create;
    LItem.AddPair('uri', LUri);
    LItem.AddPair('mimeType', LMime);
    if LResResult.IsBinary then
      LItem.AddPair('blob', LResResult.Blob)
    else
      LItem.AddPair('text', LResResult.Text);
    if Assigned(LRes) then
      AttachResourceUiMeta(LItem, LRes);

    LContents := TJSONArray.Create;
    LContents.AddElement(LItem);

    LResult := TJSONObject.Create;
    LResult.AddPair('contents', LContents);
    Result := BuildResultResponse(AIdValue, LResult, AIsModern, True);
  finally
    LVars.Free;
  end;
end;

function TAefosMCPEngine.HandlePromptsList(const AIdValue: TJSONValue;
  const ARequest: TAefosMCPRequestContext; AIsModern: Boolean): string;
var
  LSnapshot: TList<IAefosMCPPrompt>;
  LIdx: Integer;
  LArgIdx: Integer;
  LName: string;
  LPrompt: IAefosMCPPrompt;
  LTitle: string;
  LDesc: string;
  LArgs: TAefosMCPPromptArguments;
  LPromptsArr: TJSONArray;
  LPromptObj: TJSONObject;
  LArgsArr: TJSONArray;
  LArgObj: TJSONObject;
  LResult: TJSONObject;
begin
  LSnapshot := TList<IAefosMCPPrompt>.Create;
  try
    FLock.Enter;
    try
      for LIdx := 0 to FPromptOrder.Count - 1 do
      begin
        LName := FPromptOrder[LIdx];
        if FPrompts.TryGetValue(LName, LPrompt) then
          LSnapshot.Add(LPrompt);
      end;
    finally
      FLock.Leave;
    end;

    LPromptsArr := TJSONArray.Create;
    for LIdx := 0 to LSnapshot.Count - 1 do
    begin
      LPrompt := LSnapshot[LIdx];
      if not ItemAllowedByScopes(LPrompt, ARequest.Scopes) then
        Continue;
      LPromptObj := TJSONObject.Create;
      LPromptObj.AddPair('name', LPrompt.GetName);
      LTitle := LPrompt.GetTitle;
      if LTitle <> '' then
        LPromptObj.AddPair('title', LTitle);
      LDesc := LPrompt.GetDescription;
      if LDesc <> '' then
        LPromptObj.AddPair('description', LDesc);
      LArgs := LPrompt.GetArguments;
      if Length(LArgs) > 0 then
      begin
        LArgsArr := TJSONArray.Create;
        for LArgIdx := 0 to Length(LArgs) - 1 do
        begin
          LArgObj := TJSONObject.Create;
          LArgObj.AddPair('name', LArgs[LArgIdx].Name);
          if LArgs[LArgIdx].Description <> '' then
            LArgObj.AddPair('description', LArgs[LArgIdx].Description);
          LArgObj.AddPair('required', TJSONBool.Create(LArgs[LArgIdx].Required));
          LArgsArr.AddElement(LArgObj);
        end;
        LPromptObj.AddPair('arguments', LArgsArr);
      end;
      LPromptsArr.AddElement(LPromptObj);
    end;

    LResult := TJSONObject.Create;
    LResult.AddPair('prompts', LPromptsArr);
    Result := BuildResultResponse(AIdValue, LResult, AIsModern, True);
  finally
    LSnapshot.Free;
  end;
end;

function TAefosMCPEngine.HandlePromptsGet(const AIdValue: TJSONValue;
  const AParams: TJSONObject; const ARequest: TAefosMCPRequestContext;
  AIsModern: Boolean; out AErrorCode: Integer): string;
var
  LName: string;
  LArgsVal: TJSONValue;
  LArgs: TJSONObject;
  LOwnsArgs: Boolean;
  LPrompt: IAefosMCPPrompt;
  LAuthorizer: IAefosMCPAuthorizer;
  LPair: TJSONPair;
  LDeclaredArgs: TAefosMCPPromptArguments;
  LIdx: Integer;
  LArgVal: TJSONValue;
  LContext: IAefosMCPToolContext;
  LDenyReason: string;
  LPromptResult: TAefosMCPPromptResult;
  LResultObj: TJSONObject;
  LMessagesArr: TJSONArray;
  LMsgObj: TJSONObject;
begin
  AErrorCode := 0;
  if not Assigned(AParams) then
    Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INVALID_PARAMS, 'prompts/get requires params object', nil, AIsModern, AErrorCode));

  if (not AParams.TryGetString('name', LName)) or (Trim(LName) = '') then
    Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INVALID_PARAMS, 'prompts/get requires non-empty "name"', nil, AIsModern, AErrorCode));

  LOwnsArgs := False;
  LArgsVal := AParams.GetValue('arguments');
  if Assigned(LArgsVal) and (not (LArgsVal is TJSONNull)) then
  begin
    if not (LArgsVal is TJSONObject) then
      Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INVALID_PARAMS, 'prompts/get "arguments" must be an object', nil, AIsModern, AErrorCode));
    LArgs := TJSONObject(LArgsVal);
  end
  else
  begin
    LArgs := TJSONObject.Create;
    LOwnsArgs := True;
  end;

  try
    FLock.Enter;
    try
      if not FPrompts.TryGetValue(LName, LPrompt) then
        LPrompt := nil;
      LAuthorizer := FAuthorizer;
    finally
      FLock.Leave;
    end;

    if (not Assigned(LPrompt)) or (not ItemAllowedByScopes(LPrompt, ARequest.Scopes)) then
      Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INVALID_PARAMS,
        Format('Unknown prompt: %s', [LName]), nil, AIsModern, AErrorCode));

    for LPair in LArgs do
    begin
      if not AefosMCPIsJsonString(LPair.JsonValue) then
        Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INVALID_PARAMS,
          Format('Prompt argument "%s" must be a string', [LPair.JsonString.Value]), nil, AIsModern, AErrorCode));
    end;

    LDeclaredArgs := LPrompt.GetArguments;
    for LIdx := 0 to Length(LDeclaredArgs) - 1 do
    begin
      if LDeclaredArgs[LIdx].Required then
      begin
        LArgVal := LArgs.GetValue(LDeclaredArgs[LIdx].Name);
        if (not Assigned(LArgVal)) or (LArgVal is TJSONNull) or
           (AefosMCPIsJsonString(LArgVal) and (TJSONString(LArgVal).Value = '')) then
          Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INVALID_PARAMS,
            Format('Missing required prompt argument: %s', [LDeclaredArgs[LIdx].Name]), nil, AIsModern, AErrorCode));
      end;
    end;

    LContext := BuildToolContext(ARequest, LArgs);

    // Prompts share IAefosMCPAuthorizer using the "prompt:<name>" prefix.
    if Assigned(LAuthorizer) then
    begin
      LDenyReason := '';
      if not LAuthorizer.AuthorizeTool('prompt:' + LName, LContext, LDenyReason) then
      begin
        if LDenyReason = '' then
          LDenyReason := Format('Prompt "%s" access is forbidden', [LName]);
        Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_FORBIDDEN, LDenyReason, nil, AIsModern, AErrorCode));
      end;
    end;

    try
      LPromptResult := LPrompt.Get(LArgs, LContext);
    except
      on E: EAefosMCPError do
        Exit(BuildErrorResponseEx(AIdValue, E.Code, E.Message, nil, AIsModern, AErrorCode));
      on E: Exception do
        Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INTERNAL,
          Format('Prompt failed: %s', [E.Message]), nil, AIsModern, AErrorCode));
    end;

    if Length(LPromptResult.Messages) = 0 then
      Exit(BuildErrorResponseEx(AIdValue, AEFOS_MCP_ERR_INTERNAL,
        Format('Prompt "%s" returned no messages', [LName]), nil, AIsModern, AErrorCode));

    LResultObj := TJSONObject.Create;
    try
      if LPromptResult.Description <> '' then
        LResultObj.AddPair('description', LPromptResult.Description);
      LMessagesArr := TJSONArray.Create;
      LResultObj.AddPair('messages', LMessagesArr);
      for LIdx := 0 to Length(LPromptResult.Messages) - 1 do
      begin
        LMsgObj := TJSONObject.Create;
        if LPromptResult.Messages[LIdx].Role = mprAssistant then
          LMsgObj.AddPair('role', 'assistant')
        else
          LMsgObj.AddPair('role', 'user');
        LMsgObj.AddPair('content', BuildContentItemJson(LPromptResult.Messages[LIdx].Content));
        LMessagesArr.AddElement(LMsgObj);
      end;
    except
      LResultObj.Free;
      raise;
    end;
    Result := BuildResultResponse(AIdValue, LResultObj, AIsModern, False);
  finally
    if LOwnsArgs then
      LArgs.Free;
  end;
end;

function IsLegacyProtocolVersionHeader(const AVersion: string): Boolean;
begin
  Result := (AVersion = '2024-11-05') or (AVersion = '2025-03-26') or
            (AVersion = '2025-06-18') or (AVersion = '2025-11-25');
end;

function TAefosMCPEngine.ProcessFrameStatus(const AFrame: string;
  const ARequest: TAefosMCPRequestContext; out AHttpStatus: Integer): string;
var
  LRootVal: TJSONValue;
  LRootObj: TJSONObject;
  LJsonRpc: string;
  LIdVal: TJSONValue;
  LHasId: Boolean;
  LMethod: string;
  LParamsVal: TJSONValue;
  LParamsObj: TJSONObject;
  LMetaVal: TJSONValue;
  LMetaObj: TJSONObject;
  LMetaVerVal: TJSONValue;
  LMetaVer: string;
  LHasMetaVersion: Boolean;
  LIsModern: Boolean;
  LClientCapsVal: TJSONValue;
  LErrorCode: Integer;
  LErrData: TJSONObject;
  LSuppArr: TJSONArray;
  LMetricsEnabled: Boolean;
begin
  AHttpStatus := 200;
  LErrorCode := 0;
  LMetricsEnabled := GetMetricsEnabled;

  if Trim(AFrame) = '' then
  begin
    if LMetricsEnabled then
      FMetrics.RecordInvalidRequest;
    Exit(BuildErrorResponse(nil, AEFOS_MCP_ERR_PARSE, 'Parse error: empty frame'));
  end;

  LRootVal := TJSONObject.ParseJSONValue(AFrame);
  if not Assigned(LRootVal) then
  begin
    if LMetricsEnabled then
      FMetrics.RecordInvalidRequest;
    Exit(BuildErrorResponse(nil, AEFOS_MCP_ERR_PARSE, 'Parse error: invalid JSON'));
  end;

  try
    if not (LRootVal is TJSONObject) then
    begin
      if LMetricsEnabled then
        FMetrics.RecordInvalidRequest;
      Exit(BuildErrorResponse(nil, AEFOS_MCP_ERR_INVALID_REQUEST, 'Invalid Request: root must be an object'));
    end;

    LRootObj := TJSONObject(LRootVal);
    LIdVal := LRootObj.GetValue('id');
    LHasId := Assigned(LIdVal);

    if Assigned(LRootObj.GetValue('jsonrpc')) then
    begin
      if (not LRootObj.TryGetString('jsonrpc', LJsonRpc)) or (LJsonRpc <> '2.0') then
      begin
        if LMetricsEnabled then
          FMetrics.RecordInvalidRequest;
        Exit(BuildErrorResponse(LIdVal, AEFOS_MCP_ERR_INVALID_REQUEST, 'Invalid Request: jsonrpc must be "2.0"'));
      end;
    end;

    if (not LRootObj.TryGetString('method', LMethod)) or (Trim(LMethod) = '') then
    begin
      if LMetricsEnabled then
        FMetrics.RecordInvalidRequest;
      Exit(BuildErrorResponse(LIdVal, AEFOS_MCP_ERR_INVALID_REQUEST, 'Invalid Request: missing or invalid method'));
    end;

    if LMetricsEnabled then
      FMetrics.RecordRequest(LMethod);

    LParamsVal := LRootObj.GetValue('params');
    if Assigned(LParamsVal) and (LParamsVal is TJSONObject) then
      LParamsObj := TJSONObject(LParamsVal)
    else
      LParamsObj := nil;

    if LMethod = 'notifications/initialized' then
    begin
      if LHasId then
        Result := BuildResultResponse(LIdVal, TJSONObject.Create)
      else
      begin
        Result := '';
        AHttpStatus := 202;
      end;
      Exit;
    end;

    if not LHasId then
    begin
      // JSON-RPC 2.0 notifications receive no response.
      Result := '';
      AHttpStatus := 202;
      Exit;
    end;

    LMetaObj := nil;
    LMetaVerVal := nil;
    LHasMetaVersion := False;
    if Assigned(LParamsObj) then
    begin
      LMetaVal := LParamsObj.GetValue('_meta');
      if Assigned(LMetaVal) and (LMetaVal is TJSONObject) then
      begin
        LMetaObj := TJSONObject(LMetaVal);
        LMetaVerVal := LMetaObj.GetValue('io.modelcontextprotocol/protocolVersion');
        LHasMetaVersion := Assigned(LMetaVerVal);
      end;
    end;

    LIsModern := (LMethod <> 'initialize') and
      (LHasMetaVersion or
       ((ARequest.Transport = 'http') and (ARequest.ProtocolVersionHeader <> '') and
        (not IsLegacyProtocolVersionHeader(ARequest.ProtocolVersionHeader))));

    if not LIsModern then
    begin
      if LMethod = 'initialize' then
        Result := HandleInitialize(LIdVal, LParamsObj)
      else if LMethod = 'ping' then
        Result := HandlePing(LIdVal)
      else if LMethod = 'tools/list' then
        Result := HandleToolsList(LIdVal, ARequest)
      else if LMethod = 'tools/call' then
        Result := HandleToolsCall(LIdVal, LParamsObj, ARequest, False, LErrorCode)
      else if LMethod = 'resources/list' then
        Result := HandleResourcesList(LIdVal, ARequest)
      else if LMethod = 'resources/templates/list' then
        Result := HandleResourcesTemplatesList(LIdVal, ARequest)
      else if LMethod = 'resources/read' then
        Result := HandleResourcesRead(LIdVal, LParamsObj, ARequest, False, LErrorCode)
      else if LMethod = 'prompts/list' then
        Result := HandlePromptsList(LIdVal, ARequest)
      else if LMethod = 'prompts/get' then
        Result := HandlePromptsGet(LIdVal, LParamsObj, ARequest, False, LErrorCode)
      else
        Result := BuildErrorResponse(LIdVal, AEFOS_MCP_ERR_METHOD_NOT_FOUND,
          Format('Method not found: %s', [LMethod]));
      Exit;
    end;

    // Modern request (2026-07-28):
    // 1. Version check
    if not LHasMetaVersion then
      Result := BuildErrorResponseEx(LIdVal, AEFOS_MCP_ERR_HEADER_MISMATCH,
        'MCP-Protocol-Version header does not match the request body', nil, True, LErrorCode)
    else
    begin
      if AefosMCPIsJsonString(LMetaVerVal) then
        LMetaVer := TJSONString(LMetaVerVal).Value
      else
        LMetaVer := '';

      if (not AefosMCPIsJsonString(LMetaVerVal)) or (LMetaVer <> AEFOS_MCP_PROTOCOL_VERSION_2026) then
      begin
        LSuppArr := TJSONArray.Create;
        LSuppArr.Add(AEFOS_MCP_PROTOCOL_VERSION_2026);
        LSuppArr.Add(AEFOS_MCP_PROTOCOL_VERSION);
        LErrData := TJSONObject.Create;
        LErrData.AddPair('supported', LSuppArr);
        LErrData.AddPair('requested', LMetaVer);
        Result := BuildErrorResponseEx(LIdVal, AEFOS_MCP_ERR_UNSUPPORTED_VERSION,
          'Unsupported protocol version', LErrData, True, LErrorCode);
      end
      // 2. HTTP header check (only when Transport = 'http')
      else if (ARequest.Transport = 'http') and
        ((ARequest.ProtocolVersionHeader = '') or (ARequest.ProtocolVersionHeader <> LMetaVer)) then
      begin
        Result := BuildErrorResponseEx(LIdVal, AEFOS_MCP_ERR_HEADER_MISMATCH,
          'MCP-Protocol-Version header does not match the request body', nil, True, LErrorCode);
      end
      else
      begin
        // 3. clientCapabilities check
        LClientCapsVal := LMetaObj.GetValue('io.modelcontextprotocol/clientCapabilities');
        if (not Assigned(LClientCapsVal)) or (not (LClientCapsVal is TJSONObject)) then
        begin
          Result := BuildErrorResponseEx(LIdVal, AEFOS_MCP_ERR_INVALID_PARAMS,
            'Missing required _meta field: io.modelcontextprotocol/clientCapabilities', nil, True, LErrorCode);
        end
        // 4. cursor check on list methods
        else if ((LMethod = 'tools/list') or (LMethod = 'prompts/list') or
                 (LMethod = 'resources/list') or (LMethod = 'resources/templates/list')) and
                Assigned(LParamsObj) and Assigned(LParamsObj.GetValue('cursor')) then
        begin
          Result := BuildErrorResponseEx(LIdVal, AEFOS_MCP_ERR_INVALID_PARAMS,
            'Invalid cursor', nil, True, LErrorCode);
        end
        else
        begin
          // 5. dispatch
          if LMethod = 'server/discover' then
            Result := HandleServerDiscover(LIdVal)
          else if LMethod = 'tools/list' then
            Result := HandleToolsList(LIdVal, ARequest, True)
          else if LMethod = 'tools/call' then
            Result := HandleToolsCall(LIdVal, LParamsObj, ARequest, True, LErrorCode)
          else if LMethod = 'resources/list' then
            Result := HandleResourcesList(LIdVal, ARequest, True)
          else if LMethod = 'resources/templates/list' then
            Result := HandleResourcesTemplatesList(LIdVal, ARequest, True)
          else if LMethod = 'resources/read' then
            Result := HandleResourcesRead(LIdVal, LParamsObj, ARequest, True, LErrorCode)
          else if LMethod = 'prompts/list' then
            Result := HandlePromptsList(LIdVal, ARequest, True)
          else if LMethod = 'prompts/get' then
            Result := HandlePromptsGet(LIdVal, LParamsObj, ARequest, True, LErrorCode)
          else
            Result := BuildErrorResponseEx(LIdVal, AEFOS_MCP_ERR_METHOD_NOT_FOUND,
              Format('Method not found: %s', [LMethod]), nil, True, LErrorCode);
        end;
      end;
    end;

    if Result = '' then
      AHttpStatus := 202
    else if LErrorCode <> 0 then
    begin
      if (LErrorCode = AEFOS_MCP_ERR_PARSE) or
         (LErrorCode = AEFOS_MCP_ERR_INVALID_REQUEST) or
         (LErrorCode = AEFOS_MCP_ERR_INVALID_PARAMS) or
         (LErrorCode = AEFOS_MCP_ERR_HEADER_MISMATCH) or
         (LErrorCode = AEFOS_MCP_ERR_MISSING_CLIENT_CAPABILITY) or
         (LErrorCode = AEFOS_MCP_ERR_UNSUPPORTED_VERSION) then
        AHttpStatus := 400
      else if LErrorCode = AEFOS_MCP_ERR_METHOD_NOT_FOUND then
        AHttpStatus := 404
      else
        AHttpStatus := 200;
    end
    else
      AHttpStatus := 200;
  finally
    LRootVal.Free;
  end;
end;

function TAefosMCPEngine.ProcessFrame(const AFrame: string;
  const ARequest: TAefosMCPRequestContext): string;
var
  LStatus: Integer;
begin
  Result := ProcessFrameStatus(AFrame, ARequest, LStatus);
end;

end.
