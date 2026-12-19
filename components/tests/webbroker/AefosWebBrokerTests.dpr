program AefosWebBrokerTests;

{$APPTYPE CONSOLE}
{$R+}

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Generics.Collections,
  Winapi.Windows,
  Winapi.WinSock2,
  Web.HTTPApp,
  Web.WebReq,
  IdContext,
  IdHTTPWebBrokerBridge,
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Transport.Http,
  Aefos.Comp.MCP.Server,
  Aefos.Comp.MCP.ToolSet,
  Aefos.Comp.MCP.WebBroker;

var
  GTotalTests: Integer = 0;
  GPassedTests: Integer = 0;
  GFailedTests: Integer = 0;

procedure AssertTrue(ACondition: Boolean; const AMessage: string);
begin
  Inc(GTotalTests);
  if ACondition then
    Inc(GPassedTests)
  else
  begin
    Inc(GFailedTests);
    WriteLn('  [FAIL] ', AMessage);
  end;
end;

procedure AssertEquals(const AExpected, AActual, AMessage: string);
begin
  Inc(GTotalTests);
  if AExpected = AActual then
    Inc(GPassedTests)
  else
  begin
    Inc(GFailedTests);
    WriteLn(Format('  [FAIL] %s: expected "%s" got "%s"',
      [AMessage, AExpected, AActual]));
  end;
end;

procedure AssertEqualsInt(AExpected, AActual: Integer; const AMessage: string);
begin
  Inc(GTotalTests);
  if AExpected = AActual then
    Inc(GPassedTests)
  else
  begin
    Inc(GFailedTests);
    WriteLn(Format('  [FAIL] %s: expected %d got %d',
      [AMessage, AExpected, AActual]));
  end;
end;

type
  TRawHttpHeader = record
    Name: string;
    Value: string;
  end;

  TRawHttpResponse = record
    StatusCode: Integer;
    Headers: TArray<TRawHttpHeader>;
    Body: string;
    function HeaderValue(const AName: string): string;
  end;

function TRawHttpResponse.HeaderValue(const AName: string): string;
var
  LIdx: Integer;
begin
  Result := '';
  for LIdx := 0 to Length(Headers) - 1 do
  begin
    if SameText(Headers[LIdx].Name, AName) then
      Exit(Headers[LIdx].Value);
  end;
end;

function DecodeChunkedBody(const AData: TBytes): TBytes;
var
  LStart: Integer;
  LPos: Integer;
  LLen: Integer;
  LSizeHex: string;
  LSemi: Integer;
  LChunkSize: Integer;
  LOut: TBytesStream;
begin
  SetLength(Result, 0);
  LLen := Length(AData);
  LStart := 0;
  LOut := TBytesStream.Create;
  try
    while LStart < LLen do
    begin
      LPos := LStart;
      while (LPos + 1 < LLen) and not ((AData[LPos] = 13) and (AData[LPos + 1] = 10)) do
        Inc(LPos);
      if LPos + 1 >= LLen then
        Break;
      LSizeHex := Trim(TEncoding.ASCII.GetString(AData, LStart, LPos - LStart));
      LSemi := Pos(';', LSizeHex);
      if LSemi > 0 then
        LSizeHex := Copy(LSizeHex, 1, LSemi - 1);
      LChunkSize := StrToIntDef('$' + LSizeHex, -1);
      if LChunkSize <= 0 then
        Break;
      LStart := LPos + 2;
      if LStart + LChunkSize > LLen then
        LChunkSize := LLen - LStart;
      if LChunkSize > 0 then
        LOut.WriteBuffer(AData[LStart], LChunkSize);
      LStart := LStart + LChunkSize + 2;
    end;
    SetLength(Result, Integer(LOut.Size));
    if LOut.Size > 0 then
    begin
      LOut.Position := 0;
      LOut.ReadBuffer(Result[0], Integer(LOut.Size));
    end;
  finally
    LOut.Free;
  end;
end;

function RawTcpHttpRequest(APort: Word; const AMethod, APath, ABody: string;
  const AExtraHeaders: array of TRawHttpHeader;
  out AResp: TRawHttpResponse): Boolean;
