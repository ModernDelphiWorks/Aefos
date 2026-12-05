<#
.SYNOPSIS
  Builds + runs the headless license-core proof (Aefos.License.Client) under
  FPC 3.2.2, in a throwaway %APPDATA% so the developer's real license.dat is
  never read or written.

.DESCRIPTION
  Compiles tests\lazarus-chat\licenseprobe.lpr against the license core
  (source\license) and the Compat shims (source\compat), redirects %APPDATA% to
  a temp folder, and runs the exe. Exit 0 = all assertions green. Offline only
  (no network calls in the exercised code path).

.EXAMPLE
  pwsh -NoProfile -File tests\lazarus-chat\run-license-proof.ps1
#>
[CmdletBinding()]
param(
  [string] $Fpc = 'C:\lazarus\fpc\3.2.2\bin\i386-win32\fpc.exe'
)

$ErrorActionPreference = 'Stop'
$repo    = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$license = Join-Path $repo 'source\license'
$compat  = Join-Path $repo 'source\compat'
$prog    = Join-Path $repo 'tests\lazarus-chat\licenseprobe.lpr'
$out     = Join-Path $repo 'tests\lazarus-chat\.build-license'

if (-not (Test-Path $Fpc))  { throw "FPC compiler not found: $Fpc" }
if (-not (Test-Path $prog)) { throw "proof program not found: $prog" }
New-Item -ItemType Directory -Force -Path $out | Out-Null
Get-ChildItem $out -File -ErrorAction SilentlyContinue | Remove-Item -Force

Write-Host '== FPC build ==' -ForegroundColor Cyan
$build = & $Fpc -Mdelphi -FU"$out" -FE"$out" -Fu"$license" -Fu"$compat" $prog 2>&1
if ($LASTEXITCODE -ne 0) {
  $build | Where-Object { $_ -match ':\s*(Error|Fatal)' } | Select-Object -First 12
  throw "proof build FAILED (fpc exit $LASTEXITCODE)."
}
$exe = Join-Path $out 'licenseprobe.exe'
if (-not (Test-Path $exe)) { throw "EXE not produced: $exe" }

# Throwaway %APPDATA% so the real %APPDATA%\Aefos\license.dat is untouched.
$sandbox = Join-Path ([System.IO.Path]::GetTempPath()) ("aefos-licenseproof-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $sandbox | Out-Null
$savedAppData = $env:APPDATA
try {
  $env:APPDATA = $sandbox
  Write-Host "== running (sandbox: $sandbox) ==" -ForegroundColor Cyan
  & $exe
  $code = $LASTEXITCODE
}
finally {
  $env:APPDATA = $savedAppData
  Remove-Item -Recurse -Force $sandbox -ErrorAction SilentlyContinue
}

if ($code -eq 0) {
  Write-Host 'LICENSE CORE PROOF: PASSED' -ForegroundColor Green
} else {
  Write-Host "LICENSE CORE PROOF: FAILED (exit $code)" -ForegroundColor Red
}
exit $code
