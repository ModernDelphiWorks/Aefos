unit Aefos.Comp.MCP.Transport.Http;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  Aefos.Comp.MCP.Tls,
  {$IFDEF FPC}
  Windows,
  WinSock2,
  {$ELSE}
  Winapi.Windows,
  Winapi.WinSock2,
  {$ENDIF}
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Http.Dispatch;

{$IFDEF FPC}
type
  // FPC's winsock2 names it WSAEVENT; Delphi's names it TWSAEvent.
  // The whole event API (WSACreateEvent, WSAEventSelect,
  // WSAWaitForMultipleEvents, WSAEnumNetworkEvents) is present in both.
  TWSAEvent = WSAEVENT;
const
  // FPC's winsock2 guards this one with {$ifndef FPC}{TODO} (line 618), so the
  // RTL never exports it. Same value as the Win32 header and as Delphi's.
  WSA_INVALID_EVENT = WSAEVENT(0);
{$ENDIF}

const
  AEFOS_MCP_HTTP_MAX_CONNS = 16;

type
  TAefosMCPHttpFrameStatusHandler = Aefos.Comp.MCP.Http.Dispatch.TAefosMCPHttpFrameStatusHandler;

  TAefosMCPConnIO = record
    Sock: TSocket;
    TlsSession: IAefosMCPTlsSession;
    function Recv(var ABuffer; ACount: Integer): Integer;
    procedure SendAll(const ABytes: TBytes);
  end;

  TAefosMCPHttpTransport = class(TInterfacedObject, IAefosMCPTransport)
  private
    FHost: string;
    FPort: Word;
    FDispatcherObj: TAefosMCPHttpDispatcher;
    FDispatcherIntf: IAefosMCPHttpRequestProcessor;
    FTlsProvider: IAefosMCPTlsProvider;
    FListen: TSocket;
    FAcceptThread: TObject;
    FConns: array[0..AEFOS_MCP_HTTP_MAX_CONNS - 1] of TObject;
    FConnLock: TRTLCriticalSection;
    FCancelEvent: THandle;
    FCancelled: Boolean;
    FRunning: Boolean;
    FWsaUp: Boolean;
    function GetEndpointPath: string;
    procedure SetEndpointPath(const AValue: string);
    function GetAllowedOrigins: string;
    procedure SetAllowedOrigins(const AValue: string);
    class function ResolveIPv4(const AHost: string; out AAddrNet: Cardinal): Boolean; static;
    procedure RunAcceptLoop;
    procedure AdoptConnection(ASock: TSocket);
    procedure ReapFinishedConns;
    procedure CloseLiveConns;
    function JoinAndFreeThread(AThread: TObject; ADeadline: UInt64): Boolean;
    procedure HandleConnection(ASock: TSocket);
    procedure DrainOnError(const AIO: TAefosMCPConnIO);
    function ReadHttpRequest(const AIO: TAefosMCPConnIO;
      out ARequest: TAefosMCPHttpRequest; out AErrorStatus: Integer): Boolean;
    procedure SendHttpResponse(const AIO: TAefosMCPConnIO;
      const AResponse: TAefosMCPHttpResponse);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Start;
    procedure Stop;
    function IsRunning: Boolean;
    procedure SetFrameHandler(const AHandler: TAefosMCPFrameHandler);
    procedure SetFrameStatusHandler(const AHandler: TAefosMCPHttpFrameStatusHandler);
    procedure SetAuthenticator(const AAuth: IAefosMCPAuthenticator);
    procedure SetTlsProvider(const AProvider: IAefosMCPTlsProvider);
    function IsOriginAllowed(const AOrigin: string): Boolean;
    class function FindFreePort(const AHost: string = '127.0.0.1'): Word; static;
    property Host: string read FHost write FHost;
    property Port: Word read FPort write FPort;
    property EndpointPath: string read GetEndpointPath write SetEndpointPath;
    property AllowedOrigins: string read GetAllowedOrigins write SetAllowedOrigins;
  end;

implementation

{$IF not Declared(GetTickCount64)}
function GetTickCount64: UInt64; stdcall; external 'kernel32.dll' name 'GetTickCount64';
{$IFEND}

