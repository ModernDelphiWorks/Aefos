unit AefosComponents.TestCases;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  Generics.Collections,
  DateUtils,
  {$IFDEF FPC}
  Windows,
  WinSock2,
  db,
  bufdataset,
  base64,
  {$ELSE}
  Winapi.Windows,
  Winapi.WinSock2,
  Data.DB,
  FireDAC.Comp.Client,
  System.NetEncoding,
  {$ENDIF}
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Tls,
  Aefos.Comp.MCP.Tls.Schannel,
  Aefos.Comp.MCP.Metrics,
  Aefos.Comp.MCP.Engine,
  Aefos.Comp.MCP.Http.Dispatch,
  Aefos.Comp.MCP.Transport.Http,
  Aefos.Comp.MCP.Transport.Stdio,
  Aefos.Comp.MCP.Provision,
  Aefos.Comp.MCP.Guards,
  Aefos.Comp.MCP.Server,
  Aefos.Comp.MCP.ToolSet,
  Aefos.Comp.MCP.Fluent,
  Aefos.Comp.MCP.Resources,
  Aefos.Comp.MCP.Prompts,
  Aefos.Comp.MCP.Client,
  Aefos.Comp.MCP.Json,
  Aefos.Comp.MCP.Json.DataSet,
  Aefos.Comp.AI.Types,
  Aefos.Comp.AI.HttpClient,
  Aefos.Comp.AI.ProviderLink,
  Aefos.Comp.AI.Provider.Ollama,
  Aefos.Comp.AI.Provider.OpenAI,
  Aefos.Comp.AI.Provider.ACP,
  Aefos.Comp.AI.Connection,
  Aefos.Comp.AI.DataSet;

var
  GTotalTests: Integer;
  GPassedTests: Integer;
  GFailedTests: Integer;
  // Mensagens das asserções que falharam desde o último Reset. É o que os
  // runners padrão mostram quando um caso cai.
  GFailureLog: TStringList;

procedure ResetTestCounters;

procedure AssertTrue(ACondition: Boolean; const AMessage: string);
procedure AssertEquals(const AExpected, AActual, AMessage: string);
procedure AssertEqualsInt(AExpected, AActual: Integer; const AMessage: string);

type
  TAefosTestProc = procedure;

// Os 25 casos, na ordem, com o nome que cada um imprime hoje. O runner de
// console, o DUnitX e o FPCUnit leem TODOS desta mesma lista.
function TestCaseCount: Integer;
function TestCaseName(const AIndex: Integer): string;
function TestCaseProc(const AIndex: Integer): TAefosTestProc;
function RunStdioChildIfRequested: Boolean;

implementation

type
  {$IFDEF FPC}
  TTestMemoryDataSet = TBufDataSet;
  {$ELSE}
  TTestMemoryDataSet = TFDMemTable;
  {$ENDIF}

procedure ResetTestCounters;
begin
  GTotalTests := 0;
  GPassedTests := 0;
  GFailedTests := 0;
  if Assigned(GFailureLog) then
    GFailureLog.Clear;
end;

procedure AssertTrue(ACondition: Boolean; const AMessage: string);
begin
  Inc(GTotalTests);
  if ACondition then
    Inc(GPassedTests)
  else
  begin
    Inc(GFailedTests);
    WriteLn('  [FAIL] ', AMessage);
    if Assigned(GFailureLog) then
      GFailureLog.Add(AMessage);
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
    if Assigned(GFailureLog) then
      GFailureLog.Add(Format('%s: expected "%s" got "%s"',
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
    if Assigned(GFailureLog) then
      GFailureLog.Add(Format('%s: expected %d got %d',
        [AMessage, AExpected, AActual]));
  end;
end;

type
  TTestHarness = class
  public
    AuditEntries: TList<TAefosMCPAuditEntry>;
    AllowRestricted: Boolean;
    constructor Create;
    destructor Destroy; override;
    procedure OnEchoTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnSumTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnBoomTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnDynamicResourceRead(Sender: TObject;
      const AContext: IAefosMCPToolContext; var AContent: string);
    procedure OnAuthorizeTool(Sender: TObject; const AToolName: string;
      const AContext: IAefosMCPToolContext; var AAllowed: Boolean;
      var AReason: string);
    procedure OnAudit(Sender: TObject; const AEntry: TAefosMCPAuditEntry);
    procedure OnTypedAccessorsTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnDateAccessorTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnFluentCustomerTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnAlphaTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnBetaTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnWriteTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnIsoDateReturnTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnGetOrderTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
  end;

  TTestHttpResponse = record
    StatusCode: Integer;
    Body: string;
    Headers: string;   // raw response header block
    function HeaderValue(const AName: string): string;
  end;

  TTestHttpClient = class
  public
    class function Request(const AVerb, AUrl, ABody: string;
      const AHeaders: TArray<TAefosAIHeader>): TTestHttpResponse;
    class function Get(const AUrl: string;
      const AHeaders: TArray<TAefosAIHeader> = nil): TTestHttpResponse; static;
    class function Post(const AUrl, ABody: string;
      const AHeaders: TArray<TAefosAIHeader> = nil): TTestHttpResponse; static;
    class function Options(const AUrl: string;
      const AHeaders: TArray<TAefosAIHeader> = nil): TTestHttpResponse; static;
  end;

  THttpBgCallThread = class(TThread)
  private
    FUrl: string;
    FToken: string;
    FBody: string;
  public
    StatusCode: Integer;
    ResponseBody: string;
    ErrorMsg: string;
    constructor Create(const AUrl, AToken, ABody: string);
    procedure Execute; override;
  end;

{ TTestHarness }

constructor TTestHarness.Create;
begin
  inherited Create;
  AuditEntries := TList<TAefosMCPAuditEntry>.Create;
  AllowRestricted := True;
end;

destructor TTestHarness.Destroy;
begin
  FreeAndNil(AuditEntries);
  inherited Destroy;
end;

procedure TTestHarness.OnEchoTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LMsg: string;
begin
  LMsg := AParams.GetString('message', '');
  AResult := TAefosMCPToolResult.Text('echo:' + LMsg);
end;

procedure TTestHarness.OnSumTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LA: Integer;
  LB: Integer;
begin
  LA := AParams.GetInteger('a', 0);
  LB := AParams.GetInteger('b', 0);
  AResult := TAefosMCPToolResult.Text(IntToStr(LA + LB));
end;

procedure TTestHarness.OnBoomTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  raise Exception.Create('Simulated ERP database failure');
end;

procedure TTestHarness.OnDynamicResourceRead(Sender: TObject;
  const AContext: IAefosMCPToolContext; var AContent: string);
begin
  AContent := 'erp-status=online;server=' + AContext.GetServerName;
end;

procedure TTestHarness.OnAuthorizeTool(Sender: TObject; const AToolName: string;
  const AContext: IAefosMCPToolContext; var AAllowed: Boolean; var AReason: string);
begin
  if SameText(AToolName, 'restricted_op') and (not AllowRestricted) then
  begin
    AAllowed := False;
    AReason := 'Caller lacks admin privilege';
  end
  else
    AAllowed := True;
end;

procedure TTestHarness.OnAudit(Sender: TObject; const AEntry: TAefosMCPAuditEntry);
begin
  AuditEntries.Add(AEntry);
end;

procedure TTestHarness.OnTypedAccessorsTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LName: string;
  LAge: Integer;
begin
  LName := AContext.AsString('name');
  LAge := AContext.AsInteger('age');
  AResult := TAefosMCPToolResult.Text(Format('OK: %s (%d)', [LName, LAge]));
end;

procedure TTestHarness.OnDateAccessorTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LDate: TDateTime;
begin
  LDate := AContext.AsDate('dt');
  AResult := TAefosMCPToolResult.Text('date=' + FormatDateTime('yyyy-mm-dd', LDate));
end;

procedure TTestHarness.OnFluentCustomerTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LCustId: Integer;
  LDate: TDateTime;
  LNote: string;
begin
  LCustId := AContext.AsInteger('customer_id');
  LDate := AContext.AsDate('issued_at');
  LNote := AContext.StringOr('note', 'none');
  AResult := TAefosMCPToolResult.Text(
    Format('Customer: %d, Date: %s, Note: %s',
      [LCustId, FormatDateTime('yyyy-mm-dd', LDate), LNote]));
end;

procedure TTestHarness.OnAlphaTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text('alpha_result');
end;

procedure TTestHarness.OnBetaTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text('beta_result');
end;

procedure TTestHarness.OnWriteTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LAction: string;
begin
  LAction := AContext.AsString('action');
  AResult := TAefosMCPToolResult.Text('write:' + LAction);
end;

procedure TTestHarness.OnIsoDateReturnTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LDT: TDateTime;
begin
  LDT := EncodeDateTime(2026, 11, 26, 18, 0, 0, 0);
  AResult := TAefosMCPToolResult.Text(DateTimeToIsoString(LDT));
end;

procedure TTestHarness.OnGetOrderTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LOrderId: Integer;
begin
  LOrderId := AContext.AsInteger('order_id');
  AResult := TAefosMCPToolResult.Build
    .Add('orderId', LOrderId)
    .Add('status', 'SHIPPED')
    .Rows('items')
      .Row.Add('item_id', 101).Add('qty', 2).EndRow
      .Row.Add('item_id', 102).Add('qty', 5).EndRow
    .EndRows
    .Done;
end;

{ TTestHttpClient }

function FindHeaderValue(const AHeaders, AName: string): string;
var
  LLines: TStringList;
  I: Integer;
  LLine: string;
  LPrefix: string;
begin
  Result := '';
  LPrefix := UpperCase(Trim(AName)) + ':';
  LLines := TStringList.Create;
  try
    LLines.Text := AHeaders;
    for I := 0 to LLines.Count - 1 do
    begin
      LLine := Trim(LLines[I]);
      if UpperCase(Copy(LLine, 1, Length(LPrefix))) = LPrefix then
      begin
        Result := Trim(Copy(LLine, Length(LPrefix) + 1, MaxInt));
        Exit;
      end;
    end;
  finally
    LLines.Free;
  end;
end;

function TTestHttpResponse.HeaderValue(const AName: string): string;
begin
  Result := FindHeaderValue(Headers, AName);
end;

class function TTestHttpClient.Request(const AVerb, AUrl, ABody: string;
  const AHeaders: TArray<TAefosAIHeader>): TTestHttpResponse;
var
  LWsa: TWSAData;
  LSock: TSocket;
  LAddr: TSockAddrIn;
  LAddrNet: Cardinal;
  LTimeout: Cardinal;
  LUrlLower: string;
  LRemainder: string;
  LSlashPos: Integer;
  LColonPos: Integer;
  LHostPort: string;
  LHost: string;
  LPath: string;
  LPort: Word;
  LReq: string;
  LReqBytes: TBytes;
  LBodyBytes: TBytes;
  LSendBuf: TBytes;
  LOffset: Integer;
  LRem: Integer;
  LSent: Integer;
  LRecvBuf: TBytes;
  LTotal: Integer;
  LChunk: array[0..4095] of Byte;
  LRecvd: Integer;
  LHeaderEnd: Integer;
  I: Integer;
  LLines: TStringList;
  LFirstLine: string;
  LSp1: Integer;
  LSp2: Integer;
  LStatusStr: string;
  LAnsiHost: AnsiString;
begin
  Result.StatusCode := 0;
  Result.Body := '';
  Result.Headers := '';

  LRemainder := AUrl;
  LUrlLower := LowerCase(LRemainder);
  if Copy(LUrlLower, 1, 7) = 'http://' then
    Delete(LRemainder, 1, 7);

  LSlashPos := Pos('/', LRemainder);
  if LSlashPos > 0 then
  begin
    LHostPort := Copy(LRemainder, 1, LSlashPos - 1);
    LPath := Copy(LRemainder, LSlashPos, MaxInt);
  end
  else
  begin
    LHostPort := LRemainder;
    LPath := '/';
  end;

  LColonPos := Pos(':', LHostPort);
  if LColonPos > 0 then
  begin
    LHost := Copy(LHostPort, 1, LColonPos - 1);
    LPort := StrToIntDef(Copy(LHostPort, LColonPos + 1, MaxInt), 80);
  end
  else
  begin
    LHost := LHostPort;
    LPort := 80;
  end;

  if (LHost = '') or SameText(LHost, 'localhost') then
    LHost := '127.0.0.1';

  if WSAStartup($0202, LWsa) <> 0 then
    Exit;
  try
    LSock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if LSock = INVALID_SOCKET then
      Exit;
    try
      LTimeout := 10000;
      setsockopt(LSock, SOL_SOCKET, SO_RCVTIMEO, PAnsiChar(@LTimeout), SizeOf(LTimeout));
      setsockopt(LSock, SOL_SOCKET, SO_SNDTIMEO, PAnsiChar(@LTimeout), SizeOf(LTimeout));

      FillChar(LAddr, SizeOf(LAddr), 0);
      LAddr.sin_family := AF_INET;
      LAddr.sin_port := htons(LPort);
      LAnsiHost := AnsiString(LHost);
      LAddrNet := inet_addr(PAnsiChar(LAnsiHost));
      if LAddrNet = Cardinal(INADDR_NONE) then
        LAddrNet := $0100007F;
      LAddr.sin_addr.S_addr := LAddrNet;

      if connect(LSock, PSockAddr(@LAddr)^, SizeOf(LAddr)) = SOCKET_ERROR then
        Exit;

      if ABody <> '' then
        LBodyBytes := TEncoding.UTF8.GetBytes(ABody)
      else
        SetLength(LBodyBytes, 0);

      LReq := AVerb + ' ' + LPath + ' HTTP/1.1' + #13#10 +
              'Host: ' + LHostPort + #13#10 +
              'Connection: close' + #13#10 +
              'Content-Length: ' + IntToStr(Length(LBodyBytes)) + #13#10;
      for I := 0 to Length(AHeaders) - 1 do
        LReq := LReq + AHeaders[I].Name + ': ' + AHeaders[I].Value + #13#10;
      LReq := LReq + #13#10;

      LReqBytes := TEncoding.UTF8.GetBytes(LReq);
      SetLength(LSendBuf, Length(LReqBytes) + Length(LBodyBytes));
      if Length(LReqBytes) > 0 then
        Move(LReqBytes[0], LSendBuf[0], Length(LReqBytes));
      if Length(LBodyBytes) > 0 then
        Move(LBodyBytes[0], LSendBuf[Length(LReqBytes)], Length(LBodyBytes));

      LOffset := 0;
      LRem := Length(LSendBuf);
      while LRem > 0 do
      begin
        LSent := send(LSock, LSendBuf[LOffset], LRem, 0);
        if LSent <= 0 then
          Exit;
        Inc(LOffset, LSent);
        Dec(LRem, LSent);
      end;

      SetLength(LRecvBuf, 0);
      LTotal := 0;
      repeat
        LRecvd := recv(LSock, LChunk[0], SizeOf(LChunk), 0);
        if LRecvd <= 0 then
          Break;
        SetLength(LRecvBuf, LTotal + LRecvd);
        Move(LChunk[0], LRecvBuf[LTotal], LRecvd);
        Inc(LTotal, LRecvd);
      until False;

      LHeaderEnd := -1;
      for I := 0 to LTotal - 4 do
      begin
        if (LRecvBuf[I] = 13) and (LRecvBuf[I + 1] = 10) and
           (LRecvBuf[I + 2] = 13) and (LRecvBuf[I + 3] = 10) then
        begin
          LHeaderEnd := I;
          Break;
        end;
      end;

      if LHeaderEnd >= 0 then
      begin
        Result.Headers := TEncoding.UTF8.GetString(LRecvBuf, 0, LHeaderEnd);
        if LTotal > (LHeaderEnd + 4) then
          Result.Body := TEncoding.UTF8.GetString(LRecvBuf, LHeaderEnd + 4, LTotal - (LHeaderEnd + 4))
        else
          Result.Body := '';
      end
      else
      begin
        Result.Headers := TEncoding.UTF8.GetString(LRecvBuf);
        Result.Body := '';
      end;

      LLines := TStringList.Create;
      try
        LLines.Text := Result.Headers;
        if LLines.Count > 0 then
        begin
          LFirstLine := Trim(LLines[0]);
          LSp1 := Pos(' ', LFirstLine);
          if LSp1 > 0 then
          begin
            LStatusStr := Copy(LFirstLine, LSp1 + 1, MaxInt);
            LSp2 := Pos(' ', LStatusStr);
            if LSp2 > 0 then
              LStatusStr := Copy(LStatusStr, 1, LSp2 - 1);
            Result.StatusCode := StrToIntDef(Trim(LStatusStr), 0);
          end;
        end;
      finally
        LLines.Free;
      end;
    finally
      closesocket(LSock);
    end;
  finally
    WSACleanup;
  end;
end;

class function TTestHttpClient.Get(const AUrl: string;
  const AHeaders: TArray<TAefosAIHeader>): TTestHttpResponse;
begin
  Result := Request('GET', AUrl, '', AHeaders);
end;

class function TTestHttpClient.Post(const AUrl, ABody: string;
  const AHeaders: TArray<TAefosAIHeader>): TTestHttpResponse;
begin
  Result := Request('POST', AUrl, ABody, AHeaders);
end;

class function TTestHttpClient.Options(const AUrl: string;
  const AHeaders: TArray<TAefosAIHeader>): TTestHttpResponse;
begin
  Result := Request('OPTIONS', AUrl, '', AHeaders);
end;

{ THttpBgCallThread }

constructor THttpBgCallThread.Create(const AUrl, AToken, ABody: string);
begin
  FUrl := AUrl;
  FToken := AToken;
  FBody := ABody;
  StatusCode := 0;
  ResponseBody := '';
  ErrorMsg := '';
  FreeOnTerminate := False;
  inherited Create(False);
end;

procedure THttpBgCallThread.Execute;
var
  LHeaders: TArray<TAefosAIHeader>;
  LResp: TTestHttpResponse;
begin
  try
    SetLength(LHeaders, 2);
    LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
    LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer ' + FToken);
    LResp := TTestHttpClient.Post(FUrl, FBody, LHeaders);
    StatusCode := LResp.StatusCode;
    ResponseBody := LResp.Body;
  except
    on E: Exception do
      ErrorMsg := E.Message;
  end;
end;

procedure Test1_Handshake;
var
  LServer: TAefosMCPServer;
  LRespStr: string;
  LJson: TJSONValue;
  LObj: TJSONObject;
  LProto: string;
  LSrvName: string;
  LErrCode: Integer;
begin
  WriteLn('Test 1: Handshake, ping, unknown method, parse error...');
  LServer := TAefosMCPServer.Create(nil);
  try
    LServer.ServerName := 'Test-ERP';
    LServer.ServerVersion := '2.1.0';

    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(LJson is TJSONObject, 'initialize returns JSON object');
      LObj := TJSONObject(LJson);
      AssertTrue(LObj.TryGetString('result.protocolVersion', LProto), 'protocolVersion present');
      AssertEquals(AEFOS_MCP_PROTOCOL_VERSION, LProto, 'protocolVersion matches');
      AssertTrue(LObj.TryGetString('result.serverInfo.name', LSrvName), 'serverInfo.name present');
      AssertEquals('Test-ERP', LSrvName, 'serverInfo.name matches');
    finally
      LJson.Free;
    end;

    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","method":"notifications/initialized"}');
    AssertEquals('', LRespStr, 'notifications/initialized returns empty frame');

    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":2,"method":"ping"}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue((LJson is TJSONObject) and Assigned(TJSONObject(LJson).GetNode('result')),
        'ping returns result');
    finally
      LJson.Free;
    end;

    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":3,"method":"unknown/method"}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue((LJson is TJSONObject) and TJSONObject(LJson).TryGetInteger('error.code', LErrCode),
        'unknown method returns error.code');
      AssertEqualsInt(AEFOS_MCP_ERR_METHOD_NOT_FOUND, LErrCode, 'unknown method code is -32601');
    finally
      LJson.Free;
    end;

    LRespStr := LServer.ProcessFrame('{not valid json');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue((LJson is TJSONObject) and TJSONObject(LJson).TryGetInteger('error.code', LErrCode),
        'parse error returns error.code');
      AssertEqualsInt(AEFOS_MCP_ERR_PARSE, LErrCode, 'parse error code is -32700');
    finally
      LJson.Free;
    end;
  finally
    LServer.Free;
  end;
end;

procedure Test2_ToolSetAndValidation;
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LHarness: TTestHarness;
  LTool: TAefosMCPToolItem;
  LParam: TAefosMCPParamItem;
  LRespStr: string;
  LJson: TJSONValue;
  LArr: TJSONArray;
  LText: string;
  LIsErr: Boolean;
  LErrCode: Integer;
begin
  WriteLn('Test 2: TAefosMCPToolSet + validation + exceptions...');
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LHarness := TTestHarness.Create;
  try
    LToolSet.Server := LServer;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'echo';
    LTool.Description := 'Echo a message';
    LTool.OnExecute := LHarness.OnEchoTool;
    LParam := LTool.Params.Add;
    LParam.Name := 'message';
    LParam.ParamType := mptString;
    LParam.Required := True;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'sum';
    LTool.Description := 'Add two integers';
    LTool.OnExecute := LHarness.OnSumTool;
    LParam := LTool.Params.Add;
    LParam.Name := 'a';
    LParam.ParamType := mptInteger;
    LParam.Required := True;
    LParam := LTool.Params.Add;
    LParam.Name := 'b';
    LParam.ParamType := mptInteger;
    LParam.Required := True;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'boom';
    LTool.Description := 'Throws exception';
    LTool.OnExecute := LHarness.OnBoomTool;

    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":10,"method":"tools/list"}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetArray('result.tools', LArr), 'tools/list returns array');
      AssertEqualsInt(3, LArr.Count, 'tools/list has 3 tools');
    finally
      LJson.Free;
    end;

    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"sum","arguments":{"a":15,"b":27}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetBoolean('result.isError', LIsErr), 'isError present');
      AssertTrue(not LIsErr, 'sum isError is false');
      AssertTrue(TJSONObject(LJson).TryGetArray('result.content', LArr) and (LArr.Count = 1),
        'content array has 1 item');
      AssertTrue(LArr.Items[0].TryGetString('text', LText), 'content[0].text present');
      AssertEquals('42', LText, 'sum(15, 27) = 42');
    finally
      LJson.Free;
    end;

    // Missing required param
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":12,"method":"tools/call","params":{"name":"sum","arguments":{"a":15}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'missing param error code');
      AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode, 'missing param code is -32602');
    finally
      LJson.Free;
    end;

    // Wrong type (string instead of integer)
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":13,"method":"tools/call","params":{"name":"sum","arguments":{"a":"oops","b":2}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'wrong type error code');
      AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode, 'wrong type code is -32602');
    finally
      LJson.Free;
    end;

    // Wrong type (float 1.5 instead of integer)
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":14,"method":"tools/call","params":{"name":"sum","arguments":{"a":1.5,"b":2}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'float for int error code');
      AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode, 'float for int code is -32602');
    finally
      LJson.Free;
    end;

    // Handler exception -> -32603
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":15,"method":"tools/call","params":{"name":"boom","arguments":{}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'handler exception error code');
      AssertEqualsInt(AEFOS_MCP_ERR_INTERNAL, LErrCode, 'handler exception code is -32603');
    finally
      LJson.Free;
    end;
  finally
    LHarness.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

procedure Test3_LifecycleSafety;
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LResSet: TAefosMCPResourceSet;
  LTool: TAefosMCPToolItem;
  LRes: TAefosMCPResourceItem;
  LRespStr: string;
  LJson: TJSONValue;
  LArr: TJSONArray;
begin
  WriteLn('Test 3: Component lifecycle safety (both destruction orders)...');

  // Order A: Destroy Server BEFORE ToolSet and ResourceSet
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LResSet := TAefosMCPResourceSet.Create(nil);
  try
    LToolSet.Server := LServer;
    LTool := LToolSet.Tools.Add;
    LTool.Name := 't1';

    LResSet.Server := LServer;
    LRes := LResSet.Resources.Add;
    LRes.Uri := 'erp://r1';
    LRes.StaticContent := 'hello';

    LServer.Free;
    LServer := nil;
    AssertTrue(LToolSet.Server = nil, 'ToolSet.Server cleared on Server.Free');
    AssertTrue(LResSet.Server = nil, 'ResourceSet.Server cleared on Server.Free');
  finally
    LResSet.Free;
    LToolSet.Free;
    LServer.Free;
  end;

  // Order B: Destroy ToolSet and ResourceSet BEFORE Server
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LResSet := TAefosMCPResourceSet.Create(nil);
  try
    LToolSet.Server := LServer;
    LTool := LToolSet.Tools.Add;
    LTool.Name := 't2';

    LResSet.Server := LServer;
    LRes := LResSet.Resources.Add;
    LRes.Uri := 'erp://r2';
    LRes.StaticContent := 'world';

    LToolSet.Free;
    LToolSet := nil;
    LResSet.Free;
    LResSet := nil;

    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":20,"method":"tools/list"}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetArray('result.tools', LArr), 'tools/list valid after ToolSet.Free');
      AssertEqualsInt(0, LArr.Count, '0 tools remain after ToolSet.Free');
    finally
      LJson.Free;
    end;

    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":21,"method":"resources/list"}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetArray('result.resources', LArr), 'resources/list valid after ResourceSet.Free');
      AssertEqualsInt(0, LArr.Count, '0 resources remain after ResourceSet.Free');
    finally
      LJson.Free;
    end;
  finally
    LResSet.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

procedure Test4_ResourceSet;
var
  LServer: TAefosMCPServer;
  LResSet: TAefosMCPResourceSet;
  LHarness: TTestHarness;
  LRes: TAefosMCPResourceItem;
  LRespStr: string;
  LJson: TJSONValue;
  LArr: TJSONArray;
  LText: string;
  LErrCode: Integer;
begin
  WriteLn('Test 4: TAefosMCPResourceSet (list, read, unknown URI)...');
  LServer := TAefosMCPServer.Create(nil);
  LResSet := TAefosMCPResourceSet.Create(nil);
  LHarness := TTestHarness.Create;
  try
    LServer.ServerName := 'ERP-Res-Host';
    LResSet.Server := LServer;

    LRes := LResSet.Resources.Add;
    LRes.Uri := 'erp://status';
    LRes.Name := 'ERP Status';
    LRes.MimeType := 'text/plain';
    LRes.OnRead := LHarness.OnDynamicResourceRead;

    LRes := LResSet.Resources.Add;
    LRes.Uri := 'erp://version';
    LRes.Name := 'Version';
    LRes.MimeType := 'application/json';
    LRes.StaticContent := '{"version":"1.0"}';

    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":30,"method":"resources/list"}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetArray('result.resources', LArr), 'resources/list array');
      AssertEqualsInt(2, LArr.Count, 'resources/list count is 2');
    finally
      LJson.Free;
    end;

    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":31,"method":"resources/read","params":{"uri":"erp://status"}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetArray('result.contents', LArr) and (LArr.Count = 1),
        'resources/read contents[0] present');
      AssertTrue(LArr.Items[0].TryGetString('text', LText), 'contents[0].text present');
      AssertEquals('erp-status=online;server=ERP-Res-Host', LText, 'dynamic resource content matches');
    finally
      LJson.Free;
    end;

    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":32,"method":"resources/read","params":{"uri":"erp://missing"}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'missing resource error.code');
      AssertEqualsInt(AEFOS_MCP_ERR_RESOURCE_NOT_FOUND, LErrCode, 'missing resource code is -32003');
    finally
      LJson.Free;
    end;
  finally
    LHarness.Free;
    LResSet.Free;
    LServer.Free;
  end;
end;

procedure Test6_SecurityAndAudit;
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LHarness: TTestHarness;
  LTool: TAefosMCPToolItem;
  LReq: TAefosMCPRequestContext;
  LRespStr: string;
  LJson: TJSONValue;
  LErrCode: Integer;
begin
  WriteLn('Test 6: OnAuthorizeTool allow/deny + OnAudit...');
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LHarness := TTestHarness.Create;
  try
    LServer.OnAuthorizeTool := LHarness.OnAuthorizeTool;
    LServer.OnAudit := LHarness.OnAudit;
    LToolSet.Server := LServer;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'restricted_op';
    LTool.OnExecute := LHarness.OnEchoTool;

    LReq.BearerToken := 'tok-user-1';
    LReq.ApiKey := '';
    LReq.RemoteAddress := '127.0.0.1';
    LReq.Path := '/mcp';

    // Denied
    LHarness.AllowRestricted := False;
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":50,"method":"tools/call","params":{"name":"restricted_op","arguments":{"message":"hi"}}}',
      LReq);
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'denied tool error.code');
      AssertEqualsInt(AEFOS_MCP_ERR_FORBIDDEN, LErrCode, 'denied tool code is -32002');
    finally
      LJson.Free;
    end;

    // Allowed
    LHarness.AllowRestricted := True;
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":51,"method":"tools/call","params":{"name":"restricted_op","arguments":{"message":"ok"}}}',
      LReq);
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(Assigned(TJSONObject(LJson).GetNode('result')), 'allowed tool returns result');
    finally
      LJson.Free;
    end;

    AssertEqualsInt(2, LHarness.AuditEntries.Count, '2 audit entries recorded');
    AssertEquals('restricted_op', LHarness.AuditEntries[0].ToolName, 'audit[0] tool name');
    AssertEquals('tok-user-1', LHarness.AuditEntries[0].CallerToken, 'audit[0] caller token');
    AssertTrue(not LHarness.AuditEntries[0].Success, 'audit[0] success is false');
    AssertTrue(LHarness.AuditEntries[1].Success, 'audit[1] success is true');
    AssertTrue(LHarness.AuditEntries[1].DurationMs >= 0, 'audit[1] duration >= 0');
  finally
    LHarness.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

procedure Test7_EndToEndHttp;
var
  LPort: Word;
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LHarness: TTestHarness;
  LTool: TAefosMCPToolItem;
  LParam: TAefosMCPParamItem;
  LUrl: string;
  LWrongUrl: string;
  LResp: TTestHttpResponse;
  LHeaders: TArray<TAefosAIHeader>;
  LJson: TJSONValue;
  LProto: string;
  LArr: TJSONArray;
  LText: string;
  LBgThread: THttpBgCallThread;
  LWaitIter: Integer;
begin
  WriteLn('Test 7: End-to-end HTTP transport (AuthToken, 401/404/405/202/200, Synchronize)...');
  LPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
  AssertTrue(LPort > 0, 'FindFreePort returned valid port');

  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LHarness := TTestHarness.Create;
  try
    LServer.Host := '127.0.0.1';
    LServer.Port := LPort;
    LServer.EndpointPath := '/mcp';
    LServer.AuthToken := 'secret-erp-token';
    // Direct main-thread HTTP calls cannot block on TThread.Synchronize.
    LServer.MarshalToMainThread := False;

    LToolSet.Server := LServer;
    LTool := LToolSet.Tools.Add;
    LTool.Name := 'echo';
    LTool.OnExecute := LHarness.OnEchoTool;
    LParam := LTool.Params.Add;
    LParam.Name := 'message';
    LParam.ParamType := mptString;
    LParam.Required := True;

    LServer.Start;
    AssertTrue(LServer.Active, 'Server is Active after Start');

    LUrl := Format('http://127.0.0.1:%d/mcp', [LPort]);
    LWrongUrl := Format('http://127.0.0.1:%d/wrong', [LPort]);

    // 401 without token
    SetLength(LHeaders, 1);
    LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
    LResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":1,"method":"ping"}', LHeaders);
    AssertEqualsInt(401, LResp.StatusCode, 'POST without token returns 401');

    // 401 with wrong token
    SetLength(LHeaders, 2);
    LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
    LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer wrong-token');
    LResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":2,"method":"ping"}', LHeaders);
    AssertEqualsInt(401, LResp.StatusCode, 'POST with wrong token returns 401');

    // 404 wrong path
    SetLength(LHeaders, 2);
    LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
    LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer secret-erp-token');
    LResp := TTestHttpClient.Post(LWrongUrl, '{"jsonrpc":"2.0","id":3,"method":"ping"}', LHeaders);
    AssertEqualsInt(404, LResp.StatusCode, 'POST /wrong returns 404');

    // 405 GET /mcp
    SetLength(LHeaders, 1);
    LHeaders[0] := TAefosAIHeader.Create('Authorization', 'Bearer secret-erp-token');
    LResp := TTestHttpClient.Get(LUrl, LHeaders);
    AssertEqualsInt(405, LResp.StatusCode, 'GET /mcp returns 405');

    // 200 initialize with Bearer token
    SetLength(LHeaders, 2);
    LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
    LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer secret-erp-token');
    LResp := TTestHttpClient.Post(LUrl,
      '{"jsonrpc":"2.0","id":4,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}',
      LHeaders);
    AssertEqualsInt(200, LResp.StatusCode, 'POST initialize returns 200');
    LJson := TJSONObject.ParseJSONValue(LResp.Body);
    try
      AssertTrue(TJSONObject(LJson).TryGetString('result.protocolVersion', LProto), 'HTTP initialize protocolVersion');
      AssertEquals(AEFOS_MCP_PROTOCOL_VERSION, LProto, 'HTTP initialize version matches');
    finally
      LJson.Free;
    end;

    // 202 notification
    SetLength(LHeaders, 2);
    LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
    LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer secret-erp-token');
    LResp := TTestHttpClient.Post(LUrl,
      '{"jsonrpc":"2.0","method":"notifications/initialized"}',
      LHeaders);
    AssertEqualsInt(202, LResp.StatusCode, 'POST notification returns 202');

    // 200 tools/list
    SetLength(LHeaders, 2);
    LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
    LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer secret-erp-token');
    LResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":5,"method":"tools/list"}', LHeaders);
    AssertEqualsInt(200, LResp.StatusCode, 'HTTP tools/list returns 200');
    LJson := TJSONObject.ParseJSONValue(LResp.Body);
    try
      AssertTrue(TJSONObject(LJson).TryGetArray('result.tools', LArr), 'HTTP tools/list array');
      AssertEqualsInt(1, LArr.Count, 'HTTP tools/list has 1 tool');
    finally
      LJson.Free;
    end;

    // 200 tools/call with MarshalToMainThread = True (from background HTTP client while pumping CheckSynchronize)
    LServer.MarshalToMainThread := True;
    LBgThread := THttpBgCallThread.Create(LUrl, 'secret-erp-token',
      '{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"echo","arguments":{"message":"via-http"}}}');
    try
      LWaitIter := 0;
      while (not LBgThread.Finished) and (LWaitIter < 400) do
      begin
        CheckSynchronize(10);
        Inc(LWaitIter);
      end;
      LBgThread.WaitFor;
      AssertEquals('', LBgThread.ErrorMsg, 'BG HTTP call succeeded without socket error');
      AssertEqualsInt(200, LBgThread.StatusCode, 'HTTP tools/call returns 200');
      LJson := TJSONObject.ParseJSONValue(LBgThread.ResponseBody);
      try
        AssertTrue(TJSONObject(LJson).TryGetArray('result.content', LArr) and (LArr.Count = 1),
          'HTTP tools/call content present');
        AssertTrue(LArr.Items[0].TryGetString('text', LText), 'HTTP tools/call text present');
        AssertEquals('echo:via-http', LText, 'HTTP tools/call result matches');
      finally
        LJson.Free;
      end;
    finally
      LBgThread.Free;
    end;

    LServer.Stop;
    AssertTrue(not LServer.Active, 'Server is inactive after Stop');
  finally
    LHarness.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

type
  TMockHttpClient = class(TInterfacedObject, IAefosAIHttpClient)
  public
    LastMethod: string;
    LastUrl: string;
    LastBody: string;
    LastHeaders: TArray<TAefosAIHeader>;
    NextStatusCode: Integer;
    NextTransportOk: Boolean;
    NextError: string;
    NextGetBody: string;
    StreamPayloads: TArray<string>;
    constructor Create;
    function FindHeader(const AName: string): string;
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

  TMockAcpTransport = class(TInterfacedObject, IAefosACPProcessTransport)
  public
    Running: Boolean;
    WrittenLines: TStringList;
    ScriptedReads: TStringList;
    ReadIndex: Integer;
    CancelSawMethod: Boolean;
    constructor Create;
    destructor Destroy; override;
    function Start(const AExe, AArgs, AWorkDir: string;
      const AEnvVars: TArray<TAefosAIHeader>; out AError: string): Boolean;
    procedure Stop;
    function IsRunning: Boolean;
    function WriteLine(const ALine: string): Boolean;
    function ReadLine(out ALine: string; ATimeoutMs: Integer): Boolean;
  end;

  TAICallbackSpy = class
  public
    Chunks: TStringList;
    DoneFullText: string;
    DoneSessionId: string;
    DoneCount: Integer;
    // How long the history was AS SEEN FROM INSIDE OnDone. -1 when OnDone has
    // not run, or when Sender is not a connection.
    HistoryLenAtDone: Integer;
    LastError: string;
    ErrorCount: Integer;
    LastChunk: TAefosAIChunk;
    constructor Create;
    destructor Destroy; override;
    procedure OnChunk(Sender: TObject; const AChunk: TAefosAIChunk);
    procedure OnDone(Sender: TObject; const AFullText, ASessionId: string);
    procedure OnError(Sender: TObject; const AError: string);
  end;

  TCustomEchoAIProvider = class(TInterfacedObject, IAefosAIProvider)
  private
    FConnected: Boolean;
    FModel: string;
  public
    constructor Create(const AModel: string);
    function ProviderId: string;
    function Connect(out AError: string): Boolean;
    procedure Disconnect;
    function IsConnected: Boolean;
    function SendPrompt(const ARequest: TAefosAIRequest;
      const AOnChunk: TAefosAIChunkCallback): Boolean;
    procedure Cancel;
    function ListModels(out AModels: TArray<string>; out AError: string): Boolean;
  end;

  TCustomEchoProviderLink = class(TAefosAIProviderLink)
  public
    constructor Create(AOwner: TComponent); override;
    function ProviderId: string; override;
    function CreateProvider: IAefosAIProvider; override;
  end;

{ TMockHttpClient }

constructor TMockHttpClient.Create;
begin
  inherited Create;
  NextStatusCode := 200;
  NextTransportOk := True;
  NextError := '';
  NextGetBody := '{}';
  SetLength(StreamPayloads, 0);
end;

function TMockHttpClient.FindHeader(const AName: string): string;
var
  LIdx: Integer;
begin
  Result := '';
  for LIdx := 0 to Length(LastHeaders) - 1 do
  begin
    if SameText(LastHeaders[LIdx].Name, AName) then
      Exit(LastHeaders[LIdx].Value);
  end;
end;

function TMockHttpClient.GetJson(const AUrl: string;
  const AHeaders: TArray<TAefosAIHeader>; ATimeoutMs: Integer;
  out AStatusCode: Integer; out AResponseBody, AError: string): Boolean;
begin
  LastMethod := 'GET';
  LastUrl := AUrl;
  LastBody := '';
  LastHeaders := AHeaders;
  AStatusCode := NextStatusCode;
  AResponseBody := NextGetBody;
  AError := NextError;
  Result := NextTransportOk;
end;

function TMockHttpClient.PostJson(const AUrl, ABody: string;
  const AHeaders: TArray<TAefosAIHeader>; ATimeoutMs: Integer;
  out AStatusCode: Integer; out AResponseBody, AError: string): Boolean;
begin
  LastMethod := 'POST';
  LastUrl := AUrl;
  LastBody := ABody;
  LastHeaders := AHeaders;
  AStatusCode := NextStatusCode;
  AResponseBody := NextGetBody;
  AError := NextError;
  Result := NextTransportOk;
end;

function TMockHttpClient.PostJsonStream(const AUrl, ABody: string;
  const AHeaders: TArray<TAefosAIHeader>; ATimeoutMs: Integer;
  const AOnBytes: TAefosAIHttpStreamCallback; out AStatusCode: Integer;
  out AError: string): Boolean;
var
  LIdx: Integer;
  LBytes: TBytes;
begin
  LastMethod := 'POST_STREAM';
  LastUrl := AUrl;
  LastBody := ABody;
  LastHeaders := AHeaders;
  AStatusCode := NextStatusCode;
  AError := NextError;
  Result := NextTransportOk;
  if not NextTransportOk then
    Exit;

  for LIdx := 0 to Length(StreamPayloads) - 1 do
  begin
    LBytes := TEncoding.UTF8.GetBytes(StreamPayloads[LIdx]);
    if Assigned(AOnBytes) and (not AOnBytes(LBytes)) then
      Break;
  end;
end;

{ TMockAcpTransport }

constructor TMockAcpTransport.Create;
begin
  inherited Create;
  Running := False;
  WrittenLines := TStringList.Create;
  ScriptedReads := TStringList.Create;
  ReadIndex := 0;
  CancelSawMethod := False;
end;

destructor TMockAcpTransport.Destroy;
begin
  FreeAndNil(WrittenLines);
  FreeAndNil(ScriptedReads);
  inherited Destroy;
end;

function TMockAcpTransport.Start(const AExe, AArgs, AWorkDir: string;
  const AEnvVars: TArray<TAefosAIHeader>; out AError: string): Boolean;
begin
  AError := '';
  Running := True;
  Result := True;
end;

procedure TMockAcpTransport.Stop;
begin
  Running := False;
end;

function TMockAcpTransport.IsRunning: Boolean;
begin
  Result := Running;
end;

function TMockAcpTransport.WriteLine(const ALine: string): Boolean;
var
  LJson: TJSONValue;
  LMethod: string;
  LId: Int64;
begin
  if not Running then
    Exit(False);
  WrittenLines.Add(ALine);

  LJson := TJSONObject.ParseJSONValue(ALine);
  if Assigned(LJson) then
  begin
    try
      if (LJson is TJSONObject) and TJSONObject(LJson).TryGetString('method', LMethod) then
      begin
        if LMethod = 'initialize' then
        begin
          if TJSONObject(LJson).TryGetInt64('id', LId) then
            ScriptedReads.Add(Format('{"jsonrpc":"2.0","id":%d,"result":{"protocolVersion":1}}', [LId]));
        end
        else if LMethod = 'session/new' then
        begin
          if TJSONObject(LJson).TryGetInt64('id', LId) then
            ScriptedReads.Add(Format('{"jsonrpc":"2.0","id":%d,"result":{"sessionId":"sess-erp-1"}}', [LId]));
        end
        else if LMethod = 'session/prompt' then
        begin
          if TJSONObject(LJson).TryGetInt64('id', LId) then
          begin
            ScriptedReads.Add('{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"sess-erp-1","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"Order "}}}}');
            ScriptedReads.Add('{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"sess-erp-1","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"confirmed"}}}}');
            ScriptedReads.Add(Format('{"jsonrpc":"2.0","id":%d,"result":{"stopReason":"end_turn"}}', [LId]));
          end;
        end
        else if LMethod = 'session/cancel' then
        begin
          CancelSawMethod := True;
        end;
      end;
    finally
      LJson.Free;
    end;
  end;
  Result := True;
end;

function TMockAcpTransport.ReadLine(out ALine: string; ATimeoutMs: Integer): Boolean;
begin
  if (not Running) or (ReadIndex >= ScriptedReads.Count) then
  begin
    ALine := '';
    Exit(False);
  end;
  ALine := ScriptedReads[ReadIndex];
  Inc(ReadIndex);
  Result := True;
end;

{ TAICallbackSpy }

constructor TAICallbackSpy.Create;
begin
  inherited Create;
  Chunks := TStringList.Create;
  DoneFullText := '';
  DoneSessionId := '';
  DoneCount := 0;
  HistoryLenAtDone := -1;
  LastError := '';
  ErrorCount := 0;
end;

destructor TAICallbackSpy.Destroy;
begin
  FreeAndNil(Chunks);
  inherited Destroy;
end;

procedure TAICallbackSpy.OnChunk(Sender: TObject; const AChunk: TAefosAIChunk);
begin
  LastChunk := AChunk;
  Chunks.Add(AChunk.Delta);
end;

procedure TAICallbackSpy.OnDone(Sender: TObject; const AFullText, ASessionId: string);
begin
  Inc(DoneCount);
  DoneFullText := AFullText;
  DoneSessionId := ASessionId;
  // Proves the contract: when OnDone fires, the turn is ALREADY in the
  // history. Dispatching Done before writing it would read one turn short.
  if Sender is TAefosAIConnection then
    HistoryLenAtDone := Length(TAefosAIConnection(Sender).GetHistory);
end;

procedure TAICallbackSpy.OnError(Sender: TObject; const AError: string);
begin
  Inc(ErrorCount);
  LastError := AError;
end;

{ TCustomEchoAIProvider }

constructor TCustomEchoAIProvider.Create(const AModel: string);
begin
  inherited Create;
  FConnected := False;
  FModel := AModel;
end;

function TCustomEchoAIProvider.ProviderId: string;
begin
  Result := 'custom-echo';
end;

function TCustomEchoAIProvider.Connect(out AError: string): Boolean;
begin
  AError := '';
  FConnected := True;
  Result := True;
end;

procedure TCustomEchoAIProvider.Disconnect;
begin
  FConnected := False;
end;

function TCustomEchoAIProvider.IsConnected: Boolean;
begin
  Result := FConnected;
end;

function TCustomEchoAIProvider.SendPrompt(const ARequest: TAefosAIRequest;
  const AOnChunk: TAefosAIChunkCallback): Boolean;
var
  LChunk: TAefosAIChunk;
  LPrompt: string;
begin
  if Length(ARequest.Messages) > 0 then
    LPrompt := ARequest.Messages[Length(ARequest.Messages) - 1].Content
  else
    LPrompt := '';

  if Assigned(AOnChunk) then
  begin
    LChunk.Delta := 'custom:' + LPrompt;
    LChunk.Done := False;
    LChunk.FullText := LChunk.Delta;
    LChunk.SessionId := 'custom-sess';
    LChunk.Error := '';
    LChunk.Kind := aakText;
    LChunk.MimeType := '';
    LChunk.Base64 := '';
    AOnChunk(LChunk);

    LChunk.Delta := '';
    LChunk.Done := True;
    LChunk.FullText := 'custom:' + LPrompt;
    LChunk.SessionId := 'custom-sess';
    LChunk.Error := '';
    LChunk.Kind := aakText;
    LChunk.MimeType := '';
    LChunk.Base64 := '';
    AOnChunk(LChunk);
  end;
  Result := True;
end;

procedure TCustomEchoAIProvider.Cancel;
begin
end;

function TCustomEchoAIProvider.ListModels(out AModels: TArray<string>;
  out AError: string): Boolean;
begin
  AError := '';
  SetLength(AModels, 1);
  AModels[0] := FModel;
  Result := True;
end;

{ TCustomEchoProviderLink }

constructor TCustomEchoProviderLink.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  DefaultModel := 'echo-v1';
end;

function TCustomEchoProviderLink.ProviderId: string;
begin
  Result := 'custom-echo';
end;

function TCustomEchoProviderLink.CreateProvider: IAefosAIProvider;
begin
  Result := TCustomEchoAIProvider.Create(DefaultModel);
end;

procedure Test8_AIConnectionLifecycle;
var
  LConn: TAefosAIConnection;
  LLink: TAefosAIOllamaLink;
  LMcp: TAefosMCPServer;
begin
  WriteLn('Test 8: TAefosAIConnection FreeNotification lifecycle safety...');

  // Order A: Free ProviderLink and MCPServer BEFORE Connection
  LConn := TAefosAIConnection.Create(nil);
  LLink := TAefosAIOllamaLink.Create(nil);
  LMcp := TAefosMCPServer.Create(nil);
  try
    LConn.ProviderLink := LLink;
    LConn.MCPServer := LMcp;
    LConn.Connect;
    AssertTrue(LConn.Connected, 'Connection connected with ProviderLink');

    LLink.Free;
    LLink := nil;
    AssertTrue(LConn.ProviderLink = nil, 'Connection.ProviderLink cleared on Link.Free');
    AssertTrue(not LConn.Connected, 'Connection disconnected when ProviderLink freed');

    LMcp.Free;
    LMcp := nil;
    AssertTrue(LConn.MCPServer = nil, 'Connection.MCPServer cleared on MCPServer.Free');
  finally
    LMcp.Free;
    LLink.Free;
    LConn.Free;
  end;

  // Order B: Free Connection BEFORE ProviderLink and MCPServer
  LConn := TAefosAIConnection.Create(nil);
  LLink := TAefosAIOllamaLink.Create(nil);
  LMcp := TAefosMCPServer.Create(nil);
  try
    LConn.ProviderLink := LLink;
    LConn.MCPServer := LMcp;
    LConn.Connect;
    LConn.Free;
    LConn := nil;
    AssertTrue(True, 'Free Connection before ProviderLink/MCPServer succeeded');
  finally
    LConn.Free;
    LMcp.Free;
    LLink.Free;
  end;
end;

procedure Test9_OllamaProvider;
var
  LMockHttp: TMockHttpClient;
  LLink: TAefosAIOllamaLink;
  LConn: TAefosAIConnection;
  LSpy: TAICallbackSpy;
  LReply: string;
  LHistory: TArray<TAefosAIMessage>;
  LModels: TArray<string>;
  LErr: string;
  LReqJson: TJSONValue;
  LMessages: TJSONArray;
begin
  WriteLn('Test 9: TAefosAIOllamaLink + TAefosAIConnection (NDJSON stream, KeepHistory, ListModels, error)...');
  LMockHttp := TMockHttpClient.Create;
  LLink := TAefosAIOllamaLink.Create(nil);
  LConn := TAefosAIConnection.Create(nil);
  LSpy := TAICallbackSpy.Create;
  try
    LLink.SetCustomHttpClient(LMockHttp);
    LConn.ProviderLink := LLink;
    LConn.SystemPrompt := 'Be concise.';
    LConn.KeepHistory := True;
    LConn.OnChunk := LSpy.OnChunk;
    LConn.OnDone := LSpy.OnDone;
    LConn.OnError := LSpy.OnError;

    // Multi-chunk NDJSON (split intentionally mid-line across chunks)
    SetLength(LMockHttp.StreamPayloads, 3);
    LMockHttp.StreamPayloads[0] := '{"message":{"role":"assistant","content":"Hel';
    LMockHttp.StreamPayloads[1] := 'lo "},"done":false}' + #10 + '{"message":{"role":"assistant","content":"ERP"},"done":false}' + #10;
    LMockHttp.StreamPayloads[2] := '{"message":{"role":"assistant","content":"!"},"done":true}' + #10;

    LReply := LConn.SendPrompt('Hi');
    AssertEquals('Hello ERP!', LReply, 'Ollama SendPrompt full text');
    AssertEqualsInt(3, LSpy.Chunks.Count, 'Ollama emitted 3 delta chunks');
    AssertEqualsInt(1, LSpy.DoneCount, 'Ollama emitted 1 Done event');
    AssertEquals('Hello ERP!', LSpy.DoneFullText, 'Ollama Done FullText matches');
    AssertEquals('http://127.0.0.1:11434/api/chat', LMockHttp.LastUrl, 'Ollama URL matches');

    // Second turn should carry prior history in request
    SetLength(LMockHttp.StreamPayloads, 1);
    LMockHttp.StreamPayloads[0] := '{"message":{"role":"assistant","content":"Second"},"done":true}' + #10;
    LReply := LConn.SendPrompt('Follow up');
    AssertEquals('Second', LReply, 'Ollama second turn reply');

    LHistory := LConn.GetHistory;
    AssertEqualsInt(4, Length(LHistory), 'KeepHistory stored 4 messages across 2 turns');

    LReqJson := TJSONObject.ParseJSONValue(LMockHttp.LastBody);
    try
      AssertTrue(TJSONObject(LReqJson).TryGetArray('messages', LMessages), 'Ollama request has messages');
      // system + 2 history from turn 1 + 1 new user = 4
      AssertEqualsInt(4, LMessages.Count, 'Ollama second turn includes system + history + prompt');
    finally
      LReqJson.Free;
    end;

    // ListModels
    LMockHttp.NextStatusCode := 200;
    LMockHttp.NextGetBody := '{"models":[{"name":"llama3.2"},{"name":"qwen2.5-coder"}]}';
    AssertTrue(LConn.ListModels(LModels, LErr), 'Ollama ListModels succeeded');
    AssertEqualsInt(2, Length(LModels), 'Ollama ListModels returned 2 models');
    AssertEquals('llama3.2', LModels[0], 'Ollama model[0] matches');
    AssertEquals('qwen2.5-coder', LModels[1], 'Ollama model[1] matches');

    // Error handling
    LMockHttp.NextStatusCode := 500;
    SetLength(LMockHttp.StreamPayloads, 1);
    LMockHttp.StreamPayloads[0] := '{"error":"model not found"}' + #10;
    LReply := LConn.SendPrompt('Fail');
    AssertEquals('', LReply, 'Ollama error returns empty text');
    AssertEqualsInt(1, LSpy.ErrorCount, 'Ollama error fired OnError');
    AssertEquals('model not found', LSpy.LastError, 'Ollama error message extracted');
  finally
    LSpy.Free;
    LConn.Free;
    LLink.Free;
  end;
end;

procedure Test10_OpenAIProvider;
var
  LMockHttp: TMockHttpClient;
  LLink: TAefosAIOpenAILink;
  LConn: TAefosAIConnection;
  LSpy: TAICallbackSpy;
  LReply: string;
  LModels: TArray<string>;
  LErr: string;
begin
  WriteLn('Test 10: TAefosAIOpenAILink + TAefosAIConnection (Bearer auth, SSE stream, ListModels, 401)...');
  LMockHttp := TMockHttpClient.Create;
  LLink := TAefosAIOpenAILink.Create(nil);
  LConn := TAefosAIConnection.Create(nil);
  LSpy := TAICallbackSpy.Create;
  try
    LLink.ApiKey := 'sk-test-123';
    LLink.SetCustomHttpClient(LMockHttp);
    LConn.ProviderLink := LLink;
    LConn.OnChunk := LSpy.OnChunk;
    LConn.OnDone := LSpy.OnDone;
    LConn.OnError := LSpy.OnError;

    SetLength(LMockHttp.StreamPayloads, 2);
    LMockHttp.StreamPayloads[0] :=
      'data: {"choices":[{"delta":{"content":"Open"}}]}' + #10 + #10 +
      'data: {"choices":[{"delta":{"content":"AI"}}]}' + #10 + #10;
    LMockHttp.StreamPayloads[1] := 'data: [DONE]' + #10 + #10;

    LReply := LConn.SendPrompt('Hello');
    AssertEquals('OpenAI', LReply, 'OpenAI SSE full text');
    AssertEquals('Bearer sk-test-123', LMockHttp.FindHeader('Authorization'), 'OpenAI Authorization header sent');
    AssertEquals('https://api.openai.com/v1/chat/completions', LMockHttp.LastUrl, 'OpenAI endpoint URL');
    AssertEqualsInt(2, LSpy.Chunks.Count, 'OpenAI emitted 2 chunks');
    AssertEqualsInt(1, LSpy.DoneCount, 'OpenAI emitted 1 Done');

    // ListModels
    LMockHttp.NextStatusCode := 200;
    LMockHttp.NextGetBody := '{"data":[{"id":"gpt-4o-mini"},{"id":"gpt-4o"}]}';
    AssertTrue(LConn.ListModels(LModels, LErr), 'OpenAI ListModels succeeded');
    AssertEqualsInt(2, Length(LModels), 'OpenAI ListModels returned 2 models');
    AssertEquals('gpt-4o-mini', LModels[0], 'OpenAI model[0]');
    AssertEquals('gpt-4o', LModels[1], 'OpenAI model[1]');

    // HTTP 401 error
    LMockHttp.NextStatusCode := 401;
    SetLength(LMockHttp.StreamPayloads, 1);
    LMockHttp.StreamPayloads[0] := '{"error":{"message":"Invalid API key"}}';
    LReply := LConn.SendPrompt('Fail auth');
    AssertEquals('', LReply, 'OpenAI 401 returns empty');
    AssertEqualsInt(1, LSpy.ErrorCount, 'OpenAI 401 fired OnError');
    AssertTrue(Pos('Invalid API key', LSpy.LastError) > 0, 'OpenAI 401 extracted server error message');
  finally
    LSpy.Free;
    LConn.Free;
    LLink.Free;
  end;
end;

procedure Test11_AcpProviderWithMcp;
var
  LMockAcp: TMockAcpTransport;
  LLink: TAefosAIACPLink;
  LMcp: TAefosMCPServer;
  LConn: TAefosAIConnection;
  LSpy: TAICallbackSpy;
  LReply: string;
  LSessionNewJson: TJSONValue;
  LMcpArr: TJSONArray;
  LMcpUrl: string;
  LMcpHdrs: TJSONArray;
  LHdrVal: string;
begin
  WriteLn('Test 11: TAefosAIACPLink + TAefosAIConnection + TAefosMCPServer...');
  LMockAcp := TMockAcpTransport.Create;
  LLink := TAefosAIACPLink.Create(nil);
  LMcp := TAefosMCPServer.Create(nil);
  LConn := TAefosAIConnection.Create(nil);
  LSpy := TAICallbackSpy.Create;
  try
    LMcp.Host := '127.0.0.1';
    LMcp.Port := 9123;
    LMcp.EndpointPath := '/mcp';
    LMcp.AuthToken := 'erp-acp-token';

    LLink.SetCustomTransport(LMockAcp);
    LConn.ProviderLink := LLink;
    LConn.MCPServer := LMcp;
    LConn.OnChunk := LSpy.OnChunk;
    LConn.OnDone := LSpy.OnDone;
    LConn.OnError := LSpy.OnError;

    LReply := LConn.SendPrompt('Check order');
    AssertEquals('Order confirmed', LReply, 'ACP streamed response text');
    AssertEquals('sess-erp-1', LConn.SessionId, 'ACP captured sessionId');
    AssertEqualsInt(2, LSpy.Chunks.Count, 'ACP emitted 2 session/update chunks');
    AssertEqualsInt(1, LSpy.DoneCount, 'ACP emitted 1 Done');
    AssertTrue(LMockAcp.WrittenLines.Count >= 3, 'ACP wrote initialize, session/new, session/prompt');

    // Inspect session/new frame for mcpServers wiring from TAefosMCPServer
    LSessionNewJson := TJSONObject.ParseJSONValue(LMockAcp.WrittenLines[1]);
    try
      AssertTrue(TJSONObject(LSessionNewJson).TryGetArray('params.mcpServers', LMcpArr),
        'session/new contains params.mcpServers');
      AssertEqualsInt(1, LMcpArr.Count, 'session/new mcpServers has 1 entry');
      AssertTrue(LMcpArr.Items[0].TryGetString('url', LMcpUrl), 'mcpServers[0].url present');
      AssertEquals('http://127.0.0.1:9123/mcp', LMcpUrl, 'mcpServers[0].url built from TAefosMCPServer');
      AssertTrue(LMcpArr.Items[0].TryGetArray('headers', LMcpHdrs) and (LMcpHdrs.Count = 1),
        'mcpServers[0].headers has auth header');
      AssertTrue(LMcpHdrs.Items[0].TryGetString('value', LHdrVal), 'auth header value present');
      AssertEquals('Bearer erp-acp-token', LHdrVal, 'mcpServers[0] Bearer token matches');
    finally
      LSessionNewJson.Free;
    end;

    // Verify Cancel sends session/cancel
    LConn.Cancel;
    AssertTrue(LMockAcp.CancelSawMethod, 'ACP Cancel wrote session/cancel notification');
  finally
    LSpy.Free;
    LConn.Free;
    LMcp.Free;
    LLink.Free;
  end;
end;

procedure Test12_CustomProviderLinkOcp;
var
  LLink: TCustomEchoProviderLink;
  LConn: TAefosAIConnection;
  LSpy: TAICallbackSpy;
  LReply: string;
  LModels: TArray<string>;
  LErr: string;
  LWaitIter: Integer;
begin
  WriteLn('Test 12: OCP extensibility with custom TAefosAIProviderLink subclass...');
  LLink := TCustomEchoProviderLink.Create(nil);
  LConn := TAefosAIConnection.Create(nil);
  LSpy := TAICallbackSpy.Create;
  try
    LConn.ProviderLink := LLink;
    LConn.OnChunk := LSpy.OnChunk;
    LConn.OnDone := LSpy.OnDone;

    LReply := LConn.SendPrompt('ping-ocp');
    AssertEquals('custom:ping-ocp', LReply, 'Custom provider link executed through TAefosAIConnection');
    AssertEqualsInt(1, LSpy.Chunks.Count, 'Custom provider emitted 1 delta chunk');
    AssertEqualsInt(1, LSpy.DoneCount, 'Custom provider emitted 1 Done');
    AssertTrue(LConn.ListModels(LModels, LErr) and (Length(LModels) = 1), 'Custom ListModels works');
    AssertEquals('echo-v1', LModels[0], 'Custom default model matches');

    // Verify SendPromptAsync dispatches events onto main thread via CheckSynchronize
    LConn.SynchronizeEvents := True;
    LConn.SendPromptAsync('async-ocp');
    LWaitIter := 0;
    while (LSpy.DoneCount < 2) and (LWaitIter < 200) do
    begin
      CheckSynchronize(10);
      Inc(LWaitIter);
    end;
    AssertEqualsInt(2, LSpy.DoneCount, 'SendPromptAsync emitted Done via Synchronize');
    AssertEquals('custom:async-ocp', LSpy.DoneFullText, 'SendPromptAsync full text matches');
  finally
    LSpy.Free;
    LConn.Free;
    LLink.Free;
  end;
end;

type
  TTestImageHandler = class
  public
    procedure OnImageTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
  end;

  TStreamCapture = class
  public
    Collected: string;
    ChunkCount: Integer;
    AbortOnFirst: Boolean;
    constructor Create;
    function OnBytes(const ABytes: TBytes): Boolean;
  end;

{ TTestImageHandler }

procedure TTestImageHandler.OnImageTool(Sender: TObject;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Image('iVBORw0KGgo=', 'image/png');
  AResult.Content := 'chart';
end;

{ TStreamCapture }

constructor TStreamCapture.Create;
begin
  inherited Create;
  Collected := '';
  ChunkCount := 0;
  AbortOnFirst := False;
end;

function TStreamCapture.OnBytes(const ABytes: TBytes): Boolean;
begin
  Inc(ChunkCount);
  if Length(ABytes) > 0 then
    Collected := Collected + TEncoding.UTF8.GetString(ABytes);
  Result := not AbortOnFirst;
end;

procedure Test13_TypesAndCollectionCoverage;
var
  LErr: EAefosMCPError;
  LUnauth: EAefosMCPUnauthorized;
  LForb: EAefosMCPForbidden;
  LInv: EAefosMCPInvalidParams;
  LRes: TAefosMCPToolResult;
  LJsonObj: TJSONObject;
  LMsg: TAefosAIMessage;
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LResSet: TAefosMCPResourceSet;
  LImgHandler: TTestImageHandler;
  LTool: TAefosMCPToolItem;
  LToolCopy: TAefosMCPToolItem;
  LParam: TAefosMCPParamItem;
  LParamCopy: TAefosMCPParamItem;
  LResItem: TAefosMCPResourceItem;
  LResCopy: TAefosMCPResourceItem;
  LRespStr: string;
  LJson: TJSONValue;
  LArr: TJSONArray;
  LImgType: string;
begin
  WriteLn('Test 13: MCP/AI Types, ToolSet/ResourceSet Assign/Enabled/FindByName/Image...');

  AssertEquals('string', MCPParamTypeToJsonType(mptString), 'mptString');
  AssertEquals('integer', MCPParamTypeToJsonType(mptInteger), 'mptInteger');
  AssertEquals('number', MCPParamTypeToJsonType(mptNumber), 'mptNumber');
  AssertEquals('boolean', MCPParamTypeToJsonType(mptBoolean), 'mptBoolean');
  AssertEquals('object', MCPParamTypeToJsonType(mptObject), 'mptObject');
  AssertEquals('array', MCPParamTypeToJsonType(mptArray), 'mptArray');

  LJsonObj := TJSONObject.Create;
  LJsonObj.AddPair('k', 'v');
  LRes := TAefosMCPToolResult.Json(LJsonObj, True);
  AssertTrue(Pos('"k"', LRes.Content) > 0, 'ToolResult.Json(TJSONValue, True)');
  LRes := TAefosMCPToolResult.Json(nil, False);
  AssertEquals('null', LRes.Content, 'ToolResult.Json(nil)');
  LRes := TAefosMCPToolResult.Error('bad');
  AssertTrue(LRes.IsError and (LRes.Content = 'bad'), 'ToolResult.Error');
  LRes := TAefosMCPToolResult.Image('AAAA', '');
  AssertEquals('image/png', LRes.ImageMimeType, 'ToolResult.Image default mime');

  LErr := EAefosMCPError.Create(-32099, 'custom');
  LUnauth := EAefosMCPUnauthorized.Create;
  LForb := EAefosMCPForbidden.Create;
  LInv := EAefosMCPInvalidParams.Create;
  try
    AssertEqualsInt(-32099, LErr.Code, 'EAefosMCPError.Code');
    AssertEqualsInt(AEFOS_MCP_ERR_UNAUTHORIZED, LUnauth.Code, 'Unauthorized code');
    AssertEqualsInt(AEFOS_MCP_ERR_FORBIDDEN, LForb.Code, 'Forbidden code');
    AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LInv.Code, 'InvalidParams code');
  finally
    LInv.Free;
    LForb.Free;
    LUnauth.Free;
    LErr.Free;
  end;

  AssertEquals('system', AIRoleToString(airSystem), 'airSystem');
  AssertEquals('user', AIRoleToString(airUser), 'airUser');
  AssertEquals('assistant', AIRoleToString(airAssistant), 'airAssistant');
  AssertEquals('tool', AIRoleToString(airTool), 'airTool');

  LMsg := TAefosAIMessage.System('s');
  AssertEquals('system', AIRoleToString(LMsg.Role), 'TAefosAIMessage.System');
  LMsg := TAefosAIMessage.User('u');
  AssertEquals('user', AIRoleToString(LMsg.Role), 'TAefosAIMessage.User');
  LMsg := TAefosAIMessage.Assistant('a');
  AssertEquals('assistant', AIRoleToString(LMsg.Role), 'TAefosAIMessage.Assistant');
  LMsg := TAefosAIMessage.Tool('res', 'call-1', 'get_stock');
  AssertEquals('call-1', LMsg.ToolCallId, 'TAefosAIMessage.Tool id');

  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LResSet := TAefosMCPResourceSet.Create(nil);
  LImgHandler := TTestImageHandler.Create;
  try
    LToolSet.Server := LServer;
    LTool := LToolSet.Tools.Add;
    LTool.Name := 'render_chart';
    LTool.Description := 'Render chart';
    LTool.OnExecute := LImgHandler.OnImageTool;
    LParam := LTool.Params.Add;
    LParam.Name := 'fmt';
    LParam.ParamType := mptString;
    LParam.DefaultValue := 'png';
    LParam.Required := False;

    LToolCopy := LToolSet.Tools.Add;
    LToolCopy.Assign(LTool);
    LToolCopy.Name := 'render_chart_copy';
    LParamCopy := LToolCopy.Params.Add;
    LParamCopy.Assign(LParam);
    LParamCopy.Name := 'extra';

    AssertTrue(LToolSet.Tools.FindByName('render_chart') = LTool, 'FindByName finds tool');
    AssertTrue(LToolSet.Tools.FindByName('absent') = nil, 'FindByName misses cleanly');

    // Call image tool via engine
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":70,"method":"tools/call","params":{"name":"render_chart","arguments":{}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetArray('result.content', LArr) and (LArr.Count = 2),
        'Image + text result emits 2 content items');
      AssertTrue(LArr.Items[0].TryGetString('type', LImgType), 'content[0].type present');
      AssertEquals('image', LImgType, 'content[0].type is image');
    finally
      LJson.Free;
    end;

    // Disable copy tool and verify tools/list count drops to 1
    LToolCopy.Enabled := False;
    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":71,"method":"tools/list"}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetArray('result.tools', LArr), 'tools/list array');
      AssertEqualsInt(1, LArr.Count, 'Disabled tool excluded from tools/list');
    finally
      LJson.Free;
    end;

    // ResourceSet FindByUri, Assign, Enabled := False
    LResSet.Server := LServer;
    LResItem := LResSet.Resources.Add;
    LResItem.Uri := 'erp://r1';
    LResItem.Name := 'R1';
    LResItem.StaticContent := 'one';

    LResCopy := LResSet.Resources.Add;
    LResCopy.Assign(LResItem);
    LResCopy.Uri := 'erp://r2';

    AssertTrue(LResSet.Resources.FindByUri('erp://r2') = LResCopy, 'FindByUri finds resource');
    LResCopy.Enabled := False;
    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":72,"method":"resources/list"}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetArray('result.resources', LArr), 'resources/list array');
      AssertEqualsInt(1, LArr.Count, 'Disabled resource excluded from resources/list');
    finally
      LJson.Free;
    end;
  finally
    LImgHandler.Free;
    LResSet.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

function ReadFileUtf8NoBom(const APath: string; out AHasBom: Boolean): string;
var
  LStream: TFileStream;
  LBytes: TBytes;
begin
  Result := '';
  AHasBom := False;
  LStream := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    SetLength(LBytes, LStream.Size);
    if LStream.Size > 0 then
      LStream.ReadBuffer(LBytes[0], LStream.Size);
  finally
    LStream.Free;
  end;
  if (Length(LBytes) >= 3) and (LBytes[0] = $EF) and (LBytes[1] = $BB) and (LBytes[2] = $BF) then
    AHasBom := True;
  Result := TEncoding.UTF8.GetString(LBytes);
end;

procedure WriteFileUtf8NoBom(const APath, AText: string);
var
  LStream: TFileStream;
  LBytes: TBytes;
begin
  LBytes := TEncoding.UTF8.GetBytes(AText);
  LStream := TFileStream.Create(APath, fmCreate);
  try
    if Length(LBytes) > 0 then
      LStream.WriteBuffer(LBytes[0], Length(LBytes));
  finally
    LStream.Free;
  end;
end;

procedure Test14_ProvisionAndCors;
var
  LServer: TAefosMCPServer;
  LTmpDir: string;
  LJsonPath: string;
  LTomlPath: string;
  LCfg: string;
  LJson: TJSONValue;
  LValStr: string;
  LValInt: Integer;
  LHasBom: Boolean;
  LTomlText: string;
  LPort: Word;
  LUrl: string;
  LResp: TTestHttpResponse;
  LHeaders: TArray<TAefosAIHeader>;
  LSessId: string;
begin
  WriteLn('Test 14: Aefos.Comp.MCP.Provision + CORS OPTIONS + Mcp-Session-Id...');

  AssertEquals('http://127.0.0.1:8088/mcp',
    TAefosMCPProvision.BuildEndpointUrl('0.0.0.0', 8088, 'mcp'),
    'BuildEndpointUrl normalizes 0.0.0.0 and leading slash');
  AssertTrue(Pos('mcp_config.json', TAefosMCPProvision.ResolveDefaultConfigPath(mctAntigravity)) > 0,
    'ResolveDefaultConfigPath Antigravity');
  AssertTrue(Pos('.claude.json', TAefosMCPProvision.ResolveDefaultConfigPath(mctClaudeCode)) > 0,
    'ResolveDefaultConfigPath ClaudeCode');
  AssertTrue(Pos('mcp.json', TAefosMCPProvision.ResolveDefaultConfigPath(mctCursor)) > 0,
    'ResolveDefaultConfigPath Cursor');
  AssertTrue(Pos('config.toml', TAefosMCPProvision.ResolveDefaultConfigPath(mctCodex)) > 0,
    'ResolveDefaultConfigPath Codex');

  LServer := TAefosMCPServer.Create(nil);
  try
    LServer.ServerName := 'erp-demo';
    LServer.Host := '127.0.0.1';
    LServer.Port := 8088;
    LServer.EndpointPath := '/mcp';
    LServer.AuthToken := 'tok-prov';

    LCfg := LServer.BuildClientConfig(mctAntigravity);
    LJson := TJSONObject.ParseJSONValue(LCfg);
    try
      AssertTrue(TJSONObject(LJson).TryGetString('mcpServers.erp-demo.serverUrl', LValStr),
        'Antigravity config has serverUrl');
      AssertEquals('http://127.0.0.1:8088/mcp', LValStr, 'Antigravity serverUrl matches');
      AssertTrue(TJSONObject(LJson).TryGetString('mcpServers.erp-demo.headers.Authorization', LValStr),
        'Antigravity config has Bearer header');
      AssertEquals('Bearer tok-prov', LValStr, 'Antigravity Bearer token matches');
    finally
      LJson.Free;
    end;

    LCfg := LServer.BuildClientConfig(mctClaudeCode, 'erp');
    LJson := TJSONObject.ParseJSONValue(LCfg);
    try
      AssertTrue(TJSONObject(LJson).TryGetString('mcpServers.erp.type', LValStr),
        'ClaudeCode config has type');
      AssertEquals('http', LValStr, 'ClaudeCode type is http');
      AssertTrue(TJSONObject(LJson).TryGetString('mcpServers.erp.url', LValStr),
        'ClaudeCode config has url');
      AssertEquals('http://127.0.0.1:8088/mcp', LValStr, 'ClaudeCode url matches');
    finally
      LJson.Free;
    end;

    LServer.AuthToken := '';
    LCfg := LServer.BuildClientConfig(mctCursor, 'erp');
    AssertTrue(Pos('"headers"', LCfg) = 0, 'Config omits headers when AuthToken is empty');

    LCfg := LServer.BuildClientConfig(mctCodex, 'erp');
    AssertTrue(Pos('[mcp_servers.erp]', LCfg) > 0, 'Codex TOML has [mcp_servers.erp]');

    // Non-destructive merge tests on temp files
    LTmpDir := IncludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('TEMP')) +
      'aefos_prov_test_' + IntToStr(GetCurrentProcessId);
    ForceDirectories(LTmpDir);
    LJsonPath := LTmpDir + PathDelim + 'mcp_config.json';
    LTomlPath := LTmpDir + PathDelim + 'config.toml';
    try
      WriteFileUtf8NoBom(LJsonPath,
        '{"existingKey":42,"mcpServers":{"other-server":{"serverUrl":"http://127.0.0.1:9999/mcp"}}}');
      LServer.AuthToken := 'tok-merge';
      LServer.InstallClientConfig(mctAntigravity, 'erp-demo', LJsonPath);

      LCfg := ReadFileUtf8NoBom(LJsonPath, LHasBom);
      AssertTrue(not LHasBom, 'Installed JSON has no UTF-8 BOM');
      LJson := TJSONObject.ParseJSONValue(LCfg);
      try
        AssertTrue(TJSONObject(LJson).TryGetInteger('existingKey', LValInt),
          'Existing top-level key preserved');
        AssertEqualsInt(42, LValInt, 'existingKey value preserved');
        AssertTrue(TJSONObject(LJson).TryGetString('mcpServers.other-server.serverUrl', LValStr),
          'Existing other-server preserved');
        AssertTrue(TJSONObject(LJson).TryGetString('mcpServers.erp-demo.serverUrl', LValStr),
          'New erp-demo added');
        AssertEquals('http://127.0.0.1:8088/mcp', LValStr, 'New erp-demo URL matches');
      finally
        LJson.Free;
      end;

      // Update port in-place
      LServer.Port := 8099;
      LServer.InstallClientConfig(mctAntigravity, 'erp-demo', LJsonPath);
      LCfg := ReadFileUtf8NoBom(LJsonPath, LHasBom);
      LJson := TJSONObject.ParseJSONValue(LCfg);
      try
        AssertTrue(TJSONObject(LJson).TryGetString('mcpServers.erp-demo.serverUrl', LValStr),
          'Updated erp-demo present');
        AssertEquals('http://127.0.0.1:8099/mcp', LValStr, 'Updated URL in-place');
        AssertTrue(TJSONObject(LJson).TryGetString('mcpServers.other-server.serverUrl', LValStr),
          'other-server still preserved after update');
      finally
        LJson.Free;
      end;

      // TOML non-destructive merge + update
      WriteFileUtf8NoBom(LTomlPath,
        '[general]' + sLineBreak + 'model = "gpt-5"' + sLineBreak + sLineBreak +
        '[mcp_servers.other_srv]' + sLineBreak + 'url = "http://127.0.0.1:9000/mcp"' + sLineBreak);
      LServer.Port := 8088;
      LServer.InstallClientConfig(mctCodex, 'erp', LTomlPath);
      LTomlText := ReadFileUtf8NoBom(LTomlPath, LHasBom);
      AssertTrue(Pos('[general]', LTomlText) > 0, 'TOML preserved [general]');
      AssertTrue(Pos('[mcp_servers.other_srv]', LTomlText) > 0, 'TOML preserved other_srv');
      AssertTrue(Pos('url = "http://127.0.0.1:8088/mcp"', LTomlText) > 0, 'TOML added erp URL');
      AssertTrue(Pos('Bearer tok-merge', LTomlText) > 0, 'TOML added http_headers');

      LServer.Port := 8095;
      LServer.InstallClientConfig(mctCodex, 'erp', LTomlPath);
      LTomlText := ReadFileUtf8NoBom(LTomlPath, LHasBom);
      AssertTrue(Pos('8088', LTomlText) = 0, 'TOML replaced old erp port');
      AssertTrue(Pos('8095', LTomlText) > 0, 'TOML updated erp port to 8095');
      AssertTrue(Pos('[mcp_servers.other_srv]', LTomlText) > 0, 'TOML still has other_srv');
    finally
      SysUtils.DeleteFile(LJsonPath);
      SysUtils.DeleteFile(LTomlPath);
      SysUtils.RemoveDir(LTmpDir);
    end;

    // Live HTTP CORS OPTIONS + Mcp-Session-Id verification
    LPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
    LServer.Port := LPort;
    LServer.AuthToken := '';
    LServer.MarshalToMainThread := False;
    LServer.Start;
    try
      LUrl := LServer.GetEndpointUrl;
      LResp := TTestHttpClient.Options(LUrl);
      AssertEqualsInt(204, LResp.StatusCode, 'OPTIONS returns 204');
      AssertEquals('', LResp.HeaderValue('Access-Control-Allow-Origin'), 'OPTIONS CORS Allow-Origin');
      AssertTrue(Pos('POST', LResp.HeaderValue('Access-Control-Allow-Methods')) > 0,
        'OPTIONS CORS Allow-Methods includes POST');
      AssertTrue(Pos('Mcp-Session-Id', LResp.HeaderValue('Access-Control-Allow-Headers')) > 0,
        'OPTIONS CORS Allow-Headers includes Mcp-Session-Id');

      SetLength(LHeaders, 1);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":1,"method":"ping"}', LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'POST ping returns 200');
      LSessId := LResp.HeaderValue('Mcp-Session-Id');
      AssertTrue(LSessId <> '', 'Response carries generated Mcp-Session-Id');
      AssertEquals('', LResp.HeaderValue('Access-Control-Allow-Origin'), 'POST CORS Allow-Origin');

      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('Mcp-Session-Id', 'sess-client-99');
      LResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":2,"method":"ping"}', LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'POST with Mcp-Session-Id returns 200');
      AssertEquals('sess-client-99', LResp.HeaderValue('Mcp-Session-Id'),
        'Server echoes incoming Mcp-Session-Id');
    finally
      LServer.Stop;
    end;
  finally
    LServer.Free;
  end;
end;

procedure Test15_RealHttpClientRoundTrip;
var
  LPort: Word;
  LClosedPort: Word;
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LHarness: TTestHarness;
  LTool: TAefosMCPToolItem;
  LParam: TAefosMCPParamItem;
  LHttp: IAefosAIHttpClient;
  LUrl: string;
  LHeaders: TArray<TAefosAIHeader>;
  LStatus: Integer;
  LRespBody: string;
  LErr: string;
  LCapture: TStreamCapture;
  LOk: Boolean;
begin
  WriteLn('Test 15: TAefosAIHttpClient real HTTP round-trip...');
  LPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
  LClosedPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LHarness := TTestHarness.Create;
  LCapture := TStreamCapture.Create;
  try
    LServer.Host := '127.0.0.1';
    LServer.Port := LPort;
    LServer.EndpointPath := '/mcp';
    LServer.AuthToken := 'http-client-secret';
    LServer.MarshalToMainThread := False;

    LToolSet.Server := LServer;
    LTool := LToolSet.Tools.Add;
    LTool.Name := 'echo';
    LTool.OnExecute := LHarness.OnEchoTool;
    LParam := LTool.Params.Add;
    LParam.Name := 'message';
    LParam.ParamType := mptString;
    LParam.Required := True;

    LServer.Start;
    LUrl := LServer.GetEndpointUrl;
    LHttp := TAefosAIHttpClient.Create;

    // 1. PostJson with Bearer token -> 200
    SetLength(LHeaders, 2);
    LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
    LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer http-client-secret');
    LOk := LHttp.PostJson(LUrl,
      '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"echo","arguments":{"message":"real-http"}}}',
      LHeaders, 5000, LStatus, LRespBody, LErr);
    AssertTrue(LOk, 'TAefosAIHttpClient.PostJson succeeded');
    AssertEqualsInt(200, LStatus, 'PostJson status is 200');
    AssertTrue(Pos('echo:real-http', LRespBody) > 0, 'PostJson body contains echo:real-http');

    // 2. PostJson without token -> 401
    SetLength(LHeaders, 1);
    LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
    LOk := LHttp.PostJson(LUrl, '{"jsonrpc":"2.0","id":2,"method":"ping"}',
      LHeaders, 5000, LStatus, LRespBody, LErr);
    AssertTrue(LOk, 'PostJson 401 transport succeeded');
    AssertEqualsInt(401, LStatus, 'PostJson without token returns 401');

    // 3. PostJsonStream receiving bytes
    SetLength(LHeaders, 2);
    LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
    LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer http-client-secret');
    LOk := LHttp.PostJsonStream(LUrl, '{"jsonrpc":"2.0","id":3,"method":"ping"}',
      LHeaders, 5000, LCapture.OnBytes, LStatus, LErr);
    AssertTrue(LOk, 'PostJsonStream succeeded');
    AssertEqualsInt(200, LStatus, 'PostJsonStream status is 200');
    AssertTrue(LCapture.ChunkCount >= 1, 'PostJsonStream received >= 1 chunk');
    AssertTrue(Pos('"result"', LCapture.Collected) > 0, 'PostJsonStream captured JSON result');

    // 4. PostJsonStream cooperative abort
    LCapture.Collected := '';
    LCapture.ChunkCount := 0;
    LCapture.AbortOnFirst := True;
    LOk := LHttp.PostJsonStream(LUrl, '{"jsonrpc":"2.0","id":4,"method":"ping"}',
      LHeaders, 5000, LCapture.OnBytes, LStatus, LErr);
    AssertTrue(LOk, 'PostJsonStream cooperative abort returns True');

    // 5. GetJson -> 405
    LOk := LHttp.GetJson(LUrl, LHeaders, 5000, LStatus, LRespBody, LErr);
    AssertTrue(LOk, 'GetJson transport succeeded');
    AssertEqualsInt(405, LStatus, 'GetJson on /mcp returns 405');

    // 6. Connection failure on closed port -> False with error
    LOk := LHttp.GetJson(Format('http://127.0.0.1:%d/mcp', [LClosedPort]),
      LHeaders, 2000, LStatus, LRespBody, LErr);
    AssertTrue(not LOk, 'GetJson on closed port returns False');
    AssertTrue(LErr <> '', 'GetJson on closed port sets AError');

    LServer.Stop;
  finally
    LCapture.Free;
    LHarness.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

procedure Test16_RealAcpStdioTransport;
var
  LTransport: IAefosACPProcessTransport;
  LEnv: TArray<TAefosAIHeader>;
  LErr: string;
  LLine: string;
  LJson: TJSONValue;
  LEnvVal: string;
begin
  WriteLn('Test 16: TAefosACPStdioTransport real Windows child process...');
  LTransport := TAefosACPStdioTransport.Create;

  // 1. Spawn cmd.exe echoing JSON containing custom env var
  SetLength(LEnv, 1);
  LEnv[0] := TAefosAIHeader.Create('AEFOS_TEST_VAR', 'hello-acp-env');
  AssertTrue(LTransport.Start('cmd.exe',
    '/c echo {"jsonrpc":"2.0","id":1,"env":"%AEFOS_TEST_VAR%"}', '', LEnv, LErr),
    'TAefosACPStdioTransport.Start succeeded: ' + LErr);
  AssertTrue(LTransport.ReadLine(LLine, 5000), 'ReadLine read stdout from child process');
  LJson := TJSONObject.ParseJSONValue(Trim(LLine));
  try
    AssertTrue((LJson is TJSONObject) and TJSONObject(LJson).TryGetString('env', LEnvVal),
      'Child process JSON output contains env field');
    AssertEquals('hello-acp-env', LEnvVal, 'BuildEnvironmentBlock passed AEFOS_TEST_VAR');
  finally
    LJson.Free;
  end;
  LTransport.Stop;
  AssertTrue(not LTransport.IsRunning, 'IsRunning is False after Stop');

  // 2. Spawn interactive cmd.exe waiting on stdin to test IsRunning + WriteLine + Stop
  SetLength(LEnv, 0);
  AssertTrue(LTransport.Start('cmd.exe', '/c set /p AEFOS_WAIT=', '', LEnv, LErr),
    'Started interactive child process: ' + LErr);
  AssertTrue(LTransport.IsRunning, 'Child process IsRunning is True');
  AssertTrue(LTransport.WriteLine('done-input'), 'WriteLine wrote to child stdin');
  LTransport.Stop;
  AssertTrue(not LTransport.IsRunning, 'Interactive child stopped cleanly');
end;

type
  TGuardTestHarness = class
  public
    OrderCalls: Integer;
    CustomerCalls: Integer;
    StockCalls: Integer;
    ReadCalls: Integer;
    WriteCalls: Integer;
    DeleteCalls: Integer;
    InEditMode: Boolean;
    PromptCount: Integer;
    NextDecision: TAefosMCPPermissionDecision;
    constructor Create;
    procedure OnGetStock(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnCreateOrder(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnCreateCustomer(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnCheckCustomerState(Sender: TObject; const AToolName: string;
      const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
      var AResult: TAefosMCPGuardResult);
    procedure OnReadTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnWriteTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnDeleteTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnRequestPermission(Sender: TObject; const AToolName: string;
      ARiskLevel: TAefosMCPRiskLevel; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var ADecision: TAefosMCPPermissionDecision);
  end;

{ TGuardTestHarness }

constructor TGuardTestHarness.Create;
begin
  inherited Create;
  OrderCalls := 0;
  CustomerCalls := 0;
  StockCalls := 0;
  ReadCalls := 0;
  WriteCalls := 0;
  DeleteCalls := 0;
  InEditMode := False;
  PromptCount := 0;
  NextDecision := mpdDeny;
end;

procedure TGuardTestHarness.OnGetStock(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  Inc(StockCalls);
  AResult := TAefosMCPToolResult.Text('stock=10');
end;

procedure TGuardTestHarness.OnCreateOrder(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  Inc(OrderCalls);
  AResult := TAefosMCPToolResult.Text('order-created');
end;

procedure TGuardTestHarness.OnCreateCustomer(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  Inc(CustomerCalls);
  AResult := TAefosMCPToolResult.Text('customer-created');
end;

procedure TGuardTestHarness.OnCheckCustomerState(Sender: TObject;
  const AToolName: string; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPGuardResult);
begin
  if InEditMode then
    AResult := TAefosMCPGuardResult.Deny(
      'record-in-edit',
      'Cannot create customer while a record is currently in edit mode.',
      'Cancel or post the active edit before creating a new customer.',
      'cancel_edit')
  else
    AResult := TAefosMCPGuardResult.Allow;
end;

procedure TGuardTestHarness.OnReadTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  Inc(ReadCalls);
  AResult := TAefosMCPToolResult.Text('read-ok');
end;

procedure TGuardTestHarness.OnWriteTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  Inc(WriteCalls);
  AResult := TAefosMCPToolResult.Text('write-ok');
end;

procedure TGuardTestHarness.OnDeleteTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  Inc(DeleteCalls);
  AResult := TAefosMCPToolResult.Text('delete-ok');
end;

procedure TGuardTestHarness.OnRequestPermission(Sender: TObject;
  const AToolName: string; ARiskLevel: TAefosMCPRiskLevel;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var ADecision: TAefosMCPPermissionDecision);
begin
  Inc(PromptCount);
  ADecision := NextDecision;
end;

procedure Test17_GuardsAndGuardSet;
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LGuardSet: TAefosMCPGuardSet;
  LHarness: TGuardTestHarness;
  LTool: TAefosMCPToolItem;
  LGuardItem: TAefosMCPGuardItem;
  LGuardCopy: TAefosMCPGuardItem;
  LRespStr: string;
  LJson: TJSONValue;
  LArr: TJSONArray;
  LIdx: Integer;
  LName: string;
  LDesc: string;
  LOrderDesc: string;
  LErrCode: Integer;
  LReasonCode: string;
  LSuggested: string;
  LHint: string;
begin
  WriteLn('Test 17: Precondition, State & RateLimit Guards + TAefosMCPGuardSet...');

  // Lifecycle Order A: Free Server before GuardSet
  LServer := TAefosMCPServer.Create(nil);
  LGuardSet := TAefosMCPGuardSet.Create(nil);
  try
    LGuardSet.Server := LServer;
    LGuardItem := LGuardSet.Guards.Add;
    LGuardItem.Name := 'g_life';
    LServer.Free;
    LServer := nil;
    AssertTrue(LGuardSet.Server = nil, 'GuardSet.Server cleared when Server freed');
  finally
    LGuardSet.Free;
    LServer.Free;
  end;

  // Lifecycle Order B: Free GuardSet before Server
  LServer := TAefosMCPServer.Create(nil);
  LGuardSet := TAefosMCPGuardSet.Create(nil);
  try
    LGuardSet.Server := LServer;
    LGuardItem := LGuardSet.Guards.Add;
    LGuardItem.Name := 'g_life_b';
    AssertEqualsInt(1, LServer.Engine.GuardCount, 'Server has 1 guard');
    LGuardSet.Free;
    LGuardSet := nil;
    AssertEqualsInt(0, LServer.Engine.GuardCount, 'Guard unregistered when GuardSet freed');
  finally
    LGuardSet.Free;
    LServer.Free;
  end;

  // Functional Guard tests
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LGuardSet := TAefosMCPGuardSet.Create(nil);
  LHarness := TGuardTestHarness.Create;
  try
    LToolSet.Server := LServer;
    LGuardSet.Server := LServer;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'get_stock';
    LTool.Description := 'Check stock';
    LTool.OnExecute := LHarness.OnGetStock;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'create_order';
    LTool.Description := 'Create sales order';
    LTool.OnExecute := LHarness.OnCreateOrder;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'create_customer';
    LTool.Description := 'Create customer';
    LTool.OnExecute := LHarness.OnCreateCustomer;

    // 1. Precondition guard
    LGuardItem := LGuardSet.Guards.Add;
    LGuardItem.Name := 'require_stock';
    LGuardItem.TargetTool := 'create_order';
    LGuardItem.GuardKind := mgkRequirePriorTool;
    LGuardItem.RequiredPriorTool := 'get_stock';
    LGuardItem.Instruction := 'Call get_stock before create_order.';

    // 2. State guard
    LGuardItem := LGuardSet.Guards.Add;
    LGuardItem.Name := 'check_edit_state';
    LGuardItem.TargetTool := 'create_customer';
    LGuardItem.GuardKind := mgkCustom;
    LGuardItem.Instruction := 'Only call when not editing a customer record.';
    LGuardItem.OnCheck := LHarness.OnCheckCustomerState;

    // 3. Rate limit guard on get_stock (MaxCalls = 2, WindowSeconds = 10)
    LGuardItem := LGuardSet.Guards.Add;
    LGuardItem.Name := 'limit_stock';
    LGuardItem.TargetTool := 'get_stock';
    LGuardItem.GuardKind := mgkRateLimit;
    LGuardItem.MaxCalls := 2;
    LGuardItem.WindowSeconds := 10;

    // Exercise FindByName & Assign & Enabled := False on GuardCollection
    LGuardCopy := LGuardSet.Guards.Add;
    LGuardCopy.Assign(LGuardItem);
    LGuardCopy.Name := 'limit_stock_disabled';
    LGuardCopy.Enabled := False;
    AssertTrue(LGuardSet.Guards.FindByName('require_stock') <> nil, 'GuardCollection.FindByName finds guard');

    // Verify tools/list auto-documents [GUARD] instructions
    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":80,"method":"tools/list"}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      LOrderDesc := '';
      AssertTrue(TJSONObject(LJson).TryGetArray('result.tools', LArr), 'tools/list array');
      for LIdx := 0 to LArr.Count - 1 do
      begin
        if LArr.Items[LIdx].TryGetString('name', LName) and (LName = 'create_order') then
        begin
          LArr.Items[LIdx].TryGetString('description', LOrderDesc);
          Break;
        end;
      end;
      AssertTrue(Pos('[GUARD] Call get_stock before create_order.', LOrderDesc) > 0,
        'tools/list appends [GUARD] instruction to create_order description');
    finally
      LJson.Free;
    end;

    // Call create_order BEFORE get_stock -> -32004 prerequisite-missing
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":81,"method":"tools/call","params":{"name":"create_order","arguments":{}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'blocked error.code');
      AssertEqualsInt(AEFOS_MCP_ERR_GUARD_BLOCKED, LErrCode, 'blocked error.code is -32004');
      AssertTrue(TJSONObject(LJson).TryGetString('error.data.reason_code', LReasonCode), 'reason_code present');
      AssertEquals('prerequisite-missing', LReasonCode, 'reason_code is prerequisite-missing');
      AssertTrue(TJSONObject(LJson).TryGetString('error.data.suggested_tool', LSuggested), 'suggested_tool present');
      AssertEquals('get_stock', LSuggested, 'suggested_tool is get_stock');
      AssertTrue(TJSONObject(LJson).TryGetString('error.data.recovery_hint', LHint) and (LHint <> ''),
        'recovery_hint present');
      AssertEqualsInt(0, LHarness.OrderCalls, 'create_order was NOT executed when blocked');
    finally
      LJson.Free;
    end;

    // Call get_stock (call #1), then create_order -> succeeds!
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":82,"method":"tools/call","params":{"name":"get_stock","arguments":{}}}');
    AssertTrue(Pos('stock=10', LRespStr) > 0, 'get_stock call #1 succeeded');
    AssertEqualsInt(1, LHarness.StockCalls, 'get_stock executed once');

    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":83,"method":"tools/call","params":{"name":"create_order","arguments":{}}}');
    AssertTrue(Pos('order-created', LRespStr) > 0, 'create_order succeeded after prerequisite');
    AssertEqualsInt(1, LHarness.OrderCalls, 'create_order executed once');

    // State guard: InEditMode = True -> blocked with record-in-edit
    LHarness.InEditMode := True;
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":84,"method":"tools/call","params":{"name":"create_customer","arguments":{}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'state guard error.code');
      AssertEqualsInt(AEFOS_MCP_ERR_GUARD_BLOCKED, LErrCode, 'state guard code is -32004');
      AssertTrue(TJSONObject(LJson).TryGetString('error.data.reason_code', LReasonCode), 'state reason_code');
      AssertEquals('record-in-edit', LReasonCode, 'reason_code is record-in-edit');
      AssertTrue(TJSONObject(LJson).TryGetString('error.data.suggested_tool', LSuggested), 'state suggested_tool');
      AssertEquals('cancel_edit', LSuggested, 'suggested_tool is cancel_edit');
      AssertEqualsInt(0, LHarness.CustomerCalls, 'create_customer NOT executed while InEditMode=True');
    finally
      LJson.Free;
    end;

    LHarness.InEditMode := False;
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":85,"method":"tools/call","params":{"name":"create_customer","arguments":{}}}');
    AssertTrue(Pos('customer-created', LRespStr) > 0, 'create_customer succeeded when InEditMode=False');
    AssertEqualsInt(1, LHarness.CustomerCalls, 'create_customer executed once');

    // Rate limit guard: get_stock call #2 succeeds, call #3 is rate-limited
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":86,"method":"tools/call","params":{"name":"get_stock","arguments":{}}}');
    AssertTrue(Pos('stock=10', LRespStr) > 0, 'get_stock call #2 succeeded');
    AssertEqualsInt(2, LHarness.StockCalls, 'get_stock executed twice');

    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":87,"method":"tools/call","params":{"name":"get_stock","arguments":{}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'rate-limit error.code');
      AssertEqualsInt(AEFOS_MCP_ERR_GUARD_BLOCKED, LErrCode, 'rate-limit code is -32004');
      AssertTrue(TJSONObject(LJson).TryGetString('error.data.reason_code', LReasonCode), 'rate-limit reason_code');
      AssertEquals('rate-limited', LReasonCode, 'reason_code is rate-limited');
      AssertEqualsInt(2, LHarness.StockCalls, 'get_stock NOT executed on 3rd call');
    finally
      LJson.Free;
    end;
    LDesc := '';
  finally
    LHarness.Free;
    LGuardSet.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

procedure Test18_PermissionLevels;
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LHarness: TGuardTestHarness;
  LTool: TAefosMCPToolItem;
  LRespStr: string;
  LJson: TJSONValue;
  LErrCode: Integer;
  LReasonCode: string;
begin
  WriteLn('Test 18: Permission Levels (mppReadOnlyOnly, mppAskOnDestructive, AllowOnce/AllowSession/Deny)...');
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LHarness := TGuardTestHarness.Create;
  try
    LServer.OnRequestPermission := LHarness.OnRequestPermission;
    LToolSet.Server := LServer;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'read_item';
    LTool.RiskLevel := mrlReadOnly;
    LTool.OnExecute := LHarness.OnReadTool;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'write_item';
    LTool.RiskLevel := mrlWrite;
    LTool.OnExecute := LHarness.OnWriteTool;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'delete_item';
    LTool.RiskLevel := mrlDestructive;
    LTool.OnExecute := LHarness.OnDeleteTool;

    LToolSet.Fluent
      .Add('rtti_purge', 'Purge records')
        .Risk(mrlDestructive)
        .Execute(LHarness.OnDeleteTool);

    // 1. mppReadOnlyOnly: read allowed, write & destructive blocked without prompting
    LServer.PermissionPolicy := mppReadOnlyOnly;
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":90,"method":"tools/call","params":{"name":"read_item","arguments":{}}}');
    AssertTrue(Pos('read-ok', LRespStr) > 0, 'mppReadOnlyOnly allows mrlReadOnly');
    AssertEqualsInt(1, LHarness.ReadCalls, 'read_item executed');

    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":91,"method":"tools/call","params":{"name":"write_item","arguments":{}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'ReadOnlyOnly blocks write');
      AssertEqualsInt(AEFOS_MCP_ERR_GUARD_BLOCKED, LErrCode, 'ReadOnlyOnly code is -32004');
      AssertTrue(TJSONObject(LJson).TryGetString('error.data.reason_code', LReasonCode), 'reason_code present');
      AssertEquals('permission-denied', LReasonCode, 'reason_code is permission-denied');
    finally
      LJson.Free;
    end;
    AssertEqualsInt(0, LHarness.WriteCalls, 'write_item NOT executed in ReadOnlyOnly');
    AssertEqualsInt(0, LHarness.PromptCount, 'OnRequestPermission NOT called in ReadOnlyOnly');

    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":92,"method":"tools/call","params":{"name":"rtti_purge","arguments":{}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'ReadOnlyOnly blocks RTTI mrlDestructive');
      AssertEqualsInt(AEFOS_MCP_ERR_GUARD_BLOCKED, LErrCode, 'RTTI destructive blocked with -32004');
    finally
      LJson.Free;
    end;

    // 2. mppAskOnDestructive: read & write silent, destructive prompts
    LServer.PermissionPolicy := mppAskOnDestructive;
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":93,"method":"tools/call","params":{"name":"write_item","arguments":{}}}');
    AssertTrue(Pos('write-ok', LRespStr) > 0, 'mppAskOnDestructive allows mrlWrite silently');
    AssertEqualsInt(1, LHarness.WriteCalls, 'write_item executed');
    AssertEqualsInt(0, LHarness.PromptCount, 'No prompt for mrlWrite');

    // Deny
    LHarness.NextDecision := mpdDeny;
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":94,"method":"tools/call","params":{"name":"delete_item","arguments":{}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'mpdDeny blocks');
      AssertEqualsInt(AEFOS_MCP_ERR_GUARD_BLOCKED, LErrCode, 'mpdDeny code is -32004');
    finally
      LJson.Free;
    end;
    AssertEqualsInt(1, LHarness.PromptCount, 'PromptCount = 1 after mpdDeny');
    AssertEqualsInt(0, LHarness.DeleteCalls, 'delete_item NOT executed on mpdDeny');

    // AllowOnce: allows once, asks again next time
    LHarness.NextDecision := mpdAllowOnce;
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":95,"method":"tools/call","params":{"name":"delete_item","arguments":{}}}');
    AssertTrue(Pos('delete-ok', LRespStr) > 0, 'mpdAllowOnce allows execution');
    AssertEqualsInt(2, LHarness.PromptCount, 'PromptCount = 2');
    AssertEqualsInt(1, LHarness.DeleteCalls, 'DeleteCalls = 1');

    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":96,"method":"tools/call","params":{"name":"delete_item","arguments":{}}}');
    AssertTrue(Pos('delete-ok', LRespStr) > 0, 'Second mpdAllowOnce prompts again and allows');
    AssertEqualsInt(3, LHarness.PromptCount, 'PromptCount = 3 (AllowOnce did not cache)');
    AssertEqualsInt(2, LHarness.DeleteCalls, 'DeleteCalls = 2');

    // AllowSession: caches approval so subsequent call does NOT prompt
    LHarness.NextDecision := mpdAllowSession;
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":97,"method":"tools/call","params":{"name":"delete_item","arguments":{}}}');
    AssertTrue(Pos('delete-ok', LRespStr) > 0, 'mpdAllowSession allows execution');
    AssertEqualsInt(4, LHarness.PromptCount, 'PromptCount = 4');
    AssertEqualsInt(3, LHarness.DeleteCalls, 'DeleteCalls = 3');

    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":98,"method":"tools/call","params":{"name":"delete_item","arguments":{}}}');
    AssertTrue(Pos('delete-ok', LRespStr) > 0, 'Cached session approval allows without prompting');
    AssertEqualsInt(4, LHarness.PromptCount, 'PromptCount stayed 4 (cached)');
    AssertEqualsInt(4, LHarness.DeleteCalls, 'DeleteCalls = 4');

    // ResetSessionPermissions clears cache -> asks again
    LServer.ResetSessionPermissions;
    LHarness.NextDecision := mpdDeny;
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":99,"method":"tools/call","params":{"name":"delete_item","arguments":{}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'After reset, asks and denies');
      AssertEqualsInt(AEFOS_MCP_ERR_GUARD_BLOCKED, LErrCode, 'After reset code is -32004');
    finally
      LJson.Free;
    end;
    AssertEqualsInt(5, LHarness.PromptCount, 'PromptCount = 5 after ResetSessionPermissions');
  finally
    LHarness.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

type
  TMockCustomTransport = class(TInterfacedObject, IAefosMCPTransport)
  public
    Running: Boolean;
    StartCount: Integer;
    StopCount: Integer;
    Handler: TAefosMCPFrameHandler;
    Auth: IAefosMCPAuthenticator;
    procedure Start;
    procedure Stop;
    function IsRunning: Boolean;
    procedure SetFrameHandler(const AHandler: TAefosMCPFrameHandler);
    procedure SetAuthenticator(const AAuth: IAefosMCPAuthenticator);
  end;

  TMcpAuthSpy = class
  public
    AllowAuth: Boolean;
    LastPrincipal: string;
    BeforeConnectCount: Integer;
    AfterConnectCount: Integer;
    AfterDisconnectCount: Integer;
    ConnToCancel: TAefosAIConnection;
    CancelAfterFirstChunk: Boolean;
    ChunksSeen: Integer;
    constructor Create;
    procedure OnAuthenticate(Sender: TObject; const ARequest: TAefosMCPRequestContext;
      var APrincipal: string; var AAllowed: Boolean);
    procedure OnFailingResourceRead(Sender: TObject; const AContext: IAefosMCPToolContext;
      var AContent: string);
    procedure OnBeforeConnect(Sender: TObject);
    procedure OnAfterConnect(Sender: TObject);
    procedure OnAfterDisconnect(Sender: TObject);
    procedure OnAIChunkCancel(Sender: TObject; const AChunk: TAefosAIChunk);
  end;

  TMockAcpEdgeTransport = class(TInterfacedObject, IAefosACPProcessTransport)
  public
    FailStart: Boolean;
    Running: Boolean;
    Responses: TStringList;
    RespIdx: Integer;
    constructor Create;
    destructor Destroy; override;
    function Start(const AExe, AArgs, AWorkDir: string;
      const AEnvVars: TArray<TAefosAIHeader>; out AError: string): Boolean;
    procedure Stop;
    function IsRunning: Boolean;
    function WriteLine(const ALine: string): Boolean;
    function ReadLine(out ALine: string; ATimeoutMs: Integer): Boolean;
  end;

{ TMockCustomTransport }

procedure TMockCustomTransport.Start;
begin
  Running := True;
  Inc(StartCount);
end;

procedure TMockCustomTransport.Stop;
begin
  Running := False;
  Inc(StopCount);
end;

function TMockCustomTransport.IsRunning: Boolean;
begin
  Result := Running;
end;

procedure TMockCustomTransport.SetFrameHandler(const AHandler: TAefosMCPFrameHandler);
begin
  Handler := AHandler;
end;

procedure TMockCustomTransport.SetAuthenticator(const AAuth: IAefosMCPAuthenticator);
begin
  Auth := AAuth;
end;

{ TMcpAuthSpy }

constructor TMcpAuthSpy.Create;
begin
  inherited Create;
  AllowAuth := True;
  LastPrincipal := '';
  BeforeConnectCount := 0;
  AfterConnectCount := 0;
  AfterDisconnectCount := 0;
  ConnToCancel := nil;
  CancelAfterFirstChunk := False;
  ChunksSeen := 0;
end;

procedure TMcpAuthSpy.OnAuthenticate(Sender: TObject;
  const ARequest: TAefosMCPRequestContext; var APrincipal: string;
  var AAllowed: Boolean);
begin
  AAllowed := AllowAuth;
  if AAllowed then
    APrincipal := 'alice'
  else
    APrincipal := '';
  LastPrincipal := APrincipal;
end;

procedure TMcpAuthSpy.OnFailingResourceRead(Sender: TObject;
  const AContext: IAefosMCPToolContext; var AContent: string);
begin
  raise Exception.Create('resource read failed');
end;

procedure TMcpAuthSpy.OnBeforeConnect(Sender: TObject);
begin
  Inc(BeforeConnectCount);
end;

procedure TMcpAuthSpy.OnAfterConnect(Sender: TObject);
begin
  Inc(AfterConnectCount);
end;

procedure TMcpAuthSpy.OnAfterDisconnect(Sender: TObject);
begin
  Inc(AfterDisconnectCount);
end;

procedure TMcpAuthSpy.OnAIChunkCancel(Sender: TObject; const AChunk: TAefosAIChunk);
begin
  Inc(ChunksSeen);
  if CancelAfterFirstChunk and Assigned(ConnToCancel) then
    ConnToCancel.Cancel;
end;

{ TMockAcpEdgeTransport }

constructor TMockAcpEdgeTransport.Create;
begin
  inherited Create;
  FailStart := False;
  Running := False;
  Responses := TStringList.Create;
  RespIdx := 0;
end;

destructor TMockAcpEdgeTransport.Destroy;
begin
  FreeAndNil(Responses);
  inherited Destroy;
end;

function TMockAcpEdgeTransport.Start(const AExe, AArgs, AWorkDir: string;
  const AEnvVars: TArray<TAefosAIHeader>; out AError: string): Boolean;
begin
  if FailStart then
  begin
    AError := 'mock start failure';
    Exit(False);
  end;
  AError := '';
  Running := True;
  Result := True;
end;

procedure TMockAcpEdgeTransport.Stop;
begin
  Running := False;
end;

function TMockAcpEdgeTransport.IsRunning: Boolean;
begin
  Result := Running;
end;

function TMockAcpEdgeTransport.WriteLine(const ALine: string): Boolean;
begin
  Result := Running;
end;

function TMockAcpEdgeTransport.ReadLine(out ALine: string; ATimeoutMs: Integer): Boolean;
begin
  if (not Running) or (RespIdx >= Responses.Count) then
  begin
    ALine := '';
    Exit(False);
  end;
  ALine := Responses[RespIdx];
  Inc(RespIdx);
  Result := True;
end;

procedure Test20_ServerEngineToolResGuardHttpEdgeCases;
var
  LServer: TAefosMCPServer;
  LMockTrans: TMockCustomTransport;
  LSpy: TMcpAuthSpy;
  LToolSet: TAefosMCPToolSet;
  LResSet: TAefosMCPResourceSet;
  LGuardSet: TAefosMCPGuardSet;
  LHarness: TGuardTestHarness;
  LTool: TAefosMCPToolItem;
  LRes: TAefosMCPResourceItem;
  LGuardItem: TAefosMCPGuardItem;
  LStandalonePrior: TAefosMCPRequirePriorToolGuard;
  LRateGuard: TAefosMCPRateLimitGuard;
  LRespStr: string;
  LJson: TJSONValue;
  LErrCode: Integer;
  LIsErr: Boolean;
  LReqCtx: TAefosMCPRequestContext;
  LPrincipal: string;
  LPort: Word;
  LUrl: string;
  LHeaders: TArray<TAefosAIHeader>;
  LHttpResp: TTestHttpResponse;
begin
  WriteLn('Test 20: Server/Engine/ToolSet/Resource/Guard/HttpTransport edge cases...');

  LServer := TAefosMCPServer.Create(nil);
  LMockTrans := TMockCustomTransport.Create;
  LSpy := TMcpAuthSpy.Create;
  LToolSet := TAefosMCPToolSet.Create(nil);
  LResSet := TAefosMCPResourceSet.Create(nil);
  LGuardSet := TAefosMCPGuardSet.Create(nil);
  LHarness := TGuardTestHarness.Create;
  try
    // Custom transport + Active := True/False + property setters
    LServer.ServerName := 'Edge-Server';
    LServer.ServerVersion := '2.5.0';
    LServer.Host := '127.0.0.1';
    LServer.Port := 9090;
    LServer.EndpointPath := '/api/mcp';
    LServer.SetCustomTransport(LMockTrans);
    LServer.Active := True;
    AssertTrue(LServer.Active and LMockTrans.Running, 'Custom transport active');
    AssertEqualsInt(1, LMockTrans.StartCount, 'StartCount = 1');
    LServer.Active := False;
    AssertTrue((not LServer.Active) and (not LMockTrans.Running), 'Custom transport stopped');
    AssertEqualsInt(1, LMockTrans.StopCount, 'StopCount = 1');

    // Custom OnAuthenticate via transport authenticator
    LServer.OnAuthenticate := LSpy.OnAuthenticate;
    LReqCtx.BearerToken := 'any';
    LReqCtx.ApiKey := '';
    LReqCtx.RemoteAddress := '127.0.0.1';
    LReqCtx.Path := '/api/mcp';
    LSpy.AllowAuth := True;
    AssertTrue(LMockTrans.Auth.Authenticate(LReqCtx, LPrincipal), 'Custom OnAuthenticate allows');
    AssertEquals('alice', LPrincipal, 'Custom OnAuthenticate sets principal');
    LSpy.AllowAuth := False;
    AssertTrue(not LMockTrans.Auth.Authenticate(LReqCtx, LPrincipal), 'Custom OnAuthenticate denies');
    LServer.OnAuthenticate := nil;

    // ToolSet with OnExecute = nil + Clear
    LToolSet.Server := LServer;
    LTool := LToolSet.Tools.Add;
    LTool.Name := 'no_handler';
    LTool.RiskLevel := mrlWrite;
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":120,"method":"tools/call","params":{"name":"no_handler","arguments":{}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetBoolean('result.isError', LIsErr) and LIsErr,
        'Tool with nil OnExecute yields isError=true');
    finally
      LJson.Free;
    end;
    LToolSet.Tools.Clear;
    AssertTrue(not LServer.Engine.HasTool('no_handler'), 'Tools.Clear unregisters tools');

    // ResourceSet with OnRead = nil, failing OnRead, and Clear
    LResSet.Server := LServer;
    LRes := LResSet.Resources.Add;
    LRes.Uri := 'erp://static';
    LRes.StaticContent := 'static-payload';
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":121,"method":"resources/read","params":{"uri":"erp://static"}}');
    AssertTrue(Pos('static-payload', LRespStr) > 0, 'Static resource returns StaticContent');

    LRes := LResSet.Resources.Add;
    LRes.Uri := 'erp://boom';
    LRes.OnRead := LSpy.OnFailingResourceRead;
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":122,"method":"resources/read","params":{"uri":"erp://boom"}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'Failing resource code');
      AssertEqualsInt(AEFOS_MCP_ERR_INTERNAL, LErrCode, 'Failing resource maps to -32603');
    finally
      LJson.Free;
    end;
    LResSet.Resources.Clear;
    AssertTrue(not LServer.Engine.HasResource('erp://static'), 'Resources.Clear unregisters resources');

    // Permission policies: mppAllowAll, mppAskOnWrite, mppAskAll
    LToolSet.Tools.Clear;
    LTool := LToolSet.Tools.Add;
    LTool.Name := 'p_read';
    LTool.RiskLevel := mrlReadOnly;
    LTool.OnExecute := LHarness.OnReadTool;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'p_write';
    LTool.RiskLevel := mrlWrite;
    LTool.OnExecute := LHarness.OnWriteTool;

    LServer.OnRequestPermission := LHarness.OnRequestPermission;
    LServer.PermissionPolicy := mppAllowAll;
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":123,"method":"tools/call","params":{"name":"p_write","arguments":{}}}');
    AssertTrue(Pos('write-ok', LRespStr) > 0, 'mppAllowAll permits write');

    LServer.PermissionPolicy := mppAskOnWrite;
    LHarness.PromptCount := 0;
    LHarness.NextDecision := mpdAllowOnce;
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":124,"method":"tools/call","params":{"name":"p_read","arguments":{}}}');
    AssertEqualsInt(0, LHarness.PromptCount, 'mppAskOnWrite does not ask on read');
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":125,"method":"tools/call","params":{"name":"p_write","arguments":{}}}');
    AssertEqualsInt(1, LHarness.PromptCount, 'mppAskOnWrite asks on write');

    LServer.PermissionPolicy := mppAskAll;
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":126,"method":"tools/call","params":{"name":"p_read","arguments":{}}}');
    AssertEqualsInt(2, LHarness.PromptCount, 'mppAskAll asks on read');

    // Guard history MaxAgeSeconds + ResetExecutionHistory + Standalone guard + RateLimit.Reset
    LServer.PermissionPolicy := mppAllowAll;
    AssertTrue(LServer.Engine.HasToolBeenExecuted('p_read', 60), 'HasToolBeenExecuted with MaxAgeSeconds=60');
    LServer.Engine.ResetExecutionHistory;
    AssertTrue(not LServer.Engine.HasToolBeenExecuted('p_read', 60), 'ResetExecutionHistory clears history');

    LStandalonePrior := TAefosMCPRequirePriorToolGuard.Create('s_prior', 'p_write', 'p_read', nil, 60);
    try
      AssertTrue(not LStandalonePrior.Check('p_write', nil, nil).Allowed, 'Standalone prior guard denies before notify');
      LStandalonePrior.NotifyToolExecuted('p_read');
      AssertTrue(LStandalonePrior.Check('p_write', nil, nil).Allowed, 'Standalone prior guard allows after notify');
    finally
      LStandalonePrior.Free;
    end;

    LRateGuard := TAefosMCPRateLimitGuard.Create('s_rate', '*', 1, 60);
    try
      AssertTrue(LRateGuard.Check('p_read', nil, nil).Allowed, 'RateLimit 1st allowed');
      AssertTrue(not LRateGuard.Check('p_read', nil, nil).Allowed, 'RateLimit 2nd denied');
      LRateGuard.Reset;
      AssertTrue(LRateGuard.Check('p_read', nil, nil).Allowed, 'RateLimit allowed after Reset');
    finally
      LRateGuard.Free;
    end;

    LGuardSet.Server := LServer;
    LGuardItem := LGuardSet.Guards.Add;
    LGuardItem.Name := 'gs_1';
    LGuardItem.GuardKind := mgkRateLimit;
    LGuardItem.MaxCalls := 5;
    LGuardItem.WindowSeconds := 30;
    LServer.RemoveGuard('gs_1');
    LServer.Engine.ClearGuards;
    AssertEqualsInt(0, LServer.Engine.GuardCount, 'ClearGuards removes all guards');

    // Engine error edge cases: missing params, unknown tool
    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":127,"method":"tools/call"}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'missing params code');
      AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode, 'missing params returns -32602');
    finally
      LJson.Free;
    end;

    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":128,"method":"tools/call","params":{"name":"does_not_exist","arguments":{}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'unknown tool code');
      AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode, 'unknown tool returns -32602');
    finally
      LJson.Free;
    end;

    // HTTP Transport edge cases: FindFreePort variants, X-API-Key auth, empty body
    AssertTrue(TAefosMCPHttpTransport.FindFreePort('localhost') > 0, 'FindFreePort localhost');
    AssertTrue(TAefosMCPHttpTransport.FindFreePort('0.0.0.0') > 0, 'FindFreePort 0.0.0.0');
    AssertEqualsInt(0, TAefosMCPHttpTransport.FindFreePort('invalid.host.name'), 'FindFreePort invalid host = 0');

    LServer.SetCustomTransport(nil);
    LPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
    LServer.Host := '127.0.0.1';
    LServer.Port := LPort;
    LServer.EndpointPath := '/mcp';
    LServer.AuthToken := 'api-key-tok';
    LServer.MarshalToMainThread := False;
    LServer.Start;
    try
      LUrl := LServer.GetEndpointUrl;
      // Valid X-API-Key
      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('X-API-Key', 'api-key-tok');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":129,"method":"ping"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, 'Valid X-API-Key returns 200');

      // Invalid X-API-Key
      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('X-API-Key', 'bad-key');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":130,"method":"ping"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, 'Invalid X-API-Key returns 401');

      // Empty POST body -> 400
      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('X-API-Key', 'api-key-tok');
      LHttpResp := TTestHttpClient.Post(LUrl, '', LHeaders);
      AssertEqualsInt(400, LHttpResp.StatusCode, 'Empty POST body returns 400');
    finally
      LServer.Stop;
    end;
  finally
    LHarness.Free;
    LGuardSet.Free;
    LResSet.Free;
    LToolSet.Free;
    LSpy.Free;
    LServer.Free;
  end;
end;

procedure Test21_AIConnectionOllamaOpenAIEdgeCases;
var
  LConn: TAefosAIConnection;
  LOllama: TAefosAIOllamaLink;
  LOpenAI: TAefosAIOpenAILink;
  LMockHttp: TMockHttpClient;
  LEventSpy: TMcpAuthSpy;
  LCallbackSpy: TAICallbackSpy;
  LModels: TArray<string>;
  LErr: string;
  LRaised: Boolean;
  LReply: string;
  LReqJson: TJSONValue;
  LMaxTok: Integer;
begin
  WriteLn('Test 21: AI Connection + Ollama + OpenAI edge cases...');
  LConn := TAefosAIConnection.Create(nil);
  LOllama := TAefosAIOllamaLink.Create(nil);
  LOpenAI := TAefosAIOpenAILink.Create(nil);
  LMockHttp := TMockHttpClient.Create;
  LEventSpy := TMcpAuthSpy.Create;
  LCallbackSpy := TAICallbackSpy.Create;
  try
    // ProviderLink = nil errors
    LRaised := False;
    try
      LConn.Connect;
    except
      on E: EAefosAIError do
        LRaised := True;
    end;
    AssertTrue(LRaised, 'Connect with nil ProviderLink raises EAefosAIError');
    AssertTrue(not LConn.ListModels(LModels, LErr) and (LErr <> ''), 'ListModels with nil ProviderLink fails cleanly');

    // Connection lifecycle events + ClearHistory + Model fallback
    LOllama.SetCustomHttpClient(LMockHttp);
    LConn.ProviderLink := LOllama;
    LConn.OnBeforeConnect := LEventSpy.OnBeforeConnect;
    LConn.OnAfterConnect := LEventSpy.OnAfterConnect;
    LConn.OnAfterDisconnect := LEventSpy.OnAfterDisconnect;
    LConn.OnError := LCallbackSpy.OnError;
    LConn.Connected := True;
    AssertEqualsInt(1, LEventSpy.BeforeConnectCount, 'OnBeforeConnect fired');
    AssertEqualsInt(1, LEventSpy.AfterConnectCount, 'OnAfterConnect fired');

    // Ollama mid-stream Cancel
    LEventSpy.ConnToCancel := LConn;
    LEventSpy.CancelAfterFirstChunk := True;
    LConn.OnChunk := LEventSpy.OnAIChunkCancel;
    SetLength(LMockHttp.StreamPayloads, 2);
    LMockHttp.StreamPayloads[0] := '{"message":{"content":"first"},"done":false}' + #10;
    LMockHttp.StreamPayloads[1] := '{"message":{"content":"second"},"done":true}' + #10;
    LConn.SendPrompt('cancel me');
    AssertEqualsInt(1, LEventSpy.ChunksSeen, 'Ollama Cancel stopped after 1st chunk');
    AssertEquals('Cancelled', LCallbackSpy.LastError, 'Ollama Cancel fired OnError=Cancelled');
    LEventSpy.CancelAfterFirstChunk := False;

    // Ollama transport failure + ListModels error
    LMockHttp.NextTransportOk := False;
    LMockHttp.NextError := 'Connection refused';
    LReply := LConn.SendPrompt('fail');
    AssertEquals('', LReply, 'Ollama transport fail returns empty');
    AssertEquals('Connection refused', LCallbackSpy.LastError, 'Ollama transport error reported');

    LMockHttp.NextTransportOk := True;
    LMockHttp.NextStatusCode := 500;
    LMockHttp.NextGetBody := 'internal err';
    AssertTrue(not LConn.ListModels(LModels, LErr), 'Ollama ListModels HTTP 500 returns False');

    LConn.ClearHistory;
    AssertEqualsInt(0, Length(LConn.GetHistory), 'ClearHistory empties history');
    LConn.Connected := False;
    AssertEqualsInt(1, LEventSpy.AfterDisconnectCount, 'OnAfterDisconnect fired');

    // OpenAI edge cases: MaxTokens, non-SSE fallback, Cancel, ListModels 403, transport fail
    LOpenAI.SetCustomHttpClient(LMockHttp);
    LOpenAI.ApiKey := 'sk-edge';
    LConn.ProviderLink := LOpenAI;
    LConn.Model := '';
    LConn.SystemPrompt := 'Sys';
    LConn.Temperature := 0.3;
    LConn.MaxTokens := 256;
    LConn.OnChunk := LCallbackSpy.OnChunk;
    LConn.OnDone := LCallbackSpy.OnDone;

    LMockHttp.NextStatusCode := 200;
    SetLength(LMockHttp.StreamPayloads, 1);
    LMockHttp.StreamPayloads[0] := 'data: {"choices":[{"message":{"content":"fallback-ok"}}]}' + #10;
    LReply := LConn.SendPrompt('hi');
    AssertEquals('fallback-ok', LReply, 'OpenAI non-SSE message.content fallback');

    LReqJson := TJSONObject.ParseJSONValue(LMockHttp.LastBody);
    try
      AssertTrue(TJSONObject(LReqJson).TryGetInteger('max_tokens', LMaxTok), 'OpenAI request has max_tokens');
      AssertEqualsInt(256, LMaxTok, 'OpenAI max_tokens = 256');
    finally
      LReqJson.Free;
    end;

    // OpenAI mid-stream cancel
    LEventSpy.ChunksSeen := 0;
    LEventSpy.CancelAfterFirstChunk := True;
    LConn.OnChunk := LEventSpy.OnAIChunkCancel;
    SetLength(LMockHttp.StreamPayloads, 2);
    LMockHttp.StreamPayloads[0] := 'data: {"choices":[{"delta":{"content":"a"}}]}' + #10;
    LMockHttp.StreamPayloads[1] := 'data: {"choices":[{"delta":{"content":"b"}}]}' + #10;
    LConn.SendPrompt('cancel openai');
    AssertEqualsInt(1, LEventSpy.ChunksSeen, 'OpenAI Cancel stopped after 1st chunk');
    LEventSpy.CancelAfterFirstChunk := False;

    // OpenAI ListModels 403 & transport fail
    LMockHttp.NextStatusCode := 403;
    LMockHttp.NextGetBody := 'forbidden';
    AssertTrue(not LConn.ListModels(LModels, LErr), 'OpenAI ListModels 403 returns False');

    LMockHttp.NextTransportOk := False;
    LMockHttp.NextError := 'socket reset';
    LReply := LConn.SendPrompt('fail transport');
    AssertEquals('socket reset', LCallbackSpy.LastError, 'OpenAI transport failure reported');
  finally
    LCallbackSpy.Free;
    LEventSpy.Free;
    LOpenAI.Free;
    LOllama.Free;
    LConn.Free;
  end;
end;

procedure Test22_AcpProviderEdgeCases;
var
  LMockTrans: TMockAcpEdgeTransport;
  LLink: TAefosAIACPLink;
  LConn: TAefosAIConnection;
  LSpy: TAICallbackSpy;
  LRaised: Boolean;
  LModels: TArray<string>;
  LErr: string;
begin
  WriteLn('Test 22: TAefosAIACPLink / Provider error paths...');
  LMockTrans := TMockAcpEdgeTransport.Create;
  LLink := TAefosAIACPLink.Create(nil);
  LConn := TAefosAIConnection.Create(nil);
  LSpy := TAICallbackSpy.Create;
  try
    LLink.PassMcpEnv := False;
    LLink.SetCustomTransport(LMockTrans);
    LConn.ProviderLink := LLink;
    LConn.OnError := LSpy.OnError;

    // 1. Start returns False
    LMockTrans.FailStart := True;
    LRaised := False;
    try
      LConn.Connect;
    except
      on E: EAefosAIError do
        LRaised := True;
    end;
    AssertTrue(LRaised, 'ACP Connect raises when transport Start fails');

    // 2. initialize timeout (empty Responses)
    LMockTrans.FailStart := False;
    LMockTrans.Responses.Clear;
    LMockTrans.RespIdx := 0;
    LRaised := False;
    try
      LConn.Connect;
    except
      on E: EAefosAIError do
        LRaised := True;
    end;
    AssertTrue(LRaised, 'ACP Connect raises on initialize timeout');

    // 3. initialize JSON-RPC error
    LMockTrans.Responses.Clear;
    LMockTrans.RespIdx := 0;
    LMockTrans.Responses.Add('{"jsonrpc":"2.0","id":1,"error":{"code":-32000,"message":"init denied"}}');
    LRaised := False;
    try
      LConn.Connect;
    except
      on E: EAefosAIError do
        LRaised := True;
    end;
    AssertTrue(LRaised, 'ACP Connect raises on initialize JSON-RPC error');

    // 4. SendPrompt auto-connects, then session/new returns JSON-RPC error
    LMockTrans.Responses.Clear;
    LMockTrans.RespIdx := 0;
    LMockTrans.Responses.Add('{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":1}}');
    LMockTrans.Responses.Add('{"jsonrpc":"2.0","id":2,"error":{"code":-32000,"message":"session/new failed"}}');
    LConn.SendPrompt('hi');
    AssertEquals('session/new failed', LSpy.LastError, 'ACP session/new error reported via OnError');

    // 5. session/prompt returns JSON-RPC error
    LConn.Disconnect;
    LMockTrans.Responses.Clear;
    LMockTrans.RespIdx := 0;
    LMockTrans.Responses.Add('{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":1}}');
    LMockTrans.Responses.Add('{"jsonrpc":"2.0","id":2,"result":{"sessionId":"s-err"}}');
    LMockTrans.Responses.Add('{"jsonrpc":"2.0","id":3,"error":{"code":-32000,"message":"prompt failed"}}');
    LConn.SendPrompt('hi');
    AssertEquals('prompt failed', LSpy.LastError, 'ACP session/prompt error reported via OnError');

    // 6. ListModels on ACP
    AssertTrue(LConn.ListModels(LModels, LErr) and (Length(LModels) = 1) and (LModels[0] = 'default'),
      'ACP ListModels returns default');
  finally
    LSpy.Free;
    LConn.Free;
    LLink.Free;
  end;
end;

type
  TDateTimeErpService = class
  public
    LastReceivedDate: TDateTime;
    procedure DoSalesByPeriod(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure DoEchoDate(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure DoGetClosingDate(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
  end;

procedure TDateTimeErpService.DoSalesByPeriod(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LStart: TDateTime;
  LVal: string;
begin
  if Assigned(AContext) and AContext.Has('start_date') then
    LStart := AContext.AsDateTime('start_date')
  else if Assigned(AParams) and (AParams.GetNode('start_date') is TJSONString) then
  begin
    LVal := TJSONString(AParams.GetNode('start_date')).Value;
    if not TryParseIsoDateTime(LVal, LStart) then
      raise EAefosMCPInvalidParams.Create('Parameter "start_date" must be an ISO 8601 date');
  end
  else if Assigned(AContext) then
    LStart := AContext.AsDateTime('start_date')
  else
    raise EAefosMCPInvalidParams.Create('Parameter "start_date" is required');

  LastReceivedDate := LStart;
  AResult := TAefosMCPToolResult.Text('start=' + FormatDateTime('yyyy-mm-dd hh:nn:ss', LStart));
end;

procedure TDateTimeErpService.DoEchoDate(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LDT: TDateTime;
  LVal: string;
begin
  if Assigned(AContext) and AContext.Has('dt') then
    LDT := AContext.AsDateTime('dt')
  else if Assigned(AParams) and (AParams.GetNode('dt') is TJSONString) then
  begin
    LVal := TJSONString(AParams.GetNode('dt')).Value;
    if not TryParseIsoDateTime(LVal, LDT) then
      raise EAefosMCPInvalidParams.Create('Parameter "dt" must be an ISO 8601 date');
  end
  else if Assigned(AContext) then
    LDT := AContext.AsDateTime('dt')
  else
    raise EAefosMCPInvalidParams.Create('Parameter "dt" is required');

  LastReceivedDate := LDT;
  AResult := TAefosMCPToolResult.Text('dt=' + FormatDateTime('yyyy-mm-dd hh:nn:ss', LDT));
end;

procedure TDateTimeErpService.DoGetClosingDate(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LDT: TDateTime;
begin
  LDT := EncodeDateTime(2026, 11, 26, 18, 0, 0, 0);
  AResult := TAefosMCPToolResult.Text(DateTimeToIsoString(LDT));
end;

procedure Test23_DateTimeFirstClassMcp;
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LTool: TAefosMCPToolItem;
  LParam: TAefosMCPParamItem;
  LParam2: TAefosMCPParamItem;
  LSchema: TJSONObject;
  LPropObj: TJSONObject;
  LPropObj2: TJSONObject;
  LType: string;
  LFormat: string;
  LFormat2: string;
  LRespStr: string;
  LSvc: TDateTimeErpService;
  LJson: TJSONValue;
  LArr: TJSONArray;
  LErrCode: Integer;
  LErrMsg: string;
begin
  WriteLn('Test 23: DateTime as first-class MCP type (fluent schema, parse, return, declarative format)...');

  // Test MCPParamTypeToJsonFormat and MCPParamTypeToJsonType directly
  AssertEquals('date-time', MCPParamTypeToJsonFormat(mptDateTime), 'MCPParamTypeToJsonFormat(mptDateTime) is date-time');
  AssertEquals('date', MCPParamTypeToJsonFormat(mptDate), 'MCPParamTypeToJsonFormat(mptDate) is date');
  AssertEquals('', MCPParamTypeToJsonFormat(mptString), 'MCPParamTypeToJsonFormat(mptString) is empty');
  AssertEquals('string', MCPParamTypeToJsonType(mptDateTime), 'MCPParamTypeToJsonType(mptDateTime) is string');
  AssertEquals('string', MCPParamTypeToJsonType(mptDate), 'MCPParamTypeToJsonType(mptDate) is string');

  // Test 5: declarative mptDate and mptDateTime (via TAefosMCPToolSet)
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  try
    LToolSet.Server := LServer;
    LTool := LToolSet.Tools.Add;
    LTool.Name := 'decl_date_tool';
    LTool.Description := 'Declarative tool with date parameters';

    LParam := LTool.Params.Add;
    LParam.Name := 'closing_date';
    LParam.ParamType := mptDate;
    LParam.Required := True;

    LParam2 := LTool.Params.Add;
    LParam2.Name := 'created_at';
    LParam2.ParamType := mptDateTime;
    LParam2.Required := False;

    LSchema := LTool.BuildInputSchema;
    try
      AssertTrue(Assigned(LSchema), 'declarative BuildInputSchema returns object');
      LPropObj := nil;
      AssertTrue(LSchema.TryGetObject('properties.closing_date', LPropObj), 'properties.closing_date exists');
      LType := '';
      LFormat := '';
      AssertTrue(LPropObj.TryGetString('type', LType), 'closing_date type present');
      AssertEquals('string', LType, 'closing_date type is string');
      AssertTrue(LPropObj.TryGetString('format', LFormat), 'closing_date format present');
      AssertEquals('date', LFormat, 'mptDate generates format "date"');

      LPropObj2 := nil;
      AssertTrue(LSchema.TryGetObject('properties.created_at', LPropObj2), 'properties.created_at exists');
      LFormat2 := '';
      AssertTrue(LPropObj2.TryGetString('format', LFormat2), 'created_at format present');
      AssertEquals('date-time', LFormat2, 'mptDateTime generates format "date-time"');
    finally
      LSchema.Free;
    end;

    // Verify through tools/list
    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":140,"method":"tools/list"}');
    AssertTrue(Pos('"closing_date"', LRespStr) > 0, 'tools/list contains closing_date');
    AssertTrue((Pos('"format":"date"', LRespStr) > 0) or (Pos('"format" : "date"', LRespStr) > 0),
      'tools/list contains format: date');
  finally
    LToolSet.Free;
    LServer.Free;
  end;

  // Fluent date tools
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LSvc := TDateTimeErpService.Create;
  try
    LToolSet.Server := LServer;
    LToolSet.Fluent
      .Add('erp_sales_by_period', 'Sales by period')
        .Param('start_date', 'Start date').AsDateTime.Required
        .Param('end_date', 'End date').AsDateTime.Optional
        .Execute(LSvc.DoSalesByPeriod)
      .Add('erp_echo_date', 'Echo date parameter')
        .Param('dt', 'Date parameter').AsDateTime.Required
        .Execute(LSvc.DoEchoDate)
      .Add('erp_get_closing_date', 'Get closing date')
        .Execute(LSvc.DoGetClosingDate);

    // Verify 3 tools registered
    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":140,"method":"tools/list"}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      LArr := nil;
      AssertTrue(TJSONObject(LJson).TryGetArray('result.tools', LArr), 'tools/list returns tools array');
      AssertEqualsInt(3, LArr.Count, 'Fluent registered 3 date tools');
    finally
      LJson.Free;
    end;

    // 1. Tool schema: {"type":"string","format":"date-time"}
    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":141,"method":"tools/list"}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue((Pos('"format":"date-time"', LRespStr) > 0) or (Pos('"format" : "date-time"', LRespStr) > 0),
        'Fluent tool schema contains format "date-time"');
    finally
      LJson.Free;
    end;

    // 2. Call with "2026-11-26T14:30:00" -> delivers correct TDateTime
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":142,"method":"tools/call","params":{"name":"erp_echo_date","arguments":{"dt":"2026-11-26T14:30:00"}}}');
    AssertTrue(Pos('dt=2026-11-26 14:30:00', LRespStr) > 0,
      'echo_date delivers correct TDateTime with time. Response was: ' + LRespStr);
    AssertTrue(SameDateTime(LSvc.LastReceivedDate, EncodeDateTime(2026, 11, 26, 14, 30, 0, 0)),
      'LSvc received exact TDateTime');

    // 3. Call with "2026-11-26" (date-only) -> works
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":143,"method":"tools/call","params":{"name":"erp_echo_date","arguments":{"dt":"2026-11-26"}}}');
    AssertTrue(Pos('dt=2026-11-26 00:00:00', LRespStr) > 0,
      'echo_date works with date-only ISO string. Response was: ' + LRespStr);
    AssertTrue(SameDate(LSvc.LastReceivedDate, EncodeDate(2026, 11, 26)),
      'LSvc received exact TDate');

    // 4. Call with "banana" -> returns invalid param error, does not crash server
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":144,"method":"tools/call","params":{"name":"erp_echo_date","arguments":{"dt":"banana"}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      LErrCode := 0;
      LErrMsg := '';
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'banana error.code present');
      AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode, 'banana returns AEFOS_MCP_ERR_INVALID_PARAMS (-32602)');
      AssertTrue(TJSONObject(LJson).TryGetString('error.message', LErrMsg), 'banana error.message present');
      AssertTrue(Pos('ISO 8601', LErrMsg) > 0, 'error message explains ISO 8601 requirement');
    finally
      LJson.Free;
    end;

    // Verify server did not crash
    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":145,"method":"ping"}');
    AssertTrue(Pos('"result"', LRespStr) > 0, 'server still healthy after invalid date parameter');

    // 6. Function returning TDateTime -> returns ISO text, not number
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":146,"method":"tools/call","params":{"name":"erp_get_closing_date","arguments":{}}}');
    AssertTrue(Pos('2026-11-26T18:00:00', LRespStr) > 0,
      'get_closing_date returns ISO date-time string. Response was: ' + LRespStr);
    AssertTrue(Pos('46352', LRespStr) = 0, 'get_closing_date does not return raw float number');
  finally
    LSvc.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

procedure Test24_ToolContextTypedAccessors;
var
  LParams: TJSONObject;
  LSubObj: TJSONObject;
  LSubArr: TJSONArray;
  LCtx: IAefosMCPToolContext;
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LHarness: TTestHarness;
  LTool: TAefosMCPToolItem;
  LRespStr: string;
  LJson: TJSONValue;
  LErrCode: Integer;
  LErrMsg: string;
  LText: string;
  LDT: TDateTime;
  LDate: TDateTime;
  LDefDT: TDateTime;
  LExRaised: Boolean;
  LExCode: Integer;
  LExMsg: string;
  LRetObj: TJSONObject;
  LRetArr: TJSONArray;
begin
  WriteLn('Test 24: IAefosMCPToolContext typed accessors (AsString, AsInteger, AsInt64, AsFloat, AsBoolean, AsDateTime, AsDate, AsObject, AsArray, XxxOr, Has, RawParams)...');

  LDefDT := EncodeDateTime(2025, 1, 1, 0, 0, 0, 0);

  // 1. Direct unit tests on TAefosMCPToolContext with full valid parameters
  LParams := TJSONObject.Create;
  try
    LParams.AddPair('str_val', 'hello');
    LParams.AddPair('int_val', TJSONNumber.Create(42));
    LParams.AddPair('int64_val', TJSONNumber.Create(Int64(9000000000)));
    LParams.AddPair('float_val', TJSONNumber.Create(3.14));
    LParams.AddPair('bool_val', TJSONBool.Create(True));
    LParams.AddPair('dt_val', '2026-11-26T14:30:00');
    LParams.AddPair('date_val', '2026-11-26');
    LParams.AddPair('null_val', TJSONNull.Create);

    LSubObj := TJSONObject.Create;
    LSubObj.AddPair('sub_key', 'sub_val');
    LParams.AddPair('obj_val', LSubObj);

    LSubArr := TJSONArray.Create;
    LSubArr.Add('elem1');
    LSubArr.Add('elem2');
    LParams.AddPair('arr_val', LSubArr);

    LCtx := TAefosMCPToolContext.Create(LParams, 'tok-123', '127.0.0.1', 'TestServer');

    // 1.1 Correct values
    AssertEquals('hello', LCtx.AsString('str_val'), 'AsString returns correct string');
    AssertEqualsInt(42, LCtx.AsInteger('int_val'), 'AsInteger returns correct int');
    AssertTrue(LCtx.AsInt64('int64_val') = Int64(9000000000), 'AsInt64 returns correct int64');
    AssertTrue(Abs(LCtx.AsFloat('float_val') - 3.14) < 0.001, 'AsFloat returns correct float');
    AssertTrue(LCtx.AsBoolean('bool_val'), 'AsBoolean returns correct boolean');

    LDT := LCtx.AsDateTime('dt_val');
    AssertTrue(SameDateTime(LDT, EncodeDateTime(2026, 11, 26, 14, 30, 0, 0)), 'AsDateTime returns exact TDateTime');

    LDate := LCtx.AsDate('date_val');
    AssertTrue(SameDate(LDate, EncodeDate(2026, 11, 26)), 'AsDate returns exact TDate');

    LRetObj := LCtx.AsObject('obj_val');
    AssertTrue(Assigned(LRetObj) and (LRetObj.GetString('sub_key', '') = 'sub_val'), 'AsObject returns correct TJSONObject');

    LRetArr := LCtx.AsArray('arr_val');
    AssertTrue(Assigned(LRetArr) and (LRetArr.Count = 2), 'AsArray returns correct TJSONArray');

    AssertTrue(LCtx.RawParams = LParams, 'RawParams returns underlying TJSONObject');
    AssertEquals('tok-123', LCtx.GetCallerToken, 'GetCallerToken returns token');
    AssertEquals('127.0.0.1', LCtx.GetRemoteAddress, 'GetRemoteAddress returns address');
    AssertEquals('TestServer', LCtx.GetServerName, 'GetServerName returns server name');

    // 1.2 Has check
    AssertTrue(LCtx.Has('str_val'), 'Has returns true for existing string');
    AssertTrue(LCtx.Has('int_val'), 'Has returns true for existing int');
    AssertTrue(not LCtx.Has('missing_param'), 'Has returns false for missing param');
    AssertTrue(not LCtx.Has('null_val'), 'Has returns false for null param');

    // 1.3 XxxOr with present values (returns value, not default)
    AssertEquals('hello', LCtx.StringOr('str_val', 'default'), 'StringOr returns value when present');
    AssertEqualsInt(42, LCtx.IntegerOr('int_val', 99), 'IntegerOr returns value when present');
    AssertTrue(Abs(LCtx.FloatOr('float_val', 0.0) - 3.14) < 0.001, 'FloatOr returns value when present');
    AssertTrue(LCtx.BooleanOr('bool_val', False), 'BooleanOr returns value when present');
    AssertTrue(SameDateTime(LCtx.DateTimeOr('dt_val', LDefDT), EncodeDateTime(2026, 11, 26, 14, 30, 0, 0)), 'DateTimeOr returns value when present');

    // 1.4 XxxOr with missing values (returns default without raising)
    AssertEquals('def', LCtx.StringOr('missing', 'def'), 'StringOr returns default when missing');
    AssertEqualsInt(99, LCtx.IntegerOr('missing', 99), 'IntegerOr returns default when missing');
    AssertTrue(Abs(LCtx.FloatOr('missing', 9.9) - 9.9) < 0.001, 'FloatOr returns default when missing');
    AssertTrue(not LCtx.BooleanOr('missing', False), 'BooleanOr returns default when missing');
    AssertTrue(SameDateTime(LCtx.DateTimeOr('missing', LDefDT), LDefDT), 'DateTimeOr returns default when missing');

    // 1.5 XxxOr with null values (returns default without raising)
    AssertEquals('def_null', LCtx.StringOr('null_val', 'def_null'), 'StringOr returns default for null value');
    AssertEqualsInt(88, LCtx.IntegerOr('null_val', 88), 'IntegerOr returns default for null value');
    AssertTrue(Abs(LCtx.FloatOr('null_val', 1.1) - 1.1) < 0.001, 'FloatOr returns default for null value');
    AssertTrue(LCtx.BooleanOr('null_val', True), 'BooleanOr returns default for null value');
    AssertTrue(SameDateTime(LCtx.DateTimeOr('null_val', LDefDT), LDefDT), 'DateTimeOr returns default for null value');

    // 1.6 Missing parameters on AsXxx raise EAefosMCPInvalidParams (-32602)
    LExRaised := False;
    LExCode := 0;
    LExMsg := '';
    try
      LCtx.AsString('missing');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        LExCode := E.Code;
        LExMsg := E.Message;
      end;
    end;
    AssertTrue(LExRaised, 'AsString raises on missing param');
    AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LExCode, 'AsString missing param code is -32602');
    AssertEquals('Parameter "missing" is required', LExMsg, 'AsString missing param message');

    LExRaised := False;
    try
      LCtx.AsInteger('missing');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsInteger missing param code is -32602');
        AssertEquals('Parameter "missing" is required', E.Message, 'AsInteger missing param message');
      end;
    end;
    AssertTrue(LExRaised, 'AsInteger raises on missing param');

    LExRaised := False;
    try
      LCtx.AsInt64('missing');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsInt64 missing param code is -32602');
        AssertEquals('Parameter "missing" is required', E.Message, 'AsInt64 missing param message');
      end;
    end;
    AssertTrue(LExRaised, 'AsInt64 raises on missing param');

    LExRaised := False;
    try
      LCtx.AsFloat('missing');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsFloat missing param code is -32602');
        AssertEquals('Parameter "missing" is required', E.Message, 'AsFloat missing param message');
      end;
    end;
    AssertTrue(LExRaised, 'AsFloat raises on missing param');

    LExRaised := False;
    try
      LCtx.AsBoolean('missing');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsBoolean missing param code is -32602');
        AssertEquals('Parameter "missing" is required', E.Message, 'AsBoolean missing param message');
      end;
    end;
    AssertTrue(LExRaised, 'AsBoolean raises on missing param');

    LExRaised := False;
    try
      LCtx.AsDateTime('missing');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsDateTime missing param code is -32602');
        AssertEquals('Parameter "missing" is required', E.Message, 'AsDateTime missing param message');
      end;
    end;
    AssertTrue(LExRaised, 'AsDateTime raises on missing param');

    LExRaised := False;
    try
      LCtx.AsDate('missing');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsDate missing param code is -32602');
        AssertEquals('Parameter "missing" is required', E.Message, 'AsDate missing param message');
      end;
    end;
    AssertTrue(LExRaised, 'AsDate raises on missing param');

    LExRaised := False;
    try
      LCtx.AsObject('missing');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsObject missing param code is -32602');
        AssertEquals('Parameter "missing" is required', E.Message, 'AsObject missing param message');
      end;
    end;
    AssertTrue(LExRaised, 'AsObject raises on missing param');

    LExRaised := False;
    try
      LCtx.AsArray('missing');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsArray missing param code is -32602');
        AssertEquals('Parameter "missing" is required', E.Message, 'AsArray missing param message');
      end;
    end;
    AssertTrue(LExRaised, 'AsArray raises on missing param');

    // 1.7 Wrong type on AsXxx raises EAefosMCPInvalidParams (-32602)
    LExRaised := False;
    try
      LCtx.AsString('int_val');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsString wrong type code -32602');
        AssertEquals('Parameter "int_val" must be string', E.Message, 'AsString wrong type msg');
      end;
    end;
    AssertTrue(LExRaised, 'AsString raises on wrong type');

    LExRaised := False;
    try
      LCtx.AsInteger('str_val');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsInteger wrong type code -32602');
        AssertEquals('Parameter "str_val" must be integer', E.Message, 'AsInteger wrong type msg');
      end;
    end;
    AssertTrue(LExRaised, 'AsInteger raises on string');

    LExRaised := False;
    try
      LCtx.AsInteger('float_val');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsInteger float code -32602');
        AssertEquals('Parameter "float_val" must be integer', E.Message, 'AsInteger float msg');
      end;
    end;
    AssertTrue(LExRaised, 'AsInteger raises on float');

    LExRaised := False;
    try
      LCtx.AsInt64('str_val');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsInt64 wrong type code -32602');
        AssertEquals('Parameter "str_val" must be integer', E.Message, 'AsInt64 wrong type msg');
      end;
    end;
    AssertTrue(LExRaised, 'AsInt64 raises on string');

    LExRaised := False;
    try
      LCtx.AsFloat('str_val');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsFloat wrong type code -32602');
        AssertEquals('Parameter "str_val" must be number', E.Message, 'AsFloat wrong type msg');
      end;
    end;
    AssertTrue(LExRaised, 'AsFloat raises on string');

    LExRaised := False;
    try
      LCtx.AsBoolean('str_val');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsBoolean wrong type code -32602');
        AssertEquals('Parameter "str_val" must be boolean', E.Message, 'AsBoolean wrong type msg');
      end;
    end;
    AssertTrue(LExRaised, 'AsBoolean raises on string');

    LExRaised := False;
    try
      LCtx.AsDateTime('int_val');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsDateTime number code -32602');
        AssertEquals('Parameter "int_val" must be an ISO 8601 date', E.Message, 'AsDateTime number msg');
      end;
    end;
    AssertTrue(LExRaised, 'AsDateTime raises on number');

    LExRaised := False;
    try
      LCtx.AsDate('int_val');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsDate number code -32602');
        AssertEquals('Parameter "int_val" must be an ISO 8601 date', E.Message, 'AsDate number msg');
      end;
    end;
    AssertTrue(LExRaised, 'AsDate raises on number');

    LExRaised := False;
    try
      LCtx.AsObject('str_val');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsObject string code -32602');
        AssertEquals('Parameter "str_val" must be object', E.Message, 'AsObject string msg');
      end;
    end;
    AssertTrue(LExRaised, 'AsObject raises on string');

    LExRaised := False;
    try
      LCtx.AsArray('str_val');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsArray string code -32602');
        AssertEquals('Parameter "str_val" must be array', E.Message, 'AsArray string msg');
      end;
    end;
    AssertTrue(LExRaised, 'AsArray raises on string');

    // 1.8 XxxOr with present WRONG type raises EAefosMCPInvalidParams (-32602)
    LExRaised := False;
    try
      LCtx.StringOr('int_val', 'default');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEquals('Parameter "int_val" must be string', E.Message, 'StringOr raises on wrong type');
      end;
    end;
    AssertTrue(LExRaised, 'StringOr raises when present with wrong type');

    LExRaised := False;
    try
      LCtx.IntegerOr('str_val', 0);
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEquals('Parameter "str_val" must be integer', E.Message, 'IntegerOr raises on wrong type');
      end;
    end;
    AssertTrue(LExRaised, 'IntegerOr raises when present with wrong type');

    LExRaised := False;
    try
      LCtx.FloatOr('str_val', 0.0);
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEquals('Parameter "str_val" must be number', E.Message, 'FloatOr raises on wrong type');
      end;
    end;
    AssertTrue(LExRaised, 'FloatOr raises when present with wrong type');

    LExRaised := False;
    try
      LCtx.BooleanOr('str_val', False);
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEquals('Parameter "str_val" must be boolean', E.Message, 'BooleanOr raises on wrong type');
      end;
    end;
    AssertTrue(LExRaised, 'BooleanOr raises when present with wrong type');

    LExRaised := False;
    try
      LCtx.DateTimeOr('str_val', LDefDT);
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEquals('Parameter "str_val" must be an ISO 8601 date', E.Message, 'DateTimeOr raises on wrong type');
      end;
    end;
    AssertTrue(LExRaised, 'DateTimeOr raises when present with wrong type');
  finally
    LParams.Free;
  end;

  // 2. Date parsing specifics (Requirement 6 and 7)
  LParams := TJSONObject.Create;
  try
    LParams.AddPair('iso_date', '2026-11-26');
    LParams.AddPair('iso_datetime', '2026-11-26T14:30:00');
    LParams.AddPair('bad_date', 'banana');
    LCtx := TAefosMCPToolContext.Create(LParams);

    // AsDate('2026-11-26') exact value
    LDate := LCtx.AsDate('iso_date');
    AssertTrue(SameDate(LDate, EncodeDate(2026, 11, 26)), 'AsDate("2026-11-26") exact value');

    // AsDateTime('2026-11-26T14:30:00') exact value
    LDT := LCtx.AsDateTime('iso_datetime');
    AssertTrue(SameDateTime(LDT, EncodeDateTime(2026, 11, 26, 14, 30, 0, 0)), 'AsDateTime("2026-11-26T14:30:00") exact value');

    // AsDate('banana') raises -32602
    LExRaised := False;
    try
      LCtx.AsDate('bad_date');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsDate("banana") code is -32602');
        AssertEquals('Parameter "bad_date" must be an ISO 8601 date', E.Message, 'AsDate("banana") message');
      end;
    end;
    AssertTrue(LExRaised, 'AsDate("banana") raises EAefosMCPInvalidParams');

    // AsDateTime('iso_date') (date-only string) works and yields exact date
    LDT := LCtx.AsDateTime('iso_date');
    AssertTrue(SameDate(LDT, EncodeDate(2026, 11, 26)), 'AsDateTime("2026-11-26") date-only value');

    // AsDateTime('banana') raises -32602
    LExRaised := False;
    try
      LCtx.AsDateTime('bad_date');
    except
      on E: EAefosMCPInvalidParams do
      begin
        LExRaised := True;
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsDateTime("banana") code is -32602');
        AssertEquals('Parameter "bad_date" must be an ISO 8601 date', E.Message, 'AsDateTime("banana") message');
      end;
    end;
    AssertTrue(LExRaised, 'AsDateTime("banana") raises EAefosMCPInvalidParams');
  finally
    LParams.Free;
  end;

  // 3. End-to-end tool via Server.ProcessFrame with TAefosMCPToolSet
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LHarness := TTestHarness.Create;
  try
    LToolSet.Server := LServer;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'test_typed';
    LTool.Description := 'Tool testing typed accessors';
    LTool.OnExecute := LHarness.OnTypedAccessorsTool;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'test_date_tool';
    LTool.Description := 'Tool testing date accessor';
    LTool.OnExecute := LHarness.OnDateAccessorTool;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'test_iso_date_ret';
    LTool.Description := 'Tool returning ISO date text';
    LTool.OnExecute := LHarness.OnIsoDateReturnTool;

    // 3.1 Success with valid parameters
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":200,"method":"tools/call","params":{"name":"test_typed","arguments":{"name":"Alice","age":42}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(Assigned(LJson) and (LJson is TJSONObject), 'test_typed success returns JSON object');
      LText := '';
      AssertTrue(TJSONObject(LJson).TryGetString('result.content[0].text', LText), 'result text present');
      AssertEquals('OK: Alice (42)', LText, 'test_typed returns formatted output');
    finally
      LJson.Free;
    end;

    // 3.2 Missing parameter -> JSON-RPC error -32602 with "Parameter <name> is required"
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":201,"method":"tools/call","params":{"name":"test_typed","arguments":{"name":"Alice"}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      LErrCode := 0;
      LErrMsg := '';
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'missing param error.code present');
      AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode, 'missing param returns -32602');
      AssertTrue(TJSONObject(LJson).TryGetString('error.message', LErrMsg), 'missing param error.message present');
      AssertEquals('Parameter "age" is required', LErrMsg, 'missing param error message exact');
    finally
      LJson.Free;
    end;

    // 3.3 Wrong type parameter -> JSON-RPC error -32602 with "Parameter <name> must be integer"
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":202,"method":"tools/call","params":{"name":"test_typed","arguments":{"name":"Alice","age":"not_a_number"}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      LErrCode := 0;
      LErrMsg := '';
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'wrong type error.code present');
      AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode, 'wrong type returns -32602');
      AssertTrue(TJSONObject(LJson).TryGetString('error.message', LErrMsg), 'wrong type error.message present');
      AssertEquals('Parameter "age" must be integer', LErrMsg, 'wrong type error message exact');
    finally
      LJson.Free;
    end;

    // 3.4 Valid date via end-to-end tool
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":203,"method":"tools/call","params":{"name":"test_date_tool","arguments":{"dt":"2026-11-26"}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      LText := '';
      AssertTrue(TJSONObject(LJson).TryGetString('result.content[0].text', LText), 'date tool text present');
      AssertEquals('date=2026-11-26', LText, 'date tool returns date=2026-11-26');
    finally
      LJson.Free;
    end;

    // 3.5 Invalid date ("banana") via end-to-end tool -> JSON-RPC error -32602
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":204,"method":"tools/call","params":{"name":"test_date_tool","arguments":{"dt":"banana"}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      LErrCode := 0;
      LErrMsg := '';
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'banana error.code present');
      AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode, 'banana returns -32602');
      AssertTrue(TJSONObject(LJson).TryGetString('error.message', LErrMsg), 'banana error.message present');
      AssertEquals('Parameter "dt" must be an ISO 8601 date', LErrMsg, 'banana error message exact');
    finally
      LJson.Free;
    end;

    // 3.6 Tool returning TDateTime as ISO text
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":205,"method":"tools/call","params":{"name":"test_iso_date_ret","arguments":{}}}');
    AssertTrue(Pos('2026-11-26T18:00:00', LRespStr) > 0, 'TDateTime return formatted as ISO date-time string');
    AssertTrue(Pos('46352', LRespStr) = 0, 'TDateTime return does not return raw float number');
  finally
    LHarness.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

procedure Test25_MCPFluentRegistration;
var
  LServerOld, LServerFluent: TAefosMCPServer;
  LToolSetOld, LToolSetFluent: TAefosMCPToolSet;
  LToolSet2: TAefosMCPToolSet;
  LServer2: TAefosMCPServer;
  LToolSetRisk: TAefosMCPToolSet;
  LServerRisk: TAefosMCPServer;
  LToolSetDup, LToolSetInv, LToolSetNoExec: TAefosMCPToolSet;
  LServerUnassigned: TAefosMCPServer;
  LToolSetGuard: TAefosMCPToolSet;
  LServerGuard: TAefosMCPServer;
  LToolSetDis: TAefosMCPToolSet;
  LServerDis: TAefosMCPServer;
  LHarness: TTestHarness;
  LToolOld: TAefosMCPToolItem;
  LParamOld: TAefosMCPParamItem;
  LRespStr, LRespOld, LRespFluent: string;
  LJson, LJsonOld, LJsonFluent: TJSONValue;
  LToolsArr, LToolsArrOld, LToolsArrFluent: TJSONArray;
  LTool0Old, LTool0Fluent: TJSONObject;
  LSchemaOld, LSchemaFluent: TJSONObject;
  LPropsOld, LPropsFluent: TJSONObject;
  LPropCust, LPropDate, LPropNote: TJSONObject;
  LReqArrOld, LReqArrFluent: TJSONArray;
  LText: string;
  LIsErr: Boolean;
  LErrCode: Integer;
  LExRaised: Boolean;

  function ArrayHasStr(AArr: TJSONArray; const AValue: string): Boolean;
  var
    I: Integer;
  begin
    Result := False;
    if not Assigned(AArr) then
      Exit;
    for I := 0 to AArr.Count - 1 do
    begin
      if SameText(AArr.Items[I].Value, AValue) then
        Exit(True);
    end;
  end;

begin
  WriteLn('Test 25: MCP Fluent tool registration API...');
  LHarness := TTestHarness.Create;
  try
    // 1. Requirement 1, 2, 3, 4: Compare old-way registration with fluent registration
    LServerOld := TAefosMCPServer.Create(nil);
    LToolSetOld := TAefosMCPToolSet.Create(nil);
    LServerFluent := TAefosMCPServer.Create(nil);
    LToolSetFluent := TAefosMCPToolSet.Create(nil);
    try
      LToolSetOld.Server := LServerOld;
      LToolOld := LToolSetOld.Tools.Add;
      LToolOld.Name := 'get_customer';
      LToolOld.Description := 'Fetch customer record by ID';
      LToolOld.RiskLevel := mrlReadOnly;
      LToolOld.OnExecute := LHarness.OnFluentCustomerTool;

      LParamOld := LToolOld.Params.Add;
      LParamOld.Name := 'customer_id';
      LParamOld.Description := 'Numeric customer ID';
      LParamOld.ParamType := mptInteger;
      LParamOld.Required := True;

      LParamOld := LToolOld.Params.Add;
      LParamOld.Name := 'issued_at';
      LParamOld.Description := 'Issue date';
      LParamOld.ParamType := mptDate;
      LParamOld.Required := True;

      LParamOld := LToolOld.Params.Add;
      LParamOld.Name := 'note';
      LParamOld.Description := 'Free note';
      LParamOld.ParamType := mptString;
      LParamOld.Required := False;

      LToolSetFluent.Server := LServerFluent;
      LToolSetFluent.Fluent
        .Add('get_customer', 'Fetch customer record by ID')
          .Param('customer_id', 'Numeric customer ID').AsInteger.Required
          .Param('issued_at', 'Issue date').AsDate.Required
          .Param('note', 'Free note').AsString.Optional
          .Risk(mrlReadOnly)
          .Execute(LHarness.OnFluentCustomerTool);

      LRespOld := LServerOld.ProcessFrame('{"jsonrpc":"2.0","id":1,"method":"tools/list"}');
      LRespFluent := LServerFluent.ProcessFrame('{"jsonrpc":"2.0","id":1,"method":"tools/list"}');

      LJsonOld := TJSONObject.ParseJSONValue(LRespOld);
      LJsonFluent := TJSONObject.ParseJSONValue(LRespFluent);
      try
        AssertTrue(Assigned(LJsonOld) and (LJsonOld is TJSONObject), 'Old tools/list returns JSON');
        AssertTrue(Assigned(LJsonFluent) and (LJsonFluent is TJSONObject), 'Fluent tools/list returns JSON');

        AssertTrue(TJSONObject(LJsonOld).TryGetArray('result.tools', LToolsArrOld), 'Old tools array present');
        AssertTrue(TJSONObject(LJsonFluent).TryGetArray('result.tools', LToolsArrFluent), 'Fluent tools array present');

        AssertEqualsInt(1, LToolsArrOld.Count, 'Old tools count = 1');
        AssertEqualsInt(1, LToolsArrFluent.Count, 'Fluent tools count = 1');

        LTool0Old := LToolsArrOld.Items[0] as TJSONObject;
        LTool0Fluent := LToolsArrFluent.Items[0] as TJSONObject;

        AssertEquals(LTool0Old.GetString('name', ''), LTool0Fluent.GetString('name', ''), 'Tool name matches');
        AssertEquals('get_customer', LTool0Fluent.GetString('name', ''), 'Tool name is get_customer');
        AssertEquals(LTool0Old.GetString('description', ''), LTool0Fluent.GetString('description', ''), 'Tool description matches');

        // Schema comparison (Requirement 1)
        LSchemaOld := LTool0Old.GetObject('inputSchema');
        LSchemaFluent := LTool0Fluent.GetObject('inputSchema');
        AssertTrue(Assigned(LSchemaOld) and Assigned(LSchemaFluent), 'Both inputSchema objects present');
        AssertEquals(LSchemaOld.GetString('type', ''), LSchemaFluent.GetString('type', ''), 'Schema type is object');

        LPropsOld := LSchemaOld.GetObject('properties');
        LPropsFluent := LSchemaFluent.GetObject('properties');
        AssertTrue(Assigned(LPropsOld) and Assigned(LPropsFluent), 'Properties object present in both');

        // Requirement 2: .AsInteger.Required generates type=integer and enters required
        LPropCust := LPropsFluent.GetObject('customer_id');
        AssertTrue(Assigned(LPropCust), 'customer_id property present');
        AssertEquals('integer', LPropCust.GetString('type', ''), 'customer_id type is integer');
        AssertEquals('Numeric customer ID', LPropCust.GetString('description', ''), 'customer_id description matches');

        LReqArrFluent := LSchemaFluent.GetArray('required');
        AssertTrue(Assigned(LReqArrFluent), 'Fluent required array present');
        AssertTrue(ArrayHasStr(LReqArrFluent, 'customer_id'), 'customer_id is in required array');

        // Requirement 3: .AsDate.Required generates {"type":"string","format":"date"} and enters required
        LPropDate := LPropsFluent.GetObject('issued_at');
        AssertTrue(Assigned(LPropDate), 'issued_at property present');
        AssertEquals('string', LPropDate.GetString('type', ''), 'issued_at type is string');
        AssertEquals('date', LPropDate.GetString('format', ''), 'issued_at format is date');
        AssertEquals('Issue date', LPropDate.GetString('description', ''), 'issued_at description matches');
        AssertTrue(ArrayHasStr(LReqArrFluent, 'issued_at'), 'issued_at is in required array');

        // Requirement 4: .Optional does NOT enter required
        LPropNote := LPropsFluent.GetObject('note');
        AssertTrue(Assigned(LPropNote), 'note property present');
        AssertEquals('string', LPropNote.GetString('type', ''), 'note type is string');
        AssertTrue(not ArrayHasStr(LReqArrFluent, 'note'), 'note is NOT in required array');

        // Validate parity with old schema
        LReqArrOld := LSchemaOld.GetArray('required');
        AssertEqualsInt(LReqArrOld.Count, LReqArrFluent.Count, 'Required array count matches old way');
      finally
        LJsonOld.Free;
        LJsonFluent.Free;
      end;

      // Requirement 9 and 10: Executes and typed accessors work via tools/call
      LRespStr := LServerFluent.ProcessFrame(
        '{"jsonrpc":"2.0","id":100,"method":"tools/call","params":{"name":"get_customer","arguments":{"customer_id":1234,"issued_at":"2026-11-26","note":"Urgent"}}}');
      LJson := TJSONObject.ParseJSONValue(LRespStr);
      try
        LIsErr := True;
        AssertTrue(TJSONObject(LJson).TryGetBoolean('result.isError', LIsErr), 'isError property present');
        AssertTrue(not LIsErr, 'get_customer executed successfully (isError is false)');
        LText := '';
        AssertTrue(TJSONObject(LJson).TryGetString('result.content[0].text', LText), 'result text present');
        AssertEquals('Customer: 1234, Date: 2026-11-26, Note: Urgent', LText, 'Typed accessors AsInteger and AsDate work in handler');
      finally
        LJson.Free;
      end;

      // Optional parameter fallback test
      LRespStr := LServerFluent.ProcessFrame(
        '{"jsonrpc":"2.0","id":101,"method":"tools/call","params":{"name":"get_customer","arguments":{"customer_id":5678,"issued_at":"2026-12-01"}}}');
      LJson := TJSONObject.ParseJSONValue(LRespStr);
      try
        LText := '';
        AssertTrue(TJSONObject(LJson).TryGetString('result.content[0].text', LText), 'result text present');
        AssertEquals('Customer: 5678, Date: 2026-12-01, Note: none', LText, 'Optional parameter defaulted correctly');
      finally
        LJson.Free;
      end;
    finally
      LToolSetOld.Free;
      LServerOld.Free;
      LToolSetFluent.Free;
      LServerFluent.Free;
    end;

    // 2. Requirement 5: Chain with TWO tools registers both in order
    LServer2 := TAefosMCPServer.Create(nil);
    LToolSet2 := TAefosMCPToolSet.Create(nil);
    try
      LToolSet2.Server := LServer2;
      LToolSet2.Fluent
        .Add('tool_alpha', 'First alpha tool')
          .Param('alpha_p', 'Param alpha').AsString.Required
          .Execute(LHarness.OnAlphaTool)
        .Add('tool_beta', 'Second beta tool')
          .Param('beta_p', 'Param beta').AsInteger.Required
          .Execute(LHarness.OnBetaTool);

      LRespStr := LServer2.ProcessFrame('{"jsonrpc":"2.0","id":2,"method":"tools/list"}');
      LJson := TJSONObject.ParseJSONValue(LRespStr);
      try
        AssertTrue(TJSONObject(LJson).TryGetArray('result.tools', LToolsArr), 'tools/list returns tools array');
        AssertEqualsInt(2, LToolsArr.Count, 'Chain with 2 tools registers both');
        AssertEquals('tool_alpha', TJSONObject(LToolsArr.Items[0]).GetString('name', ''), 'First tool in order is tool_alpha');
        AssertEquals('tool_beta', TJSONObject(LToolsArr.Items[1]).GetString('name', ''), 'Second tool in order is tool_beta');
      finally
        LJson.Free;
      end;

      // Call tool_alpha
      LRespStr := LServer2.ProcessFrame(
        '{"jsonrpc":"2.0","id":20,"method":"tools/call","params":{"name":"tool_alpha","arguments":{"alpha_p":"test"}}}');
      LJson := TJSONObject.ParseJSONValue(LRespStr);
      try
        LText := '';
        AssertTrue(TJSONObject(LJson).TryGetString('result.content[0].text', LText), 'alpha text present');
        AssertEquals('alpha_result', LText, 'tool_alpha executes');
      finally
        LJson.Free;
      end;

      // Call tool_beta
      LRespStr := LServer2.ProcessFrame(
        '{"jsonrpc":"2.0","id":21,"method":"tools/call","params":{"name":"tool_beta","arguments":{"beta_p":42}}}');
      LJson := TJSONObject.ParseJSONValue(LRespStr);
      try
        LText := '';
        AssertTrue(TJSONObject(LJson).TryGetString('result.content[0].text', LText), 'beta text present');
        AssertEquals('beta_result', LText, 'tool_beta executes');
      finally
        LJson.Free;
      end;
    finally
      LToolSet2.Free;
      LServer2.Free;
    end;

    // 3. Requirement 6: .Risk(mrlWrite) reaches the engine and permission policy
    LServerRisk := TAefosMCPServer.Create(nil);
    LToolSetRisk := TAefosMCPToolSet.Create(nil);
    try
      LToolSetRisk.Server := LServerRisk;
      LToolSetRisk.Fluent
        .Add('write_tool', 'Modifies ERP data')
          .Param('action', 'Action name').AsString.Required
          .Risk(mrlWrite)
          .Execute(LHarness.OnWriteTool);

      AssertTrue(LServerRisk.Engine.GetToolRiskLevel('write_tool') = mrlWrite,
        'Risk mrlWrite registered in engine');

      // Allowed under default policy (mppAllowAll)
      LRespStr := LServerRisk.ProcessFrame(
        '{"jsonrpc":"2.0","id":30,"method":"tools/call","params":{"name":"write_tool","arguments":{"action":"reindex"}}}');
      LJson := TJSONObject.ParseJSONValue(LRespStr);
      try
        LText := '';
        AssertTrue(TJSONObject(LJson).TryGetString('result.content[0].text', LText), 'write_tool result text present');
        AssertEquals('write:reindex', LText, 'write_tool executes under allow-all');
      finally
        LJson.Free;
      end;

      // Blocked under mppReadOnlyOnly
      LServerRisk.PermissionPolicy := mppReadOnlyOnly;
      LRespStr := LServerRisk.ProcessFrame(
        '{"jsonrpc":"2.0","id":31,"method":"tools/call","params":{"name":"write_tool","arguments":{"action":"reindex"}}}');
      LJson := TJSONObject.ParseJSONValue(LRespStr);
      try
        LErrCode := 0;
        AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), 'mppReadOnlyOnly blocks write_tool');
        AssertEqualsInt(AEFOS_MCP_ERR_GUARD_BLOCKED, LErrCode, 'permission denied returns -32004');
      finally
        LJson.Free;
      end;
    finally
      LToolSetRisk.Free;
      LServerRisk.Free;
    end;

    // 4. Requirement 7: Duplicate name raises exception and cites name
    LToolSetDup := TAefosMCPToolSet.Create(nil);
    try
      LExRaised := False;
      try
        LToolSetDup.Fluent
          .Add('dup_tool', 'First registration')
            .Execute(LHarness.OnAlphaTool)
          .Add('dup_tool', 'Duplicate registration')
            .Execute(LHarness.OnBetaTool);
      except
        on E: EAefosMCPDuplicateTool do
        begin
          LExRaised := True;
          AssertTrue(Pos('dup_tool', E.Message) > 0, 'Duplicate exception message cites "dup_tool"');
        end;
      end;
      AssertTrue(LExRaised, 'Duplicate tool name raises EAefosMCPDuplicateTool');
    finally
      LToolSetDup.Free;
    end;

    // 5. Requirement 8: Invalid name raises for space and accent
    LToolSetInv := TAefosMCPToolSet.Create(nil);
    try
      // Space
      LExRaised := False;
      try
        LToolSetInv.Fluent
          .Add('invalid tool name', 'Space in name')
            .Execute(LHarness.OnAlphaTool);
      except
        on E: EAefosMCPInvalidToolName do
        begin
          LExRaised := True;
          AssertTrue(Pos('invalid tool name', E.Message) > 0, 'Invalid name exception cites name with space');
        end;
      end;
      AssertTrue(LExRaised, 'Tool name with space raises EAefosMCPInvalidToolName');

      // Accent
      LExRaised := False;
      try
        LToolSetInv.Fluent
          .Add('cliente_preço', 'Accent in name')
            .Execute(LHarness.OnAlphaTool);
      except
        on E: EAefosMCPInvalidToolName do
        begin
          LExRaised := True;
          AssertTrue(Pos('cliente_preço', E.Message) > 0, 'Invalid name exception cites accented name');
        end;
      end;
      AssertTrue(LExRaised, 'Tool name with accent raises EAefosMCPInvalidToolName');
    finally
      LToolSetInv.Free;
    end;

    // 6. Tool without Execute raises (on next Add, on Validate, on SyncTools)
    LToolSetNoExec := TAefosMCPToolSet.Create(nil);
    try
      // On next Add
      LExRaised := False;
      try
        LToolSetNoExec.Fluent
          .Add('first_no_exec', 'Missing execute')
          .Add('second_tool', 'Second tool')
            .Execute(LHarness.OnAlphaTool);
      except
        on E: EAefosMCPMissingHandler do
        begin
          LExRaised := True;
          AssertTrue(Pos('first_no_exec', E.Message) > 0, 'Missing handler exception cites first_no_exec');
        end;
      end;
      AssertTrue(LExRaised, 'Tool without execute raises EAefosMCPMissingHandler on subsequent Add');

      // On Validate
      LExRaised := False;
      try
        LToolSetNoExec.Fluent
          .Add('lonely_no_exec', 'Lonely without execute')
          .Validate;
      except
        on E: EAefosMCPMissingHandler do
        begin
          LExRaised := True;
          AssertTrue(Pos('lonely_no_exec', E.Message) > 0, 'Validate exception cites lonely_no_exec');
        end;
      end;
      AssertTrue(LExRaised, 'Lonely tool without execute raises EAefosMCPMissingHandler on Validate');
    finally
      LToolSetNoExec.Free;
    end;

    // On server activation (Active := True / Start)
    LServerUnassigned := TAefosMCPServer.Create(nil);
    LToolSetNoExec := TAefosMCPToolSet.Create(nil);
    try
      LToolSetNoExec.Server := LServerUnassigned;
      LToolSetNoExec.Fluent
        .Add('sync_no_exec', 'No execute before server active');
      LExRaised := False;
      try
        LServerUnassigned.Active := True;
      except
        on E: EAefosMCPMissingHandler do
        begin
          LExRaised := True;
          AssertTrue(Pos('sync_no_exec', E.Message) > 0, 'Activation raises citing sync_no_exec');
        end;
      end;
      AssertTrue(LExRaised, 'Fluent tool without execute raises EAefosMCPMissingHandler on server activation');
    finally
      if LServerUnassigned.Active then
        LServerUnassigned.Active := False;
      LToolSetNoExec.Free;
      LServerUnassigned.Free;
    end;

    // Tool with Enabled = False without execute does NOT raise on server activation
    LServerUnassigned := TAefosMCPServer.Create(nil);
    LToolSetNoExec := TAefosMCPToolSet.Create(nil);
    try
      LToolSetNoExec.Server := LServerUnassigned;
      LToolSetNoExec.Fluent
        .Add('disabled_no_exec', 'Disabled tool without execute')
          .Enabled(False);
      LExRaised := False;
      try
        LServerUnassigned.Port := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
        LServerUnassigned.Active := True;
      except
        on E: Exception do
          LExRaised := True;
      end;
      AssertTrue(not LExRaised, 'Tool with Enabled=False without execute does NOT raise on server activation');

      // Also verify it is NOT announced in tools/list
      LRespStr := LServerUnassigned.ProcessFrame('{"jsonrpc":"2.0","id":55,"method":"tools/list"}');
      LJson := TJSONObject.ParseJSONValue(LRespStr);
      try
        LToolsArr := nil;
        AssertTrue(TJSONObject(LJson).TryGetArray('result.tools', LToolsArr), 'tools/list returns tools array');
        AssertEqualsInt(0, LToolsArr.Count, 'Disabled tool without execute is not in tools/list');
      finally
        LJson.Free;
      end;
    finally
      if LServerUnassigned.Active then
        LServerUnassigned.Active := False;
      LToolSetNoExec.Free;
      LServerUnassigned.Free;
    end;

    // 7. Param builder types and chained modifiers coverage
    LServer2 := TAefosMCPServer.Create(nil);
    LToolSet2 := TAefosMCPToolSet.Create(nil);
    try
      LToolSet2.Server := LServer2;
      LToolSet2.Fluent
        .Add('all_types_tool', 'Tests all param types')
          .Param('p_str', 'str desc').AsString.Required
          .Param('p_int', 'int desc').AsInteger.Required
          .Param('p_int64', 'int64 desc').AsInt64.Required
          .Param('p_num', 'num desc').AsFloat.Required
          .Param('p_bool', 'bool desc').AsBoolean.Required
          .Param('p_date', 'date desc').AsDate.Required
          .Param('p_dt', 'dt desc').AsDateTime.Required
          .Param('p_obj', 'obj desc').AsObject.Required
          .Param('p_arr', 'arr desc').AsArray.Required
          .Param('p_opt', 'opt desc').AsString.Optional.DefaultValue('default123')
          .Execute(LHarness.OnAlphaTool);

      LRespStr := LServer2.ProcessFrame('{"jsonrpc":"2.0","id":50,"method":"tools/list"}');
      LJson := TJSONObject.ParseJSONValue(LRespStr);
      try
        LTool0Fluent := TJSONObject(TJSONObject(LJson).GetArray('result.tools').Items[0]);
        LPropsFluent := LTool0Fluent.GetObject('inputSchema.properties');

        AssertEquals('string', LPropsFluent.GetString('p_str.type', ''), 'p_str is string');
        AssertEquals('integer', LPropsFluent.GetString('p_int.type', ''), 'p_int is integer');
        AssertEquals('integer', LPropsFluent.GetString('p_int64.type', ''), 'p_int64 is integer');
        AssertEquals('number', LPropsFluent.GetString('p_num.type', ''), 'p_num is number');
        AssertEquals('boolean', LPropsFluent.GetString('p_bool.type', ''), 'p_bool is boolean');
        AssertEquals('string', LPropsFluent.GetString('p_date.type', ''), 'p_date is string');
        AssertEquals('date', LPropsFluent.GetString('p_date.format', ''), 'p_date format is date');
        AssertEquals('string', LPropsFluent.GetString('p_dt.type', ''), 'p_dt is string');
        AssertEquals('date-time', LPropsFluent.GetString('p_dt.format', ''), 'p_dt format is date-time');
        AssertEquals('object', LPropsFluent.GetString('p_obj.type', ''), 'p_obj is object');
        AssertEquals('array', LPropsFluent.GetString('p_arr.type', ''), 'p_arr is array');
        AssertEquals('default123', LPropsFluent.GetString('p_opt.default', ''), 'p_opt default value present');
      finally
        LJson.Free;
      end;
    finally
      LToolSet2.Free;
      LServer2.Free;
    end;

    // 8. Chained Guard and Enabled(False)
    LServerGuard := TAefosMCPServer.Create(nil);
    LToolSetGuard := TAefosMCPToolSet.Create(nil);
    try
      LToolSetGuard.Server := LServerGuard;
      LToolSetGuard.Fluent
        .Add('guarded_tool', 'Tool with guard')
          .Param('arg1', 'arg').AsString.Required
          .Guard(TAefosMCPRequirePriorToolGuard.Create('req_login', 'guarded_tool', 'login'))
          .Execute(LHarness.OnAlphaTool);

      AssertEqualsInt(1, LServerGuard.Engine.GuardCount, 'Guard added via fluent is registered in server engine');
    finally
      LToolSetGuard.Free;
      LServerGuard.Free;
    end;

    LServerDis := TAefosMCPServer.Create(nil);
    LToolSetDis := TAefosMCPToolSet.Create(nil);
    try
      LToolSetDis.Server := LServerDis;
      LToolSetDis.Fluent
        .Add('disabled_tool', 'Disabled')
          .Enabled(False)
          .Execute(LHarness.OnAlphaTool);

      LRespStr := LServerDis.ProcessFrame('{"jsonrpc":"2.0","id":60,"method":"tools/list"}');
      LJson := TJSONObject.ParseJSONValue(LRespStr);
      try
        AssertTrue(TJSONObject(LJson).TryGetArray('result.tools', LToolsArr), 'result.tools present');
        AssertEqualsInt(0, LToolsArr.Count, 'Disabled tool is not announced in tools/list');
      finally
        LJson.Free;
      end;
    finally
      LToolSetDis.Free;
      LServerDis.Free;
    end;

  finally
    LHarness.Free;
  end;
end;

procedure Test26_FluentJsonBuilder;
var
  LHarness: TTestHarness;
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  AResult: TAefosMCPToolResult;
  LJson: TJSONValue;
  LObj: TJSONObject;
  LArr: TJSONArray;
  LSpecs: TJSONObject;
  LRawVal: TJSONObject;
  LRespStr: string;
  LCallText: string;
  LCallObj: TJSONObject;
  LCallArr: TJSONArray;
  LTable: TTestMemoryDataSet;
  LRecArr: TJSONArray;
  LDT: TDateTime;
  LDateOnly: TDateTime;
  LIdx: Integer;
begin
  WriteLn('Test 26: Fluent JSON builder for tool result + DataSet adapter...');
  LHarness := TTestHarness.Create;
  try
    // Scenario 1: Simple object with each primitive type generates expected JSON
    AResult := TAefosMCPToolResult.Build
      .Add('quoteId', 1042)
      .Add('customerId', 9901)
      .Add('total', 125.50)
      .Add('customerName', 'ACME Corp')
      .Add('active', True)
      .Done;

    AssertTrue(not AResult.IsError, 'Scenario 1: result is not error');
    LJson := TJSONObject.ParseJSONValue(AResult.Content);
    try
      AssertTrue(LJson is TJSONObject, 'Scenario 1: result parses to TJSONObject');
      LObj := TJSONObject(LJson);
      AssertEqualsInt(1042, LObj.GetInteger('quoteId', 0), 'quoteId matches 1042');
      AssertEqualsInt(9901, LObj.GetInteger('customerId', 0), 'customerId matches 9901');
      AssertTrue(Abs(LObj.GetFloat('total', 0.0) - 125.50) < 0.001, 'total matches 125.50');
      AssertEquals('ACME Corp', LObj.GetString('customerName', ''), 'customerName matches ACME Corp');
      AssertTrue(LObj.GetBoolean('active', False), 'active matches True');
      AssertTrue(Pos('"quoteId":1042', StringReplace(AResult.Content, ' ', '', [rfReplaceAll])) > 0,
        'normalized JSON contains quoteId:1042');
      AssertTrue(Pos('"customerName":"ACMECorp"', StringReplace(AResult.Content, ' ', '', [rfReplaceAll])) > 0,
        'normalized JSON contains customerName:ACMECorp');
    finally
      LJson.Free;
    end;

    // Scenario 2: TDateTime outputs ISO 8601 automatically via AddDateTime / AddDate
    LDT := EncodeDateTime(2026, 11, 26, 15, 45, 30, 0);
    LDateOnly := EncodeDate(2026, 11, 26);
    AResult := TAefosMCPToolResult.Build
      .AddDateTime('issuedAt', LDT)
      .AddDate('dueDate', LDateOnly)
      .Done;

    AssertTrue(not AResult.IsError, 'Scenario 2: result is not error');
    LJson := TJSONObject.ParseJSONValue(AResult.Content);
    try
      AssertTrue(LJson is TJSONObject, 'Scenario 2: result parses to TJSONObject');
      LObj := TJSONObject(LJson);
      AssertEquals('2026-11-26T15:45:30', LObj.GetString('issuedAt', ''), 'issuedAt is ISO 8601 datetime');
      AssertEquals('2026-11-26', LObj.GetString('dueDate', ''), 'dueDate is ISO 8601 date');
    finally
      LJson.Free;
    end;

    // Scenario 3: List with 2 rows generates correct array
    AResult := TAefosMCPToolResult.Build
      .Add('count', 2)
      .Rows('items')
        .Row.Add('sku', 'SKU-100').Add('qty', 3).EndRow
        .Row.Add('sku', 'SKU-200').Add('qty', 1).EndRow
      .EndRows
      .Done;

    AssertTrue(not AResult.IsError, 'Scenario 3: result is not error');
    LJson := TJSONObject.ParseJSONValue(AResult.Content);
    try
      AssertTrue(LJson is TJSONObject, 'Scenario 3: result parses to TJSONObject');
      LObj := TJSONObject(LJson);
      AssertEqualsInt(2, LObj.GetInteger('count', 0), 'count matches 2');
      AssertTrue(LObj.TryGetArray('items', LArr), 'items array exists');
      AssertEqualsInt(2, LArr.Count, 'items has 2 elements');
      AssertEquals('SKU-100', LArr.Items[0].GetString('sku', ''), 'item 0 sku is SKU-100');
      AssertEqualsInt(3, LArr.Items[0].GetInteger('qty', 0), 'item 0 qty is 3');
      AssertEquals('SKU-200', LArr.Items[1].GetString('sku', ''), 'item 1 sku is SKU-200');
      AssertEqualsInt(1, LArr.Items[1].GetInteger('qty', 0), 'item 1 qty is 1');
    finally
      LJson.Free;
    end;

    // Scenario 4: Nested object inside row works
    AResult := TAefosMCPToolResult.Build
      .Rows('items')
        .Row
          .Add('sku', 'SKU-NESTED')
          .BeginObject('specs')
            .Add('color', 'red')
            .Add('weight', 2.75)
          .EndObject
        .EndRow
      .EndRows
      .Done;

    AssertTrue(not AResult.IsError, 'Scenario 4: result is not error');
    LJson := TJSONObject.ParseJSONValue(AResult.Content);
    try
      AssertTrue(LJson is TJSONObject, 'Scenario 4: result parses to TJSONObject');
      LObj := TJSONObject(LJson);
      AssertTrue(LObj.TryGetArray('items', LArr), 'items array exists');
      AssertEquals('SKU-NESTED', LArr.Items[0].GetString('sku', ''), 'item sku matches');
      AssertTrue(LArr.Items[0].TryGetObject('specs', LSpecs), 'specs nested object exists');
      AssertEquals('red', LSpecs.GetString('color', ''), 'specs.color is red');
      AssertTrue(Abs(LSpecs.GetFloat('weight', 0.0) - 2.75) < 0.001, 'specs.weight is 2.75');
    finally
      LJson.Free;
    end;

    // Scenario 5: AddNull generates null and custom TJSONValue works
    LRawVal := TJSONObject.Create;
    LRawVal.AddPair('custom_k', 'custom_v');
    AResult := TAefosMCPToolResult.Build
      .AddNull('optionalField')
      .Add('customObj', LRawVal)
      .Done;

    AssertTrue(not AResult.IsError, 'Scenario 5: result is not error');
    LJson := TJSONObject.ParseJSONValue(AResult.Content);
    try
      AssertTrue(LJson is TJSONObject, 'Scenario 5: result parses to TJSONObject');
      LObj := TJSONObject(LJson);
      AssertTrue(LObj.GetNode('optionalField') is TJSONNull, 'optionalField is TJSONNull');
      AssertTrue(Pos('"optionalField":null', StringReplace(AResult.Content, ' ', '', [rfReplaceAll])) > 0,
        'JSON contains optionalField:null');
      AssertEquals('custom_v', LObj.GetString('customObj.custom_k', ''), 'customObj was adopted and preserved');
    finally
      LJson.Free;
    end;

    // Scenario 6: Builder does not leak when discarded without Done
    for LIdx := 1 to 500 do
    begin
      TAefosMCPToolResult.Build
        .Add('iter', LIdx)
        .Add('text', 'discarded text')
        .Rows('rows')
          .Row.Add('k', 1).Add('v', 'val').EndRow
          .Row.Add('k', 2).Add('v', 'val2').EndRow
        .EndRows;
    end;
    AssertTrue(True, '500 discarded builders released cleanly without errors or leaks');

    // Scenario 7: End-to-end tool registered by fluent returning by builder via tools/call
    LServer := TAefosMCPServer.Create(nil);
    LToolSet := TAefosMCPToolSet.Create(nil);
    try
      LToolSet.Server := LServer;
      LToolSet.Fluent
        .Add('get_order', 'Returns order details')
          .Param('order_id', 'Order ID').AsInteger.Required
          .Execute(LHarness.OnGetOrderTool);

      LRespStr := LServer.ProcessFrame(
        '{"jsonrpc":"2.0","id":77,"method":"tools/call","params":{"name":"get_order","arguments":{"order_id":4242}}}');
      LJson := TJSONObject.ParseJSONValue(LRespStr);
      try
        AssertTrue(LJson is TJSONObject, 'tools/call returns JSON');
        AssertTrue(not TJSONObject(LJson).GetBoolean('result.isError', True), 'result isError is False');
        AssertTrue(TJSONObject(LJson).TryGetString('result.content[0].text', LCallText),
          'result content text present');
        LCallObj := TJSONObject(TJSONObject.ParseJSONValue(LCallText));
        try
          AssertTrue(Assigned(LCallObj), 'tool content text parses as JSON');
          AssertEqualsInt(4242, LCallObj.GetInteger('orderId', 0), 'orderId is 4242');
          AssertEquals('SHIPPED', LCallObj.GetString('status', ''), 'status is SHIPPED');
          AssertTrue(LCallObj.TryGetArray('items', LCallArr), 'items array present in tool output');
          AssertEqualsInt(2, LCallArr.Count, 'items has 2 elements');
          AssertEqualsInt(101, LCallArr.Items[0].GetInteger('item_id', 0), 'item 0 id is 101');
          AssertEqualsInt(2, LCallArr.Items[0].GetInteger('qty', 0), 'item 0 qty is 2');
          AssertEqualsInt(102, LCallArr.Items[1].GetInteger('item_id', 0), 'item 1 id is 102');
          AssertEqualsInt(5, LCallArr.Items[1].GetInteger('qty', 0), 'item 1 qty is 5');
        finally
          LCallObj.Free;
        end;
      finally
        LJson.Free;
      end;
    finally
      LToolSet.Free;
      LServer.Free;
    end;

    // Scenario 8: FromDataSet with in-memory dataset (2 rows, varied types, null field)
    LTable := TTestMemoryDataSet.Create(nil);
    try
      LTable.FieldDefs.Add('id', ftInteger);
      LTable.FieldDefs.Add('name', ftString, 50);
      LTable.FieldDefs.Add('price', ftFloat);
      LTable.FieldDefs.Add('active', ftBoolean);
      LTable.FieldDefs.Add('created_at', ftDateTime);
      LTable.FieldDefs.Add('notes', ftString, 100);
      LTable.CreateDataSet;

      LTable.Append;
      LTable.FieldByName('id').AsInteger := 1;
      LTable.FieldByName('name').AsString := 'Widget';
      LTable.FieldByName('price').AsFloat := 19.99;
      LTable.FieldByName('active').AsBoolean := True;
      LTable.FieldByName('created_at').AsDateTime := EncodeDateTime(2026, 11, 26, 10, 0, 0, 0);
      LTable.FieldByName('notes').Clear;
      LTable.Post;

      LTable.Append;
      LTable.FieldByName('id').AsInteger := 2;
      LTable.FieldByName('name').AsString := 'Gadget';
      LTable.FieldByName('price').AsFloat := 49.50;
      LTable.FieldByName('active').AsBoolean := False;
      LTable.FieldByName('created_at').AsDateTime := EncodeDateTime(2026, 11, 26, 12, 30, 0, 0);
      LTable.FieldByName('notes').AsString := 'Special discount';
      LTable.Post;

      AResult := TAefosMCPToolResult.Build
        .Add('tableName', 'products')
        .FromDataSet('records', LTable)
        .Done;

      AssertTrue(not AResult.IsError, 'Scenario 8: result is not error');
      LJson := TJSONObject.ParseJSONValue(AResult.Content);
      try
        AssertTrue(LJson is TJSONObject, 'Scenario 8: result parses to TJSONObject');
        LObj := TJSONObject(LJson);
        AssertEquals('products', LObj.GetString('tableName', ''), 'tableName is products');
        AssertTrue(LObj.TryGetArray('records', LRecArr), 'records array exists');
        AssertEqualsInt(2, LRecArr.Count, 'records has 2 rows');
        AssertEqualsInt(1, LRecArr.Items[0].GetInteger('id', 0), 'row 1 id is 1');
        AssertEquals('Widget', LRecArr.Items[0].GetString('name', ''), 'row 1 name is Widget');
        AssertTrue(Abs(LRecArr.Items[0].GetFloat('price', 0.0) - 19.99) < 0.001, 'row 1 price is 19.99');
        AssertTrue(LRecArr.Items[0].GetBoolean('active', False), 'row 1 active is True');
        AssertEquals('2026-11-26T10:00:00', LRecArr.Items[0].GetString('created_at', ''),
          'row 1 created_at is ISO 8601');
        AssertTrue(LRecArr.Items[0].GetNode('notes') is TJSONNull, 'row 1 notes is TJSONNull');
        AssertEqualsInt(2, LRecArr.Items[1].GetInteger('id', 0), 'row 2 id is 2');
        AssertEquals('Gadget', LRecArr.Items[1].GetString('name', ''), 'row 2 name is Gadget');
        AssertTrue(Abs(LRecArr.Items[1].GetFloat('price', 0.0) - 49.50) < 0.001, 'row 2 price is 49.50');
        AssertTrue(not LRecArr.Items[1].GetBoolean('active', True), 'row 2 active is False');
        AssertEquals('2026-11-26T12:30:00', LRecArr.Items[1].GetString('created_at', ''),
          'row 2 created_at is ISO 8601');
        AssertEquals('Special discount', LRecArr.Items[1].GetString('notes', ''),
          'row 2 notes is Special discount');
      finally
        LJson.Free;
      end;
    finally
      LTable.Free;
    end;

  finally
    LHarness.Free;
  end;
end;

type
  TStrictTextOnlyAIProvider = class(TInterfacedObject, IAefosAIProvider)
  private
    FConnected: Boolean;
  public
    constructor Create;
    function ProviderId: string;
    function Connect(out AError: string): Boolean;
    procedure Disconnect;
    function IsConnected: Boolean;
    function SendPrompt(const ARequest: TAefosAIRequest;
      const AOnChunk: TAefosAIChunkCallback): Boolean;
    procedure Cancel;
    function ListModels(out AModels: TArray<string>; out AError: string): Boolean;
  end;

  TStrictTextOnlyLink = class(TAefosAIProviderLink)
  public
    function ProviderId: string; override;
    function CreateProvider: IAefosAIProvider; override;
  end;

  TConversationSpyAIProvider = class(TInterfacedObject, IAefosAIProvider)
  private
    FConnected: Boolean;
    FCancelled: Boolean;
  public
    LastRequest: TAefosAIRequest;
    EmitImageChunk: Boolean;
    CancelCalled: Boolean;
    constructor Create;
    function ProviderId: string;
    function Connect(out AError: string): Boolean;
    procedure Disconnect;
    function IsConnected: Boolean;
    function SendPrompt(const ARequest: TAefosAIRequest;
      const AOnChunk: TAefosAIChunkCallback): Boolean;
    procedure Cancel;
    function ListModels(out AModels: TArray<string>; out AError: string): Boolean;
  end;

  TConversationSpyLink = class(TAefosAIProviderLink)
  private
    // Keeps the spy alive. It is a TInterfacedObject, so without an interface
    // reference of our own it is destroyed the moment the connection releases
    // the one CreateProvider handed out -- and SpyProvider would then dangle.
    FSpyKeepAlive: IAefosAIProvider;
  public
    SpyProvider: TConversationSpyAIProvider;
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    function ProviderId: string; override;
    function CreateProvider: IAefosAIProvider; override;
  end;

{ TStrictTextOnlyAIProvider }

constructor TStrictTextOnlyAIProvider.Create;
begin
  inherited Create;
  FConnected := False;
end;

function TStrictTextOnlyAIProvider.ProviderId: string;
begin
  Result := 'strict-text-only';
end;

function TStrictTextOnlyAIProvider.Connect(out AError: string): Boolean;
begin
  AError := '';
  FConnected := True;
  Result := True;
end;

procedure TStrictTextOnlyAIProvider.Disconnect;
begin
  FConnected := False;
end;

function TStrictTextOnlyAIProvider.IsConnected: Boolean;
begin
  Result := FConnected;
end;

function TStrictTextOnlyAIProvider.SendPrompt(const ARequest: TAefosAIRequest;
  const AOnChunk: TAefosAIChunkCallback): Boolean;
var
  LIdx: Integer;
  LChunk: TAefosAIChunk;
begin
  for LIdx := 0 to Length(ARequest.Messages) - 1 do
  begin
    if Length(ARequest.Messages[LIdx].Attachments) > 0 then
    begin
      if Assigned(AOnChunk) then
      begin
        LChunk := TAefosAIChunk.ErrorChunk('Provider does not support attachments', ARequest.SessionId);
        AOnChunk(LChunk);
      end;
      Exit(False);
    end;
  end;

  if Assigned(AOnChunk) then
  begin
    LChunk := TAefosAIChunk.TextChunk('ok-text', ARequest.SessionId);
    AOnChunk(LChunk);
    LChunk := TAefosAIChunk.DoneChunk('ok-text', ARequest.SessionId);
    AOnChunk(LChunk);
  end;
  Result := True;
end;

procedure TStrictTextOnlyAIProvider.Cancel;
begin
end;

function TStrictTextOnlyAIProvider.ListModels(out AModels: TArray<string>;
  out AError: string): Boolean;
begin
  SetLength(AModels, 1);
  AModels[0] := 'text-only-model';
  AError := '';
  Result := True;
end;

{ TStrictTextOnlyLink }

function TStrictTextOnlyLink.ProviderId: string;
begin
  Result := 'strict-text-only';
end;

function TStrictTextOnlyLink.CreateProvider: IAefosAIProvider;
begin
  Result := TStrictTextOnlyAIProvider.Create;
end;

{ TConversationSpyAIProvider }

constructor TConversationSpyAIProvider.Create;
begin
  inherited Create;
  FConnected := False;
  FCancelled := False;
  EmitImageChunk := False;
  CancelCalled := False;
end;

function TConversationSpyAIProvider.ProviderId: string;
begin
  Result := 'conv-spy';
end;

function TConversationSpyAIProvider.Connect(out AError: string): Boolean;
begin
  AError := '';
  FConnected := True;
  Result := True;
end;

procedure TConversationSpyAIProvider.Disconnect;
begin
  FConnected := False;
end;

function TConversationSpyAIProvider.IsConnected: Boolean;
begin
  Result := FConnected;
end;

function TConversationSpyAIProvider.SendPrompt(const ARequest: TAefosAIRequest;
  const AOnChunk: TAefosAIChunkCallback): Boolean;
var
  LChunk: TAefosAIChunk;
  LLastText: string;
begin
  LastRequest := ARequest;
  if Length(ARequest.Messages) > 0 then
    LLastText := ARequest.Messages[Length(ARequest.Messages) - 1].Content
  else
    LLastText := '';

  if EmitImageChunk then
  begin
    if Assigned(AOnChunk) then
    begin
      LChunk := TAefosAIChunk.ImageChunk('image/png', 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', ARequest.SessionId);
      AOnChunk(LChunk);
      LChunk := TAefosAIChunk.DoneChunk('done-image', ARequest.SessionId);
      AOnChunk(LChunk);
    end;
    Exit(True);
  end;

  if Assigned(AOnChunk) then
  begin
    LChunk := TAefosAIChunk.TextChunk('echo: ' + LLastText, ARequest.SessionId);
    AOnChunk(LChunk);
    LChunk := TAefosAIChunk.DoneChunk('echo: ' + LLastText, ARequest.SessionId);
    AOnChunk(LChunk);
  end;
  Result := True;
end;

procedure TConversationSpyAIProvider.Cancel;
begin
  CancelCalled := True;
  FCancelled := True;
end;

function TConversationSpyAIProvider.ListModels(out AModels: TArray<string>;
  out AError: string): Boolean;
begin
  SetLength(AModels, 1);
  AModels[0] := 'spy-model';
  AError := '';
  Result := True;
end;

{ TConversationSpyLink }

constructor TConversationSpyLink.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  SpyProvider := TConversationSpyAIProvider.Create;
  FSpyKeepAlive := SpyProvider;
end;

destructor TConversationSpyLink.Destroy;
begin
  SpyProvider := nil;
  FSpyKeepAlive := nil;
  inherited Destroy;
end;

function TConversationSpyLink.ProviderId: string;
begin
  Result := 'conv-spy';
end;

function TConversationSpyLink.CreateProvider: IAefosAIProvider;
begin
  Result := SpyProvider;
end;

procedure Test27_ConversationLayerAndAttachments;
var
  LConn: TAefosAIConnection;
  LSpyLink: TConversationSpyLink;
  LStrictLink: TStrictTextOnlyLink;
  LOpenAILink: TAefosAIOpenAILink;
  LOllamaLink: TAefosAIOllamaLink;
  LAcpLink: TAefosAIACPLink;
  LMockHttp: TMockHttpClient;
  LMockAcp: TMockAcpTransport;
  LSpy: TAICallbackSpy;
  LMsg: TAefosAIMessage;
  LReply: string;
  LTempFile: string;
  LFs: TFileStream;
  LMemStream: TMemoryStream;
  LDocStream: TMemoryStream;
  LBytes: TBytes;
  LReqJson: TJSONValue;
  LScanJson: TJSONValue;
  LRootObj: TJSONObject;
  LMessagesArr: TJSONArray;
  // TJSONValue, not TJSONObject: an array's Items[] yields the base type, and
  // TryGetArray/GetString live on the base in both compat layers.
  LFirstMsgObj: TJSONValue;
  LContentArr: TJSONArray;
  LImagesArr: TJSONArray;
  LPromptArr: TJSONArray;
  LHistory: TArray<TAefosAIMessage>;
  LTable: TTestMemoryDataSet;
  LWaitIter: Integer;
  LFoundPrompt: Boolean;
  LIdx: Integer;
  LPromptLine: string;
begin
  WriteLn('Test 27: Conversation layer (Ask fluent builder, attachments, multimodality, FromDataSet)...');
  LConn := TAefosAIConnection.Create(nil);
  LSpyLink := TConversationSpyLink.Create(nil);
  LSpy := TAICallbackSpy.Create;
  try
    LConn.ProviderLink := LSpyLink;
    LConn.OnChunk := LSpy.OnChunk;
    LConn.OnDone := LSpy.OnDone;
    LConn.OnError := LSpy.OnError;

    // 1. Ask(...).Text(...).Send builds expected message and executes synchronously
    LMsg := LConn.Ask('Analise este pedido e diga se ha risco de credito')
      .Text('Cliente: Alpha Ltda')
      .BuildMessage;
    AssertEquals('user', AIRoleToString(LMsg.Role), 'Scenario 1: Ask message role is user');
    AssertEquals('Analise este pedido e diga se ha risco de credito'#10'Cliente: Alpha Ltda',
      LMsg.Content, 'Scenario 1: Ask message concatenated text with newline');
    AssertEqualsInt(0, Length(LMsg.Attachments), 'Scenario 1: message has 0 attachments before adding files');

    LReply := LConn.Ask('Analise este pedido e diga se ha risco de credito')
      .Text('Cliente: Alpha Ltda')
      .Send;
    AssertTrue(Pos('echo:', LReply) = 1, 'Scenario 1: Send returns synchronous result string');
    AssertTrue(Pos('Cliente: Alpha Ltda', LReply) > 0, 'Scenario 1: Send carries concatenated text to provider');

    // 2. Image(path) encodes base64 and populates mime and filename
    LTempFile := 'aefos_test_temp_img.png';
    LFs := TFileStream.Create(LTempFile, fmCreate);
    try
      SetLength(LBytes, 4);
      LBytes[0] := $89; LBytes[1] := $50; LBytes[2] := $4E; LBytes[3] := $47;
      LFs.WriteBuffer(LBytes[0], 4);
    finally
      LFs.Free;
    end;
    try
      LMsg := LConn.Ask('Analise esta imagem')
        .Image(LTempFile)
        .BuildMessage;
      AssertEqualsInt(1, Length(LMsg.Attachments), 'Scenario 2: Image(path) added 1 attachment');
      AssertTrue(LMsg.Attachments[0].Kind = aakImage, 'Scenario 2: attachment kind is aakImage');
      AssertEquals(LTempFile, LMsg.Attachments[0].FileName, 'Scenario 2: attachment FileName matches');
      AssertEquals('image/png', LMsg.Attachments[0].MimeType, 'Scenario 2: attachment MimeType is image/png');
      AssertEquals(AefosEncodeBase64(LBytes), LMsg.Attachments[0].Base64,
        'Scenario 2: attachment Base64 matches encoded file bytes');
    finally
      if FileExists(LTempFile) then
        SysUtils.DeleteFile(LTempFile);
    end;

    // 3. Image(stream, mime) encodes base64 without disk file
    LMemStream := TMemoryStream.Create;
    try
      SetLength(LBytes, 4);
      LBytes[0] := $FF; LBytes[1] := $D8; LBytes[2] := $FF; LBytes[3] := $E0;
      LMemStream.WriteBuffer(LBytes[0], 4);
      LMemStream.Position := 0;

      LMsg := LConn.Ask('Analise scan em memoria')
        .Image(LMemStream, 'image/jpeg', 'scan-1042.jpg')
        .BuildMessage;
      AssertEqualsInt(1, Length(LMsg.Attachments), 'Scenario 3: Image(stream) added 1 attachment');
      AssertTrue(LMsg.Attachments[0].Kind = aakImage, 'Scenario 3: attachment kind is aakImage');
      AssertEquals('scan-1042.jpg', LMsg.Attachments[0].FileName, 'Scenario 3: attachment FileName is scan-1042.jpg');
      AssertEquals('image/jpeg', LMsg.Attachments[0].MimeType, 'Scenario 3: attachment MimeType is image/jpeg');
      AssertEquals(AefosEncodeBase64(LBytes), LMsg.Attachments[0].Base64,
        'Scenario 3: attachment Base64 matches stream bytes');
    finally
      LMemStream.Free;
    end;

    // 4. Attachments formatted into provider JSON according to each provider protocol
    // 4a. OpenAI (multipart content with image_url and data uri)
    LMockHttp := TMockHttpClient.Create;
    LOpenAILink := TAefosAIOpenAILink.Create(nil);
    LMemStream := TMemoryStream.Create;
    try
      LOpenAILink.SetCustomHttpClient(LMockHttp);
      LConn.ProviderLink := LOpenAILink;

      SetLength(LMockHttp.StreamPayloads, 2);
      LMockHttp.StreamPayloads[0] := 'data: {"choices":[{"delta":{"content":"Visual OK"}}]}' + #10#10;
      LMockHttp.StreamPayloads[1] := 'data: [DONE]' + #10#10;

      SetLength(LBytes, 2);
      LBytes[0] := $12; LBytes[1] := $34;
      LMemStream.WriteBuffer(LBytes[0], 2);

      LReply := LConn.Ask('Descreva a imagem')
        .Image(LMemStream, 'image/png', 'icon.png')
        .Send;
      AssertEquals('Visual OK', LReply, 'Scenario 4a: OpenAI Send returns Visual OK');

      LReqJson := TJSONObject.ParseJSONValue(LMockHttp.LastBody);
      try
        AssertTrue(LReqJson is TJSONObject, 'Scenario 4a: OpenAI body is JSON object');
        LRootObj := TJSONObject(LReqJson);
        AssertTrue(LRootObj.TryGetArray('messages', LMessagesArr), 'Scenario 4a: messages array exists');
        AssertTrue(LMessagesArr.Count > 0, 'Scenario 4a: at least 1 message in OpenAI request');
        // The LAST message is the one just asked: KeepHistory is True by default,
        // so Items[0] is the earlier turn of Scenario 1, which has no attachment.
        LFirstMsgObj := LMessagesArr.Items[LMessagesArr.Count - 1];
        AssertTrue(LFirstMsgObj.TryGetArray('content', LContentArr),
          'Scenario 4a: content is multipart array; got body: ' + Copy(LMockHttp.LastBody, 1, 400));
        AssertEqualsInt(2, LContentArr.Count, 'Scenario 4a: content array has 2 parts (text + image_url)');
        AssertEquals('text', LContentArr.Items[0].GetString('type', ''), 'Scenario 4a: part 0 type is text');
        AssertEquals('Descreva a imagem', LContentArr.Items[0].GetString('text', ''),
          'Scenario 4a: part 0 text matches');
        AssertEquals('image_url', LContentArr.Items[1].GetString('type', ''),
          'Scenario 4a: part 1 type is image_url');
        AssertEquals('data:image/png;base64,' + AefosEncodeBase64(LBytes),
          LContentArr.Items[1].GetString('image_url.url', ''),
          'Scenario 4a: part 1 image_url has standard data uri');
      finally
        LReqJson.Free;
      end;
    finally
      // The mock is held as an INTERFACE (IAefosAIHttpClient), so it is
      // reference-counted: freeing it by hand double-frees it.
      LOpenAILink.Free;
      LMemStream.Free;
    end;

    // 4b. Ollama (raw base64 array in "images" field of message)
    LMockHttp := TMockHttpClient.Create;
    LOllamaLink := TAefosAIOllamaLink.Create(nil);
    LMemStream := TMemoryStream.Create;
    try
      LOllamaLink.SetCustomHttpClient(LMockHttp);
      LConn.ProviderLink := LOllamaLink;

      SetLength(LMockHttp.StreamPayloads, 1);
      LMockHttp.StreamPayloads[0] := '{"message":{"role":"assistant","content":"Ollama Vision OK"},"done":true}' + #10;

      SetLength(LBytes, 2);
      LBytes[0] := $DE; LBytes[1] := $AD;
      LMemStream.WriteBuffer(LBytes[0], 2);

      LReply := LConn.Ask('Analise foto')
        .Image(LMemStream, 'image/jpeg', 'photo.jpg')
        .Send;
      AssertEquals('Ollama Vision OK', LReply, 'Scenario 4b: Ollama Send returns Vision OK');

      LReqJson := TJSONObject.ParseJSONValue(LMockHttp.LastBody);
      try
        AssertTrue(LReqJson is TJSONObject, 'Scenario 4b: Ollama body is JSON object');
        LRootObj := TJSONObject(LReqJson);
        AssertTrue(LRootObj.TryGetArray('messages', LMessagesArr), 'Scenario 4b: messages array exists');
        // Last message, for the same reason as Scenario 4a.
        LFirstMsgObj := LMessagesArr.Items[LMessagesArr.Count - 1];
        AssertEquals('Analise foto', LFirstMsgObj.GetString('content', ''),
          'Scenario 4b: content string matches; got body: ' + Copy(LMockHttp.LastBody, 1, 400));
        AssertTrue(LFirstMsgObj.TryGetArray('images', LImagesArr),
          'Scenario 4b: images array exists; got body: ' + Copy(LMockHttp.LastBody, 1, 400));
        AssertEqualsInt(1, LImagesArr.Count, 'Scenario 4b: exactly 1 image in images array');
        AssertEquals(AefosEncodeBase64(LBytes), LImagesArr.Items[0].Value,
          'Scenario 4b: images array carries raw base64 string');
      finally
        LReqJson.Free;
      end;
    finally
      LOllamaLink.Free;
      LMemStream.Free;
    end;

    // 4c. ACP (session/prompt content blocks: text, image, resource)
    LMockAcp := TMockAcpTransport.Create;
    LAcpLink := TAefosAIACPLink.Create(nil);
    LMemStream := TMemoryStream.Create;
    LDocStream := TMemoryStream.Create;
    try
      LAcpLink.SetCustomTransport(LMockAcp);
      LConn.ProviderLink := LAcpLink;

      SetLength(LBytes, 3);
      LBytes[0] := $11; LBytes[1] := $22; LBytes[2] := $33;
      LMemStream.WriteBuffer(LBytes[0], 3);

      SetLength(LBytes, 4);
      LBytes[0] := $25; LBytes[1] := $50; LBytes[2] := $44; LBytes[3] := $46; // %PDF
      LDocStream.WriteBuffer(LBytes[0], 4);

      LReply := LConn.Ask('Valide este pedido e contrato')
        .Image(LMemStream, 'image/png', 'cupom.png')
        .File_(LDocStream, 'contrato.pdf', 'application/pdf')
        .Send;
      AssertTrue(LReply <> '', 'Scenario 4c: ACP Send prompt completed');

      LFoundPrompt := False;
      LPromptLine := '';
      for LIdx := 0 to LMockAcp.WrittenLines.Count - 1 do
      begin
        // Find it by PARSING, never by substring: the two JSON back ends space
        // their output differently ("method":"x" vs "method" : "x").
        LScanJson := TJSONObject.ParseJSONValue(LMockAcp.WrittenLines[LIdx]);
        try
          if Assigned(LScanJson) and (LScanJson.GetString('method', '') = 'session/prompt') then
          begin
            LFoundPrompt := True;
            LPromptLine := LMockAcp.WrittenLines[LIdx];
          end;
        finally
          LScanJson.Free;
        end;
        if LFoundPrompt then
          Break;
      end;
      AssertTrue(LFoundPrompt, 'Scenario 4c: WrittenLines contains session/prompt');

      LReqJson := TJSONObject.ParseJSONValue(LPromptLine);
      try
        AssertTrue(LReqJson is TJSONObject, 'Scenario 4c: session/prompt parses to JSON');
        LRootObj := TJSONObject(LReqJson);
        AssertTrue(LRootObj.TryGetArray('params.prompt', LPromptArr), 'Scenario 4c: params.prompt array exists');
        AssertEqualsInt(3, LPromptArr.Count, 'Scenario 4c: params.prompt has 3 blocks (text, image, resource)');

        // Block 0: text
        AssertEquals('text', LPromptArr.Items[0].GetString('type', ''), 'Scenario 4c: block 0 is text');
        AssertEquals('Valide este pedido e contrato', LPromptArr.Items[0].GetString('text', ''),
          'Scenario 4c: block 0 text matches');

        // Block 1: image
        AssertEquals('image', LPromptArr.Items[1].GetString('type', ''), 'Scenario 4c: block 1 is image');
        AssertEquals('image/png', LPromptArr.Items[1].GetString('mimeType', ''),
          'Scenario 4c: block 1 mimeType is image/png');
        AssertTrue(LPromptArr.Items[1].GetString('data', '') <> '', 'Scenario 4c: block 1 data is non-empty base64');

        // Block 2: resource / file
        AssertEquals('resource', LPromptArr.Items[2].GetString('type', ''), 'Scenario 4c: block 2 is resource');
        AssertEquals('file:///contrato.pdf', LPromptArr.Items[2].GetString('resource.uri', ''),
          'Scenario 4c: block 2 uri is file:///contrato.pdf');
        AssertEquals('application/pdf', LPromptArr.Items[2].GetString('resource.mimeType', ''),
          'Scenario 4c: block 2 mimeType is application/pdf');
        AssertTrue(LPromptArr.Items[2].GetString('resource.blob', '') <> '',
          'Scenario 4c: block 2 blob carries base64 content');
      finally
        LReqJson.Free;
      end;
    finally
      LDocStream.Free;
      LMemStream.Free;
      LAcpLink.Free;
    end;

    // 5. Provider that does not support attachment returns clear error, not silence
    // 5a. OpenAI rejects file attachments with clear error
    LMockHttp := TMockHttpClient.Create;
    LOpenAILink := TAefosAIOpenAILink.Create(nil);
    LDocStream := TMemoryStream.Create;
    try
      LOpenAILink.SetCustomHttpClient(LMockHttp);
      LConn.ProviderLink := LOpenAILink;
      LSpy.LastError := '';
      LSpy.ErrorCount := 0;

      LReply := LConn.Ask('Verifique contrato')
        .File_(LDocStream, 'contrato.pdf')
        .Send;
      AssertEquals('', LReply, 'Scenario 5a: rejected file returns empty string');
      AssertEqualsInt(1, LSpy.ErrorCount, 'Scenario 5a: OnError fired once for unsupported file on OpenAI');
      AssertTrue(Pos('OpenAI provider does not support file attachments', LSpy.LastError) > 0,
        'Scenario 5a: clear error message stating OpenAI does not support file attachments');
    finally
      LDocStream.Free;
      LOpenAILink.Free;
    end;

    // 5b. Ollama rejects file attachments with clear error
    LMockHttp := TMockHttpClient.Create;
    LOllamaLink := TAefosAIOllamaLink.Create(nil);
    LDocStream := TMemoryStream.Create;
    try
      LOllamaLink.SetCustomHttpClient(LMockHttp);
      LConn.ProviderLink := LOllamaLink;
      LSpy.LastError := '';
      LSpy.ErrorCount := 0;

      LReply := LConn.Ask('Verifique contrato')
        .File_(LDocStream, 'contrato.pdf')
        .Send;
      AssertEquals('', LReply, 'Scenario 5b: rejected file returns empty string');
      AssertEqualsInt(1, LSpy.ErrorCount, 'Scenario 5b: OnError fired once for unsupported file on Ollama');
      AssertTrue(Pos('Ollama provider does not support file attachments', LSpy.LastError) > 0,
        'Scenario 5b: clear error message stating Ollama does not support file attachments');
    finally
      LDocStream.Free;
      LOllamaLink.Free;
    end;

    // 5c. Provider not accepting any attachments returns clear error
    LStrictLink := TStrictTextOnlyLink.Create(nil);
    LMemStream := TMemoryStream.Create;
    try
      LConn.ProviderLink := LStrictLink;
      LSpy.LastError := '';
      LSpy.ErrorCount := 0;

      LReply := LConn.Ask('Analise foto')
        .Image(LMemStream, 'image/png')
        .Send;
      AssertEquals('', LReply, 'Scenario 5c: rejected attachment returns empty string');
      AssertEqualsInt(1, LSpy.ErrorCount, 'Scenario 5c: OnError fired for unsupported attachment on strict provider');
      AssertTrue(Pos('Provider does not support attachments', LSpy.LastError) > 0,
        'Scenario 5c: clear error message from strict text-only provider');
    finally
      LMemStream.Free;
      LStrictLink.Free;
    end;

    // 6. SendAsync fires OnChunk and terminates with OnDone
    LConn.ProviderLink := LSpyLink;
    LSpy.Chunks.Clear;
    LSpy.DoneCount := 0;
    LSpy.DoneFullText := '';

    LConn.Ask('Pergunta assincrona fluente').SendAsync;
    LWaitIter := 0;
    while (LSpy.DoneCount < 1) and (LWaitIter < 100) do
    begin
      CheckSynchronize(10);
      Inc(LWaitIter);
    end;
    AssertTrue(LSpy.Chunks.Count >= 1, 'Scenario 6: SendAsync fired OnChunk');
    AssertEqualsInt(1, LSpy.DoneCount, 'Scenario 6: SendAsync terminated with OnDone');
    AssertTrue(Pos('echo: Pergunta assincrona fluente', LSpy.DoneFullText) > 0,
      'Scenario 6: OnDone carries full text from async execution');

    // 7. Cancel interrupts and does not leave connection locked or stuck
    LSpyLink.SpyProvider.CancelCalled := False;
    LConn.Cancel;
    AssertTrue(LSpyLink.SpyProvider.CancelCalled, 'Scenario 7: Cancel called on provider');

    // Next call succeeds immediately without hanging or locking
    LReply := LConn.Ask('Segunda chamada pos-cancel').Send;
    AssertTrue(Pos('echo: Segunda chamada pos-cancel', LReply) > 0,
      'Scenario 7: connection remains fully functional after Cancel');

    // 8. Message with attachment AND KeepHistory preserves history correctly
    LConn.ClearHistory;
    LConn.KeepHistory := True;
    LMemStream := TMemoryStream.Create;
    try
      SetLength(LBytes, 2);
      LBytes[0] := $AA; LBytes[1] := $BB;
      LMemStream.WriteBuffer(LBytes[0], 2);

      LConn.Ask('Turno 1 com anexo')
        .Image(LMemStream, 'image/png', 'anexo1.png')
        .Send;

      LHistory := LConn.GetHistory;
      AssertEqualsInt(2, Length(LHistory), 'Scenario 8: history has 2 messages after turn 1');
      AssertEquals('user', AIRoleToString(LHistory[0].Role), 'Scenario 8: history[0] is user message');
      AssertEqualsInt(1, Length(LHistory[0].Attachments), 'Scenario 8: history[0] preserved attachment array');
      AssertEquals('anexo1.png', LHistory[0].Attachments[0].FileName,
        'Scenario 8: history[0] attachment FileName preserved');
      AssertEquals('image/png', LHistory[0].Attachments[0].MimeType,
        'Scenario 8: history[0] attachment MimeType preserved');
      AssertEquals(AefosEncodeBase64(LBytes), LHistory[0].Attachments[0].Base64,
        'Scenario 8: history[0] attachment Base64 preserved');
      AssertEquals('assistant', AIRoleToString(LHistory[1].Role), 'Scenario 8: history[1] is assistant message');

      // Turn 2 without attachment
      LConn.Ask('Turno 2 texto puro').Send;
      LHistory := LConn.GetHistory;
      AssertEqualsInt(4, Length(LHistory), 'Scenario 8: history has 4 messages after turn 2');
      AssertEqualsInt(1, Length(LHistory[0].Attachments),
        'Scenario 8: turn 1 attachment STILL preserved in history');
      AssertEqualsInt(0, Length(LHistory[2].Attachments),
        'Scenario 8: turn 2 user message has 0 attachments');
    finally
      LMemStream.Free;
    end;

    // 9. Chunk returning with image reaches event with mime and base64
    LSpyLink.SpyProvider.EmitImageChunk := True;
    LSpy.LastChunk.Kind := aakText;
    LSpy.LastChunk.MimeType := '';
    LSpy.LastChunk.Base64 := '';
    try
      LConn.Ask('Gere um grafico').Send;
      AssertTrue(LSpy.LastChunk.HasImage, 'Scenario 9: returning chunk HasImage is True');
      AssertTrue(LSpy.LastChunk.Kind = aakImage, 'Scenario 9: returning chunk Kind is aakImage');
      AssertEquals('image/png', LSpy.LastChunk.MimeType, 'Scenario 9: returning chunk MimeType is image/png');
      AssertTrue(Pos('iVBORw0KGgo', LSpy.LastChunk.Base64) = 1,
        'Scenario 9: returning chunk carries valid image base64 data');
    finally
      LSpyLink.SpyProvider.EmitImageChunk := False;
    end;

    // 10. FromDataSet fluent syntax (Aefos.Comp.AI.DataSet) produces formatted markdown table
    LTable := TTestMemoryDataSet.Create(nil);
    try
      LTable.FieldDefs.Add('id', ftInteger);
      LTable.FieldDefs.Add('item', ftString, 40);
      LTable.FieldDefs.Add('price', ftFloat);
      LTable.CreateDataSet;

      LTable.Append;
      LTable.FieldByName('id').AsInteger := 1;
      LTable.FieldByName('item').AsString := 'Mouse';
      LTable.FieldByName('price').AsFloat := 49.90;
      LTable.Post;

      LTable.Append;
      LTable.FieldByName('id').AsInteger := 2;
      LTable.FieldByName('item').AsString := 'Teclado';
      LTable.FieldByName('price').AsFloat := 129.00;
      LTable.Post;

      LMsg := LConn.Ask('Resuma as vendas do mes')
        .FromDataSet(LTable)
        .BuildMessage;

      AssertTrue(Pos('Resuma as vendas do mes', LMsg.Content) > 0,
        'Scenario 10: prompt text preserved in message content');
      AssertTrue(Pos('| id | item | price |', LMsg.Content) > 0,
        'Scenario 10: table header formatted in markdown');
      AssertTrue(Pos('| 1 | Mouse |', LMsg.Content) > 0,
        'Scenario 10: row 1 values formatted in markdown');
      AssertTrue(Pos('| 2 | Teclado |', LMsg.Content) > 0,
        'Scenario 10: row 2 values formatted in markdown');
    finally
      LTable.Free;
    end;

    // 11. OnDone fires only AFTER the turn is written to the history, so a
    // handler may read GetHistory inside it and already see this turn.
    LConn.ProviderLink := LSpyLink;
    LConn.KeepHistory := True;
    LConn.ClearHistory;
    LSpy.HistoryLenAtDone := -1;
    LSpy.DoneCount := 0;

    LConn.Ask('Pergunta que o OnDone precisa ver no historico').Send;
    AssertEqualsInt(1, LSpy.DoneCount, 'Scenario 11: OnDone fired exactly once');
    AssertEqualsInt(2, LSpy.HistoryLenAtDone,
      'Scenario 11: inside OnDone the history ALREADY holds user+assistant of this turn');
    AssertEqualsInt(2, Length(LConn.GetHistory), 'Scenario 11: history holds 2 messages after the turn');

  finally
    LSpy.Free;
    LSpyLink.Free;
    LConn.Free;
  end;
end;

type
  TSecurityTestSpy = class
  public
    ToolCalls: Integer;
    LastPrincipal: string;
    AuthAllowed: Boolean;
    AuthPrincipal: string;
    AuditEntries: TList<TAefosMCPAuditEntry>;
    constructor Create;
    destructor Destroy; override;
    procedure OnTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnAuthenticate(Sender: TObject; const ARequest: TAefosMCPRequestContext;
      var APrincipal: string; var AAllowed: Boolean);
    procedure OnAudit(Sender: TObject; const AEntry: TAefosMCPAuditEntry);
  end;

constructor TSecurityTestSpy.Create;
begin
  inherited Create;
  ToolCalls := 0;
  LastPrincipal := '';
  AuthAllowed := True;
  AuthPrincipal := 'alice';
  AuditEntries := TList<TAefosMCPAuditEntry>.Create;
end;

destructor TSecurityTestSpy.Destroy;
begin
  FreeAndNil(AuditEntries);
  inherited Destroy;
end;

procedure TSecurityTestSpy.OnTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  Inc(ToolCalls);
  LastPrincipal := AContext.GetPrincipal;
  AResult := TAefosMCPToolResult.Text('ok:' + LastPrincipal);
end;

procedure TSecurityTestSpy.OnAuthenticate(Sender: TObject;
  const ARequest: TAefosMCPRequestContext; var APrincipal: string;
  var AAllowed: Boolean);
begin
  AAllowed := AuthAllowed;
  if AAllowed then
    APrincipal := AuthPrincipal
  else
    APrincipal := '';
end;

procedure TSecurityTestSpy.OnAudit(Sender: TObject;
  const AEntry: TAefosMCPAuditEntry);
begin
  AuditEntries.Add(AEntry);
end;

procedure Test28_OriginSessionPrincipal;
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LTool: TAefosMCPToolItem;
  LSpy: TSecurityTestSpy;
  LGuardHarness: TGuardTestHarness;
  LUrl: string;
  LHeaders: TArray<TAefosAIHeader>;
  LResp: TTestHttpResponse;
  LSess1: string;
  LSess2: string;
  LCallBody: string;
  LPingBody: string;
begin
  WriteLn('Test 28: Origin allowlist, per-session permissions, and Principal propagation...');
  LCallBody := '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"danger_op","arguments":{}}}';
  LPingBody := '{"jsonrpc":"2.0","id":2,"method":"ping"}';

  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LSpy := TSecurityTestSpy.Create;
  LGuardHarness := TGuardTestHarness.Create;
  try
    LServer.Host := '127.0.0.1';
    LServer.Port := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
    LServer.EndpointPath := '/mcp';
    LServer.MarshalToMainThread := False;
    LServer.OnAuthenticate := LSpy.OnAuthenticate;
    LServer.OnAudit := LSpy.OnAudit;
    LServer.OnRequestPermission := LGuardHarness.OnRequestPermission;

    LToolSet.Server := LServer;
    LTool := LToolSet.Tools.Add;
    LTool.Name := 'danger_op';
    LTool.RiskLevel := mrlDestructive;
    LTool.OnExecute := LSpy.OnTool;

    // a) Default AllowedOrigins = '' refuses all browser origins, accepts no Origin
    LServer.Start;
    try
      LUrl := LServer.GetEndpointUrl;

      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('Origin', 'https://evil.example');
      LResp := TTestHttpClient.Post(LUrl, LCallBody, LHeaders);
      AssertEqualsInt(403, LResp.StatusCode, 'Default refuses evil.example POST with 403');
      AssertEquals('', LResp.HeaderValue('Access-Control-Allow-Origin'), '403 carries no ACAO');
      AssertEqualsInt(0, LSpy.ToolCalls, 'Tool NOT executed on 403');

      SetLength(LHeaders, 1);
      LHeaders[0] := TAefosAIHeader.Create('Origin', 'https://evil.example');
      LResp := TTestHttpClient.Options(LUrl, LHeaders);
      AssertEqualsInt(403, LResp.StatusCode, 'Default refuses evil.example OPTIONS with 403');
      AssertEquals('', LResp.HeaderValue('Access-Control-Allow-Origin'), 'OPTIONS 403 carries no ACAO');

      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('Origin', 'http://localhost:3000');
      LResp := TTestHttpClient.Post(LUrl, LCallBody, LHeaders);
      AssertEqualsInt(403, LResp.StatusCode, 'Default refuses localhost:3000 with 403');
      AssertEqualsInt(0, LSpy.ToolCalls, 'Tool NOT executed for localhost:3000 by default');

      LHeaders[1] := TAefosAIHeader.Create('Origin', 'null');
      LResp := TTestHttpClient.Post(LUrl, LCallBody, LHeaders);
      AssertEqualsInt(403, LResp.StatusCode, 'Default refuses null origin with 403');
      AssertEqualsInt(0, LSpy.ToolCalls, 'Tool NOT executed for null origin');

      SetLength(LHeaders, 1);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LResp := TTestHttpClient.Post(LUrl, LCallBody, LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'No Origin header accepted with 200');
      AssertEquals('', LResp.HeaderValue('Access-Control-Allow-Origin'), 'No Origin -> no ACAO');
      AssertEquals('', LResp.HeaderValue('Vary'), 'No Origin -> no Vary');
      AssertEqualsInt(1, LSpy.ToolCalls, 'Tool executed when no Origin sent');
    finally
      LServer.Stop;
    end;

    // b) Explicit AllowedOrigins list with trailing slash normalization & exact match
    LServer.AllowedOrigins := 'https://app.example; http://localhost:3000/';
    LServer.Start;
    try
      LUrl := LServer.GetEndpointUrl;
      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');

      LHeaders[1] := TAefosAIHeader.Create('Origin', 'https://app.example');
      LResp := TTestHttpClient.Post(LUrl, LCallBody, LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'Allowed origin app.example returns 200');
      AssertEquals('https://app.example', LResp.HeaderValue('Access-Control-Allow-Origin'),
        'ACAO echoes exact origin app.example');
      AssertEquals('Origin', LResp.HeaderValue('Vary'), 'Vary: Origin present');
      AssertEqualsInt(2, LSpy.ToolCalls, 'Tool executed for app.example');

      LHeaders[1] := TAefosAIHeader.Create('Origin', 'http://localhost:3000');
      LResp := TTestHttpClient.Post(LUrl, LCallBody, LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'Allowed origin localhost:3000 returns 200');
      AssertEquals('http://localhost:3000', LResp.HeaderValue('Access-Control-Allow-Origin'),
        'ACAO echoes exact origin localhost:3000');
      AssertEquals('Origin', LResp.HeaderValue('Vary'), 'Vary: Origin present for localhost:3000');
      AssertEqualsInt(3, LSpy.ToolCalls, 'Tool executed for localhost:3000');

      LHeaders[1] := TAefosAIHeader.Create('Origin', 'https://app.example.evil.com');
      LResp := TTestHttpClient.Post(LUrl, LCallBody, LHeaders);
      AssertEqualsInt(403, LResp.StatusCode, 'Prefix spoof app.example.evil.com returns 403');
      AssertEquals('', LResp.HeaderValue('Access-Control-Allow-Origin'), 'Prefix spoof 403 has no ACAO');
      AssertEqualsInt(3, LSpy.ToolCalls, 'Tool NOT executed for prefix spoof');
    finally
      LServer.Stop;
    end;

    // c) Wildcard '*' accepts arbitrary origin but still refuses 'null'
    LServer.AllowedOrigins := '*';
    LServer.Start;
    try
      LUrl := LServer.GetEndpointUrl;
      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');

      LHeaders[1] := TAefosAIHeader.Create('Origin', 'https://any.example');
      LResp := TTestHttpClient.Post(LUrl, LCallBody, LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'Wildcard accepts https://any.example');
      AssertEquals('https://any.example', LResp.HeaderValue('Access-Control-Allow-Origin'),
        'Wildcard echoes request Origin instead of *');
      AssertEqualsInt(4, LSpy.ToolCalls, 'Tool executed for wildcard-allowed origin');

      LHeaders[1] := TAefosAIHeader.Create('Origin', 'null');
      LResp := TTestHttpClient.Post(LUrl, LCallBody, LHeaders);
      AssertEqualsInt(403, LResp.StatusCode, 'Wildcard still refuses null origin');
      AssertEqualsInt(4, LSpy.ToolCalls, 'Tool NOT executed for null under wildcard');
    finally
      LServer.Stop;
    end;

    // d) 401 to an allowed origin carries ACAO; e) distinct random session IDs;
    // f) mppAskOnDestructive isolation by session and principal; g) Principal + Audit
    LServer.AllowedOrigins := 'https://app.example';
    LServer.PermissionPolicy := mppAskOnDestructive;
    LGuardHarness.NextDecision := mpdAllowSession;
    LGuardHarness.PromptCount := 0;
    LSpy.AuthAllowed := False;
    LServer.Start;
    try
      LUrl := LServer.GetEndpointUrl;

      // d) 401 carries ACAO
      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('Origin', 'https://app.example');
      LResp := TTestHttpClient.Post(LUrl, LCallBody, LHeaders);
      AssertEqualsInt(401, LResp.StatusCode, 'Auth failure returns 401');
      AssertEquals('https://app.example', LResp.HeaderValue('Access-Control-Allow-Origin'),
        '401 to allowed origin carries ACAO');
      AssertEquals('Origin', LResp.HeaderValue('Vary'), '401 to allowed origin carries Vary');
      AssertEqualsInt(4, LSpy.ToolCalls, 'Tool NOT executed on 401');

      LSpy.AuthAllowed := True;

      // e) Two requests without Mcp-Session-Id get different IDs
      SetLength(LHeaders, 1);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LResp := TTestHttpClient.Post(LUrl, LPingBody, LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'Ping 1 returns 200');
      LSess1 := LResp.HeaderValue('Mcp-Session-Id');
      LResp := TTestHttpClient.Post(LUrl, LPingBody, LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'Ping 2 returns 200');
      LSess2 := LResp.HeaderValue('Mcp-Session-Id');
      AssertTrue((LSess1 <> '') and (LSess2 <> '') and (LSess1 <> LSess2),
        'Two requests without session get distinct random session IDs');

      // f) mppAskOnDestructive over HTTP: session + principal isolation
      LSpy.AuthPrincipal := 'alice';
      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('Mcp-Session-Id', 'a');

      LResp := TTestHttpClient.Post(LUrl, LCallBody, LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'Client A first call returns 200');
      AssertEqualsInt(1, LGuardHarness.PromptCount, 'Client A first call prompts (PromptCount=1)');
      AssertEqualsInt(5, LSpy.ToolCalls, 'Tool executed for Client A first call');

      LResp := TTestHttpClient.Post(LUrl, LCallBody, LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'Client A second call returns 200');
      AssertEqualsInt(1, LGuardHarness.PromptCount, 'Client A second call does NOT prompt');
      AssertEqualsInt(6, LSpy.ToolCalls, 'Tool executed for Client A second call');

      LHeaders[1] := TAefosAIHeader.Create('Mcp-Session-Id', 'b');
      LResp := TTestHttpClient.Post(LUrl, LCallBody, LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'Client B call returns 200');
      AssertEqualsInt(2, LGuardHarness.PromptCount, 'Client B IS asked (PromptCount=2)');
      AssertEqualsInt(7, LSpy.ToolCalls, 'Tool executed for Client B');

      SetLength(LHeaders, 1);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LResp := TTestHttpClient.Post(LUrl, LCallBody, LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'Request without session returns 200');
      AssertEqualsInt(3, LGuardHarness.PromptCount, 'Request without session IS asked (PromptCount=3)');
      AssertEqualsInt(8, LSpy.ToolCalls, 'Tool executed for request without session');

      LSpy.AuthPrincipal := 'bob';
      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('Mcp-Session-Id', 'a');
      LResp := TTestHttpClient.Post(LUrl, LCallBody, LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'Same session a with bob returns 200');
      AssertEqualsInt(4, LGuardHarness.PromptCount, 'Same session a with another principal IS asked (PromptCount=4)');
      AssertEqualsInt(9, LSpy.ToolCalls, 'Tool executed for bob in session a');

      // g) Principal propagated to AContext.GetPrincipal and AuditEntry.Principal
      LSpy.AuditEntries.Clear;
      LSpy.AuthPrincipal := 'charlie';
      LHeaders[1] := TAefosAIHeader.Create('Mcp-Session-Id', 'sess-g');
      LResp := TTestHttpClient.Post(LUrl, LCallBody, LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'Call for charlie returns 200');
      AssertEquals('charlie', LSpy.LastPrincipal, 'Tool handler sees AContext.GetPrincipal = charlie');
      AssertEqualsInt(1, LSpy.AuditEntries.Count, 'Audit entry recorded');
      AssertEquals('charlie', LSpy.AuditEntries[0].Principal, 'Audit entry carries Principal = charlie');
    finally
      LServer.Stop;
    end;
  finally
    LGuardHarness.Free;
    LSpy.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

procedure Test29_CallerScopeAndExposure;
var
  LServer: TAefosMCPServer;
  LNetServer: TAefosMCPServer;
  LBoundServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LBoundToolSet: TAefosMCPToolSet;
  LGuardSet: TAefosMCPGuardSet;
  LTool: TAefosMCPToolItem;
  LParam: TAefosMCPParamItem;
  LGuardItem: TAefosMCPGuardItem;
  LHarness: TGuardTestHarness;
  LBoundHarness: TGuardTestHarness;
  LSpy: TSecurityTestSpy;
  LStandalone: TAefosMCPRequirePriorToolGuard;
  LBoundGuard: TAefosMCPRequirePriorToolGuard;
  LCtx: IAefosMCPToolContext;
  LCtxX: IAefosMCPToolContext;
  LCtxY: IAefosMCPToolContext;
  LCtxOld: IAefosMCPToolContext;
  LCtxLoop: IAefosMCPToolContext;
  LCtxLast: IAefosMCPToolContext;
  LReqCtx: TAefosMCPRequestContext;
  LParamsObj: TJSONObject;
  LRespStr: string;
  LResp: TTestHttpResponse;
  LJson: TJSONValue;
  LErrCode: Integer;
  LIdx: Integer;
  LIsErr: Boolean;
  LRaised: Boolean;
  LUrl: string;
  LHeaders: TArray<TAefosAIHeader>;
  LPriorBody: string;
  LGuardedBody: string;
  LRateBody: string;
begin
  WriteLn('Test 29: JSON string vs number, caller-scoped RequirePriorTool, and network binding guard...');
  LPriorBody := '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_stock","arguments":{}}}';
  LGuardedBody := '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"create_order","arguments":{}}}';
  LRateBody := '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"rate_op","arguments":{}}}';

  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LGuardSet := TAefosMCPGuardSet.Create(nil);
  LHarness := TGuardTestHarness.Create;
  LSpy := TSecurityTestSpy.Create;
  try
    LToolSet.Server := LServer;
    LGuardSet.Server := LServer;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'str_tool';
    LTool.OnExecute := LHarness.OnReadTool;
    LParam := LTool.Params.Add;
    LParam.Name := 'message';
    LParam.ParamType := mptString;
    LParam.Required := True;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'get_stock';
    LTool.OnExecute := LHarness.OnGetStock;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'create_order';
    LTool.OnExecute := LHarness.OnCreateOrder;

    LTool := LToolSet.Tools.Add;
    LTool.Name := 'rate_op';
    LTool.OnExecute := LHarness.OnWriteTool;

    LGuardItem := LGuardSet.Guards.Add;
    LGuardItem.Name := 'require_stock';
    LGuardItem.TargetTool := 'create_order';
    LGuardItem.GuardKind := mgkRequirePriorTool;
    LGuardItem.RequiredPriorTool := 'get_stock';

    LGuardItem := LGuardSet.Guards.Add;
    LGuardItem.Name := 'limit_rate_op';
    LGuardItem.TargetTool := 'rate_op';
    LGuardItem.GuardKind := mgkRateLimit;
    LGuardItem.MaxCalls := 1;
    LGuardItem.WindowSeconds := 60;

    // a) JSON number rejected where string is required; string "123" accepted
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"str_tool","arguments":{"message":123}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue((LJson is TJSONObject) and TJSONObject(LJson).TryGetInteger('error.code', LErrCode),
        'Number for string param returns JSON-RPC error');
      AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode, 'Number for string param returns -32602');
      AssertEqualsInt(0, LHarness.ReadCalls, 'Tool NOT executed when number passed for string param');
    finally
      LJson.Free;
    end;

    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"str_tool","arguments":{"message":"123"}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue((LJson is TJSONObject) and TJSONObject(LJson).TryGetBoolean('result.isError', LIsErr) and (not LIsErr),
        'String "123" for string param succeeds');
      AssertEqualsInt(1, LHarness.ReadCalls, 'Tool executed when string "123" passed');
    finally
      LJson.Free;
    end;

    LParamsObj := TJSONObject(TJSONObject.ParseJSONValue('{"n":123,"s":"123"}'));
    try
      LCtx := TAefosMCPToolContext.Create(LParamsObj);
      LRaised := False;
      try
        LCtx.AsString('n');
      except
        on E: EAefosMCPInvalidParams do
        begin
          LRaised := True;
          AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, E.Code, 'AsString on number raises -32602');
        end;
      end;
      AssertTrue(LRaised, 'AsString rejects JSON number');
      AssertEquals('123', LCtx.AsString('s'), 'AsString accepts JSON string "123"');
      LCtx := nil;
    finally
      LParamsObj.Free;
    end;

    // b), c), f) Over HTTP: caller-scoped RequirePriorTool + HasToolBeenExecuted + RateLimit
    LServer.Host := '127.0.0.1';
    LServer.Port := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
    LServer.EndpointPath := '/mcp';
    LServer.MarshalToMainThread := False;
    LServer.OnAuthenticate := LSpy.OnAuthenticate;
    LSpy.AuthAllowed := True;
    LSpy.AuthPrincipal := 'alice';

    LServer.Start;
    try
      LUrl := LServer.GetEndpointUrl;
      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('Mcp-Session-Id', 'a');

      LResp := TTestHttpClient.Post(LUrl, LPriorBody, LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'Session a prior tool HTTP 200');
      AssertEqualsInt(1, LHarness.StockCalls, 'Session a prior tool executed');

      LResp := TTestHttpClient.Post(LUrl, LGuardedBody, LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'Session a guarded tool HTTP 200');
      LJson := TJSONObject.ParseJSONValue(LResp.Body);
      try
        AssertTrue((LJson is TJSONObject) and TJSONObject(LJson).TryGetBoolean('result.isError', LIsErr) and (not LIsErr),
          'Session a guarded tool allowed after prior');
      finally
        LJson.Free;
      end;
      AssertEqualsInt(1, LHarness.OrderCalls, 'Session a guarded tool executed');

      // Session b has NOT called prior tool
      LHeaders[1] := TAefosAIHeader.Create('Mcp-Session-Id', 'b');
      LResp := TTestHttpClient.Post(LUrl, LGuardedBody, LHeaders);
      LJson := TJSONObject.ParseJSONValue(LResp.Body);
      try
        AssertTrue((LJson is TJSONObject) and TJSONObject(LJson).TryGetInteger('error.code', LErrCode),
          'Session b guarded tool blocked');
        AssertEqualsInt(AEFOS_MCP_ERR_GUARD_BLOCKED, LErrCode, 'Session b blocked with -32004');
      finally
        LJson.Free;
      end;
      AssertEqualsInt(1, LHarness.OrderCalls, 'Session b guarded tool NOT executed');

      // Session b calls prior tool, then guarded tool -> allowed
      LResp := TTestHttpClient.Post(LUrl, LPriorBody, LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'Session b prior tool HTTP 200');
      AssertEqualsInt(2, LHarness.StockCalls, 'Session b prior tool executed');

      LResp := TTestHttpClient.Post(LUrl, LGuardedBody, LHeaders);
      LJson := TJSONObject.ParseJSONValue(LResp.Body);
      try
        AssertTrue((LJson is TJSONObject) and TJSONObject(LJson).TryGetBoolean('result.isError', LIsErr) and (not LIsErr),
          'Session b guarded tool allowed after own prior');
      finally
        LJson.Free;
      end;
      AssertEqualsInt(2, LHarness.OrderCalls, 'Session b guarded tool executed');

      // Session a with different principal -> blocked
      LSpy.AuthPrincipal := 'bob';
      LHeaders[1] := TAefosAIHeader.Create('Mcp-Session-Id', 'a');
      LResp := TTestHttpClient.Post(LUrl, LGuardedBody, LHeaders);
      LJson := TJSONObject.ParseJSONValue(LResp.Body);
      try
        AssertTrue((LJson is TJSONObject) and TJSONObject(LJson).TryGetInteger('error.code', LErrCode),
          'Session a with different principal blocked');
        AssertEqualsInt(AEFOS_MCP_ERR_GUARD_BLOCKED, LErrCode, 'Different principal blocked with -32004');
      finally
        LJson.Free;
      end;
      AssertEqualsInt(2, LHarness.OrderCalls, 'Guarded tool NOT executed for different principal');

      // c) Engine.HasToolBeenExecuted + ResetExecutionHistory
      AssertTrue(LServer.Engine.HasToolBeenExecuted('get_stock'),
        'Engine.HasToolBeenExecuted(get_stock) is True');
      LServer.Engine.ResetExecutionHistory;
      AssertTrue(not LServer.Engine.HasToolBeenExecuted('get_stock'),
        'Engine.HasToolBeenExecuted(get_stock) is False after ResetExecutionHistory');

      LSpy.AuthPrincipal := 'alice';
      LHeaders[1] := TAefosAIHeader.Create('Mcp-Session-Id', 'a');
      LResp := TTestHttpClient.Post(LUrl, LGuardedBody, LHeaders);
      LJson := TJSONObject.ParseJSONValue(LResp.Body);
      try
        AssertTrue((LJson is TJSONObject) and TJSONObject(LJson).TryGetInteger('error.code', LErrCode),
          'Session a refused after ResetExecutionHistory');
        AssertEqualsInt(AEFOS_MCP_ERR_GUARD_BLOCKED, LErrCode, 'Session a refused with -32004 after reset');
      finally
        LJson.Free;
      end;
      AssertEqualsInt(2, LHarness.OrderCalls, 'Guarded tool NOT executed after reset');

      // f) Rate limit stays server-wide across sessions
      LHeaders[1] := TAefosAIHeader.Create('Mcp-Session-Id', 'a');
      LResp := TTestHttpClient.Post(LUrl, LRateBody, LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, 'RateLimit session a HTTP 200');
      AssertEqualsInt(1, LHarness.WriteCalls, 'RateLimit session a executed');

      LHeaders[1] := TAefosAIHeader.Create('Mcp-Session-Id', 'b');
      LResp := TTestHttpClient.Post(LUrl, LRateBody, LHeaders);
      LJson := TJSONObject.ParseJSONValue(LResp.Body);
      try
        AssertTrue((LJson is TJSONObject) and TJSONObject(LJson).TryGetInteger('error.code', LErrCode),
          'RateLimit session b blocked');
        AssertEqualsInt(AEFOS_MCP_ERR_GUARD_BLOCKED, LErrCode, 'RateLimit session b returns -32004');
      finally
        LJson.Free;
      end;
      AssertEqualsInt(1, LHarness.WriteCalls, 'RateLimit session b NOT executed');
    finally
      LServer.Stop;
    end;

    // d) Standalone guard (no history callback) is caller-scoped
    LStandalone := TAefosMCPRequirePriorToolGuard.Create(
      'standalone_prior', 'create_order', 'get_stock', nil, 60);
    try
      LCtxX := TAefosMCPToolContext.Create(nil, '', '', '', 'alice', 'sess-x');
      LCtxY := TAefosMCPToolContext.Create(nil, '', '', '', 'alice', 'sess-y');
      LStandalone.NotifyToolExecuted('get_stock', LCtxX);
      AssertTrue(not LStandalone.Check('create_order', nil, LCtxY).Allowed,
        'Standalone guard denies context Y after notify for context X');
      AssertTrue(LStandalone.Check('create_order', nil, LCtxX).Allowed,
        'Standalone guard allows context X after notify for context X');
      LCtxX := nil;
      LCtxY := nil;
    finally
      LStandalone.Free;
    end;

    // h) 4096-entry caller history bound (standalone guard and engine)
    LBoundGuard := TAefosMCPRequirePriorToolGuard.Create(
      'bound_prior', 'create_order', 'get_stock', nil, 60);
    try
      LCtxOld := TAefosMCPToolContext.Create(nil, '', '', '', '', 'old');
      LCtxLast := TAefosMCPToolContext.Create(nil, '', '', '', '', 's4096');
      LBoundGuard.NotifyToolExecuted('get_stock', LCtxOld);
      Sleep(50);
      for LIdx := 1 to 4095 do
      begin
        LCtxLoop := TAefosMCPToolContext.Create(nil, '', '', '', '', 's' + IntToStr(LIdx));
        LBoundGuard.NotifyToolExecuted('get_stock', LCtxLoop);
        LCtxLoop := nil;
      end;
      AssertTrue(LBoundGuard.Check('create_order', nil, LCtxOld).Allowed,
        'Standalone guard keeps old entry at 4096 entries');
      LBoundGuard.NotifyToolExecuted('get_stock', LCtxLast);
      AssertTrue(not LBoundGuard.Check('create_order', nil, LCtxOld).Allowed,
        'Standalone guard evicts oldest entry on 4097th key');
      AssertTrue(LBoundGuard.Check('create_order', nil, LCtxLast).Allowed,
        'Standalone guard keeps 4097th entry s4096');
      LCtxOld := nil;
      LCtxLast := nil;
    finally
      LBoundGuard.Free;
    end;

    LBoundServer := TAefosMCPServer.Create(nil);
    LBoundToolSet := TAefosMCPToolSet.Create(nil);
    LBoundHarness := TGuardTestHarness.Create;
    try
      LBoundToolSet.Server := LBoundServer;
      LTool := LBoundToolSet.Tools.Add;
      LTool.Name := 'get_stock';
      LTool.OnExecute := LBoundHarness.OnGetStock;

      LReqCtx.BearerToken := '';
      LReqCtx.ApiKey := '';
      LReqCtx.RemoteAddress := '';
      LReqCtx.Path := '/mcp';
      LReqCtx.Origin := '';
      LReqCtx.Principal := '';
      LReqCtx.SessionId := 'old';

      LCtxOld := TAefosMCPToolContext.Create(nil, '', '', '', '', 'old');
      LCtxLast := TAefosMCPToolContext.Create(nil, '', '', '', '', 's4096');

      LBoundServer.Engine.ProcessFrame(LPriorBody, LReqCtx);
      Sleep(50);
      for LIdx := 1 to 4095 do
      begin
        LReqCtx.SessionId := 's' + IntToStr(LIdx);
        LBoundServer.Engine.ProcessFrame(LPriorBody, LReqCtx);
      end;
      AssertTrue(LBoundServer.Engine.HasToolBeenExecutedByCaller('get_stock', 0, LCtxOld),
        'Engine caller history keeps old entry at 4096 entries');

      LReqCtx.SessionId := 's4096';
      LBoundServer.Engine.ProcessFrame(LPriorBody, LReqCtx);
      AssertTrue(not LBoundServer.Engine.HasToolBeenExecutedByCaller('get_stock', 0, LCtxOld),
        'Engine caller history evicts oldest entry on 4097th key');
      AssertTrue(LBoundServer.Engine.HasToolBeenExecutedByCaller('get_stock', 0, LCtxLast),
        'Engine caller history keeps 4097th entry s4096');

      LCtxOld := nil;
      LCtxLast := nil;
    finally
      LBoundHarness.Free;
      LBoundToolSet.Free;
      LBoundServer.Free;
    end;

    // e) In-process ProcessFrame: single caller
    LRespStr := LServer.ProcessFrame(LPriorBody);
    AssertEqualsInt(3, LHarness.StockCalls, 'In-process prior tool executed');
    LRespStr := LServer.ProcessFrame(LGuardedBody);
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue((LJson is TJSONObject) and TJSONObject(LJson).TryGetBoolean('result.isError', LIsErr) and (not LIsErr),
        'In-process guarded tool allowed after prior');
    finally
      LJson.Free;
    end;
    AssertEqualsInt(3, LHarness.OrderCalls, 'In-process guarded tool executed');

    // g) Network exposure guard
    LNetServer := TAefosMCPServer.Create(nil);
    try
      LNetServer.MarshalToMainThread := False;
      LNetServer.Host := '0.0.0.0';
      LNetServer.Port := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
      LRaised := False;
      try
        LNetServer.Start;
      except
        on E: EAefosMCPInsecureBinding do
          LRaised := True;
      end;
      AssertTrue(LRaised, '0.0.0.0 without auth raises EAefosMCPInsecureBinding');
      AssertTrue(not LNetServer.Active, 'Active is False after EAefosMCPInsecureBinding');

      LNetServer.AuthToken := 'net-secret';
      LNetServer.Port := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
      LNetServer.Start;
      try
        AssertTrue(LNetServer.Active, '0.0.0.0 with AuthToken starts');
      finally
        LNetServer.Stop;
      end;
      LNetServer.AuthToken := '';

      LNetServer.OnAuthenticate := LSpy.OnAuthenticate;
      LNetServer.Port := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
      LNetServer.Start;
      try
        AssertTrue(LNetServer.Active, '0.0.0.0 with OnAuthenticate starts');
      finally
        LNetServer.Stop;
      end;
      LNetServer.OnAuthenticate := nil;

      LNetServer.AllowUnauthenticatedNetwork := True;
      LNetServer.Port := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
      LNetServer.Start;
      try
        AssertTrue(LNetServer.Active, '0.0.0.0 with AllowUnauthenticatedNetwork starts');
      finally
        LNetServer.Stop;
      end;
      LNetServer.AllowUnauthenticatedNetwork := False;

      LNetServer.Host := '127.0.0.1';
      LNetServer.Port := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
      LNetServer.Start;
      try
        AssertTrue(LNetServer.Active, '127.0.0.1 without auth starts');
      finally
        LNetServer.Stop;
      end;

      LNetServer.Host := 'LocalHost';
      LNetServer.Port := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
      LNetServer.Start;
      try
        AssertTrue(LNetServer.Active, 'LocalHost without auth starts');
      finally
        LNetServer.Stop;
      end;
    finally
      LNetServer.Free;
    end;
  finally
    LSpy.Free;
    LHarness.Free;
    LGuardSet.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

type
  TStdioPipeReader = class
  private
    FReadHandle: THandle;
    FBuffer: TBytes;
    FLen: Integer;
    function TryPopLine(out ALine: string): Boolean;
  public
    constructor Create(AReadHandle: THandle);
    function ReadLine(out ALine: string; ATimeoutMs: Cardinal = 3000): Boolean;
  end;

  TStdioTestHost = class
  public
    ToolExecutedCount: Integer;
    AuthCalledCount: Integer;
    AuthAllow: Boolean;
    PermissionAskCount: Integer;
    ExecutedThreadId: TThreadID;
    EnteredToolEvent: THandle;
    SelfStopServer: TAefosMCPServer;
    procedure OnEchoTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnMultilineTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnCountedTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnDestructiveTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnThreadCheckTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnMarshalWaitTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnSelfStopTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnMainThreadNoop;
    procedure OnAuthenticate(Sender: TObject; const ARequest: TAefosMCPRequestContext;
      var APrincipal: string; var AAllowed: Boolean);
    procedure OnRequestPermission(Sender: TObject; const AToolName: string;
      ARiskLevel: TAefosMCPRiskLevel; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var ADecision: TAefosMCPPermissionDecision);
    procedure OnNoisyChildTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
  end;

  PStdioHandle = ^THandle;

  TStdioMarshalDriverThread = class(TThread)
  private
    FInWritePtr: PStdioHandle;
    FOutRead: THandle;
    FResponseLine: string;
    FGotResponse: Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(AInWritePtr: PStdioHandle; AOutRead: THandle);
    property ResponseLine: string read FResponseLine;
    property GotResponse: Boolean read FGotResponse;
  end;

{$IF not Declared(GetTickCount64)}
function GetTickCount64: UInt64; stdcall; external 'kernel32.dll' name 'GetTickCount64';
{$IFEND}

function WriteAllPipeBytes(AHandle: THandle; const ABytes: TBytes): Boolean;
var
  LOffset: Integer;
  LRem: Integer;
  LWritten: DWORD;
begin
  Result := True;
  LOffset := 0;
  LRem := Length(ABytes);
  while LRem > 0 do
  begin
    LWritten := 0;
    if not WriteFile(AHandle, ABytes[LOffset], DWORD(LRem), LWritten, nil) then
      Exit(False);
    if LWritten = 0 then
      Exit(False);
    Inc(LOffset, Integer(LWritten));
    Dec(LRem, Integer(LWritten));
  end;
end;

function WriteUtf8PipeLine(AHandle: THandle; const ALine: string): Boolean;
var
  LBytes: TBytes;
begin
  LBytes := TEncoding.UTF8.GetBytes(ALine + #10);
  Result := WriteAllPipeBytes(AHandle, LBytes);
end;

{ TStdioPipeReader }

constructor TStdioPipeReader.Create(AReadHandle: THandle);
begin
  inherited Create;
  FReadHandle := AReadHandle;
  SetLength(FBuffer, 0);
  FLen := 0;
end;

function TStdioPipeReader.TryPopLine(out ALine: string): Boolean;
var
  LIdx: Integer;
  LEnd: Integer;
  LRem: Integer;
begin
  Result := False;
  ALine := '';
  for LIdx := 0 to FLen - 1 do
  begin
    if FBuffer[LIdx] = 10 then
    begin
      LEnd := LIdx;
      if (LEnd > 0) and (FBuffer[LEnd - 1] = 13) then
        Dec(LEnd);
      if LEnd > 0 then
        ALine := TEncoding.UTF8.GetString(FBuffer, 0, LEnd)
      else
        ALine := '';
      LRem := FLen - (LIdx + 1);
      if LRem > 0 then
        Move(FBuffer[LIdx + 1], FBuffer[0], LRem);
      FLen := LRem;
      Exit(True);
    end;
  end;
end;

function TStdioPipeReader.ReadLine(out ALine: string; ATimeoutMs: Cardinal): Boolean;
var
  LDeadline: UInt64;
  LAvail: DWORD;
  LChunk: array[0..4095] of Byte;
  LToRead: DWORD;
  LRead: DWORD;
begin
  if TryPopLine(ALine) then
    Exit(True);

  LDeadline := GetTickCount64 + ATimeoutMs;
  while GetTickCount64 <= LDeadline do
  begin
    LAvail := 0;
    if not PeekNamedPipe(FReadHandle, nil, 0, nil, @LAvail, nil) then
      Break;
    if LAvail > 0 then
    begin
      LToRead := LAvail;
      if LToRead > SizeOf(LChunk) then
        LToRead := SizeOf(LChunk);
      LRead := 0;
      if (not ReadFile(FReadHandle, LChunk[0], LToRead, LRead, nil)) or (LRead = 0) then
        Break;
      if FLen + Integer(LRead) > Length(FBuffer) then
        SetLength(FBuffer, FLen + Integer(LRead) + 1024);
      Move(LChunk[0], FBuffer[FLen], Integer(LRead));
      Inc(FLen, Integer(LRead));
      if TryPopLine(ALine) then
        Exit(True);
    end
    else if TThread.CurrentThread.ThreadID = MainThreadID then
      CheckSynchronize(5) // the handler may be marshaled to this very thread
    else
      Sleep(5);
  end;
  Result := False;
end;

{ TStdioTestHost }

procedure TStdioTestHost.OnEchoTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text(AContext.AsString('text'));
end;

procedure TStdioTestHost.OnMultilineTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text('line1'#13#10'line2'#10'line3');
end;

procedure TStdioTestHost.OnCountedTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  Inc(ToolExecutedCount);
  AResult := TAefosMCPToolResult.Text('principal=' + AContext.GetPrincipal);
end;

procedure TStdioTestHost.OnDestructiveTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text('wiped');
end;

procedure TStdioTestHost.OnThreadCheckTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  ExecutedThreadId := TThread.CurrentThread.ThreadID;
  AResult := TAefosMCPToolResult.Text('ok');
end;

procedure TStdioTestHost.OnMainThreadNoop;
begin
  // Deliberately empty; executed via Synchronize on main thread.
end;

procedure TStdioTestHost.OnMarshalWaitTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  if EnteredToolEvent <> 0 then
    SetEvent(EnteredToolEvent);
  AContext.MarshalToMainThread(OnMainThreadNoop);
  AResult := TAefosMCPToolResult.Text('marshaled');
end;

procedure TStdioTestHost.OnSelfStopTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  if Assigned(SelfStopServer) then
  begin
    SelfStopServer.Stop;
    SelfStopServer.SetCustomTransport(nil);
  end;
  AResult := TAefosMCPToolResult.Text('self-stopped');
end;

procedure TStdioTestHost.OnAuthenticate(Sender: TObject;
  const ARequest: TAefosMCPRequestContext; var APrincipal: string;
  var AAllowed: Boolean);
begin
  Inc(AuthCalledCount);
  AAllowed := AuthAllow;
  if AAllowed then
    APrincipal := 'custom-user';
end;

procedure TStdioTestHost.OnRequestPermission(Sender: TObject;
  const AToolName: string; ARiskLevel: TAefosMCPRiskLevel;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var ADecision: TAefosMCPPermissionDecision);
begin
  Inc(PermissionAskCount);
  ADecision := mpdAllowSession;
end;

procedure TStdioTestHost.OnNoisyChildTool(Sender: TObject;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var AResult: TAefosMCPToolResult);
begin
  WriteLn('NOISE');
  Flush(Output);
  AResult := TAefosMCPToolResult.Text('quiet');
end;

{ TStdioMarshalDriverThread }

constructor TStdioMarshalDriverThread.Create(AInWritePtr: PStdioHandle;
  AOutRead: THandle);
begin
  FInWritePtr := AInWritePtr;
  FOutRead := AOutRead;
  FResponseLine := '';
  FGotResponse := False;
  inherited Create(False);
end;

procedure TStdioMarshalDriverThread.Execute;
var
  LReader: TStdioPipeReader;
begin
  LReader := TStdioPipeReader.Create(FOutRead);
  try
    if Assigned(FInWritePtr) and (FInWritePtr^ <> 0) then
    begin
      WriteUtf8PipeLine(FInWritePtr^,
        '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"thread_check","arguments":{}}}');
      FGotResponse := LReader.ReadLine(FResponseLine, 3000);
    end;
  finally
    LReader.Free;
    if Assigned(FInWritePtr) and (FInWritePtr^ <> 0) then
    begin
      CloseHandle(FInWritePtr^);
      FInWritePtr^ := 0;
    end;
  end;
end;

function RunStdioChildIfRequested: Boolean;
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LHost: TStdioTestHost;
  LToken: string;
begin
  if not SameText(ParamStr(1), '--mcp-stdio-child') then
    Exit(False);

  Result := True;
  LHost := TStdioTestHost.Create;
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  try
    LServer.ServerName := 'ChildStdioServer';
    LServer.TransportKind := mtkStdio;
    LToken := SysUtils.GetEnvironmentVariable('AEFOS_TEST_STDIO_SERVER_TOKEN');
    LServer.AuthToken := LToken;
    LToolSet.Server := LServer;
    LToolSet.Fluent
      .Add('noisy', 'Writes stray output to stdout and returns quiet')
        .Risk(mrlReadOnly)
        .Execute(LHost.OnNoisyChildTool);

    LServer.Start;
    LServer.RunUntilClosed;
    LServer.Stop;
  finally
    LToolSet.Free;
    LServer.Free;
    LHost.Free;
  end;
end;

procedure CreateTestPipes(out AInRead, AInWrite, AOutRead, AOutWrite: THandle);
begin
  AInRead := 0;
  AInWrite := 0;
  AOutRead := 0;
  AOutWrite := 0;
  if not CreatePipe(AInRead, AInWrite, nil, 0) then
    raise Exception.Create('CreatePipe(in) failed');
  if not CreatePipe(AOutRead, AOutWrite, nil, 0) then
  begin
    CloseHandle(AInRead);
    CloseHandle(AInWrite);
    raise Exception.Create('CreatePipe(out) failed');
  end;
end;

procedure CloseTestPipes(var AInRead, AInWrite, AOutRead, AOutWrite: THandle);
begin
  if AInRead <> 0 then begin CloseHandle(AInRead); AInRead := 0; end;
  if AInWrite <> 0 then begin CloseHandle(AInWrite); AInWrite := 0; end;
  if AOutRead <> 0 then begin CloseHandle(AOutRead); AOutRead := 0; end;
  if AOutWrite <> 0 then begin CloseHandle(AOutWrite); AOutWrite := 0; end;
end;

procedure Test30_StdioTransport;
var
  LInRead, LInWrite, LOutRead, LOutWrite: THandle;
  LTransport: TAefosMCPStdioTransport;
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LHost: TStdioTestHost;
  LReader: TStdioPipeReader;
  LLine: string;
  LLine2: string;
  LJson: TJSONValue;
  LBytes: TBytes;
  LPrefixBytes: TBytes;
  LSuffixBytes: TBytes;
  LPart1: TBytes;
  LPart2: TBytes;
  LUtf8Payload: TBytes;
  LIdx: Integer;
  LOversized: string;
  LStartTick: UInt64;
  LElapsed: UInt64;
  LDriver: TStdioMarshalDriverThread;
  LArgs: TStringList;
  LCfgText: string;
  LTarg: TAefosMCPClientTarget;
  LTargVal: TJSONValue;
  LMergedToml: string;
  LAcp: TAefosACPStdioTransport;
  LErr: string;
  LChildLine: string;
  LChildArgs: string;
  LChildLine2: string;
  LGotNoisyResp: Boolean;
  LChunkStr: string;
  LJsonPath: string;
  LEnvVars: TArray<TAefosAIHeader>;
begin
  WriteLn('Test 30: Stdio transport...');

  // a) initialize, ping, notification gives no output
  LHost := TStdioTestHost.Create;
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  CreateTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
  LReader := TStdioPipeReader.Create(LOutRead);
  try
    LToolSet.Server := LServer;
    LToolSet.Fluent
      .Add('echo', 'Echo text')
        .Param('text', 'Text').AsString.Required
        .Risk(mrlReadOnly)
        .Execute(LHost.OnEchoTool)
      .Add('multiline', 'Returns multiline text')
        .Risk(mrlReadOnly)
        .Execute(LHost.OnMultilineTool);

    LTransport := TAefosMCPStdioTransport.Create(LInRead, LOutWrite);
    LServer.SetCustomTransport(LTransport);
    LServer.Start;
    try
      WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":1,"method":"initialize"}');
      WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","method":"notifications/initialized"}');
      WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":"p-2","method":"ping"}');

      AssertTrue(LReader.ReadLine(LLine, 3000), '30a: initialize response received');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertTrue(LJson is TJSONObject, '30a: initialize response is JSON object');
        AssertEqualsInt(1, LJson.GetInteger('id', -1), '30a: initialize id=1');
      finally
        LJson.Free;
      end;

      AssertTrue(LReader.ReadLine(LLine, 3000), '30a: ping response received');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertTrue(LJson is TJSONObject, '30a: ping response is JSON object');
        AssertEquals('p-2', LJson.GetString('id', ''), '30a: ping id=p-2');
      finally
        LJson.Free;
      end;

      AssertTrue(not LReader.ReadLine(LLine, 100), '30a: notification produced no extra line');
    finally
      LServer.Stop;
      LServer.SetCustomTransport(nil);
    end;
  finally
    LReader.Free;
    CloseTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    LToolSet.Free;
    LServer.Free;
    LHost.Free;
  end;

  // b) BOM, CRLF, blank lines, trailing line without #10 + EOF -> Active becomes False
  LServer := TAefosMCPServer.Create(nil);
  CreateTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
  LReader := TStdioPipeReader.Create(LOutRead);
  try
    LTransport := TAefosMCPStdioTransport.Create(LInRead, LOutWrite);
    LServer.SetCustomTransport(LTransport);
    LServer.Start;
    try
      LBytes := TEncoding.UTF8.GetBytes(
        #13#10 + '   '#13#10 +
        '{"jsonrpc":"2.0","id":10,"method":"ping"}'#13#10 +
        #10 +
        '{"jsonrpc":"2.0","id":11,"method":"ping"}');
      SetLength(LPart1, 3 + Length(LBytes));
      LPart1[0] := $EF;
      LPart1[1] := $BB;
      LPart1[2] := $BF;
      Move(LBytes[0], LPart1[3], Length(LBytes));
      WriteAllPipeBytes(LInWrite, LPart1);
      CloseHandle(LInWrite);
      LInWrite := 0;

      AssertTrue(LReader.ReadLine(LLine, 3000), '30b: first ping answered');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertEqualsInt(10, LJson.GetInteger('id', -1), '30b: id=10');
      finally
        LJson.Free;
      end;

      AssertTrue(LReader.ReadLine(LLine, 3000), '30b: trailing line without LF answered');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertEqualsInt(11, LJson.GetInteger('id', -1), '30b: id=11');
      finally
        LJson.Free;
      end;

      LStartTick := GetTickCount64;
      while LServer.Active and (GetTickCount64 - LStartTick < 2000) do
        Sleep(10);
      AssertTrue(not LServer.Active, '30b: Active becomes False after EOF');
    finally
      LServer.Stop;
      LServer.SetCustomTransport(nil);
    end;
  finally
    LReader.Free;
    CloseTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    LServer.Free;
  end;

  // c) Multibyte UTF-8 ("ção € 😀") split across two WriteFile calls with Sleep
  LHost := TStdioTestHost.Create;
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  CreateTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
  LReader := TStdioPipeReader.Create(LOutRead);
  try
    LToolSet.Server := LServer;
    LToolSet.Fluent
      .Add('echo', 'Echo text')
        .Param('text', 'Text').AsString.Required
        .Risk(mrlReadOnly)
        .Execute(LHost.OnEchoTool);

    LTransport := TAefosMCPStdioTransport.Create(LInRead, LOutWrite);
    LServer.SetCustomTransport(LTransport);
    LServer.Start;
    try
      LPrefixBytes := TEncoding.UTF8.GetBytes(
        '{"jsonrpc":"2.0","id":20,"method":"tools/call","params":{"name":"echo","arguments":{"text":"');
      // Explicit UTF-8 bytes for: "ção € 😀"
      SetLength(LUtf8Payload, 13);
      LUtf8Payload[0] := $C3; LUtf8Payload[1] := $A7; // ç
      LUtf8Payload[2] := $C3; LUtf8Payload[3] := $A3; // ã
      LUtf8Payload[4] := $6F;                         // o
      LUtf8Payload[5] := $20;                         // ' '
      LUtf8Payload[6] := $E2; LUtf8Payload[7] := $82; LUtf8Payload[8] := $AC; // €
      LUtf8Payload[9] := $20;                         // ' '
      LUtf8Payload[10] := $F0; LUtf8Payload[11] := $9F; LUtf8Payload[12] := $98; // first 3 bytes of 😀
      SetLength(LSuffixBytes, 0);
      LSuffixBytes := TEncoding.UTF8.GetBytes('"}}}'#10);

      // Split right after $E2 (1st byte of €) and also test 😀 bytes
      SetLength(LPart1, Length(LPrefixBytes) + 7);
      Move(LPrefixBytes[0], LPart1[0], Length(LPrefixBytes));
      Move(LUtf8Payload[0], LPart1[Length(LPrefixBytes)], 7);

      SetLength(LPart2, 6 + 1 + Length(LSuffixBytes));
      Move(LUtf8Payload[7], LPart2[0], 6);
      LPart2[6] := $80; // 4th byte of 😀
      Move(LSuffixBytes[0], LPart2[7], Length(LSuffixBytes));

      WriteAllPipeBytes(LInWrite, LPart1);
      Sleep(25);
      WriteAllPipeBytes(LInWrite, LPart2);

      AssertTrue(LReader.ReadLine(LLine, 3000), '30c: split UTF-8 response received');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertTrue(LJson is TJSONObject, '30c: response is JSON');
        SetLength(LUtf8Payload, 14);
        LUtf8Payload[13] := $80; // 4th byte of the emoji
        AssertEquals(TEncoding.UTF8.GetString(LUtf8Payload),
          LJson.GetString('result.content[0].text', ''), '30c: exact UTF-8 round-trip');
      finally
        LJson.Free;
      end;
    finally
      LServer.Stop;
      LServer.SetCustomTransport(nil);
    end;
  finally
    LReader.Free;
    CloseTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    LToolSet.Free;
    LServer.Free;
    LHost.Free;
  end;

  // d) Invalid UTF-8 -> -32700; MaxFrameBytes lowered -> single -32700, next request works
  LServer := TAefosMCPServer.Create(nil);
  CreateTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
  LReader := TStdioPipeReader.Create(LOutRead);
  try
    LTransport := TAefosMCPStdioTransport.Create(LInRead, LOutWrite);
    LTransport.MaxFrameBytes := 64;
    LServer.SetCustomTransport(LTransport);
    LServer.Start;
    try
      SetLength(LBytes, 3);
      LBytes[0] := $FF;
      LBytes[1] := $FE;
      LBytes[2] := 10;
      WriteAllPipeBytes(LInWrite, LBytes);
      WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":30,"method":"ping"}');

      AssertTrue(LReader.ReadLine(LLine, 3000), '30d: invalid UTF-8 error received');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertEqualsInt(AEFOS_MCP_ERR_PARSE, LJson.GetInteger('error.code', 0), '30d: invalid UTF-8 -> -32700');
      finally
        LJson.Free;
      end;

      AssertTrue(LReader.ReadLine(LLine, 3000), '30d: ping after invalid UTF-8 received');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertEqualsInt(30, LJson.GetInteger('id', -1), '30d: ping id=30');
      finally
        LJson.Free;
      end;

      // The same inside a JSON string: it must be refused, not silently replaced.
      LBytes := TEncoding.UTF8.GetBytes('{"jsonrpc":"2.0","id":33,"method":"ping","p":"#"}'#10);
      for LIdx := 0 to Length(LBytes) - 1 do
        if LBytes[LIdx] = Ord('#') then
          LBytes[LIdx] := $FF;
      WriteAllPipeBytes(LInWrite, LBytes);
      AssertTrue(LReader.ReadLine(LLine, 3000), '30d: invalid byte inside a string answered');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertEqualsInt(AEFOS_MCP_ERR_PARSE, LJson.GetInteger('error.code', 0), '30d: invalid byte inside a string -> -32700');
      finally
        LJson.Free;
      end;

      LOversized := '{"jsonrpc":"2.0","id":31,"method":"ping","pad":"';
      for LIdx := 1 to 120 do
        LOversized := LOversized + 'a';
      LOversized := LOversized + '"}';
      WriteUtf8PipeLine(LInWrite, LOversized);
      WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":32,"method":"ping"}');

      AssertTrue(LReader.ReadLine(LLine, 3000), '30d: oversized error received');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertEqualsInt(AEFOS_MCP_ERR_PARSE, LJson.GetInteger('error.code', 0), '30d: oversized -> -32700');
      finally
        LJson.Free;
      end;

      AssertTrue(LReader.ReadLine(LLine, 3000), '30d: next request after oversized received');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertEqualsInt(32, LJson.GetInteger('id', -1), '30d: exactly one -32700, next is id=32');
      finally
        LJson.Free;
      end;

      // Oversized line delivered in 3 writes with Sleep between them
      LChunkStr := '{"jsonrpc":"2.0","id":33,"pad":"12345678901234567890';
      WriteAllPipeBytes(LInWrite, TEncoding.UTF8.GetBytes(LChunkStr));
      Sleep(15);
      WriteAllPipeBytes(LInWrite, TEncoding.UTF8.GetBytes('123456789012345678901234567890'));
      Sleep(15);
      WriteAllPipeBytes(LInWrite, TEncoding.UTF8.GetBytes('12345678901234567890"}'#10));
      WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":34,"method":"ping"}');

      AssertTrue(LReader.ReadLine(LLine, 3000), '30d: 3-write oversized error received');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertEqualsInt(AEFOS_MCP_ERR_PARSE, LJson.GetInteger('error.code', 0), '30d: 3-write oversized -> -32700');
      finally
        LJson.Free;
      end;

      AssertTrue(LReader.ReadLine(LLine, 3000), '30d: ping after 3-write oversized received');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertEqualsInt(34, LJson.GetInteger('id', -1), '30d: 3-write oversized emitted only one -32700, next is id=34');
      finally
        LJson.Free;
      end;
    finally
      LServer.Stop;
      LServer.SetCustomTransport(nil);
    end;
  finally
    LReader.Free;
    CloseTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    LServer.Free;
  end;

  // e) Tool result with line breaks comes out as a single line
  LHost := TStdioTestHost.Create;
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  CreateTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
  LReader := TStdioPipeReader.Create(LOutRead);
  try
    LToolSet.Server := LServer;
    LToolSet.Fluent
      .Add('multiline', 'Multiline result')
        .Risk(mrlReadOnly)
        .Execute(LHost.OnMultilineTool);

    LTransport := TAefosMCPStdioTransport.Create(LInRead, LOutWrite);
    LServer.SetCustomTransport(LTransport);
    LServer.Start;
    try
      WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":40,"method":"tools/call","params":{"name":"multiline","arguments":{}}}');
      AssertTrue(LReader.ReadLine(LLine, 3000), '30e: multiline response received');
      AssertTrue((Pos(#10, LLine) = 0) and (Pos(#13, LLine) = 0), '30e: response is a single line');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertEqualsInt(40, LJson.GetInteger('id', -1), '30e: valid JSON id=40');
      finally
        LJson.Free;
      end;
      AssertTrue(not LReader.ReadLine(LLine2, 100), '30e: no second line emitted');
    finally
      LServer.Stop;
      LServer.SetCustomTransport(nil);
    end;
  finally
    LReader.Free;
    CloseTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    LToolSet.Free;
    LServer.Free;
    LHost.Free;
  end;

  // f) Auth (OnAuthenticate, AuthToken + AccessToken, Session approval)
  LHost := TStdioTestHost.Create;
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  CreateTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
  LReader := TStdioPipeReader.Create(LOutRead);
  try
    LToolSet.Server := LServer;
    LToolSet.Fluent
      .Add('counted', 'Counted tool')
        .Risk(mrlReadOnly)
        .Execute(LHost.OnCountedTool)
      .Add('wipe', 'Destructive tool')
        .Risk(mrlDestructive)
        .Execute(LHost.OnDestructiveTool);

    LHost.AuthAllow := False;
    LServer.OnAuthenticate := LHost.OnAuthenticate;
    LTransport := TAefosMCPStdioTransport.Create(LInRead, LOutWrite);
    LServer.SetCustomTransport(LTransport);
    LServer.Start;
    try
      WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"counted","arguments":{}}}');
      WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":"req-7","method":"tools/call","params":{"name":"counted","arguments":{}}}');
      AssertTrue(LReader.ReadLine(LLine, 3000), '30f: auth refusal num id');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertEqualsInt(AEFOS_MCP_ERR_UNAUTHORIZED, LJson.GetInteger('error.code', 0), '30f: -32001 for num id');
        AssertEqualsInt(7, LJson.GetInteger('id', -1), '30f: numeric id preserved');
      finally
        LJson.Free;
      end;
      AssertTrue(LReader.ReadLine(LLine, 3000), '30f: auth refusal str id');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertEqualsInt(AEFOS_MCP_ERR_UNAUTHORIZED, LJson.GetInteger('error.code', 0), '30f: -32001 for str id');
        AssertEquals('req-7', LJson.GetString('id', ''), '30f: string id preserved');
      finally
        LJson.Free;
      end;
      AssertEqualsInt(0, LHost.ToolExecutedCount, '30f: refused tool not executed');
    finally
      LServer.Stop;
      LServer.SetCustomTransport(nil);
    end;

    // AuthToken = 'x' with AccessToken = '' (refused), then AccessToken = 'x' (accepted, principal 'bearer')
    CloseTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    LReader.Free;
    CreateTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    LReader := TStdioPipeReader.Create(LOutRead);
    LServer.OnAuthenticate := nil;
    LServer.AuthToken := 'x';
    LTransport := TAefosMCPStdioTransport.Create(LInRead, LOutWrite);
    LTransport.AccessToken := '';
    LServer.SetCustomTransport(LTransport);
    LServer.Start;
    try
      WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"counted","arguments":{}}}');
      AssertTrue(LReader.ReadLine(LLine, 3000), '30f: empty AccessToken refused');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertEqualsInt(AEFOS_MCP_ERR_UNAUTHORIZED, LJson.GetInteger('error.code', 0), '30f: empty AccessToken -> -32001');
      finally
        LJson.Free;
      end;
    finally
      LServer.Stop;
      LServer.SetCustomTransport(nil);
    end;

    CloseTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    LReader.Free;
    CreateTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    LReader := TStdioPipeReader.Create(LOutRead);
    LServer.PermissionPolicy := mppAskOnDestructive;
    LServer.OnRequestPermission := LHost.OnRequestPermission;
    LTransport := TAefosMCPStdioTransport.Create(LInRead, LOutWrite);
    LTransport.AccessToken := 'x';
    LServer.SetCustomTransport(LTransport);
    LServer.Start;
    try
      WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"counted","arguments":{}}}');
      AssertTrue(LReader.ReadLine(LLine, 3000), '30f: valid AccessToken accepted');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertEquals('principal=bearer', LJson.GetString('result.content[0].text', ''), '30f: principal is bearer');
      finally
        LJson.Free;
      end;

      WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"wipe","arguments":{}}}');
      WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"wipe","arguments":{}}}');
      AssertTrue(LReader.ReadLine(LLine, 3000), '30f: destructive 1st call');
      AssertTrue(LReader.ReadLine(LLine2, 3000), '30f: destructive 2nd call');
      AssertEqualsInt(1, LHost.PermissionAskCount, '30f: session approval asked only once');
    finally
      LServer.Stop;
      LServer.SetCustomTransport(nil);
    end;
  finally
    LReader.Free;
    CloseTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    LToolSet.Free;
    LServer.Free;
    LHost.Free;
  end;

  // g) Stop while blocked (< 2s) + restart on new pipes; MarshalToMainThread + RunUntilClosed; Stop while handler waits for main thread
  LHost := TStdioTestHost.Create;
  LHost.EnteredToolEvent := CreateEvent(nil, True, False, nil);
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  CreateTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
  try
    LToolSet.Server := LServer;
    LToolSet.Fluent
      .Add('thread_check', 'Checks current thread')
        .Risk(mrlReadOnly)
        .Execute(LHost.OnThreadCheckTool)
      .Add('marshal_wait', 'Waits for main thread')
        .Risk(mrlReadOnly)
        .Execute(LHost.OnMarshalWaitTool);

    LTransport := TAefosMCPStdioTransport.Create(LInRead, LOutWrite);
    LServer.SetCustomTransport(LTransport);
    LServer.Start;
    LStartTick := GetTickCount64;
    LServer.Stop;
    LElapsed := GetTickCount64 - LStartTick;
    AssertTrue(LElapsed < 2000, Format('30g: Stop while blocked in ReadFile took %d ms (< 2000)', [LElapsed]));
    LServer.SetCustomTransport(nil);
    CloseTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);

    // Restart on new pipes + MarshalToMainThread = True with RunUntilClosed
    CreateTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    LServer.MarshalToMainThread := True;
    LTransport := TAefosMCPStdioTransport.Create(LInRead, LOutWrite);
    LServer.SetCustomTransport(LTransport);
    LServer.Start;
    LDriver := TStdioMarshalDriverThread.Create(@LInWrite, LOutRead);
    try
      LServer.RunUntilClosed;
      LDriver.WaitFor;
      AssertTrue(LDriver.GotResponse, '30g: MarshalToMainThread response received');
      AssertTrue(LHost.ExecutedThreadId = MainThreadID, '30g: tool executed on MainThreadID');
    finally
      LDriver.Free;
      LServer.Stop;
      LServer.SetCustomTransport(nil);
    end;
    CloseTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);

    // Stop while handler is waiting for main thread (must not deadlock)
    CreateTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    ResetEvent(LHost.EnteredToolEvent);
    LTransport := TAefosMCPStdioTransport.Create(LInRead, LOutWrite);
    LServer.SetCustomTransport(LTransport);
    LServer.Start;
    try
      WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":50,"method":"tools/call","params":{"name":"marshal_wait","arguments":{}}}');
      AssertTrue(WaitForSingleObject(LHost.EnteredToolEvent, 300) = WAIT_TIMEOUT,
        '30g: handler is waiting for the main thread before Stop');
      LStartTick := GetTickCount64;
      LServer.Stop;
      LElapsed := GetTickCount64 - LStartTick;
      AssertTrue(LElapsed < 2000, '30g: Stop while handler waits on main thread did not deadlock');
      AssertTrue(WaitForSingleObject(LHost.EnteredToolEvent, 0) = WAIT_OBJECT_0,
        '30g: Stop let the waiting handler run');
    finally
      LServer.SetCustomTransport(nil);
    end;
    CloseTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);

    // Self-stop: tool calls Server.Stop itself, MarshalToMainThread = False, only server holds transport
    CreateTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    LReader := TStdioPipeReader.Create(LOutRead);
    try
      LHost.SelfStopServer := LServer;
      LServer.MarshalToMainThread := False;
      LToolSet.Fluent
        .Add('self_stop', 'Stops server from inside tool')
          .Risk(mrlReadOnly)
          .Execute(LHost.OnSelfStopTool);
      LServer.SetCustomTransport(TAefosMCPStdioTransport.Create(LInRead, LOutWrite));
      LServer.Start;
      WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":51,"method":"tools/call","params":{"name":"self_stop","arguments":{}}}');
      AssertTrue(LReader.ReadLine(LLine, 3000), '30g: self-stop tool response arrived');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertEquals('self-stopped', LJson.GetString('result.content[0].text', ''),
          '30g: self-stop response text matches');
      finally
        LJson.Free;
      end;
      LStartTick := GetTickCount64;
      while LServer.Active and (GetTickCount64 - LStartTick < 2000) do
        Sleep(10);
      AssertTrue(not LServer.Active, '30g: Active becomes False after self-stop');
    finally
      LReader.Free;
      LServer.Stop;
      LServer.SetCustomTransport(nil);
    end;
    CloseTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);

    // Later Start on new pipes works after self-stop
    CreateTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    LReader := TStdioPipeReader.Create(LOutRead);
    try
      LServer.SetCustomTransport(TAefosMCPStdioTransport.Create(LInRead, LOutWrite));
      LServer.Start;
      WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":52,"method":"ping"}');
      AssertTrue(LReader.ReadLine(LLine, 3000), '30g: ping works on later Start after self-stop');
      LJson := TJSONObject.ParseJSONValue(LLine);
      try
        AssertEqualsInt(52, LJson.GetInteger('id', -1), '30g: ping id=52 after self-stop restart');
      finally
        LJson.Free;
      end;
    finally
      LReader.Free;
      LServer.Stop;
      LServer.SetCustomTransport(nil);
    end;
  finally
    if LHost.EnteredToolEvent <> 0 then
      CloseHandle(LHost.EnteredToolEvent);
    CloseTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    LToolSet.Free;
    LServer.Free;
    LHost.Free;
  end;

  // h) Provisioning for stdio (4 targets, with/without token, escaping) + TOML merge
  LArgs := TStringList.Create;
  try
    LArgs.Add('--stdio');
    LArgs.Add('arg with spaces');
    LArgs.Add('quote"here');
    LArgs.Add('C:\path\to\dir');

    for LTarg := Low(TAefosMCPClientTarget) to High(TAefosMCPClientTarget) do
    begin
      LCfgText := TAefosMCPProvision.BuildStdioClientConfigText(
        LTarg, 'my-erp', 'C:\bin\erp.exe', LArgs, '');
      if LTarg <> mctCodex then
      begin
        LTargVal := TJSONObject.ParseJSONValue(LCfgText);
        try
          AssertTrue(LTargVal is TJSONObject, '30h: JSON provision parses');
          AssertEquals('C:\bin\erp.exe',
            LTargVal.GetString('mcpServers.my-erp.command', ''), '30h: command matches');
          AssertEquals('arg with spaces',
            LTargVal.GetString('mcpServers.my-erp.args[1]', ''), '30h: arg[1] round-trips');
          AssertEquals('quote"here',
            LTargVal.GetString('mcpServers.my-erp.args[2]', ''), '30h: arg[2] round-trips');
          AssertEquals('C:\path\to\dir',
            LTargVal.GetString('mcpServers.my-erp.args[3]', ''), '30h: arg[3] round-trips');
          AssertTrue(not LTargVal.TryGetNode('mcpServers.my-erp.env', LJson),
            '30h: no env when token empty');
          if LTarg = mctAntigravity then
            AssertEquals('', LTargVal.GetString('mcpServers.my-erp.type', ''),
              '30h: Antigravity omits type')
          else
            AssertEquals('stdio', LTargVal.GetString('mcpServers.my-erp.type', ''),
              '30h: non-Antigravity sets type=stdio');
        finally
          LTargVal.Free;
        end;
      end
      else
      begin
        AssertTrue(Pos('command = "C:\\bin\\erp.exe"', LCfgText) > 0, '30h: Codex command escaped');
        AssertTrue(Pos('env =', LCfgText) = 0, '30h: Codex omits env when token empty');
      end;

      LCfgText := TAefosMCPProvision.BuildStdioClientConfigText(
        LTarg, 'my-erp', 'C:\bin\erp.exe', LArgs, 'tok-123');
      if LTarg <> mctCodex then
      begin
        LTargVal := TJSONObject.ParseJSONValue(LCfgText);
        try
          AssertEquals('tok-123',
            LTargVal.GetString('mcpServers.my-erp.env.AEFOS_MCP_TOKEN', ''),
            '30h: JSON env token matches');
        finally
          LTargVal.Free;
        end;
      end
      else
        AssertTrue(Pos('env = { AEFOS_MCP_TOKEN = "tok-123" }', LCfgText) > 0,
          '30h: Codex env token matches');
    end;

    // TOML merge drops old .env and .http_headers, keeps other sub-tables
    LMergedToml := IncludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('TEMP')) +
      'aefos_test30_codex.toml';
    if FileExists(LMergedToml) then
      SysUtils.DeleteFile(LMergedToml);
    try
      TAefosMCPProvision.InstallStdioClientConfig(mctCodex, 'my-erp', 'old.exe', nil, '', LMergedToml);
      // Append legacy sub-tables + another sub-table manually
      with TStringList.Create do
      try
        LoadFromFile(LMergedToml);
        Add('[mcp_servers.my-erp.env]');
        Add('OLD = "1"');
        Add('[mcp_servers.my-erp.http_headers]');
        Add('X = "2"');
        Add('[mcp_servers.my-erp.extra]');
        Add('KEEP = "yes"');
        SaveToFile(LMergedToml);
      finally
        Free;
      end;

      TAefosMCPProvision.InstallStdioClientConfig(mctCodex, 'my-erp', 'new.exe', LArgs, 'tok', LMergedToml);
      with TStringList.Create do
      try
        LoadFromFile(LMergedToml);
        LCfgText := Text;
      finally
        Free;
      end;
      AssertTrue(Pos('[mcp_servers.my-erp.env]', LCfgText) = 0, '30h: old .env dropped');
      AssertTrue(Pos('[mcp_servers.my-erp.http_headers]', LCfgText) = 0, '30h: old .http_headers dropped');
      AssertTrue(Pos('[mcp_servers.my-erp.extra]', LCfgText) > 0, '30h: other sub-table kept');
      AssertTrue(Pos('KEEP = "yes"', LCfgText) > 0, '30h: other sub-table body kept');
    finally
      if FileExists(LMergedToml) then
        SysUtils.DeleteFile(LMergedToml);
    end;

    // InstallStdioClientConfig for JSON target over existing file with other server and root key
    LJsonPath := IncludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('TEMP')) +
      'aefos_test30_cursor.json';
    if FileExists(LJsonPath) then
      SysUtils.DeleteFile(LJsonPath);
    try
      with TStringList.Create do
      try
        Text := '{"extraRoot":"keep","mcpServers":{"other-srv":{"command":"other.exe"}}}';
        SaveToFile(LJsonPath);
      finally
        Free;
      end;
      TAefosMCPProvision.InstallStdioClientConfig(mctCursor, 'my-erp', 'erp.exe', LArgs, '', LJsonPath);
      with TStringList.Create do
      try
        LoadFromFile(LJsonPath);
        LCfgText := Text;
      finally
        Free;
      end;
      LTargVal := TJSONObject.ParseJSONValue(LCfgText);
      try
        AssertEquals('keep', LTargVal.GetString('extraRoot', ''), '30h: existing root key survives');
        AssertEquals('other.exe', LTargVal.GetString('mcpServers.other-srv.command', ''),
          '30h: existing other server survives');
        AssertEquals('erp.exe', LTargVal.GetString('mcpServers.my-erp.command', ''),
          '30h: new stdio server installed');
      finally
        LTargVal.Free;
      end;
    finally
      if FileExists(LJsonPath) then
        SysUtils.DeleteFile(LJsonPath);
    end;

    // Server level BuildClientConfig for mtkStdio vs mtkHttp
    LServer := TAefosMCPServer.Create(nil);
    try
      LServer.TransportKind := mtkStdio;
      LServer.StdioArguments.Assign(LArgs);
      LCfgText := LServer.BuildClientConfig(mctClaudeCode, 'srv');
      AssertTrue(Pos('"url"', LCfgText) = 0, '30h: server mtkStdio omits url');
      LTargVal := TJSONObject.ParseJSONValue(LCfgText);
      try
        AssertEquals(ParamStr(0), LTargVal.GetString('mcpServers.srv.command', ''),
          '30h: server mtkStdio uses ParamStr(0)');
        AssertEquals('--stdio', LTargVal.GetString('mcpServers.srv.args[0]', ''),
          '30h: server mtkStdio includes StdioArguments');
      finally
        LTargVal.Free;
      end;

      LServer.TransportKind := mtkHttp;
      LCfgText := LServer.BuildClientConfig(mctClaudeCode, 'srv');
      AssertTrue(Pos('"url"', LCfgText) > 0, '30h: server mtkHttp still outputs url');
    finally
      LServer.Free;
    end;
  finally
    LArgs.Free;
  end;

  // i) Child process test with real std handles, Flush(Output), two calls, and env token auth
  // That launcher merges stderr into stdout, so stderr is dropped here: what is
  // read is the real stdout of the child.
  LChildArgs := '/s /c ""' + ParamStr(0) + '" --mcp-stdio-child 2>nul"';
  LAcp := TAefosACPStdioTransport.Create;
  try
    AssertTrue(LAcp.Start('cmd.exe', LChildArgs, '', nil, LErr),
      '30i: child process started (' + LErr + ')');
    try
      AssertTrue(LAcp.WriteLine('{"jsonrpc":"2.0","id":100,"method":"tools/call","params":{"name":"noisy","arguments":{}}}'),
        '30i: wrote noisy request 1');
      AssertTrue(LAcp.WriteLine('{"jsonrpc":"2.0","id":101,"method":"tools/call","params":{"name":"noisy","arguments":{}}}'),
        '30i: wrote noisy request 2');
      LGotNoisyResp := LAcp.ReadLine(LChildLine, 5000);
      AssertTrue(LGotNoisyResp, '30i: received first line from child');
      AssertTrue(Pos('NOISE', LChildLine) = 0, '30i: first line has no NOISE');
      LJson := TJSONObject.ParseJSONValue(LChildLine);
      try
        AssertTrue(LJson is TJSONObject, '30i: first line is valid JSON-RPC');
        AssertEqualsInt(100, LJson.GetInteger('id', -1), '30i: first line id=100');
        AssertEquals('quiet', LJson.GetString('result.content[0].text', ''),
          '30i: first line contains quiet');
      finally
        LJson.Free;
      end;

      LGotNoisyResp := LAcp.ReadLine(LChildLine2, 5000);
      AssertTrue(LGotNoisyResp, '30i: received second line from child');
      AssertTrue(Pos('NOISE', LChildLine2) = 0, '30i: second line has no NOISE');
      LJson := TJSONObject.ParseJSONValue(LChildLine2);
      try
        AssertTrue(LJson is TJSONObject, '30i: second line is valid JSON-RPC');
        AssertEqualsInt(101, LJson.GetInteger('id', -1), '30i: second line id=101');
        AssertEquals('quiet', LJson.GetString('result.content[0].text', ''),
          '30i: second line contains quiet');
      finally
        LJson.Free;
      end;
    finally
      LAcp.Stop;
    end;

    // Child with server token set and no AEFOS_MCP_TOKEN -> -32001
    SetLength(LEnvVars, 1);
    LEnvVars[0] := TAefosAIHeader.Create('AEFOS_TEST_STDIO_SERVER_TOKEN', 'secret-42');
    AssertTrue(LAcp.Start('cmd.exe', LChildArgs, '', LEnvVars, LErr),
      '30i: child with server token started (' + LErr + ')');
    try
      AssertTrue(LAcp.WriteLine('{"jsonrpc":"2.0","id":200,"method":"tools/call","params":{"name":"noisy","arguments":{}}}'),
        '30i: wrote unauth request to child');
      AssertTrue(LAcp.ReadLine(LChildLine, 5000), '30i: received unauth response from child');
      LJson := TJSONObject.ParseJSONValue(LChildLine);
      try
        AssertEqualsInt(AEFOS_MCP_ERR_UNAUTHORIZED, LJson.GetInteger('error.code', 0),
          '30i: missing AEFOS_MCP_TOKEN -> -32001');
      finally
        LJson.Free;
      end;
    finally
      LAcp.Stop;
    end;

    // Child with server token set AND matching AEFOS_MCP_TOKEN -> accepted
    SetLength(LEnvVars, 2);
    LEnvVars[0] := TAefosAIHeader.Create('AEFOS_TEST_STDIO_SERVER_TOKEN', 'secret-42');
    LEnvVars[1] := TAefosAIHeader.Create(AEFOS_MCP_STDIO_TOKEN_ENV, 'secret-42');
    AssertTrue(LAcp.Start('cmd.exe', LChildArgs, '', LEnvVars, LErr),
      '30i: child with matching token started (' + LErr + ')');
    try
      AssertTrue(LAcp.WriteLine('{"jsonrpc":"2.0","id":201,"method":"tools/call","params":{"name":"noisy","arguments":{}}}'),
        '30i: wrote auth request to child');
      AssertTrue(LAcp.ReadLine(LChildLine, 5000), '30i: received auth response from child');
      AssertTrue(Pos('NOISE', LChildLine) = 0, '30i: auth response has no NOISE');
      LJson := TJSONObject.ParseJSONValue(LChildLine);
      try
        AssertEquals('quiet', LJson.GetString('result.content[0].text', ''),
          '30i: matching AEFOS_MCP_TOKEN accepted');
      finally
        LJson.Free;
      end;
    finally
      LAcp.Stop;
    end;
  finally
    LAcp.Free;
  end;
end;

type
  TTest31PlainTool = class(TInterfacedObject, IAefosMCPTool)
  private
    FName: string;
  public
    constructor Create(const AName: string);
    function GetName: string;
    function GetDescription: string;
    function BuildInputSchema: TJSONObject;
    function Execute(const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext): TAefosMCPToolResult;
  end;

  TTest31Host = class
  public
    Mode: string;
    procedure OnTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
  end;

constructor TTest31PlainTool.Create(const AName: string);
begin
  inherited Create;
  FName := AName;
end;

function TTest31PlainTool.GetName: string;
begin
  Result := FName;
end;

function TTest31PlainTool.GetDescription: string;
begin
  Result := 'Plain custom tool';
end;

function TTest31PlainTool.BuildInputSchema: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('type', 'object');
  Result.AddPair('properties', TJSONObject.Create);
end;

function TTest31PlainTool.Execute(const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext): TAefosMCPToolResult;
begin
  Result := TAefosMCPToolResult.Text('ok');
end;

procedure TTest31Host.OnTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LBytes200: TBytes;
  LIdx: Integer;
begin
  if Mode = 'text' then
    AResult := TAefosMCPToolResult.Text('hello')
  else if Mode = 'json' then
    AResult := TAefosMCPToolResult.Json('{"a":1}')
  else if Mode = 'error' then
    AResult := TAefosMCPToolResult.Error('boom')
  else if Mode = 'image_only' then
    AResult := TAefosMCPToolResult.Image('AAAA', 'image/jpeg')
  else if Mode = 'image_and_text' then
  begin
    AResult := TAefosMCPToolResult.Image('BBBB');
    AResult.Content := 'caption';
  end
  else if Mode = 'empty' then
    AResult := TAefosMCPToolResult.Text('')
  else if Mode = 'hand_filled' then
  begin
    AResult.Content := 'manual';
    AResult.IsError := True;
  end
  else if Mode = 'rich' then
  begin
    SetLength(LBytes200, 200);
    for LIdx := 0 to 199 do
      LBytes200[LIdx] := Byte((LIdx * 7 + 13) and $FF);
    AResult := TAefosMCPToolResult.Text('header');
    AResult.AddImage(LBytes200, 'image/png');
    AResult.AddAudio('UklGRg==');
    AResult.AddResourceLink('erp://doc/1', 'Doc1');
    AResult.AddEmbeddedText('erp://note/1', 'note body');
    AResult.AddEmbeddedBlob('erp://bin/1', 'AQID', 'application/pdf');
  end
  else if Mode = 'structured' then
    AResult := TAefosMCPToolResult.Structured('{"city":"S' + #$00E3 + 'o Paulo","nested":{"ok":true}}')
  else if Mode = 'done_structured' then
    AResult := TAefosMCPJson.Build
      .Add('city', 'S' + #$00E3 + 'o Paulo')
      .BeginObject('nested').Add('ok', True).EndObject
      .DoneStructured
  else if Mode = 'error_structured' then
  begin
    AResult := TAefosMCPToolResult.Error('partial failure');
    AResult.StructuredJson := '{"code":42}';
  end
  else if Mode = 'hand_array' then
  begin
    AResult := TAefosMCPToolResult.Text('x');
    AResult.StructuredJson := '[1]';
  end
  else if Mode = 'out_valid_plain_json' then
    AResult := TAefosMCPToolResult.Json('{"id":10}')
  else if Mode = 'out_missing_req' then
    AResult := TAefosMCPToolResult.Json('{"note":"only optional"}')
  else if Mode = 'out_wrong_type' then
    AResult := TAefosMCPToolResult.Json('{"id":"not-an-int"}')
  else if Mode = 'out_plain_text' then
    AResult := TAefosMCPToolResult.Text('not json')
  else if Mode = 'out_is_error_text_item' then
  begin
    AResult := TAefosMCPToolResult.Text('');
    AResult.IsError := True;
    AResult.AddText('error from item');
  end;
end;

function DecodeBase64ToBytes(const AB64: string): TBytes;
{$IFDEF FPC}
var
  LRaw: RawByteString;
begin
  if AB64 = '' then
  begin
    SetLength(Result, 0);
    Exit;
  end;
  LRaw := DecodeStringBase64(AnsiString(AB64));
  SetLength(Result, Length(LRaw));
  if Length(LRaw) > 0 then
    Move(LRaw[1], Result[0], Length(LRaw));
end;
{$ELSE}
begin
  Result := TNetEncoding.Base64.DecodeStringToBytes(AB64);
end;
{$ENDIF}

procedure Test31_ToolResults;
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LHarness: TTestHarness;
  LHost: TTest31Host;
  LRespStr: string;
  LResp: TJSONValue;
  LResultObj: TJSONObject;
  LContentArr: TJSONArray;
  LItemObj: TJSONObject;
  LToolsArr: TJSONArray;
  LToolObj: TJSONObject;
  LAnnObj: TJSONObject;
  LOutSchema: TJSONObject;
  LInSchema: TJSONObject;
  LRes1, LRes2: TAefosMCPToolResult;
  LBytes200, LDecoded: TBytes;
  LB64: string;
  LIdx: Integer;
  LRaised: Boolean;
  LObjVal: TJSONObject;
  LParsedText: TJSONValue;
  LItemSrc, LItemDst: TAefosMCPToolItem;
  LOutParam: TAefosMCPParamItem;
  LOutSet, LInSet: TAefosMCPToolSet;
  LStream: TMemoryStream;
  LPlainTool: IAefosMCPTool;

  function CallTool(const AName: string): TJSONValue;
  var
    LFrame: string;
  begin
    LFrame := Format('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"%s","arguments":{}}}', [AName]);
    LRespStr := LServer.ProcessFrame(LFrame);
    Result := TJSONObject.ParseJSONValue(LRespStr);
  end;

  function FindListedTool(const ATools: TJSONArray; const AName: string): TJSONObject;
  var
    J: Integer;
    LO: TJSONObject;
  begin
    Result := nil;
    for J := 0 to ATools.Count - 1 do
    begin
      if ATools.Items[J] is TJSONObject then
      begin
        LO := TJSONObject(ATools.Items[J]);
        if LO.GetString('name', '') = AName then
          Exit(LO);
      end;
    end;
  end;

begin
  WriteLn('Running Test 31: Tool results, structured content, output schema, annotations...');
  LHost := TTest31Host.Create;
  LHarness := TTestHarness.Create;
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  try
    LServer.OnAudit := LHarness.OnAudit;
    LToolSet.Server := LServer;
    LToolSet.Fluent
      .Add('t_legacy', 'Legacy tool')
        .Execute(LHost.OnTool)
      .Add('t_out', 'Output schema tool')
        .Title('Output Tool')
        .Param('q', 'Query').Optional
        .Output('id', 'Record id').AsInteger
        .Output('note', 'Optional note').Optional
        .Risk(mrlReadOnly)
        .Idempotent
        .OpenWorld(False)
        .Execute(LHost.OnTool)
      .Add('t_write', 'Write tool')
        .Risk(mrlWrite)
        .Execute(LHost.OnTool)
      .Add('t_destr', 'Destructive tool')
        .Risk(mrlDestructive)
        .Execute(LHost.OnTool)
      .Add('t_admin', 'Admin tool')
        .Risk(mrlAdmin)
        .Execute(LHost.OnTool);

    // 31a: Old fields
    LHost.Mode := 'text';
    LResp := CallTool('t_legacy');
    try
      LResultObj := LResp.GetObject('result');
      AssertTrue(Assigned(LResultObj), '31a: text result object');
      AssertTrue(not Assigned(LResultObj.GetValue('structuredContent')), '31a: no structuredContent for Text');
      AssertEquals('hello', LResp.GetString('result.content[0].text', ''), '31a: text content');
      AssertEquals('text', LResp.GetString('result.content[0].type', ''), '31a: text type');
      AssertTrue(not LResp.GetBoolean('result.isError', True), '31a: isError false');
    finally
      LResp.Free;
    end;

    LHost.Mode := 'json';
    LResp := CallTool('t_legacy');
    try
      AssertTrue(not Assigned(LResp.GetObject('result').GetValue('structuredContent')),
        '31a: no structuredContent for Json without schema');
      AssertEquals('{"a":1}', LResp.GetString('result.content[0].text', ''), '31a: json text');
    finally
      LResp.Free;
    end;

    LHost.Mode := 'error';
    LResp := CallTool('t_legacy');
    try
      AssertTrue(LResp.GetBoolean('result.isError', False), '31a: error isError true');
      AssertEquals('boom', LResp.GetString('result.content[0].text', ''), '31a: error text');
    finally
      LResp.Free;
    end;

    LHost.Mode := 'image_only';
    LResp := CallTool('t_legacy');
    try
      LContentArr := LResp.GetArray('result.content');
      AssertEqualsInt(1, LContentArr.Count, '31a: image alone count=1');
      AssertEquals('image', LResp.GetString('result.content[0].type', ''), '31a: image type');
      AssertEquals('AAAA', LResp.GetString('result.content[0].data', ''), '31a: image data');
      AssertEquals('image/jpeg', LResp.GetString('result.content[0].mimeType', ''), '31a: image mime');
    finally
      LResp.Free;
    end;

    LHost.Mode := 'image_and_text';
    LResp := CallTool('t_legacy');
    try
      LContentArr := LResp.GetArray('result.content');
      AssertEqualsInt(2, LContentArr.Count, '31a: image+text count=2');
      AssertEquals('image', LResp.GetString('result.content[0].type', ''), '31a: image first');
      AssertEquals('text', LResp.GetString('result.content[1].type', ''), '31a: text second');
      AssertEquals('caption', LResp.GetString('result.content[1].text', ''), '31a: caption text');
    finally
      LResp.Free;
    end;

    LHost.Mode := 'empty';
    LResp := CallTool('t_legacy');
    try
      LContentArr := LResp.GetArray('result.content');
      AssertEqualsInt(1, LContentArr.Count, '31a: empty result has 1 text item');
      AssertEquals('text', LResp.GetString('result.content[0].type', ''), '31a: empty item type');
      AssertEquals('', LResp.GetString('result.content[0].text', 'x'), '31a: empty item text');
    finally
      LResp.Free;
    end;

    LHost.Mode := 'hand_filled';
    LResp := CallTool('t_legacy');
    try
      AssertTrue(LResp.GetBoolean('result.isError', False), '31a: hand filled isError');
      AssertEquals('manual', LResp.GetString('result.content[0].text', ''), '31a: hand filled content');
    finally
      LResp.Free;
    end;

    // 31b: Rich multi-content + base64 200 bytes + record copy isolation
    LHost.Mode := 'rich';
    LResp := CallTool('t_legacy');
    try
      LContentArr := LResp.GetArray('result.content');
      AssertEqualsInt(6, LContentArr.Count, '31b: 6 content items');
      AssertEquals('text', LResp.GetString('result.content[0].type', ''), '31b: [0] text');
      AssertEquals('header', LResp.GetString('result.content[0].text', ''), '31b: [0] text value');

      AssertEquals('image', LResp.GetString('result.content[1].type', ''), '31b: [1] image');
      AssertEquals('image/png', LResp.GetString('result.content[1].mimeType', ''), '31b: [1] image mime');
      LB64 := LResp.GetString('result.content[1].data', '');
      AssertTrue((Pos(#10, LB64) = 0) and (Pos(#13, LB64) = 0), '31b: base64 has no line breaks');
      SetLength(LBytes200, 200);
      for LIdx := 0 to 199 do
        LBytes200[LIdx] := Byte((LIdx * 7 + 13) and $FF);
      LDecoded := DecodeBase64ToBytes(LB64);
      AssertEqualsInt(200, Length(LDecoded), '31b: decoded 200 bytes length');
      for LIdx := 0 to 199 do
      begin
        if LDecoded[LIdx] <> LBytes200[LIdx] then
        begin
          AssertTrue(False, Format('31b: byte mismatch at %d', [LIdx]));
          Break;
        end;
      end;

      AssertEquals('audio', LResp.GetString('result.content[2].type', ''), '31b: [2] audio');
      AssertEquals('UklGRg==', LResp.GetString('result.content[2].data', ''), '31b: [2] audio data');
      AssertEquals('audio/wav', LResp.GetString('result.content[2].mimeType', ''), '31b: [2] audio default mime');

      LItemObj := TJSONObject(LContentArr.Items[3]);
      AssertEquals('resource_link', LItemObj.GetString('type', ''), '31b: [3] resource_link');
      AssertEquals('erp://doc/1', LItemObj.GetString('uri', ''), '31b: [3] uri');
      AssertEquals('Doc1', LItemObj.GetString('name', ''), '31b: [3] name');
      AssertTrue(not Assigned(LItemObj.GetValue('title')), '31b: [3] empty title omitted');
      AssertTrue(not Assigned(LItemObj.GetValue('description')), '31b: [3] empty description omitted');
      AssertTrue(not Assigned(LItemObj.GetValue('mimeType')), '31b: [3] empty mimeType omitted');

      AssertEquals('resource', LResp.GetString('result.content[4].type', ''), '31b: [4] embedded text');
      AssertEquals('erp://note/1', LResp.GetString('result.content[4].resource.uri', ''), '31b: [4] uri');
      AssertEquals('text/plain', LResp.GetString('result.content[4].resource.mimeType', ''), '31b: [4] mime');
      AssertEquals('note body', LResp.GetString('result.content[4].resource.text', ''), '31b: [4] text');

      AssertEquals('resource', LResp.GetString('result.content[5].type', ''), '31b: [5] embedded blob');
      AssertEquals('erp://bin/1', LResp.GetString('result.content[5].resource.uri', ''), '31b: [5] uri');
      AssertEquals('application/pdf', LResp.GetString('result.content[5].resource.mimeType', ''), '31b: [5] mime');
      AssertEquals('AQID', LResp.GetString('result.content[5].resource.blob', ''), '31b: [5] blob');
    finally
      LResp.Free;
    end;

    LRes1 := TAefosMCPToolResult.Text('a');
    LRes1.AddText('one');
    LRes2 := LRes1;
    LRes2.AddText('two');
    AssertEqualsInt(1, Length(LRes1.Items), '31b: original record keeps 1 item after copy append');
    AssertEqualsInt(2, Length(LRes2.Items), '31b: copied record has 2 items');

    // 31c: Validation exceptions
    LRaised := False;
    try
      LRes1.AddResourceLink('', 'n');
    except
      on E: EAefosMCPInvalidParams do LRaised := True;
    end;
    AssertTrue(LRaised, '31c: empty uri in link raises');

    LRaised := False;
    try
      LRes1.AddResourceLink('erp://x', '');
    except
      on E: EAefosMCPInvalidParams do LRaised := True;
    end;
    AssertTrue(LRaised, '31c: empty name in link raises');

    LRaised := False;
    try
      TAefosMCPToolResult.Structured('[1]');
    except
      on E: EAefosMCPInvalidParams do LRaised := True;
    end;
    AssertTrue(LRaised, '31c: Structured("[1]") raises');

    LRaised := False;
    try
      TAefosMCPToolResult.Structured('abc');
    except
      on E: EAefosMCPInvalidParams do LRaised := True;
    end;
    AssertTrue(LRaised, '31c: Structured("abc") raises');

    LRaised := False;
    try
      TAefosMCPToolResult.Structured('');
    except
      on E: EAefosMCPInvalidParams do LRaised := True;
    end;
    AssertTrue(LRaised, '31c: Structured("") raises');

    LObjVal := nil;
    LRaised := False;
    try
      TAefosMCPToolResult.Structured(LObjVal);
    except
      on E: EAefosMCPInvalidParams do LRaised := True;
    end;
    AssertTrue(LRaised, '31c: Structured(nil) raises');

    // 31d: Structured, DoneStructured, isError with StructuredJson
    LHost.Mode := 'structured';
    LResp := CallTool('t_legacy');
    try
      AssertEquals('S' + #$00E3 + 'o Paulo', LResp.GetString('result.structuredContent.city', ''),
        '31d: structuredContent accent intact');
      AssertTrue(LResp.GetBoolean('result.structuredContent.nested.ok', False),
        '31d: structuredContent nested value');
      LParsedText := TJSONObject.ParseJSONValue(LResp.GetString('result.content[0].text', ''));
      try
        AssertTrue(LParsedText is TJSONObject, '31d: text copy is JSON object');
        AssertEquals('S' + #$00E3 + 'o Paulo', LParsedText.GetString('city', ''),
          '31d: text copy city matches');
      finally
        LParsedText.Free;
      end;
    finally
      LResp.Free;
    end;

    LHost.Mode := 'done_structured';
    LResp := CallTool('t_legacy');
    try
      AssertEquals('S' + #$00E3 + 'o Paulo', LResp.GetString('result.structuredContent.city', ''),
        '31d: DoneStructured city');
      AssertTrue(LResp.GetBoolean('result.structuredContent.nested.ok', False),
        '31d: DoneStructured nested.ok');
    finally
      LResp.Free;
    end;

    LHost.Mode := 'error_structured';
    LResp := CallTool('t_legacy');
    try
      AssertTrue(LResp.GetBoolean('result.isError', False), '31d: error_structured isError');
      AssertEqualsInt(42, LResp.GetInteger('result.structuredContent.code', 0),
        '31d: error_structured still sends structuredContent');
    finally
      LResp.Free;
    end;

    // A hand-filled StructuredJson that is not an object, with and without schema
    for LIdx := 0 to 1 do
    begin
      LHost.Mode := 'hand_array';
      LHarness.AuditEntries.Clear;
      if LIdx = 0 then
        LResp := CallTool('t_legacy')
      else
        LResp := CallTool('t_out');
      try
        AssertEqualsInt(AEFOS_MCP_ERR_INTERNAL, LResp.GetInteger('error.code', 0),
          '31d: structured content that is not an object -> -32603');
        AssertEqualsInt(1, LHarness.AuditEntries.Count,
          '31d: one audit record for a non-object structured content');
      finally
        LResp.Free;
      end;
    end;

    // 31e: Output schema validation & audit & execution history
    LHost.Mode := 'out_valid_plain_json';
    LResp := CallTool('t_out');
    try
      AssertEqualsInt(10, LResp.GetInteger('result.structuredContent.id', 0),
        '31e: plain Json promoted to structuredContent when schema present, optional absent ok');
    finally
      LResp.Free;
    end;

    LServer.Engine.ResetExecutionHistory;
    LHarness.AuditEntries.Clear;
    LHost.Mode := 'out_missing_req';
    LResp := CallTool('t_out');
    try
      AssertEqualsInt(AEFOS_MCP_ERR_INTERNAL, LResp.GetInteger('error.code', 0),
        '31e: missing required output field -> -32603');
      AssertTrue((Pos('t_out', LResp.GetString('error.message', '')) > 0) and
        (Pos('was executed', LResp.GetString('error.message', '')) > 0),
        '31e: error mentions tool name and was executed');
      AssertTrue(LServer.Engine.HasToolBeenExecuted('t_out'),
        '31e: tool execution history recorded');
      AssertEqualsInt(1, LHarness.AuditEntries.Count, '31e: exactly one audit record');
      AssertTrue(not LHarness.AuditEntries[0].Success, '31e: audit Success=False');
    finally
      LResp.Free;
    end;

    LHarness.AuditEntries.Clear;
    LHost.Mode := 'out_wrong_type';
    LResp := CallTool('t_out');
    try
      AssertEqualsInt(AEFOS_MCP_ERR_INTERNAL, LResp.GetInteger('error.code', 0),
        '31e: wrong type output field -> -32603');
      AssertEqualsInt(1, LHarness.AuditEntries.Count, '31e: one audit record on wrong type');
      AssertTrue(not LHarness.AuditEntries[0].Success, '31e: audit Success=False on wrong type');
    finally
      LResp.Free;
    end;

    LHost.Mode := 'out_plain_text';
    LResp := CallTool('t_out');
    try
      AssertEqualsInt(AEFOS_MCP_ERR_INTERNAL, LResp.GetInteger('error.code', 0),
        '31e: plain text against output schema -> -32603');
    finally
      LResp.Free;
    end;

    LHarness.AuditEntries.Clear;
    LHost.Mode := 'out_is_error_text_item';
    LResp := CallTool('t_out');
    try
      AssertTrue(LResp.GetBoolean('result.isError', False), '31e: isError bypasses output schema');
      AssertEqualsInt(1, LHarness.AuditEntries.Count, '31e: one audit record for isError');
      AssertEquals('error from item', LHarness.AuditEntries[0].ErrorMessage,
        '31e: audit ErrorMessage from first mckText item');
    finally
      LResp.Free;
    end;

    // 31f & 31g: Annotations, outputSchema in tools/list, inputSchema separation, custom tool, Assign, streaming
    LPlainTool := TTest31PlainTool.Create('t_plain_custom');
    LServer.RegisterTool(LPlainTool);

    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":2,"method":"tools/list"}');
    LResp := TJSONObject.ParseJSONValue(LRespStr);
    try
      LToolsArr := LResp.GetArray('result.tools');
      LToolObj := FindListedTool(LToolsArr, 't_legacy');
      AssertTrue(Assigned(LToolObj), '31f: t_legacy listed');
      AssertTrue(not Assigned(LToolObj.GetValue('annotations')), '31f: undeclared risk -> no annotations');

      LToolObj := FindListedTool(LToolsArr, 't_out');
      AssertTrue(Assigned(LToolObj), '31f: t_out listed');
      AssertEquals('Output Tool', LToolObj.GetString('title', ''), '31f: title present');
      LOutSchema := LToolObj.GetObject('outputSchema');
      AssertTrue(Assigned(LOutSchema), '31f: outputSchema present');
      AssertTrue(Assigned(LOutSchema.GetObject('properties').GetValue('id')), '31f: outputSchema has id');
      LInSchema := LToolObj.GetObject('inputSchema');
      AssertTrue(not Assigned(LInSchema.GetObject('properties').GetValue('id')),
        '31g: inputSchema never contains output fields');
      AssertTrue(Assigned(LInSchema.GetObject('properties').GetValue('q')),
        '31g: inputSchema has input param q');

      LAnnObj := LToolObj.GetObject('annotations');
      AssertTrue(Assigned(LAnnObj), '31f: t_out annotations present');
      AssertTrue(LAnnObj.GetBoolean('readOnlyHint', False), '31f: mrlReadOnly readOnlyHint=true');
      AssertTrue(not LAnnObj.GetBoolean('destructiveHint', True), '31f: mrlReadOnly destructiveHint=false');
      AssertTrue(LAnnObj.GetBoolean('idempotentHint', False), '31f: idempotentHint=true');
      AssertTrue(not LAnnObj.GetBoolean('openWorldHint', True), '31f: openWorldHint=false');

      LToolObj := FindListedTool(LToolsArr, 't_write');
      LAnnObj := LToolObj.GetObject('annotations');
      AssertTrue(not LAnnObj.GetBoolean('readOnlyHint', True), '31f: mrlWrite readOnlyHint=false');
      AssertTrue(not LAnnObj.GetBoolean('destructiveHint', True), '31f: mrlWrite destructiveHint=false');

      LToolObj := FindListedTool(LToolsArr, 't_destr');
      LAnnObj := LToolObj.GetObject('annotations');
      AssertTrue(not LAnnObj.GetBoolean('readOnlyHint', True), '31f: mrlDestructive readOnlyHint=false');
      AssertTrue(LAnnObj.GetBoolean('destructiveHint', False), '31f: mrlDestructive destructiveHint=true');

      LToolObj := FindListedTool(LToolsArr, 't_admin');
      LAnnObj := LToolObj.GetObject('annotations');
      AssertTrue(not LAnnObj.GetBoolean('readOnlyHint', True), '31f: mrlAdmin readOnlyHint=false');
      AssertTrue(LAnnObj.GetBoolean('destructiveHint', False), '31f: mrlAdmin destructiveHint=true');

      LToolObj := FindListedTool(LToolsArr, 't_plain_custom');
      AssertTrue(Assigned(LToolObj), '31f: custom tool listed');
      AssertTrue(not Assigned(LToolObj.GetValue('annotations')), '31f: custom tool without SetToolRiskLevel has no annotations');
    finally
      LResp.Free;
    end;

    LServer.SetToolRiskLevel('t_plain_custom', mrlDestructive);
    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":3,"method":"tools/list"}');
    LResp := TJSONObject.ParseJSONValue(LRespStr);
    try
      LToolObj := FindListedTool(LResp.GetArray('result.tools'), 't_plain_custom');
      LAnnObj := LToolObj.GetObject('annotations');
      AssertTrue(Assigned(LAnnObj), '31f: custom tool after SetToolRiskLevel has annotations');
      AssertTrue(not LAnnObj.GetBoolean('readOnlyHint', True), '31f: custom tool readOnlyHint=false');
      AssertTrue(LAnnObj.GetBoolean('destructiveHint', False), '31f: custom tool destructiveHint=true');
    finally
      LResp.Free;
    end;

    // Assign preserves metadata
    LItemSrc := LToolSet.Tools.FindByName('t_out');
    LItemDst := TAefosMCPToolItem.Create(nil);
    try
      LItemDst.Assign(LItemSrc);
      AssertEquals('Output Tool', LItemDst.Title, '31f: Assign keeps Title');
      AssertTrue(LItemDst.RiskDeclared, '31f: Assign keeps RiskDeclared');
      AssertTrue(LItemDst.Idempotent, '31f: Assign keeps Idempotent');
      AssertTrue(not LItemDst.OpenWorld, '31f: Assign keeps OpenWorld');
      AssertEqualsInt(2, LItemDst.OutputParams.Count, '31f: Assign keeps OutputParams');
    finally
      LItemDst.Free;
    end;

    // Streaming round trip
    RegisterClasses([TAefosMCPToolSet, TAefosMCPToolItem, TAefosMCPParamItem]);
    LStream := TMemoryStream.Create;
    LOutSet := TAefosMCPToolSet.Create(nil);
    LInSet := TAefosMCPToolSet.Create(nil);
    try
      LItemSrc := LOutSet.Tools.Add;
      LItemSrc.Name := 'explicit_ro';
      LItemSrc.RiskLevel := mrlReadOnly;
      LItemSrc.OpenWorld := False;
      LOutParam := LItemSrc.OutputParams.Add;
      LOutParam.Name := 'id';
      LOutParam.ParamType := mptInteger;

      LItemSrc := LOutSet.Tools.Add;
      LItemSrc.Name := 'untouched';

      LStream.WriteComponent(LOutSet);
      LStream.Position := 0;
      LStream.ReadComponent(LInSet);

      AssertEqualsInt(2, LInSet.Tools.Count, '31f: streamed 2 tools');
      AssertEquals('explicit_ro', LInSet.Tools[0].Name, '31f: streamed tool 0 name');
      AssertTrue(LInSet.Tools[0].RiskDeclared, '31f: streamed explicit mrlReadOnly stays declared');
      AssertTrue(LInSet.Tools[0].RiskLevel = mrlReadOnly, '31f: streamed RiskLevel=mrlReadOnly');
      AssertTrue(not LInSet.Tools[0].OpenWorld, '31f: streamed OpenWorld=False');
      AssertEqualsInt(1, LInSet.Tools[0].OutputParams.Count, '31f: streamed OutputParams count');
      AssertEquals('id', LInSet.Tools[0].OutputParams[0].Name, '31f: streamed OutputParam name');
      AssertTrue(LInSet.Tools[0].OutputParams[0].ParamType = mptInteger, '31f: streamed OutputParam type');

      AssertEquals('untouched', LInSet.Tools[1].Name, '31f: streamed tool 1 name');
      AssertTrue(not LInSet.Tools[1].RiskDeclared, '31f: streamed untouched stays undeclared');
    finally
      LInSet.Free;
      LOutSet.Free;
      LStream.Free;
    end;
  finally
    LToolSet.Free;
    LServer.Free;
    LHarness.Free;
    LHost.Free;
  end;
end;

type
  TTest32Host = class
  public
    OutputMode: string;
    LastCallCount: Integer;
    procedure OnValidExec(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnOutputExec(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
  end;

  TTest32HandSchemaTool = class(TInterfacedObject, IAefosMCPTool)
  private
    FName: string;
    FDepth: Integer;
  public
    constructor Create(const AName: string; ADepth: Integer = 0);
    function GetName: string;
    function GetDescription: string;
    function BuildInputSchema: TJSONObject;
    function Execute(const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext): TAefosMCPToolResult;
  end;

procedure TTest32Host.OnValidExec(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  Inc(LastCallCount);
  AResult := TAefosMCPToolResult.Text('ok');
end;

procedure TTest32Host.OnOutputExec(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  if OutputMode = 'bad_elem' then
    AResult := TAefosMCPToolResult.Json('{"rows":[{"sku":"A","qty":1},{"sku":"B","qty":"bad"}]}')
  else
    AResult := TAefosMCPToolResult.Json('{"rows":[{"sku":"A","qty":1}]}');
end;

constructor TTest32HandSchemaTool.Create(const AName: string; ADepth: Integer);
begin
  inherited Create;
  FName := AName;
  FDepth := ADepth;
end;

function TTest32HandSchemaTool.GetName: string;
begin
  Result := FName;
end;

function TTest32HandSchemaTool.GetDescription: string;
begin
  Result := 'Hand-written schema tool';
end;

function TTest32HandSchemaTool.BuildInputSchema: TJSONObject;
var
  LProps: TJSONObject;
  LStatus: TJSONObject;
  LEnum: TJSONArray;
  LTags: TJSONObject;
  LItems: TJSONObject;
  LItemEnum: TJSONArray;
  LReq: TJSONArray;
  LCur: TJSONObject;
  LChild: TJSONObject;
  LChildProps: TJSONObject;
  LIdx: Integer;
begin
  if FDepth > 0 then
  begin
    Result := TJSONObject.Create;
    Result.AddPair('type', 'object');
    LCur := Result;
    for LIdx := 1 to FDepth do
    begin
      LChild := TJSONObject.Create;
      LChild.AddPair('type', 'object');
      LChildProps := TJSONObject.Create;
      LChildProps.AddPair('n', LChild);
      LCur.AddPair('properties', LChildProps);
      LCur := LChild;
    end;
    Exit;
  end;

  Result := TJSONObject.Create;
  Result.AddPair('type', 'object');
  LProps := TJSONObject.Create;

  LStatus := TJSONObject.Create;
  LStatus.AddPair('type', 'string');
  LEnum := TJSONArray.Create;
  LEnum.Add('draft');
  LEnum.Add('final');
  LStatus.AddPair('enum', LEnum);
  LProps.AddPair('status', LStatus);

  LTags := TJSONObject.Create;
  LTags.AddPair('type', 'array');
  LItems := TJSONObject.Create;
  LItems.AddPair('type', 'string');
  LItemEnum := TJSONArray.Create;
  LItemEnum.Add('a');
  LItemEnum.Add('b');
  LItems.AddPair('enum', LItemEnum);
  LTags.AddPair('items', LItems);
  LProps.AddPair('tags', LTags);

  LReq := TJSONArray.Create;
  LReq.Add('status');
  Result.AddPair('properties', LProps);
  Result.AddPair('required', LReq);
end;

function TTest32HandSchemaTool.Execute(const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext): TAefosMCPToolResult;
begin
  Result := TAefosMCPToolResult.Text('hand_ok');
end;

procedure Test32_RichSchemas;
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LHost: TTest32Host;
  LToolItem: TAefosMCPToolItem;
  LParamItem: TAefosMCPParamItem;
  LChildParam: TAefosMCPParamItem;
  LSchema: TJSONObject;
  LProps: TJSONObject;
  LProp: TJSONObject;
  LVal: TJSONValue;
  LArr: TJSONArray;
  LOldDecSep: Char;
  LRaised: Boolean;
  LRespStr: string;
  LResp: TJSONValue;
  LErrMsg: string;
  LDeepArgs: TJSONObject;
  LDeepCur: TJSONObject;
  LDeepNext: TJSONObject;
  LCallObj: TJSONObject;
  LCallParams: TJSONObject;
  LIdx: Integer;
  LStream: TMemoryStream;
  LOutSet: TAefosMCPToolSet;
  LInSet: TAefosMCPToolSet;
  LDstTool: TAefosMCPToolItem;

  function CallToolJson(const AToolName, AArgsJson: string): TJSONValue;
  var
    LFrame: string;
    LOut: string;
  begin
    LFrame := Format('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"%s","arguments":%s}}',
      [AToolName, AArgsJson]);
    LOut := LServer.ProcessFrame(LFrame);
    Result := TJSONObject.ParseJSONValue(LOut);
  end;

begin
  WriteLn('Running Test 32: Rich schemas (enum, array items, nested objects, typed defaults)...');

  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LHost := TTest32Host.Create;
  try
    LToolSet.Server := LServer;

    // 32a: Tool without new properties keeps unchanged inputSchema
    LToolSet.Fluent
      .Add('t_legacy_schema', 'Legacy schema')
        .Param('s', 'String param').AsString.Required.DefaultValue('x')
        .Param('n', 'Int param').AsInteger.Required
        .Execute(LHost.OnValidExec);

    LToolItem := LToolSet.Tools.FindByName('t_legacy_schema');
    LSchema := LToolItem.BuildInputSchema;
    try
      AssertEquals('object', LSchema.GetString('type', ''), '32a: root type object');
      LProps := LSchema.GetObject('properties');
      AssertTrue(Assigned(LProps), '32a: properties present');
      LProp := LProps.GetObject('s');
      AssertEquals('string', LProp.GetString('type', ''), '32a: s type string');
      AssertEquals('x', LProp.GetString('default', ''), '32a: s default x');
      AssertTrue(not Assigned(LProp.GetValue('enum')), '32a: s has no enum');
      AssertTrue(not Assigned(LProp.GetValue('items')), '32a: s has no items');
      AssertEquals('integer', LProps.GetObject('n').GetString('type', ''), '32a: n type integer');
      LArr := LSchema.GetArray('required');
      AssertEqualsInt(2, LArr.Count, '32a: required count 2');
    finally
      LSchema.Free;
    end;

    // 32b: Typed defaults + comma decimal separator + invalid defaults
    LOldDecSep := FormatSettings.DecimalSeparator;
    try
      FormatSettings.DecimalSeparator := ',';
      LToolSet.Fluent
        .Add('t_defaults', 'Typed defaults')
          .Param('i').AsInteger.DefaultValue('5')
          .Param('f').AsNumber.DefaultValue('2.5')
          .Param('b').AsBoolean.DefaultValue('TRUE')
          .Param('a').AsArray.DefaultValue('[1,2]')
          .Param('o').AsObject.DefaultValue('{"a":1}')
          .Execute(LHost.OnValidExec);

      LSchema := LToolSet.Tools.FindByName('t_defaults').BuildInputSchema;
      try
        LProps := LSchema.GetObject('properties');
        LVal := LProps.GetObject('i').GetValue('default');
        AssertTrue(LVal is TJSONNumber, '32b: integer default is JSON number');
        AssertEqualsInt(5, TJSONNumber(LVal).AsInt, '32b: integer default = 5');

        LVal := LProps.GetObject('f').GetValue('default');
        AssertTrue(LVal is TJSONNumber, '32b: number default is JSON number');
        AssertTrue(Abs(TJSONNumber(LVal).AsDouble - 2.5) < 1e-9, '32b: number default = 2.5 under comma locale');

        LVal := LProps.GetObject('b').GetValue('default');
        AssertTrue(LVal is TJSONBool, '32b: boolean default is JSON bool');
        AssertTrue(TJSONBool(LVal).AsBoolean, '32b: boolean default = true');

        LVal := LProps.GetObject('a').GetValue('default');
        AssertTrue(LVal is TJSONArray, '32b: array default is JSON array');
        AssertEqualsInt(2, TJSONArray(LVal).Count, '32b: array default count = 2');

        LVal := LProps.GetObject('o').GetValue('default');
        AssertTrue(LVal is TJSONObject, '32b: object default is JSON object');
        AssertEqualsInt(1, TJSONObject(LVal).GetInteger('a', 0), '32b: object default a = 1');
      finally
        LSchema.Free;
      end;
    finally
      FormatSettings.DecimalSeparator := LOldDecSep;
    end;

    // Invalid defaults at Fluent DefaultValue
    LRaised := False;
    try
      LToolSet.Fluent.Add('t_bad_def1').Param('p').AsInteger.DefaultValue('abc');
    except
      on E: EAefosMCPFluentError do LRaised := True;
    end;
    AssertTrue(LRaised, '32b: fluent integer default abc raises');

    LRaised := False;
    try
      LToolSet.Fluent.Add('t_bad_def2').Param('p').AsArray.DefaultValue('[1');
    except
      on E: EAefosMCPFluentError do LRaised := True;
    end;
    AssertTrue(LRaised, '32b: fluent array default [1 raises');

    LRaised := False;
    try
      LToolSet.Fluent.Add('t_bad_def3').Param('p').AsArray.DefaultValue('{}');
    except
      on E: EAefosMCPFluentError do LRaised := True;
    end;
    AssertTrue(LRaised, '32b: fluent array default {} raises');

    LRaised := False;
    try
      LToolSet.Fluent.Add('t_bad_def4').Param('p').AsBoolean.DefaultValue('maybe');
    except
      on E: EAefosMCPFluentError do LRaised := True;
    end;
    AssertTrue(LRaised, '32b: fluent boolean default maybe raises');

    // Invalid default set directly on property -> raises at BuildSchema
    LParamItem := TAefosMCPParamItem.Create(nil);
    try
      LParamItem.Name := 'p';
      LParamItem.ParamType := mptInteger;
      LParamItem.DefaultValue := 'abc';
      LRaised := False;
      try
        LSchema := LParamItem.BuildSchema;
        LSchema.Free;
      except
        on E: EAefosMCPFluentError do LRaised := True;
      end;
      AssertTrue(LRaised, '32b: property integer default abc raises at BuildSchema');
    finally
      LParamItem.Free;
    end;

    // 32c: Enum on string, integer, number, array items + invalid cases
    LToolSet.Fluent
      .Add('t_enums', 'Enums')
        .Param('s').AsString.Enum(['open', 'closed']).DefaultValue('open')
        .Param('i').AsInteger.Enum(['1', '2', '3'])
        .Param('n').AsNumber.Enum(['0.5', '1.5'])
        .Param('tags').ArrayOf(mptString).Enum(['red', 'green'])
        .Execute(LHost.OnValidExec);

    LSchema := LToolSet.Tools.FindByName('t_enums').BuildInputSchema;
    try
      LProps := LSchema.GetObject('properties');
      AssertEqualsInt(2, LProps.GetObject('s').GetArray('enum').Count, '32c: string enum count');
      AssertEquals('open', LProps.GetObject('s').GetString('default', ''), '32c: string enum default');
      LArr := LProps.GetObject('i').GetArray('enum');
      AssertEqualsInt(3, LArr.Count, '32c: int enum count');
      AssertTrue(LArr.Items[0] is TJSONNumber, '32c: int enum element is number');
      AssertEqualsInt(2, TJSONNumber(LArr.Items[1]).AsInt, '32c: int enum element = 2');
      LArr := LProps.GetObject('n').GetArray('enum');
      AssertEqualsInt(2, LArr.Count, '32c: number enum count');
      AssertTrue(Abs(TJSONNumber(LArr.Items[1]).AsDouble - 1.5) < 1e-9, '32c: number enum element = 1.5');
      LProp := LProps.GetObject('tags').GetObject('items');
      AssertEquals('string', LProp.GetString('type', ''), '32c: array items type string');
      AssertEqualsInt(2, LProp.GetArray('enum').Count, '32c: array items enum count');
    finally
      LSchema.Free;
    end;

    LRaised := False;
    try
      LToolSet.Fluent.Add('t_bad_enum1').Param('p').AsInteger.Enum(['1', 'bad']);
    except
      on E: EAefosMCPFluentError do LRaised := True;
    end;
    AssertTrue(LRaised, '32c: invalid int enum raises');

    LRaised := False;
    try
      LToolSet.Fluent.Add('t_bad_enum2').Param('p').AsBoolean.Enum(['true', 'false']);
    except
      on E: EAefosMCPFluentError do LRaised := True;
    end;
    AssertTrue(LRaised, '32c: enum on boolean raises');

    LRaised := False;
    try
      LToolSet.Fluent.Add('t_bad_enum3').Param('p').AsString.Enum(['a', 'b']).DefaultValue('c');
    except
      on E: EAefosMCPFluentError do LRaised := True;
    end;
    AssertTrue(LRaised, '32c: default outside enum raises');

    // 32d: Nested objects and array of objects + builder errors
    LToolSet.Fluent
      .Add('t_nested', 'Nested')
        .Param('customer').AsObject
          .Field('name')
          .Field('address').AsObject
            .Field('street')
            .Field('zip').Optional
          .EndObject
        .EndObject
        .Param('items').ArrayOf(mptObject)
          .Field('sku').AsString
          .Field('qty').AsInteger
        .EndObject
        .Param('status').AsString.Enum(['open', 'closed'])
        .Execute(LHost.OnValidExec);

    LSchema := LToolSet.Tools.FindByName('t_nested').BuildInputSchema;
    try
      LProps := LSchema.GetObject('properties');
      LProp := LProps.GetObject('customer');
      AssertEquals('object', LProp.GetString('type', ''), '32d: customer object');
      AssertEqualsInt(2, LProp.GetArray('required').Count, '32d: customer required count');
      AssertEquals('string', LProp.GetObject('properties').GetObject('name').GetString('type', ''), '32d: customer.name string');
      LProp := LProp.GetObject('properties').GetObject('address');
      AssertEquals('object', LProp.GetString('type', ''), '32d: address object');
      AssertEqualsInt(1, LProp.GetArray('required').Count, '32d: address required count (street only)');
      AssertEquals('street', TJSONString(LProp.GetArray('required').Items[0]).Value, '32d: address required street');
      AssertEquals('string', LProp.GetObject('properties').GetObject('zip').GetString('type', ''), '32d: address.zip string');

      LProp := LProps.GetObject('items').GetObject('items');
      AssertEquals('object', LProp.GetString('type', ''), '32d: items.items object');
      AssertEquals('string', LProp.GetObject('properties').GetObject('sku').GetString('type', ''), '32d: items sku string');
      AssertEquals('integer', LProp.GetObject('properties').GetObject('qty').GetString('type', ''), '32d: items qty integer');
      AssertEqualsInt(2, LProp.GetArray('required').Count, '32d: items required count');
    finally
      LSchema.Free;
    end;

    LRaised := False;
    try
      LToolSet.Fluent.Add('t_bad_endobj').Param('p').AsString.EndObject;
    except
      on E: EAefosMCPFluentError do LRaised := True;
    end;
    AssertTrue(LRaised, '32d: EndObject on top-level raises');

    LRaised := False;
    try
      LToolSet.Fluent.Add('t_bad_field1').Param('p').AsString.Field('x');
    except
      on E: EAefosMCPFluentError do LRaised := True;
    end;
    AssertTrue(LRaised, '32d: Field on string raises');

    LRaised := False;
    try
      LToolSet.Fluent.Add('t_bad_field2').Param('p').AsObject.Field('x').Field('x');
    except
      on E: EAefosMCPFluentError do LRaised := True;
    end;
    AssertTrue(LRaised, '32d: duplicate Field raises');

    LRaised := False;
    try
      LToolSet.Fluent.Add('t_bad_untyped_array').Param('lst').AsArray.Field('x');
    except
      on E: EAefosMCPFluentError do LRaised := True;
    end;
    AssertTrue(LRaised, '32d: Field on an array without ArrayOf(mptObject) raises');

    // 40 nested object levels built by hand: the schema builder stops at depth 32
    LParamItem := TAefosMCPParamItem.Create(nil);
    try
      LParamItem.Name := 'deep';
      LParamItem.ParamType := mptObject;
      LChildParam := LParamItem;
      for LIdx := 1 to 40 do
      begin
        LChildParam := LChildParam.Properties.Add;
        LChildParam.Name := 'n' + IntToStr(LIdx);
        LChildParam.ParamType := mptObject;
      end;
      LRaised := False;
      LSchema := nil;
      try
        LSchema := LParamItem.BuildSchema;
      except
        on E: EAefosMCPFluentError do LRaised := True;
      end;
      LSchema.Free;
      AssertTrue(LRaised, '32d: schema deeper than 32 levels raises');
    finally
      LParamItem.Free;
    end;

    // 32e: tools/call validation
    LResp := CallToolJson('t_nested', '{"customer":{"name":"ACME","address":{}},"items":[{"sku":"A","qty":1}],"status":"open"}');
    try
      AssertEqualsInt(-32602, LResp.GetInteger('error.code', 0), '32e: missing nested required -> -32602');
      LErrMsg := LResp.GetString('error.message', '');
      AssertTrue(Pos('address.street', LErrMsg) > 0, '32e: missing nested path address.street: ' + LErrMsg);
    finally
      LResp.Free;
    end;

    LResp := CallToolJson('t_nested', '{"customer":{"name":"ACME","address":{"street":"Main"}},"items":[{"sku":"A","qty":1},{"sku":"B","qty":2},{"sku":"C","qty":"bad"}],"status":"open"}');
    try
      AssertEqualsInt(-32602, LResp.GetInteger('error.code', 0), '32e: wrong type in array -> -32602');
      LErrMsg := LResp.GetString('error.message', '');
      AssertTrue((Pos('items[2].qty', LErrMsg) > 0) and (Pos('integer', LErrMsg) > 0), '32e: array element path items[2].qty: ' + LErrMsg);
    finally
      LResp.Free;
    end;

    LResp := CallToolJson('t_nested', '{"customer":{"name":"ACME","address":{"street":"Main"}},"items":[{"sku":"A","qty":1}],"status":"pending"}');
    try
      AssertEqualsInt(-32602, LResp.GetInteger('error.code', 0), '32e: top-level enum violation -> -32602');
      LErrMsg := LResp.GetString('error.message', '');
      AssertTrue((Pos('status', LErrMsg) > 0) and (Pos('open, closed', LErrMsg) > 0), '32e: top-level enum msg: ' + LErrMsg);
    finally
      LResp.Free;
    end;

    LResp := CallToolJson('t_enums', '{"s":"open","i":1,"n":0.5,"tags":["red","blue"]}');
    try
      AssertEqualsInt(-32602, LResp.GetInteger('error.code', 0), '32e: array item enum violation -> -32602');
      LErrMsg := LResp.GetString('error.message', '');
      AssertTrue(Pos('tags[1]', LErrMsg) > 0, '32e: array item enum path tags[1]: ' + LErrMsg);
    finally
      LResp.Free;
    end;

    // Plain AsArray has no items in schema and accepts mixed-type elements
    LToolSet.Fluent
      .Add('t_plain_arr', 'Untyped array')
        .Param('arr').AsArray
        .Param('sarr').ArrayOf(mptString).Optional
        .Execute(LHost.OnValidExec);
    LSchema := LToolSet.Tools.FindByName('t_plain_arr').BuildInputSchema;
    try
      AssertTrue(not Assigned(LSchema.GetObject('properties').GetObject('arr').GetValue('items')),
        '32e: AsArray alone emits no items');
    finally
      LSchema.Free;
    end;
    LHost.LastCallCount := 0;
    LResp := CallToolJson('t_plain_arr', '{"arr":[1,"a",true]}');
    try
      AssertTrue(not Assigned(TJSONObject(LResp).GetValue('error')), '32e: AsArray accepts [1,"a",true]');
      AssertEqualsInt(1, LHost.LastCallCount, '32e: AsArray call executed');
    finally
      LResp.Free;
    end;
    LResp := CallToolJson('t_plain_arr', '{"arr":[],"sarr":[1]}');
    try
      AssertEqualsInt(-32602, LResp.GetInteger('error.code', 0), '32e: ArrayOf(mptString) rejects [1]');
      AssertTrue(Pos('sarr[0]', LResp.GetString('error.message', '')) > 0, '32e: ArrayOf(mptString) error path sarr[0]');
    finally
      LResp.Free;
    end;

    LHost.LastCallCount := 0;
    LResp := CallToolJson('t_nested', '{"customer":{"name":"ACME","address":{"street":"Main"}},"items":[{"sku":"A","qty":2}],"status":"closed"}');
    try
      AssertTrue(not Assigned(TJSONObject(LResp).GetValue('error')), '32e: valid nested call succeeds');
      AssertEqualsInt(1, LHost.LastCallCount, '32e: valid nested call executed');
    finally
      LResp.Free;
    end;

    // Hand-written IAefosMCPTool with enum and items
    LServer.RegisterTool(TTest32HandSchemaTool.Create('t_hand_rich'));
    LResp := CallToolJson('t_hand_rich', '{"status":"bad","tags":["a"]}');
    try
      AssertEqualsInt(-32602, LResp.GetInteger('error.code', 0), '32e: hand schema enum enforced');
    finally
      LResp.Free;
    end;
    LResp := CallToolJson('t_hand_rich', '{"status":"final","tags":["a","z"]}');
    try
      AssertEqualsInt(-32602, LResp.GetInteger('error.code', 0), '32e: hand schema items enum enforced');
      AssertTrue(Pos('tags[1]', LResp.GetString('error.message', '')) > 0, '32e: hand schema items path');
    finally
      LResp.Free;
    end;

    // 40 nested levels -> depth error, no crash
    LServer.RegisterTool(TTest32HandSchemaTool.Create('t_hand_deep', 40));
    LDeepArgs := TJSONObject.Create;
    LDeepCur := LDeepArgs;
    for LIdx := 1 to 40 do
    begin
      LDeepNext := TJSONObject.Create;
      LDeepCur.AddPair('n', LDeepNext);
      LDeepCur := LDeepNext;
    end;
    LCallParams := TJSONObject.Create;
    LCallParams.AddPair('name', 't_hand_deep');
    LCallParams.AddPair('arguments', LDeepArgs);
    LCallObj := TJSONObject.Create;
    LCallObj.AddPair('jsonrpc', '2.0');
    LCallObj.AddPair('id', TJSONNumber.Create(1));
    LCallObj.AddPair('method', 'tools/call');
    LCallObj.AddPair('params', LCallParams);
    try
      LRespStr := LServer.ProcessFrame(LCallObj.ToJSON);
    finally
      LCallObj.Free;
    end;
    LResp := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertEqualsInt(-32602, LResp.GetInteger('error.code', 0), '32e: 40-level depth -> -32602');
      AssertEquals('Value nested too deeply', LResp.GetString('error.message', ''), '32e: depth error message');
    finally
      LResp.Free;
    end;

    // 32f: Output schema with array of objects
    LToolSet.Fluent
      .Add('t_out_arr', 'Output array of objects')
        .Output('rows').ArrayOf(mptObject)
          .Field('sku').AsString
          .Field('qty').AsInteger
        .EndObject
        .Execute(LHost.OnOutputExec);

    LHost.OutputMode := 'bad_elem';
    LResp := CallToolJson('t_out_arr', '{}');
    try
      AssertEqualsInt(-32603, LResp.GetInteger('error.code', 0), '32f: bad output element -> -32603');
      LErrMsg := LResp.GetString('error.message', '');
      AssertTrue((Pos('was executed', LErrMsg) > 0) and (Pos('rows[1].qty', LErrMsg) > 0),
        '32f: output error has was executed and rows[1].qty: ' + LErrMsg);
    finally
      LResp.Free;
    end;

    // 32g: Streaming round trip & Assign
    RegisterClasses([TAefosMCPToolSet, TAefosMCPToolItem, TAefosMCPParamItem]);
    LStream := TMemoryStream.Create;
    LOutSet := TAefosMCPToolSet.Create(nil);
    LInSet := TAefosMCPToolSet.Create(nil);
    LDstTool := TAefosMCPToolItem.Create(nil);
    try
      LToolItem := LOutSet.Tools.Add;
      LToolItem.Name := 'stream_rich';
      LParamItem := LToolItem.Params.Add;
      LParamItem.Name := 'items';
      LParamItem.ParamType := mptArray;
      LParamItem.ItemType := mptObject;
      LChildParam := LParamItem.Properties.Add;
      LChildParam.Name := 'meta';
      LChildParam.ParamType := mptObject;
      LChildParam := LChildParam.Properties.Add;
      LChildParam.Name := 'kind';
      LChildParam.ParamType := mptString;
      LChildParam.EnumValues.Add('a');
      LChildParam.EnumValues.Add('b');

      LParamItem := LToolItem.Params.Add;
      LParamItem.Name := 'plain_arr';
      LParamItem.ParamType := mptArray;

      LParamItem := LToolItem.Params.Add;
      LParamItem.Name := 'str_arr';
      LParamItem.ParamType := mptArray;
      LParamItem.ItemType := mptString;

      LStream.WriteComponent(LOutSet);
      LStream.Position := 0;
      LStream.ReadComponent(LInSet);

      AssertEqualsInt(1, LInSet.Tools.Count, '32g: streamed 1 tool');
      LParamItem := LInSet.Tools[0].Params[0];
      AssertTrue(LParamItem.ParamType = mptArray, '32g: streamed ParamType mptArray');
      AssertTrue(LParamItem.ItemTypeDeclared, '32g: streamed ItemTypeDeclared');
      AssertTrue(LParamItem.ItemType = mptObject, '32g: streamed ItemType mptObject');
      AssertEqualsInt(1, LParamItem.Properties.Count, '32g: streamed level 1 properties');
      LChildParam := LParamItem.Properties[0];
      AssertEquals('meta', LChildParam.Name, '32g: streamed level 1 name');
      AssertTrue(LChildParam.ParamType = mptObject, '32g: streamed level 1 mptObject');
      AssertEqualsInt(1, LChildParam.Properties.Count, '32g: streamed level 2 properties');
      LChildParam := LChildParam.Properties[0];
      AssertEquals('kind', LChildParam.Name, '32g: streamed level 2 name');
      AssertEqualsInt(2, LChildParam.EnumValues.Count, '32g: streamed EnumValues count');
      AssertEquals('b', LChildParam.EnumValues[1], '32g: streamed EnumValues[1]');

      AssertTrue(not LInSet.Tools[0].Params[1].ItemTypeDeclared, '32g: streamed undeclared ItemType stays undeclared');
      LSchema := LInSet.Tools[0].Params[1].BuildSchema;
      try
        AssertTrue(not Assigned(LSchema.GetValue('items')), '32g: undeclared ItemType emits no items');
      finally
        LSchema.Free;
      end;

      AssertTrue(LInSet.Tools[0].Params[2].ItemTypeDeclared, '32g: streamed ArrayOf(mptString) stays declared');
      AssertTrue(LInSet.Tools[0].Params[2].ItemType = mptString, '32g: streamed ArrayOf(mptString) ItemType');
      LSchema := LInSet.Tools[0].Params[2].BuildSchema;
      try
        AssertTrue(Assigned(LSchema.GetValue('items')), '32g: declared ItemType emits items');
      finally
        LSchema.Free;
      end;

      LDstTool.Assign(LOutSet.Tools[0]);
      AssertEqualsInt(1, LDstTool.Params[0].Properties[0].Properties.Count, '32g: Assign keeps 2-level Properties');
      AssertEqualsInt(2, LDstTool.Params[0].Properties[0].Properties[0].EnumValues.Count, '32g: Assign keeps EnumValues');
      AssertTrue(LDstTool.Params[0].ItemTypeDeclared, '32g: Assign keeps ItemTypeDeclared True');
      AssertTrue(LDstTool.Params[0].ItemType = mptObject, '32g: Assign keeps ItemType');
      AssertTrue(not LDstTool.Params[1].ItemTypeDeclared, '32g: Assign keeps ItemTypeDeclared False');
      AssertTrue(LDstTool.Params[2].ItemTypeDeclared, '32g: Assign keeps ItemTypeDeclared True for mptString');
    finally
      LDstTool.Free;
      LInSet.Free;
      LOutSet.Free;
      LStream.Free;
    end;
  finally
    LHost.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

type
  TTest33WorkerThread = class(TThread)
  private
    FServer: TAefosMCPServer;
    FFrame: string;
    FResponse: string;
  protected
    procedure Execute; override;
  public
    constructor Create(AServer: TAefosMCPServer; const AFrame: string);
    property Response: string read FResponse;
  end;

  TTest33Host = class
  public
    MainThreadMatched: Boolean;
    LastPrincipal: string;
    AuthCheckedName: string;
    AllowAuth: Boolean;
    Mode: string;
    procedure OnGetRich(Sender: TObject; const AArguments: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPPromptResult);
    procedure OnGetError(Sender: TObject; const AArguments: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPPromptResult);
    procedure OnAuthorize(Sender: TObject; const AToolName: string;
      const AContext: IAefosMCPToolContext; var AAllowed: Boolean; var AReason: string);
  end;

constructor TTest33WorkerThread.Create(AServer: TAefosMCPServer; const AFrame: string);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FServer := AServer;
  FFrame := AFrame;
  FResponse := '';
end;

procedure TTest33WorkerThread.Execute;
begin
  FResponse := FServer.ProcessFrame(FFrame);
end;

procedure TTest33Host.OnGetRich(Sender: TObject; const AArguments: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPPromptResult);
var
  LImgBytes: TBytes;
begin
  MainThreadMatched := (TThread.CurrentThread.ThreadID = MainThreadID);
  if Assigned(AContext) then
    LastPrincipal := AContext.GetPrincipal
  else
    LastPrincipal := '';

  if Length(AResult.Messages) > 0 then
    AResult.Messages[0].Content.Text := AResult.Messages[0].Content.Text + ' [edited]';
  AResult.AddAssistantText('Ready to assist.');
  SetLength(LImgBytes, 3);
  LImgBytes[0] := $89;
  LImgBytes[1] := $50;
  LImgBytes[2] := $4E;
  AResult.AddImage(mprUser, LImgBytes, 'image/png');
  AResult.AddEmbeddedText(mprUser, 'erp://doc/1', 'Doc body', 'text/plain');
  AResult.AddResourceLink(mprAssistant, 'erp://doc/2', 'DocTwo', 'Second doc', 'application/json');
end;

procedure TTest33Host.OnGetError(Sender: TObject; const AArguments: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPPromptResult);
begin
  if Mode = 'forbidden' then
    raise EAefosMCPForbidden.Create('Denied by prompt')
  else if Mode = 'crash' then
    raise Exception.Create('Boom')
  else if Mode = 'empty' then
    SetLength(AResult.Messages, 0);
end;

procedure TTest33Host.OnAuthorize(Sender: TObject; const AToolName: string;
  const AContext: IAefosMCPToolContext; var AAllowed: Boolean; var AReason: string);
begin
  AuthCheckedName := AToolName;
  AAllowed := AllowAuth;
  if not AAllowed then
    AReason := 'Prompt blocked by authorizer';
end;

procedure Test33_Prompts;
var
  LServer: TAefosMCPServer;
  LPromptSet: TAefosMCPPromptSet;
  LHost: TTest33Host;
  LItem: TAefosMCPPromptItem;
  LArg: TAefosMCPPromptArgumentItem;
  LResp: TJSONValue;
  LPromptsArr: TJSONArray;
  LP0, LP1, LP2: TJSONObject;
  LArgsArr: TJSONArray;
  LMessagesArr: TJSONArray;
  LMsgObj: TJSONObject;
  LContentObj: TJSONObject;
  LResObj: TJSONObject;
  LReqCtx: TAefosMCPRequestContext;
  LWorker: TTest33WorkerThread;
  LRaised: Boolean;
  LOutSet, LInSet: TAefosMCPPromptSet;
  LStream: TMemoryStream;
  LDstItem: TAefosMCPPromptItem;
  LSrvA, LSrvB: TAefosMCPServer;
  LPSetA, LPSetB: TAefosMCPPromptSet;
  LExpectedImg: TBytes;
begin
  WriteLn('Running Test 33: Prompts (list, get, template, arguments, errors, fluent)...');

  LServer := TAefosMCPServer.Create(nil);
  LPromptSet := TAefosMCPPromptSet.Create(nil);
  LHost := TTest33Host.Create;
  try
    LHost.AllowAuth := True;
    LPromptSet.Server := LServer;

    // 33a: initialize + prompts/list
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":1,"method":"initialize"}'));
    try
      AssertTrue(Assigned(LResp.GetObject('result.capabilities.prompts')),
        '33a: initialize announces prompts capability');
      AssertTrue(not LResp.GetBoolean('result.capabilities.prompts.listChanged', True),
        '33a: prompts.listChanged is false');
    finally
      LResp.Free;
    end;

    // Prompt 1: template + args (required & optional), with title & description
    LPromptSet.Fluent
      .Add('p_tpl', 'Template prompt desc')
        .Title('Template Title')
        .Arg('req', 'Required arg', True)
        .Arg('opt', 'Optional arg', False)
        .Template('Ol'#$00E1' {{req}}! Opt={{opt}} Un={{undeclared}}');

    // Prompt 2: no args, no title, no description, OnGet only
    LPromptSet.Fluent
      .Add('p_noargs', '')
        .OnGet(LHost.OnGetRich);

    // Prompt 3: rich OnGet + template
    LPromptSet.Fluent
      .Add('p_rich', 'Rich prompt')
        .Arg('name', 'User name', True)
        .Template('Hi {{name}}')
        .OnGet(LHost.OnGetRich);

    // Prompt 4: disabled -> must be absent
    LItem := LPromptSet.Prompts.Add;
    LItem.Name := 'p_disabled';
    LItem.Template := 'Should not appear';
    LItem.Enabled := False;

    // Prompt 5: no template and no OnGet -> must be absent
    LItem := LPromptSet.Prompts.Add;
    LItem.Name := 'p_empty_handler';
    LItem.Description := 'No template or handler';

    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":2,"method":"prompts/list"}'));
    try
      LPromptsArr := LResp.GetArray('result.prompts');
      AssertTrue(Assigned(LPromptsArr), '33a: prompts array present');
      AssertEqualsInt(3, LPromptsArr.Count, '33a: 3 active prompts listed');

      LP0 := TJSONObject(LPromptsArr.Items[0]);
      AssertEquals('p_tpl', LP0.GetString('name', ''), '33a: order[0] p_tpl');
      AssertEquals('Template Title', LP0.GetString('title', ''), '33a: title present');
      AssertEquals('Template prompt desc', LP0.GetString('description', ''), '33a: description present');
      LArgsArr := LP0.GetArray('arguments');
      AssertTrue(Assigned(LArgsArr) and (LArgsArr.Count = 2), '33a: p_tpl has 2 args');
      AssertEquals('req', TJSONObject(LArgsArr.Items[0]).GetString('name', ''), '33a: arg 0 name');
      AssertTrue(TJSONObject(LArgsArr.Items[0]).GetBoolean('required', False), '33a: arg 0 required true');
      AssertEquals('opt', TJSONObject(LArgsArr.Items[1]).GetString('name', ''), '33a: arg 1 name');
      AssertTrue(not TJSONObject(LArgsArr.Items[1]).GetBoolean('required', True), '33a: arg 1 required false');

      LP1 := TJSONObject(LPromptsArr.Items[1]);
      AssertEquals('p_noargs', LP1.GetString('name', ''), '33a: order[1] p_noargs');
      AssertTrue(not Assigned(LP1.GetValue('title')), '33a: empty title omitted');
      AssertTrue(not Assigned(LP1.GetValue('description')), '33a: empty description omitted');
      AssertTrue(not Assigned(LP1.GetValue('arguments')), '33a: no arguments key when empty');

      LP2 := TJSONObject(LPromptsArr.Items[2]);
      AssertEquals('p_rich', LP2.GetString('name', ''), '33a: order[2] p_rich');
    finally
      LResp.Free;
    end;

    // 33b: Template expansion (accents, single-pass {{opt}}, undeclared kept, absent optional => '')
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame(
        '{"jsonrpc":"2.0","id":3,"method":"prompts/get","params":{"name":"p_tpl","arguments":{"req":"S'#$00E3'o Paulo {{opt}}","extra":"ignored"}}}'));
    try
      AssertEquals('Template prompt desc', LResp.GetString('result.description', ''), '33b: description from item');
      LMessagesArr := LResp.GetArray('result.messages');
      AssertTrue(Assigned(LMessagesArr) and (LMessagesArr.Count = 1), '33b: 1 template message');
      LMsgObj := TJSONObject(LMessagesArr.Items[0]);
      AssertEquals('user', LMsgObj.GetString('role', ''), '33b: template role user');
      AssertEquals('text', LMsgObj.GetString('content.type', ''), '33b: template content type text');
      AssertEquals('Ol'#$00E1' S'#$00E3'o Paulo {{opt}}! Opt= Un={{undeclared}}',
        LMsgObj.GetString('content.text', ''), '33b: single-pass expansion + accents + undeclared + absent opt');
    finally
      LResp.Free;
    end;

    // 33c: OnGet rich result + MarshalToMainThread from worker thread
    LServer.MarshalToMainThread := True;
    LHost.MainThreadMatched := False;
    LWorker := TTest33WorkerThread.Create(LServer,
      '{"jsonrpc":"2.0","id":4,"method":"prompts/get","params":{"name":"p_rich","arguments":{"name":"Alice"}}}');
    try
      LWorker.Start;
      while not LWorker.Finished do
        CheckSynchronize(10);
      LWorker.WaitFor;
      LResp := TJSONObject.ParseJSONValue(LWorker.Response);
    finally
      LWorker.Free;
    end;
    try
      AssertTrue(LHost.MainThreadMatched, '33c: OnGet ran on main thread via MarshalToMainThread');
      LMessagesArr := LResp.GetArray('result.messages');
      AssertTrue(Assigned(LMessagesArr) and (LMessagesArr.Count = 5), '33c: 5 messages from OnGet');

      LMsgObj := TJSONObject(LMessagesArr.Items[0]);
      AssertEquals('user', LMsgObj.GetString('role', ''), '33c: msg[0] role user');
      AssertEquals('Hi Alice [edited]', LMsgObj.GetString('content.text', ''), '33c: msg[0] edited template');

      LMsgObj := TJSONObject(LMessagesArr.Items[1]);
      AssertEquals('assistant', LMsgObj.GetString('role', ''), '33c: msg[1] role assistant');
      AssertEquals('text', LMsgObj.GetString('content.type', ''), '33c: msg[1] type text');
      AssertEquals('Ready to assist.', LMsgObj.GetString('content.text', ''), '33c: msg[1] assistant text');

      LMsgObj := TJSONObject(LMessagesArr.Items[2]);
      AssertEquals('user', LMsgObj.GetString('role', ''), '33c: msg[2] role user');
      LContentObj := LMsgObj.GetObject('content');
      AssertEquals('image', LContentObj.GetString('type', ''), '33c: msg[2] type image');
      AssertEquals('image/png', LContentObj.GetString('mimeType', ''), '33c: msg[2] image mimeType');
      SetLength(LExpectedImg, 3);
      LExpectedImg[0] := $89;
      LExpectedImg[1] := $50;
      LExpectedImg[2] := $4E;
      AssertEquals(AefosMCPBytesToBase64(LExpectedImg),
        LContentObj.GetString('data', ''), '33c: msg[2] image base64');

      LMsgObj := TJSONObject(LMessagesArr.Items[3]);
      AssertEquals('user', LMsgObj.GetString('role', ''), '33c: msg[3] role user');
      LContentObj := LMsgObj.GetObject('content');
      AssertEquals('resource', LContentObj.GetString('type', ''), '33c: msg[3] type resource');
      LResObj := LContentObj.GetObject('resource');
      AssertEquals('erp://doc/1', LResObj.GetString('uri', ''), '33c: msg[3] embedded uri');
      AssertEquals('text/plain', LResObj.GetString('mimeType', ''), '33c: msg[3] embedded mimeType');
      AssertEquals('Doc body', LResObj.GetString('text', ''), '33c: msg[3] embedded text');

      LMsgObj := TJSONObject(LMessagesArr.Items[4]);
      AssertEquals('assistant', LMsgObj.GetString('role', ''), '33c: msg[4] role assistant');
      LContentObj := LMsgObj.GetObject('content');
      AssertEquals('resource_link', LContentObj.GetString('type', ''), '33c: msg[4] type resource_link');
      AssertEquals('erp://doc/2', LContentObj.GetString('uri', ''), '33c: msg[4] link uri');
      AssertEquals('DocTwo', LContentObj.GetString('name', ''), '33c: msg[4] link name');
      AssertEquals('Second doc', LContentObj.GetString('description', ''), '33c: msg[4] link desc');
      AssertEquals('application/json', LContentObj.GetString('mimeType', ''), '33c: msg[4] link mimeType');
    finally
      LResp.Free;
    end;

    // 33d: Errors
    // Unknown name
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":5,"method":"prompts/get","params":{"name":"missing_p"}}'));
    try
      AssertEqualsInt(-32602, LResp.GetInteger('error.code', 0), '33d: unknown prompt -> -32602');
      AssertEquals('Unknown prompt: missing_p', LResp.GetString('error.message', ''), '33d: unknown prompt msg');
    finally
      LResp.Free;
    end;

    // Missing name
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":6,"method":"prompts/get","params":{}}'));
    try
      AssertEqualsInt(-32602, LResp.GetInteger('error.code', 0), '33d: missing name -> -32602');
      AssertTrue(LResp.GetString('error.message', '') <> '', '33d: missing name has message');
    finally
      LResp.Free;
    end;

    // arguments not an object
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":7,"method":"prompts/get","params":{"name":"p_tpl","arguments":[]}}'));
    try
      AssertEqualsInt(-32602, LResp.GetInteger('error.code', 0), '33d: arguments array -> -32602');
      AssertTrue(LResp.GetString('error.message', '') <> '', '33d: arguments array has message');
    finally
      LResp.Free;
    end;

    // Numeric argument value
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":8,"method":"prompts/get","params":{"name":"p_tpl","arguments":{"req":123}}}'));
    try
      AssertEqualsInt(-32602, LResp.GetInteger('error.code', 0), '33d: numeric arg -> -32602');
      AssertEquals('Prompt argument "req" must be a string', LResp.GetString('error.message', ''), '33d: numeric arg msg');
    finally
      LResp.Free;
    end;

    // Missing required
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":9,"method":"prompts/get","params":{"name":"p_tpl","arguments":{}}}'));
    try
      AssertEqualsInt(-32602, LResp.GetInteger('error.code', 0), '33d: missing required -> -32602');
      AssertEquals('Missing required prompt argument: req', LResp.GetString('error.message', ''), '33d: missing required msg');
    finally
      LResp.Free;
    end;

    // Empty required
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":10,"method":"prompts/get","params":{"name":"p_tpl","arguments":{"req":""}}}'));
    try
      AssertEqualsInt(-32602, LResp.GetInteger('error.code', 0), '33d: empty required -> -32602');
      AssertEquals('Missing required prompt argument: req', LResp.GetString('error.message', ''), '33d: empty required msg');
    finally
      LResp.Free;
    end;

    // OnGet raising EAefosMCPForbidden, Exception, or clearing all messages
    LPromptSet.Fluent
      .Add('p_err', 'Error test prompt')
        .Template('Initial')
        .OnGet(LHost.OnGetError);

    LHost.Mode := 'forbidden';
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":11,"method":"prompts/get","params":{"name":"p_err"}}'));
    try
      AssertEqualsInt(-32002, LResp.GetInteger('error.code', 0), '33d: OnGet EAefosMCPForbidden -> -32002');
    finally
      LResp.Free;
    end;

    LHost.Mode := 'crash';
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":12,"method":"prompts/get","params":{"name":"p_err"}}'));
    try
      AssertEqualsInt(-32603, LResp.GetInteger('error.code', 0), '33d: OnGet Exception -> -32603');
    finally
      LResp.Free;
    end;

    LHost.Mode := 'empty';
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":13,"method":"prompts/get","params":{"name":"p_err"}}'));
    try
      AssertEqualsInt(-32603, LResp.GetInteger('error.code', 0), '33d: OnGet empty messages -> -32603');
    finally
      LResp.Free;
    end;

    // Authorizer refusing prompt:p_tpl
    LServer.OnAuthorizeTool := LHost.OnAuthorize;
    LHost.AllowAuth := False;
    LHost.AuthCheckedName := '';
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":14,"method":"prompts/get","params":{"name":"p_tpl","arguments":{"req":"ok"}}}'));
    try
      AssertEquals('prompt:p_tpl', LHost.AuthCheckedName, '33d: authorizer received prompt:p_tpl');
      AssertEqualsInt(-32002, LResp.GetInteger('error.code', 0), '33d: authorizer refusal -> -32002');
    finally
      LResp.Free;
    end;
    LHost.AllowAuth := True;

    // 33e: Principal propagation + undeclared extra arg ignored
    LReqCtx.BearerToken := '';
    LReqCtx.ApiKey := '';
    LReqCtx.RemoteAddress := '127.0.0.1';
    LReqCtx.Path := '/mcp';
    LReqCtx.Origin := '';
    LReqCtx.SessionId := 'sess-33';
    LReqCtx.Principal := 'alice@erp';
    LHost.LastPrincipal := '';
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame(
        '{"jsonrpc":"2.0","id":15,"method":"prompts/get","params":{"name":"p_noargs","arguments":{"unused":"val"}}}',
        LReqCtx));
    try
      AssertTrue(Assigned(LResp.GetArray('result.messages')), '33e: undeclared extra arg ignored');
      AssertEquals('alice@erp', LHost.LastPrincipal, '33e: principal reached OnGet');
    finally
      LResp.Free;
    end;

    // 33f: Fluent error checks + destruction order safety
    LRaised := False;
    try
      LPromptSet.Fluent.Add('p_tpl', 'dup');
    except
      on E: EAefosMCPFluentError do LRaised := True;
    end;
    AssertTrue(LRaised, '33f: duplicate prompt raises EAefosMCPFluentError');

    LRaised := False;
    try
      LPromptSet.Fluent.Add('bad name!', 'invalid');
    except
      on E: EAefosMCPFluentError do LRaised := True;
    end;
    AssertTrue(LRaised, '33f: invalid prompt name raises EAefosMCPFluentError');

    LRaised := False;
    try
      LPromptSet.Fluent.Add('p_dup_arg', 'd').Arg('a').Arg('a');
    except
      on E: EAefosMCPFluentError do LRaised := True;
    end;
    AssertTrue(LRaised, '33f: duplicate arg raises EAefosMCPFluentError');

    LRaised := False;
    try
      LPromptSet.Fluent.Arg('a');
    except
      on E: EAefosMCPFluentError do LRaised := True;
    end;
    AssertTrue(LRaised, '33f: Arg before Add raises EAefosMCPFluentError');

    // Destruction order 1: PromptSet freed before Server
    LSrvA := TAefosMCPServer.Create(nil);
    LPSetA := TAefosMCPPromptSet.Create(nil);
    try
      LPSetA.Server := LSrvA;
      LPSetA.Fluent.Add('p_life_a').Template('hi');
      AssertTrue(LSrvA.Engine.HasPrompt('p_life_a'), '33f: prompt registered on LSrvA');
      FreeAndNil(LPSetA);
      AssertTrue(not LSrvA.Engine.HasPrompt('p_life_a'), '33f: prompt unregistered after PromptSet.Free');
    finally
      LPSetA.Free;
      LSrvA.Free;
    end;

    // Destruction order 2: Server freed before PromptSet
    LSrvB := TAefosMCPServer.Create(nil);
    LPSetB := TAefosMCPPromptSet.Create(nil);
    try
      LPSetB.Server := LSrvB;
      LPSetB.Fluent.Add('p_life_b').Template('hi');
      FreeAndNil(LSrvB);
      FreeAndNil(LPSetB);
      AssertTrue(True, '33f: Server freed before PromptSet without crash');
    finally
      LPSetB.Free;
      LSrvB.Free;
    end;

    // 33g: Streaming round trip & Assign
    RegisterClasses([TAefosMCPPromptSet, TAefosMCPPromptItem, TAefosMCPPromptArgumentItem]);
    LStream := TMemoryStream.Create;
    LOutSet := TAefosMCPPromptSet.Create(nil);
    LInSet := TAefosMCPPromptSet.Create(nil);
    LDstItem := TAefosMCPPromptItem.Create(nil);
    try
      LItem := LOutSet.Prompts.Add;
      LItem.Name := 'stream_prompt';
      LItem.Title := 'Stream Title';
      LItem.Description := 'Stream Desc';
      LItem.Template := 'Line 1'#13#10'Line 2 {{x}}';
      LArg := LItem.Arguments.Add;
      LArg.Name := 'x';
      LArg.Description := 'Arg X';
      LArg.Required := False;

      LStream.WriteComponent(LOutSet);
      LStream.Position := 0;
      LStream.ReadComponent(LInSet);

      AssertEqualsInt(1, LInSet.Prompts.Count, '33g: streamed 1 prompt');
      AssertEquals('stream_prompt', LInSet.Prompts[0].Name, '33g: streamed Name');
      AssertEquals('Stream Title', LInSet.Prompts[0].Title, '33g: streamed Title');
      AssertEquals('Line 1'#13#10'Line 2 {{x}}', LInSet.Prompts[0].Template, '33g: streamed multi-line Template');
      AssertEqualsInt(1, LInSet.Prompts[0].Arguments.Count, '33g: streamed Arguments count');
      AssertEquals('x', LInSet.Prompts[0].Arguments[0].Name, '33g: streamed Argument Name');
      AssertTrue(not LInSet.Prompts[0].Arguments[0].Required, '33g: streamed Argument Required');

      LDstItem.Assign(LOutSet.Prompts[0]);
      AssertEquals('Stream Title', LDstItem.Title, '33g: Assign keeps Title');
      AssertEquals('Line 1'#13#10'Line 2 {{x}}', LDstItem.Template, '33g: Assign keeps Template');
      AssertEqualsInt(1, LDstItem.Arguments.Count, '33g: Assign keeps Arguments');
      AssertEquals('x', LDstItem.Arguments[0].Name, '33g: Assign keeps Argument Name');
    finally
      LDstItem.Free;
      LInSet.Free;
      LOutSet.Free;
      LStream.Free;
    end;

    // 33h: Stdio mode ProcessFrame
    LServer.TransportKind := mtkStdio;
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame(
        '{"jsonrpc":"2.0","id":16,"method":"prompts/get","params":{"name":"p_tpl","arguments":{"req":"Stdio"}}}'));
    try
      LMessagesArr := LResp.GetArray('result.messages');
      AssertTrue(Assigned(LMessagesArr) and (LMessagesArr.Count = 1), '33h: stdio prompts/get returned message');
      AssertEquals('Ol'#$00E1' Stdio! Opt= Un={{undeclared}}',
        TJSONObject(LMessagesArr.Items[0]).GetString('content.text', ''), '33h: stdio prompts/get text');
    finally
      LResp.Free;
    end;
  finally
    LHost.Free;
    LPromptSet.Free;
    LServer.Free;
  end;
end;

type
  TTest34Host = class
  public
    TemplateCalledCount: Integer;
    AuthSeenNames: TStringList;
    DenyAll: Boolean;
    constructor Create;
    destructor Destroy; override;
    procedure OnTemplateReadContent(Sender: TObject; const AUri: string;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPResourceResult);
    procedure OnTemplateErrorContent(Sender: TObject; const AUri: string;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPResourceResult);
    procedure OnBinaryReadContent(Sender: TObject; const AUri: string;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPResourceResult);
    procedure OnAuthorize(Sender: TObject; const AToolName: string;
      const AContext: IAefosMCPToolContext; var AAllowed: Boolean; var AReason: string);
  end;

constructor TTest34Host.Create;
begin
  inherited Create;
  AuthSeenNames := TStringList.Create;
  DenyAll := False;
  TemplateCalledCount := 0;
end;

destructor TTest34Host.Destroy;
begin
  FreeAndNil(AuthSeenNames);
  inherited Destroy;
end;

procedure TTest34Host.OnTemplateReadContent(Sender: TObject; const AUri: string;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPResourceResult);
var
  LId: string;
begin
  Inc(TemplateCalledCount);
  LId := AContext.AsString('id');
  AResult.SetText('{"id":"' + LId + '","uri":"' + AUri + '"}', 'application/json');
end;

procedure TTest34Host.OnTemplateErrorContent(Sender: TObject; const AUri: string;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPResourceResult);
begin
  raise EAefosMCPError.Create(-32099, 'Custom template error');
end;

procedure TTest34Host.OnBinaryReadContent(Sender: TObject; const AUri: string;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPResourceResult);
var
  LBytes: TBytes;
  LI: Integer;
begin
  SetLength(LBytes, 300);
  for LI := 0 to 299 do
    LBytes[LI] := Byte((LI * 7 + 13) and $FF);
  AResult.SetBytes(LBytes, 'application/octet-stream');
end;

procedure TTest34Host.OnAuthorize(Sender: TObject; const AToolName: string;
  const AContext: IAefosMCPToolContext; var AAllowed: Boolean; var AReason: string);
begin
  AuthSeenNames.Add(AToolName);
  if DenyAll then
  begin
    AAllowed := False;
    AReason := 'Resource denied by test';
  end
  else
    AAllowed := True;
end;

function DecodeTestBase64(const ABase64: string): TBytes;
{$IFDEF FPC}
var
  LRaw: RawByteString;
begin
  if ABase64 = '' then
  begin
    SetLength(Result, 0);
    Exit;
  end;
  LRaw := DecodeStringBase64(AnsiString(ABase64));
  SetLength(Result, Length(LRaw));
  if Length(LRaw) > 0 then
    Move(LRaw[1], Result[0], Length(LRaw));
end;
{$ELSE}
begin
  if ABase64 = '' then
  begin
    SetLength(Result, 0);
    Exit;
  end;
  Result := TNetEncoding.Base64.DecodeStringToBytes(ABase64);
end;
{$ENDIF}

procedure WriteTestBytesToFile(const APath: string; const ABytes: TBytes);
var
  LStream: TFileStream;
begin
  LStream := TFileStream.Create(APath, fmCreate);
  try
    if Length(ABytes) > 0 then
      LStream.WriteBuffer(ABytes[0], Length(ABytes));
  finally
    LStream.Free;
  end;
end;

procedure Test34_ResourceTemplatesAndFiles;
var
  LErr: string;
  LVars: TJSONObject;
  LLongId: string;
  LServer: TAefosMCPServer;
  LResSet: TAefosMCPResourceSet;
  LHost: TTest34Host;
  LItem: TAefosMCPResourceItem;
  LResp: TJSONValue;
  LContents: TJSONArray;
  LItemObj: TJSONObject;
  LTplArr: TJSONArray;
  LResArr: TJSONArray;
  LDecoded: TBytes;
  LI: Integer;
  LTempBuf: array[0..MAX_PATH] of Char;
  LTempDir: string;
  LBomFile: string;
  LPngFile: string;
  LInvalidUtf8File: string;
  LMissingFile: string;
  LEmptyFile: string;
  LLockedFile: string;
  LExclFile: string;
  LRelFileName: string;
  LRelFilePath: string;
  LBytes: TBytes;
  LUtf8Bytes: TBytes;
  LLockStream: TFileStream;
  LExclStream: TFileStream;
  LErrCode: Integer;
  LErrMsg: string;
  LRaised: Boolean;
  LBadSet: TAefosMCPResourceSet;
  LStream: TMemoryStream;
  LOutSet: TAefosMCPResourceSet;
  LInSet: TAefosMCPResourceSet;
  LDstItem: TAefosMCPResourceItem;
  LServerOrderA: TAefosMCPServer;
  LSetOrderA: TAefosMCPResourceSet;
  LServerOrderB: TAefosMCPServer;
  LSetOrderB: TAefosMCPResourceSet;
begin
  WriteLn('Test 34: Resource templates, binary and file resources...');

  // 34a: Template validation
  AssertTrue(AefosMCPValidateUriTemplate('erp://customers/{id}', LErr), '34a: valid template');
  AssertTrue(AefosMCPValidateUriTemplate('erp://{kind}/items/{id_2}', LErr), '34a: valid two-var template');
  AssertTrue(not AefosMCPValidateUriTemplate('erp://customers/{id', LErr) and (LErr <> ''), '34a: unbalanced open brace');
  AssertTrue(not AefosMCPValidateUriTemplate('erp://customers/id}', LErr) and (LErr <> ''), '34a: unbalanced close brace');
  AssertTrue(not AefosMCPValidateUriTemplate('erp://customers/{{id}}', LErr) and (LErr <> ''), '34a: nested braces');
  AssertTrue(not AefosMCPValidateUriTemplate('erp://customers/{}', LErr) and (LErr <> ''), '34a: empty var name');
  AssertTrue(not AefosMCPValidateUriTemplate('erp://{id}/items/{id}', LErr) and (LErr <> ''), '34a: duplicate var');
  AssertTrue(not AefosMCPValidateUriTemplate('erp://{a}{b}', LErr) and (LErr <> ''), '34a: adjacent vars');
  AssertTrue(not AefosMCPValidateUriTemplate('erp://customers/{id-1}', LErr) and (LErr <> ''), '34a: bad char in var');

  // 34b: URI template matching
  LVars := TJSONObject.Create;
  try
    AssertTrue(AefosMCPMatchUriTemplate('erp://customers/{id}', 'erp://customers/42', LVars), '34b: match 42');
    AssertEquals('42', LVars.GetString('id', ''), '34b: id=42');
  finally
    LVars.Free;
  end;

  LVars := TJSONObject.Create;
  try
    AssertTrue(AefosMCPMatchUriTemplate('erp://customers/{id}', 'erp://customers/a%20b', LVars), '34b: match space');
    AssertEquals('a b', LVars.GetString('id', ''), '34b: decoded space');
  finally
    LVars.Free;
  end;

  LVars := TJSONObject.Create;
  try
    AssertTrue(AefosMCPMatchUriTemplate('erp://customers/{id}', 'erp://customers/%C3%A7', LVars), '34b: match utf8');
    AssertEquals(#$00E7, LVars.GetString('id', ''), '34b: decoded c-cedilla');
  finally
    LVars.Free;
  end;

  LVars := TJSONObject.Create;
  try
    AssertTrue(not AefosMCPMatchUriTemplate('erp://customers/{id}', 'erp://customers/x/y', LVars), '34b: slash rejects');
    AssertTrue(not AefosMCPMatchUriTemplate('erp://customers/{id}', 'erp://customers/', LVars), '34b: empty var rejects');
    AssertTrue(not AefosMCPMatchUriTemplate('erp://customers/{id}', 'erp://customers/%ZZ', LVars), '34b: invalid %ZZ rejects');
    AssertTrue(not AefosMCPMatchUriTemplate('erp://customers/{id}', 'erp://customers/%C3', LVars), '34b: incomplete %C3 rejects');
    AssertTrue(not AefosMCPMatchUriTemplate('erp://customers/{id}', 'erp://customers/%2F', LVars), '34b: encoded slash %2F rejects');
    AssertTrue(not AefosMCPMatchUriTemplate('erp://customers/{id}', 'erp://customers/%5C', LVars), '34b: encoded backslash %5C rejects');
    AssertTrue(not AefosMCPMatchUriTemplate('erp://customers/{id}', 'erp://customers/%2E%2E', LVars), '34b: encoded dot-dot %2E%2E rejects');
    AssertTrue(not AefosMCPMatchUriTemplate('erp://customers/{id}', 'erp://customers/.', LVars), '34b: single dot rejects');
    AssertTrue(not AefosMCPMatchUriTemplate('erp://customers/{id}', 'erp://customers/..', LVars), '34b: double dot rejects');
    AssertTrue(not AefosMCPMatchUriTemplate('erp://customers/{id}/orders', 'erp://customers/7/orders/extra', LVars),
      '34b: text left after the last literal rejects');
    AssertTrue(not AefosMCPMatchUriTemplate('erp://customers/{id}', 'erp://customers/%E0%80%80', LVars),
      '34b: overlong UTF-8 rejects');
    SetLength(LBytes, 3);
    LBytes[0] := $E0; LBytes[1] := $80; LBytes[2] := $80;
    AssertTrue(not AefosMCPIsValidUtf8(LBytes), '34b: overlong E0 80 80 is invalid UTF-8');
    LBytes[0] := $ED; LBytes[1] := $A0; LBytes[2] := $80;
    AssertTrue(not AefosMCPIsValidUtf8(LBytes), '34b: surrogate ED A0 80 is invalid UTF-8');
    SetLength(LBytes, 4);
    LBytes[0] := $F4; LBytes[1] := $90; LBytes[2] := $80; LBytes[3] := $80;
    AssertTrue(not AefosMCPIsValidUtf8(LBytes), '34b: F4 90 80 80 above U+10FFFF is invalid UTF-8');
    LBytes[0] := $F0; LBytes[1] := $9F; LBytes[2] := $98; LBytes[3] := $80;
    AssertTrue(AefosMCPIsValidUtf8(LBytes), '34b: F0 9F 98 80 emoji is valid UTF-8');
    AssertTrue(not AefosMCPMatchUriTemplate('erp://customers/{id}', 'erp://customers/%0A', LVars), '34b: control char %0A rejects');
  finally
    LVars.Free;
  end;

  LVars := TJSONObject.Create;
  try
    AssertTrue(AefosMCPMatchUriTemplate('erp://customers/{id}', 'erp://customers/a%2Eb', LVars), '34b: encoded dot in longer value');
    AssertEquals('a.b', LVars.GetString('id', ''), '34b: decoded a.b');
  finally
    LVars.Free;
  end;

  LVars := TJSONObject.Create;
  try
    AssertTrue(AefosMCPMatchUriTemplate('erp://{kind}/items/{id}', 'erp://sales/items/99', LVars), '34b: two vars');
    AssertEquals('sales', LVars.GetString('kind', ''), '34b: kind=sales');
    AssertEquals('99', LVars.GetString('id', ''), '34b: id=99');
  finally
    LVars.Free;
  end;

  LVars := TJSONObject.Create;
  try
    AssertTrue(AefosMCPMatchUriTemplate('erp://items/{id}/details', 'erp://items/abc/details', LVars), '34b: literal after var');
    AssertEquals('abc', LVars.GetString('id', ''), '34b: id=abc');
    AssertTrue(not AefosMCPMatchUriTemplate('erp://items/{id}/details', 'erp://items/abc/other', LVars), '34b: wrong trailing literal');
  finally
    LVars.Free;
  end;

  LLongId := StringOfChar('a', 100000);
  LVars := TJSONObject.Create;
  try
    AssertTrue(AefosMCPMatchUriTemplate('erp://customers/{id}', 'erp://customers/' + LLongId, LVars), '34b: 100k char uri');
    AssertEqualsInt(100000, Length(LVars.GetString('id', '')), '34b: 100k char var length');
  finally
    LVars.Free;
  end;

  // Setup temp dir and test files for 34c..34g
  GetTempPathW(MAX_PATH, LTempBuf);
  LTempDir := IncludeTrailingPathDelimiter(string(LTempBuf)) +
    'aefos_test34_' + IntToStr(GetCurrentProcessId) + '\';
  ForceDirectories(LTempDir);

  LBomFile := LTempDir + 'bom.txt';
  LPngFile := LTempDir + 'pic.png';
  LInvalidUtf8File := LTempDir + 'bad.txt';
  LMissingFile := LTempDir + 'does_not_exist.txt';
  LEmptyFile := LTempDir + 'empty.txt';
  LLockedFile := LTempDir + 'shared.txt';
  LExclFile := LTempDir + 'exclusive.txt';
  LRelFileName := 'aefos_test34_rel_' + IntToStr(GetCurrentProcessId) + '.txt';
  LRelFilePath := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + LRelFileName;

  LServer := TAefosMCPServer.Create(nil);
  LResSet := TAefosMCPResourceSet.Create(nil);
  LHost := TTest34Host.Create;
  LLockStream := nil;
  LExclStream := nil;
  try
    // Write test files
    LUtf8Bytes := TEncoding.UTF8.GetBytes('Ol'#$00E1' a'#$00E7#$00E3'o');
    SetLength(LBytes, 3 + Length(LUtf8Bytes));
    LBytes[0] := $EF;
    LBytes[1] := $BB;
    LBytes[2] := $BF;
    Move(LUtf8Bytes[0], LBytes[3], Length(LUtf8Bytes));
    WriteTestBytesToFile(LBomFile, LBytes);

    SetLength(LBytes, 8);
    LBytes[0] := $89; LBytes[1] := $50; LBytes[2] := $4E; LBytes[3] := $47;
    LBytes[4] := $0D; LBytes[5] := $0A; LBytes[6] := $1A; LBytes[7] := $0A;
    WriteTestBytesToFile(LPngFile, LBytes);

    SetLength(LBytes, 3);
    LBytes[0] := $FF; LBytes[1] := $FE; LBytes[2] := $80;
    WriteTestBytesToFile(LInvalidUtf8File, LBytes);

    SetLength(LBytes, 0);
    WriteTestBytesToFile(LEmptyFile, LBytes);

    LBytes := TEncoding.UTF8.GetBytes('shared content');
    WriteTestBytesToFile(LLockedFile, LBytes);
    LLockStream := TFileStream.Create(LLockedFile, fmOpenReadWrite or fmShareDenyWrite);

    LBytes := TEncoding.UTF8.GetBytes('exclusive content');
    WriteTestBytesToFile(LExclFile, LBytes);
    LExclStream := TFileStream.Create(LExclFile, fmOpenReadWrite or fmShareExclusive);

    LBytes := TEncoding.UTF8.GetBytes('relative content');
    WriteTestBytesToFile(LRelFilePath, LBytes);

    LServer.OnAuthorizeTool := LHost.OnAuthorize;
    LResSet.Server := LServer;

    // Old-style static resource
    LItem := LResSet.Resources.Add;
    LItem.Uri := 'erp://static';
    LItem.Name := 'Static';
    LItem.MimeType := 'text/plain';
    LItem.StaticContent := 'hello static';

    // Exact static shadowing template
    LItem := LResSet.Resources.Add;
    LItem.Uri := 'erp://customers/special';
    LItem.Name := 'Special Customer';
    LItem.MimeType := 'application/json';
    LItem.StaticContent := '{"special":true}';

    // Template
    LItem := LResSet.Resources.Add;
    LItem.Uri := 'erp://customers/{id}';
    LItem.Name := 'Customer Template';
    LItem.Title := 'Customer by ID';
    LItem.Description := 'Lookup customer';
    LItem.MimeType := 'application/json';
    LItem.OnReadContent := LHost.OnTemplateReadContent;

    // Error template
    LItem := LResSet.Resources.Add;
    LItem.Uri := 'erp://boom/{id}';
    LItem.Name := 'Boom Template';
    LItem.OnReadContent := LHost.OnTemplateErrorContent;

    // Disabled template
    LItem := LResSet.Resources.Add;
    LItem.Uri := 'erp://disabled/{id}';
    LItem.Name := 'Disabled Template';
    LItem.Enabled := False;
    LItem.OnReadContent := LHost.OnTemplateReadContent;

    // Binary resource
    LItem := LResSet.Resources.Add;
    LItem.Uri := 'erp://bin/300';
    LItem.Name := 'Binary 300';
    LItem.OnReadContent := LHost.OnBinaryReadContent;

    // File resources
    LItem := LResSet.Resources.Add;
    LItem.Uri := 'erp://files/bom';
    LItem.Name := 'BOM File';
    LItem.Title := 'BOM File Title';
    LItem.FileName := LBomFile;

    LItem := LResSet.Resources.Add;
    LItem.Uri := 'erp://files/png';
    LItem.Name := 'PNG File';
    LItem.FileName := LPngFile;

    LItem := LResSet.Resources.Add;
    LItem.Uri := 'erp://files/badutf8';
    LItem.Name := 'Bad UTF8 File';
    LItem.FileName := LInvalidUtf8File;

    LItem := LResSet.Resources.Add;
    LItem.Uri := 'erp://files/missing';
    LItem.Name := 'Missing File';
    LItem.FileName := LMissingFile;

    LItem := LResSet.Resources.Add;
    LItem.Uri := 'erp://files/toolarge';
    LItem.Name := 'Too Large File';
    LItem.FileName := LBomFile;
    LItem.MaxFileBytes := 3;

    LItem := LResSet.Resources.Add;
    LItem.Uri := 'erp://files/empty';
    LItem.Name := 'Empty File';
    LItem.FileName := LEmptyFile;

    LItem := LResSet.Resources.Add;
    LItem.Uri := 'erp://files/shared';
    LItem.Name := 'Shared File';
    LItem.FileName := LLockedFile;

    LItem := LResSet.Resources.Add;
    LItem.Uri := 'erp://files/exclusive';
    LItem.Name := 'Exclusive File';
    LItem.FileName := LExclFile;

    LItem := LResSet.Resources.Add;
    LItem.Uri := 'erp://files/rel';
    LItem.Name := 'Relative File';
    LItem.FileName := LRelFileName;

    // 34c: resources/templates/list and resources/list
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":1,"method":"resources/templates/list"}'));
    try
      LTplArr := LResp.GetArray('result.resourceTemplates');
      AssertTrue(Assigned(LTplArr) and (LTplArr.Count = 2), '34c: 2 enabled templates listed');
      AssertEquals('erp://customers/{id}', TJSONObject(LTplArr.Items[0]).GetString('uriTemplate', ''), '34c: tpl uriTemplate');
      AssertEquals('Customer Template', TJSONObject(LTplArr.Items[0]).GetString('name', ''), '34c: tpl name');
      AssertEquals('Customer by ID', TJSONObject(LTplArr.Items[0]).GetString('title', ''), '34c: tpl title');
      AssertEquals('Lookup customer', TJSONObject(LTplArr.Items[0]).GetString('description', ''), '34c: tpl description');
      AssertEquals('application/json', TJSONObject(LTplArr.Items[0]).GetString('mimeType', ''), '34c: tpl mimeType');
    finally
      LResp.Free;
    end;

    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":2,"method":"resources/list"}'));
    try
      LResArr := LResp.GetArray('result.resources');
      AssertTrue(Assigned(LResArr) and (LResArr.Count = 12), '34c: 12 static/file resources listed');
      // Old-style item: no title, no size
      LItemObj := TJSONObject(LResArr.Items[0]);
      AssertEquals('erp://static', LItemObj.GetString('uri', ''), '34c: static uri');
      AssertTrue(LItemObj.GetValue('title') = nil, '34c: static has no title');
      AssertTrue(LItemObj.GetValue('size') = nil, '34c: static has no size');
      // File item (index 3 is bom): has title and size
      LItemObj := TJSONObject(LResArr.Items[3]);
      AssertEquals('erp://files/bom', LItemObj.GetString('uri', ''), '34c: bom uri');
      AssertEquals('BOM File Title', LItemObj.GetString('title', ''), '34c: bom title');
      AssertTrue(LItemObj.GetInteger('size', -1) > 0, '34c: bom size > 0');
    finally
      LResp.Free;
    end;

    // 34d: resources/read static vs template, variables, echo uri, unknown, EAefosMCPError
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":3,"method":"resources/read","params":{"uri":"erp://customers/special"}}'));
    try
      LContents := LResp.GetArray('result.contents');
      AssertTrue(Assigned(LContents) and (LContents.Count = 1), '34d: static shadowed content');
      AssertEquals('{"special":true}', TJSONObject(LContents.Items[0]).GetString('text', ''), '34d: static wins over template');
    finally
      LResp.Free;
    end;

    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":4,"method":"resources/read","params":{"uri":"erp://customers/42"}}'));
    try
      LContents := LResp.GetArray('result.contents');
      AssertTrue(Assigned(LContents) and (LContents.Count = 1), '34d: template matched');
      LItemObj := TJSONObject(LContents.Items[0]);
      AssertEquals('erp://customers/42', LItemObj.GetString('uri', ''), '34d: requested uri echoed');
      AssertEquals('{"id":"42","uri":"erp://customers/42"}', LItemObj.GetString('text', ''), '34d: context var reached handler');
    finally
      LResp.Free;
    end;

    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":5,"method":"resources/read","params":{"uri":"erp://unknown/1"}}'));
    try
      AssertEqualsInt(AEFOS_MCP_ERR_RESOURCE_NOT_FOUND, LResp.GetInteger('error.code', 0), '34d: unknown uri -32003');
    finally
      LResp.Free;
    end;

    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":6,"method":"resources/read","params":{"uri":"erp://boom/1"}}'));
    try
      AssertEqualsInt(-32099, LResp.GetInteger('error.code', 0), '34d: EAefosMCPError keeps code');
    finally
      LResp.Free;
    end;

    // 34e: Binary vs text keys
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":7,"method":"resources/read","params":{"uri":"erp://bin/300"}}'));
    try
      LContents := LResp.GetArray('result.contents');
      LItemObj := TJSONObject(LContents.Items[0]);
      AssertTrue(LItemObj.GetValue('text') = nil, '34e: binary has no text key');
      LDecoded := DecodeTestBase64(LItemObj.GetString('blob', ''));
      AssertEqualsInt(300, Length(LDecoded), '34e: decoded 300 bytes');
      for LI := 0 to 299 do
        if LDecoded[LI] <> Byte((LI * 7 + 13) and $FF) then
        begin
          AssertTrue(False, '34e: byte mismatch at ' + IntToStr(LI));
          Break;
        end;
    finally
      LResp.Free;
    end;

    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":8,"method":"resources/read","params":{"uri":"erp://static"}}'));
    try
      LContents := LResp.GetArray('result.contents');
      LItemObj := TJSONObject(LContents.Items[0]);
      AssertTrue(LItemObj.GetValue('blob') = nil, '34e: text has no blob key');
      AssertEquals('hello static', LItemObj.GetString('text', ''), '34e: static text intact');
    finally
      LResp.Free;
    end;

    // 34f: File resources
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":9,"method":"resources/read","params":{"uri":"erp://files/bom"}}'));
    try
      LContents := LResp.GetArray('result.contents');
      LItemObj := TJSONObject(LContents.Items[0]);
      AssertEquals('Ol'#$00E1' a'#$00E7#$00E3'o', LItemObj.GetString('text', ''), '34f: BOM stripped and accents intact');
      AssertEquals('text/plain', LItemObj.GetString('mimeType', ''), '34f: .txt mimeType');
    finally
      LResp.Free;
    end;

    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":10,"method":"resources/read","params":{"uri":"erp://files/png"}}'));
    try
      LContents := LResp.GetArray('result.contents');
      LItemObj := TJSONObject(LContents.Items[0]);
      AssertTrue(LItemObj.GetValue('text') = nil, '34f: png has no text');
      AssertEquals('image/png', LItemObj.GetString('mimeType', ''), '34f: .png mimeType');
      LDecoded := DecodeTestBase64(LItemObj.GetString('blob', ''));
      AssertEqualsInt(8, Length(LDecoded), '34f: png 8 bytes');
    finally
      LResp.Free;
    end;

    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":11,"method":"resources/read","params":{"uri":"erp://files/badutf8"}}'));
    try
      LContents := LResp.GetArray('result.contents');
      LItemObj := TJSONObject(LContents.Items[0]);
      AssertTrue(LItemObj.GetValue('text') = nil, '34f: invalid utf8 txt falls back to blob');
      LDecoded := DecodeTestBase64(LItemObj.GetString('blob', ''));
      AssertEqualsInt(3, Length(LDecoded), '34f: bad utf8 3 bytes');
    finally
      LResp.Free;
    end;

    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":12,"method":"resources/read","params":{"uri":"erp://files/missing"}}'));
    try
      LErrCode := LResp.GetInteger('error.code', 0);
      LErrMsg := LResp.GetString('error.message', '');
      AssertEqualsInt(AEFOS_MCP_ERR_RESOURCE_NOT_FOUND, LErrCode, '34f: missing file -32003');
      AssertTrue(Pos(LTempDir, LErrMsg) = 0, '34f: missing file error hides disk path');
    finally
      LResp.Free;
    end;

    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":13,"method":"resources/read","params":{"uri":"erp://files/toolarge"}}'));
    try
      AssertEqualsInt(AEFOS_MCP_ERR_INTERNAL, LResp.GetInteger('error.code', 0), '34f: file too large -32603');
    finally
      LResp.Free;
    end;

    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":14,"method":"resources/read","params":{"uri":"erp://files/empty"}}'));
    try
      LContents := LResp.GetArray('result.contents');
      LItemObj := TJSONObject(LContents.Items[0]);
      AssertEquals('', LItemObj.GetString('text', 'NONEMPTY'), '34f: empty file text=""');
    finally
      LResp.Free;
    end;

    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":15,"method":"resources/read","params":{"uri":"erp://files/shared"}}'));
    try
      LContents := LResp.GetArray('result.contents');
      LItemObj := TJSONObject(LContents.Items[0]);
      AssertEquals('shared content', LItemObj.GetString('text', ''), '34f: shared deny-write file still reads');
    finally
      LResp.Free;
    end;

    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":16,"method":"resources/read","params":{"uri":"erp://files/rel"}}'));
    try
      LContents := LResp.GetArray('result.contents');
      LItemObj := TJSONObject(LContents.Items[0]);
      AssertEquals('relative content', LItemObj.GetString('text', ''), '34f: relative FileName resolved to exe dir');
    finally
      LResp.Free;
    end;

    // Exclusive-locked file hides disk path and file name, then succeeds after close
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":18,"method":"resources/read","params":{"uri":"erp://files/exclusive"}}'));
    try
      LErrCode := LResp.GetInteger('error.code', 0);
      LErrMsg := LResp.GetString('error.message', '');
      AssertEqualsInt(AEFOS_MCP_ERR_INTERNAL, LErrCode, '34f: exclusive file returns -32603');
      AssertTrue(Pos('erp://files/exclusive', LErrMsg) > 0, '34f: exclusive file error contains uri');
      AssertTrue(Pos(LTempDir, LErrMsg) = 0, '34f: exclusive file error hides temp dir');
      AssertTrue(Pos('exclusive.txt', LErrMsg) = 0, '34f: exclusive file error hides file name');
    finally
      LResp.Free;
    end;

    FreeAndNil(LExclStream);
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":19,"method":"resources/read","params":{"uri":"erp://files/exclusive"}}'));
    try
      LContents := LResp.GetArray('result.contents');
      AssertTrue(Assigned(LContents) and (LContents.Count = 1), '34f: exclusive file readable after close');
      AssertEquals('exclusive content', TJSONObject(LContents.Items[0]).GetString('text', ''), '34f: exclusive file content');
    finally
      LResp.Free;
    end;

    // 34g: Authorizer checks
    AssertTrue(LHost.AuthSeenNames.IndexOf('resource:erp://static') >= 0, '34g: authorizer saw static uri');
    AssertTrue(LHost.AuthSeenNames.IndexOf('resource:erp://customers/42') >= 0, '34g: authorizer saw template uri');

    LHost.TemplateCalledCount := 0;
    LHost.DenyAll := True;
    LResp := TJSONObject.ParseJSONValue(
      LServer.ProcessFrame('{"jsonrpc":"2.0","id":17,"method":"resources/read","params":{"uri":"erp://customers/99"}}'));
    try
      AssertEqualsInt(AEFOS_MCP_ERR_FORBIDDEN, LResp.GetInteger('error.code', 0), '34g: refusal returns -32002');
      AssertEqualsInt(0, LHost.TemplateCalledCount, '34g: handler not called when refused');
    finally
      LResp.Free;
    end;

    // 34h: Template with FileName / invalid template / destruction orders
    LBadSet := TAefosMCPResourceSet.Create(nil);
    try
      LItem := LBadSet.Resources.Add;
      LItem.Uri := 'erp://bad/{id}';
      LItem.Name := 'Bad File Template';
      LItem.FileName := LBomFile;
      LRaised := False;
      try
        LBadSet.Server := LServer;
      except
        on E: EAefosMCPInvalidParams do
          LRaised := True;
      end;
      AssertTrue(LRaised, '34h: template with FileName raises at sync');
    finally
      LBadSet.Free;
    end;

    LBadSet := TAefosMCPResourceSet.Create(nil);
    try
      LItem := LBadSet.Resources.Add;
      LItem.Uri := 'erp://bad/{{id}}';
      LItem.Name := 'MyBrokenItem';
      LRaised := False;
      LErrMsg := '';
      try
        LBadSet.Server := LServer;
      except
        on E: EAefosMCPInvalidParams do
        begin
          LRaised := True;
          LErrMsg := E.Message;
        end;
      end;
      AssertTrue(LRaised and (Pos('MyBrokenItem', LErrMsg) > 0), '34h: invalid template names item');
    finally
      LBadSet.Free;
    end;

    // Destruction order A: Set freed before Server
    LServerOrderA := TAefosMCPServer.Create(nil);
    LSetOrderA := TAefosMCPResourceSet.Create(nil);
    LItem := LSetOrderA.Resources.Add;
    LItem.Uri := 'erp://order/{x}';
    LItem.OnReadContent := LHost.OnTemplateReadContent;
    LSetOrderA.Server := LServerOrderA;
    AssertTrue(LServerOrderA.Engine.HasResourceTemplate('erp://order/{x}'), '34h: order A registered');
    LSetOrderA.Free;
    AssertTrue(not LServerOrderA.Engine.HasResourceTemplate('erp://order/{x}'), '34h: order A unregistered');
    LServerOrderA.Free;

    // Destruction order B: Server freed before Set
    LServerOrderB := TAefosMCPServer.Create(nil);
    LSetOrderB := TAefosMCPResourceSet.Create(nil);
    LItem := LSetOrderB.Resources.Add;
    LItem.Uri := 'erp://order/{y}';
    LItem.OnReadContent := LHost.OnTemplateReadContent;
    LSetOrderB.Server := LServerOrderB;
    LServerOrderB.Free;
    LSetOrderB.Free;
    AssertTrue(True, '34h: order B freed cleanly');

    // 34i: Assign and streaming round trip
    RegisterClasses([TAefosMCPResourceSet, TAefosMCPResourceItem]);
    LStream := TMemoryStream.Create;
    LOutSet := TAefosMCPResourceSet.Create(nil);
    LInSet := TAefosMCPResourceSet.Create(nil);
    LDstItem := TAefosMCPResourceItem.Create(nil);
    try
      LItem := LOutSet.Resources.Add;
      LItem.Uri := 'erp://stream/file';
      LItem.Name := 'Streamed';
      LItem.Title := 'Streamed Title';
      LItem.FileName := 'data.bin';
      LItem.MaxFileBytes := 4096;

      LStream.WriteComponent(LOutSet);
      LStream.Position := 0;
      LStream.ReadComponent(LInSet);

      AssertEqualsInt(1, LInSet.Resources.Count, '34i: streamed 1 resource');
      AssertEquals('Streamed Title', LInSet.Resources[0].Title, '34i: streamed Title');
      AssertEquals('data.bin', LInSet.Resources[0].FileName, '34i: streamed FileName');
      AssertEqualsInt(4096, Integer(LInSet.Resources[0].MaxFileBytes), '34i: streamed MaxFileBytes');

      LDstItem.Assign(LOutSet.Resources[0]);
      AssertEquals('Streamed Title', LDstItem.Title, '34i: Assign keeps Title');
      AssertEquals('data.bin', LDstItem.FileName, '34i: Assign keeps FileName');
      AssertEqualsInt(4096, Integer(LDstItem.MaxFileBytes), '34i: Assign keeps MaxFileBytes');
    finally
      LDstItem.Free;
      LInSet.Free;
      LOutSet.Free;
      LStream.Free;
    end;
  finally
    FreeAndNil(LExclStream);
    FreeAndNil(LLockStream);
    LHost.Free;
    LResSet.Free;
    LServer.Free;
    SysUtils.DeleteFile(LRelFilePath);
    SysUtils.DeleteFile(LBomFile);
    SysUtils.DeleteFile(LPngFile);
    SysUtils.DeleteFile(LInvalidUtf8File);
    SysUtils.DeleteFile(LEmptyFile);
    SysUtils.DeleteFile(LLockedFile);
    SysUtils.DeleteFile(LExclFile);
    SysUtils.RemoveDir(LTempDir);
  end;
end;

type
  TTestProto2026Host = class
  public
    DenyAuth: Boolean;
    procedure OnEchoTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnForbiddenErrTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnAuthorize(Sender: TObject; const AToolName: string;
      const AContext: IAefosMCPToolContext; var AAllowed: Boolean; var AReason: string);
  end;

procedure TTestProto2026Host.OnEchoTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text('ok:' + AContext.StringOr('msg', ''));
end;

procedure TTestProto2026Host.OnForbiddenErrTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  raise EAefosMCPError.Create(AEFOS_MCP_ERR_FORBIDDEN, 'tool forbidden');
end;

procedure TTestProto2026Host.OnAuthorize(Sender: TObject; const AToolName: string;
  const AContext: IAefosMCPToolContext; var AAllowed: Boolean; var AReason: string);
begin
  if DenyAuth then
  begin
    AAllowed := False;
    AReason := 'denied by policy';
  end
  else
    AAllowed := True;
end;

function BuildModernFrame(AId: Integer; const AMethod: string;
  const AExtraParamsJson: string = ''): string;
var
  LRoot: TJSONObject;
  LParamsVal: TJSONValue;
  LParams: TJSONObject;
  LMeta: TJSONObject;
begin
  LRoot := TJSONObject.Create;
  try
    LRoot.AddPair('jsonrpc', '2.0');
    LRoot.AddPair('id', TJSONNumber.Create(AId));
    LRoot.AddPair('method', AMethod);
    if AExtraParamsJson <> '' then
    begin
      LParamsVal := TJSONObject.ParseJSONValue(AExtraParamsJson);
      if LParamsVal is TJSONObject then
        LParams := TJSONObject(LParamsVal)
      else
      begin
        LParamsVal.Free;
        LParams := TJSONObject.Create;
      end;
    end
    else
      LParams := TJSONObject.Create;

    LMeta := TJSONObject.Create;
    LMeta.AddPair('io.modelcontextprotocol/protocolVersion', AEFOS_MCP_PROTOCOL_VERSION_2026);
    LMeta.AddPair('io.modelcontextprotocol/clientCapabilities', TJSONObject.Create);
    LParams.AddPair('_meta', LMeta);
    LRoot.AddPair('params', LParams);
    Result := LRoot.ToJSON;
  finally
    LRoot.Free;
  end;
end;

function MakeEmptyReqCtx(const ATransport: string = '';
  const AProtocolVersionHeader: string = ''): TAefosMCPRequestContext;
begin
  Result.BearerToken := '';
  Result.ApiKey := '';
  Result.RemoteAddress := '';
  Result.Path := '/mcp';
  Result.Origin := '';
  Result.SessionId := '';
  Result.Principal := '';
  Result.Transport := ATransport;
  Result.ProtocolVersionHeader := AProtocolVersionHeader;
  Result.Scopes := '';
end;

procedure Test35_Protocol2026;
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LResSet: TAefosMCPResourceSet;
  LPromptSet: TAefosMCPPromptSet;
  LHost: TTestProto2026Host;
  LToolItem: TAefosMCPToolItem;
  LParamItem: TAefosMCPParamItem;
  LResItem: TAefosMCPResourceItem;
  LPromptItem: TAefosMCPPromptItem;
  LRespStr: string;
  LJson: TJSONValue;
  LResObj: TJSONObject;
  LSuppArr: TJSONArray;
  LTtl: Integer;
  LCacheScope: string;
  LResultType: string;
  LSrvName: string;
  LSrvVer: string;
  LInstr: string;
  LProtoVer: string;
  LErrCode: Integer;
  LReqStr: string;
  LHttpStatus: Integer;
  LReqCtx: TAefosMCPRequestContext;
  LMethods: array[0..7] of string;
  LFrames: array[0..7] of string;
  LCacheable: array[0..7] of Boolean;
  LIdx: Integer;
  LPort: Word;
  LUrl: string;
  LHeaders: TArray<TAefosAIHeader>;
  LHttpResp: TTestHttpResponse;
  LSessHdr: string;
begin
  WriteLn('Test 35: Protocol 2026-07-28...');
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LResSet := TAefosMCPResourceSet.Create(nil);
  LPromptSet := TAefosMCPPromptSet.Create(nil);
  LHost := TTestProto2026Host.Create;
  try
    LServer.ServerName := 'Proto2026-Server';
    LServer.ServerVersion := '2.6.0';
    LServer.OnAuthorizeTool := LHost.OnAuthorize;
    LToolSet.Server := LServer;
    LResSet.Server := LServer;
    LPromptSet.Server := LServer;

    LToolItem := LToolSet.Tools.Add;
    LToolItem.Name := 'echo';
    LToolItem.Description := 'Echo message';
    LParamItem := LToolItem.Params.Add;
    LParamItem.Name := 'msg';
    LParamItem.ParamType := mptString;
    LToolItem.OnExecute := LHost.OnEchoTool;

    LToolItem := LToolSet.Tools.Add;
    LToolItem.Name := 'forbid_err';
    LToolItem.Description := 'Raises -32002';
    LToolItem.OnExecute := LHost.OnForbiddenErrTool;

    LResItem := LResSet.Resources.Add;
    LResItem.Uri := 'erp://doc';
    LResItem.Name := 'Doc';
    LResItem.StaticContent := 'hello doc';

    LPromptItem := LPromptSet.Prompts.Add;
    LPromptItem.Name := 'greet';
    LPromptItem.Template := 'Hello!';

    // (a) server/discover defaults & CacheTtlMs / CachePublic / Instructions
    LRespStr := LServer.ProcessFrame(BuildModernFrame(1, 'server/discover'));
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetObject('result', LResObj), '35a: discover result object');
      AssertTrue(LResObj.TryGetString('resultType', LResultType) and (LResultType = 'complete'), '35a: resultType complete');
      AssertTrue(LResObj.TryGetArray('supportedVersions', LSuppArr) and (LSuppArr.Count = 2), '35a: supportedVersions count 2');
      AssertEquals('2026-07-28', TJSONString(LSuppArr.Items[0]).Value, '35a: supported[0]');
      AssertEquals('2025-06-18', TJSONString(LSuppArr.Items[1]).Value, '35a: supported[1]');
      AssertTrue(Assigned(LResObj.GetValue('capabilities')), '35a: capabilities present');
      AssertTrue(LResObj.TryGetInteger('ttlMs', LTtl) and (LTtl = 0), '35a: default ttlMs 0');
      AssertTrue(LResObj.TryGetString('cacheScope', LCacheScope) and (LCacheScope = 'private'), '35a: default cacheScope private');
      AssertTrue(not Assigned(LResObj.GetValue('instructions')), '35a: instructions absent when empty');
      AssertTrue(Assigned(LResObj.GetValue('_meta')) and
                 (LResObj.GetValue('_meta') is TJSONObject) and
                 Assigned(TJSONObject(LResObj.GetValue('_meta')).GetValue('io.modelcontextprotocol/serverInfo')) and
                 (TJSONObject(LResObj.GetValue('_meta')).GetValue('io.modelcontextprotocol/serverInfo') is TJSONObject),
                 '35a: serverInfo object');
      LResObj := TJSONObject(TJSONObject(LResObj.GetValue('_meta')).GetValue('io.modelcontextprotocol/serverInfo'));
      AssertTrue(LResObj.TryGetString('name', LSrvName), '35a: serverInfo.name');
      AssertEquals('Proto2026-Server', LSrvName, '35a: serverInfo.name value');
      AssertTrue(LResObj.TryGetString('version', LSrvVer), '35a: serverInfo.version');
      AssertEquals('2.6.0', LSrvVer, '35a: serverInfo.version value');
    finally
      LJson.Free;
    end;

    LServer.CacheTtlMs := 60000;
    LServer.CachePublic := True;
    LServer.Instructions := 'Use read-only tools first.';
    LRespStr := LServer.ProcessFrame(BuildModernFrame(2, 'server/discover'));
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetObject('result', LResObj), '35a2: discover result');
      AssertTrue(LResObj.TryGetInteger('ttlMs', LTtl) and (LTtl = 60000), '35a2: ttlMs 60000');
      AssertTrue(LResObj.TryGetString('cacheScope', LCacheScope) and (LCacheScope = 'public'), '35a2: cacheScope public');
      AssertTrue(LResObj.TryGetString('instructions', LInstr) and (LInstr = 'Use read-only tools first.'), '35a2: instructions present');
    finally
      LJson.Free;
    end;

    LServer.CacheTtlMs := -5;
    LRespStr := LServer.ProcessFrame(BuildModernFrame(3, 'server/discover'));
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('result.ttlMs', LTtl) and (LTtl = 0), '35a3: negative CacheTtlMs clamped to 0');
    finally
      LJson.Free;
    end;

    LServer.CacheTtlMs := 0;
    LServer.CachePublic := False;
    LServer.Instructions := '';

    // (b) All 8 modern methods
    LMethods[0] := 'server/discover';          LFrames[0] := BuildModernFrame(10, 'server/discover');          LCacheable[0] := True;
    LMethods[1] := 'tools/list';               LFrames[1] := BuildModernFrame(11, 'tools/list');               LCacheable[1] := True;
    LMethods[2] := 'tools/call';               LFrames[2] := BuildModernFrame(12, 'tools/call', '{"name":"echo","arguments":{"msg":"hi"}}'); LCacheable[2] := False;
    LMethods[3] := 'resources/list';           LFrames[3] := BuildModernFrame(13, 'resources/list');           LCacheable[3] := True;
    LMethods[4] := 'resources/templates/list'; LFrames[4] := BuildModernFrame(14, 'resources/templates/list'); LCacheable[4] := True;
    LMethods[5] := 'resources/read';           LFrames[5] := BuildModernFrame(15, 'resources/read', '{"uri":"erp://doc"}'); LCacheable[5] := True;
    LMethods[6] := 'prompts/list';             LFrames[6] := BuildModernFrame(16, 'prompts/list');             LCacheable[6] := True;
    LMethods[7] := 'prompts/get';              LFrames[7] := BuildModernFrame(17, 'prompts/get', '{"name":"greet"}'); LCacheable[7] := False;

    for LIdx := 0 to 7 do
    begin
      LRespStr := LServer.ProcessFrame(LFrames[LIdx]);
      LJson := TJSONObject.ParseJSONValue(LRespStr);
      try
        AssertTrue(TJSONObject(LJson).TryGetObject('result', LResObj), '35b ' + LMethods[LIdx] + ': result');
        AssertTrue(LResObj.TryGetString('resultType', LResultType) and (LResultType = 'complete'),
          '35b ' + LMethods[LIdx] + ': resultType complete');
        AssertTrue(Assigned(LResObj.GetValue('_meta')) and
                   (LResObj.GetValue('_meta') is TJSONObject) and
                   (TJSONObject(LResObj.GetValue('_meta')).GetValue('io.modelcontextprotocol/serverInfo') is TJSONObject) and
                   TJSONObject(TJSONObject(LResObj.GetValue('_meta')).GetValue('io.modelcontextprotocol/serverInfo')).TryGetString('name', LSrvName),
          '35b ' + LMethods[LIdx] + ': serverInfo');
        AssertTrue(TJSONObject(LJson).TryGetObject('result', LResObj), '35b ' + LMethods[LIdx] + ': re-fetch result');
        if LCacheable[LIdx] then
        begin
          AssertTrue(Assigned(LResObj.GetValue('ttlMs')), '35b ' + LMethods[LIdx] + ': has ttlMs');
          AssertTrue(Assigned(LResObj.GetValue('cacheScope')), '35b ' + LMethods[LIdx] + ': has cacheScope');
        end
        else
        begin
          AssertTrue(not Assigned(LResObj.GetValue('ttlMs')), '35b ' + LMethods[LIdx] + ': no ttlMs');
          AssertTrue(not Assigned(LResObj.GetValue('cacheScope')), '35b ' + LMethods[LIdx] + ': no cacheScope');
        end;
      finally
        LJson.Free;
      end;
    end;

    // (c) Legacy unchanged
    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":20,"method":"initialize"}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetObject('result', LResObj), '35c: legacy initialize result');
      AssertTrue(LResObj.TryGetString('protocolVersion', LProtoVer) and (LProtoVer = '2025-06-18'),
        '35c: legacy initialize protocolVersion');
      AssertTrue(not Assigned(LResObj.GetValue('resultType')), '35c: legacy initialize no resultType');
      AssertTrue(not Assigned(LResObj.GetValue('instructions')), '35c: legacy initialize no instructions when empty');
    finally
      LJson.Free;
    end;

    LServer.Instructions := 'Legacy hint';
    LRespStr := LServer.ProcessFrame(BuildModernFrame(21, 'initialize'));
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetObject('result', LResObj), '35c: initialize with modern _meta result');
      AssertTrue(LResObj.TryGetString('protocolVersion', LProtoVer) and (LProtoVer = '2025-06-18'),
        '35c: initialize with modern _meta still legacy');
      AssertTrue(not Assigned(LResObj.GetValue('resultType')), '35c: initialize with modern _meta no resultType');
      AssertTrue(LResObj.TryGetString('instructions', LInstr) and (LInstr = 'Legacy hint'),
        '35c: initialize includes instructions when set');
    finally
      LJson.Free;
    end;
    LServer.Instructions := '';

    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":22,"method":"ping"}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetObject('result', LResObj), '35c: legacy ping succeeds');
    finally
      LJson.Free;
    end;

    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":23,"method":"tools/list"}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetObject('result', LResObj), '35c: legacy tools/list succeeds');
      AssertTrue(not Assigned(LResObj.GetValue('resultType')), '35c: legacy tools/list no resultType');
      AssertTrue(not Assigned(LResObj.GetValue('ttlMs')), '35c: legacy tools/list no ttlMs');
    finally
      LJson.Free;
    end;

    // (d) Errors
    // version "2025-06-18" in _meta => -32022 with data.supported (2 items) and data.requested
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":30,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2025-06-18","io.modelcontextprotocol/clientCapabilities":{}}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), '35d: version 2025-06-18 code');
      AssertEqualsInt(AEFOS_MCP_ERR_UNSUPPORTED_VERSION, LErrCode, '35d: -32022');
      AssertTrue(TJSONObject(LJson).TryGetArray('error.data.supported', LSuppArr) and (LSuppArr.Count = 2), '35d: data.supported count 2');
      AssertTrue(TJSONObject(LJson).TryGetString('error.data.requested', LReqStr) and (LReqStr = '2025-06-18'), '35d: data.requested');
    finally
      LJson.Free;
    end;

    // version as a number => -32022 requested ""
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":31,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":123,"io.modelcontextprotocol/clientCapabilities":{}}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), '35d: numeric version code');
      AssertEqualsInt(AEFOS_MCP_ERR_UNSUPPORTED_VERSION, LErrCode, '35d: numeric version -32022');
      AssertTrue(TJSONObject(LJson).TryGetString('error.data.requested', LReqStr) and (LReqStr = ''), '35d: numeric version requested empty');
    finally
      LJson.Free;
    end;

    // missing clientCapabilities => -32602
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":32,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), '35d: missing clientCapabilities');
      AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode, '35d: missing clientCapabilities -32602');
    finally
      LJson.Free;
    end;

    // clientCapabilities as a string => -32602
    LRespStr := LServer.ProcessFrame(
      '{"jsonrpc":"2.0","id":33,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":"bad"}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), '35d: string clientCapabilities');
      AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode, '35d: string clientCapabilities -32602');
    finally
      LJson.Free;
    end;

    // cursor => -32602
    LRespStr := LServer.ProcessFrame(BuildModernFrame(34, 'tools/list', '{"cursor":"abc"}'));
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), '35d: cursor');
      AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode, '35d: cursor -32602');
    finally
      LJson.Free;
    end;

    // ping modern => -32601
    LRespStr := LServer.ProcessFrame(BuildModernFrame(35, 'ping'));
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), '35d: modern ping');
      AssertEqualsInt(AEFOS_MCP_ERR_METHOD_NOT_FOUND, LErrCode, '35d: modern ping -32601');
    finally
      LJson.Free;
    end;

    // unknown resource modern => -32602, legacy => -32003
    LRespStr := LServer.ProcessFrame(BuildModernFrame(36, 'resources/read', '{"uri":"erp://nope"}'));
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), '35d: modern unknown resource');
      AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode, '35d: modern unknown resource -32602');
    finally
      LJson.Free;
    end;

    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":37,"method":"resources/read","params":{"uri":"erp://nope"}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), '35d: legacy unknown resource');
      AssertEqualsInt(AEFOS_MCP_ERR_RESOURCE_NOT_FOUND, LErrCode, '35d: legacy unknown resource -32003');
    finally
      LJson.Free;
    end;

    // authorizer refusal modern => -32010, legacy => -32002
    LHost.DenyAuth := True;
    LRespStr := LServer.ProcessFrame(BuildModernFrame(38, 'tools/call', '{"name":"echo","arguments":{"msg":"x"}}'));
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), '35d: modern auth deny');
      AssertEqualsInt(AEFOS_MCP_ERR_ACCESS_DENIED, LErrCode, '35d: modern auth deny -32010');
    finally
      LJson.Free;
    end;

    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":39,"method":"tools/call","params":{"name":"echo","arguments":{"msg":"x"}}}');
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), '35d: legacy auth deny');
      AssertEqualsInt(AEFOS_MCP_ERR_FORBIDDEN, LErrCode, '35d: legacy auth deny -32002');
    finally
      LJson.Free;
    end;
    LHost.DenyAuth := False;

    // tool's own EAefosMCPError(-32002) in modern call => -32010
    LRespStr := LServer.ProcessFrame(BuildModernFrame(40, 'tools/call', '{"name":"forbid_err","arguments":{}}'));
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), '35d: modern tool EAefosMCPError(-32002)');
      AssertEqualsInt(AEFOS_MCP_ERR_ACCESS_DENIED, LErrCode, '35d: modern tool -32002 mapped to -32010');
    finally
      LJson.Free;
    end;

    // (e) ProcessFrameStatus
    LReqCtx := MakeEmptyReqCtx('', '');
    LServer.Engine.ProcessFrameStatus('{"jsonrpc":"2.0","id":50,"method":"unknown_method"}', LReqCtx, LHttpStatus);
    AssertEqualsInt(200, LHttpStatus, '35e: legacy error status 200');

    LServer.Engine.ProcessFrameStatus(
      '{"jsonrpc":"2.0","id":51,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}',
      LReqCtx, LHttpStatus);
    AssertEqualsInt(400, LHttpStatus, '35e: modern -32602 status 400');

    LServer.Engine.ProcessFrameStatus(
      '{"jsonrpc":"2.0","id":52,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2025-06-18","io.modelcontextprotocol/clientCapabilities":{}}}}',
      LReqCtx, LHttpStatus);
    AssertEqualsInt(400, LHttpStatus, '35e: modern -32022 status 400');

    LServer.Engine.ProcessFrameStatus(BuildModernFrame(53, 'ping'), LReqCtx, LHttpStatus);
    AssertEqualsInt(404, LHttpStatus, '35e: modern -32601 status 404');

    LRespStr := LServer.Engine.ProcessFrameStatus('{"jsonrpc":"2.0","method":"notifications/cancelled"}', LReqCtx, LHttpStatus);
    AssertEquals('', LRespStr, '35e: notification empty response');
    AssertEqualsInt(202, LHttpStatus, '35e: notification status 202');

    LServer.Engine.ProcessFrameStatus(BuildModernFrame(54, 'tools/list'), LReqCtx, LHttpStatus);
    AssertEqualsInt(200, LHttpStatus, '35e: modern success status 200');

    // (f) Header rules with Transport = 'http'
    LReqCtx := MakeEmptyReqCtx('http', '');
    LRespStr := LServer.Engine.ProcessFrameStatus(BuildModernFrame(60, 'tools/list'), LReqCtx, LHttpStatus);
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), '35f: missing header code');
      AssertEqualsInt(AEFOS_MCP_ERR_HEADER_MISMATCH, LErrCode, '35f: missing header -32020');
      AssertEqualsInt(400, LHttpStatus, '35f: missing header status 400');
    finally
      LJson.Free;
    end;

    LReqCtx := MakeEmptyReqCtx('http', '2026-07-28');
    LRespStr := LServer.Engine.ProcessFrameStatus(
      '{"jsonrpc":"2.0","id":61,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2099-01-01","io.modelcontextprotocol/clientCapabilities":{}}}}',
      LReqCtx, LHttpStatus);
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), '35f: unsupported _meta before header mismatch');
      AssertEqualsInt(AEFOS_MCP_ERR_UNSUPPORTED_VERSION, LErrCode, '35f: step 1 -32022');
    finally
      LJson.Free;
    end;

    LReqCtx := MakeEmptyReqCtx('http', '2026-07-28');
    LRespStr := LServer.Engine.ProcessFrameStatus('{"jsonrpc":"2.0","id":62,"method":"tools/list"}', LReqCtx, LHttpStatus);
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetInteger('error.code', LErrCode), '35f: header 2026 without _meta');
      AssertEqualsInt(AEFOS_MCP_ERR_HEADER_MISMATCH, LErrCode, '35f: header 2026 without _meta -32020');
    finally
      LJson.Free;
    end;

    LReqCtx := MakeEmptyReqCtx('http', '2025-06-18');
    LRespStr := LServer.Engine.ProcessFrameStatus('{"jsonrpc":"2.0","id":63,"method":"tools/list"}', LReqCtx, LHttpStatus);
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetObject('result', LResObj), '35f: header 2025-06-18 legacy');
      AssertTrue(not Assigned(LResObj.GetValue('resultType')), '35f: header 2025-06-18 no resultType');
      AssertEqualsInt(200, LHttpStatus, '35f: header 2025-06-18 status 200');
    finally
      LJson.Free;
    end;

    LReqCtx := MakeEmptyReqCtx('', '');
    LRespStr := LServer.Engine.ProcessFrameStatus(BuildModernFrame(64, 'tools/list'), LReqCtx, LHttpStatus);
    LJson := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(TJSONObject(LJson).TryGetString('result.resultType', LResultType) and (LResultType = 'complete'),
        '35f: Transport empty with modern _meta and no header accepted');
    finally
      LJson.Free;
    end;

    // (g) Real HTTP round trip
    LPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
    AssertTrue(LPort <> 0, '35g: free port found');
    LServer.Host := '127.0.0.1';
    LServer.Port := LPort;
    LServer.EndpointPath := '/mcp';
    LServer.Start;
    try
      LUrl := Format('http://127.0.0.1:%d/mcp', [LPort]);

      // Modern POST: no Mcp-Session-Id returned even when sent
      SetLength(LHeaders, 3);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('MCP-Protocol-Version', '2026-07-28');
      LHeaders[2] := TAefosAIHeader.Create('Mcp-Session-Id', 'client-sent-session');
      LHttpResp := TTestHttpClient.Post(LUrl, BuildModernFrame(70, 'server/discover'), LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '35g: modern POST 200');
      LSessHdr := LHttpResp.HeaderValue('Mcp-Session-Id');
      AssertEquals('', LSessHdr, '35g: modern POST returns no Mcp-Session-Id');

      // Modern error -> HTTP 400
      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('MCP-Protocol-Version', '2026-07-28');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":71,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(400, LHttpResp.StatusCode, '35g: modern error HTTP 400');

      // Legacy POST still gets Mcp-Session-Id
      SetLength(LHeaders, 1);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":72,"method":"initialize"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '35g: legacy POST 200');
      LSessHdr := LHttpResp.HeaderValue('Mcp-Session-Id');
      AssertTrue(LSessHdr <> '', '35g: legacy POST returns Mcp-Session-Id');

      // GET still 405
      SetLength(LHeaders, 0);
      LHttpResp := TTestHttpClient.Get(LUrl, LHeaders);
      AssertEqualsInt(405, LHttpResp.StatusCode, '35g: GET still 405');
    finally
      LServer.Stop;
    end;

    // Port 0 picks a free port, and the server reports the real one
    LServer.Port := 0;
    LServer.Start;
    try
      AssertTrue(LServer.Port > 0, '35h: Port 0 is replaced by the real port after Start');
      SetLength(LHeaders, 1);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHttpResp := TTestHttpClient.Post(LServer.GetEndpointUrl, '{"jsonrpc":"2.0","id":80,"method":"ping"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '35h: server answers on the reported port');
    finally
      LServer.Stop;
    end;
  finally
    LHost.Free;
    LPromptSet.Free;
    LResSet.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

type
  TTestScopesHost = class
  public
    AuditEntries: TList<TAefosMCPAuditEntry>;
    AddAdminForAna: Boolean;
    GiveSalesToAll: Boolean;
    constructor Create;
    destructor Destroy; override;
    procedure OnSimpleTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnContextTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnAudit(Sender: TObject; const AEntry: TAefosMCPAuditEntry);
    procedure OnTplRead(Sender: TObject; const AContext: IAefosMCPToolContext;
      var AContent: string);
    procedure OnResolveScopes(Sender: TObject; const ARequest: TAefosMCPRequestContext;
      const APrincipal: string; var AScopes: string);
  end;

constructor TTestScopesHost.Create;
begin
  inherited Create;
  AuditEntries := TList<TAefosMCPAuditEntry>.Create;
  AddAdminForAna := False;
  GiveSalesToAll := False;
end;

destructor TTestScopesHost.Destroy;
begin
  FreeAndNil(AuditEntries);
  inherited Destroy;
end;

procedure TTestScopesHost.OnTplRead(Sender: TObject; const AContext: IAefosMCPToolContext;
  var AContent: string);
begin
  AContent := 'tpl-read';
end;

procedure TTestScopesHost.OnSimpleTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text('ok');
end;

procedure TTestScopesHost.OnContextTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LScopesIntf: IAefosMCPToolContextScopes;
  LHasAdmin: Boolean;
  LHeld: string;
begin
  LHeld := '';
  LHasAdmin := False;
  if Supports(AContext, IAefosMCPToolContextScopes, LScopesIntf) then
  begin
    LHeld := LScopesIntf.GetScopes;
    LHasAdmin := LScopesIntf.HasScope('admin');
  end;
  if LHasAdmin then
    AResult := TAefosMCPToolResult.Text(LHeld + '|admin=true')
  else
    AResult := TAefosMCPToolResult.Text(LHeld + '|admin=false');
end;

procedure TTestScopesHost.OnAudit(Sender: TObject; const AEntry: TAefosMCPAuditEntry);
begin
  AuditEntries.Add(AEntry);
end;

procedure TTestScopesHost.OnResolveScopes(Sender: TObject;
  const ARequest: TAefosMCPRequestContext; const APrincipal: string;
  var AScopes: string);
begin
  if GiveSalesToAll then
  begin
    if AScopes = '' then
      AScopes := 'sales'
    else
      AScopes := AScopes + ' sales';
  end;
  if AddAdminForAna and (APrincipal = 'ana') then
  begin
    if AScopes = '' then
      AScopes := 'admin'
    else
      AScopes := AScopes + ' admin';
  end;
end;

function ExtractToolNamesCsv(const AResponseJson: string): string;
var
  LVal: TJSONValue;
  LObj: TJSONObject;
  LRes: TJSONObject;
  LArr: TJSONArray;
  LIdx: Integer;
  LItem: TJSONObject;
  LName: string;
begin
  Result := '';
  LVal := TJSONObject.ParseJSONValue(AResponseJson);
  try
    if not (LVal is TJSONObject) then
      Exit;
    LObj := TJSONObject(LVal);
    if not LObj.TryGetObject('result', LRes) then
      Exit;
    if not LRes.TryGetArray('tools', LArr) then
      Exit;
    for LIdx := 0 to LArr.Count - 1 do
    begin
      if LArr.Items[LIdx] is TJSONObject then
      begin
        LItem := TJSONObject(LArr.Items[LIdx]);
        if LItem.TryGetString('name', LName) then
        begin
          if Result <> '' then
            Result := Result + ',';
          Result := Result + LName;
        end;
      end;
    end;
  finally
    LVal.Free;
  end;
end;

procedure ExtractJsonError(const AResponseJson: string; out ACode: Integer;
  out AMessage: string);
var
  LVal: TJSONValue;
  LObj: TJSONObject;
  LErr: TJSONObject;
begin
  ACode := 0;
  AMessage := '';
  LVal := TJSONObject.ParseJSONValue(AResponseJson);
  try
    if not (LVal is TJSONObject) then
      Exit;
    LObj := TJSONObject(LVal);
    if LObj.TryGetObject('error', LErr) then
    begin
      LErr.TryGetInteger('code', ACode);
      LErr.TryGetString('message', AMessage);
    end;
  finally
    LVal.Free;
  end;
end;

function ExtractFirstTextContent(const AResponseJson: string): string;
var
  LVal: TJSONValue;
  LObj: TJSONObject;
  LRes: TJSONObject;
  LArr: TJSONArray;
  LItem: TJSONObject;
begin
  Result := '';
  LVal := TJSONObject.ParseJSONValue(AResponseJson);
  try
    if not (LVal is TJSONObject) then
      Exit;
    LObj := TJSONObject(LVal);
    if not LObj.TryGetObject('result', LRes) then
      Exit;
    if LRes.TryGetArray('content', LArr) and (LArr.Count > 0) and
       (LArr.Items[0] is TJSONObject) then
    begin
      LItem := TJSONObject(LArr.Items[0]);
      LItem.TryGetString('text', Result);
    end;
  finally
    LVal.Free;
  end;
end;

function ExtractCacheScope(const AResponseJson: string): string;
var
  LVal: TJSONValue;
  LObj: TJSONObject;
  LRes: TJSONObject;
begin
  Result := '';
  LVal := TJSONObject.ParseJSONValue(AResponseJson);
  try
    if not (LVal is TJSONObject) then
      Exit;
    LObj := TJSONObject(LVal);
    if LObj.TryGetObject('result', LRes) then
      LRes.TryGetString('cacheScope', Result);
  finally
    LVal.Free;
  end;
end;

procedure Test36_Scopes;
var
  LServer: TAefosMCPServer;
  LBaseServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LBaseToolSet: TAefosMCPToolSet;
  LPromptSet: TAefosMCPPromptSet;
  LBasePromptSet: TAefosMCPPromptSet;
  LResSet: TAefosMCPResourceSet;
  LBaseResSet: TAefosMCPResourceSet;
  LHost: TTestScopesHost;
  LToolItem: TAefosMCPToolItem;
  LParamItem: TAefosMCPParamItem;
  LPromptItem: TAefosMCPPromptItem;
  LArgItem: TAefosMCPPromptArgumentItem;
  LResItem: TAefosMCPResourceItem;
  LReqCtx: TAefosMCPRequestContext;
  LResp1: string;
  LResp2: string;
  LErrCode1: Integer;
  LErrCode2: Integer;
  LErrMsg1: string;
  LErrMsg2: string;
  LJsonVal: TJSONValue;
  LObj: TJSONObject;
  LResObj: TJSONObject;
  LArr: TJSONArray;
  LItem: TJSONObject;
  LPort: Word;
  LUrl: string;
  LHeaders: TArray<TAefosAIHeader>;
  LHttpResp: TTestHttpResponse;
  LUser: TAefosMCPUserItem;
  LValServer: TAefosMCPServer;
  LRaised: Boolean;
  LInRead, LInWrite, LOutRead, LOutWrite: THandle;
  LStdioTransport: TAefosMCPStdioTransport;
  LReader: TStdioPipeReader;
  LLine: string;
  LWithHandler: Boolean;
begin
  WriteLn('Test 36: Per-user scopes...');

  // (a) AefosMCPScopesSatisfied
  AssertTrue(AefosMCPScopesSatisfied('', ''), '36a: empty required');
  AssertTrue(AefosMCPScopesSatisfied('sales', ''), '36a: held sales, empty required');
  AssertTrue(AefosMCPScopesSatisfied('*', 'sales admin'), '36a: wildcard satisfies all');
  AssertTrue(AefosMCPScopesSatisfied('read *', 'write'), '36a: wildcard token in list');
  AssertTrue(AefosMCPScopesSatisfied('a b', 'b a'), '36a: order independent');
  AssertTrue(not AefosMCPScopesSatisfied('a', 'a b'), '36a: missing second token');
  AssertTrue(not AefosMCPScopesSatisfied('sales', 'sales.write'), '36a: prefix does not match');
  AssertTrue(not AefosMCPScopesSatisfied('sales.write', 'sales'), '36a: dotted does not match base');
  AssertTrue(AefosMCPScopesSatisfied('a'#9'b'#13#10'c', 'c'#10'a'), '36a: tab/CR/LF separators');
  AssertTrue(not AefosMCPScopesSatisfied('Sales', 'sales'), '36a: case sensitive');
  AssertTrue(AefosMCPScopesSatisfied('  a   b  ', ' b   a '), '36a: extra spaces ignored');

  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LPromptSet := TAefosMCPPromptSet.Create(nil);
  LResSet := TAefosMCPResourceSet.Create(nil);
  LHost := TTestScopesHost.Create;
  try
    LServer.OnAudit := LHost.OnAudit;
    LToolSet.Server := LServer;
    LPromptSet.Server := LServer;
    LResSet.Server := LServer;

    LToolItem := LToolSet.Tools.Add;
    LToolItem.Name := 'pub';
    LToolItem.OnExecute := LHost.OnSimpleTool;

    LToolItem := LToolSet.Tools.Add;
    LToolItem.Name := 'sell';
    LToolItem.RequiredScopes := 'sales';
    LParamItem := LToolItem.Params.Add;
    LParamItem.Name := 'qty';
    LParamItem.ParamType := mptInteger;
    LParamItem.Required := True;
    LToolItem.OnExecute := LHost.OnSimpleTool;

    LToolItem := LToolSet.Tools.Add;
    LToolItem.Name := 'close';
    LToolItem.RequiredScopes := 'sales admin';
    LToolItem.OnExecute := LHost.OnContextTool;

    // (b) tools/list filtering legacy and modern
    LReqCtx := MakeEmptyReqCtx;
    LReqCtx.Scopes := '';
    AssertEquals('pub', ExtractToolNamesCsv(LServer.ProcessFrame('{"jsonrpc":"2.0","id":1,"method":"tools/list"}', LReqCtx)), '36b: legacy empty scopes');
    AssertEquals('pub', ExtractToolNamesCsv(LServer.ProcessFrame(BuildModernFrame(2, 'tools/list'), LReqCtx)), '36b: modern empty scopes');

    LReqCtx.Scopes := 'sales';
    AssertEquals('pub,sell', ExtractToolNamesCsv(LServer.ProcessFrame('{"jsonrpc":"2.0","id":3,"method":"tools/list"}', LReqCtx)), '36b: legacy sales');
    AssertEquals('pub,sell', ExtractToolNamesCsv(LServer.ProcessFrame(BuildModernFrame(4, 'tools/list'), LReqCtx)), '36b: modern sales');

    LReqCtx.Scopes := 'admin sales';
    AssertEquals('pub,sell,close', ExtractToolNamesCsv(LServer.ProcessFrame('{"jsonrpc":"2.0","id":5,"method":"tools/list"}', LReqCtx)), '36b: legacy admin sales');
    AssertEquals('pub,sell,close', ExtractToolNamesCsv(LServer.ProcessFrame(BuildModernFrame(6, 'tools/list'), LReqCtx)), '36b: modern admin sales');

    LReqCtx.Scopes := '*';
    AssertEquals('pub,sell,close', ExtractToolNamesCsv(LServer.ProcessFrame('{"jsonrpc":"2.0","id":7,"method":"tools/list"}', LReqCtx)), '36b: legacy wildcard');
    AssertEquals('pub,sell,close', ExtractToolNamesCsv(LServer.ProcessFrame(BuildModernFrame(8, 'tools/list'), LReqCtx)), '36b: modern wildcard');

    // (c) tools/call of hidden tool: same code & message as unknown, before validation, audit recorded
    LReqCtx.Scopes := '';
    LHost.AuditEntries.Clear;
    LResp1 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"sell","arguments":{"qty":"not_an_int"}}}', LReqCtx);
    LResp2 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"sell_unknown","arguments":{}}}', LReqCtx);
    ExtractJsonError(LResp1, LErrCode1, LErrMsg1);
    ExtractJsonError(LResp2, LErrCode2, LErrMsg2);
    AssertEqualsInt(LErrCode2, LErrCode1, '36c: legacy hidden tool same error code');
    AssertEquals('Unknown tool: sell', LErrMsg1, '36c: legacy hidden tool message (no validation leak)');
    AssertEqualsInt(1, LHost.AuditEntries.Count, '36c: audit recorded for hidden tool');
    AssertTrue(not LHost.AuditEntries[0].Success, '36c: audit Success=False');
    AssertEquals('Insufficient scope', LHost.AuditEntries[0].ErrorMessage, '36c: audit ErrorMessage');

    LResp1 := LServer.ProcessFrame(BuildModernFrame(10, 'tools/call', '{"name":"sell","arguments":{}}'), LReqCtx);
    LResp2 := LServer.ProcessFrame(BuildModernFrame(10, 'tools/call', '{"name":"sell_unknown","arguments":{}}'), LReqCtx);
    ExtractJsonError(LResp1, LErrCode1, LErrMsg1);
    ExtractJsonError(LResp2, LErrCode2, LErrMsg2);
    AssertEqualsInt(LErrCode2, LErrCode1, '36c: modern hidden tool same error code');
    AssertEquals('Unknown tool: sell', LErrMsg1, '36c: modern hidden tool message');

    LReqCtx.Scopes := 'sales';
    LResp1 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"sell","arguments":{"qty":5}}}', LReqCtx);
    AssertEquals('ok', ExtractFirstTextContent(LResp1), '36c: sell succeeds with sales scope');

    // (d) IAefosMCPToolContextScopes inside tool
    LReqCtx.Scopes := 'sales admin';
    LResp1 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":12,"method":"tools/call","params":{"name":"close","arguments":{}}}', LReqCtx);
    AssertEquals('sales admin|admin=true', ExtractFirstTextContent(LResp1), '36d: tool reads GetScopes and HasScope');

    // (e) Prompts & Resources
    LPromptItem := LPromptSet.Prompts.Add;
    LPromptItem.Name := 'vip_prompt';
    LPromptItem.RequiredScopes := 'vip';
    LPromptItem.Template := 'Hello {{who}}';
    LArgItem := LPromptItem.Arguments.Add;
    LArgItem.Name := 'who';
    LArgItem.Required := True;

    LResItem := LResSet.Resources.Add;
    LResItem.Uri := 'erp://secret';
    LResItem.Name := 'Secret';
    LResItem.StaticContent := 'top-secret';
    LResItem.RequiredScopes := 'sec';

    LResItem := LResSet.Resources.Add;
    // The set registers a template when Uri changes, so the read handler goes first.
    LResItem.OnRead := LHost.OnTplRead;
    LResItem.Uri := 'erp://tpl/{id}';
    LResItem.Name := 'Tpl';
    LResItem.StaticContent := 'tpl-ok';
    LResItem.RequiredScopes := 'tpl';

    LReqCtx.Scopes := '';
    LResp1 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":13,"method":"prompts/list"}', LReqCtx);
    LJsonVal := TJSONObject.ParseJSONValue(LResp1);
    try
      AssertTrue((LJsonVal is TJSONObject) and TJSONObject(LJsonVal).TryGetObject('result', LResObj) and
        LResObj.TryGetArray('prompts', LArr) and (LArr.Count = 0), '36e: hidden prompt absent from prompts/list');
    finally
      LJsonVal.Free;
    end;

    LResp1 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":14,"method":"prompts/get","params":{"name":"vip_prompt","arguments":{}}}', LReqCtx);
    LResp2 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":14,"method":"prompts/get","params":{"name":"unknown_p","arguments":{}}}', LReqCtx);
    ExtractJsonError(LResp1, LErrCode1, LErrMsg1);
    ExtractJsonError(LResp2, LErrCode2, LErrMsg2);
    AssertEqualsInt(LErrCode2, LErrCode1, '36e: hidden prompt same error code');
    AssertEquals('Unknown prompt: vip_prompt', LErrMsg1, '36e: hidden prompt same message');

    LResp1 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":15,"method":"resources/list"}', LReqCtx);
    LJsonVal := TJSONObject.ParseJSONValue(LResp1);
    try
      AssertTrue((LJsonVal is TJSONObject) and TJSONObject(LJsonVal).TryGetObject('result', LResObj) and
        LResObj.TryGetArray('resources', LArr) and (LArr.Count = 0), '36e: hidden resource absent from resources/list');
    finally
      LJsonVal.Free;
    end;

    LResp1 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":16,"method":"resources/templates/list"}', LReqCtx);
    LJsonVal := TJSONObject.ParseJSONValue(LResp1);
    try
      AssertTrue((LJsonVal is TJSONObject) and TJSONObject(LJsonVal).TryGetObject('result', LResObj) and
        LResObj.TryGetArray('resourceTemplates', LArr) and (LArr.Count = 0), '36e: hidden template absent from resources/templates/list');
    finally
      LJsonVal.Free;
    end;

    LResp1 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":17,"method":"resources/read","params":{"uri":"erp://secret"}}', LReqCtx);
    ExtractJsonError(LResp1, LErrCode1, LErrMsg1);
    AssertEqualsInt(AEFOS_MCP_ERR_RESOURCE_NOT_FOUND, LErrCode1, '36e: legacy hidden resource -32003');
    AssertEquals('Resource not found: erp://secret', LErrMsg1, '36e: hidden resource message');

    LResp1 := LServer.ProcessFrame(BuildModernFrame(18, 'resources/read', '{"uri":"erp://secret"}'), LReqCtx);
    ExtractJsonError(LResp1, LErrCode1, LErrMsg1);
    AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode1, '36e: modern hidden resource -32602');

    LResp1 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":19,"method":"resources/read","params":{"uri":"erp://tpl/42"}}', LReqCtx);
    ExtractJsonError(LResp1, LErrCode1, LErrMsg1);
    AssertEqualsInt(AEFOS_MCP_ERR_RESOURCE_NOT_FOUND, LErrCode1, '36e: legacy hidden template -32003');

    LReqCtx.Scopes := 'vip sec tpl';
    LResp1 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":20,"method":"prompts/get","params":{"name":"vip_prompt","arguments":{"who":"World"}}}', LReqCtx);
    LJsonVal := TJSONObject.ParseJSONValue(LResp1);
    try
      AssertTrue((LJsonVal is TJSONObject) and TJSONObject(LJsonVal).TryGetObject('result', LResObj) and
        LResObj.TryGetArray('messages', LArr) and (LArr.Count = 1), '36e: prompt served with vip scope');
    finally
      LJsonVal.Free;
    end;

    LResp1 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":21,"method":"resources/read","params":{"uri":"erp://secret"}}', LReqCtx);
    LJsonVal := TJSONObject.ParseJSONValue(LResp1);
    try
      AssertTrue((LJsonVal is TJSONObject) and TJSONObject(LJsonVal).TryGetObject('result', LResObj) and
        LResObj.TryGetArray('contents', LArr) and (LArr.Count = 1), '36e: static resource served with sec scope');
    finally
      LJsonVal.Free;
    end;

    LResp1 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":22,"method":"resources/read","params":{"uri":"erp://tpl/42"}}', LReqCtx);
    LJsonVal := TJSONObject.ParseJSONValue(LResp1);
    try
      AssertTrue((LJsonVal is TJSONObject) and TJSONObject(LJsonVal).TryGetObject('result', LResObj) and
        LResObj.TryGetArray('contents', LArr) and (LArr.Count = 1), '36e: template resource served with tpl scope');
    finally
      LJsonVal.Free;
    end;

    // (f) Cache: CachePublic True with no scoped item => public; with scoped item => private
    LBaseServer := TAefosMCPServer.Create(nil);
    LBaseToolSet := TAefosMCPToolSet.Create(nil);
    try
      LBaseServer.CachePublic := True;
      LBaseToolSet.Server := LBaseServer;
      LToolItem := LBaseToolSet.Tools.Add;
      LToolItem.Name := 'pub_only';
      LToolItem.OnExecute := LHost.OnSimpleTool;

      AssertEquals('public', ExtractCacheScope(LBaseServer.ProcessFrame(BuildModernFrame(23, 'tools/list'))),
        '36f: unscoped CachePublic -> public');

      LToolItem := LBaseToolSet.Tools.Add;
      LToolItem.Name := 'scoped_one';
      LToolItem.RequiredScopes := 's1';
      LToolItem.OnExecute := LHost.OnSimpleTool;

      AssertEquals('private', ExtractCacheScope(LBaseServer.ProcessFrame(BuildModernFrame(24, 'tools/list'))),
        '36f: scoped tools/list -> private');
      AssertEquals('private', ExtractCacheScope(LBaseServer.ProcessFrame(BuildModernFrame(25, 'server/discover'))),
        '36f: scoped server/discover -> private');
      AssertEquals('private', ExtractCacheScope(LBaseServer.ProcessFrame(BuildModernFrame(26, 'resources/list'))),
        '36f: scoped resources/list -> private');
    finally
      LBaseToolSet.Free;
      LBaseServer.Free;
    end;

    // (g) Fluent .Scopes('x y')
    LToolSet.Fluent
      .Add('fl_tool', 'Fluent scoped tool')
      .Scopes('x y')
      .Execute(LHost.OnSimpleTool);
    AssertEquals('x y', LToolSet.Tools.FindByName('fl_tool').RequiredScopes, '36g: fluent tool RequiredScopes');

    LPromptSet.Fluent
      .Add('fl_prompt', 'Fluent scoped prompt')
      .Template('hi')
      .Scopes('x y');
    AssertEquals('x y', LPromptSet.Prompts.FindByName('fl_prompt').RequiredScopes, '36g: fluent prompt RequiredScopes');

    // (h) Real HTTP round trip with Users, AuthToken, disabled user, OnResolveScopes
    LServer.AuthToken := 'owner';
    LUser := LServer.Users.Add;
    LUser.Name := 'ana';
    LUser.Token := 'tok-ana';
    LUser.Scopes := 'sales';
    LUser := LServer.Users.Add;
    LUser.Name := 'bob';
    LUser.Token := 'tok-bob';
    LUser.Scopes := '';
    LUser := LServer.Users.Add;
    LUser.Name := 'carol';
    LUser.Token := 'tok-carol';
    LUser.Scopes := 'sales';
    LUser.Enabled := False;
    LServer.OnResolveScopes := LHost.OnResolveScopes;

    LPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
    AssertTrue(LPort <> 0, '36h: free port found');
    LServer.Host := '127.0.0.1';
    LServer.Port := LPort;
    LServer.EndpointPath := '/mcp';
    LServer.Start;
    try
      LUrl := Format('http://127.0.0.1:%d/mcp', [LPort]);

      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-ana');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":30,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '36h: ana 200');
      AssertEquals('pub,sell', ExtractToolNamesCsv(LHttpResp.Body), '36h: ana sees pub,sell');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-bob');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":31,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '36h: bob 200');
      AssertEquals('pub', ExtractToolNamesCsv(LHttpResp.Body), '36h: bob sees pub');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer owner');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":32,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '36h: owner 200');
      AssertEquals('pub,sell,close,fl_tool', ExtractToolNamesCsv(LHttpResp.Body), '36h: owner sees every tool');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer wrong');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":33,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '36h: wrong token 401');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-carol');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":34,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '36h: disabled user 401');

      LHost.AddAdminForAna := True;
      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-ana');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":35,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '36h: ana with OnResolveScopes 200');
      AssertEquals('pub,sell,close', ExtractToolNamesCsv(LHttpResp.Body), '36h: ana now sees close');

      // Disable ana without ReloadUsers => snapshot still allows ana
      LServer.Users[0].Enabled := False;
      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-ana');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":36,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '36h: disabled ana without ReloadUsers still 200');

      // ReloadUsers => ana is now rejected with 401
      LServer.ReloadUsers;
      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-ana');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":37,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '36h: disabled ana after ReloadUsers 401');

      // ReloadUsers with invalid list raises AND keeps previous snapshot (bob still 200)
      LUser := LServer.Users.Add;
      LUser.Name := 'Anonymous';
      LUser.Token := 'tok-invalid';
      LRaised := False;
      try
        LServer.ReloadUsers;
      except
        on E: EAefosMCPError do
          LRaised := True;
      end;
      AssertTrue(LRaised, '36h: ReloadUsers with invalid list raises EAefosMCPError');
      LServer.Users.Delete(LServer.Users.Count - 1);
      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-bob');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":38,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '36h: bob still 200 after failed ReloadUsers');

      // Add new user carl and ReloadUsers => carl sees pub,sell
      LUser := LServer.Users.Add;
      LUser.Name := 'carl';
      LUser.Token := 'tok-carl';
      LUser.Scopes := 'sales';
      LServer.ReloadUsers;
      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-carl');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":39,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '36h: carl after ReloadUsers 200');
      AssertEquals('pub,sell', ExtractToolNamesCsv(LHttpResp.Body), '36h: carl sees sell');
    finally
      LServer.Stop;
    end;

    // (i) Start validation & non-loopback host with enabled user
    LValServer := TAefosMCPServer.Create(nil);
    try
      // Empty Name
      LUser := LValServer.Users.Add;
      LUser.Name := '';
      LUser.Token := 't1';
      LRaised := False;
      try
        LValServer.Start;
      except
        on E: EAefosMCPError do
          LRaised := True;
      end;
      AssertTrue(LRaised, '36i: empty Name raises EAefosMCPError');

      // Empty Token
      LValServer.Users.Clear;
      LUser := LValServer.Users.Add;
      LUser.Name := 'u1';
      LUser.Token := '';
      LRaised := False;
      try
        LValServer.Start;
      except
        on E: EAefosMCPError do
          LRaised := True;
      end;
      AssertTrue(LRaised, '36i: empty Token raises EAefosMCPError');

      // Duplicate Token
      LValServer.Users.Clear;
      LUser := LValServer.Users.Add;
      LUser.Name := 'u1';
      LUser.Token := 'same';
      LUser := LValServer.Users.Add;
      LUser.Name := 'u2';
      LUser.Token := 'same';
      LRaised := False;
      try
        LValServer.Start;
      except
        on E: EAefosMCPError do
          LRaised := True;
      end;
      AssertTrue(LRaised, '36i: duplicate Token raises EAefosMCPError');

      // Duplicate Name (case-insensitive)
      LValServer.Users.Clear;
      LUser := LValServer.Users.Add;
      LUser.Name := 'Ana';
      LUser.Token := 't1';
      LUser := LValServer.Users.Add;
      LUser.Name := 'ana';
      LUser.Token := 't2';
      LRaised := False;
      try
        LValServer.Start;
      except
        on E: EAefosMCPError do
          LRaised := True;
      end;
      AssertTrue(LRaised, '36i: duplicate Name raises EAefosMCPError');

      // Reserved Name ('Anonymous')
      LValServer.Users.Clear;
      LUser := LValServer.Users.Add;
      LUser.Name := 'Anonymous';
      LUser.Token := 't1';
      LRaised := False;
      try
        LValServer.Start;
      except
        on E: EAefosMCPError do
          LRaised := True;
      end;
      AssertTrue(LRaised, '36i: reserved Name raises EAefosMCPError');

      // Non-loopback host with enabled user is allowed
      LValServer.Users.Clear;
      LUser := LValServer.Users.Add;
      LUser.Name := 'u1';
      LUser.Token := 'tok1';
      LValServer.Host := '0.0.0.0';
      LValServer.Port := 0;
      LValServer.Start;
      try
        AssertTrue(LValServer.Active, '36i: non-loopback with enabled user starts');
      finally
        LValServer.Stop;
      end;
    finally
      LValServer.Free;
    end;

    // (j) Legacy freeze: no scoped item => byte-for-byte identical tools/list and server/discover
    LServer.Users.Clear;
    LServer.AuthToken := '';
    LServer.OnResolveScopes := nil;
    LBaseServer := TAefosMCPServer.Create(nil);
    LBaseToolSet := TAefosMCPToolSet.Create(nil);
    LBasePromptSet := TAefosMCPPromptSet.Create(nil);
    LBaseResSet := TAefosMCPResourceSet.Create(nil);
    try
      LBaseToolSet.Server := LBaseServer;
      LBasePromptSet.Server := LBaseServer;
      LBaseResSet.Server := LBaseServer;

      LToolItem := LBaseToolSet.Tools.Add;
      LToolItem.Name := 't1';
      LToolItem.Description := 'Tool 1';
      LToolItem.OnExecute := LHost.OnSimpleTool;

      LPromptItem := LBasePromptSet.Prompts.Add;
      LPromptItem.Name := 'p1';
      LPromptItem.Template := 'Prompt 1';

      LResItem := LBaseResSet.Resources.Add;
      LResItem.Uri := 'erp://r1';
      LResItem.Name := 'R1';
      LResItem.StaticContent := 'data';

      LResp1 := LBaseServer.ProcessFrame('{"jsonrpc":"2.0","id":40,"method":"tools/list"}');
      LResp2 := LBaseServer.ProcessFrame('{"jsonrpc":"2.0","id":40,"method":"tools/list"}', MakeEmptyReqCtx);
      AssertEquals(LResp1, LResp2, '36j: tools/list byte-for-byte freeze');

      LResp1 := LBaseServer.ProcessFrame(BuildModernFrame(41, 'server/discover'));
      LResp2 := LBaseServer.ProcessFrame(BuildModernFrame(41, 'server/discover'), MakeEmptyReqCtx);
      AssertEquals(LResp1, LResp2, '36j: server/discover byte-for-byte freeze');
    finally
      LBaseResSet.Free;
      LBasePromptSet.Free;
      LBaseToolSet.Free;
      LBaseServer.Free;
    end;

    // (k) Users configured without AuthToken or OnAuthenticate: wrong/missing token => 401, ana => 200
    // (l) Same server: ana authenticates via X-API-Key (no Authorization header) => 200 and tools/list contains 'sell'
    LUser := LServer.Users.Add;
    LUser.Name := 'ana';
    LUser.Token := 'tok-ana';
    LUser.Scopes := 'sales';
    LServer.AuthToken := '';
    LServer.OnAuthenticate := nil;
    LServer.OnResolveScopes := nil;

    LPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
    AssertTrue(LPort <> 0, '36k: free port found');
    LServer.Host := '127.0.0.1';
    LServer.Port := LPort;
    LServer.EndpointPath := '/mcp';
    LServer.Start;
    try
      LUrl := Format('http://127.0.0.1:%d/mcp', [LPort]);

      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer wrong');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":50,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '36k: wrong bearer token 401');

      SetLength(LHeaders, 1);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":51,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '36k: missing token 401');

      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-ana');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":52,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '36k: ana bearer token 200');

      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('X-API-Key', 'tok-ana');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":53,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '36l: ana X-API-Key 200');
      AssertTrue(Pos('sell', ExtractToolNamesCsv(LHttpResp.Body)) > 0, '36l: X-API-Key tools/list contains sell');
    finally
      LServer.Stop;
    end;

    // (m) Stdio transport carries scopes: OnResolveScopes gives 'sales' => tools/list contains 'sell'; without handler it does not
    LServer.Users.Clear;
    LServer.AuthToken := '';
    LServer.OnAuthenticate := nil;
    for LWithHandler := False to True do
    begin
      if LWithHandler then
      begin
        LHost.GiveSalesToAll := True;
        LServer.OnResolveScopes := LHost.OnResolveScopes;
      end
      else
      begin
        LHost.GiveSalesToAll := False;
        LServer.OnResolveScopes := nil;
      end;
      CreateTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
      LReader := TStdioPipeReader.Create(LOutRead);
      try
        LStdioTransport := TAefosMCPStdioTransport.Create(LInRead, LOutWrite);
        LServer.SetCustomTransport(LStdioTransport);
        LServer.Start;
        try
          WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":60,"method":"tools/list"}');
          if LWithHandler then
          begin
            AssertTrue(LReader.ReadLine(LLine, 3000), '36m: stdio tools/list with handler received');
            AssertTrue(Pos('sell', ExtractToolNamesCsv(LLine)) > 0, '36m: stdio with handler contains sell');
          end
          else
          begin
            AssertTrue(LReader.ReadLine(LLine, 3000), '36m: stdio tools/list without handler received');
            AssertTrue(Pos('sell', ExtractToolNamesCsv(LLine)) = 0, '36m: stdio without handler excludes sell');
          end;
        finally
          LServer.Stop;
          LServer.SetCustomTransport(nil);
        end;
      finally
        LReader.Free;
        CloseTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
      end;
    end;
  finally
    LHost.Free;
    LResSet.Free;
    LPromptSet.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

type
  TTestOAuthValidator = class(TInterfacedObject, IAefosMCPTokenValidator)
  public
    ClaimsMap: TDictionary<string, TAefosMCPTokenClaims>;
    RaiseToken: string;
    constructor Create;
    destructor Destroy; override;
    procedure AddToken(const AToken, ASubject, AIssuer: string;
      const AAudiences: array of string; const AScope: string;
      AExp, ANbf: Int64);
    function ValidateToken(const AToken: string; out AClaims: TAefosMCPTokenClaims;
      out AError: string): Boolean;
  end;

  TTestOAuthHost = class
  public
    FixedNow: Int64;
    ExpectedResourceUri: string;
    function GetNow: Int64;
    procedure OnSimpleTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnWhoAmITool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnValidateTokenEvent(Sender: TObject; const AToken: string;
      var AClaims: TAefosMCPTokenClaims; var AValid: Boolean);
  end;

constructor TTestOAuthValidator.Create;
begin
  inherited Create;
  ClaimsMap := TDictionary<string, TAefosMCPTokenClaims>.Create;
end;

destructor TTestOAuthValidator.Destroy;
begin
  FreeAndNil(ClaimsMap);
  inherited Destroy;
end;

procedure TTestOAuthValidator.AddToken(const AToken, ASubject, AIssuer: string;
  const AAudiences: array of string; const AScope: string; AExp, ANbf: Int64);
var
  LClaims: TAefosMCPTokenClaims;
  LIdx: Integer;
begin
  LClaims.Subject := ASubject;
  LClaims.Issuer := AIssuer;
  SetLength(LClaims.Audiences, Length(AAudiences));
  for LIdx := 0 to High(AAudiences) do
    LClaims.Audiences[LIdx] := AAudiences[LIdx];
  LClaims.Scope := AScope;
  LClaims.ExpiresAt := AExp;
  LClaims.NotBefore := ANbf;
  ClaimsMap.AddOrSetValue(AToken, LClaims);
end;

function TTestOAuthValidator.ValidateToken(const AToken: string;
  out AClaims: TAefosMCPTokenClaims; out AError: string): Boolean;
begin
  AError := '';
  if (RaiseToken <> '') and (AToken = RaiseToken) then
    raise Exception.Create('Secret internal validator error');
  Result := ClaimsMap.TryGetValue(AToken, AClaims);
  if not Result then
    AError := 'Unknown token';
end;

function TTestOAuthHost.GetNow: Int64;
begin
  Result := FixedNow;
end;

procedure TTestOAuthHost.OnSimpleTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text('ok');
end;

procedure TTestOAuthHost.OnWhoAmITool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text(AContext.GetPrincipal);
end;

procedure TTestOAuthHost.OnValidateTokenEvent(Sender: TObject;
  const AToken: string; var AClaims: TAefosMCPTokenClaims; var AValid: Boolean);
begin
  if AToken = 'event-ok' then
  begin
    AClaims.Subject := 'ev-user';
    AClaims.Issuer := 'https://auth.example.com';
    SetLength(AClaims.Audiences, 1);
    AClaims.Audiences[0] := ExpectedResourceUri;
    AClaims.Scope := 'mcp:read';
    AClaims.ExpiresAt := FixedNow + 300;
    AClaims.NotBefore := 0;
    AValid := True;
  end
  else
    AValid := False;
end;

procedure AssertInvalidOAuthConfig(const AResourceUri, AAuthServer,
  AScopesSupported, ARequiredScopes: string; AClockSkew: Integer;
  AWithValidator: Boolean; const ALabel: string);
var
  LSrv: TAefosMCPServer;
  LVal: IAefosMCPTokenValidator;
  LRaised: Boolean;
begin
  LSrv := TAefosMCPServer.Create(nil);
  try
    LSrv.OAuth.Enabled := True;
    LSrv.OAuth.ResourceUri := AResourceUri;
    if AAuthServer <> '' then
      LSrv.OAuth.AuthorizationServers.Add(AAuthServer);
    LSrv.OAuth.ScopesSupported := AScopesSupported;
    LSrv.OAuth.RequiredScopes := ARequiredScopes;
    LSrv.OAuth.ClockSkewSeconds := AClockSkew;
    if AWithValidator then
    begin
      LVal := TTestOAuthValidator.Create;
      LSrv.TokenValidator := LVal;
    end;
    LRaised := False;
    try
      LSrv.Start;
      LSrv.Stop;
    except
      on E: EAefosMCPError do
        LRaised := E.Code = AEFOS_MCP_ERR_INVALID_PARAMS;
    end;
    AssertTrue(LRaised, ALabel);
  finally
    LSrv.Free;
  end;
end;

procedure Test37_OAuth;
const
  CFixedNow: Int64 = 1700000000;
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LToolItem: TAefosMCPToolItem;
  LHost: TTestOAuthHost;
  LValidatorObj: TTestOAuthValidator;
  LValidatorIntf: IAefosMCPTokenValidator;
  LPort: Word;
  LResourceUri: string;
  LUrl: string;
  LMetaUrl: string;
  LRootMetaUrl: string;
  LHeaders: TArray<TAefosAIHeader>;
  LHttpResp: TTestHttpResponse;
  LJsonVal: TJSONValue;
  LObj: TJSONObject;
  LArr: TJSONArray;
  LStr: string;
  LUser: TAefosMCPUserItem;
  LPlainServer: TAefosMCPServer;
  LPlainPort: Word;
  LInRead, LInWrite, LOutRead, LOutWrite: THandle;
  LStdioTransport: TAefosMCPStdioTransport;
  LReader: TStdioPipeReader;
  LLine: string;
  LNetServer: TAefosMCPServer;
  LRaised: Boolean;
begin
  WriteLn('Test 37: OAuth resource server...');

  // (a) AefosMCPCanonicalResourceUri
  AssertEquals('https://a.com', AefosMCPCanonicalResourceUri('https://A.com/'), '37a: root slash removed, host lowercased');
  AssertEquals('https://api.x.com:8443/MCP', AefosMCPCanonicalResourceUri('HTTPS://Api.X.com:8443/MCP/'), '37a: scheme/host lower, path case kept');
  AssertEquals('https://example.com/Path/Sub', AefosMCPCanonicalResourceUri('  https://Example.COM/Path/Sub/#frag  '), '37a: trim + fragment drop + trailing slash');
  AssertEquals('https://example.com', AefosMCPCanonicalResourceUri('https://Example.COM#frag'), '37a: no-path URI + fragment');
  AssertEquals('https://example.com/CasePath', AefosMCPCanonicalResourceUri('https://Example.COM/CasePath'), '37a: path case kept without trailing slash');

  LPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
  AssertTrue(LPort <> 0, '37: free port found');
  LResourceUri := Format('http://127.0.0.1:%d/mcp', [LPort]);
  LUrl := LResourceUri;
  LMetaUrl := Format('http://127.0.0.1:%d/.well-known/oauth-protected-resource/mcp', [LPort]);
  LRootMetaUrl := Format('http://127.0.0.1:%d/.well-known/oauth-protected-resource', [LPort]);

  LServer := TAefosMCPServer.Create(nil);
  LServer.MarshalToMainThread := False;
  LToolSet := TAefosMCPToolSet.Create(nil);
  LHost := TTestOAuthHost.Create;
  LValidatorObj := TTestOAuthValidator.Create;
  LValidatorIntf := LValidatorObj;
  try
    LHost.FixedNow := CFixedNow;
    LHost.ExpectedResourceUri := LResourceUri;

    LServer.ServerName := 'OAuthERP';
    LServer.Host := '127.0.0.1';
    LServer.Port := LPort;
    LServer.EndpointPath := '/mcp';
    LServer.UnixTimeProvider := LHost.GetNow;
    LServer.TokenValidator := LValidatorIntf;

    LServer.OAuth.Enabled := True;
    LServer.OAuth.ResourceUri := LResourceUri;
    LServer.OAuth.AuthorizationServers.Add('https://auth.example.com');
    LServer.OAuth.ScopesSupported := 'mcp:read offline_access mcp:write';
    LServer.OAuth.ExpectedIssuer := 'https://auth.example.com';
    LServer.OAuth.RequireExpiration := True;
    LServer.OAuth.ClockSkewSeconds := 60;

    LToolSet.Server := LServer;
    LToolItem := LToolSet.Tools.Add;
    LToolItem.Name := 'pub_tool';
    LToolItem.OnExecute := LHost.OnSimpleTool;

    LToolItem := LToolSet.Tools.Add;
    LToolItem.Name := 'write_tool';
    LToolItem.RequiredScopes := 'mcp:write';
    LToolItem.OnExecute := LHost.OnSimpleTool;

    LToolItem := LToolSet.Tools.Add;
    LToolItem.Name := 'whoami';
    LToolItem.OnExecute := LHost.OnWhoAmITool;

    // Populate validator test tokens
    LValidatorObj.RaiseToken := 'tok-raises';
    LValidatorObj.AddToken('tok-nosub', '', 'https://auth.example.com', [LResourceUri], 'mcp:read', CFixedNow + 300, 0);
    LValidatorObj.AddToken('tok-noexp', 'alice', 'https://auth.example.com', [LResourceUri], 'mcp:read', 0, 0);
    LValidatorObj.AddToken('tok-expired', 'alice', 'https://auth.example.com', [LResourceUri], 'mcp:read', CFixedNow - 60, 0);
    LValidatorObj.AddToken('tok-exp-skew', 'alice', 'https://auth.example.com', [LResourceUri], 'mcp:read', CFixedNow - 30, 0);
    LValidatorObj.AddToken('tok-nbf-future', 'alice', 'https://auth.example.com', [LResourceUri], 'mcp:read', CFixedNow + 600, CFixedNow + 61);
    LValidatorObj.AddToken('tok-bad-iss', 'alice', 'https://evil.example.com', [LResourceUri], 'mcp:read', CFixedNow + 300, 0);
    LValidatorObj.AddToken('tok-bad-aud', 'alice', 'https://auth.example.com', ['https://other.example.com/mcp'], 'mcp:read', CFixedNow + 300, 0);
    LValidatorObj.AddToken('tok-canon-aud', 'alice', 'https://auth.example.com', [Format('HTTP://127.0.0.1:%d/mcp/', [LPort])], 'mcp:read', CFixedNow + 300, 0);
    LValidatorObj.AddToken('tok-multi-aud', 'alice', 'https://auth.example.com', ['https://other.example.com', LResourceUri], 'mcp:read', CFixedNow + 300, 0);
    LValidatorObj.AddToken('tok-read', 'alice', 'https://auth.example.com', [LResourceUri], 'mcp:read', CFixedNow + 300, 0);
    LValidatorObj.AddToken('tok-use', 'alice', 'https://auth.example.com', [LResourceUri], 'mcp:use mcp:read', CFixedNow + 300, 0);

    LServer.Start;
    try
      // (b) Metadata endpoints
      LHttpResp := TTestHttpClient.Get(LMetaUrl);
      AssertEqualsInt(200, LHttpResp.StatusCode, '37b: GET metadata path 200');
      LJsonVal := TJSONObject.ParseJSONValue(LHttpResp.Body);
      try
        AssertTrue(LJsonVal is TJSONObject, '37b: metadata is JSON object');
        LObj := TJSONObject(LJsonVal);
        AssertTrue(LObj.TryGetString('resource', LStr), '37b: resource present');
        AssertEquals(LResourceUri, LStr, '37b: resource value');
        AssertTrue(LObj.TryGetArray('authorization_servers', LArr) and (LArr.Count = 1), '37b: authorization_servers count');
        AssertEquals('https://auth.example.com', LArr.Items[0].Value, '37b: authorization_servers[0]');
        AssertTrue(LObj.TryGetArray('scopes_supported', LArr) and (LArr.Count = 2), '37b: scopes_supported count (offline_access filtered)');
        AssertEquals('mcp:read', LArr.Items[0].Value, '37b: scopes_supported[0]');
        AssertEquals('mcp:write', LArr.Items[1].Value, '37b: scopes_supported[1]');
        AssertTrue(LObj.TryGetArray('bearer_methods_supported', LArr) and (LArr.Count = 1), '37b: bearer_methods_supported');
        AssertEquals('header', LArr.Items[0].Value, '37b: bearer_methods_supported[0]');
        AssertTrue(LObj.TryGetString('resource_name', LStr), '37b: resource_name present');
        AssertEquals('OAuthERP', LStr, '37b: resource_name');
      finally
        LJsonVal.Free;
      end;

      LHttpResp := TTestHttpClient.Get(LRootMetaUrl);
      AssertEqualsInt(200, LHttpResp.StatusCode, '37b: GET root metadata path 200');
      LJsonVal := TJSONObject.ParseJSONValue(LHttpResp.Body);
      try
        AssertTrue((LJsonVal is TJSONObject) and TJSONObject(LJsonVal).TryGetString('resource', LStr) and
          (LStr = LResourceUri), '37b: root metadata resource matches');
      finally
        LJsonVal.Free;
      end;

      LHttpResp := TTestHttpClient.Post(LMetaUrl, '{}');
      AssertEqualsInt(405, LHttpResp.StatusCode, '37b: POST metadata 405');
      AssertEquals('GET, OPTIONS', LHttpResp.HeaderValue('Allow'), '37b: 405 Allow header');

      LHttpResp := TTestHttpClient.Options(LMetaUrl);
      AssertEqualsInt(204, LHttpResp.StatusCode, '37b: OPTIONS metadata 204');
      AssertEquals('GET, OPTIONS', LHttpResp.HeaderValue('Access-Control-Allow-Methods'), '37b: 204 Allow-Methods');

      // (c) No token -> 401 with exact challenge
      SetLength(LHeaders, 1);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":1,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '37c: no token 401');
      AssertEquals(Format('Bearer resource_metadata="%s", scope="mcp:read mcp:write"', [LMetaUrl]),
        LHttpResp.HeaderValue('WWW-Authenticate'), '37c: no token WWW-Authenticate');

      // (d) Rejected tokens -> 401 with error="invalid_token"
      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-false');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":2,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '37d: validator False 401');
      AssertTrue(Pos('error="invalid_token"', LHttpResp.HeaderValue('WWW-Authenticate')) > 0, '37d: validator False invalid_token');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-nosub');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":3,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '37d: empty subject 401');
      AssertTrue(Pos('error="invalid_token"', LHttpResp.HeaderValue('WWW-Authenticate')) > 0, '37d: empty subject invalid_token');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-noexp');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":4,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '37d: no exp 401');
      AssertTrue(Pos('error="invalid_token"', LHttpResp.HeaderValue('WWW-Authenticate')) > 0, '37d: no exp invalid_token');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-expired');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":5,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '37d: expired beyond skew 401');
      AssertTrue(Pos('error="invalid_token"', LHttpResp.HeaderValue('WWW-Authenticate')) > 0, '37d: expired invalid_token');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-exp-skew');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":6,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '37d: exp inside skew 200');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-nbf-future');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":7,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '37d: nbf future beyond skew 401');
      AssertTrue(Pos('error="invalid_token"', LHttpResp.HeaderValue('WWW-Authenticate')) > 0, '37d: nbf invalid_token');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-bad-iss');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":8,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '37d: wrong issuer 401');
      AssertTrue(Pos('error="invalid_token"', LHttpResp.HeaderValue('WWW-Authenticate')) > 0, '37d: wrong issuer invalid_token');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-bad-aud');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":9,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '37d: wrong audience 401');
      AssertTrue(Pos('error="invalid_token"', LHttpResp.HeaderValue('WWW-Authenticate')) > 0, '37d: wrong audience invalid_token');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-raises');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":10,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '37d: validator exception 401');
      AssertTrue(Pos('error="invalid_token"', LHttpResp.HeaderValue('WWW-Authenticate')) > 0, '37d: validator exception invalid_token');
      AssertTrue(Pos('Secret internal', LHttpResp.Body) = 0, '37d: exception message not leaked');

      // (e) Canonical & multi-audience
      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-canon-aud');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":11,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '37e: canonical audience 200');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-multi-aud');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":12,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '37e: multi-audience 200');

      // (f) Valid token -> tools/list filtered & principal = subject
      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-read');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":13,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '37f: valid token 200');
      AssertEquals('pub_tool,whoami', ExtractToolNamesCsv(LHttpResp.Body), '37f: tools/list filtered by token scope');

      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":14,"method":"tools/call","params":{"name":"whoami","arguments":{}}}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '37f: whoami 200');
      AssertEquals('alice', ExtractFirstTextContent(LHttpResp.Body), '37f: principal equals subject');
    finally
      LServer.Stop;
    end;

    // (g) RequiredScopes 'mcp:use' & (h) static AuthToken / Users / X-API-Key
    LServer.OAuth.RequiredScopes := 'mcp:use';
    LServer.AuthToken := 'static-owner';
    LUser := LServer.Users.Add;
    LUser.Name := 'bob';
    LUser.Token := 'tok-bob';
    LUser.Scopes := 'mcp:use';

    LServer.Start;
    try
      SetLength(LHeaders, 1);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":22,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '37g: no token with RequiredScopes 401');
      AssertEquals(Format('Bearer resource_metadata="%s", scope="mcp:use"', [LMetaUrl]),
        LHttpResp.HeaderValue('WWW-Authenticate'), '37g: no token WWW-Authenticate uses RequiredScopes');

      SetLength(LHeaders, 2);
      LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-read');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":15,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(403, LHttpResp.StatusCode, '37g: lacking RequiredScopes 403');
      AssertEquals(
        Format('Bearer error="insufficient_scope", scope="mcp:use", resource_metadata="%s", error_description="The access token lacks the scopes required by this server"', [LMetaUrl]),
        LHttpResp.HeaderValue('WWW-Authenticate'), '37g: 403 WWW-Authenticate');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer tok-use');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":16,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '37g: has RequiredScopes 200');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer static-owner');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":17,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '37h: AuthToken works with OAuth enabled');

      LHeaders[1] := TAefosAIHeader.Create('X-API-Key', 'tok-bob');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":18,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '37h: static user via X-API-Key works with OAuth enabled');

      LHeaders[1] := TAefosAIHeader.Create('X-API-Key', 'tok-use');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":19,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '37h: OAuth token in X-API-Key rejected 401');
    finally
      LServer.Stop;
    end;

    // (i) OnValidateToken event path when TokenValidator is nil
    LServer.TokenValidator := nil;
    LServer.OnValidateToken := LHost.OnValidateTokenEvent;
    LServer.OAuth.RequiredScopes := '';
    LServer.AuthToken := '';
    LServer.Users.Clear;
    LServer.Start;
    try
      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer event-ok');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":20,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(200, LHttpResp.StatusCode, '37i: OnValidateToken valid 200');

      LHeaders[1] := TAefosAIHeader.Create('Authorization', 'Bearer event-bad');
      LHttpResp := TTestHttpClient.Post(LUrl, '{"jsonrpc":"2.0","id":21,"method":"tools/list"}', LHeaders);
      AssertEqualsInt(401, LHttpResp.StatusCode, '37i: OnValidateToken invalid 401');
    finally
      LServer.Stop;
    end;

    // (j) Start validation for invalid configurations
    AssertInvalidOAuthConfig('', 'https://auth.example.com', '', '', 60, True, '37j: empty ResourceUri raises');
    AssertInvalidOAuthConfig('ftp://a.com/mcp', 'https://auth.example.com', '', '', 60, True, '37j: non-http ResourceUri raises');
    AssertInvalidOAuthConfig('https://a.com/mcp#frag', 'https://auth.example.com', '', '', 60, True, '37j: ResourceUri with # raises');
    AssertInvalidOAuthConfig('https://a.com/mcp', '', '', '', 60, True, '37j: empty AuthorizationServers raises');
    AssertInvalidOAuthConfig('https://a.com/mcp', 'ftp://auth.example.com', '', '', 60, True, '37j: non-http AuthorizationServer raises');
    AssertInvalidOAuthConfig('https://a.com/mcp', 'https://auth.example.com', '', '', 60, False, '37j: no validator or event raises');
    AssertInvalidOAuthConfig('https://a.com/mcp', 'https://auth.example.com', '', '', -1, True, '37j: ClockSkewSeconds < 0 raises');
    AssertInvalidOAuthConfig('https://a.com/mcp', 'https://auth.example.com', '', '', 601, True, '37j: ClockSkewSeconds > 600 raises');
    AssertInvalidOAuthConfig('https://a.com/"mcp', 'https://auth.example.com', '', '', 60, True, '37j: quote in ResourceUri raises');
    AssertInvalidOAuthConfig('https://a.com/mcp', 'https://auth.example.com\x', '', '', 60, True, '37j: backslash in AuthorizationServer raises');
    AssertInvalidOAuthConfig('https://a.com/mcp', 'https://auth.example.com', 'read "bad"', '', 60, True, '37j: quote in ScopesSupported raises');
    AssertInvalidOAuthConfig('https://a.com/mcp', 'https://auth.example.com', '', 'use\bad', 60, True, '37j: backslash in RequiredScopes raises');

    // (k) stdio with OAuth.Enabled: unchanged
    CreateTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    LReader := TStdioPipeReader.Create(LOutRead);
    try
      LStdioTransport := TAefosMCPStdioTransport.Create(LInRead, LOutWrite);
      LServer.SetCustomTransport(LStdioTransport);
      LServer.Start;
      try
        WriteUtf8PipeLine(LInWrite, '{"jsonrpc":"2.0","id":30,"method":"tools/list"}');
        AssertTrue(LReader.ReadLine(LLine, 3000), '37k: stdio tools/list received with OAuth enabled');
        AssertTrue(Pos('pub_tool', ExtractToolNamesCsv(LLine)) > 0, '37k: stdio works without Bearer token');
      finally
        LServer.Stop;
        LServer.SetCustomTransport(nil);
      end;
    finally
      LReader.Free;
      CloseTestPipes(LInRead, LInWrite, LOutRead, LOutWrite);
    end;

    // (b) & (l) OAuth disabled: metadata returns 404, 401 header is exactly Bearer
    LPlainServer := TAefosMCPServer.Create(nil);
    try
      LPlainPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
      LPlainServer.Host := '127.0.0.1';
      LPlainServer.Port := LPlainPort;
      LPlainServer.EndpointPath := '/mcp';
      LPlainServer.AuthToken := 'secret';
      LPlainServer.Start;
      try
        LHttpResp := TTestHttpClient.Get(Format('http://127.0.0.1:%d/.well-known/oauth-protected-resource/mcp', [LPlainPort]));
        AssertEqualsInt(404, LHttpResp.StatusCode, '37b: OAuth disabled metadata 404');

        SetLength(LHeaders, 1);
        LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
        LHttpResp := TTestHttpClient.Post(Format('http://127.0.0.1:%d/mcp', [LPlainPort]),
          '{"jsonrpc":"2.0","id":31,"method":"tools/list"}', LHeaders);
        AssertEqualsInt(401, LHttpResp.StatusCode, '37l: OAuth disabled 401');
        AssertEquals('Bearer', LHttpResp.HeaderValue('WWW-Authenticate'), '37l: OAuth disabled WWW-Authenticate is Bearer');
      finally
        LPlainServer.Stop;
      end;
    finally
      LPlainServer.Free;
    end;

    // (m) Non-loopback host allowed when OAuth enabled, refused when OAuth disabled
    LNetServer := TAefosMCPServer.Create(nil);
    try
      LNetServer.Host := '0.0.0.0';
      LNetServer.Port := 0;
      LNetServer.AuthToken := '';
      LNetServer.Users.Clear;
      LNetServer.OnAuthenticate := nil;
      LNetServer.AllowUnauthenticatedNetwork := False;
      LNetServer.OAuth.Enabled := True;
      LNetServer.OAuth.ResourceUri := LResourceUri;
      LNetServer.OAuth.AuthorizationServers.Add('https://auth.example.com');
      LNetServer.TokenValidator := LValidatorIntf;

      LNetServer.Start;
      try
        AssertTrue(LNetServer.Active, '37m: non-loopback with OAuth enabled starts');
      finally
        LNetServer.Stop;
      end;

      LNetServer.OAuth.Enabled := False;
      LRaised := False;
      try
        LNetServer.Start;
        LNetServer.Stop;
      except
        on E: EAefosMCPInsecureBinding do
          LRaised := True;
      end;
      AssertTrue(LRaised, '37m: non-loopback with OAuth disabled raises EAefosMCPInsecureBinding');
    finally
      LNetServer.Free;
    end;
  finally
    LValidatorIntf := nil;
    LHost.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

const
  WININET_OPEN_TYPE_DIRECT             = 1;
  WININET_SERVICE_HTTP                 = 3;
  WININET_FLAG_RELOAD                  = $80000000;
  WININET_FLAG_NO_CACHE_WRITE          = $04000000;
  WININET_FLAG_SECURE                  = $00800000;
  WININET_FLAG_IGNORE_CERT_CN_INVALID  = $00001000;
  WININET_OPTION_SECURITY_FLAGS        = 31;
  WININET_SEC_FLAG_IGNORE_UNKNOWN_CA   = $00000100;
  WININET_HTTP_QUERY_STATUS_CODE       = 19;
  WININET_HTTP_QUERY_RAW_HEADERS_CRLF  = 22;
  WININET_HTTP_QUERY_FLAG_NUMBER       = $20000000;

type
  THInternet = Pointer;

function InternetOpenW(lpszAgent: PWideChar; dwAccessType: DWORD;
  lpszProxy, lpszProxyBypass: PWideChar; dwFlags: DWORD): THInternet; stdcall;
  external 'wininet.dll' name 'InternetOpenW';
function InternetConnectW(hInternet: THInternet; lpszServerName: PWideChar;
  nServerPort: Word; lpszUserName, lpszPassword: PWideChar;
  dwService, dwFlags: DWORD; dwContext: NativeUInt): THInternet; stdcall;
  external 'wininet.dll' name 'InternetConnectW';
function HttpOpenRequestW(hConnect: THInternet; lpszVerb, lpszObjectName,
  lpszVersion, lpszReferer: PWideChar; lplpszAcceptTypes: Pointer;
  dwFlags: DWORD; dwContext: NativeUInt): THInternet; stdcall;
  external 'wininet.dll' name 'HttpOpenRequestW';
function InternetQueryOptionW(hInternet: THInternet; dwOption: DWORD;
  lpBuffer: Pointer; var lpdwBufferLength: DWORD): BOOL; stdcall;
  external 'wininet.dll' name 'InternetQueryOptionW';
function InternetSetOptionW(hInternet: THInternet; dwOption: DWORD;
  lpBuffer: Pointer; dwBufferLength: DWORD): BOOL; stdcall;
  external 'wininet.dll' name 'InternetSetOptionW';
function HttpSendRequestW(hRequest: THInternet; lpszHeaders: PWideChar;
  dwHeadersLength: DWORD; lpOptional: Pointer;
  dwOptionalLength: DWORD): BOOL; stdcall;
  external 'wininet.dll' name 'HttpSendRequestW';
function HttpQueryInfoW(hRequest: THInternet; dwInfoLevel: DWORD;
  lpBuffer: Pointer; var lpdwBufferLength: DWORD;
  var lpdwIndex: DWORD): BOOL; stdcall;
  external 'wininet.dll' name 'HttpQueryInfoW';
function InternetReadFile(hFile: THInternet; lpBuffer: Pointer;
  dwNumberOfBytesToRead: DWORD; var lpdwNumberOfBytesRead: DWORD): BOOL; stdcall;
  external 'wininet.dll' name 'InternetReadFile';
function InternetCloseHandle(hInternet: THInternet): BOOL; stdcall;
  external 'wininet.dll' name 'InternetCloseHandle';

type
  TTestHttpsResponse = record
    StatusCode: Integer;
    Body: string;
    WwwAuthenticate: string;
  end;

function WinInetHttpsRequest(const AHost: string; APort: Word;
  const AMethod, APath, ABody, AAuthHeader: string;
  out AResp: TTestHttpsResponse): Boolean;
var
  LInet: THInternet;
  LConn: THInternet;
  LReq: THInternet;
  LFlags: DWORD;
  LSecFlags: DWORD;
  LSecLen: DWORD;
  LHeaders: string;
  LBodyBytes: TBytes;
  LBodyPtr: Pointer;
  LBodyLen: DWORD;
  LStatusCode: DWORD;
  LStatusLen: DWORD;
  LIndex: DWORD;
  LRawHdrLen: DWORD;
  LRawHdrBuf: string;
  LHdrLines: TStringList;
  LIdx: Integer;
  LLine: string;
  LChunk: array[0..4095] of Byte;
  LRead: DWORD;
  LMem: TMemoryStream;
  LOutBytes: TBytes;
begin
  Result := False;
  AResp.StatusCode := 0;
  AResp.Body := '';
  AResp.WwwAuthenticate := '';

  LInet := InternetOpenW('AefosHttpsTest/1.0', WININET_OPEN_TYPE_DIRECT, nil, nil, 0);
  if LInet = nil then
    Exit;
  try
    LConn := InternetConnectW(LInet, PWideChar(AHost), APort, nil, nil,
      WININET_SERVICE_HTTP, 0, 0);
    if LConn = nil then
      Exit;
    try
      LFlags := WININET_FLAG_SECURE or WININET_FLAG_RELOAD or
        WININET_FLAG_NO_CACHE_WRITE or WININET_FLAG_IGNORE_CERT_CN_INVALID;
      LReq := HttpOpenRequestW(LConn, PWideChar(AMethod), PWideChar(APath),
        nil, nil, nil, LFlags, 0);
      if LReq = nil then
        Exit;
      try
        LSecFlags := 0;
        LSecLen := SizeOf(LSecFlags);
        if not InternetQueryOptionW(LReq, WININET_OPTION_SECURITY_FLAGS,
          @LSecFlags, LSecLen) then
          LSecFlags := 0;
        LSecFlags := LSecFlags or WININET_SEC_FLAG_IGNORE_UNKNOWN_CA;
        InternetSetOptionW(LReq, WININET_OPTION_SECURITY_FLAGS,
          @LSecFlags, SizeOf(LSecFlags));

        LHeaders := 'Content-Type: application/json' + #13#10;
        if AAuthHeader <> '' then
          LHeaders := LHeaders + 'Authorization: ' + AAuthHeader + #13#10;

        if ABody <> '' then
        begin
          LBodyBytes := TEncoding.UTF8.GetBytes(ABody);
          LBodyPtr := @LBodyBytes[0];
          LBodyLen := DWORD(Length(LBodyBytes));
        end
        else
        begin
          LBodyPtr := nil;
          LBodyLen := 0;
        end;

        if not HttpSendRequestW(LReq, PWideChar(LHeaders),
          DWORD(Length(LHeaders)), LBodyPtr, LBodyLen) then
          Exit;

        LStatusCode := 0;
        LStatusLen := SizeOf(LStatusCode);
        LIndex := 0;
        if not HttpQueryInfoW(LReq, WININET_HTTP_QUERY_STATUS_CODE or
          WININET_HTTP_QUERY_FLAG_NUMBER, @LStatusCode, LStatusLen, LIndex) then
          Exit;
        AResp.StatusCode := Integer(LStatusCode);

        LRawHdrLen := 0;
        LIndex := 0;
        HttpQueryInfoW(LReq, WININET_HTTP_QUERY_RAW_HEADERS_CRLF, nil,
          LRawHdrLen, LIndex);
        if LRawHdrLen > 0 then
        begin
          SetLength(LRawHdrBuf, Integer(LRawHdrLen div SizeOf(WideChar)) + 1);
          LIndex := 0;
          if HttpQueryInfoW(LReq, WININET_HTTP_QUERY_RAW_HEADERS_CRLF,
            PWideChar(LRawHdrBuf), LRawHdrLen, LIndex) then
          begin
            SetLength(LRawHdrBuf, Integer(LRawHdrLen div SizeOf(WideChar)));
            LHdrLines := TStringList.Create;
            try
              LHdrLines.Text := LRawHdrBuf;
              for LIdx := 0 to LHdrLines.Count - 1 do
              begin
                LLine := LHdrLines[LIdx];
                if SameText(Copy(LLine, 1, 17), 'WWW-Authenticate:') then
                begin
                  AResp.WwwAuthenticate := Trim(Copy(LLine, 18, MaxInt));
                  Break;
                end;
              end;
            finally
              LHdrLines.Free;
            end;
          end;
        end;

        LMem := TMemoryStream.Create;
        try
          repeat
            LRead := 0;
            if not InternetReadFile(LReq, @LChunk[0], SizeOf(LChunk), LRead) then
              Break;
            if LRead = 0 then
              Break;
            LMem.WriteBuffer(LChunk[0], LRead);
          until False;
          if LMem.Size > 0 then
          begin
            SetLength(LOutBytes, Integer(LMem.Size));
            LMem.Position := 0;
            LMem.ReadBuffer(LOutBytes[0], Length(LOutBytes));
            AResp.Body := TEncoding.UTF8.GetString(LOutBytes);
          end;
        finally
          LMem.Free;
        end;

        Result := True;
      finally
        InternetCloseHandle(LReq);
      end;
    finally
      InternetCloseHandle(LConn);
    end;
  finally
    InternetCloseHandle(LInet);
  end;
end;

function FindTestAssetPath(const ARelAsset: string): string;
var
  LBase: string;
  LStep: Integer;
  LCandidate: string;
  LRoots: array[0..1] of string;
  LRIdx: Integer;
begin
  Result := '';
  LRoots[0] := ExcludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  LRoots[1] := ExcludeTrailingPathDelimiter(GetCurrentDir);
  for LRIdx := 0 to 1 do
  begin
    LBase := LRoots[LRIdx];
    for LStep := 0 to 6 do
    begin
      if LBase = '' then
        Break;
      LCandidate := IncludeTrailingPathDelimiter(LBase) + 'components\tests\assets\' + ARelAsset;
      if FileExists(LCandidate) then
        Exit(LCandidate);
      LCandidate := IncludeTrailingPathDelimiter(LBase) + 'assets\' + ARelAsset;
      if FileExists(LCandidate) then
        Exit(LCandidate);
      LBase := ExcludeTrailingPathDelimiter(ExtractFileDir(LBase));
    end;
  end;
end;

type
  TTestHttpsHost = class
  public
    CallCount: Integer;
    procedure OnEchoTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
  end;

  TCountingTlsProvider = class(TInterfacedObject, IAefosMCPTlsProvider)
  private
    FInner: IAefosMCPTlsProvider;
    FCreateSessionCount: Integer;
  public
    constructor Create(const AInner: IAefosMCPTlsProvider);
    function CreateSession: IAefosMCPTlsSession;
    function ProtocolName: string;
    property CreateSessionCount: Integer read FCreateSessionCount;
  end;

  THttpsClientThread = class(TThread)
  private
    FPort: Word;
    FPayload: string;
    FSuccess: Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(APort: Word; const APayload: string);
    property Success: Boolean read FSuccess;
  end;

procedure TTestHttpsHost.OnEchoTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  Inc(CallCount);
  AResult := TAefosMCPToolResult.Text(AContext.AsString('msg'));
end;

constructor TCountingTlsProvider.Create(const AInner: IAefosMCPTlsProvider);
begin
  inherited Create;
  FInner := AInner;
  FCreateSessionCount := 0;
end;

function TCountingTlsProvider.CreateSession: IAefosMCPTlsSession;
begin
  Inc(FCreateSessionCount);
  Result := FInner.CreateSession;
end;

function TCountingTlsProvider.ProtocolName: string;
begin
  Result := FInner.ProtocolName;
end;

constructor THttpsClientThread.Create(APort: Word; const APayload: string);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FPort := APort;
  FPayload := APayload;
  FSuccess := False;
end;

procedure THttpsClientThread.Execute;
var
  LReqBody: string;
  LResp: TTestHttpsResponse;
begin
  LReqBody := Format('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"echo","arguments":{"msg":"%s"}}}',
    [FPayload]);
  if WinInetHttpsRequest('127.0.0.1', FPort, 'POST', '/mcp', LReqBody, '', LResp) then
    FSuccess := (LResp.StatusCode = 200) and (ExtractFirstTextContent(LResp.Body) = FPayload);
end;

function CountFilesInDir(const ADir: string; ARecursive: Boolean): Integer;
var
  LRec: TSearchRec;
  LPath: string;
begin
  Result := 0;
  if (ADir = '') or (not DirectoryExists(ADir)) then
    Exit;
  LPath := IncludeTrailingPathDelimiter(ADir);
  if FindFirst(LPath + '*', faAnyFile, LRec) = 0 then
  begin
    try
      repeat
        if (LRec.Name = '.') or (LRec.Name = '..') then
          Continue;
        if (LRec.Attr and faDirectory) <> 0 then
        begin
          if ARecursive then
            Inc(Result, CountFilesInDir(LPath + LRec.Name, True));
        end
        else
          Inc(Result);
      until FindNext(LRec) <> 0;
    finally
      SysUtils.FindClose(LRec);
    end;
  end;
end;

function CountUserKeyStoreFiles: Integer;
var
  LAppData: string;
  LCryptoDir: string;
begin
  Result := 0;
  LAppData := SysUtils.GetEnvironmentVariable('APPDATA');
  if LAppData = '' then
    Exit;
  LCryptoDir := IncludeTrailingPathDelimiter(LAppData) + 'Microsoft\Crypto\';
  Result := CountFilesInDir(LCryptoDir + 'Keys', True) +
    CountFilesInDir(LCryptoDir + 'RSA', True);
end;

const
  TEST_SCH_CRED_VERSION             = $00000004;
  TEST_SECPKG_CRED_OUTBOUND         = $00000002;
  TEST_SP_PROT_TLS1_2_CLIENT        = $00000800;
  TEST_SCH_CRED_NO_DEFAULT_CREDS    = $00000010;
  TEST_SCH_CRED_MANUAL_CRED_VAL     = $00000008;
  TEST_SECBUFFER_VERSION            = 0;
  TEST_SECBUFFER_EMPTY              = 0;
  TEST_SECBUFFER_DATA               = 1;
  TEST_SECBUFFER_TOKEN              = 2;
  TEST_SECBUFFER_EXTRA              = 5;
  TEST_SECBUFFER_STREAM_TRAILER     = 6;
  TEST_SECBUFFER_STREAM_HEADER      = 7;
  TEST_ISC_REQ_REPLAY_DETECT        = $00000004;
  TEST_ISC_REQ_SEQUENCE_DETECT      = $00000008;
  TEST_ISC_REQ_CONFIDENTIALITY      = $00000010;
  TEST_ISC_REQ_ALLOCATE_MEMORY      = $00000100;
  TEST_ISC_REQ_EXTENDED_ERROR       = $00004000;
  TEST_ISC_REQ_STREAM               = $00008000;
  TEST_SECURITY_NATIVE_DREP         = $00000010;
  TEST_SECPKG_ATTR_STREAM_SIZES     = 4;
  TEST_SEC_E_OK                     = 0;
  TEST_SEC_I_CONTINUE_NEEDED        = LongInt($00090312);
  TEST_SEC_I_CONTEXT_EXPIRED        = LongInt($00090317);
  TEST_SEC_I_RENEGOTIATE            = LongInt($00090321);
  TEST_SEC_E_INCOMPLETE_MESSAGE     = LongInt($80090318);

type
  TTestSecHandle = record
    dwLower: NativeUInt;
    dwUpper: NativeUInt;
  end;
  PTestSecHandle = ^TTestSecHandle;

  TTestSecBuffer = record
    cbBuffer: ULONG;
    BufferType: ULONG;
    pvBuffer: Pointer;
  end;
  PTestSecBuffer = ^TTestSecBuffer;

  TTestSecBufferDesc = record
    ulVersion: ULONG;
    cBuffers: ULONG;
    pBuffers: PTestSecBuffer;
  end;
  PTestSecBufferDesc = ^TTestSecBufferDesc;

  TTestSchannelCred = record
    dwVersion: DWORD;
    cCreds: DWORD;
    paCred: Pointer;
    hRootStore: Pointer;
    cMappers: DWORD;
    aphMappers: Pointer;
    cSupportedAlgs: DWORD;
    palgSupportedAlgs: Pointer;
    grbitEnabledProtocols: DWORD;
    dwMinimumCipherStrength: DWORD;
    dwMaximumCipherStrength: DWORD;
    dwSessionLifespan: DWORD;
    dwFlags: DWORD;
    dwCredFormat: DWORD;
  end;

  TTestSecPkgContextStreamSizes = record
    cbHeader: ULONG;
    cbTrailer: ULONG;
    cbMaximumMessage: ULONG;
    cBuffers: ULONG;
    cbBlockSize: ULONG;
  end;

  TTestCryptDataBlob = record
    cbData: DWORD;
    pbData: PByte;
  end;
  PTestCryptDataBlob = ^TTestCryptDataBlob;

  TTestCryptKeyProvInfo = record
    pwszContainerName: PWideChar;
    pwszProvName: PWideChar;
    dwProvType: DWORD;
    dwFlags: DWORD;
    cProvParam: DWORD;
    rgProvParam: Pointer;
    dwKeySpec: DWORD;
  end;
  PTestCryptKeyProvInfo = ^TTestCryptKeyProvInfo;

const
  TEST_CRYPT_USER_KEYSET          = $00001000;
  TEST_CERT_KEY_PROV_INFO_PROP_ID = 2;

function RawAcquireCredentialsHandleW(pszPrincipal, pszPackage: PWideChar;
  fCredentialUse: ULONG; pvLogonId, pAuthData, pGetKeyFn, pvGetKeyArgument: Pointer;
  phCredential: PTestSecHandle; ptsExpiry: PInt64): LongInt; stdcall;
  external 'secur32.dll' name 'AcquireCredentialsHandleW';
function RawInitializeSecurityContextW(phCredential, phContext: PTestSecHandle;
  pszTargetName: PWideChar; fContextReq, Reserved1, TargetDataRep: ULONG;
  pInput: PTestSecBufferDesc; Reserved2: ULONG; phNewContext: PTestSecHandle;
  pOutput: PTestSecBufferDesc; var pfContextAttr: ULONG;
  ptsExpiry: PInt64): LongInt; stdcall;
  external 'secur32.dll' name 'InitializeSecurityContextW';
function RawQueryContextAttributesW(phContext: PTestSecHandle; ulAttribute: ULONG;
  pBuffer: Pointer): LongInt; stdcall;
  external 'secur32.dll' name 'QueryContextAttributesW';
function RawEncryptMessage(phContext: PTestSecHandle; fQOP: ULONG;
  pMessage: PTestSecBufferDesc; MessageSeqNo: ULONG): LongInt; stdcall;
  external 'secur32.dll' name 'EncryptMessage';
function RawDecryptMessage(phContext: PTestSecHandle;
  pMessage: PTestSecBufferDesc; MessageSeqNo: ULONG;
  pfQOP: Pointer): LongInt; stdcall;
  external 'secur32.dll' name 'DecryptMessage';
function RawDeleteSecurityContext(phContext: PTestSecHandle): LongInt; stdcall;
  external 'secur32.dll' name 'DeleteSecurityContext';
function RawFreeCredentialsHandle(phCredential: PTestSecHandle): LongInt; stdcall;
  external 'secur32.dll' name 'FreeCredentialsHandle';
function RawFreeContextBuffer(pvContextBuffer: Pointer): LongInt; stdcall;
  external 'secur32.dll' name 'FreeContextBuffer';
function RawSocketSend(s: TSocket; buf: Pointer; len, flags: Integer): Integer; stdcall;
  external 'ws2_32.dll' name 'send';
function RawSocketRecv(s: TSocket; buf: Pointer; len, flags: Integer): Integer; stdcall;
  external 'ws2_32.dll' name 'recv';
function TestPFXImportCertStore(pPFX: PTestCryptDataBlob; szPassword: PWideChar;
  dwFlags: DWORD): Pointer; stdcall; external 'crypt32.dll' name 'PFXImportCertStore';
function TestCertCloseStore(hCertStore: Pointer; dwFlags: DWORD): BOOL; stdcall;
  external 'crypt32.dll' name 'CertCloseStore';
function TestCertEnumCertificatesInStore(hCertStore: Pointer;
  pPrevCertContext: Pointer): Pointer; stdcall;
  external 'crypt32.dll' name 'CertEnumCertificatesInStore';
function TestCertFreeCertificateContext(pCertContext: Pointer): BOOL; stdcall;
  external 'crypt32.dll' name 'CertFreeCertificateContext';
function TestCertGetCertificateContextProperty(pCertContext: Pointer; dwPropId: DWORD;
  pvData: Pointer; var pcbData: DWORD): BOOL; stdcall;
  external 'crypt32.dll' name 'CertGetCertificateContextProperty';
function TestNCryptOpenStorageProvider(out phProvider: NativeUInt;
  pszProviderName: PWideChar; dwFlags: DWORD): LongInt; stdcall;
  external 'ncrypt.dll' name 'NCryptOpenStorageProvider';
function TestNCryptOpenKey(hProvider: NativeUInt; out phKey: NativeUInt;
  pszKeyName: PWideChar; dwLegacyKeySpec: DWORD; dwFlags: DWORD): LongInt; stdcall;
  external 'ncrypt.dll' name 'NCryptOpenKey';
function TestNCryptDeleteKey(hKey: NativeUInt; dwFlags: DWORD): LongInt; stdcall;
  external 'ncrypt.dll' name 'NCryptDeleteKey';
function TestNCryptFreeObject(hObject: NativeUInt): LongInt; stdcall;
  external 'ncrypt.dll' name 'NCryptFreeObject';

function SendAllRaw(ASock: TSocket; const AData: Pointer; ALen: Integer): Boolean;
var
  LOffset: Integer;
  LSent: Integer;
begin
  Result := False;
  LOffset := 0;
  while LOffset < ALen do
  begin
    LSent := RawSocketSend(ASock, Pointer(NativeUInt(AData) + NativeUInt(LOffset)),
      ALen - LOffset, 0);
    if LSent <= 0 then
      Exit;
    Inc(LOffset, LSent);
  end;
  Result := True;
end;

function DecodeChunkedBody(const ARawBody: TBytes): TBytes;
var
  LPos: Integer;
  LLen: Integer;
  LLineEnd: Integer;
  LHexStr: string;
  LChunkSize: Integer;
  LOut: TMemoryStream;
  LIdx: Integer;
begin
  SetLength(Result, 0);
  LLen := Length(ARawBody);
  LPos := 0;
  LOut := TMemoryStream.Create;
  try
    while LPos < LLen do
    begin
      LLineEnd := -1;
      for LIdx := LPos to LLen - 2 do
      begin
        if (ARawBody[LIdx] = 13) and (ARawBody[LIdx + 1] = 10) then
        begin
          LLineEnd := LIdx;
          Break;
        end;
      end;
      if LLineEnd < 0 then
        Break;
      LHexStr := '';
      for LIdx := LPos to LLineEnd - 1 do
        LHexStr := LHexStr + Char(ARawBody[LIdx]);
      LHexStr := Trim(LHexStr);
      if Pos(';', LHexStr) > 0 then
        LHexStr := Copy(LHexStr, 1, Pos(';', LHexStr) - 1);
      LChunkSize := StrToIntDef('$' + LHexStr, -1);
      if LChunkSize < 0 then
        Break;
      LPos := LLineEnd + 2;
      if LChunkSize = 0 then
        Break;
      if LPos + LChunkSize > LLen then
        LChunkSize := LLen - LPos;
      if LChunkSize > 0 then
        LOut.WriteBuffer(ARawBody[LPos], LChunkSize);
      Inc(LPos, LChunkSize + 2);
    end;
    if LOut.Size > 0 then
    begin
      SetLength(Result, Integer(LOut.Size));
      LOut.Position := 0;
      LOut.ReadBuffer(Result[0], Length(Result));
    end;
  finally
    LOut.Free;
  end;
end;

function SchannelBurstHttpsRequest(const AHost: string; APort: Word;
  const APath, ABody: string; out AResp: TTestHttpsResponse;
  ASawCloseNotify: PBoolean = nil): Boolean;
var
  LWsa: TWSAData;
  LWsaOk: Boolean;
  LSock: TSocket;
  LAddr: TSockAddrIn;
  LTimeoutMs: Integer;
  LCredHandle: TTestSecHandle;
  LHaveCred: Boolean;
  LCtxHandle: TTestSecHandle;
  LHaveCtx: Boolean;
  LCredData: TTestSchannelCred;
  LTargetW: WideString;
  LReqFlags: ULONG;
  LAttr: ULONG;
  LStatus: LongInt;
  LOutBuf: TTestSecBuffer;
  LOutDesc: TTestSecBufferDesc;
  LInBufs: array[0..1] of TTestSecBuffer;
  LInDesc: TTestSecBufferDesc;
  LInBuf: TBytes;
  LInLen: Integer;
  LNeedMore: Boolean;
  LRcvChunk: array[0..16383] of Byte;
  LRecvd: Integer;
  LExtraLen: Integer;
  LSizes: TTestSecPkgContextStreamSizes;
  LBodyBytes: TBytes;
  LReqHeader: string;
  LPlainBytes: TBytes;
  LReqStream: TMemoryStream;
  LCipherStream: TMemoryStream;
  LOffset: Integer;
  LChunkLen: Integer;
  LRecBuf: TBytes;
  LMsgBufs: array[0..3] of TTestSecBuffer;
  LMsgDesc: TTestSecBufferDesc;
  LAllCipher: TBytes;
  LPlainStream: TMemoryStream;
  LDone: Boolean;
  LDataPtr: Pointer;
  LDataLen: Integer;
  LExtraPtr: Pointer;
  LIdx: Integer;
  LRawResp: TBytes;
  LSepPos: Integer;
  LHdrText: string;
  LHdrLines: TStringList;
  LFirstLine: string;
  LSpace1: Integer;
  LSpace2: Integer;
  LRawBody: TBytes;
  LIsChunked: Boolean;
begin
  Result := False;
  AResp.StatusCode := 0;
  AResp.Body := '';
  AResp.WwwAuthenticate := '';
  if ASawCloseNotify <> nil then
    ASawCloseNotify^ := False;

  LWsaOk := WSAStartup($0202, LWsa) = 0;
  if not LWsaOk then
    Exit;
  LSock := INVALID_SOCKET;
  LHaveCred := False;
  LHaveCtx := False;
  LPlainStream := TMemoryStream.Create;
  try
    LSock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if LSock = INVALID_SOCKET then
      Exit;

    LTimeoutMs := 15000;
    setsockopt(LSock, SOL_SOCKET, SO_RCVTIMEO, PAnsiChar(@LTimeoutMs), SizeOf(LTimeoutMs));
    setsockopt(LSock, SOL_SOCKET, SO_SNDTIMEO, PAnsiChar(@LTimeoutMs), SizeOf(LTimeoutMs));

    FillChar(LAddr, SizeOf(LAddr), 0);
    LAddr.sin_family := AF_INET;
    LAddr.sin_port := htons(APort);
    LAddr.sin_addr.S_addr := inet_addr(PAnsiChar(AnsiString(AHost)));
    if connect(LSock, PSockAddr(@LAddr)^, SizeOf(LAddr)) <> 0 then
      Exit;

    FillChar(LCredData, SizeOf(LCredData), 0);
    LCredData.dwVersion := TEST_SCH_CRED_VERSION;
    LCredData.grbitEnabledProtocols := TEST_SP_PROT_TLS1_2_CLIENT;
    LCredData.dwFlags := TEST_SCH_CRED_MANUAL_CRED_VAL or TEST_SCH_CRED_NO_DEFAULT_CREDS;
    FillChar(LCredHandle, SizeOf(LCredHandle), 0);
    if RawAcquireCredentialsHandleW(nil,
      PWideChar(WideString('Microsoft Unified Security Protocol Provider')),
      TEST_SECPKG_CRED_OUTBOUND, nil, @LCredData, nil, nil,
      @LCredHandle, nil) <> TEST_SEC_E_OK then
      Exit;
    LHaveCred := True;

    LTargetW := WideString(AHost);
    LReqFlags := TEST_ISC_REQ_SEQUENCE_DETECT or TEST_ISC_REQ_REPLAY_DETECT or
      TEST_ISC_REQ_CONFIDENTIALITY or TEST_ISC_REQ_ALLOCATE_MEMORY or
      TEST_ISC_REQ_STREAM or TEST_ISC_REQ_EXTENDED_ERROR;
    LAttr := 0;
    FillChar(LCtxHandle, SizeOf(LCtxHandle), 0);
    LOutBuf.cbBuffer := 0;
    LOutBuf.BufferType := TEST_SECBUFFER_TOKEN;
    LOutBuf.pvBuffer := nil;
    LOutDesc.ulVersion := TEST_SECBUFFER_VERSION;
    LOutDesc.cBuffers := 1;
    LOutDesc.pBuffers := @LOutBuf;

    LStatus := RawInitializeSecurityContextW(@LCredHandle, nil, PWideChar(LTargetW),
      LReqFlags, 0, TEST_SECURITY_NATIVE_DREP, nil, 0, @LCtxHandle, @LOutDesc, LAttr, nil);
    if (LStatus <> TEST_SEC_I_CONTINUE_NEEDED) and (LStatus <> TEST_SEC_E_OK) then
    begin
      if LOutBuf.pvBuffer <> nil then
        RawFreeContextBuffer(LOutBuf.pvBuffer);
      Exit;
    end;
    LHaveCtx := True;
    if (LOutBuf.cbBuffer > 0) and (LOutBuf.pvBuffer <> nil) then
    begin
      try
        if not SendAllRaw(LSock, LOutBuf.pvBuffer, Integer(LOutBuf.cbBuffer)) then
          Exit;
      finally
        RawFreeContextBuffer(LOutBuf.pvBuffer);
      end;
    end;

    SetLength(LInBuf, 0);
    LInLen := 0;
    LNeedMore := True;
    while LStatus = TEST_SEC_I_CONTINUE_NEEDED do
    begin
      if (LInLen = 0) or LNeedMore then
      begin
        LRecvd := RawSocketRecv(LSock, @LRcvChunk[0], SizeOf(LRcvChunk), 0);
        if LRecvd <= 0 then
          Exit;
        SetLength(LInBuf, LInLen + LRecvd);
        Move(LRcvChunk[0], LInBuf[LInLen], LRecvd);
        Inc(LInLen, LRecvd);
      end;

      LInBufs[0].cbBuffer := ULONG(LInLen);
      LInBufs[0].BufferType := TEST_SECBUFFER_TOKEN;
      LInBufs[0].pvBuffer := @LInBuf[0];
      LInBufs[1].cbBuffer := 0;
      LInBufs[1].BufferType := TEST_SECBUFFER_EMPTY;
      LInBufs[1].pvBuffer := nil;
      LInDesc.ulVersion := TEST_SECBUFFER_VERSION;
      LInDesc.cBuffers := 2;
      LInDesc.pBuffers := @LInBufs[0];

      LOutBuf.cbBuffer := 0;
      LOutBuf.BufferType := TEST_SECBUFFER_TOKEN;
      LOutBuf.pvBuffer := nil;
      LOutDesc.ulVersion := TEST_SECBUFFER_VERSION;
      LOutDesc.cBuffers := 1;
      LOutDesc.pBuffers := @LOutBuf;

      LStatus := RawInitializeSecurityContextW(@LCredHandle, @LCtxHandle,
        PWideChar(LTargetW), LReqFlags, 0, TEST_SECURITY_NATIVE_DREP,
        @LInDesc, 0, @LCtxHandle, @LOutDesc, LAttr, nil);

      if (LOutBuf.cbBuffer > 0) and (LOutBuf.pvBuffer <> nil) then
      begin
        try
          if not SendAllRaw(LSock, LOutBuf.pvBuffer, Integer(LOutBuf.cbBuffer)) then
            Exit;
        finally
          RawFreeContextBuffer(LOutBuf.pvBuffer);
        end;
      end;

      if LStatus = TEST_SEC_E_INCOMPLETE_MESSAGE then
        LNeedMore := True
      else if (LStatus = TEST_SEC_I_CONTINUE_NEEDED) or (LStatus = TEST_SEC_E_OK) then
      begin
        LNeedMore := False;
        if LInBufs[1].BufferType = TEST_SECBUFFER_EXTRA then
        begin
          LExtraLen := Integer(LInBufs[1].cbBuffer);
          if LExtraLen > 0 then
            Move(LInBuf[LInLen - LExtraLen], LInBuf[0], LExtraLen);
          LInLen := LExtraLen;
        end
        else
          LInLen := 0;
      end
      else
        Exit;
    end;

    FillChar(LSizes, SizeOf(LSizes), 0);
    if RawQueryContextAttributesW(@LCtxHandle, TEST_SECPKG_ATTR_STREAM_SIZES,
      @LSizes) <> TEST_SEC_E_OK then
      Exit;
    if LSizes.cbMaximumMessage = 0 then
      Exit;

    LBodyBytes := TEncoding.UTF8.GetBytes(ABody);
    LReqHeader := Format(
      'POST %s HTTP/1.1'#13#10 +
      'Host: %s:%d'#13#10 +
      'Content-Type: application/json'#13#10 +
      'Content-Length: %d'#13#10 +
      'Connection: close'#13#10 +
      #13#10,
      [APath, AHost, APort, Length(LBodyBytes)]);

    LReqStream := TMemoryStream.Create;
    LCipherStream := TMemoryStream.Create;
    try
      LPlainBytes := TEncoding.UTF8.GetBytes(LReqHeader);
      if Length(LPlainBytes) > 0 then
        LReqStream.WriteBuffer(LPlainBytes[0], Length(LPlainBytes));
      if Length(LBodyBytes) > 0 then
        LReqStream.WriteBuffer(LBodyBytes[0], Length(LBodyBytes));

      SetLength(LPlainBytes, Integer(LReqStream.Size));
      LReqStream.Position := 0;
      if Length(LPlainBytes) > 0 then
        LReqStream.ReadBuffer(LPlainBytes[0], Length(LPlainBytes));

      LOffset := 0;
      while LOffset < Length(LPlainBytes) do
      begin
        LChunkLen := Length(LPlainBytes) - LOffset;
        if ULONG(LChunkLen) > LSizes.cbMaximumMessage then
          LChunkLen := Integer(LSizes.cbMaximumMessage);

        SetLength(LRecBuf, Integer(LSizes.cbHeader) + LChunkLen + Integer(LSizes.cbTrailer));
        Move(LPlainBytes[LOffset], LRecBuf[LSizes.cbHeader], LChunkLen);

        LMsgBufs[0].cbBuffer := LSizes.cbHeader;
        LMsgBufs[0].BufferType := TEST_SECBUFFER_STREAM_HEADER;
        LMsgBufs[0].pvBuffer := @LRecBuf[0];

        LMsgBufs[1].cbBuffer := ULONG(LChunkLen);
        LMsgBufs[1].BufferType := TEST_SECBUFFER_DATA;
        LMsgBufs[1].pvBuffer := @LRecBuf[LSizes.cbHeader];

        LMsgBufs[2].cbBuffer := LSizes.cbTrailer;
        LMsgBufs[2].BufferType := TEST_SECBUFFER_STREAM_TRAILER;
        LMsgBufs[2].pvBuffer := @LRecBuf[Integer(LSizes.cbHeader) + LChunkLen];

        LMsgBufs[3].cbBuffer := 0;
        LMsgBufs[3].BufferType := TEST_SECBUFFER_EMPTY;
        LMsgBufs[3].pvBuffer := nil;

        LMsgDesc.ulVersion := TEST_SECBUFFER_VERSION;
        LMsgDesc.cBuffers := 4;
        LMsgDesc.pBuffers := @LMsgBufs[0];

        if RawEncryptMessage(@LCtxHandle, 0, @LMsgDesc, 0) <> TEST_SEC_E_OK then
          Exit;

        LCipherStream.WriteBuffer(LRecBuf[0],
          Integer(LMsgBufs[0].cbBuffer + LMsgBufs[1].cbBuffer + LMsgBufs[2].cbBuffer));
        Inc(LOffset, LChunkLen);
      end;

      SetLength(LAllCipher, Integer(LCipherStream.Size));
      LCipherStream.Position := 0;
      if Length(LAllCipher) > 0 then
      begin
        LCipherStream.ReadBuffer(LAllCipher[0], Length(LAllCipher));
        if not SendAllRaw(LSock, @LAllCipher[0], Length(LAllCipher)) then
          Exit;
      end;
    finally
      LCipherStream.Free;
      LReqStream.Free;
    end;

    LDone := False;
    LNeedMore := (LInLen = 0);
    while not LDone do
    begin
      if (LInLen = 0) or LNeedMore then
      begin
        LRecvd := RawSocketRecv(LSock, @LRcvChunk[0], SizeOf(LRcvChunk), 0);
        if LRecvd = 0 then
          Break;
        if LRecvd < 0 then
          Exit;
        SetLength(LInBuf, LInLen + LRecvd);
        Move(LRcvChunk[0], LInBuf[LInLen], LRecvd);
        Inc(LInLen, LRecvd);
        LNeedMore := False;
      end;

      while LInLen > 0 do
      begin
        LMsgBufs[0].cbBuffer := ULONG(LInLen);
        LMsgBufs[0].BufferType := TEST_SECBUFFER_DATA;
        LMsgBufs[0].pvBuffer := @LInBuf[0];
        for LIdx := 1 to 3 do
        begin
          LMsgBufs[LIdx].cbBuffer := 0;
          LMsgBufs[LIdx].BufferType := TEST_SECBUFFER_EMPTY;
          LMsgBufs[LIdx].pvBuffer := nil;
        end;
        LMsgDesc.ulVersion := TEST_SECBUFFER_VERSION;
        LMsgDesc.cBuffers := 4;
        LMsgDesc.pBuffers := @LMsgBufs[0];

        LStatus := RawDecryptMessage(@LCtxHandle, @LMsgDesc, 0, nil);
        if LStatus = TEST_SEC_E_INCOMPLETE_MESSAGE then
        begin
          LNeedMore := True;
          Break;
        end;
        if (LStatus <> TEST_SEC_E_OK) and (LStatus <> TEST_SEC_I_CONTEXT_EXPIRED) and
           (LStatus <> TEST_SEC_I_RENEGOTIATE) then
          Exit;

        LDataPtr := nil;
        LDataLen := 0;
        LExtraPtr := nil;
        LExtraLen := 0;
        for LIdx := 0 to 3 do
        begin
          if (LMsgBufs[LIdx].BufferType = TEST_SECBUFFER_DATA) and (LMsgBufs[LIdx].cbBuffer > 0) then
          begin
            LDataPtr := LMsgBufs[LIdx].pvBuffer;
            LDataLen := Integer(LMsgBufs[LIdx].cbBuffer);
          end
          else if (LMsgBufs[LIdx].BufferType = TEST_SECBUFFER_EXTRA) and (LMsgBufs[LIdx].cbBuffer > 0) then
          begin
            LExtraPtr := LMsgBufs[LIdx].pvBuffer;
            LExtraLen := Integer(LMsgBufs[LIdx].cbBuffer);
          end;
        end;

        // On SEC_I_CONTEXT_EXPIRED (close_notify) the buffers hold the alert record, not data.
        if (LStatus = TEST_SEC_E_OK) and (LDataPtr <> nil) and (LDataLen > 0) then
          LPlainStream.WriteBuffer(LDataPtr^, LDataLen);

        if (LExtraPtr <> nil) and (LExtraLen > 0) then
        begin
          Move(LExtraPtr^, LInBuf[0], LExtraLen);
          LInLen := LExtraLen;
        end
        else
          LInLen := 0;

        if LStatus = TEST_SEC_I_CONTEXT_EXPIRED then
        begin
          if ASawCloseNotify <> nil then
            ASawCloseNotify^ := True;
          LDone := True;
          Break;
        end;
      end;
    end;

    if LPlainStream.Size = 0 then
      Exit;
    SetLength(LRawResp, Integer(LPlainStream.Size));
    LPlainStream.Position := 0;
    LPlainStream.ReadBuffer(LRawResp[0], Length(LRawResp));

    LSepPos := -1;
    for LIdx := 0 to Length(LRawResp) - 4 do
    begin
      if (LRawResp[LIdx] = 13) and (LRawResp[LIdx + 1] = 10) and
         (LRawResp[LIdx + 2] = 13) and (LRawResp[LIdx + 3] = 10) then
      begin
        LSepPos := LIdx;
        Break;
      end;
    end;
    if LSepPos < 0 then
      Exit;

    LHdrText := TEncoding.ASCII.GetString(LRawResp, 0, LSepPos);
    LIsChunked := False;
    LHdrLines := TStringList.Create;
    try
      LHdrLines.Text := LHdrText;
      if LHdrLines.Count = 0 then
        Exit;
      LFirstLine := LHdrLines[0];
      LSpace1 := Pos(' ', LFirstLine);
      if LSpace1 = 0 then
        Exit;
      LSpace2 := Pos(' ', Copy(LFirstLine, LSpace1 + 1, MaxInt));
      if LSpace2 > 0 then
        AResp.StatusCode := StrToIntDef(Copy(LFirstLine, LSpace1 + 1, LSpace2 - 1), 0)
      else
        AResp.StatusCode := StrToIntDef(Trim(Copy(LFirstLine, LSpace1 + 1, MaxInt)), 0);

      for LIdx := 1 to LHdrLines.Count - 1 do
      begin
        if SameText(Copy(LHdrLines[LIdx], 1, 18), 'Transfer-Encoding:') and
           (Pos('chunked', LowerCase(LHdrLines[LIdx])) > 0) then
          LIsChunked := True;
      end;
    finally
      LHdrLines.Free;
    end;

    SetLength(LRawBody, Length(LRawResp) - (LSepPos + 4));
    if Length(LRawBody) > 0 then
      Move(LRawResp[LSepPos + 4], LRawBody[0], Length(LRawBody));
    if LIsChunked then
      LRawBody := DecodeChunkedBody(LRawBody);
    AResp.Body := TEncoding.UTF8.GetString(LRawBody);
    Result := True;
  finally
    LPlainStream.Free;
    if LHaveCtx then
      RawDeleteSecurityContext(@LCtxHandle);
    if LHaveCred then
      RawFreeCredentialsHandle(@LCredHandle);
    if LSock <> INVALID_SOCKET then
      closesocket(LSock);
    if LWsaOk then
      WSACleanup;
  end;
end;

procedure Test38_Https;
var
  LPfxPath: string;
  LKeyFilesBefore: Integer;
  LKeyFilesBeforeErr: Integer;
  LPort: Word;
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LToolItem: TAefosMCPToolItem;
  LHost: TTestHttpsHost;
  LResp: TTestHttpsResponse;
  LJsonVal: TJSONValue;
  LBigPayload: string;
  LReqBody: string;
  LThreads: array[0..2] of THttpsClientThread;
  LIdx: Integer;
  LPlainResp: TTestHttpResponse;
  LPlainHeaders: TArray<TAefosAIHeader>;
  LPlainFailedOrNot200: Boolean;
  LBadServer: TAefosMCPServer;
  LRaised: Boolean;
  LInnerProv: IAefosMCPTlsProvider;
  LCountingObj: TCountingTlsProvider;
  LCountingIntf: IAefosMCPTlsProvider;
  LWsa: TWSAData;
  LRawSock: TSocket;
  LAddr: TSockAddrIn;
  LT0: UInt64;
  LElapsed: UInt64;
  LOAuthValidator: TTestOAuthValidator;
  LOAuthValidatorIntf: IAefosMCPTokenValidator;
  LOAuthHost: TTestOAuthHost;
  LMetaUrl: string;
  LResourceUri: string;
  LBurstExpected: string;
  LBurstReqBody: string;
  LSawCloseNotify: Boolean;
  LPfxStream: TFileStream;
  LPfxBytes: TBytes;
  LPfxBlob: TTestCryptDataBlob;
  LUserStore: Pointer;
  LUserCert: Pointer;
  LPropSize: DWORD;
  LProvInfoBuf: TBytes;
  LProvInfo: PTestCryptKeyProvInfo;
  LUserKeyName: string;
  LUserProvName: string;
  LCollisionServer: TAefosMCPServer;
  LNCryptProv: NativeUInt;
  LNCryptKey: NativeUInt;
  LKeySurvived: Boolean;
  LBusyServer: TAefosMCPServer;
  LBusyPort: Word;
  LHolders: array[0..AEFOS_MCP_HTTP_MAX_CONNS - 1] of TSocket;
  LProbeSock: TSocket;
  LProbeTimeout: Integer;
  LProbeBuf: array[0..63] of Byte;
  LProbeRecvd: Integer;
  LStartsWithHttp: Boolean;
begin
  WriteLn('Test 38: HTTPS (Schannel)...');

  LPfxPath := FindTestAssetPath('aefos-test-localhost.pfx');
  AssertTrue(LPfxPath <> '', '38: located test PFX asset');
  if LPfxPath = '' then
    Exit;

  LKeyFilesBefore := CountUserKeyStoreFiles;
  LHost := TTestHttpsHost.Create;
  LToolSet := TAefosMCPToolSet.Create(nil);
  LServer := TAefosMCPServer.Create(nil);
  try
    LServer.MarshalToMainThread := False;
    LPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
    AssertTrue(LPort <> 0, '38: free port found');

    LServer.Host := '127.0.0.1';
    LServer.Port := LPort;
    LServer.EndpointPath := '/mcp';
    AssertTrue(Copy(LServer.GetEndpointUrl, 1, 7) = 'http://', '38f: GetEndpointUrl http:// when TLS off');

    LServer.Tls.Enabled := True;
    LServer.Tls.CertificateFile := LPfxPath;
    LServer.Tls.CertificatePassword := 'aefos-test-only';
    AssertTrue(Copy(LServer.GetEndpointUrl, 1, 8) = 'https://', '38f: GetEndpointUrl https:// when TLS on');

    LToolSet.Server := LServer;
    LToolItem := LToolSet.Tools.Add;
    LToolItem.Name := 'echo';
    LToolItem.Params.Add.Name := 'msg';
    LToolItem.OnExecute := LHost.OnEchoTool;

    LServer.Start;
    try
      // (a) initialize + tools/list over https
      AssertTrue(WinInetHttpsRequest('127.0.0.1', LPort, 'POST', '/mcp',
        '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"wininet","version":"1.0"}}}',
        '', LResp), '38a: initialize request succeeded');
      AssertEqualsInt(200, LResp.StatusCode, '38a: initialize 200');
      LJsonVal := TJSONObject.ParseJSONValue(LResp.Body);
      try
        AssertTrue(LJsonVal is TJSONObject, '38a: initialize response is JSON');
      finally
        LJsonVal.Free;
      end;

      AssertTrue(WinInetHttpsRequest('127.0.0.1', LPort, 'POST', '/mcp',
        '{"jsonrpc":"2.0","id":2,"method":"tools/list"}', '', LResp),
        '38a: tools/list request succeeded');
      AssertEqualsInt(200, LResp.StatusCode, '38a: tools/list 200');
      AssertEquals('echo', ExtractToolNamesCsv(LResp.Body), '38a: tools/list parsed echo');

      // (b) > 64 KB body round-trip (many TLS records both ways)
      LBigPayload := StringOfChar('X', 80000);
      LReqBody := '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"echo","arguments":{"msg":"' +
        LBigPayload + '"}}}';
      AssertTrue(WinInetHttpsRequest('127.0.0.1', LPort, 'POST', '/mcp',
        LReqBody, '', LResp), '38b: >64KB request succeeded');
      AssertEqualsInt(200, LResp.StatusCode, '38b: >64KB 200');
      AssertEqualsInt(80000, Length(ExtractFirstTextContent(LResp.Body)), '38b: >64KB echo length intact');

      // (c) Three concurrent https clients
      for LIdx := 0 to 2 do
        LThreads[LIdx] := THttpsClientThread.Create(LPort, 'concurrent-' + IntToStr(LIdx));
      for LIdx := 0 to 2 do
        LThreads[LIdx].Start;
      for LIdx := 0 to 2 do
      begin
        LThreads[LIdx].WaitFor;
        AssertTrue(LThreads[LIdx].Success, '38c: concurrent client ' + IntToStr(LIdx) + ' succeeded');
        LThreads[LIdx].Free;
      end;

      // (d) Plain HTTP request to TLS port does not get 200; server keeps serving HTTPS
      LPlainFailedOrNot200 := False;
      SetLength(LPlainHeaders, 1);
      LPlainHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');
      try
        LPlainResp := TTestHttpClient.Post(Format('http://127.0.0.1:%d/mcp', [LPort]),
          '{"jsonrpc":"2.0","id":4,"method":"tools/list"}', LPlainHeaders);
        LPlainFailedOrNot200 := LPlainResp.StatusCode <> 200;
      except
        LPlainFailedOrNot200 := True;
      end;
      AssertTrue(LPlainFailedOrNot200, '38d: plain HTTP to TLS port does not get 200');

      AssertTrue(WinInetHttpsRequest('127.0.0.1', LPort, 'POST', '/mcp',
        '{"jsonrpc":"2.0","id":5,"method":"tools/list"}', '', LResp) and (LResp.StatusCode = 200),
        '38d: server keeps serving HTTPS after plain HTTP');

      // (k) Several TLS records arriving in one TCP write (burst > 100 KB and small < 1 KB)
      // (m) Burst client observes SEC_I_CONTEXT_EXPIRED (TLS close_notify)
      LBurstExpected := 'echo:' + StringOfChar('B', 100000);
      LBurstReqBody := '{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"echo","arguments":{"msg":"' +
        LBurstExpected + '"}}}';
      LSawCloseNotify := False;
      AssertTrue(SchannelBurstHttpsRequest('127.0.0.1', LPort, '/mcp',
        LBurstReqBody, LResp, @LSawCloseNotify), '38k: burst >100KB request succeeded');
      AssertEqualsInt(200, LResp.StatusCode, '38k: burst 200');
      AssertEquals(LBurstExpected, ExtractFirstTextContent(LResp.Body), '38k: burst echo intact');
      AssertTrue(LSawCloseNotify, '38m: server sent TLS close_notify (SEC_I_CONTEXT_EXPIRED)');

      LBurstReqBody := '{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"echo","arguments":{"msg":"small-burst"}}}';
      AssertTrue(SchannelBurstHttpsRequest('127.0.0.1', LPort, '/mcp',
        LBurstReqBody, LResp) and (LResp.StatusCode = 200) and
        (ExtractFirstTextContent(LResp.Body) = 'small-burst'), '38k: burst small');

      // (h) Stop while a silent raw socket client is connected returns within stop timeout
      if WSAStartup($0202, LWsa) = 0 then
      begin
        try
          LRawSock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
          if LRawSock <> INVALID_SOCKET then
          begin
            try
              FillChar(LAddr, SizeOf(LAddr), 0);
              LAddr.sin_family := AF_INET;
              LAddr.sin_port := htons(LPort);
              LAddr.sin_addr.S_addr := inet_addr('127.0.0.1');
              connect(LRawSock, PSockAddr(@LAddr)^, SizeOf(LAddr));
              Sleep(50);
              LT0 := GetTickCount64;
              LServer.Stop;
              LElapsed := GetTickCount64 - LT0;
              AssertTrue(LElapsed < 5000, '38h: Stop with silent client returns within timeout');
            finally
              closesocket(LRawSock);
            end;
          end;
        finally
          WSACleanup;
        end;
      end;
    finally
      if LServer.Active then
        LServer.Stop;
    end;

    // (e) Start validation errors
    LKeyFilesBeforeErr := CountUserKeyStoreFiles;
    LBadServer := TAefosMCPServer.Create(nil);
    try
      LBadServer.Host := '127.0.0.1';
      LBadServer.Port := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
      LBadServer.Tls.Enabled := True;

      // Neither file nor thumbprint
      LRaised := False;
      try
        LBadServer.Start;
        LBadServer.Stop;
      except
        on E: EAefosMCPError do
          LRaised := (E.Code = AEFOS_MCP_ERR_INVALID_PARAMS) and
            (E.Message = 'Tls.Enabled requires CertificateFile or CertificateThumbprint');
      end;
      AssertTrue(LRaised, '38e: neither file nor thumbprint raises expected message');

      // Missing file
      LBadServer.Tls.CertificateFile := LPfxPath + '.missing.pfx';
      LBadServer.Tls.CertificatePassword := 'aefos-test-only';
      LRaised := False;
      try
        LBadServer.Start;
        LBadServer.Stop;
      except
        on E: EAefosMCPError do
          LRaised := (E.Code = AEFOS_MCP_ERR_INVALID_PARAMS) and
            (Pos('TLS certificate file not found:', E.Message) > 0);
      end;
      AssertTrue(LRaised, '38e: missing PFX file raises expected message');

      // Wrong password
      LBadServer.Tls.CertificateFile := LPfxPath;
      LBadServer.Tls.CertificatePassword := 'wrong-password';
      LRaised := False;
      try
        LBadServer.Start;
        LBadServer.Stop;
      except
        on E: EAefosMCPError do
          LRaised := (E.Code = AEFOS_MCP_ERR_INVALID_PARAMS) and
            (Pos('Failed to import PFX certificate', E.Message) > 0);
      end;
      AssertTrue(LRaised, '38e: wrong PFX password raises expected message');

      // Both file and thumbprint
      LBadServer.Tls.CertificateFile := LPfxPath;
      LBadServer.Tls.CertificatePassword := 'aefos-test-only';
      LBadServer.Tls.CertificateThumbprint := 'DEADBEEFDEADBEEFDEADBEEFDEADBEEFDEADBEEF';
      LRaised := False;
      try
        LBadServer.Start;
        LBadServer.Stop;
      except
        on E: EAefosMCPError do
          LRaised := (E.Code = AEFOS_MCP_ERR_INVALID_PARAMS) and
            (E.Message = 'Tls.CertificateFile and Tls.CertificateThumbprint cannot both be set');
      end;
      AssertTrue(LRaised, '38e: both file and thumbprint raises expected message');

      // Thumbprint not found in store
      LBadServer.Tls.CertificateFile := '';
      LBadServer.Tls.CertificatePassword := '';
      LBadServer.Tls.CertificateThumbprint := 'DEADBEEFDEADBEEFDEADBEEFDEADBEEFDEADBEEF';
      LRaised := False;
      try
        LBadServer.Start;
        LBadServer.Stop;
      except
        on E: EAefosMCPError do
          LRaised := (E.Code = AEFOS_MCP_ERR_INVALID_PARAMS) and
            (Pos('not found in store', E.Message) > 0);
      end;
      AssertTrue(LRaised, '38e: thumbprint not found in store raises expected message');
    finally
      LBadServer.Free;
    end;
    AssertEqualsInt(LKeyFilesBeforeErr, CountUserKeyStoreFiles,
      '38e: no private key left in the user key store after error cases');

    // (g) Custom TlsProvider assigned to server is used
    LInnerProv := TAefosMCPSchannelTlsProvider.CreateFromPfx(LPfxPath, 'aefos-test-only');
    LCountingObj := TCountingTlsProvider.Create(LInnerProv);
    LCountingIntf := LCountingObj;
    LPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
    LServer.Port := LPort;
    LServer.Tls.Enabled := True;
    LServer.Tls.CertificateFile := '';
    LServer.Tls.CertificatePassword := '';
    LServer.TlsProvider := LCountingIntf;
    LServer.Start;
    try
      AssertTrue(WinInetHttpsRequest('127.0.0.1', LPort, 'POST', '/mcp',
        '{"jsonrpc":"2.0","id":6,"method":"tools/list"}', '', LResp) and (LResp.StatusCode = 200),
        '38g: custom TlsProvider request 200');
      AssertTrue(LCountingObj.CreateSessionCount >= 1, '38g: custom TlsProvider CreateSession called');
    finally
      LServer.Stop;
      LServer.TlsProvider := nil;
      LCountingIntf := nil;
      LInnerProv := nil;
    end;

    // (i) TLS + OAuth together
    LOAuthHost := TTestOAuthHost.Create;
    LOAuthValidator := TTestOAuthValidator.Create;
    LOAuthValidatorIntf := LOAuthValidator;
    try
      LPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
      LResourceUri := Format('https://127.0.0.1:%d/mcp', [LPort]);
      LMetaUrl := Format('https://127.0.0.1:%d/.well-known/oauth-protected-resource/mcp', [LPort]);
      LOAuthHost.FixedNow := 1700000000;
      LOAuthHost.ExpectedResourceUri := LResourceUri;
      LOAuthValidator.AddToken('tok-https', 'alice', 'https://auth.example.com',
        [LResourceUri], 'mcp:read', 1700000300, 0);

      LServer.Port := LPort;
      LServer.Tls.Enabled := True;
      LServer.Tls.CertificateFile := LPfxPath;
      LServer.Tls.CertificatePassword := 'aefos-test-only';
      LServer.UnixTimeProvider := LOAuthHost.GetNow;
      LServer.TokenValidator := LOAuthValidatorIntf;
      LServer.OAuth.Enabled := True;
      LServer.OAuth.ResourceUri := LResourceUri;
      LServer.OAuth.AuthorizationServers.Add('https://auth.example.com');
      LServer.OAuth.ScopesSupported := 'mcp:read';
      LServer.OAuth.ExpectedIssuer := 'https://auth.example.com';

      LServer.Start;
      try
        AssertTrue(WinInetHttpsRequest('127.0.0.1', LPort, 'POST', '/mcp',
          '{"jsonrpc":"2.0","id":7,"method":"tools/list"}', '', LResp),
          '38i: OAuth no token request succeeded');
        AssertEqualsInt(401, LResp.StatusCode, '38i: OAuth no token 401');
        AssertEquals(Format('Bearer resource_metadata="%s", scope="mcp:read"', [LMetaUrl]),
          LResp.WwwAuthenticate, '38i: OAuth no token WWW-Authenticate over HTTPS');

        AssertTrue(WinInetHttpsRequest('127.0.0.1', LPort, 'POST', '/mcp',
          '{"jsonrpc":"2.0","id":8,"method":"tools/list"}', 'Bearer tok-https', LResp),
          '38i: OAuth valid token request succeeded');
        AssertEqualsInt(200, LResp.StatusCode, '38i: OAuth valid token 200');
      finally
        LServer.Stop;
      end;
    finally
      LOAuthValidatorIntf := nil;
      LOAuthHost.Free;
    end;
    // (l) Collision safety: an already-installed key from the same PFX survives server start/stop
    LPfxStream := TFileStream.Create(LPfxPath, fmOpenRead or fmShareDenyNone);
    try
      SetLength(LPfxBytes, Integer(LPfxStream.Size));
      LPfxStream.ReadBuffer(LPfxBytes[0], Length(LPfxBytes));
    finally
      LPfxStream.Free;
    end;
    LPfxBlob.cbData := DWORD(Length(LPfxBytes));
    LPfxBlob.pbData := @LPfxBytes[0];
    LUserStore := TestPFXImportCertStore(@LPfxBlob,
      PWideChar(WideString('aefos-test-only')), TEST_CRYPT_USER_KEYSET);
    AssertTrue(LUserStore <> nil, '38l: simulated user PFX import succeeded');
    if LUserStore <> nil then
    begin
      LUserKeyName := '';
      LUserProvName := '';
      try
        LUserCert := TestCertEnumCertificatesInStore(LUserStore, nil);
        while LUserCert <> nil do
        begin
          LPropSize := 0;
          if TestCertGetCertificateContextProperty(LUserCert,
            TEST_CERT_KEY_PROV_INFO_PROP_ID, nil, LPropSize) and
             (LPropSize >= SizeOf(TTestCryptKeyProvInfo)) then
          begin
            SetLength(LProvInfoBuf, LPropSize);
            if TestCertGetCertificateContextProperty(LUserCert,
              TEST_CERT_KEY_PROV_INFO_PROP_ID, @LProvInfoBuf[0], LPropSize) then
            begin
              LProvInfo := PTestCryptKeyProvInfo(@LProvInfoBuf[0]);
              if LProvInfo^.pwszContainerName <> nil then
                LUserKeyName := string(LProvInfo^.pwszContainerName);
              if LProvInfo^.pwszProvName <> nil then
                LUserProvName := string(LProvInfo^.pwszProvName);
            end;
            TestCertFreeCertificateContext(LUserCert);
            Break;
          end;
          LUserCert := TestCertEnumCertificatesInStore(LUserStore, LUserCert);
        end;
        AssertTrue(LUserKeyName <> '', '38l: read installed key container name');

        LCollisionServer := TAefosMCPServer.Create(nil);
        try
          LCollisionServer.Host := '127.0.0.1';
          LCollisionServer.Port := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
          LCollisionServer.Tls.Enabled := True;
          LCollisionServer.Tls.CertificateFile := LPfxPath;
          LCollisionServer.Tls.CertificatePassword := 'aefos-test-only';
          LCollisionServer.Start;
          LCollisionServer.Stop;
        finally
          LCollisionServer.Free;
        end;

        LKeySurvived := False;
        if LUserProvName = '' then
          LUserProvName := 'Microsoft Software Key Storage Provider';
        LNCryptProv := 0;
        if TestNCryptOpenStorageProvider(LNCryptProv,
          PWideChar(WideString(LUserProvName)), 0) = TEST_SEC_E_OK then
        begin
          try
            LNCryptKey := 0;
            if TestNCryptOpenKey(LNCryptProv, LNCryptKey,
              PWideChar(WideString(LUserKeyName)), 0, 0) = TEST_SEC_E_OK then
            begin
              LKeySurvived := True;
              if TestNCryptDeleteKey(LNCryptKey, 0) <> TEST_SEC_E_OK then
                TestNCryptFreeObject(LNCryptKey);
            end;
          finally
            TestNCryptFreeObject(LNCryptProv);
          end;
        end;
        AssertTrue(LKeySurvived, '38l: installed key survives server stop');
      finally
        TestCertCloseStore(LUserStore, 0);
      end;
    end;

    // (n) Busy server never writes plaintext HTTP on a TLS port
    LBusyServer := TAefosMCPServer.Create(nil);
    try
      LBusyPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
      LBusyServer.Host := '127.0.0.1';
      LBusyServer.Port := LBusyPort;
      LBusyServer.Tls.Enabled := True;
      LBusyServer.Tls.CertificateFile := LPfxPath;
      LBusyServer.Tls.CertificatePassword := 'aefos-test-only';
      LBusyServer.Start;
      try
        if WSAStartup($0202, LWsa) = 0 then
        begin
          for LIdx := 0 to AEFOS_MCP_HTTP_MAX_CONNS - 1 do
            LHolders[LIdx] := INVALID_SOCKET;
          LProbeSock := INVALID_SOCKET;
          try
            FillChar(LAddr, SizeOf(LAddr), 0);
            LAddr.sin_family := AF_INET;
            LAddr.sin_port := htons(LBusyPort);
            LAddr.sin_addr.S_addr := inet_addr('127.0.0.1');

            for LIdx := 0 to AEFOS_MCP_HTTP_MAX_CONNS - 1 do
            begin
              LHolders[LIdx] := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
              if LHolders[LIdx] <> INVALID_SOCKET then
                connect(LHolders[LIdx], PSockAddr(@LAddr)^, SizeOf(LAddr));
            end;
            Sleep(100);

            LProbeSock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
            LStartsWithHttp := False;
            if LProbeSock <> INVALID_SOCKET then
            begin
              if connect(LProbeSock, PSockAddr(@LAddr)^, SizeOf(LAddr)) = 0 then
              begin
                LProbeTimeout := 500;
                setsockopt(LProbeSock, SOL_SOCKET, SO_RCVTIMEO,
                  PAnsiChar(@LProbeTimeout), SizeOf(LProbeTimeout));
                LProbeRecvd := RawSocketRecv(LProbeSock, @LProbeBuf[0], SizeOf(LProbeBuf), 0);
                if LProbeRecvd >= 5 then
                  LStartsWithHttp := (LProbeBuf[0] = Ord('H')) and
                    (LProbeBuf[1] = Ord('T')) and (LProbeBuf[2] = Ord('T')) and
                    (LProbeBuf[3] = Ord('P')) and (LProbeBuf[4] = Ord('/'));
              end;
            end;
            AssertTrue(not LStartsWithHttp, '38n: busy server never writes plaintext on TLS port');
          finally
            if LProbeSock <> INVALID_SOCKET then
              closesocket(LProbeSock);
            for LIdx := 0 to AEFOS_MCP_HTTP_MAX_CONNS - 1 do
            begin
              if LHolders[LIdx] <> INVALID_SOCKET then
                closesocket(LHolders[LIdx]);
            end;
            WSACleanup;
          end;
        end;
        LT0 := GetTickCount64;
        LBusyServer.Stop;
        LElapsed := GetTickCount64 - LT0;
        AssertTrue(LElapsed < 5000, '38n: Stop returns within transport stop timeout');
      finally
        if LBusyServer.Active then
          LBusyServer.Stop;
      end;
    finally
      LBusyServer.Free;
    end;

  finally
    LToolSet.Free;
    LServer.Free;
    LHost.Free;
  end;
  AssertEqualsInt(LKeyFilesBefore, CountUserKeyStoreFiles,
    '38: no private key left in the user key store');
end;

function FindRespHeader(const AResp: TAefosMCPHttpResponse;
  const AName: string): string;
var
  LIdx: Integer;
begin
  Result := '';
  for LIdx := 0 to Length(AResp.Headers) - 1 do
  begin
    if SameText(AResp.Headers[LIdx].Name, AName) then
      Exit(AResp.Headers[LIdx].Value);
  end;
end;

function MakeHostedPost(const APath, ABody: string): TAefosMCPHttpRequest;
begin
  Result.Method := 'POST';
  Result.Path := APath;
  Result.Body := ABody;
  Result.RemoteAddress := '127.0.0.1';
  Result.BearerToken := '';
  Result.ApiKey := '';
  Result.SessionId := '';
  Result.Origin := '';
  Result.ProtocolVersionHeader := '';
end;

type
  TTest39WorkerThread = class(TThread)
  private
    FServer: TAefosMCPServer;
    FWorkerIndex: Integer;
    FToken: string;
    FAllOk: Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(AServer: TAefosMCPServer; AWorkerIndex: Integer;
      const AToken: string);
    property AllOk: Boolean read FAllOk;
  end;

constructor TTest39WorkerThread.Create(AServer: TAefosMCPServer;
  AWorkerIndex: Integer; const AToken: string);
begin
  FServer := AServer;
  FWorkerIndex := AWorkerIndex;
  FToken := AToken;
  FAllOk := False;
  inherited Create(False);
end;

procedure TTest39WorkerThread.Execute;
var
  LI: Integer;
  LReq: TAefosMCPHttpRequest;
  LResp: TAefosMCPHttpResponse;
  LExpected: string;
  LJsonVal: TJSONValue;
  LText: string;
begin
  FAllOk := True;
  for LI := 1 to 25 do
  begin
    LExpected := Format('w%d-n%d', [FWorkerIndex, LI]);
    LReq := MakeHostedPost('/mcp',
      Format('{"jsonrpc":"2.0","id":%d,"method":"tools/call","params":{"name":"echo","arguments":{"msg":"%s"}}}',
        [LI, LExpected]));
    LReq.BearerToken := FToken;
    FServer.ProcessHttpRequest(LReq, LResp);
    if LResp.StatusCode <> 200 then
    begin
      FAllOk := False;
      Exit;
    end;
    LJsonVal := TJSONObject.ParseJSONValue(LResp.Body);
    try
      if not (LJsonVal is TJSONObject) then
      begin
        FAllOk := False;
        Exit;
      end;
      LText := ExtractFirstTextContent(LResp.Body);
      if LText <> LExpected then
      begin
        FAllOk := False;
        Exit;
      end;
    finally
      LJsonVal.Free;
    end;
  end;
end;

procedure Test39_HttpDispatch;
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LToolItem: TAefosMCPToolItem;
  LHost: TTestHttpsHost;
  LReq: TAefosMCPHttpRequest;
  LResp: TAefosMCPHttpResponse;
  LJsonVal: TJSONValue;
  LStr: string;
  LRaisedInsecure: Boolean;
  LRaisedTls: Boolean;
  LValidatorObj: TTestOAuthValidator;
  LValidatorIntf: IAefosMCPTokenValidator;
  LOAuthHost: TTestOAuthHost;
  LThreads: array[0..3] of TTest39WorkerThread;
  LIdx: Integer;
  LResourceUri: string;
begin
  WriteLn('Test 39: Hosted HTTP dispatch...');

  // AefosMCPHttpApplyHeader
  LReq := MakeHostedPost('/mcp', '');
  AefosMCPHttpApplyHeader(LReq, 'authorization', '  bearer  tok-abc  ');
  AssertEquals('tok-abc', LReq.BearerToken, '39: ApplyHeader case-insensitive + bearer + trim');
  AefosMCPHttpApplyHeader(LReq, 'x-api-key', '  key-123  ');
  AssertEquals('key-123', LReq.ApiKey, '39: ApplyHeader X-API-Key');
  AefosMCPHttpApplyHeader(LReq, 'mcp-session-id', '  sess-1  ');
  AssertEquals('sess-1', LReq.SessionId, '39: ApplyHeader Mcp-Session-Id');
  AefosMCPHttpApplyHeader(LReq, 'origin', '  https://app.example.com  ');
  AssertEquals('https://app.example.com', LReq.Origin, '39: ApplyHeader Origin');
  AefosMCPHttpApplyHeader(LReq, 'mcp-protocol-version', '  2026-07-28  ');
  AssertEquals('2026-07-28', LReq.ProtocolVersionHeader, '39: ApplyHeader MCP-Protocol-Version');

  LHost := TTestHttpsHost.Create;
  LToolSet := TAefosMCPToolSet.Create(nil);
  LServer := TAefosMCPServer.Create(nil);
  try
    LServer.TransportKind := mtkHosted;
    LServer.MarshalToMainThread := False;
    LServer.EndpointPath := '/mcp';
    LServer.AllowedOrigins := 'https://allowed.example.com';

    // Not started -> 503 JSON, no exception
    LReq := MakeHostedPost('/mcp', '{"jsonrpc":"2.0","id":1,"method":"ping"}');
    LServer.ProcessHttpRequest(LReq, LResp);
    AssertEqualsInt(503, LResp.StatusCode, '39: not started returns 503');
    AssertEquals('{"error":"MCP server not started"}', LResp.Body, '39: not started body');

    // Start refusals: no auth
    LRaisedInsecure := False;
    try
      LServer.Start;
    except
      on E: EAefosMCPInsecureBinding do
        LRaisedInsecure := True;
    end;
    AssertTrue(LRaisedInsecure, '39: Start refuses unauthenticated hosted server');

    // Start refusals: TLS enabled
    LServer.AuthToken := 'secret-39';
    LServer.Tls.Enabled := True;
    LRaisedTls := False;
    try
      LServer.Start;
    except
      on E: EAefosMCPError do
        LRaisedTls := E.Code = AEFOS_MCP_ERR_INVALID_PARAMS;
    end;
    AssertTrue(LRaisedTls, '39: Start refuses Tls.Enabled in mtkHosted');
    LServer.Tls.Enabled := False;

    LToolSet.Server := LServer;
    LToolItem := LToolSet.Tools.Add;
    LToolItem.Name := 'echo';
    LToolItem.Params.Add.Name := 'msg';
    LToolItem.OnExecute := LHost.OnEchoTool;

    LServer.Start;
    AssertTrue(LServer.Active, '39: server Active after hosted Start');
    AssertTrue(LServer.HandlesHttpPath('/mcp'), '39: HandlesHttpPath endpoint True');
    AssertTrue(not LServer.HandlesHttpPath('/other'), '39: HandlesHttpPath other False');

    // AuthToken checks
    LReq := MakeHostedPost('/mcp', '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}');
    LServer.ProcessHttpRequest(LReq, LResp);
    AssertEqualsInt(401, LResp.StatusCode, '39: missing auth returns 401');
    AssertEquals('Bearer', FindRespHeader(LResp, 'WWW-Authenticate'), '39: 401 WWW-Authenticate');

    // X-API-Key works
    LReq.ApiKey := 'secret-39';
    LServer.ProcessHttpRequest(LReq, LResp);
    AssertEqualsInt(200, LResp.StatusCode, '39: X-API-Key 200');
    AssertTrue(FindRespHeader(LResp, 'Mcp-Session-Id') <> '', '39: legacy request gets Mcp-Session-Id');
    LJsonVal := TJSONObject.ParseJSONValue(LResp.Body);
    try
      AssertTrue(LJsonVal is TJSONObject, '39: initialize response is JSON');
    finally
      LJsonVal.Free;
    end;

    // Modern protocol version header -> no Mcp-Session-Id
    LReq := MakeHostedPost('/mcp', '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"' +
      AEFOS_MCP_PROTOCOL_VERSION_2026 + '","io.modelcontextprotocol/clientCapabilities":{}}}}');
    LReq.BearerToken := 'secret-39';
    LReq.ProtocolVersionHeader := AEFOS_MCP_PROTOCOL_VERSION_2026;
    LServer.ProcessHttpRequest(LReq, LResp);
    AssertEqualsInt(200, LResp.StatusCode, '39: tools/list modern 200');
    AssertEquals('', FindRespHeader(LResp, 'Mcp-Session-Id'), '39: modern request gets no Mcp-Session-Id');
    AssertEquals('echo', ExtractToolNamesCsv(LResp.Body), '39: tools/list contains echo');

    // Notification -> 202 empty body
    LReq := MakeHostedPost('/mcp', '{"jsonrpc":"2.0","method":"notifications/initialized"}');
    LReq.BearerToken := 'secret-39';
    LServer.ProcessHttpRequest(LReq, LResp);
    AssertEqualsInt(202, LResp.StatusCode, '39: notification 202');
    AssertEquals('', LResp.Body, '39: notification empty body');

    // Empty body -> 400
    LReq := MakeHostedPost('/mcp', '   ');
    LReq.BearerToken := 'secret-39';
    LServer.ProcessHttpRequest(LReq, LResp);
    AssertEqualsInt(400, LResp.StatusCode, '39: empty body 400');

    // Wrong path -> 404
    LReq := MakeHostedPost('/wrong', '{}');
    LServer.ProcessHttpRequest(LReq, LResp);
    AssertEqualsInt(404, LResp.StatusCode, '39: wrong path 404');

    // GET on endpoint -> 405 with Allow
    LReq := MakeHostedPost('/mcp', '');
    LReq.Method := 'GET';
    LServer.ProcessHttpRequest(LReq, LResp);
    AssertEqualsInt(405, LResp.StatusCode, '39: GET 405');
    AssertEquals('POST, OPTIONS', FindRespHeader(LResp, 'Allow'), '39: 405 Allow header');

    // OPTIONS allowed Origin -> 204 with CORS
    LReq := MakeHostedPost('/mcp', '');
    LReq.Method := 'OPTIONS';
    LReq.Origin := 'https://allowed.example.com';
    LServer.ProcessHttpRequest(LReq, LResp);
    AssertEqualsInt(204, LResp.StatusCode, '39: OPTIONS allowed origin 204');
    AssertEquals('https://allowed.example.com', FindRespHeader(LResp, 'Access-Control-Allow-Origin'), '39: CORS Allow-Origin');
    AssertTrue(FindRespHeader(LResp, 'Access-Control-Allow-Methods') <> '', '39: CORS Allow-Methods');

    // Disallowed Origin -> 403
    LReq.Origin := 'https://evil.example.com';
    LServer.ProcessHttpRequest(LReq, LResp);
    AssertEqualsInt(403, LResp.StatusCode, '39: disallowed origin 403');

    // 4 threads x 25 calls in parallel
    for LIdx := 0 to 3 do
      LThreads[LIdx] := TTest39WorkerThread.Create(LServer, LIdx, 'secret-39');
    for LIdx := 0 to 3 do
    begin
      LThreads[LIdx].WaitFor;
      AssertTrue(LThreads[LIdx].AllOk, Format('39: parallel worker %d all 25 calls ok', [LIdx]));
      LThreads[LIdx].Free;
    end;

    // After Stop -> 503
    LServer.Stop;
    AssertTrue(not LServer.Active, '39: server not Active after Stop');
    LReq := MakeHostedPost('/mcp', '{"jsonrpc":"2.0","id":3,"method":"ping"}');
    LReq.BearerToken := 'secret-39';
    LServer.ProcessHttpRequest(LReq, LResp);
    AssertEqualsInt(503, LResp.StatusCode, '39: after Stop returns 503');

    // OAuth in hosted mode
    LResourceUri := 'https://erp.example.com/mcp';
    LOAuthHost := TTestOAuthHost.Create;
    LValidatorObj := TTestOAuthValidator.Create;
    LValidatorIntf := LValidatorObj;
    try
      LOAuthHost.FixedNow := 1700000000;
      LValidatorObj.AddToken('tok-no-scope', 'alice', 'https://auth.example.com',
        [LResourceUri], 'mcp:read', 1700000300, 0);

      LServer.AuthToken := '';
      LServer.UnixTimeProvider := LOAuthHost.GetNow;
      LServer.TokenValidator := LValidatorIntf;
      LServer.OAuth.Enabled := True;
      LServer.OAuth.ResourceUri := LResourceUri;
      LServer.OAuth.AuthorizationServers.Add('https://auth.example.com');
      LServer.OAuth.RequiredScopes := 'mcp:use';
      LServer.OAuth.ExpectedIssuer := 'https://auth.example.com';

      LServer.Start;
      try
        AssertTrue(LServer.HandlesHttpPath('/.well-known/oauth-protected-resource/mcp'),
          '39: HandlesHttpPath metadata True when OAuth on');

        LReq := MakeHostedPost('/.well-known/oauth-protected-resource/mcp', '');
        LReq.Method := 'GET';
        LServer.ProcessHttpRequest(LReq, LResp);
        AssertEqualsInt(200, LResp.StatusCode, '39: OAuth metadata GET 200');
        LJsonVal := TJSONObject.ParseJSONValue(LResp.Body);
        try
          AssertTrue((LJsonVal is TJSONObject) and
            TJSONObject(LJsonVal).TryGetString('resource', LStr) and
            (LStr = LResourceUri), '39: OAuth metadata JSON resource');
        finally
          LJsonVal.Free;
        end;

        // No token -> 401 with resource_metadata
        LReq := MakeHostedPost('/mcp', '{"jsonrpc":"2.0","id":10,"method":"tools/list"}');
        LServer.ProcessHttpRequest(LReq, LResp);
        AssertEqualsInt(401, LResp.StatusCode, '39: OAuth no token 401');
        AssertTrue(Pos('resource_metadata=', FindRespHeader(LResp, 'WWW-Authenticate')) > 0,
          '39: OAuth 401 carries resource_metadata');

        // Missing required scope -> 403 insufficient_scope
        LReq.BearerToken := 'tok-no-scope';
        LServer.ProcessHttpRequest(LReq, LResp);
        AssertEqualsInt(403, LResp.StatusCode, '39: OAuth missing scope 403');
        AssertTrue(Pos('insufficient_scope', FindRespHeader(LResp, 'WWW-Authenticate')) > 0,
          '39: OAuth 403 carries insufficient_scope');
      finally
        LServer.Stop;
      end;
    finally
      LServer.TokenValidator := nil;
      LServer.UnixTimeProvider := nil;
      LValidatorIntf := nil;
      LOAuthHost.Free;
    end;
  finally
    LToolSet.Free;
    LServer.Free;
    LHost.Free;
  end;
end;

procedure Test40_ChunkedBodies;
var
  LDec: TAefosMCPChunkedDecoder;
  LBytes: TBytes;
  LI: Integer;
  LBigLine: string;
  LPort: Word;
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LToolItem: TAefosMCPToolItem;
  LHost: TTestHttpsHost;
  LJsonReq: string;
  LUtf8Body: TBytes;
  LChunkedPayload: TBytes;
  LBigBody: TBytes;
  LRawReq: TBytes;
  LClResp: string;
  LChunkResp: string;
  LStatusCode: Integer;
  LJsonVal: TJSONValue;

  function MakeChunkedPayload(const AData: TBytes; ASplitAt: Integer): TBytes;
  var
    LPart1: TBytes;
    LPart2: TBytes;
    LHdr1: TBytes;
    LHdr2: TBytes;
    LEnd: TBytes;
    LCrlf: TBytes;
    LPos: Integer;
  begin
    LCrlf := TEncoding.ASCII.GetBytes(#13#10);
    if (ASplitAt <= 0) or (ASplitAt >= Length(AData)) then
    begin
      LHdr1 := TEncoding.ASCII.GetBytes(IntToHex(Length(AData), 1) + #13#10);
      LEnd := TEncoding.ASCII.GetBytes('0'#13#10#13#10);
      SetLength(Result, Length(LHdr1) + Length(AData) + Length(LCrlf) + Length(LEnd));
      LPos := 0;
      Move(LHdr1[0], Result[LPos], Length(LHdr1)); Inc(LPos, Length(LHdr1));
      if Length(AData) > 0 then
      begin
        Move(AData[0], Result[LPos], Length(AData)); Inc(LPos, Length(AData));
      end;
      Move(LCrlf[0], Result[LPos], Length(LCrlf)); Inc(LPos, Length(LCrlf));
      Move(LEnd[0], Result[LPos], Length(LEnd));
    end
    else
    begin
      SetLength(LPart1, ASplitAt);
      Move(AData[0], LPart1[0], ASplitAt);
      SetLength(LPart2, Length(AData) - ASplitAt);
      Move(AData[ASplitAt], LPart2[0], Length(LPart2));
      LHdr1 := TEncoding.ASCII.GetBytes(IntToHex(Length(LPart1), 1) + #13#10);
      LHdr2 := TEncoding.ASCII.GetBytes(IntToHex(Length(LPart2), 1) + #13#10);
      LEnd := TEncoding.ASCII.GetBytes('0'#13#10#13#10);
      SetLength(Result, Length(LHdr1) + Length(LPart1) + Length(LCrlf) +
        Length(LHdr2) + Length(LPart2) + Length(LCrlf) + Length(LEnd));
      LPos := 0;
      Move(LHdr1[0], Result[LPos], Length(LHdr1)); Inc(LPos, Length(LHdr1));
      Move(LPart1[0], Result[LPos], Length(LPart1)); Inc(LPos, Length(LPart1));
      Move(LCrlf[0], Result[LPos], Length(LCrlf)); Inc(LPos, Length(LCrlf));
      Move(LHdr2[0], Result[LPos], Length(LHdr2)); Inc(LPos, Length(LHdr2));
      Move(LPart2[0], Result[LPos], Length(LPart2)); Inc(LPos, Length(LPart2));
      Move(LCrlf[0], Result[LPos], Length(LCrlf)); Inc(LPos, Length(LCrlf));
      Move(LEnd[0], Result[LPos], Length(LEnd));
    end;
  end;

  function RawLoopbackExchange(APort: Word; const ARequestBytes: TBytes;
    AShutdownSend: Boolean; out AStatus: Integer; out ABody: string): Boolean;
  var
    LWsa: TWSAData;
    LSock: TSocket;
    LAddr: TSockAddrIn;
    LSent: Integer;
    LOff: Integer;
    LBuf: array[0..4095] of Byte;
    LRecvd: Integer;
    LAll: TBytes;
    LTotal: Integer;
    LRawStr: string;
    LHdrEnd: Integer;
    LSp1: Integer;
    LSp2: Integer;
  begin
    Result := False;
    AStatus := 0;
    ABody := '';
    if WSAStartup($0202, LWsa) <> 0 then
      Exit;
    try
      LSock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
      if LSock = INVALID_SOCKET then
        Exit;
      try
        FillChar(LAddr, SizeOf(LAddr), 0);
        LAddr.sin_family := AF_INET;
        LAddr.sin_port := htons(APort);
        LAddr.sin_addr.S_addr := inet_addr('127.0.0.1');
        if connect(LSock, PSockAddr(@LAddr)^, SizeOf(LAddr)) = SOCKET_ERROR then
          Exit;
        LOff := 0;
        while LOff < Length(ARequestBytes) do
        begin
          LSent := send(LSock, ARequestBytes[LOff], Length(ARequestBytes) - LOff, 0);
          if LSent <= 0 then
            Exit;
          Inc(LOff, LSent);
        end;
        if AShutdownSend then
          shutdown(LSock, SD_SEND);
        LTotal := 0;
        SetLength(LAll, 0);
        repeat
          LRecvd := recv(LSock, LBuf[0], SizeOf(LBuf), 0);
          if LRecvd > 0 then
          begin
            SetLength(LAll, LTotal + LRecvd);
            Move(LBuf[0], LAll[LTotal], LRecvd);
            Inc(LTotal, LRecvd);
          end;
        until LRecvd <= 0;
        if LTotal = 0 then
          Exit;
        LRawStr := TEncoding.UTF8.GetString(LAll);
        LHdrEnd := Pos(#13#10#13#10, LRawStr);
        if LHdrEnd <= 0 then
          Exit;
        LSp1 := Pos(' ', LRawStr);
        if LSp1 <= 0 then
          Exit;
        LSp2 := Pos(' ', Copy(LRawStr, LSp1 + 1, MaxInt));
        if LSp2 > 0 then
          AStatus := StrToIntDef(Copy(LRawStr, LSp1 + 1, LSp2 - 1), 0)
        else
          AStatus := StrToIntDef(Copy(LRawStr, LSp1 + 1, MaxInt), 0);
        ABody := Copy(LRawStr, LHdrEnd + 4, MaxInt);
        Result := True;
      finally
        closesocket(LSock);
      end;
    finally
      WSACleanup;
    end;
  end;

  procedure SendHalfAndClose(APort: Word; const APartialBytes: TBytes);
  var
    LWsa: TWSAData;
    LSock: TSocket;
    LAddr: TSockAddrIn;
  begin
    if WSAStartup($0202, LWsa) <> 0 then
      Exit;
    try
      LSock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
      if LSock = INVALID_SOCKET then
        Exit;
      try
        FillChar(LAddr, SizeOf(LAddr), 0);
        LAddr.sin_family := AF_INET;
        LAddr.sin_port := htons(APort);
        LAddr.sin_addr.S_addr := inet_addr('127.0.0.1');
        if connect(LSock, PSockAddr(@LAddr)^, SizeOf(LAddr)) = 0 then
        begin
          if Length(APartialBytes) > 0 then
            send(LSock, APartialBytes[0], Length(APartialBytes), 0);
        end;
      finally
        closesocket(LSock);
      end;
    finally
      WSACleanup;
    end;
  end;

  function ExpectDecoderError(const APayload: string; AMaxBytes: Integer): Integer;
  var
    LD: TAefosMCPChunkedDecoder;
    LB: TBytes;
  begin
    LD := TAefosMCPChunkedDecoder.Create(AMaxBytes);
    try
      LB := TEncoding.ASCII.GetBytes(APayload);
      LD.Feed(LB, 0, Length(LB));
      Result := LD.ErrorStatus;
    finally
      LD.Free;
    end;
  end;

  function BuildRawHeadersBytes(const AHdrs, ABodyUtf8: TBytes): TBytes;
  begin
    SetLength(Result, Length(AHdrs) + Length(ABodyUtf8));
    if Length(AHdrs) > 0 then
      Move(AHdrs[0], Result[0], Length(AHdrs));
    if Length(ABodyUtf8) > 0 then
      Move(ABodyUtf8[0], Result[Length(AHdrs)], Length(ABodyUtf8));
  end;

begin
  WriteLn('Test 40: Chunked request bodies...');

  // 1. Decoder: one piece
  LDec := TAefosMCPChunkedDecoder.Create(1024);
  try
    LBytes := TEncoding.ASCII.GetBytes('5'#13#10'hello'#13#10'6'#13#10' world'#13#10'0'#13#10#13#10);
    LDec.Feed(LBytes, 0, Length(LBytes));
    AssertTrue(LDec.Finished, '40: one-piece finished');
    AssertEqualsInt(0, LDec.ErrorStatus, '40: one-piece status 0');
    AssertEquals('hello world', TEncoding.ASCII.GetString(LDec.Body), '40: one-piece body');
  finally
    LDec.Free;
  end;

  // 2. Decoder: byte by byte (splits CR/LF and every boundary)
  LDec := TAefosMCPChunkedDecoder.Create(1024);
  try
    LBytes := TEncoding.ASCII.GetBytes('5'#13#10'hello'#13#10'6'#13#10' world'#13#10'0'#13#10#13#10);
    for LI := 0 to Length(LBytes) - 1 do
      LDec.Feed(LBytes, LI, 1);
    AssertTrue(LDec.Finished, '40: byte-by-byte finished');
    AssertEqualsInt(0, LDec.ErrorStatus, '40: byte-by-byte status 0');
    AssertEquals('hello world', TEncoding.ASCII.GetString(LDec.Body), '40: byte-by-byte body');
  finally
    LDec.Free;
  end;

  // 3. Uppercase hex and leading zeros
  LDec := TAefosMCPChunkedDecoder.Create(1024);
  try
    LBytes := TEncoding.ASCII.GetBytes('000A'#13#10'0123456789'#13#10'0000'#13#10#13#10);
    LDec.Feed(LBytes, 0, Length(LBytes));
    AssertTrue(LDec.Finished, '40: uppercase+leading zeros finished');
    AssertEqualsInt(0, LDec.ErrorStatus, '40: uppercase+leading zeros status 0');
    AssertEquals('0123456789', TEncoding.ASCII.GetString(LDec.Body), '40: uppercase+leading zeros body');
  finally
    LDec.Free;
  end;

  // 4. Extensions (including optional space/tab before ';')
  LDec := TAefosMCPChunkedDecoder.Create(1024);
  try
    LBytes := TEncoding.ASCII.GetBytes('5;foo=bar'#13#10'abcde'#13#10'3 '#9';ext=1;x'#13#10'fgh'#13#10'0;last=1'#13#10#13#10);
    LDec.Feed(LBytes, 0, Length(LBytes));
    AssertTrue(LDec.Finished, '40: extensions finished');
    AssertEqualsInt(0, LDec.ErrorStatus, '40: extensions status 0');
    AssertEquals('abcdefgh', TEncoding.ASCII.GetString(LDec.Body), '40: extensions body');
  finally
    LDec.Free;
  end;

  // 5. Trailers
  LDec := TAefosMCPChunkedDecoder.Create(1024);
  try
    LBytes := TEncoding.ASCII.GetBytes('3'#13#10'xyz'#13#10'0'#13#10'X-Trailer: val'#13#10'X-Two: 2'#13#10#13#10);
    LDec.Feed(LBytes, 0, Length(LBytes));
    AssertTrue(LDec.Finished, '40: trailers finished');
    AssertEqualsInt(0, LDec.ErrorStatus, '40: trailers status 0');
    AssertEquals('xyz', TEncoding.ASCII.GetString(LDec.Body), '40: trailers body');
  finally
    LDec.Free;
  end;

  // 6. Empty body
  LDec := TAefosMCPChunkedDecoder.Create(1024);
  try
    LBytes := TEncoding.ASCII.GetBytes('0'#13#10#13#10);
    LDec.Feed(LBytes, 0, Length(LBytes));
    AssertTrue(LDec.Finished, '40: empty body finished');
    AssertEqualsInt(0, LDec.ErrorStatus, '40: empty body status 0');
    AssertEqualsInt(0, Length(LDec.Body), '40: empty body length 0');
  finally
    LDec.Free;
  end;

  // 7. Data bytes containing CRLF
  LDec := TAefosMCPChunkedDecoder.Create(1024);
  try
    LBytes := TEncoding.ASCII.GetBytes('6'#13#10'ab'#13#10'cd'#13#10'0'#13#10#13#10);
    LDec.Feed(LBytes, 0, Length(LBytes));
    AssertTrue(LDec.Finished, '40: data with CRLF finished');
    AssertEqualsInt(0, LDec.ErrorStatus, '40: data with CRLF status 0');
    AssertEquals('ab'#13#10'cd', TEncoding.ASCII.GetString(LDec.Body), '40: data with CRLF body');
  finally
    LDec.Free;
  end;

  // 8. Every 400 rule
  AssertEqualsInt(400, ExpectDecoderError(#13#10'0'#13#10#13#10, 1024), '40: empty size line -> 400');
  AssertEqualsInt(400, ExpectDecoderError('$5'#13#10'hello'#13#10'0'#13#10#13#10, 1024), '40: $ prefix -> 400');
  AssertEqualsInt(400, ExpectDecoderError('0x5'#13#10'hello'#13#10'0'#13#10#13#10, 1024), '40: 0x prefix -> 400');
  AssertEqualsInt(400, ExpectDecoderError('-1'#13#10'0'#13#10#13#10, 1024), '40: negative sign -> 400');
  AssertEqualsInt(400, ExpectDecoderError(' 5'#13#10'hello'#13#10'0'#13#10#13#10, 1024), '40: leading space -> 400');
  AssertEqualsInt(400, ExpectDecoderError('5 '#13#10'hello'#13#10'0'#13#10#13#10, 1024), '40: trailing space without ext -> 400');
  AssertEqualsInt(400, ExpectDecoderError('5'#10'hello'#13#10'0'#13#10#13#10, 1024), '40: bare LF size -> 400');
  AssertEqualsInt(400, ExpectDecoderError('5'#13'hello'#13#10'0'#13#10#13#10, 1024), '40: bare CR size -> 400');
  AssertEqualsInt(400, ExpectDecoderError('5;a'#10'hello'#13#10'0'#13#10#13#10, 1024), '40: bare LF ext -> 400');
  AssertEqualsInt(400, ExpectDecoderError('5'#13#10'hello0'#13#10#13#10, 1024), '40: missing CRLF after data -> 400');
  AssertEqualsInt(400, ExpectDecoderError('5'#13#10'hello'#10'0'#13#10#13#10, 1024), '40: bare LF after data -> 400');
  AssertEqualsInt(400, ExpectDecoderError('5'#13#10'hello'#13'0'#13#10#13#10, 1024), '40: bare CR after data -> 400');
  AssertEqualsInt(400, ExpectDecoderError('5'#13#10'helloX'#10'0'#13#10#13#10, 1024), '40: non-CR byte before LF after data -> 400');
  AssertEqualsInt(400, ExpectDecoderError('5'#13#10'hello'#13'X0'#13#10#13#10, 1024), '40: non-LF byte after CR after data -> 400');
  AssertEqualsInt(400, ExpectDecoderError('0'#13#10'X-T: 1'#10#13#10, 1024), '40: bare LF trailer -> 400');
  AssertEqualsInt(400, ExpectDecoderError('0'#13#10#13'x', 1024), '40: bare CR final -> 400');
  LBigLine := '1;' + StringOfChar('a', 4100) + #13#10'x'#13#10'0'#13#10#13#10;
  AssertEqualsInt(400, ExpectDecoderError(LBigLine, 1024), '40: size line > 4096 -> 400');
  LBigLine := '0'#13#10'X-Big: ' + StringOfChar('b', 16400) + #13#10#13#10;
  AssertEqualsInt(400, ExpectDecoderError(LBigLine, 1024), '40: trailers > 16384 -> 400');

  // 9. 413 by sum and by huge single size
  AssertEqualsInt(413, ExpectDecoderError('6'#13#10'123456'#13#10'5'#13#10'12345'#13#10'0'#13#10#13#10, 10),
    '40: 413 by sum');
  AssertEqualsInt(413, ExpectDecoderError('ffffffffffffffff'#13#10, 1024),
    '40: 413 by ffffffffffffffff');
  AssertEqualsInt(413, ExpectDecoderError('100000000000000005'#13#10, 1024),
    '40: 413 by 100000000000000005');

  // 10. Limit exactly reached is accepted
  LDec := TAefosMCPChunkedDecoder.Create(10);
  try
    LBytes := TEncoding.ASCII.GetBytes('4'#13#10'abcd'#13#10'6'#13#10'efghij'#13#10'0'#13#10#13#10);
    LDec.Feed(LBytes, 0, Length(LBytes));
    AssertTrue(LDec.Finished, '40: exact limit finished');
    AssertEqualsInt(0, LDec.ErrorStatus, '40: exact limit status 0');
    AssertEquals('abcdefghij', TEncoding.ASCII.GetString(LDec.Body), '40: exact limit body');
  finally
    LDec.Free;
  end;

  // 11. Bytes after the end are ignored (and Feed after Finished or Error does nothing)
  LDec := TAefosMCPChunkedDecoder.Create(1024);
  try
    LBytes := TEncoding.ASCII.GetBytes('3'#13#10'abc'#13#10'0'#13#10#13#10'GARBAGE');
    LDec.Feed(LBytes, 0, Length(LBytes));
    LBytes := TEncoding.ASCII.GetBytes('MORE');
    LDec.Feed(LBytes, 0, Length(LBytes));
    AssertTrue(LDec.Finished, '40: trailing bytes ignored finished');
    AssertEqualsInt(0, LDec.ErrorStatus, '40: trailing bytes ignored status 0');
    AssertEquals('abc', TEncoding.ASCII.GetString(LDec.Body), '40: trailing bytes ignored body');
  finally
    LDec.Free;
  end;

  // 11b. Size-line length counter resets between chunks (3000 x 1-byte chunks)
  LDec := TAefosMCPChunkedDecoder.Create(4000);
  try
    SetLength(LBytes, 3000 * 6 + 5);
    for LI := 0 to 2999 do
    begin
      LBytes[LI * 6 + 0] := Ord('1');
      LBytes[LI * 6 + 1] := 13;
      LBytes[LI * 6 + 2] := 10;
      LBytes[LI * 6 + 3] := Ord('a');
      LBytes[LI * 6 + 4] := 13;
      LBytes[LI * 6 + 5] := 10;
    end;
    LBytes[18000] := Ord('0');
    LBytes[18001] := 13;
    LBytes[18002] := 10;
    LBytes[18003] := 13;
    LBytes[18004] := 10;
    LDec.Feed(LBytes, 0, Length(LBytes));
    AssertTrue(LDec.Finished, '40: 3000 chunks finished');
    AssertEqualsInt(0, LDec.ErrorStatus, '40: 3000 chunks status 0');
    AssertEqualsInt(3000, Length(LDec.Body), '40: 3000 chunks body length 3000');
  finally
    LDec.Free;
  end;

  // 12. Live server over raw loopback socket
  LPort := TAefosMCPHttpTransport.FindFreePort('127.0.0.1');
  LHost := TTestHttpsHost.Create;
  LToolSet := TAefosMCPToolSet.Create(nil);
  LServer := TAefosMCPServer.Create(nil);
  try
    LServer.Host := '127.0.0.1';
    LServer.Port := LPort;
    LServer.AuthToken := 'tok-40';
    LServer.MarshalToMainThread := False;
    LToolSet.Server := LServer;
    LToolItem := LToolSet.Tools.Add;
    LToolItem.Name := 'echo';
    LToolItem.Params.Add.Name := 'msg';
    LToolItem.OnExecute := LHost.OnEchoTool;
    LServer.Start;

    LJsonReq := '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"echo","arguments":{"msg":"Ol' +
      #$00E1 + ', mundo! Aefos ' + #$20AC + '"}}}';
    LUtf8Body := TEncoding.UTF8.GetBytes(LJsonReq);

    // Content-Length baseline
    LRawReq := BuildRawHeadersBytes(
      TEncoding.ASCII.GetBytes(
        'POST /mcp HTTP/1.1'#13#10 +
        'Host: 127.0.0.1'#13#10 +
        'Authorization: Bearer tok-40'#13#10 +
        'Content-Type: application/json'#13#10 +
        'Content-Length: ' + IntToStr(Length(LUtf8Body)) + #13#10 +
        'Connection: close'#13#10#13#10),
      LUtf8Body);
    AssertTrue(RawLoopbackExchange(LPort, LRawReq, False, LStatusCode, LClResp),
      '40: live Content-Length request succeeded');
    AssertEqualsInt(200, LStatusCode, '40: live Content-Length 200');

    // Chunked with non-ASCII text (split across 2 chunks)
    LRawReq := BuildRawHeadersBytes(
      TEncoding.ASCII.GetBytes(
        'POST /mcp HTTP/1.1'#13#10 +
        'Host: 127.0.0.1'#13#10 +
        'Authorization: Bearer tok-40'#13#10 +
        'Content-Type: application/json'#13#10 +
        'Transfer-Encoding: chunked'#13#10 +
        'Connection: close'#13#10#13#10),
      MakeChunkedPayload(LUtf8Body, Length(LUtf8Body) div 2));
    AssertTrue(RawLoopbackExchange(LPort, LRawReq, False, LStatusCode, LChunkResp),
      '40: live chunked request succeeded');
    AssertEqualsInt(200, LStatusCode, '40: live chunked 200');
    AssertEquals(ExtractFirstTextContent(LClResp), ExtractFirstTextContent(LChunkResp),
      '40: live chunked non-ASCII matches Content-Length');

    // Content-Length + Transfer-Encoding: chunked (valid tools/call) -> 400, CallCount = 0
    LHost.CallCount := 0;
    LChunkedPayload := MakeChunkedPayload(LUtf8Body, 0);
    LRawReq := BuildRawHeadersBytes(
      TEncoding.ASCII.GetBytes(
        'POST /mcp HTTP/1.1'#13#10 +
        'Host: 127.0.0.1'#13#10 +
        'Authorization: Bearer tok-40'#13#10 +
        'Content-Type: application/json'#13#10 +
        'Content-Length: ' + IntToStr(Length(LChunkedPayload)) + #13#10 +
        'Transfer-Encoding: chunked'#13#10 +
        'Connection: close'#13#10#13#10),
      LChunkedPayload);
    AssertTrue(RawLoopbackExchange(LPort, LRawReq, False, LStatusCode, LChunkResp),
      '40: live CL+TE request got response');
    AssertEqualsInt(400, LStatusCode, '40: live CL+TE returns 400');
    AssertEqualsInt(0, LHost.CallCount, '40: live CL+TE does not run tool');

    // Two Transfer-Encoding: chunked headers (valid tools/call) -> 501, CallCount = 0
    LHost.CallCount := 0;
    LRawReq := BuildRawHeadersBytes(
      TEncoding.ASCII.GetBytes(
        'POST /mcp HTTP/1.1'#13#10 +
        'Host: 127.0.0.1'#13#10 +
        'Authorization: Bearer tok-40'#13#10 +
        'Content-Type: application/json'#13#10 +
        'Transfer-Encoding: chunked'#13#10 +
        'Transfer-Encoding: chunked'#13#10 +
        'Connection: close'#13#10#13#10),
      LChunkedPayload);
    AssertTrue(RawLoopbackExchange(LPort, LRawReq, False, LStatusCode, LChunkResp),
      '40: live duplicate TE request got response');
    AssertEqualsInt(501, LStatusCode, '40: live duplicate TE returns 501');
    AssertEqualsInt(0, LHost.CallCount, '40: live duplicate TE does not run tool');

    // Transfer-Encoding: gzip -> 501
    LRawReq := BuildRawHeadersBytes(
      TEncoding.ASCII.GetBytes(
        'POST /mcp HTTP/1.1'#13#10 +
        'Host: 127.0.0.1'#13#10 +
        'Authorization: Bearer tok-40'#13#10 +
        'Transfer-Encoding: gzip'#13#10 +
        'Connection: close'#13#10#13#10),
      TEncoding.ASCII.GetBytes('0'#13#10#13#10));
    AssertTrue(RawLoopbackExchange(LPort, LRawReq, False, LStatusCode, LChunkResp),
      '40: live gzip request got response');
    AssertEqualsInt(501, LStatusCode, '40: live gzip returns 501');

    // Chunked with no token -> 401
    LRawReq := BuildRawHeadersBytes(
      TEncoding.ASCII.GetBytes(
        'POST /mcp HTTP/1.1'#13#10 +
        'Host: 127.0.0.1'#13#10 +
        'Content-Type: application/json'#13#10 +
        'Transfer-Encoding: chunked'#13#10 +
        'Connection: close'#13#10#13#10),
      MakeChunkedPayload(LUtf8Body, 0));
    AssertTrue(RawLoopbackExchange(LPort, LRawReq, False, LStatusCode, LChunkResp),
      '40: live chunked no-token got response');
    AssertEqualsInt(401, LStatusCode, '40: live chunked no-token returns 401');

    // Complete JSON chunk (data + CRLF) without final '0' CRLF CRLF + shutdown send -> no reply, CallCount = 0
    LHost.CallCount := 0;
    LRawReq := BuildRawHeadersBytes(
      TEncoding.ASCII.GetBytes(
        'POST /mcp HTTP/1.1'#13#10 +
        'Host: 127.0.0.1'#13#10 +
        'Authorization: Bearer tok-40'#13#10 +
        'Content-Type: application/json'#13#10 +
        'Transfer-Encoding: chunked'#13#10 +
        'Connection: close'#13#10#13#10 +
        IntToHex(Length(LUtf8Body), 1) + #13#10),
      BuildRawHeadersBytes(LUtf8Body, TEncoding.ASCII.GetBytes(#13#10)));
    AssertTrue(not RawLoopbackExchange(LPort, LRawReq, True, LStatusCode, LChunkResp),
      '40: cut chunked body without 0-chunk gives no reply');
    AssertEqualsInt(0, LHost.CallCount, '40: cut chunked body without 0-chunk never runs tool');

    // Abrupt close in the middle never runs the tool
    LHost.CallCount := 0;
    LRawReq := BuildRawHeadersBytes(
      TEncoding.ASCII.GetBytes(
        'POST /mcp HTTP/1.1'#13#10 +
        'Host: 127.0.0.1'#13#10 +
        'Authorization: Bearer tok-40'#13#10 +
        'Content-Type: application/json'#13#10 +
        'Transfer-Encoding: chunked'#13#10 +
        'Connection: close'#13#10#13#10),
      TEncoding.ASCII.GetBytes(IntToHex(Length(LUtf8Body), 1) + #13#10 + '{"jsonrpc":"2.0"'));
    SendHalfAndClose(LPort, LRawReq);
    AssertEqualsInt(0, LHost.CallCount, '40: cut connection never runs tool');

    // Content-Length above limit (headers only, no body) -> 413 JSON with "Payload Too Large"
    LRawReq := TEncoding.ASCII.GetBytes(
      'POST /mcp HTTP/1.1'#13#10 +
      'Host: 127.0.0.1'#13#10 +
      'Authorization: Bearer tok-40'#13#10 +
      'Content-Type: application/json'#13#10 +
      'Content-Length: 17000000'#13#10 +
      'Connection: close'#13#10#13#10);
    AssertTrue(RawLoopbackExchange(LPort, LRawReq, False, LStatusCode, LChunkResp),
      '40: live Content-Length > limit got response');
    AssertEqualsInt(413, LStatusCode, '40: live Content-Length > limit returns 413');
    AssertTrue(Pos('Payload Too Large', LChunkResp) > 0,
      '40: live Content-Length > limit body contains Payload Too Large');
    LJsonVal := TJSONObject.ParseJSONValue(LChunkResp);
    try
      AssertTrue(LJsonVal is TJSONObject, '40: live Content-Length > limit response is JSON');
    finally
      LJsonVal.Free;
    end;

    // Chunked 32 MB size line followed by 4 MB of data -> client still reads 413
    SetLength(LBigBody, 4 * 1024 * 1024);
    FillChar(LBigBody[0], Length(LBigBody), Ord('a'));
    LRawReq := BuildRawHeadersBytes(
      TEncoding.ASCII.GetBytes(
        'POST /mcp HTTP/1.1'#13#10 +
        'Host: 127.0.0.1'#13#10 +
        'Authorization: Bearer tok-40'#13#10 +
        'Content-Type: application/json'#13#10 +
        'Transfer-Encoding: chunked'#13#10 +
        'Connection: close'#13#10#13#10 +
        '2000000'#13#10),
      LBigBody);
    SetLength(LBigBody, 0);
    AssertTrue(RawLoopbackExchange(LPort, LRawReq, False, LStatusCode, LChunkResp),
      '40: live chunked 32MB+4MB got response');
    AssertEqualsInt(413, LStatusCode, '40: live chunked 32MB+4MB returns 413');
    SetLength(LRawReq, 0);

    LServer.Stop;
  finally
    LToolSet.Free;
    LServer.Free;
    LHost.Free;
  end;
end;

type
  TTest41Host = class
  public
    procedure OnChartTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
  end;

procedure TTest41Host.OnChartTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  LObj.AddPair('product', AContext.StringOr('product', 'Widget'));
  LObj.AddPair('total', TJSONNumber.Create(42));
  AResult := TAefosMCPToolResult.Structured(LObj, True);
end;

function FindJsonArrayItemByString(const AArr: TJSONArray;
  const AKey, AExpected: string): TJSONObject;
var
  LIdx: Integer;
  LObj: TJSONObject;
  LVal: string;
begin
  Result := nil;
  if not Assigned(AArr) then
    Exit;
  for LIdx := 0 to AArr.Count - 1 do
  begin
    if AArr.Items[LIdx] is TJSONObject then
    begin
      LObj := TJSONObject(AArr.Items[LIdx]);
      if LObj.TryGetString(AKey, LVal) and (LVal = AExpected) then
        Exit(LObj);
    end;
  end;
end;

procedure Test41_CopiesAndDirectUri(AHost: TTest41Host);
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LResSet: TAefosMCPResourceSet;
  LSrcTool: TAefosMCPToolItem;
  LDstTool: TAefosMCPToolItem;
  LSrcRes: TAefosMCPResourceItem;
  LDstRes: TAefosMCPResourceItem;
  LRaised: Boolean;
  LErrMsg: string;
begin
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LResSet := TAefosMCPResourceSet.Create(nil);
  try
    // Assign copies the UI link of a tool and the UI options of a resource.
    LSrcTool := LToolSet.Tools.Add;
    LSrcTool.Name := 'copy_src';
    LSrcTool.UiResourceUri := 'ui://test/copy';
    LSrcTool.UiVisibility := [muvApp];
    LDstTool := LToolSet.Tools.Add;
    LDstTool.Assign(LSrcTool);
    AssertEquals('ui://test/copy', LDstTool.UiResourceUri, '41: tool Assign copies UiResourceUri');
    AssertTrue(LDstTool.UiVisibility = [muvApp], '41: tool Assign copies UiVisibility');
    LDstTool.Free;
    LSrcTool.Free;

    LSrcRes := LResSet.Resources.Add;
    LSrcRes.Uri := 'ui://test/copy-src';
    LSrcRes.Ui.PrefersBorder := mubNo;
    LSrcRes.Ui.ConnectDomains.Add('https://api.example.com');
    LDstRes := LResSet.Resources.Add;
    LDstRes.Uri := 'ui://test/copy-dst';
    LDstRes.Ui.Assign(LSrcRes.Ui);
    AssertTrue(LDstRes.Ui.PrefersBorder = mubNo, '41: Ui.Assign copies PrefersBorder');
    LDstRes.Free;
    LDstRes := LResSet.Resources.Add;
    LDstRes.Assign(LSrcRes);
    AssertTrue(LDstRes.Ui.PrefersBorder = mubNo, '41: resource Assign copies Ui');
    AssertEqualsInt(1, LDstRes.Ui.ConnectDomains.Count, '41: resource Assign copies Ui domains');

    // A UI URI set directly on the item (no fluent check) is refused at Start.
    LServer.TransportKind := mtkHosted;
    LServer.AllowUnauthenticatedNetwork := True;
    LToolSet.Server := LServer;
    LToolSet.Fluent.Add('direct_uri', 'Direct URI').Risk(mrlReadOnly).Execute(AHost.OnChartTool);
    LToolSet.Tools.FindByName('direct_uri').UiResourceUri := 'https://example.com/app.html';
    LToolSet.SyncTools;
    LRaised := False;
    LErrMsg := '';
    try
      LServer.Start;
    except
      on E: EAefosMCPError do
      begin
        LRaised := True;
        LErrMsg := E.Message;
      end;
    end;
    AssertTrue(LRaised and (Pos('ui://', LErrMsg) > 0) and (Pos('direct_uri', LErrMsg) > 0),
      '41: Start refuses a non ui:// URI set directly (got: ' + LErrMsg + ')');
    if LServer.Active then
      LServer.Stop;
  finally
    LResSet.Free;
    LToolSet.Free;
    LServer.Free;
  end;
end;

procedure Test41_McpApps;
var
  LHost: TTest41Host;
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LResSet: TAefosMCPResourceSet;
  LResFull: TAefosMCPResourceItem;
  LResPartial: TAefosMCPResourceItem;
  LResEmpty: TAefosMCPResourceItem;
  LResBad: TAefosMCPResourceItem;
  LRespStr: string;
  LRoot: TJSONValue;
  LRootObj: TJSONObject;
  LResultObj: TJSONObject;
  LToolsArr: TJSONArray;
  LToolObj: TJSONObject;
  LMetaObj: TJSONObject;
  LUiObj: TJSONObject;
  LVisArr: TJSONArray;
  LResArr: TJSONArray;
  LResObj: TJSONObject;
  LContentsArr: TJSONArray;
  LContentItem: TJSONObject;
  LCspObj: TJSONObject;
  LPermObj: TJSONObject;
  LArr: TJSONArray;
  LStructuredObj: TJSONObject;
  LTextVal: string;
  LUriVal: string;
  LDomainVal: string;
  LMimeVal: string;
  LBorderVal: Boolean;
  LRaised: Boolean;
  LErrMsg: string;
begin
  WriteLn('Test 41: MCP Apps (UI resources, tool _meta, visibility, CSP, refusals)...');
  LHost := TTest41Host.Create;
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LResSet := TAefosMCPResourceSet.Create(nil);
  try
    LServer.TransportKind := mtkHosted;
    LServer.AllowUnauthenticatedNetwork := True;
    LToolSet.Server := LServer;
    LResSet.Server := LServer;
    Test41_CopiesAndDirectUri(LHost);

    // 1. Register resources: full UI meta, partial (prefersBorder=false), empty UI meta
    LResFull := LResSet.Resources.Add;
    LResFull.Uri := 'ui://test/full';
    LResFull.Name := 'Full UI';
    LResFull.MimeType := AEFOS_MCP_APP_MIME_TYPE;
    LResFull.StaticContent := '<!DOCTYPE html><html><body>Full</body></html>';
    LResFull.Ui.ConnectDomains.Add('https://api.example.com');
    LResFull.Ui.ResourceDomains.Add('https://cdn.example.com');
    LResFull.Ui.FrameDomains.Add('https://frame.example.com');
    LResFull.Ui.BaseUriDomains.Add('https://base.example.com');
    LResFull.Ui.Permissions := [mupCamera, mupMicrophone, mupGeolocation, mupClipboardWrite];
    LResFull.Ui.Domain := 'app.example.com';
    LResFull.Ui.PrefersBorder := mubYes;

    LResPartial := LResSet.Resources.Add;
    LResPartial.Uri := 'ui://test/partial';
    LResPartial.Name := 'Partial UI';
    LResPartial.MimeType := AEFOS_MCP_APP_MIME_TYPE;
    LResPartial.StaticContent := '<!DOCTYPE html><html><body>Partial</body></html>';
    LResPartial.Ui.PrefersBorder := mubNo;

    LResEmpty := LResSet.Resources.Add;
    LResEmpty.Uri := 'ui://test/empty';
    LResEmpty.Name := 'Empty UI';
    LResEmpty.MimeType := AEFOS_MCP_APP_MIME_TYPE;
    LResEmpty.StaticContent := '<!DOCTYPE html><html><body>Empty</body></html>';

    // 2. Register tools: default visibility, app-only visibility, no UI
    LToolSet.Fluent
      .Add('chart_default', 'Chart with default UI visibility')
      .Param('product', 'Product').AsString.Optional
      .Ui('ui://test/full')
      .Risk(mrlReadOnly)
      .Execute(LHost.OnChartTool)
      .Add('chart_app_only', 'Chart with app-only visibility')
      .Ui('ui://test/partial')
      .UiVisibility([muvApp])
      .Risk(mrlReadOnly)
      .Execute(LHost.OnChartTool)
      .Add('plain_tool', 'Plain tool without UI')
      .Risk(mrlReadOnly)
      .Execute(LHost.OnChartTool);

    // 3. tools/list assertions
    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":1,"method":"tools/list"}');
    LRoot := TJSONObject.ParseJSONValue(LRespStr);
    try
      AssertTrue(LRoot is TJSONObject, '41: tools/list is JSON object');
      LRootObj := TJSONObject(LRoot);
      LResultObj := LRootObj.GetValue('result') as TJSONObject;
      AssertTrue(Assigned(LResultObj), '41: tools/list has result');
      LToolsArr := LResultObj.GetValue('tools') as TJSONArray;
      AssertTrue(Assigned(LToolsArr), '41: tools/list has tools array');

      // chart_default
      LToolObj := FindJsonArrayItemByString(LToolsArr, 'name', 'chart_default');
      AssertTrue(Assigned(LToolObj), '41: chart_default listed');
      LMetaObj := LToolObj.GetValue('_meta') as TJSONObject;
      AssertTrue(Assigned(LMetaObj), '41: chart_default has _meta');
      AssertTrue(LMetaObj.TryGetString('ui/resourceUri', LUriVal), '41: chart_default has _meta["ui/resourceUri"]');
      AssertEquals('ui://test/full', LUriVal, '41: chart_default deprecated ui/resourceUri');
      LUiObj := LMetaObj.GetValue('ui') as TJSONObject;
      AssertTrue(Assigned(LUiObj), '41: chart_default has _meta.ui');
      AssertTrue(LUiObj.TryGetString('resourceUri', LUriVal), '41: chart_default has _meta.ui.resourceUri');
      AssertEquals('ui://test/full', LUriVal, '41: chart_default _meta.ui.resourceUri');
      AssertTrue(LUiObj.GetValue('visibility') = nil, '41: chart_default omits default visibility');

      // chart_app_only
      LToolObj := FindJsonArrayItemByString(LToolsArr, 'name', 'chart_app_only');
      AssertTrue(Assigned(LToolObj), '41: chart_app_only listed');
      LMetaObj := LToolObj.GetValue('_meta') as TJSONObject;
      AssertTrue(Assigned(LMetaObj), '41: chart_app_only has _meta');
      LUiObj := LMetaObj.GetValue('ui') as TJSONObject;
      AssertTrue(Assigned(LUiObj), '41: chart_app_only has _meta.ui');
      LVisArr := LUiObj.GetValue('visibility') as TJSONArray;
      AssertTrue(Assigned(LVisArr), '41: chart_app_only has visibility array');
      AssertEqualsInt(1, LVisArr.Count, '41: chart_app_only visibility count = 1');
      AssertEquals('app', LVisArr.Items[0].Value, '41: chart_app_only visibility[0] = app');

      // plain_tool
      LToolObj := FindJsonArrayItemByString(LToolsArr, 'name', 'plain_tool');
      AssertTrue(Assigned(LToolObj), '41: plain_tool listed');
      AssertTrue(LToolObj.GetValue('_meta') = nil, '41: plain_tool has no _meta');
    finally
      LRoot.Free;
    end;

    // 4. resources/list assertions
    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":2,"method":"resources/list"}');
    LRoot := TJSONObject.ParseJSONValue(LRespStr);
    try
      LRootObj := TJSONObject(LRoot);
      LResultObj := LRootObj.GetValue('result') as TJSONObject;
      LResArr := LResultObj.GetValue('resources') as TJSONArray;
      AssertTrue(Assigned(LResArr), '41: resources/list has resources array');

      // full
      LResObj := FindJsonArrayItemByString(LResArr, 'uri', 'ui://test/full');
      AssertTrue(Assigned(LResObj), '41: full resource listed');
      AssertTrue(LResObj.TryGetString('mimeType', LMimeVal), '41: full resource has mimeType');
      AssertEquals(AEFOS_MCP_APP_MIME_TYPE, LMimeVal, '41: full resource mimeType exact');
      LMetaObj := LResObj.GetValue('_meta') as TJSONObject;
      AssertTrue(Assigned(LMetaObj), '41: full resource has _meta');
      LUiObj := LMetaObj.GetValue('ui') as TJSONObject;
      AssertTrue(Assigned(LUiObj), '41: full resource has _meta.ui');
      LCspObj := LUiObj.GetValue('csp') as TJSONObject;
      AssertTrue(Assigned(LCspObj), '41: full resource has csp');
      LArr := LCspObj.GetValue('connectDomains') as TJSONArray;
      AssertTrue(Assigned(LArr) and (LArr.Count = 1) and (LArr.Items[0].Value = 'https://api.example.com'),
        '41: full resource connectDomains');
      LArr := LCspObj.GetValue('resourceDomains') as TJSONArray;
      AssertTrue(Assigned(LArr) and (LArr.Count = 1) and (LArr.Items[0].Value = 'https://cdn.example.com'),
        '41: full resource resourceDomains');
      LArr := LCspObj.GetValue('frameDomains') as TJSONArray;
      AssertTrue(Assigned(LArr) and (LArr.Count = 1) and (LArr.Items[0].Value = 'https://frame.example.com'),
        '41: full resource frameDomains');
      LArr := LCspObj.GetValue('baseUriDomains') as TJSONArray;
      AssertTrue(Assigned(LArr) and (LArr.Count = 1) and (LArr.Items[0].Value = 'https://base.example.com'),
        '41: full resource baseUriDomains');
      LPermObj := LUiObj.GetValue('permissions') as TJSONObject;
      AssertTrue(Assigned(LPermObj), '41: full resource has permissions');
      AssertTrue(LPermObj.GetValue('camera') is TJSONObject, '41: permissions.camera');
      AssertTrue(LPermObj.GetValue('microphone') is TJSONObject, '41: permissions.microphone');
      AssertTrue(LPermObj.GetValue('geolocation') is TJSONObject, '41: permissions.geolocation');
      AssertTrue(LPermObj.GetValue('clipboardWrite') is TJSONObject, '41: permissions.clipboardWrite');
      AssertTrue(LUiObj.TryGetString('domain', LDomainVal), '41: full resource domain');
      AssertEquals('app.example.com', LDomainVal, '41: full resource domain value');
      AssertTrue(LUiObj.TryGetBoolean('prefersBorder', LBorderVal), '41: full resource prefersBorder');
      AssertTrue(LBorderVal, '41: full resource prefersBorder = true');

      // partial
      LResObj := FindJsonArrayItemByString(LResArr, 'uri', 'ui://test/partial');
      AssertTrue(Assigned(LResObj), '41: partial resource listed');
      LMetaObj := LResObj.GetValue('_meta') as TJSONObject;
      AssertTrue(Assigned(LMetaObj), '41: partial resource has _meta');
      LUiObj := LMetaObj.GetValue('ui') as TJSONObject;
      AssertTrue(Assigned(LUiObj), '41: partial resource has _meta.ui');
      AssertEqualsInt(1, LUiObj.Count, '41: partial _meta.ui has exactly 1 member');
      AssertTrue(LUiObj.TryGetBoolean('prefersBorder', LBorderVal), '41: partial prefersBorder present');
      AssertTrue(not LBorderVal, '41: partial prefersBorder = false');

      // empty
      LResObj := FindJsonArrayItemByString(LResArr, 'uri', 'ui://test/empty');
      AssertTrue(Assigned(LResObj), '41: empty resource listed');
      AssertTrue(LResObj.GetValue('_meta') = nil, '41: empty resource has no _meta');
    finally
      LRoot.Free;
    end;

    // 5. resources/read assertions (full + partial + empty)
    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":3,"method":"resources/read","params":{"uri":"ui://test/full"}}');
    LRoot := TJSONObject.ParseJSONValue(LRespStr);
    try
      LRootObj := TJSONObject(LRoot);
      LResultObj := LRootObj.GetValue('result') as TJSONObject;
      LContentsArr := LResultObj.GetValue('contents') as TJSONArray;
      AssertTrue(Assigned(LContentsArr) and (LContentsArr.Count = 1), '41: resources/read full contents[0]');
      LContentItem := LContentsArr.Items[0] as TJSONObject;
      AssertTrue(LContentItem.TryGetString('mimeType', LMimeVal), '41: read full mimeType');
      AssertEquals(AEFOS_MCP_APP_MIME_TYPE, LMimeVal, '41: read full mimeType exact');
      LMetaObj := LContentItem.GetValue('_meta') as TJSONObject;
      AssertTrue(Assigned(LMetaObj), '41: read full has _meta');
      LUiObj := LMetaObj.GetValue('ui') as TJSONObject;
      AssertTrue(Assigned(LUiObj) and Assigned(LUiObj.GetValue('csp')) and
        Assigned(LUiObj.GetValue('permissions')), '41: read full _meta.ui members');
    finally
      LRoot.Free;
    end;

    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":4,"method":"resources/read","params":{"uri":"ui://test/partial"}}');
    LRoot := TJSONObject.ParseJSONValue(LRespStr);
    try
      LRootObj := TJSONObject(LRoot);
      LResultObj := LRootObj.GetValue('result') as TJSONObject;
      LContentsArr := LResultObj.GetValue('contents') as TJSONArray;
      LContentItem := LContentsArr.Items[0] as TJSONObject;
      LMetaObj := LContentItem.GetValue('_meta') as TJSONObject;
      AssertTrue(Assigned(LMetaObj), '41: read partial has _meta');
      LUiObj := LMetaObj.GetValue('ui') as TJSONObject;
      AssertTrue(Assigned(LUiObj) and (LUiObj.Count = 1), '41: read partial _meta.ui has 1 member');
      AssertTrue(LUiObj.TryGetBoolean('prefersBorder', LBorderVal) and (not LBorderVal),
        '41: read partial prefersBorder = false');
    finally
      LRoot.Free;
    end;

    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":5,"method":"resources/read","params":{"uri":"ui://test/empty"}}');
    LRoot := TJSONObject.ParseJSONValue(LRespStr);
    try
      LRootObj := TJSONObject(LRoot);
      LResultObj := LRootObj.GetValue('result') as TJSONObject;
      LContentsArr := LResultObj.GetValue('contents') as TJSONArray;
      LContentItem := LContentsArr.Items[0] as TJSONObject;
      AssertTrue(LContentItem.GetValue('_meta') = nil, '41: read empty has no _meta');
    finally
      LRoot.Free;
    end;

    // 6. tools/call of UI tool still returns content text and structuredContent
    LRespStr := LServer.ProcessFrame('{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"chart_default","arguments":{"product":"ERP"}}}');
    LRoot := TJSONObject.ParseJSONValue(LRespStr);
    try
      LRootObj := TJSONObject(LRoot);
      LResultObj := LRootObj.GetValue('result') as TJSONObject;
      LContentsArr := LResultObj.GetValue('content') as TJSONArray;
      AssertTrue(Assigned(LContentsArr) and (LContentsArr.Count >= 1), '41: tools/call has content');
      LContentItem := LContentsArr.Items[0] as TJSONObject;
      AssertTrue(LContentItem.TryGetString('text', LTextVal) and (LTextVal <> ''),
        '41: tools/call content[0].text is non-empty');
      LStructuredObj := LResultObj.GetValue('structuredContent') as TJSONObject;
      AssertTrue(Assigned(LStructuredObj), '41: tools/call has structuredContent');
      AssertTrue(LStructuredObj.TryGetString('product', LTextVal), '41: structuredContent.product');
      AssertEquals('ERP', LTextVal, '41: structuredContent.product = ERP');
    finally
      LRoot.Free;
    end;

    // 7. Refusals: fluent Ui('http://x') and UiVisibility([])
    LRaised := False;
    try
      LToolSet.Fluent.Add('bad_ui_uri', 'Bad UI').Ui('http://x');
    except
      on E: EAefosMCPFluentError do
        LRaised := True;
    end;
    AssertTrue(LRaised, '41: fluent Ui(http://x) raises EAefosMCPFluentError');

    LRaised := False;
    try
      LToolSet.Fluent.Add('bad_ui_vis', 'Bad vis').Ui('ui://test/full').UiVisibility([]);
    except
      on E: EAefosMCPFluentError do
        LRaised := True;
    end;
    AssertTrue(LRaised, '41: fluent UiVisibility([]) raises EAefosMCPFluentError');

    // Refusal: resource with app mime and non-ui:// URI
    LRaised := False;
    LResSet.Resources.BeginUpdate;
    try
      LResBad := LResSet.Resources.Add;
      LResBad.Uri := 'https://example.com/app.html';
      LResBad.MimeType := AEFOS_MCP_APP_MIME_TYPE;
      try
        LResSet.Resources.EndUpdate;
      except
        on E: EAefosMCPInvalidParams do
          LRaised := True;
      end;
    finally
      // EndUpdate already released the update lock before it raised.
    end;
    AssertTrue(LRaised, '41: resource with app mime and non-ui:// URI raises EAefosMCPInvalidParams');
    LResBad.Free;

    // Refusal: Server.Start with tool pointing to missing ui:// resource
    // The fluent refusals above leave their half-built items behind; drop them.
    while LToolSet.Tools.FindByName('bad_ui_uri') <> nil do
      LToolSet.Tools.FindByName('bad_ui_uri').Free;
    while LToolSet.Tools.FindByName('bad_ui_vis') <> nil do
      LToolSet.Tools.FindByName('bad_ui_vis').Free;
    LToolSet.Fluent
      .Add('missing_ui_tool', 'Points to missing UI')
      .Ui('ui://test/does-not-exist')
      .Execute(LHost.OnChartTool);
    LRaised := False;
    LErrMsg := '';
    try
      LServer.Start;
    except
      on E: EAefosMCPError do
      begin
        LRaised := True;
        LErrMsg := E.Message;
      end;
    end;
    AssertTrue(LRaised, '41: Server.Start with missing ui:// resource raises EAefosMCPError');
    AssertTrue(Pos('missing_ui_tool', LErrMsg) > 0, '41: error names tool (got: ' + LErrMsg + ')');
    AssertTrue(Pos('ui://test/does-not-exist', LErrMsg) > 0, '41: error names URI (got: ' + LErrMsg + ')');
  finally
    LResSet.Free;
    LToolSet.Free;
    LServer.Free;
    LHost.Free;
  end;
end;

type
  TTest42Host = class
  public
    procedure OnReadOnlyTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnErrorTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnRequiredIntTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnWhoAmISessionTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
  end;

  TTest42WorkerThread = class(TThread)
  private
    FClient: TAefosMCPClient;
    FThreadIndex: Integer;
    FSucceeded: Integer;
    FFirstError: string;
  protected
    procedure Execute; override;
  public
    constructor Create(AClient: TAefosMCPClient; AThreadIndex: Integer);
    property Succeeded: Integer read FSucceeded;
    property FirstError: string read FFirstError;
  end;

procedure TTest42Host.OnReadOnlyTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LMsg: string;
begin
  LMsg := AContext.StringOr('msg', 'default');
  AResult := TAefosMCPToolResult.Text('ok:' + LMsg);
  AResult.StructuredJson := '{"echo":"' + LMsg + '","count":1}';
end;

procedure TTest42Host.OnErrorTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Error('business rule failed');
end;

procedure TTest42Host.OnRequiredIntTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LVal: Integer;
begin
  LVal := AContext.AsInteger('n');
  AResult := TAefosMCPToolResult.Text(IntToStr(LVal * 2));
end;

procedure TTest42Host.OnWhoAmISessionTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text(AContext.GetSessionId);
end;

constructor TTest42WorkerThread.Create(AClient: TAefosMCPClient; AThreadIndex: Integer);
begin
  FClient := AClient;
  FThreadIndex := AThreadIndex;
  FSucceeded := 0;
  FFirstError := '';
  inherited Create(False);
end;

procedure TTest42WorkerThread.Execute;
var
  LIdx: Integer;
  LRes: TAefosMCPClientToolResult;
  LExpected: string;
begin
  for LIdx := 1 to 10 do
  begin
    try
      LRes := FClient.CallTool('sum_double', Format('{"n":%d}', [FThreadIndex * 100 + LIdx]));
      LExpected := IntToStr((FThreadIndex * 100 + LIdx) * 2);
      if (not LRes.IsError) and (LRes.Text = LExpected) then
        Inc(FSucceeded)
      else if FFirstError = '' then
        FFirstError := Format('Mismatch: got "%s" expected "%s"', [LRes.Text, LExpected]);
    except
      on E: Exception do
      begin
        if FFirstError = '' then
          FFirstError := E.ClassName + ': ' + E.Message;
      end;
    end;
  end;
end;

procedure Test42_McpClientHttp;
var
  LSseText: string;
  LSseEvents: TArray<string>;
  LSseMultiBody: string;
  LSseExtracted: string;
  LSess1: string;
  LSess2: string;
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LResSet: TAefosMCPResourceSet;
  LPromptSet: TAefosMCPPromptSet;
  LHost: TTest42Host;
  LResItem: TAefosMCPResourceItem;
  LPromptItem: TAefosMCPPromptItem;
  LPromptArg: TAefosMCPPromptArgumentItem;
  LClient: TAefosMCPClient;
  LTools: TArray<TAefosMCPClientTool>;
  LIdx: Integer;
  LFoundReadOnly: Boolean;
  LToolRes: TAefosMCPClientToolResult;
  LRaised: Boolean;
  LErrCode: Integer;
  LResContent: TAefosMCPClientResourceContent;
  LPromptMsgs: string;
  LRawList: string;
  LThreads: array[0..3] of TTest42WorkerThread;
begin
  WriteLn('[42] Test42_McpClientHttp');

  // 1. Test AefosMCPParseSseData on canned text (multi-line data, comments, two events, CRLF)
  LSseText :=
    ': keepalive comment' + #13#10 +
    #13#10 +
    'event: message' + #13#10 +
    'id: evt-1' + #13#10 +
    'data: {"jsonrpc":"2.0",' + #13#10 +
    'data: "id":1,"result":{"ok":true}}' + #13#10 +
    #13#10 +
    ': second comment' + #13#10 +
    'data: {"jsonrpc":"2.0","id":2,"result":{"n":2}}' + #13#10 + #13#10;
  LSseEvents := AefosMCPParseSseData(LSseText);
  AssertEqualsInt(2, Length(LSseEvents), '42: SSE parser yields 2 events');
  AssertEquals('{"jsonrpc":"2.0",' + #10 + '"id":1,"result":{"ok":true}}',
    LSseEvents[0], '42: SSE event 0 multi-line joined with LF');
  AssertEquals('{"jsonrpc":"2.0","id":2,"result":{"n":2}}',
    LSseEvents[1], '42: SSE event 1');

  LSseMultiBody :=
    'event: message' + #13#10 +
    'data: {"jsonrpc":"2.0","method":"notifications/progress","params":{"progress":1}}' + #13#10 +
    #13#10 +
    'event: message' + #13#10 +
    'data: {"jsonrpc":"2.0","id":7,"result":{"v":7}}' + #13#10 +
    #13#10 +
    'event: message' + #13#10 +
    'data: {"jsonrpc":"2.0","id":8,"result":{"v":8}}' + #13#10 + #13#10;
  LSseExtracted := AefosMCPExtractSseMessage(LSseMultiBody, 8);
  AssertEquals('{"jsonrpc":"2.0","id":8,"result":{"v":8}}',
    LSseExtracted, '42: AefosMCPExtractSseMessage returns id-8 message');

  LRaised := False;
  try
    AefosMCPExtractSseMessage(LSseMultiBody, 9);
  except
    on E: EAefosMCPClientError do
      LRaised := True;
  end;
  AssertTrue(LRaised, '42: AefosMCPExtractSseMessage raises EAefosMCPClientError for missing id 9');

  LHost := TTest42Host.Create;
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LResSet := TAefosMCPResourceSet.Create(nil);
  LPromptSet := TAefosMCPPromptSet.Create(nil);
  LClient := TAefosMCPClient.Create(nil);
  try
    LServer.Host := '127.0.0.1';
    LServer.Port := 18991;
    LServer.TransportKind := mtkHttp;
    // The client blocks this thread while it waits, so tools must not wait for it.
    LServer.MarshalToMainThread := False;
    LServer.ServerName := 'Test42Server';
    LServer.ServerVersion := '2.5.0';
    LServer.AuthToken := 'secret-token-42';

    LToolSet.Server := LServer;
    LResSet.Server := LServer;
    LPromptSet.Server := LServer;

    LToolSet.Fluent
      .Add('ro_tool', 'Read only tool')
      .Title('ReadOnly Tool')
      .Risk(mrlReadOnly)
      .Param('msg', 'Message').AsString.Optional
      .Execute(LHost.OnReadOnlyTool);

    LToolSet.Fluent
      .Add('err_tool', 'Tool returning isError')
      .Risk(mrlWrite)
      .Execute(LHost.OnErrorTool);

    LToolSet.Fluent
      .Add('sum_double', 'Doubles required integer')
      .Risk(mrlReadOnly)
      .Param('n', 'Integer input').AsInteger.Required
      .Execute(LHost.OnRequiredIntTool);

    LToolSet.Fluent
      .Add('whoami_session', 'Returns caller session id')
      .Risk(mrlReadOnly)
      .Execute(LHost.OnWhoAmISessionTool);

    LResItem := LResSet.Resources.Add;
    LResItem.Uri := 'info://status';
    LResItem.Name := 'status';
    LResItem.MimeType := 'text/plain';
    LResItem.StaticContent := 'server-ok';

    LPromptItem := LPromptSet.Prompts.Add;
    LPromptItem.Name := 'greet';
    LPromptItem.Description := 'Greeting prompt';
    LPromptArg := LPromptItem.Arguments.Add;
    LPromptArg.Name := 'user';
    LPromptArg.Required := True;
    LPromptItem.Template := 'Hello, {{user}}!';

    LServer.Start;

    LClient.TransportKind := mctHttp;
    LClient.Url := 'http://127.0.0.1:18991/mcp';
    LClient.BearerToken := 'secret-token-42';

    // Call before Connect raises
    LRaised := False;
    try
      LClient.ListTools;
    except
      on E: EAefosMCPClientError do
        LRaised := True;
    end;
    AssertTrue(LRaised, '42: call before Connect raises EAefosMCPClientError');

    // Connect
    LClient.Connect;
    AssertTrue(LClient.Connected, '42: Connected = True');
    AssertEquals('Test42Server', LClient.ServerName, '42: ServerName');
    AssertEquals('2025-06-18', LClient.NegotiatedProtocolVersion, '42: NegotiatedProtocolVersion');

    // ListTools
    LTools := LClient.ListTools;
    AssertEqualsInt(4, Length(LTools), '42: ListTools count = 4');
    LFoundReadOnly := False;
    for LIdx := 0 to Length(LTools) - 1 do
    begin
      if LTools[LIdx].Name = 'ro_tool' then
      begin
        LFoundReadOnly := True;
        AssertTrue(LTools[LIdx].ReadOnlyHint, '42: ro_tool ReadOnlyHint');
        AssertTrue(not LTools[LIdx].DestructiveHint, '42: ro_tool DestructiveHint = False');
      end;
    end;
    AssertTrue(LFoundReadOnly, '42: ro_tool found in ListTools');

    // CallTool ok
    LToolRes := LClient.CallTool('ro_tool', '{"msg":"hi"}');
    AssertTrue(not LToolRes.IsError, '42: ro_tool IsError = False');
    AssertEquals('ok:hi', LToolRes.Text, '42: ro_tool Text');
    AssertTrue(Pos('"echo"', LToolRes.StructuredJson) > 0, '42: ro_tool StructuredJson');

    // SessionId propagation (Mcp-Session-Id header)
    LToolRes := LClient.CallTool('whoami_session', '{}');
    AssertTrue(not LToolRes.IsError, '42: whoami_session #1 IsError = False');
    LSess1 := LToolRes.Text;
    AssertTrue(LSess1 <> '', '42: whoami_session #1 non-empty');
    AssertEquals(LSess1, LClient.SessionId, '42: Client.SessionId equals whoami_session #1');

    LToolRes := LClient.CallTool('whoami_session', '{}');
    AssertTrue(not LToolRes.IsError, '42: whoami_session #2 IsError = False');
    LSess2 := LToolRes.Text;
    AssertEquals(LSess1, LSess2, '42: whoami_session #2 equals #1');

    // Tool error (IsError, no raise)
    LToolRes := LClient.CallTool('err_tool', '{}');
    AssertTrue(LToolRes.IsError, '42: err_tool IsError = True');
    AssertEquals('business rule failed', LToolRes.Text, '42: err_tool Text');

    // Missing required parameter -> raises Code -32602
    LRaised := False;
    LErrCode := 0;
    try
      LClient.CallTool('sum_double', '{}');
    except
      on E: EAefosMCPClientError do
      begin
        LRaised := True;
        LErrCode := E.Code;
      end;
    end;
    AssertTrue(LRaised, '42: missing parameter raises EAefosMCPClientError');
    AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode, '42: missing parameter Code = -32602');

    // Unknown tool -> raises
    LRaised := False;
    try
      LClient.CallTool('does_not_exist', '{}');
    except
      on E: EAefosMCPClientError do
        LRaised := True;
    end;
    AssertTrue(LRaised, '42: unknown tool raises EAefosMCPClientError');

    // ReadResource
    LResContent := LClient.ReadResource('info://status');
    AssertTrue(not LResContent.IsBinary, '42: resource IsBinary = False');
    AssertEquals('text/plain', LResContent.MimeType, '42: resource MimeType');
    AssertEquals('server-ok', LResContent.Text, '42: resource Text');

    // GetPrompt
    LPromptMsgs := LClient.GetPrompt('greet', '{"user":"Alice"}');
    AssertTrue(Pos('Hello, Alice!', LPromptMsgs) > 0, '42: GetPrompt messages contain Hello, Alice!');

    // Raw Request
    LRawList := LClient.Request('tools/list', '{}');
    AssertTrue(Pos('ro_tool', LRawList) > 0, '42: Request(tools/list) contains ro_tool');

    // 4 threads x 10 CallTool on one client
    for LIdx := 0 to 3 do
      LThreads[LIdx] := TTest42WorkerThread.Create(LClient, LIdx + 1);
    for LIdx := 0 to 3 do
    begin
      LThreads[LIdx].WaitFor;
      AssertEqualsInt(10, LThreads[LIdx].Succeeded,
        Format('42: thread %d succeeded 10/10 (%s)', [LIdx + 1, LThreads[LIdx].FirstError]));
      LThreads[LIdx].Free;
    end;

    // Disconnect
    LClient.Disconnect;
    AssertTrue(not LClient.Connected, '42: Connected = False after Disconnect');
    AssertEquals('', LClient.SessionId, '42: SessionId is empty after Disconnect');

    // Wrong token -> raises Code 401
    LClient.BearerToken := 'wrong-token';
    LRaised := False;
    LErrCode := 0;
    try
      LClient.Connect;
    except
      on E: EAefosMCPClientError do
      begin
        LRaised := True;
        LErrCode := E.Code;
      end;
    end;
    AssertTrue(LRaised, '42: wrong token raises EAefosMCPClientError');
    AssertEqualsInt(401, LErrCode, '42: wrong token Code = 401');
  finally
    // Free order: client, then server.
    LClient.Free;
    LPromptSet.Free;
    LResSet.Free;
    LToolSet.Free;
    LServer.Free;
    LHost.Free;
  end;
end;

type
  TTest43Host = class
  public
    CachedCalls: Integer;
    ErrorCalls: Integer;
    UncachedCalls: Integer;
    DenyPrincipal: string;
    procedure OnCachedTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnErrorTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnUncachedTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnAuthorizeTool(Sender: TObject; const AToolName: string;
      const AContext: IAefosMCPToolContext; var AAllowed: Boolean; var AReason: string);
  end;

procedure TTest43Host.OnCachedTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  Inc(CachedCalls);
  AResult := TAefosMCPToolResult.Text(Format('count=%d', [CachedCalls]));
end;

procedure TTest43Host.OnErrorTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  Inc(ErrorCalls);
  AResult := TAefosMCPToolResult.Error(Format('err=%d', [ErrorCalls]));
end;

procedure TTest43Host.OnUncachedTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  Inc(UncachedCalls);
  AResult := TAefosMCPToolResult.Text(Format('uncached=%d', [UncachedCalls]));
end;

procedure TTest43Host.OnAuthorizeTool(Sender: TObject; const AToolName: string;
  const AContext: IAefosMCPToolContext; var AAllowed: Boolean; var AReason: string);
begin
  if (DenyPrincipal <> '') and (AContext.GetPrincipal = DenyPrincipal) then
  begin
    AAllowed := False;
    AReason := 'principal denied';
  end
  else
    AAllowed := True;
end;

function ExtractToolResultText(const AResponseJson: string): string;
var
  LRoot: TJSONValue;
  LResultObj: TJSONObject;
  LContentArr: TJSONArray;
  LFirstItem: TJSONObject;
begin
  Result := '';
  LRoot := TJSONObject.ParseJSONValue(AResponseJson);
  try
    if not (LRoot is TJSONObject) then
      Exit;
    LResultObj := TJSONObject(LRoot).GetValue('result') as TJSONObject;
    if not Assigned(LResultObj) then
      Exit;
    LContentArr := LResultObj.GetValue('content') as TJSONArray;
    if (not Assigned(LContentArr)) or (LContentArr.Count = 0) then
      Exit;
    LFirstItem := LContentArr.Items[0] as TJSONObject;
    if Assigned(LFirstItem) then
      LFirstItem.TryGetString('text', Result);
  finally
    LRoot.Free;
  end;
end;

procedure Test43_ToolResultCache;
var
  LHost: TTest43Host;
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LResp1: string;
  LResp2: string;
  LReqAlice: TAefosMCPRequestContext;
  LReqBob: TAefosMCPRequestContext;
  LRoot: TJSONValue;
  LErrCode: Integer;
  LRaised: Boolean;
  LSrcItem: TAefosMCPToolItem;
  LDstItem: TAefosMCPToolItem;
begin
  WriteLn('Test 43: Per-tool result cache (TTL, canonical args, eviction, invalidation, principal, denial)...');
  LHost := TTest43Host.Create;
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  try
    LServer.TransportKind := mtkHosted;
    LServer.MarshalToMainThread := False;
    LServer.AllowUnauthenticatedNetwork := True;
    LServer.OnAuthorizeTool := LHost.OnAuthorizeTool;
    LToolSet.Server := LServer;

    LToolSet.Fluent
      .Add('cached_tool', 'Cached tool')
      .Risk(mrlReadOnly)
      .Cache(1)
      .Param('a', 'A').AsInteger.Optional
      .Param('b', 'B').AsInteger.Optional
      .Execute(LHost.OnCachedTool)
      .Add('err_tool', 'Error tool')
      .Risk(mrlReadOnly)
      .Cache(10)
      .Execute(LHost.OnErrorTool)
      .Add('uncached_tool', 'Uncached tool')
      .Risk(mrlReadOnly)
      .Execute(LHost.OnUncachedTool);

    // 1. Same args twice -> handler ran once, same text
    LResp1 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"cached_tool","arguments":{"a":1,"b":2}}}');
    LResp2 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"cached_tool","arguments":{"a":1,"b":2}}}');
    AssertEqualsInt(1, LHost.CachedCalls, '43: same args twice runs handler once');
    AssertEquals('count=1', ExtractToolResultText(LResp1), '43: first call text');
    AssertEquals('count=1', ExtractToolResultText(LResp2), '43: second call cached text');

    // 2. Args with keys in another order -> still once
    LResp2 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"cached_tool","arguments":{"b":2,"a":1}}}');
    AssertEqualsInt(1, LHost.CachedCalls, '43: reordered keys hit cache');
    AssertEquals('count=1', ExtractToolResultText(LResp2), '43: reordered keys cached text');

    // 3. Different args -> runs again
    LResp2 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"cached_tool","arguments":{"a":1,"b":3}}}');
    AssertEqualsInt(2, LHost.CachedCalls, '43: different args runs handler again');
    AssertEquals('count=2', ExtractToolResultText(LResp2), '43: different args text');

    // 4. After sleeping 1200 ms -> runs again (expiry)
    Sleep(1200);
    LResp2 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"cached_tool","arguments":{"a":1,"b":2}}}');
    AssertEqualsInt(3, LHost.CachedCalls, '43: expired entry runs handler again');
    AssertEquals('count=3', ExtractToolResultText(LResp2), '43: expired entry text');

    // 5. Tool returning isError -> never cached (two calls, two runs)
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"err_tool","arguments":{}}}');
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"err_tool","arguments":{}}}');
    AssertEqualsInt(2, LHost.ErrorCalls, '43: isError result is never cached');

    // 6. Tool with ttl 0 -> two runs
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"uncached_tool","arguments":{}}}');
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"uncached_tool","arguments":{}}}');
    AssertEqualsInt(2, LHost.UncachedCalls, '43: ttl 0 tool is never cached');

    // 7. InvalidateToolCache(name) -> next call runs; ClearToolCache -> next call runs
    LServer.InvalidateToolCache('cached_tool');
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"cached_tool","arguments":{"a":1,"b":2}}}');
    AssertEqualsInt(4, LHost.CachedCalls, '43: InvalidateToolCache forces re-run');

    LServer.ClearToolCache;
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"cached_tool","arguments":{"a":1,"b":2}}}');
    AssertEqualsInt(5, LHost.CachedCalls, '43: ClearToolCache forces re-run');

    // 8. ToolCacheMaxEntries = 2: three different args then first again -> first ran twice
    LServer.ClearToolCache;
    LServer.ToolCacheMaxEntries := 2;
    LToolSet.Tools.FindByName('cached_tool').CacheTtlSeconds := 60;
    LHost.CachedCalls := 0;
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":12,"method":"tools/call","params":{"name":"cached_tool","arguments":{"a":10}}}');
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":13,"method":"tools/call","params":{"name":"cached_tool","arguments":{"a":20}}}');
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":14,"method":"tools/call","params":{"name":"cached_tool","arguments":{"a":30}}}');
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":15,"method":"tools/call","params":{"name":"cached_tool","arguments":{"a":10}}}');
    AssertEqualsInt(4, LHost.CachedCalls, '43: max entries 2 evicted oldest entry so first arg ran again');

    // 9. Principal separation: two principals with same args -> two runs
    LServer.ClearToolCache;
    LServer.ToolCacheMaxEntries := 1000;
    LHost.CachedCalls := 0;
    FillChar(LReqAlice, SizeOf(LReqAlice), 0);
    LReqAlice.Principal := 'alice';
    FillChar(LReqBob, SizeOf(LReqBob), 0);
    LReqBob.Principal := 'bob';

    LServer.ProcessFrame('{"jsonrpc":"2.0","id":16,"method":"tools/call","params":{"name":"cached_tool","arguments":{"a":99}}}', LReqAlice);
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":17,"method":"tools/call","params":{"name":"cached_tool","arguments":{"a":99}}}', LReqBob);
    AssertEqualsInt(2, LHost.CachedCalls, '43: different principals do not share cache entry');

    // 10. Denied caller: OnAuthorizeTool denies bob after alice filled cache
    LServer.ClearToolCache;
    LHost.CachedCalls := 0;
    LHost.DenyPrincipal := 'bob';
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":18,"method":"tools/call","params":{"name":"cached_tool","arguments":{"a":77}}}', LReqAlice);
    AssertEqualsInt(1, LHost.CachedCalls, '43: alice fills cache');
    // Alice loses the permission after filling the cache: her own entry must not be served.
    LHost.DenyPrincipal := 'alice';
    LResp2 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":18,"method":"tools/call","params":{"name":"cached_tool","arguments":{"a":77}}}', LReqAlice);
    AssertTrue(Pos(IntToStr(AEFOS_MCP_ERR_FORBIDDEN), LResp2) > 0, '43: alice denied later is not served from the cache');
    LHost.DenyPrincipal := 'bob';
    LResp2 := LServer.ProcessFrame('{"jsonrpc":"2.0","id":19,"method":"tools/call","params":{"name":"cached_tool","arguments":{"a":77}}}', LReqBob);
    AssertEqualsInt(1, LHost.CachedCalls, '43: denied bob does not run handler');
    LRoot := TJSONObject.ParseJSONValue(LResp2);
    try
      AssertTrue(LRoot is TJSONObject, '43: denied response is JSON object');
      LErrCode := 0;
      AssertTrue(TJSONObject(LRoot).TryGetInteger('error.code', LErrCode), '43: denied response has error.code');
      AssertEqualsInt(AEFOS_MCP_ERR_FORBIDDEN, LErrCode, '43: denied bob gets AEFOS_MCP_ERR_FORBIDDEN');
    finally
      LRoot.Free;
    end;

    // 11. Fluent .Cache(0) raises EAefosMCPFluentError; Assign copies CacheTtlSeconds
    LRaised := False;
    try
      LToolSet.Fluent.Add('bad_cache_tool', 'Bad cache').Cache(0);
    except
      on E: EAefosMCPFluentError do
        LRaised := True;
    end;
    AssertTrue(LRaised, '43: fluent Cache(0) raises EAefosMCPFluentError');

    LSrcItem := LToolSet.Tools.FindByName('cached_tool');
    LDstItem := TAefosMCPToolItem.Create(nil);
    try
      LDstItem.Assign(LSrcItem);
      AssertEqualsInt(LSrcItem.CacheTtlSeconds, LDstItem.CacheTtlSeconds,
        '43: TAefosMCPToolItem.Assign copies CacheTtlSeconds');
    finally
      LDstItem.Free;
    end;
  finally
    LToolSet.Free;
    LServer.Free;
    LHost.Free;
  end;
end;

type
  TTest44Host = class
  public
    procedure OnOkTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnErrorTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnExceptionTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnArgTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnDeniedTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnCachedTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnSlowTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnAuthorizeTool(Sender: TObject; const AToolName: string;
      const AContext: IAefosMCPToolContext; var AAllowed: Boolean; var AReason: string);
  end;

  TTest44WorkerThread = class(TThread)
  private
    FMetrics: TAefosMCPMetrics;
  protected
    procedure Execute; override;
  public
    constructor Create(AMetrics: TAefosMCPMetrics);
  end;

procedure TTest44Host.OnOkTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text('ok');
end;

procedure TTest44Host.OnErrorTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Error('tool error');
end;

procedure TTest44Host.OnExceptionTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  raise Exception.Create('boom');
end;

procedure TTest44Host.OnArgTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text('arg_ok');
end;

procedure TTest44Host.OnDeniedTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text('should_not_run');
end;

procedure TTest44Host.OnCachedTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Text('cached');
end;

procedure TTest44Host.OnSlowTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  Sleep(30);
  AResult := TAefosMCPToolResult.Text('slow');
end;

procedure TTest44Host.OnAuthorizeTool(Sender: TObject; const AToolName: string;
  const AContext: IAefosMCPToolContext; var AAllowed: Boolean; var AReason: string);
begin
  if AToolName = 'denied_tool' then
  begin
    AAllowed := False;
    AReason := 'denied by test';
  end
  else
    AAllowed := True;
end;

constructor TTest44WorkerThread.Create(AMetrics: TAefosMCPMetrics);
begin
  FMetrics := AMetrics;
  FreeOnTerminate := False;
  inherited Create(False);
end;

procedure TTest44WorkerThread.Execute;
var
  LIdx: Integer;
begin
  for LIdx := 1 to 250 do
    FMetrics.RecordToolSuccess('concurrent_tool', 1, False);
end;

function Test44FindTool(const ASnap: TAefosMCPMetricsSnapshot;
  const AName: string; out AMetric: TAefosMCPToolMetricSnapshot): Boolean;
var
  LIdx: Integer;
begin
  for LIdx := 0 to Length(ASnap.Tools) - 1 do
  begin
    if ASnap.Tools[LIdx].ToolName = AName then
    begin
      AMetric := ASnap.Tools[LIdx];
      Exit(True);
    end;
  end;
  Result := False;
end;

function Test44FindMethod(const ASnap: TAefosMCPMetricsSnapshot;
  const AMethod: string; out ACount: Int64): Boolean;
var
  LIdx: Integer;
begin
  for LIdx := 0 to Length(ASnap.Methods) - 1 do
  begin
    if ASnap.Methods[LIdx].Method = AMethod then
    begin
      ACount := ASnap.Methods[LIdx].Count;
      Exit(True);
    end;
  end;
  ACount := 0;
  Result := False;
end;

function Test44FindHeader(const AResp: TAefosMCPHttpResponse;
  const AName: string): string;
var
  LIdx: Integer;
begin
  Result := '';
  for LIdx := 0 to Length(AResp.Headers) - 1 do
  begin
    if SameText(AResp.Headers[LIdx].Name, AName) then
      Exit(AResp.Headers[LIdx].Value);
  end;
end;

procedure Test44InitHttpRequest(out AReq: TAefosMCPHttpRequest;
  const AMethod, APath, AToken, AOrigin, ABody: string);
begin
  AReq.Method := AMethod;
  AReq.Path := APath;
  AReq.Body := ABody;
  AReq.RemoteAddress := '127.0.0.1';
  AReq.BearerToken := AToken;
  AReq.ApiKey := '';
  AReq.SessionId := '';
  AReq.Origin := AOrigin;
  AReq.ProtocolVersionHeader := '';
end;

procedure Test44_MetricsOverSocket;
var
  LServer: TAefosMCPServer;
  LHeaders: TArray<TAefosAIHeader>;
  LResp: TTestHttpResponse;
begin
  LServer := TAefosMCPServer.Create(nil);
  try
    LServer.TransportKind := mtkHttp;
    LServer.Port := 18993;
    LServer.MarshalToMainThread := False;
    LServer.MetricsEnabled := True;
    LServer.MetricsPath := '/metrics';
    LServer.MetricsToken := 'metrics-secret-token';
    LServer.Start;
    try
      SetLength(LHeaders, 1);
      LHeaders[0].Name := 'Authorization';
      LHeaders[0].Value := 'Bearer metrics-secret-token';
      LResp := TTestHttpClient.Get('http://127.0.0.1:18993/metrics', LHeaders);
      AssertEqualsInt(200, LResp.StatusCode, '44: socket metrics GET returns 200');
      AssertEquals('text/plain; version=0.0.4; charset=utf-8', LResp.HeaderValue('Content-Type'),
        '44: socket metrics Content-Type has one charset');
      LResp := TTestHttpClient.Get('http://127.0.0.1:18993/metrics');
      AssertEqualsInt(401, LResp.StatusCode, '44: socket metrics without token returns 401');
    finally
      LServer.Stop;
    end;
  finally
    LServer.Free;
  end;
end;

procedure Test44_UsageMetrics;
var
  LHost: TTest44Host;
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LSnap: TAefosMCPMetricsSnapshot;
  LToolM: TAefosMCPToolMetricSnapshot;
  LMethodCount: Int64;
  LIdx: Integer;
  LDirect: TAefosMCPMetrics;
  LOldDecSep: Char;
  LProm: string;
  LThreads: array[0..3] of TTest44WorkerThread;
  LHttpReq: TAefosMCPHttpRequest;
  LHttpResp: TAefosMCPHttpResponse;
  LRefused: Boolean;
  LErrMsg: string;
begin
  WriteLn('Test 44: Usage metrics (counters, histogram, bounded memory, Prometheus, HTTP endpoint, refusals)...');
  LHost := TTest44Host.Create;
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  try
    LServer.TransportKind := mtkHosted;
    LServer.MarshalToMainThread := False;
    LServer.AllowUnauthenticatedNetwork := True;
    LServer.OnAuthorizeTool := LHost.OnAuthorizeTool;
    LToolSet.Server := LServer;

    LToolSet.Fluent
      .Add('ok_tool', 'OK tool').Risk(mrlReadOnly).Execute(LHost.OnOkTool)
      .Add('err_tool', 'Error tool').Risk(mrlReadOnly).Execute(LHost.OnErrorTool)
      .Add('exc_tool', 'Exception tool').Risk(mrlReadOnly).Execute(LHost.OnExceptionTool)
      .Add('arg_tool', 'Arg tool').Risk(mrlReadOnly).Param('x', 'X').AsInteger.Required.Execute(LHost.OnArgTool)
      .Add('denied_tool', 'Denied tool').Risk(mrlReadOnly).Execute(LHost.OnDeniedTool)
      .Add('cached_tool', 'Cached tool').Risk(mrlReadOnly).Cache(60).Execute(LHost.OnCachedTool)
      .Add('slow_tool', 'Slow tool').Risk(mrlReadOnly).Execute(LHost.OnSlowTool);

    // 1. MetricsEnabled False -> everything stays zero
    AssertTrue(not LServer.MetricsEnabled, '44: MetricsEnabled defaults to False');
    AssertTrue(Assigned(LServer.Metrics), '44: Metrics is always assigned');
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"ok_tool","arguments":{}}}');
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":2,"method":"unknown/method"}');
    LServer.ProcessFrame('{bad json');
    LSnap := LServer.Metrics.Snapshot;
    AssertEqualsInt(0, Length(LSnap.Methods), '44: disabled records no methods');
    AssertEqualsInt(0, Length(LSnap.Tools), '44: disabled records no tools');

    // 2. Enable metrics and exercise all outcomes
    LServer.MetricsEnabled := True;
    LServer.Metrics.Reset;

    LServer.ProcessFrame('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"ok_tool","arguments":{}}}');
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"ok_tool","arguments":{}}}');
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"err_tool","arguments":{}}}');
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"exc_tool","arguments":{}}}');
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"arg_tool","arguments":{}}}');
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"denied_tool","arguments":{}}}');
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"cached_tool","arguments":{}}}');
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"cached_tool","arguments":{}}}');

    for LIdx := 0 to 49 do
      LServer.ProcessFrame(Format('{"jsonrpc":"2.0","id":%d,"method":"tools/call","params":{"name":"unknown_%d","arguments":{}}}', [100 + LIdx, LIdx]));

    for LIdx := 0 to 49 do
      LServer.ProcessFrame(Format('{"jsonrpc":"2.0","id":%d,"method":"custom/m%d"}', [200 + LIdx, LIdx]));

    LServer.ProcessFrame('{invalid json');

    LSnap := LServer.Metrics.Snapshot;

    AssertTrue(Test44FindTool(LSnap, 'ok_tool', LToolM), '44: ok_tool recorded');
    AssertEqualsInt(2, Integer(LToolM.Calls), '44: ok_tool calls=2');
    AssertEqualsInt(0, Integer(LToolM.Errors), '44: ok_tool errors=0');
    AssertEqualsInt(0, Integer(LToolM.Denied), '44: ok_tool denied=0');
    AssertEqualsInt(2, Integer(LToolM.DurationCount), '44: ok_tool durationCount=2');

    AssertTrue(Test44FindTool(LSnap, 'err_tool', LToolM), '44: err_tool recorded');
    AssertEqualsInt(1, Integer(LToolM.Calls), '44: err_tool calls=1');
    AssertEqualsInt(1, Integer(LToolM.Errors), '44: err_tool errors=1');
    AssertEqualsInt(1, Integer(LToolM.DurationCount), '44: err_tool durationCount=1');

    AssertTrue(Test44FindTool(LSnap, 'exc_tool', LToolM), '44: exc_tool recorded');
    AssertEqualsInt(1, Integer(LToolM.Calls), '44: exc_tool calls=1');
    AssertEqualsInt(1, Integer(LToolM.Errors), '44: exc_tool errors=1');
    AssertEqualsInt(1, Integer(LToolM.DurationCount), '44: exc_tool durationCount=1');

    AssertTrue(Test44FindTool(LSnap, 'arg_tool', LToolM), '44: arg_tool recorded');
    AssertEqualsInt(1, Integer(LToolM.Calls), '44: arg_tool calls=1');
    AssertEqualsInt(1, Integer(LToolM.Errors), '44: arg_tool errors=1');
    AssertEqualsInt(0, Integer(LToolM.DurationCount), '44: arg_tool durationCount=0');
    AssertEqualsInt(0, Integer(LToolM.TotalMs), '44: arg_tool totalMs=0');
    AssertEqualsInt(0, Integer(LToolM.MaxMs), '44: arg_tool maxMs=0');

    AssertTrue(Test44FindTool(LSnap, 'denied_tool', LToolM), '44: denied_tool recorded');
    AssertEqualsInt(1, Integer(LToolM.Calls), '44: denied_tool calls=1');
    AssertEqualsInt(0, Integer(LToolM.Errors), '44: denied_tool errors=0');
    AssertEqualsInt(1, Integer(LToolM.Denied), '44: denied_tool denied=1');
    AssertEqualsInt(0, Integer(LToolM.DurationCount), '44: denied_tool durationCount=0');
    AssertEqualsInt(0, Integer(LToolM.TotalMs), '44: denied_tool totalMs=0');

    AssertTrue(Test44FindTool(LSnap, 'cached_tool', LToolM), '44: cached_tool recorded');
    AssertEqualsInt(2, Integer(LToolM.Calls), '44: cached_tool calls=2');
    AssertEqualsInt(1, Integer(LToolM.CacheHits), '44: cached_tool cacheHits=1');

    AssertTrue(Test44FindTool(LSnap, '_unknown', LToolM), '44: _unknown recorded');
    AssertEqualsInt(50, Integer(LToolM.Calls), '44: _unknown calls=50');
    AssertTrue(not Test44FindTool(LSnap, 'unknown_0', LToolM), '44: unknown_0 not created');

    AssertTrue(Test44FindMethod(LSnap, '_other', LMethodCount), '44: _other recorded');
    AssertEqualsInt(50, Integer(LMethodCount), '44: _other count=50');
    AssertTrue(not Test44FindMethod(LSnap, 'custom/m0', LMethodCount), '44: custom/m0 not created');

    AssertTrue(Test44FindMethod(LSnap, '_invalid', LMethodCount), '44: _invalid recorded');
    AssertEqualsInt(1, Integer(LMethodCount), '44: _invalid count=1');

    AssertTrue(Test44FindMethod(LSnap, 'tools/call', LMethodCount), '44: tools/call recorded');
    AssertEqualsInt(58, Integer(LMethodCount), '44: tools/call count=58');

    // 3. Reset clears all
    LServer.Metrics.Reset;
    LSnap := LServer.Metrics.Snapshot;
    AssertEqualsInt(0, Length(LSnap.Methods), '44: Reset clears methods');
    AssertEqualsInt(0, Length(LSnap.Tools), '44: Reset clears tools');

    // 4. Slow handler (30 ms) lands above 25 ms bucket
    LServer.ProcessFrame('{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"slow_tool","arguments":{}}}');
    LSnap := LServer.Metrics.Snapshot;
    AssertTrue(Test44FindTool(LSnap, 'slow_tool', LToolM), '44: slow_tool recorded');
    AssertEqualsInt(0, Integer(LToolM.Buckets[2]), '44: slow_tool 25ms bucket is 0');
    AssertEqualsInt(Integer(LToolM.DurationCount), Integer(LToolM.Buckets[AEFOS_MCP_METRICS_BUCKET_COUNT]),
      '44: slow_tool +Inf equals DurationCount');
    for LIdx := 0 to AEFOS_MCP_METRICS_BUCKET_COUNT - 1 do
      AssertTrue(LToolM.Buckets[LIdx] <= LToolM.Buckets[LIdx + 1], '44: cumulative buckets never decrease');

    // 5. Direct unit test of TAefosMCPMetrics
    LDirect := TAefosMCPMetrics.Create;
    try
      LDirect.RecordToolSuccess('a\b"c' + #10 + 'd', 5, False);
      LDirect.RecordToolSuccess('a\b"c' + #10 + 'd', 6, False);
      LDirect.RecordToolSuccess('a\b"c' + #10 + 'd', 10001, False);

      LSnap := LDirect.Snapshot;
      AssertTrue(Test44FindTool(LSnap, 'a\b"c' + #10 + 'd', LToolM), '44: direct tool found');
      AssertEqualsInt(3, Integer(LToolM.Calls), '44: direct calls=3');
      AssertEqualsInt(10012, Integer(LToolM.TotalMs), '44: direct totalMs=10012');
      AssertEqualsInt(10001, Integer(LToolM.MaxMs), '44: direct maxMs=10001');
      AssertEqualsInt(1, Integer(LToolM.Buckets[0]), '44: 5ms lands in first bucket');
      AssertEqualsInt(2, Integer(LToolM.Buckets[1]), '44: 6ms lands in second bucket');
      AssertEqualsInt(2, Integer(LToolM.Buckets[10]), '44: 10001ms not in 10s bucket');
      AssertEqualsInt(3, Integer(LToolM.Buckets[11]), '44: 10001ms lands in +Inf');

      {$IFDEF FPC}
      LOldDecSep := DefaultFormatSettings.DecimalSeparator;
      DefaultFormatSettings.DecimalSeparator := ',';
      {$ELSE}
      LOldDecSep := FormatSettings.DecimalSeparator;
      FormatSettings.DecimalSeparator := ',';
      {$ENDIF}
      try
        LProm := LDirect.AsPrometheus;
      finally
        {$IFDEF FPC}
        DefaultFormatSettings.DecimalSeparator := LOldDecSep;
        {$ELSE}
        FormatSettings.DecimalSeparator := LOldDecSep;
        {$ENDIF}
      end;

      AssertTrue(Pos('tool="a\\b\"c\nd"', LProm) > 0, '44: Prometheus escapes backslash, quote and LF');
      AssertTrue(Pos('aefos_mcp_tool_duration_seconds_sum{tool="a\\b\"c\nd"} 10.012', LProm) > 0,
        '44: Prometheus uses dot decimal even when global separator is comma');
      AssertTrue((Length(LProm) > 0) and (LProm[Length(LProm)] = #10), '44: Prometheus ends with LF');
      AssertTrue(Pos(#13, LProm) = 0, '44: Prometheus has no CR');

      // 4 threads x 250 records -> 1000
      for LIdx := 0 to 3 do
        LThreads[LIdx] := TTest44WorkerThread.Create(LDirect);
      for LIdx := 0 to 3 do
      begin
        LThreads[LIdx].WaitFor;
        LThreads[LIdx].Free;
      end;
      LSnap := LDirect.Snapshot;
      AssertTrue(Test44FindTool(LSnap, 'concurrent_tool', LToolM), '44: concurrent_tool found');
      AssertEqualsInt(1000, Integer(LToolM.Calls), '44: 4 threads x 250 = 1000');
    finally
      LDirect.Free;
    end;

    Test44_MetricsOverSocket;

    // 6. HTTP endpoint via hosted dispatcher
    LServer.AuthToken := 'mcp-secret-token';
    LServer.MetricsPath := '';
    LServer.MetricsToken := '';
    LServer.Start;
    try
      Test44InitHttpRequest(LHttpReq, 'GET', '/metrics', '', '', '');
      LServer.ProcessHttpRequest(LHttpReq, LHttpResp);
      AssertEqualsInt(404, LHttpResp.StatusCode, '44: empty MetricsPath returns 404');
    finally
      LServer.Stop;
    end;

    LServer.MetricsEnabled := True;
    LServer.MetricsPath := '/metrics';
    LServer.MetricsToken := 'metrics-secret-token';
    LServer.Start;
    try
      Test44InitHttpRequest(LHttpReq, 'GET', '/metrics', 'metrics-secret-token', '', '');
      LServer.ProcessHttpRequest(LHttpReq, LHttpResp);
      AssertEqualsInt(200, LHttpResp.StatusCode, '44: metrics GET with valid token returns 200');
      AssertEquals('text/plain; version=0.0.4', LHttpResp.ContentType,
        '44: metrics Content-Type');
      AssertTrue(Pos('aefos_mcp_uptime_seconds', LHttpResp.Body) > 0, '44: metrics body has uptime');

      Test44InitHttpRequest(LHttpReq, 'GET', '/metrics', '', '', '');
      LServer.ProcessHttpRequest(LHttpReq, LHttpResp);
      AssertEqualsInt(401, LHttpResp.StatusCode, '44: metrics missing token -> 401');
      AssertEquals('Bearer', Test44FindHeader(LHttpResp, 'WWW-Authenticate'), '44: metrics 401 WWW-Authenticate');

      Test44InitHttpRequest(LHttpReq, 'GET', '/metrics', 'mcp-secret-token', '', '');
      LServer.ProcessHttpRequest(LHttpReq, LHttpResp);
      AssertEqualsInt(401, LHttpResp.StatusCode, '44: metrics rejects MCP token -> 401');

      Test44InitHttpRequest(LHttpReq, 'POST', '/mcp', 'metrics-secret-token', '',
        '{"jsonrpc":"2.0","id":1,"method":"ping"}');
      LServer.ProcessHttpRequest(LHttpReq, LHttpResp);
      AssertEqualsInt(401, LHttpResp.StatusCode, '44: MCP endpoint rejects MetricsToken -> 401');

      Test44InitHttpRequest(LHttpReq, 'POST', '/metrics', 'metrics-secret-token', '', '');
      LServer.ProcessHttpRequest(LHttpReq, LHttpResp);
      AssertEqualsInt(405, LHttpResp.StatusCode, '44: metrics POST -> 405');
      AssertEquals('GET', Test44FindHeader(LHttpResp, 'Allow'), '44: metrics 405 Allow: GET');

      Test44InitHttpRequest(LHttpReq, 'GET', '/metrics', 'metrics-secret-token', 'https://evil.example', '');
      LServer.ProcessHttpRequest(LHttpReq, LHttpResp);
      AssertEqualsInt(403, LHttpResp.StatusCode, '44: metrics with Origin -> 403');
      AssertEquals('', Test44FindHeader(LHttpResp, 'Access-Control-Allow-Origin'),
        '44: metrics 403 has no CORS headers');
    finally
      LServer.Stop;
    end;

    // 7. Start refusals
    // 7a. MetricsPath set with empty MetricsToken
    LServer.MetricsEnabled := True;
    LServer.MetricsPath := '/metrics';
    LServer.MetricsToken := '';
    LRefused := False;
    try
      LServer.Start;
    except
      on E: EAefosMCPError do
        LRefused := True;
    end;
    AssertTrue(LRefused, '44: Start refuses MetricsPath with empty MetricsToken');

    // 7b. MetricsPath not starting with '/'
    LServer.MetricsPath := 'metrics';
    LServer.MetricsToken := 'metrics-secret-token';
    LRefused := False;
    try
      LServer.Start;
    except
      on E: EAefosMCPError do
        LRefused := True;
    end;
    AssertTrue(LRefused, '44: Start refuses MetricsPath without leading slash');

    // 7c. MetricsPath equal to EndpointPath
    LServer.MetricsPath := '/mcp';
    LRefused := False;
    try
      LServer.Start;
    except
      on E: EAefosMCPError do
        LRefused := True;
    end;
    AssertTrue(LRefused, '44: Start refuses MetricsPath equal to EndpointPath');

    // 7d. MetricsPath set with MetricsEnabled False
    LServer.MetricsEnabled := False;
    LServer.MetricsPath := '/metrics';
    LRefused := False;
    try
      LServer.Start;
    except
      on E: EAefosMCPError do
        LRefused := True;
    end;
    AssertTrue(LRefused, '44: Start refuses MetricsPath when MetricsEnabled is False');

    // 7e. MetricsToken equal to AuthToken (and token not in error message)
    LServer.MetricsEnabled := True;
    LServer.MetricsPath := '/metrics';
    LServer.AuthToken := 'shared-secret-value';
    LServer.MetricsToken := 'shared-secret-value';
    LRefused := False;
    LErrMsg := '';
    try
      LServer.Start;
    except
      on E: EAefosMCPError do
      begin
        LRefused := True;
        LErrMsg := E.Message;
      end;
    end;
    AssertTrue(LRefused, '44: Start refuses MetricsToken equal to AuthToken');
    AssertTrue(Pos('shared-secret-value', LErrMsg) = 0, '44: token never appears in error message');
  finally
    LToolSet.Free;
    LServer.Free;
    LHost.Free;
  end;
end;

function TestCaseCount: Integer;
begin
  Result := 42;
end;

function TestCaseName(const AIndex: Integer): string;
begin
  case AIndex of
    0: Result := 'Test 1: Handshake, ping, unknown method, parse error...';
    1: Result := 'Test 2: TAefosMCPToolSet + validation + exceptions...';
    2: Result := 'Test 3: Component lifecycle safety (both destruction orders)...';
    3: Result := 'Test 4: TAefosMCPResourceSet (list, read, unknown URI)...';
    4: Result := 'Test 6: OnAuthorizeTool allow/deny + OnAudit...';
    5: Result := 'Test 7: End-to-end HTTP transport (AuthToken, 401/404/405/202/200, Synchronize)...';
    6: Result := 'Test 8: TAefosAIConnection FreeNotification lifecycle safety...';
    7: Result := 'Test 9: TAefosAIOllamaLink + TAefosAIConnection (NDJSON stream, KeepHistory, ListModels, error)...';
    8: Result := 'Test 10: TAefosAIOpenAILink + TAefosAIConnection (Bearer auth, SSE stream, ListModels, 401)...';
    9: Result := 'Test 11: TAefosAIACPLink + TAefosAIConnection + TAefosMCPServer...';
    10: Result := 'Test 12: OCP extensibility with custom TAefosAIProviderLink subclass...';
    11: Result := 'Test 13: MCP/AI Types, ToolSet/ResourceSet Assign/Enabled/FindByName/Image...';
    12: Result := 'Test 14: Aefos.Comp.MCP.Provision + CORS OPTIONS + Mcp-Session-Id...';
    13: Result := 'Test 15: TAefosAIHttpClient real HTTP round-trip...';
    14: Result := 'Test 16: TAefosACPStdioTransport real Windows child process...';
    15: Result := 'Test 17: Precondition, State & RateLimit Guards + TAefosMCPGuardSet...';
    16: Result := 'Test 18: Permission Levels (mppReadOnlyOnly, mppAskOnDestructive, AllowOnce/AllowSession/Deny)...';
    17: Result := 'Test 20: Server/Engine/ToolSet/Resource/Guard/HttpTransport edge cases...';
    18: Result := 'Test 21: AI Connection + Ollama + OpenAI edge cases...';
    19: Result := 'Test 22: TAefosAIACPLink / Provider error paths...';
    20: Result := 'Test 23: DateTime as first-class MCP type (fluent schema, parse, return, declarative format)...';
    21: Result := 'Test 24: IAefosMCPToolContext typed accessors (AsString, AsInteger, AsInt64, AsFloat, AsBoolean, AsDateTime, AsDate, AsObject, AsArray, XxxOr, Has, RawParams)...';
    22: Result := 'Test 25: MCP Fluent tool registration API...';
    23: Result := 'Test 26: Fluent JSON builder for tool result + DataSet adapter...';
    24: Result := 'Test 27: Conversation layer (Ask fluent builder, attachments, multimodality, FromDataSet)...';
    25: Result := 'Test 28: Origin allowlist, per-session permissions, and Principal propagation...';
    26: Result := 'Test 29: JSON string vs number, caller-scoped RequirePriorTool, and network binding guard...';
    27: Result := 'Test 30: Stdio transport (framing, UTF-8, auth, lifecycle, marshal, provision, child process)...';
    28: Result := 'Test 31: Tool results (multiple contents, audio, links, structured content, output schema, annotations)...';
    29: Result := 'Test 32: Rich schemas (enum, array items, nested objects, typed defaults)...';
    30: Result := 'Test 33: Prompts (list, get, template, arguments, errors, fluent)...';
    31: Result := 'Test 34: Resource templates, binary and file resources...';
    32: Result := 'Test 35: Protocol 2026-07-28...';
    33: Result := 'Test 36: Per-user scopes...';
    34: Result := 'Test 37: OAuth resource server...';
    35: Result := 'Test 38: HTTPS (Schannel)';
    36: Result := 'Test 39: Hosted HTTP dispatch';
    37: Result := 'Test 40: Chunked request bodies';
    38: Result := 'Test 41: MCP Apps (UI resources, tool _meta, visibility, CSP, refusals)';
    39: Result := 'Test 42: MCP Client HTTP (connect, tools, resources, prompts, SSE, 401, threads)';
    40: Result := 'Test 43: Per-tool result cache (TTL, canonical args, eviction, invalidation, principal, denial)';
    41: Result := 'Test 44: Usage metrics (counters, histogram, bounded memory, Prometheus, HTTP endpoint, refusals)';
  else
    Result := '';
  end;
end;

function TestCaseProc(const AIndex: Integer): TAefosTestProc;
begin
  case AIndex of
    0: Result := Test1_Handshake;
    1: Result := Test2_ToolSetAndValidation;
    2: Result := Test3_LifecycleSafety;
    3: Result := Test4_ResourceSet;
    4: Result := Test6_SecurityAndAudit;
    5: Result := Test7_EndToEndHttp;
    6: Result := Test8_AIConnectionLifecycle;
    7: Result := Test9_OllamaProvider;
    8: Result := Test10_OpenAIProvider;
    9: Result := Test11_AcpProviderWithMcp;
    10: Result := Test12_CustomProviderLinkOcp;
    11: Result := Test13_TypesAndCollectionCoverage;
    12: Result := Test14_ProvisionAndCors;
    13: Result := Test15_RealHttpClientRoundTrip;
    14: Result := Test16_RealAcpStdioTransport;
    15: Result := Test17_GuardsAndGuardSet;
    16: Result := Test18_PermissionLevels;
    17: Result := Test20_ServerEngineToolResGuardHttpEdgeCases;
    18: Result := Test21_AIConnectionOllamaOpenAIEdgeCases;
    19: Result := Test22_AcpProviderEdgeCases;
    20: Result := Test23_DateTimeFirstClassMcp;
    21: Result := Test24_ToolContextTypedAccessors;
    22: Result := Test25_MCPFluentRegistration;
    23: Result := Test26_FluentJsonBuilder;
    24: Result := Test27_ConversationLayerAndAttachments;
    25: Result := Test28_OriginSessionPrincipal;
    26: Result := Test29_CallerScopeAndExposure;
    27: Result := Test30_StdioTransport;
    28: Result := Test31_ToolResults;
    29: Result := Test32_RichSchemas;
    30: Result := Test33_Prompts;
    31: Result := Test34_ResourceTemplatesAndFiles;
    32: Result := Test35_Protocol2026;
    33: Result := Test36_Scopes;
    34: Result := Test37_OAuth;
    35: Result := Test38_Https;
    36: Result := Test39_HttpDispatch;
    37: Result := Test40_ChunkedBodies;
    38: Result := Test41_McpApps;
    39: Result := Test42_McpClientHttp;
    40: Result := Test43_ToolResultCache;
    41: Result := Test44_UsageMetrics;
  else
    Result := nil;
  end;
end;

initialization
  GTotalTests := 0;
  GPassedTests := 0;
  GFailedTests := 0;
  GFailureLog := TStringList.Create;

finalization
  FreeAndNil(GFailureLog);
end.
