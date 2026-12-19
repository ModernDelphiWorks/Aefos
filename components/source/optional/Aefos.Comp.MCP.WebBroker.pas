unit Aefos.Comp.MCP.WebBroker;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Masks,
  Web.HTTPApp,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Http.Dispatch,
  Aefos.Comp.MCP.Server;

type
  TAefosMCPWebChunkedBodyReader = function(const ARequest: TWebRequest;
    out ABody: TBytes; out AErrorStatus: Integer): Boolean;

  TAefosMCPWebBrokerDispatcher = class(TComponent, IWebDispatch)
  private
    FServer: TAefosMCPServer;
    FEnabled: Boolean;
    FMask: TMask;
    procedure SetServer(const AValue: TAefosMCPServer);
    function ReadWebHeader(const ARequest: TWebRequest;
      const AName: string): string;
    function ReadRequestBody(const ARequest: TWebRequest;
      out AErrorStatus: Integer): TBytes;
  protected
    procedure Notification(AComponent: TComponent;
      Operation: TOperation); override;
    { IWebDispatch }
    function DispatchEnabled: Boolean;
    function DispatchMask: TMask;
    function DispatchMethodType: TMethodType;
    function DispatchRequest(Sender: TObject; Request: TWebRequest;
      Response: TWebResponse): Boolean;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  published
    property Server: TAefosMCPServer read FServer write SetServer;
    property Enabled: Boolean read FEnabled write FEnabled default True;
  end;

procedure AefosMCPRegisterWebChunkedBodyReader(
  const AReader: TAefosMCPWebChunkedBodyReader);

implementation

var
  GChunkedBodyReader: TAefosMCPWebChunkedBodyReader = nil;

procedure AefosMCPRegisterWebChunkedBodyReader(
  const AReader: TAefosMCPWebChunkedBodyReader);
begin
  GChunkedBodyReader := AReader;
end;

{ TAefosMCPWebBrokerDispatcher }

constructor TAefosMCPWebBrokerDispatcher.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FEnabled := True;
  FMask := TMask.Create('*');
end;

destructor TAefosMCPWebBrokerDispatcher.Destroy;
begin
  if Assigned(FServer) then
    FServer.RemoveFreeNotification(Self);
  FServer := nil;
  FreeAndNil(FMask);
  inherited Destroy;
end;

procedure TAefosMCPWebBrokerDispatcher.Notification(AComponent: TComponent;
  Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FServer) then
    FServer := nil;
end;

procedure TAefosMCPWebBrokerDispatcher.SetServer(const AValue: TAefosMCPServer);
begin
  if FServer <> AValue then
  begin
    if Assigned(FServer) then
      FServer.RemoveFreeNotification(Self);
    FServer := AValue;
    if Assigned(FServer) then
      FServer.FreeNotification(Self);
  end;
end;

function TAefosMCPWebBrokerDispatcher.ReadWebHeader(
  const ARequest: TWebRequest; const AName: string): string;
var
  LCgiName: string;
begin
  Result := Trim(string(ARequest.GetFieldByName(AName)));
  if Result = '' then
  begin
    LCgiName := 'HTTP_' + StringReplace(UpperCase(AName), '-', '_', [rfReplaceAll]);
    Result := Trim(string(ARequest.GetFieldByName(LCgiName)));
  end;
end;

function TAefosMCPWebBrokerDispatcher.ReadRequestBody(
  const ARequest: TWebRequest; out AErrorStatus: Integer): TBytes;
var
  LTransferEncoding: string;
  LIsChunked: Boolean;
begin
  SetLength(Result, 0);
  AErrorStatus := 0;

  LTransferEncoding := ReadWebHeader(ARequest, 'Transfer-Encoding');
  LIsChunked := Pos('chunked', LowerCase(LTransferEncoding)) > 0;

  if LIsChunked then
  begin
    if Assigned(GChunkedBodyReader) and
       GChunkedBodyReader(ARequest, Result, AErrorStatus) then
      Exit;

    if ARequest.ContentLength <= 0 then
    begin
      AErrorStatus := 411;
      Exit;
    end;
  end;

  if ARequest.ContentLength > AEFOS_MCP_HTTP_MAX_BODY_BYTES then
  begin
    AErrorStatus := 413;
    Exit;
  end;

  if ARequest.ContentLength > Length(ARequest.RawContent) then
    ARequest.ReadTotalContent;
  Result := ARequest.RawContent;
  if Length(Result) > AEFOS_MCP_HTTP_MAX_BODY_BYTES then
  begin
    SetLength(Result, 0);
    AErrorStatus := 413;
  end;