const
  RECV_TIMEOUT_MS         = 15000;
  CHUNKED_BODY_TIMEOUT_MS = 60000;
  DRAIN_TIMEOUT_MS        = 2000;
  DRAIN_MAX_BYTES         = 32 * 1024 * 1024;
  STOP_TIMEOUT_MS         = 5000;
  MAX_HEADER_BYTES        = 65536;
  LOCALHOST_NET           = $0100007F;
  FIONBIO_CMD             = Longint(Int64(FIONBIO) - Int64($100000000));

type
  TAcceptThread = class(TThread)
  private
    FOwner: TAefosMCPHttpTransport;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TAefosMCPHttpTransport);
  end;

  TConnWorkerThread = class(TThread)
  private
    FOwner: TAefosMCPHttpTransport;
    FSock: TSocket;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TAefosMCPHttpTransport; ASock: TSocket);
    property Sock: TSocket read FSock;
  end;

{ Helper functions }

function FindHeaderEnd(const ABuf: TBytes; ACount: Integer): Integer;
var
  LIdx: Integer;
begin
  Result := -1;
  for LIdx := 0 to ACount - 4 do
  begin
    if (ABuf[LIdx] = 13) and (ABuf[LIdx + 1] = 10) and
       (ABuf[LIdx + 2] = 13) and (ABuf[LIdx + 3] = 10) then
      Exit(LIdx);
  end;
end;

{ TAcceptThread }

constructor TAcceptThread.Create(AOwner: TAefosMCPHttpTransport);
begin
  FOwner := AOwner;
  inherited Create(False);
end;

procedure TAcceptThread.Execute;
begin
  try
    FOwner.RunAcceptLoop;
  except
    // Keep worker thread exception contained; IsRunning reflects teardown.
  end;
end;

{ TConnWorkerThread }

constructor TConnWorkerThread.Create(AOwner: TAefosMCPHttpTransport; ASock: TSocket);
begin
  FOwner := AOwner;
  FSock := ASock;
  inherited Create(False);
end;

procedure TConnWorkerThread.Execute;
begin
  try
    FOwner.HandleConnection(FSock);
  except
    // Contain per-connection errors so one bad peer does not kill the server.
  end;
  if FSock <> INVALID_SOCKET then
  begin
    shutdown(FSock, SD_BOTH);
    closesocket(FSock);
    FSock := INVALID_SOCKET;
  end;
end;

{ TAefosMCPHttpTransport }

constructor TAefosMCPHttpTransport.Create;
begin
  inherited Create;
  InitializeCriticalSection(FConnLock);
  FHost := '127.0.0.1';
  FPort := 8765;
  FDispatcherObj := TAefosMCPHttpDispatcher.Create;
  FDispatcherIntf := FDispatcherObj;
  FListen := INVALID_SOCKET;
  FCancelEvent := 0;
  FCancelled := False;
  FRunning := False;
  FWsaUp := False;
end;

destructor TAefosMCPHttpTransport.Destroy;
begin
  Stop;
  FTlsProvider := nil;
  FDispatcherObj := nil;
  FDispatcherIntf := nil;
  DeleteCriticalSection(FConnLock);
  inherited Destroy;
end;

function TAefosMCPHttpTransport.GetEndpointPath: string;
begin
  Result := FDispatcherObj.EndpointPath;
end;

procedure TAefosMCPHttpTransport.SetEndpointPath(const AValue: string);
begin
  FDispatcherObj.EndpointPath := AValue;
end;

function TAefosMCPHttpTransport.GetAllowedOrigins: string;
begin
  Result := FDispatcherObj.AllowedOrigins;
end;

procedure TAefosMCPHttpTransport.SetAllowedOrigins(const AValue: string);
begin
  FDispatcherObj.AllowedOrigins := AValue;
end;

class function TAefosMCPHttpTransport.ResolveIPv4(const AHost: string;
  out AAddrNet: Cardinal): Boolean;
var
  LTrimmed: string;
  LAnsiHost: AnsiString;
  LInAddr: Cardinal;
begin
  LTrimmed := Trim(AHost);
  if (LTrimmed = '') or (LTrimmed = '127.0.0.1') or SameText(LTrimmed, 'localhost') then
  begin
    AAddrNet := LOCALHOST_NET;
    Exit(True);
  end;
  if LTrimmed = '0.0.0.0' then
  begin
    AAddrNet := INADDR_ANY;
    Exit(True);
  end;
  LAnsiHost := AnsiString(LTrimmed);
  LInAddr := inet_addr(PAnsiChar(LAnsiHost));
  if LInAddr = Cardinal(INADDR_NONE) then
    Exit(False);
  AAddrNet := LInAddr;
  Result := True;
