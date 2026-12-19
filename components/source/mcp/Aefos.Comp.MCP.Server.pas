unit Aefos.Comp.MCP.Server;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  {$IFDEF FPC}
  Windows,
  {$ELSE}
  Winapi.Windows,
  {$ENDIF}
  SyncObjs,
  Generics.Collections,
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Tls,
  Aefos.Comp.MCP.Metrics,
  Aefos.Comp.MCP.Engine,
  Aefos.Comp.MCP.Http.Dispatch,
  Aefos.Comp.MCP.Transport.Http,
  Aefos.Comp.MCP.Transport.Stdio,
  Aefos.Comp.MCP.Provision;

type
  TAefosMCPAuthenticateEvent = procedure(Sender: TObject;
    const ARequest: TAefosMCPRequestContext; var APrincipal: string;
    var AAllowed: Boolean) of object;

  TAefosMCPAuthorizeToolEvent = procedure(Sender: TObject;
    const AToolName: string; const AContext: IAefosMCPToolContext;
    var AAllowed: Boolean; var AReason: string) of object;

  TAefosMCPAuditEvent = procedure(Sender: TObject;
    const AEntry: TAefosMCPAuditEntry) of object;

  TAefosMCPResolveScopesEvent = procedure(Sender: TObject;
    const ARequest: TAefosMCPRequestContext; const APrincipal: string;
    var AScopes: string) of object;

  TAefosMCPUserItem = class(TCollectionItem)
  private
    FName: string;
    FToken: string;
    FScopes: string;
    FEnabled: Boolean;
  protected
    // See Aefos.Comp.MCP.Guards.pas for why.
    {$IFDEF FPC}
    function GetDisplayName: AnsiString; override;
    {$ELSE}
    function GetDisplayName: string; override;
    {$ENDIF}
  public
    constructor Create(Collection: TCollection); override;
    procedure Assign(Source: TPersistent); override;
  published
    property Name: string read FName write FName;
    property Token: string read FToken write FToken;
    property Scopes: string read FScopes write FScopes;
    property Enabled: Boolean read FEnabled write FEnabled default True;
  end;

  TAefosMCPUserCollection = class(TOwnedCollection)
  private
    function GetItem(Index: Integer): TAefosMCPUserItem;
    procedure SetItem(Index: Integer; const AValue: TAefosMCPUserItem);
  public
    constructor Create(AOwner: TPersistent);
    function Add: TAefosMCPUserItem;
    property Items[Index: Integer]: TAefosMCPUserItem read GetItem write SetItem; default;
  end;

  TAefosMCPUserSnapshot = record
    Name: string;
    Token: string;
    Scopes: string;
  end;

  TAefosMCPOAuthSettings = class(TPersistent)
  private
    FEnabled: Boolean;
    FResourceUri: string;
    FAuthorizationServers: TStrings;
    FScopesSupported: string;
    FRequiredScopes: string;
    FExpectedIssuer: string;
    FRequireExpiration: Boolean;
    FClockSkewSeconds: Integer;
    procedure SetAuthorizationServers(const AValue: TStrings);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Assign(Source: TPersistent); override;
  published
    property Enabled: Boolean read FEnabled write FEnabled default False;
    property ResourceUri: string read FResourceUri write FResourceUri;
    property AuthorizationServers: TStrings read FAuthorizationServers write SetAuthorizationServers;
    property ScopesSupported: string read FScopesSupported write FScopesSupported;
    property RequiredScopes: string read FRequiredScopes write FRequiredScopes;
    property ExpectedIssuer: string read FExpectedIssuer write FExpectedIssuer;
    property RequireExpiration: Boolean read FRequireExpiration write FRequireExpiration default True;
    property ClockSkewSeconds: Integer read FClockSkewSeconds write FClockSkewSeconds default 60;
  end;

  TAefosMCPOAuthSnapshot = record
    Enabled: Boolean;
    CanonicalResourceUri: string;
    MetadataUrl: string;
    MetadataPath: string;
    AuthorizationServers: TArray<string>;
    ScopesSupportedTokens: TArray<string>;
    RequiredScopes: string;
    ScopeHint: string;
    ExpectedIssuer: string;
    RequireExpiration: Boolean;
    ClockSkewSeconds: Integer;
    TokenValidator: IAefosMCPTokenValidator;
    ServerName: string;
  end;

  TAefosMCPTlsSettings = class(TPersistent)
  private
    FEnabled: Boolean;
    FCertificateFile: string;
    FCertificatePassword: string;
    FCertificateThumbprint: string;
    FCertificateStore: string;
    FStoreLocation: TAefosMCPTlsStoreLocation;
  public
    constructor Create;
    procedure Assign(Source: TPersistent); override;
  published
    property Enabled: Boolean read FEnabled write FEnabled default False;
    property CertificateFile: string read FCertificateFile write FCertificateFile;
    property CertificatePassword: string read FCertificatePassword write FCertificatePassword;
    property CertificateThumbprint: string read FCertificateThumbprint write FCertificateThumbprint;
    property CertificateStore: string read FCertificateStore write FCertificateStore;
    property StoreLocation: TAefosMCPTlsStoreLocation read FStoreLocation write FStoreLocation default tslCurrentUser;
  end;

  TAefosMCPServer = class(TComponent)
  private
    FEngine: TAefosMCPEngine;
    FCustomTransport: IAefosMCPTransport;
    FActiveTransport: IAefosMCPTransport;
    FHostedProcessor: IAefosMCPHttpRequestProcessor;
    FHostedLock: TCriticalSection;
    FBridgeObj: TObject;
    FBridgeKeepAlive: IInterface;
    FServerName: string;
    FServerVersion: string;
    FInstructions: string;
    FCacheTtlMs: Integer;
    FCachePublic: Boolean;
    FToolCacheMaxEntries: Integer;
    FMetricsEnabled: Boolean;
    FMetricsPath: string;
    FMetricsToken: string;
    FHost: string;
    FPort: Word;
    FEndpointPath: string;
    FAllowedOrigins: string;
    FAuthToken: string;
    FAllowUnauthenticatedNetwork: Boolean;
    FUsers: TAefosMCPUserCollection;
    FUsersLock: TCriticalSection;
    FUserSnapshot: TArray<TAefosMCPUserSnapshot>;
    FOAuth: TAefosMCPOAuthSettings;
    FOAuthSnapshot: TAefosMCPOAuthSnapshot;
    FTls: TAefosMCPTlsSettings;
    FTlsProvider: IAefosMCPTlsProvider;
    FTokenValidator: IAefosMCPTokenValidator;
    FUnixTimeProvider: TAefosMCPUnixTimeFunc;
    FTransportKind: TAefosMCPTransportKind;
    FStdioArguments: TStrings;
    FActive: Boolean;
    FStreamedActive: Boolean;
    FMarshalToMainThread: Boolean;
    FPermissionPolicy: TAefosMCPPermissionPolicy;
    FPermissionGuardObj: TObject;
    FPermissionGuardIntf: IAefosMCPToolGuard;
    FOnAuthenticate: TAefosMCPAuthenticateEvent;
    FOnAuthorizeTool: TAefosMCPAuthorizeToolEvent;
    FOnAudit: TAefosMCPAuditEvent;
    FOnRequestPermission: TAefosMCPRequestPermissionEvent;
    FOnResolveScopes: TAefosMCPResolveScopesEvent;
    FOnValidateToken: TAefosMCPValidateTokenEvent;
    procedure SetUsers(const AValue: TAefosMCPUserCollection);
    procedure SetOAuth(const AValue: TAefosMCPOAuthSettings);
    procedure SetTls(const AValue: TAefosMCPTlsSettings);
    function HasEnabledUser: Boolean;
    procedure ValidateUsers;
    procedure ValidateOAuth;
    function GetCurrentUnixTime: Int64;
    function TryMatchStaticCredentials(const ARequest: TAefosMCPRequestContext;
      const ASnapshot: TArray<TAefosMCPUserSnapshot>;
      out APrincipal, AScopes: string): Boolean;
    procedure SetServerName(const AValue: string);
    procedure SetServerVersion(const AValue: string);
    procedure SetInstructions(const AValue: string);
    procedure SetCacheTtlMs(AValue: Integer);
    procedure SetCachePublic(AValue: Boolean);
    procedure SetToolCacheMaxEntries(AValue: Integer);
    procedure SetMetricsEnabled(AValue: Boolean);
    function GetMetrics: TAefosMCPMetrics;
    procedure ValidateMetrics;
    function DoTryHandleMetricsRequest(const APath, AMethod, AOrigin, ABearerToken: string;
      out AStatusCode: Integer; out AContentType, ABody, AAllow, AWwwAuthenticate: string): Boolean;
    procedure SetHost(const AValue: string);
    procedure SetPort(AValue: Word);
    procedure SetEndpointPath(const AValue: string);
    procedure SetStdioArguments(const AValue: TStrings);
    procedure SetActive(AValue: Boolean);
    procedure SetPermissionPolicy(AValue: TAefosMCPPermissionPolicy);
    procedure SetOnRequestPermission(const AValue: TAefosMCPRequestPermissionEvent);
    function GetActive: Boolean;
    function HandleTransportFrame(const AFrame: string;
      const ARequest: TAefosMCPRequestContext): string;
    function HandleTransportFrameStatus(const AFrame: string;
      const ARequest: TAefosMCPRequestContext; out AHttpStatus: Integer): string;
    procedure DoMarshalToMainThread(const AProc: TAefosMCPMainThreadProc);
    function DoAuthenticate(const ARequest: TAefosMCPRequestContext;
      out APrincipal: string): Boolean;
    function DoAuthenticateWithScopes(const ARequest: TAefosMCPRequestContext;
      out APrincipal, AScopes: string): Boolean;
    function DoAuthenticateHttp(const ARequest: TAefosMCPRequestContext;
      out APrincipal, AScopes, AChallenge: string; out AHttpStatus: Integer): Boolean;
    function DoTryGetResourceMetadata(const APath: string; out AJson: string): Boolean;
    function DoAuthorizeTool(const AToolName: string;
      const AContext: IAefosMCPToolContext; out AReason: string): Boolean;
    procedure DoRecordAudit(const AEntry: TAefosMCPAuditEntry);
  protected
    procedure Loaded; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Start;
    procedure Stop;
    procedure ReloadUsers;
    procedure ReloadOAuth;
    procedure RunUntilClosed;
    procedure ValidateRegisteredTools;
    procedure RegisterTool(const ATool: IAefosMCPTool);
    procedure UnregisterTool(const AName: string);
    procedure RegisterResource(const AResource: IAefosMCPResource);
    procedure UnregisterResource(const AUri: string);
    procedure RegisterResourceTemplate(const ATemplate: IAefosMCPResourceTemplate);
    procedure UnregisterResourceTemplate(const AUriTemplate: string);
    procedure RegisterPrompt(const APrompt: IAefosMCPPrompt);
    procedure UnregisterPrompt(const AName: string);
    procedure AddGuard(const AGuard: IAefosMCPToolGuard);
    procedure RemoveGuard(const AName: string);
    procedure SetToolRiskLevel(const AToolName: string; ARiskLevel: TAefosMCPRiskLevel);
    procedure ResetSessionPermissions;
    procedure ClearToolCache;
    procedure InvalidateToolCache(const AToolName: string);
    function ProcessFrame(const AFrame: string;
      const ARequest: TAefosMCPRequestContext): string; overload;
    function ProcessFrame(const AFrame: string): string; overload;
    procedure ProcessHttpRequest(const ARequest: TAefosMCPHttpRequest;
      out AResponse: TAefosMCPHttpResponse);
    function HandlesHttpPath(const APath: string): Boolean;
    procedure SetCustomTransport(const ATransport: IAefosMCPTransport);
    function GetEndpointUrl: string;
    function BuildClientConfig(ATarget: TAefosMCPClientTarget;
      const AKeyName: string = ''): string;
    function InstallClientConfig(ATarget: TAefosMCPClientTarget;
      const AKeyName: string = ''; const ACustomFilePath: string = ''): string;
    property Engine: TAefosMCPEngine read FEngine;
    property Metrics: TAefosMCPMetrics read GetMetrics;
    property TokenValidator: IAefosMCPTokenValidator read FTokenValidator write FTokenValidator;
    property UnixTimeProvider: TAefosMCPUnixTimeFunc read FUnixTimeProvider write FUnixTimeProvider;
    property TlsProvider: IAefosMCPTlsProvider read FTlsProvider write FTlsProvider;
  published
    property ServerName: string read FServerName write SetServerName;
    property ServerVersion: string read FServerVersion write SetServerVersion;
    property Instructions: string read FInstructions write SetInstructions;
    property CacheTtlMs: Integer read FCacheTtlMs write SetCacheTtlMs default 0;
    property CachePublic: Boolean read FCachePublic write SetCachePublic default False;
    property ToolCacheMaxEntries: Integer read FToolCacheMaxEntries write SetToolCacheMaxEntries default 1000;
    property MetricsEnabled: Boolean read FMetricsEnabled write SetMetricsEnabled default False;
    property MetricsPath: string read FMetricsPath write FMetricsPath;
    property MetricsToken: string read FMetricsToken write FMetricsToken;
    property Host: string read FHost write SetHost;
    property Port: Word read FPort write SetPort default 8765;
    property EndpointPath: string read FEndpointPath write SetEndpointPath;
    property AllowedOrigins: string read FAllowedOrigins write FAllowedOrigins;
    property AuthToken: string read FAuthToken write FAuthToken;
    property AllowUnauthenticatedNetwork: Boolean read FAllowUnauthenticatedNetwork write FAllowUnauthenticatedNetwork default False;
    property Users: TAefosMCPUserCollection read FUsers write SetUsers;
    property OAuth: TAefosMCPOAuthSettings read FOAuth write SetOAuth;
    property Tls: TAefosMCPTlsSettings read FTls write SetTls;
    property TransportKind: TAefosMCPTransportKind read FTransportKind write FTransportKind default mtkHttp;
    property StdioArguments: TStrings read FStdioArguments write SetStdioArguments;
    property Active: Boolean read GetActive write SetActive default False;
    property MarshalToMainThread: Boolean read FMarshalToMainThread write FMarshalToMainThread default True;
    property PermissionPolicy: TAefosMCPPermissionPolicy read FPermissionPolicy write SetPermissionPolicy default mppAllowAll;
    property OnAuthenticate: TAefosMCPAuthenticateEvent read FOnAuthenticate write FOnAuthenticate;
    property OnAuthorizeTool: TAefosMCPAuthorizeToolEvent read FOnAuthorizeTool write FOnAuthorizeTool;
    property OnAudit: TAefosMCPAuditEvent read FOnAudit write FOnAudit;
    property OnRequestPermission: TAefosMCPRequestPermissionEvent read FOnRequestPermission write SetOnRequestPermission;
    property OnResolveScopes: TAefosMCPResolveScopesEvent read FOnResolveScopes write FOnResolveScopes;
    property OnValidateToken: TAefosMCPValidateTokenEvent read FOnValidateToken write FOnValidateToken;
  end;

