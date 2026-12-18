unit Aefos.Comp.MCP.Transport.Stdio;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  {$IFDEF FPC}
  Windows,
  {$ELSE}
  Winapi.Windows,
  {$ENDIF}
  Aefos.Comp.MCP.Types;

const
  AEFOS_MCP_STDIO_TOKEN_ENV = 'AEFOS_MCP_TOKEN';

type
  EAefosMCPStdioUnavailable = class(Exception);

  TAefosMCPStdioTransport = class(TInterfacedObject, IAefosMCPTransport)
  private
    FUseProcessStdHandles: Boolean;
    FInputHandle: THandle;
    FOutputHandle: THandle;
    FActiveInputHandle: THandle;
    FActiveOutputHandle: THandle;
    FProtocolOutputDup: THandle;
    FNulHandle: THandle;
    FSavedStdOutputHandle: THandle;
    FSavedPascalOutputHandle: THandle;
    FStdOutputRedirected: Boolean;
    FPascalOutputRedirected: Boolean;
    FAccessToken: string;
    FEffectiveToken: string;
    FMaxFrameBytes: Integer;
    FRedirectStrayOutput: Boolean;
    FHandler: TAefosMCPFrameHandler;
    FAuthenticator: IAefosMCPAuthenticator;
    FWriteLock: TRTLCriticalSection;
    FReadStateLock: TRTLCriticalSection;
    FReaderThread: TObject;
    FReaderThreadHandle: THandle;
    FReaderThreadId: TThreadID;
    FPascalOutputRec: Pointer;
    FReaderHoldsSelfRef: Boolean;
    FReaderFinishing: Boolean;
    FInsideRead: Boolean;
    FStopping: Boolean;
    FRunning: Boolean;
    FSessionId: string;
    procedure InitDefaults;
    procedure RedirectOutputHandles(AOrigOut: THandle);
    procedure RestoreOutputHandles;
    function WriteResponseLine(const AResponse: string): Boolean;
    procedure ProcessDecodedFrame(const AFrame: string);
    procedure ProcessLineBytes(const ABuf: TBytes; AOffset, ALen: Integer;
      var AAtStreamStart: Boolean);
    procedure RunReaderLoop;
  public
    constructor Create; overload;
    constructor Create(AInput, AOutput: THandle); overload;
    destructor Destroy; override;
    procedure Start;
    procedure Stop;
    function IsRunning: Boolean;
    procedure SetFrameHandler(const AHandler: TAefosMCPFrameHandler);
    procedure SetAuthenticator(const AAuth: IAefosMCPAuthenticator);
    procedure RunUntilClosed;
    property AccessToken: string read FAccessToken write FAccessToken;
    property MaxFrameBytes: Integer read FMaxFrameBytes write FMaxFrameBytes;
    property RedirectStrayOutput: Boolean read FRedirectStrayOutput write FRedirectStrayOutput;
  end;

implementation

uses
  Aefos.Compat.Json;

{$IF not Declared(GetTickCount64)}
function GetTickCount64: UInt64; stdcall; external 'kernel32.dll' name 'GetTickCount64';
{$IFEND}

{$IF not Declared(CancelSynchronousIo)}
function CancelSynchronousIo(hThread: THandle): BOOL; stdcall; external 'kernel32.dll' name 'CancelSynchronousIo';
{$IFEND}

const
  STOP_TIMEOUT_MS         = 5000;
  DEFAULT_MAX_FRAME_BYTES = 16 * 1024 * 1024;
  READ_CHUNK_SIZE         = 65536;

type
  PTextRec = ^TTextRec;

  TStdioReaderThread = class(TThread)
  private
    FOwner: TAefosMCPStdioTransport;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TAefosMCPStdioTransport);
  end;

function IsValidUtf8(const ABuf: TBytes; AOffset, ALen: Integer): Boolean;
var
  LIdx: Integer;
  LEnd: Integer;
  LB0: Byte;
  LB1: Byte;
  LB2: Byte;
  LB3: Byte;