end;

function TAefosMCPWebBrokerDispatcher.DispatchEnabled: Boolean;
begin
  Result := FEnabled;
end;

function TAefosMCPWebBrokerDispatcher.DispatchMask: TMask;
begin
  Result := FMask;
end;

function TAefosMCPWebBrokerDispatcher.DispatchMethodType: TMethodType;
begin
  Result := mtAny;
end;

function TAefosMCPWebBrokerDispatcher.DispatchRequest(Sender: TObject;
  Request: TWebRequest; Response: TWebResponse): Boolean;
var
  LPath: string;
  LReq: TAefosMCPHttpRequest;
  LResp: TAefosMCPHttpResponse;
  LAuth: string;
  LVal: string;
  LBytes: TBytes;
  LBodyBytes: TBytes;
  LBodyError: Integer;
  LErrorJson: string;
  LIdx: Integer;
begin
  Result := False;
  if (not FEnabled) or (FServer = nil) or (Request = nil) or (Response = nil) then
    Exit;

  LPath := string(Request.PathInfo);
  if LPath = '' then
    LPath := '/';
  if not FServer.HandlesHttpPath(LPath) then
    Exit;

  LBodyBytes := ReadRequestBody(Request, LBodyError);
  if LBodyError <> 0 then
  begin
    Response.StatusCode := LBodyError;
    Response.ContentType := 'application/json; charset=utf-8';
    case LBodyError of
      400: LErrorJson := '{"error":"Bad Request"}';
      411: LErrorJson := '{"error":"Length Required"}';
      413: LErrorJson := '{"error":"Payload Too Large"}';
    else
      LErrorJson := '{"error":"Bad Request"}';
    end;
    LBytes := TEncoding.UTF8.GetBytes(LErrorJson);
    Response.ContentStream := TBytesStream.Create(LBytes);
    Response.FreeContentStream := True;
    Result := True;
    Exit;
  end;

  LReq.Method := string(Request.Method);
  LReq.Path := LPath;
  LReq.RemoteAddress := string(Request.RemoteAddr);
  LReq.BearerToken := '';
  LReq.ApiKey := '';
  LReq.SessionId := '';
  LReq.Origin := '';
  LReq.ProtocolVersionHeader := '';

  if Length(LBodyBytes) > 0 then
    LReq.Body := TEncoding.UTF8.GetString(LBodyBytes)
  else
    LReq.Body := '';

  LAuth := ReadWebHeader(Request, 'Authorization');
  if LAuth = '' then
    LAuth := Trim(string(Request.Authorization));
  if LAuth <> '' then
    AefosMCPHttpApplyHeader(LReq, 'Authorization', LAuth);

  LVal := ReadWebHeader(Request, 'X-API-Key');
  if LVal <> '' then
    AefosMCPHttpApplyHeader(LReq, 'X-API-Key', LVal);

  LVal := ReadWebHeader(Request, 'Mcp-Session-Id');
  if LVal <> '' then
    AefosMCPHttpApplyHeader(LReq, 'Mcp-Session-Id', LVal);

  LVal := ReadWebHeader(Request, 'Origin');
  if LVal <> '' then
    AefosMCPHttpApplyHeader(LReq, 'Origin', LVal);

  LVal := ReadWebHeader(Request, 'MCP-Protocol-Version');
  if LVal <> '' then
    AefosMCPHttpApplyHeader(LReq, 'MCP-Protocol-Version', LVal);

  FServer.ProcessHttpRequest(LReq, LResp);

  Response.StatusCode := LResp.StatusCode;
  for LIdx := 0 to Length(LResp.Headers) - 1 do
    Response.SetCustomHeader(LResp.Headers[LIdx].Name, LResp.Headers[LIdx].Value);

  if (LResp.StatusCode <> 202) and (LResp.StatusCode <> 204) and (LResp.Body <> '') then
  begin
    if LResp.ContentType <> '' then
      Response.ContentType := LResp.ContentType + '; charset=utf-8';
    LBytes := TEncoding.UTF8.GetBytes(LResp.Body);
    Response.ContentStream := TBytesStream.Create(LBytes);
    Response.FreeContentStream := True;
  end
  else
  begin
    Response.Content := '';
    if LResp.ContentType <> '' then
      Response.ContentType := LResp.ContentType + '; charset=utf-8';
  end;

  Result := True;
end;

end.
