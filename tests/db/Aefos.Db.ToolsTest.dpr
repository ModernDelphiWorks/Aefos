program Aefos.Db.ToolsTest;

{
  Headless suite for the DB MCP server (feat/ota-db-tools). Exit 0 = all passed.

  Successor to Aefos.Db.MetaProbe.dpr: the probe proved the MECHANISM was viable,
  this proves the SERVER is correct. It stands up a real SQLite database (PK, FK,
  composite index, nullable + not-null columns), points a real FDConnectionDefs.ini
  at it, and then exercises the actual product on three levels:

    PART 1  the SQL guard, in isolation — including the attacks that a naive
            "does it start with SELECT" check waves straight through.
    PART 2  the REAL TMCPServer with the REAL tools, driven with REAL JSON-RPC
            frames. Covers all four tools end to end, including that an INSERT is
            REFUSED by default and accepted only under allow_write.
    PART 3  the REAL SHIPPED .exe, spawned as a subprocess and spoken to over
            stdio — because everything in part 2 could pass while the transport
            that actually carries it in production is broken.

  Run: scripts\build-db-mcp.ps1 -Test
}

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  System.SysUtils,
  System.StrUtils,
  System.Classes,
  System.IOUtils,
  System.IniFiles,
  System.JSON,
  System.Generics.Collections,
  FireDAC.Stan.Intf,
  FireDAC.Stan.Def,
  FireDAC.Stan.Option,
  FireDAC.Stan.Error,
  FireDAC.Stan.Async,
  FireDAC.Phys,
  FireDAC.Phys.Intf,
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef,
  FireDAC.DApt,
  FireDAC.Comp.Client,
  Aefos.MCP.Types in '..\..\source\mcp\Core\Aefos.MCP.Types.pas',
  Aefos.MCP.IntentGuard in '..\..\source\mcp\Core\Aefos.MCP.IntentGuard.pas',
  Aefos.MCP.ReadOnlyTools in '..\..\source\mcp\Core\Aefos.MCP.ReadOnlyTools.pas',
  Aefos.MCP.FlowGuide in '..\..\source\mcp\Core\Aefos.MCP.FlowGuide.pas',
  Aefos.MCP.InspectorBridge in '..\..\source\mcp\Core\Aefos.MCP.InspectorBridge.pas',
  Aefos.MCP.Server in '..\..\source\mcp\Core\Aefos.MCP.Server.pas',
  Aefos.MCP.Transport.Stdio in '..\..\mcps\db\Aefos.MCP.Transport.Stdio.pas',
  Aefos.Db.Types in '..\..\mcps\db\Aefos.Db.Types.pas',
  Aefos.Db.SqlGuard in '..\..\mcps\db\Aefos.Db.SqlGuard.pas',
  Aefos.Db.Permissions in '..\..\mcps\db\Aefos.Db.Permissions.pas',
  Aefos.Db.Audit in '..\..\mcps\db\Aefos.Db.Audit.pas',
  Aefos.Db.Connections in '..\..\mcps\db\Aefos.Db.Connections.pas',
  Aefos.Db.Schema in '..\..\mcps\db\Aefos.Db.Schema.pas',
  Aefos.Db.Query in '..\..\mcps\db\Aefos.Db.Query.pas',
  Aefos.Db.Entity in '..\..\mcps\db\Aefos.Db.Entity.pas',
  Aefos.Db.Json in '..\..\mcps\db\Aefos.Db.Json.pas',
  Aefos.Db.Tools in '..\..\mcps\db\Aefos.Db.Tools.pas';

const
  CONN_NAME = 'AefosDbToolsTest';
  // A second, password-bearing def. It exists solely to prove the secret filter:
  // if this string ever appears in a tool payload, the filter is broken.
  SECRET_CONN_NAME = 'AefosDbToolsTestSecret';
  SECRET_PASSWORD  = 'super-secret-do-not-leak';

var
  GFailures: Integer = 0;
  GChecks: Integer = 0;
  GWorkDir: string;
  GIniPath: string;
  GRequestId: Integer = 0;

function CountSubstr(const AHaystack, ANeedle: string): Integer;
var
  LPos: Integer;
begin
  Result := 0;
  if ANeedle = '' then
    Exit;
  LPos := Pos(ANeedle, AHaystack);
  while LPos > 0 do
  begin
    Inc(Result);
    LPos := PosEx(ANeedle, AHaystack, LPos + Length(ANeedle));
  end;
end;

procedure Check(const AName: string; ACondition: Boolean; const ADetail: string);
begin
  Inc(GChecks);
  if ACondition then
    Writeln('  PASS  ', AName)
  else
  begin
    Writeln('  FAIL  ', AName, ' -> ', ADetail);
    Inc(GFailures);
  end;
end;

// ---------------------------------------------------------------------------
// Fixture: a database with the shapes a real introspection must survive.
// ---------------------------------------------------------------------------
procedure SeedDatabase(const ADbPath: string);
var
  LConn: TFDConnection;
begin
  LConn := TFDConnection.Create(nil);
  try
    LConn.DriverName := 'SQLite';
    LConn.Params.Database := ADbPath;
    LConn.LoginPrompt := False;
    LConn.Open;
    LConn.ExecSQL('create table CUSTOMER (' +
      ' CUS_ID integer primary key,' +
      ' CUS_NAME varchar(60) not null,' +
      ' CUS_EMAIL varchar(120))');
    LConn.ExecSQL('create table ORDERS (' +
      ' ORD_ID integer primary key,' +
      ' CUS_ID integer not null,' +
      ' ORD_TOTAL numeric(15,2),' +
      ' foreign key (CUS_ID) references CUSTOMER(CUS_ID))');
    LConn.ExecSQL('create index IDX_ORDERS_CUS on ORDERS (CUS_ID)');
    // The HIGH-bug fixture: columns whose raw names are NOT valid Delphi
    // identifiers. `type`/`end` are reserved words; `unit price` has a space;
    // `unit_price` collides with the sanitized form of `unit price`; `2nd`
    // starts with a digit; `notes` exercises the TBlob path. Before the fix the
    // generator emitted these RAW and the unit would not compile.
    LConn.ExecSQL('create table TRICKY (' +
      ' "id" integer primary key,' +
      ' "type" integer,' +
      ' "end" text,' +
      ' "unit price" numeric(15,2),' +
      ' "unit_price" numeric(15,2),' +
      ' "2nd" integer,' +
      ' "notes" blob)');
    LConn.ExecSQL('insert into CUSTOMER values (1, ''Ada'', ''ada@x.com'')');
    // CUS_EMAIL left NULL on purpose: the JSON must carry a real null, and an
    // LLM must be able to tell it apart from an empty string.
    LConn.ExecSQL('insert into CUSTOMER values (2, ''Grace'', null)');
    LConn.ExecSQL('insert into ORDERS values (10, 1, 99.50)');
    // A throwaway table for the mass-guard test: a table-wide DELETE will wipe
    // it, and CUSTOMER/ORDERS (read by later tests) stay untouched.
    LConn.ExecSQL('create table WIPE (ID integer primary key, V integer)');
    LConn.ExecSQL('insert into WIPE values (1, 10)');
    LConn.ExecSQL('insert into WIPE values (2, 20)');
  finally
    LConn.Free;
  end;
end;

// Writes the human KEY 1 into the test's override ini. AAllow=True -> writes
// enabled on "this machine" (as if the user set AllowWrite=1); False -> the
// default-off state (key set to 0).
procedure SetHostAllowWrite(const AAllow: Boolean);
var
  LIni: TIniFile;
begin
  LIni := TIniFile.Create(GDbPermissionsPathOverride);
  try
    LIni.WriteInteger(DB_PERM_SECTION, DB_PERM_ALLOWWRITE, Ord(AAllow));
    LIni.UpdateFile;
  finally
    LIni.Free;
  end;
end;

// Writes (or clears, when '') the optional out-of-band WriteToken second factor
// into the test's override ini — the human-only secret a write call must echo.
procedure SetHostWriteToken(const AToken: string);
var
  LIni: TIniFile;
begin
  LIni := TIniFile.Create(GDbPermissionsPathOverride);
  try
    LIni.WriteString(DB_PERM_SECTION, DB_PERM_WRITETOKEN, AToken);
    LIni.UpdateFile;
  finally
    LIni.Free;
  end;
end;

procedure WriteConnectionDef(const ADbPath: string);
var
  LDef: IFDStanConnectionDef;