var
  LSock: TSocket;
  LAddr: TSockAddrIn;
  LBodyBytes: TBytes;
  LReqStr: string;
  LReqBytes: TBytes;
  LIdx: Integer;
  LOffset: Integer;
  LRem: Integer;
  LSent: Integer;
  LBuf: array[0..8191] of Byte;
  LRecvd: Integer;
  LRawStream: TBytesStream;
  LRaw: TBytes;
  LSepPos: Integer;
  LHdrText: string;
  LLines: TStringList;
  LFirst: string;
  LSp1: Integer;
  LSp2: Integer;
  LColon: Integer;
  LHdrCount: Integer;
  LIsChunked: Boolean;
  LBodySlice: TBytes;
  LTimeout: Integer;
begin
  Result := False;
  AResp.StatusCode := 0;
  SetLength(AResp.Headers, 0);
  AResp.Body := '';

  LSock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if LSock = INVALID_SOCKET then
    Exit;
  try
    LTimeout := 15000;
    setsockopt(LSock, SOL_SOCKET, SO_RCVTIMEO, PAnsiChar(@LTimeout), SizeOf(LTimeout));
    setsockopt(LSock, SOL_SOCKET, SO_SNDTIMEO, PAnsiChar(@LTimeout), SizeOf(LTimeout));

    FillChar(LAddr, SizeOf(LAddr), 0);
    LAddr.sin_family := AF_INET;
    LAddr.sin_port := htons(APort);
    LAddr.sin_addr.S_addr := inet_addr('127.0.0.1');

    if connect(LSock, PSockAddr(@LAddr)^, SizeOf(LAddr)) <> 0 then
      Exit;

    if ABody <> '' then
      LBodyBytes := TEncoding.UTF8.GetBytes(ABody)
    else
      SetLength(LBodyBytes, 0);

    LReqStr :=
      AMethod + ' ' + APath + ' HTTP/1.1'#13#10 +
      'Host: 127.0.0.1:' + IntToStr(APort) + #13#10 +
      'Connection: close'#13#10;
    if (Length(LBodyBytes) > 0) or SameText(AMethod, 'POST') then
      LReqStr := LReqStr + 'Content-Length: ' + IntToStr(Length(LBodyBytes)) + #13#10;
    for LIdx := 0 to Length(AExtraHeaders) - 1 do
      LReqStr := LReqStr + AExtraHeaders[LIdx].Name + ': ' + AExtraHeaders[LIdx].Value + #13#10;
    LReqStr := LReqStr + #13#10;

    LReqBytes := TEncoding.ASCII.GetBytes(LReqStr);
    LOffset := 0;
    LRem := Length(LReqBytes);
    while LRem > 0 do
    begin
      LSent := send(LSock, LReqBytes[LOffset], LRem, 0);
      if LSent <= 0 then
        Exit;
      Inc(LOffset, LSent);
      Dec(LRem, LSent);
    end;

    if Length(LBodyBytes) > 0 then
    begin
      LOffset := 0;
      LRem := Length(LBodyBytes);
      while LRem > 0 do
      begin
        LSent := send(LSock, LBodyBytes[LOffset], LRem, 0);
        if LSent <= 0 then
          Exit;
        Inc(LOffset, LSent);
        Dec(LRem, LSent);
      end;
    end;

    LRawStream := TBytesStream.Create;
    try
      repeat
        LRecvd := recv(LSock, LBuf[0], SizeOf(LBuf), 0);
        if LRecvd > 0 then
          LRawStream.WriteBuffer(LBuf[0], LRecvd);
      until LRecvd <= 0;

      SetLength(LRaw, Integer(LRawStream.Size));
      if LRawStream.Size > 0 then
      begin
        LRawStream.Position := 0;
        LRawStream.ReadBuffer(LRaw[0], Length(LRaw));
      end;
    finally
      LRawStream.Free;
    end;

    LSepPos := -1;
    for LIdx := 0 to Length(LRaw) - 4 do
    begin
      if (LRaw[LIdx] = 13) and (LRaw[LIdx + 1] = 10) and
         (LRaw[LIdx + 2] = 13) and (LRaw[LIdx + 3] = 10) then
      begin
        LSepPos := LIdx;
        Break;
      end;
    end;
    if LSepPos < 0 then
      Exit;

    LHdrText := TEncoding.ASCII.GetString(LRaw, 0, LSepPos);
    LIsChunked := False;
    LLines := TStringList.Create;
    try
      LLines.Text := LHdrText;
      if LLines.Count = 0 then
        Exit;
      LFirst := Trim(LLines[0]);
      LSp1 := Pos(' ', LFirst);
      if LSp1 = 0 then
        Exit;
      LSp2 := Pos(' ', Copy(LFirst, LSp1 + 1, MaxInt));
      if LSp2 > 0 then
        AResp.StatusCode := StrToIntDef(Copy(LFirst, LSp1 + 1, LSp2 - 1), 0)
      else
        AResp.StatusCode := StrToIntDef(Trim(Copy(LFirst, LSp1 + 1, MaxInt)), 0);

      LHdrCount := 0;
      SetLength(AResp.Headers, LLines.Count - 1);
      for LIdx := 1 to LLines.Count - 1 do
      begin
        LColon := Pos(':', LLines[LIdx]);
        if LColon > 1 then
        begin
          AResp.Headers[LHdrCount].Name := Trim(Copy(LLines[LIdx], 1, LColon - 1));
          AResp.Headers[LHdrCount].Value := Trim(Copy(LLines[LIdx], LColon + 1, MaxInt));
          if SameText(AResp.Headers[LHdrCount].Name, 'Transfer-Encoding') and
             (Pos('chunked', LowerCase(AResp.Headers[LHdrCount].Value)) > 0) then
            LIsChunked := True;
          Inc(LHdrCount);
        end;
      end;
      SetLength(AResp.Headers, LHdrCount);
    finally
      LLines.Free;
    end;

    SetLength(LBodySlice, Length(LRaw) - (LSepPos + 4));
    if Length(LBodySlice) > 0 then
      Move(LRaw[LSepPos + 4], LBodySlice[0], Length(LBodySlice));
    if LIsChunked then
      LBodySlice := DecodeChunkedBody(LBodySlice);
    if Length(LBodySlice) > 0 then
      AResp.Body := TEncoding.UTF8.GetString(LBodySlice);
    Result := True;
  finally
    closesocket(LSock);
  end;