implementation

uses
  Aefos.Comp.MCP.Guards.Permission,
  Aefos.Comp.MCP.Tls.Schannel;

type
  TAefosMCPServerBridge = class(TInterfacedObject,
    IAefosMCPAuthenticator, IAefosMCPAuthenticatorEx,
    IAefosMCPHttpAuthenticator, IAefosMCPResourceMetadataProvider,
    IAefosMCPMetricsEndpointProvider,
    IAefosMCPAuthorizer, IAefosMCPAuditSink)
  private
    FServer: TAefosMCPServer;
  public
    constructor Create(AServer: TAefosMCPServer);
    procedure Detach;
    function Authenticate(const ARequest: TAefosMCPRequestContext; out APrincipal: string): Boolean;
    function AuthenticateWithScopes(const ARequest: TAefosMCPRequestContext; out APrincipal, AScopes: string): Boolean;
    function AuthenticateHttp(const ARequest: TAefosMCPRequestContext;
      out APrincipal, AScopes, AChallenge: string; out AHttpStatus: Integer): Boolean;
    function TryGetResourceMetadata(const APath: string; out AJson: string): Boolean;
    function TryHandleMetricsRequest(const APath, AMethod, AOrigin, ABearerToken: string;
      out AStatusCode: Integer; out AContentType, ABody, AAllow, AWwwAuthenticate: string): Boolean;
    function AuthorizeTool(const AToolName: string; const AContext: IAefosMCPToolContext; out AReason: string): Boolean;
    procedure RecordCall(const AEntry: TAefosMCPAuditEntry);
  end;

function IsLoopbackHost(const AHost: string): Boolean;
var
  LTrimmed: string;
begin
  LTrimmed := Trim(AHost);
  Result := (LTrimmed = '') or SameText(LTrimmed, 'localhost') or
    (Copy(LTrimmed, 1, 4) = '127.');
end;

function ConstantTimeEquals(const A, B: string): Boolean;
var
  LLenA: Integer;
  LLenB: Integer;
  LMaxLen: Integer;
  LIdx: Integer;
  LDiff: Integer;
  LChA: Word;
  LChB: Word;
begin
  LLenA := Length(A);
  LLenB := Length(B);
  LDiff := LLenA xor LLenB;
  if LLenA > LLenB then
    LMaxLen := LLenA
  else
    LMaxLen := LLenB;
  for LIdx := 1 to LMaxLen do
  begin
    if LIdx <= LLenA then
      LChA := Ord(A[LIdx])
    else
      LChA := 0;
    if LIdx <= LLenB then
      LChB := Ord(B[LIdx])
    else
      LChB := 0;
    LDiff := LDiff or (LChA xor LChB);
  end;
  Result := LDiff = 0;
end;

{ TAefosMCPServerBridge }

constructor TAefosMCPServerBridge.Create(AServer: TAefosMCPServer);
begin
  inherited Create;
  FServer := AServer;
end;

procedure TAefosMCPServerBridge.Detach;
begin
  FServer := nil;
end;

function TAefosMCPServerBridge.Authenticate(const ARequest: TAefosMCPRequestContext;
  out APrincipal: string): Boolean;
var
  LUnusedScopes: string;
begin
  Result := AuthenticateWithScopes(ARequest, APrincipal, LUnusedScopes);
end;

