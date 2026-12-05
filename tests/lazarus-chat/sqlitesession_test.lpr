program sqlitesession_test;

{$mode delphiunicode}{$H+}
{$APPTYPE CONSOLE}

{ Headless proof of the ONE-BRAIN SQLite session store
  (TAefosLazSqliteSessionStore in Aefos.Lazarus.SessionStore.SQLite, over the
  statically-linked SQLite in Aefos.Lazarus.SQLite).

  No LCL, no WebView, no network, NO sqlite3.dll -- it drives the store against a
  temp root exactly like sessionstore_test. It proves the payoff: the Lazarus
  edition reads/writes the SAME %APPDATA%\Aefos\aefos.db (and the SAME `sessions`
  schema) the Delphi FireDAC edition uses, so session history is one brain in
  BOTH directions.

  Asserted:
    A. save -> list -> load round-trips (incl. UTF-8 multibyte message text),
       newest-first, light list rows; the legacy JSON session is imported.
    B. SINGLETON REUSE: many store instances/ops open ONE real sqlite connection
       (OpenCount stays put), not one per call.
    C. DURABILITY / FORMAT: an INDEPENDENT connection reads the committed rows
       (WAL), the file magic is "SQLite format 3", and the EXACT Delphi
       TryLoadSession 7-column query reads the Lazarus-written row.
    D. ONE-BRAIN IMPORT INDEPENDENCE (the critical fix): with the DELPHI import
       flag set but the LAZARUS one NOT, a fresh Lazarus store STILL imports its
       legacy JSONs (a shared flag would orphan them); and it never double-imports
       within its own edition.
    E. cli/project PRESERVE: a Lazarus Save of a row the Delphi brain created keeps
       that row's cli/project (the ON CONFLICT update never touches them).
    F. delete removes the row.

  Exit code 0 = all pass; 1 = a failure (first failing check named). }

uses
  SysUtils,
  DateUtils,
  Classes,
  Aefos.Compat.IO,
  Aefos.Compat.Json,
  Aefos.Lazarus.SQLite,
  Aefos.Lazarus.SessionStore,
  Aefos.Lazarus.SessionStore.SQLite;

var
  GFailures: Integer = 0;

procedure Check(const AOk: Boolean; const AWhat: UnicodeString);
begin
  if AOk then
    Writeln('  ok   : ', AWhat)
  else
  begin
    Writeln('  FAIL : ', AWhat);
    Inc(GFailures);
  end;
end;

function Msg(const ARole, AText: UnicodeString): TAefosSessionMessage;
begin
  Result := TAefosSessionMessage.New(ARole, AText);
end;

function U8(const AValue: UnicodeString): RawByteString;
begin
  Result := UTF8Encode(AValue);
end;

