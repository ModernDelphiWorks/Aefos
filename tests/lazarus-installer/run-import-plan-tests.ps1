<#
.SYNOPSIS
    MILESTONE 2 / SLICE F2 -- headless tests for
    scripts\aefos-laz-import-components.ps1 (the component-import engine).

.DESCRIPTION
    The live proof (tests\lazarus-installer\run-isolated-ide-probe.ps1 -Experiment
    Exp3) costs a 1.5 GB stage and two IDE builds. These tests cost a second and
    cover what a build run cannot isolate:

      * WHICH of the user's packages can come in, and WHY each one cannot;
      * the install list is read the way LAZARUS reads it -- by index, Count first
        -- so a Count of 0 with items on disk imports nothing and SAYS SO;
      * nothing on the user's side is written, not even to add: his tree and his
        config directory are byte-identical after planning and after reporting;
      * the report names every exclusion, gives a recovery step for it, and -- the
        one that decides whether a fallback is honest -- NEVER claims a package is
        in the IDE when the build dropped it;
      * the duplicated resolver AGREES with the installer's original: the
        installer's Test-AefosPackageResolvable is lifted out of
        installer\lazarus\aefos-laz-install.ps1 BY AST and run side by side over a
        fixture matrix. That file cannot be dot-sourced (it is an install script,
        not a library), which is exactly why the logic had to be re-implemented --
        so the copy is policed by test instead of by hope.

    The Lazarus "tree" is a MINIMAL FAKE, like the F1 seeder tests: the engine only
    READS it. Nothing outside the scratch directory is touched.

.EXAMPLE
    pwsh -File tests\lazarus-installer\run-import-plan-tests.ps1
#>

