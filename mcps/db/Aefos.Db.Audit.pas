unit Aefos.Db.Audit;

{
  Write-audit for db_run_query (feat/ota-db-tools).

  Every write that actually EXECUTES is appended here — an accountable record of
  what the agent changed in the customer's database. The repo already has a
  SQLite-backed audit (source/data/Aefos.Data.AuditLog), but it is coupled to the
  shared Aefos.Data sessions database and the whole SQLite stack; pulling that
  into this standalone out-of-process .exe would be heavy coupling for one log
  line. A plain append-only text file is the simplest thing that records for real:

    %APPDATA%\Aefos\aefos-db-writes.log

  Format, one line per executed write (tab-separated, newest appended):
    <iso-timestamp>\t<connection>\trows=<n>\t<single-lined-sql>

  Failure policy: the audit is observability, NOT a gate. A logging failure is
  swallowed — it must never abort or fail the write the user authorised.

  RTL-only. GDbAuditPathOverride lets the headless test capture the log; '' in
  production.
}

interface

uses
  System.SysUtils,
  System.IOUtils;

// The append-only log file. Real path unless the test override is set.
function DbAuditLogPath: string;

// Appends one record for an executed write. Never raises.
procedure DbAuditWrite(const AConnectionName, ASql: string;
  const ARowsAffected: Integer);

var
  // Test-only: redirect the audit log. Empty in production.
  GDbAuditPathOverride: string = '';

implementation

function DbAuditLogPath: string;
var
  LAppData: string;
begin
  if GDbAuditPathOverride <> '' then
    Exit(GDbAuditPathOverride);
  LAppData := GetEnvironmentVariable('APPDATA');
  if LAppData = '' then
    LAppData := TPath.GetHomePath;
  Result := TPath.Combine(TPath.Combine(LAppData, 'Aefos'), 'aefos-db-writes.log');
end;

// Collapses newlines/tabs so one write is exactly one log line.
function _OneLine(const AText: string): string;
begin
  Result := StringReplace(AText, #13#10, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #10, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #13, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #9, ' ', [rfReplaceAll]);
end;

procedure DbAuditWrite(const AConnectionName, ASql: string;
  const ARowsAffected: Integer);
var
  LPath, LLine, LRows: string;
begin
  try
    LPath := DbAuditLogPath;
    ForceDirectories(ExtractFilePath(LPath));
    if ARowsAffected >= 0 then
      LRows := IntToStr(ARowsAffected)
    else
      LRows := '?';
    LLine :=
      FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', Now) + #9 +
      _OneLine(AConnectionName) + #9 +
      'rows=' + LRows + #9 +
      _OneLine(ASql) + sLineBreak;
    TFile.AppendAllText(LPath, LLine, TEncoding.UTF8);
  except
    // Observability, not a gate: never let a logging failure abort the write.
  end;
end;

end.
