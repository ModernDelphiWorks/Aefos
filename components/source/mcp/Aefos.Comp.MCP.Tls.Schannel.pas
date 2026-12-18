unit Aefos.Comp.MCP.Tls.Schannel;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  {$IFDEF FPC}
  Windows,
  WinSock2,
  {$ELSE}
  Winapi.Windows,
  Winapi.WinSock2,
  {$ENDIF}
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Tls;

const
  // PFXImportCertStore imports into an ephemeral (in-memory, exportable) key
  // so it never touches or overwrites an existing container in the user's
  // key store. CreateFromPfx then exports that key and imports it into CNG
  // under a fresh random name owned exclusively by this provider instance.
  AEFOS_PKCS12_IMPORT_FLAGS = $00008001; // PKCS12_NO_PERSIST_KEY or CRYPT_EXPORTABLE

type
  TSecHandle = record
    dwLower: NativeUInt;
    dwUpper: NativeUInt;
  end;
  PSecHandle = ^TSecHandle;
  TCredHandle = TSecHandle;
  PCredHandle = PSecHandle;
  TCtxtHandle = TSecHandle;
  PCtxtHandle = PSecHandle;

  TAefosMCPSchannelTlsProvider = class(TInterfacedObject, IAefosMCPTlsProvider)
  private
    FCertStore: Pointer;
    FCertContext: Pointer;
    FCredHandle: TCredHandle;
    FCredValid: Boolean;
    FOwnedKeyName: string;
    procedure AcquireCredentials(ACertContext: Pointer);
  public
    constructor CreateFromPfx(const AFileName, APassword: string);
    constructor CreateFromStore(const AThumbprintHex: string;
      AStoreLocation: TAefosMCPTlsStoreLocation = tslCurrentUser;
      const AStoreName: string = 'MY');
    destructor Destroy; override;
    function CreateSession: IAefosMCPTlsSession;
    function ProtocolName: string;
  end;

implementation

function SockSend(ASock: Aefos.Comp.MCP.Tls.TSocket; const ABuf; ALen, AFlags: Integer): Integer;
begin
  Result := send(ASock, ABuf, ALen, AFlags);
end;

function SockRecv(ASock: Aefos.Comp.MCP.Tls.TSocket; var ABuf; ALen, AFlags: Integer): Integer;
begin
  Result := recv(ASock, ABuf, ALen, AFlags);
end;

{$IF not Declared(GetTickCount64)}
function GetTickCount64: UInt64; stdcall; external 'kernel32.dll' name 'GetTickCount64';
{$IFEND}

const
  MAX_HANDSHAKE_BYTES = 65536;
  INITIAL_IO_BUF_SIZE = 32768;

  // Crypt32 constants
  X509_ASN_ENCODING               = $00000001;
  PKCS_7_ASN_ENCODING             = $00010000;
  CERT_STORE_PROV_SYSTEM_W        = PAnsiChar(10);
  CERT_SYSTEM_STORE_CURRENT_USER  = $00010000;
  CERT_SYSTEM_STORE_LOCAL_MACHINE = $00020000;
  CERT_STORE_READONLY_FLAG        = $00008000;
  CERT_STORE_OPEN_EXISTING_FLAG   = $00004000;
  CERT_FIND_SHA1_HASH             = $00010000;
  CERT_KEY_PROV_INFO_PROP_ID      = 2;
  CERT_KEY_CONTEXT_PROP_ID        = 5;
  CERT_NCRYPT_KEY_HANDLE_PROP_ID  = 78;
  CRYPT_ACQUIRE_ONLY_NCRYPT_KEY_FLAG = $00040000;

  // CNG / NCrypt constants
  MS_KEY_STORAGE_PROVIDER         = 'Microsoft Software Key Storage Provider';
  NCRYPT_PKCS8_PRIVATE_KEY_BLOB   = 'PKCS8_PRIVATEKEY';
  NCRYPTBUFFER_VERSION            = 0;
  NCRYPTBUFFER_PKCS_ALG_OID       = 41;
  NCRYPTBUFFER_PKCS_ALG_PARAM     = 42;
  NCRYPTBUFFER_PKCS_KEY_NAME      = 45;
  NCRYPTBUFFER_PKCS_SECRET        = 46;
  NCRYPT_DO_NOT_FINALIZE_FLAG     = $00000400;
  AEFOS_PKCS12_PBE_3DES_OID       = AnsiString('1.2.840.113549.1.12.1.3');

  // Schannel / SSPI constants
  UNISP_NAME_W                    = 'Microsoft Unified Security Protocol Provider';
  SCHANNEL_CRED_VERSION           = $00000004;
  SP_PROT_TLS1_2_SERVER           = $00000400;
  SCH_USE_STRONG_CRYPTO           = $00400000;
  SCHANNEL_SHUTDOWN               = 1;

  SECPKG_CRED_INBOUND             = $00000001;
  SECURITY_NATIVE_DREP            = $00000010;
  SECPKG_ATTR_STREAM_SIZES        = 4;

  ASC_REQ_REPLAY_DETECT           = $00000004;
  ASC_REQ_SEQUENCE_DETECT         = $00000008;
  ASC_REQ_CONFIDENTIALITY         = $00000010;
  ASC_REQ_ALLOCATE_MEMORY         = $00000100;
  ASC_REQ_EXTENDED_ERROR          = $00008000;
  ASC_REQ_STREAM                  = $00010000;

  SECBUFFER_VERSION               = 0;
  SECBUFFER_EMPTY                 = 0;
  SECBUFFER_DATA                  = 1;
  SECBUFFER_TOKEN                 = 2;
  SECBUFFER_EXTRA                 = 5;
  SECBUFFER_STREAM_TRAILER        = 6;
  SECBUFFER_STREAM_HEADER         = 7;

  SEC_E_OK                        = LongInt($00000000);
  SEC_I_CONTINUE_NEEDED           = LongInt($00090312);
  SEC_I_CONTEXT_EXPIRED           = LongInt($00090317);
  SEC_I_RENEGOTIATE               = LongInt($00090321);
  SEC_E_INCOMPLETE_MESSAGE        = LongInt($80090318);