[CmdletBinding()]
param(
    [string]$WorkRoot
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$RepoRoot  = Split-Path -Parent (Split-Path -Parent $ScriptDir)
$Seeder    = Join-Path $RepoRoot 'scripts\aefos-laz-seed-pcp.ps1'
$Engine    = Join-Path $RepoRoot 'scripts\aefos-laz-import-components.ps1'
$Installer = Join-Path $RepoRoot 'installer\lazarus\aefos-laz-install.ps1'
foreach ($f in @($Seeder, $Engine, $Installer)) {
    if (-not (Test-Path -LiteralPath $f)) { throw "Required file not found: '$f'." }
}

$Script:Checks = @()
function Add-Check {
    param([string]$Id, [bool]$Ok, [string]$Detail)
    $Script:Checks += [pscustomobject]@{ Id = $Id; Ok = $Ok; Detail = $Detail }
    if ($Ok) { Write-Host ("  [PASS] {0,-28} {1}" -f $Id, $Detail) -ForegroundColor Green }
    else     { Write-Host ("  [FAIL] {0,-28} {1}" -f $Id, $Detail) -ForegroundColor Red }
}
function Write-Head($m) { Write-Host ''; Write-Host $m -ForegroundColor Cyan }

# Dot-source BEFORE this script assigns any of its own path variables of the same
# name: both engines have a param() block declaring $LazarusDir/$TargetPcp/$UserPcp,
# and dot-sourcing runs that block IN THIS SCOPE.
. $Seeder
. $Engine

if ([string]::IsNullOrWhiteSpace($WorkRoot)) {
    $WorkRoot = Join-Path $env:TEMP ('aefos-import-tests-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
}
if (Test-Path -LiteralPath $WorkRoot) { Remove-Item -LiteralPath $WorkRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $WorkRoot | Out-Null

Write-Host '=================================================================='
Write-Host ' Aefos AI - MILESTONE 2 / F2 - component import: headless tests'
Write-Host '=================================================================='
Write-Host "engine    : $Engine"
Write-Host "work root : $WorkRoot"

# ---------------------------------------------------------------------------
# Fixtures. Names are the ones from the field case (partner, 2026-07-25) plus the
# ones the milestone brief asked for: rxtools, MetaDarkStyle,
# virtualtreeview_package, ConnectComponents.
# ---------------------------------------------------------------------------
$FakeVersion = '4.8'

function New-FakeLazarusTree {
    param([string]$Root, [string[]]$TreePackages = @())
    New-Item -ItemType Directory -Force -Path $Root | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $Root 'ide\packages\ideconfig') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $Root 'fpc\3.2.2\bin\i386-win32') | Out-Null
    foreach ($exe in @('lazbuild.exe', 'lazarus.exe')) {
        Set-Content -LiteralPath (Join-Path $Root $exe) -Value 'not a real exe' -Encoding Ascii
    }
    Set-Content -LiteralPath (Join-Path $Root 'ide\packages\ideconfig\version.inc') -Value ("'" + $FakeVersion + "'") -Encoding Ascii
    foreach ($pkg in $TreePackages) {
        $dir = Join-Path $Root ('components\' + $pkg)
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        # [void]: New-FakeLpk returns the path, and an uncaptured return inside this
        # loop would ride out on the pipeline and make $Tree an ARRAY of paths.
        [void](New-FakeLpk -Path (Join-Path $dir ($pkg + '.lpk')) -Name $pkg)
    }
    return $Root
}

function New-FakeLpk {
    param([string]$Path, [string]$Name)
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path) | Out-Null
    $body = @"
<?xml version="1.0" encoding="UTF-8"?>
<CONFIG>
  <Package Version="5">
    <Name Value="$Name"/>
    <Type Value="RunAndDesignTime"/>
  </Package>
</CONFIG>
"@
    [System.IO.File]::WriteAllText($Path, $body, (New-Object System.Text.UTF8Encoding($false)))
    return $Path
}

# <Item> shape mirrors ide\packages\idepackager\packagelinks.pas: Name + Filename
# children, read BY INDEX with a Count attribute.
function New-FakeUserPcp {
    param(
        [string]$Root,
        [object[]]$Links = @(),      # @{ Name; Filename }
        [string[]]$InstallList = @(),
        [int]$LinkCountOverride = -1,
        [int]$ListCountOverride = -1
    )
    New-Item -ItemType Directory -Force -Path $Root | Out-Null

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<?xml version="1.0" encoding="UTF-8"?>')
    [void]$sb.AppendLine('<CONFIG>')
    $linkCount = if ($LinkCountOverride -ge 0) { $LinkCountOverride } else { @($Links).Count }
    [void]$sb.AppendLine(('  <UserPkgLinks Count="{0}">' -f $linkCount))
    $i = 0
    foreach ($l in @($Links)) {
        $i++
        [void]$sb.AppendLine(('    <Item{0}>' -f $i))
        [void]$sb.AppendLine(('      <Name Value="{0}"/>' -f $l['Name']))
        [void]$sb.AppendLine(('      <Version Major="1"/>'))
        [void]$sb.AppendLine(('      <Filename Value="{0}"/>' -f $l['Filename']))
        [void]$sb.AppendLine(('    </Item{0}>' -f $i))
    }
    [void]$sb.AppendLine('  </UserPkgLinks>')
    [void]$sb.AppendLine('</CONFIG>')
    [System.IO.File]::WriteAllText((Join-Path $Root 'packagefiles.xml'), $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))

    $mb = New-Object System.Text.StringBuilder
    [void]$mb.AppendLine('<?xml version="1.0" encoding="UTF-8"?>')
    [void]$mb.AppendLine('<CONFIG>')
    [void]$mb.AppendLine('  <MiscellaneousOptions>')
    [void]$mb.AppendLine('    <Version Value="3"/>')
    [void]$mb.AppendLine('    <BuildLazarusOptions>')
    $listCount = if ($ListCountOverride -ge 0) { $ListCountOverride } else { @($InstallList).Count }
    [void]$mb.AppendLine(('      <StaticAutoInstallPackages Count="{0}">' -f $listCount))
    $i = 0
    foreach ($p in @($InstallList)) {
        $i++
        [void]$mb.AppendLine(('        <Item{0} Value="{1}"/>' -f $i, $p))
    }
    [void]$mb.AppendLine('      </StaticAutoInstallPackages>')
    [void]$mb.AppendLine('    </BuildLazarusOptions>')
    [void]$mb.AppendLine('  </MiscellaneousOptions>')
    [void]$mb.AppendLine('</CONFIG>')
    [System.IO.File]::WriteAllText((Join-Path $Root 'miscellaneousoptions.xml'), $mb.ToString(), (New-Object System.Text.UTF8Encoding($false)))

    Set-Content -LiteralPath (Join-Path $Root 'editoroptions.xml') -Value '<?xml version="1.0"?><CONFIG><His Value="theme"/></CONFIG>' -Encoding Ascii
    return $Root
}

