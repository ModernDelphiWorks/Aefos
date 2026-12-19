unit Aefos.Comp.MCP.Types;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  Aefos.Compat.Json;

const
  AEFOS_MCP_PROTOCOL_VERSION      = '2025-06-18';
  AEFOS_MCP_PROTOCOL_VERSION_2026 = '2026-07-28';
  AEFOS_MCP_APP_MIME_TYPE         = 'text/html;profile=mcp-app';

  AEFOS_MCP_ERR_PARSE                      = -32700;
  AEFOS_MCP_ERR_INVALID_REQUEST            = -32600;
  AEFOS_MCP_ERR_METHOD_NOT_FOUND           = -32601;
  AEFOS_MCP_ERR_INVALID_PARAMS             = -32602;
  AEFOS_MCP_ERR_INTERNAL                   = -32603;
  AEFOS_MCP_ERR_UNAUTHORIZED               = -32001;
  AEFOS_MCP_ERR_FORBIDDEN                  = -32002;
  AEFOS_MCP_ERR_RESOURCE_NOT_FOUND         = -32003;
  AEFOS_MCP_ERR_GUARD_BLOCKED              = -32004;
  AEFOS_MCP_ERR_ACCESS_DENIED              = -32010;
  AEFOS_MCP_ERR_HEADER_MISMATCH            = -32020;
  AEFOS_MCP_ERR_MISSING_CLIENT_CAPABILITY  = -32021;
  AEFOS_MCP_ERR_UNSUPPORTED_VERSION        = -32022;

