$ErrorActionPreference = 'Stop'
# Builds + runs the user-command (/command) system proof. Needs the LCL (nogui) +
# the controller's full dependency set (incl. the shared SQLite session store), like
# build-dispatchcontextproof.
$fpc  = 'C:\lazarus\fpc\3.2.2\bin\i386-win32\fpc.exe'
$laz  = 'C:\lazarus'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$out  = Join-Path $PSScriptRoot '.build-cmdsys'
New-Item -ItemType Directory -Force -Path $out | Out-Null

# The controller defaults to the shared SQLite-backed session store, which statically
# links sqlite3_fpc.o -- link SQLite exactly like the dispatch-context proof.
& (Join-Path $root 'scripts\build-sqlite-fpc.ps1')
if ($LASTEXITCODE -ne 0) { throw "build-sqlite-fpc failed ($LASTEXITCODE)" }

function Resolve-MingwRoot {
  $cands = @()
  if ($env:AEFOS_MINGW32_GCC) { $cands += (Split-Path -Parent (Split-Path -Parent $env:AEFOS_MINGW32_GCC)) }
  $cands += @(
    (Join-Path $env:TEMP 'aefos-tools\mingw32'),
    'C:\mingw32', 'C:\WinLibs\mingw32', (Join-Path $env:LOCALAPPDATA 'mingw32')
  )
  foreach ($c in $cands) { if ($c -and (Test-Path (Join-Path $c 'i686-w64-mingw32\lib\libmingwex.a'))) { return $c } }
  throw "No i686 mingw root found (need libmingwex.a). Set AEFOS_MINGW32_GCC or install WinLibs UCRT i686."
}
$mingw = Resolve-MingwRoot
$libDir = Join-Path $mingw 'i686-w64-mingw32\lib'
$gccLibDir = Get-ChildItem -Path (Join-Path $mingw 'i686-w64-mingw32') -Directory |
  Where-Object { Test-Path (Join-Path $_.FullName 'libgcc.a') } |
  Select-Object -First 1 -ExpandProperty FullName
if (-not $gccLibDir) { throw "libgcc.a not found under $mingw" }
$objDir = Join-Path $root 'source\data\ThirdParty\sqlite\obj'

$args = @(
  '-Mdelphiunicode','-Twin32',
  "-Fu$laz\lcl\units\i386-win32\nogui",
  "-Fu$laz\lcl\units\i386-win32",
  "-Fu$laz\components\lazutils\lib\i386-win32",
  "-Fu$laz\packager\units\i386-win32",
  "-Fu$root\source\compat",
  "-Fu$root\source\chat\Core",
  "-Fu$root\source\chat\UI",
  "-Fu$root\source\mcp\Core",
  "-Fu$root\source\providers",
  "-Fu$root\source\webview",
  "-Fu$root\source\lazarus\webview",
  "-Fu$root\source\lazarus\data",
  "-Fu$root\source\lazarus\ide",
  "-Fu$root\cli",
  "-Fo$objDir",
  "-Fl$libDir",
  "-Fl$gccLibDir",
  "-FE$out","-FU$out",
  (Join-Path $PSScriptRoot 'commandsystem_test.lpr')
)
& $fpc @args
if ($LASTEXITCODE -ne 0) { throw "compile failed ($LASTEXITCODE)" }
Write-Host '--- RUN ---'
& (Join-Path $out 'commandsystem_test.exe')
Write-Host "exit=$LASTEXITCODE"
