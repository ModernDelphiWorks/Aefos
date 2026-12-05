<#
.SYNOPSIS
  Local, isolated E2E proof that `aefos install desktop` works end-to-end -
  before any remote publication.

.DESCRIPTION
  1. Builds aefos.exe + AefosDesktopMcp.exe (unless already present).
  2. Packs the desktop bundle into a temp dist tree, serves it over
     python http.server, and points AEFOS_ADDONS_REGISTRY at it.
  3. Runs the REAL aefos.exe with an ISOLATED %USERPROFILE% (temp dir), so the
     install cannot touch the developer's real ~/.aefos.
  4. Asserts: exe copied (non-zero) + mcp.json fragment + mcp-servers.json
     aggregate + installed.json ledger.
  5. Smoke-tests the INSTALLED exe over stdio (initialize + tools/list).

  Nothing is published; everything runs on 127.0.0.1 under temp dirs.
#>
[CmdletBinding()]
param(
  [int] $Port = 8791,
  [switch] $KeepTemp
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot

function Section($t) { Write-Host "`n=== $t ===" -ForegroundColor Cyan }
function Ok($t)      { Write-Host "  [PASS] $t" -ForegroundColor Green }
function Fail($t)    { Write-Host "  [FAIL] $t" -ForegroundColor Red; $script:failed = $true }

$script:failed = $false

# --- 1. build binaries ------------------------------------------------------
Section '1. Build aefos.exe + AefosDesktopMcp.exe'
$aefos = Join-Path $repo 'cli\bin\aefos.exe'
$mcpExe = Join-Path $repo 'mcps\desktop\bin\AefosDesktopMcp.exe'
if (-not (Test-Path $aefos))  { pwsh -NoProfile -File (Join-Path $repo 'scripts\build-aefos-cli.ps1') }
if (-not (Test-Path $mcpExe)) { pwsh -NoProfile -File (Join-Path $repo 'scripts\build-desktop-mcp.ps1') }
if (-not (Test-Path $aefos))  { throw "aefos.exe missing" }
if (-not (Test-Path $mcpExe)) { throw "AefosDesktopMcp.exe missing" }
Ok "aefos.exe + AefosDesktopMcp.exe present"

# --- 2. pack + serve --------------------------------------------------------
Section '2. Pack bundle + serve registry locally'
$work = Join-Path ([System.IO.Path]::GetTempPath()) ("aefos-desktop-e2e-" + [guid]::NewGuid().ToString('N'))
$dist = Join-Path $work 'dist'
$isoHome = Join-Path $work 'home'          # isolated %USERPROFILE%
New-Item -ItemType Directory -Force -Path $dist, $isoHome | Out-Null

$baseUrl = "http://127.0.0.1:$Port"
$sha = & (Join-Path $repo 'mcps\desktop\addon\pack-desktop-addon.ps1') -DistDir $dist -BaseUrl $baseUrl | Select-Object -Last 1
Write-Host "  zip sha256: $sha"

$py = (Get-Command python -ErrorAction SilentlyContinue).Source
if (-not $py) { throw "python not found (needed for http.server)" }
$server = Start-Process -FilePath $py `
  -ArgumentList @('-m','http.server', "$Port", '--bind', '127.0.0.1') `
  -WorkingDirectory $dist -PassThru -WindowStyle Hidden

try {
  # wait for the server to answer
  $ready = $false
  for ($i = 0; $i -lt 30; $i++) {
    try { Invoke-WebRequest "$baseUrl/registry.json" -UseBasicParsing -TimeoutSec 2 | Out-Null; $ready = $true; break }
    catch { Start-Sleep -Milliseconds 200 }
  }
  if (-not $ready) { throw "local registry server did not come up on $baseUrl" }
  Ok "registry served at $baseUrl/registry.json"

  # --- 3. real install under isolated USERPROFILE ---------------------------
  Section '3. aefos install desktop  (isolated USERPROFILE)'
  $env:USERPROFILE = $isoHome
  $env:AEFOS_ADDONS_REGISTRY = "$baseUrl/registry.json"
  $env:AEFOS_VERSION = '0.30.0'
  Write-Host "  USERPROFILE = $isoHome"
  & $aefos install desktop --yes
  if ($LASTEXITCODE -ne 0) { Fail "aefos install exited $LASTEXITCODE" } else { Ok "aefos install exit 0" }

  # --- 4. assert the install laid everything down ---------------------------
  Section '4. Assert install artifacts'
  $aefosRoot = Join-Path $isoHome '.aefos'
  $exeInstalled = Join-Path $aefosRoot 'addons\desktop\tools\AefosDesktopMcp.exe'
  $mcpFrag = Join-Path $aefosRoot 'addons\desktop\mcp.json'
  $aggregate = Join-Path $aefosRoot 'addons\mcp-servers.json'
  $ledger = Join-Path $aefosRoot 'addons\installed.json'

  if (Test-Path $exeInstalled) {
    $sz = (Get-Item $exeInstalled).Length
    if ($sz -gt 0) { Ok "exe copied: $exeInstalled ($sz bytes)" } else { Fail "installed exe is 0 bytes (NO-OP!)" }
  } else { Fail "installed exe MISSING: $exeInstalled (install was a NO-OP)" }

  if (Test-Path $mcpFrag) {
    $frag = Get-Content $mcpFrag -Raw
    if ($frag -match 'aefos-desktop') { Ok "mcp.json fragment has aefos-desktop" } else { Fail "mcp.json missing aefos-desktop key" }
    Write-Host "    mcp.json: $($frag.Trim())"
  } else { Fail "mcp.json fragment MISSING: $mcpFrag" }

  if (Test-Path $aggregate) {
    $agg = Get-Content $aggregate -Raw
    if (($agg -match 'mcpServers') -and ($agg -match 'aefos-desktop')) {
      Ok "aggregate mcp-servers.json contains aefos-desktop"
    } else { Fail "aggregate missing mcpServers/aefos-desktop" }
    # THE FIX PROOF: the aggregate command must be an ABSOLUTE, already-resolved
    # path - never an unexpanded %VAR% or ${TOKEN} a raw (shell-less) MCP client
    # cannot expand.
    $aggCmd = ((Get-Content $aggregate -Raw | ConvertFrom-Json).mcpServers.'aefos-desktop'.command)
    Write-Host "    aggregate command: $aggCmd"
    if ($aggCmd -match '%[A-Za-z_]+%') { Fail "aggregate command still has a %VAR%: $aggCmd" }
    elseif ($aggCmd -match '\$\{') { Fail "aggregate command still has a `${TOKEN}: $aggCmd" }
    elseif ($aggCmd -match '^[A-Za-z]:\\') {
      Ok "aggregate command is an absolute path (no %VAR% / no `${TOKEN})"
    } else { Fail "aggregate command is not an absolute path: $aggCmd" }
    if ($aggCmd -and (Test-Path $aggCmd)) { Ok "aggregate command points at a real file on disk" }
    else { Fail "aggregate command does not resolve to a file: $aggCmd" }
    Write-Host "    mcp-servers.json:"; ($agg -split "`n") | ForEach-Object { Write-Host "      $_" }
  } else { Fail "aggregate MISSING: $aggregate" }

  if (Test-Path $ledger) {
    $led = Get-Content $ledger -Raw
    if ($led -match '"desktop"') { Ok "installed.json ledger records desktop" } else { Fail "ledger missing desktop" }
    Write-Host "    installed.json:"; ($led -split "`n") | ForEach-Object { Write-Host "      $_" }
  } else { Fail "ledger MISSING: $ledger" }

  # --- 4b. sha-aware update on an unchanged addon is a no-op -----------------
  # The registry still serves the SAME zip (same sha), so DecideUpdate must
  # report "already current" and must NOT re-download / re-install.
  Section '4b. aefos update desktop  (unchanged => already current, no re-download)'
  $updOut = (& $aefos update desktop 2>&1 | Out-String)
  Write-Host ($updOut.TrimEnd())
  if ($updOut -match 'already current') { Ok "update reports 'already current' (sha-aware)" }
  else { Fail "update did not report 'already current'" }
  if ($updOut -match 'Downloading') { Fail "update re-downloaded an UNCHANGED addon (should be a no-op)" }
  else { Ok "update did NOT re-download (no 'Downloading' line)" }

  # --check dry-run: reports state, installs nothing.
  $chkOut = (& $aefos update --check 2>&1 | Out-String)
  Write-Host ($chkOut.TrimEnd())
  if ($chkOut -match 'desktop:\s*current') { Ok "--check reports 'desktop: current'" }
  else { Fail "--check did not report 'desktop: current'" }

  # --- 5. smoke the INSTALLED exe over stdio --------------------------------
  Section '5. Smoke the INSTALLED exe over stdio (initialize + tools/list)'
  if (Test-Path $exeInstalled) {
    $smokePy = Join-Path $work 'smoke.py'
@'
import json, subprocess, sys
exe = sys.argv[1]
p = subprocess.Popen([exe], stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0)
def call(obj):
    p.stdin.write((json.dumps(obj) + "\n").encode("utf-8")); p.stdin.flush()
    line = p.stdout.readline()
    return json.loads(line.decode("utf-8"))
init = call({"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"smoke","version":"0"}}})
p.stdin.write(b'{"jsonrpc":"2.0","method":"notifications/initialized"}\n'); p.stdin.flush()
tools = call({"jsonrpc":"2.0","id":2,"method":"tools/list"})
callres = call({"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"desktop_ping","arguments":{}}})
print("INIT:", json.dumps(init))
names = [t["name"] for t in tools["result"]["tools"]]
print("TOOLS:", json.dumps(names))
pingtext = callres["result"]["content"][0]["text"]
print("PING:", json.dumps(pingtext))
ok = ("desktop_ping" in names) and ("desktop_list_windows" in names) and ('"ok":true' in pingtext.replace(" ", ""))
try:
    p.stdin.close()
except Exception:
    pass
p.wait(timeout=5)
sys.exit(0 if ok else 3)
'@ | Set-Content -Path $smokePy -Encoding utf8
    & $py $smokePy $exeInstalled
    if ($LASTEXITCODE -eq 0) { Ok "installed exe answered initialize + tools/list + tools/call" }
    else { Fail "installed exe smoke failed (exit $LASTEXITCODE)" }
  } else { Fail "cannot smoke: installed exe missing" }

  # --- 6. spawn the server RAW from the AGGREGATE command -------------------
  # The real proof of the fix: take command+args from mcp-servers.json (what the
  # plugin/MCP client hands to the OS) and launch it as a RAW process - list argv,
  # shell=False, and with %VAR% STRIPPED from the child env so an unexpanded token
  # could never accidentally resolve. If the command is a real absolute path, the
  # server boots and answers initialize + tools/list with all four tools.
  Section '6. Spawn server RAW from the AGGREGATE command (no shell, no env expansion)'
  if (Test-Path $aggregate) {
    $rawPy = Join-Path $work 'raw_from_aggregate.py'
@'
import json, subprocess, sys, os
agg = sys.argv[1]
with open(agg, "r", encoding="utf-8") as f:
    doc = json.load(f)
srv = doc["mcpServers"]["aefos-desktop"]
cmd = srv["command"]
args = srv.get("args", []) or []
# Prove NO env expansion helps: run with a clean env that lacks USERPROFILE, so a
# leftover %USERPROFILE% could not possibly resolve. shell=False, argv as a list.
child_env = {k: v for k, v in os.environ.items() if k.upper() not in ("USERPROFILE",)}
argv = [cmd] + list(args)
print("RAW ARGV:", json.dumps(argv))
try:
    p = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                         bufsize=0, shell=False, env=child_env)
except Exception as e:
    print("SPAWN FAILED:", repr(e)); sys.exit(4)
def call(obj):
    p.stdin.write((json.dumps(obj) + "\n").encode("utf-8")); p.stdin.flush()
    return json.loads(p.stdout.readline().decode("utf-8"))
init = call({"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"raw","version":"0"}}})
p.stdin.write(b'{"jsonrpc":"2.0","method":"notifications/initialized"}\n'); p.stdin.flush()
tools = call({"jsonrpc":"2.0","id":2,"method":"tools/list"})
print("INIT:", json.dumps(init.get("result", init)))
names = sorted(t["name"] for t in tools["result"]["tools"])
print("TOOLS:", json.dumps(names))
try:
    p.stdin.close()
except Exception:
    pass
p.wait(timeout=5)
want = ["desktop_element_find","desktop_invoke","desktop_list_windows","desktop_ping","desktop_process_kill","desktop_type_text","desktop_window_capture","desktop_window_close","desktop_window_focus","desktop_window_move","desktop_window_tree"]
sys.exit(0 if names == want else 5)
'@ | Set-Content -Path $rawPy -Encoding utf8
    & $py $rawPy $aggregate
    if ($LASTEXITCODE -eq 0) { Ok "RAW spawn from aggregate answered initialize + tools/list = the 11 desktop tools" }
    else { Fail "RAW spawn from aggregate FAILED (exit $LASTEXITCODE) - the command is not launchable as-is" }
  } else { Fail "cannot raw-spawn: aggregate missing" }

}
finally {
  if ($server -and -not $server.HasExited) { Stop-Process -Id $server.Id -Force -ErrorAction SilentlyContinue }
  if ($KeepTemp) { Write-Host "`n(kept temp: $work)" -ForegroundColor Yellow }
  else { Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
}

Section 'RESULT'
if ($script:failed) { Write-Host 'E2E FAILED' -ForegroundColor Red; exit 1 }
else { Write-Host 'E2E PASSED' -ForegroundColor Green; exit 0 }