end;

class function TAefosMCPHttpTransport.FindFreePort(const AHost: string): Word;
var
  LWsa: TWSAData;
  LSock: TSocket;
  LAddr: TSockAddrIn;
  LLen: Integer;
  LAddrNet: Cardinal;
begin
  Result := 0;
  if not ResolveIPv4(AHost, LAddrNet) then
    Exit;
  if WSAStartup($0202, LWsa) <> 0 then
    Exit;
  try
    LSock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if LSock = INVALID_SOCKET then
      Exit;
    try
      FillChar(LAddr, SizeOf(LAddr), 0);
      LAddr.sin_family := AF_INET;
      LAddr.sin_port := 0;
      LAddr.sin_addr.S_addr := LAddrNet;
      if bind(LSock, PSockAddr(@LAddr)^, SizeOf(LAddr)) = SOCKET_ERROR then
        Exit;
      LLen := SizeOf(LAddr);
      if getsockname(LSock, PSockAddr(@LAddr)^, LLen) = SOCKET_ERROR then
        Exit;
      Result := ntohs(LAddr.sin_port);
    finally
      closesocket(LSock);
    end;
  finally
    WSACleanup;
  end;
end;

procedure TAefosMCPHttpTransport.SetFrameHandler(const AHandler: TAefosMCPFrameHandler);
begin
  FDispatcherObj.SetFrameHandler(AHandler);
end;

procedure TAefosMCPHttpTransport.SetFrameStatusHandler(const AHandler: TAefosMCPHttpFrameStatusHandler);
begin
  FDispatcherObj.SetFrameStatusHandler(AHandler);
end;

procedure TAefosMCPHttpTransport.SetAuthenticator(const AAuth: IAefosMCPAuthenticator);
begin
  FDispatcherObj.SetAuthenticator(AAuth);
end;

procedure TAefosMCPHttpTransport.SetTlsProvider(const AProvider: IAefosMCPTlsProvider);
begin
  FTlsProvider := AProvider;
end;

function TAefosMCPHttpTransport.IsRunning: Boolean;
begin
  Result := FRunning;
end;

function TAefosMCPHttpTransport.IsOriginAllowed(const AOrigin: string): Boolean;
begin
  Result := FDispatcherObj.IsOriginAllowed(AOrigin);
end;

procedure TAefosMCPHttpTransport.Start;
var
  LWsa: TWSAData;
  LAddr: TSockAddrIn;
  LAddrNet: Cardinal;
  LOpt: Integer;
  LLen: Integer;
begin
  if FRunning then
    Exit;

  if FDispatcherObj.EndpointPath = '' then
    FDispatcherObj.EndpointPath := '/mcp';

  if not ResolveIPv4(FHost, LAddrNet) then
    raise Exception.CreateFmt('HTTP transport: invalid host "%s"', [FHost]);

  if WSAStartup($0202, LWsa) <> 0 then
    raise Exception.Create('HTTP transport: WSAStartup failed');
  FWsaUp := True;

  try
    FListen := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if FListen = INVALID_SOCKET then
      raise Exception.Create('HTTP transport: socket() failed');

    LOpt := 1;
    setsockopt(FListen, SOL_SOCKET, SO_REUSEADDR, PAnsiChar(@LOpt), SizeOf(LOpt));

    FillChar(LAddr, SizeOf(LAddr), 0);
    LAddr.sin_family := AF_INET;
    LAddr.sin_port := htons(FPort);
    LAddr.sin_addr.S_addr := LAddrNet;
    if bind(FListen, PSockAddr(@LAddr)^, SizeOf(LAddr)) = SOCKET_ERROR then
      raise Exception.CreateFmt('HTTP transport: bind %s:%d failed', [FHost, FPort]);

    if FPort = 0 then
    begin
      LLen := SizeOf(LAddr);
      if getsockname(FListen, PSockAddr(@LAddr)^, LLen) <> SOCKET_ERROR then
        FPort := ntohs(LAddr.sin_port);
    end;

    if listen(FListen, SOMAXCONN) = SOCKET_ERROR then
      raise Exception.Create('HTTP transport: listen() failed');

    FCancelled := False;
    FCancelEvent := CreateEvent(nil, True, False, nil);
    if FCancelEvent = 0 then
      raise Exception.Create('HTTP transport: CreateEvent failed');

    FRunning := True;
    FAcceptThread := TAcceptThread.Create(Self);
  except
    if FListen <> INVALID_SOCKET then
    begin
      closesocket(FListen);
      FListen := INVALID_SOCKET;
    end;
    if FCancelEvent <> 0 then
    begin
      CloseHandle(FCancelEvent);
      FCancelEvent := 0;
    end;
    if FWsaUp then
    begin
      WSACleanup;
      FWsaUp := False;
    end;
    FRunning := False;
    raise;
  end;
