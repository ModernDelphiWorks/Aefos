<#
.SYNOPSIS
  Builds and runs the Desktop MCP CONSENT-window probe
  (tests\desktop-probe\Aefos.Desktop.ConsentProbe.dpr) — PROVING PHASE 6's KEY 4
  (destructive-tier human confirmation) accepts ONLY a real physical human key,
  never agent-synthesised (SendInput / UIA) input.

.DESCRIPTION
  The probe creates its OWN trusted consent window and drives only that: it
  asserts the pure key-decision truth table (physical Y/Enter=>confirm,
  physical N/Esc=>decline, INJECTED=>ignore) and, end-to-end, that a SendInput
  'Y' (which carries LLKHF_INJECTED, proven by the probe's own LL hook) is
  IGNORED so the call times out unconfirmed. SAFE: it never touches any window of
  the operator's.

.EXAMPLE
  pwsh -NoProfile -File scripts/run-desktop-consent-probe.ps1
#>
[CmdletBinding()]
param(
  [string] $Version  # '37.0' | '23.0'; auto-detected when omitted
)

$ErrorActionPreference = 'Stop'
$repo    = Split-Path -Parent $PSScriptRoot
$dpr     = Join-Path $repo 'tests\desktop-probe\Aefos.Desktop.ConsentProbe.dpr'
$unitDir = Join-Path $repo 'mcps\desktop'
$out     = Join-Path $repo 'tests\desktop-probe\bin\consent'
$dcu     = Join-Path $repo 'tests\desktop-probe\.build\consent'

if (-not (Test-Path $dpr)) { throw "Probe not found: $dpr" }

$candidates = if ($Version) { @($Version) } else { @('37.0', '23.0') }
$rsvars = $null
foreach ($v in $candidates) {
  $p = "C:\Program Files (x86)\Embarcadero\Studio\$v\bin\rsvars.bat"
  if (Test-Path $p) { $rsvars = $p; break }
}
if (-not $rsvars) { throw "No installed RAD Studio (looked for: $($candidates -join ', '))." }

New-Item -ItemType Directory -Force -Path $out | Out-Null
New-Item -ItemType Directory -Force -Path $dcu | Out-Null

$ns  = 'System;System.Win;Winapi;Vcl;Data;Xml'
$cmd = "call `"$rsvars`" && dcc32 -B -NS`"$ns`" -U`"$unitDir`" -E`"$out`" -NU`"$dcu`" `"$dpr`""
Write-Host "== compiling consent probe (rsvars: $rsvars) ==" -ForegroundColor Cyan
$compile = cmd /c $cmd 2>&1
if ($LASTEXITCODE -ne 0) { $compile | Select-Object -Last 20; throw "Compilation FAILED (dcc32 exit $LASTEXITCODE)." }

$exe = Join-Path $out 'Aefos.Desktop.ConsentProbe.exe'
if (-not (Test-Path $exe)) { throw "EXE not produced: $exe" }
Write-Host "== running ==" -ForegroundColor Cyan
& $exe
$code = $LASTEXITCODE
if ($code -eq 0) {
  Write-Host "CONSENT PROBE: ALL PASSED" -ForegroundColor Green
} else {
  Write-Host "CONSENT PROBE: FAILED (exit $code)" -ForegroundColor Red
}
exit $code