type
  TSecurityStatus = LongInt;
  TSecTimeStamp = Int64;
  PSecTimeStamp = ^TSecTimeStamp;

  TCryptDataBlob = record
    cbData: DWORD;
    pbData: PByte;
  end;
  PCryptDataBlob = ^TCryptDataBlob;

  TCryptKeyProvInfo = record
    pwszContainerName: PWideChar;
    pwszProvName: PWideChar;
    dwProvType: DWORD;
    dwFlags: DWORD;
    cProvParam: DWORD;
    rgProvParam: Pointer;
    dwKeySpec: DWORD;
  end;
  PCryptKeyProvInfo = ^TCryptKeyProvInfo;

  TNCryptBuffer = record
    cbBuffer: ULONG;
    BufferType: ULONG;
    pvBuffer: Pointer;
  end;
  PNCryptBuffer = ^TNCryptBuffer;

  TNCryptBufferDesc = record
    ulVersion: ULONG;
    cBuffers: ULONG;
    pBuffers: PNCryptBuffer;
  end;
  PNCryptBufferDesc = ^TNCryptBufferDesc;

  TSecBuffer = record
    cbBuffer: Cardinal;
    BufferType: Cardinal;
    pvBuffer: Pointer;
  end;
  PSecBuffer = ^TSecBuffer;

  TSecBufferDesc = record
    ulVersion: Cardinal;
    cBuffers: Cardinal;
    pBuffers: PSecBuffer;
  end;
  PSecBufferDesc = ^TSecBufferDesc;

  TSecPkgContextStreamSizes = record
    cbHeader: Cardinal;
    cbTrailer: Cardinal;
    cbMaximumMessage: Cardinal;
    cBuffers: Cardinal;
    cbBlockSize: Cardinal;
  end;
  PSecPkgContextStreamSizes = ^TSecPkgContextStreamSizes;

  TSchannelCred = record
    dwVersion: DWORD;
    cCreds: DWORD;
    paCred: Pointer;
    hRootStore: Pointer;
    cMappers: DWORD;
    aphMappers: Pointer;
    cSupportedAlgs: DWORD;
    palgSupportedAlgs: Pointer;
    grbitEnabledProtocols: DWORD;
    dwMinimumCipherStrength: DWORD;
    dwMaximumCipherStrength: DWORD;
    dwSessionLifespan: DWORD;
    dwFlags: DWORD;
    dwCredFormat: DWORD;
  end;
  PSchannelCred = ^TSchannelCred;

function PFXImportCertStore(pPFX: PCryptDataBlob; szPassword: PWideChar;
  dwFlags: DWORD): Pointer; stdcall; external 'crypt32.dll' name 'PFXImportCertStore';
function CertOpenStore(lpszStoreProvider: PAnsiChar; dwEncodingType: DWORD;
  hCryptProv: NativeUInt; dwFlags: DWORD; pvPara: Pointer): Pointer; stdcall;
  external 'crypt32.dll' name 'CertOpenStore';
function CertCloseStore(hCertStore: Pointer; dwFlags: DWORD): BOOL; stdcall;
  external 'crypt32.dll' name 'CertCloseStore';
function CertEnumCertificatesInStore(hCertStore: Pointer;
  pPrevCertContext: Pointer): Pointer; stdcall;
  external 'crypt32.dll' name 'CertEnumCertificatesInStore';
function CertFindCertificateInStore(hCertStore: Pointer;
  dwCertEncodingType: DWORD; dwFindFlags: DWORD; dwFindType: DWORD;
  pvFindPara: Pointer; pPrevCertContext: Pointer): Pointer; stdcall;
  external 'crypt32.dll' name 'CertFindCertificateInStore';
function CertFreeCertificateContext(pCertContext: Pointer): BOOL; stdcall;
  external 'crypt32.dll' name 'CertFreeCertificateContext';
function CertGetCertificateContextProperty(pCertContext: Pointer; dwPropId: DWORD;
  pvData: Pointer; var pcbData: DWORD): BOOL; stdcall;
  external 'crypt32.dll' name 'CertGetCertificateContextProperty';
function CertSetCertificateContextProperty(pCertContext: Pointer;
  dwPropId: DWORD; dwFlags: DWORD; pvData: Pointer): BOOL; stdcall;
  external 'crypt32.dll' name 'CertSetCertificateContextProperty';
function CryptAcquireCertificatePrivateKey(pCert: Pointer; dwFlags: DWORD;
  pvParameters: Pointer; out phCryptProvOrNCryptKey: NativeUInt;
  out pdwKeySpec: DWORD; out pfCallerFreeProvOrNCryptKey: BOOL): BOOL; stdcall;
  external 'crypt32.dll' name 'CryptAcquireCertificatePrivateKey';

function AcquireCredentialsHandleW(pszPrincipal: PWideChar; pszPackage: PWideChar;
  fCredentialUse: Cardinal; pvLogonId: Pointer; pAuthData: Pointer;
  pGetKeyFn: Pointer; pvGetKeyArgument: Pointer; phCredential: PCredHandle;
  ptsExpiry: PSecTimeStamp): TSecurityStatus; stdcall;
  external 'secur32.dll' name 'AcquireCredentialsHandleW';
function FreeCredentialsHandle(phCredential: PCredHandle): TSecurityStatus; stdcall;
  external 'secur32.dll' name 'FreeCredentialsHandle';
function AcceptSecurityContext(phCredential: PCredHandle; phContext: PCtxtHandle;
  pInput: PSecBufferDesc; fContextReq: Cardinal; TargetDataRep: Cardinal;
  phNewContext: PCtxtHandle; pOutput: PSecBufferDesc; pfContextAttr: PCardinal;
  ptsExpiry: PSecTimeStamp): TSecurityStatus; stdcall;
  external 'secur32.dll' name 'AcceptSecurityContext';
function DeleteSecurityContext(phContext: PCtxtHandle): TSecurityStatus; stdcall;
  external 'secur32.dll' name 'DeleteSecurityContext';
function FreeContextBuffer(pvContextBuffer: Pointer): TSecurityStatus; stdcall;
  external 'secur32.dll' name 'FreeContextBuffer';
function QueryContextAttributesW(phContext: PCtxtHandle; ulAttribute: Cardinal;
  pBuffer: Pointer): TSecurityStatus; stdcall;
  external 'secur32.dll' name 'QueryContextAttributesW';
function EncryptMessage(phContext: PCtxtHandle; fQOP: Cardinal;
  pMessage: PSecBufferDesc; MessageSeqNo: Cardinal): TSecurityStatus; stdcall;
  external 'secur32.dll' name 'EncryptMessage';
function DecryptMessage(phContext: PCtxtHandle; pMessage: PSecBufferDesc;
  MessageSeqNo: Cardinal; pfQOP: PCardinal): TSecurityStatus; stdcall;
  external 'secur32.dll' name 'DecryptMessage';
function ApplyControlToken(phContext: PCtxtHandle;
  pInput: PSecBufferDesc): TSecurityStatus; stdcall;
  external 'secur32.dll' name 'ApplyControlToken';

function NCryptOpenStorageProvider(out phProvider: NativeUInt;
  pszProviderName: PWideChar; dwFlags: DWORD): TSecurityStatus; stdcall;
  external 'ncrypt.dll' name 'NCryptOpenStorageProvider';
function NCryptOpenKey(hProvider: NativeUInt; out phKey: NativeUInt;
  pszKeyName: PWideChar; dwLegacyKeySpec: DWORD; dwFlags: DWORD): TSecurityStatus; stdcall;
  external 'ncrypt.dll' name 'NCryptOpenKey';
