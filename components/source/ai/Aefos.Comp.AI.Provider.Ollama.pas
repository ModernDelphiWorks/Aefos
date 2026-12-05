unit Aefos.Comp.AI.Provider.Ollama;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  SyncObjs,
  Aefos.Compat.Json,
  Aefos.Comp.AI.Types,
  Aefos.Comp.AI.ProviderLink;

type
  TAefosAIOllamaLink = class(TAefosAIProviderLink)
  public
    constructor Create(AOwner: TComponent); override;
    function ProviderId: string; override;
    function CreateProvider: IAefosAIProvider; override;
  end;

implementation

type
  TAefosAIOllamaProvider = class;

  TOllamaStreamParser = class
  private
    FProvider: TAefosAIOllamaProvider;
    FOnChunk: TAefosAIChunkCallback;
    FSessionId: string;
    FBuf: TBytes;
    FFullText: string;
    FServerError: string;
    FRawText: string;
    procedure ProcessLine(const ALine: string);
  public
    constructor Create(AProvider: TAefosAIOllamaProvider;
      const ASessionId: string; const AOnChunk: TAefosAIChunkCallback);
    function OnBytes(const ABytes: TBytes): Boolean;
    procedure FlushTrailing;
    property FullText: string read FFullText;
    property ServerError: string read FServerError;
    property RawText: string read FRawText;
  end;

  TAefosAIOllamaProvider = class(TInterfacedObject, IAefosAIProvider)
  private
    FLock: SyncObjs.TCriticalSection;
    FBaseUrl: string;
    FDefaultModel: string;
    FTimeoutMs: Integer;
    FHttpClient: IAefosAIHttpClient;
    FConnected: Boolean;
    FCancelled: Boolean;
    function NormalizedBaseUrl: string;
    function BuildChatBody(const ARequest: TAefosAIRequest): string;
  public
    constructor Create(const ABaseUrl, ADefaultModel: string;
      ATimeoutMs: Integer; const AHttpClient: IAefosAIHttpClient);
    destructor Destroy; override;
    function ProviderId: string;
    function Connect(out AError: string): Boolean;
    procedure Disconnect;
    function IsConnected: Boolean;
    function IsCancelled: Boolean;
    function SendPrompt(const ARequest: TAefosAIRequest;
      const AOnChunk: TAefosAIChunkCallback): Boolean;
    procedure Cancel;
    function ListModels(out AModels: TArray<string>; out AError: string): Boolean;
  end;

function TrimTrailingSlash(const AUrl: string): string;
begin
  Result := Trim(AUrl);
  while (Length(Result) > 0) and (Result[Length(Result)] = '/') do
    Delete(Result, Length(Result), 1);
end;

{ TOllamaStreamParser }

constructor TOllamaStreamParser.Create(AProvider: TAefosAIOllamaProvider;
  const ASessionId: string; const AOnChunk: TAefosAIChunkCallback);
begin
  inherited Create;
  FProvider := AProvider;
  FSessionId := ASessionId;
  FOnChunk := AOnChunk;
  SetLength(FBuf, 0);
  FFullText := '';
  FServerError := '';
  FRawText := '';
end;

procedure TOllamaStreamParser.ProcessLine(const ALine: string);
var
  LTrimmed: string;
  LJson: TJSONValue;
  LObj: TJSONObject;
  LErr: string;
  LDelta: string;
  LChunk: TAefosAIChunk;
begin
  LTrimmed := Trim(ALine);
  if LTrimmed = '' then
    Exit;

  if Length(FRawText) < 8192 then
  begin
    if FRawText <> '' then
      FRawText := FRawText + #10;
    FRawText := FRawText + LTrimmed;
  end;

  LJson := TJSONObject.ParseJSONValue(LTrimmed);
  if not Assigned(LJson) then
    Exit;
  try
    if not (LJson is TJSONObject) then
      Exit;
    LObj := TJSONObject(LJson);
    if LObj.TryGetString('error', LErr) and (LErr <> '') then
    begin
      FServerError := LErr;
      Exit;
    end;
    if LObj.TryGetString('message.content', LDelta) and (LDelta <> '') then
    begin
      FFullText := FFullText + LDelta;
      if Assigned(FOnChunk) then
      begin
        LChunk.Delta := LDelta;
        LChunk.Done := False;
        LChunk.FullText := FFullText;
        LChunk.SessionId := FSessionId;
        LChunk.Error := '';
        FOnChunk(LChunk);
      end;
    end;
  finally
    LJson.Free;
  end;
