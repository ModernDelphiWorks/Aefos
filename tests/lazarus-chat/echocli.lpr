program echocli;

{$mode delphiunicode}{$H+}
{$APPTYPE CONSOLE}

{ A stand-in "AI CLI" for cliprobe: writes its LAST argument to stdout as UTF-8
  and exits 0.

  That is exactly the contract the shared dispatcher relies on from every real
  executor -- TCliCommandLine.Build appends the prompt as the last token, and the
  CLI answers on stdout. This one ignores the driver's flags (it is not
  pretending to be any particular CLI; each real CLI's flag dialect is the
  driver's business and is unit-tested there) and echoes the prompt back, so the
  probe can assert that what the chat SENT is what the child RECEIVED and what
  came back through the decode + streaming path.

  Two deliberate choices make it behave like a REAL CLI rather than like a naive
  FPC console app, so the probe tests the transport and not this stub:

    * it parses GetCommandLineW / CommandLineToArgvW rather than using ParamStr.
      The dispatcher spawns via CreateProcessW with a UTF-16 command line, which
      is what a real CLI parses; FPC's ParamStr goes through the ANSI command
      line and would corrupt a non-ASCII prompt before the probe could see it.
    * it writes RAW UTF-8 BYTES with WriteFile rather than using Write(). FPC's
      Write converts a UnicodeString to the console/system codepage, so a
      non-ASCII reply would leave as cp1252 and the dispatcher's (correct) UTF-8
      carry decoder would rightly reject it. Real CLIs emit UTF-8.

  It also writes one line to stderr, so the probe exercises BOTH redirected
  streams and the two-stream completion fan-in. }

uses
  SysUtils,
  Windows;

// CommandLineToArgvW lives in shell32, which FPC's Windows unit does not import.
// Declared here directly rather than pulling in a whole shell unit for one call.
function CommandLineToArgvW(ALpCmdLine: PWideChar;
  out ANumArgs: Integer): PPWideChar; stdcall;
  external 'shell32.dll' name 'CommandLineToArgvW';

var
  GArgv: PPWideChar;
  GArgc: Integer;
  GPrompt: UnicodeString;
  GBytes: TBytes;
  GWritten: DWORD;
  GErr: AnsiString;

begin
  GArgv := CommandLineToArgvW(GetCommandLineW, GArgc);
  if (GArgv = nil) or (GArgc < 2) then
  begin
    GErr := 'echocli: no arguments'#13#10;
    WriteFile(GetStdHandle(STD_ERROR_HANDLE), GErr[1], Length(GErr),
      GWritten, nil);
    Halt(2);
  end;
  try
    // argv[0] is the exe; the LAST element is the prompt the dispatcher appended.
    GPrompt := UnicodeString((GArgv + (GArgc - 1))^);
    // stderr first: proves the stderr pipe is read and that a stderr write on a
    // SUCCESSFUL run is not surfaced as an error (the dispatcher only forwards
    // stderr text when the exit code is non-zero).
    GErr := AnsiString('echocli: ' + IntToStr(GArgc) + ' args'#13#10);
    WriteFile(GetStdHandle(STD_ERROR_HANDLE), GErr[1], Length(GErr),
      GWritten, nil);
    GBytes := TEncoding.UTF8.GetBytes(GPrompt);
    if Length(GBytes) > 0 then
      WriteFile(GetStdHandle(STD_OUTPUT_HANDLE), GBytes[0], Length(GBytes),
        GWritten, nil);
  finally
    LocalFree(HLOCAL(GArgv));
  end;
  Halt(0);
end.
