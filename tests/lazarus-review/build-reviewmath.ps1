$ErrorActionPreference = 'Stop'
$fpc = 'C:\lazarus\fpc\3.2.2\bin\i386-win32\fpc.exe'
$out = Join-Path $PSScriptRoot '.build'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$fpcArgs = @(
  '-Mdelphi',
  "-FE$out", "-FU$out",
  (Join-Path $PSScriptRoot 'reviewmath_test.lpr')
)
& $fpc @fpcArgs
if ($LASTEXITCODE -ne 0) { throw "compile failed ($LASTEXITCODE)" }
Write-Host '--- RUN ---'
& (Join-Path $out 'reviewmath_test.exe')
Write-Host "exit=$LASTEXITCODE"
