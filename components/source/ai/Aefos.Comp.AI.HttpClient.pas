unit Aefos.Comp.AI.HttpClient;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  Aefos.Comp.AI.Types;

type
  TAefosAIHttpClient = class(TInterfacedObject, IAefosAIHttpClient)
  public
    function GetJson(const AUrl: string; const AHeaders: TArray<TAefosAIHeader>;
      ATimeoutMs: Integer; out AStatusCode: Integer;
      out AResponseBody, AError: string): Boolean;
    function PostJson(const AUrl, ABody: string; const AHeaders: TArray<TAefosAIHeader>;
      ATimeoutMs: Integer; out AStatusCode: Integer;
      out AResponseBody, AError: string): Boolean;
    function PostJsonStream(const AUrl, ABody: string; const AHeaders: TArray<TAefosAIHeader>;
      ATimeoutMs: Integer; const AOnBytes: TAefosAIHttpStreamCallback;
      out AStatusCode: Integer; out AError: string): Boolean;
  end;

implementation

{$IFNDEF FPC}

uses
  System.Net.URLClient,
  System.Net.HttpClient;

type
  EAefosAIStreamAbort = class(Exception);

  TAefosAIStreamSink = class(TStream)
  private
    FOnBytes: TAefosAIHttpStreamCallback;
  public
    constructor Create(const AOnBytes: TAefosAIHttpStreamCallback);
    function Read(var Buffer; Count: Longint): Longint; override;
    function Write(const Buffer; Count: Longint): Longint; override;
    function Seek(const Offset: Int64; Origin: TSeekOrigin): Int64; override;
  end;

procedure ApplyTimeouts(const AClient: THTTPClient; ATimeoutMs: Integer);
begin
  {$IF CompilerVersion >= 31}
  if ATimeoutMs > 0 then
  begin
    AClient.ConnectionTimeout := ATimeoutMs;
    AClient.ResponseTimeout := ATimeoutMs;
  end;
  {$IFEND}
  {$IF CompilerVersion >= 34}
  if ATimeoutMs > 0 then
    AClient.SendTimeout := ATimeoutMs;
  {$IFEND}
end;

function BuildNetHeaders(const AClient: THTTPClient;
  const AHeaders: TArray<TAefosAIHeader>; ASetDefaultJsonContentType: Boolean): TNetHeaders;
var
  LIdx: Integer;
  LCount: Integer;
  LHasContentType: Boolean;
begin
  LHasContentType := False;
  LCount := 0;
  SetLength(Result, Length(AHeaders));
  for LIdx := 0 to Length(AHeaders) - 1 do
  begin
    if Trim(AHeaders[LIdx].Name) = '' then
      Continue;
    if SameText(Trim(AHeaders[LIdx].Name), 'Content-Type') then
    begin
      AClient.ContentType := AHeaders[LIdx].Value;
      LHasContentType := True;
      Continue;
    end;
    Result[LCount] := TNameValuePair.Create(AHeaders[LIdx].Name, AHeaders[LIdx].Value);
    Inc(LCount);
  end;
  SetLength(Result, LCount);
  if ASetDefaultJsonContentType and (not LHasContentType) then
    AClient.ContentType := 'application/json';
end;

{ TAefosAIStreamSink }

constructor TAefosAIStreamSink.Create(const AOnBytes: TAefosAIHttpStreamCallback);
begin
  inherited Create;
  FOnBytes := AOnBytes;
end;

function TAefosAIStreamSink.Read(var Buffer; Count: Longint): Longint;
begin
  Result := 0;
end;

function TAefosAIStreamSink.Seek(const Offset: Int64; Origin: TSeekOrigin): Int64;
begin
  Result := 0;
end;

function TAefosAIStreamSink.Write(const Buffer; Count: Longint): Longint;
var
  LBytes: TBytes;
begin
  Result := Count;
  if Count <= 0 then
    Exit;
  SetLength(LBytes, Count);
  Move(Buffer, LBytes[0], Count);
  if Assigned(FOnBytes) and (not FOnBytes(LBytes)) then
    raise EAefosAIStreamAbort.Create('Stream aborted');
end;

{ TAefosAIHttpClient }

function TAefosAIHttpClient.GetJson(const AUrl: string;
  const AHeaders: TArray<TAefosAIHeader>; ATimeoutMs: Integer;
  out AStatusCode: Integer; out AResponseBody, AError: string): Boolean;
var
  LClient: THTTPClient;
  LNetHeaders: TNetHeaders;
  LResp: IHTTPResponse;
begin
  Result := False;
  AStatusCode := 0;
  AResponseBody := '';
  AError := '';

  LClient := THTTPClient.Create;
  try
    ApplyTimeouts(LClient, ATimeoutMs);
    LNetHeaders := BuildNetHeaders(LClient, AHeaders, False);
    try
      LResp := LClient.Get(AUrl, nil, LNetHeaders);
      AStatusCode := LResp.StatusCode;
      AResponseBody := LResp.ContentAsString(TEncoding.UTF8);
      Result := True;
    except
      on E: Exception do
        AError := E.Message;
    end;
  finally
    LClient.Free;
  end;
