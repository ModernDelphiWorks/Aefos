unit Aefos.Db.Schema;

{
  Live schema introspection via TFDMetaInfoQuery (feat/ota-db-tools).

  Portable across every FireDAC driver — nothing here is SQLite-specific; the
  same calls answer for Firebird / PostgreSQL / Oracle / SQL Server.

  THREE RULES, each learned by the tests\db\Aefos.Db.MetaProbe.dpr probe FAILING
  first. Break one and you get a silent, plausible-looking wrong answer:

    1. The name column is KIND-SPECIFIC:
         mkTables -> TABLE_NAME     mkTableFields -> COLUMN_NAME
         mkIndexes -> INDEX_NAME    mkForeignKeys -> FKEY_NAME
       Grabbing "the first *_NAME field" yields CATALOG_NAME and cheerfully
       reports the catalog as the name of every single row.

    2. The FIELD-level kinds (mkPrimaryKeyFields / mkForeignKeyFields /
       mkIndexFields) address the table through BaseObjectName, NOT ObjectName.
       Passing the table in ObjectName raises "[table name] value must be
       specified".

    3. FK columns need TWO steps: list the FKs (mkForeignKeys, ObjectName=table),
       THEN ask each FK for its columns (BaseObjectName=table AND ObjectName=the
       FK's name). There is no single query that returns both.

  Nullability/identity come from COLUMN_ATTRIBUTES, which is a TFDDataAttributes
  set flattened to an integer. We test bit (1 shl Ord(caAllowNull)) rather than a
  hardcoded 2, so that a future reordering of the enum cannot silently invert the
  meaning of "nullable" — the worst kind of bug for a generated entity.
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.StrUtils,
  Data.DB,
  FireDAC.Stan.Intf,
  FireDAC.Stan.Option,
  FireDAC.Phys.Intf,
  FireDAC.Comp.Client,
  FireDAC.Comp.DataSet,
  Aefos.Db.Types;

// Reads the schema of AConnection. ATableFilter = nil/empty -> every table.
// Filter entries are matched case-insensitively against the table name; an entry
// ending in '*' is treated as a prefix match.
function DbReadSchema(const AConnection: TFDConnection;
  const ATableFilter: TArray<string>): TDbSchema;

function DbListTableNames(const AConnection: TFDConnection): TArray<string>;

// Reads one table. Raises if the table does not exist.
function DbReadTable(const AConnection: TFDConnection;
  const ATableName: string): TDbTable;

function DbNormalizeDataType(const AFDType: Integer): string;

implementation

function DbNormalizeDataType(const AFDType: Integer): string;
var
  LType: TFDDataType;
begin
  LType := TFDDataType(AFDType);
  case LType of
    dtBoolean:
      Result := DB_T_BOOLEAN;
    dtSByte, dtInt16, dtUInt16:
      Result := DB_T_INT16;
    dtByte:
      Result := DB_T_BYTE;
    dtInt32, dtUInt32:
      Result := DB_T_INT32;
    dtInt64, dtUInt64:
      Result := DB_T_INT64;
    dtSingle:
      Result := DB_T_SINGLE;
    dtDouble, dtExtended:
      Result := DB_T_DOUBLE;
    dtCurrency:
      Result := DB_T_CURRENCY;
    dtBCD, dtFmtBCD:
      Result := DB_T_BCD;
    dtDate:
      Result := DB_T_DATE;
    dtTime:
      Result := DB_T_TIME;
    dtDateTime, dtDateTimeStamp, dtDateTimeStampOff:
      Result := DB_T_DATETIME;
    dtAnsiString:
      Result := DB_T_STRING;
    dtWideString:
      Result := DB_T_WSTRING;
    dtByteString:
      Result := DB_T_BYTES;
    dtBlob, dtHBlob, dtHBFile:
      Result := DB_T_BLOB;
    dtMemo, dtWideMemo, dtHMemo, dtWideHMemo, dtXML:
      Result := DB_T_MEMO;
    dtGUID:
      Result := DB_T_GUID;
  else
    Result := DB_T_UNKNOWN;
  end;
end;

// Bit test against the flattened TFDDataAttributes set (see unit header).
function _HasAttr(const AAttrs: Integer; const AAttr: TFDDataAttribute): Boolean;
begin
  Result := (AAttrs and (1 shl Ord(AAttr))) <> 0;
end;

function _NewMetaQuery(const AConnection: TFDConnection;
  const AKind: TFDPhysMetaInfoKind; const ATable, AObject: string): TFDMetaInfoQuery;
begin
  Result := TFDMetaInfoQuery.Create(nil);
  try
    Result.Connection := AConnection;
    Result.MetaInfoKind := AKind;
    if ATable <> '' then
    begin
      // RULE 2: the field-level kinds address the table via BaseObjectName.
      if AKind in [mkPrimaryKeyFields, mkForeignKeyFields, mkIndexFields] then
        Result.BaseObjectName := ATable
      else
        Result.ObjectName := ATable;
    end;
    // RULE 3: the second key — which constraint/index we are asking about.
    if AObject <> '' then
      Result.ObjectName := AObject;
    Result.Open;
  except
    Result.Free;
    raise;
  end;
end;

function _Str(const AQuery: TFDMetaInfoQuery; const AField: string): string;
var
  LField: TField;
begin
  Result := '';
  LField := AQuery.FindField(AField);
  if (LField <> nil) and not LField.IsNull then
    Result := LField.AsString;
end;

function _Int(const AQuery: TFDMetaInfoQuery; const AField: string): Integer;
var
  LField: TField;
begin
  Result := 0;
  LField := AQuery.FindField(AField);
  if (LField <> nil) and not LField.IsNull then
    Result := LField.AsInteger;
end;

function DbListTableNames(const AConnection: TFDConnection): TArray<string>;
var
  LQuery: TFDMetaInfoQuery;
begin
  Result := nil;
  LQuery := _NewMetaQuery(AConnection, mkTables, '', '');
  try
    while not LQuery.Eof do
    begin
      // RULE 1: mkTables answers in TABLE_NAME.
      Result := Result + [_Str(LQuery, 'TABLE_NAME')];
      LQuery.Next;
    end;
  finally
    LQuery.Free;
  end;
end;

function _ReadColumns(const AConnection: TFDConnection;
  const ATableName: string): TArray<TDbColumn>;
var
  LQuery: TFDMetaInfoQuery;
  LColumn: TDbColumn;
  LAttrs: Integer;
begin
  Result := nil;
  LQuery := _NewMetaQuery(AConnection, mkTableFields, ATableName, '');
  try
    while not LQuery.Eof do
    begin
      LColumn := Default(TDbColumn);
      // RULE 1: mkTableFields answers in COLUMN_NAME.
      LColumn.Name := _Str(LQuery, 'COLUMN_NAME');
      LColumn.NativeType := _Str(LQuery, 'COLUMN_TYPENAME');
      LColumn.DataType := DbNormalizeDataType(_Int(LQuery, 'COLUMN_DATATYPE'));
      LColumn.Position := _Int(LQuery, 'COLUMN_POSITION');
      LColumn.Size := _Int(LQuery, 'COLUMN_LENGTH');
      LColumn.Precision := _Int(LQuery, 'COLUMN_PRECISION');
      LColumn.Scale := _Int(LQuery, 'COLUMN_SCALE');
      LAttrs := _Int(LQuery, 'COLUMN_ATTRIBUTES');
      LColumn.Nullable := _HasAttr(LAttrs, caAllowNull);
      LColumn.AutoInc := _HasAttr(LAttrs, caAutoInc);
      // Only string-ish columns carry a meaningful length; a driver reporting a
      // width for an integer would otherwise emit [Column(..., ftInteger, 4)].
      if not ((LColumn.DataType = DB_T_STRING) or
              (LColumn.DataType = DB_T_WSTRING) or
              (LColumn.DataType = DB_T_BYTES)) then
        LColumn.Size := 0;
      Result := Result + [LColumn];
      LQuery.Next;
    end;
  finally
    LQuery.Free;
  end;
end;

function _ReadPrimaryKey(const AConnection: TFDConnection;
  const ATableName: string): TArray<string>;
var
  LQuery: TFDMetaInfoQuery;
begin
  Result := nil;
  // RULE 2: table goes in BaseObjectName for this kind.
  LQuery := _NewMetaQuery(AConnection, mkPrimaryKeyFields, ATableName, '');
  try
    while not LQuery.Eof do
    begin
      Result := Result + [_Str(LQuery, 'COLUMN_NAME')];
      LQuery.Next;
    end;
  finally
    LQuery.Free;
  end;
end;

function _ReadForeignKeys(const AConnection: TFDConnection;
  const ATableName: string): TArray<TDbForeignKey>;
var
  LKeys: TFDMetaInfoQuery;
  LCols: TFDMetaInfoQuery;
  LFk: TDbForeignKey;
  LIndex: Integer;
begin
  Result := nil;
  // RULE 3, step 1: list the FKs of the table.
  LKeys := _NewMetaQuery(AConnection, mkForeignKeys, ATableName, '');
  try
    while not LKeys.Eof do
    begin
      LFk := Default(TDbForeignKey);
      // RULE 1: mkForeignKeys answers in FKEY_NAME.
      LFk.Name := _Str(LKeys, 'FKEY_NAME');
      LFk.RefTable := _Str(LKeys, 'PKEY_TABLE_NAME');
      LFk.DeleteRule := _Str(LKeys, 'DELETE_RULE');
      LFk.UpdateRule := _Str(LKeys, 'UPDATE_RULE');
      Result := Result + [LFk];
      LKeys.Next;
    end;
  finally
    LKeys.Free;
  end;

  // RULE 3, step 2: ask EACH FK for its own columns (BaseObjectName = the table,
  // ObjectName = that FK). The referenced column arrives as PKEY_COLUMN_NAME, so
  // Columns[i] <-> RefColumns[i] stay paired even for a composite key.
  for LIndex := 0 to High(Result) do
  begin
    if Result[LIndex].Name = '' then
      Continue;
    LCols := _NewMetaQuery(AConnection, mkForeignKeyFields, ATableName,
      Result[LIndex].Name);
    try
      while not LCols.Eof do
      begin
        Result[LIndex].Columns := Result[LIndex].Columns +
          [_Str(LCols, 'COLUMN_NAME')];
        Result[LIndex].RefColumns := Result[LIndex].RefColumns +
          [_Str(LCols, 'PKEY_COLUMN_NAME')];
        LCols.Next;
      end;
    finally
      LCols.Free;
    end;
  end;
end;

function _ReadIndexes(const AConnection: TFDConnection;
  const ATableName: string): TArray<TDbIndex>;
var
  LIdx: TFDMetaInfoQuery;
  LCols: TFDMetaInfoQuery;
  LIndex: Integer;
  LEntry: TDbIndex;
  LKind: Integer;
begin
  Result := nil;
  LIdx := _NewMetaQuery(AConnection, mkIndexes, ATableName, '');
  try
    while not LIdx.Eof do
    begin
      LEntry := Default(TDbIndex);
      // RULE 1: mkIndexes answers in INDEX_NAME.
      LEntry.Name := _Str(LIdx, 'INDEX_NAME');
      LKind := _Int(LIdx, 'INDEX_TYPE');
      LEntry.PrimaryKey := LKind = Ord(ikPrimaryKey);
      LEntry.Unique := (LKind = Ord(ikUnique)) or LEntry.PrimaryKey;
      Result := Result + [LEntry];
      LIdx.Next;
    end;
  finally
    LIdx.Free;
  end;

  // Same two-step shape as the FKs: the index's columns are a separate kind.
  for LIndex := 0 to High(Result) do
  begin
    if Result[LIndex].Name = '' then
      Continue;
    LCols := _NewMetaQuery(AConnection, mkIndexFields, ATableName,
      Result[LIndex].Name);
    try
      while not LCols.Eof do
      begin
        Result[LIndex].Columns := Result[LIndex].Columns +
          [_Str(LCols, 'COLUMN_NAME')];
        LCols.Next;
      end;
    finally
      LCols.Free;
    end;
  end;
end;

function DbReadTable(const AConnection: TFDConnection;
  const ATableName: string): TDbTable;
var
  LCol, LKey: Integer;
begin
  Result := Default(TDbTable);
  Result.Name := ATableName;
  Result.Columns := _ReadColumns(AConnection, ATableName);
  Result.PrimaryKey := _ReadPrimaryKey(AConnection, ATableName);
  Result.ForeignKeys := _ReadForeignKeys(AConnection, ATableName);
  Result.Indexes := _ReadIndexes(AConnection, ATableName);

  // A primary-key column can never hold NULL — that is what a primary key IS.
  // But drivers do not all say so: SQLite reports `X integer primary key` (a
  // rowid alias) as NULLABLE, and taking it at its word produced an entity whose
  // key was `Nullable<Integer>`. Normalise here, so db_describe_schema and the
  // generated entity both tell the truth.
  for LKey := 0 to High(Result.PrimaryKey) do
    for LCol := 0 to High(Result.Columns) do
      if SameText(Result.Columns[LCol].Name, Result.PrimaryKey[LKey]) then
        Result.Columns[LCol].Nullable := False;
end;

function _MatchesFilter(const ATableName: string;
  const AFilter: TArray<string>): Boolean;
var
  LIndex: Integer;
  LPattern: string;
begin
  if Length(AFilter) = 0 then
    Exit(True);
  Result := False;
  for LIndex := 0 to High(AFilter) do
  begin
    LPattern := Trim(AFilter[LIndex]);
    if LPattern = '' then
      Continue;
    if EndsText('*', LPattern) then
    begin
      if StartsText(Copy(LPattern, 1, Length(LPattern) - 1), ATableName) then
        Exit(True);
    end
    else if SameText(LPattern, ATableName) then
      Exit(True);
  end;
end;

function DbReadSchema(const AConnection: TFDConnection;
  const ATableFilter: TArray<string>): TDbSchema;
var
  LNames: TArray<string>;
  LIndex: Integer;
begin
  Result := Default(TDbSchema);
  Result.DriverID := AConnection.DriverName;
  LNames := DbListTableNames(AConnection);
  for LIndex := 0 to High(LNames) do
    if _MatchesFilter(LNames[LIndex], ATableFilter) then
      Result.Tables := Result.Tables + [DbReadTable(AConnection, LNames[LIndex])];
end;

end.
