program memoryprobe;

{$mode delphi}{$H+}

{ Headless proof of the composer's global "memory" store (the brain button):
  TAefosLazMemoryStore round-trips the SHARED %APPDATA%\Aefos\memory.md file that
  the RAD Studio plugin also reads/writes. Deterministic and offline -- it points
  the store at a temp root, so the user's real memory file is never touched.

  Proves: save -> load returns the same text; a UTF-8 BOM is written (byte-compat
  with the Delphi twin's TFile.WriteAllText + TEncoding.UTF8); load of an absent
  file is ''; multibyte UTF-8 survives; save overwrites; leading/trailing
  whitespace is trimmed on load. Exit 0 = all pass. }

uses
  Classes, SysUtils,
  Aefos.Lazarus.MemoryStore;

var
  GFailures: Integer = 0;

procedure Check(const AName: string; const ACond: Boolean);
begin
  if ACond then
    Writeln('  ok   ', AName)
  else
  begin
    Writeln('  FAIL ', AName);
    Inc(GFailures);
  end;
end;

function ReadRawBytes(const APath: string): TBytes;
var
  LStream: TFileStream;
begin
  SetLength(Result, 0);
  LStream := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, LStream.Size);
    if LStream.Size > 0 then
      LStream.ReadBuffer(Result[0], LStream.Size);
  finally
    LStream.Free;
  end;
end;

var
  LRoot: string;
  LPath: string;
  LText: string;
  LUtf8: string;
  LBytes: TBytes;
begin
  LRoot := IncludeTrailingPathDelimiter(GetTempDir)
    + 'aefos-memprobe-' + IntToStr(GetProcessID);
  ForceDirectories(LRoot);
  LPath := IncludeTrailingPathDelimiter(LRoot) + 'memory.md';
  try
    Writeln('memoryprobe: root=', LRoot);

    // Absent file -> empty.
    if FileExists(LPath) then DeleteFile(LPath);
    Check('absent file loads as empty', TAefosLazMemoryStore.Load(LRoot) = '');

    // ASCII round-trip.
    LText := 'Always prefer records over classes.';
    TAefosLazMemoryStore.Save(LRoot, LText);
    Check('ascii round-trips', TAefosLazMemoryStore.Load(LRoot) = LText);

    // A UTF-8 BOM is written (byte-compat with the Delphi twin).
    LBytes := ReadRawBytes(LPath);
    Check('utf-8 BOM written',
      (Length(LBytes) >= 3) and (LBytes[0] = $EF) and (LBytes[1] = $BB)
        and (LBytes[2] = $BF));

    // Multibyte UTF-8 survives (accented + a non-latin sample). Built from bytes
    // so the source stays ASCII (no BOM needed on this .lpr).
    LUtf8 := 'ca' + Chr($C3) + Chr($A7) + 'ao ' + Chr($E2) + Chr($9C) + Chr($93);
    TAefosLazMemoryStore.Save(LRoot, LUtf8);
    Check('utf-8 multibyte round-trips',
      TAefosLazMemoryStore.Load(LRoot) = LUtf8);

    // Overwrite (Save replaces, never appends).
    TAefosLazMemoryStore.Save(LRoot, 'second');
    Check('save overwrites', TAefosLazMemoryStore.Load(LRoot) = 'second');

    // Load trims surrounding whitespace (mirrors the Delphi Trim).
    TAefosLazMemoryStore.Save(LRoot, '  padded  ' + sLineBreak);
    Check('load trims whitespace', TAefosLazMemoryStore.Load(LRoot) = 'padded');

    // Empty save then load -> empty.
    TAefosLazMemoryStore.Save(LRoot, '');
    Check('empty save loads as empty', TAefosLazMemoryStore.Load(LRoot) = '');
  finally
    if FileExists(LPath) then DeleteFile(LPath);
    RemoveDir(LRoot);
  end;

  Writeln;
  if GFailures = 0 then
  begin
    Writeln('MEMORY STORE PROBE: PASSED');
    ExitCode := 0;
  end
  else
  begin
    Writeln('MEMORY STORE PROBE: FAILED (', GFailures, ' assertion(s))');
    ExitCode := 1;
  end;
end.
