unit MetaDbDiff.Mapping.Attributes;

{
  COMPILE-ONLY STUB for the DB-tools test suite (feat/ota-db-tools).

  NOT the real MetaDbDiff attributes — a stand-in so dcc32 can compile the
  generated entity and prove it is valid Delphi. The attribute class names carry
  NO 'Attribute' suffix (so `[Table(...)]` binds to `Table`), exactly like the
  real MetaDbDiff.Mapping.Attributes, and the constructor signatures mirror the
  overloads the generator actually emits — so if the generator emitted a wrong
  arity, THIS compile would fail too. That makes the compile a real check of the
  decoration, not just of the identifiers.
}

interface

uses
  Data.DB,
  MetaDbDiff.Types.Mapping;

type
  Entity = class(TCustomAttribute)
  public
    constructor Create;
  end;

  Table = class(TCustomAttribute)
  public
    constructor Create(const AName, ADescription: string);
  end;

  Column = class(TCustomAttribute)
  public
    constructor Create(const AColumnName: string; AFieldType: TFieldType;
      const ADescription: string = ''); overload;
    constructor Create(const AColumnName: string; AFieldType: TFieldType;
      ASize: Integer; const ADescription: string = ''); overload;
    constructor Create(const AColumnName: string; AFieldType: TFieldType;
      APrecision, AScale: Integer; const ADescription: string = ''); overload;
  end;

  PrimaryKey = class(TCustomAttribute)
  public
    constructor Create(const AColumns: string; AAutoIncType: TAutoIncType;
      ASortingOrder: TSortingOrder; AUnique: Boolean;
      const ADescription: string);
  end;

  ForeignKey = class(TCustomAttribute)
  public
    constructor Create(const AName, AFromColumns, ATableNameRef,
      AToColumns: string);
  end;

  Association = class(TCustomAttribute)
  public
    constructor Create(AMultiplicity: TMultiplicity; const AColumnsName,
      ATableNameRef, AColumnsNameRef: string);
  end;

  Restrictions = class(TCustomAttribute)
  public
    constructor Create(ARestrictions: TRestrictions);
  end;

implementation

constructor Entity.Create;
begin
  inherited Create;
end;

constructor Table.Create(const AName, ADescription: string);
begin
  inherited Create;
end;

constructor Column.Create(const AColumnName: string; AFieldType: TFieldType;
  const ADescription: string);
begin
  inherited Create;
end;

constructor Column.Create(const AColumnName: string; AFieldType: TFieldType;
  ASize: Integer; const ADescription: string);
begin
  inherited Create;
end;

constructor Column.Create(const AColumnName: string; AFieldType: TFieldType;
  APrecision, AScale: Integer; const ADescription: string);
begin
  inherited Create;
end;

constructor PrimaryKey.Create(const AColumns: string;
  AAutoIncType: TAutoIncType; ASortingOrder: TSortingOrder; AUnique: Boolean;
  const ADescription: string);
begin
  inherited Create;
end;

constructor ForeignKey.Create(const AName, AFromColumns, ATableNameRef,
  AToColumns: string);
begin
  inherited Create;
end;

constructor Association.Create(AMultiplicity: TMultiplicity; const AColumnsName,
  ATableNameRef, AColumnsNameRef: string);
begin
  inherited Create;
end;

constructor Restrictions.Create(ARestrictions: TRestrictions);
begin
  inherited Create;
end;

end.
