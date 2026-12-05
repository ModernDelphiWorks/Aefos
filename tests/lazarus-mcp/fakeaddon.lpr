program fakeaddon;

{$mode delphiunicode}{$H+}

{
  A minimal stdio MCP server used ONLY by the addon-gateway proof
  (addongatewayproof). It is the "installed addon-MCP server" the gateway spawns:
  LF-delimited JSON-RPC 2.0 over stdin/stdout, answering initialize, tools/list
  (one tool, `ping`) and tools/call (`ping` -> a text result echoing its args).

  It also writes its own PID to the file named in ParamStr(1) on start, so the
  proof can assert the gateway KILLS this process at teardown (no orphan).

  stdout is the protocol channel: written via the raw handle (no Writeln) so
  nothing interleaves and no CRLF translation corrupts a frame. Diagnostics, if
  any, would go to stderr -- but there are none, to keep the stream clean.
}

uses
  Windows,
  SysUtils,
  Classes,
  Aefos.Compat.Json;

var
  GStdIn, GStdOut: THandle;

procedure SendFrame(const AJson: string);
var
  LBytes: TBytes;
  LWritten: DWORD;
  LTotal: Integer;
begin
  LBytes := TEncoding.UTF8.GetBytes(AJson + #10);
  LTotal := 0;
  while LTotal < Length(LBytes) do
  begin
    if not WriteFile(GStdOut, LBytes[LTotal], Length(LBytes) - LTotal,
      LWritten, nil) then
      Exit;
    if LWritten = 0 then
      Exit;
    Inc(LTotal, Integer(LWritten));
  end;
  FlushFileBuffers(GStdOut);
end;

function IdText(const AObj: TJSONObject): string;
var
  LId: TJSONValue;
begin
  Result := 'null';
  LId := AObj.GetValue('id');
  if LId is TJSONNumber then
    Result := TJSONNumber(LId).ToJSON
  else if LId is TJSONString then
    Result := '"' + TJSONString(LId).Value + '"';
end;

procedure Handle(const ALine: string);
var
  LRoot: TJSONValue;
  LObj: TJSONObject;
  LMethod, LId: string;
  LMethodVal: TJSONValue;
begin
  LRoot := TJSONObject.ParseJSONValue(ALine);
  try
    if not (LRoot is TJSONObject) then
      Exit;
    LObj := TJSONObject(LRoot);
    LMethodVal := LObj.GetValue('method');
    if not (LMethodVal is TJSONString) then
      Exit;
    LMethod := TJSONString(LMethodVal).Value;
    LId := IdText(LObj);
    if LMethod = 'initialize' then
      SendFrame('{"jsonrpc":"2.0","id":' + LId +
        ',"result":{"protocolVersion":"2025-06-18",' +
        '"capabilities":{"tools":{"listChanged":false}},' +
        '"serverInfo":{"name":"fakeaddon","version":"1.0.0"}}}')
    else if LMethod = 'notifications/initialized' then
      // no response
    else if LMethod = 'tools/list' then
      SendFrame('{"jsonrpc":"2.0","id":' + LId +
        ',"result":{"tools":[{"name":"ping",' +
        '"description":"Ping tool from the fake addon",' +
        '"inputSchema":{"type":"object","properties":' +
        '{"msg":{"type":"string"}}}}]}}')
    else if LMethod = 'tools/call' then
      SendFrame('{"jsonrpc":"2.0","id":' + LId +
        ',"result":{"content":[{"type":"text","text":"pong"}],' +
        '"structuredContent":{"ok":true},"isError":false}}')
    else
      SendFrame('{"jsonrpc":"2.0","id":' + LId +
        ',"error":{"code":-32601,"message":"method not found"}}');
  finally
    LRoot.Free;
  end;
end;

var
  LBuffer: TBytes;
  LChunk: array[0..4095] of Byte;
  LRead: DWORD;
  LIndex, LStart, LLineEnd, LOld: Integer;
  LLineBytes: TBytes;
  LLine: string;
begin
  GStdIn := GetStdHandle(STD_INPUT_HANDLE);
  GStdOut := GetStdHandle(STD_OUTPUT_HANDLE);
  if ParamCount >= 1 then
    try
      with TStringList.Create do
      try
        Text := IntToStr(GetCurrentProcessId);
        SaveToFile(ParamStr(1));
      finally
        Free;
      end;
    except
    end;

  SetLength(LBuffer, 0);
  while True do
  begin
    if not ReadFile(GStdIn, LChunk[0], Length(LChunk), LRead, nil) then
      Break;
    if LRead = 0 then
      Break; // EOF: parent closed stdin
    LOld := Length(LBuffer);
    SetLength(LBuffer, LOld + Integer(LRead));
    Move(LChunk[0], LBuffer[LOld], LRead);
    repeat
      LLineEnd := -1;
      for LIndex := 0 to High(LBuffer) do
        if LBuffer[LIndex] = 10 then
        begin
          LLineEnd := LIndex;
          Break;
        end;
      if LLineEnd < 0 then
        Break;
      LLineBytes := Copy(LBuffer, 0, LLineEnd);
      LStart := LLineEnd + 1;
      LBuffer := Copy(LBuffer, LStart, Length(LBuffer) - LStart);
      if (Length(LLineBytes) > 0) and (LLineBytes[High(LLineBytes)] = 13) then
        SetLength(LLineBytes, Length(LLineBytes) - 1);
      if Length(LLineBytes) = 0 then
        Continue;
      LLine := TEncoding.UTF8.GetString(LLineBytes);
      if Trim(LLine) <> '' then
        Handle(LLine);
    until False;
  end;
end.
