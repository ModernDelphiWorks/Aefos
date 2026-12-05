program Aefos.Ollama.SmokeTest;

{$APPTYPE CONSOLE}

{
  LIVE smoke test for the Ollama HTTP transport (Aefos.Provider.Ollama).
  Needs a running Ollama endpoint (default http://localhost:11434; override
  with the AEFOS_OLLAMA_URL environment variable). When the endpoint is down
  it prints SKIPPED and exits 0 — so it is safe in any pipeline; a failure of
  a REACHABLE endpoint exits 1.

  Exercises the real seams: FetchModels (/api/tags) and a short streamed
  ChatStream turn against the first available model, pumping the main-thread
  queue exactly like the IDE message loop would (CheckSynchronize).
}

uses
  System.SysUtils,
  System.Classes,
  Aefos.Provider.Ollama.Core,
  Aefos.Provider.Ollama;

const
  CModelsWaitMs = 8000;
  CChatWaitMs = 120000;

var
  GBaseUrl: string;
  GTransport: IOllamaTransport;
  GModels: TArray<string>;
  GModelsError: string;
  GModelsDone: Boolean = False;
  GChatText: string;
  GChatError: string;
  GChatDone: Boolean = False;
  GChunkCount: Integer = 0;

// Pumps the TThread.Queue events (the console stand-in for the IDE main
// loop) until AFlag turns True or the timeout expires.
function PumpUntil(var AFlag: Boolean; const ATimeoutMs: Cardinal): Boolean;
var
  LStart: Cardinal;
begin
  LStart := TThread.GetTickCount;
  while (not AFlag) and (TThread.GetTickCount - LStart < ATimeoutMs) do
  begin
    CheckSynchronize(50);
  end;
  Result := AFlag;
end;

var
  LRequest: string;
begin
  try
    GBaseUrl := GetEnvironmentVariable('AEFOS_OLLAMA_URL');
    if GBaseUrl = '' then
      GBaseUrl := COllamaDefaultBaseUrl;
    Writeln('=== Ollama transport live smoke (', GBaseUrl, ') ===');

    GTransport := NewOllamaTransport;

    // 1) Model list.
    GTransport.FetchModels(GBaseUrl,
      procedure(const AModels: TArray<string>; const AError: string)
      begin
        GModels := AModels;
        GModelsError := AError;
        GModelsDone := True;
      end);
    if not PumpUntil(GModelsDone, CModelsWaitMs) then
    begin
      Writeln('SKIPPED: no answer from the endpoint (is Ollama running?)');
      Halt(0);
    end;
    if GModelsError <> '' then
    begin
      Writeln('SKIPPED: endpoint unreachable: ', GModelsError);
      Halt(0);
    end;
    if Length(GModels) = 0 then
    begin
      Writeln('SKIPPED: endpoint up but no models pulled (ollama pull <model>)');
      Halt(0);
    end;
    Writeln('models (', Length(GModels), '): ', string.Join(', ', GModels));

    // 2) One short streamed turn against the first model.
    Writeln('chat model: ', GModels[0]);
    LRequest := OllamaBuildChatRequest(GModels[0],
      [TOllamaMessage.New('user', 'Reply with the single word: pong')], True);
    GTransport.ChatStream(GBaseUrl, LRequest,
      procedure(const AChunk: TOllamaChunk)
      begin
        Inc(GChunkCount);
        GChatText := GChatText + AChunk.Content;
        if AChunk.Error <> '' then
          GChatError := AChunk.Error;
        if AChunk.Done then
        begin
          Writeln(Format('done: %d chunks, %d prompt tokens, %d completion tokens',
            [GChunkCount, AChunk.PromptTokens, AChunk.CompletionTokens]));
          GChatDone := True;
        end;
      end);
    if not PumpUntil(GChatDone, CChatWaitMs) then
    begin
      Writeln('FAIL: chat stream did not finish within the wait window');
      Halt(1);
    end;
    if GChatError <> '' then
    begin
      Writeln('FAIL: stream error: ', GChatError);
      Halt(1);
    end;
    if Trim(GChatText) = '' then
    begin
      Writeln('FAIL: stream finished but produced no text');
      Halt(1);
    end;
    Writeln('reply: ', Trim(GChatText));
    Writeln('SMOKE PASSED');
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ', E.ClassName, ': ', E.Message);
      Halt(2);
    end;
  end;
end.
