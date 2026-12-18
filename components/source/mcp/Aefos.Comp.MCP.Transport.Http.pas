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
  Aefos.Comp.MCP.Types;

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
  TAefosMCPHttpFrameStatusHandler = function(const AFrame: string;
    const ARequest: TAefosMCPRequestContext; out AHttpStatus: Integer): string of object;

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
    FEndpointPath: string;
    FAllowedOrigins: string;
    FHandler: TAefosMCPFrameHandler;
    FStatusHandler: TAefosMCPHttpFrameStatusHandler;
    FAuthenticator: IAefosMCPAuthenticator;
    FTlsProvider: IAefosMCPTlsProvider;
    FListen: TSocket;
    FAcceptThread: TObject;
    FConns: array[0..AEFOS_MCP_HTTP_MAX_CONNS - 1] of TObject;
    FConnLock: TRTLCriticalSection;
    FCancelEvent: THandle;
    FCancelled: Boolean;
    FRunning: Boolean;
    FWsaUp: Boolean;
    class function ResolveIPv4(const AHost: string; out AAddrNet: Cardinal): Boolean; static;
    procedure RunAcceptLoop;
    procedure AdoptConnection(ASock: TSocket);
    procedure ReapFinishedConns;
    procedure CloseLiveConns;
    function JoinAndFreeThread(AThread: TObject; ADeadline: UInt64): Boolean;
    procedure HandleConnection(ASock: TSocket);
    function ReadHttpRequest(const AIO: TAefosMCPConnIO; out AMethod, ABody, ASessionId: string;
      out ARequest: TAefosMCPRequestContext): Boolean;
    procedure SendHttpResponse(const AIO: TAefosMCPConnIO; const AStatus, AContentType,
      ABody: string; const AExtraHeader: string = '');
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
    property EndpointPath: string read FEndpointPath write FEndpointPath;
    property AllowedOrigins: string read FAllowedOrigins write FAllowedOrigins;
  end;

implementation

{$IF not Declared(GetTickCount64)}
function GetTickCount64: UInt64; stdcall; external 'kernel32.dll' name 'GetTickCount64';
{$IFEND}

const
  RECV_TIMEOUT_MS   = 15000;
  STOP_TIMEOUT_MS   = 5000;
  MAX_HEADER_BYTES  = 65536;
  MAX_BODY_BYTES    = 16 * 1024 * 1024;
  LOCALHOST_NET     = $0100007F;
  FIONBIO_CMD       = Longint(Int64(FIONBIO) - Int64($100000000));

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

function IsLegacyProtocolVersion(const AVersion: string): Boolean;
begin
  Result := (AVersion = '2024-11-05') or (AVersion = '2025-03-26') or
            (AVersion = '2025-06-18') or (AVersion = '2025-11-25');
end;

function HttpStatusText(AStatus: Integer): string;
begin
  case AStatus of
    202: Result := '202 Accepted';
    400: Result := '400 Bad Request';
    404: Result := '404 Not Found';
  else
    Result := '200 OK';
  end;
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

function StripQueryString(const ARawPath: string): string;
var
  LQPos: Integer;
begin
  LQPos := Pos('?', ARawPath);
  if LQPos > 0 then
    Result := Copy(ARawPath, 1, LQPos - 1)
  else
    Result := ARawPath;
end;

function StartsWithTextCI(const AText, APrefix: string): Boolean;
begin
  if Length(AText) < Length(APrefix) then
    Result := False
  else
    Result := SameText(Copy(AText, 1, Length(APrefix)), APrefix);
end;

function NormalizeOriginEntry(const AOrigin: string): string;
begin
  Result := LowerCase(Trim(AOrigin));
  if (Length(Result) > 0) and (Result[Length(Result)] = '/') then
    Result := Copy(Result, 1, Length(Result) - 1);
end;

function TryGenerateSessionId(out ASessionId: string): Boolean;
var
  LGuid: TGUID;
