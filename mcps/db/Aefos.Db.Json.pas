unit Aefos.Db.Json;

{
  JSON projection of the DB records (feat/ota-db-tools).

  This is the surface a language model actually reads, so the shape is the
  product. Principles applied:
    - Every table carries its columns, primary_key, foreign_keys and indexes
      INLINE. A model writing SQL or an entity should never need a second call.
    - A foreign key states ref_table AND the column pairing, so the join is
      readable without cross-referencing anything.
    - NULL is a real JSON null, never "" — an LLM cannot distinguish an empty
      string from a NULL otherwise, and would generate wrong SQL.
    - Nothing here can emit a password: the connection record has no field for
      one (filtered upstream in Aefos.Db.Connections).

  RTL-only, so it is testable without a driver.
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  Aefos.Db.Types;

function DbConnectionsToJson(const AConnections: TArray<TDbConnectionInfo>;
  const ADefsFile: string; const AHint: string): TJSONObject;
function DbSchemaToJson(const ASchema: TDbSchema): TJSONObject;
function DbTableToJson(const ATable: TDbTable): TJSONObject;
function DbQueryResultToJson(const AResult: TDbQueryResult;
  const ARowsAffected: Integer): TJSONObject;

function DbJsonToText(const AValue: TJSONValue): string;

implementation

function DbJsonToText(const AValue: TJSONValue): string;
begin
  if AValue = nil then
    Exit('null');
  Result := AValue.Format(2);
end;

function _StrArray(const AItems: TArray<string>): TJSONArray;
var
  LIndex: Integer;
begin
  Result := TJSONArray.Create;
  for LIndex := 0 to High(AItems) do
    Result.Add(AItems[LIndex]);
end;

function DbConnectionsToJson(const AConnections: TArray<TDbConnectionInfo>;
  const ADefsFile: string; const AHint: string): TJSONObject;
var
  LArray: TJSONArray;
  LItem, LParams: TJSONObject;
  LIndex, LParamIndex: Integer;
begin
  Result := TJSONObject.Create;
  LArray := TJSONArray.Create;
  for LIndex := 0 to High(AConnections) do
  begin
    LItem := TJSONObject.Create;
    LItem.AddPair('name', AConnections[LIndex].Name);
    LItem.AddPair('driver_id', AConnections[LIndex].DriverID);
    if AConnections[LIndex].Database <> '' then
      LItem.AddPair('database', AConnections[LIndex].Database);
    if AConnections[LIndex].Server <> '' then
      LItem.AddPair('server', AConnections[LIndex].Server);
    if AConnections[LIndex].UserName <> '' then
      LItem.AddPair('user_name', AConnections[LIndex].UserName);
    LItem.AddPair('persistent', TJSONBool.Create(AConnections[LIndex].Persistent));
    // The full param set MINUS secrets (filtered upstream by DbIsSecretParam) —
    // so the agent sees Pooled/CharacterSet/OSAuthent/... but never a password.
    LParams := TJSONObject.Create;
    for LParamIndex := 0 to High(AConnections[LIndex].Params) do
      LParams.AddPair(AConnections[LIndex].Params[LParamIndex].Name,
        AConnections[LIndex].Params[LParamIndex].Value);
    LItem.AddPair('params', LParams);
    LArray.AddElement(LItem);
  end;
  Result.AddPair('connections', LArray);
  Result.AddPair('count', TJSONNumber.Create(Length(AConnections)));
  Result.AddPair('defs_file', ADefsFile);
  // An empty list is a normal, actionable state — not an error.
  if AHint <> '' then
    Result.AddPair('hint', AHint);
end;

function _ColumnToJson(const AColumn: TDbColumn): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('name', AColumn.Name);
  Result.AddPair('type', AColumn.DataType);
  if AColumn.NativeType <> '' then
    Result.AddPair('native_type', AColumn.NativeType);
  Result.AddPair('nullable', TJSONBool.Create(AColumn.Nullable));
  if AColumn.Size > 0 then
    Result.AddPair('size', TJSONNumber.Create(AColumn.Size));
  if AColumn.Precision > 0 then
    Result.AddPair('precision', TJSONNumber.Create(AColumn.Precision));
  if AColumn.Scale > 0 then
    Result.AddPair('scale', TJSONNumber.Create(AColumn.Scale));
  if AColumn.AutoInc then
    Result.AddPair('auto_increment', TJSONBool.Create(True));
end;

function _ForeignKeyToJson(const AFk: TDbForeignKey): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('name', AFk.Name);
  Result.AddPair('columns', _StrArray(AFk.Columns));
  Result.AddPair('ref_table', AFk.RefTable);
  Result.AddPair('ref_columns', _StrArray(AFk.RefColumns));
  if AFk.DeleteRule <> '' then
    Result.AddPair('delete_rule', AFk.DeleteRule);
  if AFk.UpdateRule <> '' then
    Result.AddPair('update_rule', AFk.UpdateRule);
end;

function _IndexToJson(const AIndex: TDbIndex): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('name', AIndex.Name);
  Result.AddPair('columns', _StrArray(AIndex.Columns));
  Result.AddPair('unique', TJSONBool.Create(AIndex.Unique));
  Result.AddPair('primary_key', TJSONBool.Create(AIndex.PrimaryKey));
end;

function DbTableToJson(const ATable: TDbTable): TJSONObject;
var
  LColumns, LFks, LIndexes: TJSONArray;
  LIndex: Integer;
begin
  Result := TJSONObject.Create;
  Result.AddPair('name', ATable.Name);
  if ATable.Schema <> '' then
    Result.AddPair('schema', ATable.Schema);

  LColumns := TJSONArray.Create;
  for LIndex := 0 to High(ATable.Columns) do
    LColumns.AddElement(_ColumnToJson(ATable.Columns[LIndex]));
  Result.AddPair('columns', LColumns);

  Result.AddPair('primary_key', _StrArray(ATable.PrimaryKey));

  LFks := TJSONArray.Create;
  for LIndex := 0 to High(ATable.ForeignKeys) do
    LFks.AddElement(_ForeignKeyToJson(ATable.ForeignKeys[LIndex]));
  Result.AddPair('foreign_keys', LFks);

  LIndexes := TJSONArray.Create;
  for LIndex := 0 to High(ATable.Indexes) do
    LIndexes.AddElement(_IndexToJson(ATable.Indexes[LIndex]));
  Result.AddPair('indexes', LIndexes);
end;

function DbSchemaToJson(const ASchema: TDbSchema): TJSONObject;
var
  LTables: TJSONArray;
  LIndex: Integer;
begin
  Result := TJSONObject.Create;
  Result.AddPair('connection', ASchema.ConnectionName);
  Result.AddPair('driver_id', ASchema.DriverID);
  LTables := TJSONArray.Create;
  for LIndex := 0 to High(ASchema.Tables) do
    LTables.AddElement(DbTableToJson(ASchema.Tables[LIndex]));
  Result.AddPair('tables', LTables);
  Result.AddPair('table_count', TJSONNumber.Create(Length(ASchema.Tables)));
end;

function DbQueryResultToJson(const AResult: TDbQueryResult;
  const ARowsAffected: Integer): TJSONObject;
var
  LColumns, LRows, LRow: TJSONArray;
  LRowIndex, LColIndex: Integer;
  LColumn: TJSONObject;
begin
  Result := TJSONObject.Create;

  // An authorised write returns no rows — report what it changed instead.
  if ARowsAffected >= 0 then
  begin
    Result.AddPair('rows_affected', TJSONNumber.Create(ARowsAffected));
    Result.AddPair('elapsed_ms', TJSONNumber.Create(AResult.ElapsedMs));
    Exit;
  end;

  LColumns := TJSONArray.Create;
  for LColIndex := 0 to High(AResult.Columns) do
  begin
    LColumn := TJSONObject.Create;
    LColumn.AddPair('name', AResult.Columns[LColIndex]);
    if LColIndex <= High(AResult.ColumnTypes) then
      LColumn.AddPair('type', AResult.ColumnTypes[LColIndex]);
    LColumns.AddElement(LColumn);
  end;
  Result.AddPair('columns', LColumns);

  LRows := TJSONArray.Create;
  for LRowIndex := 0 to High(AResult.Rows) do
  begin
    LRow := TJSONArray.Create;
    for LColIndex := 0 to High(AResult.Rows[LRowIndex]) do
    begin
      // A real JSON null — an LLM must be able to tell NULL from ''.
      if (LColIndex <= High(AResult.Nulls[LRowIndex])) and
         AResult.Nulls[LRowIndex][LColIndex] then
        LRow.AddElement(TJSONNull.Create)
      else
        LRow.Add(AResult.Rows[LRowIndex][LColIndex]);
    end;
    LRows.AddElement(LRow);
  end;
  Result.AddPair('rows', LRows);

  Result.AddPair('row_count', TJSONNumber.Create(AResult.RowCount));
  Result.AddPair('truncated', TJSONBool.Create(AResult.Truncated));
  Result.AddPair('elapsed_ms', TJSONNumber.Create(AResult.ElapsedMs));
  if AResult.Truncated then
    Result.AddPair('note',
      'the row limit was reached; more rows exist. Narrow the query (WHERE / ' +
      'aggregate) rather than raising max_rows.');
end;

end.
