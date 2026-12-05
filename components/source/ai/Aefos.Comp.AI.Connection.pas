unit Aefos.Comp.AI.Connection;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  SyncObjs,
  Generics.Collections,
  {$IFDEF FPC}
  Windows,
  {$ELSE}
  Winapi.Windows,
  {$ENDIF}
  Aefos.Comp.MCP.Server,
  Aefos.Comp.AI.Types,
  Aefos.Comp.AI.ProviderLink;

type
  TAefosAIChunkEvent = procedure(Sender: TObject; const AChunk: TAefosAIChunk) of object;
  TAefosAIDoneEvent = procedure(Sender: TObject; const AFullText, ASessionId: string) of object;
  TAefosAIErrorEvent = procedure(Sender: TObject; const AError: string) of object;

  TAefosAIConnection = class(TComponent)
  private
    FLock: SyncObjs.TCriticalSection;
    FProviderLink: TAefosAIProviderLink;
    FMCPServer: TAefosMCPServer;
    FProvider: IAefosAIProvider;
    FModel: string;
    FSystemPrompt: string;
    FTemperature: Double;
    FMaxTokens: Integer;
    FConnected: Boolean;
    FStreamedConnected: Boolean;
    FKeepHistory: Boolean;
    FSynchronizeEvents: Boolean;
    FSessionId: string;
    FHistory: TList<TAefosAIMessage>;
    FAsyncThread: TThread;
    FOnChunk: TAefosAIChunkEvent;
    FOnDone: TAefosAIDoneEvent;
    FOnError: TAefosAIErrorEvent;
    FOnBeforeConnect: TNotifyEvent;
    FOnAfterConnect: TNotifyEvent;
    FOnAfterDisconnect: TNotifyEvent;
    procedure SetProviderLink(const AValue: TAefosAIProviderLink);
    procedure SetMCPServer(const AValue: TAefosMCPServer);
    procedure SetConnected(AValue: Boolean);
    function GetConnected: Boolean;
    procedure ReapAsyncThread;
    procedure WaitAndFreeAsyncThread;
    function BuildRequestForMessage(const AMessage: TAefosAIMessage): TAefosAIRequest;
    function ExecuteMessageInternal(const AMessage: TAefosAIMessage; AMarshalEvents: Boolean): string;
    procedure DispatchChunkEvent(const AChunk: TAefosAIChunk; AMarshal: Boolean);
    procedure DispatchDoneEvent(const AFullText, ASessionId: string; AMarshal: Boolean);
    procedure DispatchErrorEvent(const AError: string; AMarshal: Boolean);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Loaded; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Connect;
    procedure Disconnect;
    function SendPrompt(const APrompt: string): string;
    procedure SendPromptAsync(const APrompt: string);
    function SendMessage(const AMessage: TAefosAIMessage): string;
    procedure SendMessageAsync(const AMessage: TAefosAIMessage);
    function Ask(const APrompt: string = ''): IAefosAIAskBuilder;
    procedure Cancel;
    procedure ClearHistory;
    function ListModels(out AModels: TArray<string>; out AError: string): Boolean;
    function GetHistory: TArray<TAefosAIMessage>;
    function SessionId: string;
  published
    property ProviderLink: TAefosAIProviderLink read FProviderLink write SetProviderLink;
    property MCPServer: TAefosMCPServer read FMCPServer write SetMCPServer;
    property Model: string read FModel write FModel;
    property SystemPrompt: string read FSystemPrompt write FSystemPrompt;
    property Temperature: Double read FTemperature write FTemperature;
    property MaxTokens: Integer read FMaxTokens write FMaxTokens default 0;
    property Connected: Boolean read GetConnected write SetConnected default False;
    property KeepHistory: Boolean read FKeepHistory write FKeepHistory default True;
    property SynchronizeEvents: Boolean read FSynchronizeEvents write FSynchronizeEvents default True;
    property OnChunk: TAefosAIChunkEvent read FOnChunk write FOnChunk;
    property OnDone: TAefosAIDoneEvent read FOnDone write FOnDone;
    property OnError: TAefosAIErrorEvent read FOnError write FOnError;
    property OnBeforeConnect: TNotifyEvent read FOnBeforeConnect write FOnBeforeConnect;
    property OnAfterConnect: TNotifyEvent read FOnAfterConnect write FOnAfterConnect;
    property OnAfterDisconnect: TNotifyEvent read FOnAfterDisconnect write FOnAfterDisconnect;
  end;

