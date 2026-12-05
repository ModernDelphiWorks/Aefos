program Aefos.Db.MetaProbe;

{
  Headless probe for the DB-tools frontier (feat/ota-db-tools).

  It answers, WITHOUT the IDE and without asking the maintainer to configure
  anything, the three questions the OTA study left open:

    1. Can we write / read the IDE's own connection-def store
       (FDConnectionDefs.ini) with the FireDAC API?   -> db_list_connections
    2. Does TFDMetaInfoQuery really give tables / columns / PK / FK for a
       connection we did not hand-code?               -> db_describe_schema
    3. Which FireDAC drivers are actually registered in this process?
       (the "do we need to `requires` more driver packages" question)

  SQLite is used as the live database because the Aefos.Data BPL already links
  FireDACSqliteDriver — but NOTHING here is SQLite-specific: TFDMetaInfoQuery is
  the same portable call for Firebird / Postgres / Oracle / SQL Server.

  Run: dcc32 (see scripts\run-db-probe.ps1). Exit code 0 = every check passed.
}

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.IOUtils,
  System.Classes,
  Data.DB,
  FireDAC.Stan.Intf,
  FireDAC.Stan.Def,
  FireDAC.Stan.Option,
  FireDAC.Stan.Error,
  FireDAC.Stan.Param,
  FireDAC.Stan.Async,
  FireDAC.Phys,
  FireDAC.Phys.Intf,
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef,
  FireDAC.DApt,
  FireDAC.UI.Intf,
  FireDAC.Comp.Client,
  FireDAC.Comp.DataSet;

const
  CONN_NAME = 'AefosProbeDb';

var
  GFailures: Integer = 0;
  GWorkDir: string;

procedure Check(const AName: string; ACondition: Boolean; const ADetail: string);
var
  LSuffix: string;
begin
  if ADetail = '' then
    LSuffix := ''
  else
    LSuffix := ' -> ' + ADetail;
  if ACondition then
    Writeln('  PASS  ', AName, LSuffix)
  else
  begin
    Writeln('  FAIL  ', AName, LSuffix);
    Inc(GFailures);
  end;
end;

// ---------------------------------------------------------------------------
// Q3: which drivers did this process actually register? This is the "do we have
// to `requires` FireDACIBDriver / FireDACPgDriver / ..." answer, in data.
// ---------------------------------------------------------------------------
procedure ReportRegisteredDrivers;
var
  LList: TStrings;
  LIndex: Integer;
  LNames: string;
begin
  Writeln('[drivers registered in this process]');
  LList := TStringList.Create;
  try
    FDManager.GetDriverNames(LList);
    LNames := '';
    for LIndex := 0 to LList.Count - 1 do
      LNames := LNames + LList[LIndex] + ' ';
    Writeln('  ', Trim(LNames));
    Check('at least one driver is registered', LList.Count > 0,
      Format('%d driver(s)', [LList.Count]));
  finally
    LList.Free;
  end;
  Writeln;
end;

// ---------------------------------------------------------------------------
// Q1: write a connection def into an FDConnectionDefs.ini exactly the way the
// IDE's Data Explorer does, then re-read it through FDManager — proving the
// round-trip that db_list_connections depends on.
// ---------------------------------------------------------------------------
procedure ProbeConnectionDefStore(const ADbPath: string);
var
  LIniPath: string;
  LDef: IFDStanConnectionDef;
  LNames: TStrings;
