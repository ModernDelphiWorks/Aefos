<#
.SYNOPSIS
  Builds and runs the Desktop MCP WRITE-pack probe
  (tests\desktop-probe\Aefos.Desktop.ActionsProbe.dpr) — PROVING PHASE 5's write
  tools act ONLY through the guard + the safe element-targeted mechanism.

.DESCRIPTION
  The probe creates its OWN window with a Button + Edit and drives only that:
  it asserts a write is refused without consent/scope, that consent+scope lets
  the SAME call act (button pressed, edit text set — read back), that focus/move
  work, that M6 refuses typing into a shell, and that a dead hwnd is refused
  (TOCTOU/H4). SAFE: it never touches any window of the operator's.

.EXAMPLE
  pwsh -NoProfile -File scripts/run-desktop-actions-probe.ps1
#>
[CmdletBinding()]
param(
  [string] $Version  # '37.0' | '23.0'; auto-detected when omitted
)

$ErrorActionPreference = 'Stop'
$repo    = Split-Path -Parent $PSScriptRoot
$dpr     = Join-Path $repo 'tests\desktop-probe\Aefos.Desktop.ActionsProbe.dpr'
$unitDir = Join-Path $repo 'mcps\desktop'
$out     = Join-Path $repo 'tests\desktop-probe\bin\actions'
$dcu     = Join-Path $repo 'tests\desktop-probe\.build\actions'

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
Write-Host "== compiling actions probe (rsvars: $rsvars) ==" -ForegroundColor Cyan
$compile = cmd /c $cmd 2>&1
if ($LASTEXITCODE -ne 0) { $compile | Select-Object -Last 20; throw "Compilation FAILED (dcc32 exit $LASTEXITCODE)." }

$exe = Join-Path $out 'Aefos.Desktop.ActionsProbe.exe'
if (-not (Test-Path $exe)) { throw "EXE not produced: $exe" }
Write-Host "== running ==" -ForegroundColor Cyan
& $exe
$code = $LASTEXITCODE
if ($code -eq 0) {
  Write-Host "ACTIONS PROBE: ALL PASSED" -ForegroundColor Green
} else {
  Write-Host "ACTIONS PROBE: FAILED (exit $code)" -ForegroundColor Red
}
exit $code