begin
  if CreateGUID(LGuid) = 0 then
  begin
    ASessionId := LowerCase(Copy(GUIDToString(LGuid), 2, 36));
    Result := True;
  end
  else
  begin
    ASessionId := '';
    Result := False;
  end;
end;

function BuildCorsHeaders(const AOrigin: string): string;
begin
  if AOrigin <> '' then
    Result :=
      'Access-Control-Allow-Origin: ' + AOrigin + #13#10 +
      'Vary: Origin' + #13#10 +
      'Access-Control-Expose-Headers: Mcp-Session-Id, WWW-Authenticate'
  else
    Result := '';
end;

function CombineHeaders(const AFirst, ASecond: string): string;
begin
  if AFirst = '' then
    Result := ASecond
  else if ASecond = '' then
    Result := AFirst
  else
    Result := AFirst + #13#10 + ASecond;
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
  FEndpointPath := '/mcp';
  FAllowedOrigins := '';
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
  DeleteCriticalSection(FConnLock);
  inherited Destroy;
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
  FHandler := AHandler;
end;

procedure TAefosMCPHttpTransport.SetFrameStatusHandler(const AHandler: TAefosMCPHttpFrameStatusHandler);
begin
  FStatusHandler := AHandler;
end;

procedure TAefosMCPHttpTransport.SetAuthenticator(const AAuth: IAefosMCPAuthenticator);
begin
  FAuthenticator := AAuth;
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
var
  LNormOrigin: string;
  LList: string;
  LStart: Integer;
  LIdx: Integer;
  LEntry: string;
  LLen: Integer;
begin
  Result := False;
  LNormOrigin := NormalizeOriginEntry(AOrigin);
  if (LNormOrigin = '') or (LNormOrigin = 'null') then
    Exit;

  LList := FAllowedOrigins;
  LLen := Length(LList);
  LStart := 1;
  for LIdx := 1 to LLen + 1 do
  begin
    if (LIdx > LLen) or (LList[LIdx] = ',') or (LList[LIdx] = ';') then
    begin
      LEntry := NormalizeOriginEntry(Copy(LList, LStart, LIdx - LStart));
      if LEntry <> '' then
      begin
        if (LEntry = '*') or (LEntry = LNormOrigin) then
          Exit(True);
      end;
      LStart := LIdx + 1;
    end;
  end;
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

  if FEndpointPath = '' then
    FEndpointPath := '/mcp';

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
      SendHttpResponse(LConnIO, '503 Service Unavailable', 'application/json',
        '{"error":"Server busy"}');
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
  out AMethod, ABody, ASessionId: string; out ARequest: TAefosMCPRequestContext): Boolean;
var
  LBuf: TBytes;
  LTotal: Integer;
  LChunk: array[0..4095] of Byte;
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
  LBodyStart: Integer;
  LBodyBytes: TBytes;
  LPeerAddr: TSockAddrIn;
  LPeerLen: Integer;
  LIP: Cardinal;
