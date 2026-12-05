unit Aefos.Comp.AI.Provider.ACP;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  SyncObjs,
  {$IFDEF FPC}
  Windows,
  {$ELSE}
  Winapi.Windows,
  {$ENDIF}
  Aefos.Compat.Json,
  Aefos.Comp.AI.Types,
  Aefos.Comp.AI.ProviderLink;

type
  IAefosACPProcessTransport = interface
    ['{8B2F1D10-4A21-4E5B-9C11-2F4A7B8C9003}']
    function Start(const AExe, AArgs, AWorkDir: string;
      const AEnvVars: TArray<TAefosAIHeader>; out AError: string): Boolean;
    procedure Stop;
    function IsRunning: Boolean;
    function WriteLine(const ALine: string): Boolean;
    function ReadLine(out ALine: string; ATimeoutMs: Integer): Boolean;
  end;

  TAefosACPStdioTransport = class(TInterfacedObject, IAefosACPProcessTransport)
  private
    FLock: SyncObjs.TCriticalSection;
    FProcessHandle: THandle;
    FThreadHandle: THandle;
    FStdinWrite: THandle;
    FStdoutRead: THandle;
    FReadBuf: TBytes;
    FRunning: Boolean;
    procedure CloseHandles;
    function BuildEnvironmentBlock(const AEnvVars: TArray<TAefosAIHeader>): UnicodeString;
    function TryExtractLineFromBuf(out ALine: string): Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    function Start(const AExe, AArgs, AWorkDir: string;
      const AEnvVars: TArray<TAefosAIHeader>; out AError: string): Boolean;
    procedure Stop;
    function IsRunning: Boolean;
    function WriteLine(const ALine: string): Boolean;
    function ReadLine(out ALine: string; ATimeoutMs: Integer): Boolean;
  end;

  TAefosAIACPLink = class(TAefosAIProviderLink)
  private
    FExecutablePath: string;
    FArguments: string;
    FWorkingDirectory: string;
    FPassMcpEnv: Boolean;
    FCustomTransport: IAefosACPProcessTransport;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SetCustomTransport(const ATransport: IAefosACPProcessTransport);
    function ProviderId: string; override;
    function CreateProvider: IAefosAIProvider; override;
  published
    property ExecutablePath: string read FExecutablePath write FExecutablePath;
    property Arguments: string read FArguments write FArguments;
    property WorkingDirectory: string read FWorkingDirectory write FWorkingDirectory;
    property PassMcpEnv: Boolean read FPassMcpEnv write FPassMcpEnv default True;
  end;

implementation

{$IF not Declared(GetTickCount64)}
function GetTickCount64: UInt64; stdcall; external 'kernel32.dll' name 'GetTickCount64';
{$IFEND}

type
  TAefosAIACPProvider = class(TInterfacedObject, IAefosAIProvider)
  private
    FLock: SyncObjs.TCriticalSection;
    FExecutablePath: string;
    FArguments: string;
    FWorkingDirectory: string;
    FTimeoutMs: Integer;
    FPassMcpEnv: Boolean;
    FTransport: IAefosACPProcessTransport;
    FHasCustomTransport: Boolean;
    FConnected: Boolean;
    FCancelled: Boolean;
    FSessionId: string;
    FNextId: Int64;
    function NextRequestId: Int64;
    function IsCancelled: Boolean;
    function WaitForResponse(AExpectedId: Int64; out AResultObj: TJSONObject;
      out AErrorMsg: string; const AOnUpdate: TAefosAIChunkCallback;
      const ASessionId: string; var AFullText: string): Boolean;
    function CreateNewSession(const ARequest: TAefosAIRequest;
      out ASessionId, AErrorMsg: string): Boolean;
    function ExtractPromptText(const ARequest: TAefosAIRequest): string;
  public
    constructor Create(const AExe, AArgs, AWorkDir: string; ATimeoutMs: Integer;
      APassMcpEnv: Boolean; const ATransport: IAefosACPProcessTransport;
      AHasCustomTransport: Boolean);
    destructor Destroy; override;
    function ProviderId: string;
    function Connect(out AError: string): Boolean;
    procedure Disconnect;
    function IsConnected: Boolean;
    function SendPrompt(const ARequest: TAefosAIRequest;
      const AOnChunk: TAefosAIChunkCallback): Boolean;
    procedure Cancel;
    function ListModels(out AModels: TArray<string>; out AError: string): Boolean;
  end;

{ TAefosACPStdioTransport }

constructor TAefosACPStdioTransport.Create;
begin
  inherited Create;
  FLock := SyncObjs.TCriticalSection.Create;
  FProcessHandle := 0;
  FThreadHandle := 0;
  FStdinWrite := 0;
  FStdoutRead := 0;
  SetLength(FReadBuf, 0);
  FRunning := False;
