unit Aefos.Comp.MCP.Server;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  Generics.Collections,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Engine,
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

  TAefosMCPServer = class(TComponent)
  private
    FEngine: TAefosMCPEngine;
    FCustomTransport: IAefosMCPTransport;
    FActiveTransport: IAefosMCPTransport;
    FBridgeObj: TObject;
    FBridgeKeepAlive: IInterface;
    FServerName: string;
    FServerVersion: string;
    FInstructions: string;
    FCacheTtlMs: Integer;
    FCachePublic: Boolean;
    FHost: string;
    FPort: Word;
    FEndpointPath: string;
    FAllowedOrigins: string;
    FAuthToken: string;
    FAllowUnauthenticatedNetwork: Boolean;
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
    procedure SetServerName(const AValue: string);
    procedure SetServerVersion(const AValue: string);
    procedure SetInstructions(const AValue: string);
    procedure SetCacheTtlMs(AValue: Integer);
    procedure SetCachePublic(AValue: Boolean);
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
    function ProcessFrame(const AFrame: string;
      const ARequest: TAefosMCPRequestContext): string; overload;
    function ProcessFrame(const AFrame: string): string; overload;
    procedure SetCustomTransport(const ATransport: IAefosMCPTransport);
    function GetEndpointUrl: string;
    function BuildClientConfig(ATarget: TAefosMCPClientTarget;
      const AKeyName: string = ''): string;
    function InstallClientConfig(ATarget: TAefosMCPClientTarget;
      const AKeyName: string = ''; const ACustomFilePath: string = ''): string;
    property Engine: TAefosMCPEngine read FEngine;
  published
    property ServerName: string read FServerName write SetServerName;
    property ServerVersion: string read FServerVersion write SetServerVersion;
    property Instructions: string read FInstructions write SetInstructions;
    property CacheTtlMs: Integer read FCacheTtlMs write SetCacheTtlMs default 0;
    property CachePublic: Boolean read FCachePublic write SetCachePublic default False;
    property Host: string read FHost write SetHost;
    property Port: Word read FPort write SetPort default 8765;
    property EndpointPath: string read FEndpointPath write SetEndpointPath;
    property AllowedOrigins: string read FAllowedOrigins write FAllowedOrigins;
    property AuthToken: string read FAuthToken write FAuthToken;
    property AllowUnauthenticatedNetwork: Boolean read FAllowUnauthenticatedNetwork write FAllowUnauthenticatedNetwork default False;
    property TransportKind: TAefosMCPTransportKind read FTransportKind write FTransportKind default mtkHttp;
    property StdioArguments: TStrings read FStdioArguments write SetStdioArguments;
    property Active: Boolean read GetActive write SetActive default False;
    property MarshalToMainThread: Boolean read FMarshalToMainThread write FMarshalToMainThread default True;
    property PermissionPolicy: TAefosMCPPermissionPolicy read FPermissionPolicy write SetPermissionPolicy default mppAllowAll;
    property OnAuthenticate: TAefosMCPAuthenticateEvent read FOnAuthenticate write FOnAuthenticate;
    property OnAuthorizeTool: TAefosMCPAuthorizeToolEvent read FOnAuthorizeTool write FOnAuthorizeTool;
    property OnAudit: TAefosMCPAuditEvent read FOnAudit write FOnAudit;
    property OnRequestPermission: TAefosMCPRequestPermissionEvent read FOnRequestPermission write SetOnRequestPermission;
  end;

implementation

uses
  Aefos.Comp.MCP.Guards;

type
  TAefosMCPServerBridge = class(TInterfacedObject,
    IAefosMCPAuthenticator, IAefosMCPAuthorizer, IAefosMCPAuditSink)
  private
    FServer: TAefosMCPServer;
  public
    constructor Create(AServer: TAefosMCPServer);
    procedure Detach;
    function Authenticate(const ARequest: TAefosMCPRequestContext; out APrincipal: string): Boolean;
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
begin
  if Assigned(FServer) then
    Result := FServer.DoAuthenticate(ARequest, APrincipal)
  else
  begin
    APrincipal := '';
    Result := False;
  end;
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
  FHost := '127.0.0.1';
  FPort := 8765;
  FEndpointPath := '/mcp';
  FAllowedOrigins := '';
  FAuthToken := '';
  FAllowUnauthenticatedNetwork := False;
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
  FBridgeKeepAlive := nil;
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
    Result := False;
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
    end;
  finally
    LTools.Free;
  end;
end;

procedure TAefosMCPServer.Start;
var
  LHttp: TAefosMCPHttpTransport;
  LStdio: TAefosMCPStdioTransport;
  LTransport: IAefosMCPTransport;
  LAuth: IAefosMCPAuthenticator;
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

  ValidateRegisteredTools;
  LHttp := nil;

  if (not Assigned(FCustomTransport)) and (FTransportKind = mtkHttp) and
    (not IsLoopbackHost(FHost)) and (FAuthToken = '') and
    (not Assigned(FOnAuthenticate)) and (not FAllowUnauthenticatedNetwork) then
  begin
    raise EAefosMCPInsecureBinding.CreateFmt(
      'Refusing to bind unauthenticated MCP server to non-loopback host "%s". ' +
      'Set AuthToken, assign OnAuthenticate, or set AllowUnauthenticatedNetwork to True.',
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
    LHttp := TAefosMCPHttpTransport.Create;
    LHttp.Host := FHost;
    LHttp.Port := FPort;
    LHttp.EndpointPath := FEndpointPath;
    LHttp.AllowedOrigins := FAllowedOrigins;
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

function TAefosMCPServer.DoAuthenticate(const ARequest: TAefosMCPRequestContext;
  out APrincipal: string): Boolean;
begin
  APrincipal := '';
  if Assigned(FOnAuthenticate) then
  begin
    Result := False;
    FOnAuthenticate(Self, ARequest, APrincipal, Result);
    Exit;
  end;

  if FAuthToken <> '' then
  begin
    if (ARequest.BearerToken <> '') and ConstantTimeEquals(ARequest.BearerToken, FAuthToken) then
    begin
      APrincipal := 'bearer';
      Exit(True);
    end;
    if (ARequest.ApiKey <> '') and ConstantTimeEquals(ARequest.ApiKey, FAuthToken) then
    begin
      APrincipal := 'apikey';
      Exit(True);
    end;
    Exit(False);
  end;

  APrincipal := 'anonymous';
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