end;

function TOllamaStreamParser.OnBytes(const ABytes: TBytes): Boolean;
var
  LOldLen: Integer;
  LNewLen: Integer;
  LIdx: Integer;
  LStart: Integer;
  LLineLen: Integer;
  LLine: string;
  LRem: Integer;
begin
  if FProvider.IsCancelled then
    Exit(False);

  LNewLen := Length(ABytes);
  if LNewLen > 0 then
  begin
    LOldLen := Length(FBuf);
    SetLength(FBuf, LOldLen + LNewLen);
    Move(ABytes[0], FBuf[LOldLen], LNewLen);

    LStart := 0;
    for LIdx := 0 to Length(FBuf) - 1 do
    begin
      if FBuf[LIdx] = 10 then
      begin
        LLineLen := LIdx - LStart;
        if (LLineLen > 0) and (FBuf[LStart + LLineLen - 1] = 13) then
          Dec(LLineLen);
        if LLineLen > 0 then
        begin
          LLine := TEncoding.UTF8.GetString(FBuf, LStart, LLineLen);
          ProcessLine(LLine);
        end;
        LStart := LIdx + 1;
        if FProvider.IsCancelled then
          Break;
      end;
    end;

    if LStart > 0 then
    begin
      LRem := Length(FBuf) - LStart;
      if LRem > 0 then
        Move(FBuf[LStart], FBuf[0], LRem);
      SetLength(FBuf, LRem);
    end;
  end;

  Result := not FProvider.IsCancelled;
end;

procedure TOllamaStreamParser.FlushTrailing;
var
  LLineLen: Integer;
  LLine: string;
begin
  LLineLen := Length(FBuf);
  if (LLineLen > 0) and (FBuf[LLineLen - 1] = 13) then
    Dec(LLineLen);
  if LLineLen > 0 then
  begin
    LLine := TEncoding.UTF8.GetString(FBuf, 0, LLineLen);
    ProcessLine(LLine);
  end;
  SetLength(FBuf, 0);
end;

{ TAefosAIOllamaLink }

constructor TAefosAIOllamaLink.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  BaseUrl := 'http://127.0.0.1:11434';
  DefaultModel := 'llama3.2';
end;

function TAefosAIOllamaLink.ProviderId: string;
begin
  Result := 'ollama';
end;

function TAefosAIOllamaLink.CreateProvider: IAefosAIProvider;
begin
  Result := TAefosAIOllamaProvider.Create(
    BaseUrl, DefaultModel, TimeoutMs, ResolveHttpClient);
end;

{ TAefosAIOllamaProvider }

constructor TAefosAIOllamaProvider.Create(const ABaseUrl, ADefaultModel: string;
  ATimeoutMs: Integer; const AHttpClient: IAefosAIHttpClient);
begin
  inherited Create;
  FLock := SyncObjs.TCriticalSection.Create;
  FBaseUrl := ABaseUrl;
  FDefaultModel := ADefaultModel;
  FTimeoutMs := ATimeoutMs;
  FHttpClient := AHttpClient;
  FConnected := False;
  FCancelled := False;
end;

destructor TAefosAIOllamaProvider.Destroy;
begin
  FHttpClient := nil;
  FreeAndNil(FLock);
  inherited Destroy;
end;

function TAefosAIOllamaProvider.NormalizedBaseUrl: string;
begin
  Result := TrimTrailingSlash(FBaseUrl);
  if Result = '' then
    Result := 'http://127.0.0.1:11434';
end;

function TAefosAIOllamaProvider.ProviderId: string;
begin
  Result := 'ollama';
end;

function TAefosAIOllamaProvider.Connect(out AError: string): Boolean;
begin
  AError := '';
  if Trim(FBaseUrl) = '' then
  begin
    AError := 'Ollama BaseUrl cannot be empty';
    Exit(False);
  end;
  if not Assigned(FHttpClient) then
  begin
    AError := 'No HTTP client configured';
    Exit(False);
  end;
  FLock.Enter;
  try
    FConnected := True;
    FCancelled := False;
  finally
    FLock.Leave;
  end;
  Result := True;
end;

procedure TAefosAIOllamaProvider.Disconnect;
begin
  FLock.Enter;
  try
    FCancelled := True;
    FConnected := False;
  finally
    FLock.Leave;
  end;
