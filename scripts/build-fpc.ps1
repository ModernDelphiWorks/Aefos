<#
.SYNOPSIS
  Compiles the RTL-only pure MCP core + compat shims under FPC 3.2.2, then builds
  and runs the FPC-side pure-logic seed suite (Aefos -> Lazarus port, Milestone 1).

.DESCRIPTION
  Gates, in order:
    1. FPC compile gate: every in-scope pure-core unit compiles standalone under
       FPC 3.2.2 with the inline {$mode delphiunicode} directive (no -M flag).
    2. FPC test gate: tests\pure\fpc\Aefos.PureLogic.Fpc.Tests.dpr builds and runs
       (SHA-256 KAT + JSON shim round-trip + PasParser smoke + guard decisions).
    3. (-Clis) FPC CLI gate: builds + RUNS both standalone console CLIs against
       the source\compat shims:
         a. cli\aefos.dpr (the addon manager) - `--version` and a no-arg usage
            run both exit 0. The first runnable FPC artifact of the port.
         b. cli\AefosAgent.dpr (the local-model agent shell) against source\
            compat + source\providers - the Phase-D streaming transport + agent
            chain. `--version` and `--help` both exit 0 (a no-op run; a real turn
            needs a model + a running Ollama endpoint).

  Parameterless happy path runs gates 1-2. Add -Clis to also run gate 3.
  Exit code: 0 = all requested gates green, 1 = a failure. Invoke via PowerShell
  (NOT Git-Bash, which mangles FPC's -FU/-FE path args).

.EXAMPLE
  pwsh -NoProfile -File scripts\build-fpc.ps1
.EXAMPLE
  pwsh -NoProfile -File scripts\build-fpc.ps1 -Clis
#>
[CmdletBinding()]
param(
  [string] $Fpc = 'C:\lazarus\fpc\3.2.2\bin\i386-win32\fpc.exe',
  [switch] $Clis
)

$ErrorActionPreference = 'Stop'
$repo   = Split-Path -Parent $PSScriptRoot
$core   = Join-Path $repo 'source\mcp\Core'
$compat = Join-Path $repo 'source\compat'
# The FPC suite also runs the SHARED per-executor models.json store
# (source\chat\Core\Aefos.Executor.Models.pas), which needs TExecutorKind from
# source\providers. Both are on the Lazarus package's unit path too.
$providers = Join-Path $repo 'source\providers'
$chatcore  = Join-Path $repo 'source\chat\Core'
$prog   = Join-Path $repo 'tests\pure\fpc\Aefos.PureLogic.Fpc.Tests.dpr'
$out    = Join-Path $repo 'tests\pure\fpc\.build'

if (-not (Test-Path $Fpc))  { throw "FPC compiler not found: $Fpc" }
if (-not (Test-Path $prog)) { throw "FPC test program not found: $prog" }
New-Item -ItemType Directory -Force -Path $out | Out-Null

# The RTL-only pure core proven to compile standalone under FPC (Phase B).
$units = @(
  'Aefos.MCP.Types',
  'Aefos.MCP.SourceLanguage',
  'Aefos.MCP.Cpp.Lexer',
  'Aefos.MCP.Cpp.Classes',
  'Aefos.MCP.Cpp.Includes',
  'Aefos.MCP.Cpp.Methods',
  'Aefos.MCP.ReviewText',
  'Aefos.MCP.BuildDiagnostics',
  'Aefos.MCP.PasParser',
  'Aefos.MCP.DPRParser',
  'Aefos.MCP.DFMParser',
  'Aefos.MCP.IntentGuard',
  'Aefos.MCP.ReadOnlyTools',
  'Aefos.MCP.FlowGuide',
  'Aefos.MCP.Consent',
  'Aefos.MCP.EditTracker',
  'Aefos.MCP.AuditLog',
  'Aefos.MCP.BuildManager',
  'Aefos.MCP.Server',
  'Aefos.MCP.Transport.Http',
  'Aefos.MCP.Transport.NamedPipe',
  'Aefos.MCP.InspectorBridge',
  'Aefos.MCP.ServerMerge'
)

# The SHARED external-CLI transport, swept for FPC so the Lazarus chat dispatches
# to the user's own AI CLI through the very same units the RAD Studio plugin uses
# (provider drivers -> args, resolver ladder -> binary, CLIDispatcher -> spawn +
# stream). Compiled from their own roots, hence the separate list: a break here
# means the Lazarus chat can no longer reach an external CLI, and lazbuild (which
# writes the developer's real Lazarus config) is a far heavier way to find out.
$chatUnits = @(
  @{ Name = 'Aefos.Provider.Base';                            Dir = $providers },
  @{ Name = 'Aefos.Provider.Claude';                          Dir = $providers },
  @{ Name = 'Aefos.Provider.Codex';                           Dir = $providers },
  @{ Name = 'Aefos.Provider.Copilot';                         Dir = $providers },
  @{ Name = 'Aefos.Provider.Gemini';                          Dir = $providers },
  @{ Name = 'Aefos.Provider.Registry';                        Dir = $providers },
  @{ Name = 'Aefos.OTA.Chat.Core.Dispatcher.Decode';          Dir = $chatcore },
  @{ Name = 'Aefos.OTA.Chat.Core.Dispatcher.ProcessRunner';   Dir = $chatcore },
  @{ Name = 'Aefos.OTA.Chat.Core.CLIDispatcher';              Dir = $chatcore },
  @{ Name = 'Aefos.OTA.Chat.Core.CLIBinaryResolver';          Dir = $chatcore },
  @{ Name = 'Aefos.OTA.Chat.UI.Options.Binding';              Dir = (Join-Path $repo 'source\chat\UI') },
  # Visual Scanner stage 1. Swept here the day it was written rather than when
  # the Lazarus port needs it: the unit CLAIMS to be pure (no ToolsAPI/Vcl/IO),
  # and a claim that nothing compiles is just a comment. One shared state machine
  # is the whole point -- two editions must not drift into two scanners.
  @{ Name = 'Aefos.Chat.Core.VisualSession';                  Dir = $chatcore },
  # Inline completion policy -- same reason: it claims purity, so prove it.
  @{ Name = 'Aefos.Chat.Core.InlineCompletion';               Dir = $chatcore },
  @{ Name = 'Aefos.Chat.Core.FormChanges';                    Dir = $chatcore },
  @{ Name = 'Aefos.Chat.Core.ToolCallLine';                   Dir = $chatcore }
)

Write-Host "== FPC compile gate ($($units.Count + $chatUnits.Count) units) ==" -ForegroundColor Cyan
$failed = @()
foreach ($u in $units) {
  Get-ChildItem $out -File -ErrorAction SilentlyContinue | Remove-Item -Force
  $log = & $Fpc -FU"$out" -Fu"$core" -Fu"$compat" (Join-Path $core "$u.pas") 2>&1
  if ($LASTEXITCODE -eq 0) {
    Write-Host ("  OK    {0}" -f $u) -ForegroundColor Green
  } else {
    Write-Host ("  FAIL  {0}" -f $u) -ForegroundColor Red
    $log | Where-Object { $_ -match ':\s*(Error|Fatal)' } | Select-Object -First 6 | ForEach-Object { Write-Host "        $_" }
    $failed += $u
  }
}
foreach ($u in $chatUnits) {
  Get-ChildItem $out -File -ErrorAction SilentlyContinue | Remove-Item -Force
  $log = & $Fpc -FU"$out" -Fu"$core" -Fu"$compat" -Fu"$providers" -Fu"$chatcore" `
    -Fu"$(Join-Path $repo 'source\chat\UI')" (Join-Path $u.Dir "$($u.Name).pas") 2>&1
  if ($LASTEXITCODE -eq 0) {
    Write-Host ("  OK    {0}" -f $u.Name) -ForegroundColor Green
  } else {
    Write-Host ("  FAIL  {0}" -f $u.Name) -ForegroundColor Red
    $log | Where-Object { $_ -match ':\s*(Error|Fatal)' } | Select-Object -First 6 | ForEach-Object { Write-Host "        $_" }
    $failed += $u.Name
  }
}
if ($failed.Count -gt 0) { throw "FPC compile gate FAILED: $($failed -join ', ')" }

Write-Host "== FPC test gate (build + run) ==" -ForegroundColor Cyan
Get-ChildItem $out -File -ErrorAction SilentlyContinue | Remove-Item -Force
$build = & $Fpc -FU"$out" -FE"$out" -Fu"$core" -Fu"$compat" -Fu"$providers" -Fu"$chatcore" $prog 2>&1
if ($LASTEXITCODE -ne 0) {
  $build | Where-Object { $_ -match ':\s*(Error|Fatal)' } | Select-Object -First 10
  throw "FPC test program build FAILED (fpc exit $LASTEXITCODE)."
}

$exe = Join-Path $out 'Aefos.PureLogic.Fpc.Tests.exe'
if (-not (Test-Path $exe)) { throw "EXE not produced: $exe" }

Write-Host "== running ==" -ForegroundColor Cyan
& $exe
$code = $LASTEXITCODE
if ($code -eq 0) {
  Write-Host "FPC PURE-LOGIC SEED SUITE: ALL PASSED" -ForegroundColor Green
} else {
  Write-Host "FPC PURE-LOGIC SEED SUITE: FAILED (exit $code)" -ForegroundColor Red
  exit $code
}

# ---------------------------------------------------------------------------
# Gate 2b (always): the composer MEMORY STORE round-trip. Builds + runs
# tests\lazarus-chat\memoryprobe.exe, which drives TAefosLazMemoryStore (the
# brain button's backing store) against a temp root: save -> load returns the
# text, a UTF-8 BOM is written byte-compatibly with the RAD Studio twin
# (%APPDATA%\Aefos\memory.md), multibyte UTF-8 survives, load-of-absent is ''.
# Deterministic and offline; the user's real memory file is never touched.
# ---------------------------------------------------------------------------
Write-Host "== FPC composer memory-store probe (build + run) ==" -ForegroundColor Cyan
$memOut     = Join-Path $repo 'tests\lazarus-chat\.build-fpc-mem'
$memWebview = Join-Path $repo 'source\lazarus\webview'
New-Item -ItemType Directory -Force -Path $memOut | Out-Null
Get-ChildItem $memOut -File -ErrorAction SilentlyContinue | Remove-Item -Force

$memLog = & $Fpc -FU"$memOut" -FE"$memOut" -Fu"$memWebview" `
  (Join-Path $repo 'tests\lazarus-chat\memoryprobe.lpr') 2>&1
if ($LASTEXITCODE -ne 0) {
  $memLog | Where-Object { $_ -match ':\s*(Error|Fatal)' } | Select-Object -First 10
  throw "FPC memoryprobe build FAILED (fpc exit $LASTEXITCODE)."
}
$memExe = Join-Path $memOut 'memoryprobe.exe'
if (-not (Test-Path $memExe)) { throw "Probe EXE not produced: $memExe" }
& $memExe
$memCode = $LASTEXITCODE
if ($memCode -ne 0) { throw "COMPOSER MEMORY STORE PROBE FAILED (exit $memCode)." }
Write-Host "FPC COMPOSER MEMORY STORE PROBE: PASSED" -ForegroundColor Green

if (-not $Clis) { exit $code }

# ---------------------------------------------------------------------------
# Gate 3 (-Clis): build + RUN the addon-manager CLI under FPC. The first
# runnable FPC artifact of the Lazarus port.
# ---------------------------------------------------------------------------
Write-Host "== FPC CLI gate (build + run aefos.exe) ==" -ForegroundColor Cyan
$cliOut = Join-Path $repo 'cli\.build-fpc'
$cliDpr = Join-Path $repo 'cli\aefos.dpr'
New-Item -ItemType Directory -Force -Path $cliOut | Out-Null
Get-ChildItem $cliOut -File -ErrorAction SilentlyContinue | Remove-Item -Force

$cliLog = & $Fpc -FU"$cliOut" -FE"$cliOut" -Fu"$repo\cli" -Fu"$compat" $cliDpr 2>&1
if ($LASTEXITCODE -ne 0) {
  $cliLog | Where-Object { $_ -match ':\s*(Error|Fatal)' } | Select-Object -First 10
  throw "FPC CLI build FAILED (aefos.dpr, fpc exit $LASTEXITCODE)."
}
$cliExe = Join-Path $cliOut 'aefos.exe'
if (-not (Test-Path $cliExe)) { throw "CLI EXE not produced: $cliExe" }
Write-Host ("  OK    built {0}" -f $cliExe) -ForegroundColor Green

# Run gate: --version prints + exits 0; a no-arg run prints usage + exits 0.
$verOut = & $cliExe --version
$verCode = $LASTEXITCODE
Write-Host ("  --version -> '{0}' (exit {1})" -f ($verOut -join ' '), $verCode)
if (($verCode -ne 0) -or ($verOut -notmatch '^aefos ')) {
  throw "aefos.exe --version gate FAILED (exit $verCode, output '$verOut')."
}

$usageOut = & $cliExe
$usageCode = $LASTEXITCODE
if (($usageCode -ne 0) -or (($usageOut -join "`n") -notmatch 'Usage:')) {
  throw "aefos.exe no-arg usage gate FAILED (exit $usageCode)."
}
Write-Host ("  no-arg usage -> exit {0}, printed usage banner" -f $usageCode)

Write-Host "FPC CLI GATE: aefos.exe BUILDS AND RUNS" -ForegroundColor Green

# ---------------------------------------------------------------------------
# Gate 3b (-Clis): build + RUN the local-model agent CLI under FPC. Pulls in the
# Phase-D Ollama streaming transport (source\providers) + the agent chain.
# ---------------------------------------------------------------------------
Write-Host "== FPC agent-CLI gate (build + run AefosAgent.exe) ==" -ForegroundColor Cyan
$providers = Join-Path $repo 'source\providers'
$agentOut  = Join-Path $repo 'cli\.build-fpc-agent'
$agentDpr  = Join-Path $repo 'cli\AefosAgent.dpr'
New-Item -ItemType Directory -Force -Path $agentOut | Out-Null
Get-ChildItem $agentOut -File -ErrorAction SilentlyContinue | Remove-Item -Force

$agentLog = & $Fpc -FU"$agentOut" -FE"$agentOut" -Fu"$repo\cli" -Fu"$compat" -Fu"$providers" $agentDpr 2>&1
if ($LASTEXITCODE -ne 0) {
  $agentLog | Where-Object { $_ -match ':\s*(Error|Fatal)' } | Select-Object -First 10
  throw "FPC agent-CLI build FAILED (AefosAgent.dpr, fpc exit $LASTEXITCODE)."
}
$agentExe = Join-Path $agentOut 'AefosAgent.exe'
if (-not (Test-Path $agentExe)) { throw "Agent EXE not produced: $agentExe" }
Write-Host ("  OK    built {0}" -f $agentExe) -ForegroundColor Green

# Run gate: --version and --help are no-op flags that both print + exit 0
# (a real turn needs --model + a live Ollama endpoint, out of scope here).
$aVerOut  = & $agentExe --version
$aVerCode = $LASTEXITCODE
Write-Host ("  --version -> '{0}' (exit {1})" -f ($aVerOut -join ' '), $aVerCode)
if (($aVerCode -ne 0) -or ($aVerOut -notmatch '^AefosAgent ')) {
  throw "AefosAgent.exe --version gate FAILED (exit $aVerCode, output '$aVerOut')."
}
$aHelpOut  = & $agentExe --help
$aHelpCode = $LASTEXITCODE
if (($aHelpCode -ne 0) -or (($aHelpOut -join "`n") -notmatch 'Usage:')) {
  throw "AefosAgent.exe --help gate FAILED (exit $aHelpCode)."
}
Write-Host ("  --help -> exit {0}, printed usage banner" -f $aHelpCode)

Write-Host "FPC CLI GATE: aefos.exe AND AefosAgent.exe BUILD AND RUN" -ForegroundColor Green

# ---------------------------------------------------------------------------
# Gate 4 (-Clis): the external-CLI dispatch RUNTIME PROOF. Builds and runs
# tests\lazarus-chat\cliprobe.exe, which drives the REAL shared chain the
# Lazarus chat dispatches through (config -> provider driver -> resolver ladder
# -> TCLIDispatcher -> a REAL CreateProcessW child -> decode -> of-object sink)
# and asserts the prompt round-trips through the child's stdout. echocli.exe is
# the stand-in executor binary. Deterministic and offline: no network, no real
# AI CLI, and the config is written to a temp root (never %APPDATA%\Aefos).
# ---------------------------------------------------------------------------
Write-Host "== FPC external-CLI dispatch probe (build + run) ==" -ForegroundColor Cyan
$probeOut = Join-Path $repo 'tests\lazarus-chat\.build-fpc'
$chatui   = Join-Path $repo 'source\chat\UI'
New-Item -ItemType Directory -Force -Path $probeOut | Out-Null
Get-ChildItem $probeOut -File -ErrorAction SilentlyContinue | Remove-Item -Force

$echoLog = & $Fpc -FU"$probeOut" -FE"$probeOut" (Join-Path $repo 'tests\lazarus-chat\echocli.lpr') 2>&1
if ($LASTEXITCODE -ne 0) {
  $echoLog | Where-Object { $_ -match ':\s*(Error|Fatal)' } | Select-Object -First 10
  throw "FPC echocli build FAILED (fpc exit $LASTEXITCODE)."
}

$probeLog = & $Fpc -FU"$probeOut" -FE"$probeOut" -Fu"$core" -Fu"$compat" -Fu"$providers" `
  -Fu"$chatcore" -Fu"$chatui" (Join-Path $repo 'tests\lazarus-chat\cliprobe.lpr') 2>&1
if ($LASTEXITCODE -ne 0) {
  $probeLog | Where-Object { $_ -match ':\s*(Error|Fatal)' } | Select-Object -First 10
  throw "FPC cliprobe build FAILED (fpc exit $LASTEXITCODE)."
}
$probeExe = Join-Path $probeOut 'cliprobe.exe'
if (-not (Test-Path $probeExe)) { throw "Probe EXE not produced: $probeExe" }

& $probeExe
$probeCode = $LASTEXITCODE
if ($probeCode -ne 0) {
  throw "EXTERNAL-CLI DISPATCH PROBE FAILED (exit $probeCode)."
}
Write-Host "FPC EXTERNAL-CLI DISPATCH PROBE: PASSED" -ForegroundColor Green
exit 0
