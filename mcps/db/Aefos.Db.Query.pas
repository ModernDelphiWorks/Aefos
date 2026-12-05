unit Aefos.Db.Query;

{
  Guarded SQL execution for db_run_query (feat/ota-db-tools).

  Three guards, all mandatory, because the target is a CUSTOMER'S PRODUCTION
  DATABASE and the caller is a language model:

    1. READ-ONLY BY DEFAULT — Aefos.Db.SqlGuard must prove the statement is a
       read. Anything else needs an explicit allow_write:true from the caller.
    2. ROW CAP — we never stream a whole table into a model's context. We fetch
       at most MaxRows+1 rows: the extra row is how we know to report
       `truncated: true` honestly instead of pretending we saw the end.
    3. TIMEOUT — a runaway query must not pin the connection (or the agent)
       forever.

  Guard 2's +1 trick matters: fetching exactly MaxRows and saying "truncated"
  whenever RowCount = MaxRows would cry wolf on a table with exactly MaxRows rows.
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Diagnostics,
  Data.DB,
  FireDAC.Stan.Intf,
  FireDAC.Stan.Option,
  FireDAC.Stan.Param,
  FireDAC.Comp.Client,
  Aefos.Db.Types,
  Aefos.Db.SqlGuard,
  Aefos.Db.Permissions,
  Aefos.Db.Audit;

const
  DB_DEFAULT_MAX_ROWS = 200;
  DB_CEILING_MAX_ROWS = 5000;   // hard ceiling; a bigger max_rows is clamped
  DB_DEFAULT_TIMEOUT_SECONDS = 30;

type
  EDbQueryRefused = class(Exception)
  private
    FOffender: string;
  public
    constructor Create(const AMessage, AOffender: string);
    property Offender: string read FOffender;
  end;

  TDbQueryOptions = record
    MaxRows: Integer;
    TimeoutSeconds: Integer;
    // KEY 2 (agent): the caller asked to write. Necessary but not sufficient.
    AllowWrite: Boolean;
    // Third key: the caller also accepts a table-wide UPDATE/DELETE/TRUNCATE.
    AllowUnscoped: Boolean;
    // KEY 1 (human): the host config enables writes. Necessary but not
    // sufficient. Computed by the caller (DbHostAllowsWrite) and passed in so
    // this executor stays testable without touching %APPDATA%.
    HostAllowsWrite: Boolean;
    // OPTIONAL second factor. HostWriteToken is the secret the human configured
    // in the ini (empty = not in play); WriteToken is what the call echoed. When
    // HostWriteToken is non-empty, a write is refused unless WriteToken matches.
    // Both passed in so the executor stays testable without touching %APPDATA%.
    HostWriteToken: string;
    WriteToken: string;
    // Recorded in the write-audit log; not used for any decision.
    ConnectionName: string;
    class function Default: TDbQueryOptions; static;
  end;

// The two-key + mass guard, WITHOUT touching the database. Raises EDbQueryRefused
// (reason codes: `db-writes-disabled`, the read-only/allow_write message,
// `db-unscoped-write-refused`) or returns cleanly. Single source of truth: called
// by the tool to fast-refuse before connecting AND by DbRunQuery before executing.
procedure DbCheckWriteGuards(const ASql: string; const AOptions: TDbQueryOptions);

// Executes ASql under the guards. Raises EDbQueryRefused when a guard rejects the
// statement — nothing is sent to the server in that case. For an allowed
// non-SELECT, ARowsAffected is set, the result carries no rows, and the write is
// recorded in the audit log.
function DbRunQuery(const AConnection: TFDConnection; const ASql: string;
  const AOptions: TDbQueryOptions; out ARowsAffected: Integer): TDbQueryResult;

implementation

{ EDbQueryRefused }

constructor EDbQueryRefused.Create(const AMessage, AOffender: string);
begin
  inherited Create(AMessage);
  FOffender := AOffender;
end;

{ TDbQueryOptions }

class function TDbQueryOptions.Default: TDbQueryOptions;
begin
  Result.MaxRows := DB_DEFAULT_MAX_ROWS;
  Result.TimeoutSeconds := DB_DEFAULT_TIMEOUT_SECONDS;
  Result.AllowWrite := False;
  Result.AllowUnscoped := False;
  Result.HostAllowsWrite := False;
  Result.HostWriteToken := '';
  Result.WriteToken := '';
  Result.ConnectionName := '';
end;

// Normalized type name for a result column, reusing the schema vocabulary so the
// agent sees one type language everywhere.
function _FieldTypeName(const AField: TField): string;
begin
  case AField.DataType of
    ftBoolean:
      Result := DB_T_BOOLEAN;
    ftSmallint, ftWord, ftShortint:
      Result := DB_T_INT16;
    ftInteger, ftAutoInc:
      Result := DB_T_INT32;
    ftLargeint:
      Result := DB_T_INT64;
    ftByte:
      Result := DB_T_BYTE;
    ftSingle:
      Result := DB_T_SINGLE;
    ftFloat, ftExtended:
      Result := DB_T_DOUBLE;
    ftCurrency:
      Result := DB_T_CURRENCY;
    ftBCD, ftFMTBcd:
      Result := DB_T_BCD;
    ftDate:
      Result := DB_T_DATE;
    ftTime:
      Result := DB_T_TIME;
    ftDateTime, ftTimeStamp:
      Result := DB_T_DATETIME;
    ftGuid:
      Result := DB_T_GUID;
    ftMemo, ftWideMemo:
      Result := DB_T_MEMO;
    ftBlob, ftBytes, ftVarBytes:
      Result := DB_T_BLOB;
    ftString, ftWideString:
      Result := DB_T_STRING;
  else
    Result := DB_T_UNKNOWN;
  end;
end;

// Blob/byte payloads are never dumped raw into an LLM's context: they are
// unreadable, enormous, and can break the transport. Report the shape instead.
function _CellText(const AField: TField): string;
begin
  if AField.IsNull then
    Exit('');
  if AField.IsBlob then
  begin
    if AField.DataType in [ftMemo, ftWideMemo] then
      Result := AField.AsString
    else
      Result := Format('<%s, %d bytes>',
        [AField.ClassName, AField.DataSize]);
  end
  else
    Result := AField.AsString;
end;

procedure DbCheckWriteGuards(const ASql: string; const AOptions: TDbQueryOptions);
var
  LVerdict: TDbSqlVerdict;
begin
  // Classify against the AGENT keys (allow_write + allow_unscoped); the verdict
  // also tells us whether it is a write and whether that write is table-wide.
  LVerdict := DbClassifySql(ASql, AOptions.AllowWrite, AOptions.AllowUnscoped);

  // KEY 1 (human) FIRST: a write needs the host switch, regardless of the
  // agent's allow_write. This ordering is the whole point — allow_write:true
  // cannot self-grant when the human has not enabled writes on this machine.
  if (LVerdict.Kind = skWrite) and not AOptions.HostAllowsWrite then
    raise EDbQueryRefused.Create(
      DB_REASON_WRITES_DISABLED + ': database writes are disabled on this ' +
      'machine. The USER must enable them by setting AllowWrite=1 under ' +
      '[' + DB_PERM_SECTION + '] in ' + DbPermissionsPath + ' — the agent ' +
      'cannot do this and there is no tool for it. Reads (SELECT) are ' +
      'unaffected.', LVerdict.Offender);

  // OPTIONAL SECOND FACTOR: when the human configured a WriteToken, a write must
  // ALSO echo it as write_token. It does not close the same-user gap (the header
  // is honest about that), but it raises the bar from "flip one flag" to "read a
  // secret out of a file". No token configured (HostWriteToken empty) -> skipped.
  if (LVerdict.Kind = skWrite) and (AOptions.HostWriteToken <> '') and
     (AOptions.WriteToken <> AOptions.HostWriteToken) then
    raise EDbQueryRefused.Create(
      DB_REASON_WRITE_TOKEN + ': writes on this machine require a write_token ' +
      'that matches the WriteToken the USER configured under [' +
      DB_PERM_SECTION + '] in ' + DbPermissionsPath + '. Pass the exact token ' +
      'the user gave you as the write_token argument. The agent cannot read or ' +
      'guess it — ask the user for it. Reads (SELECT) are unaffected.',
      LVerdict.Offender);

  // KEY 2 (agent) + the mass guard, both already decided by the verdict.
  if not LVerdict.Allowed then
    raise EDbQueryRefused.Create(LVerdict.Reason, LVerdict.Offender);
end;

function DbRunQuery(const AConnection: TFDConnection; const ASql: string;
  const AOptions: TDbQueryOptions; out ARowsAffected: Integer): TDbQueryResult;
var
  LVerdict: TDbSqlVerdict;
  LQuery: TFDQuery;
  LMaxRows: Integer;
  LRow: TArray<string>;
  LNullRow: TArray<Boolean>;
  LIndex: Integer;
  LWatch: TStopwatch;
  LTimeout: Integer;
  LInReadOnlyTx: Boolean;
begin
  Result := Default(TDbQueryResult);
  ARowsAffected := -1;

  // GUARD 1 — the two-key + mass guard, refused before we ever touch the server.
  DbCheckWriteGuards(ASql, AOptions);
  // Re-classify locally to route read vs write execution below.
  LVerdict := DbClassifySql(ASql, AOptions.AllowWrite, AOptions.AllowUnscoped);

  LMaxRows := AOptions.MaxRows;
  if LMaxRows <= 0 then
    LMaxRows := DB_DEFAULT_MAX_ROWS;
  if LMaxRows > DB_CEILING_MAX_ROWS then
    LMaxRows := DB_CEILING_MAX_ROWS;   // GUARD 2 — the ceiling is not negotiable

  LTimeout := AOptions.TimeoutSeconds;
  if LTimeout <= 0 then
    LTimeout := DB_DEFAULT_TIMEOUT_SECONDS;

  LWatch := TStopwatch.StartNew;
  LQuery := TFDQuery.Create(nil);
  try
    LQuery.Connection := AConnection;
    LQuery.SQL.Text := ASql;
    // GUARD 3 — bound the wait.
    LQuery.ResourceOptions.CmdExecTimeout := LTimeout * 1000;

    if LVerdict.Kind <> skRead then
    begin
      // An explicitly-authorised write. No rows come back; report the damage.
      LQuery.ExecSQL;
      ARowsAffected := LQuery.RowsAffected;
      // Accountability: every executed write is recorded (observability, never a
      // gate — a logging failure cannot fail the write the user authorised).
      DbAuditWrite(AOptions.ConnectionName, ASql, ARowsAffected);
      Result.ElapsedMs := LWatch.ElapsedMilliseconds;
      Exit;
    end;

    // GUARD 1b — DEFENSE IN DEPTH beyond the static token guard. The token scan
    // cannot know that `select nextval('s')` or `select my_writing_func()` WRITES.
    // So we run the read inside a READ ONLY transaction: on databases that honour
    // it (PostgreSQL/Oracle issue SET TRANSACTION READ ONLY) the SERVER itself
    // refuses any write the function attempts. Best-effort — SQLite and some
    // drivers ignore the flag, which is why the tool description still warns that
    // a side-effect function can write. Never let starting the txn break a
    // legitimate read: the static guard already vetted this as a SELECT.
    LInReadOnlyTx := False;
    try
      AConnection.TxOptions.ReadOnly := True;
      AConnection.StartTransaction;
      LInReadOnlyTx := True;
    except
      // best-effort; the static guard already vetted this as a SELECT
    end;

    try
      // GUARD 2 — cap the fetch. FetchOptions.RecsMax bounds what the driver even
      // pulls over the wire, so a `select * from a_billion_rows` is cheap, not just
      // truncated after the fact. +1 so we can tell "exactly at the cap" from
      // "there was more".
      LQuery.FetchOptions.RecsMax := LMaxRows + 1;
      LQuery.FetchOptions.RecsSkip := 0;
      LQuery.Open;

      for LIndex := 0 to LQuery.FieldCount - 1 do
      begin
        Result.Columns := Result.Columns + [LQuery.Fields[LIndex].FieldName];
        Result.ColumnTypes := Result.ColumnTypes +
          [_FieldTypeName(LQuery.Fields[LIndex])];
      end;

      while not LQuery.Eof do
      begin
        if Result.RowCount >= LMaxRows then
        begin
          // We fetched the sentinel row: there IS more than the caller asked for.
          Result.Truncated := True;
          Break;
        end;
        SetLength(LRow, LQuery.FieldCount);
        SetLength(LNullRow, LQuery.FieldCount);
        for LIndex := 0 to LQuery.FieldCount - 1 do
        begin
          LNullRow[LIndex] := LQuery.Fields[LIndex].IsNull;
          LRow[LIndex] := _CellText(LQuery.Fields[LIndex]);
        end;
        Result.Rows := Result.Rows + [LRow];
        Result.Nulls := Result.Nulls + [LNullRow];
        Inc(Result.RowCount);
        LQuery.Next;
      end;
      Result.ElapsedMs := LWatch.ElapsedMilliseconds;
      // HOLE-3 DEFENCE: full-statement auditing. A writing FUNCTION inside a
      // SELECT (`select my_writing_func()`, `select nextval(...)`) passes the
      // read-only classifier and executes UN-GATED — it cannot be proven
      // side-effecting statically. So on a machine where the human ENABLED writes
      // (HostAllowsWrite), we record EVERY executed statement, reads included, so
      // a side-effecting SELECT still leaves an accountable trace. On a read-only
      // machine there is nothing to grant and this stays silent (no per-read
      // noise). Observability, never a gate — a logging failure cannot fail the
      // read (DbAuditWrite swallows its own errors).
      if AOptions.HostAllowsWrite then
        DbAuditWrite(AOptions.ConnectionName, ASql, Result.RowCount);
    finally
      // A read-only txn has nothing to commit; roll it back. Guarded — a failed
      // rollback must not mask the rows we already read.
      if LInReadOnlyTx and AConnection.InTransaction then
        try
          AConnection.Rollback;
        except
        end;
    end;
  finally
    LQuery.Free;
  end;
end;

end.
