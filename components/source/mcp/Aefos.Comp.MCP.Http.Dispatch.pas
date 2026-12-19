unit Aefos.Comp.MCP.Http.Dispatch;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  Aefos.Comp.MCP.Types;

const
  AEFOS_MCP_HTTP_MAX_BODY_BYTES = 16 * 1024 * 1024;

type
  TAefosMCPHttpFrameStatusHandler = function(const AFrame: string;
    const ARequest: TAefosMCPRequestContext; out AHttpStatus: Integer): string of object;

  TAefosMCPHttpHeader = record
    Name: string;
    Value: string;
  end;

  TAefosMCPHttpRequest = record
    Method: string;
    Path: string;
    Body: string;
    RemoteAddress: string;
    BearerToken: string;
    ApiKey: string;
    SessionId: string;
    Origin: string;
    ProtocolVersionHeader: string;
  end;

  TAefosMCPHttpResponse = record
    StatusCode: Integer;
    ContentType: string;
    Body: string;
    Headers: array of TAefosMCPHttpHeader;
    procedure AddHeader(const AName, AValue: string);
  end;

  IAefosMCPHttpRequestProcessor = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F401B}']
    procedure Process(const ARequest: TAefosMCPHttpRequest;
      out AResponse: TAefosMCPHttpResponse);
  end;

  TAefosMCPHttpDispatcher = class(TInterfacedObject, IAefosMCPHttpRequestProcessor)
  private
    FEndpointPath: string;
    FAllowedOrigins: string;
    FHandler: TAefosMCPFrameHandler;
    FStatusHandler: TAefosMCPHttpFrameStatusHandler;
    FAuthenticator: IAefosMCPAuthenticator;
  public
    constructor Create;
    procedure SetAuthenticator(const AAuth: IAefosMCPAuthenticator);
    procedure SetFrameHandler(const AHandler: TAefosMCPFrameHandler);
    procedure SetFrameStatusHandler(const AHandler: TAefosMCPHttpFrameStatusHandler);
    function IsOriginAllowed(const AOrigin: string): Boolean;
    procedure Process(const ARequest: TAefosMCPHttpRequest;
      out AResponse: TAefosMCPHttpResponse);
    property EndpointPath: string read FEndpointPath write FEndpointPath;
    property AllowedOrigins: string read FAllowedOrigins write FAllowedOrigins;
  end;

procedure AefosMCPHttpApplyHeader(var ARequest: TAefosMCPHttpRequest;
  const AName, AValue: string);
function AefosMCPHttpStatusText(AStatus: Integer): string;
function AefosMCPHttpStripQueryString(const ARawPath: string): string;

implementation

function IsLegacyProtocolVersion(const AVersion: string): Boolean;
begin
  Result := (AVersion = '2024-11-05') or (AVersion = '2025-03-26') or
            (AVersion = '2025-06-18') or (AVersion = '2025-11-25');
end;

function StartsWithTextCI(const AText, APrefix: string): Boolean;
begin
  if Length(AText) < Length(APrefix) then
    Result := False
  else
    Result := SameText(Copy(AText, 1, Length(APrefix)), APrefix);
end;

function NormalizeOriginEntry(const AOrigin: string): string;
begin
  Result := LowerCase(Trim(AOrigin));
  if (Length(Result) > 0) and (Result[Length(Result)] = '/') then
    Result := Copy(Result, 1, Length(Result) - 1);
end;

function TryGenerateSessionId(out ASessionId: string): Boolean;
var
  LGuid: TGUID;
begin
  if CreateGUID(LGuid) = 0 then
  begin
    ASessionId := LowerCase(Copy(GUIDToString(LGuid), 2, 36));
    Result := True;
  end
  else
  begin
    ASessionId := '';
    Result := False;
  end;
end;

procedure AddCorsHeaders(var AResponse: TAefosMCPHttpResponse;
  const AOrigin: string);
