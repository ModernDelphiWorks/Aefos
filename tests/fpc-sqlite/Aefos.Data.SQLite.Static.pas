unit Aefos.Data.SQLite.Static;

{$IFDEF FPC}{$mode delphi}{$H+}{$ENDIF}

{ PROBE binding: minimal FPC bindings for a STATICALLY LINKED SQLite (no DLL).

  This proves the FPC/Lazarus edition can operate SQLite by the SAME route the
  libvterm engine uses: the amalgamation sqlite3.c is compiled by the mingw i686
  gcc into a COFF i386 object (scripts\build-sqlite-fpc.ps1) which FPC links via a
  LINK directive, plus the mingw UCRT + mingwex + libgcc + kernel32 import libs
  that satisfy SQLite's CRT / compiler-helper / Win32 references.

  Under FPC, cdecl externals with no `name` let FPC mangle sqlite3_xxx -> the
  object's exported _sqlite3_xxx symbol, so no per-symbol name override is needed.
  There is DELIBERATELY no Delphi arm here: the Delphi edition uses FireDAC's own
  bundled SQLite, not this object. }

interface

{$IFDEF FPC}
  {$LINK ../../source/data/ThirdParty/sqlite/obj/sqlite3_fpc.o}
  {$LINKLIB mingwex}
  {$LINKLIB ucrt}
  {$LINKLIB gcc}
  {$LINKLIB kernel32}
{$ENDIF}

const
  SQLITE_OK   = 0;
  SQLITE_ROW  = 100;
  SQLITE_DONE = 101;

  SQLITE_OPEN_READWRITE = $00000002;
  SQLITE_OPEN_CREATE    = $00000004;

type
  PSQLite3 = Pointer;
  PSQLite3Stmt = Pointer;
  TSQLiteExecCallback = function(user: Pointer; ncols: Integer;
    values: PPAnsiChar; names: PPAnsiChar): Integer; cdecl;

function sqlite3_libversion: PAnsiChar; cdecl;
  external;
function sqlite3_open_v2(filename: PAnsiChar; var ppDb: PSQLite3;
  flags: Integer; zVfs: PAnsiChar): Integer; cdecl;
  external;
function sqlite3_exec(db: PSQLite3; sql: PAnsiChar; cb: TSQLiteExecCallback;
  user: Pointer; errmsg: PPAnsiChar): Integer; cdecl;
  external;
function sqlite3_prepare_v2(db: PSQLite3; zSql: PAnsiChar; nByte: Integer;
  var ppStmt: PSQLite3Stmt; pzTail: PPAnsiChar): Integer; cdecl;
  external;
function sqlite3_step(stmt: PSQLite3Stmt): Integer; cdecl;
  external;
function sqlite3_column_count(stmt: PSQLite3Stmt): Integer; cdecl;
  external;
function sqlite3_column_int(stmt: PSQLite3Stmt; iCol: Integer): Integer; cdecl;
  external;
function sqlite3_column_text(stmt: PSQLite3Stmt; iCol: Integer): PAnsiChar; cdecl;
  external;
function sqlite3_finalize(stmt: PSQLite3Stmt): Integer; cdecl;
  external;
function sqlite3_close(db: PSQLite3): Integer; cdecl;
  external;
function sqlite3_errmsg(db: PSQLite3): PAnsiChar; cdecl;
  external;

implementation

end.