function TAefosMCPServerBridge.AuthenticateWithScopes(const ARequest: TAefosMCPRequestContext;
  out APrincipal, AScopes: string): Boolean;
begin
  if Assigned(FServer) then
    Result := FServer.DoAuthenticateWithScopes(ARequest, APrincipal, AScopes)
  else
  begin
    APrincipal := '';
    AScopes := '';
    Result := False;
  end;
end;

function TAefosMCPServerBridge.AuthenticateHttp(const ARequest: TAefosMCPRequestContext;
  out APrincipal, AScopes, AChallenge: string; out AHttpStatus: Integer): Boolean;
begin
  if Assigned(FServer) then
    Result := FServer.DoAuthenticateHttp(ARequest, APrincipal, AScopes, AChallenge, AHttpStatus)
  else
  begin
    APrincipal := '';
    AScopes := '';
    AChallenge := 'Bearer';
    AHttpStatus := 401;
    Result := False;
  end;
end;

function TAefosMCPServerBridge.TryGetResourceMetadata(const APath: string;
  out AJson: string): Boolean;
begin
  if Assigned(FServer) then
    Result := FServer.DoTryGetResourceMetadata(APath, AJson)
  else
  begin
    AJson := '';
    Result := False;
  end;
end;

function TAefosMCPServerBridge.TryHandleMetricsRequest(const APath, AMethod,
  AOrigin, ABearerToken: string; out AStatusCode: Integer; out AContentType,
  ABody, AAllow, AWwwAuthenticate: string): Boolean;
begin
  if Assigned(FServer) then
    Result := FServer.DoTryHandleMetricsRequest(APath, AMethod, AOrigin,
      ABearerToken, AStatusCode, AContentType, ABody, AAllow, AWwwAuthenticate)
  else
    Result := False;
end;

function TAefosMCPServerBridge.AuthorizeTool(const AToolName: string;
  const AContext: IAefosMCPToolContext; out AReason: string): Boolean;
begin
  if Assigned(FServer) then
    Result := FServer.DoAuthorizeTool(AToolName, AContext, AReason)
  else
  begin
    AReason := 'Server detached';
    Result := False;
  end;
end;

procedure TAefosMCPServerBridge.RecordCall(const AEntry: TAefosMCPAuditEntry);
begin
  if Assigned(FServer) then
    FServer.DoRecordAudit(AEntry);
end;

{ TAefosMCPUserItem }

constructor TAefosMCPUserItem.Create(Collection: TCollection);
begin
  inherited Create(Collection);
  FEnabled := True;
end;

procedure TAefosMCPUserItem.Assign(Source: TPersistent);
var
  LSrc: TAefosMCPUserItem;
begin
  if Source is TAefosMCPUserItem then
  begin
    LSrc := TAefosMCPUserItem(Source);
    FName := LSrc.Name;
    FToken := LSrc.Token;
    FScopes := LSrc.Scopes;
    FEnabled := LSrc.Enabled;
    Changed(False);
  end
  else
    inherited Assign(Source);
end;

{$IFDEF FPC}
function TAefosMCPUserItem.GetDisplayName: AnsiString;
{$ELSE}
function TAefosMCPUserItem.GetDisplayName: string;
{$ENDIF}
begin
  if FName <> '' then
    Result := FName
  else
    Result := inherited GetDisplayName;
end;

{ TAefosMCPUserCollection }

constructor TAefosMCPUserCollection.Create(AOwner: TPersistent);
begin
  inherited Create(AOwner, TAefosMCPUserItem);
end;

function TAefosMCPUserCollection.Add: TAefosMCPUserItem;
begin
  Result := TAefosMCPUserItem(inherited Add);
end;

function TAefosMCPUserCollection.GetItem(Index: Integer): TAefosMCPUserItem;
begin
  Result := TAefosMCPUserItem(inherited GetItem(Index));
end;

procedure TAefosMCPUserCollection.SetItem(Index: Integer; const AValue: TAefosMCPUserItem);
begin
  inherited SetItem(Index, AValue);
end;

{ TAefosMCPOAuthSettings }

constructor TAefosMCPOAuthSettings.Create;
begin
  inherited Create;
  FEnabled := False;
  FResourceUri := '';
  FAuthorizationServers := TStringList.Create;
  FScopesSupported := '';
  FRequiredScopes := '';
  FExpectedIssuer := '';
  FRequireExpiration := True;
  FClockSkewSeconds := 60;
end;

destructor TAefosMCPOAuthSettings.Destroy;
begin
  FreeAndNil(FAuthorizationServers);
  inherited Destroy;
end;

procedure TAefosMCPOAuthSettings.SetAuthorizationServers(const AValue: TStrings);
begin
  if Assigned(AValue) then
    FAuthorizationServers.Assign(AValue)
  else
    FAuthorizationServers.Clear;
end;

procedure TAefosMCPOAuthSettings.Assign(Source: TPersistent);
var
  LSrc: TAefosMCPOAuthSettings;
begin
  if Source is TAefosMCPOAuthSettings then
  begin
    LSrc := TAefosMCPOAuthSettings(Source);
    FEnabled := LSrc.Enabled;
    FResourceUri := LSrc.ResourceUri;
    FAuthorizationServers.Assign(LSrc.AuthorizationServers);
    FScopesSupported := LSrc.ScopesSupported;
    FRequiredScopes := LSrc.RequiredScopes;
    FExpectedIssuer := LSrc.ExpectedIssuer;
    FRequireExpiration := LSrc.RequireExpiration;
    FClockSkewSeconds := LSrc.ClockSkewSeconds;
  end
  else
    inherited Assign(Source);
end;

{ TAefosMCPTlsSettings }

constructor TAefosMCPTlsSettings.Create;
begin
  inherited Create;
  FEnabled := False;
  FCertificateFile := '';
  FCertificatePassword := '';
  FCertificateThumbprint := '';
  FCertificateStore := 'MY';
  FStoreLocation := tslCurrentUser;
end;

procedure TAefosMCPTlsSettings.Assign(Source: TPersistent);
var
  LSrc: TAefosMCPTlsSettings;
begin
  if Source is TAefosMCPTlsSettings then
  begin
    LSrc := TAefosMCPTlsSettings(Source);
    FEnabled := LSrc.Enabled;
    FCertificateFile := LSrc.CertificateFile;
    FCertificatePassword := LSrc.CertificatePassword;
    FCertificateThumbprint := LSrc.CertificateThumbprint;
    FCertificateStore := LSrc.CertificateStore;
    FStoreLocation := LSrc.StoreLocation;
  end
  else
    inherited Assign(Source);
end;

{ TAefosMCPServer }

constructor TAefosMCPServer.Create(AOwner: TComponent);
var
  LBridge: TAefosMCPServerBridge;
  LPermGuard: TAefosMCPPermissionGuard;
begin
  inherited Create(AOwner);
  FServerName := 'Aefos-ERP-MCP';
  FServerVersion := '1.0.0';
  FInstructions := '';
  FCacheTtlMs := 0;
  FCachePublic := False;
  FToolCacheMaxEntries := 1000;
  FMetricsEnabled := False;
  FMetricsPath := '';
  FMetricsToken := '';
  FHost := '127.0.0.1';
  FPort := 8765;
  FEndpointPath := '/mcp';
  FAllowedOrigins := '';
  FAuthToken := '';
  FAllowUnauthenticatedNetwork := False;
  FUsers := TAefosMCPUserCollection.Create(Self);
  FUsersLock := TCriticalSection.Create;
  FHostedLock := TCriticalSection.Create;
  FOAuth := TAefosMCPOAuthSettings.Create;
  FTls := TAefosMCPTlsSettings.Create;
  FTransportKind := mtkHttp;
  FStdioArguments := TStringList.Create;
  FActive := False;
  FStreamedActive := False;
  FMarshalToMainThread := True;
  FPermissionPolicy := mppAllowAll;

  LBridge := TAefosMCPServerBridge.Create(Self);
  FBridgeObj := LBridge;
  FBridgeKeepAlive := LBridge;

  FEngine := TAefosMCPEngine.Create(FServerName, FServerVersion);
  FEngine.Authorizer := LBridge;
  FEngine.AuditSink := LBridge;
  FEngine.OnMarshalToMainThread := DoMarshalToMainThread;

  LPermGuard := TAefosMCPPermissionGuard.Create(Self, FEngine.GetToolRiskLevel);
  FPermissionGuardObj := LPermGuard;
  FPermissionGuardIntf := LPermGuard;
  FEngine.PermissionGuard := FPermissionGuardIntf;
end;

destructor TAefosMCPServer.Destroy;
begin
  Stop;
  if Assigned(FPermissionGuardObj) then
  begin
    TAefosMCPPermissionGuard(FPermissionGuardObj).Detach;
    FPermissionGuardObj := nil;
  end;
  if Assigned(FBridgeObj) then
  begin
    TAefosMCPServerBridge(FBridgeObj).Detach;
    FBridgeObj := nil;
  end;
  if Assigned(FEngine) then
  begin
    FEngine.PermissionGuard := nil;
    FEngine.Authorizer := nil;
    FEngine.AuditSink := nil;
    FEngine.OnMarshalToMainThread := nil;
    FreeAndNil(FEngine);
  end;
  FPermissionGuardIntf := nil;
  FCustomTransport := nil;
  FActiveTransport := nil;
  FHostedProcessor := nil;
  FBridgeKeepAlive := nil;
  FTokenValidator := nil;
  FOAuthSnapshot.TokenValidator := nil;
  FTlsProvider := nil;
  FreeAndNil(FTls);
  FreeAndNil(FOAuth);
  FreeAndNil(FUsers);
  FreeAndNil(FHostedLock);
  FreeAndNil(FUsersLock);
  FreeAndNil(FStdioArguments);
  inherited Destroy;