type
  TAefosMCPMainThreadProc = procedure of object;
  TAefosMCPMarshalCallback = procedure(const AProc: TAefosMCPMainThreadProc) of object;

  TAefosMCPRiskLevel = (
    mrlReadOnly,
    mrlWrite,
    mrlDestructive,
    mrlAdmin
  );

  TAefosMCPPermissionPolicy = (
    mppAllowAll,
    mppAskOnDestructive,
    mppAskOnWrite,
    mppAskAll,
    mppReadOnlyOnly
  );

  TAefosMCPPermissionDecision = (
    mpdAllowOnce,
    mpdAllowSession,
    mpdDeny
  );

  TAefosMCPGuardResult = record
    Allowed: Boolean;
    ReasonCode: string;
    Message: string;
    RecoveryHint: string;
    SuggestedTool: string;
    class function Allow: TAefosMCPGuardResult; static;
    class function Deny(const AReasonCode, AMessage: string;
      const ARecoveryHint: string = '';
      const ASuggestedTool: string = ''): TAefosMCPGuardResult; static;
  end;

  TAefosMCPParamType = (
    mptString,
    mptInteger,
    mptNumber,
    mptBoolean,
    mptObject,
    mptArray,
    mptDateTime,
    mptDate
  );

  TAefosMCPContentKind = (
    mckText,
    mckImage,
    mckAudio,
    mckResourceLink,
    mckEmbeddedText,
    mckEmbeddedBlob
  );

  TAefosMCPContentItem = record
    Kind: TAefosMCPContentKind;
    Text: string;
    Data: string;
    MimeType: string;
    Uri: string;
    Name: string;
    Title: string;
    Description: string;
  end;

  TAefosMCPContentItems = array of TAefosMCPContentItem;

  TAefosMCPToolResult = record
  private
    class function EmptyResult: TAefosMCPToolResult; static;
    procedure AppendItem(const AItem: TAefosMCPContentItem);
  public
    Content: string;
    IsError: Boolean;
    ImageBase64: string;
    ImageMimeType: string;
    Items: TAefosMCPContentItems;
    StructuredJson: string;
    class function Text(const AText: string): TAefosMCPToolResult; static;
    class function Json(const AJson: string): TAefosMCPToolResult; overload; static;
    class function Json(const AValue: TJSONValue; AOwnsValue: Boolean = False): TAefosMCPToolResult; overload; static;
    class function Structured(const AJson: string): TAefosMCPToolResult; overload; static;
    class function Structured(const AValue: TJSONObject; AOwnsValue: Boolean = False): TAefosMCPToolResult; overload; static;
    class function Error(const AMessage: string): TAefosMCPToolResult; static;
    class function Image(const ABase64Data: string; const AMimeType: string = 'image/png'): TAefosMCPToolResult; static;
    class function Audio(const ABase64Data: string; const AMimeType: string = 'audio/wav'): TAefosMCPToolResult; static;
    procedure AddText(const AText: string);
    procedure AddImage(const ABase64Data: string; const AMimeType: string = 'image/png'); overload;
    procedure AddImage(const ABytes: TBytes; const AMimeType: string = 'image/png'); overload;
    procedure AddAudio(const ABase64Data: string; const AMimeType: string = 'audio/wav'); overload;
    procedure AddAudio(const ABytes: TBytes; const AMimeType: string = 'audio/wav'); overload;
    procedure AddResourceLink(const AUri, AName: string; const ADescription: string = ''; const AMimeType: string = '');
    procedure AddEmbeddedText(const AUri, AText: string; const AMimeType: string = 'text/plain');
    procedure AddEmbeddedBlob(const AUri, ABase64Data: string; const AMimeType: string = 'application/octet-stream'); overload;
    procedure AddEmbeddedBlob(const AUri: string; const ABytes: TBytes; const AMimeType: string = 'application/octet-stream'); overload;
  end;

  TAefosMCPPromptRole = (
    mprUser,
    mprAssistant
  );

  TAefosMCPPromptMessage = record
    Role: TAefosMCPPromptRole;
    Content: TAefosMCPContentItem;
  end;

  TAefosMCPPromptMessages = array of TAefosMCPPromptMessage;

  TAefosMCPPromptResult = record
  private
    procedure AppendMessage(ARole: TAefosMCPPromptRole; const AItem: TAefosMCPContentItem);
  public
    Description: string;
    Messages: TAefosMCPPromptMessages;
    procedure AddText(ARole: TAefosMCPPromptRole; const AText: string);
    procedure AddUserText(const AText: string);
    procedure AddAssistantText(const AText: string);
    procedure AddImage(ARole: TAefosMCPPromptRole; const ABase64Data: string;
      const AMimeType: string = 'image/png'); overload;
    procedure AddImage(ARole: TAefosMCPPromptRole; const ABytes: TBytes;
      const AMimeType: string = 'image/png'); overload;
    procedure AddEmbeddedText(ARole: TAefosMCPPromptRole; const AUri, AText: string;
      const AMimeType: string = 'text/plain');
    procedure AddResourceLink(ARole: TAefosMCPPromptRole; const AUri, AName: string;
      const ADescription: string = ''; const AMimeType: string = '');
  end;

  TAefosMCPPromptArgument = record
    Name: string;
    Description: string;
    Required: Boolean;
  end;

  TAefosMCPPromptArguments = array of TAefosMCPPromptArgument;

  TAefosMCPAuditEntry = record
    TimestampUtc: TDateTime;
    ToolName: string;
    CallerToken: string;
    RemoteAddress: string;
    ArgumentsJson: string;
    Success: Boolean;
    ErrorMessage: string;
    DurationMs: Int64;
    Principal: string;
  end;

  TAefosMCPRequestContext = record
    BearerToken: string;
    ApiKey: string;
    RemoteAddress: string;
    Path: string;
    Origin: string;
    SessionId: string;
    Principal: string;
    Transport: string;
    ProtocolVersionHeader: string;
    Scopes: string;
  end;

  IAefosMCPToolContext = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4001}']
    function GetCallerToken: string;
    function GetRemoteAddress: string;
    function GetServerName: string;
    procedure MarshalToMainThread(const AProc: TAefosMCPMainThreadProc);

    function AsString(const AName: string): string;
    function AsInteger(const AName: string): Integer;
    function AsInt64(const AName: string): Int64;
    function AsFloat(const AName: string): Double;
    function AsBoolean(const AName: string): Boolean;
    function AsDateTime(const AName: string): TDateTime;
    function AsDate(const AName: string): TDateTime;
    function AsObject(const AName: string): TJSONObject;
    function AsArray(const AName: string): TJSONArray;

    function StringOr(const AName, ADefault: string): string;
    function IntegerOr(const AName: string; ADefault: Integer): Integer;
    function FloatOr(const AName: string; ADefault: Double): Double;
    function BooleanOr(const AName: string; ADefault: Boolean): Boolean;
    function DateTimeOr(const AName: string; const ADefault: TDateTime): TDateTime;

    function Has(const AName: string): Boolean;
    function RawParams: TJSONObject;
    function GetSessionId: string;
    function GetPrincipal: string;
  end;

  IAefosMCPToolContextScopes = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4015}']
    function GetScopes: string;
    function HasScope(const AScope: string): Boolean;
  end;

  TAefosMCPToolContext = class(TInterfacedObject, IAefosMCPToolContext, IAefosMCPToolContextScopes)
  private
    FParams: TJSONObject;
    FCallerToken: string;
    FRemoteAddress: string;
    FServerName: string;
    FPrincipal: string;
    FSessionId: string;
    FScopes: string;
    FMarshalCallback: TAefosMCPMarshalCallback;
    function FindParam(const AName: string): TJSONValue;
  public
    constructor Create(const AParams: TJSONObject = nil); overload;
    constructor Create(const AParams: TJSONObject;
      const ACallerToken, ARemoteAddress, AServerName: string;
      const AMarshalCallback: TAefosMCPMarshalCallback = nil); overload;
    constructor Create(const ACallerToken, ARemoteAddress, AServerName: string;
      const AMarshalCallback: TAefosMCPMarshalCallback = nil); overload;
    constructor Create(const AParams: TJSONObject;
      const ACallerToken, ARemoteAddress, AServerName,
      APrincipal, ASessionId: string;
      const AMarshalCallback: TAefosMCPMarshalCallback = nil); overload;
    constructor Create(const AParams: TJSONObject;
      const ACallerToken, ARemoteAddress, AServerName,
      APrincipal, ASessionId, AScopes: string;
      const AMarshalCallback: TAefosMCPMarshalCallback = nil); overload;

    function GetCallerToken: string;
    function GetRemoteAddress: string;
    function GetServerName: string;
    function GetSessionId: string;
    function GetPrincipal: string;
    function GetScopes: string;
    function HasScope(const AScope: string): Boolean;
    procedure MarshalToMainThread(const AProc: TAefosMCPMainThreadProc);

    function AsString(const AName: string): string;
    function AsInteger(const AName: string): Integer;
    function AsInt64(const AName: string): Int64;
    function AsFloat(const AName: string): Double;
    function AsBoolean(const AName: string): Boolean;
    function AsDateTime(const AName: string): TDateTime;
    function AsDate(const AName: string): TDateTime;
    function AsObject(const AName: string): TJSONObject;
    function AsArray(const AName: string): TJSONArray;

    function StringOr(const AName, ADefault: string): string;
    function IntegerOr(const AName: string; ADefault: Integer): Integer;
    function FloatOr(const AName: string; ADefault: Double): Double;
    function BooleanOr(const AName: string; ADefault: Boolean): Boolean;
    function DateTimeOr(const AName: string; const ADefault: TDateTime): TDateTime;

    function Has(const AName: string): Boolean;
    function RawParams: TJSONObject;
  end;

  IAefosMCPTool = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4002}']
    function GetName: string;
    function GetDescription: string;
    function BuildInputSchema: TJSONObject;
    function Execute(const AParams: TJSONObject; const AContext: IAefosMCPToolContext): TAefosMCPToolResult;
  end;

  IAefosMCPResource = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4003}']
    function GetUri: string;
    function GetName: string;
    function GetDescription: string;
    function GetMimeType: string;
    function Read(const AContext: IAefosMCPToolContext): string;
  end;

  { Callers may fill the record by hand without initializing it: only managed
    types and Boolean are used. IsBinary must be set explicitly when filled by
    hand; empty MimeType keeps the resource's declared mimeType. }
  TAefosMCPResourceResult = record
    Text: string;
    Blob: string;
    MimeType: string;
    IsBinary: Boolean;
    procedure SetText(const AText: string; const AMimeType: string = '');
    procedure SetBytes(const ABytes: TBytes; const AMimeType: string = '');
    procedure SetBase64(const ABase64: string; const AMimeType: string = '');
  end;

  IAefosMCPResourceEx = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F400D}']
    function GetTitle: string;
    function GetSize: Int64; // -1 = unknown
    function ReadContent(const AUri: string; const AContext: IAefosMCPToolContext): TAefosMCPResourceResult;
  end;

  IAefosMCPResourceTemplate = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F400E}']
    function GetUriTemplate: string;
    function GetName: string;
    function GetTitle: string;
    function GetDescription: string;
    function GetMimeType: string;
    function ReadContent(const AUri: string; const AContext: IAefosMCPToolContext): TAefosMCPResourceResult;
  end;

  IAefosMCPPrompt = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F400C}']
    function GetName: string;
    function GetTitle: string;
    function GetDescription: string;
    function GetArguments: TAefosMCPPromptArguments;
    function Get(const AArguments: TJSONObject;
      const AContext: IAefosMCPToolContext): TAefosMCPPromptResult;
  end;

  IAefosMCPAuthenticator = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4004}']
    function Authenticate(const ARequest: TAefosMCPRequestContext; out APrincipal: string): Boolean;
  end;

  IAefosMCPAuthenticatorEx = interface(IAefosMCPAuthenticator)
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4013}']
    function AuthenticateWithScopes(const ARequest: TAefosMCPRequestContext;
      out APrincipal, AScopes: string): Boolean;
  end;

  TAefosMCPTokenClaims = record
    Subject: string;
    Issuer: string;
    Audiences: TArray<string>;
    Scope: string;
    ExpiresAt: Int64;
    NotBefore: Int64;
  end;

  IAefosMCPTokenValidator = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4016}']
    function ValidateToken(const AToken: string; out AClaims: TAefosMCPTokenClaims;
      out AError: string): Boolean;
  end;

  IAefosMCPHttpAuthenticator = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4017}']
    function AuthenticateHttp(const ARequest: TAefosMCPRequestContext;
      out APrincipal, AScopes, AChallenge: string; out AHttpStatus: Integer): Boolean;
  end;

  IAefosMCPResourceMetadataProvider = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4018}']
    function TryGetResourceMetadata(const APath: string; out AJson: string): Boolean;
  end;

  IAefosMCPMetricsEndpointProvider = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F401F}']
    function TryHandleMetricsRequest(const APath, AMethod, AOrigin, ABearerToken: string;
      out AStatusCode: Integer; out AContentType, ABody, AAllow, AWwwAuthenticate: string): Boolean;
  end;

  TAefosMCPValidateTokenEvent = procedure(Sender: TObject; const AToken: string;
    var AClaims: TAefosMCPTokenClaims; var AValid: Boolean) of object;

  TAefosMCPUnixTimeFunc = function: Int64 of object;

  IAefosMCPScoped = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4014}']
    function GetRequiredScopes: string;
  end;

  IAefosMCPAuthorizer = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4005}']
    function AuthorizeTool(const AToolName: string; const AContext: IAefosMCPToolContext; out AReason: string): Boolean;
  end;

  IAefosMCPAuditSink = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4006}']
    procedure RecordCall(const AEntry: TAefosMCPAuditEntry);
  end;

  TAefosMCPFrameHandler = function(const AFrame: string; const ARequest: TAefosMCPRequestContext): string of object;

  TAefosMCPTransportKind = (
    mtkHttp,
    mtkStdio,
    mtkHosted
  );

  IAefosMCPTransport = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4007}']
    procedure Start;
    procedure Stop;
    function IsRunning: Boolean;
    procedure SetFrameHandler(const AHandler: TAefosMCPFrameHandler);
    procedure SetAuthenticator(const AAuth: IAefosMCPAuthenticator);
  end;

  IAefosMCPToolGuard = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4008}']
    function GetName: string;
    function GetTargetTool: string;
    function GetInstruction: string;
    function Check(const AToolName: string; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext): TAefosMCPGuardResult;
  end;

  TAefosMCPRequestPermissionEvent = procedure(Sender: TObject;
    const AToolName: string; ARiskLevel: TAefosMCPRiskLevel;
    const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
    var ADecision: TAefosMCPPermissionDecision) of object;

  TAefosMCPGuardCheckEvent = procedure(Sender: TObject;
    const AToolName: string; const AParams: TJSONObject;
    const AContext: IAefosMCPToolContext;
    var AResult: TAefosMCPGuardResult) of object;

  TAefosMCPToolHistoryCheck = function(const AToolName: string;
    AMaxAgeSeconds: Integer;
    const AContext: IAefosMCPToolContext): Boolean of object;

  TAefosMCPRiskLevelLookup = function(const AToolName: string): TAefosMCPRiskLevel of object;

  TAefosMCPToolExecuteEvent = procedure(Sender: TObject;
    const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
    var AResult: TAefosMCPToolResult) of object;

  IAefosMCPToolValidator = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F400A}']
    function HasExecuteHandler: Boolean;
    function IsEnabled: Boolean;
  end;

  IAefosMCPToolMetadata = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F400B}']
    function GetTitle: string;
    function BuildOutputSchema: TJSONObject;
    function RiskDeclared: Boolean;
    function IsIdempotent: Boolean;
    function IsOpenWorld: Boolean;
  end;

  TAefosMCPUiVisibilityItem = (
    muvModel,
    muvApp
  );

  TAefosMCPUiVisibility = set of TAefosMCPUiVisibilityItem;

  TAefosMCPUiPermission = (
    mupCamera,
    mupMicrophone,
    mupGeolocation,
    mupClipboardWrite
  );

  TAefosMCPUiPermissions = set of TAefosMCPUiPermission;

  TAefosMCPUiPrefersBorder = (
    mubDefault,
    mubYes,
    mubNo
  );

  IAefosMCPToolUi = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F401C}']
    function GetUiResourceUri: string;
    function GetUiVisibility: TAefosMCPUiVisibility;
  end;

  IAefosMCPResourceUi = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F401D}']
    function BuildUiMeta: TJSONObject;
  end;

  IAefosMCPToolCache = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F401E}']
    function GetCacheTtlSeconds: Integer;
  end;

  EAefosMCPError = class(Exception)
  private
    FCode: Integer;
  public
    constructor Create(ACode: Integer; const AMessage: string); overload;
    constructor CreateFmt(ACode: Integer; const AMessage: string;
      const Args: array of const); overload;
    property Code: Integer read FCode;
  end;

  EAefosMCPUnauthorized = class(EAefosMCPError)
  public
    constructor Create(const AMessage: string = 'Unauthorized'); overload;
    constructor CreateFmt(const AMessage: string;
      const Args: array of const); overload;
  end;

  EAefosMCPForbidden = class(EAefosMCPError)
  public
    constructor Create(const AMessage: string = 'Forbidden'); overload;
    constructor CreateFmt(const AMessage: string;
      const Args: array of const); overload;
  end;

  EAefosMCPInvalidParams = class(EAefosMCPError)
  public
    constructor Create(const AMessage: string = 'Invalid params'); overload;
    constructor CreateFmt(const AMessage: string;
      const Args: array of const); overload;
  end;

  EAefosMCPFluentError = class(EAefosMCPError)
  public
    constructor Create(const AMessage: string); overload;
  end;

  EAefosMCPDuplicateTool = class(EAefosMCPFluentError)
  private
    FToolName: string;
  public
    constructor Create(const AToolName: string); overload;
    property ToolName: string read FToolName;
  end;

  EAefosMCPInvalidToolName = class(EAefosMCPFluentError)
  private
    FToolName: string;
  public
    constructor Create(const AToolName: string); overload;
    property ToolName: string read FToolName;
  end;

  EAefosMCPMissingHandler = class(EAefosMCPFluentError)
  private
    FToolName: string;
  public
    constructor Create(const AToolName: string); overload;
    property ToolName: string read FToolName;
  end;

  EAefosMCPInsecureBinding = class(Exception);

