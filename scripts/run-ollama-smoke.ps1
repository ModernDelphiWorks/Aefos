<#
.SYNOPSIS
  Compiles and runs the LIVE Ollama transport smoke test (tests/ollama).

.DESCRIPTION
  Needs a running Ollama endpoint (default http://localhost:11434; override
  with AEFOS_OLLAMA_URL). Exit codes: 0 = passed OR skipped (endpoint down),
  1 = a reachable endpoint failed the smoke, 2 = crashed. Compiles like the
  pure suite: first installed RAD Studio (D13/37.0 then D12/23.0), dcc32.

.EXAMPLE
  pwsh -NoProfile -File scripts/run-ollama-smoke.ps1
#>
[CmdletBinding()]
param(
  [string] $Version  # optional: '37.0' or '23.0'; auto-detected when omitted
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$dpr  = Join-Path $repo 'tests\ollama\Aefos.Ollama.SmokeTest.dpr'
$out  = Join-Path $repo 'tests\ollama\.build'

if (-not (Test-Path $dpr)) { throw "Smoke program not found: $dpr" }

$candidates = if ($Version) { @($Version) } else { @('37.0', '23.0') }
$rsvars = $null
foreach ($v in $candidates) {
  $p = "C:\Program Files (x86)\Embarcadero\Studio\$v\bin\rsvars.bat"
  if (Test-Path $p) { $rsvars = $p; break }
}
if (-not $rsvars) { throw "No installed RAD Studio (looked for: $($candidates -join ', '))." }

New-Item -ItemType Directory -Force -Path $out | Out-Null

$u  = "$repo\source\providers"
$ns = 'System;System.Win;Winapi'
$cmd = "call `"$rsvars`" && dcc32 -B -U`"$u`" -NS`"$ns`" -E`"$out`" -NU`"$out`" `"$dpr`""

Write-Host "== compiling Ollama smoke (rsvars: $rsvars) ==" -ForegroundColor Cyan
$compile = cmd /c $cmd 2>&1
$compile | Select-Object -Last 6
if ($LASTEXITCODE -ne 0) { $compile; throw "Compilation FAILED (dcc32 exit $LASTEXITCODE)." }

$exe = Join-Path $out 'Aefos.Ollama.SmokeTest.exe'
if (-not (Test-Path $exe)) { throw "EXE not produced: $exe" }

Write-Host "== running ==" -ForegroundColor Cyan
& $exe
exit $LASTEXITCODE