end;

procedure TAefosMCPServer.Loaded;
begin
  inherited Loaded;
  if FStreamedActive and (not (csDesigning in ComponentState)) then
  begin
    FStreamedActive := False;
    Start;
  end;
end;

procedure TAefosMCPServer.SetServerName(const AValue: string);
begin
  FServerName := AValue;
  if Assigned(FEngine) then
    FEngine.ServerName := AValue;
end;

procedure TAefosMCPServer.SetServerVersion(const AValue: string);
begin
  FServerVersion := AValue;
  if Assigned(FEngine) then
    FEngine.ServerVersion := AValue;
end;

procedure TAefosMCPServer.SetInstructions(const AValue: string);
begin
  FInstructions := AValue;
  if Assigned(FEngine) then
    FEngine.Instructions := AValue;
end;

procedure TAefosMCPServer.SetCacheTtlMs(AValue: Integer);
begin
  FCacheTtlMs := AValue;
  if Assigned(FEngine) then
    FEngine.CacheTtlMs := AValue;
end;

procedure TAefosMCPServer.SetCachePublic(AValue: Boolean);
begin
  FCachePublic := AValue;
  if Assigned(FEngine) then
    FEngine.CachePublic := AValue;
end;

procedure TAefosMCPServer.SetToolCacheMaxEntries(AValue: Integer);
begin
  if AValue < 0 then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
      'ToolCacheMaxEntries cannot be negative');
  FToolCacheMaxEntries := AValue;
  if Assigned(FEngine) then
    FEngine.ToolCacheMaxEntries := AValue;
end;

procedure TAefosMCPServer.SetMetricsEnabled(AValue: Boolean);
begin
  FMetricsEnabled := AValue;
  if Assigned(FEngine) then
    FEngine.MetricsEnabled := AValue;
end;

function TAefosMCPServer.GetMetrics: TAefosMCPMetrics;
begin
  Result := FEngine.Metrics;
end;

procedure TAefosMCPServer.ValidateMetrics;
var
  LTrimPath: string;
  LEndpoint: string;
begin
  if (FMetricsToken <> '') and (FAuthToken <> '') and
     ConstantTimeEquals(FMetricsToken, FAuthToken) then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
      'MetricsToken must not be equal to AuthToken');

  LTrimPath := Trim(FMetricsPath);
  if LTrimPath <> '' then
  begin
    if not FMetricsEnabled then
      raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
        'MetricsPath cannot be set when MetricsEnabled is False');
    if LTrimPath[1] <> '/' then
      raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
        'MetricsPath must start with "/"');
    LEndpoint := Trim(FEndpointPath);
    if LEndpoint = '' then
      LEndpoint := '/mcp';
    if LTrimPath = LEndpoint then
      raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
        'MetricsPath cannot be equal to EndpointPath');
    if Trim(FMetricsToken) = '' then
      raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
        'MetricsPath requires MetricsToken to be set');
  end;
end;

procedure TAefosMCPServer.SetHost(const AValue: string);
begin
  FHost := AValue;
end;

procedure TAefosMCPServer.SetPort(AValue: Word);
begin
  FPort := AValue;
end;

procedure TAefosMCPServer.SetEndpointPath(const AValue: string);
begin
  FEndpointPath := AValue;
end;

procedure TAefosMCPServer.SetStdioArguments(const AValue: TStrings);
begin
  if Assigned(AValue) then
    FStdioArguments.Assign(AValue)
  else
    FStdioArguments.Clear;
end;

function TAefosMCPServer.GetActive: Boolean;
begin
  if csDesigning in ComponentState then
    Result := FActive
  else if csLoading in ComponentState then
    Result := FStreamedActive
  else if Assigned(FActiveTransport) then
    Result := FActiveTransport.IsRunning
  else
  begin
    FHostedLock.Enter;
    try
      Result := Assigned(FHostedProcessor);
    finally
      FHostedLock.Leave;
    end;
  end;
end;

procedure TAefosMCPServer.SetActive(AValue: Boolean);
begin
  if csLoading in ComponentState then
  begin
    FStreamedActive := AValue;
    Exit;
  end;
  if csDesigning in ComponentState then
  begin
    FActive := AValue;
    Exit;
  end;
  if AValue then
    Start
  else
    Stop;
end;

procedure TAefosMCPServer.ValidateRegisteredTools;
var
  LTools: TList<IAefosMCPTool>;
  LIdx: Integer;
  LTool: IAefosMCPTool;
  LValidator: IAefosMCPToolValidator;
  LToolUi: IAefosMCPToolUi;
  LUiUri: string;
begin
  if not Assigned(FEngine) then
    Exit;

  LTools := FEngine.GetRegisteredTools;
  try
    for LIdx := 0 to LTools.Count - 1 do
    begin
      LTool := LTools[LIdx];
      if Supports(LTool, IAefosMCPToolValidator, LValidator) then
      begin
        if LValidator.IsEnabled and (not LValidator.HasExecuteHandler) then
          raise EAefosMCPMissingHandler.Create(LTool.GetName);
      end;
      if Supports(LTool, IAefosMCPToolUi, LToolUi) then
      begin
        LUiUri := Trim(LToolUi.GetUiResourceUri);
        if LUiUri <> '' then
        begin
          if Copy(LUiUri, 1, 5) <> 'ui://' then
            raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
              'Tool "%s" has invalid UI resource URI "%s": must start with "ui://"',
              [LTool.GetName, LUiUri]);
          if not FEngine.HasResource(LUiUri) then
            raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_RESOURCE_NOT_FOUND,
              'Tool "%s" references missing UI resource "%s"',
              [LTool.GetName, LUiUri]);
        end;
      end;
    end;
  finally
    LTools.Free;
  end;
end;

procedure TAefosMCPServer.Start;
var
  LHttp: TAefosMCPHttpTransport;
  LStdio: TAefosMCPStdioTransport;
  LHosted: TAefosMCPHttpDispatcher;
  LTransport: IAefosMCPTransport;
  LAuth: IAefosMCPAuthenticator;
  LTlsProvider: IAefosMCPTlsProvider;
  LHasCertFile: Boolean;
  LHasCertThumb: Boolean;
  LAlreadyHosted: Boolean;