begin
  Writeln('[connection-def store]');
  LIniPath := TPath.Combine(GWorkDir, 'FDConnectionDefs.ini');

  // Point FDManager at OUR ini (the IDE points it at its own; same mechanism).
  FDManager.Close;
  FDManager.ConnectionDefFileName := LIniPath;
  FDManager.ConnectionDefFileAutoLoad := False;

  // Create the def through the API — this is what writes the [Section] + params.
  LDef := FDManager.ConnectionDefs.AddConnectionDef;
  LDef.Name := CONN_NAME;
  LDef.Params.DriverID := 'SQLite';
  LDef.Params.Database := ADbPath;
  LDef.MarkPersistent;
  FDManager.ConnectionDefs.Save;

  Check('FDConnectionDefs.ini was written', TFile.Exists(LIniPath), LIniPath);

  // Now prove a COLD read: forget everything, reload from the file alone.
  FDManager.Close;
  FDManager.ConnectionDefs.Clear;
  FDManager.LoadConnectionDefFile;

  LNames := TStringList.Create;
  try
    FDManager.GetConnectionNames(LNames);
    Check('the def survives a cold reload', LNames.IndexOf(CONN_NAME) >= 0,
      Format('%d def(s): %s', [LNames.Count, LNames.CommaText]));
  finally
    LNames.Free;
  end;

  LDef := FDManager.ConnectionDefs.FindConnectionDef(CONN_NAME);
  Check('the def exposes DriverID', (LDef <> nil) and (LDef.Params.DriverID = 'SQLite'),
    'DriverID=SQLite');
  Writeln;
end;

// Creates a throwaway schema with the shapes a real introspection must survive:
// a PK, a FK, a composite index, a nullable and a not-null column.
procedure SeedDatabase(const AConn: TFDConnection);
begin
  AConn.ExecSQL('create table CUSTOMER (' +
    ' CUS_ID integer primary key,' +
    ' CUS_NAME varchar(60) not null,' +
    ' CUS_EMAIL varchar(120))');
  AConn.ExecSQL('create table ORDERS (' +
    ' ORD_ID integer primary key,' +
    ' CUS_ID integer not null,' +
    ' ORD_TOTAL numeric(15,2),' +
    ' foreign key (CUS_ID) references CUSTOMER(CUS_ID))');
  AConn.ExecSQL('create index IDX_ORDERS_CUS on ORDERS (CUS_ID)');
end;

// ---------------------------------------------------------------------------
// Q2: the one that matters — does TFDMetaInfoQuery hand us the schema? This is
// db_describe_schema, the tool the whole DB frontier rests on.
// ---------------------------------------------------------------------------
procedure ProbeMetaInfo(const AConn: TFDConnection);

  // Two hard-won rules the real tool must encode (both learned by this probe
  // failing first):
  //   1. The name column is kind-specific — mkTables answers in TABLE_NAME,
  //      mkTableFields in COLUMN_NAME. Grabbing "the first *_NAME field" yields
  //      CATALOG_NAME and quietly reports the catalog for every row.
  //   2. The FIELD-level kinds (mkPrimaryKeyFields / mkForeignKeyFields /
  //      mkIndexFields) address the table through BaseObjectName; ObjectName is
  //      the constraint/index. Passing the table in ObjectName raises
  //      "[table name] value must be specified".
  //   3. mkForeignKeyFields / mkIndexFields need BOTH: the table in
  //      BaseObjectName AND the constraint/index in ObjectName. So the real tool
  //      must first list the FKs, then ask each one for its columns — a two-step,
  //      not a single query. AObject carries that second key.
  function MetaCount(AKind: TFDPhysMetaInfoKind; const ATable, AObject, ANameField: string;
    out AFirstRows: string): Integer;
  var
    LQry: TFDMetaInfoQuery;
    LRow, LIndex: Integer;
    LNameFld: TField;
    LCols: string;
  begin
    Result := 0;
    AFirstRows := '';
    LQry := TFDMetaInfoQuery.Create(nil);
    try
      LQry.Connection := AConn;
      LQry.MetaInfoKind := AKind;
      if ATable <> '' then
        if AKind in [mkPrimaryKeyFields, mkForeignKeyFields, mkIndexFields] then
          LQry.BaseObjectName := ATable
        else
          LQry.ObjectName := ATable;
      if AObject <> '' then
        LQry.ObjectName := AObject;
      LQry.Open;

      // Record the real column set — this IS the contract the tool maps to JSON.
      LCols := '';
      for LIndex := 0 to LQry.FieldCount - 1 do
        LCols := LCols + LQry.Fields[LIndex].FieldName + ' ';
      Writeln('        columns: ', Trim(LCols));

      LNameFld := LQry.FindField(ANameField);
      LRow := 0;
      while not LQry.Eof do
      begin
        Inc(Result);
        if (LRow < 5) and (LNameFld <> nil) then
        begin
          if AFirstRows <> '' then
            AFirstRows := AFirstRows + ', ';
          AFirstRows := AFirstRows + LNameFld.AsString;
          Inc(LRow);
        end;
        LQry.Next;
      end;
    finally
      LQry.Free;
    end;
  end;