begin
  Result := False;
  AMethod := '';
  ABody := '';
  ASessionId := '';
  ARequest.BearerToken := '';
  ARequest.ApiKey := '';
  ARequest.RemoteAddress := '';
  ARequest.Path := '';
  ARequest.Origin := '';
  ARequest.SessionId := '';
  ARequest.Principal := '';
  ARequest.Transport := 'http';
  ARequest.ProtocolVersionHeader := '';
  ARequest.Scopes := '';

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
  LHeaderEnd := -1;

  while LHeaderEnd < 0 do
  begin
    if FCancelled then
      Exit;
    LRecvd := AIO.Recv(LChunk[0], SizeOf(LChunk));
    if LRecvd <= 0 then
      Exit;
    if LTotal + LRecvd > MAX_HEADER_BYTES + MAX_BODY_BYTES then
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

  LLines := TStringList.Create;
  try
    LLines.Text := LHeaderText;
    if LLines.Count = 0 then
      Exit;

    LFirstLine := Trim(LLines[0]);
    LSp1 := Pos(' ', LFirstLine);
    if LSp1 <= 1 then
      Exit;
    AMethod := UpperCase(Copy(LFirstLine, 1, LSp1 - 1));
    LSp2 := Pos(' ', Copy(LFirstLine, LSp1 + 1, MaxInt));
    if LSp2 > 0 then
      ARequest.Path := StripQueryString(Copy(LFirstLine, LSp1 + 1, LSp2 - 1))
    else
      ARequest.Path := StripQueryString(Copy(LFirstLine, LSp1 + 1, MaxInt));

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
        LContentLength := StrToIntDef(LHdrVal, 0);
        if (LContentLength < 0) or (LContentLength > MAX_BODY_BYTES) then
          Exit;
      end
      else if SameText(LHdrName, 'Authorization') then
      begin
        if StartsWithTextCI(LHdrVal, 'Bearer ') then
          ARequest.BearerToken := Trim(Copy(LHdrVal, 8, MaxInt));
      end
      else if SameText(LHdrName, 'X-API-Key') then
      begin
        ARequest.ApiKey := LHdrVal;
      end
      else if SameText(LHdrName, 'Mcp-Session-Id') then
      begin
        ASessionId := LHdrVal;
      end
      else if SameText(LHdrName, 'Origin') then
      begin
        ARequest.Origin := LHdrVal;
      end
      else if SameText(LHdrName, 'MCP-Protocol-Version') then
      begin
        ARequest.ProtocolVersionHeader := LHdrVal;
      end;
    end;
  finally
    LLines.Free;
  end;

  LBodyStart := LHeaderEnd + 4;
  if LContentLength > 0 then
  begin
    while (LTotal - LBodyStart) < LContentLength do
    begin
      if FCancelled then
        Exit;
      LRecvd := AIO.Recv(LChunk[0], SizeOf(LChunk));
      if LRecvd <= 0 then
        Exit;
      SetLength(LBuf, LTotal + LRecvd);
      Move(LChunk[0], LBuf[LTotal], LRecvd);
      Inc(LTotal, LRecvd);
    end;
    SetLength(LBodyBytes, LContentLength);
    Move(LBuf[LBodyStart], LBodyBytes[0], LContentLength);
    ABody := TEncoding.UTF8.GetString(LBodyBytes);
  end;

  Result := True;
end;

procedure TAefosMCPHttpTransport.SendHttpResponse(const AIO: TAefosMCPConnIO;
  const AStatus, AContentType, ABody: string; const AExtraHeader: string);
var
  LBodyBytes: TBytes;
  LHdr: string;
  LHdrBytes: TBytes;
begin
  if ABody <> '' then
    LBodyBytes := TEncoding.UTF8.GetBytes(ABody)
  else
    SetLength(LBodyBytes, 0);

  LHdr :=
    'HTTP/1.1 ' + AStatus + #13#10 +
    'Connection: close' + #13#10 +
    'Content-Length: ' + IntToStr(Length(LBodyBytes)) + #13#10;
  if AContentType <> '' then
    LHdr := LHdr + 'Content-Type: ' + AContentType + '; charset=utf-8' + #13#10;
  if AExtraHeader <> '' then
    LHdr := LHdr + AExtraHeader + #13#10;
  LHdr := LHdr + #13#10;

  LHdrBytes := TEncoding.ASCII.GetBytes(LHdr);
  AIO.SendAll(LHdrBytes);
  if Length(LBodyBytes) > 0 then
    AIO.SendAll(LBodyBytes);
end;