begin
  if AOrigin <> '' then
  begin
    AResponse.AddHeader('Access-Control-Allow-Origin', AOrigin);
    AResponse.AddHeader('Vary', 'Origin');
    AResponse.AddHeader('Access-Control-Expose-Headers',
      'Mcp-Session-Id, WWW-Authenticate');
  end;
end;

function AefosMCPHttpStripQueryString(const ARawPath: string): string;
var
  LQPos: Integer;
begin
  LQPos := Pos('?', ARawPath);
  if LQPos > 0 then
    Result := Copy(ARawPath, 1, LQPos - 1)
  else
    Result := ARawPath;
end;

procedure AefosMCPHttpApplyHeader(var ARequest: TAefosMCPHttpRequest;
  const AName, AValue: string);
var
  LName: string;
  LVal: string;
begin
  LName := Trim(AName);
  LVal := Trim(AValue);
  if SameText(LName, 'Authorization') then
  begin
    if StartsWithTextCI(LVal, 'Bearer ') then
      ARequest.BearerToken := Trim(Copy(LVal, 8, MaxInt));
  end
  else if SameText(LName, 'X-API-Key') then
    ARequest.ApiKey := LVal
  else if SameText(LName, 'Mcp-Session-Id') then
    ARequest.SessionId := LVal
  else if SameText(LName, 'Origin') then
    ARequest.Origin := LVal
  else if SameText(LName, 'MCP-Protocol-Version') then
    ARequest.ProtocolVersionHeader := LVal;
end;

function AefosMCPHttpStatusText(AStatus: Integer): string;
begin
  case AStatus of
    200: Result := '200 OK';
    202: Result := '202 Accepted';
    204: Result := '204 No Content';
    400: Result := '400 Bad Request';
    401: Result := '401 Unauthorized';
    403: Result := '403 Forbidden';
    404: Result := '404 Not Found';
    405: Result := '405 Method Not Allowed';
    411: Result := '411 Length Required';
    413: Result := '413 Payload Too Large';
    500: Result := '500 Internal Server Error';
    503: Result := '503 Service Unavailable';
  else
    Result := '200 OK';
  end;
end;

{ TAefosMCPHttpResponse }

procedure TAefosMCPHttpResponse.AddHeader(const AName, AValue: string);
var
  LLen: Integer;
begin
  LLen := Length(Headers);
  SetLength(Headers, LLen + 1);
  Headers[LLen].Name := AName;
  Headers[LLen].Value := AValue;
end;

{ TAefosMCPHttpDispatcher }

constructor TAefosMCPHttpDispatcher.Create;
begin
  inherited Create;
  FEndpointPath := '/mcp';
  FAllowedOrigins := '';
end;

procedure TAefosMCPHttpDispatcher.SetAuthenticator(
  const AAuth: IAefosMCPAuthenticator);
begin
  FAuthenticator := AAuth;
end;

procedure TAefosMCPHttpDispatcher.SetFrameHandler(
  const AHandler: TAefosMCPFrameHandler);
begin
  FHandler := AHandler;
end;

procedure TAefosMCPHttpDispatcher.SetFrameStatusHandler(
  const AHandler: TAefosMCPHttpFrameStatusHandler);
begin
  FStatusHandler := AHandler;
end;

function TAefosMCPHttpDispatcher.IsOriginAllowed(const AOrigin: string): Boolean;
var
  LNormOrigin: string;
  LList: string;
  LStart: Integer;
  LIdx: Integer;
  LEntry: string;
  LLen: Integer;
begin
  Result := False;
  LNormOrigin := NormalizeOriginEntry(AOrigin);
  if (LNormOrigin = '') or (LNormOrigin = 'null') then
    Exit;

  LList := FAllowedOrigins;
  LLen := Length(LList);
  LStart := 1;
  for LIdx := 1 to LLen + 1 do
  begin
    if (LIdx > LLen) or (LList[LIdx] = ',') or (LList[LIdx] = ';') then
    begin
      LEntry := NormalizeOriginEntry(Copy(LList, LStart, LIdx - LStart));
      if LEntry <> '' then
      begin
        if (LEntry = '*') or (LEntry = LNormOrigin) then
          Exit(True);
      end;
      LStart := LIdx + 1;
    end;
  end;
