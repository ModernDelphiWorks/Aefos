program transportprobe;

{$mode delphi}{$H+}

{ Headless probe: drives the REAL Ollama transport (Aefos.Provider.Ollama) under
  FPC with an explicit CheckSynchronize pump, isolating the HTTP + main-thread
  marshalling from the LCL/WebView layer. Prints each chunk. }

uses
  Classes, SysUtils,
  Aefos.Provider.Ollama.Core, Aefos.Provider.Ollama;

type
  TSink = class
    Done: Boolean;
    Reply: UnicodeString;
    procedure OnChunk(const AChunk: TOllamaChunk);
  end;

procedure TSink.OnChunk(const AChunk: TOllamaChunk);
begin
  if AChunk.Error <> '' then
  begin
    Writeln('ERROR: ', UTF8Encode(AChunk.Error));
    Done := True;
    Exit;
  end;
  if AChunk.Content <> '' then
  begin
    Reply := Reply + AChunk.Content;
    Write(UTF8Encode(AChunk.Content));
  end;
  if AChunk.Done then
  begin
    Writeln;
    Writeln('DONE reply="', UTF8Encode(Reply), '"');
    Done := True;
  end;
end;

var
  LTransport: IOllamaTransport;
  LSink: TSink;
  LBody: UnicodeString;
  LOnChunk: TOllamaChunkEvent;
  LStart: QWord;
begin
  LSink := TSink.Create;
  LTransport := NewOllamaTransport;
  LBody := OllamaBuildChatRequest('qwen2.5:0.5b',
    [TOllamaMessage.New('user', 'Reply with exactly one short word.')], True);
  LOnChunk := LSink.OnChunk;
  Writeln('dispatching...');
  LTransport.ChatStream('', LBody, LOnChunk);
  LStart := GetTickCount64;
  while (not LSink.Done) and (GetTickCount64 - LStart < 30000) do
    CheckSynchronize(50);
  if not LSink.Done then
    Writeln('TIMEOUT (no terminal event in 30s)');
  Writeln('exiting; busy=', LTransport.Busy);
end.
