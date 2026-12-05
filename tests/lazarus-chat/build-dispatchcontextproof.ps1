$ErrorActionPreference = 'Stop'
# Builds + runs the external-CLI agent-mode dispatch-context proof. Needs the LCL
# (nogui) + the controller's full dependency set, like commandsurface_test.
$fpc  = 'C:\lazarus\fpc\3.2.2\bin\i386-win32\fpc.exe'
$laz  = 'C:\lazarus'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$out  = Join-Path $PSScriptRoot '.build-dctx'
New-Item -ItemType Directory -Force -Path $out | Out-Null

# The controller defaults to the shared SQLite-backed session store
# (Aefos.Lazarus.SessionStore.SQLite -> Aefos.Lazarus.SQLite). SQLite is now loaded
# at RUNTIME from sqlite3.dll (no static link), so we build the DLL and drop it
# beside the produced exe; there are NO -Fo/-Fl flags anymore.
& (Join-Path $root 'scripts\build-sqlite-fpc.ps1')
if ($LASTEXITCODE -ne 0) { throw "build-sqlite-fpc failed ($LASTEXITCODE)" }
$SqliteDll = Join-Path $root 'source\data\ThirdParty\sqlite\bin\sqlite3.dll'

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
  "-FE$out","-FU$out",
  (Join-Path $PSScriptRoot 'dispatchcontextproof.lpr')
)
& $fpc @args
if ($LASTEXITCODE -ne 0) { throw "compile failed ($LASTEXITCODE)" }
Copy-Item -LiteralPath $SqliteDll -Destination $out -Force
Write-Host '--- RUN ---'
& (Join-Path $out 'dispatchcontextproof.exe')
Write-Host "exit=$LASTEXITCODE"