function NCryptExportKey(hKey: NativeUInt; hExportKey: NativeUInt;
  pszBlobType: PWideChar; pParameterList: Pointer; pbOutput: PByte;
  cbOutput: DWORD; out pcbResult: DWORD; dwFlags: DWORD): TSecurityStatus; stdcall;
  external 'ncrypt.dll' name 'NCryptExportKey';
function NCryptImportKey(hProvider: NativeUInt; hImportKey: NativeUInt;
  pszBlobType: PWideChar; pParameterList: PNCryptBufferDesc;
  out phKey: NativeUInt; pbData: PByte; cbData: DWORD;
  dwFlags: DWORD): TSecurityStatus; stdcall;
  external 'ncrypt.dll' name 'NCryptImportKey';
function NCryptFinalizeKey(hKey: NativeUInt; dwFlags: DWORD): TSecurityStatus; stdcall;
  external 'ncrypt.dll' name 'NCryptFinalizeKey';
function NCryptDeleteKey(hKey: NativeUInt; dwFlags: DWORD): TSecurityStatus; stdcall;
  external 'ncrypt.dll' name 'NCryptDeleteKey';
function NCryptFreeObject(hObject: NativeUInt): TSecurityStatus; stdcall;
  external 'ncrypt.dll' name 'NCryptFreeObject';

function HasPrivateKey(ACertContext: Pointer): Boolean;
var
  LSize: DWORD;
begin
  LSize := 0;
  if CertGetCertificateContextProperty(ACertContext, CERT_KEY_PROV_INFO_PROP_ID, nil, LSize) then
    Exit(True);
  LSize := 0;
  if CertGetCertificateContextProperty(ACertContext, CERT_KEY_CONTEXT_PROP_ID, nil, LSize) then
    Exit(True);
  LSize := 0;
  Result := CertGetCertificateContextProperty(ACertContext, CERT_NCRYPT_KEY_HANDLE_PROP_ID, nil, LSize);
end;

procedure DeleteOwnedNcryptKey(const AKeyName: string);
var
  LProvHandle: NativeUInt;
  LKeyHandle: NativeUInt;
  LProvNameW: WideString;
  LKeyNameW: WideString;
begin
  if AKeyName = '' then
    Exit;
  try
    LProvHandle := 0;
    LProvNameW := WideString(MS_KEY_STORAGE_PROVIDER);
    if NCryptOpenStorageProvider(LProvHandle, PWideChar(LProvNameW), 0) = SEC_E_OK then
    begin
      try
        LKeyHandle := 0;
        LKeyNameW := WideString(AKeyName);
        if NCryptOpenKey(LProvHandle, LKeyHandle, PWideChar(LKeyNameW), 0, 0) = SEC_E_OK then
        begin
          // NCryptDeleteKey frees hKey on success; free it manually on failure.
          if NCryptDeleteKey(LKeyHandle, 0) <> SEC_E_OK then
            NCryptFreeObject(LKeyHandle);
        end;
      finally
        NCryptFreeObject(LProvHandle);
      end;
    end;
  except
    // Never raise from key cleanup.
  end;
end;

function GenerateOwnedKeyName: string;
var
  LGuid: TGUID;
begin
  CreateGUID(LGuid);
  Result := 'Aefos-MCP-TLS-' + GUIDToString(LGuid);
end;

function GenerateOneTimeSecret: WideString;
var
  LG1: TGUID;
  LG2: TGUID;
begin
  CreateGUID(LG1);
  CreateGUID(LG2);
  Result := WideString(GUIDToString(LG1) + GUIDToString(LG2));
end;

procedure ExportEncryptedPkcs8Key(AEphemKey: NativeUInt;
  const ASecretW: WideString; out ABlob: TBytes);
var
  LBlobTypeW: WideString;
  LOidA: AnsiString;
  LGuid: TGUID;
  LAlgParam: array[0..15] of Byte;
  LParams: array[0..2] of TNCryptBuffer;
  LDesc: TNCryptBufferDesc;
  LSize: DWORD;
  LStatus: TSecurityStatus;
begin
  SetLength(ABlob, 0);
  LBlobTypeW := WideString(NCRYPT_PKCS8_PRIVATE_KEY_BLOB);
  LOidA := AEFOS_PKCS12_PBE_3DES_OID;

  // PBE_PARAMS as NCrypt expects it (binary, not DER): CRYPT_PKCS12_PBE_PARAMS
  // { iIterations: Int32 = 2048; cbSalt: UInt32 = 8 } followed by the 8 salt bytes.
  // Measured: a DER-encoded parameter makes NCryptExportKey fail with NTE_INVALID_PARAMETER.
  CreateGUID(LGuid);
  LAlgParam[0] := $00;
  LAlgParam[1] := $08;
  LAlgParam[2] := $00;
  LAlgParam[3] := $00;
  LAlgParam[4] := $08;
  LAlgParam[5] := $00;
  LAlgParam[6] := $00;
  LAlgParam[7] := $00;
  Move(LGuid, LAlgParam[8], 8);

  LParams[0].cbBuffer := ULONG((Length(ASecretW) + 1) * SizeOf(WideChar));
  LParams[0].BufferType := NCRYPTBUFFER_PKCS_SECRET;
  LParams[0].pvBuffer := PWideChar(ASecretW);

  LParams[1].cbBuffer := ULONG(Length(LOidA) + 1);
  LParams[1].BufferType := NCRYPTBUFFER_PKCS_ALG_OID;
  LParams[1].pvBuffer := PAnsiChar(LOidA);

  LParams[2].cbBuffer := SizeOf(LAlgParam);
  LParams[2].BufferType := NCRYPTBUFFER_PKCS_ALG_PARAM;
  LParams[2].pvBuffer := @LAlgParam[0];

  LDesc.ulVersion := NCRYPTBUFFER_VERSION;
  LDesc.cBuffers := 3;
  LDesc.pBuffers := @LParams[0];

  LSize := 0;
  LStatus := NCryptExportKey(AEphemKey, 0, PWideChar(LBlobTypeW), @LDesc,
    nil, 0, LSize, 0);
  if (LStatus <> SEC_E_OK) or (LSize = 0) then
    raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
      'NCryptExportKey(PKCS8_PRIVATEKEY, size) failed (SECURITY_STATUS 0x%.8x)',
      [Cardinal(LStatus)]);

  SetLength(ABlob, LSize);
  LStatus := NCryptExportKey(AEphemKey, 0, PWideChar(LBlobTypeW), @LDesc,
    @ABlob[0], LSize, LSize, 0);
  if LStatus <> SEC_E_OK then
  begin
    if Length(ABlob) > 0 then
      FillChar(ABlob[0], Length(ABlob), 0);
    SetLength(ABlob, 0);
    raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
      'NCryptExportKey(PKCS8_PRIVATEKEY, data) failed (SECURITY_STATUS 0x%.8x)',
      [Cardinal(LStatus)]);
  end;
  SetLength(ABlob, LSize);