end;

procedure TAefosMCPHttpTransport.Stop;
var
  LThread: TObject;
  LDeadline: UInt64;
  LIdx: Integer;
  LLeaked: Boolean;
begin
  if (not FRunning) and (FAcceptThread = nil) and (FListen = INVALID_SOCKET) then
    Exit;

  FCancelled := True;
  FRunning := False;
  if FCancelEvent <> 0 then
    SetEvent(FCancelEvent);

  if FListen <> INVALID_SOCKET then
  begin
    closesocket(FListen);
    FListen := INVALID_SOCKET;
  end;

  CloseLiveConns;

  LDeadline := GetTickCount64 + STOP_TIMEOUT_MS;
  LLeaked := False;

  LThread := FAcceptThread;
  FAcceptThread := nil;
  if Assigned(LThread) then
  begin
    if not JoinAndFreeThread(LThread, LDeadline) then
      LLeaked := True;
  end;

  EnterCriticalSection(FConnLock);
  try
    for LIdx := 0 to AEFOS_MCP_HTTP_MAX_CONNS - 1 do
    begin
      if Assigned(FConns[LIdx]) then
      begin
        if JoinAndFreeThread(FConns[LIdx], LDeadline) then
          FConns[LIdx] := nil
        else
          LLeaked := True;
      end;
    end;
  finally
    LeaveCriticalSection(FConnLock);
  end;

  if LLeaked then
  begin
    // Pin instance if a worker outlived STOP_TIMEOUT_MS to prevent use-after-free.
    _AddRef;
  end
  else
  begin
    if FCancelEvent <> 0 then
    begin
      CloseHandle(FCancelEvent);
      FCancelEvent := 0;
    end;
    if FWsaUp then
    begin
      WSACleanup;
      FWsaUp := False;
    end;
  end;
end;

procedure TAefosMCPHttpTransport.RunAcceptLoop;
var
  LSock: TSocket;
  LAcceptEvent: TWSAEvent;
  LEvents: array[0..1] of TWSAEvent;
  LWait: DWORD;
begin
  LAcceptEvent := WSACreateEvent;
  if LAcceptEvent = WSA_INVALID_EVENT then
    Exit;
  try
    if WSAEventSelect(FListen, LAcceptEvent, FD_ACCEPT) = SOCKET_ERROR then
      Exit;
    LEvents[0] := LAcceptEvent;
    LEvents[1] := TWSAEvent(FCancelEvent);
    while not FCancelled do
    begin
      LWait := WSAWaitForMultipleEvents(2, @LEvents[0], False, 500, False);
      if FCancelled then
        Break;
      if LWait = WSA_WAIT_EVENT_0 + 1 then
        Break;
      if LWait = WSA_WAIT_EVENT_0 then
        WSAResetEvent(LAcceptEvent);
      repeat
        LSock := accept(FListen, nil, nil);
        if LSock = INVALID_SOCKET then
          Break;
        if FCancelled then
        begin
          closesocket(LSock);
          Break;
        end;
        try
          AdoptConnection(LSock);
        except
          shutdown(LSock, SD_BOTH);
          closesocket(LSock);
        end;
      until False;
    end;
  finally
    WSACloseEvent(LAcceptEvent);
  end;
end;

procedure TAefosMCPHttpTransport.AdoptConnection(ASock: TSocket);
var
  LMode: Cardinal;
  LTimeout: Cardinal;
  LIdx: Integer;
  LPlaced: Boolean;
  LConnIO: TAefosMCPConnIO;
  LBusyResp: TAefosMCPHttpResponse;