end;

procedure TAefosMCPHttpDispatcher.Process(const ARequest: TAefosMCPHttpRequest;
  out AResponse: TAefosMCPHttpResponse);
var
  LMethod: string;
  LReqCtx: TAefosMCPRequestContext;
  LExpectedPath: string;
  LPrincipal: string;
  LScopes: string;
  LAuthEx: IAefosMCPAuthenticatorEx;
  LHttpAuth: IAefosMCPHttpAuthenticator;
  LMetadataProvider: IAefosMCPResourceMetadataProvider;
  LMetadataJson: string;
  LChallenge: string;
  LAuthHttpStatus: Integer;
  LAuthOk: Boolean;
  LResponseText: string;
  LRespSessionId: string;
  LModernByHeader: Boolean;
  LHttpStatus: Integer;
begin
  AResponse.StatusCode := 200;
  AResponse.ContentType := '';
  AResponse.Body := '';
  SetLength(AResponse.Headers, 0);

  LMethod := ARequest.Method;
  LReqCtx.BearerToken := ARequest.BearerToken;
  LReqCtx.ApiKey := ARequest.ApiKey;
  LReqCtx.RemoteAddress := ARequest.RemoteAddress;
  LReqCtx.Path := AefosMCPHttpStripQueryString(ARequest.Path);
  LReqCtx.Origin := ARequest.Origin;
  LReqCtx.SessionId := '';
  LReqCtx.Principal := '';
  LReqCtx.Transport := 'http';
  LReqCtx.ProtocolVersionHeader := ARequest.ProtocolVersionHeader;
  LReqCtx.Scopes := '';

  if Assigned(FAuthenticator) and
     Supports(FAuthenticator, IAefosMCPResourceMetadataProvider, LMetadataProvider) and
     LMetadataProvider.TryGetResourceMetadata(LReqCtx.Path, LMetadataJson) then
  begin
    if (LReqCtx.Origin <> '') and (not IsOriginAllowed(LReqCtx.Origin)) then
    begin
      AResponse.StatusCode := 403;
      AResponse.ContentType := 'application/json';
      AResponse.Body := '{"error":"Origin not allowed"}';
      Exit;
    end;
    AddCorsHeaders(AResponse, LReqCtx.Origin);
    if SameText(LMethod, 'OPTIONS') then
    begin
      AResponse.StatusCode := 204;
      AResponse.AddHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
      Exit;
    end;
    if not SameText(LMethod, 'GET') then
    begin
      AResponse.StatusCode := 405;
      AResponse.ContentType := 'application/json';
      AResponse.Body := '{"error":"Method Not Allowed"}';
      AResponse.AddHeader('Allow', 'GET, OPTIONS');
      Exit;
    end;
    AResponse.StatusCode := 200;
    AResponse.ContentType := 'application/json';
    AResponse.Body := LMetadataJson;
    Exit;
  end;

  LExpectedPath := FEndpointPath;
  if LExpectedPath = '' then
    LExpectedPath := '/mcp';

  if LReqCtx.Path <> LExpectedPath then
  begin
    AResponse.StatusCode := 404;
    AResponse.ContentType := 'application/json';
    AResponse.Body := '{"error":"Not Found"}';
    Exit;
  end;

  if (LReqCtx.Origin <> '') and (not IsOriginAllowed(LReqCtx.Origin)) then
  begin
    AResponse.StatusCode := 403;
    AResponse.ContentType := 'application/json';
    AResponse.Body := '{"error":"Origin not allowed"}';
    Exit;
  end;
  AddCorsHeaders(AResponse, LReqCtx.Origin);

  if SameText(LMethod, 'OPTIONS') then
  begin
    AResponse.StatusCode := 204;
    AResponse.AddHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
    AResponse.AddHeader('Access-Control-Allow-Headers',
      'Content-Type, Authorization, X-API-Key, Mcp-Session-Id, MCP-Protocol-Version');
    Exit;
  end;

  if not SameText(LMethod, 'POST') then
  begin
    AResponse.StatusCode := 405;
    AResponse.ContentType := 'application/json';
    AResponse.Body := '{"error":"Method Not Allowed"}';
    AResponse.AddHeader('Allow', 'POST, OPTIONS');
    Exit;
  end;

  if Assigned(FAuthenticator) then
  begin
    LPrincipal := '';
    LScopes := '';
    if Supports(FAuthenticator, IAefosMCPHttpAuthenticator, LHttpAuth) then
    begin
      LChallenge := '';
      LAuthHttpStatus := 401;
      LAuthOk := LHttpAuth.AuthenticateHttp(LReqCtx, LPrincipal, LScopes,
        LChallenge, LAuthHttpStatus);
      if not LAuthOk then
      begin
        if LAuthHttpStatus = 403 then
        begin
          AResponse.StatusCode := 403;
          AResponse.ContentType := 'application/json';
          AResponse.Body := '{"error":"insufficient_scope"}';
          AResponse.AddHeader('WWW-Authenticate', LChallenge);
        end
        else
        begin
          AResponse.StatusCode := 401;
          AResponse.ContentType := 'application/json';
          AResponse.Body := '{"error":"Unauthorized"}';
          AResponse.AddHeader('WWW-Authenticate', LChallenge);
        end;
        Exit;
      end;
    end
    else
    begin
      if Supports(FAuthenticator, IAefosMCPAuthenticatorEx, LAuthEx) then
        LAuthOk := LAuthEx.AuthenticateWithScopes(LReqCtx, LPrincipal, LScopes)
      else
        LAuthOk := FAuthenticator.Authenticate(LReqCtx, LPrincipal);
      if not LAuthOk then
      begin
        AResponse.StatusCode := 401;
        AResponse.ContentType := 'application/json';
        AResponse.Body := '{"error":"Unauthorized"}';
        AResponse.AddHeader('WWW-Authenticate', 'Bearer');
        Exit;
      end;
    end;
    LReqCtx.Principal := LPrincipal;
    LReqCtx.Scopes := LScopes;
  end;

  if Trim(ARequest.Body) = '' then
  begin
    AResponse.StatusCode := 400;
    AResponse.ContentType := 'application/json';
    AResponse.Body := '{"error":"Empty request body"}';
    Exit;
  end;

  if (not Assigned(FStatusHandler)) and (not Assigned(FHandler)) then
  begin
    AResponse.StatusCode := 500;
    AResponse.ContentType := 'application/json';
    AResponse.Body := '{"error":"No frame handler configured"}';
    Exit;
  end;

  LModernByHeader := (LReqCtx.ProtocolVersionHeader <> '') and
    (not IsLegacyProtocolVersion(LReqCtx.ProtocolVersionHeader));

  if LModernByHeader then
  begin
    LReqCtx.SessionId := '';
  end
  else
  begin
    LRespSessionId := Trim(ARequest.SessionId);
    if LRespSessionId = '' then
    begin
      if not TryGenerateSessionId(LRespSessionId) then
      begin
        AResponse.StatusCode := 500;
        AResponse.ContentType := 'application/json';
        AResponse.Body := '{"error":"Failed to generate session ID"}';
        Exit;
      end;
    end;
    LReqCtx.SessionId := LRespSessionId;
    AResponse.AddHeader('Mcp-Session-Id', LRespSessionId);
  end;

  if Assigned(FStatusHandler) then
    LResponseText := FStatusHandler(ARequest.Body, LReqCtx, LHttpStatus)
  else
  begin
    LResponseText := FHandler(ARequest.Body, LReqCtx);
    if LResponseText = '' then
      LHttpStatus := 202
    else
      LHttpStatus := 200;
  end;

  if (LResponseText = '') or (LHttpStatus = 202) then
  begin
    AResponse.StatusCode := 202;
    AResponse.ContentType := '';
    AResponse.Body := '';
  end
  else
  begin
    AResponse.StatusCode := LHttpStatus;
    AResponse.ContentType := 'application/json';
    AResponse.Body := LResponseText;
  end;
end;

end.
