unit Aefos.Db.Permissions;

{
  KEY 1 of the two-key write guard (feat/ota-db-tools).

  The whole point: `allow_write:true` is set by the AGENT (the LLM) — so on its
  own it lets the model self-grant write access, which is not a guard at all. A
  real guard puts the decision somewhere the LLM cannot reach. This unit is that
  place: a config file the model never touches.

    %APPDATA%\Aefos\aefos-db.ini   [Permissions]  AllowWrite=1

  Writing is OFF for EVERY database unless a human set AllowWrite=1 there. Default
  (file absent, section absent, key absent, or 0) = read-only. There is
  deliberately NO tool that flips this — a tool the agent could call would defeat
  the purpose, exactly like the terminal composer's hidden key. It is manual,
  human-only config.

  The file is re-read on every check (cheap TIniFile read) so a human can toggle
  it without restarting the server.

  HONESTY ABOUT THIS BOUNDARY (do NOT overstate it). This ini is a world-writable
  file, and the SAME language model that calls db_run_query also drives the
  terminal (a raw shell) and the chat (file Write). A fully-capable, adversarial
  agent can therefore `Set-Content` this file and self-grant AllowWrite=1. So this
  key prevents ACCIDENTAL writes — it stops a model that was merely told "just run
  it" — but it is NOT a boundary against an adversary. The real boundary against a
  capable agent is the HARNESS's filesystem-write policy: what the agent is allowed
  to write on disk at all. This unit does not, and cannot, close that gap by
  itself.

  OPTIONAL SECOND FACTOR — WriteToken (raises the bar, does not close the gap).
  A security-conscious human may ALSO set, under [Permissions]:

      WriteToken=<a secret string>

  When a WriteToken is configured, every write call must ALSO echo it as the
  `write_token` tool argument (DbHostWriteTokenMatches). The human tells the human
  operator the token out-of-band; the model never sees it unless it READS this
  file — which raises the bar from "flip one flag" to "read the secret out of a
  file it must also be permitted to read." RESIDUAL RISK, stated plainly: a
  same-user agent that can read this ini can read the token too, and one that can
  write this ini can set its own token — so, like AllowWrite, WriteToken narrows
  the ACCIDENTAL path but does not defeat a capable adversary. It is opt-in: when
  no WriteToken is set the guard behaves exactly as before (AllowWrite=1 alone).

  RTL-only. GDbPermissionsPathOverride lets the headless test point at a throwaway
  ini instead of the real %APPDATA% one; it is '' in production.
}

interface

uses
  System.SysUtils,
  System.IOUtils,
  System.IniFiles;

// The ini the human edits. Real path unless the test override is set.
function DbPermissionsPath: string;

// KEY 1: True only when a human enabled writes in that ini. Default False.
function DbHostAllowsWrite: Boolean;

// The optional out-of-band secret from [Permissions] WriteToken. Empty when the
// human did not configure one (the common case).
function DbHostWriteToken: string;

// True when the WriteToken second factor is SATISFIED: either the human set no
// token (nothing extra required) OR the call echoed the exact configured token.
// Opt-in: with no token configured this is always True.
function DbHostWriteTokenMatches(const AProvidedToken: string): Boolean;

var
  // Test-only: redirect the permissions file. Empty in production.
  GDbPermissionsPathOverride: string = '';

const
  DB_PERM_SECTION = 'Permissions';
  DB_PERM_ALLOWWRITE = 'AllowWrite';
  DB_PERM_WRITETOKEN = 'WriteToken';

  // Kebab reason surfaced when writes are disabled by the host.
  DB_REASON_WRITES_DISABLED = 'db-writes-disabled';

  // Kebab reason surfaced when a WriteToken is configured but the call did not
  // echo a matching write_token argument.
  DB_REASON_WRITE_TOKEN = 'db-write-token-required';

implementation

function DbPermissionsPath: string;
var
  LAppData: string;
begin
  if GDbPermissionsPathOverride <> '' then
    Exit(GDbPermissionsPathOverride);
  LAppData := GetEnvironmentVariable('APPDATA');
  if LAppData = '' then
    LAppData := TPath.GetHomePath;
  Result := TPath.Combine(TPath.Combine(LAppData, 'Aefos'), 'aefos-db.ini');
end;

function DbHostAllowsWrite: Boolean;
var
  LPath: string;
  LIni: TIniFile;
begin
  Result := False;
  LPath := DbPermissionsPath;
  // A missing file is the DEFAULT-OFF state, not an error.
  if not TFile.Exists(LPath) then
    Exit;
  LIni := TIniFile.Create(LPath);
  try
    Result := LIni.ReadInteger(DB_PERM_SECTION, DB_PERM_ALLOWWRITE, 0) <> 0;
  finally
    LIni.Free;
  end;
end;

function DbHostWriteToken: string;
var
  LPath: string;
  LIni: TIniFile;
begin
  Result := '';
  LPath := DbPermissionsPath;
  if not TFile.Exists(LPath) then
    Exit;
  LIni := TIniFile.Create(LPath);
  try
    Result := Trim(LIni.ReadString(DB_PERM_SECTION, DB_PERM_WRITETOKEN, ''));
  finally
    LIni.Free;
  end;
end;

function DbHostWriteTokenMatches(const AProvidedToken: string): Boolean;
var
  LConfigured: string;
begin
  LConfigured := DbHostWriteToken;
  // Opt-in: no token configured -> the second factor is not in play.
  if LConfigured = '' then
    Exit(True);
  // Configured -> the call must echo it EXACTLY (case-sensitive; it is a secret,
  // not an identifier).
  Result := AProvidedToken = LConfigured;
end;

end.
