unit Aefos.Comp.MCP.Tls;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

type
  TSocket = NativeUInt;

  TAefosMCPTlsStoreLocation = (
    tslCurrentUser,
    tslLocalMachine
  );

  IAefosMCPTlsSession = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4019}']
    function Handshake(ASock: TSocket; ATimeoutMs: Integer): Boolean;
    function Recv(var ABuffer; ACount: Integer): Integer;
    function Send(const ABuffer; ACount: Integer): Integer;
    procedure Shutdown;
  end;

  IAefosMCPTlsProvider = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F401A}']
    function CreateSession: IAefosMCPTlsSession;
    function ProtocolName: string;
  end;

implementation

end.
