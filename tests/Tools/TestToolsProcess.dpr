program TestToolsProcess;

{$APPTYPE CONSOLE}

(*
  Standalone validation of Aefos.Tools.Process + Aefos.Tools.PyTool.
  Spawns real Windows processes:
    - sort.exe   : stdin -> stdout capture (deterministic)
    - cmd /c exit: non-zero exit code
    - ping       : timeout + kill
  Plus a real Python round-trip through the example tool when an interpreter is
  found on the machine (skipped otherwise).

  ExitCode = number of failed assertions.
*)

uses
  System.SysUtils,
  System.IOUtils,
  Tests.Tools.Framework,
  Aefos.Tools.Process,
  Aefos.Tools.PyTool;

procedure TestStdInOut;
var
  R: TToolProcessResult;
begin
  Writeln('-- TProcessRunner.Run: stdin -> stdout (sort) --');
  // sort reads stdin lines and writes them sorted to stdout.
  R := TProcessRunner.Run('sort', '', 'banana'#13#10'apple'#13#10'cherry'#13#10, '', 5000);
  Check(R.Ok, 'sort completed with exit 0');
  CheckEqualStr('completed', R.OutcomeText, 'outcome = completed');
  Check(Pos('apple', R.StdOut) < Pos('banana', R.StdOut), 'apple before banana');
  Check(Pos('banana', R.StdOut) < Pos('cherry', R.StdOut), 'banana before cherry');
end;

procedure TestExitCode;
var
  R: TToolProcessResult;
begin
  Writeln('-- TProcessRunner.Run: non-zero exit code --');
  R := TProcessRunner.Run('cmd.exe', '/c exit 7', '', '', 5000);
  Check(R.Outcome = poCompleted, 'completed (process ran)');
  Check(not R.Ok, 'Ok is false on non-zero exit');
  CheckEqualInt(7, R.ExitCode, 'exit code captured = 7');
end;

procedure TestTimeout;
var
  R: TToolProcessResult;
begin
  Writeln('-- TProcessRunner.Run: timeout + kill --');
  // ping -n 4 ~ 3s of work; we allow only 600ms.
  R := TProcessRunner.Run('cmd.exe', '/c ping -n 4 127.0.0.1', '', '', 600);
  Check(R.Outcome = poTimedOut, 'outcome = timed-out');
  CheckEqualStr('timed-out', R.OutcomeText, 'OutcomeText = timed-out');
end;

procedure TestSpawnError;
var
  R: TToolProcessResult;
begin
  Writeln('-- TProcessRunner.Run: spawn error --');
  R := TProcessRunner.Run('this_exe_does_not_exist_12345.exe', '', '', '', 2000);
  Check(R.Outcome = poSpawnError, 'outcome = spawn-error for missing exe');
end;

procedure TestPythonRoundTrip;
var
  LPy, LScript: string;
  R: TToolProcessResult;
begin
  Writeln('-- PyTool: real Python round-trip (example tool) --');
  LPy := TPythonRunner.ResolveInterpreter('');
  if LPy = '' then
  begin
    Writeln('  SKIP  no python interpreter on this machine');
    Exit;
  end;
  LScript := 'source\mcp\Tools\pytools\echo_upper\main.py';
  if not TFile.Exists(LScript) then
  begin
    Writeln('  SKIP  example tool not found (run from repo root)');
    Exit;
  end;
  R := TPythonRunner.RunScript(LPy, LScript, '{"text":"delphi"}', '', 10000);
  Check(R.Ok, 'python tool exit 0');
  Check(Pos('DELPHI', R.StdOut) > 0, 'stdout contains uppercased result');
end;

begin
  try
    Writeln('=== Aefos.Tools.Process / PyTool ===');
    TestStdInOut;
    TestExitCode;
    TestTimeout;
    TestSpawnError;
    TestPythonRoundTrip;
    PrintSummary('Tools.Process');
    ExitCode := FailureCount;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ' + E.ClassName + ': ' + E.Message);
      ExitCode := 255;
    end;
  end;
end.