var
  LRows, LFKName: string;
  LCount: Integer;
begin
  Writeln('[TFDMetaInfoQuery — the schema the agent would read]');

  LCount := MetaCount(mkTables, '', '', 'TABLE_NAME', LRows);
  Check('mkTables lists the tables', LCount >= 2, Format('%d: %s', [LCount, LRows]));

  LCount := MetaCount(mkTableFields, 'CUSTOMER', '', 'COLUMN_NAME', LRows);
  Check('mkTableFields lists CUSTOMER columns', LCount = 3, Format('%d: %s', [LCount, LRows]));

  LCount := MetaCount(mkPrimaryKeyFields, 'CUSTOMER', '', 'COLUMN_NAME', LRows);
  Check('mkPrimaryKeyFields finds the PK column', LCount >= 1, Format('%d: %s', [LCount, LRows]));

  // Two-step, as rule 3 demands: list the FKs, then ask THAT FK for its columns.
  LCount := MetaCount(mkForeignKeys, 'ORDERS', '', 'FKEY_NAME', LFKName);
  Check('mkForeignKeys finds the FK on ORDERS', LCount >= 1, Format('%d: %s', [LCount, LFKName]));

  LCount := MetaCount(mkForeignKeyFields, 'ORDERS', LFKName, 'COLUMN_NAME', LRows);
  Check('mkForeignKeyFields finds the FK column', LCount >= 1, Format('%d: %s', [LCount, LRows]));

  LCount := MetaCount(mkIndexes, 'ORDERS', '', 'INDEX_NAME', LRows);
  Check('mkIndexes finds the index on ORDERS', LCount >= 1, Format('%d: %s', [LCount, LRows]));
  Writeln;
end;

var
  LConn: TFDConnection;
  LDbPath: string;
begin
  try
    GWorkDir := TPath.Combine(TPath.GetTempPath, 'aefos-db-probe');
    if TDirectory.Exists(GWorkDir) then
      TDirectory.Delete(GWorkDir, True);
    TDirectory.CreateDirectory(GWorkDir);
    LDbPath := TPath.Combine(GWorkDir, 'probe.sdb');

    Writeln('Aefos DB probe — can the agent read a real schema without the IDE?');
    Writeln('workdir: ', GWorkDir);
    Writeln;

    ReportRegisteredDrivers;
    ProbeConnectionDefStore(LDbPath);

    // Open BY DEF NAME — i.e. exactly how a tool would open a connection the
    // user configured in the IDE: it knows the name, nothing else.
    LConn := TFDConnection.Create(nil);
    try
      LConn.ConnectionDefName := CONN_NAME;
      LConn.LoginPrompt := False;
      LConn.Open;
      Check('opened the connection BY DEF NAME (no hardcoded params)',
        LConn.Connected, CONN_NAME);
      Writeln;

      SeedDatabase(LConn);
      ProbeMetaInfo(LConn);
    finally
      LConn.Free;
    end;

    if GFailures = 0 then
    begin
      Writeln('ALL PASS — the DB frontier is viable with zero IDE setup.');
      ExitCode := 0;
    end
    else
    begin
      Writeln(Format('%d CHECK(S) FAILED.', [GFailures]));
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
