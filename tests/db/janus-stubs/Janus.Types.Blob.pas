unit Janus.Types.Blob;

{
  COMPILE-ONLY STUB for the DB-tools test suite (feat/ota-db-tools).
  A minimal TBlob so a generated entity with a memo/blob column compiles.
  Not the real Janus.Types.Blob.
}

interface

uses
  System.SysUtils;

type
  TBlob = record
  public
    Data: TBytes;
  end;

implementation

end.
