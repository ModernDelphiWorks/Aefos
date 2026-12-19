{
  Windows-only ISAPI chunked request body reader for Aefos.Comp.MCP.WebBroker.

  This unit is intentionally kept separate and is NOT included in any .dpk
  package. Because no Delphi runtime package owns Web.Win.IsapiHTTP, compiling
  it into a package causes W1033 ("implicitly imported") and prevents the IDE
  from loading two packages that import the same unit.

  Add Aefos.Comp.MCP.WebBroker.Isapi to the uses clause of your ISAPI project
  (.dpr) so that its initialization registers the IIS chunked body reader.
}
unit Aefos.Comp.MCP.WebBroker.Isapi;

interface

implementation

uses
  System.SysUtils,
{$IFDEF MSWINDOWS}
  Winapi.Isapi2,
  Web.Win.IsapiHTTP,
{$ENDIF}
  Web.HTTPApp,
  Aefos.Comp.MCP.Http.Dispatch,
  Aefos.Comp.MCP.WebBroker;

{$IFDEF MSWINDOWS}
const
  CHUNK_READ_BUFFER_SIZE = 16384;

function ReadIsapiChunkedBody(const ARequest: TWebRequest;
  out ABody: TBytes; out AErrorStatus: Integer): Boolean;
var
  LEcb: PEXTENSION_CONTROL_BLOCK;
  LBuf: TBytes;
  LTotal: Integer;
  LCapacity: Integer;
  LReadBuf: array[0..CHUNK_READ_BUFFER_SIZE - 1] of Byte;
  LRead: Integer;
begin
  SetLength(ABody, 0);
  AErrorStatus := 0;
  Result := False;

  if not (ARequest is TISAPIRequest) then
    Exit;

  Result := True;
  LEcb := TISAPIRequest(ARequest).ECB;
  if LEcb = nil then
  begin
    AErrorStatus := 400;
    Exit;
  end;
  if Cardinal(LEcb.cbAvailable) > Cardinal(AEFOS_MCP_HTTP_MAX_BODY_BYTES) then
  begin
    AErrorStatus := 413;
    Exit;
  end;

  // IIS removes chunk framing and places initial bytes in ECB.lpbData.
  // Never touch RawContent/Content/ReadTotalContent when cbTotalBytes = $FFFFFFFF.
  LTotal := Integer(LEcb.cbAvailable);
  LCapacity := LTotal;
  if LTotal > 0 then
  begin
    if LEcb.lpbData = nil then
    begin
      AErrorStatus := 400;
      Exit;
    end;
    SetLength(LBuf, LCapacity);
    System.Move(PByte(LEcb.lpbData)^, LBuf[0], LTotal);
  end
  else
    SetLength(LBuf, 0);

  while True do
  begin
    LRead := ARequest.ReadClient(LReadBuf[0], SizeOf(LReadBuf));
    if LRead < 0 then
    begin
      SetLength(ABody, 0);
      AErrorStatus := 400;
      Exit;
    end;
    if LRead = 0 then
      Break;
    if LRead > AEFOS_MCP_HTTP_MAX_BODY_BYTES - LTotal then
    begin
      SetLength(ABody, 0);
      AErrorStatus := 413;
      Exit;
    end;
    if LTotal + LRead > LCapacity then
    begin
      if LCapacity = 0 then
        LCapacity := CHUNK_READ_BUFFER_SIZE
      else
        LCapacity := LCapacity * 2;
      while LCapacity < LTotal + LRead do
        LCapacity := LCapacity * 2;
      if LCapacity > AEFOS_MCP_HTTP_MAX_BODY_BYTES then
        LCapacity := AEFOS_MCP_HTTP_MAX_BODY_BYTES;
      SetLength(LBuf, LCapacity);
    end;
    System.Move(LReadBuf[0], LBuf[LTotal], LRead);
    Inc(LTotal, LRead);
  end;

  SetLength(LBuf, LTotal);
  ABody := LBuf;
end;
{$ENDIF}

initialization
{$IFDEF MSWINDOWS}
  AefosMCPRegisterWebChunkedBodyReader(ReadIsapiChunkedBody);
{$ENDIF}

finalization
{$IFDEF MSWINDOWS}
  AefosMCPRegisterWebChunkedBodyReader(nil);
{$ENDIF}

end.