end;

destructor TAefosACPStdioTransport.Destroy;
begin
  Stop;
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TAefosACPStdioTransport.CloseHandles;
begin
  if FStdinWrite <> 0 then
  begin
    CloseHandle(FStdinWrite);
    FStdinWrite := 0;
  end;
  if FStdoutRead <> 0 then
  begin
    CloseHandle(FStdoutRead);
    FStdoutRead := 0;
  end;
  if FThreadHandle <> 0 then
  begin
    CloseHandle(FThreadHandle);
    FThreadHandle := 0;
  end;
  if FProcessHandle <> 0 then
  begin
    CloseHandle(FProcessHandle);
    FProcessHandle := 0;
  end;
end;

function TAefosACPStdioTransport.BuildEnvironmentBlock(
  const AEnvVars: TArray<TAefosAIHeader>): UnicodeString;
var
  LEnvPtr: PWideChar;
  LP: PWideChar;
  LList: TStringList;
  LIdx: Integer;
  LEntry: string;
  LEqPos: Integer;
  LKey: string;
  LFound: Boolean;
  LJ: Integer;
  LExistingKey: string;
  LSb: TStringBuilder;
begin
  Result := '';
  if Length(AEnvVars) = 0 then
    Exit;

  LList := TStringList.Create;
  try
    LEnvPtr := GetEnvironmentStringsW;
    if Assigned(LEnvPtr) then
    begin
      try
        LP := LEnvPtr;
        while LP^ <> #0 do
        begin
          LEntry := string(LP);
          LList.Add(LEntry);
          Inc(LP, Length(LEntry) + 1);
        end;
      finally
        FreeEnvironmentStringsW(LEnvPtr);
      end;
    end;

    for LIdx := 0 to Length(AEnvVars) - 1 do
    begin
      LKey := Trim(AEnvVars[LIdx].Name);
      if LKey = '' then
        Continue;
      LFound := False;
      for LJ := 0 to LList.Count - 1 do
      begin
        LEqPos := Pos('=', LList[LJ]);
        if LEqPos > 1 then
        begin
          LExistingKey := Copy(LList[LJ], 1, LEqPos - 1);
          if SameText(LExistingKey, LKey) then
          begin
            LList[LJ] := LKey + '=' + AEnvVars[LIdx].Value;
            LFound := True;
            Break;
          end;
        end;
      end;
      if not LFound then
        LList.Add(LKey + '=' + AEnvVars[LIdx].Value);
    end;

    LSb := TStringBuilder.Create;
    try
      for LIdx := 0 to LList.Count - 1 do
      begin
        LSb.Append(LList[LIdx]);
        LSb.Append(#0);
      end;
      LSb.Append(#0);
      Result := UnicodeString(LSb.ToString);
    finally
      LSb.Free;
    end;
  finally
    LList.Free;
  end;
end;

function TAefosACPStdioTransport.Start(const AExe, AArgs, AWorkDir: string;
  const AEnvVars: TArray<TAefosAIHeader>; out AError: string): Boolean;
var
  LSecAttr: TSecurityAttributes;
  LStdinRead: THandle;
  LStdoutWrite: THandle;
  LStartup: TStartupInfoW;
  LProcInfo: TProcessInformation;
  LCmdLine: UnicodeString;
  LWorkDir: UnicodeString;
  LWorkDirPtr: PWideChar;
  LEnvBlock: UnicodeString;
  LEnvPtr: Pointer;
  LFlags: DWORD;
begin
  Result := False;
  AError := '';
  Stop;

  if Trim(AExe) = '' then
  begin
    AError := 'ACP ExecutablePath cannot be empty';
    Exit;
  end;

  FillChar(LSecAttr, SizeOf(LSecAttr), 0);
  LSecAttr.nLength := SizeOf(LSecAttr);
  LSecAttr.bInheritHandle := True;
  LSecAttr.lpSecurityDescriptor := nil;

  LStdinRead := 0;
  LStdoutWrite := 0;
  if not CreatePipe(LStdinRead, FStdinWrite, @LSecAttr, 0) then
  begin
    AError := Format('CreatePipe(stdin) failed (%d)', [GetLastError]);
    Exit;
  end;
  if not CreatePipe(FStdoutRead, LStdoutWrite, @LSecAttr, 0) then
  begin
    CloseHandle(LStdinRead);
    CloseHandles;
    AError := Format('CreatePipe(stdout) failed (%d)', [GetLastError]);
    Exit;
  end;

  SetHandleInformation(FStdinWrite, HANDLE_FLAG_INHERIT, 0);
  SetHandleInformation(FStdoutRead, HANDLE_FLAG_INHERIT, 0);

  FillChar(LStartup, SizeOf(LStartup), 0);
  LStartup.cb := SizeOf(LStartup);
  LStartup.dwFlags := STARTF_USESTDHANDLES or STARTF_USESHOWWINDOW;
  LStartup.wShowWindow := SW_HIDE;
  LStartup.hStdInput := LStdinRead;
  LStartup.hStdOutput := LStdoutWrite;
  LStartup.hStdError := LStdoutWrite;

  if Trim(AArgs) <> '' then
    LCmdLine := UnicodeString('"' + AExe + '" ' + AArgs)
  else
    LCmdLine := UnicodeString('"' + AExe + '"');
  UniqueString(LCmdLine);

  if Trim(AWorkDir) <> '' then
  begin
    LWorkDir := UnicodeString(AWorkDir);
    LWorkDirPtr := PWideChar(LWorkDir);
  end
  else
    LWorkDirPtr := nil;

  LEnvBlock := BuildEnvironmentBlock(AEnvVars);
  if LEnvBlock <> '' then
  begin
    LEnvPtr := PWideChar(LEnvBlock);
    LFlags := CREATE_NO_WINDOW or CREATE_UNICODE_ENVIRONMENT;
  end
  else
  begin
    LEnvPtr := nil;
    LFlags := CREATE_NO_WINDOW;
  end;

  FillChar(LProcInfo, SizeOf(LProcInfo), 0);
  if not CreateProcessW(nil, PWideChar(LCmdLine), nil, nil, True, LFlags,
    LEnvPtr, LWorkDirPtr, LStartup, LProcInfo) then
  begin
    AError := Format('CreateProcessW failed (%d)', [GetLastError]);
    CloseHandle(LStdinRead);
    CloseHandle(LStdoutWrite);
    CloseHandles;
    Exit;
  end;

  CloseHandle(LStdinRead);
  CloseHandle(LStdoutWrite);

  FProcessHandle := LProcInfo.hProcess;
  FThreadHandle := LProcInfo.hThread;
  SetLength(FReadBuf, 0);
  FRunning := True;
  Result := True;
end;

procedure TAefosACPStdioTransport.Stop;
begin
  FLock.Enter;
  try
    FRunning := False;
    if FStdinWrite <> 0 then
    begin
      CloseHandle(FStdinWrite);
      FStdinWrite := 0;
    end;
    if FProcessHandle <> 0 then
    begin
      if WaitForSingleObject(FProcessHandle, 200) = WAIT_TIMEOUT then
        TerminateProcess(FProcessHandle, 1);
    end;
    CloseHandles;
    SetLength(FReadBuf, 0);
  finally
    FLock.Leave;
  end;
end;

function TAefosACPStdioTransport.IsRunning: Boolean;
begin
  FLock.Enter;
  try
    if not FRunning then
      Exit(False);
    if FProcessHandle = 0 then
      Exit(False);
    Result := WaitForSingleObject(FProcessHandle, 0) = WAIT_TIMEOUT;
    if not Result then
      FRunning := False;
  finally
    FLock.Leave;
  end;
end;

function TAefosACPStdioTransport.WriteLine(const ALine: string): Boolean;
var
  LPayload: TBytes;
  LOffset: Integer;
  LRem: Integer;
  LWritten: DWORD;
begin
  Result := False;
  if not IsRunning then
    Exit;
  LPayload := TEncoding.UTF8.GetBytes(ALine + #10);
  LOffset := 0;
  LRem := Length(LPayload);
  while LRem > 0 do
  begin
    LWritten := 0;
    if not WriteFile(FStdinWrite, LPayload[LOffset], DWORD(LRem), LWritten, nil) then
      Exit;
    if LWritten = 0 then
      Exit;
    Inc(LOffset, Integer(LWritten));
    Dec(LRem, Integer(LWritten));
  end;
  Result := True;
end;

function TAefosACPStdioTransport.TryExtractLineFromBuf(out ALine: string): Boolean;
var
  LIdx: Integer;
  LLen: Integer;
  LRem: Integer;
begin
  Result := False;
  ALine := '';
  for LIdx := 0 to Length(FReadBuf) - 1 do
  begin
    if FReadBuf[LIdx] = 10 then
    begin
      LLen := LIdx;
      if (LLen > 0) and (FReadBuf[LLen - 1] = 13) then
        Dec(LLen);
      if LLen > 0 then
        ALine := TEncoding.UTF8.GetString(FReadBuf, 0, LLen)
      else
        ALine := '';
      LRem := Length(FReadBuf) - (LIdx + 1);
      if LRem > 0 then
        Move(FReadBuf[LIdx + 1], FReadBuf[0], LRem);
      SetLength(FReadBuf, LRem);
      Exit(True);
    end;
  end;
end;

function TAefosACPStdioTransport.ReadLine(out ALine: string; ATimeoutMs: Integer): Boolean;
var
  LDeadline: UInt64;
  LAvail: DWORD;
  LChunk: array[0..4095] of Byte;
  LRead: DWORD;
  LOldLen: Integer;
begin
  ALine := '';
  if TryExtractLineFromBuf(ALine) then
    Exit(True);

  if ATimeoutMs <= 0 then
    ATimeoutMs := 30000;
  LDeadline := GetTickCount64 + UInt64(ATimeoutMs);

  while GetTickCount64 <= LDeadline do
  begin
    if FStdoutRead = 0 then
      Exit(False);
    LAvail := 0;
    if PeekNamedPipe(FStdoutRead, nil, 0, nil, @LAvail, nil) and (LAvail > 0) then
    begin
      LRead := 0;
      if ReadFile(FStdoutRead, LChunk[0], SizeOf(LChunk), LRead, nil) and (LRead > 0) then
      begin
        LOldLen := Length(FReadBuf);
        SetLength(FReadBuf, LOldLen + Integer(LRead));
        Move(LChunk[0], FReadBuf[LOldLen], Integer(LRead));
        if TryExtractLineFromBuf(ALine) then
          Exit(True);
      end
      else
        Exit(False);
    end
    else
    begin
      if not IsRunning then
      begin
        if Length(FReadBuf) > 0 then
        begin
          ALine := TEncoding.UTF8.GetString(FReadBuf);
          SetLength(FReadBuf, 0);
          Exit(Trim(ALine) <> '');
        end;
        Exit(False);
      end;
      Sleep(10);
    end;
  end;
  Result := False;
end;

{ TAefosAIACPLink }

constructor TAefosAIACPLink.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FPassMcpEnv := True;
end;

destructor TAefosAIACPLink.Destroy;
begin
  FCustomTransport := nil;
  inherited Destroy;
end;

procedure TAefosAIACPLink.SetCustomTransport(const ATransport: IAefosACPProcessTransport);
begin
  FCustomTransport := ATransport;
end;

function TAefosAIACPLink.ProviderId: string;
begin
  Result := 'acp';
end;

function TAefosAIACPLink.CreateProvider: IAefosAIProvider;
var
  LTransport: IAefosACPProcessTransport;
  LHasCustom: Boolean;
begin
  if Assigned(FCustomTransport) then
  begin
    LTransport := FCustomTransport;
    LHasCustom := True;
  end
  else
  begin
    LTransport := TAefosACPStdioTransport.Create;
    LHasCustom := False;
  end;
  Result := TAefosAIACPProvider.Create(
    FExecutablePath, FArguments, FWorkingDirectory, TimeoutMs,
    FPassMcpEnv, LTransport, LHasCustom);
end;

{ TAefosAIACPProvider }

constructor TAefosAIACPProvider.Create(const AExe, AArgs, AWorkDir: string;
  ATimeoutMs: Integer; APassMcpEnv: Boolean;
  const ATransport: IAefosACPProcessTransport; AHasCustomTransport: Boolean);
begin
  inherited Create;
  FLock := SyncObjs.TCriticalSection.Create;
  FExecutablePath := AExe;
  FArguments := AArgs;
  FWorkingDirectory := AWorkDir;
  FTimeoutMs := ATimeoutMs;
  FPassMcpEnv := APassMcpEnv;
  FTransport := ATransport;
  FHasCustomTransport := AHasCustomTransport;
  FConnected := False;
  FCancelled := False;
  FSessionId := '';
  FNextId := 0;
end;

destructor TAefosAIACPProvider.Destroy;
begin
  Disconnect;
  FTransport := nil;
  FreeAndNil(FLock);
  inherited Destroy;
end;

function TAefosAIACPProvider.ProviderId: string;
begin
  Result := 'acp';
end;

function TAefosAIACPProvider.NextRequestId: Int64;
begin
  FLock.Enter;
  try
    Inc(FNextId);
    Result := FNextId;
  finally
    FLock.Leave;
  end;
end;

function TAefosAIACPProvider.IsCancelled: Boolean;
begin
  FLock.Enter;
  try
    Result := FCancelled;
  finally
    FLock.Leave;
  end;
end;

function TAefosAIACPProvider.IsConnected: Boolean;
begin
  FLock.Enter;
  try
    Result := FConnected and Assigned(FTransport) and FTransport.IsRunning;
  finally
    FLock.Leave;
  end;
end;

function TAefosAIACPProvider.WaitForResponse(AExpectedId: Int64;
  out AResultObj: TJSONObject; out AErrorMsg: string;
  const AOnUpdate: TAefosAIChunkCallback; const ASessionId: string;
  var AFullText: string): Boolean;
var
  LLine: string;
  LJson: TJSONValue;
  LObj: TJSONObject;
  LMethod: string;
  LDelta: string;
  LContentType: string;
  LImageMime: string;
  LImageData: string;
  LChunk: TAefosAIChunk;
  LRespId: Int64;
  LResVal: TJSONValue;
  LErrMsg: string;
begin
  Result := False;
  AResultObj := nil;
  AErrorMsg := '';

  while not IsCancelled do
  begin
    if not FTransport.ReadLine(LLine, FTimeoutMs) then
    begin
      if IsCancelled then
        AErrorMsg := 'Cancelled'
      else
        AErrorMsg := 'ACP transport closed or timed out waiting for response';
      Exit(False);
    end;

    if Trim(LLine) = '' then
      Continue;

    LJson := TJSONObject.ParseJSONValue(LLine);
    if not Assigned(LJson) then
      Continue;
    try
      if not (LJson is TJSONObject) then
        Continue;
      LObj := TJSONObject(LJson);

      if LObj.TryGetString('method', LMethod) and (LMethod = 'session/update') then
      begin
        LContentType := '';
        if not LObj.TryGetString('params.update.content.type', LContentType) then
          LObj.TryGetString('params.update.type', LContentType);

        if SameText(LContentType, 'image') then
        begin
          LImageMime := '';
          if not LObj.TryGetString('params.update.content.mimeType', LImageMime) then
            if not LObj.TryGetString('params.update.content.mime_type', LImageMime) then
              if not LObj.TryGetString('params.update.mimeType', LImageMime) then
                LObj.TryGetString('params.update.mime_type', LImageMime);
          if LImageMime = '' then
            LImageMime := 'image/png';

          LImageData := '';
          if not LObj.TryGetString('params.update.content.data', LImageData) then
            if not LObj.TryGetString('params.update.content.base64', LImageData) then
              if not LObj.TryGetString('params.update.data', LImageData) then
                LObj.TryGetString('params.update.base64', LImageData);

          if Assigned(AOnUpdate) then
          begin
            LChunk.Delta := '';
            LChunk.Done := False;
            LChunk.FullText := AFullText;
            LChunk.SessionId := ASessionId;
            LChunk.Error := '';
            LChunk.Kind := aakImage;
            LChunk.MimeType := LImageMime;
            LChunk.Base64 := LImageData;
            AOnUpdate(LChunk);
          end;
          Continue;
        end;

        LDelta := '';
        if not LObj.TryGetString('params.update.content.text', LDelta) then
          if not LObj.TryGetString('params.update.text', LDelta) then
            LObj.TryGetString('params.delta', LDelta);
        if LDelta <> '' then
        begin
          AFullText := AFullText + LDelta;
          if Assigned(AOnUpdate) then
          begin
            LChunk.Delta := LDelta;
            LChunk.Done := False;
            LChunk.FullText := AFullText;
            LChunk.SessionId := ASessionId;
            LChunk.Error := '';
            LChunk.Kind := aakText;
            LChunk.MimeType := '';
            LChunk.Base64 := '';
            AOnUpdate(LChunk);
          end;
        end;
        Continue;
      end;

      if LObj.TryGetInt64('id', LRespId) and (LRespId = AExpectedId) then
      begin
        if Assigned(LObj.GetValue('error')) then
        begin
          if not LObj.TryGetString('error.message', LErrMsg) then
            LErrMsg := 'ACP JSON-RPC error';
          AErrorMsg := LErrMsg;
          Exit(False);
        end;
        LResVal := LObj.GetValue('result');
        if Assigned(LResVal) and (LResVal is TJSONObject) then
          AResultObj := TJSONObject(TJSONValue(LResVal.Clone))
        else
          AResultObj := TJSONObject.Create;
        Exit(True);
      end;
    finally
      LJson.Free;
    end;
  end;

  AErrorMsg := 'Cancelled';
end;

function TAefosAIACPProvider.Connect(out AError: string): Boolean;
var
  LEnvVars: TArray<TAefosAIHeader>;
  LInitId: Int64;
  LReq: TJSONObject;
  LParams: TJSONObject;
  LClientInfo: TJSONObject;
  LResObj: TJSONObject;
  LFullText: string;
begin
  Result := False;
  AError := '';

  if not Assigned(FTransport) then
  begin
    AError := 'No ACP transport configured';
    Exit;
  end;
  if (not FHasCustomTransport) and (Trim(FExecutablePath) = '') then
  begin
    AError := 'ACP ExecutablePath cannot be empty';
    Exit;
  end;

  FLock.Enter;
  try
    FCancelled := False;
    FSessionId := '';
  finally
    FLock.Leave;
  end;

  SetLength(LEnvVars, 0);
  if not FTransport.Start(FExecutablePath, FArguments, FWorkingDirectory, LEnvVars, AError) then
    Exit(False);

  LInitId := NextRequestId;
  LReq := TJSONObject.Create;
  try
    LReq.AddPair('jsonrpc', '2.0');
    LReq.AddPair('id', TJSONNumber.Create(LInitId));
    LReq.AddPair('method', 'initialize');

    LClientInfo := TJSONObject.Create;
    LClientInfo.AddPair('name', 'Aefos-AI-Client');
    LClientInfo.AddPair('version', '1.0.0');

    LParams := TJSONObject.Create;
    LParams.AddPair('protocolVersion', TJSONNumber.Create(1));
    LParams.AddPair('clientInfo', LClientInfo);
    LReq.AddPair('params', LParams);

    if not FTransport.WriteLine(LReq.ToJSON) then
    begin
      AError := 'Failed to write ACP initialize request';
      FTransport.Stop;
      Exit(False);
    end;
  finally
    LReq.Free;
  end;

  LFullText := '';
  if not WaitForResponse(LInitId, LResObj, AError, nil, '', LFullText) then
  begin
    FTransport.Stop;
    Exit(False);
  end;
  LResObj.Free;

  FLock.Enter;
  try
    FConnected := True;
  finally
    FLock.Leave;
  end;
  Result := True;
end;

procedure TAefosAIACPProvider.Disconnect;
begin
  FLock.Enter;
  try
    FCancelled := True;
    FConnected := False;
    FSessionId := '';
  finally
    FLock.Leave;
  end;
  if Assigned(FTransport) then
    FTransport.Stop;
end;

function TAefosAIACPProvider.CreateNewSession(const ARequest: TAefosAIRequest;
  out ASessionId, AErrorMsg: string): Boolean;
var
  LReqId: Int64;
  LReq: TJSONObject;
  LParams: TJSONObject;
  LMcpServers: TJSONArray;
  LMcpEntry: TJSONObject;
  LHdrs: TJSONArray;
  LHdrObj: TJSONObject;
  LCwd: string;
  LResObj: TJSONObject;
  LFullText: string;
begin
  ASessionId := '';
  AErrorMsg := '';

  LReqId := NextRequestId;
  LReq := TJSONObject.Create;
  try
    LReq.AddPair('jsonrpc', '2.0');
    LReq.AddPair('id', TJSONNumber.Create(LReqId));
    LReq.AddPair('method', 'session/new');

    LCwd := Trim(FWorkingDirectory);
    if LCwd = '' then
      LCwd := GetCurrentDir;

    LMcpServers := TJSONArray.Create;
    if Trim(ARequest.McpServerUrl) <> '' then
    begin
      LMcpEntry := TJSONObject.Create;
      LMcpEntry.AddPair('type', 'http');
      LMcpEntry.AddPair('name', 'aefos-erp');
      LMcpEntry.AddPair('url', Trim(ARequest.McpServerUrl));
      LHdrs := TJSONArray.Create;
      if Trim(ARequest.McpAuthToken) <> '' then
      begin
        LHdrObj := TJSONObject.Create;
        LHdrObj.AddPair('name', 'Authorization');
        LHdrObj.AddPair('value', 'Bearer ' + Trim(ARequest.McpAuthToken));
        LHdrs.AddElement(LHdrObj);
      end;
      LMcpEntry.AddPair('headers', LHdrs);
      LMcpServers.AddElement(LMcpEntry);
    end;

    LParams := TJSONObject.Create;
    LParams.AddPair('cwd', LCwd);
    LParams.AddPair('mcpServers', LMcpServers);
    LReq.AddPair('params', LParams);

    if not FTransport.WriteLine(LReq.ToJSON) then
    begin
      AErrorMsg := 'Failed to write ACP session/new request';
      Exit(False);
    end;
  finally
    LReq.Free;
  end;

  LFullText := '';
  if not WaitForResponse(LReqId, LResObj, AErrorMsg, nil, '', LFullText) then
    Exit(False);
  try
    if (not LResObj.TryGetString('sessionId', ASessionId)) or (Trim(ASessionId) = '') then
    begin
      AErrorMsg := 'ACP session/new response missing sessionId';
      Exit(False);
    end;
    Result := True;
  finally
    LResObj.Free;
  end;
end;

function TAefosAIACPProvider.ExtractPromptText(const ARequest: TAefosAIRequest): string;
var
  LIdx: Integer;
  LUserText: string;
begin
  LUserText := '';
  for LIdx := Length(ARequest.Messages) - 1 downto 0 do
  begin
    if ARequest.Messages[LIdx].Role = airUser then
    begin
      LUserText := ARequest.Messages[LIdx].Content;
      Break;
    end;
  end;
  if (LUserText = '') and (Length(ARequest.Messages) > 0) then
    LUserText := ARequest.Messages[Length(ARequest.Messages) - 1].Content;

  if Trim(ARequest.SystemPrompt) <> '' then
  begin
    if LUserText <> '' then
      Result := ARequest.SystemPrompt + #10#10 + LUserText
    else
      Result := ARequest.SystemPrompt;
  end
  else
    Result := LUserText;
end;

function TAefosAIACPProvider.SendPrompt(const ARequest: TAefosAIRequest;
  const AOnChunk: TAefosAIChunkCallback): Boolean;
var
  LConnectErr: string;
  LSessionId: string;
  LErrMsg: string;
  LPromptId: Int64;
  LReq: TJSONObject;
  LParams: TJSONObject;
  LPromptArr: TJSONArray;
  LPromptItem: TJSONObject;
  LResObj: TJSONObject;
  LFullText: string;
  LChunk: TAefosAIChunk;
  LUserText: string;
  LUserMsgIdx: Integer;
  LIdx: Integer;
  LAtt: TAefosAIAttachment;
  LAttObj: TJSONObject;
  LResEntry: TJSONObject;
begin
  FLock.Enter;
  try
    FCancelled := False;
    LSessionId := Trim(ARequest.SessionId);
    if LSessionId = '' then
      LSessionId := FSessionId;
  finally
    FLock.Leave;
  end;

  if not IsConnected then
  begin
    if not Connect(LConnectErr) then
    begin
      if Assigned(AOnChunk) then
      begin
        LChunk.Delta := '';
        LChunk.Done := True;
        LChunk.FullText := '';
        LChunk.SessionId := '';
        LChunk.Error := LConnectErr;
        LChunk.Kind := aakText;
        LChunk.MimeType := '';
        LChunk.Base64 := '';
        AOnChunk(LChunk);
      end;
      Exit(False);
    end;
  end;

  if LSessionId = '' then
  begin
    if not CreateNewSession(ARequest, LSessionId, LErrMsg) then
    begin
      if Assigned(AOnChunk) then
      begin
        LChunk.Delta := '';
        LChunk.Done := True;
        LChunk.FullText := '';
        LChunk.SessionId := '';
        LChunk.Error := LErrMsg;
        LChunk.Kind := aakText;
        LChunk.MimeType := '';
        LChunk.Base64 := '';
        AOnChunk(LChunk);
      end;
      Exit(False);
    end;
    FLock.Enter;
    try
      FSessionId := LSessionId;
    finally
      FLock.Leave;
    end;
  end;

  LPromptId := NextRequestId;
  LReq := TJSONObject.Create;
  try
    LReq.AddPair('jsonrpc', '2.0');
    LReq.AddPair('id', TJSONNumber.Create(LPromptId));
    LReq.AddPair('method', 'session/prompt');

    LPromptArr := TJSONArray.Create;

    LUserText := ExtractPromptText(ARequest);
    if LUserText <> '' then
    begin
      LPromptItem := TJSONObject.Create;
      LPromptItem.AddPair('type', 'text');
      LPromptItem.AddPair('text', LUserText);
      LPromptArr.AddElement(LPromptItem);
    end;

    LUserMsgIdx := -1;
    for LIdx := Length(ARequest.Messages) - 1 downto 0 do
    begin
      if ARequest.Messages[LIdx].Role = airUser then
      begin
        LUserMsgIdx := LIdx;
        Break;
      end;
    end;
    if (LUserMsgIdx < 0) and (Length(ARequest.Messages) > 0) then
      LUserMsgIdx := Length(ARequest.Messages) - 1;

    if LUserMsgIdx >= 0 then
    begin
      for LIdx := 0 to Length(ARequest.Messages[LUserMsgIdx].Attachments) - 1 do
      begin
        LAtt := ARequest.Messages[LUserMsgIdx].Attachments[LIdx];
        case LAtt.Kind of
          aakImage:
          begin
            LAttObj := TJSONObject.Create;
            LAttObj.AddPair('type', 'image');
            if LAtt.MimeType <> '' then
              LAttObj.AddPair('mimeType', LAtt.MimeType)
            else
              LAttObj.AddPair('mimeType', 'image/png');
            if LAtt.Base64 <> '' then
              LAttObj.AddPair('data', LAtt.Base64)
            else if LAtt.Uri <> '' then
              LAttObj.AddPair('uri', LAtt.Uri);
            LPromptArr.AddElement(LAttObj);
          end;
          aakFile:
          begin
            LAttObj := TJSONObject.Create;
            LAttObj.AddPair('type', 'resource');
            LResEntry := TJSONObject.Create;
            if LAtt.Uri <> '' then
              LResEntry.AddPair('uri', LAtt.Uri)
            else if LAtt.FileName <> '' then
              LResEntry.AddPair('uri', 'file:///' + LAtt.FileName)
            else
              LResEntry.AddPair('uri', 'file:///attachment');
            if LAtt.MimeType <> '' then
              LResEntry.AddPair('mimeType', LAtt.MimeType);
            if LAtt.Base64 <> '' then
              LResEntry.AddPair('blob', LAtt.Base64);
            LAttObj.AddPair('resource', LResEntry);
            LPromptArr.AddElement(LAttObj);
          end;
          aakText:
          begin
            LAttObj := TJSONObject.Create;
            LAttObj.AddPair('type', 'text');
            if LAtt.Base64 <> '' then
              LAttObj.AddPair('text', LAtt.Base64)
            else
              LAttObj.AddPair('text', LAtt.FileName);
            LPromptArr.AddElement(LAttObj);
          end;
        end;
      end;
    end;

    if LPromptArr.Count = 0 then
    begin
      LPromptItem := TJSONObject.Create;
      LPromptItem.AddPair('type', 'text');
      LPromptItem.AddPair('text', '');
      LPromptArr.AddElement(LPromptItem);
    end;

    LParams := TJSONObject.Create;
    LParams.AddPair('sessionId', LSessionId);
    LParams.AddPair('prompt', LPromptArr);
    LReq.AddPair('params', LParams);

    if not FTransport.WriteLine(LReq.ToJSON) then
    begin
      if Assigned(AOnChunk) then
      begin
        LChunk.Delta := '';
        LChunk.Done := True;
        LChunk.FullText := '';
        LChunk.SessionId := LSessionId;
        LChunk.Error := 'Failed to write ACP session/prompt';
        LChunk.Kind := aakText;
        LChunk.MimeType := '';
        LChunk.Base64 := '';
        AOnChunk(LChunk);
      end;
      Exit(False);
    end;
  finally
    LReq.Free;
  end;

  LFullText := '';
  if not WaitForResponse(LPromptId, LResObj, LErrMsg, AOnChunk, LSessionId, LFullText) then
  begin
    if Assigned(AOnChunk) then
    begin
      LChunk.Delta := '';
      LChunk.Done := True;
      LChunk.FullText := LFullText;
      LChunk.SessionId := LSessionId;
      LChunk.Error := LErrMsg;
      LChunk.Kind := aakText;
      LChunk.MimeType := '';
      LChunk.Base64 := '';
      AOnChunk(LChunk);
    end;
    Exit(False);
  end;
  LResObj.Free;

  if Assigned(AOnChunk) then
  begin
    LChunk.Delta := '';
    LChunk.Done := True;
    LChunk.FullText := LFullText;
    LChunk.SessionId := LSessionId;
    LChunk.Error := '';
    LChunk.Kind := aakText;
    LChunk.MimeType := '';
    LChunk.Base64 := '';
    AOnChunk(LChunk);
  end;
  Result := True;
end;

procedure TAefosAIACPProvider.Cancel;
var
  LSess: string;
  LNote: TJSONObject;
  LParams: TJSONObject;
begin
  FLock.Enter;
  try
    FCancelled := True;
    LSess := FSessionId;
  finally
    FLock.Leave;
  end;

  if (LSess <> '') and Assigned(FTransport) and FTransport.IsRunning then
  begin
    LNote := TJSONObject.Create;
    try
      LNote.AddPair('jsonrpc', '2.0');
      LNote.AddPair('method', 'session/cancel');
      LParams := TJSONObject.Create;
      LParams.AddPair('sessionId', LSess);
      LNote.AddPair('params', LParams);
      FTransport.WriteLine(LNote.ToJSON);
    finally
      LNote.Free;
    end;
  end;
end;

function TAefosAIACPProvider.ListModels(out AModels: TArray<string>;
  out AError: string): Boolean;
begin
  AError := '';
  SetLength(AModels, 1);
  AModels[0] := 'default';
  Result := True;
end;

end.