implementation

{$IF not Declared(GetTickCount64)}
function GetTickCount64: UInt64; stdcall; external 'kernel32.dll' name 'GetTickCount64';
{$IFEND}

type
  TEventDispatchKind = (edkChunk, edkDone, edkError);

  TEventDispatchCarrier = class
  public
    Connection: TAefosAIConnection;
    Kind: TEventDispatchKind;
    Chunk: TAefosAIChunk;
    FullText: string;
    SessionId: string;
    ErrorMsg: string;
    procedure RunOnMainThread;
  end;

  TPromptRunCarrier = class
  public
    Connection: TAefosAIConnection;
    MarshalEvents: Boolean;
    FullText: string;
    SessionId: string;
    LastError: string;
    DoneFired: Boolean;
    procedure HandleChunk(const AChunk: TAefosAIChunk);
  end;

  TAIPromptWorkerThread = class(TThread)
  private
    FConnection: TAefosAIConnection;
    FMessage: TAefosAIMessage;
    FMarshal: Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(AConnection: TAefosAIConnection; const APrompt: string;
      AMarshal: Boolean); overload;
    constructor Create(AConnection: TAefosAIConnection; const AMessage: TAefosAIMessage;
      AMarshal: Boolean); overload;
  end;

  TAefosAIAskBuilder = class(TInterfacedObject, IAefosAIAskBuilder)
  private
    FConnection: TAefosAIConnection;
    FPromptText: string;
    FAttachments: TArray<TAefosAIAttachment>;
    procedure AppendAttachment(const AAttachment: TAefosAIAttachment);
  public
    constructor Create(AConnection: TAefosAIConnection; const APrompt: string);
    destructor Destroy; override;
    function Text(const AText: string): IAefosAIAskBuilder;
    function Image(const AFilePath: string): IAefosAIAskBuilder; overload;
    function Image(AStream: TStream; const AMimeType: string;
      const AFileName: string = ''): IAefosAIAskBuilder; overload;
    function File_(const AFilePath: string;
      const AMimeType: string = ''): IAefosAIAskBuilder; overload;
    function File_(AStream: TStream; const AFileName: string;
      const AMimeType: string = ''): IAefosAIAskBuilder; overload;
    function Attach(const AAttachment: TAefosAIAttachment): IAefosAIAskBuilder;
    function FromDataSet(ADataSet: TObject): IAefosAIAskBuilder;
    function Send: string;
    procedure SendAsync;
    function BuildMessage: TAefosAIMessage;
  end;

{ TEventDispatchCarrier }

procedure TEventDispatchCarrier.RunOnMainThread;
begin
  if not Assigned(Connection) then
    Exit;
  case Kind of
    edkChunk:
      if Assigned(Connection.FOnChunk) then
        Connection.FOnChunk(Connection, Chunk);
    edkDone:
      if Assigned(Connection.FOnDone) then
        Connection.FOnDone(Connection, FullText, SessionId);
    edkError:
      if Assigned(Connection.FOnError) then
        Connection.FOnError(Connection, ErrorMsg);
  end;
end;

{ TPromptRunCarrier }

procedure TPromptRunCarrier.HandleChunk(const AChunk: TAefosAIChunk);
begin
  if AChunk.SessionId <> '' then
    SessionId := AChunk.SessionId;
  if AChunk.FullText <> '' then
    FullText := AChunk.FullText;
  if AChunk.Error <> '' then
    LastError := AChunk.Error;

  if AChunk.Done then
  begin
    // Only RECORD the end here. The terminal event (Done or Error) is dispatched
    // by ExecuteMessageInternal, AFTER the turn is written to the history -- so a
    // handler that reads GetHistory inside OnDone already sees this turn.
    DoneFired := True;
  end
  else
  begin
    Connection.DispatchChunkEvent(AChunk, MarshalEvents);
  end;
