<#
  Build + run the SQLite session-store proof (sqlitesession_test).

  SQLite is loaded at RUNTIME from sqlite3.dll (built by scripts\build-sqlite-fpc.ps1
  from the vendored amalgamation) -- no static object, no -Fo/-Fl, no mingw import
  libs. The DLL is dropped beside the produced exe so LoadLibrary finds it, mirroring
  how the installer ships it beside lazarus.exe.
#>
$ErrorActionPreference = 'Stop'
$fpc  = 'C:\lazarus\fpc\3.2.2\bin\i386-win32\fpc.exe'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$out  = Join-Path $PSScriptRoot '.build'
New-Item -ItemType Directory -Force -Path $out | Out-Null

# 1) Ensure the SQLite DLL exists (idempotent).
& (Join-Path $root 'scripts\build-sqlite-fpc.ps1')
if ($LASTEXITCODE -ne 0) { throw "build-sqlite-fpc failed ($LASTEXITCODE)" }
$SqliteDll = Join-Path $root 'source\data\ThirdParty\sqlite\bin\sqlite3.dll'

# 2) Compile the proof -- default options only, ZERO link-time C dependency.
$fpcArgs = @(
  '-Mdelphiunicode', '-O2',
  "-FE$out", "-FU$out",
  "-Fu$root\source\lazarus\data",
  "-Fu$root\source\lazarus\webview",
  "-Fu$root\source\compat",
  (Join-Path $PSScriptRoot 'sqlitesession_test.lpr')
)
& $fpc @fpcArgs
if ($LASTEXITCODE -ne 0) { throw "compile failed ($LASTEXITCODE)" }

# 3) Ship the DLL beside the exe (as the installer does beside lazarus.exe).
Copy-Item -LiteralPath $SqliteDll -Destination $out -Force

Write-Host '--- RUN ---'
& (Join-Path $out 'sqlitesession_test.exe')
$rc = $LASTEXITCODE
Write-Host "exit=$rc"
exit $rc