end;

function TAefosAIOllamaProvider.IsConnected: Boolean;
begin
  FLock.Enter;
  try
    Result := FConnected;
  finally
    FLock.Leave;
  end;
end;

function TAefosAIOllamaProvider.IsCancelled: Boolean;
begin
  FLock.Enter;
  try
    Result := FCancelled;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosAIOllamaProvider.Cancel;
begin
  FLock.Enter;
  try
    FCancelled := True;
  finally
    FLock.Leave;
  end;
end;

function TAefosAIOllamaProvider.BuildChatBody(const ARequest: TAefosAIRequest): string;
var
  LRoot: TJSONObject;
  LMessages: TJSONArray;
  LMsgObj: TJSONObject;
  LOptions: TJSONObject;
  LModel: string;
  LIdx: Integer;
  LJ: Integer;
  LTextContent: string;
  LImagesArr: TJSONArray;
  LAtt: TAefosAIAttachment;
begin
  LModel := Trim(ARequest.Model);
  if LModel = '' then
    LModel := FDefaultModel;

  LRoot := TJSONObject.Create;
  try
    LRoot.AddPair('model', LModel);
    LRoot.AddPair('stream', TJSONBool.Create(True));

    LMessages := TJSONArray.Create;
    if ARequest.SystemPrompt <> '' then
    begin
      LMsgObj := TJSONObject.Create;
      LMsgObj.AddPair('role', 'system');
      LMsgObj.AddPair('content', ARequest.SystemPrompt);
      LMessages.AddElement(LMsgObj);
    end;

    for LIdx := 0 to Length(ARequest.Messages) - 1 do
    begin
      LMsgObj := TJSONObject.Create;
      LMsgObj.AddPair('role', AIRoleToString(ARequest.Messages[LIdx].Role));

      LTextContent := ARequest.Messages[LIdx].Content;
      LImagesArr := TJSONArray.Create;

      for LJ := 0 to Length(ARequest.Messages[LIdx].Attachments) - 1 do
      begin
        LAtt := ARequest.Messages[LIdx].Attachments[LJ];
        case LAtt.Kind of
          aakImage:
          begin
            if LAtt.Base64 <> '' then
              LImagesArr.Add(LAtt.Base64);
          end;
          aakText:
          begin
            if LAtt.Base64 <> '' then
            begin
              if LTextContent <> '' then
                LTextContent := LTextContent + #10 + LAtt.Base64
              else
                LTextContent := LAtt.Base64;
            end;
          end;
        end;
      end;

      LMsgObj.AddPair('content', LTextContent);
      if LImagesArr.Count > 0 then
        LMsgObj.AddPair('images', LImagesArr)
      else
        LImagesArr.Free;

      LMessages.AddElement(LMsgObj);
    end;
    LRoot.AddPair('messages', LMessages);

    if (ARequest.Temperature > 0) or (ARequest.MaxTokens > 0) then
    begin
      LOptions := TJSONObject.Create;
      if ARequest.Temperature > 0 then
        LOptions.AddPair('temperature', TJSONNumber.Create(ARequest.Temperature));
      if ARequest.MaxTokens > 0 then
        LOptions.AddPair('num_predict', TJSONNumber.Create(ARequest.MaxTokens));
      LRoot.AddPair('options', LOptions);
    end;

    Result := LRoot.ToJSON;
  finally
    LRoot.Free;
  end;
end;

function TAefosAIOllamaProvider.SendPrompt(const ARequest: TAefosAIRequest;
  const AOnChunk: TAefosAIChunkCallback): Boolean;
var
  LUrl: string;
  LBody: string;
  LHeaders: TArray<TAefosAIHeader>;
  LParser: TOllamaStreamParser;
  LStatusCode: Integer;
  LTransportErr: string;
  LOk: Boolean;
  LFinalErr: string;
  LChunk: TAefosAIChunk;
  LIdx: Integer;
  LJ: Integer;
