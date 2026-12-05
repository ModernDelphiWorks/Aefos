<#
.SYNOPSIS
  Compiles and runs the Desktop MCP viability probe
  (tests\desktop-probe\Aefos.Desktop.UiaProbe.dpr).

.DESCRIPTION
  A plain Win32 console EXE that drives a REAL application (Notepad, Calculator)
  through Windows UI Automation (Winapi.UIAutomation, which ships with RAD
  Studio) plus Win32 + PrintWindow. It proves the engine the "Desktop MCP" idea
  rests on, with no IDE and no harness. Exit code 0 = every capability passed.

  Compiled with dcc32 from RAD Studio 37.0 (D13) or 23.0 (D12), whichever is
  installed. No IDE needs to be open. It DOES pop Notepad/Calculator on screen
  briefly and closes them.

.EXAMPLE
  pwsh -NoProfile -File scripts/run-desktop-probe.ps1
#>
[CmdletBinding()]
param(
  [string] $Version   # optional '37.0' or '23.0'; auto-detected when omitted
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$dpr  = Join-Path $repo 'tests\desktop-probe\Aefos.Desktop.UiaProbe.dpr'
$out  = Join-Path $repo 'tests\desktop-probe\bin'
$dcu  = Join-Path $repo 'tests\desktop-probe\.build'

if (-not (Test-Path $dpr)) { throw "Probe program not found: $dpr" }

$candidates = if ($Version) { @($Version) } else { @('37.0', '23.0') }
$rsvars = $null
foreach ($v in $candidates) {
  $p = "C:\Program Files (x86)\Embarcadero\Studio\$v\bin\rsvars.bat"
  if (Test-Path $p) { $rsvars = $p; break }
}
if (-not $rsvars) { throw "No installed RAD Studio (looked for: $($candidates -join ', '))." }

New-Item -ItemType Directory -Force -Path $out | Out-Null
New-Item -ItemType Directory -Force -Path $dcu | Out-Null

# VCL is pulled in only for TBitmap/TPngImage (the PNG capture). UIA lives in
# Winapi.UIAutomation on the default lib path, so no extra -U is needed.
$ns = 'System;System.Win;Winapi;Vcl;Vcl.Imaging;Data;Xml'
$cmd = "call `"$rsvars`" && dcc32 -B -NS`"$ns`" -E`"$out`" -NU`"$dcu`" `"$dpr`""
Write-Host "== compiling desktop probe (rsvars: $rsvars) ==" -ForegroundColor Cyan
$compile = cmd /c $cmd 2>&1
$compile | Select-Object -Last 8
if ($LASTEXITCODE -ne 0) { $compile; throw "Compilation FAILED (dcc32 exit $LASTEXITCODE)." }

$exe = Join-Path $out 'Aefos.Desktop.UiaProbe.exe'
if (-not (Test-Path $exe)) { throw "EXE not produced: $exe" }
Write-Host "OK  $exe" -ForegroundColor Green
Write-Host "== running desktop probe ==" -ForegroundColor Cyan

$runOut = & $exe 2>&1
$runOut | ForEach-Object { Write-Host $_ }
$code = $LASTEXITCODE
$color = if ($code -eq 0) { 'Green' } else { 'Yellow' }
Write-Host "== probe exit code: $code ==" -ForegroundColor $color
exit $code