end;

type
  TTestTokenValidator = class(TInterfacedObject, IAefosMCPTokenValidator)
  public
    function ValidateToken(const AToken: string; out AClaims: TAefosMCPTokenClaims;
      out AError: string): Boolean;
  end;

function TTestTokenValidator.ValidateToken(const AToken: string;
  out AClaims: TAefosMCPTokenClaims; out AError: string): Boolean;
begin
  Result := False;
  AError := 'invalid';
end;

type
  TTestToolHost = class
  public
    procedure OnEchoExecute(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    // Indy answers 401 by itself for any scheme other than Basic unless this
    // handler accepts it; the MCP server does its own Bearer check.
    procedure OnParseAuthentication(AContext: TIdContext; const AAuthType,
      AAuthData: string; var VUsername, VPassword: string; var VHandled: Boolean);
  end;

procedure TTestToolHost.OnParseAuthentication(AContext: TIdContext;
  const AAuthType, AAuthData: string; var VUsername, VPassword: string;
  var VHandled: Boolean);
begin
  VHandled := True;
end;

procedure TTestToolHost.OnEchoExecute(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text(AContext.AsString('msg'));
end;

var
  GSharedServer: TAefosMCPServer = nil;
  GDispatcherEnabled: Boolean = True;
  GDispatcherLock: TCriticalSection = nil;
  GDispatchers: TList<TAefosMCPWebBrokerDispatcher> = nil;

procedure SetAllDispatchersEnabled(AEnabled: Boolean);
var
  LIdx: Integer;
begin
  GDispatcherLock.Enter;
  try
    GDispatcherEnabled := AEnabled;
    for LIdx := 0 to GDispatchers.Count - 1 do
      GDispatchers[LIdx].Enabled := AEnabled;
  finally
    GDispatcherLock.Leave;
  end;
end;

type
  // TCustomWebDispatcher, not TWebModule: TWebModule insists on a .dfm resource,
  // and CreateNew would skip the dispatcher's own setup (action list).
  TTestWebModule = class(TCustomWebDispatcher)
  private
    FDispatcher: TAefosMCPWebBrokerDispatcher;
    procedure OnHealthAction(Sender: TObject; Request: TWebRequest;
      Response: TWebResponse; var Handled: Boolean);
    procedure OnDefaultAction(Sender: TObject; Request: TWebRequest;
      Response: TWebResponse; var Handled: Boolean);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

constructor TTestWebModule.Create(AOwner: TComponent);
var
  LAction: TWebActionItem;
begin
  inherited Create(AOwner);
  FDispatcher := TAefosMCPWebBrokerDispatcher.Create(Self);
  FDispatcher.Server := GSharedServer;

  GDispatcherLock.Enter;
  try
    FDispatcher.Enabled := GDispatcherEnabled;
    GDispatchers.Add(FDispatcher);
  finally
    GDispatcherLock.Leave;
  end;

  LAction := Actions.Add;
  LAction.Name := 'HealthAction';
  LAction.PathInfo := '/health';
  LAction.MethodType := mtGet;
  LAction.OnAction := OnHealthAction;

  LAction := Actions.Add;
  LAction.Name := 'DefaultAction';
  LAction.Default := True;
  LAction.OnAction := OnDefaultAction;
end;

destructor TTestWebModule.Destroy;
begin
  if Assigned(GDispatcherLock) and Assigned(GDispatchers) then
  begin
    GDispatcherLock.Enter;
    try
      GDispatchers.Remove(FDispatcher);
    finally
      GDispatcherLock.Leave;
    end;
  end;
  inherited Destroy;
end;

procedure TTestWebModule.OnHealthAction(Sender: TObject; Request: TWebRequest;
  Response: TWebResponse; var Handled: Boolean);
begin
  Response.StatusCode := 200;
  Response.ContentType := 'text/plain';
  Response.Content := 'healthy';
  Handled := True;
end;

procedure TTestWebModule.OnDefaultAction(Sender: TObject; Request: TWebRequest;
  Response: TWebResponse; var Handled: Boolean);
begin
  Response.StatusCode := 200;
  Response.ContentType := 'text/plain';
  Response.Content := 'fallback';
  Handled := True;
end;

function ExtractFirstText(const AJsonText: string): string;
var
  LRoot: TJSONValue;
  LObj: TJSONObject;
  LRes: TJSONObject;
  LArr: TJSONArray;
  LItem: TJSONObject;
begin
  Result := '';
  LRoot := TJSONObject.ParseJSONValue(AJsonText);
  try
    if not (LRoot is TJSONObject) then
      Exit;
    LObj := TJSONObject(LRoot);
    if LObj.TryGetObject('result', LRes) and
       LRes.TryGetArray('content', LArr) and (LArr.Count > 0) and
       (LArr.Items[0] is TJSONObject) then
    begin
      LItem := TJSONObject(LArr.Items[0]);
      LItem.TryGetString('text', Result);
    end;
  finally
    LRoot.Free;
  end;
end;

procedure RunTests;
var
  LWsa: TWSAData;
  LPort: Word;
  LToolSet: TAefosMCPToolSet;
  LToolItem: TAefosMCPToolItem;
  LHost: TTestToolHost;
  LBridge: TIdHTTPWebBrokerBridge;
  LResp: TRawHttpResponse;
  LHdrs: array of TRawHttpHeader;
  LNonAscii: string;
  LBigText: string;
  LReqJson: string;
  LJsonVal: TJSONValue;
  LStr: string;
  LValidator: IAefosMCPTokenValidator;
begin
  WriteLn('Aefos WebBroker Integration Tests...');
  if WSAStartup($0202, LWsa) <> 0 then
  begin
    AssertTrue(False, 'WSAStartup succeeded');
    Exit;
  end;
  try
    LPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
    AssertTrue(LPort <> 0, 'Found free port');

    LHost := TTestToolHost.Create;
    GSharedServer := TAefosMCPServer.Create(nil);
    LToolSet := TAefosMCPToolSet.Create(nil);
    LBridge := TIdHTTPWebBrokerBridge.Create(nil);
    try
      GSharedServer.ServerName := 'WebBrokerTestERP';
      GSharedServer.TransportKind := mtkHosted;
      GSharedServer.MarshalToMainThread := False;
      GSharedServer.EndpointPath := '/mcp';
      GSharedServer.AllowedOrigins := 'https://erp.example.com';
      GSharedServer.AuthToken := 'wb-secret-token';

      LToolSet.Server := GSharedServer;
      LToolItem := LToolSet.Tools.Add;
      LToolItem.Name := 'echo';
      LToolItem.Params.Add.Name := 'msg';
      LToolItem.OnExecute := LHost.OnEchoExecute;

      GSharedServer.Start;

      if WebRequestHandler <> nil then
        WebRequestHandler.WebModuleClass := TTestWebModule;

      LBridge.OnParseAuthentication := LHost.OnParseAuthentication;
      LBridge.DefaultPort := LPort;
      LBridge.Active := True;
      try
        // 1. initialize + tools/list 200, Content-Type application/json; charset=utf-8, Mcp-Session-Id
        SetLength(LHdrs, 2);
        LHdrs[0].Name := 'Content-Type';
        LHdrs[0].Value := 'application/json';
        LHdrs[1].Name := 'Authorization';
        LHdrs[1].Value := 'Bearer wb-secret-token';

        AssertTrue(RawTcpHttpRequest(LPort, 'POST', '/mcp',
          '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"wb-test","version":"1"}}}',
          LHdrs, LResp), '1: initialize TCP succeeded');
        AssertEqualsInt(200, LResp.StatusCode, '1: initialize 200');
        AssertTrue(Pos('application/json', LowerCase(LResp.HeaderValue('Content-Type'))) > 0,
          '1: Content-Type application/json');
        AssertTrue(Pos('charset=utf-8', LowerCase(LResp.HeaderValue('Content-Type'))) > 0,
          '1: Content-Type charset=utf-8');
        AssertTrue(LResp.HeaderValue('Mcp-Session-Id') <> '', '1: Mcp-Session-Id header present');

        AssertTrue(RawTcpHttpRequest(LPort, 'POST', '/mcp',
          '{"jsonrpc":"2.0","id":2,"method":"tools/list"}',
          LHdrs, LResp), '1: tools/list TCP succeeded');
        AssertEqualsInt(200, LResp.StatusCode, '1: tools/list 200');
        AssertTrue(Pos('"echo"', LResp.Body) > 0, '1: tools/list contains echo');

        // 2. Non-ASCII round-trip byte-exact
        LNonAscii := 'a' + #$00E7 + #$00E3 + 'o ' + #$00FC + ' ' + #$65E5 + #$672C;
        LReqJson := '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"echo","arguments":{"msg":"' + LNonAscii + '"}}}';
        AssertTrue(RawTcpHttpRequest(LPort, 'POST', '/mcp', LReqJson, LHdrs, LResp),
          '2: non-ASCII TCP succeeded');
        AssertEqualsInt(200, LResp.StatusCode, '2: non-ASCII 200');
        AssertEquals(LNonAscii, ExtractFirstText(LResp.Body), '2: non-ASCII round-trips byte-exact');

        // 3. 300 KB request body round-trips
        LBigText := StringOfChar('X', 300 * 1024);
        LReqJson := '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"echo","arguments":{"msg":"' + LBigText + '"}}}';
        AssertTrue(RawTcpHttpRequest(LPort, 'POST', '/mcp', LReqJson, LHdrs, LResp),
          '3: 300 KB TCP succeeded');
        AssertEqualsInt(200, LResp.StatusCode, '3: 300 KB 200');
        AssertEqualsInt(300 * 1024, Length(ExtractFirstText(LResp.Body)), '3: 300 KB payload length preserved');

        // 4. 401 carries WWW-Authenticate
        SetLength(LHdrs, 1);
        LHdrs[0].Name := 'Content-Type';
        LHdrs[0].Value := 'application/json';
        AssertTrue(RawTcpHttpRequest(LPort, 'POST', '/mcp',
          '{"jsonrpc":"2.0","id":5,"method":"tools/list"}', LHdrs, LResp),
          '4: 401 TCP succeeded');
        AssertEqualsInt(401, LResp.StatusCode, '4: 401 status');
        AssertEquals('Bearer', LResp.HeaderValue('WWW-Authenticate'), '4: 401 WWW-Authenticate');

        // 5. OPTIONS / CORS headers
        SetLength(LHdrs, 1);
        LHdrs[0].Name := 'Origin';
        LHdrs[0].Value := 'https://erp.example.com';
        AssertTrue(RawTcpHttpRequest(LPort, 'OPTIONS', '/mcp', '', LHdrs, LResp),
          '5: OPTIONS TCP succeeded');
        AssertEqualsInt(204, LResp.StatusCode, '5: OPTIONS 204');
        AssertEquals('https://erp.example.com', LResp.HeaderValue('Access-Control-Allow-Origin'),
          '5: CORS Allow-Origin');

        // 6. Ordinary TWebActionItem on /health still served
        SetLength(LHdrs, 0);
        AssertTrue(RawTcpHttpRequest(LPort, 'GET', '/health', '', LHdrs, LResp),
          '6: /health TCP succeeded');
        AssertEqualsInt(200, LResp.StatusCode, '6: /health 200');
        AssertEquals('healthy', LResp.Body, '6: /health body');

        // 6b. Non-MCP path falls through to default action
        AssertTrue(RawTcpHttpRequest(LPort, 'GET', '/not-mcp', '', LHdrs, LResp),
          '6b: /not-mcp TCP succeeded');
        AssertEqualsInt(200, LResp.StatusCode, '6b: /not-mcp 200');
        AssertEquals('fallback', LResp.Body, '6b: /not-mcp body');

        // 4b. OAuth metadata GET works
        GSharedServer.Stop;
        LValidator := TTestTokenValidator.Create;
        GSharedServer.AuthToken := '';
        GSharedServer.TokenValidator := LValidator;
        GSharedServer.OAuth.Enabled := True;
        GSharedServer.OAuth.ResourceUri := Format('http://127.0.0.1:%d/mcp', [LPort]);
        GSharedServer.OAuth.AuthorizationServers.Add('https://auth.example.com');
        GSharedServer.Start;
        try
          AssertTrue(RawTcpHttpRequest(LPort, 'GET', '/.well-known/oauth-protected-resource/mcp', '', LHdrs, LResp),
            '4b: OAuth metadata GET TCP succeeded');
          AssertEqualsInt(200, LResp.StatusCode, '4b: OAuth metadata GET 200');
          LJsonVal := TJSONObject.ParseJSONValue(LResp.Body);
          try
            AssertTrue((LJsonVal is TJSONObject) and
              TJSONObject(LJsonVal).TryGetString('resource', LStr) and
              (LStr = GSharedServer.OAuth.ResourceUri), '4b: OAuth metadata resource matches');
          finally
            LJsonVal.Free;
          end;
        finally
          GSharedServer.TokenValidator := nil;
          LValidator := nil;
        end;

        // 7. Enabled = False -> endpoint no longer handled
        SetAllDispatchersEnabled(False);
        SetLength(LHdrs, 1);
        LHdrs[0].Name := 'Content-Type';
        LHdrs[0].Value := 'application/json';
        AssertTrue(RawTcpHttpRequest(LPort, 'POST', '/mcp',
          '{"jsonrpc":"2.0","id":6,"method":"tools/list"}', LHdrs, LResp),
          '7: disabled TCP succeeded');
        // With no handler WebBroker leaves the answer to the host (Indy sends an
        // empty 200, IIS/Apache differ), so check that MCP did not answer.
        AssertTrue(Pos('jsonrpc', LResp.Body) = 0, '7: disabled dispatcher leaves /mcp unanswered by MCP');
        AssertTrue(LResp.HeaderValue('Mcp-Session-Id') = '', '7: disabled dispatcher sends no Mcp-Session-Id');
      finally
        LBridge.Active := False;
        if GSharedServer.Active then
          GSharedServer.Stop;
      end;
    finally
      LBridge.Free;
      LToolSet.Free;
      FreeAndNil(GSharedServer);
      LHost.Free;
    end;
  finally
    WSACleanup;
  end;
end;

begin
  ReportMemoryLeaksOnShutdown := True;
  GDispatcherLock := TCriticalSection.Create;
  GDispatchers := TList<TAefosMCPWebBrokerDispatcher>.Create;
  try
    try
      RunTests;
      WriteLn('');
      WriteLn(Format('Summary: %d/%d assertions passed, %d failed.',
        [GPassedTests, GTotalTests, GFailedTests]));
      if GFailedTests > 0 then
        ExitCode := 1
      else
        ExitCode := 0;
    except
      on E: Exception do
      begin
        WriteLn('UNHANDLED EXCEPTION: ', E.ClassName, ': ', E.Message);
        ExitCode := 2;
      end;
    end;
  finally
    FreeAndNil(GDispatchers);
    FreeAndNil(GDispatcherLock);
  end;
end.