begin
  Result := True;
  LIdx := AOffset;
  LEnd := AOffset + ALen;
  while LIdx < LEnd do
  begin
    LB0 := ABuf[LIdx];
    if LB0 <= $7F then
    begin
      Inc(LIdx);
    end
    else if (LB0 >= $C2) and (LB0 <= $DF) then
    begin
      if LIdx + 1 >= LEnd then
        Exit(False);
      LB1 := ABuf[LIdx + 1];
      if (LB1 < $80) or (LB1 > $BF) then
        Exit(False);
      Inc(LIdx, 2);
    end
    else if LB0 = $E0 then
    begin
      if LIdx + 2 >= LEnd then
        Exit(False);
      LB1 := ABuf[LIdx + 1];
      LB2 := ABuf[LIdx + 2];
      if (LB1 < $A0) or (LB1 > $BF) or (LB2 < $80) or (LB2 > $BF) then
        Exit(False);
      Inc(LIdx, 3);
    end
    else if ((LB0 >= $E1) and (LB0 <= $EC)) or ((LB0 >= $EE) and (LB0 <= $EF)) then
    begin
      if LIdx + 2 >= LEnd then
        Exit(False);
      LB1 := ABuf[LIdx + 1];
      LB2 := ABuf[LIdx + 2];
      if (LB1 < $80) or (LB1 > $BF) or (LB2 < $80) or (LB2 > $BF) then
        Exit(False);
      Inc(LIdx, 3);
    end
    else if LB0 = $ED then
    begin
      if LIdx + 2 >= LEnd then
        Exit(False);
      LB1 := ABuf[LIdx + 1];
      LB2 := ABuf[LIdx + 2];
      if (LB1 < $80) or (LB1 > $9F) or (LB2 < $80) or (LB2 > $BF) then
        Exit(False);
      Inc(LIdx, 3);
    end
    else if LB0 = $F0 then
    begin
      if LIdx + 3 >= LEnd then
        Exit(False);
      LB1 := ABuf[LIdx + 1];
      LB2 := ABuf[LIdx + 2];
      LB3 := ABuf[LIdx + 3];
      if (LB1 < $90) or (LB1 > $BF) or (LB2 < $80) or (LB2 > $BF) or
         (LB3 < $80) or (LB3 > $BF) then
        Exit(False);
      Inc(LIdx, 4);
    end
    else if (LB0 >= $F1) and (LB0 <= $F3) then
    begin
      if LIdx + 3 >= LEnd then
        Exit(False);
      LB1 := ABuf[LIdx + 1];
      LB2 := ABuf[LIdx + 2];
      LB3 := ABuf[LIdx + 3];
      if (LB1 < $80) or (LB1 > $BF) or (LB2 < $80) or (LB2 > $BF) or
         (LB3 < $80) or (LB3 > $BF) then
        Exit(False);
      Inc(LIdx, 4);
    end
    else if LB0 = $F4 then
    begin
      if LIdx + 3 >= LEnd then
        Exit(False);
      LB1 := ABuf[LIdx + 1];
      LB2 := ABuf[LIdx + 2];
      LB3 := ABuf[LIdx + 3];
      if (LB1 < $80) or (LB1 > $8F) or (LB2 < $80) or (LB2 > $BF) or
         (LB3 < $80) or (LB3 > $BF) then
        Exit(False);
      Inc(LIdx, 4);
    end
    else
      Exit(False);
  end;
end;

function BuildJsonRpcError(const AIdValue: TJSONValue; ACode: Integer;
  const AMessage: string): string;
var
  LResp: TJSONObject;
  LErr: TJSONObject;
begin
  LResp := TJSONObject.Create;
  try
    LResp.AddPair('jsonrpc', '2.0');
    if Assigned(AIdValue) then
      LResp.AddPair('id', TJSONValue(AIdValue.Clone))
    else
      LResp.AddPair('id', TJSONNull.Create);
    LErr := TJSONObject.Create;
    LErr.AddPair('code', TJSONNumber.Create(ACode));
    LErr.AddPair('message', AMessage);
    LResp.AddPair('error', LErr);
    Result := LResp.ToJSON;
  finally
    LResp.Free;
  end;
end;

function TryExtractMessageId(const AFrame: string; out AIsNotification: Boolean;
  out AErrorResponse: string; ACode: Integer; const AMessage: string): Boolean;
var
  LVal: TJSONValue;
  LObj: TJSONObject;
  LIdVal: TJSONValue;