procedure TAefosMCPHttpTransport.HandleConnection(ASock: TSocket);
var
  LMethod: string;
  LBody: string;
  LIncomingSessionId: string;
  LReqCtx: TAefosMCPRequestContext;
  LExpectedPath: string;
  LPrincipal: string;
  LScopes: string;
  LAuthEx: IAefosMCPAuthenticatorEx;
  LHttpAuth: IAefosMCPHttpAuthenticator;
  LMetadataProvider: IAefosMCPResourceMetadataProvider;
  LMetadataJson: string;
  LChallenge: string;
  LAuthHttpStatus: Integer;
  LAuthOk: Boolean;
  LResponse: string;
  LRespSessionId: string;
  LCorsHeaders: string;
  LExtraHeaders: string;
  LModernByHeader: Boolean;
  LHttpStatus: Integer;
  LConnIO: TAefosMCPConnIO;
  LTlsProvider: IAefosMCPTlsProvider;
begin
  LTlsProvider := FTlsProvider;
  LConnIO.Sock := ASock;
  LConnIO.TlsSession := nil;
  if Assigned(LTlsProvider) then
  begin
    LConnIO.TlsSession := LTlsProvider.CreateSession;
    if (not Assigned(LConnIO.TlsSession)) or
       (not LConnIO.TlsSession.Handshake(NativeUInt(ASock), RECV_TIMEOUT_MS)) then
      Exit;
  end;
  try
    if not ReadHttpRequest(LConnIO, LMethod, LBody, LIncomingSessionId, LReqCtx) then
      Exit;

  if Assigned(FAuthenticator) and
     Supports(FAuthenticator, IAefosMCPResourceMetadataProvider, LMetadataProvider) and
     LMetadataProvider.TryGetResourceMetadata(LReqCtx.Path, LMetadataJson) then
  begin
    if (LReqCtx.Origin <> '') and (not IsOriginAllowed(LReqCtx.Origin)) then
    begin
      SendHttpResponse(LConnIO, '403 Forbidden', 'application/json',
        '{"error":"Origin not allowed"}');
      Exit;
    end;
    LCorsHeaders := BuildCorsHeaders(LReqCtx.Origin);
    if SameText(LMethod, 'OPTIONS') then
    begin
      LExtraHeaders := CombineHeaders(LCorsHeaders,
        'Access-Control-Allow-Methods: GET, OPTIONS');
      SendHttpResponse(LConnIO, '204 No Content', '', '', LExtraHeaders);
      Exit;
    end;
    if not SameText(LMethod, 'GET') then
    begin
      SendHttpResponse(LConnIO, '405 Method Not Allowed', 'application/json',
        '{"error":"Method Not Allowed"}',
        CombineHeaders(LCorsHeaders, 'Allow: GET, OPTIONS'));
      Exit;
    end;
    SendHttpResponse(LConnIO, '200 OK', 'application/json', LMetadataJson, LCorsHeaders);
    Exit;
  end;

  LExpectedPath := FEndpointPath;
  if LExpectedPath = '' then
    LExpectedPath := '/mcp';

  if LReqCtx.Path <> LExpectedPath then
  begin
    SendHttpResponse(LConnIO, '404 Not Found', 'application/json',
      '{"error":"Not Found"}');
    Exit;
  end;

  if (LReqCtx.Origin <> '') and (not IsOriginAllowed(LReqCtx.Origin)) then
  begin
    SendHttpResponse(LConnIO, '403 Forbidden', 'application/json',
      '{"error":"Origin not allowed"}');
    Exit;
  end;
  LCorsHeaders := BuildCorsHeaders(LReqCtx.Origin);

  if SameText(LMethod, 'OPTIONS') then
  begin
    LExtraHeaders := CombineHeaders(LCorsHeaders,
      'Access-Control-Allow-Methods: POST, OPTIONS' + #13#10 +
      'Access-Control-Allow-Headers: Content-Type, Authorization, X-API-Key, Mcp-Session-Id, MCP-Protocol-Version');
    SendHttpResponse(LConnIO, '204 No Content', '', '', LExtraHeaders);
    Exit;
  end;

  if not SameText(LMethod, 'POST') then
  begin
    SendHttpResponse(LConnIO, '405 Method Not Allowed', 'application/json',
      '{"error":"Method Not Allowed"}',
      CombineHeaders(LCorsHeaders, 'Allow: POST, OPTIONS'));
    Exit;
  end;

  if Assigned(FAuthenticator) then
  begin
    LPrincipal := '';
    LScopes := '';
    if Supports(FAuthenticator, IAefosMCPHttpAuthenticator, LHttpAuth) then
    begin
      LChallenge := '';
      LAuthHttpStatus := 401;
      LAuthOk := LHttpAuth.AuthenticateHttp(LReqCtx, LPrincipal, LScopes, LChallenge, LAuthHttpStatus);
      if not LAuthOk then
      begin
        if LAuthHttpStatus = 403 then
          SendHttpResponse(LConnIO, '403 Forbidden', 'application/json',
            '{"error":"insufficient_scope"}',
            CombineHeaders(LCorsHeaders, 'WWW-Authenticate: ' + LChallenge))
        else
          SendHttpResponse(LConnIO, '401 Unauthorized', 'application/json',
            '{"error":"Unauthorized"}',
            CombineHeaders(LCorsHeaders, 'WWW-Authenticate: ' + LChallenge));
        Exit;
      end;
    end
    else
    begin
      if Supports(FAuthenticator, IAefosMCPAuthenticatorEx, LAuthEx) then
        LAuthOk := LAuthEx.AuthenticateWithScopes(LReqCtx, LPrincipal, LScopes)
      else
        LAuthOk := FAuthenticator.Authenticate(LReqCtx, LPrincipal);
      if not LAuthOk then
      begin
        SendHttpResponse(LConnIO, '401 Unauthorized', 'application/json',
          '{"error":"Unauthorized"}',
          CombineHeaders(LCorsHeaders, 'WWW-Authenticate: Bearer'));
        Exit;
      end;
    end;
    LReqCtx.Principal := LPrincipal;
    LReqCtx.Scopes := LScopes;
  end;

  if Trim(LBody) = '' then
  begin
    SendHttpResponse(LConnIO, '400 Bad Request', 'application/json',
      '{"error":"Empty request body"}', LCorsHeaders);
    Exit;
  end;

  if (not Assigned(FStatusHandler)) and (not Assigned(FHandler)) then
  begin
    SendHttpResponse(LConnIO, '500 Internal Server Error', 'application/json',
      '{"error":"No frame handler configured"}', LCorsHeaders);
    Exit;
  end;

  LModernByHeader := (LReqCtx.ProtocolVersionHeader <> '') and
    (not IsLegacyProtocolVersion(LReqCtx.ProtocolVersionHeader));

  if LModernByHeader then
  begin
    LReqCtx.SessionId := '';
    LExtraHeaders := LCorsHeaders;
  end
  else
  begin
    LRespSessionId := Trim(LIncomingSessionId);
    if LRespSessionId = '' then
    begin
      if not TryGenerateSessionId(LRespSessionId) then
      begin
        SendHttpResponse(LConnIO, '500 Internal Server Error', 'application/json',
          '{"error":"Failed to generate session ID"}', LCorsHeaders);
        Exit;
      end;
    end;
    LReqCtx.SessionId := LRespSessionId;

    LExtraHeaders := CombineHeaders(LCorsHeaders, 'Mcp-Session-Id: ' + LRespSessionId);
  end;

  if Assigned(FStatusHandler) then
    LResponse := FStatusHandler(LBody, LReqCtx, LHttpStatus)
  else
  begin
    LResponse := FHandler(LBody, LReqCtx);
    if LResponse = '' then
      LHttpStatus := 202
    else
      LHttpStatus := 200;
  end;

  if (LResponse = '') or (LHttpStatus = 202) then
    SendHttpResponse(LConnIO, '202 Accepted', '', '', LExtraHeaders)
  else
    SendHttpResponse(LConnIO, HttpStatusText(LHttpStatus), 'application/json', LResponse, LExtraHeaders);
  finally
    if Assigned(LConnIO.TlsSession) then
      LConnIO.TlsSession.Shutdown;
  end;
end;

end.
