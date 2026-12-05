unit FakeOllama;

{ Scripted IOllamaTransport fake for the LCL chat-loop runtime proof.

  Fires a fixed sequence of content chunks then a terminal Done, synchronously on
  the calling (main) thread -- exactly the shape TOllamaDispatcher's own header
  documents for the scripted test fake. It lets the chat loop be proven
  DETERMINISTICALLY, with no HTTP, no server and no pulled model: the controller
  drives this transport identically to the real one, so every chunk still becomes
  a window.dsAppend ExecuteScript carrying the exact scripted text.

  Mode delphiunicode so the interface method signatures (string = UnicodeString)
  and TOllamaChunk match Aefos.Provider.Ollama byte-for-byte. }

{$mode delphiunicode}
{$H+}

interface

uses
  SysUtils,
  Aefos.Provider.Ollama.Core,
  Aefos.Provider.Ollama;

type
  TFakeOllamaTransport = class(TInterfacedObject, IOllamaTransport)
  private
    FCancelled: Boolean;
    FBusy: Boolean;
  public
    // Streams "Hello" + " world" as two content chunks, then a Done chunk.
    procedure ChatStream(const ABaseUrl, ARequestBody: string;
      const AOnChunk: TOllamaChunkEvent);
    procedure FetchModels(const ABaseUrl: string;
      const AOnModels: TOllamaModelsEvent);
    procedure Cancel;
    function Busy: Boolean;
  end;

// The exact reply this fake streams, for the proof's assertions.
function FakeOllamaExpectedReply: UnicodeString;

implementation

const
  CChunkA = 'Hello';
  CChunkB = ' world';

function FakeOllamaExpectedReply: UnicodeString;
begin
  Result := CChunkA + CChunkB;
end;

procedure TFakeOllamaTransport.ChatStream(const ABaseUrl, ARequestBody: string;
  const AOnChunk: TOllamaChunkEvent);
var
  LChunk: TOllamaChunk;
begin
  FBusy := True;
  FCancelled := False;
  if not Assigned(AOnChunk) then
  begin
    FBusy := False;
    Exit;
  end;

  LChunk := Default(TOllamaChunk);
  LChunk.Content := CChunkA;
  AOnChunk(LChunk);

  if not FCancelled then
  begin
    LChunk := Default(TOllamaChunk);
    LChunk.Content := CChunkB;
    AOnChunk(LChunk);
  end;

  // Exactly one terminal event, whatever happened (mirrors the real transport).
  LChunk := Default(TOllamaChunk);
  LChunk.Done := True;
  AOnChunk(LChunk);
  FBusy := False;
end;

procedure TFakeOllamaTransport.FetchModels(const ABaseUrl: string;
  const AOnModels: TOllamaModelsEvent);
var
  LModels: TArray<UnicodeString>;
begin
  SetLength(LModels, 0);
  if Assigned(AOnModels) then
    AOnModels(LModels, '');
end;

procedure TFakeOllamaTransport.Cancel;
begin
  FCancelled := True;
end;

function TFakeOllamaTransport.Busy: Boolean;
begin
  Result := FBusy;
end;

end.