function AefosMCPBytesToBase64(const ABytes: TBytes): string;
function AefosMCPIsValidUtf8(const ABytes: TBytes; AOffset: Integer = 0; ALength: Integer = -1): Boolean;
function AefosMCPValidateUriTemplate(const ATemplate: string; out AError: string): Boolean;
function AefosMCPMatchUriTemplate(const ATemplate, AUri: string; const AVariables: TJSONObject): Boolean;
function AefosMCPIsJsonString(const AValue: TJSONValue): Boolean;
function AefosMCPCallerKey(const AContext: IAefosMCPToolContext): string;
function AefosMCPScopesSatisfied(const AHeld, ARequired: string): Boolean;
function AefosMCPCanonicalResourceUri(const AUri: string): string;
function MCPParamTypeToJsonType(AType: TAefosMCPParamType): string;
function MCPParamTypeToJsonFormat(AType: TAefosMCPParamType): string;
function TryParseIsoDateTime(const AText: string; out ADateTime: TDateTime): Boolean;
function DateTimeToIsoString(const ADateTime: TDateTime; ADateOnly: Boolean = False): string; overload;

implementation

{$IFNDEF FPC}
uses
  System.DateUtils,
  System.NetEncoding;
{$ELSE}
uses
  DateUtils,
  base64;
{$ENDIF}

function AefosMCPBytesToBase64(const ABytes: TBytes): string;
{$IFNDEF FPC}
var
  LEnc: TBase64Encoding;
begin
  if Length(ABytes) = 0 then
    Exit('');
  LEnc := TBase64Encoding.Create(0);
  try
    Result := LEnc.EncodeBytesToString(ABytes);
  finally
    LEnc.Free;
  end;
end;
{$ELSE}
var
  LRaw: RawByteString;
begin
  if Length(ABytes) = 0 then
    Exit('');
  SetLength(LRaw, Length(ABytes));
  Move(ABytes[0], LRaw[1], Length(ABytes));
  Result := UnicodeString(EncodeStringBase64(LRaw));
end;
{$ENDIF}

function AefosMCPIsJsonString(const AValue: TJSONValue): Boolean;
begin
  Result := (AValue is TJSONString) and (not (AValue is TJSONNumber));
end;

function AefosMCPCallerKey(const AContext: IAefosMCPToolContext): string;
var
  LPrincipal: string;
  LSessionId: string;
begin
  if Assigned(AContext) then
  begin
    LPrincipal := AContext.GetPrincipal;
    LSessionId := AContext.GetSessionId;
  end
  else
  begin
    LPrincipal := '';
    LSessionId := '';
  end;
  Result := IntToStr(Length(LPrincipal)) + ':' + LPrincipal + '|' +
    IntToStr(Length(LSessionId)) + ':' + LSessionId;
end;

