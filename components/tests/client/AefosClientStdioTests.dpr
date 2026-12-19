program AefosClientStdioTests;

{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}
{$APPTYPE CONSOLE}
{$R+}

uses
  SysUtils,
  Classes,
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Server,
  Aefos.Comp.MCP.ToolSet,
  Aefos.Comp.MCP.Fluent,
  Aefos.Comp.MCP.Client;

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
  TStdioHost = class
  public
    procedure OnReadOnlyTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnErrorTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure OnRequiredIntTool(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
  end;

procedure TStdioHost.OnReadOnlyTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LMsg: string;
begin
  LMsg := AContext.StringOr('msg', 'default');
  AResult := TAefosMCPToolResult.Text('ok:' + LMsg);
  AResult.StructuredJson := '{"echo":"' + LMsg + '"}';
end;

procedure TStdioHost.OnErrorTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Error('stdio business error');
end;

procedure TStdioHost.OnRequiredIntTool(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LVal: Integer;
begin
  LVal := AContext.AsInteger('n');
  AResult := TAefosMCPToolResult.Text(IntToStr(LVal * 2));
end;

function IsServeStdioRequested: Boolean;
var
  LIdx: Integer;
begin
  Result := False;
  for LIdx := 1 to ParamCount do
  begin
    if SameText(ParamStr(LIdx), '--serve-stdio') then
      Exit(True);
  end;
end;

function IsFakeStdioRequested: Boolean;
var
  LIdx: Integer;
begin
  Result := False;
  for LIdx := 1 to ParamCount do
  begin
    if SameText(ParamStr(LIdx), '--fake-stdio') then
      Exit(True);
  end;
end;

procedure WriteFakeError(AReqId: Int64; const AMsg: string);
var
  LRespObj: TJSONObject;
  LErrObj: TJSONObject;
begin
  LRespObj := TJSONObject.Create;
  try
    LErrObj := TJSONObject.Create;
    LErrObj.AddPair('code', TJSONNumber.Create(-32000));
    LErrObj.AddPair('message', AMsg);
    LRespObj.AddPair('jsonrpc', '2.0');
    LRespObj.AddPair('id', TJSONNumber.Create(AReqId));
    LRespObj.AddPair('error', LErrObj);
    WriteLn(Output, LRespObj.ToJSON);
    Flush(Output);
  finally
    LRespObj.Free;
  end;
end;

function ReadAndCheckErrorReply(const AExpectedId: string; AExpectedCode: Integer): Boolean;
var
  LReplyLine: string;
  LVal: TJSONValue;
  LObj: TJSONObject;
  LId: string;
  LErrObj: TJSONObject;
  LCode: Int64;
begin
  Result := False;
  if Eof(Input) then
    Exit;
  ReadLn(Input, LReplyLine);
  LReplyLine := Trim(LReplyLine);
  if LReplyLine = '' then
    Exit;
  LVal := TJSONObject.ParseJSONValue(LReplyLine);
  if not Assigned(LVal) then
    Exit;
  try
    if not (LVal is TJSONObject) then
      Exit;
    LObj := TJSONObject(LVal);
    if (not LObj.TryGetString('id', LId)) or (LId <> AExpectedId) then
      Exit;
    LErrObj := LObj.GetObject('error', nil);
    if not Assigned(LErrObj) then
      Exit;
    if LErrObj.TryGetInt64('code', LCode) and (LCode = AExpectedCode) then
      Result := True;
  finally
    LVal.Free;
  end;
end;

function ReadAndCheckPingReply(const AExpectedId: string): Boolean;
var
  LReplyLine: string;
  LVal: TJSONValue;
  LObj: TJSONObject;
  LId: string;
begin
  Result := False;
  if Eof(Input) then
    Exit;
  ReadLn(Input, LReplyLine);
  LReplyLine := Trim(LReplyLine);
  if LReplyLine = '' then
    Exit;
  LVal := TJSONObject.ParseJSONValue(LReplyLine);
  if not Assigned(LVal) then
    Exit;
  try
    if not (LVal is TJSONObject) then
      Exit;
    LObj := TJSONObject(LVal);
    if (not LObj.TryGetString('id', LId)) or (LId <> AExpectedId) then
      Exit;
    if LObj.GetValue('result') is TJSONObject then
      Result := True;
  finally
    LVal.Free;
  end;
end;

procedure RunFakeStdioServer;
var
  LLine: string;
  LVal: TJSONValue;
  LObj: TJSONObject;
  LMethod: string;
  LIdVal: TJSONValue;
  LReqId: Int64;
  LParamsObj: TJSONObject;
  LProtocolVersion: string;
  LRespObj: TJSONObject;
  LResultObj: TJSONObject;
  LServerInfoObj: TJSONObject;
  LContentArr: TJSONArray;
  LContentItem: TJSONObject;
begin
  while not Eof(Input) do
  begin
    ReadLn(Input, LLine);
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

      if not LObj.TryGetString('method', LMethod) or (LMethod = '') then
        Continue;
      LIdVal := LObj.GetValue('id');
      if (not Assigned(LIdVal)) or (LIdVal is TJSONNull) then
        Continue;
      if not LObj.TryGetInt64('id', LReqId) then
        Continue;

      LProtocolVersion := AEFOS_MCP_PROTOCOL_VERSION;
      if LMethod = 'initialize' then
      begin
        LParamsObj := LObj.GetObject('params', nil);
        if Assigned(LParamsObj) then
          LProtocolVersion := LParamsObj.GetString('protocolVersion', AEFOS_MCP_PROTOCOL_VERSION);
      end;

      WriteLn(Output, 'not json at all');
      WriteLn(Output, '{"foo":1}');
      WriteLn(Output, '{"jsonrpc":"2.0","method":"notifications/message","params":{}}');
      WriteLn(Output, '{"jsonrpc":"2.0","id":"srv-2","method":"sampling/createMessage"}');
      Flush(Output);
      if not ReadAndCheckErrorReply('srv-2', AEFOS_MCP_ERR_METHOD_NOT_FOUND) then
      begin
        WriteFakeError(LReqId, 'bad ping reply');
        Exit;
      end;

      WriteLn(Output, '{"jsonrpc":"2.0","id":"srv-1","method":"ping"}');
      Flush(Output);
      if not ReadAndCheckPingReply('srv-1') then
      begin
        WriteFakeError(LReqId, 'bad ping reply');
        Exit;
      end;

      WriteLn(Output, Format('{"jsonrpc":"2.0","id":%d,"result":{"wrong":true}}', [LReqId + 1000]));

      LRespObj := TJSONObject.Create;
      try
        LRespObj.AddPair('jsonrpc', '2.0');
        LRespObj.AddPair('id', TJSONNumber.Create(LReqId));
        if LMethod = 'initialize' then
        begin
          LResultObj := TJSONObject.Create;
          LServerInfoObj := TJSONObject.Create;
          LServerInfoObj.AddPair('name', 'fake-stdio');
          LServerInfoObj.AddPair('version', '1.0.0');
          LResultObj.AddPair('protocolVersion', LProtocolVersion);
          LResultObj.AddPair('capabilities', TJSONObject.Create);
          LResultObj.AddPair('serverInfo', LServerInfoObj);
          LRespObj.AddPair('result', LResultObj);
        end
        else if LMethod = 'tools/call' then
        begin
          LResultObj := TJSONObject.Create;
          LContentArr := TJSONArray.Create;
          LContentItem := TJSONObject.Create;
          LContentItem.AddPair('type', 'text');
          LContentItem.AddPair('text', 'fake ok');
          LContentArr.AddElement(LContentItem);
          LResultObj.AddPair('content', LContentArr);
          LResultObj.AddPair('isError', TJSONBool.Create(False));
          LRespObj.AddPair('result', LResultObj);
        end
        else
          LRespObj.AddPair('result', TJSONObject.Create);

        WriteLn(Output, LRespObj.ToJSON);
        Flush(Output);
      finally
        LRespObj.Free;
      end;
    finally
      LVal.Free;
    end;
  end;
end;

procedure RunStdioServer;
var
  LHost: TStdioHost;
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
begin
  WriteLn(ErrOutput, 'aefos-stdio-server: diagnostic noise line on stderr');
  Flush(ErrOutput);

  LHost := TStdioHost.Create;
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  try
    LServer.TransportKind := mtkStdio;
    LServer.ServerName := 'StdioTestServer';
    LServer.ServerVersion := '1.0.0';
    LToolSet.Server := LServer;

    LToolSet.Fluent
      .Add('ro_tool', 'Read only tool')
      .Risk(mrlReadOnly)
      .Param('msg', 'Message').AsString.Optional
      .Execute(LHost.OnReadOnlyTool);

    LToolSet.Fluent
      .Add('err_tool', 'Error tool')
      .Risk(mrlWrite)
      .Execute(LHost.OnErrorTool);

    LToolSet.Fluent
      .Add('sum_double', 'Doubles required integer')
      .Risk(mrlReadOnly)
      .Param('n', 'Integer input').AsInteger.Required
      .Execute(LHost.OnRequiredIntTool);

    LServer.Start;
    LServer.RunUntilClosed;
  finally
    LToolSet.Free;
    LServer.Free;
    LHost.Free;
  end;
end;

procedure RunStdioClientTests;
var
  LClient: TAefosMCPClient;
  LBadClient: TAefosMCPClient;
  LTools: TArray<TAefosMCPClientTool>;
  LRes: TAefosMCPClientToolResult;
  LRaised: Boolean;
  LErrCode: Integer;
  LErrMsg: string;
begin
  LClient := TAefosMCPClient.Create(nil);
  LBadClient := TAefosMCPClient.Create(nil);
  try
    LClient.TransportKind := mctStdio;
    LClient.Command := ParamStr(0);
    LClient.Arguments := '--serve-stdio';
    LClient.TimeoutMs := 10000;

    LClient.Connect;
    AssertTrue(LClient.Connected, 'stdio: Connected = True');
    AssertEquals('StdioTestServer', LClient.ServerName, 'stdio: ServerName');
    AssertEquals('', LClient.SessionId, 'stdio: SessionId is empty');

    LTools := LClient.ListTools;
    AssertEqualsInt(3, Length(LTools), 'stdio: ListTools count = 3');

    LRes := LClient.CallTool('ro_tool', '{"msg":"stdio"}');
    AssertTrue(not LRes.IsError, 'stdio: ro_tool IsError = False');
    AssertEquals('ok:stdio', LRes.Text, 'stdio: ro_tool Text');
    AssertTrue(Pos('"echo"', LRes.StructuredJson) > 0, 'stdio: ro_tool StructuredJson');

    LRes := LClient.CallTool('err_tool', '{}');
    AssertTrue(LRes.IsError, 'stdio: err_tool IsError = True');
    AssertEquals('stdio business error', LRes.Text, 'stdio: err_tool Text');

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
    AssertTrue(LRaised, 'stdio: missing param raises EAefosMCPClientError');
    AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LErrCode, 'stdio: missing param Code = -32602');

    LClient.Disconnect;
    AssertTrue(not LClient.Connected, 'stdio: Connected = False after Disconnect');

    // Nonexistent command raises a clear error
    LBadClient.TransportKind := mctStdio;
    LBadClient.Command := 'nonexistent_aefos_mcp_binary_xyz_999.exe';
    LRaised := False;
    LErrMsg := '';
    try
      LBadClient.Connect;
    except
      on E: EAefosMCPClientError do
      begin
        LRaised := True;
        LErrMsg := E.Message;
      end;
    end;
    AssertTrue(LRaised, 'stdio: nonexistent command raises EAefosMCPClientError');
    AssertTrue(LErrMsg <> '', 'stdio: nonexistent command error message non-empty');
  finally
    LBadClient.Free;
    LClient.Free;
  end;
end;

procedure RunFakeStdioClientTests;
var
  LClient: TAefosMCPClient;
  LRes: TAefosMCPClientToolResult;
begin
  LClient := TAefosMCPClient.Create(nil);
  try
    LClient.TransportKind := mctStdio;
    LClient.Command := ParamStr(0);
    LClient.Arguments := '--fake-stdio';
    LClient.TimeoutMs := 10000;

    LClient.Connect;
    AssertTrue(LClient.Connected, 'fake-stdio: Connected = True');
    AssertEquals('fake-stdio', LClient.ServerName, 'fake-stdio: ServerName');
    AssertEquals('', LClient.SessionId, 'fake-stdio: SessionId is empty');

    LRes := LClient.CallTool('x', '{}');
    AssertTrue(not LRes.IsError, 'fake-stdio: CallTool(x) IsError = False');
    AssertEquals('fake ok', LRes.Text, 'fake-stdio: CallTool(x) Text');

    LClient.Disconnect;
    AssertTrue(not LClient.Connected, 'fake-stdio: Connected = False after Disconnect');
  finally
    LClient.Free;
  end;
end;

begin
  if IsServeStdioRequested then
  begin
    RunStdioServer;
    Exit;
  end;
  if IsFakeStdioRequested then
  begin
    RunFakeStdioServer;
    Exit;
  end;

  {$IFNDEF FPC}
  ReportMemoryLeaksOnShutdown := True;
  {$ENDIF}
  try
    RunStdioClientTests;
    RunFakeStdioClientTests;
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
end.