begin
  AIsNotification := False;
  AErrorResponse := '';
  Result := False;
  LVal := TJSONObject.ParseJSONValue(AFrame);
  if not Assigned(LVal) then
    Exit;
  try
    if LVal is TJSONObject then
    begin
      LObj := TJSONObject(LVal);
      LIdVal := LObj.GetValue('id');
      if not Assigned(LIdVal) then
      begin
        AIsNotification := True;
        Exit(True);
      end;
      AErrorResponse := BuildJsonRpcError(LIdVal, ACode, AMessage);
      Result := True;
    end;
  finally
    LVal.Free;
  end;
end;

function SanitizeResponseLine(const AText: string): string;
var
  LIdx: Integer;
begin
  Result := AText;
  for LIdx := 1 to Length(Result) do
  begin
    if (Result[LIdx] = #13) or (Result[LIdx] = #10) then
      Result[LIdx] := ' ';
  end;
end;

{ TStdioReaderThread }

constructor TStdioReaderThread.Create(AOwner: TAefosMCPStdioTransport);
begin
  FOwner := AOwner;
  inherited Create(True);
end;

procedure TStdioReaderThread.Execute;
var
  LOwner: TAefosMCPStdioTransport;
  LReleaseOwner: Boolean;
begin
  LOwner := FOwner;
  try
    LOwner.RunReaderLoop;
  except
    // Never let an unhandled exception escape the reader thread.
  end;
  LReleaseOwner := LOwner.FReaderHoldsSelfRef;
  LOwner.FReaderHoldsSelfRef := False;
  LOwner.FReaderFinishing := False;
  if LReleaseOwner then
    LOwner._Release;
end;

{ TAefosMCPStdioTransport }

procedure TAefosMCPStdioTransport.InitDefaults;
begin
  InitializeCriticalSection(FWriteLock);
  InitializeCriticalSection(FReadStateLock);
  FActiveInputHandle := 0;
  FActiveOutputHandle := 0;
  FProtocolOutputDup := 0;
  FNulHandle := 0;
  FSavedStdOutputHandle := 0;
  FSavedPascalOutputHandle := 0;
  FStdOutputRedirected := False;
  FPascalOutputRedirected := False;
  FAccessToken := '';
  FEffectiveToken := '';
  FMaxFrameBytes := DEFAULT_MAX_FRAME_BYTES;
  FRedirectStrayOutput := True;
  FReaderThread := nil;
  FReaderThreadHandle := 0;
  FReaderThreadId := 0;
  FPascalOutputRec := nil;
  FReaderHoldsSelfRef := False;
  FReaderFinishing := False;
  FInsideRead := False;
  FStopping := False;
  FRunning := False;
  FSessionId := '';
end;

constructor TAefosMCPStdioTransport.Create;
begin
  inherited Create;
  InitDefaults;
  FUseProcessStdHandles := True;
  FInputHandle := 0;
  FOutputHandle := 0;
end;

constructor TAefosMCPStdioTransport.Create(AInput, AOutput: THandle);
begin
  inherited Create;
  InitDefaults;
  FUseProcessStdHandles := False;
  FInputHandle := AInput;
  FOutputHandle := AOutput;
end;

destructor TAefosMCPStdioTransport.Destroy;
begin
  Stop;
  DeleteCriticalSection(FReadStateLock);
  DeleteCriticalSection(FWriteLock);
  inherited Destroy;
end;

procedure TAefosMCPStdioTransport.SetFrameHandler(const AHandler: TAefosMCPFrameHandler);
begin
  FHandler := AHandler;
end;

procedure TAefosMCPStdioTransport.SetAuthenticator(const AAuth: IAefosMCPAuthenticator);
begin
  FAuthenticator := AAuth;
end;

function TAefosMCPStdioTransport.IsRunning: Boolean;
begin
  Result := FRunning;
end;

procedure TAefosMCPStdioTransport.RedirectOutputHandles(AOrigOut: THandle);
var
  LDupOut: THandle;
  LStrayTarget: THandle;
begin
  if not DuplicateHandle(GetCurrentProcess, AOrigOut, GetCurrentProcess,
    @LDupOut, 0, False, DUPLICATE_SAME_ACCESS) then
    raise Exception.Create('Stdio transport: DuplicateHandle failed for stdout');

  FProtocolOutputDup := LDupOut;
  FActiveOutputHandle := LDupOut;

  LStrayTarget := GetStdHandle(STD_ERROR_HANDLE);
  if (LStrayTarget = 0) or (LStrayTarget = INVALID_HANDLE_VALUE) then
  begin
    LStrayTarget := CreateFileW(PWideChar(UnicodeString('NUL')), GENERIC_WRITE,
      FILE_SHARE_READ or FILE_SHARE_WRITE, nil, OPEN_EXISTING,
      FILE_ATTRIBUTE_NORMAL, 0);
    if (LStrayTarget <> 0) and (LStrayTarget <> INVALID_HANDLE_VALUE) then
      FNulHandle := LStrayTarget;
  end;

  if (LStrayTarget <> 0) and (LStrayTarget <> INVALID_HANDLE_VALUE) then
  begin
    FSavedStdOutputHandle := AOrigOut;
    SetStdHandle(STD_OUTPUT_HANDLE, LStrayTarget);
    FStdOutputRedirected := True;

    if TTextRec(Output).Mode = fmOutput then
    begin
      try
        Flush(Output);
      except
      end;
      FPascalOutputRec := @TTextRec(Output);
      FSavedPascalOutputHandle := PTextRec(FPascalOutputRec)^.Handle;
      PTextRec(FPascalOutputRec)^.Handle := LStrayTarget;
      FPascalOutputRedirected := True;
    end;
  end;
end;

procedure TAefosMCPStdioTransport.RestoreOutputHandles;
begin
  if FPascalOutputRedirected and Assigned(FPascalOutputRec) then
  begin
    if PTextRec(FPascalOutputRec)^.Mode = fmOutput then
    begin
      try
        Flush(Text(FPascalOutputRec^));
      except
      end;
    end;
    PTextRec(FPascalOutputRec)^.Handle := FSavedPascalOutputHandle;
    FPascalOutputRec := nil;
    FSavedPascalOutputHandle := 0;
    FPascalOutputRedirected := False;
  end;

  if FStdOutputRedirected then
  begin
    SetStdHandle(STD_OUTPUT_HANDLE, FSavedStdOutputHandle);
    FSavedStdOutputHandle := 0;
    FStdOutputRedirected := False;
  end;

  if FProtocolOutputDup <> 0 then
  begin
    CloseHandle(FProtocolOutputDup);
    FProtocolOutputDup := 0;
  end;

  if (FNulHandle <> 0) and (FNulHandle <> INVALID_HANDLE_VALUE) then
  begin
    CloseHandle(FNulHandle);
    FNulHandle := 0;
  end;
end;

procedure TAefosMCPStdioTransport.Start;
var
  LIn: THandle;
  LOut: THandle;
  LGuid: TGUID;
  LThread: TStdioReaderThread;
begin
  if FRunning then
    Exit;

  if FReaderFinishing then
    raise Exception.Create('Stdio transport: previous reader thread is still finishing.');

  // Clean up any finished run (e.g. after EOF) before resetting state.
  if Assigned(FReaderThread) or FStdOutputRedirected or
     FPascalOutputRedirected or (FProtocolOutputDup <> 0) or (FNulHandle <> 0) then
    Stop;

  if FUseProcessStdHandles then
  begin
    LIn := GetStdHandle(STD_INPUT_HANDLE);
    LOut := GetStdHandle(STD_OUTPUT_HANDLE);
  end
  else
  begin
    LIn := FInputHandle;
    LOut := FOutputHandle;
  end;

  if (LIn = 0) or (LIn = INVALID_HANDLE_VALUE) or
     (LOut = 0) or (LOut = INVALID_HANDLE_VALUE) then
    raise EAefosMCPStdioUnavailable.Create(
      'Stdio transport unavailable: process was started without redirected stdin/stdout.');

  if CreateGUID(LGuid) <> 0 then
    raise Exception.Create('Stdio transport: failed to generate session ID');
  FSessionId := LowerCase(Copy(GUIDToString(LGuid), 2, 36));

  if FAccessToken <> '' then
    FEffectiveToken := FAccessToken
  else
    FEffectiveToken := SysUtils.GetEnvironmentVariable(AEFOS_MCP_STDIO_TOKEN_ENV);

  FActiveInputHandle := LIn;
  FActiveOutputHandle := LOut;
  FInsideRead := False;
  FStopping := False;
  FReaderHoldsSelfRef := False;
  FReaderFinishing := False;
  FReaderThreadHandle := 0;
  FReaderThreadId := 0;

  if FUseProcessStdHandles and FRedirectStrayOutput then
    RedirectOutputHandles(LOut);

  try
    FRunning := True;
    LThread := TStdioReaderThread.Create(Self);
    FReaderThread := LThread;
    FReaderThreadHandle := LThread.Handle;
    FReaderThreadId := LThread.ThreadID;
    LThread.Start;
  except
    FRunning := False;
    FReaderThread := nil;
    FReaderThreadHandle := 0;
    FReaderThreadId := 0;
    RestoreOutputHandles;
    raise;
  end;
end;

procedure TAefosMCPStdioTransport.Stop;
var
  LThread: TThread;
  LDeadline: UInt64;
  LWaitRes: DWORD;
  LLeaked: Boolean;
begin
  if (not FRunning) and (FReaderThread = nil) and (not FStdOutputRedirected) and
     (not FPascalOutputRedirected) and (FProtocolOutputDup = 0) and (FNulHandle = 0) then
    Exit;

  EnterCriticalSection(FReadStateLock);
  try
    FStopping := True;
  finally
    LeaveCriticalSection(FReadStateLock);
  end;
  FRunning := False;

  LThread := TThread(FReaderThread);
  FReaderThread := nil;

  if Assigned(LThread) and (TThread.CurrentThread.ThreadID = FReaderThreadId) then
  begin
    // Called from the reader thread itself (e.g. a tool calling Server.Stop).
    // Pin Self until RunReaderLoop finishes writing the current response.
    LThread.FreeOnTerminate := True;
    FReaderFinishing := True;
    if not FReaderHoldsSelfRef then
    begin
      FReaderHoldsSelfRef := True;
      _AddRef;
    end;
    Exit;
  end;

  LLeaked := False;
  if Assigned(LThread) then
  begin
    LDeadline := GetTickCount64 + STOP_TIMEOUT_MS;
    repeat
      EnterCriticalSection(FReadStateLock);
      try
        if FInsideRead and (FReaderThreadHandle <> 0) then
          CancelSynchronousIo(FReaderThreadHandle);
      finally
        LeaveCriticalSection(FReadStateLock);
      end;

      LWaitRes := WaitForSingleObject(LThread.Handle, 25);
      if LWaitRes = WAIT_OBJECT_0 then
      begin
        LThread.Free;
        LThread := nil;
        Break;
      end;

      if TThread.CurrentThread.ThreadID = MainThreadID then
        CheckSynchronize;
    until GetTickCount64 > LDeadline;

    if Assigned(LThread) then
      LLeaked := True;
  end;

  FReaderThreadHandle := 0;
  FReaderThreadId := 0;

  if LLeaked then
    _AddRef
  else
    RestoreOutputHandles;
end;

procedure TAefosMCPStdioTransport.RunUntilClosed;
begin
  while FRunning do
  begin
    if TThread.CurrentThread.ThreadID = MainThreadID then
      CheckSynchronize(50)
    else
      Sleep(50);
  end;
end;

function TAefosMCPStdioTransport.WriteResponseLine(const AResponse: string): Boolean;
var
  LLine: string;
  LBytes: TBytes;
  LOffset: Integer;
  LRemaining: Integer;
  LWritten: DWORD;
begin
  if AResponse = '' then
    Exit(True);

  LLine := SanitizeResponseLine(AResponse) + #10;
  LBytes := TEncoding.UTF8.GetBytes(LLine);
  if Length(LBytes) = 0 then
    Exit(True);

  EnterCriticalSection(FWriteLock);
  try
    LOffset := 0;
    LRemaining := Length(LBytes);
    while LRemaining > 0 do
    begin
      LWritten := 0;
      if not WriteFile(FActiveOutputHandle, LBytes[LOffset], DWORD(LRemaining), LWritten, nil) then
        Exit(False);
      if LWritten = 0 then
        Exit(False);
      Inc(LOffset, Integer(LWritten));
      Dec(LRemaining, Integer(LWritten));
    end;
    Result := True;
  finally
    LeaveCriticalSection(FWriteLock);
  end;
end;

procedure TAefosMCPStdioTransport.ProcessDecodedFrame(const AFrame: string);
var
  LReqCtx: TAefosMCPRequestContext;
  LPrincipal: string;
  LScopes: string;
  LAuthEx: IAefosMCPAuthenticatorEx;
  LAuthOk: Boolean;
  LResponse: string;
  LIsNotification: Boolean;
  LErrResp: string;
begin
  LReqCtx.BearerToken := FEffectiveToken;
  LReqCtx.ApiKey := '';
  LReqCtx.RemoteAddress := 'stdio';
  LReqCtx.Path := '';
  LReqCtx.Origin := '';
  LReqCtx.SessionId := FSessionId;
  LReqCtx.Principal := '';
  LReqCtx.Transport := 'stdio';
  LReqCtx.ProtocolVersionHeader := '';
  LReqCtx.Scopes := '';

  try
    if Assigned(FAuthenticator) then
    begin
      LPrincipal := '';
      LScopes := '';
      if Supports(FAuthenticator, IAefosMCPAuthenticatorEx, LAuthEx) then
        LAuthOk := LAuthEx.AuthenticateWithScopes(LReqCtx, LPrincipal, LScopes)
      else
        LAuthOk := FAuthenticator.Authenticate(LReqCtx, LPrincipal);
      if not LAuthOk then
      begin
        if TryExtractMessageId(AFrame, LIsNotification, LErrResp,
          AEFOS_MCP_ERR_UNAUTHORIZED, 'Unauthorized') then
        begin
          if not LIsNotification then
            WriteResponseLine(LErrResp);
        end
        else
          WriteResponseLine(BuildJsonRpcError(nil, AEFOS_MCP_ERR_UNAUTHORIZED, 'Unauthorized'));
        Exit;
      end;
      LReqCtx.Principal := LPrincipal;
      LReqCtx.Scopes := LScopes;
    end;

    if not Assigned(FHandler) then
    begin
      if TryExtractMessageId(AFrame, LIsNotification, LErrResp,
        AEFOS_MCP_ERR_INTERNAL, 'No frame handler configured') then
      begin
        if not LIsNotification then
          WriteResponseLine(LErrResp);
      end;
      Exit;
    end;

    LResponse := FHandler(AFrame, LReqCtx);
    if LResponse <> '' then
    begin
      if not WriteResponseLine(LResponse) then
      begin
        FStopping := True;
        FRunning := False;
      end;
    end;
  except
    on E: Exception do
    begin
      if TryExtractMessageId(AFrame, LIsNotification, LErrResp,
        AEFOS_MCP_ERR_INTERNAL, E.Message) then
      begin
        if not LIsNotification then
        begin
          if not WriteResponseLine(LErrResp) then
          begin
            FStopping := True;
            FRunning := False;
          end;
        end;
      end
      else
      begin
        if not WriteResponseLine(BuildJsonRpcError(nil, AEFOS_MCP_ERR_INTERNAL, E.Message)) then
        begin
          FStopping := True;
          FRunning := False;
        end;
      end;
    end;
  end;
end;

procedure TAefosMCPStdioTransport.ProcessLineBytes(const ABuf: TBytes;
  AOffset, ALen: Integer; var AAtStreamStart: Boolean);
var
  LStart: Integer;
  LLen: Integer;
  LFrame: string;
begin
  LStart := AOffset;
  LLen := ALen;

  if AAtStreamStart then
  begin
    AAtStreamStart := False;
    if (LLen >= 3) and (ABuf[LStart] = $EF) and
       (ABuf[LStart + 1] = $BB) and (ABuf[LStart + 2] = $BF) then
    begin
      Inc(LStart, 3);
      Dec(LLen, 3);
    end;
  end;

  if (LLen > 0) and (ABuf[LStart + LLen - 1] = 13) then
    Dec(LLen);

  if LLen <= 0 then
    Exit;

  if not IsValidUtf8(ABuf, LStart, LLen) then
  begin
    if not WriteResponseLine(BuildJsonRpcError(nil, AEFOS_MCP_ERR_PARSE, 'Parse error: invalid UTF-8')) then
    begin
      FStopping := True;
      FRunning := False;
    end;
    Exit;
  end;

  try
    LFrame := TEncoding.UTF8.GetString(ABuf, LStart, LLen);
  except
    if not WriteResponseLine(BuildJsonRpcError(nil, AEFOS_MCP_ERR_PARSE, 'Parse error: invalid UTF-8')) then
    begin
      FStopping := True;
      FRunning := False;
    end;
    Exit;
  end;

  if Trim(LFrame) = '' then
    Exit;

  ProcessDecodedFrame(LFrame);
end;

procedure TAefosMCPStdioTransport.RunReaderLoop;
var
  LChunk: array[0..READ_CHUNK_SIZE - 1] of Byte;
  LLineBuf: TBytes;
  LLineLen: Integer;
  LNewCap: Integer;
  LBytesRead: DWORD;
  LReadOk: Boolean;
  LPos: Integer;
  LI: Integer;
  LEndPos: Integer;
  LFoundLF: Boolean;
  LSegLen: Integer;
  LMaxBytes: Integer;
  LDiscardingOversized: Boolean;
  LAtStreamStart: Boolean;
begin
  LMaxBytes := FMaxFrameBytes;
  if LMaxBytes <= 0 then
    LMaxBytes := DEFAULT_MAX_FRAME_BYTES;

  SetLength(LLineBuf, 4096);
  LLineLen := 0;
  LDiscardingOversized := False;
  LAtStreamStart := True;

  try
    while not FStopping do
    begin
      EnterCriticalSection(FReadStateLock);
      try
        if FStopping then
          Break;
        FInsideRead := True;
      finally
        LeaveCriticalSection(FReadStateLock);
      end;

      LBytesRead := 0;
      LReadOk := ReadFile(FActiveInputHandle, LChunk[0], SizeOf(LChunk), LBytesRead, nil);

      EnterCriticalSection(FReadStateLock);
      try
        FInsideRead := False;
      finally
        LeaveCriticalSection(FReadStateLock);
      end;

      if FStopping then
        Break;

      if (not LReadOk) or (LBytesRead = 0) then
      begin
        // End of input: process a trailing line without #10 if present.
        if (not LDiscardingOversized) and (LLineLen > 0) then
          ProcessLineBytes(LLineBuf, 0, LLineLen, LAtStreamStart);
        Break;
      end;

      LPos := 0;
      while (LPos < Integer(LBytesRead)) and (not FStopping) do
      begin
        LFoundLF := False;
        LEndPos := Integer(LBytesRead);
        for LI := LPos to Integer(LBytesRead) - 1 do
        begin
          if LChunk[LI] = 10 then
          begin
            LFoundLF := True;
            LEndPos := LI;
            Break;
          end;
        end;

        LSegLen := LEndPos - LPos;

        if LDiscardingOversized then
        begin
          if LFoundLF then
          begin
            LDiscardingOversized := False;
            LLineLen := 0;
            LPos := LEndPos + 1;
          end
          else
            LPos := Integer(LBytesRead);
        end
        else
        begin
          if LLineLen + LSegLen > LMaxBytes then
          begin
            if not WriteResponseLine(BuildJsonRpcError(nil, AEFOS_MCP_ERR_PARSE,
              'Parse error: frame exceeds maximum size')) then
            begin
              FStopping := True;
              Break;
            end;
            LLineLen := 0;
            LAtStreamStart := False;
            if LFoundLF then
            begin
              LDiscardingOversized := False;
              LPos := LEndPos + 1;
            end
            else
            begin
              LDiscardingOversized := True;
              LPos := Integer(LBytesRead);
            end;
          end
          else
          begin
            if LLineLen + LSegLen > Length(LLineBuf) then
            begin
              LNewCap := Length(LLineBuf);
              if LNewCap < 4096 then
                LNewCap := 4096;
              while LNewCap < LLineLen + LSegLen do
                LNewCap := LNewCap * 2;
              if LNewCap > LMaxBytes then
                LNewCap := LMaxBytes;
              SetLength(LLineBuf, LNewCap);
            end;

            if LSegLen > 0 then
            begin
              Move(LChunk[LPos], LLineBuf[LLineLen], LSegLen);
              Inc(LLineLen, LSegLen);
            end;

            if LFoundLF then
            begin
              ProcessLineBytes(LLineBuf, 0, LLineLen, LAtStreamStart);
              LLineLen := 0;
              LPos := LEndPos + 1;
            end
            else
              LPos := Integer(LBytesRead);
          end;
        end;
      end;
    end;
  finally
    FRunning := False;
  end;
end;

end.