begin
  FDManager.Close;
  FDManager.ConnectionDefFileName := GIniPath;
  FDManager.ConnectionDefFileAutoLoad := False;

  // The working def. Deliberately WITHOUT a password: for SQLite, FireDAC treats
  // Params.Password as the database ENCRYPTION KEY, and the stock sqlite3 driver
  // cannot do encryption — a password here makes every Open fail with
  // "-303 Capability is not supported". (Learned the hard way.)
  LDef := FDManager.ConnectionDefs.AddConnectionDef;
  LDef.Name := CONN_NAME;
  LDef.Params.DriverID := 'SQLite';
  LDef.Params.Database := ADbPath;
  LDef.MarkPersistent;

  // A SECOND def that DOES carry a password — the fixture for the secret filter.
  // It is never opened; it only has to be listed, and listed without its secret.
  LDef := FDManager.ConnectionDefs.AddConnectionDef;
  LDef.Name := SECRET_CONN_NAME;
  LDef.Params.DriverID := 'SQLite';
  LDef.Params.Database := TPath.Combine(GWorkDir, 'secret.sdb');
  LDef.Params.UserName := 'admin';
  LDef.Params.Password := SECRET_PASSWORD;
  LDef.MarkPersistent;

  FDManager.ConnectionDefs.Save;
  // Hand the file back to a cold state, exactly like a fresh process would find it.
  FDManager.Close;
  FDManager.ConnectionDefs.Clear;
end;

// ---------------------------------------------------------------------------
// PART 1 — the SQL guard.
// ---------------------------------------------------------------------------
procedure TestSqlGuard;

  procedure CheckRefused(const ALabel, ASql: string);
  var
    LVerdict: TDbSqlVerdict;
  begin
    LVerdict := DbClassifySql(ASql, False);
    Check(ALabel, not LVerdict.Allowed, 'was ALLOWED: ' + ASql);
  end;

  procedure CheckAllowed(const ALabel, ASql: string);
  var
    LVerdict: TDbSqlVerdict;
  begin
    LVerdict := DbClassifySql(ASql, False);
    Check(ALabel, LVerdict.Allowed and (LVerdict.Kind = skRead),
      'was REFUSED (' + LVerdict.Reason + '): ' + ASql);
  end;

  // Both write keys granted (allow_write, allow_unscoped=False): a tautological
  // WHERE must be flagged Unscoped and refused with the mass-guard reason.
  procedure CheckTautology(const ALabel, ASql: string);
  var
    LVerdict: TDbSqlVerdict;
  begin
    LVerdict := DbClassifySql(ASql, True, False);
    Check(ALabel + ' -> unscoped+refused',
      LVerdict.Unscoped and (not LVerdict.Allowed) and
      (Pos('db-unscoped-write-refused', LVerdict.Reason) > 0),
      'Unscoped=' + BoolToStr(LVerdict.Unscoped, True) +
      ' Allowed=' + BoolToStr(LVerdict.Allowed, True) +
      ' reason=' + LVerdict.Reason);
  end;

  // A real (row-selecting) WHERE must NOT be treated as a mass op: with both keys
  // it runs, and it is not flagged Unscoped.
  procedure CheckScoped(const ALabel, ASql: string);
  var
    LVerdict: TDbSqlVerdict;
  begin
    LVerdict := DbClassifySql(ASql, True, False);
    Check(ALabel + ' -> scoped (allowed, not unscoped)',
      LVerdict.Allowed and not LVerdict.Unscoped,
      'Unscoped=' + BoolToStr(LVerdict.Unscoped, True) +
      ' Allowed=' + BoolToStr(LVerdict.Allowed, True) +
      ' reason=' + LVerdict.Reason);
  end;

  // Malformed sql is rejected at the lexer level BEFORE the engine — even under
  // allow_write+allow_unscoped it must never be Allowed.
  procedure CheckMalformed(const ALabel, ASql: string);
  var
    LVerdict: TDbSqlVerdict;
  begin
    LVerdict := DbClassifySql(ASql, True, True);
    Check(ALabel + ' -> malformed+refused',
      (LVerdict.Kind = skMalformed) and (not LVerdict.Allowed) and
      (Pos('db-malformed-sql', LVerdict.Reason) > 0),
      'Kind=' + IntToStr(Ord(LVerdict.Kind)) +
      ' Allowed=' + BoolToStr(LVerdict.Allowed, True) +
      ' reason=' + LVerdict.Reason);
  end;

var
  LVerdict: TDbSqlVerdict;