end;

{ TAIPromptWorkerThread }

constructor TAIPromptWorkerThread.Create(AConnection: TAefosAIConnection;
  const APrompt: string; AMarshal: Boolean);
begin
  Create(AConnection, TAefosAIMessage.User(APrompt), AMarshal);
end;

constructor TAIPromptWorkerThread.Create(AConnection: TAefosAIConnection;
  const AMessage: TAefosAIMessage; AMarshal: Boolean);
begin
  FConnection := AConnection;
  FMessage := AMessage;
  FMarshal := AMarshal;
  FreeOnTerminate := False;
  inherited Create(False);
end;

procedure TAIPromptWorkerThread.Execute;
begin
  try
    FConnection.ExecuteMessageInternal(FMessage, FMarshal);
  except
    on E: Exception do
      FConnection.DispatchErrorEvent(E.Message, FMarshal);
  end;
end;

{ TAefosAIAskBuilder }

constructor TAefosAIAskBuilder.Create(AConnection: TAefosAIConnection;
  const APrompt: string);
begin
  inherited Create;
  FConnection := AConnection;
  FPromptText := APrompt;
  SetLength(FAttachments, 0);
end;

destructor TAefosAIAskBuilder.Destroy;
begin
  SetLength(FAttachments, 0);
  inherited Destroy;
end;

procedure TAefosAIAskBuilder.AppendAttachment(const AAttachment: TAefosAIAttachment);
var
  LLen: Integer;
begin
  LLen := Length(FAttachments);
  SetLength(FAttachments, LLen + 1);
  FAttachments[LLen] := AAttachment;
end;

function TAefosAIAskBuilder.Text(const AText: string): IAefosAIAskBuilder;
begin
  if FPromptText = '' then
    FPromptText := AText
  else if AText <> '' then
    FPromptText := FPromptText + #10 + AText;
  Result := Self;
end;

function TAefosAIAskBuilder.Image(const AFilePath: string): IAefosAIAskBuilder;
var
  LBase64: string;
  LMime: string;
  LName: string;
begin
  LBase64 := AefosFileToBase64(AFilePath);
  LMime := AefosDetectMimeType(AFilePath, 'image/png');
  LName := ExtractFileName(AFilePath);
  AppendAttachment(TAefosAIAttachment.CreateImage(LName, LMime, LBase64));
  Result := Self;
end;

function TAefosAIAskBuilder.Image(AStream: TStream; const AMimeType: string;
  const AFileName: string): IAefosAIAskBuilder;
var
  LBase64: string;
  LMime: string;
begin
  LBase64 := AefosStreamToBase64(AStream);
  LMime := AMimeType;
  if LMime = '' then
    LMime := 'image/png';
  AppendAttachment(TAefosAIAttachment.CreateImage(AFileName, LMime, LBase64));
  Result := Self;
end;

function TAefosAIAskBuilder.File_(const AFilePath: string;
  const AMimeType: string): IAefosAIAskBuilder;
var
  LBase64: string;
  LMime: string;
  LName: string;
begin
  LBase64 := AefosFileToBase64(AFilePath);
  LMime := AMimeType;
  if LMime = '' then
    LMime := AefosDetectMimeType(AFilePath, 'application/octet-stream');
  LName := ExtractFileName(AFilePath);
  AppendAttachment(TAefosAIAttachment.CreateFile(LName, LMime, LBase64));
  Result := Self;
end;

function TAefosAIAskBuilder.File_(AStream: TStream; const AFileName: string;
  const AMimeType: string): IAefosAIAskBuilder;
var
  LBase64: string;
  LMime: string;
begin
  LBase64 := AefosStreamToBase64(AStream);
  LMime := AMimeType;
  if LMime = '' then
    LMime := AefosDetectMimeType(AFileName, 'application/octet-stream');
  AppendAttachment(TAefosAIAttachment.CreateFile(AFileName, LMime, LBase64));
  Result := Self;
