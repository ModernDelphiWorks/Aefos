program licenseprobe;

{$mode delphi}{$H+}

{ Headless proof of the license CORE (Aefos.License.Client) under FPC 3.2.2 - the
  cross-compiler engine the Lazarus edition shares with the Delphi plugin. Offline
  only: it exercises LicenseFingerprint / LicenseCurrent / LicenseIsUsable, which
  never touch the network. The runner points %APPDATA% at a throwaway folder so
  the developer's real %APPDATA%\Aefos\license.dat is never read or written.

  Proves the state machine the gate depends on:
   - no store            -> lsTrial, 14 day(s) left, usable;
   - fingerprint         -> 64 lowercase hex chars, stable across calls;
   - elapsed trial       -> lsUnlicensed, not usable;
   - cached key in grace -> lsActive, usable (free tier honored as-is);
   - anti-tamper         -> a plaintext "pro" tier with NO signed token is capped
                            to "free" (still lsActive within grace);
   - expired key         -> lsExpired, not usable;
   - grace elapsed       -> lsExpired, not usable.
  Exit 0 = all pass. }

uses
  Classes, SysUtils, DateUtils,
  Aefos.License.Client;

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

// %APPDATA%\Aefos\license.dat - the SAME path the client uses (APPDATA is the
// sandbox root the runner set).
function StorePath: string;
begin
  Result := IncludeTrailingPathDelimiter(GetEnvironmentVariable('APPDATA'))
    + 'Aefos' + PathDelim + 'license.dat';
end;

procedure WriteStore(const AJson: string);
var
  LStream: TFileStream;
  LBytes: TBytes;
begin
  ForceDirectories(ExtractFilePath(StorePath));
  LStream := TFileStream.Create(StorePath, fmCreate or fmShareDenyWrite);
  try
    LBytes := TEncoding.UTF8.GetBytes(AJson);
    if Length(LBytes) > 0 then
      LStream.WriteBuffer(LBytes[0], Length(LBytes));
  finally
    LStream.Free;
  end;
end;

procedure DropStore;
begin
  if FileExists(StorePath) then
    DeleteFile(StorePath);
end;

// ISO-8601 UTC stamp N days from now (negative = in the past) in the client's
// own format (DateToISO8601 over a UTC instant).
function IsoDaysFromNow(const ADays: Integer): string;
begin
  Result := DateToISO8601(IncDay(LocalTimeToUniversal(Now), ADays), True);
end;

function IsHexLower(const AText: string): Boolean;
var
  LIndex: Integer;
  LCh: Char;
begin
  Result := Length(AText) = 64;
  if not Result then
    Exit;
  for LIndex := 1 to Length(AText) do
  begin
    LCh := AText[LIndex];
    if not (((LCh >= '0') and (LCh <= '9')) or ((LCh >= 'a') and (LCh <= 'f'))) then
      Exit(False);
  end;
end;

var
  LInfo: TAefosLicenseInfo;
  LFp1, LFp2: string;
begin
  Writeln('licenseprobe: APPDATA=', GetEnvironmentVariable('APPDATA'));

  // 1) Fingerprint is 64 lowercase hex chars and stable across calls.
  LFp1 := LicenseFingerprint;
  LFp2 := LicenseFingerprint;
  Check('fingerprint is 64 lowercase hex', IsHexLower(LFp1));
  Check('fingerprint stable across calls', LFp1 = LFp2);

  // 2) No store -> fresh trial (stamps trial_first_utc), 14 days, usable.
  DropStore;
  LInfo := LicenseCurrent;
  Check('fresh: state = trial', LInfo.State = lsTrial);
  Check('fresh: 14 day(s) left', LInfo.TrialDaysLeft = 14);
  Check('fresh: usable', LicenseIsUsable);

  // 3) Elapsed trial -> unlicensed, not usable.
  WriteStore('{"trial_first_utc":"' + IsoDaysFromNow(-30) + '"}');
  LInfo := LicenseCurrent;
  Check('elapsed trial: state = unlicensed', LInfo.State = lsUnlicensed);
  Check('elapsed trial: not usable', not LicenseIsUsable);

  // 4) Cached key within grace, free tier -> active, usable, tier free.
  WriteStore('{"key":"AEFOS-TEST","last_ok_utc":"' + IsoDaysFromNow(0)
    + '","expires_at":"","tier":"free"}');
  LInfo := LicenseCurrent;
  Check('grace key: state = active', LInfo.State = lsActive);
  Check('grace key: usable', LicenseIsUsable);
  Check('grace key: tier = free', SameText(LInfo.Tier, 'free'));

  // 5) Anti-tamper: plaintext "pro" with NO token -> tier capped to free.
  WriteStore('{"key":"AEFOS-TEST","last_ok_utc":"' + IsoDaysFromNow(0)
    + '","expires_at":"","tier":"pro"}');
  LInfo := LicenseCurrent;
  Check('tampered pro: state = active (within grace)', LInfo.State = lsActive);
  Check('tampered pro: tier capped to free', SameText(LInfo.Tier, 'free'));

  // 6) Expired key (expires_at in the past) -> expired, not usable.
  WriteStore('{"key":"AEFOS-TEST","last_ok_utc":"' + IsoDaysFromNow(0)
    + '","expires_at":"' + IsoDaysFromNow(-1) + '"}');
  LInfo := LicenseCurrent;
  Check('expired key: state = expired', LInfo.State = lsExpired);
  Check('expired key: not usable', not LicenseIsUsable);

  // 7) Grace elapsed (last check > 14 days ago, perpetual) -> expired.
  WriteStore('{"key":"AEFOS-TEST","last_ok_utc":"' + IsoDaysFromNow(-30)
    + '","expires_at":""}');
  LInfo := LicenseCurrent;
  Check('grace elapsed: state = expired', LInfo.State = lsExpired);
  Check('grace elapsed: not usable', not LicenseIsUsable);

  DropStore;

  Writeln;
  if GFailures = 0 then
  begin
    Writeln('LICENSE CORE PROBE: PASSED');
    ExitCode := 0;
  end
  else
  begin
    Writeln('LICENSE CORE PROBE: FAILED (', GFailures, ' assertion(s))');
    ExitCode := 1;
  end;
end.