function Get-DirDigest {
    param([string]$Root)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $lines = @()
    if (Test-Path -LiteralPath $Root) {
        $full = [System.IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
        foreach ($p in ([System.IO.Directory]::EnumerateFiles($Root, '*', [System.IO.SearchOption]::AllDirectories) | Sort-Object)) {
            $stream = [System.IO.File]::OpenRead($p)
            try { $h = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') } finally { $stream.Dispose() }
            $lines += ($p.Substring($full.Length) + '|' + $h)
        }
    }
    return ($lines -join "`n")
}

function Get-SkippedByName {
    param($Plan, [string]$Name)
    foreach ($s in @($Plan.Skipped)) { if ($s.Name -ieq $Name) { return $s } }
    return $null
}
function Test-Imported {
    param($Plan, [string]$Name)
    foreach ($p in @($Plan.Imported)) { if ($p.Name -ieq $Name) { return $true } }
    return $false
}

# ---------------------------------------------------------------------------
# THE MAIN FIXTURE -- one user, the field case
#   rxtools                 live link, OUTSIDE the tree            -> imported
#   virtualtreeview_package no link, ships inside the tree         -> imported
#   MetaDarkStyle           link whose .lpk was deleted            -> left out
#   ConnectComponents       no link at all (the partner's killer)  -> left out
#   zeosdbo                 one DEAD link and one LIVE link        -> imported (live wins)
# ---------------------------------------------------------------------------
Write-Head '-- 1. the plan: who gets in, who does not, and why --'

$Tree = New-FakeLazarusTree -Root (Join-Path $WorkRoot 'lazarus') -TreePackages @('virtualtreeview_package')
$Comp = Join-Path $WorkRoot 'components'
$RxLpk    = New-FakeLpk -Path (Join-Path $Comp 'rx\rxtools.lpk') -Name 'rxtools'
$ZeosLive = New-FakeLpk -Path (Join-Path $Comp 'zeos\zeosdbo.lpk') -Name 'zeosdbo'
$DeadMeta = Join-Path $Comp 'gone\MetaDarkStyle.lpk'
$DeadZeos = Join-Path $Comp 'old-worktree\zeosdbo.lpk'

$UserPcp = New-FakeUserPcp -Root (Join-Path $WorkRoot 'userpcp') -Links @(
    @{ Name = 'rxtools';       Filename = $RxLpk },
    @{ Name = 'MetaDarkStyle'; Filename = $DeadMeta },
    @{ Name = 'zeosdbo';       Filename = $DeadZeos },
    @{ Name = 'zeosdbo';       Filename = $ZeosLive }
) -InstallList @('rxtools', 'virtualtreeview_package', 'MetaDarkStyle', 'ConnectComponents', 'zeosdbo')

$TreeDigest = Get-DirDigest -Root $Tree
$UserDigest = Get-DirDigest -Root $UserPcp

$Plan = New-AefosComponentImportPlan -LazarusDir $Tree -UserPcp $UserPcp `
    -AlwaysInclude @('Aefos.Lazarus.IDE', 'AnchorDockingDsgn', 'DockedFormEditor')

Add-Check -Id 'PLAN-IMPORTS-LIVE-LINK' -Ok (Test-Imported -Plan $Plan -Name 'rxtools') `
    -Detail 'a package resolved through a live user package link is imported'
Add-Check -Id 'PLAN-IMPORTS-TREE-PKG' -Ok (Test-Imported -Plan $Plan -Name 'virtualtreeview_package') `
    -Detail 'a package that ships inside the Lazarus tree is imported without a link'
Add-Check -Id 'PLAN-PREFERS-LIVE-LINK' -Ok (Test-Imported -Plan $Plan -Name 'zeosdbo') `
    -Detail 'with one dead and one live link for the same name, the live one wins'

$metaSkip = Get-SkippedByName -Plan $Plan -Name 'MetaDarkStyle'
Add-Check -Id 'PLAN-SKIPS-DEAD-LINK' -Ok (($null -ne $metaSkip) -and ($metaSkip.Reason -eq 'link-dead') -and ($metaSkip.Detail -eq $DeadMeta)) `
    -Detail ("MetaDarkStyle -> {0} ({1})" -f $(if ($metaSkip) { $metaSkip.Reason } else { 'not skipped' }), $(if ($metaSkip) { $metaSkip.Detail } else { '' }))
$connSkip = Get-SkippedByName -Plan $Plan -Name 'ConnectComponents'
Add-Check -Id 'PLAN-SKIPS-UNKNOWN' -Ok (($null -ne $connSkip) -and ($connSkip.Reason -eq 'not-found')) `
    -Detail 'the field killer (a name with no link and no .lpk) is named, not silently kept'
Add-Check -Id 'PLAN-SKIP-HAS-RECOVERY' -Ok (@($Plan.Skipped | Where-Object { [string]::IsNullOrWhiteSpace($_.Recovery) }).Count -eq 0) `
    -Detail 'every exclusion carries a recovery step (an exclusion with no way back is a loss)'

$order = @($Plan.InstallList)
Add-Check -Id 'PLAN-OURS-FIRST' -Ok (($order[0] -eq 'Aefos.Lazarus.IDE') -and ($order.Count -eq 6)) `
    -Detail ("install list = {0}" -f ($order -join ', '))
Add-Check -Id 'PLAN-READS-ONLY' -Ok (((Get-DirDigest -Root $Tree) -eq $TreeDigest) -and ((Get-DirDigest -Root $UserPcp) -eq $UserDigest)) `
    -Detail "the user's tree and config are byte-identical after planning"

# A package he already has that is ALSO one of ours must appear exactly once --
# a duplicate in StaticAutoInstallPackages is a rebuild hazard, not a cosmetic.
$UserPcpDup = New-FakeUserPcp -Root (Join-Path $WorkRoot 'userpcp-dup') -Links @(
    @{ Name = 'rxtools'; Filename = $RxLpk }
) -InstallList @('AnchorDockingDsgn', 'rxtools')
$PlanDup = New-AefosComponentImportPlan -LazarusDir $Tree -UserPcp $UserPcpDup -AlwaysInclude @('Aefos.Lazarus.IDE', 'AnchorDockingDsgn')
$dupCount = @($PlanDup.InstallList | Where-Object { $_ -ieq 'AnchorDockingDsgn' }).Count
Add-Check -Id 'PLAN-NO-DUPLICATE' -Ok ($dupCount -eq 1) `
    -Detail ("a package he already had that is also ours appears {0} time(s) in the list" -f $dupCount)

# ---------------------------------------------------------------------------
Write-Head '-- 2. the list is read the way LAZARUS reads it: by index, Count first --'

# Count=0 with items on disk is EXACTLY the damage the 0.21.7 uninstaller left.
# His IDE installs nothing; importing 4 packages "because the XML has them" would
# put components in the Aefos IDE that his own IDE does not have.
$UserZero = New-FakeUserPcp -Root (Join-Path $WorkRoot 'userpcp-count0') -Links @(
    @{ Name = 'rxtools'; Filename = $RxLpk }
) -InstallList @('rxtools', 'virtualtreeview_package') -ListCountOverride 0
$PlanZero = New-AefosComponentImportPlan -LazarusDir $Tree -UserPcp $UserZero -AlwaysInclude @('Aefos.Lazarus.IDE')
Add-Check -Id 'LIST-INDEX-FAITHFUL' -Ok ((@($PlanZero.Imported).Count -eq 0) -and (@($PlanZero.Requested).Count -eq 0)) `
    -Detail 'Count=0 with items on disk imports nothing (packagelinks/miscoptions read by index)'
Add-Check -Id 'LIST-ANOMALY-REPORTED' -Ok (-not [string]::IsNullOrWhiteSpace($PlanZero.ListAnomaly)) `
    -Detail ("and it says so: '{0}'" -f $PlanZero.ListAnomaly)

$UserShort = New-FakeUserPcp -Root (Join-Path $WorkRoot 'userpcp-short') -Links @(
    @{ Name = 'rxtools'; Filename = $RxLpk }
) -InstallList @('rxtools', 'virtualtreeview_package', 'ConnectComponents') -ListCountOverride 2
$PlanShort = New-AefosComponentImportPlan -LazarusDir $Tree -UserPcp $UserShort -AlwaysInclude @('Aefos.Lazarus.IDE')
Add-Check -Id 'LIST-TAIL-IGNORED' -Ok ((@($PlanShort.Requested).Count -eq 2) -and (@($PlanShort.Skipped).Count -eq 0)) `
    -Detail 'entries past Count are not installed by his IDE, so they are not imported either'

# ---------------------------------------------------------------------------
Write-Head '-- 3. the report: honest, contained, and actionable --'

$OurPcp = Join-Path $WorkRoot 'ourpcp'
[void](New-AefosIsolatedPcpSeed -LazarusDir $Tree -TargetPcp $OurPcp -UserPcp $UserPcp)
$UserDigest2 = Get-DirDigest -Root $UserPcp

$ReportPath = Write-AefosImportReport -Plan $Plan -TargetPcp $OurPcp -Outcome 'Imported' -LazarusVersion $FakeVersion `
    -Attempts @('with 3 imported package(s): lazbuild exit 0 in 52s')
$ReportText = Get-Content -LiteralPath $ReportPath -Raw

Add-Check -Id 'REPORT-CONTAINED' -Ok ([System.IO.Path]::GetFullPath($ReportPath).StartsWith(([System.IO.Path]::GetFullPath($OurPcp).TrimEnd('\') + '\'), [System.StringComparison]::OrdinalIgnoreCase)) `
    -Detail "the report lands under our pcp ($([System.IO.Path]::GetFileName($ReportPath)))"
Add-Check -Id 'REPORT-NO-USER-WRITE' -Ok ((Get-DirDigest -Root $UserPcp) -eq $UserDigest2) `
    -Detail "writing the report changed nothing in the user's config directory"

$namesOk = $true
foreach ($s in @($Plan.Skipped)) { if ($ReportText -notlike ('*' + $s.Name + '*')) { $namesOk = $false } }
Add-Check -Id 'REPORT-NAMES-EXCLUSIONS' -Ok $namesOk -Detail 'every left-out package is named in the report'
Add-Check -Id 'REPORT-EXPLAINS-DEAD' -Ok ($ReportText -like ('*' + $DeadMeta + '*')) `
    -Detail 'a dead link is explained with the exact path that is missing'
Add-Check -Id 'REPORT-HAS-FIX' -Ok (($ReportText -like '*fix :*') -and ($ReportText -like '*Package > Open Package File*')) `
    -Detail 'the report tells him the menu path that gets each one back'
Add-Check -Id 'REPORT-SAYS-UNTOUCHED' -Ok ($ReportText -like '*was NOT modified*') `
    -Detail 'the report states his own Lazarus was not modified'

# THE ONE THAT MATTERS (risk R9): a fallback must never read like a success.
$Fallback = [pscustomobject]@{
    LazarusDir = $Plan.LazarusDir; UserPcp = $Plan.UserPcp; Requested = $Plan.Requested
    Imported = @()
    Skipped = @(
        [pscustomobject]@{ Name = 'rxtools'; Reason = 'build-failed'; Detail = ''
                           Recovery = (Get-AefosImportRecoveryText -Name 'rxtools' -Reason 'build-failed' -Detail '') },
        [pscustomobject]@{ Name = 'zeosdbo'; Reason = 'fallback'; Detail = 'rxtools'
                           Recovery = (Get-AefosImportRecoveryText -Name 'zeosdbo' -Reason 'fallback' -Detail 'rxtools') }
    )
    InstallList = $Plan.MinimalList; MinimalList = $Plan.MinimalList
    ListPath = $Plan.ListPath; ListAnomaly = ''; LinksPath = $Plan.LinksPath; LinkAnomaly = ''
    ImportEnabled = $true
}
$FbPath = Write-AefosImportReport -Plan $Fallback -TargetPcp $OurPcp -Outcome 'Fallback' `
    -FailureCulprit 'rxtools' -FailureLog (Join-Path $OurPcp 'logs\build-import.log') `
    -Attempts @('with 3 imported package(s): lazbuild exit 2 in 31s', 'fallback to the minimum set: lazbuild exit 0 in 48s')
$FbText = Get-Content -LiteralPath $FbPath -Raw
$fbHonest = ($FbText -like '*RESULT: FALLBACK*') -and ($FbText -like '*components are NOT in the Aefos IDE*') -and
            ($FbText -like '*IMPORTED (0)*') -and ($FbText -like '*the build stopped on : rxtools*')
Add-Check -Id 'REPORT-FALLBACK-HONEST' -Ok $fbHonest `
    -Detail 'a fallback report says FALLBACK, shows IMPORTED (0), and names the culprit'
Add-Check -Id 'REPORT-FALLBACK-NAMES-ALL' -Ok (($FbText -like '*rxtools*') -and ($FbText -like '*zeosdbo*')) `
    -Detail 'every package that was dropped by the fallback is listed, not just the culprit'

# PARTIAL is the outcome the escalation buys: one broken package is dropped and the
# rest of his components stay. The headline must not read like a full success.
$Partial = [pscustomobject]@{
    LazarusDir = $Plan.LazarusDir; UserPcp = $Plan.UserPcp; Requested = $Plan.Requested
    Imported = @($Plan.Imported | Where-Object { $_.Name -ne 'zeosdbo' })
    Skipped = @([pscustomobject]@{ Name = 'zeosdbo'; Reason = 'build-failed'; Detail = ''
                                   Recovery = (Get-AefosImportRecoveryText -Name 'zeosdbo' -Reason 'build-failed' -Detail '') })
    InstallList = $Plan.MinimalList; MinimalList = $Plan.MinimalList; FirstCompile = @()
    ListPath = $Plan.ListPath; ListAnomaly = ''; LinksPath = $Plan.LinksPath; LinkAnomaly = ''
    ImportEnabled = $true
}
$PartText = Get-Content -LiteralPath (Write-AefosImportReport -Plan $Partial -TargetPcp $OurPcp -Outcome 'Partial' -FailureCulprit 'zeosdbo') -Raw
$partOk = ($PartText -like '*could not be.*') -and ($PartText -like '*IMPORTED (2) - installed in the Aefos IDE*') -and
          ($PartText -like '*LEFT OUT (1)*') -and ($PartText -like '*zeosdbo*')
Add-Check -Id 'REPORT-PARTIAL-HONEST' -Ok $partOk `
    -Detail 'a partial import says how many got in AND how many did not, and names them'

# ---------------------------------------------------------------------------
Write-Head '-- 3b. the ONE file our build can create on his side, predicted up front --'

# MEASURED LIVE (probe EXP-3, poisoned run): compiling a package Lazarus has never
# compiled creates the generated main unit <PackageName>.pas in the PACKAGE'S OWN
# directory. That is the only write an isolated build makes on his side, so the
# plan has to see it coming and the report has to declare it.
$firstNames = @($Plan.FirstCompile | ForEach-Object { $_.Name })
Add-Check -Id 'FIRSTCOMPILE-PREDICTED' -Ok ((@($Plan.FirstCompile).Count -eq 3) -and ($firstNames -contains 'rxtools')) `
    -Detail ("{0} package(s) have no generated main unit yet: {1}" -f @($Plan.FirstCompile).Count, ($firstNames -join ', '))
Add-Check -Id 'FIRSTCOMPILE-PATH' -Ok (@($Plan.Imported | Where-Object { $_.Name -eq 'rxtools' } |
        ForEach-Object { $_.MainUnit -eq (Join-Path (Split-Path -Parent $RxLpk) 'rxtools.pas') }) -contains $true) `
    -Detail 'the predicted file is <package dir>\<PackageName>.pas'
Add-Check -Id 'REPORT-DECLARES-WRITE' -Ok (($ReportText -like '*FILES CREATED IN YOUR COMPONENT FOLDERS (3)*') -and
                                           ($ReportText -like ('*' + (Join-Path (Split-Path -Parent $RxLpk) 'rxtools.pas') + '*'))) `
    -Detail 'the report names every file the build will create on his side'

# ... and once the package HAS been compiled (the realistic case: it is installed in
# his IDE), the prediction is empty and the report claims nothing was written.
foreach ($p in @($Plan.Imported)) {
    Set-Content -LiteralPath $p.MainUnit -Value '{ generated by Lazarus }' -Encoding Ascii
}
$PlanCompiled = New-AefosComponentImportPlan -LazarusDir $Tree -UserPcp $UserPcp -AlwaysInclude @('Aefos.Lazarus.IDE')
Add-Check -Id 'FIRSTCOMPILE-NONE' -Ok (@($PlanCompiled.FirstCompile).Count -eq 0) `
    -Detail 'a package that has already been compiled predicts no write at all'
$CleanReport = Get-Content -LiteralPath (Write-AefosImportReport -Plan $PlanCompiled -TargetPcp $OurPcp -Outcome 'Imported') -Raw
Add-Check -Id 'REPORT-CLAIMS-NOTHING' -Ok (($CleanReport -like '*was not written to at all*') -and ($CleanReport -notlike '*FILES CREATED*')) `
    -Detail 'with nothing to declare the report says the Lazarus install was not written to at all'

# ---------------------------------------------------------------------------
Write-Head '-- 3c. WHICH package killed the build (two failure modes, one localized) --'

$LogDir = Join-Path $WorkRoot 'logs'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$LogResolve = Join-Path $LogDir 'resolve.log'
Set-Content -LiteralPath $LogResolve -Encoding Ascii -Value @(
    'Info: (lazarus) Building IDE',
    'Error: (lazbuild) Unable to open the package "ConnectComponents". This package was marked for installation.'
)
Add-Check -Id 'CULPRIT-RESOLVE' -Ok ((Get-AefosImportBuildCulprit -LogPath $LogResolve) -eq 'ConnectComponents') `
    -Detail 'a package that cannot be opened is named (the partner field case)'

# The failure EXP-3 exposed: a package that resolves and then does not COMPILE. Its
# log has no "Unable to open" line at all, and before the second pass existed the
# report blamed nobody.
$LogCompile = Join-Path $LogDir 'compile.log'
Set-Content -LiteralPath $LogCompile -Encoding Ascii -Value @(
    'Info: (lazarus) Execute Title="Compile package brokencomponents 1.0"',
    'aefosprobepkgbrokencomponents.pas(22,1) Fatal: (2003) Syntax error, "BEGIN" expected',
    'Error: (lazarus) Compile package brokencomponents 1.0: stopped with exit code 1',
    'Error: (lazbuild) Building IDE: Compile AutoInstall Packages failed'
)
Add-Check -Id 'CULPRIT-COMPILE' -Ok ((Get-AefosImportBuildCulprit -LogPath $LogCompile) -eq 'brokencomponents') `
    -Detail 'a package that resolves and then fails to compile is named too'

# A localized IDE writes those sentences in another language, but it does not
# translate the package NAME.
$LogLocalized = Join-Path $LogDir 'localized.log'
Set-Content -LiteralPath $LogLocalized -Encoding Ascii -Value @(
    'Erro: (lazarus) Compilar pacote rxtools 1.0: parou com o codigo de saida 1',
    'Error: (lazbuild) rxtools'
)
Add-Check -Id 'CULPRIT-LOCALIZED' -Ok ((Get-AefosImportBuildCulprit -LogPath $LogLocalized -Names @('rxtools', 'zeosdbo')) -eq 'rxtools') `
    -Detail 'the language-agnostic pass still finds the name on a translated log'

# ---------------------------------------------------------------------------
Write-Head '-- 4. the duplicated resolver AGREES with the installer original --'

# installer\lazarus\aefos-laz-install.ps1 is an install SCRIPT: dot-sourcing it
# would run an install. So the function is lifted out by AST and defined here.
$instErrors = $null; $instTokens = $null
$instAst = [System.Management.Automation.Language.Parser]::ParseFile($Installer, [ref]$instTokens, [ref]$instErrors)
Add-Check -Id 'INSTALLER-PARSES' -Ok (@($instErrors).Count -eq 0) -Detail ("{0} parse error(s) in the installer" -f @($instErrors).Count)
$fnAst = @($instAst.FindAll({
    param($n) ($n -is [System.Management.Automation.Language.FunctionDefinitionAst]) -and ($n.Name -eq 'Test-AefosPackageResolvable')
}, $true))
Add-Check -Id 'ORIGINAL-FOUND' -Ok ($fnAst.Count -eq 1) `
    -Detail 'Test-AefosPackageResolvable lifted out of installer\lazarus\aefos-laz-install.ps1'
if ($fnAst.Count -eq 1) {
    Invoke-Expression $fnAst[0].Extent.Text

    $LinksPath = Join-Path $UserPcp 'packagefiles.xml'
    $LpkMap = @{}
    foreach ($file in @(Get-ChildItem -LiteralPath $Tree -Recurse -Filter '*.lpk' -ErrorAction SilentlyContinue)) {
        if (-not $LpkMap.ContainsKey($file.BaseName)) { $LpkMap[$file.BaseName] = $file.FullName }
    }
    $LinkInfo = Get-AefosUserPackageLinks -UserPcp $UserPcp

    $matrix = @('rxtools', 'RXTOOLS', 'virtualtreeview_package', 'MetaDarkStyle', 'ConnectComponents', 'zeosdbo', '')
    $disagree = @()
    foreach ($name in $matrix) {
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        $mine = (Resolve-AefosImportedPackage -Name $name -Links $LinkInfo.Links -LpkMap $LpkMap).Resolved
        $theirs = [bool](Test-AefosPackageResolvable -Name $name -LinksPath $LinksPath -LpkMap $LpkMap)
        if ($mine -ne $theirs) { $disagree += ("{0}: mine={1} installer={2}" -f $name, $mine, $theirs) }
    }
    Add-Check -Id 'RESOLVER-PARITY' -Ok ($disagree.Count -eq 0) `
        -Detail ("{0} name(s) tested, {1} disagreement(s) {2}" -f @($matrix | Where-Object { $_ }).Count, $disagree.Count, ($disagree -join '; '))

    # ONE DELIBERATE DIVERGENCE, asserted so it can never become an accident: a link
    # parked PAST the Count attribute does not exist for Lazarus (packagelinks.pas
    # reads Item1..Count), so this engine refuses it while the installer's walk of
    # every child node accepts it. Ours is the stricter, more correct answer.
    $UserHidden = New-FakeUserPcp -Root (Join-Path $WorkRoot 'userpcp-hiddenlink') -Links @(
        @{ Name = 'rxtools'; Filename = $RxLpk }
    ) -InstallList @('rxtools') -LinkCountOverride 0
    $hiddenLinks = (Get-AefosUserPackageLinks -UserPcp $UserHidden).Links
    $mineHidden = (Resolve-AefosImportedPackage -Name 'rxtools' -Links $hiddenLinks -LpkMap @{}).Resolved
    $theirsHidden = [bool](Test-AefosPackageResolvable -Name 'rxtools' -LinksPath (Join-Path $UserHidden 'packagefiles.xml') -LpkMap @{})
    Add-Check -Id 'RESOLVER-STRICTER-COUNT' -Ok ((-not $mineHidden) -and $theirsHidden) `
        -Detail 'a link past Count: we refuse it (as Lazarus does), the installer walk accepts it'
}

# ---------------------------------------------------------------------------
Write-Head '-- 5. static hygiene --'

$engErrors = $null; $engTokens = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($Engine, [ref]$engTokens, [ref]$engErrors)
Add-Check -Id 'ENGINE-PARSES' -Ok (@($engErrors).Count -eq 0) -Detail ("{0} parse error(s)" -f @($engErrors).Count)

$bytes = [System.IO.File]::ReadAllBytes($Engine)
$nonAscii = @($bytes | Where-Object { $_ -gt 127 }).Count
Add-Check -Id 'ENGINE-ASCII-ONLY' -Ok ($nonAscii -eq 0) `
    -Detail ("{0} non-ASCII byte(s) (a .ps1 without a BOM is read as ANSI by Windows PowerShell)" -f $nonAscii)

# The engine must not carry a hardcoded Lazarus version either -- same bomb as
# build-lazarus.ps1:529, same guard as the F1 tests.
$engAst = [System.Management.Automation.Language.Parser]::ParseFile($Engine, [ref]$engTokens, [ref]$engErrors)
$verLits = @($engAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) |
    ForEach-Object { $_.Value } | Where-Object { $_ -match '^\s*\d+\.\d+(\.\d+)?\s*$' })
Add-Check -Id 'NO-VERSION-LITERAL' -Ok ($verLits.Count -eq 0) `
    -Detail ("{0} version-looking literal(s): {1}" -f $verLits.Count, (($verLits | Select-Object -Unique) -join ', '))

# ---------------------------------------------------------------------------
Write-Host ''
Write-Host '=================================================================='
$failed = @($Script:Checks | Where-Object { -not $_.Ok })
Write-Host ("checks: {0} passed, {1} failed" -f @($Script:Checks | Where-Object { $_.Ok }).Count, $failed.Count)
Remove-Item -LiteralPath $WorkRoot -Recurse -Force -ErrorAction SilentlyContinue
if ($failed.Count -gt 0) {
    foreach ($f in $failed) { Write-Host ("  FAILED: {0} - {1}" -f $f.Id, $f.Detail) -ForegroundColor Red }
    exit 1
}
Write-Host 'IMPORT ENGINE TESTS COMPLETE.' -ForegroundColor Green
exit 0