end;

function TAefosAIHttpClient.PostJson(const AUrl, ABody: string;
  const AHeaders: TArray<TAefosAIHeader>; ATimeoutMs: Integer;
  out AStatusCode: Integer; out AResponseBody, AError: string): Boolean;
var
  LClient: THTTPClient;
  LNetHeaders: TNetHeaders;
  LSource: TStringStream;
  LResp: IHTTPResponse;
begin
  Result := False;
  AStatusCode := 0;
  AResponseBody := '';
  AError := '';

  LClient := THTTPClient.Create;
  try
    ApplyTimeouts(LClient, ATimeoutMs);
    LClient.AcceptCharSet := 'utf-8';
    LNetHeaders := BuildNetHeaders(LClient, AHeaders, True);
    LSource := TStringStream.Create(ABody, TEncoding.UTF8);
    try
      try
        LResp := LClient.Post(AUrl, LSource, nil, LNetHeaders);
        AStatusCode := LResp.StatusCode;
        AResponseBody := LResp.ContentAsString(TEncoding.UTF8);
        Result := True;
      except
        on E: Exception do
          AError := E.Message;
      end;
    finally
      LSource.Free;
    end;
  finally
    LClient.Free;
  end;
end;

function TAefosAIHttpClient.PostJsonStream(const AUrl, ABody: string;
  const AHeaders: TArray<TAefosAIHeader>; ATimeoutMs: Integer;
  const AOnBytes: TAefosAIHttpStreamCallback; out AStatusCode: Integer;
  out AError: string): Boolean;
var
  LClient: THTTPClient;
  LNetHeaders: TNetHeaders;
  LSource: TStringStream;
  LSink: TAefosAIStreamSink;
  LResp: IHTTPResponse;
begin
  Result := False;
  AStatusCode := 0;
  AError := '';

  LClient := THTTPClient.Create;
  try
    ApplyTimeouts(LClient, ATimeoutMs);
    LClient.AcceptCharSet := 'utf-8';
    LNetHeaders := BuildNetHeaders(LClient, AHeaders, True);
    LSource := TStringStream.Create(ABody, TEncoding.UTF8);
    try
      LSink := TAefosAIStreamSink.Create(AOnBytes);
      try
        try
          LResp := LClient.Post(AUrl, LSource, LSink, LNetHeaders);
          AStatusCode := LResp.StatusCode;
          Result := True;
        except
          on EAefosAIStreamAbort do
            Result := True;
          on E: Exception do
            AError := E.Message;
        end;
      finally
        LSink.Free;
      end;
    finally
      LSource.Free;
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
  HTTP_QUERY_FLAG_NUMBER          = $20000000;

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
function GetLastError: Cardinal; stdcall; external 'kernel32.dll' name 'GetLastError';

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
  begin
    LWork := Copy(LWork, 8, MaxInt);
  end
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

function FormatWinInetHeaders(const AHeaders: TArray<TAefosAIHeader>;
  AIncludeDefaultJsonContentType: Boolean): string;
var
  LIdx: Integer;
  LHasContentType: Boolean;
begin
  Result := '';
  LHasContentType := False;
  for LIdx := 0 to Length(AHeaders) - 1 do
  begin
    if Trim(AHeaders[LIdx].Name) = '' then
      Continue;
    if SameText(Trim(AHeaders[LIdx].Name), 'Content-Type') then
      LHasContentType := True;
    Result := Result + AHeaders[LIdx].Name + ': ' + AHeaders[LIdx].Value + #13#10;
  end;
  if AIncludeDefaultJsonContentType and (not LHasContentType) then
    Result := 'Content-Type: application/json' + #13#10 + Result;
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

function ExecuteWinInetRequest(const AMethod, AUrl, ABody: string;
  const AHeaders: TArray<TAefosAIHeader>; ATimeoutMs: Integer;
  const AOnBytes: TAefosAIHttpStreamCallback;
  out AStatusCode: Integer; out AResponseBody, AError: string): Boolean;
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
  LBodyBytes: TBytes;
  LBodyPtr: Pointer;
  LBodyLen: Cardinal;
  LStatusCode: Cardinal;
  LStatusLen: Cardinal;
  LIdx: Cardinal;
  LBuf: array[0..8191] of Byte;
  LRead: Cardinal;
  LChunk: TBytes;
  LAcc: TMemoryStream;
  LAccBytes: TBytes;
  LWideHost: UnicodeString;
  LWideMethod: UnicodeString;
  LWidePath: UnicodeString;
  LWideHdrs: UnicodeString;
