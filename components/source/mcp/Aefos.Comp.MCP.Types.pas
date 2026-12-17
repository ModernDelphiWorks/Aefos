unit Aefos.Comp.MCP.Types;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  Aefos.Compat.Json;

const
  AEFOS_MCP_PROTOCOL_VERSION = '2025-06-18';

  AEFOS_MCP_ERR_PARSE              = -32700;
  AEFOS_MCP_ERR_INVALID_REQUEST    = -32600;
  AEFOS_MCP_ERR_METHOD_NOT_FOUND   = -32601;
  AEFOS_MCP_ERR_INVALID_PARAMS     = -32602;
  AEFOS_MCP_ERR_INTERNAL           = -32603;
  AEFOS_MCP_ERR_UNAUTHORIZED       = -32001;
  AEFOS_MCP_ERR_FORBIDDEN          = -32002;
  AEFOS_MCP_ERR_RESOURCE_NOT_FOUND = -32003;
  AEFOS_MCP_ERR_GUARD_BLOCKED      = -32004;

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

  TAefosMCPToolContext = class(TInterfacedObject, IAefosMCPToolContext)
  private
    FParams: TJSONObject;
    FCallerToken: string;
    FRemoteAddress: string;
    FServerName: string;
    FPrincipal: string;
    FSessionId: string;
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

    function GetCallerToken: string;
    function GetRemoteAddress: string;
    function GetServerName: string;
    function GetSessionId: string;
    function GetPrincipal: string;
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
    mtkStdio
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
function AefosMCPIsJsonString(const AValue: TJSONValue): Boolean;
function AefosMCPCallerKey(const AContext: IAefosMCPToolContext): string;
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

end.
