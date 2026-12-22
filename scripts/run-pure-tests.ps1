<#
.SYNOPSIS
  Compiles and runs the OTA-free pure-logic headless test suite (tests/pure).

.DESCRIPTION
  The suite (Aefos.PureLogic.Tests.dpr) is a plain Win32 console EXE that asserts the
  pure decision/phrasing/diff functions of the MCP Core + the OTA-free policy units —
  no ToolsAPI, no running IDE. So it can run on any dev box / CI that has a RAD Studio
  command line, WITHOUT the Delphi IDE open.

  Picks the first installed RAD Studio (D13/37.0, then D12/23.0), sources its rsvars.bat
  to put dcc32 on PATH, compiles with the Core + OTA source folders on the unit path,
  then runs the EXE. Exit code is the EXE's: 0 = all passed, 1 = a test failed.

.EXAMPLE
  pwsh -NoProfile -File scripts/run-pure-tests.ps1
#>
[CmdletBinding()]
param(
  [string] $Version  # optional: '37.0' or '23.0'; auto-detected when omitted
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$dpr  = Join-Path $repo 'tests\pure\Aefos.PureLogic.Tests.dpr'
$out  = Join-Path $repo 'tests\pure\.build'

if (-not (Test-Path $dpr)) { throw "Test program not found: $dpr" }

# Resolve a RAD Studio rsvars.bat.
$candidates = if ($Version) { @($Version) } else { @('37.0', '23.0') }
$rsvars = $null
foreach ($v in $candidates) {
  $p = "C:\Program Files (x86)\Embarcadero\Studio\$v\bin\rsvars.bat"
  if (Test-Path $p) { $rsvars = $p; break }
}
if (-not $rsvars) { throw "No installed RAD Studio (looked for: $($candidates -join ', '))." }

New-Item -ItemType Directory -Force -Path $out | Out-Null

$u  = "$repo\source\compat;$repo\source\mcp\Core;$repo\source\mcp\Tools;$repo\source\mcp\OTA;$repo\source\providers;$repo\source\chat\Core;$repo\source\chat\UI;$repo\source\terminal\Core;$repo\cli;$repo\mcps\desktop"
$ns = 'System;System.Win;Winapi;Vcl;Data;Xml;Soap;Web;Datasnap;Vcl.Imaging'
$cmd = "call `"$rsvars`" && dcc32 -B -U`"$u`" -NS`"$ns`" -E`"$out`" -NU`"$out`" `"$dpr`""

Write-Host "== compiling pure-logic tests (rsvars: $rsvars) ==" -ForegroundColor Cyan
$compile = cmd /c $cmd 2>&1
$compile | Select-Object -Last 6
if ($LASTEXITCODE -ne 0) { $compile; throw "Compilation FAILED (dcc32 exit $LASTEXITCODE)." }

$exe = Join-Path $out 'Aefos.PureLogic.Tests.exe'
if (-not (Test-Path $exe)) { throw "EXE not produced: $exe" }

Write-Host "== running ==" -ForegroundColor Cyan
& $exe
$code = $LASTEXITCODE
if ($code -eq 0) {
  Write-Host "PURE-LOGIC TESTS: ALL PASSED" -ForegroundColor Green
} else {
  Write-Host "PURE-LOGIC TESTS: FAILED (exit $code)" -ForegroundColor Red
}
exit $code