begin
  if csDesigning in ComponentState then
  begin
    FActive := True;
    Exit;
  end;

  if Assigned(FActiveTransport) then
  begin
    if FActiveTransport.IsRunning then
      Exit;
    FActiveTransport.Stop;
    FActiveTransport := nil;
  end;

  FHostedLock.Enter;
  try
    LAlreadyHosted := Assigned(FHostedProcessor);
  finally
    FHostedLock.Leave;
  end;
  if LAlreadyHosted then
    Exit;

  ValidateRegisteredTools;
  ValidateMetrics;
  ReloadUsers;
  ReloadOAuth;
  LHttp := nil;

  if (not Assigned(FCustomTransport)) and (FTransportKind = mtkHosted) then
  begin
    if (FAuthToken = '') and (not HasEnabledUser) and (not FOAuth.Enabled) and
       (not Assigned(FOnAuthenticate)) and (not FAllowUnauthenticatedNetwork) then
    begin
      raise EAefosMCPInsecureBinding.Create(
        'Refusing to start unauthenticated MCP server in hosted mode. ' +
        'Set AuthToken, configure Users, enable OAuth, assign OnAuthenticate, or set AllowUnauthenticatedNetwork to True.');
    end;
    if FTls.Enabled then
      raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
        'TLS is handled by the host (IIS/Apache) when TransportKind is mtkHosted; set Tls.Enabled to False');
    if IsLibrary and FMarshalToMainThread then
      raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
        'MarshalToMainThread must be False when the server is hosted inside IIS or Apache (there is no main-thread message loop)');

    LHosted := TAefosMCPHttpDispatcher.Create;
    LHosted.EndpointPath := FEndpointPath;
    LHosted.AllowedOrigins := FAllowedOrigins;
    LHosted.SetFrameHandler(HandleTransportFrame);
    LHosted.SetFrameStatusHandler(HandleTransportFrameStatus);
    LHosted.SetAuthenticator(TAefosMCPServerBridge(FBridgeObj));

    FHostedLock.Enter;
    try
      FHostedProcessor := LHosted;
    finally
      FHostedLock.Leave;
    end;
    FActive := True;
    Exit;
  end;

  if (not Assigned(FCustomTransport)) and (FTransportKind = mtkHttp) and
    (not IsLoopbackHost(FHost)) and (FAuthToken = '') and
    (not HasEnabledUser) and (not FOAuth.Enabled) and
    (not Assigned(FOnAuthenticate)) and (not FAllowUnauthenticatedNetwork) then
  begin
    raise EAefosMCPInsecureBinding.CreateFmt(
      'Refusing to bind unauthenticated MCP server to non-loopback host "%s". ' +
      'Set AuthToken, configure Users, enable OAuth, assign OnAuthenticate, or set AllowUnauthenticatedNetwork to True.',
      [FHost]);
  end;

  if Assigned(FCustomTransport) then
    LTransport := FCustomTransport
  else if FTransportKind = mtkStdio then
  begin
    LStdio := TAefosMCPStdioTransport.Create;
    LTransport := LStdio;
  end
  else
  begin
    LTlsProvider := nil;
    if FTls.Enabled then
    begin
      if Assigned(FTlsProvider) then
        LTlsProvider := FTlsProvider
      else
      begin
        LHasCertFile := Trim(FTls.CertificateFile) <> '';
        LHasCertThumb := Trim(FTls.CertificateThumbprint) <> '';
        if LHasCertFile and LHasCertThumb then
          raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
            'Tls.CertificateFile and Tls.CertificateThumbprint cannot both be set');
        if (not LHasCertFile) and (not LHasCertThumb) then
          raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
            'Tls.Enabled requires CertificateFile or CertificateThumbprint');
        if LHasCertFile then
          LTlsProvider := TAefosMCPSchannelTlsProvider.CreateFromPfx(
            FTls.CertificateFile, FTls.CertificatePassword)
        else
          LTlsProvider := TAefosMCPSchannelTlsProvider.CreateFromStore(
            FTls.CertificateThumbprint, FTls.StoreLocation, FTls.CertificateStore);
      end;
    end;
    LHttp := TAefosMCPHttpTransport.Create;
    LHttp.Host := FHost;
    LHttp.Port := FPort;
    LHttp.EndpointPath := FEndpointPath;
    LHttp.AllowedOrigins := FAllowedOrigins;
    LHttp.SetTlsProvider(LTlsProvider);
    LTransport := LHttp;
  end;

  LAuth := TAefosMCPServerBridge(FBridgeObj);
  LTransport.SetFrameHandler(HandleTransportFrame);
  // Use the object reference: a hard cast of the interface to the class
  // points at the interface table on FPC, not at the object.
  if Assigned(LHttp) then
    LHttp.SetFrameStatusHandler(HandleTransportFrameStatus);
  LTransport.SetAuthenticator(LAuth);
  LTransport.Start;

  if Assigned(LHttp) and (FPort = 0) then
    FPort := LHttp.Port;

  FActiveTransport := LTransport;
  FActive := True;
end;

procedure TAefosMCPServer.Stop;
begin
  if csDesigning in ComponentState then
  begin
    FActive := False;
    Exit;
  end;

  if Assigned(FActiveTransport) then
  begin
    try
      FActiveTransport.Stop;
    finally
      FActiveTransport := nil;
    end;
  end;
  FHostedLock.Enter;
  try
    FHostedProcessor := nil;
  finally
    FHostedLock.Leave;
  end;
  FActive := False;
end;

procedure TAefosMCPServer.RunUntilClosed;
begin
  while Active do
  begin
    if TThread.CurrentThread.ThreadID = MainThreadID then
      CheckSynchronize(50)
    else
      Sleep(50);
  end;
end;

procedure TAefosMCPServer.SetCustomTransport(const ATransport: IAefosMCPTransport);
var
  LWasRunning: Boolean;
begin
  LWasRunning := Assigned(FActiveTransport) and FActiveTransport.IsRunning;
  if LWasRunning then
    Stop;
  FCustomTransport := ATransport;
  if LWasRunning then
    Start;
end;

function TAefosMCPServer.GetEndpointUrl: string;
begin
  Result := TAefosMCPProvision.BuildEndpointUrl(FHost, FPort, FEndpointPath);
  if FTls.Enabled and (Copy(Result, 1, 7) = 'http://') then
    Result := 'https://' + Copy(Result, 8, MaxInt);
end;

function TAefosMCPServer.BuildClientConfig(ATarget: TAefosMCPClientTarget;
  const AKeyName: string): string;
var
  LKey: string;
begin
  LKey := Trim(AKeyName);
  if LKey = '' then
    LKey := FServerName;
  if FTransportKind = mtkStdio then
    Result := TAefosMCPProvision.BuildStdioClientConfigText(
      ATarget, LKey, ParamStr(0), FStdioArguments, FAuthToken)
  else
    Result := TAefosMCPProvision.BuildClientConfigText(
      ATarget, LKey, GetEndpointUrl, FAuthToken);
end;

function TAefosMCPServer.InstallClientConfig(ATarget: TAefosMCPClientTarget;
  const AKeyName, ACustomFilePath: string): string;
var
  LKey: string;
begin
  LKey := Trim(AKeyName);
  if LKey = '' then
    LKey := FServerName;
  if FTransportKind = mtkStdio then
    Result := TAefosMCPProvision.InstallStdioClientConfig(
      ATarget, LKey, ParamStr(0), FStdioArguments, FAuthToken, ACustomFilePath)
  else
    Result := TAefosMCPProvision.InstallClientConfig(
      ATarget, LKey, GetEndpointUrl, FAuthToken, ACustomFilePath);
end;

procedure TAefosMCPServer.RegisterTool(const ATool: IAefosMCPTool);
begin
  FEngine.RegisterTool(ATool);
end;

procedure TAefosMCPServer.UnregisterTool(const AName: string);
begin
  FEngine.UnregisterTool(AName);
end;

procedure TAefosMCPServer.RegisterResource(const AResource: IAefosMCPResource);
begin
  FEngine.RegisterResource(AResource);
end;

procedure TAefosMCPServer.UnregisterResource(const AUri: string);
begin
  FEngine.UnregisterResource(AUri);
end;

procedure TAefosMCPServer.RegisterResourceTemplate(const ATemplate: IAefosMCPResourceTemplate);
begin
  FEngine.RegisterResourceTemplate(ATemplate);
end;

procedure TAefosMCPServer.UnregisterResourceTemplate(const AUriTemplate: string);
begin
  FEngine.UnregisterResourceTemplate(AUriTemplate);
end;

procedure TAefosMCPServer.RegisterPrompt(const APrompt: IAefosMCPPrompt);
begin
  FEngine.RegisterPrompt(APrompt);
end;

procedure TAefosMCPServer.UnregisterPrompt(const AName: string);
begin
  FEngine.UnregisterPrompt(AName);
end;

procedure TAefosMCPServer.SetPermissionPolicy(AValue: TAefosMCPPermissionPolicy);
begin
  FPermissionPolicy := AValue;
  if Assigned(FPermissionGuardObj) then
    TAefosMCPPermissionGuard(FPermissionGuardObj).Policy := AValue;
end;

procedure TAefosMCPServer.SetOnRequestPermission(
  const AValue: TAefosMCPRequestPermissionEvent);
begin
  FOnRequestPermission := AValue;
  if Assigned(FPermissionGuardObj) then
    TAefosMCPPermissionGuard(FPermissionGuardObj).OnRequestPermission := AValue;
end;

procedure TAefosMCPServer.AddGuard(const AGuard: IAefosMCPToolGuard);
begin
  FEngine.AddGuard(AGuard);
end;

procedure TAefosMCPServer.RemoveGuard(const AName: string);
begin
  FEngine.RemoveGuard(AName);
end;

procedure TAefosMCPServer.SetToolRiskLevel(const AToolName: string;
  ARiskLevel: TAefosMCPRiskLevel);
begin
  FEngine.SetToolRiskLevel(AToolName, ARiskLevel);
  if Assigned(FPermissionGuardObj) then
    TAefosMCPPermissionGuard(FPermissionGuardObj).SetToolRiskLevel(AToolName, ARiskLevel);
end;

procedure TAefosMCPServer.ResetSessionPermissions;
begin
  if Assigned(FPermissionGuardObj) then
    TAefosMCPPermissionGuard(FPermissionGuardObj).ResetSessionApprovals;
end;

procedure TAefosMCPServer.ClearToolCache;
begin
  if Assigned(FEngine) then
    FEngine.ClearToolCache;
end;

procedure TAefosMCPServer.InvalidateToolCache(const AToolName: string);
begin
  if Assigned(FEngine) then
    FEngine.InvalidateToolCache(AToolName);
end;

function TAefosMCPServer.ProcessFrame(const AFrame: string;
  const ARequest: TAefosMCPRequestContext): string;
begin
  Result := FEngine.ProcessFrame(AFrame, ARequest);
end;

function TAefosMCPServer.ProcessFrame(const AFrame: string): string;
var
  LEmptyReq: TAefosMCPRequestContext;
begin
  LEmptyReq.BearerToken := '';
  LEmptyReq.ApiKey := '';
  LEmptyReq.RemoteAddress := '';
  LEmptyReq.Path := FEndpointPath;
  LEmptyReq.Origin := '';
  LEmptyReq.SessionId := '';
  LEmptyReq.Principal := '';
  LEmptyReq.Transport := '';
  LEmptyReq.ProtocolVersionHeader := '';
  LEmptyReq.Scopes := '';
  Result := FEngine.ProcessFrame(AFrame, LEmptyReq);
end;

function TAefosMCPServer.HandleTransportFrame(const AFrame: string;
  const ARequest: TAefosMCPRequestContext): string;