function IsScopeWhitespace(ACh: Char): Boolean;
begin
  Result := (ACh = ' ') or (ACh = #9) or (ACh = #13) or (ACh = #10);
end;

procedure ParseScopeTokens(const AText: string; const AList: TStringList);
var
  LI: Integer;
  LLen: Integer;
  LStart: Integer;
begin
  AList.Clear;
  LLen := Length(AText);
  LI := 1;
  while LI <= LLen do
  begin
    while (LI <= LLen) and IsScopeWhitespace(AText[LI]) do
      Inc(LI);
    if LI > LLen then
      Break;
    LStart := LI;
    while (LI <= LLen) and (not IsScopeWhitespace(AText[LI])) do
      Inc(LI);
    AList.Add(Copy(AText, LStart, LI - LStart));
  end;
end;

function AefosMCPScopesSatisfied(const AHeld, ARequired: string): Boolean;
var
  LReqList: TStringList;
  LHeldList: TStringList;
  LI: Integer;
begin
  if Trim(ARequired) = '' then
    Exit(True);

  LReqList := TStringList.Create;
  LHeldList := TStringList.Create;
  try
    LReqList.CaseSensitive := True;
    LHeldList.CaseSensitive := True;
    ParseScopeTokens(ARequired, LReqList);
    if LReqList.Count = 0 then
      Exit(True);

    ParseScopeTokens(AHeld, LHeldList);
    if LHeldList.IndexOf('*') >= 0 then
      Exit(True);

    for LI := 0 to LReqList.Count - 1 do
    begin
      if LHeldList.IndexOf(LReqList[LI]) < 0 then
        Exit(False);
    end;
    Result := True;
  finally
    LHeldList.Free;
    LReqList.Free;
  end;
end;

function AefosMCPCanonicalResourceUri(const AUri: string): string;
var
  LWork: string;
  LHashPos: Integer;
  LSepPos: Integer;
  LScheme: string;
  LAfterScheme: string;
  LSlashPos: Integer;
  LQueryPos: Integer;
  LAuthEnd: Integer;
  LAuthority: string;
  LRest: string;
  LPath: string;
  LQueryPart: string;
begin
  LWork := Trim(AUri);
  LHashPos := Pos('#', LWork);
  if LHashPos > 0 then
    LWork := Copy(LWork, 1, LHashPos - 1);

  LSepPos := Pos('://', LWork);
  if LSepPos > 0 then
  begin
    LScheme := LowerCase(Copy(LWork, 1, LSepPos - 1));
    LAfterScheme := Copy(LWork, LSepPos + 3, MaxInt);
    LSlashPos := Pos('/', LAfterScheme);
    LQueryPos := Pos('?', LAfterScheme);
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
      LAuthEnd := Length(LAfterScheme) + 1;

    LAuthority := LowerCase(Copy(LAfterScheme, 1, LAuthEnd - 1));
    LRest := Copy(LAfterScheme, LAuthEnd, MaxInt);
  end
  else
  begin
    LScheme := '';
    LAuthority := '';
    LRest := LWork;
  end;

  LQueryPos := Pos('?', LRest);
  if LQueryPos > 0 then
  begin
    LPath := Copy(LRest, 1, LQueryPos - 1);
    LQueryPart := Copy(LRest, LQueryPos, MaxInt);
  end
  else
  begin
    LPath := LRest;
    LQueryPart := '';
  end;

  if (Length(LPath) > 0) and (LPath[Length(LPath)] = '/') then
    LPath := Copy(LPath, 1, Length(LPath) - 1);

  if LSepPos > 0 then
    Result := LScheme + '://' + LAuthority + LPath + LQueryPart
  else
    Result := LPath + LQueryPart;
end;

function MCPParamTypeToJsonType(AType: TAefosMCPParamType): string;
begin
  case AType of
    mptString:   Result := 'string';
    mptInteger:  Result := 'integer';
    mptNumber:   Result := 'number';
    mptBoolean:  Result := 'boolean';
    mptObject:   Result := 'object';
    mptArray:    Result := 'array';
    mptDateTime: Result := 'string';
    mptDate:     Result := 'string';
  else
    Result := 'string';
  end;
end;

function MCPParamTypeToJsonFormat(AType: TAefosMCPParamType): string;
begin
  case AType of
    mptDateTime: Result := 'date-time';
    mptDate:     Result := 'date';
  else
    Result := '';
  end;
end;

{ TAefosMCPGuardResult }

class function TAefosMCPGuardResult.Allow: TAefosMCPGuardResult;
begin
  Result.Allowed := True;
  Result.ReasonCode := '';
  Result.Message := '';
  Result.RecoveryHint := '';
  Result.SuggestedTool := '';
end;

class function TAefosMCPGuardResult.Deny(const AReasonCode, AMessage,
  ARecoveryHint, ASuggestedTool: string): TAefosMCPGuardResult;
begin
  Result.Allowed := False;
  Result.ReasonCode := AReasonCode;
  Result.Message := AMessage;
  Result.RecoveryHint := ARecoveryHint;
  Result.SuggestedTool := ASuggestedTool;
end;

{ TAefosMCPToolResult }

function MakeContentItem(AKind: TAefosMCPContentKind; const AText, AData,
  AMimeType, AUri, AName, ATitle, ADescription: string): TAefosMCPContentItem;
begin
  Result.Kind := AKind;
  Result.Text := AText;
  Result.Data := AData;
  Result.MimeType := AMimeType;
  Result.Uri := AUri;
  Result.Name := AName;
  Result.Title := ATitle;
  Result.Description := ADescription;
end;

function MakeTextContentItem(const AText: string): TAefosMCPContentItem;
begin
  Result := MakeContentItem(mckText, AText, '', '', '', '', '', '');
end;

function MakeImageContentItem(const ABase64Data, AMimeType: string): TAefosMCPContentItem;
var
  LMime: string;
begin
  LMime := AMimeType;
  if LMime = '' then
    LMime := 'image/png';
  Result := MakeContentItem(mckImage, '', ABase64Data, LMime, '', '', '', '');
end;

function MakeResourceLinkContentItem(const AUri, AName, ADescription,
  AMimeType: string): TAefosMCPContentItem;
begin
  if Trim(AUri) = '' then
    raise EAefosMCPInvalidParams.Create('Resource link URI cannot be empty');
  if Trim(AName) = '' then
    raise EAefosMCPInvalidParams.Create('Resource link Name cannot be empty');
  Result := MakeContentItem(mckResourceLink, '', '', AMimeType, AUri, AName, '', ADescription);
end;

function MakeEmbeddedTextContentItem(const AUri, AText, AMimeType: string): TAefosMCPContentItem;
var
  LMime: string;
begin
  if Trim(AUri) = '' then
    raise EAefosMCPInvalidParams.Create('Embedded resource URI cannot be empty');
  LMime := AMimeType;
  if LMime = '' then
    LMime := 'text/plain';
  Result := MakeContentItem(mckEmbeddedText, AText, '', LMime, AUri, '', '', '');
end;

class function TAefosMCPToolResult.EmptyResult: TAefosMCPToolResult;
begin
  Result.Content := '';
  Result.IsError := False;
  Result.ImageBase64 := '';
  Result.ImageMimeType := '';
  SetLength(Result.Items, 0);
  Result.StructuredJson := '';
end;

procedure TAefosMCPToolResult.AppendItem(const AItem: TAefosMCPContentItem);
var
  LLen: Integer;
begin
  LLen := Length(Items);
  SetLength(Items, LLen + 1);
  Items[LLen] := AItem;
end;

class function TAefosMCPToolResult.Text(const AText: string): TAefosMCPToolResult;
begin
  Result := EmptyResult;
  Result.Content := AText;
end;

class function TAefosMCPToolResult.Json(const AJson: string): TAefosMCPToolResult;
begin
  Result := EmptyResult;
  Result.Content := AJson;
end;

class function TAefosMCPToolResult.Json(const AValue: TJSONValue;
  AOwnsValue: Boolean): TAefosMCPToolResult;
begin
  try
    if Assigned(AValue) then
      Result := TAefosMCPToolResult.Json(AValue.ToJSON)
    else
      Result := TAefosMCPToolResult.Json('null');
  finally
    if AOwnsValue and Assigned(AValue) then
      AValue.Free;
  end;
end;

class function TAefosMCPToolResult.Structured(const AJson: string): TAefosMCPToolResult;
var
  LVal: TJSONValue;
begin
  LVal := TJSONObject.ParseJSONValue(AJson);
  try
    if (not Assigned(LVal)) or (not (LVal is TJSONObject)) then
      raise EAefosMCPInvalidParams.Create('Structured result must be a JSON object');
  finally
    LVal.Free;
  end;
  Result := EmptyResult;
  Result.Content := AJson;
  Result.StructuredJson := AJson;
end;

class function TAefosMCPToolResult.Structured(const AValue: TJSONObject;
  AOwnsValue: Boolean): TAefosMCPToolResult;
var
  LJson: string;
begin
  try
    if not Assigned(AValue) then
      raise EAefosMCPInvalidParams.Create('Structured result cannot be nil');
    LJson := AValue.ToJSON;
    Result := EmptyResult;
    Result.Content := LJson;
    Result.StructuredJson := LJson;
  finally
    if AOwnsValue and Assigned(AValue) then
      AValue.Free;
  end;
end;

class function TAefosMCPToolResult.Error(const AMessage: string): TAefosMCPToolResult;
begin
  Result := EmptyResult;
  Result.Content := AMessage;
  Result.IsError := True;
end;

class function TAefosMCPToolResult.Image(const ABase64Data: string;
  const AMimeType: string): TAefosMCPToolResult;
begin
  Result := EmptyResult;
  Result.ImageBase64 := ABase64Data;
  if AMimeType <> '' then
    Result.ImageMimeType := AMimeType
  else
    Result.ImageMimeType := 'image/png';
end;

class function TAefosMCPToolResult.Audio(const ABase64Data: string;
  const AMimeType: string): TAefosMCPToolResult;
begin
  Result := EmptyResult;
  Result.AddAudio(ABase64Data, AMimeType);
end;

procedure TAefosMCPToolResult.AddText(const AText: string);
begin
  AppendItem(MakeTextContentItem(AText));
end;

procedure TAefosMCPToolResult.AddImage(const ABase64Data: string;
  const AMimeType: string);
begin
  AppendItem(MakeImageContentItem(ABase64Data, AMimeType));
end;

procedure TAefosMCPToolResult.AddImage(const ABytes: TBytes;
  const AMimeType: string);
begin
  AddImage(AefosMCPBytesToBase64(ABytes), AMimeType);
end;

procedure TAefosMCPToolResult.AddAudio(const ABase64Data: string;
  const AMimeType: string);
var
  LMime: string;
begin
  LMime := AMimeType;
  if LMime = '' then
    LMime := 'audio/wav';
  AppendItem(MakeContentItem(mckAudio, '', ABase64Data, LMime, '', '', '', ''));
end;

procedure TAefosMCPToolResult.AddAudio(const ABytes: TBytes;
  const AMimeType: string);
begin
  AddAudio(AefosMCPBytesToBase64(ABytes), AMimeType);
end;

procedure TAefosMCPToolResult.AddResourceLink(const AUri, AName: string;
  const ADescription: string; const AMimeType: string);
begin
  AppendItem(MakeResourceLinkContentItem(AUri, AName, ADescription, AMimeType));
end;

procedure TAefosMCPToolResult.AddEmbeddedText(const AUri, AText: string;
  const AMimeType: string);
begin
  AppendItem(MakeEmbeddedTextContentItem(AUri, AText, AMimeType));
end;

procedure TAefosMCPToolResult.AddEmbeddedBlob(const AUri, ABase64Data: string;
  const AMimeType: string);
var
  LMime: string;
begin
  if Trim(AUri) = '' then
    raise EAefosMCPInvalidParams.Create('Embedded resource URI cannot be empty');
  LMime := AMimeType;
  if LMime = '' then
    LMime := 'application/octet-stream';
  AppendItem(MakeContentItem(mckEmbeddedBlob, '', ABase64Data, LMime, AUri, '', '', ''));
end;

procedure TAefosMCPToolResult.AddEmbeddedBlob(const AUri: string;
  const ABytes: TBytes; const AMimeType: string);
begin
  AddEmbeddedBlob(AUri, AefosMCPBytesToBase64(ABytes), AMimeType);
end;

{ TAefosMCPPromptResult }

procedure TAefosMCPPromptResult.AppendMessage(ARole: TAefosMCPPromptRole;
  const AItem: TAefosMCPContentItem);
var
  LLen: Integer;
begin
  LLen := Length(Messages);
  SetLength(Messages, LLen + 1);
  Messages[LLen].Role := ARole;
  Messages[LLen].Content := AItem;
end;

procedure TAefosMCPPromptResult.AddText(ARole: TAefosMCPPromptRole;
  const AText: string);
begin
  AppendMessage(ARole, MakeTextContentItem(AText));
end;

procedure TAefosMCPPromptResult.AddUserText(const AText: string);
begin
  AddText(mprUser, AText);
end;

procedure TAefosMCPPromptResult.AddAssistantText(const AText: string);
begin
  AddText(mprAssistant, AText);
end;

procedure TAefosMCPPromptResult.AddImage(ARole: TAefosMCPPromptRole;
  const ABase64Data: string; const AMimeType: string);
begin
  AppendMessage(ARole, MakeImageContentItem(ABase64Data, AMimeType));
end;

procedure TAefosMCPPromptResult.AddImage(ARole: TAefosMCPPromptRole;
  const ABytes: TBytes; const AMimeType: string);
begin
  AddImage(ARole, AefosMCPBytesToBase64(ABytes), AMimeType);
end;

procedure TAefosMCPPromptResult.AddEmbeddedText(ARole: TAefosMCPPromptRole;
  const AUri, AText: string; const AMimeType: string);
begin
  AppendMessage(ARole, MakeEmbeddedTextContentItem(AUri, AText, AMimeType));
end;

procedure TAefosMCPPromptResult.AddResourceLink(ARole: TAefosMCPPromptRole;
  const AUri, AName: string; const ADescription: string; const AMimeType: string);
begin
  AppendMessage(ARole, MakeResourceLinkContentItem(AUri, AName, ADescription, AMimeType));
end;

{ EAefosMCPError }

constructor EAefosMCPError.Create(ACode: Integer; const AMessage: string);
begin
  inherited Create(AMessage);
  FCode := ACode;
end;

constructor EAefosMCPError.CreateFmt(ACode: Integer; const AMessage: string;
  const Args: array of const);
begin
  inherited CreateFmt(AMessage, Args);
  FCode := ACode;
end;

{ EAefosMCPUnauthorized }

constructor EAefosMCPUnauthorized.Create(const AMessage: string);
begin
  inherited Create(AEFOS_MCP_ERR_UNAUTHORIZED, AMessage);
end;

constructor EAefosMCPUnauthorized.CreateFmt(const AMessage: string;
  const Args: array of const);
begin
  inherited CreateFmt(AEFOS_MCP_ERR_UNAUTHORIZED, AMessage, Args);
end;

{ EAefosMCPForbidden }

constructor EAefosMCPForbidden.Create(const AMessage: string);
begin
  inherited Create(AEFOS_MCP_ERR_FORBIDDEN, AMessage);
end;

constructor EAefosMCPForbidden.CreateFmt(const AMessage: string;
  const Args: array of const);
begin
  inherited CreateFmt(AEFOS_MCP_ERR_FORBIDDEN, AMessage, Args);
end;

{ EAefosMCPInvalidParams }

constructor EAefosMCPInvalidParams.Create(const AMessage: string);
begin
  inherited Create(AEFOS_MCP_ERR_INVALID_PARAMS, AMessage);
end;

constructor EAefosMCPInvalidParams.CreateFmt(const AMessage: string;
  const Args: array of const);
begin
  inherited CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS, AMessage, Args);