end;

function TAefosAIAskBuilder.Attach(const AAttachment: TAefosAIAttachment): IAefosAIAskBuilder;
begin
  AppendAttachment(AAttachment);
  Result := Self;
end;

function TAefosAIAskBuilder.FromDataSet(ADataSet: TObject): IAefosAIAskBuilder;
var
  LConverter: TAefosAIAskDataSetConverter;
begin
  // Parentheses are NOT optional here: without them Delphi assigns the
  // function's own address, not the procedural value it returns (E2010).
  LConverter := AefosAIAskDataSetConverter();
  if not Assigned(LConverter) then
    raise EAefosAIError.Create('FromDataSet requires Aefos.Comp.AI.DataSet in uses');
  LConverter(Self, ADataSet);
  Result := Self;
end;

function TAefosAIAskBuilder.BuildMessage: TAefosAIMessage;
begin
  Result := TAefosAIMessage.UserWithAttachments(FPromptText, FAttachments);
end;

function TAefosAIAskBuilder.Send: string;
begin
  if not Assigned(FConnection) then
    raise EAefosAIError.Create('Connection is not assigned to AskBuilder');
  Result := FConnection.SendMessage(BuildMessage);
end;

procedure TAefosAIAskBuilder.SendAsync;
begin
  if not Assigned(FConnection) then
    raise EAefosAIError.Create('Connection is not assigned to AskBuilder');
  FConnection.SendMessageAsync(BuildMessage);
end;

{ TAefosAIConnection }

constructor TAefosAIConnection.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FLock := SyncObjs.TCriticalSection.Create;
  FHistory := TList<TAefosAIMessage>.Create;
  FTemperature := 0.7;
  FMaxTokens := 0;
  FConnected := False;
  FStreamedConnected := False;
  FKeepHistory := True;
  FSynchronizeEvents := True;
  FSessionId := '';
  FAsyncThread := nil;
end;

destructor TAefosAIConnection.Destroy;
begin
  Disconnect;
  if Assigned(FProviderLink) then
  begin
    FProviderLink.RemoveFreeNotification(Self);
    FProviderLink := nil;
  end;
  if Assigned(FMCPServer) then
  begin
    FMCPServer.RemoveFreeNotification(Self);
    FMCPServer := nil;
  end;
  FreeAndNil(FHistory);
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TAefosAIConnection.Loaded;
begin
  inherited Loaded;
  if FStreamedConnected and (not (csDesigning in ComponentState)) then
  begin
    FStreamedConnected := False;
    Connect;
  end;
end;

