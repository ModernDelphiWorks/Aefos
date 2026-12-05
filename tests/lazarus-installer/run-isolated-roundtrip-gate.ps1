<#
.SYNOPSIS
    MILESTONE 2 / SLICE F4 -- the ROUND-TRIP GATE for the ISOLATED Aefos Lazarus
    IDE. Install it, uninstall it, and prove the user's IDE never moved by one byte
    in EITHER direction.

.DESCRIPTION
    WHAT CHANGED FROM THE IN-PLACE GATE
    -----------------------------------
    tests\lazarus-installer\run-roundtrip-gate.ps1 measures "I installed into your
    IDE, then I gave it back". It passes with an allowlist of TEN rules covering
    ~1476 rebuilt files, because the in-place install genuinely rewrites his tree
    and the honest defence is "that is regenerable compiler output, and his own
    Package > Install/Uninstall Packages rewrites exactly the same files".

    This gate measures a stronger and much simpler claim: "I never wrote there."
    So the allowlist is EMPTY -- Get-AllowList returns nothing, on purpose, and any
    difference at all fails. The owner's acceptance criterion, "uninstalling leaves
    the user's IDE EXACTLY as it was", stops being an argument about which
    divergences are acceptable and becomes an empty diff.

    It is measured at BOTH ends, not just at the end:
      SNAPSHOT 0  before anything
      SNAPSHOT 1  after the install      -> must equal 0 on his side
      SNAPSHOT 2  after the uninstall    -> must equal 0 on his side
    Checking only after the uninstall would pass an install that damaged his tree
    and an uninstall that happened to put it back. That is the in-place model, and
    it is what we are getting away from.

    WHAT IS FINGERPRINTED ON HIS SIDE
      * his Lazarus tree                (~40k files: size+mtime, SHA-256 at the root)
      * his Lazarus config directory    (every file hashed)
      * his own component folder        (every file hashed)
      * the SHARED BRAIN, %APPDATA%\Aefos (every file hashed) -- memory, settings,
        aefos.db, the addon manager. Co-owned with the RAD Studio edition; an
        uninstall that touches it breaks a Delphi user on the same machine (the bug
        PR #349 had to fix). SHARED-BRAIN-KEPT is not a formality.
      * the SIBLINGS of our install inside %LOCALAPPDATA%\Aefos. The realistic
        catastrophic mistake is deleting the PARENT (\Aefos) instead of the child
        (\Aefos\lazarus), so a decoy file is planted there and must survive.

    HOW THE ENGINES ARE EXERCISED -- and why the environment is redirected
    ---------------------------------------------------------------------
    The engines are run as SHIPPED, through the same powershell.exe host Inno uses,
    with USERPROFILE / APPDATA / LOCALAPPDATA pointed INTO the stage. That is not a
    trick to reach private state: it means the gate exercises the engines' real
    PRODUCTION DEFAULTS (Get-AefosIsolatedInstallPcp, Get-AefosIsolatedShortcutDir,
    the %LOCALAPPDATA%\lazarus user config) instead of test-only parameters. A bug
    in the default path resolution is exactly the kind of bug that only shows up on
    a user machine, so the defaults are what gets tested.

    DECISION -- THE REAL IDE BUILD IS ALWAYS RUN. NO FAST MODE.
    -----------------------------------------------------------
    Inherited unchanged from the in-place gate, for the same reason: the build is
    the only step with any power to damage anything. A run that skipped it would be
    a green light for the parts that were never dangerous. Iteration cost is paid
    by -KeepStage + -VerifyOnly, which re-runs the DETECTOR in seconds against the
    state a real round-trip left behind.

    WHAT THIS GATE DOES NOT COVER -- read before trusting it
    --------------------------------------------------------
      * Inno Setup itself: the wizard, {app} removal and the uninstall registry
        key are not exercised here. What IS covered now that the .iss is wired is
        the payload -- run-payload-tree-gate.ps1 stages {app} from the [Files]
        list and re-runs THIS gate with -SourceRoot/-EngineRoot pointed at it, so
        a directory the installer forgets to ship fails here instead of on a user
        machine.
      * Whether the produced IDE is USABLE. The install engine has its own runnable
        check (it starts the exe and confirms it lives); "the chat renders, the
        terminal opens, the docked designer works" is the owner's live-verify and
        no script substitutes for it.
      * CONTENT of files deep inside the Lazarus tree: every file is fingerprinted,
        but SHA-256 is computed at the tree root and in every config directory.
        Deeper files are judged by size + last-write time, which catches any write
        but could in principle miss a same-size, same-timestamp rewrite.

.PARAMETER LazarusSource
    Lazarus tree to clone into the stage. Read-only. Default D:\lazarus.

.PARAMETER Sabotage
    FAULT INJECTION. A gate that never fails is not a gate. Two families:
      installed-state (needs a full run):
        BinSortOrder     plant a file in <ourpcp>\bin that sorts BEFORE
                         lazarus.exe -- ide\main.pp's DeleteDirectory would destroy
                         it before the locked exe stops the loop.
      post-uninstall (work in -VerifyOnly too):
        LeaveOurDir      leave part of our install behind.
        LeaveShortcut    leave the Start-menu shortcut behind.
        LeaveDesktopLnk  leave OUR desktop shortcut behind.
        EatUserDesktopLnk delete the user's OWN lazarus.lnk from his desktop --
                         the one shortcut on that desktop we must never touch.
        KillSharedBrain  delete a file from %APPDATA%\Aefos (the Delphi edition's).
        WriteIntoUserPcp add a file to the user's own Lazarus config.
        TouchUserTree    delete a file from the user's Lazarus tree.
        RealInstallDrift pretend the REAL production install of this machine came
                         out of the run different (or newly created). It fakes the
                         AFTER portrait instead of touching the real install --
                         proving NO-REAL-INSTALL still bites must not cost the
                         maintainer his own IDE.
    A sabotaged run is EXPECTED to exit 1.
    Pass more than one through `pwsh -Command`, not `pwsh -File`: with -File every
    argument arrives as a single STRING, so "-Sabotage A,B" binds as one bogus
    value and ValidateSet rejects it before anything runs.

.PARAMETER VerifyOnly
    Skip stage/plant/install/uninstall; reload the snapshots of a previous
    -KeepStage run and re-run sabotage + snapshot + diff. Seconds, not minutes.

.EXAMPLE
    pwsh -File tests\lazarus-installer\run-isolated-roundtrip-gate.ps1 -KeepStage

.EXAMPLE
    pwsh -File tests\lazarus-installer\run-isolated-roundtrip-gate.ps1 -VerifyOnly `
         -StageRoot <stage from a previous run> -Sabotage LeaveOurDir
#>

[CmdletBinding()]
param(
    [string]$LazarusSource = 'D:\lazarus',
    [string]$StageRoot,
    [string]$SourceRoot,
    # Where the ENGINES are read from. Defaults to the repo's scripts\ directory,
    # which is what a normal gate run measures. run-payload-tree-gate.ps1 points it
    # (together with -SourceRoot) at a scratch {app} staged from the .iss [Files]
    # list, so the same round-trip is measured against the tree the INSTALLER
    # actually deposits instead of against the full repo. A directory used but not
    # listed in [Files] passes every repo-based gate and only breaks on a real
    # machine - that is how 0.21.7-beta shipped uninstallable.
    [string]$EngineRoot,
    [ValidateSet('BinSortOrder', 'LeaveOurDir', 'LeaveShortcut', 'LeaveDesktopLnk',
                 'EatUserDesktopLnk', 'KillSharedBrain',
                 'WriteIntoUserPcp', 'TouchUserTree', 'RealInstallDrift')]
    [string[]]$Sabotage = @(),
    [switch]$VerifyOnly,
    [switch]$KeepStage,
    [switch]$NoImport
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PkgName = 'Aefos.Lazarus.IDE'

$Script:Checks  = @()
$Script:Notes   = @()
$Script:Skipped = @()

# SHA-256 through .NET rather than Get-FileHash: identical from a console, a CI
# step and a POSIX shell wrapper (Git Bash rewrites PSModulePath and PowerShell
# then cannot autoload Utility at all), and several times faster over ~40k files.
$Script:Sha256 = [System.Security.Cryptography.SHA256]::Create()
function Get-Sha256 {
    param([string]$Path)
    $stream = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try {
        return [BitConverter]::ToString($Script:Sha256.ComputeHash($stream)).Replace('-', '')
    } finally {
        $stream.Dispose()
    }
}

function Write-Head($m) { Write-Host ''; Write-Host $m -ForegroundColor Cyan }
function Write-Ok($m)   { Write-Host $m -ForegroundColor Green }
function Write-Warn($m) { Write-Host $m -ForegroundColor Yellow }
function Write-Bad($m)  { Write-Host $m -ForegroundColor Red }

function Add-Check {
    param([string]$Id, [bool]$Ok, [string]$Detail)
    $Script:Checks += [pscustomobject]@{ Id = $Id; Ok = $Ok; Detail = $Detail }
    if ($Ok) { Write-Host ("  [PASS] {0,-26} {1}" -f $Id, $Detail) -ForegroundColor Green }
    else     { Write-Host ("  [FAIL] {0,-26} {1}" -f $Id, $Detail) -ForegroundColor Red }
}

function Add-Note {
    param([string]$Id, [string]$Text)
    $Script:Notes += [pscustomobject]@{ Id = $Id; Text = $Text }
    Write-Host ("  [MEAS] {0,-26} {1}" -f $Id, $Text) -ForegroundColor Cyan
}

# A check the environment made unanswerable. It does not fail the gate, but it is
# NEVER swallowed: an unanswered check nobody notices is worse than no check.
function Add-Skip {
    param([string]$Id, [string]$Why)
    $Script:Skipped += [pscustomobject]@{ Id = $Id; Why = $Why }
    Write-Host ("  [SKIP] {0,-26} {1}" -f $Id, $Why) -ForegroundColor Yellow
}

# ---------------------------------------------------------------------------
# THE ALLOWLIST -- deliberately EMPTY.
#
# The in-place gate needs ten rules and ~1476 allowed files, because installing
# in place really does rewrite the user's tree. The isolated model claims it
# writes NOTHING on his side, so there is nothing to allow: every difference, of
# any kind, in either direction, fails.
#
# The function is kept (rather than deleted) so that a future exception has to be
# TYPED IN, with a reason, by a human -- exactly like the in-place gate's list. An
# empty list that someone has to edit is a much better guard than no list at all.
# ---------------------------------------------------------------------------
function Get-AllowList {
    return @()
}

# ---------------------------------------------------------------------------
# Fingerprinting (reused verbatim from the in-place gate -- these parts are good
# and were paid for). Size + mtime everywhere, SHA-256 where state can hide.
# ---------------------------------------------------------------------------
function Test-ShouldHash {
    param([string]$Scope, [string]$Rel)
    if ($Scope -eq 'Laz') { return (-not $Rel.Contains('\')) }
    return $true
}

function New-TreeFingerprint {
    param([string]$Root, [string]$Scope, [string]$ExcludeDir)
    $list = New-Object System.Collections.Generic.List[object]
    if (-not (Test-Path -LiteralPath $Root)) { return $list }
    $full = [System.IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $skip = ''
    if (-not [string]::IsNullOrWhiteSpace($ExcludeDir)) {
        $skip = [System.IO.Path]::GetFullPath($ExcludeDir).TrimEnd('\') + '\'
    }
    foreach ($path in [System.IO.Directory]::EnumerateFiles($Root, '*', [System.IO.SearchOption]::AllDirectories)) {
        if ($skip -and $path.StartsWith($skip, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
        $rel = $path.Substring($full.Length)
        $info = New-Object System.IO.FileInfo($path)
        $sha = ''
        if (Test-ShouldHash -Scope $Scope -Rel $rel) {
            try { $sha = Get-Sha256 -Path $path } catch { $sha = 'UNREADABLE' }
        }
        $list.Add([pscustomobject]@{ rel = $rel; len = $info.Length; mt = $info.LastWriteTimeUtc.Ticks; sha = $sha })
    }
    return $list
}

function ConvertTo-FingerprintMap {
    param($Records)
    $map = @{}
    foreach ($r in $Records) { $map[$r.rel] = $r }
    return $map
}

# TSV, not JSON: 40k records serialize in a blink here and take seconds through
# ConvertTo-Json. No path in a Lazarus tree carries a tab.
function Save-Fingerprint {
    param($Records, [string]$Path)
    $sb = New-Object System.Text.StringBuilder
    foreach ($r in $Records) {
        [void]$sb.AppendLine(("{0}`t{1}`t{2}`t{3}" -f $r.rel, $r.len, $r.mt, $r.sha))
    }
    [System.IO.File]::WriteAllText($Path, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
}

function Import-Fingerprint {
    param([string]$Path)
    $list = New-Object System.Collections.Generic.List[object]
    if (-not (Test-Path -LiteralPath $Path)) { return $list }
    foreach ($line in [System.IO.File]::ReadAllLines($Path)) {
        if ([string]::IsNullOrEmpty($line)) { continue }
        $parts = $line -split "`t", 4
        $list.Add([pscustomobject]@{ rel = $parts[0]; len = [int64]$parts[1]; mt = $parts[2]; sha = $parts[3] })
    }
    return $list
}

function Compare-Fingerprint {
    param($Before, $After)
    $b = ConvertTo-FingerprintMap $Before
    $a = ConvertTo-FingerprintMap $After
    $diffs = New-Object System.Collections.Generic.List[object]
    foreach ($rel in $a.Keys) {
        if (-not $b.ContainsKey($rel)) {
            $diffs.Add([pscustomobject]@{ rel = $rel; change = 'Added'; detail = ("{0} bytes" -f $a[$rel].len) })
        }
    }
    foreach ($rel in $b.Keys) {
        if (-not $a.ContainsKey($rel)) {
            $diffs.Add([pscustomobject]@{ rel = $rel; change = 'Removed'; detail = ("was {0} bytes" -f $b[$rel].len) })
            continue
        }
        $x = $b[$rel]; $y = $a[$rel]
        $changed = $false
        $why = ''
        if ([int64]$x.len -ne [int64]$y.len) { $changed = $true; $why = ("size {0} -> {1}" -f $x.len, $y.len) }
        elseif ($x.sha -and $y.sha -and $x.sha -ne $y.sha) { $changed = $true; $why = 'content (sha256)' }
        elseif ((-not $x.sha) -and $x.mt -ne $y.mt) { $changed = $true; $why = 'rewritten (mtime)' }
        if ($changed) { $diffs.Add([pscustomobject]@{ rel = $rel; change = 'Modified'; detail = $why }) }
    }
    # Leading comma: an EMPTY result must reach the caller as an empty array and not
    # as "nothing". Without it a clean run returns $null, @($null) counts as ONE
    # element, and the perfect result is reported as one unexplained difference.
    return , $diffs.ToArray()
}

# One place decides whether a set of differences is acceptable, so "the allowlist
# is empty" cannot be quietly bypassed by a caller that forgets to consult it.
function Test-NoDifference {
    param([string]$Id, $Diffs, [string]$What)
    $allow = Get-AllowList
    $unmatched = New-Object System.Collections.Generic.List[object]
    foreach ($d in @($Diffs)) {
        $matched = $false
        foreach ($rule in $allow) {
            if (($d.change -eq $rule.Change -or $rule.Change -eq 'Any') -and ($d.rel -like $rule.Pattern)) { $matched = $true; break }
        }
        if (-not $matched) { $unmatched.Add($d) }
    }
    Add-Check -Id $Id -Ok ($unmatched.Count -eq 0) `
        -Detail $(if ($unmatched.Count -eq 0) { "$What : not one file added, removed or changed" }
                  else { ("{0} difference(s) in {1}:" -f $unmatched.Count, $What) })
    foreach ($u in ($unmatched | Sort-Object change, rel | Select-Object -First 40)) {
        Write-Host ("         {0,-9} {1}   [{2}]" -f $u.change, $u.rel, $u.detail) -ForegroundColor Red
    }
    if ($unmatched.Count -gt 40) { Write-Host ("         ... and {0} more" -f ($unmatched.Count - 40)) -ForegroundColor Red }
}

# ---------------------------------------------------------------------------
# Resolve paths, load the shared declarations, and refuse the real IDE.
# ---------------------------------------------------------------------------
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$RepoRoot  = Split-Path -Parent (Split-Path -Parent $ScriptDir)
if ([string]::IsNullOrWhiteSpace($SourceRoot)) { $SourceRoot = $RepoRoot }

if ([string]::IsNullOrWhiteSpace($EngineRoot)) { $EngineRoot = (Join-Path $RepoRoot 'scripts') }
$InstallEngine   = Join-Path $EngineRoot 'aefos-laz-install-isolated.ps1'
$UninstallEngine = Join-Path $EngineRoot 'aefos-laz-uninstall-isolated.ps1'
$LayoutLib       = Join-Path $EngineRoot 'aefos-laz-isolated-layout.ps1'
$SeedEngine      = Join-Path $EngineRoot 'aefos-laz-seed-pcp.ps1'
$PowerShellHost  = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

foreach ($needed in @($InstallEngine, $UninstallEngine, $LayoutLib, $SeedEngine)) {
    if (-not (Test-Path -LiteralPath $needed)) { throw "Engine not found: $needed" }
}

# Dot-sourced HERE, before this script assigns any of its own path variables: the
# seeder's param() block runs IN THIS SCOPE and creates $LazarusDir/$TargetPcp/
# $UserPcp as empty variables. The layout library has no param() block at all,
# which is why it can be loaded anywhere.
. $LayoutLib
. $SeedEngine

$Lpk = Join-Path $SourceRoot 'packages\Lazarus\Aefos.Lazarus.IDE.lpk'
if (-not (Test-Path -LiteralPath $Lpk)) { throw "Aefos package not found at '$Lpk'." }

if ([string]::IsNullOrWhiteSpace($StageRoot)) {
    $StageRoot = Join-Path $env:TEMP ('aefos-laz-isogate-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
}
# The stage mirrors a real Windows profile so the engines' own defaults resolve
# inside it: USERPROFILE\AppData\Roaming and USERPROFILE\AppData\Local, exactly as
# on the machine. His Lazarus tree and his component folder sit OUTSIDE the
# profile, like C:\lazarus does.
$StageLaz          = Join-Path $StageRoot 'lazarus'
$StageThird        = Join-Path $StageRoot 'thirdparty'
$StageProfile      = Join-Path $StageRoot 'profile'
$StageAppData      = Join-Path $StageProfile 'AppData\Roaming'
$StageLocalAppData = Join-Path $StageProfile 'AppData\Local'
$StageUserPcp      = Join-Path $StageLocalAppData 'lazarus'
$StageLocalAefos   = Join-Path $StageLocalAppData 'Aefos'
$StageOurPcp       = Join-Path $StageLocalAefos 'lazarus'
$StageBrain        = Join-Path $StageAppData 'Aefos'
# Group and entry name come from the layout library dot-sourced above, never from
# a literal here: a rename must break the PRODUCT in one place, not silently pass
# a gate that still looks for the old name.
$StageStartMenu    = Join-Path $StageAppData ('Microsoft\Windows\Start Menu\Programs\' + $Script:AefosIsolatedGroupName)
$StageShortcut     = Join-Path $StageStartMenu ($Script:AefosIsolatedShortcutName + '.lnk')
# THE STAGED DESKTOP. It exists so the desktop shortcut can be measured without
# ever reaching the real one: Get-AefosIsolatedDesktopDir only trusts the shell's
# answer when it lies inside the CURRENT %USERPROFILE%, and under this gate's
# redirection the real desktop never does - so the engines resolve <stage>\profile\
# Desktop. The path is recomputed here the same way, and asserted against what the
# engine actually used (DESKTOP-IS-STAGED below): if that containment rule ever
# breaks, the gate says so instead of quietly writing on the maintainer's desktop.
$StageDesktop      = Join-Path $StageProfile 'Desktop'
$StageDesktopLnk   = Join-Path $StageDesktop ($Script:AefosIsolatedShortcutName + '.lnk')
# HIS OWN shortcut, the decoy: every Lazarus user has one of these, it is named
# after HIS IDE, and nothing we do may touch it.
$StageUserDesktopLnk = Join-Path $StageDesktop 'lazarus.lnk'
$StageUserBuildPcp = Join-Path $StageRoot 'userbuildpcp'
$StageMeta         = Join-Path $StageRoot 'gate'

Write-Host '=================================================================='
Write-Host ' Aefos AI - Lazarus ISOLATED install/uninstall ROUND-TRIP GATE'
Write-Host '=================================================================='
Write-Host "repo root      : $RepoRoot"
Write-Host "lazarus source : $LazarusSource"
Write-Host "stage          : $StageRoot"
Write-Host "engines        : $EngineRoot"
Write-Host "payload        : $SourceRoot"
if ($Sabotage.Count -gt 0) {
    Write-Warn ("SABOTAGE ACTIVE : {0}  <-- a FAIL below is INJECTED, not a real defect" -f ($Sabotage -join ', '))
}
if ($VerifyOnly -and ($Sabotage -contains 'BinSortOrder')) {
    throw 'BinSortOrder acts on the INSTALLED state, which no longer exists after a round-trip. Run it without -VerifyOnly.'
}

# The real IDE of this machine: read to build a guard, never a target.
$RealPcp = Join-Path $env:LOCALAPPDATA 'lazarus'
$RealLazDir = $null
$RealEnvXml = Join-Path $RealPcp 'environmentoptions.xml'
if (Test-Path -LiteralPath $RealEnvXml) {
    try {
        [xml]$realDoc = Get-Content -LiteralPath $RealEnvXml -Raw
        $node = $realDoc.SelectSingleNode('//LazarusDirectory')
        if ($node) { $RealLazDir = $node.GetAttribute('Value') }
    } catch { }
}
Write-Host "real IDE (guard): $RealLazDir"

$GuardFiles = @()
if ($RealLazDir -and (Test-Path -LiteralPath $RealLazDir)) {
    foreach ($f in @('lazarus.exe', 'lazbuild.exe', 'startlazarus.exe')) {
        $GuardFiles += (Join-Path $RealLazDir $f)
    }
}
foreach ($f in @('packagefiles.xml', 'miscellaneousoptions.xml', 'environmentoptions.xml', 'editoroptions.xml')) {
    $GuardFiles += (Join-Path $RealPcp $f)
}
# The REAL shared brain of this machine. The gate redirects APPDATA for the child
# engines, but a bug that resolved the brain path at the wrong moment would reach
# the real one -- so it is guarded too.
foreach ($f in @('memory.md', 'config.json', 'models.json')) {
    $GuardFiles += (Join-Path (Join-Path $env:APPDATA 'Aefos') $f)
}
$GuardFiles = @($GuardFiles | Where-Object { Test-Path -LiteralPath $_ })
$GuardBefore = @{}
foreach ($f in $GuardFiles) { $GuardBefore[$f] = Get-Sha256 -Path $f }

# THE REAL DESKTOP OF THIS MACHINE. Read only, and only to build a guard: the
# desktop shortcut is the first thing this gate makes the engines write OUTSIDE
# the isolated directory, and the maintainer's desktop is where a redirection bug
# would land it (and where his own lazarus.lnk lives). The whole inventory is
# recorded before the run and compared after - added, removed or renamed, any of
# the three fails.
$RealDesktopDir = ''
try { $RealDesktopDir = [Environment]::GetFolderPath('DesktopDirectory') } catch { $RealDesktopDir = '' }
$RealDesktopBefore = @()
if ($RealDesktopDir -and (Test-Path -LiteralPath $RealDesktopDir)) {
    $RealDesktopBefore = @(Get-ChildItem -LiteralPath $RealDesktopDir -Force -ErrorAction SilentlyContinue |
        ForEach-Object { $_.Name } | Sort-Object)
}
Write-Host ("real desktop    : {0}  ({1} entry(ies), guarded)" -f $RealDesktopDir, $RealDesktopBefore.Count)

<#
.SYNOPSIS
    A portrait of the REAL production install of this machine: does its exe exist,
    and if so, exactly which bytes and since when.
.DESCRIPTION
    Taken before the run and again after, because the question is AUTHORSHIP, not
    existence. The check that used to live here asked
    `-not (Test-Path <real exe>)` and therefore failed on every machine where the
    product is actually installed - starting with the maintainer's, right after
    the live-verify. A guard that cries wolf on the one machine that matters is a
    guard that gets ignored, and then it protects nothing.
#>
function Get-RealInstallPortrait {
    param([string]$Exe)
    if (-not (Test-Path -LiteralPath $Exe)) {
        return [pscustomobject]@{ Present = $false; Sha = ''; CreatedUtc = ''; WrittenUtc = '' }
    }
    $item = Get-Item -LiteralPath $Exe
    return [pscustomobject]@{
        Present    = $true
        Sha        = (Get-Sha256 -Path $Exe)
        CreatedUtc = $item.CreationTimeUtc.ToString('o')
        WrittenUtc = $item.LastWriteTimeUtc.ToString('o')
    }
}

$RealOurPcp  = Get-AefosIsolatedInstallPcp
$RealOurExe  = Join-Path (Join-Path $RealOurPcp 'bin') 'lazarus.exe'
$RealBefore  = Get-RealInstallPortrait -Exe $RealOurExe
Write-Host ("real Aefos IDE  : {0}" -f $(if ($RealBefore.Present) { $RealOurExe + '  (present before this run - it must come out identical)' }
                                        else { '(none installed - it must still be absent afterwards)' }))

function Test-SamePath {
    param([string]$A, [string]$B)
    if ([string]::IsNullOrWhiteSpace($A) -or [string]::IsNullOrWhiteSpace($B)) { return $false }
    try { return ([System.IO.Path]::GetFullPath($A).TrimEnd('\') -ieq [System.IO.Path]::GetFullPath($B).TrimEnd('\')) } catch { return $false }
}

if (Test-SamePath $StageLaz $LazarusSource) { throw 'Stage and source are the same tree. Refusing.' }
foreach ($ours in @($StageRoot, $StageLaz, $StageUserPcp, $StageOurPcp, $StageBrain)) {
    if ($RealLazDir -and (Test-SamePath $ours $RealLazDir)) { throw "'$ours' resolves to your REAL Lazarus ('$RealLazDir'). Refusing." }
    if (Test-SamePath $ours $RealPcp) { throw "'$ours' resolves to your REAL Lazarus config ('$RealPcp'). Refusing." }
    if (Test-SamePath $ours (Join-Path $env:APPDATA 'Aefos')) { throw "'$ours' resolves to the REAL shared brain. Refusing." }
}
if ($RealLazDir -and (Test-SamePath $LazarusSource $RealLazDir)) {
    throw "-LazarusSource points at the Lazarus this machine actually uses ('$RealLazDir'). Point it at a disposable tree."
}

# ---------------------------------------------------------------------------
# Run an engine EXACTLY as Inno would -- same host, same -File form -- but with the
# profile environment pointed into the stage, so the engine's PRODUCTION default
# paths resolve inside the sandbox. Restored in finally: a gate that leaks a
# redirected APPDATA into the rest of the session would be worse than no gate.
# ---------------------------------------------------------------------------
function Invoke-AefosStagedEngine {
    param([string]$Engine, [string[]]$EngineArgs, [string]$LogPath)
    $saveProfile = $env:USERPROFILE
    $saveAppData = $env:APPDATA
    $saveLocal   = $env:LOCALAPPDATA
    try {
        $env:USERPROFILE  = $StageProfile
        $env:APPDATA      = $StageAppData
        $env:LOCALAPPDATA = $StageLocalAppData
        # Out-Host, not a bare pipeline: uncaptured pipeline output inside a FUNCTION
        # becomes that function's return value, so without it the caller would get
        # several thousand log lines with the exit code buried at the end.
        & $PowerShellHost -NoProfile -ExecutionPolicy Bypass -File $Engine @EngineArgs *>&1 |
            Tee-Object -FilePath $LogPath | Out-Host
        return $LASTEXITCODE
    } finally {
        $env:USERPROFILE  = $saveProfile
        $env:APPDATA      = $saveAppData
        $env:LOCALAPPDATA = $saveLocal
    }
}

# ---------------------------------------------------------------------------
# A realistic, really compilable third-party design-time package. Same fixture the
# F0/F2 probe uses: <UnitOutputDirectory> is the conventional lib\<cpu>-<os>, which
# is exactly the directory output lands in when the BuildMatrix redirect does NOT
# hold -- so it is also what the measurement is looking for.
# ---------------------------------------------------------------------------
function New-GateComponentPackage {
    param([string]$Dir, [string]$Name)
    if (Test-Path -LiteralPath $Dir) { Remove-Item -LiteralPath $Dir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $Dir | Out-Null
    $ident = ($Name -replace '[^A-Za-z0-9]', '')
    $unit  = 'AefosGatePkg' + $ident
    $body = @'
unit __UNIT__;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  TAefosGate__IDENT__ = class(TComponent)
  private
    FTag: string;
  published
    property GateTag: string read FTag write FTag;
  end;

procedure Register;

implementation

procedure Register;
begin
  RegisterComponents('AefosGate', [TAefosGate__IDENT__]);
end;

end.
'@
    $body = $body.Replace('__UNIT__', $unit).Replace('__IDENT__', $ident)
    [System.IO.File]::WriteAllText((Join-Path $Dir ($unit.ToLowerInvariant() + '.pas')), $body, (New-Object System.Text.UTF8Encoding($false)))

    $lpk = @'
<?xml version="1.0" encoding="UTF-8"?>
<CONFIG>
  <Package Version="5">
    <Name Value="__NAME__"/>
    <Type Value="RunAndDesignTime"/>
    <CompilerOptions>
      <Version Value="11"/>
      <SearchPaths>
        <UnitOutputDirectory Value="lib\$(TargetCPU)-$(TargetOS)"/>
      </SearchPaths>
    </CompilerOptions>
    <Description Value="Aefos gate fixture standing in for a real third-party component package"/>
    <Version Major="1"/>
    <Files Count="1">
      <Item1>
        <Filename Value="__FILE__"/>
        <HasRegisterProc Value="True"/>
        <UnitName Value="__UNIT__"/>
      </Item1>
    </Files>
    <RequiredPkgs Count="1">
      <Item1>
        <PackageName Value="LCL"/>
      </Item1>
    </RequiredPkgs>
    <UsageOptions>
      <UnitPath Value="$(PkgOutDir)"/>
    </UsageOptions>
    <PublishOptions>
      <Version Value="2"/>
    </PublishOptions>
  </Package>
</CONFIG>
'@
    $lpk = $lpk.Replace('__NAME__', $Name).Replace('__UNIT__', $unit).Replace('__FILE__', ($unit.ToLowerInvariant() + '.pas'))
    $lpkPath = Join-Path $Dir ($Name + '.lpk')
    [System.IO.File]::WriteAllText($lpkPath, $lpk, (New-Object System.Text.UTF8Encoding($false)))
    return $lpkPath
}

# ===========================================================================
# STATIC CHECKS -- cheap, always run, even in -VerifyOnly.
# ===========================================================================
Write-Head '-- Static checks on the shipped engines --'
$Asts = @{}
foreach ($engine in @($InstallEngine, $UninstallEngine, $LayoutLib)) {
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($engine, [ref]$tokens, [ref]$errors)
    $Asts[$engine] = $ast
    $n = @($errors).Count
    Add-Check -Id ('PARSE:' + (Split-Path -Leaf $engine)) -Ok ($n -eq 0) -Detail ("{0} parse error(s)" -f $n)
}

# The isolated pcp is computed in TWO places: Get-AefosIsolatedPcpPath in the F1
# seeder (which seeds the config there) and Get-AefosIsolatedInstallPcp in the
# layout library (which everything else reads). They must agree, or an install
# would seed one directory and an uninstall would remove another.
Add-Check -Id 'PCP-PATH-AGREES' -Ok (Test-SamePath (Get-AefosIsolatedPcpPath) (Get-AefosIsolatedInstallPcp)) `
    -Detail ("seeder says '{0}', layout says '{1}'" -f (Get-AefosIsolatedPcpPath), (Get-AefosIsolatedInstallPcp))

# Containment is only a property of the code if the code cannot write any other
# way. Every byte-writing call in the install engine must be one of the guarded
# helpers; a bare Copy-Item / Set-Content / Out-File / WriteAllText would be a hole.
$WriteCmds = @('Copy-Item', 'Move-Item', 'Set-Content', 'Add-Content', 'Out-File', 'New-ItemProperty')
$RawWrites = @()
foreach ($cmd in $Asts[$InstallEngine].FindAll({
        param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)) {
    $name = $cmd.GetCommandName()
    if ($null -eq $name) { continue }
    if ($WriteCmds -contains $name) { $RawWrites += ("{0} at line {1}" -f $name, $cmd.Extent.StartLineNumber) }
}
Add-Check -Id 'SRC-WRITES-GUARDED' -Ok ($RawWrites.Count -eq 0) `
    -Detail $(if ($RawWrites.Count) { "unguarded write(s) in the install engine: $($RawWrites -join '; ')" }
              else { 'the install engine writes only through Copy-AefosIsolatedPayload / Write-AefosSeedFile' })

# NO ELEVATION, in two halves. The empirical half (NO-ELEVATION, further down) can
# only be answered by a run that is not itself elevated. These two are structural
# and always answerable, and together they are what makes PrivilegesRequired=lowest
# a fact about the code rather than a hope.
#
# Half one: every production write root is inside the current user's profile. This
# is asked of the REAL environment, not the staged one, so it is the answer for the
# machine the installer will actually run on.
$ProdRoots = Get-AefosIsolatedWriteRoots -Pcp (Get-AefosIsolatedInstallPcp) -ShortcutDir (Get-AefosIsolatedShortcutDir)
$ProdOutside = @($ProdRoots | Where-Object { -not $_.PerUser })
Add-Check -Id 'NOADMIN-WRITE-ROOTS' -Ok ($ProdOutside.Count -eq 0) `
    -Detail $(if ($ProdOutside.Count) { "write root(s) outside the profile: $(@($ProdOutside | ForEach-Object { $_.Path }) -join '; ')" }
              else { ("all {0} production write root(s) are inside %USERPROFILE% -- no machine-wide location is written" -f $ProdRoots.Count) })

# Half two: neither engine carries any elevation surface at all. Machine-wide hives
# and directories, and the "ask for admin" verb, are what would silently put the
# UAC prompt back -- and with it the whole "setup elevated as ANOTHER account, so
# %LOCALAPPDATA% resolved to the admin's profile and the IDE was built against the
# wrong config" family of failures. Reading ProgramFiles to LOOK for the user's
# Lazarus is not on this list: it is a read, and it is how his IDE is found.
$AdminSurface = @(
    [pscustomobject]@{ Pattern = '-Verb\s+RunAs';        What = 'a request to relaunch elevated' },
    [pscustomobject]@{ Pattern = 'HKLM:';                What = 'a write to the machine-wide registry hive' },
    [pscustomobject]@{ Pattern = 'HKEY_LOCAL_MACHINE';   What = 'a write to the machine-wide registry hive' },
    [pscustomobject]@{ Pattern = '\$env:ProgramData';    What = 'a write to the machine-wide data directory' },
    [pscustomobject]@{ Pattern = '\$env:ALLUSERSPROFILE'; What = 'a write to the all-users profile' },
    [pscustomobject]@{ Pattern = 'CommonProgramFiles';   What = 'a write to a shared Program Files location' }
)
$Found = @()
foreach ($engine in @($InstallEngine, $UninstallEngine, $LayoutLib)) {
    $text = Get-Content -LiteralPath $engine -Raw
    foreach ($rule in $AdminSurface) {
        if ($text -match $rule.Pattern) { $Found += ("{0}: {1} ({2})" -f (Split-Path -Leaf $engine), $rule.Pattern, $rule.What) }
    }
}
Add-Check -Id 'NOADMIN-NO-SURFACE' -Ok ($Found.Count -eq 0) `
    -Detail $(if ($Found.Count) { ($Found -join '; ') }
              else { 'no elevation request and no machine-wide write target anywhere in the three engines' })

# The guards themselves, exercised rather than trusted. These run against real
# paths and cost milliseconds; they are the unit-level proof behind the two
# structural claims (never write outside, never delete the wrong thing).
$BadNames = @('aefos-helper.dll', '0-first.dll', 'addons', 'krypton.dll')
$LeakyNames = @($BadNames | Where-Object { Test-AefosIsolatedBinNameSafe -Name $_ })
Add-Check -Id 'GUARD-BIN-SORTORDER' -Ok ($LeakyNames.Count -eq 0) `
    -Detail $(if ($LeakyNames.Count) { "names that sort BEFORE lazarus.exe were accepted: $($LeakyNames -join ', ')" }
              else { 'names sorting before lazarus.exe are rejected (including our own aefos-* prefix)' })
$GoodNames = @('sqlite3.dll', 'libvterm.dll', 'WebView2Loader.dll', 'units', 'lazarus.exe')
$FalseAlarm = @($GoodNames | Where-Object { -not (Test-AefosIsolatedBinNameSafe -Name $_) })
Add-Check -Id 'GUARD-BIN-ACCEPTS' -Ok ($FalseAlarm.Count -eq 0) `
    -Detail $(if ($FalseAlarm.Count) { "wrongly rejected: $($FalseAlarm -join ', ')" }
              else { 'the three runtime DLLs and units\ all sort AFTER lazarus.exe (libvterm by one character: la < li)' })

# THE CONTAINMENT RULE BEHIND THE DESKTOP SHORTCUT, exercised before anything is
# installed. Under the redirected profile the engines must resolve the STAGED
# desktop; if they ever resolved the shell's real answer instead, this gate would
# be writing a shortcut on the maintainer's own desktop and deleting from it.
$SaveProfileForDesktop = $env:USERPROFILE
try {
    $env:USERPROFILE = $StageProfile
    $ResolvedDesktop = Get-AefosIsolatedDesktopDir
} finally {
    $env:USERPROFILE = $SaveProfileForDesktop
}
Add-Check -Id 'DESKTOP-IS-STAGED' -Ok ((Test-SamePath $ResolvedDesktop $StageDesktop) -and
                                       (-not (Test-SamePath $ResolvedDesktop $RealDesktopDir))) `
    -Detail ("with USERPROFILE redirected, Get-AefosIsolatedDesktopDir returns '{0}' (real desktop: '{1}')" -f $ResolvedDesktop, $RealDesktopDir)
# And the other half of the same rule: on a REAL profile it must NOT fall back to
# <profile>\Desktop when the shell says the desktop was relocated (OneDrive's Known
# Folder Move) - otherwise the icon lands in a folder the user never sees.
$ProdDesktop = Get-AefosIsolatedDesktopDir
Add-Check -Id 'DESKTOP-IS-SHELLS' -Ok ((-not [string]::IsNullOrWhiteSpace($ProdDesktop)) -and
                                       ((Test-SamePath $ProdDesktop $RealDesktopDir) -or
                                        [string]::IsNullOrWhiteSpace($RealDesktopDir))) `
    -Detail ("on the real profile it returns '{0}', which is the folder the shell calls the desktop" -f $ProdDesktop)

$Sacred = @(
    [pscustomobject]@{ Path = 'C:\';                                     What = 'a drive root' },
    [pscustomobject]@{ Path = $env:USERPROFILE;                          What = 'the profile root' },
    [pscustomobject]@{ Path = (Join-Path $env:APPDATA 'Aefos');          What = 'the shared brain' },
    [pscustomobject]@{ Path = (Join-Path $env:APPDATA 'Aefos\sessions'); What = 'inside the shared brain' },
    [pscustomobject]@{ Path = (Join-Path $env:LOCALAPPDATA 'lazarus');   What = 'the user own Lazarus config' },
    [pscustomobject]@{ Path = (Join-Path $env:LOCALAPPDATA 'Aefos');     What = 'the PARENT of our install' },
    [pscustomobject]@{ Path = $env:TEMP;                                 What = 'an unrelated directory' }
)
$Accepted = @()
foreach ($s in $Sacred) {
    if ([string]::IsNullOrWhiteSpace((Test-AefosIsolatedRemovable -Path $s.Path -LazarusDir $LazarusSource))) {
        $Accepted += ("{0} ({1})" -f $s.Path, $s.What)
    }
}
Add-Check -Id 'GUARD-REMOVE-REFUSES' -Ok ($Accepted.Count -eq 0) `
    -Detail $(if ($Accepted.Count) { "the uninstall guard would have deleted: $($Accepted -join '; ')" }
              else { ("{0} path(s) that are not ours are refused, including the shared brain and the parent of our own directory" -f $Sacred.Count) })

# ===========================================================================
# STAGE + PLANT + ROUND-TRIP
# ===========================================================================
$Snap0File = Join-Path $StageMeta 'snap0.tsv'
$Snap1File = Join-Path $StageMeta 'snap1.tsv'

# Every scope the gate watches on the user's side, in one place: name, root, and
# whether a difference there is a defect (all of them are).
function Get-UserScopes {
    return @(
        [pscustomobject]@{ Id = 'LAZ';    Scope = 'Laz';   Root = $StageLaz;        Exclude = ''
            What = "the user's Lazarus tree" }
        [pscustomobject]@{ Id = 'PCP';    Scope = 'Pcp';   Root = $StageUserPcp;    Exclude = ''
            What = "the user's Lazarus configuration" }
        [pscustomobject]@{ Id = 'THIRD';  Scope = 'Pcp';   Root = $StageThird;      Exclude = ''
            What = "the user's own component folder" }
        [pscustomobject]@{ Id = 'BRAIN';  Scope = 'Pcp';   Root = $StageBrain;      Exclude = ''
            What = 'the shared Aefos brain (co-owned with the RAD Studio edition)' }
        [pscustomobject]@{ Id = 'SIBLING'; Scope = 'Pcp';  Root = $StageLocalAefos; Exclude = $StageOurPcp
            What = 'everything in %LOCALAPPDATA%\Aefos that is NOT our install' }
    )
}

function New-Snapshot {
    $acc = @{}
    foreach ($s in (Get-UserScopes)) {
        $acc[$s.Id] = New-TreeFingerprint -Root $s.Root -Scope $s.Scope -ExcludeDir $s.Exclude
    }
    return $acc
}

function Save-Snapshot {
    param($Snapshot, [string]$Path)
    # One file per snapshot, scope-tagged: five separate TSVs would be five chances
    # for one of them to go missing between a -KeepStage run and a -VerifyOnly one.
    $sb = New-Object System.Text.StringBuilder
    foreach ($key in $Snapshot.Keys) {
        foreach ($r in $Snapshot[$key]) {
            [void]$sb.AppendLine(("{0}`t{1}`t{2}`t{3}`t{4}" -f $key, $r.rel, $r.len, $r.mt, $r.sha))
        }
    }
    [System.IO.File]::WriteAllText($Path, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
}

function Import-Snapshot {
    param([string]$Path)
    $acc = @{}
    foreach ($s in (Get-UserScopes)) { $acc[$s.Id] = New-Object System.Collections.Generic.List[object] }
    foreach ($line in [System.IO.File]::ReadAllLines($Path)) {
        if ([string]::IsNullOrEmpty($line)) { continue }
        $parts = $line -split "`t", 5
        if (-not $acc.ContainsKey($parts[0])) { $acc[$parts[0]] = New-Object System.Collections.Generic.List[object] }
        $acc[$parts[0]].Add([pscustomobject]@{ rel = $parts[1]; len = [int64]$parts[2]; mt = $parts[3]; sha = $parts[4] })
    }
    return $acc
}

$InstallExit = 0
$UninstallExit = 0
$UninstallExit2 = 0
$InstallLog = Join-Path $StageMeta 'install.log'
# The second run (the same engine, this time with -DesktopShortcut) keeps its own
# transcript: one file overwritten twice would lose the evidence of the first run,
# and the two together are what the WROTE:/link checks below are judged on.
$InstallLog2 = Join-Path $StageMeta 'install-desktop.log'

if (-not $VerifyOnly) {

    # -- preflight on the source tree ---------------------------------------
    foreach ($needed in @('lazbuild.exe', 'lazarus.exe')) {
        $p = Join-Path $LazarusSource $needed
        if (-not (Test-Path -LiteralPath $p)) {
            throw @"
'$LazarusSource' is not a usable Lazarus tree: '$needed' is missing.
This gate needs a DISPOSABLE Lazarus (it gets copied and built against).
Pass -LazarusSource <path to a throwaway Lazarus install>.
"@
        }
    }

    if (Test-Path -LiteralPath $StageRoot) { Remove-Item -LiteralPath $StageRoot -Recurse -Force }
    New-Item -ItemType Directory -Force -Path @(
        $StageRoot, $StageThird, $StageUserPcp, $StageLocalAefos, $StageBrain,
        $StageStartMenu, $StageDesktop, $StageUserBuildPcp, $StageMeta,
        (Join-Path $StageBrain 'bin')) | Out-Null

    # -- 1. stage a disposable Lazarus --------------------------------------
    Write-Head '-- 1. Staging a disposable Lazarus (copy; the source is only read) --'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    # Residue of a PREVIOUS Aefos experiment is stripped from the COPY so the
    # baseline is an Aefos-free IDE. robocopy /XF takes EITHER a full path OR a
    # wildcard per entry, never both in one ("Invalid Parameter" + exit 16).
    #
    # The three runtime DLLs are on this list for a reason that cost a full gate
    # run: the sandbox tree still carried them from the IN-PLACE installs it was
    # used for, so DLLS-NOT-BESIDE-HIS reported "we dropped three DLLs in his
    # folder" for files that were there before the gate started. A baseline that
    # already contains our residue cannot measure our residue. (The in-place gate
    # excludes exactly these three, for exactly this reason.)
    $xf = @(
        'lazarus-aefos-backup-*.exe',
        (Join-Path $LazarusSource 'aefos-laz-buildide.log'),
        (Join-Path $LazarusSource 'AEFOS-UNINSTALL-README.txt'),
        (Join-Path $LazarusSource 'environmentoptions.xml'),
        (Join-Path $LazarusSource 'sqlite3.dll'),
        (Join-Path $LazarusSource 'libvterm.dll'),
        (Join-Path $LazarusSource 'WebView2Loader.dll')
    )
    $rcArgs = @($LazarusSource, $StageLaz, '/MIR', '/MT:16', '/NFL', '/NDL', '/NJH', '/NJS', '/NP', '/R:1', '/W:1', '/XF') + $xf
    & robocopy.exe @rcArgs | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed staging the Lazarus tree (exit $LASTEXITCODE)." }
    $sw.Stop()
    Write-Ok ("staged in {0:N0}s -> {1}" -f $sw.Elapsed.TotalSeconds, $StageLaz)

    $TreeInfo = Get-AefosLazarusTreeInfo -LazarusDir $StageLaz
    Write-Host ("lazarus version: {0}   fpc: {1}" -f $TreeInfo.Version, $TreeInfo.FpcVersion)

    # -- 2. plant the user's world ------------------------------------------
    Write-Head '-- 2. Planting the user world (components, config, shared brain) --'

    # His components: one INSIDE his Lazarus tree (where Online Package Manager
    # drops them) and two in a folder of his own. Both placements matter: the first
    # decides "we do not modify your IDE", the second decides whether we scribble
    # in his source folders.
    $Planted = @()
    $Planted += [pscustomobject]@{ Name = 'rxtools'
        Lpk = (New-GateComponentPackage -Dir (Join-Path $StageLaz 'components\rxtools') -Name 'rxtools')
        Where = 'inside his Lazarus tree' }
    $Planted += [pscustomobject]@{ Name = 'MetaDarkStyle'
        Lpk = (New-GateComponentPackage -Dir (Join-Path $StageThird 'MetaDarkStyle') -Name 'MetaDarkStyle')
        Where = 'his own folder' }
    $Planted += [pscustomobject]@{ Name = 'virtualtreeview_package'
        Lpk = (New-GateComponentPackage -Dir (Join-Path $StageThird 'virtualtreeview') -Name 'virtualtreeview_package')
        Where = 'his own folder' }
    foreach ($p in $Planted) { Write-Host ("  planted {0,-26} {1}  ({2})" -f $p.Name, $p.Lpk, $p.Where) }

    # His environmentoptions.xml, with real preferences that must survive us.
    $userEnv = @"
<?xml version="1.0" encoding="UTF-8"?>
<CONFIG>
  <EnvironmentOptions>
    <Version Value="110" Lazarus="$($TreeInfo.Version)"/>
    <LazarusDirectory Value="$($StageLaz.TrimEnd('\'))"/>
    <CompilerFilename Value="`$(Lazarusdir)\fpc\$($TreeInfo.FpcVersion)\bin\i386-win32\fpc.exe"/>
    <FPCSourceDirectory Value="`$(LazarusDir)\fpc\`$(FPCVer)\source"/>
    <MakeFilename Value="`$(Lazarusdir)\fpc\$($TreeInfo.FpcVersion)\bin\i386-win32\make.exe"/>
    <TestBuildDirectory Value="$($StageRoot.TrimEnd('\'))\his-testbuild\"/>
    <CheckDiskChangesWithLoading Value="False"/>
    <Desktop>
      <ObjectInspectorOptions>
        <GridBackgroundColor Value="16777215"/>
      </ObjectInspectorOptions>
    </Desktop>
    <Language ID="pt_BR"/>
  </EnvironmentOptions>
</CONFIG>
"@
    [System.IO.File]::WriteAllText((Join-Path $StageUserPcp 'environmentoptions.xml'), $userEnv, (New-Object System.Text.UTF8Encoding($false)))
    foreach ($inert in @('editoroptions.xml', 'codetoolsoptions.xml', 'inputhistory.xml')) {
        $body = "<?xml version=""1.0"" encoding=""UTF-8""?>`r`n<CONFIG>`r`n  <UserData Value=""planted-by-isolated-gate""/>`r`n</CONFIG>`r`n"
        [System.IO.File]::WriteAllText((Join-Path $StageUserPcp $inert), $body, (New-Object System.Text.UTF8Encoding($false)))
    }

    # The SHARED BRAIN, with the files the Delphi edition co-owns. Nothing in an
    # isolated install or uninstall may touch any of them.
    foreach ($pair in @(
        @{ Path = (Join-Path $StageBrain 'memory.md');       Body = "# Aefos memory`r`nplanted-by-isolated-gate`r`n" },
        @{ Path = (Join-Path $StageBrain 'config.json');     Body = "{ ""planted"": ""isolated-gate"" }`r`n" },
        @{ Path = (Join-Path $StageBrain 'models.json');     Body = "[]`r`n" },
        @{ Path = (Join-Path $StageBrain 'mcp-bridge.ps1');  Body = "# planted-by-isolated-gate`r`n" },
        @{ Path = (Join-Path $StageBrain 'aefos.db');        Body = "SQLite format 3 (planted)`r`n" },
        @{ Path = (Join-Path $StageBrain 'bin\aefos.exe');   Body = "MZ (planted addon manager)`r`n" })) {
        [System.IO.File]::WriteAllText($pair.Path, $pair.Body, (New-Object System.Text.UTF8Encoding($false)))
    }
    # The decoy for the one catastrophic slip: removing the PARENT (\Aefos) instead
    # of the child (\Aefos\lazarus). This file has nothing to do with Lazarus and
    # must be here at the end of the run.
    [System.IO.File]::WriteAllText((Join-Path $StageLocalAefos 'mcp-bridge.ps1'),
        "# planted-by-isolated-gate: a sibling of our install that must survive`r`n",
        (New-Object System.Text.UTF8Encoding($false)))
    Write-Host '  planted the shared brain + a sibling decoy beside our install directory'

    # A PREEXISTING third-party sqlite3.dll beside HIS lazarus.exe. Keeping one
    # there is what every Lazarus SQLdb tutorial tells a user to do, so this is not
    # contrived: it is a file he owns, sitting exactly where the OLD install engine
    # dropped one of ours -- it overwrote his bytes and the uninstall then deleted
    # the result, so he handed us a working DLL and got back nothing. The isolated
    # engine never goes near his folder; USER-FILE-SQLITE is what keeps that true.
    $ForeignSqlite = Join-Path $StageLaz 'sqlite3.dll'
    $foreignBytes = New-Object byte[] 65536
    (New-Object System.Random(20260727)).NextBytes($foreignBytes)
    [System.IO.File]::WriteAllBytes($ForeignSqlite, $foreignBytes)
    $ForeignSha = Get-Sha256 -Path $ForeignSqlite
    Set-Content -LiteralPath (Join-Path $StageMeta 'foreign-sqlite.sha') -Value $ForeignSha -Encoding Ascii
    Write-Host '  planted a foreign (non-Aefos) sqlite3.dll beside his lazarus.exe'

    # HIS desktop shortcut. This is not a contrived fixture: the maintainer's own
    # desktop carries exactly this file (lazarus.lnk -> his lazarus.exe), and it is
    # the reason our uninstall may only ever delete .lnk files by OUR EXACT NAME.
    # Written through the same COM the engines use, so it is a real shortcut and not
    # a text file pretending to be one.
    $shell = New-Object -ComObject WScript.Shell
    try {
        $hisLink = $shell.CreateShortcut($StageUserDesktopLnk)
        $hisLink.TargetPath       = (Join-Path $StageLaz 'lazarus.exe')
        $hisLink.WorkingDirectory = $StageLaz
        $hisLink.Description      = 'The user OWN Lazarus - planted by the isolated gate; nothing of ours may touch it'
        $hisLink.Save()
    } finally {
        [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
    }
    $UserLnkSha = Get-Sha256 -Path $StageUserDesktopLnk
    Set-Content -LiteralPath (Join-Path $StageMeta 'user-desktop-lnk.sha') -Value $UserLnkSha -Encoding Ascii
    Write-Host '  planted HIS OWN lazarus.lnk on the staged desktop (it must survive both directions)'

    # -- 3. HIS IDE compiles his own packages once --------------------------
    # Without this the fixture is a user whose packages have NEVER been compiled,
    # and Lazarus generates the "do not edit" package main unit in the package's own
    # folder on the FIRST compile -- by whoever compiles first. That write would be
    # charged to us, when in truth his own IDE does exactly the same thing. So the
    # baseline is the realistic one: a user whose components are really installed.
    # It runs through HIS pcp, so his packagefiles.xml is the real thing lazbuild
    # writes, not a hand-made fixture.
    Write-Head '-- 3. His own IDE compiles his own packages (establishing the baseline) --'
    $StageLazBuild = Join-Path $StageLaz 'lazbuild.exe'
    foreach ($p in $Planted) {
        & $StageLazBuild "--pcp=$StageUserPcp" "--lazarusdir=$StageLaz" --add-package-link "$($p.Lpk)" *>&1 | Out-Null
    }
    $userPkgLog = Join-Path $StageMeta 'his-compiles.log'
    foreach ($p in $Planted) {
        & $StageLazBuild "--pcp=$StageUserPcp" "--lazarusdir=$StageLaz" "$($p.Lpk)" *>&1 |
            Tee-Object -FilePath $userPkgLog -Append | Out-Null
        Add-Check -Id ('HISBUILD-' + $p.Name) -Ok ($LASTEXITCODE -eq 0) `
            -Detail ("his own 'lazbuild {0}.lpk' exits {1}" -f $p.Name, $LASTEXITCODE)
    }

    # His IDE install list: these three are installed in HIS IDE. Written after his
    # compiles so it is the fixture and not something lazbuild rewrote.
    $mb = New-Object System.Text.StringBuilder
    [void]$mb.AppendLine('<?xml version="1.0" encoding="UTF-8"?>')
    [void]$mb.AppendLine('<CONFIG>')
    [void]$mb.AppendLine('  <MiscellaneousOptions>')
    [void]$mb.AppendLine('    <Version Value="3"/>')
    [void]$mb.AppendLine('    <BuildLazarusOptions>')
    [void]$mb.AppendLine('      <Profiles Count="1">')
    [void]$mb.AppendLine('        <Profile0 Name="IDE normal">')
    [void]$mb.AppendLine('          <LCLPlatform Value="win32"/>')
    [void]$mb.AppendLine('          <IdeBuildMode Value="Build"/>')
    [void]$mb.AppendLine('        </Profile0>')
    [void]$mb.AppendLine('      </Profiles>')
    [void]$mb.AppendLine(('      <StaticAutoInstallPackages Count="{0}">' -f @($Planted).Count))
    $ix = 0
    foreach ($p in $Planted) {
        $ix++
        [void]$mb.AppendLine(('        <Item{0} Value="{1}"/>' -f $ix, $p.Name))
    }
    [void]$mb.AppendLine('      </StaticAutoInstallPackages>')
    [void]$mb.AppendLine('    </BuildLazarusOptions>')
    [void]$mb.AppendLine('  </MiscellaneousOptions>')
    [void]$mb.AppendLine('</CONFIG>')
    [System.IO.File]::WriteAllText((Join-Path $StageUserPcp 'miscellaneousoptions.xml'), $mb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
    Write-Ok ("his install list: {0}" -f (@($Planted | ForEach-Object { $_.Name }) -join ', '))

    # -- 4. SNAPSHOT 0 -------------------------------------------------------
    Write-Head '-- 4. SNAPSHOT 0 (before anything of ours) --'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $Snap0 = New-Snapshot
    $sw.Stop()
    Save-Snapshot -Snapshot $Snap0 -Path $Snap0File
    foreach ($s in (Get-UserScopes)) {
        Write-Host ("  {0,-8} {1,7:N0} file(s)  {2}" -f $s.Id, @($Snap0[$s.Id]).Count, $s.Root)
    }
    Write-Ok ("fingerprinted in {0:N0}s" -f $sw.Elapsed.TotalSeconds)
    $UserExeSha0 = Get-Sha256 -Path (Join-Path $StageLaz 'lazarus.exe')

    # -- 5. INSTALL ----------------------------------------------------------
    Write-Head '-- 5. INSTALL (the shipped isolated engine, production defaults) --'
    # Only -LazarusDir and -SourceRoot are passed. The target pcp, the user config
    # and the Start-menu folder all come from the engine's OWN defaults, resolved
    # against the redirected profile -- so the defaults are what is under test.
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $installArgs = @('-LazarusDir', $StageLaz, '-SourceRoot', $SourceRoot)
    if ($NoImport) { $installArgs += '-NoImport' }
    $InstallExit = Invoke-AefosStagedEngine -Engine $InstallEngine -EngineArgs $installArgs -LogPath $InstallLog
    $sw.Stop()
    Write-Host ("install engine exit={0} in {1:N0}s" -f $InstallExit, $sw.Elapsed.TotalSeconds)
    Add-Check -Id 'INSTALL-EXIT' -Ok ($InstallExit -eq 0) -Detail ("aefos-laz-install-isolated.ps1 exit {0}" -f $InstallExit)
    if ($InstallExit -ne 0) {
        Write-Bad 'The install engine failed; the round-trip cannot be judged. See the log above.'
        if (-not $KeepStage) { Remove-Item -LiteralPath $StageRoot -Recurse -Force -ErrorAction SilentlyContinue }
        exit 2
    }

    # -- 5b. THE BOX UNTICKED: no desktop shortcut ---------------------------
    # The run above passed NO -DesktopShortcut, which is exactly what the installer
    # sends when the user unticks the box. A user who says no must get no icon -
    # a default that ignores the answer is worse than having no option at all.
    Add-Check -Id 'DESKTOP-OFF-NO-LNK' -Ok (-not (Test-Path -LiteralPath $StageDesktopLnk)) `
        -Detail $(if (Test-Path -LiteralPath $StageDesktopLnk) { "a desktop shortcut was created ANYWAY: $StageDesktopLnk" }
                  else { 'without -DesktopShortcut the engine creates the Start-menu entry only' })
    Add-Check -Id 'DESKTOP-OFF-HIS-LNK' -Ok ((Test-Path -LiteralPath $StageUserDesktopLnk) -and
                                             ((Get-Sha256 -Path $StageUserDesktopLnk) -eq $UserLnkSha)) `
        -Detail "his own lazarus.lnk is byte-identical after an install that did not ask for a desktop icon"

    # -- 5c. THE BOX TICKED: install again, this time with -DesktopShortcut --
    # A SECOND real run of the shipped engine, not a simulation: the two answers to
    # one wizard checkbox are two different behaviours of the same engine, and the
    # only honest way to measure the second one is to run it. It is also the
    # repair/upgrade path (Inno re-runs the engine over an existing install), so the
    # second run has to be safe anyway - and here it is measured.
    Write-Head '-- 5c. INSTALL AGAIN, with the desktop shortcut asked for --'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $InstallExit = Invoke-AefosStagedEngine -Engine $InstallEngine `
        -EngineArgs ($installArgs + '-DesktopShortcut') -LogPath $InstallLog2
    $sw.Stop()
    Write-Host ("install engine (-DesktopShortcut) exit={0} in {1:N0}s" -f $InstallExit, $sw.Elapsed.TotalSeconds)
    Add-Check -Id 'REINSTALL-EXIT' -Ok ($InstallExit -eq 0) `
        -Detail ("a second install over the existing one (the repair path), with -DesktopShortcut, exits {0}" -f $InstallExit)
    if ($InstallExit -ne 0) {
        Write-Bad 'The second install engine run failed; the round-trip cannot be judged. See the log above.'
        if (-not $KeepStage) { Remove-Item -LiteralPath $StageRoot -Recurse -Force -ErrorAction SilentlyContinue }
        exit 2
    }

    # -- 6. SNAPSHOT 1 + everything about the INSTALLED state ---------------
    Write-Head '-- 6. SNAPSHOT 1 (after the install) --'
    $Snap1 = New-Snapshot
    Save-Snapshot -Snapshot $Snap1 -Path $Snap1File

    if ($Sabotage -contains 'BinSortOrder') {
        $planted = Join-Path (Join-Path $StageOurPcp 'bin') 'aaa-aefos-sabotage.dll'
        Set-Content -LiteralPath $planted -Value 'sabotage: sorts before lazarus.exe' -Encoding Ascii
        Write-Warn "  injected: $planted"
    }

    Write-Head '-- 7. The installed layout --'
    $OurBin = Join-Path $StageOurPcp 'bin'
    $OurExe = Join-Path $OurBin 'lazarus.exe'
    Add-Check -Id 'IDE-PRODUCED' -Ok (Test-Path -LiteralPath $OurExe) -Detail $OurExe

    $linked = $false
    if (Test-Path -LiteralPath $OurExe) {
        $staticInc = Join-Path $StageOurPcp 'staticpackages.inc'
        $linked = (Test-Path -LiteralPath $staticInc) -and
                  ((Get-Content -LiteralPath $staticInc -Raw) -match [Regex]::Escape($PkgName)) -and
                  (Select-String -Path $OurExe -Pattern $PkgName -SimpleMatch -Quiet)
    }
    Add-Check -Id 'AEFOS-LINKED' -Ok $linked -Detail "staticpackages.inc names $PkgName and the exe carries the string"

    # HIS components must really be IN the IDE. This check exists because the first
    # full run of this gate found that they never were: the import engine registered
    # its package links BEFORE seeding the pcp, lazbuild exits 7 on an unseeded pcp
    # and writes nothing, every link was lost, and the automatic fallback then
    # produced a perfectly working IDE with none of his packages in it -- an honest
    # report, a green install, and the feature silently not running. A fallback that
    # looks like success is the failure mode this check exists to make impossible.
    $staticTxt = ''
    $staticIncPath = Join-Path $StageOurPcp 'staticpackages.inc'
    if (Test-Path -LiteralPath $staticIncPath) { $staticTxt = Get-Content -LiteralPath $staticIncPath -Raw }
    $notInIde = @($Planted | Where-Object { $staticTxt -notmatch [Regex]::Escape($_.Name) } | ForEach-Object { $_.Name })
    Add-Check -Id 'COMPONENTS-IMPORTED' -Ok ($notInIde.Count -eq 0) `
        -Detail $(if ($notInIde.Count) { ("{0} of his {1} component package(s) are NOT in the Aefos IDE: {2}" -f $notInIde.Count, @($Planted).Count, ($notInIde -join ', ')) }
                  else { ("all {0} of his component packages are statically linked into the Aefos IDE" -f @($Planted).Count) })

    # And the engine must not have had to work around a lost link to get there.
    $LinkFails = @(@(Get-Content -LiteralPath $InstallLog -ErrorAction SilentlyContinue) +
                   @(Get-Content -LiteralPath $InstallLog2 -ErrorAction SilentlyContinue) |
                   Where-Object { $_ -match 'link FAIL:' })
    Add-Check -Id 'LINKS-LANDED' -Ok ($LinkFails.Count -eq 0) `
        -Detail $(if ($LinkFails.Count) { ($LinkFails -join ' | ') } else { 'every package link the install needed was registered in our pcp' })

    # The three DLLs: beside OUR exe, and NOT beside his. That second half is the
    # whole point -- in the in-place model these three overwrote files in his folder.
    #
    # Judged BY CONTENT, not by name. A file called sqlite3.dll beside his exe is
    # not evidence of anything (he is entitled to keep his own, and the fixture
    # plants one); a file beside his exe whose BYTES are ours is proof we wrote
    # there. So each payload DLL is hashed and looked for, by hash, in his folder.
    $DllsHere = @()
    $DllsThere = @()
    foreach ($dll in (Get-AefosIsolatedPayloadDlls -SourceRoot $SourceRoot)) {
        $ourCopy = Join-Path $OurBin $dll.Name
        if (Test-Path -LiteralPath $ourCopy) { $DllsHere += $dll.Name }
        $hisCopy = Join-Path $StageLaz $dll.Name
        if ((Test-Path -LiteralPath $ourCopy) -and (Test-Path -LiteralPath $hisCopy)) {
            if ((Get-Sha256 -Path $hisCopy) -eq (Get-Sha256 -Path $ourCopy)) { $DllsThere += $dll.Name }
        }
    }
    Add-Check -Id 'DLLS-BESIDE-OURS' -Ok ($DllsHere.Count -eq 3) `
        -Detail ("{0}/3 runtime DLL(s) in <ourpcp>\bin: {1}" -f $DllsHere.Count, ($DllsHere -join ', '))
    Add-Check -Id 'DLLS-NOT-BESIDE-HIS' -Ok ($DllsThere.Count -eq 0) `
        -Detail $(if ($DllsThere.Count) { "OUR bytes found beside HIS lazarus.exe: $($DllsThere -join ', ')" }
                  else { 'no file beside his lazarus.exe carries the bytes of one of our runtime DLLs' })

    # THE invariant: ide\main.pp DeleteDirectory(<pcp>\bin) walks in name order and
    # stops at the locked exe, so anything sorting before lazarus.exe is already
    # gone when it stops.
    $BinRisk = Get-AefosIsolatedBinRisk -BinDir $OurBin
    Add-Check -Id 'BIN-SORT-INVARIANT' -Ok ($BinRisk.Count -eq 0) `
        -Detail ("{0} entry(ies) in <pcp>\bin sort BEFORE lazarus.exe" -f $BinRisk.Count)
    foreach ($r in $BinRisk) { Write-Bad ("         {0} ({1}) -- {2}" -f $r.Name, $r.Kind, $r.Reason) }
    Add-Check -Id 'BIN-NO-OLD-EXE' -Ok (-not (Test-Path -LiteralPath (Join-Path $OurBin 'lazarus.old.exe'))) `
        -Detail 'the rolled-aside lazarus.old.exe (20.9 MB per rebuild) is not left behind'

    # "Justify every file that leaves the build" as an executable check.
    $Undeclared = Get-AefosIsolatedUndeclared -Pcp $StageOurPcp
    Add-Check -Id 'LAYOUT-DECLARED' -Ok ($Undeclared.Count -eq 0) `
        -Detail $(if ($Undeclared.Count) { ("{0} undeclared entry(ies): {1}" -f $Undeclared.Count, (@($Undeclared | ForEach-Object { $_.Scope + ':' + $_.Name }) -join ', ')) }
                  else { 'every entry of the install is declared, with a reason, in aefos-laz-isolated-layout.ps1' })
    $MissingReq = Get-AefosIsolatedMissingRequired -Pcp $StageOurPcp
    Add-Check -Id 'LAYOUT-COMPLETE' -Ok ($MissingReq.Count -eq 0) `
        -Detail $(if ($MissingReq.Count) { "missing required part(s): $($MissingReq -join ', ')" } else { 'every required part of the layout is present' })

    # The stamp, which slice F6 will read to notice his Lazarus moved on.
    $StampPath = Join-Path $StageOurPcp 'aefos-ide.json'
    $stampOk = $false
    $stampDetail = 'aefos-ide.json is missing'
    if (Test-Path -LiteralPath $StampPath) {
        try {
            $stampObj = Get-Content -LiteralPath $StampPath -Raw | ConvertFrom-Json
            $stampOk = ($stampObj.lazarusVersion -eq $TreeInfo.Version) -and (Test-SamePath $stampObj.lazarusDir $StageLaz)
            $stampDetail = ("built against Lazarus {0} at {1}" -f $stampObj.lazarusVersion, $stampObj.lazarusDir)
        } catch {
            $stampDetail = 'aefos-ide.json is not readable JSON'
        }
    }
    Add-Check -Id 'STAMP-WRITTEN' -Ok $stampOk -Detail $stampDetail

    # The shortcut, read back through the same COM the engine wrote it with.
    $lnkOk = $false
    $lnkDetail = 'no shortcut at ' + $StageShortcut
    # Its icon is a separate question, and a separate check: our exe and his are
    # both lazarus.exe carrying HIS MAINICON, so an entry with no IconLocation is
    # indistinguishable from his in the shell. It must point at a real .ico that
    # the payload actually ships.
    $iconOk = $false
    $iconDetail = 'not evaluated: no shortcut'
    if (Test-Path -LiteralPath $StageShortcut) {
        $shell = New-Object -ComObject WScript.Shell
        try {
            $link = $shell.CreateShortcut($StageShortcut)
            $lnkOk = (Test-SamePath $link.TargetPath $OurExe) -and
                     ($link.Arguments -like ('*--pcp="' + $StageOurPcp + '"*')) -and
                     ($link.Arguments -like ('*--scp="' + $StageUserPcp + '"*'))
            $lnkDetail = ("target={0} args={1}" -f $link.TargetPath, $link.Arguments)
            $iconDetail = ("IconLocation={0}" -f $link.IconLocation)
            # IconLocation is '<path>,<index>' - cut the index off the right.
            $iconPath = $link.IconLocation
            if ($iconPath -match '^(?<file>.+),\s*-?\d+\s*$') { $iconPath = $Matches['file'] }
            $iconOk = (-not [string]::IsNullOrWhiteSpace($iconPath)) -and
                      (Test-Path -LiteralPath $iconPath) -and
                      ([System.IO.Path]::GetFileName($iconPath) -ieq $Script:AefosIsolatedIconFileName)
        } finally {
            [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
        }
    }
    Add-Check -Id 'SHORTCUT-CREATED' -Ok $lnkOk -Detail $lnkDetail
    Add-Check -Id 'SHORTCUT-ICON' -Ok $iconOk -Detail $iconDetail

    # THE DESKTOP ENTRY. Same three questions asked of the Start-menu one, because
    # the promise is that they are ONE shortcut shown in two places: same target,
    # same --pcp/--scp arguments (a desktop icon that opened the IDE with a
    # different config would be a second product), and the same Aefos icon - which
    # on the desktop matters even more, since his lazarus.lnk sits right beside it
    # and both exes are called lazarus.exe.
    $deskOk = $false
    $deskDetail = 'no desktop shortcut at ' + $StageDesktopLnk
    $deskIconOk = $false
    $deskIconDetail = 'not evaluated: no desktop shortcut'
    if (Test-Path -LiteralPath $StageDesktopLnk) {
        $shell = New-Object -ComObject WScript.Shell
        try {
            $link = $shell.CreateShortcut($StageDesktopLnk)
            $deskOk = (Test-SamePath $link.TargetPath $OurExe) -and
                      ($link.Arguments -like ('*--pcp="' + $StageOurPcp + '"*')) -and
                      ($link.Arguments -like ('*--scp="' + $StageUserPcp + '"*'))
            $deskDetail = ("target={0} args={1}" -f $link.TargetPath, $link.Arguments)
            $deskIconDetail = ("IconLocation={0}" -f $link.IconLocation)
            $deskIconPath = $link.IconLocation
            if ($deskIconPath -match '^(?<file>.+),\s*-?\d+\s*$') { $deskIconPath = $Matches['file'] }
            $deskIconOk = (-not [string]::IsNullOrWhiteSpace($deskIconPath)) -and
                          (Test-Path -LiteralPath $deskIconPath) -and
                          ([System.IO.Path]::GetFileName($deskIconPath) -ieq $Script:AefosIsolatedIconFileName)
        } finally {
            [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
        }
    }
    Add-Check -Id 'DESKTOP-LNK-CREATED' -Ok $deskOk -Detail $deskDetail
    Add-Check -Id 'DESKTOP-LNK-ICON' -Ok $deskIconOk -Detail $deskIconDetail
    # It landed on the STAGED desktop and nowhere else. Belt and braces with
    # DESKTOP-IS-STAGED: that one proves the rule, this one proves the run obeyed it.
    Add-Check -Id 'DESKTOP-LNK-CONTAINED' -Ok (Test-AefosIsolatedPathUnder -Child $StageDesktopLnk -Parent $StageProfile) `
        -Detail ("the desktop entry is inside the staged profile: {0}" -f $StageDesktopLnk)

    # No elevation. Two halves: the engine must not have been running elevated, and
    # every path it wrote must be inside the profile.
    $elevated = $false
    try {
        $identity  = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
        $elevated = $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { }
    if ($elevated) {
        Add-Skip -Id 'NO-ELEVATION' -Why 'this gate is itself running ELEVATED, so "the install works without admin" cannot be proven here. Re-run from a normal (non-elevated) console to get this check back.'
    } else {
        Add-Check -Id 'NO-ELEVATION' -Ok $true -Detail 'the whole install ran in a NON-elevated process'
    }

    # Every explicit write the engine announced must be inside our install or be the
    # one shortcut. The engine prints these; parsing its own log is deliberate --
    # the claim is checked against what it SAID it did, not against what we assume.
    $Wrote = @()
    foreach ($line in (@(Get-Content -LiteralPath $InstallLog -ErrorAction SilentlyContinue) +
                       @(Get-Content -LiteralPath $InstallLog2 -ErrorAction SilentlyContinue))) {
        if ($line -match '^WROTE:\s*(.+?)\s*$') { $Wrote += $Matches[1] }
    }
    # Three destinations are legitimate and there is no fourth: inside our own
    # install, the Start-menu entry, and the desktop entry the user asked for.
    $Escaped = @($Wrote | Where-Object {
        (-not (Test-AefosIsolatedPathUnder -Child $_ -Parent $StageOurPcp)) -and
        (-not (Test-SamePath $_ $StageShortcut)) -and
        (-not (Test-SamePath $_ $StageDesktopLnk))
    })
    Add-Check -Id 'WRITES-CONTAINED' -Ok (($Wrote.Count -gt 0) -and ($Escaped.Count -eq 0)) `
        -Detail $(if ($Wrote.Count -eq 0) { 'the install engine announced no writes at all (expected at least the DLLs, the stamp and the shortcut)' }
                  elseif ($Escaped.Count) { "wrote outside the install: $($Escaped -join '; ')" }
                  else { ("all {0} announced write(s) are inside the install directory or are the shortcut" -f $Wrote.Count) })

    $ourFiles = @(Get-ChildItem -LiteralPath $StageOurPcp -Recurse -File -Force -ErrorAction SilentlyContinue)
    $ourBytes = 0
    foreach ($f in $ourFiles) { $ourBytes += $f.Length }
    Add-Note -Id 'INSTALL-SIZE' -Text ("{0:N0} file(s) / {1:N0} MB under <ourpcp>" -f $ourFiles.Count, ($ourBytes / 1MB))
    Add-Note -Id 'MAX-PATH' -Text ("deepest produced path: {0} chars" -f `
        (@(0) + @($ourFiles | ForEach-Object { $_.FullName.Length }) | Measure-Object -Maximum).Maximum)

    # -- 8. UNINSTALL --------------------------------------------------------
    Write-Head '-- 8. UNINSTALL (the shipped isolated engine, production defaults) --'
    $uninstallLog = Join-Path $StageMeta 'uninstall.log'
    $UninstallExit = Invoke-AefosStagedEngine -Engine $UninstallEngine `
        -EngineArgs @('-LazarusDir', $StageLaz) -LogPath $uninstallLog
    Add-Check -Id 'UNINSTALL-EXIT' -Ok ($UninstallExit -eq 0) -Detail ("aefos-laz-uninstall-isolated.ps1 exit {0}" -f $UninstallExit)

    # Twice. An uninstaller that fails on a machine with nothing to remove turns a
    # clean state into a support ticket, and Inno WILL run it on a repair/upgrade.
    $uninstallLog2 = Join-Path $StageMeta 'uninstall-again.log'
    $UninstallExit2 = Invoke-AefosStagedEngine -Engine $UninstallEngine `
        -EngineArgs @('-LazarusDir', $StageLaz) -LogPath $uninstallLog2
    Add-Check -Id 'UNINSTALL-IDEMPOTENT' -Ok ($UninstallExit2 -eq 0) `
        -Detail ("a second uninstall on an already-clean machine exits {0}" -f $UninstallExit2)

    Set-Content -LiteralPath (Join-Path $StageMeta 'userexe.sha') -Value $UserExeSha0 -Encoding Ascii
    Set-Content -LiteralPath (Join-Path $StageMeta 'lazversion.txt') -Value $TreeInfo.Version -Encoding Ascii
}
else {
    if (-not (Test-Path -LiteralPath $Snap0File)) {
        throw "-VerifyOnly needs a stage from a previous -KeepStage run. '$Snap0File' not found."
    }
    Write-Head '-- VerifyOnly: reusing the snapshots of a previous round-trip --'
    $Snap0 = Import-Snapshot -Path $Snap0File
    $Snap1 = Import-Snapshot -Path $Snap1File
    $UserExeSha0 = (Get-Content -LiteralPath (Join-Path $StageMeta 'userexe.sha') -Raw).Trim()
    $ForeignSha  = (Get-Content -LiteralPath (Join-Path $StageMeta 'foreign-sqlite.sha') -Raw).Trim()
    $UserLnkSha  = (Get-Content -LiteralPath (Join-Path $StageMeta 'user-desktop-lnk.sha') -Raw).Trim()
    foreach ($id in @('IDE-PRODUCED', 'AEFOS-LINKED', 'COMPONENTS-IMPORTED', 'LINKS-LANDED',
                      'DLLS-BESIDE-OURS', 'BIN-SORT-INVARIANT', 'DESKTOP-OFF-NO-LNK',
                      'DESKTOP-LNK-CREATED', 'DESKTOP-LNK-ICON',
                      'LAYOUT-DECLARED', 'STAMP-WRITTEN', 'SHORTCUT-CREATED', 'WRITES-CONTAINED')) {
        Add-Skip -Id $id -Why 'describes the INSTALLED state, which a -VerifyOnly run no longer has. Re-run without -VerifyOnly.'
    }
}

# ===========================================================================
# 9. SABOTAGE (post-uninstall family) -- applied against real state, not a mock
# ===========================================================================
if ($Sabotage.Count -gt 0) {
    Write-Head '-- 9. SABOTAGE (injected faults; these prove the gate can fail) --'
    foreach ($s in $Sabotage) {
        switch ($s) {
            'LeaveOurDir' {
                $leftover = Join-Path (Join-Path $StageOurPcp 'bin') 'lazarus.exe'
                New-Item -ItemType Directory -Force -Path (Split-Path -Parent $leftover) | Out-Null
                Set-Content -LiteralPath $leftover -Value 'sabotage: our install was not removed' -Encoding Ascii
                Write-Warn "  injected: $leftover"
            }
            'LeaveShortcut' {
                New-Item -ItemType Directory -Force -Path $StageStartMenu | Out-Null
                Set-Content -LiteralPath $StageShortcut -Value 'sabotage: shortcut not removed' -Encoding Ascii
                Write-Warn "  injected: $StageShortcut"
            }
            'LeaveDesktopLnk' {
                New-Item -ItemType Directory -Force -Path $StageDesktop | Out-Null
                Set-Content -LiteralPath $StageDesktopLnk -Value 'sabotage: desktop shortcut not removed' -Encoding Ascii
                Write-Warn "  injected: $StageDesktopLnk"
            }
            'EatUserDesktopLnk' {
                Remove-Item -LiteralPath $StageUserDesktopLnk -Force -ErrorAction SilentlyContinue
                Write-Warn "  injected: deleted HIS OWN lazarus.lnk from the desktop"
            }
            'KillSharedBrain' {
                $victim = Join-Path $StageBrain 'memory.md'
                Remove-Item -LiteralPath $victim -Force -ErrorAction SilentlyContinue
                Write-Warn "  injected: deleted $victim (the Delphi edition's memory)"
            }
            'WriteIntoUserPcp' {
                $victim = Join-Path $StageUserPcp 'aefos-sabotage.xml'
                Set-Content -LiteralPath $victim -Value '<CONFIG/>' -Encoding Ascii
                Write-Warn "  injected: wrote into the user's own config: $victim"
            }
            'TouchUserTree' {
                $victim = Join-Path $StageLaz 'components\dockedformeditor\dockedstrconsts.pas'
                if (-not (Test-Path -LiteralPath $victim)) {
                    $victim = @(Get-ChildItem -LiteralPath (Join-Path $StageLaz 'components') -Recurse -File -Filter '*.pas' -ErrorAction SilentlyContinue |
                        Select-Object -First 1).FullName
                }
                if ($victim) {
                    Remove-Item -LiteralPath $victim -Force -ErrorAction SilentlyContinue
                    Write-Warn "  injected: deleted a file from the user's Lazarus tree: $victim"
                }
            }
        }
    }
}

# ===========================================================================
# 10. SNAPSHOT 2 + THE VERDICT ON HIS SIDE
# ===========================================================================
Write-Head '-- 10. SNAPSHOT 2 (after the uninstall) + the diffs --'
$Snap2 = New-Snapshot

Write-Host ''
Write-Host 'His side after the INSTALL (snapshot 0 -> 1). The claim is: nothing at all.'
foreach ($s in (Get-UserScopes)) {
    Test-NoDifference -Id ($s.Id + '-AFTER-INSTALL') -Diffs (Compare-Fingerprint -Before $Snap0[$s.Id] -After $Snap1[$s.Id]) -What $s.What
}
Write-Host ''
Write-Host 'His side after the UNINSTALL (snapshot 0 -> 2). The acceptance criterion.'
foreach ($s in (Get-UserScopes)) {
    Test-NoDifference -Id ($s.Id + '-AFTER-UNINSTALL') -Diffs (Compare-Fingerprint -Before $Snap0[$s.Id] -After $Snap2[$s.Id]) -What $s.What
}

Write-Head '-- 11. His binary, and what is left of ours --'
$UserExeNow = Join-Path $StageLaz 'lazarus.exe'
if (Test-Path -LiteralPath $UserExeNow) {
    $now = Get-Sha256 -Path $UserExeNow
    Add-Check -Id 'USEREXE-UNTOUCHED' -Ok ($now -eq $UserExeSha0) `
        -Detail $(if ($now -eq $UserExeSha0) { 'his lazarus.exe is byte-identical to before the install -- it was never opened for writing' }
                  else { 'his lazarus.exe CHANGED' })
} else {
    Add-Check -Id 'USEREXE-UNTOUCHED' -Ok $false -Detail 'his lazarus.exe is GONE'
}
# No backup exists because none was ever needed: the in-place model had to copy his
# 20.9 MB binary aside before replacing it, and then hand it back. Here there is
# nothing to hand back, so a stray backup would mean somebody re-introduced the
# in-place path.
$backups = @(Get-ChildItem -LiteralPath $StageLaz -Filter 'lazarus-aefos-backup-*.exe' -ErrorAction SilentlyContinue)
Add-Check -Id 'NO-BACKUP-MADE' -Ok ($backups.Count -eq 0) `
    -Detail $(if ($backups.Count) { "$($backups.Count) backup exe in his folder -- something took the in-place path" }
              else { 'no backup of his exe was ever made, because his exe was never replaced' })

# His own sqlite3.dll, the file the in-place model overwrote and then deleted.
$ForeignNow = Join-Path $StageLaz 'sqlite3.dll'
if (-not (Test-Path -LiteralPath $ForeignNow)) {
    Add-Check -Id 'USER-FILE-SQLITE' -Ok $false -Detail "the user's PREEXISTING sqlite3.dll was DELETED"
} else {
    $now = Get-Sha256 -Path $ForeignNow
    Add-Check -Id 'USER-FILE-SQLITE' -Ok ($now -eq $ForeignSha) `
        -Detail $(if ($now -eq $ForeignSha) { "the user's own sqlite3.dll beside his lazarus.exe is byte-identical -- ours went next to OUR exe instead" }
                  else { "the user's own sqlite3.dll was REPLACED" })
}

Add-Check -Id 'OURTREE-GONE' -Ok (-not (Test-Path -LiteralPath $StageOurPcp)) `
    -Detail $(if (Test-Path -LiteralPath $StageOurPcp) {
                  ("{0} still exists with {1} item(s)" -f $StageOurPcp, @(Get-ChildItem -LiteralPath $StageOurPcp -Recurse -Force -ErrorAction SilentlyContinue).Count) }
              else { 'the whole isolated install is gone -- uninstalling really is removing one directory' })
Add-Check -Id 'SHORTCUT-GONE' -Ok (-not (Test-Path -LiteralPath $StageShortcut)) -Detail $StageShortcut
# The desktop entry goes with it. The uninstall is not told whether the box was
# ticked - it removes our name unconditionally - so this holds for every machine,
# including one whose install record was lost to a repair or an upgrade.
Add-Check -Id 'DESKTOP-LNK-GONE' -Ok (-not (Test-Path -LiteralPath $StageDesktopLnk)) -Detail $StageDesktopLnk
# AND HIS OWN SHORTCUT IS STILL THERE, byte for byte. This is the check that keeps
# "we only ever delete our exact name" honest: a wildcard, a 'lazarus*' match or a
# "clean the desktop of Lazarus entries" shortcut would take the icon the user
# opens his OWN IDE with, and he would find out days later.
if (-not (Test-Path -LiteralPath $StageUserDesktopLnk)) {
    Add-Check -Id 'USER-DESKTOP-LNK-KEPT' -Ok $false -Detail "the user's OWN lazarus.lnk was DELETED from his desktop"
} else {
    $userLnkNow = Get-Sha256 -Path $StageUserDesktopLnk
    Add-Check -Id 'USER-DESKTOP-LNK-KEPT' -Ok ($userLnkNow -eq $UserLnkSha) `
        -Detail $(if ($userLnkNow -eq $UserLnkSha) { "his own lazarus.lnk is byte-identical -- neither install nor uninstall touched it" }
                  else { "his own lazarus.lnk was MODIFIED" })
}

# The shared brain, file by file, because "the directory still exists" is not the
# claim -- "every byte of it is the byte that was there" is.
$brainNow = @(Get-ChildItem -LiteralPath $StageBrain -Recurse -File -Force -ErrorAction SilentlyContinue)
Add-Check -Id 'SHARED-BRAIN-KEPT' -Ok ($brainNow.Count -ge 6) `
    -Detail ("{0} file(s) still in the shared brain (memory, settings, models, db, bridge, addon manager)" -f $brainNow.Count)

# ===========================================================================
# 12. THE REAL MACHINE GUARD
# ===========================================================================
Write-Head '-- 12. Guard: this run must not have touched the real IDE or the real brain --'
$touched = @()
foreach ($f in $GuardFiles) {
    if (-not (Test-Path -LiteralPath $f)) { $touched += ('deleted ' + $f); continue }
    if ((Get-Sha256 -Path $f) -ne $GuardBefore[$f]) { $touched += ('modified ' + $f) }
}
Add-Check -Id 'REALIDE-UNTOUCHED' -Ok ($touched.Count -eq 0) `
    -Detail $(if ($touched.Count) { ($touched -join '; ') } else { ("{0} real file(s) verified unchanged" -f $GuardFiles.Count) })

# The maintainer's REAL desktop, entry by entry. The desktop shortcut is the first
# thing these engines write outside the isolated directory, so "the redirection
# held" stops being an argument about how Get-AefosIsolatedDesktopDir resolves and
# becomes a before/after inventory of the one folder that would show the mistake -
# the same folder that holds the lazarus.lnk he opens his own IDE with.
$RealDesktopAfter = @()
if ($RealDesktopDir -and (Test-Path -LiteralPath $RealDesktopDir)) {
    $RealDesktopAfter = @(Get-ChildItem -LiteralPath $RealDesktopDir -Force -ErrorAction SilentlyContinue |
        ForEach-Object { $_.Name } | Sort-Object)
}
$DesktopAdded   = @($RealDesktopAfter  | Where-Object { $RealDesktopBefore -notcontains $_ })
$DesktopRemoved = @($RealDesktopBefore | Where-Object { $RealDesktopAfter  -notcontains $_ })
Add-Check -Id 'REALDESKTOP-UNTOUCHED' -Ok (($DesktopAdded.Count -eq 0) -and ($DesktopRemoved.Count -eq 0)) `
    -Detail $(if ($DesktopAdded.Count -or $DesktopRemoved.Count) {
                  ("this run changed the REAL desktop -- added: {0}; removed: {1}" -f (($DesktopAdded -join ', ')), (($DesktopRemoved -join ', '))) }
              else { ("the real desktop still holds exactly its {0} entry(ies) -- nothing of this run reached it" -f $RealDesktopBefore.Count) })
# The REAL production install of this machine must come out of a gate run exactly
# as it went in: if the environment redirection ever failed, an install or an
# uninstall would land there and this is where it shows. Identity, not existence -
# the maintainer's own machine HAS the product installed, and a guard that treats
# that as a failure is a guard nobody reads any more.
$RealAfter = Get-RealInstallPortrait -Exe $RealOurExe
if ($Sabotage -contains 'RealInstallDrift') {
    # Injected, and deliberately NOT by writing anything: the object is faked, the
    # real install is never opened for write. When it was absent we fake it into
    # existence, when it was present we fake different bytes - so the sabotage
    # exercises whichever branch this machine is actually in.
    if ($RealAfter.Present) {
        $RealAfter = [pscustomobject]@{ Present = $true; Sha = ('0' * 64)
                                        CreatedUtc = $RealAfter.CreatedUtc; WrittenUtc = $RealAfter.WrittenUtc }
    } else {
        $RealAfter = [pscustomobject]@{ Present = $true; Sha = ('0' * 64)
                                        CreatedUtc = ([DateTime]::UtcNow.ToString('o')); WrittenUtc = ([DateTime]::UtcNow.ToString('o')) }
    }
    Write-Warn '  injected: the real install is reported as if this run had changed it'
}
if ($RealBefore.Present -ne $RealAfter.Present) {
    $realOk = $false
    $realDetail = $(if ($RealAfter.Present) { "the gate INSTALLED into the real $RealOurPcp (it was not there before)" }
                    else { "the gate REMOVED the real install at $RealOurPcp (it was there before)" })
} elseif (-not $RealBefore.Present) {
    $realOk = $true
    $realDetail = "the real $RealOurPcp was not there before and is not there now"
} else {
    # Present both times: same bytes AND same creation instant. A reinstall by the
    # gate would change the sha, the creation time, or both.
    $realOk = ($RealBefore.Sha -eq $RealAfter.Sha) -and ($RealBefore.CreatedUtc -eq $RealAfter.CreatedUtc)
    $realDetail = $(if ($realOk) {
            ("the real install at {0} is untouched (same sha256, created {1})" -f $RealOurPcp, $RealBefore.CreatedUtc)
        } else {
            ("the real install at {0} CHANGED during this run: sha {1} -> {2}, created {3} -> {4}" -f `
                $RealOurPcp, $RealBefore.Sha.Substring(0, 12), $RealAfter.Sha.Substring(0, 12),
                $RealBefore.CreatedUtc, $RealAfter.CreatedUtc)
        })
}
Add-Check -Id 'NO-REAL-INSTALL' -Ok $realOk -Detail $realDetail

