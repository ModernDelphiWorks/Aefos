unit Janus.Types.Nullable;

{
  COMPILE-ONLY STUB for the DB-tools test suite (feat/ota-db-tools).
  A minimal Nullable<T> record so the generated `property X: Nullable<Double>`
  declarations compile. Not the real Janus.Types.Nullable.
}

interface

type
  Nullable<T> = record
  private
    FValue: T;
    FHasValue: Boolean;
  public
    class operator Implicit(const AValue: T): Nullable<T>;
    class operator Implicit(const AValue: Nullable<T>): T;
    property HasValue: Boolean read FHasValue;
    property Value: T read FValue;
  end;

implementation

class operator Nullable<T>.Implicit(const AValue: T): Nullable<T>;
begin
  Result.FValue := AValue;
  Result.FHasValue := True;
end;

class operator Nullable<T>.Implicit(const AValue: Nullable<T>): T;
begin
  Result := AValue.FValue;
end;

end.