begin
  WSAEventSelect(ASock, 0, 0);
  LMode := 0;
  ioctlsocket(ASock, FIONBIO_CMD, LMode);
  LTimeout := RECV_TIMEOUT_MS;
  setsockopt(ASock, SOL_SOCKET, SO_RCVTIMEO, PAnsiChar(@LTimeout), SizeOf(LTimeout));

  LPlaced := False;
  EnterCriticalSection(FConnLock);
  try
    ReapFinishedConns;
    for LIdx := 0 to AEFOS_MCP_HTTP_MAX_CONNS - 1 do
    begin
      if FConns[LIdx] = nil then
      begin
        FConns[LIdx] := TConnWorkerThread.Create(Self, ASock);
        LPlaced := True;
        Break;
      end;
    end;
  finally
    LeaveCriticalSection(FConnLock);
  end;

  if not LPlaced then
  begin
    if not Assigned(FTlsProvider) then
    begin
      LConnIO.Sock := ASock;
      LConnIO.TlsSession := nil;
      LBusyResp.StatusCode := 503;
      LBusyResp.ContentType := 'application/json';
      LBusyResp.Body := '{"error":"Server busy"}';
      SetLength(LBusyResp.Headers, 0);
      SendHttpResponse(LConnIO, LBusyResp);
    end;
    shutdown(ASock, SD_BOTH);
    closesocket(ASock);
  end;
end;

procedure TAefosMCPHttpTransport.ReapFinishedConns;
var
  LIdx: Integer;
begin
  for LIdx := 0 to AEFOS_MCP_HTTP_MAX_CONNS - 1 do
  begin
    if Assigned(FConns[LIdx]) and TThread(FConns[LIdx]).Finished then
    begin
      TThread(FConns[LIdx]).Free;
      FConns[LIdx] := nil;
    end;
  end;
end;

procedure TAefosMCPHttpTransport.CloseLiveConns;
var
  LIdx: Integer;
  LSock: TSocket;
begin
  EnterCriticalSection(FConnLock);
  try
    for LIdx := 0 to AEFOS_MCP_HTTP_MAX_CONNS - 1 do
    begin
      if Assigned(FConns[LIdx]) then
      begin
        LSock := TConnWorkerThread(FConns[LIdx]).Sock;
        if LSock <> INVALID_SOCKET then
        begin
          shutdown(LSock, SD_BOTH);
          closesocket(LSock);
        end;
      end;
    end;
  finally
    LeaveCriticalSection(FConnLock);
  end;
end;

function TAefosMCPHttpTransport.JoinAndFreeThread(AThread: TObject;
  ADeadline: UInt64): Boolean;
var
  LThread: TThread;
begin
  LThread := TThread(AThread);
  repeat
    Result := WaitForSingleObject(LThread.Handle, 25) = WAIT_OBJECT_0;
    if (not Result) and (TThread.CurrentThread.ThreadID = MainThreadID) then
      CheckSynchronize;
  until Result or (GetTickCount64 > ADeadline);
  if Result then
    LThread.Free;
end;

function RawSockRecv(ASock: TSocket; var ABuf; ALen, AFlags: Integer): Integer;
begin
  Result := recv(ASock, ABuf, ALen, AFlags);
end;

function RawSockSend(ASock: TSocket; const ABuf; ALen, AFlags: Integer): Integer;
begin
  Result := send(ASock, ABuf, ALen, AFlags);
end;

{ TAefosMCPConnIO }

function TAefosMCPConnIO.Recv(var ABuffer; ACount: Integer): Integer;
begin
  if Assigned(TlsSession) then
    Result := TlsSession.Recv(ABuffer, ACount)
  else
    Result := RawSockRecv(Sock, ABuffer, ACount, 0);
end;

procedure TAefosMCPConnIO.SendAll(const ABytes: TBytes);
var
  LOffset: Integer;
  LRem: Integer;
  LSent: Integer;
begin
  LOffset := 0;
  LRem := Length(ABytes);
  while LRem > 0 do
  begin
    if Assigned(TlsSession) then
      LSent := TlsSession.Send(ABytes[LOffset], LRem)
    else
      LSent := RawSockSend(Sock, ABytes[LOffset], LRem, 0);
    if LSent <= 0 then
      Exit;
    Inc(LOffset, LSent);
    Dec(LRem, LSent);
  end;