# ===========================================================================
# VERDICT
# ===========================================================================
Write-Host ''
Write-Host '=================================================================='
if ($Script:Notes.Count -gt 0) {
    Write-Host 'MEASUREMENTS'
    foreach ($n in $Script:Notes) { Write-Host ("  {0,-26} {1}" -f $n.Id, $n.Text) }
    Write-Host '=================================================================='
}
if ($Script:Skipped.Count -gt 0) {
    Write-Warn 'UNANSWERED CHECKS (the environment could not prove these either way):'
    foreach ($s in $Script:Skipped) {
        Write-Warn ("  * {0}" -f $s.Id)
        Write-Host ("      {0}" -f $s.Why) -ForegroundColor DarkYellow
    }
    Write-Host '=================================================================='
}
$failed = @($Script:Checks | Where-Object { -not $_.Ok })
Write-Host ("checks: {0} passed, {1} failed, {2} skipped" -f `
    @($Script:Checks | Where-Object { $_.Ok }).Count, $failed.Count, $Script:Skipped.Count)
Write-Host 'ALLOWLIST: EMPTY. Not one difference on the user side is accepted.'
if ($Sabotage.Count -gt 0) {
    Write-Warn ("SABOTAGE WAS ACTIVE ({0}) - a failure here is the DETECTOR working, not a product defect." -f ($Sabotage -join ', '))
}
if (-not $KeepStage -and -not $VerifyOnly) {
    Remove-Item -LiteralPath $StageRoot -Recurse -Force -ErrorAction SilentlyContinue
} else {
    Write-Host "stage kept: $StageRoot"
}
if ($failed.Count -gt 0) {
    foreach ($f in $failed) { Write-Bad ("  FAILED: {0} - {1}" -f $f.Id, $f.Detail) }
    Write-Bad 'ISOLATED ROUND-TRIP GATE: FAIL.'
    exit 1
}
Write-Ok 'ISOLATED ROUND-TRIP GATE: PASS - installing never touched his IDE, and uninstalling is removing one directory.'
exit 0