end;

function HexNibble(ACh: Char; out ANibble: Byte): Boolean;
begin
  if (ACh >= '0') and (ACh <= '9') then
  begin
    ANibble := Ord(ACh) - Ord('0');
    Exit(True);
  end;
  if (ACh >= 'a') and (ACh <= 'f') then
  begin
    ANibble := Ord(ACh) - Ord('a') + 10;
    Exit(True);
  end;
  if (ACh >= 'A') and (ACh <= 'F') then
  begin
    ANibble := Ord(ACh) - Ord('A') + 10;
    Exit(True);
  end;
  ANibble := 0;
  Result := False;
end;

function TryParseSha1Thumbprint(const AHex: string; out ABytes: TBytes): Boolean;
var
  LClean: string;
  LIdx: Integer;
  LHi: Byte;
  LLo: Byte;
begin
  Result := False;
  LClean := '';
  for LIdx := 1 to Length(AHex) do
  begin
    if AHex[LIdx] <> ' ' then
      LClean := LClean + AHex[LIdx];
  end;
  if Length(LClean) <> 40 then
    Exit;
  SetLength(ABytes, 20);
  for LIdx := 0 to 19 do
  begin
    if (not HexNibble(LClean[LIdx * 2 + 1], LHi)) or
       (not HexNibble(LClean[LIdx * 2 + 2], LLo)) then
      Exit;
    ABytes[LIdx] := Byte((LHi shl 4) or LLo);
  end;
  Result := True;
end;

type
  TAefosMCPSchannelTlsSession = class(TInterfacedObject, IAefosMCPTlsSession)
  private
    FProviderIntf: IAefosMCPTlsProvider;
    FCredHandlePtr: PCredHandle;
    FSock: Aefos.Comp.MCP.Tls.TSocket;
    FCtxtHandle: TCtxtHandle;
    FCtxtValid: Boolean;
    FStreamSizes: TSecPkgContextStreamSizes;
    FEncBuf: TBytes;
    FEncLen: Integer;
    FPlainBuf: TBytes;
    FPlainOffset: Integer;
    FPlainLen: Integer;
    FClosed: Boolean;
    FShutdownSent: Boolean;
    function SendRaw(const ABuf: Pointer; ACount: Integer): Boolean;
    procedure EnsureEncBufCapacity(ANeeded: Integer);
  public
    constructor Create(const AProviderIntf: IAefosMCPTlsProvider;
      ACredHandlePtr: PCredHandle);
    destructor Destroy; override;
    function Handshake(ASock: Aefos.Comp.MCP.Tls.TSocket; ATimeoutMs: Integer): Boolean;
    function Recv(var ABuffer; ACount: Integer): Integer;
    function Send(const ABuffer; ACount: Integer): Integer;
    procedure Shutdown;
  end;

{ TAefosMCPSchannelTlsSession }

constructor TAefosMCPSchannelTlsSession.Create(
  const AProviderIntf: IAefosMCPTlsProvider; ACredHandlePtr: PCredHandle);
begin
  inherited Create;
  FProviderIntf := AProviderIntf;
  FCredHandlePtr := ACredHandlePtr;
  FSock := Aefos.Comp.MCP.Tls.TSocket(INVALID_SOCKET);
  FillChar(FCtxtHandle, SizeOf(FCtxtHandle), 0);
  FCtxtValid := False;
  FillChar(FStreamSizes, SizeOf(FStreamSizes), 0);
  SetLength(FEncBuf, INITIAL_IO_BUF_SIZE);
  FEncLen := 0;
  SetLength(FPlainBuf, 0);
  FPlainOffset := 0;
  FPlainLen := 0;
  FClosed := False;
  FShutdownSent := False;
end;

destructor TAefosMCPSchannelTlsSession.Destroy;
begin
  if FCtxtValid then
  begin
    DeleteSecurityContext(@FCtxtHandle);
    FCtxtValid := False;
  end;
  FProviderIntf := nil;
  inherited Destroy;
end;

procedure TAefosMCPSchannelTlsSession.EnsureEncBufCapacity(ANeeded: Integer);
var
  LNewCap: Integer;
begin
  if ANeeded <= Length(FEncBuf) then
    Exit;
  LNewCap := Length(FEncBuf);
  if LNewCap < INITIAL_IO_BUF_SIZE then
    LNewCap := INITIAL_IO_BUF_SIZE;
  while LNewCap < ANeeded do
    LNewCap := LNewCap * 2;
  SetLength(FEncBuf, LNewCap);
end;

function TAefosMCPSchannelTlsSession.SendRaw(const ABuf: Pointer;
  ACount: Integer): Boolean;
var
  LPtr: PByte;
  LRem: Integer;
  LSent: Integer;
begin
  LPtr := PByte(ABuf);
  LRem := ACount;
  while LRem > 0 do
  begin
    LSent := SockSend(FSock, LPtr^, LRem, 0);
    if LSent <= 0 then
      Exit(False);
    Inc(LPtr, LSent);
    Dec(LRem, LSent);
  end;
  Result := True;
end;

function TAefosMCPSchannelTlsSession.Handshake(ASock: Aefos.Comp.MCP.Tls.TSocket;
  ATimeoutMs: Integer): Boolean;
var
  LTimeout: Cardinal;
  LDeadline: UInt64;
  LFlags: Cardinal;
  LFirstCall: Boolean;
  LInBufs: array[0..1] of TSecBuffer;
  LInDesc: TSecBufferDesc;
  LOutBuf: TSecBuffer;
  LOutDesc: TSecBufferDesc;
  LOutAttrs: Cardinal;
  LPCtxtIn: PCtxtHandle;
  LStatus: TSecurityStatus;
  LRecvd: Integer;
  LSendOk: Boolean;
  LExtraLen: Integer;
