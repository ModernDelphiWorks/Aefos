<#
.SYNOPSIS
  Builds and runs the Desktop MCP DESTRUCTIVE-pack probe
  (tests\desktop-probe\Aefos.Desktop.DestructiveProbe.dpr) — PROVING PHASE 6's
  close/kill mechanism + the guard leg of the KEY-4 confirmation gate.

.DESCRIPTION
  The probe spawns its OWN sacrificial processes (a --sacrifice copy of itself)
  and drives ONLY those, by the pid/hwnd it got from CreateProcess. It asserts a
  destructive action is refused (desktop-requires-confirmation) until confirmed,
  that DesktopKillProcess with the correct pid terminates the sacrifice (and with
  a wrong/stale pid does NOT — TOCTOU/H4), and that DesktopCloseWindow closes a
  window so its process exits. SAFE: it never touches any operator window, and it
  terminates every sacrifice before exiting.

  The FULL tool-layer path (trusted consent window -> physical human -> kill) is
  covered COMPOSED with the pure DesktopConfirmKeyDecision truth table
  (tests\pure) — the consent window itself needs a real human and cannot run
  unattended.

.EXAMPLE
  pwsh -NoProfile -File scripts/run-desktop-destructive-probe.ps1
#>
[CmdletBinding()]
param(
  [string] $Version  # '37.0' | '23.0'; auto-detected when omitted
)

$ErrorActionPreference = 'Stop'
$repo    = Split-Path -Parent $PSScriptRoot
$dpr     = Join-Path $repo 'tests\desktop-probe\Aefos.Desktop.DestructiveProbe.dpr'
$unitDir = Join-Path $repo 'mcps\desktop'
$out     = Join-Path $repo 'tests\desktop-probe\bin\destructive'
$dcu     = Join-Path $repo 'tests\desktop-probe\.build\destructive'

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
Write-Host "== compiling destructive probe (rsvars: $rsvars) ==" -ForegroundColor Cyan
$compile = cmd /c $cmd 2>&1
if ($LASTEXITCODE -ne 0) { $compile | Select-Object -Last 20; throw "Compilation FAILED (dcc32 exit $LASTEXITCODE)." }

$exe = Join-Path $out 'Aefos.Desktop.DestructiveProbe.exe'
if (-not (Test-Path $exe)) { throw "EXE not produced: $exe" }
Write-Host "== running ==" -ForegroundColor Cyan
& $exe
$code = $LASTEXITCODE
if ($code -eq 0) {
  Write-Host "DESTRUCTIVE PROBE: ALL PASSED" -ForegroundColor Green
} else {
  Write-Host "DESTRUCTIVE PROBE: FAILED (exit $code)" -ForegroundColor Red
}
exit $code