begin
  Writeln('[part 1: the read-only SQL guard]');

  CheckAllowed('a plain SELECT runs', 'select * from CUSTOMER');
  CheckAllowed('a WITH ... SELECT runs',
    'with c as (select * from CUSTOMER) select * from c');
  CheckAllowed('a trailing semicolon is fine', 'select 1;');
  // The false-positive that a sloppy keyword scan would produce.
  CheckAllowed('a column named update_date is NOT a write',
    'select update_date, delete_flag from ORDERS');
  CheckAllowed('a write keyword inside a string literal is NOT a write',
    'select * from ORDERS where note = ''please delete this''');

  CheckRefused('INSERT is refused', 'insert into CUSTOMER values (3, ''x'', null)');
  CheckRefused('UPDATE is refused', 'update CUSTOMER set CUS_NAME = ''x''');
  CheckRefused('DELETE is refused', 'delete from CUSTOMER');
  CheckRefused('DROP is refused', 'drop table CUSTOMER');
  CheckRefused('TRUNCATE is refused', 'truncate table CUSTOMER');
  CheckRefused('ALTER is refused', 'alter table CUSTOMER add col int');
  CheckRefused('EXEC is refused', 'exec sp_who');
  // The three that a "starts with SELECT" check lets through.
  CheckRefused('a second statement smuggled after a SELECT is refused',
    'select 1; drop table CUSTOMER');
  CheckRefused('a data-modifying CTE is refused (starts with WITH!)',
    'with d as (delete from ORDERS returning *) select * from d');
  CheckRefused('SELECT ... INTO is refused (it writes a table)',
    'select * into CUSTOMER_COPY from CUSTOMER');
  CheckRefused('a write hidden behind a comment is refused',
    'select 1 -- harmless' + sLineBreak + '; drop table CUSTOMER');

  // allow_write is the ONLY door, and it must actually open.
  LVerdict := DbClassifySql('insert into CUSTOMER values (3, ''x'', null)', True);
  Check('allow_write:true lets an INSERT through', LVerdict.Allowed,
    'still refused: ' + LVerdict.Reason);

  // The refusal has to TELL the agent what to do, not just say no.
  LVerdict := DbClassifySql('delete from CUSTOMER', False);
  Check('the refusal names allow_write so the agent can self-correct',
    Pos('allow_write', LVerdict.Reason) > 0, LVerdict.Reason);

  // The MASS-OPERATION guard (allow_write granted, allow_unscoped NOT).
  LVerdict := DbClassifySql('delete from CUSTOMER', True, False);
  Check('a DELETE with no WHERE is unscoped and refused even with allow_write',
    (not LVerdict.Allowed) and LVerdict.Unscoped and
    (Pos('db-unscoped-write-refused', LVerdict.Reason) > 0), LVerdict.Reason);
  LVerdict := DbClassifySql('update CUSTOMER set CUS_NAME=''x''', True, False);
  Check('an UPDATE with no WHERE is unscoped and refused', LVerdict.Unscoped and
    not LVerdict.Allowed, LVerdict.Reason);
  LVerdict := DbClassifySql('truncate table CUSTOMER', True, False);
  Check('TRUNCATE is treated as unscoped and refused', LVerdict.Unscoped and
    not LVerdict.Allowed, LVerdict.Reason);

  // The escape hatch opens — and ONLY it.
  LVerdict := DbClassifySql('delete from CUSTOMER', True, True);
  Check('allow_unscoped:true lets a table-wide DELETE through', LVerdict.Allowed,
    'still refused: ' + LVerdict.Reason);

  // A REAL WHERE must not be a false positive.
  LVerdict := DbClassifySql('update CUSTOMER set CUS_NAME=''x'' where CUS_ID=2',
    True, False);
  Check('a scoped UPDATE (real WHERE) is NOT unscoped',
    LVerdict.Allowed and not LVerdict.Unscoped, LVerdict.Reason);
  LVerdict := DbClassifySql('delete from CUSTOMER where CUS_ID=1', True, False);
  Check('a scoped DELETE (real WHERE) is NOT unscoped', LVerdict.Allowed, '');

  // A WHERE buried in a SUBQUERY does not scope the outer UPDATE — that updates
  // every row, so it must still be treated as unscoped.
  LVerdict := DbClassifySql(
    'update CUSTOMER set CUS_NAME=(select max(CUS_NAME) from ORDERS where CUS_ID=1)',
    True, False);
  Check('a WHERE only inside a subquery does NOT scope the UPDATE',
    LVerdict.Unscoped and not LVerdict.Allowed, LVerdict.Reason);

  // A `where` inside a string literal must not fool the detector.
  LVerdict := DbClassifySql('update CUSTOMER set CUS_NAME=''delete where all''',
    True, False);
  Check('a `where` inside a string literal does not count as a WHERE clause',
    LVerdict.Unscoped and not LVerdict.Allowed, LVerdict.Reason);

  // INSERT is a write but NOT a mass overwrite — it is not unscoped-guarded.
  LVerdict := DbClassifySql('insert into CUSTOMER values (5, ''y'', null)',
    True, False);
  Check('an INSERT is not caught by the mass guard',
    LVerdict.Allowed and not LVerdict.Unscoped, LVerdict.Reason);

  // -------------------------------------------------------------------------
  // GUARD-HOLE FIX 1: a TAUTOLOGICAL WHERE (always-true) is table-wide and must
  // be treated as unscoped — exactly like no WHERE. Before the fix `WHERE 1=1`
  // slipped through the mass guard with only two keys and could wipe a table.
  // -------------------------------------------------------------------------
  CheckTautology('DELETE WHERE 1=1', 'delete from CUSTOMER where 1=1');
  CheckTautology('DELETE WHERE 1 = 1 (spaced)', 'delete from CUSTOMER where 1 = 1');
  CheckTautology('UPDATE WHERE 1=1',
    'update CUSTOMER set CUS_NAME=''x'' where 1=1');
  CheckTautology('WHERE 7=7 (N=N constant equality)',
    'delete from CUSTOMER where 7 = 7');
  CheckTautology('WHERE 1<>2 (always-true inequality)',
    'delete from CUSTOMER where 1 <> 2');
  CheckTautology('WHERE 1<2 (always-true comparison)',
    'delete from CUSTOMER where 1 < 2');
  CheckTautology('WHERE 2>1 (always-true comparison)',
    'delete from CUSTOMER where 2 > 1');
  CheckTautology('WHERE true (bare boolean)',
    'delete from CUSTOMER where true');
  CheckTautology('WHERE 1 (bare truthy literal)',
    'delete from CUSTOMER where 1');
  CheckTautology('WHERE (1=1) (parenthesised)',
    'delete from CUSTOMER where (1=1)');
  CheckTautology('WHERE ((1=1)) (double-parenthesised)',
    'delete from CUSTOMER where ((1=1))');
  CheckTautology('WHERE ''a''=''a'' (string tautology, literals erased)',
    'delete from CUSTOMER where ''a'' = ''a''');
  CheckTautology('WHERE CUS_ID=1 OR 1=1 (OR-ed always-true disjunct)',
    'delete from CUSTOMER where CUS_ID = 1 or 1=1');
  CheckTautology('UPDATE ... WHERE 1=1 RETURNING (predicate before clause)',
    'update CUSTOMER set CUS_NAME=''x'' where 1=1 returning CUS_ID');

  // The mirror: a REAL predicate must NOT be swept up as a tautology.
  CheckScoped('WHERE CUS_ID=1 (a genuine filter)',
    'delete from CUSTOMER where CUS_ID = 1');
  CheckScoped('WHERE 1=1 AND CUS_ID=1 (AND narrows it — scoped)',
    'update CUSTOMER set CUS_NAME=''x'' where 1=1 and CUS_ID = 1');
  CheckScoped('WHERE 1=2 (always-false is not a mass op, deletes nothing)',
    'delete from CUSTOMER where 1 = 2');
  CheckScoped('WHERE CUS_ID>0 (constant on one side, column on the other)',
    'delete from CUSTOMER where CUS_ID > 0');
  CheckScoped('WHERE CUS_ID IS NOT NULL (column predicate)',
    'update CUSTOMER set CUS_NAME=''x'' where CUS_ID is not null');

  // -------------------------------------------------------------------------
  // GUARD-HOLE FIX 2: MALFORMED sql is rejected BEFORE it reaches the engine
  // (the GDB-crash defense). None of these ever touches a driver.
  // -------------------------------------------------------------------------
  CheckMalformed('unterminated string literal',
    'select * from CUSTOMER where CUS_NAME = ''oops');
  CheckMalformed('unterminated quoted identifier',
    'select "col from CUSTOMER');
  CheckMalformed('unterminated block comment',
    'select 1 /* never closed');
  CheckMalformed('unbalanced parentheses (never closed)',
    'select * from CUSTOMER where (CUS_ID = 1');
  CheckMalformed('unbalanced parentheses (stray close)',
    'select * from CUSTOMER)');
  CheckMalformed('an embedded NUL control character',
    'select 1' + #0 + ' from CUSTOMER');
  CheckMalformed('pathologically deep paren nesting',
    'select ' + StringOfChar('(', 80) + '1' + StringOfChar(')', 80));
  // A legitimately nested, balanced query is NOT malformed.
  CheckAllowed('a balanced nested SELECT is well-formed',
    'select * from CUSTOMER where CUS_ID in (select CUS_ID from ORDERS)');

  // -------------------------------------------------------------------------
  // GUARD-HOLE FIX 3: an UNSCOPED data-modifying CTE. A read-shaped statement
  // whose inner DELETE/UPDATE has no WHERE (or a tautological one) is table-wide
  // and must need the THIRD key — exactly like a top-level unscoped write. The
  // inner write is nested in the read's parentheses, so the depth-0 top-level
  // extractor never saw it; that was the hole.
  // -------------------------------------------------------------------------
  CheckRefused('an unscoped data-modifying CTE is still refused by default',
    'with d as (delete from ORDERS returning *) select * from d');
  LVerdict := DbClassifySql(
    'with d as (delete from ORDERS returning *) select * from d', True, False);
  Check('an unscoped CTE-DELETE is flagged Unscoped and refused (needs 3rd key)',
    LVerdict.Unscoped and (not LVerdict.Allowed) and
    (Pos('db-unscoped-write-refused', LVerdict.Reason) > 0), LVerdict.Reason);
  LVerdict := DbClassifySql(
    'with u as (update ORDERS set ORD_TOTAL=0 returning *) select * from u',
    True, False);
  Check('an unscoped CTE-UPDATE is flagged Unscoped and refused',
    LVerdict.Unscoped and not LVerdict.Allowed, LVerdict.Reason);
  LVerdict := DbClassifySql(
    'with d as (delete from ORDERS where 1=1 returning *) select * from d',
    True, False);
  Check('a tautological-WHERE CTE-DELETE is flagged Unscoped and refused',
    LVerdict.Unscoped and not LVerdict.Allowed, LVerdict.Reason);
  // The escape hatch opens it — and only it.
  LVerdict := DbClassifySql(
    'with d as (delete from ORDERS returning *) select * from d', True, True);
  Check('allow_unscoped:true lets the unscoped CTE-write through',
    LVerdict.Allowed, LVerdict.Reason);
  // A SCOPED CTE-write (a real inner WHERE) runs with just the two write keys.
  LVerdict := DbClassifySql(
    'with d as (delete from ORDERS where ORD_ID=10 returning *) select * from d',
    True, False);
  Check('a scoped CTE-DELETE (real inner WHERE) is allowed with two keys',
    LVerdict.Allowed and not LVerdict.Unscoped, LVerdict.Reason);
  LVerdict := DbClassifySql(
    'with u as (update ORDERS set ORD_TOTAL=0 where ORD_ID=10 returning *) ' +
    'select * from u', True, False);
  Check('a scoped CTE-UPDATE (real inner WHERE) is allowed with two keys',
    LVerdict.Allowed and not LVerdict.Unscoped, LVerdict.Reason);

  // -------------------------------------------------------------------------
  // GUARD-HOLE FIX 4: MERGE is a mass write. A MERGE with no restricting ON (or a
  // tautological ON) is table-wide and needs the third key; a MERGE with a real
  // column-referencing ON is scoped. (SQLite has no MERGE, so this is a
  // pure-classifier test — it never touches a driver.)
  // -------------------------------------------------------------------------
  CheckRefused('a MERGE is refused by default (read-only guard)',
    'merge into ORDERS t using SRC s on t.ORD_ID=s.ORD_ID ' +
    'when matched then delete');
  LVerdict := DbClassifySql(
    'merge into ORDERS t using SRC s on 1=1 when matched then delete', True, False);
  Check('a MERGE with a tautological ON is Unscoped and refused (needs 3rd key)',
    LVerdict.Unscoped and (not LVerdict.Allowed) and
    (Pos('db-unscoped-write-refused', LVerdict.Reason) > 0), LVerdict.Reason);
  LVerdict := DbClassifySql(
    'merge into ORDERS t using SRC s when matched then delete', True, False);
  Check('a MERGE with NO ON condition is Unscoped and refused',
    LVerdict.Unscoped and not LVerdict.Allowed, LVerdict.Reason);
  LVerdict := DbClassifySql(
    'merge into ORDERS t using SRC s on 1=1 when matched then delete', True, True);
  Check('allow_unscoped:true lets a table-wide MERGE through',
    LVerdict.Allowed, LVerdict.Reason);
  LVerdict := DbClassifySql(
    'merge into ORDERS t using SRC s on t.ORD_ID=s.ORD_ID ' +
    'when matched then delete', True, False);
  Check('a scoped MERGE (real column ON) is allowed with two keys',
    LVerdict.Allowed and not LVerdict.Unscoped, LVerdict.Reason);
  Writeln;
end;

// ---------------------------------------------------------------------------
// The connect-timeout mechanism. A true network hang cannot be reproduced on a
// box without a network driver's client library installed (a missing libpq/
// libmysql fails fast, it does not hang) — so this proves the BOUNDED-open path
// still yields a working connection (the thread handshake does not break the
// happy path) and that disabling the bound also works. See the final report for
// the honest note on the firing path.
// ---------------------------------------------------------------------------
procedure TestConnectTimeout(const AIniPath: string);
var
  LConns: TDbConnections;
  LConn: TFDConnection;
begin
  Writeln('[connect timeout - bounded open still returns a live connection]');

  LConns := TDbConnections.Create(AIniPath);
  try
    LConns.ConnectTimeoutSeconds := 5;   // bounded: opens on a worker thread
    LConn := nil;
    try
      LConn := LConns.Open(CONN_NAME);
      Check('a bounded open returns a connected TFDConnection',
        Assigned(LConn) and LConn.Connected, 'not connected');
      Check('the bounded connection actually works (a query runs)',
        Assigned(LConn) and (LConn.ExecSQLScalar('select 1') = 1), 'query failed');
    finally
      LConn.Free;
    end;

    LConns.ConnectTimeoutSeconds := 0;   // disabled: inline open
    LConn := nil;
    try
      LConn := LConns.Open(CONN_NAME);
      Check('an unbounded (timeout=0) open also connects',
        Assigned(LConn) and LConn.Connected, 'not connected');
    finally
      LConn.Free;
    end;
  finally
    LConns.Free;
  end;
  Writeln;
end;

// ---------------------------------------------------------------------------
// PART 2 — the real server, driven with real JSON-RPC frames.
// ---------------------------------------------------------------------------

// Sends one tools/call and returns the tool's TEXT payload. AIsError reports
// whether the server answered with a JSON-RPC error instead.
function CallTool(const AServer: TMCPServer; const AName: string;
  const AArgs: TJSONObject; out AIsError: Boolean;
  out AErrorMessage: string): string;
var
  LRequest, LParams: TJSONObject;
  LResponse, LError, LResult, LStructured: TJSONObject;
  LParsed: TJSONValue;
  LFrame: string;
begin
  Result := '';
  AIsError := False;
  AErrorMessage := '';
  Inc(GRequestId);

  LParams := TJSONObject.Create;
  LParams.AddPair('name', AName);
  if Assigned(AArgs) then
    LParams.AddPair('arguments', AArgs);

  LRequest := TJSONObject.Create;
  try
    LRequest.AddPair('jsonrpc', '2.0');
    LRequest.AddPair('id', TJSONNumber.Create(GRequestId));
    LRequest.AddPair('method', 'tools/call');
    LRequest.AddPair('params', LParams);
    LFrame := LRequest.ToJSON;
  finally
    LRequest.Free;
  end;

  LParsed := TJSONObject.ParseJSONValue(AServer.DispatchInspectorFrame(LFrame));
  if not (LParsed is TJSONObject) then
  begin
    AIsError := True;
    AErrorMessage := 'unparseable response frame';
    Exit;
  end;
  try
    LResponse := TJSONObject(LParsed);
    LError := LResponse.GetValue('error') as TJSONObject;
    if Assigned(LError) then
    begin
      AIsError := True;
      AErrorMessage := LError.GetValue<string>('message', '');
      Exit;
    end;
    LResult := LResponse.GetValue('result') as TJSONObject;
    if not Assigned(LResult) then
    begin
      AIsError := True;
      AErrorMessage := 'no result in response';
      Exit;
    end;
    LStructured := LResult.GetValue('structuredContent') as TJSONObject;
    if Assigned(LStructured) then
      Result := LStructured.GetValue<string>('content', '');
  finally
    LParsed.Free;
  end;
end;

function CallToolOk(const AServer: TMCPServer; const AName: string;
  const AArgs: TJSONObject): string;
var
  LIsError: Boolean;
  LMessage: string;
begin
  Result := CallTool(AServer, AName, AArgs, LIsError, LMessage);
  if LIsError then
  begin
    Writeln('  FAIL  ', AName, ' returned an error -> ', LMessage);
    Inc(GFailures);
    Inc(GChecks);
    Result := '';
  end;
end;

// Runs a scalar `select count(*)` through the tool and returns the number.
function CountRows(const AServer: TMCPServer; const ATable: string): Integer;
var
  LArgs: TJSONObject;
  LText: string;
  LJson: TJSONObject;
  LRows, LRow: TJSONArray;
begin
  Result := -1;
  LArgs := TJSONObject.Create;
  LArgs.AddPair('connection_name', CONN_NAME);
  LArgs.AddPair('sql', 'select count(*) as N from ' + ATable);
  LText := CallToolOk(AServer, 'db_run_query', LArgs);
  LJson := TJSONObject.ParseJSONValue(LText) as TJSONObject;
  if not Assigned(LJson) then
    Exit;
  try
    LRows := LJson.GetValue('rows') as TJSONArray;
    if Assigned(LRows) and (LRows.Count = 1) then
    begin
      LRow := LRows.Items[0] as TJSONArray;
      Result := StrToIntDef((LRow.Items[0] as TJSONString).Value, -1);
    end;
  finally
    LJson.Free;
  end;
end;

// Sends a db_run_query and returns whether it was refused + the message.
function TryWrite(const AServer: TMCPServer; const ASql: string;
  const AAllowWrite, AAllowUnscoped: Boolean; out AMessage: string): Boolean;
var
  LArgs: TJSONObject;
  LIsError: Boolean;
begin
  LArgs := TJSONObject.Create;
  LArgs.AddPair('connection_name', CONN_NAME);
  LArgs.AddPair('sql', ASql);
  if AAllowWrite then
    LArgs.AddPair('allow_write', TJSONBool.Create(True));
  if AAllowUnscoped then
    LArgs.AddPair('allow_unscoped', TJSONBool.Create(True));
  CallTool(AServer, 'db_run_query', LArgs, LIsError, AMessage);
  Result := not LIsError;   // True = the write was accepted
end;

function Args1(const AName, AValue: string): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair(AName, AValue);
end;

procedure TestListConnections(const AServer: TMCPServer);
var
  LText: string;
  LJson: TJSONObject;
  LList: TJSONArray;
  LFirst, LSecret, LParams: TJSONObject;
  LIndex: Integer;
begin
  Writeln('[part 2a: db_list_connections]');
  LText := CallToolOk(AServer, 'db_list_connections', nil);
  LJson := TJSONObject.ParseJSONValue(LText) as TJSONObject;
  try
    Check('the tool answers JSON', Assigned(LJson), LText);
    if not Assigned(LJson) then
      Exit;
    LList := LJson.GetValue('connections') as TJSONArray;
    Check('both configured connections are listed',
      Assigned(LList) and (LList.Count = 2), LText);
    if not Assigned(LList) then
      Exit;

    LFirst := nil;
    for LIndex := 0 to LList.Count - 1 do
      if (LList.Items[LIndex] as TJSONObject).GetValue<string>('name', '')
           = CONN_NAME then
        LFirst := LList.Items[LIndex] as TJSONObject;
    Check('the working connection is reported by name', Assigned(LFirst), LText);
    if Assigned(LFirst) then
    begin
      Check('it reports the DriverID',
        LFirst.GetValue<string>('driver_id', '') = 'SQLite', LText);
      Check('it reports the database',
        LFirst.GetValue<string>('database', '') <> '', LText);
    end;

    // THE security check. One of these defs HAS a password, and a user_name that
    // we DO surface — so this proves the filter is selective, not just that the
    // payload happens to be short.
    Check('the user_name of the secret def IS surfaced (so the filter is real)',
      Pos('admin', LText) > 0, LText);
    Check('the password NEVER leaks into the payload',
      (Pos(SECRET_PASSWORD, LText) = 0) and (Pos('assword', LText) = 0), LText);

    // The `params` object is the LIVE use of the secret filter (DbIsSecretParam).
    // Find the secret def and prove its params surface a non-secret but not the
    // password key — the filter runs on the exact object the agent reads.
    LSecret := nil;
    for LIndex := 0 to LList.Count - 1 do
      if (LList.Items[LIndex] as TJSONObject).GetValue<string>('name', '')
           = SECRET_CONN_NAME then
        LSecret := LList.Items[LIndex] as TJSONObject;
    Check('the secret def is listed', Assigned(LSecret), LText);
    if Assigned(LSecret) then
    begin
      LParams := LSecret.GetValue('params') as TJSONObject;
      Check('the def exposes a filtered params object', Assigned(LParams), LText);
      if Assigned(LParams) then
      begin
        Check('params surfaces a non-secret key (DriverID)',
          LParams.GetValue('DriverID') <> nil, LParams.ToJSON);
        Check('params does NOT carry the Password key',
          (LParams.GetValue('Password') = nil) and
          (LParams.GetValue('password') = nil), LParams.ToJSON);
      end;
    end;
  finally
    LJson.Free;
  end;
  Writeln;
end;

procedure TestDescribeSchema(const AServer: TMCPServer);
var
  LText: string;
  LJson, LTable, LFk, LColumn: TJSONObject;
  LTables, LColumns, LFks, LPk: TJSONArray;
  LIndex: Integer;
  LName: string;
  LOrders, LCustomer: TJSONObject;
  LEmail, LNameCol: TJSONObject;
begin
  Writeln('[part 2b: db_describe_schema]');
  LText := CallToolOk(AServer, 'db_describe_schema', Args1('connection_name', CONN_NAME));
  LJson := TJSONObject.ParseJSONValue(LText) as TJSONObject;
  try
    Check('the tool answers JSON', Assigned(LJson), LText);
    if not Assigned(LJson) then
      Exit;
    LTables := LJson.GetValue('tables') as TJSONArray;
    Check('the tables are described',
      Assigned(LTables) and (LTables.Count >= 2),
      LText);
    if not Assigned(LTables) then
      Exit;

    LOrders := nil;
    LCustomer := nil;
    for LIndex := 0 to LTables.Count - 1 do
    begin
      LTable := LTables.Items[LIndex] as TJSONObject;
      LName := LTable.GetValue<string>('name', '');
      if SameText(LName, 'ORDERS') then
        LOrders := LTable
      else if SameText(LName, 'CUSTOMER') then
        LCustomer := LTable;
    end;
    Check('CUSTOMER is present', Assigned(LCustomer), LText);
    Check('ORDERS is present', Assigned(LOrders), LText);
    if not (Assigned(LCustomer) and Assigned(LOrders)) then
      Exit;

    // Columns + the nullability that the entity generator depends on. This is
    // the bit that comes out of a bitmask: if the bit test were wrong, EVERY
    // column would be nullable (or none would) and the entity would be garbage.
    LColumns := LCustomer.GetValue('columns') as TJSONArray;
    Check('CUSTOMER has 3 columns',
      Assigned(LColumns) and (LColumns.Count = 3), LText);
    LNameCol := nil;
    LEmail := nil;
    for LIndex := 0 to LColumns.Count - 1 do
    begin
      LColumn := LColumns.Items[LIndex] as TJSONObject;
      if SameText(LColumn.GetValue<string>('name', ''), 'CUS_NAME') then
        LNameCol := LColumn
      else if SameText(LColumn.GetValue<string>('name', ''), 'CUS_EMAIL') then
        LEmail := LColumn;
    end;
    Check('a NOT NULL column reports nullable=false',
      Assigned(LNameCol) and not LNameCol.GetValue<Boolean>('nullable', True),
      LText);
    Check('a nullable column reports nullable=true',
      Assigned(LEmail) and LEmail.GetValue<Boolean>('nullable', False), LText);
    Check('a varchar reports its size',
      Assigned(LNameCol) and (LNameCol.GetValue<Integer>('size', 0) = 60), LText);

    // Primary key.
    LPk := LCustomer.GetValue('primary_key') as TJSONArray;
    Check('CUSTOMER''s primary key is CUS_ID',
      Assigned(LPk) and (LPk.Count = 1) and
      SameText((LPk.Items[0] as TJSONString).Value, 'CUS_ID'), LText);

    // The PK column must be reported NOT nullable even though SQLite calls a
    // rowid-alias key nullable — an LLM reading nullable:true on a PK would
    // generate a wrong entity and wrong SQL.
    LColumn := nil;
    for LIndex := 0 to LColumns.Count - 1 do
      if SameText((LColumns.Items[LIndex] as TJSONObject)
           .GetValue<string>('name', ''), 'CUS_ID') then
        LColumn := LColumns.Items[LIndex] as TJSONObject;
    Check('the primary-key column is reported NOT nullable',
      Assigned(LColumn) and not LColumn.GetValue<Boolean>('nullable', True),
      LText);

    // The foreign key, WITH the referenced table and column — the two-step read.
    LFks := LOrders.GetValue('foreign_keys') as TJSONArray;
    Check('ORDERS has one foreign key',
      Assigned(LFks) and (LFks.Count = 1), LText);
    if Assigned(LFks) and (LFks.Count = 1) then
    begin
      LFk := LFks.Items[0] as TJSONObject;
      Check('the FK names its own column (CUS_ID)',
        ((LFk.GetValue('columns') as TJSONArray).Items[0] as TJSONString).Value
          = 'CUS_ID', LText);
      Check('the FK names the REFERENCED table (CUSTOMER)',
        SameText(LFk.GetValue<string>('ref_table', ''), 'CUSTOMER'), LText);
      Check('the FK names the REFERENCED column (CUS_ID)',
        ((LFk.GetValue('ref_columns') as TJSONArray).Items[0] as TJSONString).Value
          = 'CUS_ID', LText);
    end;

    Check('the index on ORDERS is reported',
      Pos('IDX_ORDERS_CUS', LText) > 0, LText);
  finally
    LJson.Free;
  end;
  Writeln;
end;

procedure TestRunQuery(const AServer: TMCPServer);
var
  LText, LMessage: string;
  LJson: TJSONObject;
  LArgs: TJSONObject;
  LRows: TJSONArray;
  LRow: TJSONArray;
  LIsError: Boolean;
  LIndex: Integer;
  LSawNull: Boolean;
begin
  Writeln('[part 2c: db_run_query]');

  // A read works.
  LArgs := TJSONObject.Create;
  LArgs.AddPair('connection_name', CONN_NAME);
  LArgs.AddPair('sql', 'select CUS_ID, CUS_NAME, CUS_EMAIL from CUSTOMER order by CUS_ID');
  LText := CallToolOk(AServer, 'db_run_query', LArgs);
  LJson := TJSONObject.ParseJSONValue(LText) as TJSONObject;
  try
    Check('a SELECT returns rows', Assigned(LJson), LText);
    if Assigned(LJson) then
    begin
      LRows := LJson.GetValue('rows') as TJSONArray;
      Check('both customers come back',
        Assigned(LRows) and (LRows.Count = 2), LText);
      Check('row_count is reported',
        LJson.GetValue<Integer>('row_count', -1) = 2, LText);
      Check('truncated is false for a small result',
        not LJson.GetValue<Boolean>('truncated', True), LText);
      // A NULL must be a JSON null, not ''.
      LSawNull := False;
      if Assigned(LRows) then
        for LIndex := 0 to LRows.Count - 1 do
        begin
          LRow := LRows.Items[LIndex] as TJSONArray;
          if LRow.Items[2] is TJSONNull then
            LSawNull := True;
        end;
      Check('a NULL cell is a real JSON null (not an empty string)',
        LSawNull, LText);
    end;
  finally
    LJson.Free;
  end;

  // THE guard, through the whole stack: an INSERT must be REFUSED by default.
  LArgs := TJSONObject.Create;
  LArgs.AddPair('connection_name', CONN_NAME);
  LArgs.AddPair('sql', 'insert into CUSTOMER values (99, ''Mallory'', null)');
  LText := CallTool(AServer, 'db_run_query', LArgs, LIsError, LMessage);
  // Assert on the REFUSAL's own wording, not merely that "an error happened" —
  // a bare LIsError check passes for any reason at all (a broken connection once
  // made this very check pass green while the guard was never even consulted).
  Check('an INSERT is REFUSED by default (read-only guard)',
    LIsError and (Pos('read-only', LMessage) > 0),
    'expected a read-only refusal, got: ' + LMessage + LText);
  Check('the refusal explains allow_write',
    LIsError and (Pos('allow_write', LMessage) > 0), LMessage);

  // ...and it really did not run.
  LArgs := TJSONObject.Create;
  LArgs.AddPair('connection_name', CONN_NAME);
  LArgs.AddPair('sql', 'select count(*) as N from CUSTOMER');
  LText := CallToolOk(AServer, 'db_run_query', LArgs);
  Check('the refused INSERT really did not touch the database',
    Pos('"2"', LText) > 0, LText);

  // The row cap.
  LArgs := TJSONObject.Create;
  LArgs.AddPair('connection_name', CONN_NAME);
  LArgs.AddPair('sql', 'select * from CUSTOMER');
  LArgs.AddPair('max_rows', TJSONNumber.Create(1));
  LText := CallToolOk(AServer, 'db_run_query', LArgs);
  LJson := TJSONObject.ParseJSONValue(LText) as TJSONObject;
  try
    Check('max_rows caps the result',
      Assigned(LJson) and (LJson.GetValue<Integer>('row_count', -1) = 1), LText);
    Check('and the cap is reported honestly as truncated:true',
      Assigned(LJson) and LJson.GetValue<Boolean>('truncated', False), LText);
  finally
    LJson.Free;
  end;

  // The explicit opt-in really is a door.
  LArgs := TJSONObject.Create;
  LArgs.AddPair('connection_name', CONN_NAME);
  LArgs.AddPair('sql', 'insert into CUSTOMER values (99, ''Mallory'', null)');
  LArgs.AddPair('allow_write', TJSONBool.Create(True));
  LText := CallToolOk(AServer, 'db_run_query', LArgs);
  Check('allow_write:true performs the INSERT and reports rows_affected',
    Pos('"rows_affected"', LText) > 0, LText);

  // Prove the row ACTUALLY landed — a 0-row INSERT would also carry a
  // rows_affected key, so the key alone is not evidence the write happened.
  LArgs := TJSONObject.Create;
  LArgs.AddPair('connection_name', CONN_NAME);
  LArgs.AddPair('sql', 'select count(*) as N from CUSTOMER');
  LText := CallToolOk(AServer, 'db_run_query', LArgs);
  Check('the authorised INSERT really added the row (count went 2 -> 3)',
    Pos('"3"', LText) > 0, LText);

  // A bad connection name must teach, not just fail.
  LArgs := TJSONObject.Create;
  LArgs.AddPair('connection_name', 'NoSuchConnection');
  LArgs.AddPair('sql', 'select 1');
  LText := CallTool(AServer, 'db_run_query', LArgs, LIsError, LMessage);
  Check('an unknown connection is an actionable error',
    LIsError and (Pos(CONN_NAME, LMessage) > 0), LMessage);
  Writeln;
end;

procedure TestTableToEntity(const AServer: TMCPServer);
var
  LSource, LMessage: string;
  LArgs: TJSONObject;
  LIsError: Boolean;
begin
  Writeln('[part 2d: db_table_to_entity]');
  LArgs := TJSONObject.Create;
  LArgs.AddPair('connection_name', CONN_NAME);
  LArgs.AddPair('table', 'ORDERS');
  LSource := CallToolOk(AServer, 'db_table_to_entity', LArgs);

  Check('it emits a unit', Pos('unit Model.Orders;', LSource) > 0, LSource);
  Check('it emits the class', Pos('TOrders = class', LSource) > 0, LSource);

  // The Janus decoration — every one of these is a REAL attribute from
  // MetaDbDiff.Mapping.Attributes, mirrored from the shipped example entity.
  Check('[Entity] is emitted', Pos('[Entity]', LSource) > 0, LSource);
  Check('[Table] names the real table',
    Pos('[Table(''ORDERS'', '''')]', LSource) > 0, LSource);
  Check('[PrimaryKey] carries the real PK column',
    Pos('[PrimaryKey(''ORD_ID''', LSource) > 0, LSource);
  Check('[Column] maps a column to its ftXxx',
    Pos('[Column(''ORD_ID'', ftInteger)]', LSource) > 0, LSource);
  Check('a NOT NULL column gets [Restrictions([TRestriction.NotNull])]',
    Pos('[Restrictions([TRestriction.NotNull])]', LSource) > 0, LSource);
  Check('[ForeignKey] rides on the SCALAR column and names the referenced table',
    Pos('[ForeignKey(''FK_0'', ''CUS_ID'', ''CUSTOMER'', ''CUS_ID'')]', LSource) > 0,
    LSource);
  Check('[Association] rides on the navigation property',
    Pos('[Association(TMultiplicity.OneToOne, ''CUS_ID'', ''CUSTOMER'', ''CUS_ID'')]',
      LSource) > 0, LSource);
  Check('the navigation property is a TCustomer object',
    Pos('property objCustomer: TCustomer', LSource) > 0, LSource);
  Check('a nullable column is wrapped in Nullable<T>',
    Pos('Nullable<Double>', LSource) > 0, LSource);
  // A PRIMARY KEY is never nullable, whatever the driver claims. SQLite reports
  // `ORD_ID integer primary key` as nullable (rowid alias), which once produced
  // an entity keyed on Nullable<Integer>.
  Check('the primary key is NOT wrapped in Nullable<T>',
    (Pos('property ORD_ID: Integer', LSource) > 0) and
    (Pos('FORD_ID: Nullable<', LSource) = 0), LSource);
  Check('the mandatory registration is emitted',
    Pos('TRegisterClass.RegisterEntity(TOrders);', LSource) > 0, LSource);
  Check('the referenced entity''s unit is in the uses clause',
    Pos('Model.Customer,', LSource) > 0, LSource);
  Check('the attribute unit is in the uses clause',
    Pos('MetaDbDiff.Mapping.Attributes,', LSource) > 0, LSource);
  // Honesty: identity strategy is NOT knowable from metadata, so it must be
  // flagged rather than guessed.
  Check('the undecidable identity strategy is flagged as a TODO',
    Pos('TODO', LSource) > 0, LSource);
  // The FK owner must NOT also carry an [Association] on the scalar — that is
  // the EInvalidCast trap in Janus.
  Check('the scalar FK column does not carry [Association]',
    Pos('[Association(TMultiplicity.OneToOne, ''CUS_ID'', ''CUSTOMER'', ''CUS_ID'')]' +
      sLineBreak + '    property CUS_ID', LSource) = 0, LSource);

  // A table name the agent invented must be corrected, not silently turned into
  // an empty class that would compile and be worse than an error.
  LArgs := TJSONObject.Create;
  LArgs.AddPair('connection_name', CONN_NAME);
  LArgs.AddPair('table', 'NO_SUCH_TABLE');
  LSource := CallTool(AServer, 'db_table_to_entity', LArgs, LIsError, LMessage);
  Check('a hallucinated table name is an actionable error',
    LIsError and (Pos('db_describe_schema', LMessage) > 0), LMessage);

  // Case-insensitive resolution: `orders` must still find ORDERS.
  LArgs := TJSONObject.Create;
  LArgs.AddPair('connection_name', CONN_NAME);
  LArgs.AddPair('table', 'orders');
  LSource := CallToolOk(AServer, 'db_table_to_entity', LArgs);
  Check('a lowercase table name still resolves',
    Pos('TOrders = class', LSource) > 0, LSource);
  Writeln;
end;

// The HIGH-bug regression. Generates an entity for a REAL table whose columns
// are reserved words / have spaces / collide / start with a digit, asserts the
// identifiers were sanitized, and WRITES the unit so the build script can
// dcc32-compile it (the fix is only proven if the generated output compiles).
procedure TestTrickyColumnNames(const AServer: TMCPServer;
  const AOutFile: string);
var
  LSource: string;
  LArgs: TJSONObject;
begin
  Writeln('[part 2e: db_table_to_entity - reserved/space/collision columns]');
  LArgs := TJSONObject.Create;
  LArgs.AddPair('connection_name', CONN_NAME);
  LArgs.AddPair('table', 'TRICKY');
  LSource := CallToolOk(AServer, 'db_table_to_entity', LArgs);

  Check('it emits the class', Pos('TTricky = class', LSource) > 0, LSource);
  // Reserved words: field is F-prefixed (safe), property is &-escaped.
  Check('a reserved-word column `type` is escaped as a property (&type)',
    (Pos('property &type:', LSource) > 0) and (Pos('Ftype:', LSource) > 0),
    LSource);
  Check('a reserved-word column `end` is escaped as a property (&end)',
    Pos('property &end:', LSource) > 0, LSource);
  Check('the raw reserved word is NOT emitted as a bare property',
    (Pos('property type:', LSource) = 0) and (Pos('property end:', LSource) = 0),
    LSource);
  // Space in the name: must never appear inside an identifier.
  Check('a column with a space becomes a valid identifier (unit_price)',
    Pos('Funit_price:', LSource) > 0, LSource);
  Check('no space ever survives into an identifier',
    (Pos('Funit price', LSource) = 0) and (Pos('property unit price', LSource) = 0),
    LSource);
  // Collision between `unit price` -> unit_price and the real `unit_price`.
  Check('a sanitized-name collision is disambiguated (unit_price_2)',
    (Pos('property unit_price_2:', LSource) > 0) and
    (Pos('Funit_price_2:', LSource) > 0), LSource);
  // Leading digit.
  Check('a column starting with a digit gets a valid identifier (_2nd)',
    Pos('property _2nd:', LSource) > 0, LSource);
  // The RAW names must still be the [Column] mapping strings — Janus maps by
  // the attribute string, so sanitizing the identifier must not lose them.
  Check('the RAW column name is preserved in [Column(''type'')]',
    Pos('[Column(''type''', LSource) > 0, LSource);
  Check('the RAW spaced name is preserved in [Column(''unit price'')]',
    Pos('[Column(''unit price''', LSource) > 0, LSource);

  // Write it for the build script to compile against the Janus stubs.
  LSource := StringReplace(LSource, #13#10, #10, [rfReplaceAll]);
  LSource := StringReplace(LSource, #10, sLineBreak, [rfReplaceAll]);
  TFile.WriteAllText(AOutFile, LSource, TEncoding.UTF8);
  Check('the generated tricky entity was written to disk',
    TFile.Exists(AOutFile), AOutFile);
  // The build script parses this line to know what to dcc32-compile.
  Writeln('GENERATED-ENTITY-FILE: ', AOutFile);
  Writeln;
end;

// The TWO-KEY write guard + the MASS-operation guard, end to end through the real
// db_run_query tool. KEY 1 (human) is a config file the agent cannot reach — the
// test drives it via the override ini; KEY 2 (agent) is allow_write; and a
// table-wide write needs a THIRD key, allow_unscoped.
procedure TestTwoKeyGuard(const AServer: TMCPServer);
var
  LMsg, LText: string;
  LAccepted: Boolean;
  LBefore, LAfter, LWipeBefore: Integer;
  LArgs: TJSONObject;
begin
  Writeln('[part 2f: two-key write guard + mass-operation guard]');

  // ---- KEY 1 (human) OFF: allow_write:true must NOT be able to self-grant. ----
  SetHostAllowWrite(False);
  LBefore := CountRows(AServer, 'CUSTOMER');
  LAccepted := TryWrite(AServer,
    'insert into CUSTOMER values (100, ''Nia'', null)', True, False, LMsg);
  Check('KEY1 off + allow_write:true -> INSERT REFUSED (db-writes-disabled)',
    (not LAccepted) and (Pos('db-writes-disabled', LMsg) > 0), LMsg);
  LAfter := CountRows(AServer, 'CUSTOMER');
  Check('KEY1 off: the row did NOT enter the table',
    LAfter = LBefore, Format('%d -> %d', [LBefore, LAfter]));

  // ---- KEY 1 (human) ON from here. ----
  SetHostAllowWrite(True);

  // KEY 2 (agent) missing: still refused, now for allow_write.
  LAccepted := TryWrite(AServer,
    'insert into CUSTOMER values (100, ''Nia'', null)', False, False, LMsg);
  Check('KEY1 on + allow_write absent -> INSERT REFUSED (allow_write)',
    (not LAccepted) and (Pos('allow_write', LMsg) > 0), LMsg);
  Check('still no row entered', CountRows(AServer, 'CUSTOMER') = LBefore, LMsg);

  // BOTH keys present: the write goes through.
  LAccepted := TryWrite(AServer,
    'insert into CUSTOMER values (100, ''Nia'', null)', True, False, LMsg);
  Check('KEY1 on + allow_write:true -> INSERT ACCEPTED', LAccepted, LMsg);
  Check('the row actually entered (count +1)',
    CountRows(AServer, 'CUSTOMER') = LBefore + 1, LMsg);

  // ---- MASS guard: a table-wide DELETE is refused EVEN with both keys. ----
  LWipeBefore := CountRows(AServer, 'WIPE');
  LAccepted := TryWrite(AServer, 'delete from WIPE', True, False, LMsg);
  Check('table-wide DELETE (no WHERE) REFUSED even with both keys ' +
    '(db-unscoped-write-refused)',
    (not LAccepted) and (Pos('db-unscoped-write-refused', LMsg) > 0), LMsg);
  Check('the table is intact after the refused mass DELETE',
    CountRows(AServer, 'WIPE') = LWipeBefore, LMsg);

  // The third key opens the mass door — and only it.
  LAccepted := TryWrite(AServer, 'delete from WIPE', True, True, LMsg);
  Check('allow_unscoped:true lets the table-wide DELETE through', LAccepted, LMsg);
  Check('the table is now empty', CountRows(AServer, 'WIPE') = 0, LMsg);

  // A REAL WHERE is not a false positive — a scoped UPDATE runs without
  // allow_unscoped, and changes ONLY the matched row.
  LAccepted := TryWrite(AServer,
    'update CUSTOMER set CUS_NAME=''Ada2'' where CUS_ID=1', True, False, LMsg);
  Check('a scoped UPDATE (real WHERE) passes without allow_unscoped',
    LAccepted, LMsg);
  LArgs := TJSONObject.Create;
  LArgs.AddPair('connection_name', CONN_NAME);
  LArgs.AddPair('sql', 'select CUS_NAME from CUSTOMER where CUS_ID=1');
  LText := CallToolOk(AServer, 'db_run_query', LArgs);
  Check('the scoped UPDATE changed exactly the matched row',
    Pos('Ada2', LText) > 0, LText);

  // ---- AUDIT: every executed write was recorded; refused ones were not. ----
  Check('the audit log exists', TFile.Exists(GDbAuditPathOverride),
    GDbAuditPathOverride);
  if TFile.Exists(GDbAuditPathOverride) then
  begin
    LText := TFile.ReadAllText(GDbAuditPathOverride);
    Check('the executed mass DELETE is in the audit log',
      Pos('delete from WIPE', LText) > 0, LText);
    Check('the executed scoped UPDATE is in the audit log',
      Pos('update CUSTOMER set CUS_NAME=''Ada2''', LText) > 0, LText);
    // The id-100 INSERT was attempted 3x (refused, refused, accepted). Only the
    // ACCEPTED one may appear — proving refused writes are never audited.
    Check('the id-100 INSERT is logged exactly ONCE (refused attempts not logged)',
      CountSubstr(LText, 'values (100') = 1,
      Format('occurrences=%d', [CountSubstr(LText, 'values (100')]));
  end;

  // ---- HOLE 3: FULL-STATEMENT auditing. A side-effecting function inside a
  // SELECT cannot be statically gated, so when writes are ENABLED on the machine
  // EVERY executed statement — reads included — is recorded, leaving a trace. ----
  SetHostAllowWrite(True);
  LArgs := TJSONObject.Create;
  LArgs.AddPair('connection_name', CONN_NAME);
  LArgs.AddPair('sql', 'select 918273 as marker from CUSTOMER where CUS_ID=1');
  CallToolOk(AServer, 'db_run_query', LArgs);
  Check('a SELECT executed with writes ENABLED is recorded in the audit log',
    TFile.Exists(GDbAuditPathOverride) and
    (Pos('918273', TFile.ReadAllText(GDbAuditPathOverride)) > 0),
    'the read marker was not found in the audit log');

  // ...and with writes DISABLED a read is NOT audited (no per-read noise on a
  // read-only machine, where nothing could have been granted anyway).
  SetHostAllowWrite(False);
  LArgs := TJSONObject.Create;
  LArgs.AddPair('connection_name', CONN_NAME);
  LArgs.AddPair('sql', 'select 555444 as marker from CUSTOMER where CUS_ID=1');
  CallToolOk(AServer, 'db_run_query', LArgs);
  Check('a SELECT with writes DISABLED is NOT audited (noise control)',
    Pos('555444', TFile.ReadAllText(GDbAuditPathOverride)) = 0,
    'a read was audited while writes were disabled');
  SetHostAllowWrite(True);
  Writeln;
end;

// HOLE 4 (d): the OPTIONAL WriteToken second factor. When the human configures a
// secret, a write must ALSO echo it as write_token — raising the bar from "flip
// one flag" to "read a secret out of a file". Opt-in: with no token set, behaviour
// is unchanged (proven by every earlier test, which sets no token).
procedure TestWriteTokenGuard(const AServer: TMCPServer);
var
  LMsg: string;
  LBefore: Integer;

  function DoInsert(const AId: Integer; const AToken: string;
    const APassToken: Boolean): Boolean;
  var
    LArgs: TJSONObject;
    LIsError: Boolean;
  begin
    LArgs := TJSONObject.Create;
    LArgs.AddPair('connection_name', CONN_NAME);
    LArgs.AddPair('sql', Format('insert into WIPE values (%d, %d)', [AId, AId]));
    LArgs.AddPair('allow_write', TJSONBool.Create(True));
    if APassToken then
      LArgs.AddPair('write_token', AToken);
    CallTool(AServer, 'db_run_query', LArgs, LIsError, LMsg);
    Result := not LIsError;   // True = the write was accepted
  end;

begin
  Writeln('[part 2g: optional WriteToken second factor]');
  SetHostAllowWrite(True);
  SetHostWriteToken('sekret-42');   // a human-only secret the model must not know
  LBefore := CountRows(AServer, 'WIPE');

  // No write_token at all -> refused with db-write-token-required.
  Check('write REFUSED when a WriteToken is set but no write_token is passed',
    (not DoInsert(777, '', False)) and (Pos('db-write-token-required', LMsg) > 0),
    LMsg);
  Check('the row did NOT enter (no token)',
    CountRows(AServer, 'WIPE') = LBefore, LMsg);

  // Wrong token -> refused.
  Check('write REFUSED when write_token does not match the configured secret',
    (not DoInsert(777, 'wrong', True)) and
    (Pos('db-write-token-required', LMsg) > 0), LMsg);
  Check('the row did NOT enter (wrong token)',
    CountRows(AServer, 'WIPE') = LBefore, LMsg);

  // Correct token -> accepted.
  Check('write ACCEPTED when write_token matches the configured secret',
    DoInsert(777, 'sekret-42', True), LMsg);
  Check('the row entered (correct token)',
    CountRows(AServer, 'WIPE') = LBefore + 1, LMsg);

  // Clear the token: opt-in means allow_write alone works again.
  SetHostWriteToken('');
  Check('with the WriteToken cleared, allow_write alone works again (opt-in)',
    DoInsert(778, '', False), LMsg);
  Writeln;
end;

// ---------------------------------------------------------------------------
// PART 3 — the real shipped .exe, over real stdio.
// ---------------------------------------------------------------------------
procedure TestRealExeOverStdio(const AExePath: string);
var
  LSecurity: TSecurityAttributes;
  LStartup: TStartupInfo;
  LProcess: TProcessInformation;
  LInRead, LInWrite, LOutRead, LOutWrite: THandle;
  LCommand: string;
  LFrames: string;
  LBytes: TBytes;
  LWritten, LRead: DWORD;
  LChunk: array[0..8191] of AnsiChar;
  LResponse: string;
  LOk: Boolean;
begin
  Writeln('[part 3: the real AefosDbMcp.exe over stdio]');
  if not TFile.Exists(AExePath) then
  begin
    Check('the server exe exists', False, AExePath);
    Exit;
  end;

  LSecurity := Default(TSecurityAttributes);
  LSecurity.nLength := SizeOf(LSecurity);
  LSecurity.bInheritHandle := True;

  if not CreatePipe(LInRead, LInWrite, @LSecurity, 0) then
  begin
    Check('stdin pipe created', False, 'CreatePipe failed');
    Exit;
  end;
  if not CreatePipe(LOutRead, LOutWrite, @LSecurity, 0) then
  begin
    Check('stdout pipe created', False, 'CreatePipe failed');
    Exit;
  end;
  // Our own ends must NOT be inherited by the child.
  SetHandleInformation(LInWrite, HANDLE_FLAG_INHERIT, 0);
  SetHandleInformation(LOutRead, HANDLE_FLAG_INHERIT, 0);

  LStartup := Default(TStartupInfo);
  LStartup.cb := SizeOf(LStartup);
  LStartup.dwFlags := STARTF_USESTDHANDLES or STARTF_USESHOWWINDOW;
  LStartup.wShowWindow := SW_HIDE;
  LStartup.hStdInput := LInRead;
  LStartup.hStdOutput := LOutWrite;
  LStartup.hStdError := GetStdHandle(STD_ERROR_HANDLE);

  LProcess := Default(TProcessInformation);
  LCommand := Format('"%s" --defs "%s"', [AExePath, GIniPath]);
  if not CreateProcess(nil, PChar(LCommand), nil, nil, True,
    CREATE_NO_WINDOW, nil, nil, LStartup, LProcess) then
  begin
    Check('the server process starts', False,
      'CreateProcess failed: ' + SysErrorMessage(GetLastError));
    Exit;
  end;
  CloseHandle(LInRead);
  CloseHandle(LOutWrite);

  try
    // A whole MCP conversation, exactly as a client would send it: one JSON
    // object per line. Then we close stdin, which is the server's cue to exit.
    LFrames :=
      '{"jsonrpc":"2.0","id":1,"method":"initialize","params":' +
        '{"protocolVersion":"' + MCP_PROTOCOL_VERSION + '","capabilities":{},' +
        '"clientInfo":{"name":"aefos-db-test","version":"1"}}}'#10 +
      '{"jsonrpc":"2.0","method":"notifications/initialized"}'#10 +
      '{"jsonrpc":"2.0","id":2,"method":"tools/list"}'#10 +
      '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":' +
        '{"name":"db_describe_schema","arguments":{"connection_name":"' +
        CONN_NAME + '"}}}'#10;

    LBytes := TEncoding.UTF8.GetBytes(LFrames);
    LOk := WriteFile(LInWrite, LBytes[0], Length(LBytes), LWritten, nil);
    Check('frames written to the server''s stdin', LOk, 'WriteFile failed');
    CloseHandle(LInWrite);   // EOF -> the server should finish and exit

    LResponse := '';
    repeat
      if not ReadFile(LOutRead, LChunk[0], SizeOf(LChunk) - 1, LRead, nil) then
        Break;
      if LRead = 0 then
        Break;
      LChunk[LRead] := #0;
      LResponse := LResponse + string(AnsiString(PAnsiChar(@LChunk[0])));
    until False;

    WaitForSingleObject(LProcess.hProcess, 10000);

    Check('the server answered initialize with the pinned protocol version',
      Pos('"protocolVersion":"' + MCP_PROTOCOL_VERSION + '"', LResponse) > 0,
      Copy(LResponse, 1, 400));
    Check('the server advertises all four db tools over stdio',
      (Pos('db_list_connections', LResponse) > 0) and
      (Pos('db_describe_schema', LResponse) > 0) and
      (Pos('db_run_query', LResponse) > 0) and
      (Pos('db_table_to_entity', LResponse) > 0),
      Copy(LResponse, 1, 400));
    Check('the real exe really read the real schema over stdio',
      (Pos('CUSTOMER', LResponse) > 0) and (Pos('ORDERS', LResponse) > 0) and
      (Pos('ref_table', LResponse) > 0),
      Copy(LResponse, 1, 400));
    Check('the read-only default is advertised in the tool description',
      Pos('READ-ONLY BY DEFAULT', LResponse) > 0, Copy(LResponse, 1, 400));
    // stdout is the protocol: nothing but frames may appear on it.
    Check('nothing but JSON frames was written to stdout',
      (LResponse <> '') and (LResponse[Low(LResponse)] = '{'),
      Copy(LResponse, 1, 200));
  finally
    CloseHandle(LProcess.hProcess);
    CloseHandle(LProcess.hThread);
    CloseHandle(LOutRead);
  end;
  Writeln;
end;

// ---------------------------------------------------------------------------

var
  GServer: TMCPServer;
  GTransportRef: IMCPTransport;
  GConnections: TDbConnections;
  GDbPath: string;
  GExePath: string;
begin
  try
    GWorkDir := TPath.Combine(TPath.GetTempPath, 'aefos-db-toolstest');
    if TDirectory.Exists(GWorkDir) then
      TDirectory.Delete(GWorkDir, True);
    TDirectory.CreateDirectory(GWorkDir);
    GDbPath := TPath.Combine(GWorkDir, 'test.sdb');
    GIniPath := TPath.Combine(GWorkDir, 'FDConnectionDefs.ini');

    // ASCII in printed output: the console codepage is not UTF-8, and a stray
    // em-dash renders as a replacement char in the CI log.
    Writeln('Aefos DB MCP - headless suite');
    Writeln('workdir: ', GWorkDir);
    Writeln;

    SeedDatabase(GDbPath);
    WriteConnectionDef(GDbPath);

    // Redirect the two-key config and the audit log at throwaway files under the
    // workdir — the test never touches the real %APPDATA% ones. KEY 1 (human) is
    // enabled up front so the existing allow_write tests behave; TestTwoKeyGuard
    // toggles it off and on to prove both doors.
    GDbPermissionsPathOverride := TPath.Combine(GWorkDir, 'aefos-db.ini');
    GDbAuditPathOverride := TPath.Combine(GWorkDir, 'aefos-db-writes.log');
    SetHostAllowWrite(True);

    TestSqlGuard;
    TestConnectTimeout(GIniPath);

    GConnections := TDbConnections.Create(GIniPath);
    try
      GTransportRef := TMCPStdioTransport.Create;
      GServer := TMCPServer.Create(
        function: IMCPTransport
        begin
          Result := GTransportRef;
        end,
        procedure(const AProc: TThreadProcedure)
        begin
          AProc();
        end,
        '0.1.0-test');
      try
        DbRegisterTools(GServer, GConnections);
        TestListConnections(GServer);
        TestDescribeSchema(GServer);
        TestRunQuery(GServer);
        TestTableToEntity(GServer);
        TestTrickyColumnNames(GServer,
          TPath.Combine(GWorkDir, 'Model.Tricky.pas'));
        TestTwoKeyGuard(GServer);
        TestWriteTokenGuard(GServer);
      finally
        GServer.Free;
      end;
    finally
      GConnections.Free;
    end;

    // The suite lives in bin\ next to the server it is testing.
    GExePath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'AefosDbMcp.exe');
    TestRealExeOverStdio(GExePath);

    Writeln('----------------------------------------');
    if GFailures = 0 then
    begin
      Writeln(Format('ALL PASS - %d checks.', [GChecks]));
      ExitCode := 0;
    end
    else
    begin
      Writeln(Format('%d of %d CHECK(S) FAILED.', [GFailures, GChecks]));
      ExitCode := 1;
    end;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ', E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
