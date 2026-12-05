<#
.SYNOPSIS
  Builds + runs the headless addon-MCP GATEWAY proof (Aefos.MCP.AddonGateway +
  its TMCPServer wiring) under FPC 3.2.2. Spawns a REAL child MCP server
  (fakeaddon.exe) over stdio; a throwaway %USERPROFILE% keeps the developer's
  real Aefos config untouched. Exit 0 = all assertions green + no orphan child.

.EXAMPLE
  pwsh -NoProfile -File tests\lazarus-mcp\run-addongateway-proof.ps1
#>
[CmdletBinding()]
param(
  [string] $Fpc = 'C:\lazarus\fpc\3.2.2\bin\i386-win32\fpc.exe'
)

$ErrorActionPreference = 'Stop'
$repo   = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$core   = Join-Path $repo 'source\mcp\Core'
$compat = Join-Path $repo 'source\compat'
$out    = Join-Path $repo 'tests\lazarus-mcp\.build'

$fakeSrc = Join-Path $repo 'tests\lazarus-mcp\fakeaddon.lpr'
$proofSrc= Join-Path $repo 'tests\lazarus-mcp\addongatewayproof.lpr'

if (-not (Test-Path $Fpc))      { throw "FPC compiler not found: $Fpc" }
if (-not (Test-Path $fakeSrc))  { throw "fake addon not found: $fakeSrc" }
if (-not (Test-Path $proofSrc)) { throw "proof program not found: $proofSrc" }
New-Item -ItemType Directory -Force -Path $out | Out-Null
Get-ChildItem $out -File -ErrorAction SilentlyContinue | Remove-Item -Force

function Build-One($src) {
  $log = & $Fpc -FU"$out" -FE"$out" -Fu"$core" -Fu"$compat" $src 2>&1
  if ($LASTEXITCODE -ne 0) {
    $log | Where-Object { $_ -match ':\s*(Error|Fatal|Warning)' } | Select-Object -First 20
    throw "build FAILED for $src (fpc exit $LASTEXITCODE)."
  }
}

Write-Host '== FPC build: fakeaddon ==' -ForegroundColor Cyan
Build-One $fakeSrc
$fakeExe = Join-Path $out 'fakeaddon.exe'
if (-not (Test-Path $fakeExe)) { throw "fakeaddon.exe not produced." }

Write-Host '== FPC build: addongatewayproof ==' -ForegroundColor Cyan
Build-One $proofSrc
$proofExe = Join-Path $out 'addongatewayproof.exe'
if (-not (Test-Path $proofExe)) { throw "addongatewayproof.exe not produced." }

# Throwaway %USERPROFILE% so the real .aefos\addons aggregate is untouched.
$sandbox = Join-Path ([System.IO.Path]::GetTempPath()) ("aefos-gwproof-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $sandbox | Out-Null
$savedProfile = $env:USERPROFILE
$savedFake    = $env:AEFOS_FAKE_ADDON
try {
  $env:USERPROFILE     = $sandbox
  $env:AEFOS_FAKE_ADDON = $fakeExe
  Write-Host "== running (sandbox userprofile: $sandbox) ==" -ForegroundColor Cyan
  & $proofExe
  $code = $LASTEXITCODE
}
finally {
  $env:USERPROFILE      = $savedProfile
  $env:AEFOS_FAKE_ADDON = $savedFake
  Remove-Item -Recurse -Force $sandbox -ErrorAction SilentlyContinue
}

# Belt: assert no fakeaddon.exe leaked out of the run.
$orphans = Get-Process -Name 'fakeaddon' -ErrorAction SilentlyContinue
if ($orphans) {
  Write-Host "WARNING: orphan fakeaddon.exe process(es) survived!" -ForegroundColor Red
  $orphans | ForEach-Object { try { $_.Kill() } catch {} }
  $code = 1
}

if ($code -eq 0) {
  Write-Host 'ADDON-GATEWAY PROOF: PASSED' -ForegroundColor Green
} else {
  Write-Host "ADDON-GATEWAY PROOF: FAILED (exit $code)" -ForegroundColor Red
}
exit $code