begin
  Result := FEngine.ProcessFrame(AFrame, ARequest);
end;

function TAefosMCPServer.HandleTransportFrameStatus(const AFrame: string;
  const ARequest: TAefosMCPRequestContext; out AHttpStatus: Integer): string;
begin
  Result := FEngine.ProcessFrameStatus(AFrame, ARequest, AHttpStatus);
end;

procedure TAefosMCPServer.DoMarshalToMainThread(const AProc: TAefosMCPMainThreadProc);
begin
  if not Assigned(AProc) then
    Exit;
  if (not FMarshalToMainThread) or (TThread.CurrentThread.ThreadID = MainThreadID) then
    AProc()
  else
    TThread.Synchronize(nil, TThreadMethod(AProc));
end;

procedure TAefosMCPServer.SetUsers(const AValue: TAefosMCPUserCollection);
begin
  if Assigned(AValue) then
    FUsers.Assign(AValue)
  else
    FUsers.Clear;
end;

procedure TAefosMCPServer.SetOAuth(const AValue: TAefosMCPOAuthSettings);
begin
  if Assigned(AValue) then
    FOAuth.Assign(AValue);
end;

procedure TAefosMCPServer.SetTls(const AValue: TAefosMCPTlsSettings);
begin
  if Assigned(AValue) then
    FTls.Assign(AValue);
end;

function TAefosMCPServer.HasEnabledUser: Boolean;
var
  LIdx: Integer;
begin
  for LIdx := 0 to FUsers.Count - 1 do
  begin
    if FUsers[LIdx].Enabled then
      Exit(True);
  end;
  Result := False;
end;

procedure TAefosMCPServer.ValidateUsers;
var
  LIdx: Integer;
  LJ: Integer;
  LUser: TAefosMCPUserItem;
  LOther: TAefosMCPUserItem;
  LTrimmedName: string;
begin
  for LIdx := 0 to FUsers.Count - 1 do
  begin
    LUser := FUsers[LIdx];
    if not LUser.Enabled then
      Continue;
    LTrimmedName := Trim(LUser.Name);
    if LTrimmedName = '' then
      raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
        'Enabled user at index %d has an empty Name', [LIdx]);
    if SameText(LTrimmedName, 'bearer') or
       SameText(LTrimmedName, 'apikey') or
       SameText(LTrimmedName, 'anonymous') then
      raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
        'Enabled user at index %d uses reserved Name "%s"', [LIdx, LUser.Name]);
    if LUser.Token = '' then
      raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
        'Enabled user at index %d ("%s") has an empty Token', [LIdx, LUser.Name]);
    for LJ := LIdx + 1 to FUsers.Count - 1 do
    begin
      LOther := FUsers[LJ];
      if LOther.Enabled then
      begin
        if SameText(LUser.Name, LOther.Name) then
          raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
            'Enabled users at index %d and %d share the same Name ("%s")',
            [LIdx, LJ, LUser.Name]);
        if ConstantTimeEquals(LUser.Token, LOther.Token) then
          raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
            'Enabled users at index %d and %d share the same Token', [LIdx, LJ]);
      end;
    end;
  end;
end;

procedure TAefosMCPServer.ReloadUsers;
var
  LIdx: Integer;
  LCount: Integer;
  LUser: TAefosMCPUserItem;
  LSnapshot: TArray<TAefosMCPUserSnapshot>;
begin
  ValidateUsers;

  LCount := 0;
  for LIdx := 0 to FUsers.Count - 1 do
  begin
    if FUsers[LIdx].Enabled then
      Inc(LCount);
  end;

  SetLength(LSnapshot, LCount);
  LCount := 0;
  for LIdx := 0 to FUsers.Count - 1 do
  begin
    LUser := FUsers[LIdx];
    if LUser.Enabled then
    begin
      LSnapshot[LCount].Name := LUser.Name;
      LSnapshot[LCount].Token := LUser.Token;
      LSnapshot[LCount].Scopes := LUser.Scopes;
      Inc(LCount);
    end;
  end;

  FUsersLock.Enter;
  try
    FUserSnapshot := LSnapshot;
  finally
    FUsersLock.Leave;
  end;
end;

function IsHttpOrHttpsUri(const AUri: string): Boolean;
begin
  Result := SameText(Copy(AUri, 1, 7), 'http://') or
    SameText(Copy(AUri, 1, 8), 'https://');
end;

function HasQuotedHeaderBadChar(const AText: string): Boolean;
begin
  Result := (Pos('"', AText) > 0) or (Pos('\', AText) > 0);
end;

procedure SplitWhitespaceTokens(const AText: string; const AList: TStrings);
var
  LI: Integer;
  LLen: Integer;
  LStart: Integer;
  LCh: Char;
begin
  AList.Clear;
  LLen := Length(AText);
  LI := 1;
  while LI <= LLen do
  begin
    while LI <= LLen do
    begin
      LCh := AText[LI];
      if (LCh = ' ') or (LCh = #9) or (LCh = #13) or (LCh = #10) then
        Inc(LI)
      else
        Break;
    end;
    if LI > LLen then
      Break;
    LStart := LI;
    while LI <= LLen do
    begin
      LCh := AText[LI];
      if (LCh = ' ') or (LCh = #9) or (LCh = #13) or (LCh = #10) then
        Break;
      Inc(LI);
    end;
    AList.Add(Copy(AText, LStart, LI - LStart));
  end;
end;

function BuildOAuth401Challenge(const ASnap: TAefosMCPOAuthSnapshot;
  AInvalidToken: Boolean): string;
begin
  Result := 'Bearer resource_metadata="' + ASnap.MetadataUrl + '"';
  if ASnap.ScopeHint <> '' then
    Result := Result + ', scope="' + ASnap.ScopeHint + '"';
  if AInvalidToken then
    Result := Result + ', error="invalid_token"';
end;

function BuildOAuth403Challenge(const ASnap: TAefosMCPOAuthSnapshot): string;
begin
  Result := 'Bearer error="insufficient_scope", scope="' + ASnap.RequiredScopes +
    '", resource_metadata="' + ASnap.MetadataUrl +
    '", error_description="The access token lacks the scopes required by this server"';
end;

procedure TAefosMCPServer.ValidateOAuth;
var
  LResUri: string;
  LIdx: Integer;
  LServerUri: string;
  LServerCount: Integer;
begin
  LResUri := Trim(FOAuth.ResourceUri);
  if LResUri = '' then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
      'OAuth.ResourceUri cannot be empty when OAuth is enabled');
  if not IsHttpOrHttpsUri(LResUri) then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
      'OAuth.ResourceUri must start with http:// or https://');
  if Pos('#', LResUri) > 0 then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
      'OAuth.ResourceUri cannot contain a fragment (#)');
  if HasQuotedHeaderBadChar(LResUri) then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
      'OAuth.ResourceUri cannot contain quotes or backslashes');

  LServerCount := 0;
  for LIdx := 0 to FOAuth.AuthorizationServers.Count - 1 do
  begin
    LServerUri := Trim(FOAuth.AuthorizationServers[LIdx]);
    if LServerUri = '' then
      Continue;
    if not IsHttpOrHttpsUri(LServerUri) then
      raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
        'OAuth.AuthorizationServers entry at index %d must start with http:// or https://', [LIdx]);
    if HasQuotedHeaderBadChar(LServerUri) then
      raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
        'OAuth.AuthorizationServers entry at index %d cannot contain quotes or backslashes', [LIdx]);
    Inc(LServerCount);
  end;
  if LServerCount = 0 then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
      'OAuth.AuthorizationServers must contain at least one authorization server URL');

  if (not Assigned(FTokenValidator)) and (not Assigned(FOnValidateToken)) then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
      'OAuth requires either TokenValidator or OnValidateToken to be assigned');

  if (FOAuth.ClockSkewSeconds < 0) or (FOAuth.ClockSkewSeconds > 600) then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
      'OAuth.ClockSkewSeconds must be between 0 and 600');

  if HasQuotedHeaderBadChar(FOAuth.ScopesSupported) then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
      'OAuth.ScopesSupported cannot contain quotes or backslashes');
  if HasQuotedHeaderBadChar(FOAuth.RequiredScopes) then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
      'OAuth.RequiredScopes cannot contain quotes or backslashes');
end;

procedure TAefosMCPServer.ReloadOAuth;
var
  LSnap: TAefosMCPOAuthSnapshot;
  LSepPos: Integer;
  LAfter: string;
  LSlashPos: Integer;
  LQueryPos: Integer;
  LAuthEnd: Integer;
  LSchemeAuth: string;
  LRest: string;
  LResPath: string;
  LIdx: Integer;
  LServerUri: string;
  LAuthCount: Integer;
  LTokens: TStringList;
  LScopesJoined: string;