begin
  Result := False;
  FSock := ASock;
  if FSock = Aefos.Comp.MCP.Tls.TSocket(INVALID_SOCKET) then
    Exit;

  if ATimeoutMs > 0 then
  begin
    LTimeout := Cardinal(ATimeoutMs);
    setsockopt(FSock, SOL_SOCKET, SO_RCVTIMEO,
      PAnsiChar(@LTimeout), SizeOf(LTimeout));
    LDeadline := GetTickCount64 + UInt64(ATimeoutMs);
  end
  else
    LDeadline := High(UInt64);

  EnsureEncBufCapacity(MAX_HANDSHAKE_BYTES);
  FEncLen := 0;

  LRecvd := SockRecv(FSock, FEncBuf[0], MAX_HANDSHAKE_BYTES, 0);
  if LRecvd <= 0 then
    Exit;
  FEncLen := LRecvd;

  LFlags := ASC_REQ_SEQUENCE_DETECT or ASC_REQ_REPLAY_DETECT or
    ASC_REQ_CONFIDENTIALITY or ASC_REQ_EXTENDED_ERROR or
    ASC_REQ_ALLOCATE_MEMORY or ASC_REQ_STREAM;
  LFirstCall := True;

  repeat
    if (ATimeoutMs > 0) and (GetTickCount64 > LDeadline) then
      Exit;

    LInBufs[0].BufferType := SECBUFFER_TOKEN;
    LInBufs[0].cbBuffer := Cardinal(FEncLen);
    if FEncLen > 0 then
      LInBufs[0].pvBuffer := @FEncBuf[0]
    else
      LInBufs[0].pvBuffer := nil;

    LInBufs[1].BufferType := SECBUFFER_EMPTY;
    LInBufs[1].cbBuffer := 0;
    LInBufs[1].pvBuffer := nil;

    LInDesc.ulVersion := SECBUFFER_VERSION;
    LInDesc.cBuffers := 2;
    LInDesc.pBuffers := @LInBufs[0];

    LOutBuf.BufferType := SECBUFFER_TOKEN;
    LOutBuf.cbBuffer := 0;
    LOutBuf.pvBuffer := nil;

    LOutDesc.ulVersion := SECBUFFER_VERSION;
    LOutDesc.cBuffers := 1;
    LOutDesc.pBuffers := @LOutBuf;

    if LFirstCall then
      LPCtxtIn := nil
    else
      LPCtxtIn := @FCtxtHandle;

    LOutAttrs := 0;
    LStatus := AcceptSecurityContext(FCredHandlePtr, LPCtxtIn, @LInDesc, LFlags,
      SECURITY_NATIVE_DREP, @FCtxtHandle, @LOutDesc, @LOutAttrs, nil);

    if (LStatus = SEC_E_OK) or (LStatus = SEC_I_CONTINUE_NEEDED) then
    begin
      FCtxtValid := True;
      LFirstCall := False;
    end;

    if LOutBuf.pvBuffer <> nil then
    begin
      LSendOk := True;
      try
        if LOutBuf.cbBuffer > 0 then
          LSendOk := SendRaw(LOutBuf.pvBuffer, Integer(LOutBuf.cbBuffer));
      finally
        FreeContextBuffer(LOutBuf.pvBuffer);
      end;
      if not LSendOk then
        Exit;
    end;

    if LStatus = SEC_E_INCOMPLETE_MESSAGE then
    begin
      if FEncLen >= MAX_HANDSHAKE_BYTES then
        Exit;
      if (ATimeoutMs > 0) and (GetTickCount64 > LDeadline) then
        Exit;
      LRecvd := SockRecv(FSock, FEncBuf[FEncLen],
        MAX_HANDSHAKE_BYTES - FEncLen, 0);
      if LRecvd <= 0 then
        Exit;
      Inc(FEncLen, LRecvd);
      Continue;
    end;

    if (LStatus <> SEC_E_OK) and (LStatus <> SEC_I_CONTINUE_NEEDED) then
      Exit;

    if (LInBufs[1].BufferType = SECBUFFER_EXTRA) and (LInBufs[1].cbBuffer > 0) then
    begin
      LExtraLen := Integer(LInBufs[1].cbBuffer);
      if LExtraLen > FEncLen then
        Exit;
      Move(FEncBuf[FEncLen - LExtraLen], FEncBuf[0], LExtraLen);
      FEncLen := LExtraLen;
    end
    else
      FEncLen := 0;

    if LStatus = SEC_E_OK then
    begin
      if QueryContextAttributesW(@FCtxtHandle, SECPKG_ATTR_STREAM_SIZES,
        @FStreamSizes) <> SEC_E_OK then
        Exit;
      Result := True;
      Exit;
    end;

    if FEncLen = 0 then
    begin
      if (ATimeoutMs > 0) and (GetTickCount64 > LDeadline) then
        Exit;
      LRecvd := SockRecv(FSock, FEncBuf[0],
        MAX_HANDSHAKE_BYTES, 0);
      if LRecvd <= 0 then
        Exit;
      FEncLen := LRecvd;
    end;
  until False;
end;

function TAefosMCPSchannelTlsSession.Recv(var ABuffer; ACount: Integer): Integer;
var
  LCopy: Integer;
  LBufs: array[0..3] of TSecBuffer;
  LDesc: TSecBufferDesc;
  LStatus: TSecurityStatus;
  LIdx: Integer;
  LDataBuf: PSecBuffer;
  LExtraBuf: PSecBuffer;
  LDataLen: Integer;
  LRem: Integer;
  LExtraLen: Integer;
  LRecvd: Integer;
  LMaxRecord: Integer;
  LSrcPtr: PByte;
