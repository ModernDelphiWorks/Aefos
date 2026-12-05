program pytoolsstore;

{ Headless round-trip proof for Aefos.Lazarus.PyToolsStore - the LCL-free model
  behind the Lazarus "Python Tools" manager window.

  It exercises the SAME store the window drives (Save -> ListTools -> Load ->
  Delete) against a throwaway temp root, asserting every field survives the
  round-trip and that the on-disk shape is the drop-a-folder tool.json + main.py
  the RAD Studio MCP host expects. No LCL, no IDE - pure file/JSON.

  Run (build then execute; needs a real console, not a captured pipe):
    fpc -Fu..\..\source\lazarus\ide pytoolsstore.lpr
    .\pytoolsstore.exe
  Exit code 0 = all assertions passed. }

{$mode delphi}
{$H+}

uses
  SysUtils,
  Aefos.Lazarus.PyToolsStore;

var
  GFailures: Integer = 0;

procedure Check(const ACond: Boolean; const AWhat: string);
begin
  if ACond then
    WriteLn('  ok   - ', AWhat)
  else
  begin
    WriteLn('  FAIL - ', AWhat);
    Inc(GFailures);
  end;
end;

var
  LRoot, LError: string;
  LSpec, LBack: TAefosPyToolSpec;
  LNames: TAefosPyToolNames;
  LFound: Boolean;
  LIndex: Integer;
begin
  LRoot := IncludeTrailingPathDelimiter(GetTempDir)
    + 'aefos-pytools-proof-' + IntToStr(Random(1000000));
  WriteLn('PyTools store round-trip proof');
  WriteLn('root: ', LRoot);

  // 1. Save a tool with the default templates.
  LSpec.Name := 'shout_tool';
  LSpec.Description := 'Uppercases the input text.';
  LSpec.TimeoutMs := 12345;
  LSpec.SchemaJson := TAefosLazPyToolsStore.SchemaTemplate;
  LSpec.Code := TAefosLazPyToolsStore.MainPyTemplate;
  Check(TAefosLazPyToolsStore.Save(LRoot, LSpec, LError),
    'Save returns True (' + LError + ')');

  // 2. On-disk shape: <root>\shout_tool\tool.json + main.py exist.
  Check(FileExists(IncludeTrailingPathDelimiter(LRoot)
    + 'shout_tool' + PathDelim + 'tool.json'), 'tool.json written');
  Check(FileExists(IncludeTrailingPathDelimiter(LRoot)
    + 'shout_tool' + PathDelim + 'main.py'), 'main.py written');

  // 3. ListTools sees exactly the new tool.
  LNames := TAefosLazPyToolsStore.ListTools(LRoot);
  LFound := False;
  for LIndex := 0 to High(LNames) do
    if LNames[LIndex] = 'shout_tool' then
      LFound := True;
  Check(LFound, 'ListTools includes shout_tool');

  // 4. Load reads every field back.
  Check(TAefosLazPyToolsStore.Load(LRoot, 'shout_tool', LBack), 'Load returns True');
  Check(LBack.Name = 'shout_tool', 'name round-trips');
  Check(LBack.Description = 'Uppercases the input text.', 'description round-trips');
  Check(LBack.TimeoutMs = 12345, 'timeoutMs round-trips');
  Check(Pos('"text"', LBack.SchemaJson) > 0, 'inputSchema round-trips (has "text")');
  Check(Pos('json.load(sys.stdin)', LBack.Code) > 0, 'main.py body round-trips');

  // 5. Invalid name is rejected.
  LSpec.Name := 'bad name!';
  Check(not TAefosLazPyToolsStore.Save(LRoot, LSpec, LError),
    'Save rejects an invalid identifier');

  // 6. Invalid inputSchema is rejected.
  LSpec.Name := 'ok_name';
  LSpec.SchemaJson := '{ this is not json';
  Check(not TAefosLazPyToolsStore.Save(LRoot, LSpec, LError),
    'Save rejects malformed inputSchema');

  // 7. Delete removes the folder.
  Check(TAefosLazPyToolsStore.Delete(LRoot, 'shout_tool', LError),
    'Delete returns True (' + LError + ')');
  Check(not DirectoryExists(IncludeTrailingPathDelimiter(LRoot) + 'shout_tool'),
    'tool folder gone after Delete');

  // Cleanup best-effort.
  RemoveDir(LRoot);

  WriteLn;
  if GFailures = 0 then
  begin
    WriteLn('ALL PASSED');
    ExitCode := 0;
  end
  else
  begin
    WriteLn(GFailures, ' FAILURE(S)');
    ExitCode := 1;
  end;
end.