begin
  Result := False;
  AStatusCode := 0;
  AResponseBody := '';
  AError := '';

  if not ParseHttpUrl(AUrl, LIsHttps, LHost, LPort, LPath) then
  begin
    AError := 'Invalid HTTP URL: ' + AUrl;
    Exit;
  end;

  LSession := InternetOpenW('Aefos-AI-Component/1.0', INTERNET_OPEN_TYPE_PRECONFIG, nil, nil, 0);
  if LSession = nil then
  begin
    AError := Format('InternetOpenW failed (%d)', [GetLastError]);
    Exit;
  end;
  try
    SetWinInetTimeout(LSession, INTERNET_OPTION_CONNECT_TIMEOUT, ATimeoutMs);
    SetWinInetTimeout(LSession, INTERNET_OPTION_SEND_TIMEOUT, ATimeoutMs);
    SetWinInetTimeout(LSession, INTERNET_OPTION_RECEIVE_TIMEOUT, ATimeoutMs);

    LWideHost := UnicodeString(LHost);
    LConnect := InternetConnectW(LSession, PWideChar(LWideHost), LPort, nil, nil,
      INTERNET_SERVICE_HTTP, 0, 0);
    if LConnect = nil then
    begin
      AError := Format('InternetConnectW failed (%d)', [GetLastError]);
      Exit;
    end;
    try
      LFlags := INTERNET_FLAG_RELOAD or INTERNET_FLAG_NO_UI or INTERNET_FLAG_KEEP_CONNECTION;
      if LIsHttps then
        LFlags := LFlags or INTERNET_FLAG_SECURE;

      LWideMethod := UnicodeString(AMethod);
      LWidePath := UnicodeString(LPath);
      LRequest := HttpOpenRequestW(LConnect, PWideChar(LWideMethod),
        PWideChar(LWidePath), nil, nil, nil, LFlags, 0);
      if LRequest = nil then
      begin
        AError := Format('HttpOpenRequestW failed (%d)', [GetLastError]);
        Exit;
      end;
      try
        LHdrBlock := FormatWinInetHeaders(AHeaders, not SameText(AMethod, 'GET'));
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
          AError := Format('HttpSendRequestW failed (%d)', [GetLastError]);
          Exit;
        end;

        LStatusCode := 0;
        LStatusLen := SizeOf(LStatusCode);
        LIdx := 0;
        if HttpQueryInfoW(LRequest, HTTP_QUERY_STATUS_CODE or HTTP_QUERY_FLAG_NUMBER,
          @LStatusCode, LStatusLen, LIdx) then
          AStatusCode := Integer(LStatusCode);

        LAcc := nil;
        if not Assigned(AOnBytes) then
          LAcc := TMemoryStream.Create;
        try
          repeat
            LRead := 0;
            if not InternetReadFile(LRequest, @LBuf[0], SizeOf(LBuf), LRead) then
            begin
              AError := Format('InternetReadFile failed (%d)', [GetLastError]);
              Exit;
            end;
            if LRead = 0 then
              Break;
            if Assigned(AOnBytes) then
            begin
              SetLength(LChunk, LRead);
              Move(LBuf[0], LChunk[0], LRead);
              if not AOnBytes(LChunk) then
                Break;
            end
            else
              LAcc.WriteBuffer(LBuf[0], LRead);
          until False;

          if Assigned(LAcc) and (LAcc.Size > 0) then
          begin
            SetLength(LAccBytes, LAcc.Size);
            LAcc.Position := 0;
            LAcc.ReadBuffer(LAccBytes[0], LAcc.Size);
            AResponseBody := TEncoding.UTF8.GetString(LAccBytes);
          end;
          Result := True;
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

{ TAefosAIHttpClient }

function TAefosAIHttpClient.GetJson(const AUrl: string;
  const AHeaders: TArray<TAefosAIHeader>; ATimeoutMs: Integer;
  out AStatusCode: Integer; out AResponseBody, AError: string): Boolean;
begin
  Result := ExecuteWinInetRequest('GET', AUrl, '', AHeaders, ATimeoutMs,
    nil, AStatusCode, AResponseBody, AError);
end;

function TAefosAIHttpClient.PostJson(const AUrl, ABody: string;
  const AHeaders: TArray<TAefosAIHeader>; ATimeoutMs: Integer;
  out AStatusCode: Integer; out AResponseBody, AError: string): Boolean;
begin
  Result := ExecuteWinInetRequest('POST', AUrl, ABody, AHeaders, ATimeoutMs,
    nil, AStatusCode, AResponseBody, AError);
end;

function TAefosAIHttpClient.PostJsonStream(const AUrl, ABody: string;
  const AHeaders: TArray<TAefosAIHeader>; ATimeoutMs: Integer;
  const AOnBytes: TAefosAIHttpStreamCallback; out AStatusCode: Integer;
  out AError: string): Boolean;
var
  LUnusedBody: string;
begin
  Result := ExecuteWinInetRequest('POST', AUrl, ABody, AHeaders, ATimeoutMs,
    AOnBytes, AStatusCode, LUnusedBody, AError);
end;

{$ENDIF}

end.