end;

function TAefosMCPHttpTransport.ReadHttpRequest(const AIO: TAefosMCPConnIO;
  out ARequest: TAefosMCPHttpRequest; out AErrorStatus: Integer): Boolean;
var
  LBuf: TBytes;
  LTotal: Integer;
  LChunk: TBytes;
  LRecvd: Integer;
  LHeaderEnd: Integer;
  LHeaderText: string;
  LLines: TStringList;
  LFirstLine: string;
  LSp1: Integer;
  LSp2: Integer;
  LIdx: Integer;
  LLine: string;
  LColon: Integer;
  LHdrName: string;
  LHdrVal: string;
  LContentLength: Integer;
  LContentLength64: Int64;
  LHasContentLength: Boolean;
  LContentLengthTooLarge: Boolean;
  LHasTransferEncoding: Boolean;
  LTransferEncodingCount: Integer;
  LTransferEncodingVal: string;
  LBodyStart: Integer;
  LBodyBytes: TBytes;
  LDecoder: TAefosMCPChunkedDecoder;
  LBodyDeadline: UInt64;
  LPeerAddr: TSockAddrIn;
  LPeerLen: Integer;
  LIP: Cardinal;
begin
  Result := False;
  AErrorStatus := 0;
  ARequest.Method := '';
  ARequest.Path := '';
  ARequest.Body := '';
  ARequest.RemoteAddress := '';
  ARequest.BearerToken := '';
  ARequest.ApiKey := '';
  ARequest.SessionId := '';
  ARequest.Origin := '';
  ARequest.ProtocolVersionHeader := '';

  FillChar(LPeerAddr, SizeOf(LPeerAddr), 0);
  LPeerLen := SizeOf(LPeerAddr);
  if getpeername(AIO.Sock, PSockAddr(@LPeerAddr)^, LPeerLen) = 0 then
  begin
    LIP := ntohl(LPeerAddr.sin_addr.S_addr);
    ARequest.RemoteAddress := Format('%d.%d.%d.%d',
      [(LIP shr 24) and $FF, (LIP shr 16) and $FF, (LIP shr 8) and $FF, LIP and $FF]);
  end;

  LTotal := 0;
  SetLength(LBuf, 0);
  SetLength(LChunk, 4096);
  LHeaderEnd := -1;

  while LHeaderEnd < 0 do
  begin
    if FCancelled then
      Exit;
    LRecvd := AIO.Recv(LChunk[0], Length(LChunk));
    if LRecvd <= 0 then
      Exit;
    if LTotal + LRecvd > MAX_HEADER_BYTES + AEFOS_MCP_HTTP_MAX_BODY_BYTES then
      Exit;
    SetLength(LBuf, LTotal + LRecvd);
    Move(LChunk[0], LBuf[LTotal], LRecvd);
    Inc(LTotal, LRecvd);
    LHeaderEnd := FindHeaderEnd(LBuf, LTotal);
    if (LHeaderEnd < 0) and (LTotal > MAX_HEADER_BYTES) then
      Exit;
  end;

  LHeaderText := TEncoding.ASCII.GetString(LBuf, 0, LHeaderEnd);
  LContentLength := 0;
  LHasContentLength := False;
  LContentLengthTooLarge := False;
  LHasTransferEncoding := False;
  LTransferEncodingCount := 0;
  LTransferEncodingVal := '';

  LLines := TStringList.Create;
  try
    LLines.Text := LHeaderText;
    if LLines.Count = 0 then
      Exit;

    LFirstLine := Trim(LLines[0]);
    LSp1 := Pos(' ', LFirstLine);
    if LSp1 <= 1 then
      Exit;
    ARequest.Method := UpperCase(Copy(LFirstLine, 1, LSp1 - 1));
    LSp2 := Pos(' ', Copy(LFirstLine, LSp1 + 1, MaxInt));
    if LSp2 > 0 then
      ARequest.Path := AefosMCPHttpStripQueryString(Copy(LFirstLine, LSp1 + 1, LSp2 - 1))
    else
      ARequest.Path := AefosMCPHttpStripQueryString(Copy(LFirstLine, LSp1 + 1, MaxInt));

    for LIdx := 1 to LLines.Count - 1 do
    begin
      LLine := LLines[LIdx];
      LColon := Pos(':', LLine);
      if LColon <= 1 then
        Continue;
      LHdrName := Trim(Copy(LLine, 1, LColon - 1));
      LHdrVal := Trim(Copy(LLine, LColon + 1, MaxInt));
      if SameText(LHdrName, 'Content-Length') then
      begin
        LHasContentLength := True;
        if TryStrToInt64(LHdrVal, LContentLength64) then
        begin
          if LContentLength64 < 0 then
            LContentLength := -1
          else if LContentLength64 > AEFOS_MCP_HTTP_MAX_BODY_BYTES then
            LContentLengthTooLarge := True
          else
            LContentLength := Integer(LContentLength64);
        end
        else
          LContentLength := 0;
      end
      else if SameText(LHdrName, 'Transfer-Encoding') then
      begin
        LHasTransferEncoding := True;
        Inc(LTransferEncodingCount);
        LTransferEncodingVal := LHdrVal;
      end
      else
        AefosMCPHttpApplyHeader(ARequest, LHdrName, LHdrVal);
    end;
  finally
    LLines.Free;
  end;

  if LHasTransferEncoding and LHasContentLength then
  begin
    AErrorStatus := 400;
    Exit;
  end;

  if LHasTransferEncoding then
  begin
    if (LTransferEncodingCount > 1) or
       (not SameText(Trim(LTransferEncodingVal), 'chunked')) then
    begin
      AErrorStatus := 501;
      Exit;
    end;
  end
  else if LContentLengthTooLarge then
  begin
    AErrorStatus := 413;
    Exit;
  end
  else if LContentLength < 0 then
    Exit;

  LBodyStart := LHeaderEnd + 4;
  if LHasTransferEncoding then
  begin
    LDecoder := TAefosMCPChunkedDecoder.Create(AEFOS_MCP_HTTP_MAX_BODY_BYTES);
    try
      LBodyDeadline := GetTickCount64 + CHUNKED_BODY_TIMEOUT_MS;
      if LTotal > LBodyStart then
        LDecoder.Feed(LBuf, LBodyStart, LTotal - LBodyStart);
      while (not LDecoder.Finished) and (LDecoder.ErrorStatus = 0) do
      begin
        if FCancelled then
          Exit;
        if GetTickCount64 >= LBodyDeadline then
        begin
          AErrorStatus := 408;
          Exit;
        end;
        LRecvd := AIO.Recv(LChunk[0], Length(LChunk));
        if FCancelled then
          Exit;
        if GetTickCount64 >= LBodyDeadline then
        begin
          AErrorStatus := 408;
          Exit;
        end;
        if LRecvd <= 0 then
          Exit;
        LDecoder.Feed(LChunk, 0, LRecvd);
      end;
      if LDecoder.ErrorStatus <> 0 then
      begin
        AErrorStatus := LDecoder.ErrorStatus;
        Exit;
      end;
      if not LDecoder.Finished then
        Exit;
      LBodyBytes := LDecoder.Body;
      if Length(LBodyBytes) > 0 then
        ARequest.Body := TEncoding.UTF8.GetString(LBodyBytes);
    finally
      LDecoder.Free;
    end;
  end
  else if LContentLength > 0 then
  begin
    while (LTotal - LBodyStart) < LContentLength do
    begin
      if FCancelled then
        Exit;
      LRecvd := AIO.Recv(LChunk[0], Length(LChunk));
      if LRecvd <= 0 then
        Exit;
      SetLength(LBuf, LTotal + LRecvd);
      Move(LChunk[0], LBuf[LTotal], LRecvd);
      Inc(LTotal, LRecvd);
    end;
    SetLength(LBodyBytes, LContentLength);
    Move(LBuf[LBodyStart], LBodyBytes[0], LContentLength);
    ARequest.Body := TEncoding.UTF8.GetString(LBodyBytes);
  end;

  Result := True;