end;

{ EAefosMCPFluentError }

constructor EAefosMCPFluentError.Create(const AMessage: string);
begin
  inherited Create(AEFOS_MCP_ERR_INVALID_PARAMS, AMessage);
end;

{ EAefosMCPDuplicateTool }

constructor EAefosMCPDuplicateTool.Create(const AToolName: string);
begin
  inherited Create(Format('Tool "%s" is already registered', [AToolName]));
  FToolName := AToolName;
end;

{ EAefosMCPInvalidToolName }

constructor EAefosMCPInvalidToolName.Create(const AToolName: string);
begin
  inherited Create(Format('Invalid tool name "%s". Tool names must match ^[a-zA-Z0-9_-]{1,64}$', [AToolName]));
  FToolName := AToolName;
end;

{ EAefosMCPMissingHandler }

constructor EAefosMCPMissingHandler.Create(const AToolName: string);
begin
  inherited Create(Format('Tool "%s" has no Execute handler', [AToolName]));
  FToolName := AToolName;
end;

function TryParseIsoDateTime(const AText: string; out ADateTime: TDateTime): Boolean;
var
  LTrimmed: string;
  LY, LM, LD: Integer;
  LH, LMin, LS, LMS: Integer;
  LPos: Integer;
  LMsStr: string;
  LDateVal, LTimeVal: TDateTime;
