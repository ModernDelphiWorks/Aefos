<#
.SYNOPSIS
    Builds and runs appiconproof.lpr: the LCL really reads the shipped
    aefos-lazarus.ico, and a machine without it degrades cleanly.

.DESCRIPTION
    Two runs against a SCRATCH %APPDATA% (the unit resolves
    %APPDATA%\Aefos\aefos-lazarus.ico, so redirecting APPDATA for the child
    process keeps the real per-user brand folder untouched):

      1. 'icon'   - the shipped .ico staged -> Application.Icon loaded and both
                    HICONs real;
      2. 'noicon' - nothing staged -> clean no-op, no exception, exit 0.

.PARAMETER LazarusDir
    Where the LCL .ppu units live. Default D:\lazarus, then C:\lazarus.

.EXAMPLE
    pwsh -File tests\lazarus-appidentity\run-app-icon-proof.ps1
#>

[CmdletBinding()]
param(
    [string]$LazarusDir
)

$ErrorActionPreference = 'Stop'

$Here     = $PSScriptRoot
$RepoRoot = Split-Path -Parent (Split-Path -Parent $Here)

if ([string]::IsNullOrWhiteSpace($LazarusDir)) {
    foreach ($candidate in @('D:\lazarus', 'C:\lazarus')) {
        if (Test-Path -LiteralPath (Join-Path $candidate 'lcl\units\i386-win32')) { $LazarusDir = $candidate; break }
    }
}
if ([string]::IsNullOrWhiteSpace($LazarusDir)) { throw 'No Lazarus tree with compiled LCL units was found.' }

$Fpc = Join-Path $LazarusDir 'fpc\3.2.2\bin\i386-win32\fpc.exe'
if (-not (Test-Path -LiteralPath $Fpc)) { $Fpc = 'C:\lazarus\fpc\3.2.2\bin\i386-win32\fpc.exe' }
if (-not (Test-Path -LiteralPath $Fpc)) { throw "fpc.exe not found (looked under '$LazarusDir')." }

$Out = Join-Path $Here '.build'
if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Recurse -Force }
New-Item -ItemType Directory -Force -Path $Out | Out-Null

$FpcArgs = @(
    '-Mdelphi', '-dLCL', '-dLCLwin32',
    "-FE$Out", "-FU$Out",
    "-Fu$LazarusDir\lcl\units\i386-win32",
    "-Fu$LazarusDir\lcl\units\i386-win32\win32",
    "-Fu$LazarusDir\components\lazutils\lib\i386-win32",
    "-Fu$RepoRoot\source\lazarus\ide",
    (Join-Path $Here 'appiconproof.lpr')
)
Write-Host '--- COMPILE ---'
& $Fpc @FpcArgs | Select-Object -Last 6
if ($LASTEXITCODE -ne 0) { throw "compile failed ($LASTEXITCODE)" }

$Exe = Join-Path $Out 'appiconproof.exe'
if (-not (Test-Path -LiteralPath $Exe)) { throw "the proof binary was not produced: '$Exe'" }

$Ico = Join-Path $RepoRoot 'installer\lazarus\aefos-lazarus.ico'
if (-not (Test-Path -LiteralPath $Ico)) { throw "the shipped icon is missing: '$Ico'" }

$Scratch = Join-Path $Out 'appdata'
$Failed  = 0

foreach ($mode in @('icon', 'noicon')) {
    if (Test-Path -LiteralPath $Scratch) { Remove-Item -LiteralPath $Scratch -Recurse -Force }
    New-Item -ItemType Directory -Force -Path (Join-Path $Scratch 'Aefos') | Out-Null
    if ($mode -eq 'icon') { Copy-Item -LiteralPath $Ico -Destination (Join-Path $Scratch 'Aefos\aefos-lazarus.ico') -Force }

    Write-Host ''
    Write-Host ("--- RUN ({0}) ---" -f $mode)
    $prevAppData = $env:APPDATA
    try {
        $env:APPDATA = $Scratch
        & $Exe $mode
        $code = $LASTEXITCODE
    } finally {
        $env:APPDATA = $prevAppData
    }
    Write-Host ("exit={0}" -f $code)
    if ($code -ne 0) { $Failed++ }
}

if ($Failed -ne 0) {
    Write-Host ''
    Write-Host ("APP-ICON PROOF FAILED ({0} run(s))" -f $Failed) -ForegroundColor Red
    exit 1
}
Write-Host ''
Write-Host 'APP-ICON PROOF PASSED (2/2 runs)' -ForegroundColor Green
exit 0