begin
  if ACount <= 0 then
    Exit(0);

  if FPlainLen > 0 then
  begin
    LCopy := ACount;
    if LCopy > FPlainLen then
      LCopy := FPlainLen;
    Move(FPlainBuf[FPlainOffset], ABuffer, LCopy);
    Inc(FPlainOffset, LCopy);
    Dec(FPlainLen, LCopy);
    if FPlainLen = 0 then
      FPlainOffset := 0;
    Exit(LCopy);
  end;

  if FClosed then
    Exit(0);
  if not FCtxtValid then
    Exit(-1);

  LMaxRecord := Integer(FStreamSizes.cbHeader) +
    Integer(FStreamSizes.cbMaximumMessage) + Integer(FStreamSizes.cbTrailer);
  if LMaxRecord < INITIAL_IO_BUF_SIZE then
    LMaxRecord := INITIAL_IO_BUF_SIZE;

  repeat
    if FEncLen > 0 then
    begin
      LBufs[0].BufferType := SECBUFFER_DATA;
      LBufs[0].cbBuffer := Cardinal(FEncLen);
      LBufs[0].pvBuffer := @FEncBuf[0];
      for LIdx := 1 to 3 do
      begin
        LBufs[LIdx].BufferType := SECBUFFER_EMPTY;
        LBufs[LIdx].cbBuffer := 0;
        LBufs[LIdx].pvBuffer := nil;
      end;

      LDesc.ulVersion := SECBUFFER_VERSION;
      LDesc.cBuffers := 4;
      LDesc.pBuffers := @LBufs[0];

      LStatus := DecryptMessage(@FCtxtHandle, @LDesc, 0, nil);
      if LStatus = SEC_E_OK then
      begin
        LDataBuf := nil;
        LExtraBuf := nil;
        for LIdx := 0 to 3 do
        begin
          if (LDataBuf = nil) and (LBufs[LIdx].BufferType = SECBUFFER_DATA) then
            LDataBuf := @LBufs[LIdx]
          else if (LExtraBuf = nil) and (LBufs[LIdx].BufferType = SECBUFFER_EXTRA) then
            LExtraBuf := @LBufs[LIdx];
        end;

        LCopy := -1;
        if Assigned(LDataBuf) and (LDataBuf^.cbBuffer > 0) then
        begin
          LDataLen := Integer(LDataBuf^.cbBuffer);
          LCopy := ACount;
          if LCopy > LDataLen then
            LCopy := LDataLen;
          Move(LDataBuf^.pvBuffer^, ABuffer, LCopy);
          LRem := LDataLen - LCopy;
          if LRem > 0 then
          begin
            if Length(FPlainBuf) < LRem then
              SetLength(FPlainBuf, LRem);
            LSrcPtr := PByte(LDataBuf^.pvBuffer);
            Inc(LSrcPtr, LCopy);
            Move(LSrcPtr^, FPlainBuf[0], LRem);
            FPlainOffset := 0;
            FPlainLen := LRem;
          end;
        end;
        if Assigned(LExtraBuf) and (LExtraBuf^.cbBuffer > 0) then
        begin
          LExtraLen := Integer(LExtraBuf^.cbBuffer);
          if LExtraLen > FEncLen then
            Exit(-1);
          Move(LExtraBuf^.pvBuffer^, FEncBuf[0], LExtraLen);
          FEncLen := LExtraLen;
        end
        else
          FEncLen := 0;

        if LCopy >= 0 then
          Exit(LCopy);

        if FEncLen > 0 then
          Continue;
      end
      else if LStatus = SEC_I_CONTEXT_EXPIRED then
      begin
        FClosed := True;
        FEncLen := 0;
        Exit(0);
      end
      else if LStatus = SEC_I_RENEGOTIATE then
      begin
        // Renegotiation is not supported.
        Exit(-1);
      end
      else if LStatus <> SEC_E_INCOMPLETE_MESSAGE then
      begin
        Exit(-1);
      end;
    end;

    EnsureEncBufCapacity(FEncLen + LMaxRecord);
    LRecvd := SockRecv(FSock, FEncBuf[FEncLen],
      Length(FEncBuf) - FEncLen, 0);
    if LRecvd < 0 then
      Exit(-1);
    if LRecvd = 0 then
    begin
      if FEncLen > 0 then
        Exit(-1)
      else
        Exit(0);
    end;
    Inc(FEncLen, LRecvd);
  until False;
end;

function TAefosMCPSchannelTlsSession.Send(const ABuffer; ACount: Integer): Integer;
var
  LMaxMsg: Integer;
  LSendBuf: TBytes;
  LOffset: Integer;
  LChunk: Integer;
  LBufs: array[0..3] of TSecBuffer;
  LDesc: TSecBufferDesc;
  LStatus: TSecurityStatus;
  LTotalOut: Integer;
  LSrcPtr: PByte;
begin
  if ACount <= 0 then
    Exit(0);
  if not FCtxtValid then
    Exit(-1);

  LMaxMsg := Integer(FStreamSizes.cbMaximumMessage);
  if LMaxMsg <= 0 then
    LMaxMsg := 16384;

  SetLength(LSendBuf, Integer(FStreamSizes.cbHeader) + LMaxMsg +
    Integer(FStreamSizes.cbTrailer));

  LOffset := 0;
  while LOffset < ACount do
  begin
    LChunk := ACount - LOffset;
    if LChunk > LMaxMsg then
      LChunk := LMaxMsg;

    LBufs[0].BufferType := SECBUFFER_STREAM_HEADER;
    LBufs[0].cbBuffer := FStreamSizes.cbHeader;
    LBufs[0].pvBuffer := @LSendBuf[0];

    LBufs[1].BufferType := SECBUFFER_DATA;
    LBufs[1].cbBuffer := Cardinal(LChunk);
    LBufs[1].pvBuffer := @LSendBuf[FStreamSizes.cbHeader];

    LBufs[2].BufferType := SECBUFFER_STREAM_TRAILER;
    LBufs[2].cbBuffer := FStreamSizes.cbTrailer;
    LBufs[2].pvBuffer := @LSendBuf[Integer(FStreamSizes.cbHeader) + LChunk];

    LBufs[3].BufferType := SECBUFFER_EMPTY;
    LBufs[3].cbBuffer := 0;
    LBufs[3].pvBuffer := nil;

    LSrcPtr := PByte(@ABuffer);
    Inc(LSrcPtr, LOffset);
    Move(LSrcPtr^, LBufs[1].pvBuffer^, LChunk);

    LDesc.ulVersion := SECBUFFER_VERSION;
    LDesc.cBuffers := 4;
    LDesc.pBuffers := @LBufs[0];

    LStatus := EncryptMessage(@FCtxtHandle, 0, @LDesc, 0);
    if LStatus <> SEC_E_OK then
      Exit(-1);

    LTotalOut := Integer(LBufs[0].cbBuffer) + Integer(LBufs[1].cbBuffer) +
      Integer(LBufs[2].cbBuffer);
    if not SendRaw(@LSendBuf[0], LTotalOut) then
      Exit(-1);

    Inc(LOffset, LChunk);
  end;
  Result := ACount;
end;

procedure TAefosMCPSchannelTlsSession.Shutdown;
var
  LShutType: Cardinal;
  LInBuf: TSecBuffer;
  LInDesc: TSecBufferDesc;
  LOutBuf: TSecBuffer;
  LOutDesc: TSecBufferDesc;
  LInEmpty: TSecBuffer;
  LInEmptyDesc: TSecBufferDesc;
  LOutAttrs: Cardinal;
  LFlags: Cardinal;
  LStatus: TSecurityStatus;