begin
  Result := False;
  ADateTime := 0.0;
  LTrimmed := Trim(AText);
  if (Length(LTrimmed) >= 2) and (LTrimmed[1] = '"') and (LTrimmed[Length(LTrimmed)] = '"') then
    LTrimmed := Trim(Copy(LTrimmed, 2, Length(LTrimmed) - 2));

  if Length(LTrimmed) < 10 then
    Exit;

  if (LTrimmed[5] <> '-') or (LTrimmed[8] <> '-') then
    Exit;

  LY := StrToIntDef(Copy(LTrimmed, 1, 4), -1);
  LM := StrToIntDef(Copy(LTrimmed, 6, 2), -1);
  LD := StrToIntDef(Copy(LTrimmed, 9, 2), -1);
  if (LY < 1) or (LM < 1) or (LM > 12) or (LD < 1) or (LD > 31) then
    Exit;

  if not TryEncodeDate(LY, LM, LD, LDateVal) then
    Exit;

  if (Length(LTrimmed) = 10) or
     ((Length(LTrimmed) = 11) and ((LTrimmed[11] = 'Z') or (LTrimmed[11] = 'z'))) then
  begin
    ADateTime := LDateVal;
    Result := True;
    Exit;
  end;

  if (LTrimmed[11] <> 'T') and (LTrimmed[11] <> 't') and (LTrimmed[11] <> ' ') then
    Exit;

  if Length(LTrimmed) < 19 then
    Exit;

  if (LTrimmed[14] <> ':') or (LTrimmed[17] <> ':') then
    Exit;

  LH := StrToIntDef(Copy(LTrimmed, 12, 2), -1);
  LMin := StrToIntDef(Copy(LTrimmed, 15, 2), -1);
  LS := StrToIntDef(Copy(LTrimmed, 18, 2), -1);
  if (LH < 0) or (LH > 23) or (LMin < 0) or (LMin > 59) or (LS < 0) or (LS > 59) then
    Exit;

  LMS := 0;
  LPos := 20;
  if (Length(LTrimmed) >= 20) and (LTrimmed[20] = '.') then
  begin
    LPos := 21;
    LMsStr := '';
    while (LPos <= Length(LTrimmed)) and (LTrimmed[LPos] >= '0') and (LTrimmed[LPos] <= '9') do
    begin
      LMsStr := LMsStr + LTrimmed[LPos];
      Inc(LPos);
    end;
    if Length(LMsStr) > 3 then
      LMsStr := Copy(LMsStr, 1, 3)
    else
    begin
      while Length(LMsStr) < 3 do
        LMsStr := LMsStr + '0';
    end;
    LMS := StrToIntDef(LMsStr, 0);
  end;

  if not TryEncodeTime(LH, LMin, LS, LMS, LTimeVal) then
    Exit;

  {$IFDEF FPC}
  ADateTime := ComposeDateTime(LDateVal, LTimeVal);
  {$ELSE}
  // Delphi has no ComposeDateTime: the date carries the sign, the time the fraction.
  if LDateVal < 0 then
    ADateTime := Trunc(LDateVal) - Abs(Frac(LTimeVal))
  else
    ADateTime := Trunc(LDateVal) + Abs(Frac(LTimeVal));
  {$ENDIF}
  Result := True;
end;

function DateTimeToIsoString(const ADateTime: TDateTime; ADateOnly: Boolean): string;
begin
  if ADateOnly then
    Result := FormatDateTime('yyyy-mm-dd', ADateTime)
  else
    Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', ADateTime);
end;

{ TAefosMCPToolContext }

constructor TAefosMCPToolContext.Create(const AParams: TJSONObject);
begin
  inherited Create;
  FParams := AParams;
  FCallerToken := '';
  FRemoteAddress := '';
  FServerName := '';
  FPrincipal := '';
  FSessionId := '';
  FScopes := '';
  FMarshalCallback := nil;
end;

constructor TAefosMCPToolContext.Create(const AParams: TJSONObject;
  const ACallerToken, ARemoteAddress, AServerName: string;
  const AMarshalCallback: TAefosMCPMarshalCallback);
begin
  inherited Create;
  FParams := AParams;
  FCallerToken := ACallerToken;
  FRemoteAddress := ARemoteAddress;
  FServerName := AServerName;
  FPrincipal := '';
  FSessionId := '';
  FScopes := '';
  FMarshalCallback := AMarshalCallback;
end;

constructor TAefosMCPToolContext.Create(const ACallerToken, ARemoteAddress,
  AServerName: string; const AMarshalCallback: TAefosMCPMarshalCallback);
begin
  inherited Create;
  FParams := nil;
  FCallerToken := ACallerToken;
  FRemoteAddress := ARemoteAddress;
  FServerName := AServerName;
  FPrincipal := '';
  FSessionId := '';
  FScopes := '';
  FMarshalCallback := AMarshalCallback;
end;

constructor TAefosMCPToolContext.Create(const AParams: TJSONObject;
  const ACallerToken, ARemoteAddress, AServerName,
  APrincipal, ASessionId: string;
  const AMarshalCallback: TAefosMCPMarshalCallback);
begin
  inherited Create;
  FParams := AParams;
  FCallerToken := ACallerToken;
  FRemoteAddress := ARemoteAddress;
  FServerName := AServerName;
  FPrincipal := APrincipal;
  FSessionId := ASessionId;
  FScopes := '';
  FMarshalCallback := AMarshalCallback;
end;

constructor TAefosMCPToolContext.Create(const AParams: TJSONObject;
  const ACallerToken, ARemoteAddress, AServerName,
  APrincipal, ASessionId, AScopes: string;
  const AMarshalCallback: TAefosMCPMarshalCallback);
begin
  inherited Create;
  FParams := AParams;
  FCallerToken := ACallerToken;
  FRemoteAddress := ARemoteAddress;
  FServerName := AServerName;
  FPrincipal := APrincipal;
  FSessionId := ASessionId;
  FScopes := AScopes;
  FMarshalCallback := AMarshalCallback;
end;

function TAefosMCPToolContext.GetCallerToken: string;
begin
  Result := FCallerToken;
end;

function TAefosMCPToolContext.GetRemoteAddress: string;
begin
  Result := FRemoteAddress;
end;

function TAefosMCPToolContext.GetServerName: string;
begin
  Result := FServerName;
end;

function TAefosMCPToolContext.GetSessionId: string;
begin
  Result := FSessionId;
end;

function TAefosMCPToolContext.GetPrincipal: string;
begin
  Result := FPrincipal;
end;

function TAefosMCPToolContext.GetScopes: string;
begin
  Result := FScopes;
end;

function TAefosMCPToolContext.HasScope(const AScope: string): Boolean;
begin
  Result := AefosMCPScopesSatisfied(FScopes, AScope);
end;

procedure TAefosMCPToolContext.MarshalToMainThread(const AProc: TAefosMCPMainThreadProc);
begin
  if not Assigned(AProc) then
    Exit;
  if Assigned(FMarshalCallback) then
    FMarshalCallback(AProc)
  else
    AProc();
end;

function TAefosMCPToolContext.FindParam(const AName: string): TJSONValue;
begin
  Result := nil;
  if Assigned(FParams) then
    Result := FParams.GetValue(AName);
end;

function TAefosMCPToolContext.Has(const AName: string): Boolean;
var
  LVal: TJSONValue;
begin
  LVal := FindParam(AName);
  Result := Assigned(LVal) and (not (LVal is TJSONNull));
end;

function TAefosMCPToolContext.RawParams: TJSONObject;
begin
  Result := FParams;
end;

function TAefosMCPToolContext.AsString(const AName: string): string;
var
  LVal: TJSONValue;
begin
  LVal := FindParam(AName);
  if (not Assigned(LVal)) or (LVal is TJSONNull) then
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" is required', [AName]);
  if AefosMCPIsJsonString(LVal) then
    Result := TJSONString(LVal).Value
  else
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be string', [AName]);
end;

function TAefosMCPToolContext.AsInteger(const AName: string): Integer;
var
  LVal: TJSONValue;
  LNum: TJSONNumber;
begin
  LVal := FindParam(AName);
  if (not Assigned(LVal)) or (LVal is TJSONNull) then
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" is required', [AName]);
  if (LVal is TJSONNumber) and (Frac(TJSONNumber(LVal).AsDouble) = 0) then
  begin
    LNum := TJSONNumber(LVal);
    Result := LNum.AsInt;
  end
  else
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be integer', [AName]);
end;

function TAefosMCPToolContext.AsInt64(const AName: string): Int64;
var
  LVal: TJSONValue;
  LNum: TJSONNumber;
begin
  LVal := FindParam(AName);
  if (not Assigned(LVal)) or (LVal is TJSONNull) then
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" is required', [AName]);
  if (LVal is TJSONNumber) and (Frac(TJSONNumber(LVal).AsDouble) = 0) then
  begin
    LNum := TJSONNumber(LVal);
    Result := StrToInt64Def(LNum.Value, Trunc(LNum.AsDouble));
  end
  else
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be integer', [AName]);
end;

function TAefosMCPToolContext.AsFloat(const AName: string): Double;
var
  LVal: TJSONValue;
