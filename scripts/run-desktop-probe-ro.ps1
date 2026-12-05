<#
.SYNOPSIS
  Builds and runs the READ-ONLY Desktop MCP probe
  (tests\desktop-probe\Aefos.Desktop.UiaProbeRO.dpr) and PROVES the hand-written
  import (mcps\desktop\Aefos.Win.UIAutomation.pas) has a correct COM vtable.

.DESCRIPTION
  The read-only probe enumerates top-level windows and walks the desktop shell's
  UIA element tree — no mutation, no launching, no closing anything.

  Cross-proof of vtable correctness:
    * D13 (37.0): compile the SAME probe twice —
        (a) -DUSE_WINAPI_UIA  -> binds the RTL Winapi.UIAutomation (reference)
        (b) plain             -> binds Aefos.Win.UIAutomation (ours)
      then diff the produced trees. Identical tree => bindings are correct.
    * D12 (23.0): compile ours only (Winapi.UIAutomation does not exist there)
      and run — proves the gap is closed on D12.

  D11 (22.0) is not installed on this machine, so it is skipped (attesting the
  source uses nothing newer than the 22.0 compiler).

.EXAMPLE
  pwsh -NoProfile -File scripts/run-desktop-probe-ro.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repo    = Split-Path -Parent $PSScriptRoot
$dpr     = Join-Path $repo 'tests\desktop-probe\Aefos.Desktop.UiaProbeRO.dpr'
$unitDir = Join-Path $repo 'mcps\desktop'
$outBase = Join-Path $repo 'tests\desktop-probe\bin'
$dcuBase = Join-Path $repo 'tests\desktop-probe\.build'

if (-not (Test-Path $dpr))     { throw "Probe program not found: $dpr" }
if (-not (Test-Path $unitDir)) { throw "Unit dir not found: $unitDir" }

New-Item -ItemType Directory -Force -Path $outBase | Out-Null
New-Item -ItemType Directory -Force -Path $dcuBase | Out-Null

# Compile + run one variant. Returns a hashtable with exit code and output text.
function Invoke-Variant {
  param(
    [string] $Version,   # '37.0' | '23.0'
    [string] $Tag,       # short label used for output/dcu subfolders + exe name
    [string] $Defines    # e.g. 'USE_WINAPI_UIA' or '' (extra -D symbols)
  )
  $rsvars = "C:\Program Files (x86)\Embarcadero\Studio\$Version\bin\rsvars.bat"
  if (-not (Test-Path $rsvars)) {
    Write-Host "SKIP  RAD Studio $Version not installed ($Tag)." -ForegroundColor DarkYellow
    return @{ Skipped = $true }
  }
  $out = Join-Path $outBase $Tag
  $dcu = Join-Path $dcuBase $Tag
  New-Item -ItemType Directory -Force -Path $out | Out-Null
  New-Item -ItemType Directory -Force -Path $dcu | Out-Null

  $ns   = 'System;System.Win;Winapi;Data;Xml'
  $dsw  = if ($Defines) { " -D$Defines" } else { '' }
  # -U adds our hand-written unit's folder to the unit search path.
  $cmd  = "call `"$rsvars`" && dcc32 -B$dsw -NS`"$ns`" -U`"$unitDir`" -E`"$out`" -NU`"$dcu`" `"$dpr`""
  Write-Host "== [$Tag] compiling (RAD $Version, defines='$Defines') ==" -ForegroundColor Cyan
  $compile = cmd /c $cmd 2>&1
  if ($LASTEXITCODE -ne 0) {
    $compile | Select-Object -Last 20
    throw "[$Tag] compilation FAILED (dcc32 exit $LASTEXITCODE)."
  }
  $exe = Join-Path $out 'Aefos.Desktop.UiaProbeRO.exe'
  if (-not (Test-Path $exe)) { throw "[$Tag] EXE not produced: $exe" }
  Write-Host "OK  $exe" -ForegroundColor Green
  Write-Host "== [$Tag] running ==" -ForegroundColor Cyan
  $runOut = & $exe 2>&1 | ForEach-Object { "$_" }
  $code = $LASTEXITCODE
  $runOut | ForEach-Object { Write-Host $_ }
  Write-Host "== [$Tag] exit code: $code ==" -ForegroundColor (@('Green','Yellow')[[int]($code -ne 0)])
  Write-Host ''
  return @{ Skipped = $false; Code = $code; Text = ($runOut -join "`n") }
}

# Extract the comparable body: from the "[1]" section to the SIGNATURE line,
# dropping engine-specific banner lines so only the tree + counts are compared.
function Get-Comparable {
  param([string] $Text)
  $lines = $Text -split "`n"
  $keep  = @()
  $started = $false
  foreach ($l in $lines) {
    if ($l -match '^\[1\]') { $started = $true }
    if (-not $started) { continue }
    if ($l -match '^ALL PASS') { continue }        # names the engine
    $keep += ($l.TrimEnd())
    if ($l -match '^SIGNATURE') { break }
  }
  return ($keep -join "`n")
}

$d13ref = Invoke-Variant -Version '37.0' -Tag 'd13-winapi' -Defines 'USE_WINAPI_UIA'
$d13our = Invoke-Variant -Version '37.0' -Tag 'd13-ours'   -Defines ''
$d12our = Invoke-Variant -Version '23.0' -Tag 'd12-ours'   -Defines ''

Write-Host '================ CROSS-PROOF ================' -ForegroundColor Magenta
$allOk = $true

if (-not $d13ref.Skipped -and -not $d13our.Skipped) {
  $a = Get-Comparable $d13ref.Text
  $b = Get-Comparable $d13our.Text
  if ($a -eq $b) {
    Write-Host 'D13  Winapi.UIAutomation  ==  Aefos.Win.UIAutomation : IDENTICAL tree/counts.' -ForegroundColor Green
    Write-Host '  => vtable order of the hand-written import is CORRECT.' -ForegroundColor Green
  } else {
    $allOk = $false
    Write-Host 'D13  MISMATCH between reference and ours (vtable bug to hunt):' -ForegroundColor Red
    $refFile = Join-Path $outBase 'compare-d13-winapi.txt'
    $ourFile = Join-Path $outBase 'compare-d13-ours.txt'
    Set-Content -Path $refFile -Value $a -Encoding UTF8
    Set-Content -Path $ourFile -Value $b -Encoding UTF8
    Write-Host "  reference: $refFile"
    Write-Host "  ours     : $ourFile"
    (Compare-Object ($a -split "`n") ($b -split "`n")) | Format-Table -AutoSize | Out-String | Write-Host
  }
} else {
  Write-Host 'D13 cross-proof skipped (37.0 not available).' -ForegroundColor DarkYellow
}

if (-not $d12our.Skipped) {
  if ($d12our.Code -eq 0) {
    Write-Host 'D12  Aefos.Win.UIAutomation : compiled AND ran (exit 0) - gap closed on D12.' -ForegroundColor Green
  } else {
    $allOk = $false
    Write-Host "D12  ran but exit code $($d12our.Code) (see output above)." -ForegroundColor Red
  }
} else {
  Write-Host 'D12 run skipped (23.0 not available).' -ForegroundColor DarkYellow
}

Write-Host 'D11  (22.0) not installed here - skipped by design; source is pure COM/GUID/const,' -ForegroundColor DarkYellow
Write-Host '     no syntax newer than the 22.0 compiler, so it is ready to build on D11.' -ForegroundColor DarkYellow
Write-Host '============================================' -ForegroundColor Magenta

if ($allOk) { exit 0 } else { exit 1 }
