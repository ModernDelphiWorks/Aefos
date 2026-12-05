<#
.SYNOPSIS
  Builds + runs the headless addon-MCP-merge proof (Aefos.Lazarus.McpAddonMerge)
  under FPC 3.2.2, in a throwaway %APPDATA% / %USERPROFILE% so the developer's
  real Aefos config is never touched.

.DESCRIPTION
  Compiles tests\lazarus-mcp\addonmergeproof.lpr against the shared pure units
  (source\mcp\Core), the Compat shims (source\compat) and the Lazarus IDE unit
  dir (source\lazarus\ide), redirects the shared roots to a temp folder via the
  environment, and runs the exe. Exit 0 = all assertions green.

.EXAMPLE
  pwsh -NoProfile -File tests\lazarus-mcp\run-addonmerge-proof.ps1
#>
[CmdletBinding()]
param(
  [string] $Fpc = 'C:\lazarus\fpc\3.2.2\bin\i386-win32\fpc.exe'
)

$ErrorActionPreference = 'Stop'
$repo   = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$core   = Join-Path $repo 'source\mcp\Core'
$compat = Join-Path $repo 'source\compat'
$lazide = Join-Path $repo 'source\lazarus\ide'
$prog   = Join-Path $repo 'tests\lazarus-mcp\addonmergeproof.lpr'
$out    = Join-Path $repo 'tests\lazarus-mcp\.build'

if (-not (Test-Path $Fpc))  { throw "FPC compiler not found: $Fpc" }
if (-not (Test-Path $prog)) { throw "proof program not found: $prog" }
New-Item -ItemType Directory -Force -Path $out | Out-Null
Get-ChildItem $out -File -ErrorAction SilentlyContinue | Remove-Item -Force

Write-Host '== FPC build ==' -ForegroundColor Cyan
$build = & $Fpc -FU"$out" -FE"$out" -Fu"$core" -Fu"$compat" -Fu"$lazide" $prog 2>&1
if ($LASTEXITCODE -ne 0) {
  $build | Where-Object { $_ -match ':\s*(Error|Fatal)' } | Select-Object -First 12
  throw "proof build FAILED (fpc exit $LASTEXITCODE)."
}
$exe = Join-Path $out 'addonmergeproof.exe'
if (-not (Test-Path $exe)) { throw "EXE not produced: $exe" }

# Throwaway shared roots so the real %APPDATA%\Aefos is untouched.
$sandbox = Join-Path ([System.IO.Path]::GetTempPath()) ("aefos-mergeproof-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $sandbox | Out-Null
$savedAppData = $env:APPDATA
$savedProfile = $env:USERPROFILE
try {
  $env:APPDATA     = $sandbox
  $env:USERPROFILE = $sandbox
  Write-Host "== running (sandbox: $sandbox) ==" -ForegroundColor Cyan
  & $exe
  $code = $LASTEXITCODE
}
finally {
  $env:APPDATA     = $savedAppData
  $env:USERPROFILE = $savedProfile
  Remove-Item -Recurse -Force $sandbox -ErrorAction SilentlyContinue
}

if ($code -eq 0) {
  Write-Host 'ADDON-MERGE PROOF: PASSED' -ForegroundColor Green
} else {
  Write-Host "ADDON-MERGE PROOF: FAILED (exit $code)" -ForegroundColor Red
}
exit $code