procedure TAefosAIConnection.Notification(AComponent: TComponent;
  Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if Operation = opRemove then
  begin
    if AComponent = FProviderLink then
    begin
      if FConnected then
        Disconnect;
      FProviderLink := nil;
    end
    else if AComponent = FMCPServer then
    begin
      FMCPServer := nil;
    end;
  end;
end;

procedure TAefosAIConnection.SetProviderLink(const AValue: TAefosAIProviderLink);
begin
  if FProviderLink = AValue then
    Exit;
  if FConnected and (not (csDesigning in ComponentState)) and (not (csLoading in ComponentState)) then
    Disconnect;
  if Assigned(FProviderLink) then
    FProviderLink.RemoveFreeNotification(Self);
  FProviderLink := AValue;
  if Assigned(FProviderLink) then
    FProviderLink.FreeNotification(Self);
end;

procedure TAefosAIConnection.SetMCPServer(const AValue: TAefosMCPServer);
begin
  if FMCPServer = AValue then
    Exit;
  if Assigned(FMCPServer) then
    FMCPServer.RemoveFreeNotification(Self);
  FMCPServer := AValue;
  if Assigned(FMCPServer) then
    FMCPServer.FreeNotification(Self);
end;

function TAefosAIConnection.GetConnected: Boolean;
begin
  if csDesigning in ComponentState then
    Result := FConnected
  else if csLoading in ComponentState then
    Result := FStreamedConnected
  else
  begin
    FLock.Enter;
    try
      Result := FConnected and Assigned(FProvider) and FProvider.IsConnected;
    finally
      FLock.Leave;
    end;
  end;
end;

procedure TAefosAIConnection.SetConnected(AValue: Boolean);
begin
  if csLoading in ComponentState then
  begin
    FStreamedConnected := AValue;
    Exit;
  end;
  if csDesigning in ComponentState then
  begin
    FConnected := AValue;
    Exit;
  end;
  if AValue then
    Connect
  else
    Disconnect;
end;

procedure TAefosAIConnection.ReapAsyncThread;
begin
  if Assigned(FAsyncThread) and FAsyncThread.Finished then
  begin
    FAsyncThread.Free;
    FAsyncThread := nil;
  end;
end;

procedure TAefosAIConnection.WaitAndFreeAsyncThread;
var
  LThread: TThread;
  LDeadline: UInt64;
  LDone: Boolean;
begin
  LThread := FAsyncThread;
  if not Assigned(LThread) then
    Exit;
  FAsyncThread := nil;
  LDeadline := GetTickCount64 + 5000;
  repeat
    LDone := WaitForSingleObject(LThread.Handle, 25) = WAIT_OBJECT_0;
    if (not LDone) and (TThread.CurrentThread.ThreadID = MainThreadID) then
      CheckSynchronize;
  until LDone or (GetTickCount64 > LDeadline);
  if LDone then
    LThread.Free;
end;

procedure TAefosAIConnection.Connect;
var
  LProvider: IAefosAIProvider;
  LErr: string;
begin
  if csDesigning in ComponentState then
  begin
    FConnected := True;
    Exit;
  end;
  if GetConnected then
    Exit;

  if not Assigned(FProviderLink) then
    raise EAefosAIError.Create('ProviderLink is not assigned');

  if Assigned(FOnBeforeConnect) then
    FOnBeforeConnect(Self);

  LProvider := FProviderLink.CreateProvider;
  if not Assigned(LProvider) then
    raise EAefosAIError.Create('ProviderLink.CreateProvider returned nil');

  if not LProvider.Connect(LErr) then
    raise EAefosAIError.Create(LErr);

  FLock.Enter;
  try
    FProvider := LProvider;
    FConnected := True;
  finally
    FLock.Leave;
  end;

  if Assigned(FOnAfterConnect) then
    FOnAfterConnect(Self);
end;

procedure TAefosAIConnection.Disconnect;
var
  LProvider: IAefosAIProvider;
  LWasConnected: Boolean;
begin
  if csDesigning in ComponentState then
  begin
    FConnected := False;
    Exit;
  end;

  FLock.Enter;
  try
    LProvider := FProvider;
    LWasConnected := FConnected;
    FConnected := False;
    FProvider := nil;
    FSessionId := '';
  finally
    FLock.Leave;
  end;

  if Assigned(LProvider) then
  begin
    LProvider.Cancel;
    LProvider.Disconnect;
  end;

  WaitAndFreeAsyncThread;

  if LWasConnected and Assigned(FOnAfterDisconnect) then
    FOnAfterDisconnect(Self);
end;

procedure TAefosAIConnection.Cancel;
var
  LProvider: IAefosAIProvider;
begin
  FLock.Enter;
  try
    LProvider := FProvider;
  finally
    FLock.Leave;
  end;
  if Assigned(LProvider) then
    LProvider.Cancel;
end;

procedure TAefosAIConnection.ClearHistory;
begin
  FLock.Enter;
  try
    FHistory.Clear;
    FSessionId := '';
  finally
    FLock.Leave;
  end;
end;

function TAefosAIConnection.GetHistory: TArray<TAefosAIMessage>;
var
  LIdx: Integer;
begin
  FLock.Enter;
  try
    SetLength(Result, FHistory.Count);
    for LIdx := 0 to FHistory.Count - 1 do
      Result[LIdx] := FHistory[LIdx];
  finally
    FLock.Leave;
  end;
end;

function TAefosAIConnection.SessionId: string;
begin
  FLock.Enter;
  try
    Result := FSessionId;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosAIConnection.DispatchChunkEvent(const AChunk: TAefosAIChunk;
  AMarshal: Boolean);
var
  LCarrier: TEventDispatchCarrier;
begin
  if not Assigned(FOnChunk) then
    Exit;
  if (not AMarshal) or (TThread.CurrentThread.ThreadID = MainThreadID) then
    FOnChunk(Self, AChunk)
  else
  begin
    LCarrier := TEventDispatchCarrier.Create;
    try
      LCarrier.Connection := Self;
      LCarrier.Kind := edkChunk;
      LCarrier.Chunk := AChunk;
      TThread.Synchronize(nil, LCarrier.RunOnMainThread);
    finally
      LCarrier.Free;
    end;
  end;
end;

procedure TAefosAIConnection.DispatchDoneEvent(const AFullText,
  ASessionId: string; AMarshal: Boolean);
var
  LCarrier: TEventDispatchCarrier;
begin
  if not Assigned(FOnDone) then
    Exit;
  if (not AMarshal) or (TThread.CurrentThread.ThreadID = MainThreadID) then
    FOnDone(Self, AFullText, ASessionId)
  else
  begin
    LCarrier := TEventDispatchCarrier.Create;
    try
      LCarrier.Connection := Self;
      LCarrier.Kind := edkDone;
      LCarrier.FullText := AFullText;
      LCarrier.SessionId := ASessionId;
      TThread.Synchronize(nil, LCarrier.RunOnMainThread);
    finally
      LCarrier.Free;
    end;
  end;
end;

procedure TAefosAIConnection.DispatchErrorEvent(const AError: string;
  AMarshal: Boolean);
var
  LCarrier: TEventDispatchCarrier;
begin
  if not Assigned(FOnError) then
    Exit;
  if (not AMarshal) or (TThread.CurrentThread.ThreadID = MainThreadID) then
    FOnError(Self, AError)
  else
  begin
    LCarrier := TEventDispatchCarrier.Create;
    try
      LCarrier.Connection := Self;
      LCarrier.Kind := edkError;
      LCarrier.ErrorMsg := AError;
      TThread.Synchronize(nil, LCarrier.RunOnMainThread);
    finally
      LCarrier.Free;
    end;
  end;
end;

function TAefosAIConnection.BuildRequestForMessage(const AMessage: TAefosAIMessage): TAefosAIRequest;
var
  LCount: Integer;
  LIdx: Integer;
  LMcpHost: string;
  LMcpPath: string;
begin
  FLock.Enter;
  try
    Result.Model := Trim(FModel);
    if (Result.Model = '') and Assigned(FProviderLink) then
      Result.Model := Trim(FProviderLink.DefaultModel);
    Result.SystemPrompt := FSystemPrompt;
    Result.Temperature := FTemperature;
    Result.MaxTokens := FMaxTokens;
    Result.SessionId := FSessionId;

    if FKeepHistory then
    begin
      LCount := FHistory.Count;
      SetLength(Result.Messages, LCount + 1);
      for LIdx := 0 to LCount - 1 do
        Result.Messages[LIdx] := FHistory[LIdx];
      Result.Messages[LCount] := AMessage;
    end
    else
    begin
      SetLength(Result.Messages, 1);
      Result.Messages[0] := AMessage;
    end;
  finally
    FLock.Leave;
  end;

  Result.McpServerUrl := '';
  Result.McpAuthToken := '';
  if Assigned(FMCPServer) then
  begin
    LMcpHost := Trim(FMCPServer.Host);
    if (LMcpHost = '') or (LMcpHost = '0.0.0.0') then
      LMcpHost := '127.0.0.1';
    LMcpPath := Trim(FMCPServer.EndpointPath);
    if LMcpPath = '' then
      LMcpPath := '/mcp'
    else if LMcpPath[1] <> '/' then
      LMcpPath := '/' + LMcpPath;
    Result.McpServerUrl := Format('http://%s:%d%s', [LMcpHost, FMCPServer.Port, LMcpPath]);
    Result.McpAuthToken := FMCPServer.AuthToken;
  end;
end;

function TAefosAIConnection.ExecuteMessageInternal(const AMessage: TAefosAIMessage;
  AMarshalEvents: Boolean): string;
var
  LProvider: IAefosAIProvider;
  LRequest: TAefosAIRequest;
  LCarrier: TPromptRunCarrier;
  LOk: Boolean;
begin
  Result := '';
  if not GetConnected then
    Connect;

  FLock.Enter;
  try
    LProvider := FProvider;
  finally
    FLock.Leave;
  end;

  if not Assigned(LProvider) then
    raise EAefosAIError.Create('AI provider is not connected');

  LRequest := BuildRequestForMessage(AMessage);
  LCarrier := TPromptRunCarrier.Create;
  try
    LCarrier.Connection := Self;
    LCarrier.MarshalEvents := AMarshalEvents;
    LCarrier.FullText := '';
    LCarrier.SessionId := LRequest.SessionId;
    LCarrier.LastError := '';
    LCarrier.DoneFired := False;

    LOk := LProvider.SendPrompt(LRequest, LCarrier.HandleChunk);
    Result := LCarrier.FullText;

    if LOk and (LCarrier.LastError = '') then
    begin
      FLock.Enter;
      try
        if LCarrier.SessionId <> '' then
          FSessionId := LCarrier.SessionId;
        if FKeepHistory then
        begin
          FHistory.Add(AMessage);
          FHistory.Add(TAefosAIMessage.Assistant(LCarrier.FullText));
        end;
      finally
        FLock.Leave;
      end;
      // History is written above; only now does the turn count as finished.
      DispatchDoneEvent(LCarrier.FullText, LCarrier.SessionId, AMarshalEvents);
    end
    else
    begin
      if LCarrier.LastError <> '' then
        DispatchErrorEvent(LCarrier.LastError, AMarshalEvents)
      else if LCarrier.DoneFired then
        // The provider ended the stream cleanly even though SendPrompt reported
        // failure: its own verdict wins, as it did before this reordering.
        DispatchDoneEvent(LCarrier.FullText, LCarrier.SessionId, AMarshalEvents)
      else
        DispatchErrorEvent('AI provider prompt failed', AMarshalEvents);
    end;
  finally
    LCarrier.Free;
  end;
end;

function TAefosAIConnection.SendPrompt(const APrompt: string): string;
begin
  Result := SendMessage(TAefosAIMessage.User(APrompt));
end;

procedure TAefosAIConnection.SendPromptAsync(const APrompt: string);
begin
  SendMessageAsync(TAefosAIMessage.User(APrompt));
end;

function TAefosAIConnection.SendMessage(const AMessage: TAefosAIMessage): string;
begin
  Result := ExecuteMessageInternal(AMessage, False);
end;

procedure TAefosAIConnection.SendMessageAsync(const AMessage: TAefosAIMessage);
begin
  if not GetConnected then
    Connect;
  ReapAsyncThread;
  if Assigned(FAsyncThread) then
    raise EAefosAIError.Create('An asynchronous prompt is already running');
  FAsyncThread := TAIPromptWorkerThread.Create(Self, AMessage, FSynchronizeEvents);
end;

function TAefosAIConnection.Ask(const APrompt: string): IAefosAIAskBuilder;
begin
  Result := TAefosAIAskBuilder.Create(Self, APrompt);
end;

function TAefosAIConnection.ListModels(out AModels: TArray<string>;
  out AError: string): Boolean;
var
  LProvider: IAefosAIProvider;
begin
  SetLength(AModels, 0);
  AError := '';
  if not GetConnected then
  begin
    if not Assigned(FProviderLink) then
    begin
      AError := 'ProviderLink is not assigned';
      Exit(False);
    end;
    LProvider := FProviderLink.CreateProvider;
  end
  else
  begin
    FLock.Enter;
    try
      LProvider := FProvider;
    finally
      FLock.Leave;
    end;
  end;

  if not Assigned(LProvider) then
  begin
    AError := 'AI provider unavailable';
    Exit(False);
  end;

  Result := LProvider.ListModels(AModels, AError);
end;

end.
