program sessionstore_test;

{$mode delphiunicode}{$H+}
{$APPTYPE CONSOLE}

{ Headless proof of the Lazarus chat SESSION STORE (Aefos.Lazarus.SessionStore).

  No LCL, no WebView, no network -- it drives the store directly against a temp
  root, so it runs in CI exactly like transportprobe/cliprobe. It proves the store
  contract the command surface depends on, AND the ONE-BRAIN alignment: that a
  session written by Lazarus lands in %APPDATA%\Aefos\sessions\ shape the Delphi
  SQLite provider imports (id/title/cli/project/updated[ISO-8601]/count/messages).

  Asserted:
    1. save -> list: two sessions, listed newest-first (Updated DESC), light
       (no messages in the list rows).
    2. save -> load: the full entry round-trips (title, count, and the exact
       role/text messages, in order).
    3. on-disk format: the file lives under <root>\sessions\<id>.json and carries
       the Delphi legacy keys, with `updated` in ISO-8601 (the SQLite import wire
       format) -- NOT a gratuitous lazarus-* path/format.
    4. render serializers: BuildMessagesJson (the dsReplay payload) and
       BuildSessionsListJson (the dsShowSessions payload, current-row flag +
       vendor-neutral empty cli).
    5. IsValidId rejects path-escape ids (a shell-supplied id can never leave the
       sessions folder).
    6. delete removes the row.

  Exit code 0 = all pass; 1 = a failure (with the first failing check named). }

uses
  SysUtils,
  DateUtils,
  Aefos.Compat.IO,
  Aefos.Compat.Json,
  Aefos.Lazarus.SessionStore;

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

var
  LRoot: UnicodeString;
  LStore: IAefosLazSessionStore;
  LE1, LE2, LLoaded: TAefosSessionEntry;
  LId1, LId2: UnicodeString;
  LList: TArray<TAefosSessionEntry>;
  LMsgsJson, LListJson, LRaw, LFilePath: UnicodeString;

