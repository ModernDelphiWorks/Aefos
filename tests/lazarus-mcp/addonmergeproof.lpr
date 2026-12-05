program addonmergeproof;

{$mode delphiunicode}{$H+}

{
  Headless runtime proof of Aefos.Lazarus.McpAddonMerge (the FASE 0 addon-MCP
  merge for the Lazarus chat agent). No LCL, no IDE: it exercises the SAME pure
  units the design package links (Aefos.MCP.ServerMerge over the Aefos.Compat.*
  shims) and asserts the on-disk global config the external CLI would be pointed
  at.

  It redirects the shared roots to a temp folder by reading %APPDATA% / %USERPROFILE%
  from the environment (the runner sets both before launching this exe), so it
  NEVER touches the developer's real %APPDATA%\Aefos. It then writes fake user
  extras + a fake addon aggregate through the unit's OWN path helpers, runs
  BuildMergedConfig, and re-parses the written aefos-mcp.json via the JSON shim.

  Proves:
    1. aefos-mcp.json is written UTF-8 WITHOUT a BOM (Delphi-parity).
    2. the built-in 'aefos' server is present, powershell + -File <bridge>
       + -Session <session-from-pipe>.
    3. the addon aggregate's server (aefos-desktop) reaches the config.
    4. the user's server (my-server) reaches the config.
    5. a name collision is won by the USER (shared -> USERWINS, not ADDONLOSES).
    6. ServerNames = the extras' keys (my-server/shared/aefos-desktop) and does
       NOT include the built-in 'aefos' (the driver authorizes that separately).
    7. a MISSING aggregate degrades to user-only (aefos + my-server + shared, no
       aefos-desktop).
    8. NO inputs degrades to just the built-in 'aefos', ServerNames empty.

  Build+run: tests\lazarus-mcp\run-addonmerge-proof.ps1 (exit 0 = all green).
}

uses
  SysUtils,
  Aefos.Compat.IO,
  Aefos.Compat.Json,
  Aefos.Lazarus.McpAddonMerge;

const
  cPipe = '\\.\pipe\aefos-mcp-lazarus';

var
  GFailures: Integer = 0;

procedure Check(const ACond: Boolean; const AWhat: string);
begin
  if ACond then
    WriteLn('  OK    ', AWhat)
  else
  begin
    WriteLn('  FAIL  ', AWhat);
    Inc(GFailures);
  end;
end;

// True when the mcpServers object of the config file at APath declares AName.
function HasServer(const APath, AName: string): Boolean;
var
  LRoot, LServers: TJSONValue;
  LText: string;
begin
  Result := False;
  if not TFile.Exists(APath) then
    Exit;
  LText := TFile.ReadAllText(APath, TEncoding.UTF8);
  LRoot := TJSONObject.ParseJSONValue(LText);
  try
    if not (LRoot is TJSONObject) then
      Exit;
    LServers := TJSONObject(LRoot).GetValue('mcpServers');
    if LServers is TJSONObject then
      Result := TJSONObject(LServers).GetValue(AName) <> nil;
  finally
    LRoot.Free;
  end;
end;

// The 'command' string of the named server in the config, or '' when absent.
function ServerCommand(const APath, AName: string): string;
var
  LRoot, LServers, LSrv, LCmd: TJSONValue;
  LText: string;
begin
  Result := '';
  if not TFile.Exists(APath) then
    Exit;
  LText := TFile.ReadAllText(APath, TEncoding.UTF8);
  LRoot := TJSONObject.ParseJSONValue(LText);
  try
    if not (LRoot is TJSONObject) then
      Exit;
    LServers := TJSONObject(LRoot).GetValue('mcpServers');
    if not (LServers is TJSONObject) then
      Exit;
    LSrv := TJSONObject(LServers).GetValue(AName);
    if not (LSrv is TJSONObject) then
      Exit;
    LCmd := TJSONObject(LSrv).GetValue('command');
    if LCmd <> nil then
      Result := LCmd.Value;
  finally
    LRoot.Free;
  end;
end;

// True when the named server's args array contains AArg (verbatim).
function ServerArgsContain(const APath, AName, AArg: string): Boolean;
var
  LRoot, LServers, LSrv, LArgs: TJSONValue;
  LItem: TJSONValue;
  LText: string;
begin
  Result := False;
  if not TFile.Exists(APath) then
    Exit;
  LText := TFile.ReadAllText(APath, TEncoding.UTF8);
  LRoot := TJSONObject.ParseJSONValue(LText);
  try
    if not (LRoot is TJSONObject) then
      Exit;
    LServers := TJSONObject(LRoot).GetValue('mcpServers');
    if not (LServers is TJSONObject) then
      Exit;
    LSrv := TJSONObject(LServers).GetValue(AName);
    if not (LSrv is TJSONObject) then
      Exit;
    LArgs := TJSONObject(LSrv).GetValue('args');
    if not (LArgs is TJSONArray) then
      Exit;
    for LItem in TJSONArray(LArgs) do
      if LItem.Value = AArg then
        Exit(True);
  finally
    LRoot.Free;
  end;
end;

function FileFirstByte(const APath: string): Byte;
var
  LBytes: TBytes;
begin
  Result := 0;
  LBytes := TFile.ReadAllBytes(APath);
  if Length(LBytes) > 0 then
    Result := LBytes[0];
end;

function NamesContain(const ANames: TArray<string>; const AName: string): Boolean;
var
  LI: Integer;