begin
  FLock.Enter;
  try
    FCancelled := False;
  finally
    FLock.Leave;
  end;

  for LIdx := 0 to Length(ARequest.Messages) - 1 do
  begin
    for LJ := 0 to Length(ARequest.Messages[LIdx].Attachments) - 1 do
    begin
      if ARequest.Messages[LIdx].Attachments[LJ].Kind = aakFile then
      begin
        if Assigned(AOnChunk) then
        begin
          LChunk.Delta := '';
          LChunk.Done := True;
          LChunk.FullText := '';
          LChunk.SessionId := ARequest.SessionId;
          LChunk.Error := 'Ollama provider does not support file attachments (only images are supported)';
          LChunk.Kind := aakText;
          LChunk.MimeType := '';
          LChunk.Base64 := '';
          AOnChunk(LChunk);
        end;
        Exit(False);
      end;
    end;
  end;

  LUrl := NormalizedBaseUrl + '/api/chat';
  LBody := BuildChatBody(ARequest);
  SetLength(LHeaders, 1);
  LHeaders[0] := TAefosAIHeader.Create('Content-Type', 'application/json');

  LParser := TOllamaStreamParser.Create(Self, ARequest.SessionId, AOnChunk);
  try
    LOk := FHttpClient.PostJsonStream(LUrl, LBody, LHeaders, FTimeoutMs,
      LParser.OnBytes, LStatusCode, LTransportErr);
    LParser.FlushTrailing;

    if IsCancelled then
    begin
      if Assigned(AOnChunk) then
      begin
        LChunk.Delta := '';
        LChunk.Done := True;
        LChunk.FullText := LParser.FullText;
        LChunk.SessionId := ARequest.SessionId;
        LChunk.Error := 'Cancelled';
        AOnChunk(LChunk);
      end;
      Exit(False);
    end;

    if (not LOk) or (LStatusCode >= 400) or (LParser.ServerError <> '') then
    begin
      if LParser.ServerError <> '' then
        LFinalErr := LParser.ServerError
      else if LTransportErr <> '' then
        LFinalErr := LTransportErr
      else if LParser.RawText <> '' then
        LFinalErr := Format('HTTP %d: %s', [LStatusCode, LParser.RawText])
      else
        LFinalErr := Format('Ollama HTTP error %d', [LStatusCode]);

      if Assigned(AOnChunk) then
      begin
        LChunk.Delta := '';
        LChunk.Done := True;
        LChunk.FullText := LParser.FullText;
        LChunk.SessionId := ARequest.SessionId;
        LChunk.Error := LFinalErr;
        AOnChunk(LChunk);
      end;
      Exit(False);
    end;

    if Assigned(AOnChunk) then
    begin
      LChunk.Delta := '';
      LChunk.Done := True;
      LChunk.FullText := LParser.FullText;
      LChunk.SessionId := ARequest.SessionId;
      LChunk.Error := '';
      AOnChunk(LChunk);
    end;
    Result := True;
  finally
    LParser.Free;
  end;
end;

function TAefosAIOllamaProvider.ListModels(out AModels: TArray<string>;
  out AError: string): Boolean;
var
  LUrl: string;
  LHeaders: TArray<TAefosAIHeader>;
  LStatusCode: Integer;
  LBody: string;
  LJson: TJSONValue;
  LArr: TJSONArray;
  LIdx: Integer;
  LName: string;
  LCount: Integer;
begin
  SetLength(AModels, 0);
  AError := '';
  LUrl := NormalizedBaseUrl + '/api/tags';
  SetLength(LHeaders, 0);

  if not FHttpClient.GetJson(LUrl, LHeaders, FTimeoutMs, LStatusCode, LBody, AError) then
    Exit(False);
  if LStatusCode >= 400 then
  begin
    AError := Format('Ollama /api/tags HTTP %d: %s', [LStatusCode, LBody]);
    Exit(False);
  end;

  LJson := TJSONObject.ParseJSONValue(LBody);
  if not Assigned(LJson) then
  begin
    AError := 'Invalid JSON from Ollama /api/tags';
    Exit(False);
  end;
  try
    if not (LJson is TJSONObject) then
    begin
      AError := 'Expected JSON object from Ollama /api/tags';
      Exit(False);
    end;
    if not TJSONObject(LJson).TryGetArray('models', LArr) then
      Exit(True);

    SetLength(AModels, LArr.Count);
    LCount := 0;
    for LIdx := 0 to LArr.Count - 1 do
    begin
      if LArr.Items[LIdx].TryGetString('name', LName) and (LName <> '') then
      begin
        AModels[LCount] := LName;
        Inc(LCount);
      end;
    end;
    SetLength(AModels, LCount);
    Result := True;
  finally
    LJson.Free;
  end;
end;

end.
