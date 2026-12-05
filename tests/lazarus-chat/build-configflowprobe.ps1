$ErrorActionPreference = 'Stop'
$fpc = 'C:\lazarus\fpc\3.2.2\bin\i386-win32\fpc.exe'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$out  = Join-Path $PSScriptRoot '.build'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$args = @(
  '-Mdelphiunicode',
  "-FE$out", "-FU$out",
  "-Fu$root\source\chat\Core",
  "-Fu$root\source\compat",
  "-Fu$root\source\providers",
  (Join-Path $PSScriptRoot 'configflowprobe.lpr')
)
& $fpc @args
if ($LASTEXITCODE -ne 0) { throw "compile failed ($LASTEXITCODE)" }
Write-Host '--- RUN ---'
& (Join-Path $out 'configflowprobe.exe')
Write-Host "exit=$LASTEXITCODE"