begin
  LSnap.Enabled := False;
  LSnap.CanonicalResourceUri := '';
  LSnap.MetadataUrl := '';
  LSnap.MetadataPath := '';
  SetLength(LSnap.AuthorizationServers, 0);
  SetLength(LSnap.ScopesSupportedTokens, 0);
  LSnap.RequiredScopes := '';
  LSnap.ScopeHint := '';
  LSnap.ExpectedIssuer := '';
  LSnap.RequireExpiration := True;
  LSnap.ClockSkewSeconds := 60;
  LSnap.TokenValidator := nil;
  LSnap.ServerName := '';

  if FOAuth.Enabled then
  begin
    if Assigned(FCustomTransport) or (FTransportKind <> mtkStdio) then
      ValidateOAuth;

    LSnap.Enabled := True;
    LSnap.CanonicalResourceUri := AefosMCPCanonicalResourceUri(FOAuth.ResourceUri);

    LSepPos := Pos('://', LSnap.CanonicalResourceUri);
    if LSepPos > 0 then
    begin
      LAfter := Copy(LSnap.CanonicalResourceUri, LSepPos + 3, MaxInt);
      LSlashPos := Pos('/', LAfter);
      LQueryPos := Pos('?', LAfter);
      if (LSlashPos > 0) and (LQueryPos > 0) then
      begin
        if LSlashPos < LQueryPos then
          LAuthEnd := LSlashPos
        else
          LAuthEnd := LQueryPos;
      end
      else if LSlashPos > 0 then
        LAuthEnd := LSlashPos
      else if LQueryPos > 0 then
        LAuthEnd := LQueryPos
      else
        LAuthEnd := Length(LAfter) + 1;

      LSchemeAuth := Copy(LSnap.CanonicalResourceUri, 1, LSepPos + 2 + LAuthEnd - 1);
      LRest := Copy(LSnap.CanonicalResourceUri, LSepPos + 2 + LAuthEnd, MaxInt);
      LQueryPos := Pos('?', LRest);
      if LQueryPos > 0 then
        LResPath := Copy(LRest, 1, LQueryPos - 1)
      else
        LResPath := LRest;
    end
    else
    begin
      LSchemeAuth := '';
      LResPath := '';
    end;

    LSnap.MetadataPath := '/.well-known/oauth-protected-resource' + LResPath;
    LSnap.MetadataUrl := LSchemeAuth + LSnap.MetadataPath;

    SetLength(LSnap.AuthorizationServers, FOAuth.AuthorizationServers.Count);
    LAuthCount := 0;
    for LIdx := 0 to FOAuth.AuthorizationServers.Count - 1 do
    begin
      LServerUri := Trim(FOAuth.AuthorizationServers[LIdx]);
      if LServerUri <> '' then
      begin
        LSnap.AuthorizationServers[LAuthCount] := LServerUri;
        Inc(LAuthCount);
      end;
    end;
    SetLength(LSnap.AuthorizationServers, LAuthCount);

    LTokens := TStringList.Create;
    try
      SplitWhitespaceTokens(FOAuth.ScopesSupported, LTokens);
      for LIdx := LTokens.Count - 1 downto 0 do
      begin
        if LTokens[LIdx] = 'offline_access' then
          LTokens.Delete(LIdx);
      end;
      SetLength(LSnap.ScopesSupportedTokens, LTokens.Count);
      LScopesJoined := '';
      for LIdx := 0 to LTokens.Count - 1 do
      begin
        LSnap.ScopesSupportedTokens[LIdx] := LTokens[LIdx];
        if LScopesJoined <> '' then
          LScopesJoined := LScopesJoined + ' ';
        LScopesJoined := LScopesJoined + LTokens[LIdx];
      end;
    finally
      LTokens.Free;
    end;

    LSnap.RequiredScopes := Trim(FOAuth.RequiredScopes);
    if LSnap.RequiredScopes <> '' then
      LSnap.ScopeHint := LSnap.RequiredScopes
    else
      LSnap.ScopeHint := LScopesJoined;

    LSnap.ExpectedIssuer := FOAuth.ExpectedIssuer;
    LSnap.RequireExpiration := FOAuth.RequireExpiration;
    LSnap.ClockSkewSeconds := FOAuth.ClockSkewSeconds;
    LSnap.TokenValidator := FTokenValidator;
    LSnap.ServerName := FServerName;
  end;

  FUsersLock.Enter;
  try
    FOAuthSnapshot := LSnap;
  finally
    FUsersLock.Leave;
  end;
end;

function TAefosMCPServer.GetCurrentUnixTime: Int64;
var
  LFileTime: TFileTime;
  LTime64: Int64;
begin
  if Assigned(FUnixTimeProvider) then
    Result := FUnixTimeProvider()
  else
  begin
    GetSystemTimeAsFileTime(LFileTime);
    LTime64 := Int64(LFileTime.dwLowDateTime) or (Int64(LFileTime.dwHighDateTime) shl 32);
    Result := (LTime64 - Int64(116444736000000000)) div 10000000;
  end;
end;

function TAefosMCPServer.TryMatchStaticCredentials(
  const ARequest: TAefosMCPRequestContext;
  const ASnapshot: TArray<TAefosMCPUserSnapshot>;
  out APrincipal, AScopes: string): Boolean;
var
  LIdx: Integer;
begin
  APrincipal := '';
  AScopes := '';
  Result := False;

  for LIdx := 0 to Length(ASnapshot) - 1 do
  begin
    if (ASnapshot[LIdx].Token <> '') and
       (((ARequest.BearerToken <> '') and ConstantTimeEquals(ARequest.BearerToken, ASnapshot[LIdx].Token)) or
        ((ARequest.ApiKey <> '') and ConstantTimeEquals(ARequest.ApiKey, ASnapshot[LIdx].Token))) then
    begin
      APrincipal := ASnapshot[LIdx].Name;
      AScopes := ASnapshot[LIdx].Scopes;
      Exit(True);
    end;
  end;

  if FAuthToken <> '' then
  begin
    if (ARequest.BearerToken <> '') and ConstantTimeEquals(ARequest.BearerToken, FAuthToken) then
    begin
      APrincipal := 'bearer';
      AScopes := '*';
      Exit(True);
    end
    else if (ARequest.ApiKey <> '') and ConstantTimeEquals(ARequest.ApiKey, FAuthToken) then
    begin
      APrincipal := 'apikey';
      AScopes := '*';
      Exit(True);
    end;
  end;
end;

function TAefosMCPServer.DoAuthenticate(const ARequest: TAefosMCPRequestContext;
  out APrincipal: string): Boolean;
var
  LUnusedScopes: string;
begin
  Result := DoAuthenticateWithScopes(ARequest, APrincipal, LUnusedScopes);
end;

function TAefosMCPServer.DoAuthenticateWithScopes(const ARequest: TAefosMCPRequestContext;
  out APrincipal, AScopes: string): Boolean;
var
  LHasEnabledUser: Boolean;
  LSnapshot: TArray<TAefosMCPUserSnapshot>;
begin
  APrincipal := '';
  AScopes := '';
  Result := False;

  if Assigned(FOnAuthenticate) then
  begin
    FOnAuthenticate(Self, ARequest, APrincipal, Result);
    if not Result then
      Exit;
  end
  else
  begin
    FUsersLock.Enter;
    try
      LSnapshot := FUserSnapshot;
    finally
      FUsersLock.Leave;
    end;

    LHasEnabledUser := Length(LSnapshot) > 0;
    Result := TryMatchStaticCredentials(ARequest, LSnapshot, APrincipal, AScopes);

    if not Result then
    begin
      if LHasEnabledUser or (FAuthToken <> '') then
        Exit(False);
      APrincipal := 'anonymous';
      AScopes := '';
      Result := True;
    end;
  end;

  if Assigned(FOnResolveScopes) then
    FOnResolveScopes(Self, ARequest, APrincipal, AScopes);
end;

function TAefosMCPServer.DoAuthenticateHttp(const ARequest: TAefosMCPRequestContext;
  out APrincipal, AScopes, AChallenge: string; out AHttpStatus: Integer): Boolean;
var
  LUserSnap: TArray<TAefosMCPUserSnapshot>;
  LOAuthSnap: TAefosMCPOAuthSnapshot;
  LClaims: TAefosMCPTokenClaims;
  LValError: string;
  LValid: Boolean;
  LNow: Int64;
  LIdx: Integer;
  LAudMatch: Boolean;
