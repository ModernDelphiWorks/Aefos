program FakeMcpServer;

{$APPTYPE CONSOLE}

(*
  Scripted aefos-MCP stand-in for the Agent CLI E2E harness.

  A REAL Windows named pipe server speaking the same wire contract as the
  in-process aefos server (LF-delimited JSON-RPC 2.0, protocol 2025-06-18) -
  so the CLI's production pipe transport is exercised end to end. Serves two
  tools:

    Echo(text)  -> returns the text
    Add(a, b)   -> returns the sum

  Usage: FakeMcpServer [pipe-name]   (default aefos-agent-e2e; runs until
  killed; accepts sequential client connections)
*)

uses
  Winapi.Windows,
  System.SysUtils,
  System.JSON;

var
  GPipeName: string;
  GPipe: THandle;

function ReadLineFromPipe(const APipe: THandle; var ATail: TBytes;
  out ALine: string): Boolean;
var
  LBuf: array[0..4095] of Byte;
  LRead: DWORD;
  I, LStart, LOld: Integer;
begin
  ALine := '';
  repeat
    for I := 0 to High(ATail) do
      if ATail[I] = 10 then
      begin
        ALine := TEncoding.UTF8.GetString(ATail, 0, I);
        if (ALine <> '') and (ALine[Length(ALine)] = #13) then
          SetLength(ALine, Length(ALine) - 1);
        LStart := I + 1;
        ATail := Copy(ATail, LStart, Length(ATail) - LStart);
        Exit(True);
      end;
    if not ReadFile(APipe, LBuf, SizeOf(LBuf), LRead, nil) then
      Exit(False);
    if LRead = 0 then
      Exit(False);
    LOld := Length(ATail);
    SetLength(ATail, LOld + Integer(LRead));
    Move(LBuf[0], ATail[LOld], LRead);
  until False;
end;

procedure WriteLineToPipe(const APipe: THandle; const ALine: string);
var
  LBytes: TBytes;
  LWritten: DWORD;
begin
  LBytes := TEncoding.UTF8.GetBytes(ALine + #10);
  WriteFile(APipe, LBytes[0], Length(LBytes), LWritten, nil);
end;

function ErrorFrame(const AId: Integer; const AMessage: string): string;
begin
  Result := Format(
    '{"jsonrpc":"2.0","id":%d,"error":{"code":-32601,"message":"%s"}}',
    [AId, AMessage]);
end;

function TextResultFrame(const AId: Integer; const AText: string;
  const AIsError: Boolean): string;
var
  LErr: string;
begin
  if AIsError then
    LErr := 'true'
  else
    LErr := 'false';
  Result := Format(
    '{"jsonrpc":"2.0","id":%d,"result":{"content":[{"type":"text",' +
    '"text":"%s"}],"isError":%s}}',
    [AId, AText.Replace('\', '\\').Replace('"', '\"'), LErr]);
end;

procedure HandleFrame(const APipe: THandle; const ALine: string);
var
  LRoot: TJSONValue;
  LObj, LParams, LArgs: TJSONObject;
  LMethod, LName, LText: string;
  LId, A, B: Integer;
begin
  LRoot := TJSONObject.ParseJSONValue(ALine);
  try
    if not (LRoot is TJSONObject) then
      Exit;
    LObj := TJSONObject(LRoot);
    if not LObj.TryGetValue<string>('method', LMethod) then
      Exit;
    if not LObj.TryGetValue<Integer>('id', LId) then
      Exit; // notification: no response by contract
    if LMethod = 'initialize' then
      WriteLineToPipe(APipe,
        Format('{"jsonrpc":"2.0","id":%d,"result":{"protocolVersion":' +
        '"2025-06-18","capabilities":{"tools":{}},"serverInfo":' +
        '{"name":"fake-aefos-mcp","version":"1.0"}}}', [LId]))
    else if LMethod = 'tools/list' then
      WriteLineToPipe(APipe,
        Format('{"jsonrpc":"2.0","id":%d,"result":{"tools":[' +
        '{"name":"Echo","description":"Echoes the text back.",' +
        '"inputSchema":{"type":"object","properties":{"text":' +
        '{"type":"string"}},"required":["text"]}},' +
        '{"name":"Add","description":"Adds two integers.",' +
        '"inputSchema":{"type":"object","properties":{"a":{"type":"integer"},' +
        '"b":{"type":"integer"}},"required":["a","b"]}}]}}', [LId]))
    else if LMethod = 'tools/call' then
    begin
      LParams := nil;
      LArgs := nil;
      LName := '';
      if LObj.TryGetValue<TJSONObject>('params', LParams) and
        (LParams <> nil) then
      begin
        LParams.TryGetValue<string>('name', LName);
        LParams.TryGetValue<TJSONObject>('arguments', LArgs);
      end;
      if (LName = 'Echo') and (LArgs <> nil) and
        LArgs.TryGetValue<string>('text', LText) then
        WriteLineToPipe(APipe, TextResultFrame(LId, LText, False))
      else if (LName = 'Add') and (LArgs <> nil) and
        LArgs.TryGetValue<Integer>('a', A) and
        LArgs.TryGetValue<Integer>('b', B) then
        WriteLineToPipe(APipe, TextResultFrame(LId, IntToStr(A + B), False))
      else
        WriteLineToPipe(APipe,
          TextResultFrame(LId, 'unknown tool or bad arguments', True));
    end
    else
      WriteLineToPipe(APipe, ErrorFrame(LId, 'method not found'));
  finally
    LRoot.Free;
  end;
end;

var
  LTail: TBytes;
  LLine: string;
begin
  try
    GPipeName := ParamStr(1);
    if GPipeName = '' then
      GPipeName := 'aefos-agent-e2e';
    Writeln('FakeMcpServer READY on \\.\pipe\', GPipeName);
    while True do
    begin
      GPipe := CreateNamedPipe(PChar('\\.\pipe\' + GPipeName),
        PIPE_ACCESS_DUPLEX, PIPE_TYPE_BYTE or PIPE_READMODE_BYTE or PIPE_WAIT,
        1, 65536, 65536, 0, nil);
      if GPipe = INVALID_HANDLE_VALUE then
      begin
        Writeln('FATAL: CreateNamedPipe failed: ', GetLastError);
        Halt(2);
      end;
      if ConnectNamedPipe(GPipe, nil) or
        (GetLastError = ERROR_PIPE_CONNECTED) then
      begin
        SetLength(LTail, 0);
        while ReadLineFromPipe(GPipe, LTail, LLine) do
          HandleFrame(GPipe, LLine);
      end;
      DisconnectNamedPipe(GPipe);
      CloseHandle(GPipe);
    end;
  except
    on E: Exception do
    begin
      Writeln('FATAL: ', E.ClassName, ': ', E.Message);
      Halt(2);
    end;
  end;
end.
