program AefosComponentsTests;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

{$APPTYPE CONSOLE}
{$R+}

uses
  SysUtils,
  AefosComponents.TestCases;

var
  I: Integer;
  LProc: TAefosTestProc;
begin
  if RunStdioChildIfRequested then
    Exit;
  {$IFNDEF FPC}
  ReportMemoryLeaksOnShutdown := True;
  {$ENDIF}
  try
    for I := 0 to TestCaseCount - 1 do
    begin
      LProc := TestCaseProc(I);
      if Assigned(LProc) then
        LProc();
    end;

    WriteLn('');
    WriteLn(Format('Summary: %d/%d assertions passed, %d failed.',
      [GPassedTests, GTotalTests, GFailedTests]));
    if GFailedTests > 0 then
      ExitCode := 1
    else
      ExitCode := 0;
  except
    on E: Exception do
    begin
      WriteLn('UNHANDLED EXCEPTION: ', E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
