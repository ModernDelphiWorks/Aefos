unit Aefos.Comp.MCP.Client;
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
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.AI.Types,
  Aefos.Comp.AI.Provider.ACP;

type
  TAefosMCPClientTransportKind = (
    mctHttp,
    mctStdio
  );

  EAefosMCPClientError = class(EAefosMCPError);

  TAefosMCPClientTool = record
    Name: string;
    Title: string;
    Description: string;
    InputSchemaJson: string;
    OutputSchemaJson: string;
    ReadOnlyHint: Boolean;
    DestructiveHint: Boolean;
  end;

  TAefosMCPClientToolResult = record
    IsError: Boolean;
    Text: string;
    ContentJson: string;
    StructuredJson: string;
  end;

  TAefosMCPClientResource = record
    Uri: string;
    Name: string;
    Title: string;
    Description: string;
    MimeType: string;
  end;

  TAefosMCPClientResourceContent = record
    MimeType: string;
    Text: string;
    Blob: string;
    IsBinary: Boolean;
  end;

  TAefosMCPClientPrompt = record
    Name: string;
    Title: string;
    Description: string;
    ArgumentsJson: string;
  end;

  IAefosMCPClientTransport = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F401E}']
    procedure Open;
    procedure Close;
    function IsOpen: Boolean;
    procedure SetProtocolVersion(const AVersion: string);
    function GetSessionId: string;
    function Exchange(const ARequestJson: string; AExpectedId: Int64;
      ATimeoutMs: Integer; ANotification: Boolean): string;
  end;

  TAefosMCPClient = class(TComponent)
  private
    FLock: SyncObjs.TCriticalSection;
    FTransportKind: TAefosMCPClientTransportKind;
    FUrl: string;
    FBearerToken: string;
    FHeaders: TStrings;
    FCommand: string;
    FArguments: string;
    FWorkingDirectory: string;
    FEnvironment: TStrings;
    FTimeoutMs: Integer;
    FClientName: string;
    FClientVersion: string;
    FProtocolVersion: string;

    FCustomTransport: IAefosMCPClientTransport;
    FActiveTransport: IAefosMCPClientTransport;
    FConnected: Boolean;
    FNextId: Int64;
    FServerName: string;
    FServerVersion: string;
    FNegotiatedProtocolVersion: string;
    FInstructions: string;
    FServerCapabilities: TJSONObject;

    procedure SetHeaders(const AValue: TStrings);
    procedure SetEnvironment(const AValue: TStrings);
    function CreateDefaultTransport: IAefosMCPClientTransport;
    function BuildRequestFrame(AId: Int64; const AMethod, AParamsJson: string;
      ANotification: Boolean): string;
    function DoExchangeLocked(const AMethod, AParamsJson: string;
      ANotification: Boolean): string;
    function RequestRaw(const AMethod, AParamsJson: string): string;
    procedure ResetSessionState;
    procedure EnsureConnected;
    function GetSessionId: string;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SetCustomTransport(const ATransport: IAefosMCPClientTransport);
    procedure Connect;
    procedure Disconnect;
    function Request(const AMethod: string; const AParamsJson: string = '{}'): string;
    function ListTools: TArray<TAefosMCPClientTool>;
    function CallTool(const AName: string; const AArgumentsJson: string = '{}'): TAefosMCPClientToolResult;
    function ListResources: TArray<TAefosMCPClientResource>;
    function ReadResource(const AUri: string): TAefosMCPClientResourceContent;
    function ListPrompts: TArray<TAefosMCPClientPrompt>;
    function GetPrompt(const AName: string; const AArgumentsJson: string = '{}'): string;

    property Connected: Boolean read FConnected;
    property ServerName: string read FServerName;
    property ServerVersion: string read FServerVersion;
    property NegotiatedProtocolVersion: string read FNegotiatedProtocolVersion;
    property Instructions: string read FInstructions;
    property ServerCapabilities: TJSONObject read FServerCapabilities;
    property SessionId: string read GetSessionId;
  published
    property TransportKind: TAefosMCPClientTransportKind read FTransportKind write FTransportKind default mctHttp;
    property Url: string read FUrl write FUrl;
    property BearerToken: string read FBearerToken write FBearerToken;
    property Headers: TStrings read FHeaders write SetHeaders;
    property Command: string read FCommand write FCommand;
    property Arguments: string read FArguments write FArguments;
    property WorkingDirectory: string read FWorkingDirectory write FWorkingDirectory;
    property Environment: TStrings read FEnvironment write SetEnvironment;
    property TimeoutMs: Integer read FTimeoutMs write FTimeoutMs default 30000;
    property ClientName: string read FClientName write FClientName;
    property ClientVersion: string read FClientVersion write FClientVersion;
    property ProtocolVersion: string read FProtocolVersion write FProtocolVersion;
  end;

function AefosMCPParseSseData(const AText: string): TArray<string>;
function AefosMCPExtractSseMessage(const ABody: string; AExpectedId: Int64): string;

implementation

{$IFNDEF FPC}
uses
  System.Net.URLClient,
  System.Net.HttpClient;
{$ENDIF}

{$IF not Declared(GetTickCount64)}
function GetTickCount64: UInt64; stdcall; external 'kernel32.dll' name 'GetTickCount64';
{$IFEND}

const
  CMaxPaginationPages = 100;
  CMaxHttpErrorBodyChars = 300;

function TruncateText(const AText: string; AMaxLen: Integer): string;
begin
  if (AMaxLen <= 0) or (Length(AText) <= AMaxLen) then
    Result := AText
  else
    Result := Copy(AText, 1, AMaxLen) + '...';
end;

function ContainsTextCI(const AHaystack, ANeedle: string): Boolean;
begin
  Result := Pos(LowerCase(ANeedle), LowerCase(AHaystack)) > 0;
end;

function AefosMCPParseSseData(const AText: string): TArray<string>;
var
  LPos: Integer;
  LLen: Integer;
  LLineStart: Integer;
  LLineEnd: Integer;
  LLine: string;
  LDataBuf: string;
  LHasData: Boolean;
  LPayload: string;
  LCount: Integer;

  procedure FlushEvent;
  begin
    if LHasData then
    begin
      SetLength(Result, LCount + 1);
      Result[LCount] := LDataBuf;
      Inc(LCount);
      LDataBuf := '';
      LHasData := False;
    end;
  end;

