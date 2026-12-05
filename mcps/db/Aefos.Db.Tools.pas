unit Aefos.Db.Tools;

{
  The four MCP tools of the DB frontier (feat/ota-db-tools).

    db_list_connections  — what the user has configured in the IDE
    db_describe_schema   — the tool the whole frontier rests on
    db_run_query         — guarded, read-only by default
    db_table_to_entity   — a Janus-annotated entity from a REAL table

  Two things carry the contract to a RAW agent with no harness:
    - the tool DESCRIPTION (the only channel that reaches it), which is why the
      read-only default and the row cap are spelled out there, not just enforced;
    - the ERROR TEXT, which must say what to do next, not merely what went wrong.

  Every tool is tiNeutral: none of them touches the IDE's Design/Code view, so
  RULE #1's view guard does not apply (and this process has no IDE anyway).

  Connections are opened per call and closed immediately. Holding a pooled
  connection open against a customer's production server for the lifetime of an
  agent session is not a cost we are entitled to impose.
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.Generics.Collections,
  FireDAC.Comp.Client,
  Aefos.MCP.Types,
  Aefos.MCP.IntentGuard,
  Aefos.MCP.Server,
  Aefos.Db.Types,
  Aefos.Db.Connections,
  Aefos.Db.Schema,
  Aefos.Db.Query,
  Aefos.Db.Permissions,
  Aefos.Db.Entity,
  Aefos.Db.Json;

// Registers all four tools on AServer. AConnections is owned by the caller and
// must outlive the server.
procedure DbRegisterTools(const AServer: TMCPServer;
  const AConnections: TDbConnections);

implementation

function _ReqStr(const AParams: TJSONObject; const AName: string): string;
var
  LValue: TJSONValue;
begin
  if not Assigned(AParams) then
    raise EMCPInvalidParams.Create(AName + ' is required');
  LValue := AParams.GetValue(AName);
  if not (LValue is TJSONString) then
    raise EMCPInvalidParams.Create(AName + ' is required and must be a string');
  Result := TJSONString(LValue).Value;
  if Trim(Result) = '' then
    raise EMCPInvalidParams.Create(AName + ' must not be empty');
end;

function _OptStr(const AParams: TJSONObject; const AName, ADefault: string): string;
var
  LValue: TJSONValue;
begin
  Result := ADefault;
  if not Assigned(AParams) then
    Exit;
  LValue := AParams.GetValue(AName);
  if LValue is TJSONString then
    Result := TJSONString(LValue).Value;
end;

function _OptInt(const AParams: TJSONObject; const AName: string;
  const ADefault: Integer): Integer;
var
  LValue: TJSONValue;
begin
  Result := ADefault;
  if not Assigned(AParams) then
    Exit;
  LValue := AParams.GetValue(AName);
  if LValue is TJSONNumber then
    Result := TJSONNumber(LValue).AsInt;
end;

function _OptBool(const AParams: TJSONObject; const AName: string;
  const ADefault: Boolean): Boolean;
var
  LValue: TJSONValue;
begin
  Result := ADefault;
  if not Assigned(AParams) then
    Exit;
  LValue := AParams.GetValue(AName);
  if LValue is TJSONBool then
    Result := TJSONBool(LValue).AsBoolean;
end;

// `tables` accepts either a JSON array of names or a comma-separated string —
// an agent will produce both, and refusing one on a technicality is pure friction.
function _OptStrArray(const AParams: TJSONObject;
  const AName: string): TArray<string>;
var
  LValue: TJSONValue;
  LArray: TJSONArray;
  LIndex: Integer;
  LParts: TArray<string>;
begin
  Result := nil;
  if not Assigned(AParams) then
    Exit;
  LValue := AParams.GetValue(AName);
  if LValue is TJSONArray then
  begin
    LArray := TJSONArray(LValue);
    for LIndex := 0 to LArray.Count - 1 do
      if LArray.Items[LIndex] is TJSONString then
        Result := Result + [TJSONString(LArray.Items[LIndex]).Value];
  end
  else if LValue is TJSONString then
  begin
    LParts := TJSONString(LValue).Value.Split([',']);
    for LIndex := 0 to High(LParts) do
      if Trim(LParts[LIndex]) <> '' then
        Result := Result + [Trim(LParts[LIndex])];
  end;
end;

function _TextResult(const AText: string): TMCPToolResult;
begin
  Result := Default(TMCPToolResult);
  Result.Content := AText;
end;

function _JsonResult(const AJson: TJSONObject): TMCPToolResult;
begin
  try
    Result := _TextResult(DbJsonToText(AJson));
  finally
    AJson.Free;
  end;
end;

// Resolves the named connection or raises with the list of names that DO exist —
// an agent that guessed a name can then self-correct without another round trip.
function _OpenOrRaise(const AConnections: TDbConnections;
  const AName: string): TFDConnection;
var
  LList: TArray<TDbConnectionInfo>;
  LNames: string;
  LIndex: Integer;
begin
  if not AConnections.Exists(AName) then
  begin
    LList := AConnections.List;
    if Length(LList) = 0 then
      raise EMCPError.Create(MCP_ERR_SERVER, DB_NO_CONNECTIONS_HINT);
    LNames := '';
    for LIndex := 0 to High(LList) do
    begin
      if LIndex > 0 then
        LNames := LNames + ', ';
      LNames := LNames + LList[LIndex].Name;
    end;
    raise EMCPError.Create(MCP_ERR_SERVER, Format(
      'no connection named "%s". Configured connections: %s. ' +
      'Call db_list_connections to see them.', [AName, LNames]));
  end;
  try
    Result := AConnections.Open(AName);
  except
    on E: Exception do
      raise EMCPError.Create(MCP_ERR_SERVER, Format(
        'could not open connection "%s": %s', [AName, E.Message]));
  end;
end;

procedure _RegisterListConnections(const AServer: TMCPServer;
  const AConnections: TDbConnections);
var
  LTool: TMCPToolDescriptor;
begin
  LTool := Default(TMCPToolDescriptor);
  LTool.Name := 'db_list_connections';
  LTool.Title := 'List database connections';
  LTool.Description :=
    'Lists the FireDAC connection definitions configured in the user''s RAD ' +
    'Studio IDE (Data Explorer): name, driver, database/server. Start here — ' +
    'every other db_* tool takes one of these names as connection_name. ' +
    'Passwords are never returned. Returns an empty list (not an error) when ' +
    'nothing is configured. Note: db_run_query is READ-ONLY by default; writing ' +
    'needs a human-set machine switch (and possibly a WriteToken). That switch ' +
    'prevents ACCIDENTAL writes — against a fully-capable agent the real boundary ' +
    'is the harness''s filesystem-write policy, not the switch.';
  LTool.InputSchema := TJSONObject.Create;
  LTool.InputSchema.AddPair('type', 'object');
  LTool.InputSchema.AddPair('properties', TJSONObject.Create);
  LTool.Intent := tiNeutral;
  LTool.Handler :=
    function(const AParams: TJSONObject;
      const AContext: IMCPToolContext): TMCPToolResult
    var
      LList: TArray<TDbConnectionInfo>;
      LHint: string;
    begin
      LList := AConnections.List;
      LHint := '';
      if Length(LList) = 0 then
        LHint := DB_NO_CONNECTIONS_HINT;
      Result := _JsonResult(DbConnectionsToJson(LList,
        AConnections.DefsFilePath, LHint));
    end;
  AServer.RegisterTool(LTool);
end;

procedure _RegisterDescribeSchema(const AServer: TMCPServer;
  const AConnections: TDbConnections);
var
  LTool: TMCPToolDescriptor;
  LProps: TJSONObject;
  LConn, LTables: TJSONObject;
  LRequired: TJSONArray;
begin
  LTool := Default(TMCPToolDescriptor);
  LTool.Name := 'db_describe_schema';
  LTool.Title := 'Describe database schema';
  LTool.Description :=
    'Reads the REAL schema of a configured connection: every table with its ' +
    'columns (type, nullable, size/precision), primary key, foreign keys ' +
    '(including the referenced table and columns) and indexes. Use this before ' +
    'writing any SQL or entity — never guess a schema. Filter with `tables` on ' +
    'a large database; a trailing * is a prefix match (e.g. "CUS*").';
  LConn := TJSONObject.Create;
  LConn.AddPair('type', 'string');
  LConn.AddPair('description',
    'connection name from db_list_connections');
  LTables := TJSONObject.Create;
  LTables.AddPair('type', 'array');
  LTables.AddPair('description',
    'optional table filter; omit for every table. A trailing * is a prefix match.');
  LProps := TJSONObject.Create;
  LProps.AddPair('connection_name', LConn);
  LProps.AddPair('tables', LTables);
  LRequired := TJSONArray.Create;
  LRequired.Add('connection_name');
  LTool.InputSchema := TJSONObject.Create;
  LTool.InputSchema.AddPair('type', 'object');
  LTool.InputSchema.AddPair('properties', LProps);
  LTool.InputSchema.AddPair('required', LRequired);
  LTool.Intent := tiNeutral;
  LTool.Handler :=
    function(const AParams: TJSONObject;
      const AContext: IMCPToolContext): TMCPToolResult
    var
      LConnection: TFDConnection;
      LName: string;
      LSchema: TDbSchema;
    begin
      LName := _ReqStr(AParams, 'connection_name');
      LConnection := _OpenOrRaise(AConnections, LName);
      try
        LSchema := DbReadSchema(LConnection, _OptStrArray(AParams, 'tables'));
        LSchema.ConnectionName := LName;
        Result := _JsonResult(DbSchemaToJson(LSchema));
      finally
        LConnection.Free;
      end;
    end;
  AServer.RegisterTool(LTool);
end;

procedure _RegisterRunQuery(const AServer: TMCPServer;
  const AConnections: TDbConnections);
var
  LTool: TMCPToolDescriptor;
  LProps: TJSONObject;
  LConn, LSql, LMaxRows, LAllowWrite, LAllowUnscoped, LTimeout,
    LWriteToken: TJSONObject;
  LRequired: TJSONArray;
begin
  LTool := Default(TMCPToolDescriptor);
  LTool.Name := 'db_run_query';
  LTool.Title := 'Run a SQL query';
  // The description IS the contract for a raw agent — the limits are stated
  // here, not just enforced, so it never has to discover them by being refused.
  LTool.Description := Format(
    'Runs SQL against a configured connection and returns rows as JSON. ' +
    'READ-ONLY BY DEFAULT: only SELECT (and WITH ... SELECT) are accepted. ' +
    'INSERT/UPDATE/DELETE/DROP/ALTER/TRUNCATE/MERGE/EXEC — and reads that hide ' +
    'a write, such as a data-modifying CTE or SELECT ... INTO — are REFUSED. ' +
    'Writing needs TWO independent keys, both required: (1) the USER must have ' +
    'enabled writes on this machine (a manual setting the agent cannot change ' +
    'and there is no tool for — if it is off you get db-writes-disabled); AND ' +
    '(2) you pass allow_write:true, which you must not do unless the user asked ' +
    'to modify data. This is a real production database. Even with writes ' +
    'enabled, a table-wide UPDATE/DELETE (no WHERE) or TRUNCATE is refused ' +
    '(db-unscoped-write-refused) unless you ALSO pass allow_unscoped:true — a ' +
    'third deliberate confirmation that wiping the whole table is intended. ' +
    'Note: static analysis cannot know that a FUNCTION writes — a call like ' +
    'select nextval(...) or select my_writing_func() passes the read-only ' +
    'check yet may modify data; reads run inside a READ ONLY transaction so ' +
    'databases that honour it (PostgreSQL/Oracle) still refuse the write, but ' +
    'do not rely on a side-effect function to mutate data. Because a side-effect ' +
    'inside a SELECT is NOT statically gate-able, full-statement auditing exists: ' +
    'when writes are enabled on this machine EVERY executed statement — reads ' +
    'included — is recorded in an audit log, so such a SELECT still leaves a ' +
    'trace. The two-key guard prevents ACCIDENTAL writes; against a fully-capable ' +
    'agent the real boundary is the harness''s filesystem-write policy, not this ' +
    'key. If the user configured a WriteToken, you must also pass write_token ' +
    'with the exact secret the user gave you (db-write-token-required otherwise). ' +
    'Rows are capped at max_rows (default %d, ceiling %d) and the response ' +
    'sets truncated:true when more rows exist — narrow the query with WHERE or ' +
    'an aggregate instead of raising the cap. Queries time out after ' +
    'timeout_seconds (default %d).',
    [DB_DEFAULT_MAX_ROWS, DB_CEILING_MAX_ROWS, DB_DEFAULT_TIMEOUT_SECONDS]);

  LConn := TJSONObject.Create;
  LConn.AddPair('type', 'string');
  LConn.AddPair('description', 'connection name from db_list_connections');
  LSql := TJSONObject.Create;
  LSql.AddPair('type', 'string');
  LSql.AddPair('description', 'exactly one SQL statement');
  LMaxRows := TJSONObject.Create;
  LMaxRows.AddPair('type', 'integer');
  LMaxRows.AddPair('description', Format(
    'maximum rows to return (default %d, ceiling %d)',
    [DB_DEFAULT_MAX_ROWS, DB_CEILING_MAX_ROWS]));
  LAllowWrite := TJSONObject.Create;
  LAllowWrite.AddPair('type', 'boolean');
  LAllowWrite.AddPair('description',
    'set true ONLY when the user explicitly asked to modify data; otherwise ' +
    'any write is refused. This is NECESSARY BUT NOT SUFFICIENT — the user must ' +
    'also have enabled writes on this machine (db-writes-disabled otherwise)');
  LAllowUnscoped := TJSONObject.Create;
  LAllowUnscoped.AddPair('type', 'boolean');
  LAllowUnscoped.AddPair('description',
    'set true ONLY to allow a table-wide UPDATE/DELETE (no WHERE) or TRUNCATE; ' +
    'without it such a statement is refused (db-unscoped-write-refused) even ' +
    'when allow_write is true');
  LTimeout := TJSONObject.Create;
  LTimeout.AddPair('type', 'integer');
  LTimeout.AddPair('description', Format('query timeout in seconds (default %d)',
    [DB_DEFAULT_TIMEOUT_SECONDS]));
  LWriteToken := TJSONObject.Create;
  LWriteToken.AddPair('type', 'string');
  LWriteToken.AddPair('description',
    'the out-of-band secret the user configured as WriteToken on this machine. ' +
    'Only needed when the user set one; pass the EXACT token the user gave you. ' +
    'The agent cannot read or guess it — ask the user. Optional otherwise');

  LProps := TJSONObject.Create;
  LProps.AddPair('connection_name', LConn);
  LProps.AddPair('sql', LSql);
  LProps.AddPair('max_rows', LMaxRows);
  LProps.AddPair('allow_write', LAllowWrite);
  LProps.AddPair('allow_unscoped', LAllowUnscoped);
  LProps.AddPair('timeout_seconds', LTimeout);
  LProps.AddPair('write_token', LWriteToken);
  LRequired := TJSONArray.Create;
  LRequired.Add('connection_name');
  LRequired.Add('sql');
  LTool.InputSchema := TJSONObject.Create;
  LTool.InputSchema.AddPair('type', 'object');
  LTool.InputSchema.AddPair('properties', LProps);
  LTool.InputSchema.AddPair('required', LRequired);
  LTool.Intent := tiNeutral;
  LTool.Handler :=
    function(const AParams: TJSONObject;
      const AContext: IMCPToolContext): TMCPToolResult
    var
      LConnection: TFDConnection;
      LName, LStatement: string;
      LOptions: TDbQueryOptions;
      LQueryResult: TDbQueryResult;
      LRowsAffected: Integer;
    begin
      LName := _ReqStr(AParams, 'connection_name');
      LStatement := _ReqStr(AParams, 'sql');
      LOptions := TDbQueryOptions.Default;
      LOptions.MaxRows := _OptInt(AParams, 'max_rows', DB_DEFAULT_MAX_ROWS);
      LOptions.TimeoutSeconds := _OptInt(AParams, 'timeout_seconds',
        DB_DEFAULT_TIMEOUT_SECONDS);
      LOptions.AllowWrite := _OptBool(AParams, 'allow_write', False);
      LOptions.AllowUnscoped := _OptBool(AParams, 'allow_unscoped', False);
      // KEY 1 lives in a config file the agent cannot reach (DbHostAllowsWrite).
      LOptions.HostAllowsWrite := DbHostAllowsWrite;
      // Optional second factor: the human's out-of-band WriteToken (empty when
      // not configured) vs the token the call echoed.
      LOptions.HostWriteToken := DbHostWriteToken;
      LOptions.WriteToken := _OptStr(AParams, 'write_token', '');
      LOptions.ConnectionName := LName;

      // Refuse a refused write BEFORE we even connect. A rejected statement must
      // never depend on the database being reachable, and we should not open a
      // session against a customer's production server only to throw it away.
      // Shared guard = the exact decision DbRunQuery re-applies (single source).
      try
        DbCheckWriteGuards(LStatement, LOptions);
      except
        on E: EDbQueryRefused do
          raise EMCPError.Create(MCP_ERR_SERVER, E.Message);
      end;

      LConnection := _OpenOrRaise(AConnections, LName);
      try
        try
          LQueryResult := DbRunQuery(LConnection, LStatement, LOptions,
            LRowsAffected);
        except
          // The guard's refusal is not an internal error — it is THE answer, and
          // it must reach the agent verbatim so it can correct itself.
          on E: EDbQueryRefused do
            raise EMCPError.Create(MCP_ERR_SERVER, E.Message);
          on E: Exception do
            raise EMCPError.Create(MCP_ERR_SERVER,
              'query failed: ' + E.Message);
        end;
        Result := _JsonResult(DbQueryResultToJson(LQueryResult, LRowsAffected));
      finally
        LConnection.Free;
      end;
    end;
  AServer.RegisterTool(LTool);
end;

procedure _RegisterTableToEntity(const AServer: TMCPServer;
  const AConnections: TDbConnections);
var
  LTool: TMCPToolDescriptor;
  LProps: TJSONObject;
  LConn, LTable, LClass, LUnit: TJSONObject;
  LRequired: TJSONArray;
begin
  LTool := Default(TMCPToolDescriptor);
  LTool.Name := 'db_table_to_entity';
  LTool.Title := 'Generate a Delphi entity from a table';
  LTool.Description :=
    'Generates a Delphi class for a REAL table, annotated for the Janus ORM ' +
    '([Entity]/[Table]/[Column]/[PrimaryKey]/[ForeignKey]/[Association], ' +
    'Nullable<T> for nullable columns, and the mandatory ' +
    'TRegisterClass.RegisterEntity). Returns the SOURCE TEXT — it does not ' +
    'write any file; use the Aefos IDE tools to place it in the project. The ' +
    'identity/generator strategy is not discoverable from database metadata, ' +
    'so the emitted [PrimaryKey] carries a TODO for the developer to confirm.';
  LConn := TJSONObject.Create;
  LConn.AddPair('type', 'string');
  LConn.AddPair('description', 'connection name from db_list_connections');
  LTable := TJSONObject.Create;
  LTable.AddPair('type', 'string');
  LTable.AddPair('description', 'the table name, as db_describe_schema reports it');
  LClass := TJSONObject.Create;
  LClass.AddPair('type', 'string');
  LClass.AddPair('description', 'optional class name (default: T + PascalCase table)');
  LUnit := TJSONObject.Create;
  LUnit.AddPair('type', 'string');
  LUnit.AddPair('description', 'optional unit name (default: Model.<PascalCase table>)');
  LProps := TJSONObject.Create;
  LProps.AddPair('connection_name', LConn);
  LProps.AddPair('table', LTable);
  LProps.AddPair('class_name', LClass);
  LProps.AddPair('unit_name', LUnit);
  LRequired := TJSONArray.Create;
  LRequired.Add('connection_name');
  LRequired.Add('table');
  LTool.InputSchema := TJSONObject.Create;
  LTool.InputSchema.AddPair('type', 'object');
  LTool.InputSchema.AddPair('properties', LProps);
  LTool.InputSchema.AddPair('required', LRequired);
  LTool.Intent := tiNeutral;
  LTool.Handler :=
    function(const AParams: TJSONObject;
      const AContext: IMCPToolContext): TMCPToolResult
    var
      LConnection: TFDConnection;
      LName, LTableName: string;
      LTableInfo: TDbTable;
      LOptions: TDbEntityOptions;
      LNames: TArray<string>;
      LIndex: Integer;
      LFound: Boolean;
      LActual: string;
    begin
      LName := _ReqStr(AParams, 'connection_name');
      LTableName := _ReqStr(AParams, 'table');
      LConnection := _OpenOrRaise(AConnections, LName);
      try
        // Resolve the table case-insensitively against what really exists — an
        // agent that typed `customer` for `CUSTOMER` gets an entity, not a
        // silently empty class (which would compile and be worse than an error).
        LNames := DbListTableNames(LConnection);
        LFound := False;
        LActual := LTableName;
        for LIndex := 0 to High(LNames) do
          if SameText(LNames[LIndex], LTableName) then
          begin
            LActual := LNames[LIndex];
            LFound := True;
            Break;
          end;
        if not LFound then
          raise EMCPError.Create(MCP_ERR_SERVER, Format(
            'table "%s" does not exist on connection "%s". ' +
            'Call db_describe_schema to see the real table names.',
            [LTableName, LName]));

        LTableInfo := DbReadTable(LConnection, LActual);
        LOptions := TDbEntityOptions.Default;
        LOptions.ClassName_ := _OptStr(AParams, 'class_name', '');
        LOptions.UnitName_ := _OptStr(AParams, 'unit_name', '');
        Result := _TextResult(DbGenerateJanusEntity(LTableInfo, LOptions));
      finally
        LConnection.Free;
      end;
    end;
  AServer.RegisterTool(LTool);
end;

procedure DbRegisterTools(const AServer: TMCPServer;
  const AConnections: TDbConnections);
begin
  _RegisterListConnections(AServer, AConnections);
  _RegisterDescribeSchema(AServer, AConnections);
  _RegisterRunQuery(AServer, AConnections);
  _RegisterTableToEntity(AServer, AConnections);
end;

end.