begin
  LRoot := TPath.Combine(TPath.GetTempPath,
    'aefos-sesstest-' + FormatDateTime('hhnnsszzz', Now));
  Writeln('== Aefos Lazarus session store proof ==');
  Writeln('root: ', LRoot);

  LStore := TAefosLazJsonSessionStore.Create(LRoot);

  // --- 1. save two sessions (e1 older, e2 newer) -------------------------
  LId1 := NewSessionId;
  LE1 := Default(TAefosSessionEntry);
  LE1.Id := LId1;
  LE1.Title := 'First chat';
  LE1.Created := IncHour(Now, -2);
  LE1.Updated := IncHour(Now, -2);   // older
  LE1.Count := 2;
  LE1.Messages := [Msg('user', 'hello world'),
                   Msg('assistant', 'hi there, friend')];
  LStore.Save(LE1);

  LId2 := NewSessionId;
  LE2 := Default(TAefosSessionEntry);
  LE2.Id := LId2;
  LE2.Title := 'Second chat';
  LE2.Created := Now;
  LE2.Updated := Now;                // newer
  LE2.Count := 1;
  LE2.Messages := [Msg('user', 'a later question')];
  LStore.Save(LE2);

  Check(LId1 <> LId2, 'session ids are distinct');

  // --- 2. list: newest-first, light rows ---------------------------------
  LList := LStore.List;
  Check(Length(LList) = 2, 'list returns both sessions');
  if Length(LList) = 2 then
  begin
    Check(LList[0].Id = LId2, 'list sorted Updated DESC (newest first)');
    Check(LList[0].Title = 'Second chat', 'newest row title');
    Check(LList[0].Count = 1, 'row carries the user-message count');
    Check(Length(LList[0].Messages) = 0, 'list rows are light (no messages)');
    Check(LList[1].Id = LId1, 'older session is second');
  end;

  // --- 3. load: full round-trip ------------------------------------------
  Check(LStore.TryLoad(LId1, LLoaded), 'TryLoad the older session');
  Check(LLoaded.Title = 'First chat', 'loaded title round-trips');
  Check(LLoaded.Count = 2, 'loaded count round-trips');
  Check(Length(LLoaded.Messages) = 2, 'loaded messages count');
  if Length(LLoaded.Messages) = 2 then
  begin
    Check(LLoaded.Messages[0].Role = 'user', 'message[0] role');
    Check(LLoaded.Messages[0].Text = 'hello world', 'message[0] text');
    Check(LLoaded.Messages[1].Role = 'assistant', 'message[1] role');
    Check(LLoaded.Messages[1].Text = 'hi there, friend', 'message[1] text');
  end;
  // The Updated stamp survives the ISO round-trip to ~second precision.
  Check(Abs(LLoaded.Updated - LE1.Updated) < (1 / 86400.0) * 2,
    'Updated round-trips through ISO-8601');

  // --- 4a. on-disk location + format (one-brain: Delphi-importable) -------
  LFilePath := TPath.Combine(TPath.Combine(LRoot, 'sessions'), LId1 + '.json');
  Check(TFile.Exists(LFilePath), 'file is at <root>\sessions\<id>.json (shared root)');
  if TFile.Exists(LFilePath) then
  begin
    LRaw := TFile.ReadAllText(LFilePath, TEncoding.UTF8);
    Check(Pos('"cli"', LRaw) > 0, 'file carries the Delphi legacy "cli" key');
    Check(Pos('"project"', LRaw) > 0, 'file carries the Delphi legacy "project" key');
    Check(Pos('"messages"', LRaw) > 0, 'file carries the messages array');
    // ISO-8601 (DateToISO8601): a date/time with a "T" separator and hyphens.
    Check((Pos('"updated"', LRaw) > 0) and (Pos('T', LRaw) > 0)
      and (Pos('-', LRaw) > 0), 'updated is ISO-8601 (Delphi import wire format)');
  end;

  // --- 4b. render serializers --------------------------------------------
  LMsgsJson := TAefosSessionJson.BuildMessagesJson(LLoaded.Messages);
  Check((Pos('role', LMsgsJson) > 0) and (Pos('hello world', LMsgsJson) > 0)
    and (Pos('hi there', LMsgsJson) > 0),
    'BuildMessagesJson yields the dsReplay {role,text} array');

  LListJson := TAefosSessionJson.BuildSessionsListJson(LList, LId2);
  Check(Pos('Second chat', LListJson) > 0, 'BuildSessionsListJson lists titles');
  // fpjson serializes spaced ("current" : true); normalize the non-string tokens
  // (whitespace-insensitive JSON) before asserting the flag/empty values. Titles
  // are asserted separately above, so stripping spaces here is safe.
  LListJson := StringReplace(LListJson, ' ', '', [rfReplaceAll]);
  Check(Pos('"current":true', LListJson) > 0,
    'the current session is flagged (dsShowSessions CURRENT badge)');
  Check(Pos('"cli":""', LListJson) > 0, 'cli is empty (vendor-neutral UI)');

  // --- 5. IsValidId guards a path escape ---------------------------------
  Check(TAefosSessionJson.IsValidId(LId1), 'a real UUID is a valid id');
  Check(not TAefosSessionJson.IsValidId('..'), 'reject ".."');
  Check(not TAefosSessionJson.IsValidId('a/b'), 'reject a separator');
  Check(not TAefosSessionJson.IsValidId('C:\evil'), 'reject a rooted path');
  Check(not TAefosSessionJson.IsValidId(''), 'reject an empty id');

  // --- 6. delete ---------------------------------------------------------
  LStore.Delete(LId1);
  LList := LStore.List;
  Check(Length(LList) = 1, 'delete removes the row');
  Check((Length(LList) = 1) and (LList[0].Id = LId2),
    'the surviving row is the other session');

  // Clean up the temp tree (best-effort).
  try
    TDirectory.Delete(LRoot, True);
  except
  end;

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
