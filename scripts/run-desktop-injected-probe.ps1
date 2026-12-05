<#
.SYNOPSIS
  Builds and runs the Desktop MCP INJECTED-INPUT probe
  (tests\desktop-probe\Aefos.Desktop.InjectedInputProbe.dpr).

.DESCRIPTION
  Proves the recursion defense of the consent harness: synthetic input (SendInput)
  is distinguishable from real physical input via the WH_KEYBOARD_LL LLKHF_INJECTED
  flag, so the consent window can reject SendInput/UIA and require physical input.

  READ-ONLY with respect to the user's desktop: the probe touches ONLY its own
  throwaway window, presses one harmless VK_F24 key, never reads real keystrokes.

  Compiles with the first installed RAD Studio (D13/37.0, then D12/23.0), using the
  hand-written Aefos.Win.UIAutomation import (single source, D11/D12/D13).

  Exit 0 = injected flag observed (harness design sound).
  Exit 2 = injected flag NOT observed (critical finding).

.EXAMPLE
  pwsh -NoProfile -File scripts/run-desktop-injected-probe.ps1
#>
[CmdletBinding()]
param(
  [string] $Version
)

$ErrorActionPreference = 'Stop'
$repo    = Split-Path -Parent $PSScriptRoot
$dpr     = Join-Path $repo 'tests\desktop-probe\Aefos.Desktop.InjectedInputProbe.dpr'
$unitDir = Join-Path $repo 'mcps\desktop'
$out     = Join-Path $repo 'tests\desktop-probe\bin\injected'
$dcu     = Join-Path $repo 'tests\desktop-probe\.build\injected'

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

$ns  = 'System;System.Win;Winapi;Data;Xml'
$cmd = "call `"$rsvars`" && dcc32 -B -NS`"$ns`" -U`"$unitDir`" -E`"$out`" -NU`"$dcu`" `"$dpr`""
Write-Host "== compiling injected-input probe (rsvars: $rsvars) ==" -ForegroundColor Cyan
$compile = cmd /c $cmd 2>&1
if ($LASTEXITCODE -ne 0) {
  $compile | Select-Object -Last 20
  throw "Compilation FAILED (dcc32 exit $LASTEXITCODE)."
}
$exe = Join-Path $out 'Aefos.Desktop.InjectedInputProbe.exe'
if (-not (Test-Path $exe)) { throw "EXE not produced: $exe" }
Write-Host "OK  $exe" -ForegroundColor Green

Write-Host "== running ==" -ForegroundColor Cyan
& $exe
$code = $LASTEXITCODE
Write-Host "== exit code: $code ==" -ForegroundColor (@('Green','Yellow')[[int]($code -ne 0)])
if ($code -eq 0) {
  Write-Host 'INJECTED-INPUT PROBE: injected flag observed — harness design sound.' -ForegroundColor Green
} elseif ($code -eq 2) {
  Write-Host 'INJECTED-INPUT PROBE: CRITICAL — injected flag NOT observed.' -ForegroundColor Red
} else {
  Write-Host "INJECTED-INPUT PROBE: error (exit $code)." -ForegroundColor Red
}
exit $code
