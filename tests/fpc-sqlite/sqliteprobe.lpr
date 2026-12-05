{ sqliteprobe - viability proof that FPC 3.2.2 (i386-win32) operates SQLite
  STATICALLY (no sqlite3.dll), via the mingw-i686 COFF object of the
  amalgamation, exactly like the libvterm engine links its object.

  It exercises the round-trip the shared aefos.db needs: open/create a .db,
  CREATE TABLE, INSERT (int + UTF-8 multibyte text), SELECT the values back,
  close. It also re-opens the file in a second connection to prove the on-disk
  format is durable/standard SQLite (the same file FireDAC reads on the Delphi
  side). Prints AEFOS_SQLITE_OK ... on success; exit code 0/1.

  BUILD (from repo root), object first:
    powershell scripts\build-sqlite-fpc.ps1
    <fpc>\fpc.exe -Mdelphi -O2 -Futests\fpc-sqlite \
      -Fl"<mingw>\i686-w64-mingw32\lib" \
      -Fl"<mingw>\i686-w64-mingw32\<ver>" tests\fpc-sqlite\sqliteprobe.lpr }
program sqliteprobe;

{$mode delphi}{$H+}

uses
  SysUtils, Aefos.Data.SQLite.Static;

const
  { UTF-8 multibyte: "sessão café — 日本語" exercises 2-, 3-byte sequences and
    an em dash, the kind of text a chat session title carries. }
  CUtf8Text = 'sess'#$C3#$A3'o caf'#$C3#$A9' '#$E2#$80#$94' '#$E6#$97#$A5#$E6#$9C#$AC#$E8#$AA#$9E;
  CIntVal   = 424242;

var
  GFailReason: string;

function OpenDb(const APath: string; out ADb: PSQLite3): Boolean;
begin
  ADb := nil;
  Result := sqlite3_open_v2(PAnsiChar(AnsiString(APath)), ADb,
    SQLITE_OPEN_READWRITE or SQLITE_OPEN_CREATE, nil) = SQLITE_OK;
  if not Result then
    GFailReason := 'open_v2 failed';
end;

function Exec(ADb: PSQLite3; const ASql: string): Boolean;
var
  LErr: PAnsiChar;
begin
  LErr := nil;
  Result := sqlite3_exec(ADb, PAnsiChar(AnsiString(ASql)), nil, nil, @LErr) = SQLITE_OK;
  if not Result then
    GFailReason := 'exec failed: ' + string(AnsiString(sqlite3_errmsg(ADb)));
end;

{ Reads the single (int_col, txt_col) row back; returns the values via out. }
function ReadBack(ADb: PSQLite3; out AInt: Integer; out AText: AnsiString): Boolean;
var
  LStmt: PSQLite3Stmt;
  LRc: Integer;
begin
  Result := False;
  AInt := 0; AText := '';
  LStmt := nil;
  if sqlite3_prepare_v2(ADb, 'SELECT int_col, txt_col FROM probe', -1, LStmt, nil) <> SQLITE_OK then
  begin
    GFailReason := 'prepare failed: ' + string(AnsiString(sqlite3_errmsg(ADb)));
    Exit;
  end;
  LRc := sqlite3_step(LStmt);
  if LRc = SQLITE_ROW then
  begin
    AInt := sqlite3_column_int(LStmt, 0);
    AText := AnsiString(sqlite3_column_text(LStmt, 1));
    Result := True;
  end
  else
    GFailReason := 'step returned ' + IntToStr(LRc) + ' (no row)';
  sqlite3_finalize(LStmt);
end;

var
  LDbPath: string;
  LDb: PSQLite3;
  LGotInt: Integer;
  LGotText: AnsiString;
  LInsert: string;
  LSessStmt: PSQLite3Stmt;