end;

procedure TAefosMCPHttpTransport.SendHttpResponse(const AIO: TAefosMCPConnIO;
  const AResponse: TAefosMCPHttpResponse);
var
  LBodyBytes: TBytes;
  LHdr: string;
  LHdrBytes: TBytes;
  LIdx: Integer;
begin
  if AResponse.Body <> '' then
    LBodyBytes := TEncoding.UTF8.GetBytes(AResponse.Body)
  else
    SetLength(LBodyBytes, 0);

  LHdr :=
    'HTTP/1.1 ' + AefosMCPHttpStatusText(AResponse.StatusCode) + #13#10 +
    'Connection: close' + #13#10 +
    'Content-Length: ' + IntToStr(Length(LBodyBytes)) + #13#10;
  if AResponse.ContentType <> '' then
    LHdr := LHdr + 'Content-Type: ' + AResponse.ContentType + '; charset=utf-8' + #13#10;
  for LIdx := 0 to Length(AResponse.Headers) - 1 do
    LHdr := LHdr + AResponse.Headers[LIdx].Name + ': ' + AResponse.Headers[LIdx].Value + #13#10;
  LHdr := LHdr + #13#10;

  LHdrBytes := TEncoding.ASCII.GetBytes(LHdr);
  AIO.SendAll(LHdrBytes);
  if Length(LBodyBytes) > 0 then
    AIO.SendAll(LBodyBytes);
