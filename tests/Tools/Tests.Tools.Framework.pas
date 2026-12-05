unit Tests.Tools.Framework;

{
  Minimal self-contained console assertion harness for the Aefos.Tools
  suite. No DUnit/DUnitX dependency — builds and runs standalone with dcc32 so
  the pure tool engine can be validated without the IDE or OTA.

  Usage:
    Check(cond, 'name');
    CheckEqualStr(expected, actual, 'name');
    CheckEqualInt(expected, actual, 'name');
    ...
    PrintSummary('Suite name');
    ExitCode := FailureCount;  // non-zero on any failure
}

interface

procedure Check(const ACondition: Boolean; const AName: string);
procedure CheckEqualStr(const AExpected, AActual, AName: string);
procedure CheckEqualInt(const AExpected, AActual: Integer; const AName: string);
function FailureCount: Integer;
procedure PrintSummary(const ASuite: string);

implementation

uses
  System.SysUtils;

var
  GPass: Integer = 0;
  GFail: Integer = 0;

// Renders control chars visibly so a CRLF / LF mismatch is readable in output.
function _Visible(const AText: string): string;
begin
  Result := AText;
  Result := StringReplace(Result, #13, '\r', [rfReplaceAll]);
  Result := StringReplace(Result, #10, '\n', [rfReplaceAll]);
  Result := StringReplace(Result, #9, '\t', [rfReplaceAll]);
end;

procedure _Pass(const AName: string);
begin
  Inc(GPass);
  Writeln('  PASS  ' + AName);
end;

procedure _Fail(const AName, ADetail: string);
begin
  Inc(GFail);
  Writeln('  FAIL  ' + AName);
  if ADetail <> '' then
    Writeln('        ' + ADetail);
end;

procedure Check(const ACondition: Boolean; const AName: string);
begin
  if ACondition then
    _Pass(AName)
  else
    _Fail(AName, '');
end;

procedure CheckEqualStr(const AExpected, AActual, AName: string);
begin
  if AExpected = AActual then
    _Pass(AName)
  else
    _Fail(AName, Format('expected "%s" got "%s"',
      [_Visible(AExpected), _Visible(AActual)]));
end;

procedure CheckEqualInt(const AExpected, AActual: Integer; const AName: string);
begin
  if AExpected = AActual then
    _Pass(AName)
  else
    _Fail(AName, Format('expected %d got %d', [AExpected, AActual]));
end;

function FailureCount: Integer;
begin
  Result := GFail;
end;

procedure PrintSummary(const ASuite: string);
begin
  Writeln('');
  Writeln(Format('%s: %d passed, %d failed (%d total)',
    [ASuite, GPass, GFail, GPass + GFail]));
end;

end.