begin
  GFailReason := '';
  LDbPath := ExtractFilePath(ParamStr(0)) + 'aefos_probe.db';
  if FileExists(LDbPath) then DeleteFile(LDbPath);
  if FileExists(LDbPath + '-wal') then DeleteFile(LDbPath + '-wal');
  if FileExists(LDbPath + '-shm') then DeleteFile(LDbPath + '-shm');

  WriteLn('sqlite version: ', string(AnsiString(sqlite3_libversion)));

  // ---- Phase A: create + write + read back in one connection --------------
  if not OpenDb(LDbPath, LDb) then begin WriteLn('AEFOS_SQLITE_FAIL ', GFailReason); Halt(1); end;
  if not Exec(LDb, 'PRAGMA journal_mode=WAL') then begin WriteLn('AEFOS_SQLITE_FAIL ', GFailReason); Halt(1); end;
  if not Exec(LDb, 'CREATE TABLE probe (int_col INTEGER, txt_col TEXT)') then
    begin WriteLn('AEFOS_SQLITE_FAIL ', GFailReason); Halt(1); end;
  LInsert := 'INSERT INTO probe (int_col, txt_col) VALUES (' + IntToStr(CIntVal) +
    ', ''' + CUtf8Text + ''')';
  if not Exec(LDb, LInsert) then begin WriteLn('AEFOS_SQLITE_FAIL ', GFailReason); Halt(1); end;
  if not ReadBack(LDb, LGotInt, LGotText) then begin WriteLn('AEFOS_SQLITE_FAIL ', GFailReason); Halt(1); end;
  sqlite3_close(LDb);

  if LGotInt <> CIntVal then begin WriteLn('AEFOS_SQLITE_FAIL int mismatch ', LGotInt); Halt(1); end;
  if LGotText <> CUtf8Text then begin WriteLn('AEFOS_SQLITE_FAIL utf8 mismatch bytes=', Length(LGotText)); Halt(1); end;

  // ---- Phase B: REOPEN a fresh connection -> proves durable standard format
  LDb := nil;
  if not OpenDb(LDbPath, LDb) then begin WriteLn('AEFOS_SQLITE_FAIL reopen ', GFailReason); Halt(1); end;
  LGotInt := 0; LGotText := '';
  if not ReadBack(LDb, LGotInt, LGotText) then begin WriteLn('AEFOS_SQLITE_FAIL reopen-read ', GFailReason); Halt(1); end;
  sqlite3_close(LDb);
  if (LGotInt <> CIntVal) or (LGotText <> CUtf8Text) then
    begin WriteLn('AEFOS_SQLITE_FAIL reopen data mismatch'); Halt(1); end;

  // ---- Phase C: the REAL Delphi sessions schema round-trips ----------------
  // Mirrors source\chat\Core\Aefos.OTA.Chat.Core.SessionStore.SQLite.pas so this
  // proves the shared aefos.db `sessions` table is writable/readable from FPC.
  LDb := nil;
  if not OpenDb(LDbPath, LDb) then begin WriteLn('AEFOS_SQLITE_FAIL sess-open ', GFailReason); Halt(1); end;
  if not Exec(LDb,
    'CREATE TABLE IF NOT EXISTS sessions (' +
    '  id TEXT PRIMARY KEY, title TEXT, cli TEXT, project TEXT,' +
    '  updated TEXT, msg_count INTEGER, messages_json TEXT)') then
    begin WriteLn('AEFOS_SQLITE_FAIL sess-schema ', GFailReason); Halt(1); end;
  if not Exec(LDb,
    'INSERT OR REPLACE INTO sessions (id,title,cli,project,updated,msg_count,messages_json)' +
    ' VALUES (''s1'', ''' + CUtf8Text + ''', ''ollama'', ''demo'', ''2026-07-17T10:00:00'', 2,' +
    ' ''[{"role":"user","text":"oi"}]'')') then
    begin WriteLn('AEFOS_SQLITE_FAIL sess-insert ', GFailReason); Halt(1); end;
  LSessStmt := nil;
  if sqlite3_prepare_v2(LDb, 'SELECT msg_count, title FROM sessions WHERE id=''s1''', -1, LSessStmt, nil) <> SQLITE_OK then
    begin WriteLn('AEFOS_SQLITE_FAIL sess-prepare ', string(AnsiString(sqlite3_errmsg(LDb)))); Halt(1); end;
  if sqlite3_step(LSessStmt) <> SQLITE_ROW then
    begin WriteLn('AEFOS_SQLITE_FAIL sess-norow'); Halt(1); end;
  LGotInt := sqlite3_column_int(LSessStmt, 0);
  LGotText := AnsiString(sqlite3_column_text(LSessStmt, 1));
  sqlite3_finalize(LSessStmt);
  sqlite3_close(LDb);
  if (LGotInt <> 2) or (LGotText <> CUtf8Text) then
    begin WriteLn('AEFOS_SQLITE_FAIL sess data mismatch count=', LGotInt); Halt(1); end;

  WriteLn('AEFOS_SQLITE_OK int=', CIntVal, ' utf8bytes=', Length(CUtf8Text),
          ' sessions-schema=ok magic=SQLite3 file="', LDbPath, '"');
  Halt(0);
end.