end;

procedure TAefosMCPHttpTransport.DrainOnError(const AIO: TAefosMCPConnIO);
var
  LDeadline: UInt64;
  LNow: UInt64;
  LTotalDrained: Int64;
  LTimeout: Cardinal;
  LRecvd: Integer;
  LBuf: array[0..4095] of Byte;
begin
  if Assigned(AIO.TlsSession) then
    AIO.TlsSession.Shutdown;
  shutdown(AIO.Sock, SD_SEND);
  LDeadline := GetTickCount64 + DRAIN_TIMEOUT_MS;
  LTotalDrained := 0;
  while not FCancelled do
  begin
    LNow := GetTickCount64;
    if LNow >= LDeadline then
      Break;
    LTimeout := Cardinal(LDeadline - LNow);
    if LTimeout > 500 then
      LTimeout := 500;
    setsockopt(AIO.Sock, SOL_SOCKET, SO_RCVTIMEO, PAnsiChar(@LTimeout), SizeOf(LTimeout));
    LRecvd := AIO.Recv(LBuf[0], SizeOf(LBuf));
    if LRecvd <= 0 then
      Break;
    Inc(LTotalDrained, LRecvd);
    if LTotalDrained >= DRAIN_MAX_BYTES then
      Break;
  end;
end;

procedure TAefosMCPHttpTransport.HandleConnection(ASock: TSocket);
var
  LReq: TAefosMCPHttpRequest;
  LResp: TAefosMCPHttpResponse;
  LConnIO: TAefosMCPConnIO;
  LTlsProvider: IAefosMCPTlsProvider;
  LErrorStatus: Integer;
  LDidTlsShutdown: Boolean;
begin
  LTlsProvider := FTlsProvider;
  LConnIO.Sock := ASock;
  LConnIO.TlsSession := nil;
  LDidTlsShutdown := False;
  if Assigned(LTlsProvider) then
  begin
    LConnIO.TlsSession := LTlsProvider.CreateSession;
    if (not Assigned(LConnIO.TlsSession)) or
       (not LConnIO.TlsSession.Handshake(NativeUInt(ASock), RECV_TIMEOUT_MS)) then
      Exit;
  end;
  try
    if not ReadHttpRequest(LConnIO, LReq, LErrorStatus) then
    begin
      if (LErrorStatus <> 0) and (not FCancelled) then
      begin
        LResp.StatusCode := LErrorStatus;
        LResp.ContentType := 'application/json';
        SetLength(LResp.Headers, 0);
        case LErrorStatus of
          400: LResp.Body := '{"error":"Bad Request"}';
          408: LResp.Body := '{"error":"Request Timeout"}';
          413: LResp.Body := '{"error":"Payload Too Large"}';
          501: LResp.Body := '{"error":"Not Implemented"}';
        else
          LResp.Body := '{"error":"Bad Request"}';
        end;
        SendHttpResponse(LConnIO, LResp);
        LDidTlsShutdown := Assigned(LConnIO.TlsSession);
        DrainOnError(LConnIO);
      end;
      Exit;
    end;

    FDispatcherObj.Process(LReq, LResp);
    SendHttpResponse(LConnIO, LResp);
  finally
    if (not LDidTlsShutdown) and Assigned(LConnIO.TlsSession) then
      LConnIO.TlsSession.Shutdown;
  end;
end;

end.