// A UTF-8 multibyte title/message (pure escapes, no non-ASCII bytes in source):
// "sessao cafe (a-tilde, e-acute) em-dash, then three CJK ideographs".
const
  CUtf8 = UnicodeString('sess'#$00E3'o caf'#$00E9' '#$2014' '#$65E5#$672C#$8A9E);

var
  LRoot, LRoot2: UnicodeString;
  LStore, LStore2: IAefosLazSessionStore;
  LE1, LE2, LLoaded: TAefosSessionEntry;
  LId1, LId2, LLegacyId, LLegacy2Id, LDelphiId: UnicodeString;
  LList: TArray<TAefosSessionEntry>;
  LDbPath: UnicodeString;
  LMagic: RawByteString;
  LFs: TFileStream;
  LDb: TAefosLazSQLiteDb;
  LStmt: TAefosLazSQLiteStmt;
  LJson: IAefosLazSessionStore;
  LLegacyEntry: TAefosSessionEntry;
  LOpenAfterFirst: Integer;

begin
  LRoot := TPath.Combine(TPath.GetTempPath,
    'aefos-sqlsess-' + FormatDateTime('hhnnsszzz', Now));
  TDirectory.CreateDirectory(LRoot);
  Writeln('== Aefos Lazarus SQLite session store proof ==');
  Writeln('root: ', LRoot);
  Writeln('sqlite: ', string(TAefosLazSQLiteDb.LibVersion));

  // Seed ONE legacy JSON session BEFORE the sqlite store exists, so the first use
  // imports it (one-brain migration path).
  LJson := TAefosLazJsonSessionStore.Create(LRoot);
  LLegacyId := NewSessionId;
  LLegacyEntry := Default(TAefosSessionEntry);
  LLegacyEntry.Id := LLegacyId;
  LLegacyEntry.Title := 'Legacy JSON chat';
  LLegacyEntry.Created := IncHour(Now, -5);
  LLegacyEntry.Updated := IncHour(Now, -5);
  LLegacyEntry.Count := 1;
  LLegacyEntry.Messages := [Msg('user', 'from the json era')];
  LJson.Save(LLegacyEntry);

  LStore := TAefosLazSqliteSessionStore.Create(LRoot);

  // --- A. save two sessions (e1 older, e2 newer) --------------------------
  LId1 := NewSessionId;
  LE1 := Default(TAefosSessionEntry);
  LE1.Id := LId1;
  LE1.Title := 'First chat';
  LE1.Updated := IncHour(Now, -2);   // older (but newer than legacy)
  LE1.Count := 2;
  LE1.Messages := [Msg('user', 'hello world'), Msg('assistant', CUtf8)];
  LStore.Save(LE1);
  LOpenAfterFirst := TAefosLazSQLiteDb.OpenCount;   // first real open happened here

  LId2 := NewSessionId;
  LE2 := Default(TAefosSessionEntry);
  LE2.Id := LId2;
  LE2.Title := CUtf8;                 // UTF-8 title
  LE2.Updated := Now;                 // newest
  LE2.Count := 1;
  LE2.Messages := [Msg('user', 'a later question')];
  LStore.Save(LE2);

  // list: newest-first, includes the imported legacy row (3 total)
  LList := LStore.List;
  Check(Length(LList) = 3, 'list returns 2 saved + 1 imported legacy session');
  if Length(LList) >= 2 then
  begin
    Check(LList[0].Id = LId2, 'list sorted Updated DESC (newest first)');
    Check(LList[0].Title = CUtf8, 'newest row UTF-8 title round-trips');
    Check(Length(LList[0].Messages) = 0, 'list rows are light (no messages)');
  end;

  // load: full round-trip incl UTF-8 message
  Check(LStore.TryLoad(LId1, LLoaded), 'TryLoad the first session');
  Check(LLoaded.Count = 2, 'loaded count round-trips');
  Check(Length(LLoaded.Messages) = 2, 'loaded messages count');
  if Length(LLoaded.Messages) = 2 then
  begin
    Check(LLoaded.Messages[0].Text = 'hello world', 'message[0] text');
    Check(LLoaded.Messages[1].Text = CUtf8, 'message[1] UTF-8 text round-trips');
  end;
  Check(LStore.TryLoad(LLegacyId, LLoaded), 'imported legacy session loads');
  Check(LLoaded.Title = 'Legacy JSON chat', 'imported legacy title round-trips');

  // --- B. SINGLETON REUSE: more instances/ops, NO new sqlite open ---------
  LStore2 := TAefosLazSqliteSessionStore.Create(LRoot);
  LStore2.List;
  LStore2.TryLoad(LId2, LLoaded);
  LStore.List;
  Check(TAefosLazSQLiteDb.OpenCount = LOpenAfterFirst,
    'the shared connection is reused across stores/ops (no reopen per call)');

  // --- C. DURABILITY / FORMAT via an INDEPENDENT connection ---------------
  LDbPath := TPath.Combine(LRoot, 'aefos.db');
  Check(TFile.Exists(LDbPath), 'the shared aefos.db exists at the root');
  LMagic := '';
  try
    LFs := TFileStream.Create(LDbPath, fmOpenRead or fmShareDenyNone);
    try
      SetLength(LMagic, 15);
      LFs.ReadBuffer(LMagic[1], 15);
    finally
      LFs.Free;
    end;
  except
  end;
  Check(LMagic = 'SQLite format 3', 'file magic is standard "SQLite format 3"');

  LDb := TAefosLazSQLiteDb.Create(U8(LDbPath));   // independent reader
  try
    LStmt := LDb.Prepare(
      'SELECT id, title, cli, project, updated, msg_count, messages_json ' +
      'FROM sessions WHERE id = ?');
    try
      LStmt.BindText(1, U8(LId2));
      Check(LStmt.Step, 'Delphi TryLoadSession 7-column query returns the row');
      Check(UTF8Decode(LStmt.ColTextUtf8(1)) = CUtf8,
        'the row title reads back through the Delphi 7-column query');
      Check(LStmt.ColInt(5) = 1, 'msg_count column reads back');
      Check(Pos('role', LStmt.ColTextUtf8(6)) > 0,
        'messages_json column holds the {role,text} array');
    finally
      LStmt.Free;
    end;
    // Lazarus set ONLY its own flag; it never sets the Delphi one.
    Check(UTF8Decode(LDb.MetaGet('sessions_imported_v1_lazarus', '')) = '1',
      'the LAZARUS import flag is set');
    Check(UTF8Decode(LDb.MetaGet('sessions_imported_v1', '')) = '',
      'the DELPHI import flag is NOT set by Lazarus (independent flags)');
  finally
    LDb.Free;
  end;

  // --- D. ONE-BRAIN IMPORT INDEPENDENCE (the critical fix) ----------------
  // A fresh db where the DELPHI flag is already set (as if Delphi imported first),
  // but the LAZARUS flag is not. The Lazarus store MUST still import its JSONs.
  LRoot2 := TPath.Combine(TPath.GetTempPath,
    'aefos-sqlsess2-' + FormatDateTime('hhnnsszzz', Now));
  TDirectory.CreateDirectory(LRoot2);
  LJson := TAefosLazJsonSessionStore.Create(LRoot2);
  LLegacy2Id := NewSessionId;
  LLegacyEntry := Default(TAefosSessionEntry);
  LLegacyEntry.Id := LLegacy2Id;
  LLegacyEntry.Title := 'Legacy in root2';
  LLegacyEntry.Updated := IncHour(Now, -3);
  LLegacyEntry.Count := 1;
  LLegacyEntry.Messages := [Msg('user', 'must still import')];
  LJson.Save(LLegacyEntry);
  // Pre-set the DELPHI flag (simulate Delphi having imported first).
  LDb := TAefosLazSQLiteDb.Create(U8(TPath.Combine(LRoot2, 'aefos.db')));
  try
    LDb.MetaSet('sessions_imported_v1', '1');
  finally
    LDb.Free;
  end;
  LStore := TAefosLazSqliteSessionStore.Create(LRoot2);
  Check(LStore.TryLoad(LLegacy2Id, LLoaded),
    'Lazarus STILL imports its JSONs though the Delphi flag is set (critical fix)');
  Check(LLoaded.Title = 'Legacy in root2', 'the imported legacy title round-trips');
  // no double-import within the Lazarus edition
  LStore2 := TAefosLazSqliteSessionStore.Create(LRoot2);
  LList := LStore2.List;
  Check(Length(LList) = 1, 'no double-import within the Lazarus edition');

  // --- E. cli/project PRESERVE across a Lazarus save ----------------------
  // Simulate a Delphi-written row (cli/project populated), then Save a Lazarus
  // turn to the SAME id and prove cli/project survive.
  LDelphiId := NewSessionId;
  LDb := TAefosLazSQLiteDb.Create(U8(TPath.Combine(LRoot2, 'aefos.db')));
  try
    LStmt := LDb.Prepare(
      'INSERT INTO sessions (id,title,cli,project,updated,msg_count,messages_json) ' +
      'VALUES (?,?,?,?,?,?,?)');
    try
      LStmt.BindText(1, U8(LDelphiId));
      LStmt.BindText(2, U8('delphi title'));
      LStmt.BindText(3, U8('claude'));
      LStmt.BindText(4, U8('C:\proj'));
      LStmt.BindText(5, U8('2026-07-18T09:00:00'));
      LStmt.BindInt(6, 1);
      LStmt.BindText(7, U8('[]'));
      LStmt.Step;
    finally
      LStmt.Free;
    end;
  finally
    LDb.Free;
  end;
  LE1 := Default(TAefosSessionEntry);
  LE1.Id := LDelphiId;
  LE1.Title := 'updated by lazarus';
  LE1.Updated := Now;
  LE1.Count := 3;
  LE1.Messages := [Msg('user', 'lazarus turn')];
  LStore.Save(LE1);
  LDb := TAefosLazSQLiteDb.Create(U8(TPath.Combine(LRoot2, 'aefos.db')));
  try
    LStmt := LDb.Prepare('SELECT title, cli, project, msg_count FROM sessions WHERE id = ?');
    try
      LStmt.BindText(1, U8(LDelphiId));
      LStmt.Step;
      Check(UTF8Decode(LStmt.ColTextUtf8(0)) = 'updated by lazarus', 'title updated by Lazarus');
      Check(UTF8Decode(LStmt.ColTextUtf8(1)) = 'claude', 'cli PRESERVED (Delphi metadata not wiped)');
      Check(UTF8Decode(LStmt.ColTextUtf8(2)) = 'C:\proj', 'project PRESERVED (Delphi metadata not wiped)');
      Check(LStmt.ColInt(3) = 3, 'msg_count updated by Lazarus');
    finally
      LStmt.Free;
    end;
  finally
    LDb.Free;
  end;

  // --- F. delete ----------------------------------------------------------
  // root2 held 2 rows (the imported legacy2 + the Delphi/Lazarus upserted row);
  // deleting the latter leaves just the legacy row.
  LStore.Delete(LDelphiId);
  LList := LStore.List;
  Check(Length(LList) = 1, 'delete removes the row (legacy row remains)');

  LStore := nil;
  LStore2 := nil;

  // Clean up (best-effort).
  try TDirectory.Delete(LRoot, True); except end;
  try TDirectory.Delete(LRoot2, True); except end;

  Writeln('');
  if GFailures = 0 then
  begin
    Writeln('RESULT: PASS (all checks)');
    Halt(0);
  end
  else
  begin
    Writeln('RESULT: FAIL (', GFailures, ' check(s))');
    Halt(1);
  end;
end.