begin
  APrincipal := '';
  AScopes := '';
  AChallenge := 'Bearer';
  AHttpStatus := 401;
  Result := False;

  FUsersLock.Enter;
  try
    LUserSnap := FUserSnapshot;
    LOAuthSnap := FOAuthSnapshot;
  finally
    FUsersLock.Leave;
  end;

  if not LOAuthSnap.Enabled then
  begin
    Result := DoAuthenticateWithScopes(ARequest, APrincipal, AScopes);
    if not Result then
    begin
      AHttpStatus := 401;
      AChallenge := 'Bearer';
    end;
    Exit;
  end;

  // OAuth enabled
  if Assigned(FOnAuthenticate) then
  begin
    FOnAuthenticate(Self, ARequest, APrincipal, Result);
    if not Result then
    begin
      AHttpStatus := 401;
      AChallenge := BuildOAuth401Challenge(LOAuthSnap, False);
      Exit(False);
    end;
  end
  else if TryMatchStaticCredentials(ARequest, LUserSnap, APrincipal, AScopes) then
  begin
    Result := True;
  end
  else if ARequest.BearerToken <> '' then
  begin
    LClaims.Subject := '';
    LClaims.Issuer := '';
    SetLength(LClaims.Audiences, 0);
    LClaims.Scope := '';
    LClaims.ExpiresAt := 0;
    LClaims.NotBefore := 0;
    LValError := '';
    LValid := False;

    try
      if Assigned(LOAuthSnap.TokenValidator) then
        LValid := LOAuthSnap.TokenValidator.ValidateToken(ARequest.BearerToken, LClaims, LValError)
      else if Assigned(FOnValidateToken) then
        FOnValidateToken(Self, ARequest.BearerToken, LClaims, LValid);
    except
      on E: Exception do
        LValid := False;
    end;

    if (not LValid) or (Trim(LClaims.Subject) = '') then
    begin
      AHttpStatus := 401;
      AChallenge := BuildOAuth401Challenge(LOAuthSnap, True);
      Exit(False);
    end;

    if LOAuthSnap.RequireExpiration and (LClaims.ExpiresAt = 0) then
    begin
      AHttpStatus := 401;
      AChallenge := BuildOAuth401Challenge(LOAuthSnap, True);
      Exit(False);
    end;

    if (LClaims.ExpiresAt <> 0) or (LClaims.NotBefore <> 0) then
    begin
      LNow := GetCurrentUnixTime;
      if (LClaims.ExpiresAt <> 0) and (LNow >= LClaims.ExpiresAt + LOAuthSnap.ClockSkewSeconds) then
      begin
        AHttpStatus := 401;
        AChallenge := BuildOAuth401Challenge(LOAuthSnap, True);
        Exit(False);
      end;
      if (LClaims.NotBefore <> 0) and (LNow + LOAuthSnap.ClockSkewSeconds < LClaims.NotBefore) then
      begin
        AHttpStatus := 401;
        AChallenge := BuildOAuth401Challenge(LOAuthSnap, True);
        Exit(False);
      end;
    end;

    if (LOAuthSnap.ExpectedIssuer <> '') and (LClaims.Issuer <> LOAuthSnap.ExpectedIssuer) then
    begin
      AHttpStatus := 401;
      AChallenge := BuildOAuth401Challenge(LOAuthSnap, True);
      Exit(False);
    end;

    LAudMatch := False;
    for LIdx := 0 to Length(LClaims.Audiences) - 1 do
    begin
      if AefosMCPCanonicalResourceUri(LClaims.Audiences[LIdx]) = LOAuthSnap.CanonicalResourceUri then
      begin
        LAudMatch := True;
        Break;
      end;
    end;
    if not LAudMatch then
    begin
      AHttpStatus := 401;
      AChallenge := BuildOAuth401Challenge(LOAuthSnap, True);
      Exit(False);
    end;

    APrincipal := LClaims.Subject;
    AScopes := LClaims.Scope;
    Result := True;
  end
  else
  begin
    AHttpStatus := 401;
    AChallenge := BuildOAuth401Challenge(LOAuthSnap, False);
    Exit(False);
  end;

  if Assigned(FOnResolveScopes) then
    FOnResolveScopes(Self, ARequest, APrincipal, AScopes);

  if (LOAuthSnap.RequiredScopes <> '') and
     (not AefosMCPScopesSatisfied(AScopes, LOAuthSnap.RequiredScopes)) then
  begin
    APrincipal := '';
    AScopes := '';
    AHttpStatus := 403;
    AChallenge := BuildOAuth403Challenge(LOAuthSnap);
    Exit(False);
  end;
end;

function MatchesOAuthMetadataPath(const APath: string;
  const ASnap: TAefosMCPOAuthSnapshot): Boolean;
begin
  Result := ASnap.Enabled and
    ((APath = ASnap.MetadataPath) or
     (APath = '/.well-known/oauth-protected-resource'));
end;

function TAefosMCPServer.HandlesHttpPath(const APath: string): Boolean;
var
  LPath: string;
  LExpectedPath: string;
  LMetricsPath: string;
  LOAuthSnap: TAefosMCPOAuthSnapshot;
begin
  LPath := AefosMCPHttpStripQueryString(APath);
  LExpectedPath := FEndpointPath;
  if LExpectedPath = '' then
    LExpectedPath := '/mcp';
  if LPath = LExpectedPath then
    Exit(True);

  LMetricsPath := Trim(FMetricsPath);
  if FMetricsEnabled and (LMetricsPath <> '') and (LPath = LMetricsPath) then
    Exit(True);

  FUsersLock.Enter;
  try
    LOAuthSnap := FOAuthSnapshot;
  finally
    FUsersLock.Leave;
  end;
  Result := MatchesOAuthMetadataPath(LPath, LOAuthSnap);
end;

function TAefosMCPServer.DoTryHandleMetricsRequest(const APath, AMethod,
  AOrigin, ABearerToken: string; out AStatusCode: Integer; out AContentType,
  ABody, AAllow, AWwwAuthenticate: string): Boolean;
var
  LMetricsPath: string;
begin
  AStatusCode := 200;
  AContentType := '';
  ABody := '';
  AAllow := '';
  AWwwAuthenticate := '';

  LMetricsPath := Trim(FMetricsPath);
  if (not FMetricsEnabled) or (LMetricsPath = '') or (APath <> LMetricsPath) then
    Exit(False);

  Result := True;

  if AOrigin <> '' then
  begin
    AStatusCode := 403;
    AContentType := 'application/json';
    ABody := '{"error":"Forbidden"}';
    Exit;
  end;

  if not SameText(AMethod, 'GET') then
  begin
    AStatusCode := 405;
    AContentType := 'application/json';
    ABody := '{"error":"Method Not Allowed"}';
    AAllow := 'GET';
    Exit;
  end;

  if (FMetricsToken = '') or (ABearerToken = '') or
     (not ConstantTimeEquals(ABearerToken, FMetricsToken)) then
  begin
    AStatusCode := 401;
    AContentType := 'application/json';
    ABody := '{"error":"Unauthorized"}';
    AWwwAuthenticate := 'Bearer';
    Exit;
  end;

  AStatusCode := 200;
  // The transports append "; charset=utf-8" to every content type.
  AContentType := 'text/plain; version=0.0.4';
  ABody := FEngine.Metrics.AsPrometheus;
end;

procedure TAefosMCPServer.ProcessHttpRequest(const ARequest: TAefosMCPHttpRequest;
  out AResponse: TAefosMCPHttpResponse);
var
  LProcessor: IAefosMCPHttpRequestProcessor;
begin
  FHostedLock.Enter;
  try
    LProcessor := FHostedProcessor;
  finally
    FHostedLock.Leave;
  end;

  if Assigned(LProcessor) then
    LProcessor.Process(ARequest, AResponse)
  else
  begin
    AResponse.StatusCode := 503;
    AResponse.ContentType := 'application/json';
    AResponse.Body := '{"error":"MCP server not started"}';
    SetLength(AResponse.Headers, 0);
  end;
end;

function TAefosMCPServer.DoTryGetResourceMetadata(const APath: string;
  out AJson: string): Boolean;
var
  LOAuthSnap: TAefosMCPOAuthSnapshot;
  LRoot: TJSONObject;
  LAuthArr: TJSONArray;
  LScopesArr: TJSONArray;
  LBearerArr: TJSONArray;
  LIdx: Integer;
begin
  AJson := '';
  FUsersLock.Enter;
  try
    LOAuthSnap := FOAuthSnapshot;
  finally
    FUsersLock.Leave;
  end;

  if not MatchesOAuthMetadataPath(APath, LOAuthSnap) then
    Exit(False);

  LRoot := TJSONObject.Create;
  try
    LRoot.AddPair('resource', LOAuthSnap.CanonicalResourceUri);

    LAuthArr := TJSONArray.Create;
    for LIdx := 0 to Length(LOAuthSnap.AuthorizationServers) - 1 do
      LAuthArr.Add(LOAuthSnap.AuthorizationServers[LIdx]);
    LRoot.AddPair('authorization_servers', LAuthArr);

    if Length(LOAuthSnap.ScopesSupportedTokens) > 0 then
    begin
      LScopesArr := TJSONArray.Create;
      for LIdx := 0 to Length(LOAuthSnap.ScopesSupportedTokens) - 1 do
        LScopesArr.Add(LOAuthSnap.ScopesSupportedTokens[LIdx]);
      LRoot.AddPair('scopes_supported', LScopesArr);
    end;

    LBearerArr := TJSONArray.Create;
    LBearerArr.Add('header');
    LRoot.AddPair('bearer_methods_supported', LBearerArr);

    if LOAuthSnap.ServerName <> '' then
      LRoot.AddPair('resource_name', LOAuthSnap.ServerName);

    AJson := LRoot.ToJSON;
  finally
    LRoot.Free;
  end;
  Result := True;
end;

function TAefosMCPServer.DoAuthorizeTool(const AToolName: string;
  const AContext: IAefosMCPToolContext; out AReason: string): Boolean;
begin
  AReason := '';
  Result := True;
  if Assigned(FOnAuthorizeTool) then
    FOnAuthorizeTool(Self, AToolName, AContext, Result, AReason);
end;

procedure TAefosMCPServer.DoRecordAudit(const AEntry: TAefosMCPAuditEntry);
begin
  if Assigned(FOnAudit) then
    FOnAudit(Self, AEntry);
end;

end.