begin
  LVal := FindParam(AName);
  if (not Assigned(LVal)) or (LVal is TJSONNull) then
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" is required', [AName]);
  if LVal is TJSONNumber then
    Result := TJSONNumber(LVal).AsDouble
  else
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be number', [AName]);
end;

function TAefosMCPToolContext.AsBoolean(const AName: string): Boolean;
var
  LVal: TJSONValue;
begin
  LVal := FindParam(AName);
  if (not Assigned(LVal)) or (LVal is TJSONNull) then
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" is required', [AName]);
  if LVal is TJSONBool then
    Result := TJSONBool(LVal).AsBoolean
  else
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be boolean', [AName]);
end;

function TAefosMCPToolContext.AsDateTime(const AName: string): TDateTime;
var
  LVal: TJSONValue;
  LStr: string;
begin
  LVal := FindParam(AName);
  if (not Assigned(LVal)) or (LVal is TJSONNull) then
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" is required', [AName]);
  if not AefosMCPIsJsonString(LVal) then
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be an ISO 8601 date', [AName]);
  LStr := TJSONString(LVal).Value;
  if not TryParseIsoDateTime(LStr, Result) then
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be an ISO 8601 date', [AName]);
end;

function TAefosMCPToolContext.AsDate(const AName: string): TDateTime;
var
  LVal: TJSONValue;
  LStr: string;
  LDT: TDateTime;
begin
  LVal := FindParam(AName);
  if (not Assigned(LVal)) or (LVal is TJSONNull) then
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" is required', [AName]);
  if not AefosMCPIsJsonString(LVal) then
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be an ISO 8601 date', [AName]);
  LStr := TJSONString(LVal).Value;
  if not TryParseIsoDateTime(LStr, LDT) then
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be an ISO 8601 date', [AName]);
  Result := Trunc(LDT);
end;

function TAefosMCPToolContext.AsObject(const AName: string): TJSONObject;
var
  LVal: TJSONValue;
begin
  LVal := FindParam(AName);
  if (not Assigned(LVal)) or (LVal is TJSONNull) then
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" is required', [AName]);
  if LVal is TJSONObject then
    Result := TJSONObject(LVal)
  else
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be object', [AName]);
end;

function TAefosMCPToolContext.AsArray(const AName: string): TJSONArray;
var
  LVal: TJSONValue;
begin
  LVal := FindParam(AName);
  if (not Assigned(LVal)) or (LVal is TJSONNull) then
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" is required', [AName]);
  if LVal is TJSONArray then
    Result := TJSONArray(LVal)
  else
    raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be array', [AName]);
end;

function TAefosMCPToolContext.StringOr(const AName, ADefault: string): string;
begin
  if not Has(AName) then
    Result := ADefault
  else
    Result := AsString(AName);
end;

function TAefosMCPToolContext.IntegerOr(const AName: string; ADefault: Integer): Integer;
begin
  if not Has(AName) then
    Result := ADefault
  else
    Result := AsInteger(AName);
end;

function TAefosMCPToolContext.FloatOr(const AName: string; ADefault: Double): Double;
begin
  if not Has(AName) then
    Result := ADefault
  else
    Result := AsFloat(AName);
end;

function TAefosMCPToolContext.BooleanOr(const AName: string; ADefault: Boolean): Boolean;
begin
  if not Has(AName) then
    Result := ADefault
  else
    Result := AsBoolean(AName);
end;

function TAefosMCPToolContext.DateTimeOr(const AName: string; const ADefault: TDateTime): TDateTime;
begin
  if not Has(AName) then
    Result := ADefault
  else
    Result := AsDateTime(AName);
end;

{ TAefosMCPResourceResult }

procedure TAefosMCPResourceResult.SetText(const AText: string; const AMimeType: string);
begin
  Text := AText;
  Blob := '';
  MimeType := AMimeType;
  IsBinary := False;
end;

procedure TAefosMCPResourceResult.SetBytes(const ABytes: TBytes; const AMimeType: string);
begin
  Text := '';
  Blob := AefosMCPBytesToBase64(ABytes);
  MimeType := AMimeType;
  IsBinary := True;
end;

procedure TAefosMCPResourceResult.SetBase64(const ABase64: string; const AMimeType: string);
begin
  Text := '';
  Blob := ABase64;
  MimeType := AMimeType;
  IsBinary := True;
end;

function AefosMCPIsValidUtf8(const ABytes: TBytes; AOffset: Integer; ALength: Integer): Boolean;
var
  LEnd: Integer;
  LI: Integer;
  LB1: Byte;
  LB2: Byte;
  LB3: Byte;
  LB4: Byte;
begin
  if ALength < 0 then
    ALength := Length(ABytes) - AOffset;
  if (AOffset < 0) or (ALength < 0) or (AOffset + ALength > Length(ABytes)) then
    Exit(False);
  LEnd := AOffset + ALength;
  LI := AOffset;
  while LI < LEnd do
  begin
    LB1 := ABytes[LI];
    if LB1 <= $7F then
      Inc(LI)
    else if (LB1 >= $C2) and (LB1 <= $DF) then
    begin
      if LI + 1 >= LEnd then
        Exit(False);
      LB2 := ABytes[LI + 1];
      if (LB2 < $80) or (LB2 > $BF) then
        Exit(False);
      Inc(LI, 2);
    end
    else if (LB1 >= $E0) and (LB1 <= $EF) then
    begin
      if LI + 2 >= LEnd then
        Exit(False);
      LB2 := ABytes[LI + 1];
      LB3 := ABytes[LI + 2];
      if (LB2 < $80) or (LB2 > $BF) or (LB3 < $80) or (LB3 > $BF) then
        Exit(False);
      if (LB1 = $E0) and (LB2 < $A0) then
        Exit(False);
      if (LB1 = $ED) and (LB2 > $9F) then
        Exit(False);
      Inc(LI, 3);
    end
    else if (LB1 >= $F0) and (LB1 <= $F4) then
    begin
      if LI + 3 >= LEnd then
        Exit(False);
      LB2 := ABytes[LI + 1];
      LB3 := ABytes[LI + 2];
      LB4 := ABytes[LI + 3];
      if (LB2 < $80) or (LB2 > $BF) or (LB3 < $80) or (LB3 > $BF) or (LB4 < $80) or (LB4 > $BF) then
        Exit(False);
      if (LB1 = $F0) and (LB2 < $90) then
        Exit(False);
      if (LB1 = $F4) and (LB2 > $8F) then
        Exit(False);
      Inc(LI, 4);
    end
    else
      Exit(False);
  end;
  Result := True;
end;

function IsUriTemplateVarChar(ACh: Char): Boolean;
begin
  Result := ((ACh >= 'A') and (ACh <= 'Z')) or
            ((ACh >= 'a') and (ACh <= 'z')) or
            ((ACh >= '0') and (ACh <= '9')) or
            (ACh = '_');
end;

function AefosMCPValidateUriTemplate(const ATemplate: string; out AError: string): Boolean;
var
  LI: Integer;
  LLen: Integer;
  LInBrace: Boolean;
  LVarStart: Integer;
  LPrevWasClose: Boolean;
  LVarName: string;
  LSeen: TStringList;
  LCh: Char;
begin
  AError := '';
  if Trim(ATemplate) = '' then
  begin
    AError := 'URI template cannot be empty';
    Exit(False);
  end;

  LSeen := TStringList.Create;
  try
    LSeen.CaseSensitive := True;
    LInBrace := False;
    LVarStart := 0;
    LPrevWasClose := False;
    LLen := Length(ATemplate);
    for LI := 1 to LLen do
    begin
      LCh := ATemplate[LI];
      if LCh = '{' then
      begin
        if LInBrace then
        begin
          AError := 'Nested braces are not allowed in URI template';
          Exit(False);
        end;
        if LPrevWasClose then
        begin
          AError := 'Adjacent template variables without a literal separator are not allowed';
          Exit(False);
        end;
        LInBrace := True;
        LVarStart := LI + 1;
        LPrevWasClose := False;
      end
      else if LCh = '}' then
      begin
        if not LInBrace then
        begin
          AError := 'Unbalanced closing brace in URI template';
          Exit(False);
        end;
        LVarName := Copy(ATemplate, LVarStart, LI - LVarStart);
        if LVarName = '' then
        begin
          AError := 'Empty variable name in URI template';
          Exit(False);
        end;
        if LSeen.IndexOf(LVarName) >= 0 then
        begin
          AError := Format('Duplicate variable "%s" in URI template', [LVarName]);
          Exit(False);
        end;
        LSeen.Add(LVarName);
        LInBrace := False;
        LPrevWasClose := True;
      end
      else
      begin
        LPrevWasClose := False;
        if LInBrace and (not IsUriTemplateVarChar(LCh)) then
        begin
          AError := Format('Invalid character "%s" in URI template variable name', [LCh]);
          Exit(False);
        end;
      end;
    end;

    if LInBrace then
    begin
      AError := 'Unclosed brace in URI template';
      Exit(False);
    end;
  finally
    LSeen.Free;
  end;
  Result := True;
