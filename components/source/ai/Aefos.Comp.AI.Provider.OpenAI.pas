unit Aefos.Comp.AI.Provider.OpenAI;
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
  TAefosAIOpenAILink = class(TAefosAIProviderLink)
  public
    constructor Create(AOwner: TComponent); override;
    function ProviderId: string; override;
    function CreateProvider: IAefosAIProvider; override;
  end;

implementation

type
  TAefosAIOpenAIProvider = class;

  TOpenAISSEParser = class
  private
    FProvider: TAefosAIOpenAIProvider;
    FOnChunk: TAefosAIChunkCallback;
    FSessionId: string;
    FBuf: TBytes;
    FFullText: string;
    FServerError: string;
    FRawText: string;
    FDoneMarkerSeen: Boolean;
    procedure ProcessLine(const ALine: string);
  public
    constructor Create(AProvider: TAefosAIOpenAIProvider;
      const ASessionId: string; const AOnChunk: TAefosAIChunkCallback);
    function OnBytes(const ABytes: TBytes): Boolean;
    procedure FlushTrailing;
    function ExtractErrorFromRaw: string;
    property FullText: string read FFullText;
    property ServerError: string read FServerError;
    property RawText: string read FRawText;
    property DoneMarkerSeen: Boolean read FDoneMarkerSeen;
  end;

  TAefosAIOpenAIProvider = class(TInterfacedObject, IAefosAIProvider)
  private
    FLock: SyncObjs.TCriticalSection;
    FBaseUrl: string;
    FApiKey: string;
    FDefaultModel: string;
    FTimeoutMs: Integer;
    FHttpClient: IAefosAIHttpClient;
    FConnected: Boolean;
    FCancelled: Boolean;
    function NormalizedBaseUrl: string;
    function BuildHeaders(AIncludeContentType: Boolean): TArray<TAefosAIHeader>;
    function BuildChatBody(const ARequest: TAefosAIRequest): string;
  public
    constructor Create(const ABaseUrl, AApiKey, ADefaultModel: string;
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

{ TOpenAISSEParser }

constructor TOpenAISSEParser.Create(AProvider: TAefosAIOpenAIProvider;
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
  FDoneMarkerSeen := False;
end;

procedure TOpenAISSEParser.ProcessLine(const ALine: string);
var
  LTrimmed: string;
  LPayload: string;
  LJson: TJSONValue;
  LObj: TJSONObject;
  LErrMsg: string;
  LChoices: TJSONArray;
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

  if SameText(Copy(LTrimmed, 1, 5), 'data:') then
    LPayload := Trim(Copy(LTrimmed, 6, MaxInt))
  else
    Exit;

  if LPayload = '' then
    Exit;
  if LPayload = '[DONE]' then
  begin
    FDoneMarkerSeen := True;
    Exit;
  end;

  LJson := TJSONObject.ParseJSONValue(LPayload);
  if not Assigned(LJson) then
    Exit;
  try
    if not (LJson is TJSONObject) then
      Exit;
    LObj := TJSONObject(LJson);
    if LObj.TryGetString('error.message', LErrMsg) and (LErrMsg <> '') then
    begin
      FServerError := LErrMsg;
      Exit;
    end;

    if LObj.TryGetArray('choices', LChoices) and (LChoices.Count > 0) then
    begin
      LDelta := '';
      if not LChoices.Items[0].TryGetString('delta.content', LDelta) then
        LChoices.Items[0].TryGetString('message.content', LDelta);
      if LDelta <> '' then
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
    end;
  finally
    LJson.Free;
  end;
end;

function TOpenAISSEParser.OnBytes(const ABytes: TBytes): Boolean;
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

procedure TOpenAISSEParser.FlushTrailing;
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

function TOpenAISSEParser.ExtractErrorFromRaw: string;
var
  LJson: TJSONValue;
  LErrMsg: string;
begin
  Result := '';
  if Trim(FRawText) = '' then
    Exit;
  LJson := TJSONObject.ParseJSONValue(FRawText);
  if not Assigned(LJson) then
    Exit(FRawText);
  try
    if (LJson is TJSONObject) and TJSONObject(LJson).TryGetString('error.message', LErrMsg) and
       (LErrMsg <> '') then
      Result := LErrMsg
    else if (LJson is TJSONObject) and TJSONObject(LJson).TryGetString('error', LErrMsg) and
       (LErrMsg <> '') then
      Result := LErrMsg
    else
      Result := FRawText;
  finally
    LJson.Free;
  end;
end;

{ TAefosAIOpenAILink }

constructor TAefosAIOpenAILink.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  BaseUrl := 'https://api.openai.com/v1';
  DefaultModel := 'gpt-4o-mini';
end;

function TAefosAIOpenAILink.ProviderId: string;
begin
  Result := 'openai';
end;

function TAefosAIOpenAILink.CreateProvider: IAefosAIProvider;
begin
  Result := TAefosAIOpenAIProvider.Create(
    BaseUrl, ApiKey, DefaultModel, TimeoutMs, ResolveHttpClient);
end;

{ TAefosAIOpenAIProvider }

constructor TAefosAIOpenAIProvider.Create(const ABaseUrl, AApiKey,
  ADefaultModel: string; ATimeoutMs: Integer;
  const AHttpClient: IAefosAIHttpClient);
begin
  inherited Create;
  FLock := SyncObjs.TCriticalSection.Create;
  FBaseUrl := ABaseUrl;
  FApiKey := AApiKey;
  FDefaultModel := ADefaultModel;
  FTimeoutMs := ATimeoutMs;
  FHttpClient := AHttpClient;
  FConnected := False;
  FCancelled := False;
end;

destructor TAefosAIOpenAIProvider.Destroy;
begin
  FHttpClient := nil;
  FreeAndNil(FLock);
  inherited Destroy;
end;

function TAefosAIOpenAIProvider.NormalizedBaseUrl: string;
begin
  Result := TrimTrailingSlash(FBaseUrl);
  if Result = '' then
    Result := 'https://api.openai.com/v1';
end;

function TAefosAIOpenAIProvider.ProviderId: string;
begin
  Result := 'openai';
end;

function TAefosAIOpenAIProvider.Connect(out AError: string): Boolean;
begin
  AError := '';
  if Trim(FBaseUrl) = '' then
  begin
    AError := 'OpenAI BaseUrl cannot be empty';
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

procedure TAefosAIOpenAIProvider.Disconnect;
begin
  FLock.Enter;
  try
    FCancelled := True;
    FConnected := False;
  finally
    FLock.Leave;
  end;
end;

function TAefosAIOpenAIProvider.IsConnected: Boolean;
begin
  FLock.Enter;
  try
    Result := FConnected;
  finally
    FLock.Leave;
  end;
end;

function TAefosAIOpenAIProvider.IsCancelled: Boolean;
begin
  FLock.Enter;
  try
    Result := FCancelled;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosAIOpenAIProvider.Cancel;
begin
  FLock.Enter;
  try
    FCancelled := True;
  finally
    FLock.Leave;
  end;
end;

function TAefosAIOpenAIProvider.BuildHeaders(AIncludeContentType: Boolean): TArray<TAefosAIHeader>;
var
  LCount: Integer;
begin
  SetLength(Result, 2);
  LCount := 0;
  if AIncludeContentType then
  begin
    Result[LCount] := TAefosAIHeader.Create('Content-Type', 'application/json');
    Inc(LCount);
  end;
  if Trim(FApiKey) <> '' then
  begin
    Result[LCount] := TAefosAIHeader.Create('Authorization', 'Bearer ' + Trim(FApiKey));
    Inc(LCount);
  end;
  SetLength(Result, LCount);
end;

function TAefosAIOpenAIProvider.BuildChatBody(const ARequest: TAefosAIRequest): string;
var
  LRoot: TJSONObject;
  LMessages: TJSONArray;
  LMsgObj: TJSONObject;
  LModel: string;
  LIdx: Integer;
  LJ: Integer;
  LPartsArr: TJSONArray;
  LPartObj: TJSONObject;
  LImgUrlObj: TJSONObject;
  LAtt: TAefosAIAttachment;
  LMime: string;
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

      if Length(ARequest.Messages[LIdx].Attachments) = 0 then
        LMsgObj.AddPair('content', ARequest.Messages[LIdx].Content)
      else
      begin
        LPartsArr := TJSONArray.Create;
        if ARequest.Messages[LIdx].Content <> '' then
        begin
          LPartObj := TJSONObject.Create;
          LPartObj.AddPair('type', 'text');
          LPartObj.AddPair('text', ARequest.Messages[LIdx].Content);
          LPartsArr.AddElement(LPartObj);
        end;
        for LJ := 0 to Length(ARequest.Messages[LIdx].Attachments) - 1 do
        begin
          LAtt := ARequest.Messages[LIdx].Attachments[LJ];
          case LAtt.Kind of
            aakImage:
            begin
              LPartObj := TJSONObject.Create;
              LPartObj.AddPair('type', 'image_url');
              LImgUrlObj := TJSONObject.Create;
              if LAtt.Base64 <> '' then
              begin
                LMime := LAtt.MimeType;
                if LMime = '' then
                  LMime := 'image/png';
                LImgUrlObj.AddPair('url', 'data:' + LMime + ';base64,' + LAtt.Base64);
              end
              else if LAtt.Uri <> '' then
                LImgUrlObj.AddPair('url', LAtt.Uri);
              LPartObj.AddPair('image_url', LImgUrlObj);
              LPartsArr.AddElement(LPartObj);
            end;
            aakText:
            begin
              LPartObj := TJSONObject.Create;
              LPartObj.AddPair('type', 'text');
              if LAtt.Base64 <> '' then
                LPartObj.AddPair('text', LAtt.Base64)
              else
                LPartObj.AddPair('text', LAtt.FileName);
              LPartsArr.AddElement(LPartObj);
            end;
          end;
        end;
        LMsgObj.AddPair('content', LPartsArr);
      end;

      if ARequest.Messages[LIdx].ToolCallId <> '' then
        LMsgObj.AddPair('tool_call_id', ARequest.Messages[LIdx].ToolCallId);
      if ARequest.Messages[LIdx].ToolName <> '' then
        LMsgObj.AddPair('name', ARequest.Messages[LIdx].ToolName);
      LMessages.AddElement(LMsgObj);
    end;
    LRoot.AddPair('messages', LMessages);

    if ARequest.Temperature > 0 then
      LRoot.AddPair('temperature', TJSONNumber.Create(ARequest.Temperature));
    if ARequest.MaxTokens > 0 then
      LRoot.AddPair('max_tokens', TJSONNumber.Create(ARequest.MaxTokens));

    Result := LRoot.ToJSON;
  finally
    LRoot.Free;
  end;
end;

function TAefosAIOpenAIProvider.SendPrompt(const ARequest: TAefosAIRequest;
  const AOnChunk: TAefosAIChunkCallback): Boolean;
var
  LUrl: string;
  LBody: string;
  LHeaders: TArray<TAefosAIHeader>;
  LParser: TOpenAISSEParser;
  LStatusCode: Integer;
  LTransportErr: string;
  LOk: Boolean;
  LFinalErr: string;
  LExtracted: string;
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
          LChunk.Error := 'OpenAI provider does not support file attachments (only images are supported)';
          LChunk.Kind := aakText;
          LChunk.MimeType := '';
          LChunk.Base64 := '';
          AOnChunk(LChunk);
        end;
        Exit(False);
      end;
    end;
  end;

  LUrl := NormalizedBaseUrl + '/chat/completions';
  LBody := BuildChatBody(ARequest);
  LHeaders := BuildHeaders(True);

  LParser := TOpenAISSEParser.Create(Self, ARequest.SessionId, AOnChunk);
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
      else
      begin
        LExtracted := LParser.ExtractErrorFromRaw;
        if LExtracted <> '' then
          LFinalErr := Format('HTTP %d: %s', [LStatusCode, LExtracted])
        else
          LFinalErr := Format('OpenAI HTTP error %d', [LStatusCode]);
      end;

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

function TAefosAIOpenAIProvider.ListModels(out AModels: TArray<string>;
  out AError: string): Boolean;
var
  LUrl: string;
  LHeaders: TArray<TAefosAIHeader>;
  LStatusCode: Integer;
  LBody: string;
  LJson: TJSONValue;
  LArr: TJSONArray;
  LIdx: Integer;
  LId: string;
  LCount: Integer;
begin
  SetLength(AModels, 0);
  AError := '';
  LUrl := NormalizedBaseUrl + '/models';
  LHeaders := BuildHeaders(False);

  if not FHttpClient.GetJson(LUrl, LHeaders, FTimeoutMs, LStatusCode, LBody, AError) then
    Exit(False);
  if LStatusCode >= 400 then
  begin
    AError := Format('OpenAI /models HTTP %d: %s', [LStatusCode, LBody]);
    Exit(False);
  end;

  LJson := TJSONObject.ParseJSONValue(LBody);
  if not Assigned(LJson) then
  begin
    AError := 'Invalid JSON from OpenAI /models';
    Exit(False);
  end;
  try
    if not (LJson is TJSONObject) then
    begin
      AError := 'Expected JSON object from OpenAI /models';
      Exit(False);
    end;
    if not TJSONObject(LJson).TryGetArray('data', LArr) then
      Exit(True);

    SetLength(AModels, LArr.Count);
    LCount := 0;
    for LIdx := 0 to LArr.Count - 1 do
    begin
      if LArr.Items[LIdx].TryGetString('id', LId) and (LId <> '') then
      begin
        AModels[LCount] := LId;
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