begin
  Result := False;
  for LI := 0 to High(ANames) do
    if ANames[LI] = AName then
      Exit(True);
end;

procedure WriteFile(const APath, AText: string);
begin
  TDirectory.CreateDirectory(TPath.GetDirectoryName(APath));
  TFile.WriteAllText(APath, AText, TEncoding.UTF8);
end;

var
  LWiring: TAefosLazMcpWiring;
  LCfg: string;
begin
  WriteLn('== Aefos.Lazarus.McpAddonMerge proof ==');
  WriteLn('  appdata     = ', TAefosLazMcpAddonMerge.AppDataDir);
  WriteLn('  userservers = ', TAefosLazMcpAddonMerge.UserServersPath);
  WriteLn('  aggregate   = ', TAefosLazMcpAddonMerge.AddonAggregatePath);
  WriteLn('  globalcfg   = ', TAefosLazMcpAddonMerge.GlobalConfigPath);
  LCfg := TAefosLazMcpAddonMerge.GlobalConfigPath;

  // --- Case A: user extras + addon aggregate, with a colliding server ---------
  WriteFile(TAefosLazMcpAddonMerge.UserServersPath,
    '{"mcpServers":{"my-server":{"command":"useronly"},' +
    '"shared":{"command":"USERWINS"}}}');
  WriteFile(TAefosLazMcpAddonMerge.AddonAggregatePath,
    '{"mcpServers":{"aefos-desktop":{"command":"desktop"},' +
    '"shared":{"command":"ADDONLOSES"}}}');

  LWiring := TAefosLazMcpAddonMerge.BuildMergedConfig(cPipe);

  WriteLn('-- Case A: user + addon (+ collision) --');
  Check(TFile.Exists(LCfg), 'aefos-mcp.json written');
  Check(FileFirstByte(LCfg) <> $EF, 'UTF-8 without BOM');
  Check(LWiring.Session = 'lazarus', 'session derived from pipe = lazarus');
  Check(LWiring.ServerName = 'aefos-lazarus',
    'built-in server KEY is the DISTINCT aefos-lazarus (owner rule 2026-07-18)');
  Check(SameText(TPath.GetDirectoryName(LWiring.BridgePath),
    TAefosLazMcpAddonMerge.AppDataDir), 'bridge under the shared Aefos dir');
  Check(HasServer(LCfg, 'aefos-lazarus'), 'built-in aefos-lazarus server present');
  Check(not HasServer(LCfg, 'aefos'),
    'legacy bare "aefos" key is NOT written (no collision with the Delphi host)');
  Check(ServerCommand(LCfg, 'aefos-lazarus') = 'powershell', 'aefos-lazarus runs powershell');
  Check(ServerArgsContain(LCfg, 'aefos-lazarus', 'lazarus'), 'aefos-lazarus -Session lazarus');
  Check(ServerArgsContain(LCfg, 'aefos-lazarus', LWiring.BridgePath), 'aefos-lazarus -File <bridge>');
  Check(HasServer(LCfg, 'aefos-desktop'), 'addon server aefos-desktop reaches config');
  Check(HasServer(LCfg, 'my-server'), 'user server my-server reaches config');
  Check(ServerCommand(LCfg, 'shared') = 'USERWINS', 'collision: USER wins over addon');
  Check(NamesContain(LWiring.ServerNames, 'my-server'), 'ServerNames has my-server');
  Check(NamesContain(LWiring.ServerNames, 'shared'), 'ServerNames has shared');
  Check(NamesContain(LWiring.ServerNames, 'aefos-desktop'), 'ServerNames has aefos-desktop');
  Check(not NamesContain(LWiring.ServerNames, 'aefos-lazarus'),
    'ServerNames EXCLUDES built-in aefos-lazarus (driver authorizes it)');

  // --- Case B: aggregate MISSING -> user-only, no crash -----------------------
  TFile.Delete(TAefosLazMcpAddonMerge.AddonAggregatePath);
  LWiring := TAefosLazMcpAddonMerge.BuildMergedConfig(cPipe);
  WriteLn('-- Case B: aggregate absent --');
  Check(HasServer(LCfg, 'aefos-lazarus'), 'aefos-lazarus still present');
  Check(HasServer(LCfg, 'my-server'), 'user server still present');
  Check(not HasServer(LCfg, 'aefos-desktop'), 'aefos-desktop gone with the aggregate');
  Check(not NamesContain(LWiring.ServerNames, 'aefos-desktop'),
    'ServerNames dropped aefos-desktop');

  // --- Case C: NO inputs -> just the built-in aefos ---------------------------
  TFile.Delete(TAefosLazMcpAddonMerge.UserServersPath);
  LWiring := TAefosLazMcpAddonMerge.BuildMergedConfig(cPipe);
  WriteLn('-- Case C: no user extras, no aggregate --');
  Check(HasServer(LCfg, 'aefos-lazarus'), 'aefos-lazarus present (always)');
  Check(not HasServer(LCfg, 'my-server'), 'no user server');
  Check(Length(LWiring.ServerNames) = 0, 'ServerNames empty');

  WriteLn;
  if GFailures = 0 then
  begin
    WriteLn('ADDON-MERGE PROOF: ALL PASSED');
    ExitCode := 0;
  end
  else
  begin
    WriteLn('ADDON-MERGE PROOF: ', GFailures, ' FAILURE(S)');
    ExitCode := 1;
  end;
end.
