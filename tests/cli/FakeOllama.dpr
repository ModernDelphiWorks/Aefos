program FakeOllama;

{$APPTYPE CONSOLE}

(*
  Scripted Ollama stand-in for the Aefos Agent CLI E2E harness.

  Speaks just enough HTTP/1.1 by hand (chunked transfer encoding, byte-level
  control) to drive the REAL AefosAgent.exe deterministically - no live model,
  no network flakiness. The SCENARIO is selected by the model id the client
  sends, so the harness needs no side-channel:

    sc-happy       three content deltas, then done
    sc-echo-count  one delta whose text is the COUNT of messages in the
                   request (proves --resume really replays history)
    sc-slow        five deltas with 400 ms gaps (streaming liveness)
    sc-split-utf8  "ab(llama)cd" with the emoji's 4 UTF-8 bytes cut across
                   two paced writes (exercises the stream decoder)
    sc-big         2000 one-char deltas (volume)
    sc-empty       done immediately, no content
    sc-mid-error   one delta, then an NDJSON error line (server failure)
    sc-http404     HTTP 404 + JSON error body (model not found shape)
    sc-hang        accepts the request and never answers (timeout path)

  NOTE: this file's header uses a parenthesis-star comment ON PURPOSE - the
  scenario notes mention JSON, and a right brace inside a brace comment would
  end it mid-sentence.

  Usage: FakeOllama [port]   (default 11599; runs until killed)
*)

uses
  System.SysUtils,
  System.Classes,
  IdContext,
  IdTCPServer,
  IdIOHandler,
  IdGlobal;

type
  // TIdTCPServer.OnExecute is "of object": a tiny handler instance hosts it.
  TFakeHandler = class
  public
    procedure DoExecute(AContext: TIdContext);
  end;

var
  GServer: TIdTCPServer;
  GHandler: TFakeHandler;
  GPort: Integer;

