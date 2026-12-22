<#
  Builds AND stages the Aefos Components Delphi packages (Aefos.Components then
  dclAefosComponents, Win32) for one or more installed RAD Studio versions.

  Requires the plugin packages (specifically Aefos.Compat.dcp) to have been built
  first for the target RAD Studio version via scripts\build-packages.ps1.

  Does NOT register anything in the IDE registry.

  Usage:
    pwsh -File scripts\build-components.ps1                 # all installed versions
    pwsh -File scripts\build-components.ps1 -Version 23.0   # just Delphi 12
#>
[CmdletBinding()]
param(
  [ValidateSet('17.0', '18.0', '19.0', '20.0', '21.0', '22.0', '23.0', '37.0', 'all')]
  [string]$Version = 'all'
)

$ErrorActionPreference = 'Stop'
$root  = Split-Path -Parent $PSScriptRoot
$stage = Join-Path $root 'installer\bpl'

$compPkgDir    = Join-Path $root 'components\package\Delphi'
$compMcpDir    = Join-Path $root 'components\source\mcp'
$compAiDir     = Join-Path $root 'components\source\ai'
$compDesignDir = Join-Path $root 'components\source\design'

$runtimeDpk = Join-Path $compPkgDir 'Aefos.Components.dpk'
$designDpk  = Join-Path $compPkgDir 'dclAefosComponents.dpk'
if (-not (Test-Path $runtimeDpk)) { throw "Runtime package not found: $runtimeDpk" }
if (-not (Test-Path $designDpk))  { throw "Design package not found: $designDpk" }

. (Join-Path $PSScriptRoot 'aefos-ide-versions.ps1')
$Supported = $script:AefosIdeSupported

$declared = @('17.0', '18.0', '19.0', '20.0', '21.0', '22.0', '23.0', '37.0')
$drift = @(Compare-Object -ReferenceObject $declared -DifferenceObject $Supported)
if ($drift.Count -gt 0) {
  throw ("-Version's ValidateSet and aefos-ide-versions.ps1 disagree: {0}. Update the ValidateSet literal." -f
         (($drift | ForEach-Object { "$($_.InputObject) ($($_.SideIndicator))" }) -join ', '))
}

function Get-PublicBplDir([string]$Ver) {
  Join-Path $env:PUBLIC "Documents\Embarcadero\Studio\$Ver\Bpl"
}

function Get-PublicDcpDir([string]$Ver) {
  Join-Path $env:PUBLIC "Documents\Embarcadero\Studio\$Ver\Dcp"
}

if ($Version -eq 'all') {
  $targets = Get-AefosInstalledIdeVersions
  if (-not $targets) { throw "No supported RAD Studio version is installed on this machine." }
  Write-Host ("Installed: " + (($targets | ForEach-Object { "$_ ($(Get-AefosIdeProductName $_))" }) -join ', ')) -ForegroundColor DarkGray
} else {
  $targets = @($Version)
}

$namespaces = 'System;Winapi;System.Win;Vcl;Vcl.Imaging;Data;Data.Win;Datasnap'

function Invoke-DccPackageBuild {
  param(
    [Parameter(Mandatory = $true)][string]$RsVars,
    [Parameter(Mandatory = $true)][string]$DpkPath,
    [Parameter(Mandatory = $true)][string]$ExpectedBplPath,
    [Parameter(Mandatory = $true)][string]$BplOut,
    [Parameter(Mandatory = $true)][string]$DcpOut,
    [Parameter(Mandatory = $true)][string]$DcuOut,
    [Parameter(Mandatory = $true)][string]$SearchPath,
    [Parameter(Mandatory = $true)][string]$IncludePath
  )

  $runStart = Get-Date
  $cmd = "`"$RsVars`" && dcc32 -B -Q -NS$namespaces " +
         "-LE`"$BplOut`" -LN`"$DcpOut`" -N0`"$DcuOut`" -NH`"$DcuOut`" " +
         "-U`"$SearchPath`" -I`"$IncludePath`" -R`"$IncludePath`" `"$DpkPath`""
  cmd /c $cmd
  if ($LASTEXITCODE -ne 0) {
    throw "dcc32 FAILED on $DpkPath (exit $LASTEXITCODE)."
  }
  if (-not (Test-Path $ExpectedBplPath)) {
    throw ("dcc32 exited 0 on $DpkPath, but expected BPL was not found: $ExpectedBplPath. " +
           "Check that Aefos.Components.LibSuffix.inc is included.")
  }
  $written = (Get-Item $ExpectedBplPath).LastWriteTime
  if ($written -lt $runStart) {
    throw ("Expected BPL was not written by this run: $ExpectedBplPath " +
           "(LastWriteTime $written < run start $runStart).")
  }
}

$built = @()
foreach ($v in $targets) {
  $rsvars = Get-AefosRsVarsPath $v
  if (-not (Test-Path $rsvars)) {
    Write-Warning "Delphi $v not installed (no rsvars at $rsvars) -- skipping."
    continue
  }

  $bplOut = Get-PublicBplDir $v
  $dcpOut = Get-PublicDcpDir $v
  $compatDcp = Join-Path $dcpOut 'Aefos.Compat.dcp'
  if (-not (Test-Path $compatDcp)) {
    throw ("Delphi ${v}: Aefos.Compat.dcp not found at $compatDcp. " +
           "Build the plugin packages first: pwsh -File scripts\build-packages.ps1 -Version $v")
  }

  $dcuOut = Join-Path $root "Bin\Components\$v\Win32\Release"
  $dst    = Join-Path $stage $v
  New-Item -ItemType Directory -Force $bplOut | Out-Null
  New-Item -ItemType Directory -Force $dcpOut | Out-Null
  New-Item -ItemType Directory -Force $dcuOut | Out-Null
  New-Item -ItemType Directory -Force $dst    | Out-Null

  $suffix = Get-AefosIdePackageSuffix $v
  $runtimeBpl = Join-Path $bplOut "Aefos.Components$suffix.bpl"
  $designBpl  = Join-Path $bplOut "dclAefosComponents$suffix.bpl"

  $searchPath  = "$dcpOut;$compPkgDir;$compMcpDir;$compAiDir;$compDesignDir"
  $includePath = "$compPkgDir;$compMcpDir;$compAiDir;$compDesignDir"

  Write-Host "=== Building Aefos Components for Delphi $v (Win32) ===" -ForegroundColor Cyan

  Invoke-DccPackageBuild `
    -RsVars $rsvars `
    -DpkPath $runtimeDpk `
    -ExpectedBplPath $runtimeBpl `
    -BplOut $bplOut `
    -DcpOut $dcpOut `
    -DcuOut $dcuOut `
    -SearchPath $searchPath `
    -IncludePath $includePath

  Invoke-DccPackageBuild `
    -RsVars $rsvars `
    -DpkPath $designDpk `
    -ExpectedBplPath $designBpl `
    -BplOut $bplOut `
    -DcpOut $dcpOut `
    -DcuOut $dcuOut `
    -SearchPath $searchPath `
    -IncludePath $includePath

  Copy-Item $runtimeBpl $dst -Force
  Copy-Item $designBpl  $dst -Force

  Write-Host "  OK  Delphi $v/Win32 (Aefos.Components$suffix.bpl, dclAefosComponents$suffix.bpl)" -ForegroundColor Green
  $built += $v
}

if ($built.Count -eq 0) {
  throw "Nothing built (none of $($targets -join ', ') is installed)."
}
Write-Host "Built + staged components: $($built -join ', ')" -ForegroundColor Green