begin
  if (not FCtxtValid) or
     (FSock = Aefos.Comp.MCP.Tls.TSocket(INVALID_SOCKET)) or
     FShutdownSent then
    Exit;
  FShutdownSent := True;
  try
    LShutType := SCHANNEL_SHUTDOWN;
    LInBuf.BufferType := SECBUFFER_TOKEN;
    LInBuf.cbBuffer := SizeOf(LShutType);
    LInBuf.pvBuffer := @LShutType;
    LInDesc.ulVersion := SECBUFFER_VERSION;
    LInDesc.cBuffers := 1;
    LInDesc.pBuffers := @LInBuf;

    LStatus := ApplyControlToken(@FCtxtHandle, @LInDesc);
    if LStatus <> SEC_E_OK then
      Exit;

    LInEmpty.BufferType := SECBUFFER_EMPTY;
    LInEmpty.cbBuffer := 0;
    LInEmpty.pvBuffer := nil;
    LInEmptyDesc.ulVersion := SECBUFFER_VERSION;
    LInEmptyDesc.cBuffers := 1;
    LInEmptyDesc.pBuffers := @LInEmpty;

    LOutBuf.BufferType := SECBUFFER_TOKEN;
    LOutBuf.cbBuffer := 0;
    LOutBuf.pvBuffer := nil;
    LOutDesc.ulVersion := SECBUFFER_VERSION;
    LOutDesc.cBuffers := 1;
    LOutDesc.pBuffers := @LOutBuf;

    LFlags := ASC_REQ_SEQUENCE_DETECT or ASC_REQ_REPLAY_DETECT or
      ASC_REQ_CONFIDENTIALITY or ASC_REQ_EXTENDED_ERROR or
      ASC_REQ_ALLOCATE_MEMORY or ASC_REQ_STREAM;
    LOutAttrs := 0;
    LStatus := AcceptSecurityContext(FCredHandlePtr, @FCtxtHandle,
      @LInEmptyDesc, LFlags, SECURITY_NATIVE_DREP, @FCtxtHandle,
      @LOutDesc, @LOutAttrs, nil);

    if LOutBuf.pvBuffer <> nil then
    begin
      try
        if ((LStatus = SEC_E_OK) or (LStatus = SEC_I_CONTEXT_EXPIRED)) and
           (LOutBuf.cbBuffer > 0) then
          SendRaw(LOutBuf.pvBuffer, Integer(LOutBuf.cbBuffer));
      finally
        FreeContextBuffer(LOutBuf.pvBuffer);
      end;
    end;
  except
    // Best effort: never raise on shutdown.
  end;
end;

{ TAefosMCPSchannelTlsProvider }

constructor TAefosMCPSchannelTlsProvider.CreateFromPfx(const AFileName,
  APassword: string);
var
  LStream: TFileStream;
  LBytes: TBytes;
  LBlob: TCryptDataBlob;
  LCert: Pointer;
  LFoundCert: Pointer;
  LWinErr: DWORD;
  LEphemKey: NativeUInt;
  LCallerFreeEphem: BOOL;
  LPropSize: DWORD;
  LDummyKeySpec: DWORD;
  LSecretW: WideString;
  LKeyBlob: TBytes;
  LNewKeyName: string;
  LKeyNameW: WideString;
  LProvNameW: WideString;
  LBlobTypeW: WideString;
  LProvHandle: NativeUInt;
  LNewKeyHandle: NativeUInt;
  LImportBufs: array[0..1] of TNCryptBuffer;
  LParamDesc: TNCryptBufferDesc;
  LStatus: TSecurityStatus;
  LProvInfo: TCryptKeyProvInfo;
begin
  inherited Create;
  FCertStore := nil;
  FCertContext := nil;
  FillChar(FCredHandle, SizeOf(FCredHandle), 0);
  FCredValid := False;
  FOwnedKeyName := '';

  if Trim(AFileName) = '' then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
      'TLS certificate file path is empty');
  if not FileExists(AFileName) then
    raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
      'TLS certificate file not found: "%s"', [AFileName]);

  LStream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
  try
    if LStream.Size = 0 then
      raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
        'TLS certificate file is empty: "%s"', [AFileName]);
    SetLength(LBytes, Integer(LStream.Size));
    LStream.ReadBuffer(LBytes[0], Length(LBytes));
  finally
    LStream.Free;
  end;

  LBlob.cbData := DWORD(Length(LBytes));
  LBlob.pbData := @LBytes[0];
  FCertStore := PFXImportCertStore(@LBlob, PWideChar(APassword),
    AEFOS_PKCS12_IMPORT_FLAGS);
  if FCertStore = nil then
  begin
    LWinErr := GetLastError;
    raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
      'Failed to import PFX certificate "%s" (Win32 error 0x%.8x)',
      [AFileName, LWinErr]);
  end;

  LFoundCert := nil;
  LCert := CertEnumCertificatesInStore(FCertStore, nil);
  while LCert <> nil do
  begin
    if HasPrivateKey(LCert) then
    begin
      LFoundCert := LCert;
      Break;
    end;
    LCert := CertEnumCertificatesInStore(FCertStore, LCert);
  end;

  if LFoundCert = nil then
    raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
      'No certificate with a private key found in PFX "%s"', [AFileName]);

  FCertContext := LFoundCert;

  LEphemKey := 0;
  LCallerFreeEphem := False;
  LPropSize := SizeOf(LEphemKey);
  if not CertGetCertificateContextProperty(FCertContext,
    CERT_NCRYPT_KEY_HANDLE_PROP_ID, @LEphemKey, LPropSize) then
  begin
    LEphemKey := 0;
    LDummyKeySpec := 0;
    if not CryptAcquireCertificatePrivateKey(FCertContext,
      CRYPT_ACQUIRE_ONLY_NCRYPT_KEY_FLAG, nil, LEphemKey, LDummyKeySpec,
      LCallerFreeEphem) then
    begin
      LWinErr := GetLastError;
      raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
        'Failed to acquire ephemeral CNG key from PFX "%s" (Win32 error 0x%.8x)',
        [AFileName, LWinErr]);
    end;
  end;

  SetLength(LKeyBlob, 0);
  LSecretW := GenerateOneTimeSecret;
  try
    try
      ExportEncryptedPkcs8Key(LEphemKey, LSecretW, LKeyBlob);
    finally
      if LCallerFreeEphem and (LEphemKey <> 0) then
        NCryptFreeObject(LEphemKey);
    end;

    LNewKeyName := GenerateOwnedKeyName;
    LKeyNameW := WideString(LNewKeyName);
    LProvNameW := WideString(MS_KEY_STORAGE_PROVIDER);
    LBlobTypeW := WideString(NCRYPT_PKCS8_PRIVATE_KEY_BLOB);

    LProvHandle := 0;
    LStatus := NCryptOpenStorageProvider(LProvHandle, PWideChar(LProvNameW), 0);
    if LStatus <> SEC_E_OK then
      raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
        'NCryptOpenStorageProvider failed (SECURITY_STATUS 0x%.8x)',
        [Cardinal(LStatus)]);
    try
      LImportBufs[0].cbBuffer := ULONG((Length(LSecretW) + 1) * SizeOf(WideChar));
      LImportBufs[0].BufferType := NCRYPTBUFFER_PKCS_SECRET;
      LImportBufs[0].pvBuffer := PWideChar(LSecretW);

      LImportBufs[1].cbBuffer := ULONG((Length(LKeyNameW) + 1) * SizeOf(WideChar));
      LImportBufs[1].BufferType := NCRYPTBUFFER_PKCS_KEY_NAME;
      LImportBufs[1].pvBuffer := PWideChar(LKeyNameW);

      LParamDesc.ulVersion := NCRYPTBUFFER_VERSION;
      LParamDesc.cBuffers := 2;
      LParamDesc.pBuffers := @LImportBufs[0];

      LNewKeyHandle := 0;
      LStatus := NCryptImportKey(LProvHandle, 0, PWideChar(LBlobTypeW),
        @LParamDesc, LNewKeyHandle, @LKeyBlob[0], DWORD(Length(LKeyBlob)),
        NCRYPT_DO_NOT_FINALIZE_FLAG);
      if LStatus <> SEC_E_OK then
        raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
          'NCryptImportKey failed (SECURITY_STATUS 0x%.8x)',
          [Cardinal(LStatus)]);
      FOwnedKeyName := LNewKeyName;
      try
        LStatus := NCryptFinalizeKey(LNewKeyHandle, 0);
        if LStatus <> SEC_E_OK then
          raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
            'NCryptFinalizeKey failed (SECURITY_STATUS 0x%.8x)',
            [Cardinal(LStatus)]);
      finally
        NCryptFreeObject(LNewKeyHandle);
      end;
    finally
      NCryptFreeObject(LProvHandle);
    end;
  finally
    if Length(LKeyBlob) > 0 then
      FillChar(LKeyBlob[0], Length(LKeyBlob), 0);
    SetLength(LKeyBlob, 0);
    if Length(LSecretW) > 0 then
      FillChar(LSecretW[1], Length(LSecretW) * SizeOf(WideChar), 0);
    LSecretW := '';
  end;

  FillChar(LProvInfo, SizeOf(LProvInfo), 0);
  LProvInfo.pwszContainerName := PWideChar(LKeyNameW);
  LProvInfo.pwszProvName := PWideChar(LProvNameW);
  LProvInfo.dwProvType := 0;
  LProvInfo.dwFlags := 0;
  LProvInfo.cProvParam := 0;
  LProvInfo.rgProvParam := nil;
  LProvInfo.dwKeySpec := 0;
  if not CertSetCertificateContextProperty(FCertContext,
    CERT_KEY_PROV_INFO_PROP_ID, 0, @LProvInfo) then
  begin
    LWinErr := GetLastError;
    raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
      'CertSetCertificateContextProperty failed (Win32 error 0x%.8x)',
      [LWinErr]);
  end;

  AcquireCredentials(FCertContext);