begin
  SetLength(Result, 0);
  LCount := 0;
  LDataBuf := '';
  LHasData := False;
  LLen := Length(AText);
  LPos := 1;

  while LPos <= LLen do
  begin
    LLineStart := LPos;
    while (LPos <= LLen) and (AText[LPos] <> #10) and (AText[LPos] <> #13) do
      Inc(LPos);
    LLineEnd := LPos;
    if (LPos <= LLen) and (AText[LPos] = #13) then
    begin
      Inc(LPos);
      if (LPos <= LLen) and (AText[LPos] = #10) then
        Inc(LPos);
    end
    else if (LPos <= LLen) and (AText[LPos] = #10) then
      Inc(LPos);

    LLine := Copy(AText, LLineStart, LLineEnd - LLineStart);
    if LLine = '' then
    begin
      FlushEvent;
      Continue;
    end;

    if LLine[1] = ':' then
      Continue;

    if Copy(LLine, 1, 5) = 'data:' then
    begin
      LPayload := Copy(LLine, 6, MaxInt);
      if (Length(LPayload) > 0) and (LPayload[1] = ' ') then
        LPayload := Copy(LPayload, 2, MaxInt);
      if LHasData then
        LDataBuf := LDataBuf + #10 + LPayload
      else
      begin
        LDataBuf := LPayload;
        LHasData := True;
      end;
    end
    else if LLine = 'data' then
    begin
      if LHasData then
        LDataBuf := LDataBuf + #10
      else
        LHasData := True;
    end;
  end;

  FlushEvent;
end;

function AefosMCPExtractSseMessage(const ABody: string; AExpectedId: Int64): string;
var
  LEvents: TArray<string>;
  LIdx: Integer;
  LVal: TJSONValue;
  LObj: TJSONObject;
  LId: Int64;
begin
  Result := '';
  LEvents := AefosMCPParseSseData(ABody);
  for LIdx := 0 to Length(LEvents) - 1 do
  begin
    LVal := TJSONObject.ParseJSONValue(LEvents[LIdx]);
    if Assigned(LVal) then
    begin
      try
        if LVal is TJSONObject then
        begin
          LObj := TJSONObject(LVal);
          LId := 0;
          if LObj.TryGetInt64('id', LId) and (LId = AExpectedId) then
          begin
            Result := LEvents[LIdx];
            Exit;
          end;
        end;
      finally
        LVal.Free;
      end;
    end;
  end;
  raise EAefosMCPClientError.Create(0,
    Format('SSE response did not contain JSON-RPC message for id %d', [AExpectedId]));
end;

type
  TAefosMCPHttpClientTransport = class(TInterfacedObject, IAefosMCPClientTransport)
  private
    FUrl: string;
    FBearerToken: string;
    FExtraHeaders: TStringList;
    FTimeoutMs: Integer;
    FSessionId: string;
    FProtocolVersion: string;
    FOpen: Boolean;
    procedure DoHttpRequest(const AMethod, ABody: string; ATimeoutMs: Integer;
      out AStatusCode: Integer; out AContentType, ASessionId, ARespBody: string);
  public
    constructor Create(const AUrl, ABearerToken: string;
      const AExtraHeaders: TStrings; ATimeoutMs: Integer);
    destructor Destroy; override;
    procedure Open;
    procedure Close;
    function IsOpen: Boolean;
    procedure SetProtocolVersion(const AVersion: string);
    function GetSessionId: string;
    function Exchange(const ARequestJson: string; AExpectedId: Int64;
      ATimeoutMs: Integer; ANotification: Boolean): string;
  end;

  TAefosMCPStdioClientTransport = class(TInterfacedObject, IAefosMCPClientTransport)
  private
    FCommand: string;
    FArguments: string;
    FWorkingDirectory: string;
    FEnvironment: TStringList;
    FProcess: IAefosACPProcessTransport;
    function BuildEnvArray: TArray<TAefosAIHeader>;
  public
    constructor Create(const ACommand, AArguments, AWorkingDir: string;
      const AEnvironment: TStrings);
    destructor Destroy; override;
    procedure Open;
    procedure Close;
    function IsOpen: Boolean;
    procedure SetProtocolVersion(const AVersion: string);
    function GetSessionId: string;
    function Exchange(const ARequestJson: string; AExpectedId: Int64;
      ATimeoutMs: Integer; ANotification: Boolean): string;
  end;

{ TAefosMCPHttpClientTransport }

constructor TAefosMCPHttpClientTransport.Create(const AUrl, ABearerToken: string;
  const AExtraHeaders: TStrings; ATimeoutMs: Integer);
begin
  inherited Create;
  FUrl := Trim(AUrl);
  FBearerToken := ABearerToken;
  FExtraHeaders := TStringList.Create;
  if Assigned(AExtraHeaders) then
    FExtraHeaders.Assign(AExtraHeaders);
  FTimeoutMs := ATimeoutMs;
  FSessionId := '';
  FProtocolVersion := '';
  FOpen := False;
end;

destructor TAefosMCPHttpClientTransport.Destroy;
begin
  Close;
  FreeAndNil(FExtraHeaders);
  inherited Destroy;
end;

procedure TAefosMCPHttpClientTransport.Open;
begin
  if FUrl = '' then
    raise EAefosMCPClientError.Create(0, 'MCP HTTP Url cannot be empty');
  FSessionId := '';
  FProtocolVersion := '';
  FOpen := True;
end;

procedure TAefosMCPHttpClientTransport.Close;
var
  LStatusCode: Integer;
  LContentType: string;
  LSessId: string;
  LBody: string;
begin
  if FOpen and (FSessionId <> '') then
  begin
    try
      DoHttpRequest('DELETE', '', FTimeoutMs, LStatusCode, LContentType, LSessId, LBody);
    except
      // Best-effort session teardown; ignore errors on Disconnect.
    end;
  end;
  FSessionId := '';
  FProtocolVersion := '';
  FOpen := False;
end;

function TAefosMCPHttpClientTransport.IsOpen: Boolean;
begin
  Result := FOpen;
end;

procedure TAefosMCPHttpClientTransport.SetProtocolVersion(const AVersion: string);
begin
  FProtocolVersion := AVersion;
end;

function TAefosMCPHttpClientTransport.GetSessionId: string;
begin
  Result := FSessionId;
end;

{$IFNDEF FPC}

procedure TAefosMCPHttpClientTransport.DoHttpRequest(const AMethod, ABody: string;
  ATimeoutMs: Integer; out AStatusCode: Integer;
  out AContentType, ASessionId, ARespBody: string);
var
  LClient: THTTPClient;
  LNetHeaders: TNetHeaders;
  LHeaderList: TStringList;
  LIdx: Integer;
  LName: string;
  LVal: string;
  LCount: Integer;
  LSource: TStringStream;
  LResp: IHTTPResponse;
begin
  AStatusCode := 0;
  AContentType := '';
  ASessionId := '';
  ARespBody := '';

  LClient := THTTPClient.Create;
  try
    {$IF CompilerVersion >= 31}
    if ATimeoutMs > 0 then
    begin
      LClient.ConnectionTimeout := ATimeoutMs;
      LClient.ResponseTimeout := ATimeoutMs;
    end;
    {$IFEND}
    {$IF CompilerVersion >= 34}
    if ATimeoutMs > 0 then
      LClient.SendTimeout := ATimeoutMs;
    {$IFEND}
    LClient.AcceptCharSet := 'utf-8';
    LClient.ContentType := 'application/json';
    LClient.Accept := 'application/json, text/event-stream';

    LHeaderList := TStringList.Create;
    try
      if FBearerToken <> '' then
        LHeaderList.Add('Authorization=Bearer ' + FBearerToken);
      if FProtocolVersion <> '' then
        LHeaderList.Add('MCP-Protocol-Version=' + FProtocolVersion);
      if FSessionId <> '' then
        LHeaderList.Add('Mcp-Session-Id=' + FSessionId);

      for LIdx := 0 to FExtraHeaders.Count - 1 do
      begin
        LName := Trim(FExtraHeaders.Names[LIdx]);
        if LName = '' then
          Continue;
        LVal := FExtraHeaders.ValueFromIndex[LIdx];
        if SameText(LName, 'Content-Type') then
          LClient.ContentType := LVal
        else if SameText(LName, 'Accept') then
          LClient.Accept := LVal
        else
          LHeaderList.Add(LName + '=' + LVal);
      end;

      SetLength(LNetHeaders, LHeaderList.Count);
      LCount := 0;
      for LIdx := 0 to LHeaderList.Count - 1 do
      begin
        LName := LHeaderList.Names[LIdx];
        LVal := LHeaderList.ValueFromIndex[LIdx];
        if LName <> '' then
        begin
          LNetHeaders[LCount] := TNameValuePair.Create(LName, LVal);
          Inc(LCount);
        end;
      end;
      SetLength(LNetHeaders, LCount);
    finally
      LHeaderList.Free;
    end;

    try
      if SameText(AMethod, 'DELETE') then
        LResp := LClient.Delete(FUrl, nil, LNetHeaders)
      else
      begin
        LSource := TStringStream.Create(ABody, TEncoding.UTF8);
        try
          LResp := LClient.Post(FUrl, LSource, nil, LNetHeaders);
        finally
          LSource.Free;
        end;
      end;

      AStatusCode := LResp.StatusCode;
      AContentType := LResp.HeaderValue['Content-Type'];
      if AContentType = '' then
        AContentType := LResp.MimeType;
      ASessionId := Trim(LResp.HeaderValue['Mcp-Session-Id']);
      ARespBody := LResp.ContentAsString(TEncoding.UTF8);
    except
      on E: EAefosMCPClientError do
        raise;
      on E: Exception do
        raise EAefosMCPClientError.Create(0, E.Message);
    end;
  finally
    LClient.Free;
  end;
end;

{$ELSE}

const
  INTERNET_OPEN_TYPE_PRECONFIG    = 0;
  INTERNET_FLAG_RELOAD            = $80000000;
  INTERNET_FLAG_NO_UI             = $00000200;
  INTERNET_FLAG_SECURE            = $00800000;
  INTERNET_FLAG_KEEP_CONNECTION   = $00400000;
  INTERNET_SERVICE_HTTP           = 3;
  INTERNET_DEFAULT_HTTP_PORT      = 80;
  INTERNET_DEFAULT_HTTPS_PORT     = 443;
  INTERNET_OPTION_CONNECT_TIMEOUT = 2;
  INTERNET_OPTION_SEND_TIMEOUT    = 5;
  INTERNET_OPTION_RECEIVE_TIMEOUT = 6;
  HTTP_QUERY_STATUS_CODE          = 19;
  HTTP_QUERY_RAW_HEADERS_CRLF     = 22;
  HTTP_QUERY_FLAG_NUMBER          = $20000000;
  ERROR_INTERNET_TIMEOUT          = 12002;
  ERROR_INTERNET_CANNOT_CONNECT   = 12029;

function InternetOpenW(lpszAgent: PWideChar; dwAccessType: Cardinal;
  lpszProxy, lpszProxyBypass: PWideChar; dwFlags: Cardinal): Pointer; stdcall;
  external 'wininet.dll' name 'InternetOpenW';
function InternetConnectW(hInternet: Pointer; lpszServerName: PWideChar;
  nServerPort: Word; lpszUserName, lpszPassword: PWideChar; dwService: Cardinal;
  dwFlags: Cardinal; dwContext: NativeUInt): Pointer; stdcall;
  external 'wininet.dll' name 'InternetConnectW';
function HttpOpenRequestW(hConnect: Pointer; lpszVerb, lpszObjectName,
  lpszVersion, lpszReferrer: PWideChar; lplpszAcceptTypes: Pointer;
  dwFlags: Cardinal; dwContext: NativeUInt): Pointer; stdcall;
  external 'wininet.dll' name 'HttpOpenRequestW';
function HttpSendRequestW(hRequest: Pointer; lpszHeaders: PWideChar;
  dwHeadersLength: Cardinal; lpOptional: Pointer;
  dwOptionalLength: Cardinal): LongBool; stdcall;
  external 'wininet.dll' name 'HttpSendRequestW';
function HttpQueryInfoW(hRequest: Pointer; dwInfoLevel: Cardinal;
  lpBuffer: Pointer; var lpdwBufferLength: Cardinal;
  var lpdwIndex: Cardinal): LongBool; stdcall;
  external 'wininet.dll' name 'HttpQueryInfoW';
function InternetReadFile(hFile: Pointer; lpBuffer: Pointer;
  dwNumberOfBytesToRead: Cardinal;
  out lpdwNumberOfBytesRead: Cardinal): LongBool; stdcall;
  external 'wininet.dll' name 'InternetReadFile';
function InternetCloseHandle(hInternet: Pointer): LongBool; stdcall;
  external 'wininet.dll' name 'InternetCloseHandle';
function InternetSetOptionW(hInternet: Pointer; dwOption: Cardinal;
  lpBuffer: Pointer; dwBufferLength: Cardinal): LongBool; stdcall;
  external 'wininet.dll' name 'InternetSetOptionW';

function ParseHttpUrl(const AUrl: string; out AIsHttps: Boolean;
  out AHost: string; out APort: Word; out APath: string): Boolean;
var
  LWork: string;
  LSlashPos: Integer;
  LHostPort: string;
  LColonPos: Integer;
begin
  Result := False;
  AIsHttps := False;
  AHost := '';
  APort := INTERNET_DEFAULT_HTTP_PORT;
  APath := '/';

  LWork := Trim(AUrl);
  if SameText(Copy(LWork, 1, 8), 'https://') then
  begin
    AIsHttps := True;
    APort := INTERNET_DEFAULT_HTTPS_PORT;
    LWork := Copy(LWork, 9, MaxInt);
  end
  else if SameText(Copy(LWork, 1, 7), 'http://') then
    LWork := Copy(LWork, 8, MaxInt)
  else
    Exit;

  LSlashPos := Pos('/', LWork);
  if LSlashPos > 0 then
  begin
    LHostPort := Copy(LWork, 1, LSlashPos - 1);
    APath := Copy(LWork, LSlashPos, MaxInt);
  end
  else
    LHostPort := LWork;

  LColonPos := Pos(':', LHostPort);
  if LColonPos > 0 then
  begin
    AHost := Copy(LHostPort, 1, LColonPos - 1);
    APort := Word(StrToIntDef(Copy(LHostPort, LColonPos + 1, MaxInt), APort));
  end
  else
    AHost := LHostPort;

  Result := AHost <> '';
end;

procedure SetWinInetTimeout(AHandle: Pointer; AOption: Cardinal; AMs: Integer);
var
  LVal: Cardinal;
begin
  if AMs <= 0 then
    Exit;
  LVal := Cardinal(AMs);
  InternetSetOptionW(AHandle, AOption, @LVal, SizeOf(LVal));
end;

function FormatWinInetError(const AOp: string; AErr: Cardinal): string;
begin
  if AErr = ERROR_INTERNET_TIMEOUT then
    Result := Format('%s: timeout (%d)', [AOp, AErr])
  else if AErr = ERROR_INTERNET_CANNOT_CONNECT then
    Result := Format('%s: connection refused (%d)', [AOp, AErr])
  else
    Result := Format('%s failed (%d)', [AOp, AErr]);
end;

function ReadRawResponseHeaders(ARequest: Pointer): string;
var
  LBufLen: Cardinal;
  LIdx: Cardinal;
  LBuf: UnicodeString;
begin
  Result := '';
  LBufLen := 0;
  LIdx := 0;
  HttpQueryInfoW(ARequest, HTTP_QUERY_RAW_HEADERS_CRLF, nil, LBufLen, LIdx);
  if LBufLen = 0 then
    Exit;
  SetLength(LBuf, (LBufLen div SizeOf(WideChar)) + 1);
  LIdx := 0;
  if HttpQueryInfoW(ARequest, HTTP_QUERY_RAW_HEADERS_CRLF, PWideChar(LBuf), LBufLen, LIdx) then
    Result := string(PWideChar(LBuf));
end;

function FindHeaderInRawBlock(const ARawHeaders, AHeaderName: string): string;
var
  LLines: TStringList;
  LIdx: Integer;
  LColonPos: Integer;
  LName: string;
begin
  Result := '';
  if ARawHeaders = '' then
    Exit;
  LLines := TStringList.Create;
  try
    LLines.Text := ARawHeaders;
    for LIdx := 0 to LLines.Count - 1 do
    begin
      LColonPos := Pos(':', LLines[LIdx]);
      if LColonPos > 1 then
      begin
        LName := Trim(Copy(LLines[LIdx], 1, LColonPos - 1));
        if SameText(LName, AHeaderName) then
        begin
          Result := Trim(Copy(LLines[LIdx], LColonPos + 1, MaxInt));
          Exit;
        end;
      end;
    end;
  finally
    LLines.Free;
  end;
end;

procedure TAefosMCPHttpClientTransport.DoHttpRequest(const AMethod, ABody: string;
  ATimeoutMs: Integer; out AStatusCode: Integer;
  out AContentType, ASessionId, ARespBody: string);
var
  LIsHttps: Boolean;
  LHost: string;
  LPort: Word;
  LPath: string;
  LSession: Pointer;
  LConnect: Pointer;
  LRequest: Pointer;
  LFlags: Cardinal;
  LHdrBlock: string;
  LHasContentType: Boolean;
  LHasAccept: Boolean;
  LIdx: Integer;
  LName: string;
  LVal: string;
  LBodyBytes: TBytes;
  LBodyPtr: Pointer;
  LBodyLen: Cardinal;
  LStatusCode: Cardinal;
  LStatusLen: Cardinal;
  LQIdx: Cardinal;
  LRawHeaders: string;
  LBuf: array[0..8191] of Byte;
  LRead: Cardinal;
  LAcc: TMemoryStream;
  LAccBytes: TBytes;
  LWideHost: UnicodeString;
  LWideMethod: UnicodeString;
  LWidePath: UnicodeString;
  LWideHdrs: UnicodeString;
  LErr: Cardinal;
begin
  AStatusCode := 0;
  AContentType := '';
  ASessionId := '';
  ARespBody := '';

  if not ParseHttpUrl(FUrl, LIsHttps, LHost, LPort, LPath) then
    raise EAefosMCPClientError.Create(0, 'Invalid HTTP URL: ' + FUrl);

  LSession := InternetOpenW('Aefos-MCP-Client/1.0', INTERNET_OPEN_TYPE_PRECONFIG, nil, nil, 0);
  if LSession = nil then
    raise EAefosMCPClientError.Create(0, FormatWinInetError('InternetOpenW', GetLastError));
  try
    SetWinInetTimeout(LSession, INTERNET_OPTION_CONNECT_TIMEOUT, ATimeoutMs);
    SetWinInetTimeout(LSession, INTERNET_OPTION_SEND_TIMEOUT, ATimeoutMs);
    SetWinInetTimeout(LSession, INTERNET_OPTION_RECEIVE_TIMEOUT, ATimeoutMs);

    LWideHost := UnicodeString(LHost);
    LConnect := InternetConnectW(LSession, PWideChar(LWideHost), LPort, nil, nil,
      INTERNET_SERVICE_HTTP, 0, 0);
    if LConnect = nil then
      raise EAefosMCPClientError.Create(0, FormatWinInetError('InternetConnectW', GetLastError));
    try
      LFlags := INTERNET_FLAG_RELOAD or INTERNET_FLAG_NO_UI or INTERNET_FLAG_KEEP_CONNECTION;
      if LIsHttps then
        LFlags := LFlags or INTERNET_FLAG_SECURE;

      LWideMethod := UnicodeString(AMethod);
      LWidePath := UnicodeString(LPath);
      LRequest := HttpOpenRequestW(LConnect, PWideChar(LWideMethod),
        PWideChar(LWidePath), nil, nil, nil, LFlags, 0);
      if LRequest = nil then
        raise EAefosMCPClientError.Create(0, FormatWinInetError('HttpOpenRequestW', GetLastError));
      try
        LHdrBlock := '';
        LHasContentType := False;
        LHasAccept := False;
        if FBearerToken <> '' then
          LHdrBlock := LHdrBlock + 'Authorization: Bearer ' + FBearerToken + #13#10;
        if FProtocolVersion <> '' then
          LHdrBlock := LHdrBlock + 'MCP-Protocol-Version: ' + FProtocolVersion + #13#10;
        if FSessionId <> '' then
          LHdrBlock := LHdrBlock + 'Mcp-Session-Id: ' + FSessionId + #13#10;

        for LIdx := 0 to FExtraHeaders.Count - 1 do
        begin
          LName := Trim(FExtraHeaders.Names[LIdx]);
          if LName = '' then
            Continue;
          LVal := FExtraHeaders.ValueFromIndex[LIdx];
          if SameText(LName, 'Content-Type') then
            LHasContentType := True
          else if SameText(LName, 'Accept') then
            LHasAccept := True;
          LHdrBlock := LHdrBlock + LName + ': ' + LVal + #13#10;
        end;
        if not LHasContentType then
          LHdrBlock := 'Content-Type: application/json' + #13#10 + LHdrBlock;
        if not LHasAccept then
          LHdrBlock := 'Accept: application/json, text/event-stream' + #13#10 + LHdrBlock;

        LWideHdrs := UnicodeString(LHdrBlock);
        if ABody <> '' then
        begin
          LBodyBytes := TEncoding.UTF8.GetBytes(ABody);
          LBodyPtr := @LBodyBytes[0];
          LBodyLen := Cardinal(Length(LBodyBytes));
        end
        else
        begin
          LBodyPtr := nil;
          LBodyLen := 0;
        end;

        if not HttpSendRequestW(LRequest, PWideChar(LWideHdrs),
          Cardinal(Length(LWideHdrs)), LBodyPtr, LBodyLen) then
        begin
          LErr := GetLastError;
          raise EAefosMCPClientError.Create(0, FormatWinInetError('HttpSendRequestW', LErr));
        end;

        LStatusCode := 0;
        LStatusLen := SizeOf(LStatusCode);
        LQIdx := 0;
        if HttpQueryInfoW(LRequest, HTTP_QUERY_STATUS_CODE or HTTP_QUERY_FLAG_NUMBER,
          @LStatusCode, LStatusLen, LQIdx) then
          AStatusCode := Integer(LStatusCode);

        LRawHeaders := ReadRawResponseHeaders(LRequest);
        AContentType := FindHeaderInRawBlock(LRawHeaders, 'Content-Type');
        ASessionId := FindHeaderInRawBlock(LRawHeaders, 'Mcp-Session-Id');

        LAcc := TMemoryStream.Create;
        try
          repeat
            LRead := 0;
            if not InternetReadFile(LRequest, @LBuf[0], SizeOf(LBuf), LRead) then
            begin
              LErr := GetLastError;
              raise EAefosMCPClientError.Create(0, FormatWinInetError('InternetReadFile', LErr));
            end;
            if LRead = 0 then
              Break;
            LAcc.WriteBuffer(LBuf[0], LRead);
          until False;

          if LAcc.Size > 0 then
          begin
            SetLength(LAccBytes, LAcc.Size);
            LAcc.Position := 0;
            LAcc.ReadBuffer(LAccBytes[0], LAcc.Size);
            ARespBody := TEncoding.UTF8.GetString(LAccBytes);
          end;
        finally
          LAcc.Free;
        end;
      finally
        InternetCloseHandle(LRequest);
      end;
    finally
      InternetCloseHandle(LConnect);
    end;
  finally
    InternetCloseHandle(LSession);
  end;
end;

{$ENDIF}

function TAefosMCPHttpClientTransport.Exchange(const ARequestJson: string;
  AExpectedId: Int64; ATimeoutMs: Integer; ANotification: Boolean): string;
var
  LStatusCode: Integer;
  LContentType: string;
  LSessId: string;
  LRespBody: string;
begin
  Result := '';
  if not FOpen then
    raise EAefosMCPClientError.Create(0, 'MCP HTTP transport is not open');

  DoHttpRequest('POST', ARequestJson, ATimeoutMs, LStatusCode, LContentType, LSessId, LRespBody);

  if (LSessId <> '') and (FSessionId = '') then
    FSessionId := LSessId;

  if (LStatusCode < 200) or (LStatusCode >= 300) then
  begin
    raise EAefosMCPClientError.CreateFmt(LStatusCode, 'HTTP %d: %s',
      [LStatusCode, TruncateText(Trim(LRespBody), CMaxHttpErrorBodyChars)]);
  end;

  if ANotification then
  begin
    if (LStatusCode = 202) or (Trim(LRespBody) = '') then
      Exit('');
  end;

  if Trim(LRespBody) = '' then
    raise EAefosMCPClientError.Create(LStatusCode, 'Empty response body from MCP HTTP server');

  if ContainsTextCI(LContentType, 'text/event-stream') then
    Result := AefosMCPExtractSseMessage(LRespBody, AExpectedId)
  else
    Result := LRespBody;
end;

{ TAefosMCPStdioClientTransport }

constructor TAefosMCPStdioClientTransport.Create(const ACommand, AArguments, AWorkingDir: string;
  const AEnvironment: TStrings);
begin
  inherited Create;
  FCommand := Trim(ACommand);
  FArguments := AArguments;
  FWorkingDirectory := AWorkingDir;
  FEnvironment := TStringList.Create;
  if Assigned(AEnvironment) then
    FEnvironment.Assign(AEnvironment);
  FProcess := TAefosACPStdioTransport.Create;
end;

destructor TAefosMCPStdioClientTransport.Destroy;
begin
  Close;
  FProcess := nil;
  FreeAndNil(FEnvironment);
  inherited Destroy;
end;

function TAefosMCPStdioClientTransport.BuildEnvArray: TArray<TAefosAIHeader>;
var
  LIdx: Integer;
  LCount: Integer;
  LName: string;
begin
  SetLength(Result, FEnvironment.Count);
  LCount := 0;
  for LIdx := 0 to FEnvironment.Count - 1 do
  begin
    LName := Trim(FEnvironment.Names[LIdx]);
    if LName = '' then
      Continue;
    Result[LCount].Name := LName;
    Result[LCount].Value := FEnvironment.ValueFromIndex[LIdx];
    Inc(LCount);
  end;
  SetLength(Result, LCount);
end;

procedure TAefosMCPStdioClientTransport.Open;
var
  LError: string;
  LEnv: TArray<TAefosAIHeader>;
begin
  if FCommand = '' then
    raise EAefosMCPClientError.Create(0, 'MCP stdio Command cannot be empty');
  LEnv := BuildEnvArray;
  if not FProcess.Start(FCommand, FArguments, FWorkingDirectory, LEnv, LError) then
    raise EAefosMCPClientError.Create(0, LError);
end;

procedure TAefosMCPStdioClientTransport.Close;
begin
  if Assigned(FProcess) then
    FProcess.Stop;
end;

function TAefosMCPStdioClientTransport.IsOpen: Boolean;
begin
  Result := Assigned(FProcess) and FProcess.IsRunning;
end;

procedure TAefosMCPStdioClientTransport.SetProtocolVersion(const AVersion: string);
begin
  // Not used by stdio transport.
end;

function TAefosMCPStdioClientTransport.GetSessionId: string;
begin
  Result := '';
end;

function TAefosMCPStdioClientTransport.Exchange(const ARequestJson: string;
  AExpectedId: Int64; ATimeoutMs: Integer; ANotification: Boolean): string;
var
  LDeadline: UInt64;
  LNow: UInt64;
  LRemMs: Integer;
  LLine: string;
  LVal: TJSONValue;
  LObj: TJSONObject;
  LMethod: string;
  LReqIdVal: TJSONValue;
  LReplyObj: TJSONObject;
  LErrObj: TJSONObject;
  LRespId: Int64;
begin
  Result := '';
  if not IsOpen then
    raise EAefosMCPClientError.Create(0, 'MCP stdio server process is not running');

  if not FProcess.WriteLine(ARequestJson) then
    raise EAefosMCPClientError.Create(0, 'Failed to write request to MCP stdio server');

  if ANotification then
    Exit('');

  if ATimeoutMs <= 0 then
    ATimeoutMs := 30000;
  LDeadline := GetTickCount64 + UInt64(ATimeoutMs);

  while True do
  begin
    LNow := GetTickCount64;
    if LNow >= LDeadline then
      raise EAefosMCPClientError.Create(0,
        Format('Timeout waiting for MCP stdio response (id=%d)', [AExpectedId]));

    if (LDeadline - LNow) > UInt64(MaxInt) then
      LRemMs := MaxInt
    else
      LRemMs := Integer(LDeadline - LNow);
    if LRemMs <= 0 then
      LRemMs := 1;

    if not FProcess.ReadLine(LLine, LRemMs) then
    begin
      if not FProcess.IsRunning then
        raise EAefosMCPClientError.Create(0, 'MCP stdio server process exited')
      else
        raise EAefosMCPClientError.Create(0,
          Format('Timeout waiting for MCP stdio response (id=%d)', [AExpectedId]));
    end;

    LLine := Trim(LLine);
    if LLine = '' then
      Continue;

    LVal := TJSONObject.ParseJSONValue(LLine);
    if not Assigned(LVal) then
      Continue;

    try
      if not (LVal is TJSONObject) then
        Continue;
      LObj := TJSONObject(LVal);
      if not Assigned(LObj.GetValue('jsonrpc')) then
        Continue;

      if LObj.TryGetString('method', LMethod) and (LMethod <> '') then
      begin
        LReqIdVal := LObj.GetValue('id');
        if Assigned(LReqIdVal) and (not (LReqIdVal is TJSONNull)) then
        begin
          LReplyObj := TJSONObject.Create;
          try
            LReplyObj.AddPair('jsonrpc', '2.0');
            LReplyObj.AddPair('id', TJSONValue(LReqIdVal.Clone));
            if LMethod = 'ping' then
              LReplyObj.AddPair('result', TJSONObject.Create)
            else
            begin
              LErrObj := TJSONObject.Create;
              LErrObj.AddPair('code', TJSONNumber.Create(AEFOS_MCP_ERR_METHOD_NOT_FOUND));
              LErrObj.AddPair('message', 'Method not found');
              LReplyObj.AddPair('error', LErrObj);
            end;
            FProcess.WriteLine(LReplyObj.ToJSON);
          finally
            LReplyObj.Free;
          end;
        end;
        Continue;
      end;

      LRespId := 0;
      if LObj.TryGetInt64('id', LRespId) and (LRespId = AExpectedId) then
      begin
        Result := LLine;
        Exit;
      end;
    finally
      LVal.Free;
    end;
  end;
end;

{ TAefosMCPClient }

constructor TAefosMCPClient.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FLock := SyncObjs.TCriticalSection.Create;
  FTransportKind := mctHttp;
  FHeaders := TStringList.Create;
  FEnvironment := TStringList.Create;
  FTimeoutMs := 30000;
  FClientName := 'Aefos-MCP-Client';
  FClientVersion := '1.0.0';
  FProtocolVersion := AEFOS_MCP_PROTOCOL_VERSION;
  FConnected := False;
  FNextId := 0;
  FServerCapabilities := nil;
end;

destructor TAefosMCPClient.Destroy;
begin
  Disconnect;
  FCustomTransport := nil;
  FreeAndNil(FServerCapabilities);
  FreeAndNil(FEnvironment);
  FreeAndNil(FHeaders);
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TAefosMCPClient.SetHeaders(const AValue: TStrings);
begin
  FHeaders.Assign(AValue);
end;

procedure TAefosMCPClient.SetEnvironment(const AValue: TStrings);
begin
  FEnvironment.Assign(AValue);
end;

procedure TAefosMCPClient.SetCustomTransport(const ATransport: IAefosMCPClientTransport);
begin
  FLock.Enter;
  try
    FCustomTransport := ATransport;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPClient.ResetSessionState;
begin
  FConnected := False;
  FServerName := '';
  FServerVersion := '';
  FNegotiatedProtocolVersion := '';
  FInstructions := '';
  FreeAndNil(FServerCapabilities);
end;

procedure TAefosMCPClient.EnsureConnected;
begin
  if not FConnected then
    raise EAefosMCPClientError.Create(0, 'MCP client is not connected');
end;

function TAefosMCPClient.GetSessionId: string;
begin
  FLock.Enter;
  try
    if FConnected and Assigned(FActiveTransport) then
      Result := FActiveTransport.GetSessionId
    else
      Result := '';
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPClient.CreateDefaultTransport: IAefosMCPClientTransport;
begin
  if Assigned(FCustomTransport) then
    Result := FCustomTransport
  else if FTransportKind = mctStdio then
    Result := TAefosMCPStdioClientTransport.Create(FCommand, FArguments,
      FWorkingDirectory, FEnvironment)
  else
    Result := TAefosMCPHttpClientTransport.Create(FUrl, FBearerToken,
      FHeaders, FTimeoutMs);
end;

function TAefosMCPClient.BuildRequestFrame(AId: Int64;
  const AMethod, AParamsJson: string; ANotification: Boolean): string;
var
  LReq: TJSONObject;
  LParamsVal: TJSONValue;
  LTrimmed: string;
begin
  LReq := TJSONObject.Create;
  try
    LReq.AddPair('jsonrpc', '2.0');
    if not ANotification then
      LReq.AddPair('id', TJSONNumber.Create(AId));
    LReq.AddPair('method', AMethod);

    LTrimmed := Trim(AParamsJson);
    if LTrimmed = '' then
      LTrimmed := '{}';
    LParamsVal := TJSONObject.ParseJSONValue(LTrimmed);
    if not Assigned(LParamsVal) then
      raise EAefosMCPClientError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
        'Invalid JSON in params for ' + AMethod);
    LReq.AddPair('params', LParamsVal);
    Result := LReq.ToJSON;
  finally
    LReq.Free;
  end;
end;

function TAefosMCPClient.DoExchangeLocked(const AMethod, AParamsJson: string;
  ANotification: Boolean): string;
var
  LId: Int64;
  LFrame: string;
  LRawResp: string;
  LVal: TJSONValue;
  LObj: TJSONObject;
  LErrObj: TJSONObject;
  LErrCode: Integer;
  LErrMsg: string;
  LResVal: TJSONValue;
begin
  if not Assigned(FActiveTransport) then
    raise EAefosMCPClientError.Create(0, 'MCP transport is not active');

  if ANotification then
    LId := 0
  else
  begin
    Inc(FNextId);
    LId := FNextId;
  end;

  LFrame := BuildRequestFrame(LId, AMethod, AParamsJson, ANotification);
  LRawResp := FActiveTransport.Exchange(LFrame, LId, FTimeoutMs, ANotification);
  if ANotification then
    Exit('');

  LVal := TJSONObject.ParseJSONValue(LRawResp);
  if not Assigned(LVal) then
    raise EAefosMCPClientError.Create(0, 'Invalid JSON response from MCP server');
  try
    if not (LVal is TJSONObject) then
      raise EAefosMCPClientError.Create(0, 'MCP response is not a JSON object');
    LObj := TJSONObject(LVal);

    LErrObj := LObj.GetObject('error', nil);
    if Assigned(LErrObj) then
    begin
      LErrCode := LErrObj.GetInteger('code', AEFOS_MCP_ERR_INTERNAL);
      LErrMsg := LErrObj.GetString('message', 'Unknown MCP error');
      raise EAefosMCPClientError.Create(LErrCode, LErrMsg);
    end;

    LResVal := LObj.GetValue('result');
    if Assigned(LResVal) then
      Result := LResVal.ToJSON
    else
      Result := '{}';
  finally
    LVal.Free;
  end;
end;

function TAefosMCPClient.RequestRaw(const AMethod, AParamsJson: string): string;
begin
  FLock.Enter;
  try
    EnsureConnected;
    Result := DoExchangeLocked(AMethod, AParamsJson, False);
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPClient.Connect;
var
  LInitParams: TJSONObject;
  LClientInfo: TJSONObject;
  LInitResultJson: string;
  LVal: TJSONValue;
  LObj: TJSONObject;
  LServerInfo: TJSONObject;
  LCaps: TJSONObject;
  LClonedCaps: TJSONValue;
begin
  FLock.Enter;
  try
    if FConnected or Assigned(FActiveTransport) then
    begin
      if Assigned(FActiveTransport) then
      begin
        try
          FActiveTransport.Close;
        except
          // Ignore close errors during reconnect.
        end;
        FActiveTransport := nil;
      end;
      ResetSessionState;
    end;

    FNextId := 0;
    FActiveTransport := CreateDefaultTransport;
    try
      FActiveTransport.Open;

      LInitParams := TJSONObject.Create;
      try
        LInitParams.AddPair('protocolVersion', FProtocolVersion);
        LInitParams.AddPair('capabilities', TJSONObject.Create);
        LClientInfo := TJSONObject.Create;
        LClientInfo.AddPair('name', FClientName);
        LClientInfo.AddPair('version', FClientVersion);
        LInitParams.AddPair('clientInfo', LClientInfo);

        LInitResultJson := DoExchangeLocked('initialize', LInitParams.ToJSON, False);
      finally
        LInitParams.Free;
      end;

      LVal := TJSONObject.ParseJSONValue(LInitResultJson);
      if (not Assigned(LVal)) or (not (LVal is TJSONObject)) then
      begin
        LVal.Free;
        raise EAefosMCPClientError.Create(0, 'Invalid initialize result from MCP server');
      end;
      try
        LObj := TJSONObject(LVal);
        FNegotiatedProtocolVersion := LObj.GetString('protocolVersion', FProtocolVersion);
        FInstructions := LObj.GetString('instructions', '');

        LServerInfo := LObj.GetObject('serverInfo', nil);
        if Assigned(LServerInfo) then
        begin
          FServerName := LServerInfo.GetString('name', '');
          FServerVersion := LServerInfo.GetString('version', '');
        end;

        LCaps := LObj.GetObject('capabilities', nil);
        if Assigned(LCaps) then
        begin
          LClonedCaps := TJSONValue(LCaps.Clone);
          if LClonedCaps is TJSONObject then
            FServerCapabilities := TJSONObject(LClonedCaps)
          else
            LClonedCaps.Free;
        end;
      finally
        LVal.Free;
      end;

      FActiveTransport.SetProtocolVersion(FNegotiatedProtocolVersion);
      DoExchangeLocked('notifications/initialized', '{}', True);
      FConnected := True;
    except
      if Assigned(FActiveTransport) then
      begin
        try
          FActiveTransport.Close;
        except
          // Ignore close errors on failed connect.
        end;
        FActiveTransport := nil;
      end;
      ResetSessionState;
      raise;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPClient.Disconnect;
begin
  FLock.Enter;
  try
    if Assigned(FActiveTransport) then
    begin
      try
        FActiveTransport.Close;
      except
        // Ignore close errors on Disconnect.
      end;
      FActiveTransport := nil;
    end;
    ResetSessionState;
  finally
    FLock.Leave;
  end;
end;

function TAefosMCPClient.Request(const AMethod: string;
  const AParamsJson: string): string;
begin
  Result := RequestRaw(AMethod, AParamsJson);
end;

function TAefosMCPClient.ListTools: TArray<TAefosMCPClientTool>;
var
  LCursor: string;
  LPage: Integer;
  LParamsObj: TJSONObject;
  LRespJson: string;
  LVal: TJSONValue;
  LObj: TJSONObject;
  LArr: TJSONArray;
  LIdx: Integer;
  LItemObj: TJSONObject;
  LSchemaVal: TJSONValue;
  LOutSchemaVal: TJSONValue;
  LAnnObj: TJSONObject;
  LTool: TAefosMCPClientTool;
  LCount: Integer;
begin
  SetLength(Result, 0);
  LCount := 0;
  LCursor := '';
  LPage := 0;

  repeat
    Inc(LPage);
    if LPage > CMaxPaginationPages then
      raise EAefosMCPClientError.Create(0, 'tools/list exceeded maximum page count (100)');

    LParamsObj := TJSONObject.Create;
    try
      if LCursor <> '' then
        LParamsObj.AddPair('cursor', LCursor);
      LRespJson := RequestRaw('tools/list', LParamsObj.ToJSON);
    finally
      LParamsObj.Free;
    end;

    LVal := TJSONObject.ParseJSONValue(LRespJson);
    if (not Assigned(LVal)) or (not (LVal is TJSONObject)) then
    begin
      LVal.Free;
      raise EAefosMCPClientError.Create(0, 'Invalid tools/list response');
    end;
    try
      LObj := TJSONObject(LVal);
      LArr := LObj.GetArray('tools', nil);
      if Assigned(LArr) then
      begin
        for LIdx := 0 to LArr.Count - 1 do
        begin
          if not (LArr.Items[LIdx] is TJSONObject) then
            Continue;
          LItemObj := TJSONObject(LArr.Items[LIdx]);
          LTool.Name := LItemObj.GetString('name', '');
          LTool.Title := LItemObj.GetString('title', '');
          LTool.Description := LItemObj.GetString('description', '');
          LSchemaVal := LItemObj.GetValue('inputSchema');
          if Assigned(LSchemaVal) then
            LTool.InputSchemaJson := LSchemaVal.ToJSON
          else
            LTool.InputSchemaJson := '';
          LOutSchemaVal := LItemObj.GetValue('outputSchema');
          if Assigned(LOutSchemaVal) then
            LTool.OutputSchemaJson := LOutSchemaVal.ToJSON
          else
            LTool.OutputSchemaJson := '';

          LAnnObj := LItemObj.GetObject('annotations', nil);
          if Assigned(LAnnObj) then
          begin
            LTool.ReadOnlyHint := LAnnObj.GetBoolean('readOnlyHint', False);
            LTool.DestructiveHint := LAnnObj.GetBoolean('destructiveHint', False);
          end
          else
          begin
            LTool.ReadOnlyHint := False;
            LTool.DestructiveHint := False;
          end;

          SetLength(Result, LCount + 1);
          Result[LCount] := LTool;
          Inc(LCount);
        end;
      end;
      LCursor := LObj.GetString('nextCursor', '');
    finally
      LVal.Free;
    end;
  until LCursor = '';
end;

function TAefosMCPClient.CallTool(const AName: string;
  const AArgumentsJson: string): TAefosMCPClientToolResult;
var
  LParamsObj: TJSONObject;
  LArgsText: string;
  LArgsVal: TJSONValue;
  LRespJson: string;
  LVal: TJSONValue;
  LObj: TJSONObject;
  LContentVal: TJSONValue;
  LContentArr: TJSONArray;
  LIdx: Integer;
  LItemObj: TJSONObject;
  LItemText: string;
  LHasText: Boolean;
  LStructVal: TJSONValue;
begin
  Result.IsError := False;
  Result.Text := '';
  Result.ContentJson := '[]';
  Result.StructuredJson := '';

  LArgsText := Trim(AArgumentsJson);
  if LArgsText = '' then
    LArgsText := '{}';
  LArgsVal := TJSONObject.ParseJSONValue(LArgsText);
  if not Assigned(LArgsVal) then
    raise EAefosMCPClientError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
      'Invalid JSON in tool arguments');

  LParamsObj := TJSONObject.Create;
  try
    LParamsObj.AddPair('name', AName);
    LParamsObj.AddPair('arguments', LArgsVal);
    LArgsVal := nil;
    LRespJson := RequestRaw('tools/call', LParamsObj.ToJSON);
  finally
    LArgsVal.Free;
    LParamsObj.Free;
  end;

  LVal := TJSONObject.ParseJSONValue(LRespJson);
  if (not Assigned(LVal)) or (not (LVal is TJSONObject)) then
  begin
    LVal.Free;
    raise EAefosMCPClientError.Create(0, 'Invalid tools/call response');
  end;
  try
    LObj := TJSONObject(LVal);
    Result.IsError := LObj.GetBoolean('isError', False);

    LContentVal := LObj.GetValue('content');
    if LContentVal is TJSONArray then
    begin
      LContentArr := TJSONArray(LContentVal);
      Result.ContentJson := LContentArr.ToJSON;
      LHasText := False;
      for LIdx := 0 to LContentArr.Count - 1 do
      begin
        if not (LContentArr.Items[LIdx] is TJSONObject) then
          Continue;
        LItemObj := TJSONObject(LContentArr.Items[LIdx]);
        if LItemObj.GetString('type', '') = 'text' then
        begin
          LItemText := LItemObj.GetString('text', '');
          if LHasText then
            Result.Text := Result.Text + #10 + LItemText
          else
          begin
            Result.Text := LItemText;
            LHasText := True;
          end;
        end;
      end;
    end;

    LStructVal := LObj.GetValue('structuredContent');
    if Assigned(LStructVal) and (not (LStructVal is TJSONNull)) then
      Result.StructuredJson := LStructVal.ToJSON;
  finally
    LVal.Free;
  end;
end;

function TAefosMCPClient.ListResources: TArray<TAefosMCPClientResource>;
var
  LCursor: string;
  LPage: Integer;
  LParamsObj: TJSONObject;
  LRespJson: string;
  LVal: TJSONValue;
  LObj: TJSONObject;
  LArr: TJSONArray;
  LIdx: Integer;
  LItemObj: TJSONObject;
  LRes: TAefosMCPClientResource;
  LCount: Integer;
begin
  SetLength(Result, 0);
  LCount := 0;
  LCursor := '';
  LPage := 0;

  repeat
    Inc(LPage);
    if LPage > CMaxPaginationPages then
      raise EAefosMCPClientError.Create(0, 'resources/list exceeded maximum page count (100)');

    LParamsObj := TJSONObject.Create;
    try
      if LCursor <> '' then
        LParamsObj.AddPair('cursor', LCursor);
      LRespJson := RequestRaw('resources/list', LParamsObj.ToJSON);
    finally
      LParamsObj.Free;
    end;

    LVal := TJSONObject.ParseJSONValue(LRespJson);
    if (not Assigned(LVal)) or (not (LVal is TJSONObject)) then
    begin
      LVal.Free;
      raise EAefosMCPClientError.Create(0, 'Invalid resources/list response');
    end;
    try
      LObj := TJSONObject(LVal);
      LArr := LObj.GetArray('resources', nil);
      if Assigned(LArr) then
      begin
        for LIdx := 0 to LArr.Count - 1 do
        begin
          if not (LArr.Items[LIdx] is TJSONObject) then
            Continue;
          LItemObj := TJSONObject(LArr.Items[LIdx]);
          LRes.Uri := LItemObj.GetString('uri', '');
          LRes.Name := LItemObj.GetString('name', '');
          LRes.Title := LItemObj.GetString('title', '');
          LRes.Description := LItemObj.GetString('description', '');
          LRes.MimeType := LItemObj.GetString('mimeType', '');

          SetLength(Result, LCount + 1);
          Result[LCount] := LRes;
          Inc(LCount);
        end;
      end;
      LCursor := LObj.GetString('nextCursor', '');
    finally
      LVal.Free;
    end;
  until LCursor = '';
end;

function TAefosMCPClient.ReadResource(
  const AUri: string): TAefosMCPClientResourceContent;
var
  LParamsObj: TJSONObject;
  LRespJson: string;
  LVal: TJSONValue;
  LObj: TJSONObject;
  LArr: TJSONArray;
  LItemObj: TJSONObject;
begin
  Result.MimeType := '';
  Result.Text := '';
  Result.Blob := '';
  Result.IsBinary := False;

  LParamsObj := TJSONObject.Create;
  try
    LParamsObj.AddPair('uri', AUri);
    LRespJson := RequestRaw('resources/read', LParamsObj.ToJSON);
  finally
    LParamsObj.Free;
  end;

  LVal := TJSONObject.ParseJSONValue(LRespJson);
  if (not Assigned(LVal)) or (not (LVal is TJSONObject)) then
  begin
    LVal.Free;
    raise EAefosMCPClientError.Create(0, 'Invalid resources/read response');
  end;
  try
    LObj := TJSONObject(LVal);
    LArr := LObj.GetArray('contents', nil);
    if (not Assigned(LArr)) or (LArr.Count = 0) or (not (LArr.Items[0] is TJSONObject)) then
      raise EAefosMCPClientError.Create(0, 'Resource read returned no contents');

    LItemObj := TJSONObject(LArr.Items[0]);
    Result.MimeType := LItemObj.GetString('mimeType', '');
    if LItemObj.TryGetString('blob', Result.Blob) then
    begin
      Result.IsBinary := True;
      Result.Text := '';
    end
    else
    begin
      Result.IsBinary := False;
      Result.Blob := '';
      Result.Text := LItemObj.GetString('text', '');
    end;
  finally
    LVal.Free;
  end;
end;

function TAefosMCPClient.ListPrompts: TArray<TAefosMCPClientPrompt>;
var
  LCursor: string;
  LPage: Integer;
  LParamsObj: TJSONObject;
  LRespJson: string;
  LVal: TJSONValue;
  LObj: TJSONObject;
  LArr: TJSONArray;
  LIdx: Integer;
  LItemObj: TJSONObject;
  LArgsVal: TJSONValue;
  LPrompt: TAefosMCPClientPrompt;
  LCount: Integer;
begin
  SetLength(Result, 0);
  LCount := 0;
  LCursor := '';
  LPage := 0;

  repeat
    Inc(LPage);
    if LPage > CMaxPaginationPages then
      raise EAefosMCPClientError.Create(0, 'prompts/list exceeded maximum page count (100)');

    LParamsObj := TJSONObject.Create;
    try
      if LCursor <> '' then
        LParamsObj.AddPair('cursor', LCursor);
      LRespJson := RequestRaw('prompts/list', LParamsObj.ToJSON);
    finally
      LParamsObj.Free;
    end;

    LVal := TJSONObject.ParseJSONValue(LRespJson);
    if (not Assigned(LVal)) or (not (LVal is TJSONObject)) then
    begin
      LVal.Free;
      raise EAefosMCPClientError.Create(0, 'Invalid prompts/list response');
    end;
    try
      LObj := TJSONObject(LVal);
      LArr := LObj.GetArray('prompts', nil);
      if Assigned(LArr) then
      begin
        for LIdx := 0 to LArr.Count - 1 do
        begin
          if not (LArr.Items[LIdx] is TJSONObject) then
            Continue;
          LItemObj := TJSONObject(LArr.Items[LIdx]);
          LPrompt.Name := LItemObj.GetString('name', '');
          LPrompt.Title := LItemObj.GetString('title', '');
          LPrompt.Description := LItemObj.GetString('description', '');
          LArgsVal := LItemObj.GetValue('arguments');
          if Assigned(LArgsVal) then
            LPrompt.ArgumentsJson := LArgsVal.ToJSON
          else
            LPrompt.ArgumentsJson := '[]';

          SetLength(Result, LCount + 1);
          Result[LCount] := LPrompt;
          Inc(LCount);
        end;
      end;
      LCursor := LObj.GetString('nextCursor', '');
    finally
      LVal.Free;
    end;
  until LCursor = '';
end;

function TAefosMCPClient.GetPrompt(const AName: string;
  const AArgumentsJson: string): string;
var
  LParamsObj: TJSONObject;
  LArgsText: string;
  LArgsVal: TJSONValue;
  LRespJson: string;
  LVal: TJSONValue;
  LObj: TJSONObject;
  LMessagesVal: TJSONValue;
begin
  Result := '[]';
  LArgsText := Trim(AArgumentsJson);
  if LArgsText = '' then
    LArgsText := '{}';
  LArgsVal := TJSONObject.ParseJSONValue(LArgsText);
  if not Assigned(LArgsVal) then
    raise EAefosMCPClientError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
      'Invalid JSON in prompt arguments');

  LParamsObj := TJSONObject.Create;
  try
    LParamsObj.AddPair('name', AName);
    LParamsObj.AddPair('arguments', LArgsVal);
    LArgsVal := nil;
    LRespJson := RequestRaw('prompts/get', LParamsObj.ToJSON);
  finally
    LArgsVal.Free;
    LParamsObj.Free;
  end;

  LVal := TJSONObject.ParseJSONValue(LRespJson);
  if (not Assigned(LVal)) or (not (LVal is TJSONObject)) then
  begin
    LVal.Free;
    raise EAefosMCPClientError.Create(0, 'Invalid prompts/get response');
  end;
  try
    LObj := TJSONObject(LVal);
    LMessagesVal := LObj.GetValue('messages');
    if LMessagesVal is TJSONArray then
      Result := LMessagesVal.ToJSON;
  finally
    LVal.Free;
  end;
end;

end.