end;

function HexVal(ACh: Char): Integer;
begin
  if (ACh >= '0') and (ACh <= '9') then
    Result := Ord(ACh) - Ord('0')
  else if (ACh >= 'A') and (ACh <= 'F') then
    Result := Ord(ACh) - Ord('A') + 10
  else if (ACh >= 'a') and (ACh <= 'f') then
    Result := Ord(ACh) - Ord('a') + 10
  else
    Result := -1;
end;

function TryPercentDecodeUtf8(const ARaw: string; out ADecoded: string): Boolean;
var
  LBytes: TBytes;
  LByteCount: Integer;
  LI: Integer;
  LLen: Integer;
  LHi: Integer;
  LLo: Integer;
  LCh: Char;
  LCharBytes: TBytes;
  LJ: Integer;

  procedure EnsureCap(ANeeded: Integer);
  var
    LCap: Integer;
  begin
    LCap := Length(LBytes);
    if ANeeded <= LCap then
      Exit;
    if LCap = 0 then
      LCap := 64;
    while LCap < ANeeded do
      LCap := LCap * 2;
    SetLength(LBytes, LCap);
  end;

begin
  Result := False;
  ADecoded := '';
  LLen := Length(ARaw);
  if LLen = 0 then
    Exit(False);

  SetLength(LBytes, LLen);
  LByteCount := 0;
  LI := 1;
  while LI <= LLen do
  begin
    LCh := ARaw[LI];
    if (LCh = '/') or (LCh = '?') or (LCh = '#') then
      Exit(False);
    if LCh = '%' then
    begin
      if LI + 2 > LLen then
        Exit(False);
      LHi := HexVal(ARaw[LI + 1]);
      LLo := HexVal(ARaw[LI + 2]);
      if (LHi < 0) or (LLo < 0) then
        Exit(False);
      EnsureCap(LByteCount + 1);
      LBytes[LByteCount] := Byte((LHi shl 4) or LLo);
      Inc(LByteCount);
      Inc(LI, 3);
    end
    else if Ord(LCh) <= $7F then
    begin
      EnsureCap(LByteCount + 1);
      LBytes[LByteCount] := Byte(Ord(LCh));
      Inc(LByteCount);
      Inc(LI);
    end
    else
    begin
      LCharBytes := TEncoding.UTF8.GetBytes(string(LCh));
      EnsureCap(LByteCount + Length(LCharBytes));
      for LJ := 0 to Length(LCharBytes) - 1 do
      begin
        LBytes[LByteCount] := LCharBytes[LJ];
        Inc(LByteCount);
      end;
      Inc(LI);
    end;
  end;

  if not AefosMCPIsValidUtf8(LBytes, 0, LByteCount) then
    Exit(False);

  ADecoded := TEncoding.UTF8.GetString(LBytes, 0, LByteCount);
  // Reject path separators, control chars and dot segments after decoding.
  if (ADecoded = '') or (ADecoded = '.') or (ADecoded = '..') then
    Exit(False);
  for LI := 1 to Length(ADecoded) do
  begin
    LCh := ADecoded[LI];
    if (LCh = '/') or (LCh = '\') or (Ord(LCh) < 32) then
      Exit(False);
  end;
  Result := True;
end;

function MatchLiteralAt(const AUri: string; AUriPos: Integer;
  const ATemplate: string; ATplStart, ATplLen: Integer): Boolean;
var
  LI: Integer;
begin
  if AUriPos + ATplLen - 1 > Length(AUri) then
    Exit(False);
  for LI := 0 to ATplLen - 1 do
  begin
    if AUri[AUriPos + LI] <> ATemplate[ATplStart + LI] then
      Exit(False);
  end;
  Result := True;
end;

function AefosMCPMatchUriTemplate(const ATemplate, AUri: string;
  const AVariables: TJSONObject): Boolean;
var
  LErr: string;
  LTplPos: Integer;
  LUriPos: Integer;
  LLenTpl: Integer;
  LLenUri: Integer;
  LOpenBrace: Integer;
  LCloseBrace: Integer;
  LLitLen: Integer;
  LVarName: string;
  LNextOpen: Integer;
  LNextLitStart: Integer;
  LNextLitLen: Integer;
  LScanPos: Integer;
  LMatchPos: Integer;
  LRawVal: string;
  LDecodedVal: string;
  LNames: TStringList;
  LValues: TStringList;
  LI: Integer;
begin
  Result := False;
  if not AefosMCPValidateUriTemplate(ATemplate, LErr) then
    Exit;

  LLenTpl := Length(ATemplate);
  LLenUri := Length(AUri);
  LTplPos := 1;
  LUriPos := 1;

  LNames := TStringList.Create;
  LValues := TStringList.Create;
  try
    while LTplPos <= LLenTpl do
    begin
      LOpenBrace := Pos('{', ATemplate, LTplPos);
      if LOpenBrace = 0 then
        LLitLen := LLenTpl - LTplPos + 1
      else
        LLitLen := LOpenBrace - LTplPos;

      if LLitLen > 0 then
      begin
        if not MatchLiteralAt(AUri, LUriPos, ATemplate, LTplPos, LLitLen) then
          Exit(False);
        Inc(LUriPos, LLitLen);
      end;

      if LOpenBrace = 0 then
      begin
        LTplPos := LLenTpl + 1;
        Break;
      end;

      LCloseBrace := Pos('}', ATemplate, LOpenBrace + 1);
      if LCloseBrace = 0 then
        Exit(False);

      LVarName := Copy(ATemplate, LOpenBrace + 1, LCloseBrace - LOpenBrace - 1);
      LTplPos := LCloseBrace + 1;

      if LTplPos > LLenTpl then
      begin
        LRawVal := Copy(AUri, LUriPos, LLenUri - LUriPos + 1);
        LUriPos := LLenUri + 1;
      end
      else
      begin
        LNextLitStart := LTplPos;
        LNextOpen := Pos('{', ATemplate, LNextLitStart);
        if LNextOpen = 0 then
          LNextLitLen := LLenTpl - LNextLitStart + 1
        else
          LNextLitLen := LNextOpen - LNextLitStart;

        LMatchPos := 0;
        LScanPos := LUriPos;
        while LScanPos <= LLenUri - LNextLitLen + 1 do
        begin
          if (LScanPos > LUriPos) and
             MatchLiteralAt(AUri, LScanPos, ATemplate, LNextLitStart, LNextLitLen) then
          begin
            LMatchPos := LScanPos;
            Break;
          end;
          if (AUri[LScanPos] = '/') or (AUri[LScanPos] = '?') or (AUri[LScanPos] = '#') then
            Exit(False);
          Inc(LScanPos);
        end;

        if LMatchPos = 0 then
          Exit(False);

        LRawVal := Copy(AUri, LUriPos, LMatchPos - LUriPos);
        LUriPos := LMatchPos;
      end;

      if not TryPercentDecodeUtf8(LRawVal, LDecodedVal) then
        Exit(False);

      LNames.Add(LVarName);
      LValues.Add(LDecodedVal);
    end;

    if LUriPos <> LLenUri + 1 then
      Exit(False);

    if Assigned(AVariables) then
    begin
      for LI := 0 to LNames.Count - 1 do
        AVariables.AddPair(LNames[LI], LValues[LI]);
    end;
    Result := True;
  finally
    LValues.Free;
    LNames.Free;
  end;
end;

end.