end;

constructor TAefosMCPSchannelTlsProvider.CreateFromStore(
  const AThumbprintHex: string; AStoreLocation: TAefosMCPTlsStoreLocation;
  const AStoreName: string);
var
  LHashBytes: TBytes;
  LStoreName: string;
  LFlags: DWORD;
  LBlob: TCryptDataBlob;
  LWinErr: DWORD;
begin
  inherited Create;
  FCertStore := nil;
  FCertContext := nil;
  FillChar(FCredHandle, SizeOf(FCredHandle), 0);
  FCredValid := False;
  FOwnedKeyName := '';

  if not TryParseSha1Thumbprint(AThumbprintHex, LHashBytes) then
    raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
      'Invalid SHA-1 certificate thumbprint: "%s"', [AThumbprintHex]);

  LStoreName := Trim(AStoreName);
  if LStoreName = '' then
    LStoreName := 'MY';

  LFlags := CERT_STORE_READONLY_FLAG or CERT_STORE_OPEN_EXISTING_FLAG;
  if AStoreLocation = tslLocalMachine then
    LFlags := LFlags or CERT_SYSTEM_STORE_LOCAL_MACHINE
  else
    LFlags := LFlags or CERT_SYSTEM_STORE_CURRENT_USER;

  FCertStore := CertOpenStore(CERT_STORE_PROV_SYSTEM_W, 0, 0, LFlags,
    PWideChar(LStoreName));
  if FCertStore = nil then
  begin
    LWinErr := GetLastError;
    raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
      'Failed to open Windows certificate store "%s" (Win32 error 0x%.8x)',
      [LStoreName, LWinErr]);
  end;

  LBlob.cbData := DWORD(Length(LHashBytes));
  LBlob.pbData := @LHashBytes[0];
  FCertContext := CertFindCertificateInStore(FCertStore,
    X509_ASN_ENCODING or PKCS_7_ASN_ENCODING, 0, CERT_FIND_SHA1_HASH,
    @LBlob, nil);
  if FCertContext = nil then
    raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
      'Certificate with thumbprint "%s" not found in store "%s"',
      [AThumbprintHex, LStoreName]);

  if not HasPrivateKey(FCertContext) then
    raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
      'Certificate "%s" in store "%s" does not have an accessible private key',
      [AThumbprintHex, LStoreName]);

  AcquireCredentials(FCertContext);
end;

procedure TAefosMCPSchannelTlsProvider.AcquireCredentials(ACertContext: Pointer);
var
  LSchannelCred: TSchannelCred;
  LStatus: TSecurityStatus;
begin
  // TLS 1.2 only; TLS 1.3 requires the newer SCH_CREDENTIALS structure (future).
  FillChar(LSchannelCred, SizeOf(LSchannelCred), 0);
  LSchannelCred.dwVersion := SCHANNEL_CRED_VERSION;
  LSchannelCred.cCreds := 1;
  LSchannelCred.paCred := @ACertContext;
  LSchannelCred.grbitEnabledProtocols := SP_PROT_TLS1_2_SERVER;
  LSchannelCred.dwFlags := SCH_USE_STRONG_CRYPTO;

  LStatus := AcquireCredentialsHandleW(nil, PWideChar(UNISP_NAME_W),
    SECPKG_CRED_INBOUND, nil, @LSchannelCred, nil, nil, @FCredHandle, nil);
  if LStatus <> SEC_E_OK then
    raise EAefosMCPError.CreateFmt(AEFOS_MCP_ERR_INVALID_PARAMS,
      'AcquireCredentialsHandleW failed (SECURITY_STATUS 0x%.8x)',
      [Cardinal(LStatus)]);
  FCredValid := True;
end;

destructor TAefosMCPSchannelTlsProvider.Destroy;
begin
  if FCredValid then
  begin
    FreeCredentialsHandle(@FCredHandle);
    FCredValid := False;
  end;
  if FOwnedKeyName <> '' then
  begin
    DeleteOwnedNcryptKey(FOwnedKeyName);
    FOwnedKeyName := '';
  end;
  if FCertContext <> nil then
  begin
    CertFreeCertificateContext(FCertContext);
    FCertContext := nil;
  end;
  if FCertStore <> nil then
  begin
    CertCloseStore(FCertStore, 0);
    FCertStore := nil;
  end;
  inherited Destroy;
end;

function TAefosMCPSchannelTlsProvider.CreateSession: IAefosMCPTlsSession;
begin
  Result := TAefosMCPSchannelTlsSession.Create(Self, @FCredHandle);
end;

function TAefosMCPSchannelTlsProvider.ProtocolName: string;
begin
  Result := 'schannel';
end;

end.
