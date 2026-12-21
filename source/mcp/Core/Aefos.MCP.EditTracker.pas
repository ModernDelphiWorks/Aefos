unit Aefos.MCP.EditTracker;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

{
  Session-scoped read-before-edit hash tracker (ESP-002, Epic 3/5 Demand 2/5).

  Optimistic-concurrency support for the EditUnit write tool (ADR-060):
    - ReadUnit records the SHA-256 of every unit body it returns.
    - EditUnit re-reads the live content, re-hashes it, and refuses the
      edit when the unit was never read or the hash no longer matches.

  The tracker is a thread-safe map of normalized unit path -> SHA-256 hex.
  It carries no OTA / VCL dependency and compiles standalone.

  Lifetime (ADR-056): one tracker per TMCPServer instance; created with the
  server and discarded when it stops. No state survives across runs.
}

interface

type
  // Read-before-edit hash tracker. 'Record' is escaped (&Record) because
  // 'record' is a reserved word.
  IMCPEditTracker = interface
    ['{4E9C1A37-2D58-4B6F-9C81-7A0E3F2D5B14}']
    procedure &Record(const AUnitPath, AContent: string);
    function TryGetHash(const AUnitPath: string; out AHash: string): Boolean;
    function WasRead(const AUnitPath: string): Boolean;
    function WasPriorHash(const AUnitPath, AHash: string): Boolean;
    procedure Forget(const AUnitPath: string);
  end;

  TMCPEditTracker = class(TInterfacedObject, IMCPEditTracker)
  private
    FLock: TObject;
    FHashes: TObject; // TDictionary<string, string>; opaque to keep uses lean
    FPriorHashes: TObject; // TObjectDictionary<string, TStringList>
    function _NormalizePath(const AUnitPath: string): string;
  public
    constructor Create;
    destructor Destroy; override;
    // IMCPEditTracker
    procedure &Record(const AUnitPath, AContent: string);
    function TryGetHash(const AUnitPath: string; out AHash: string): Boolean;
    function WasRead(const AUnitPath: string): Boolean;
    function WasPriorHash(const AUnitPath, AHash: string): Boolean;
    procedure Forget(const AUnitPath: string);
    // SHA-256 of the UTF-8 bytes of AContent, rendered lowercase hex.
    class function HashContent(const AContent: string): string;
  end;

implementation

uses
  SysUtils,
  Classes,
  Aefos.Compat.Sha256,
  SyncObjs,
  Generics.Collections;

type
  THashMap = TDictionary<string, string>;
  TPriorHashMap = TObjectDictionary<string, TStringList>;

{ TMCPEditTracker }

constructor TMCPEditTracker.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FHashes := THashMap.Create;
  FPriorHashes := TPriorHashMap.Create([doOwnsValues]);
end;

destructor TMCPEditTracker.Destroy;
begin
  FPriorHashes.Free;
  FHashes.Free;
  FLock.Free;
  inherited;
end;

class function TMCPEditTracker.HashContent(const AContent: string): string;
begin
  // SHA-256 of the UTF-8 bytes, lowercase hex (via the cross-compiler shim).
  Result := TAefosSha256.HexDigest(AContent);
end;

function TMCPEditTracker._NormalizePath(const AUnitPath: string): string;
begin
  // ReadUnit writes this key and EditUnit reads it back, and the two calls
  // carry whatever path string the AGENT chose to send -- which is not the
  // same string twice. Folding case alone was not enough: it left every
  // difference of FORM keying a different unit, so a ReadUnit with
  // 'C:/Proj/Unit1.pas' followed by an EditUnit with 'C:\Proj\Unit1.pas' was
  // refused with -32002 "unit not read this session", and the advice in that
  // message could not help -- re-reading sent the same two forms again, and
  // the agent looped. Forward slashes are what an agent writes by habit in
  // JSON, so the common case was the broken one.
  Result := Trim(AUnitPath);
  if Result = '' then
    Exit;
{$IFDEF MSWINDOWS}
  // Only on Windows: '/' is a separator there and the shell accepts it, while
  // on POSIX a backslash is a legal character IN a file name and rewriting it
  // would corrupt the key.
  Result := StringReplace(Result, '/', PathDelim, [rfReplaceAll]);
{$ENDIF}
  // Collapses '.' and '..' segments and duplicate separators, and anchors a
  // relative path to the process directory so at least it keys consistently.
  // Wrapped because ExpandFileName can raise on a malformed path, and a
  // tracker that throws turns a bad argument into a -32603 internal error.
  try
    Result := ExpandFileName(Result);
  except
    // Keep the trimmed/slash-folded form: worse than canonical, better than
    // failing the call.
  end;
  // Last, because the steps above are case-preserving: Windows paths are
  // case-insensitive, so fold once at the end (BR-3).
  Result := LowerCase(Result);
end;

procedure TMCPEditTracker.&Record(const AUnitPath, AContent: string);
var
  LHash, LKey, LOldHash: string;
  LPriors: TStringList;
begin
  LHash := HashContent(AContent);  // hash outside the lock
  LKey := _NormalizePath(AUnitPath);
  TCriticalSection(FLock).Enter;
  try
    if THashMap(FHashes).TryGetValue(LKey, LOldHash) and (LOldHash <> LHash) then
    begin
      if not TPriorHashMap(FPriorHashes).TryGetValue(LKey, LPriors) then
      begin
        LPriors := TStringList.Create;
        TPriorHashMap(FPriorHashes).Add(LKey, LPriors);
      end;
      if LPriors.IndexOf(LOldHash) < 0 then
        LPriors.Add(LOldHash);
    end;
    THashMap(FHashes).AddOrSetValue(LKey, LHash);
  finally
    TCriticalSection(FLock).Leave;
  end;
end;

function TMCPEditTracker.TryGetHash(const AUnitPath: string;
  out AHash: string): Boolean;
begin
  TCriticalSection(FLock).Enter;
  try
    Result := THashMap(FHashes).TryGetValue(_NormalizePath(AUnitPath), AHash);
  finally
    TCriticalSection(FLock).Leave;
  end;
end;

function TMCPEditTracker.WasRead(const AUnitPath: string): Boolean;
begin
  TCriticalSection(FLock).Enter;
  try
    Result := THashMap(FHashes).ContainsKey(_NormalizePath(AUnitPath));
  finally
    TCriticalSection(FLock).Leave;
  end;
end;

function TMCPEditTracker.WasPriorHash(const AUnitPath,
  AHash: string): Boolean;
var
  LPriors: TStringList;
begin
  Result := False;
  if AHash = '' then
    Exit;
  TCriticalSection(FLock).Enter;
  try
    if TPriorHashMap(FPriorHashes).TryGetValue(_NormalizePath(AUnitPath), LPriors) then
      Result := LPriors.IndexOf(AHash) >= 0;
  finally
    TCriticalSection(FLock).Leave;
  end;
end;

procedure TMCPEditTracker.Forget(const AUnitPath: string);
var
  LKey: string;
begin
  LKey := _NormalizePath(AUnitPath);
  TCriticalSection(FLock).Enter;
  try
    THashMap(FHashes).Remove(LKey);
    TPriorHashMap(FPriorHashes).Remove(LKey);
  finally
    TCriticalSection(FLock).Leave;
  end;
end;

end.
