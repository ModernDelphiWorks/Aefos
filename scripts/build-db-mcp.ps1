<#
.SYNOPSIS
  Compiles the Aefos DB MCP server (mcp\db\AefosDbMcp.dpr) into mcp\db\bin\.

.DESCRIPTION
  A plain Win32 console EXE speaking JSON-RPC over stdio. It reuses the same
  TMCPServer core as the in-IDE server, but runs OUT of process: a native DB
  driver must never be able to crash or freeze the customer's RAD Studio.

  No ToolsAPI, no VCL, no designide - so ONE binary serves every IDE version.
  Compiled with whichever RAD Studio command line is installed (D13/37.0
  preferred, then D12/23.0). No IDE needs to be open.

  -Test also builds and RUNS the headless suite (tests\db\Aefos.Db.ToolsTest.dpr),
  which stands up a real SQLite database and drives the real server end to end.

.EXAMPLE
  pwsh -NoProfile -File scripts/build-db-mcp.ps1 -Test
#>
[CmdletBinding()]
param(
  [string] $Version,   # optional: '37.0' or '23.0'; auto-detected when omitted
  [switch] $Test
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$dpr     = Join-Path $repo 'mcps\db\AefosDbMcp.dpr'
# NOT $test: PowerShell is case-insensitive, so it would clobber the -Test switch.
$testDpr = Join-Path $repo 'tests\db\Aefos.Db.ToolsTest.dpr'
$out  = Join-Path $repo 'mcps\db\bin'
$dcu  = Join-Path $repo 'mcps\db\.build'

if (-not (Test-Path $dpr)) { throw "DB MCP program not found: $dpr" }

$candidates = if ($Version) { @($Version) } else { @('37.0', '23.0') }
$rsvars = $null
foreach ($v in $candidates) {
  $p = "C:\Program Files (x86)\Embarcadero\Studio\$v\bin\rsvars.bat"
  if (Test-Path $p) { $rsvars = $p; break }
}
if (-not $rsvars) { throw "No installed RAD Studio (looked for: $($candidates -join ', '))." }

New-Item -ItemType Directory -Force -Path $out | Out-Null
New-Item -ItemType Directory -Force -Path $dcu | Out-Null

# Unit search path: the DB units, MCP server core, and compat units.
$u  = "$repo\mcps\db;$repo\source\mcp\Core;$repo\source\compat"
$ns = 'System;System.Win;Winapi;Data;FireDAC;Xml;Web;Soap'

function Invoke-Dcc32([string] $target, [string] $label) {
  # D12 command-line builds need DCC_ForceExecute; harmless on D13. Not relevant
  # for dcc32 (that is an msbuild flag), so nothing extra is passed here.
  $cmd = "call `"$rsvars`" && dcc32 -B -U`"$u`" -NS`"$ns`" -E`"$out`" -NU`"$dcu`" `"$target`""
  Write-Host "== compiling $label (rsvars: $rsvars) ==" -ForegroundColor Cyan
  $compile = cmd /c $cmd 2>&1
  $compile | Select-Object -Last 6
  if ($LASTEXITCODE -ne 0) { $compile; throw "Compilation FAILED (dcc32 exit $LASTEXITCODE)." }
}

Invoke-Dcc32 $dpr 'Aefos DB MCP server'
$exe = Join-Path $out 'AefosDbMcp.exe'
if (-not (Test-Path $exe)) { throw "EXE not produced: $exe" }
Write-Host "OK  $exe" -ForegroundColor Green

if ($Test) {
  if (-not (Test-Path $testDpr)) { throw "Test program not found: $testDpr" }
  Invoke-Dcc32 $testDpr 'headless DB test suite'
  $texe = Join-Path $out 'Aefos.Db.ToolsTest.exe'
  if (-not (Test-Path $texe)) { throw "Test EXE not produced: $texe" }
  Write-Host "== running headless DB test suite ==" -ForegroundColor Cyan
  $testOut = & $texe 2>&1
  $testOut | ForEach-Object { Write-Host $_ }
  if ($LASTEXITCODE -ne 0) { throw "DB test suite FAILED (exit $LASTEXITCODE)." }
  Write-Host "OK  all DB checks passed" -ForegroundColor Green

  # HIGH-bug proof: the entity generated for a table with reserved-word / spaced /
  # colliding / digit-leading columns must COMPILE. The suite wrote it to disk and
  # printed its path; compile it against the Janus/MetaDbDiff stubs. Without this
  # compile the fix is asserted but not proven.
  $genLine = $testOut | Where-Object { $_ -match 'GENERATED-ENTITY-FILE:' } | Select-Object -First 1
  if (-not $genLine) { throw "the test did not report GENERATED-ENTITY-FILE (tricky-columns test missing?)." }
  $genFile = ($genLine -replace '.*GENERATED-ENTITY-FILE:\s*', '').Trim()
  if (-not (Test-Path $genFile)) { throw "generated entity not found: $genFile" }

  $stubs  = Join-Path $repo 'tests\db\janus-stubs'
  $genDcu = Join-Path $repo 'mcps\db\.build\gen'
  New-Item -ItemType Directory -Force -Path $genDcu | Out-Null
  $genU  = "$stubs"
  $genNs = 'System;System.Win;Winapi;Data'
  $genCmd = "call `"$rsvars`" && dcc32 -U`"$genU`" -NS`"$genNs`" -E`"$genDcu`" -NU`"$genDcu`" `"$genFile`""
  Write-Host "== compiling the GENERATED entity ($([System.IO.Path]::GetFileName($genFile))) ==" -ForegroundColor Cyan
  $genCompile = cmd /c $genCmd 2>&1
  $genCompile | Select-Object -Last 8
  if ($LASTEXITCODE -ne 0) {
    $genCompile
    throw "the GENERATED entity did NOT compile (dcc32 exit $LASTEXITCODE) — the sanitization fix is not proven."
  }
  Write-Host "OK  the generated entity compiles 0-error" -ForegroundColor Green
}
