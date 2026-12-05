unit MetaDbDiff.Mapping.Register;

{
  COMPILE-ONLY STUB for the DB-tools test suite (feat/ota-db-tools).
  Mirrors the real TRegisterClass.RegisterEntity so the generated unit's
  mandatory `initialization TRegisterClass.RegisterEntity(TX);` compiles.
}

interface

type
  TRegisterClass = class
  public
    class procedure RegisterEntity(AClass: TClass); static;
  end;

implementation

class procedure TRegisterClass.RegisterEntity(AClass: TClass);
begin
end;

end.