function JsonEscape(const S: string): string;
begin
  Result := S.Replace('\', '\\').Replace('"', '\"');
end;

function ContentLine(const AContent: string): string;
begin
  Result := '{"model":"fake","created_at":"2026-01-01T00:00:00Z","message":' +
    '{"role":"assistant","content":"' + JsonEscape(AContent) +
    '"},"done":false}' + #10;
end;

function DoneLine: string;
begin
  Result := '{"model":"fake","created_at":"2026-01-01T00:00:00Z","message":' +
    '{"role":"assistant","content":""},"done":true,"done_reason":"stop",' +
    '"prompt_eval_count":7,"eval_count":42}' + #10;
end;

// A chunk carrying a tool_calls request (empty content, one function call).
function ToolCallLine(const AName, AArgumentsJson: string): string;
begin
  Result := '{"model":"fake","created_at":"2026-01-01T00:00:00Z","message":' +
    '{"role":"assistant","content":"","tool_calls":[{"function":{"name":"' +
    AName + '","arguments":' + AArgumentsJson + '}}]},"done":false}' + #10;
end;

function ErrorLine(const AMessage: string): string;
begin
  Result := '{"error":"' + JsonEscape(AMessage) + '"}' + #10;
end;

// One HTTP chunk (hex length + CRLF + payload + CRLF). Indy writes straight
// to the socket (no write buffering opened), so each call hits the wire in
// order - which is exactly what the pacing/split scenarios need.
procedure WriteChunkBytes(const AIO: TIdIOHandler; const ABytes: TIdBytes);
begin
  AIO.Write(ToBytes(IntToHex(Length(ABytes), 1) + #13#10));
  AIO.Write(ABytes);
  AIO.Write(ToBytes(string(#13#10)));
end;

procedure WriteChunkStr(const AIO: TIdIOHandler; const AText: string);
begin
  WriteChunkBytes(AIO, IndyTextEncoding_UTF8.GetBytes(AText));
end;

procedure WriteChunkedHeader(const AIO: TIdIOHandler);
begin
  AIO.Write(ToBytes(
    'HTTP/1.1 200 OK'#13#10 +
    'Content-Type: application/x-ndjson'#13#10 +
    'Transfer-Encoding: chunked'#13#10 +
    'Connection: close'#13#10#13#10));
end;

procedure WriteChunkedEnd(const AIO: TIdIOHandler);
begin
  AIO.Write(ToBytes(string('0'#13#10#13#10)));
end;

procedure WritePlainResponse(const AIO: TIdIOHandler; const AStatus,
  ABody: string);
var
  LBody: TIdBytes;
begin
  LBody := IndyTextEncoding_UTF8.GetBytes(ABody);
  AIO.Write(ToBytes(
    'HTTP/1.1 ' + AStatus + #13#10 +
    'Content-Type: application/json'#13#10 +
    'Content-Length: ' + IntToStr(Length(LBody)) + #13#10 +
    'Connection: close'#13#10#13#10));
  AIO.Write(LBody);
end;

function CountOccurrences(const ANeedle, AHay: string): Integer;
var
  P: Integer;
begin
  Result := 0;
  P := Pos(ANeedle, AHay);
  while P > 0 do
  begin
    Inc(Result);
    P := Pos(ANeedle, AHay, P + 1);
  end;
end;

function ExtractModel(const ABody: string): string;
var
  P, Q: Integer;
begin
  Result := '';
  P := Pos('"model":"', ABody);
  if P = 0 then
    Exit;
  P := P + Length('"model":"');
  Q := Pos('"', ABody, P);
  if Q > P then
    Result := Copy(ABody, P, Q - P);
end;

procedure ServeChat(const AIO: TIdIOHandler; const AModel, ABody: string);
var
  I: Integer;
  LWhole, LHead, LTail: TIdBytes;
  LLlama: string;
begin
  if AModel = 'sc-http404' then
  begin
    WritePlainResponse(AIO, '404 Not Found',
      '{"error":"model \"' + AModel + '\" not found"}');
    Exit;
  end;
  if AModel = 'sc-hang' then
  begin
    // Answer nothing; the client's --turn-timeout must fire. The runner kills
    // us long before this sleep ends.
    Sleep(120000);
    Exit;
  end;

  WriteChunkedHeader(AIO);
  if AModel = 'sc-happy' then
  begin
    WriteChunkStr(AIO, ContentLine('Hel'));
    WriteChunkStr(AIO, ContentLine('lo'));
    WriteChunkStr(AIO, ContentLine(' world'));
    WriteChunkStr(AIO, DoneLine);
  end
  else if AModel = 'sc-echo-count' then
  begin
    WriteChunkStr(AIO,
      ContentLine(IntToStr(CountOccurrences('"role":"', ABody))));
    WriteChunkStr(AIO, DoneLine);
  end
  else if AModel = 'sc-slow' then
  begin
    for I := 1 to 5 do
    begin
      WriteChunkStr(AIO, ContentLine(IntToStr(I)));
      Sleep(400);
    end;
    WriteChunkStr(AIO, DoneLine);
  end
  else if AModel = 'sc-split-utf8' then
  begin
    // "ab<U+1F999>cd": the llama emoji is the surrogate pair D83E/DD99 in
    // UTF-16 source and 4 bytes (F0 9F A6 99) in UTF-8 on the wire. Cut the
    // sequence after its 2nd byte, with a pause, so the client's UTF-8
    // stream decoder must carry the tail across reads.
    LLlama := Char($D83E) + Char($DD99);
    LWhole := IndyTextEncoding_UTF8.GetBytes(ContentLine('ab' + LLlama + 'cd'));
    I := 0;
    while (I < Length(LWhole)) and (LWhole[I] <> $F0) do
      Inc(I);
    Inc(I, 2);
    LHead := Copy(LWhole, 0, I);
    LTail := Copy(LWhole, I, Length(LWhole) - I);
    WriteChunkBytes(AIO, LHead);
    Sleep(200);
    WriteChunkBytes(AIO, LTail);
    WriteChunkStr(AIO, DoneLine);
  end
  else if AModel = 'sc-big' then
  begin
    for I := 1 to 2000 do
      WriteChunkStr(AIO, ContentLine('x'));
    WriteChunkStr(AIO, DoneLine);
  end
  else if AModel = 'sc-agent' then
  begin
    // A full agent turn across two hops, told apart by the presence of a tool
    // result in the request the CLI replayed:
    //   hop 1 (no tool result yet) -> ask to run Add(2,3)
    //   hop 2 (tool result present) -> answer using it
    if Pos('"role":"tool"', ABody) > 0 then
      WriteChunkStr(AIO, ContentLine('The sum is 5.'))
    else
      WriteChunkStr(AIO, ToolCallLine('Add', '{"a":2,"b":3}'));
    WriteChunkStr(AIO, DoneLine);
  end
  else if AModel = 'sc-two-tools' then
  begin
    // Two tool calls in ONE hop, delivered as SEPARATE streamed chunks (the
    // shape that used to be dropped last-wins, review S2). hop 2 answers.
    if Pos('"role":"tool"', ABody) > 0 then
      WriteChunkStr(AIO, ContentLine('both tools ran'))
    else
    begin
      WriteChunkStr(AIO, ToolCallLine('Echo', '{"text":"hi"}'));
      WriteChunkStr(AIO, ToolCallLine('Add', '{"a":10,"b":7}'));
    end;
    WriteChunkStr(AIO, DoneLine);
  end
  else if AModel = 'sc-empty' then
    WriteChunkStr(AIO, DoneLine)
  else if AModel = 'sc-mid-error' then
  begin
    WriteChunkStr(AIO, ContentLine('partial '));
    WriteChunkStr(AIO, ErrorLine('scripted mid-stream failure'));
    // Real Ollama closes after an error line; so do we (no done line).
  end
  else
    WriteChunkStr(AIO, ErrorLine('unknown scenario model "' + AModel + '"'));
  WriteChunkedEnd(AIO);
end;

procedure TFakeHandler.DoExecute(AContext: TIdContext);
var
  LIO: TIdIOHandler;
  LLine, LRequestLine: string;
  LContentLength: Integer;
  LBodyBytes: TIdBytes;
  LBody, LModel: string;
begin
  LIO := AContext.Connection.IOHandler;
  LRequestLine := LIO.ReadLn;
  LContentLength := 0;
  repeat
    LLine := LIO.ReadLn;
    if LLine.ToLower.StartsWith('content-length:') then
      LContentLength := StrToIntDef(
        Trim(Copy(LLine, Length('content-length:') + 1, MaxInt)), 0);
  until LLine = '';

  if LRequestLine.StartsWith('GET /api/tags') then
  begin
    WritePlainResponse(LIO, '200 OK', '{"models":[]}');
    AContext.Connection.Disconnect;
    Exit;
  end;

  LBody := '';
  if LContentLength > 0 then
  begin
    LIO.ReadBytes(LBodyBytes, LContentLength, False);
    LBody := IndyTextEncoding_UTF8.GetString(LBodyBytes);
  end;
  LModel := ExtractModel(LBody);

  // Capability probe: agent scenarios advertise 'tools'; others do not.
  if LRequestLine.StartsWith('POST /api/show') then
  begin
    if LModel = 'sc-agent' then
      WritePlainResponse(LIO, '200 OK',
        '{"capabilities":["completion","tools","thinking"]}')
    else
      WritePlainResponse(LIO, '200 OK', '{"capabilities":["completion"]}');
    AContext.Connection.Disconnect;
    Exit;
  end;

  ServeChat(LIO, LModel, LBody);
  AContext.Connection.Disconnect;
end;

begin
  try
    GPort := StrToIntDef(ParamStr(1), 11599);
    GHandler := TFakeHandler.Create;
    GServer := TIdTCPServer.Create(nil);
    GServer.DefaultPort := GPort;
    GServer.OnExecute := GHandler.DoExecute;
    GServer.Active := True;
    Writeln('FakeOllama READY on 127.0.0.1:', GPort);
    // Runs until the harness kills the process.
    while True do
      Sleep(1000);
  except
    on E: Exception do
    begin
      Writeln('FATAL: ', E.ClassName, ': ', E.Message);
      Halt(2);
    end;
  end;
end.
