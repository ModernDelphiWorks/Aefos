<#
.SYNOPSIS
    MILESTONE 2 / SLICES F6+F7 -- the GATE for "his Lazarus moved under our IDE".
    It STAGES each event that can happen on the user's side, proves the detector
    sees it, proves the reconciler fixes exactly what it claims to fix, and proves
    that neither of them ever writes on his side.

.DESCRIPTION
    THE EVENTS IT STAGES, ONE SCENARIO EACH
    ---------------------------------------
      NOTHING          nothing changed                     -> Ok, no findings at all
      UPGRADE          he updated Lazarus (4.8 -> 4.9)     -> LazarusVersion, Stale
      REVISION         same version, new revision           -> LazarusRevision, Stale
      FPC              the bundled FPC changed              -> FpcVersion, Stale
      HISREBUILD       he rebuilt his OWN IDE               -> HisIdeRebuilt (+ the
                                                              startlazarus trap), and
                                                              NOT a stale binary
      PKGADD           he installed a package in his IDE    -> PackagesAdded, Stale
      PKGREMOVE        he uninstalled one                   -> PackagesRemoved, and
                                                              NOT a demand to rebuild
      TREEGONE         he moved/deleted Lazarus             -> TreeMissing, Broken,
                                                              and the reconciler
                                                              REFUSES to rebuild
      TREEMOVED        same, but he says where it went      -> rebuild is possible
      ARMED            the version-stamp bomb               -> VersionStampArmed, and
                                                              -Heal disarms it
      SELFREBUILT      he ran "Save and rebuild IDE" inside
                       the Aefos IDE after upgrading        -> the exe version is read
                                                              from the TREE, not from
                                                              the stamp, and the bomb
                                                              is seen the right way up
      DLLGONE          a runtime DLL vanished               -> MissingRuntime, healed
      SCHEMA1          an install from before the stamp
                       carried his exe size/mtime           -> says the question is
                                                              unanswerable instead of
                                                              reporting "all clear"
      NOTINSTALLED     no isolated IDE at all               -> NotInstalled, exit 2

    WHY THE SCENARIOS RUN ON A SYNTHETIC TREE
    -----------------------------------------
    Every one of those events is detected from a handful of small files: version.inc,
    revision.inc, the fpc directory name, two exe stats, two XML files and our stamp.
    None of it needs a 2 GB Lazarus or a 65 s build, and making the gate need one
    would mean it never runs. So the fixture is a MINIMAL tree that satisfies
    Get-AefosLazarusTreeInfo, rebuilt from scratch for every scenario, and the whole
    file finishes in seconds. What that cannot prove -- that the IDE really does
    delete <pcp>\bin, and that it really does start with his tree gone -- is proven
    by -Live against a real built IDE, and is SKIPPED LOUDLY when one is not around.

    THE INVARIANT CHECKED IN EVERY SINGLE SCENARIO
    ----------------------------------------------
    His tree and his config are fingerprinted before and after each scenario, and any
    difference fails it. Reconciling must not become the excuse that finally writes on
    his side -- the owner's rule does not have a repair exemption. This is asserted
    per scenario rather than once at the end, so the run says WHICH operation wrote.

.PARAMETER Live
    Run the two proofs that need a real, built isolated IDE:
      LIVE-BOMB  with a divergent version stamp, start the real IDE, answer the
                 prompt, and report exactly what survived in <pcp>\bin and
                 <pcp>\units. Then heal and start it again to show a clean start.
      LIVE-GONE  rename his tree away and start the real IDE: does it come up?
    -LiveStage must point at a stage that holds a built isolated IDE (aefospcp\bin\
    lazarus.exe) and the Lazarus tree it was built against.

.PARAMETER Sabotage
    FAULT INJECTION. A gate that never fails is not a gate.
      TouchUserTree     write into his Lazarus tree during a scenario   -> the
                        per-scenario user-side check must fail.
      WriteIntoUserPcp  write into his config during a scenario         -> same.
      UnhealBomb        re-arm the version stamp after -Heal            -> the
                        convergence check must fail.
      HideDll           delete a runtime DLL after -Heal                -> same.
      MuteVersionBump   stage the upgrade but leave the stamp agreeing  -> the
                        UPGRADE scenario must fail for lack of a finding.
    A sabotaged run is EXPECTED to exit 1.

.EXAMPLE
    pwsh -File tests\lazarus-installer\run-ide-drift-gate.ps1

.EXAMPLE
    pwsh -File tests\lazarus-installer\run-ide-drift-gate.ps1 -Live `
         -LiveStage C:\Users\me\AppData\Local\Temp\aefos-laz-iso-f1b
#>

[CmdletBinding()]
param(
    [string]$StageRoot,
    [string]$SourceRoot,
    [string]$LiveStage,
    [switch]$Live,
    [ValidateSet('TouchUserTree', 'WriteIntoUserPcp', 'UnhealBomb', 'HideDll', 'MuteVersionBump')]
    [string[]]$Sabotage = @(),
    [switch]$KeepStage
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# -- our own arguments into locals BEFORE any dot-source --------------------
# aefos-laz-seed-pcp.ps1 and aefos-laz-import-components.ps1 carry param() blocks
# that would run in THIS scope. None of their names clash with ours today, and
# copying first is how it stays true when one of them grows a parameter.
$RunStageRoot  = $StageRoot
$RunSourceRoot = $SourceRoot
$RunLiveStage  = $LiveStage
$RunLive       = $Live.IsPresent
$RunSabotage   = @($Sabotage)
$RunKeepStage  = $KeepStage.IsPresent

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$RepoRoot  = Split-Path -Parent (Split-Path -Parent $ScriptDir)
if ([string]::IsNullOrWhiteSpace($RunSourceRoot)) { $RunSourceRoot = $RepoRoot }

$LayoutLib   = Join-Path $RepoRoot 'scripts\aefos-laz-isolated-layout.ps1'
$SeedEngine  = Join-Path $RepoRoot 'scripts\aefos-laz-seed-pcp.ps1'
$ImportLib   = Join-Path $RepoRoot 'scripts\aefos-laz-import-components.ps1'
$DriftLib    = Join-Path $RepoRoot 'scripts\aefos-laz-ide-drift.ps1'
$Reconciler  = Join-Path $RepoRoot 'scripts\aefos-laz-reconcile-ide.ps1'
$InstallEng  = Join-Path $RepoRoot 'scripts\aefos-laz-install-isolated.ps1'
$PowerShellHost = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

foreach ($needed in @($LayoutLib, $SeedEngine, $ImportLib, $DriftLib, $Reconciler)) {
    if (-not (Test-Path -LiteralPath $needed)) { throw "Engine not found: $needed" }
}
. $LayoutLib
. $SeedEngine
. $ImportLib
. $DriftLib

$Script:Checks  = @()
$Script:Notes   = @()
$Script:Skipped = @()

$Script:Sha256 = [System.Security.Cryptography.SHA256]::Create()
function Get-Sha256 {
    param([string]$Path)
    $stream = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try { return [BitConverter]::ToString($Script:Sha256.ComputeHash($stream)).Replace('-', '') }
    finally { $stream.Dispose() }
}

function Write-Head($m) { Write-Host ''; Write-Host $m -ForegroundColor Cyan }
function Write-Ok($m)   { Write-Host $m -ForegroundColor Green }
function Write-Warn($m) { Write-Host $m -ForegroundColor Yellow }
function Write-Bad($m)  { Write-Host $m -ForegroundColor Red }

function Add-Check {
    param([string]$Id, [bool]$Ok, [string]$Detail)
    $Script:Checks += [pscustomobject]@{ Id = $Id; Ok = $Ok; Detail = $Detail }
    if ($Ok) { Write-Host ("  [PASS] {0,-30} {1}" -f $Id, $Detail) -ForegroundColor Green }
    else     { Write-Host ("  [FAIL] {0,-30} {1}" -f $Id, $Detail) -ForegroundColor Red }
}
function Add-Note {
    param([string]$Id, [string]$Text)
    $Script:Notes += [pscustomobject]@{ Id = $Id; Text = $Text }
    Write-Host ("  [MEAS] {0,-30} {1}" -f $Id, $Text) -ForegroundColor Cyan
}
function Add-Skip {
    param([string]$Id, [string]$Why)
    $Script:Skipped += [pscustomobject]@{ Id = $Id; Why = $Why }
    Write-Host ("  [SKIP] {0,-30} {1}" -f $Id, $Why) -ForegroundColor Yellow
}

# ---------------------------------------------------------------------------
# Fingerprinting -- small scopes only (his tree here is a fixture, not 2 GB), so
# everything is hashed. Same shape as the round-trip gate's, deliberately.
# ---------------------------------------------------------------------------
function New-Fingerprint {
    param([string]$Root)
    $list = @{}
    if (-not (Test-Path -LiteralPath $Root)) { return $list }
    $full = [System.IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    foreach ($path in [System.IO.Directory]::EnumerateFiles($Root, '*', [System.IO.SearchOption]::AllDirectories)) {
        $rel = $path.Substring($full.Length)
        $info = New-Object System.IO.FileInfo($path)
        $list[$rel] = ("{0}:{1}" -f $info.Length, (Get-Sha256 -Path $path))
    }
    return $list
}

function Compare-Fingerprint {
    param($Before, $After)
    $diffs = @()
    foreach ($rel in $After.Keys) {
        if (-not $Before.ContainsKey($rel)) { $diffs += ("added " + $rel) }
        elseif ($Before[$rel] -ne $After[$rel]) { $diffs += ("changed " + $rel) }
    }
    foreach ($rel in $Before.Keys) {
        if (-not $After.ContainsKey($rel)) { $diffs += ("removed " + $rel) }
    }
    # NO leading comma here, unlike the other gates: this result is PIPED into
    # ForEach-Object by the caller, and ", @()" hands the pipeline one item that is an
    # empty array -- which then formats as one blank difference and reports a perfect
    # result as a defect. The leading-comma idiom is for RETURNED arrays, not piped
    # ones; the call sites wrap with @() instead.
    return $diffs
}

# ---------------------------------------------------------------------------
# THE FIXTURE
# ---------------------------------------------------------------------------
if ([string]::IsNullOrWhiteSpace($RunStageRoot)) {
    $RunStageRoot = Join-Path $env:TEMP ('aefos-laz-drift-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
}
$FxLaz     = Join-Path $RunStageRoot 'lazarus'          # HIS tree
$FxUserPcp = Join-Path $RunStageRoot 'userpcp'          # HIS config
$FxOurPcp  = Join-Path $RunStageRoot 'aefospcp'         # OUR install
$FxPayload = Join-Path $RunStageRoot 'payload'          # {app}

# Refuse to run against anything real. The same guard the other gates carry: the
# real tree and the real config are READ to build a guard, never written.
$RealPcp    = Join-Path $env:LOCALAPPDATA 'lazarus'
$RealOurPcp = Get-AefosIsolatedInstallPcp
foreach ($ours in @($RunStageRoot, $FxLaz, $FxUserPcp, $FxOurPcp)) {
    if (Test-AefosIsolatedSamePath $ours $RealPcp)    { throw "'$ours' is your REAL Lazarus config. Refusing." }
    if (Test-AefosIsolatedSamePath $ours $RealOurPcp) { throw "'$ours' is your REAL isolated install. Refusing." }
    if (Test-AefosIsolatedSamePath $ours (Join-Path $env:APPDATA 'Aefos')) { throw "'$ours' is the REAL shared brain. Refusing." }
}
$RealGuard = @{}
foreach ($f in @((Join-Path $RealPcp 'environmentoptions.xml'),
                 (Join-Path $RealPcp 'miscellaneousoptions.xml'),
                 (Join-Path (Join-Path $env:APPDATA 'Aefos') 'memory.md'),
                 (Join-Path $RealOurPcp 'aefos-ide.json'))) {
    if (Test-Path -LiteralPath $f) { $RealGuard[$f] = Get-Sha256 -Path $f }
}

<#
.SYNOPSIS
    Build the whole world from scratch: his tree, his config, our install, the
    payload. Small enough to do per scenario, which is what keeps every scenario
    independent of the one before it.
.DESCRIPTION
    The fixture is minimal but not fake where it matters: it satisfies
    Get-AefosLazarusTreeInfo exactly as a real tree does (lazbuild.exe, lazarus.exe,
    ide\packages\ideconfig\version.inc, ide\revision.inc, fpc\<x.y.z>), and our
    install carries the real layout (bin\lazarus.exe, the three runtime DLLs, the
    seeded environmentoptions.xml and a schema-2 stamp). Everything the detector
    reads is therefore the real thing in the real place.
#>
function Reset-DriftFixture {
    param(
        [string]$LazVersion = '4.8',
        [string]$LazRevision = 'lazarus_4_8',
        [string]$FpcVersion = '3.2.2',
        [string[]]$HisPackages = @('rxtools', 'MetaDarkStyle'),
        [int]$StampSchema = 2
    )
    if (Test-Path -LiteralPath $RunStageRoot) { Remove-Item -LiteralPath $RunStageRoot -Recurse -Force }
    $binDir = Join-Path $FxOurPcp 'bin'
    New-Item -ItemType Directory -Force -Path @(
        $FxLaz, $FxUserPcp, $FxOurPcp, $FxPayload, $binDir,
        (Join-Path $FxLaz 'ide\packages\ideconfig'),
        (Join-Path $FxLaz ('fpc\' + $FpcVersion + '\bin\i386-win32'))) | Out-Null

    # -- his tree ---------------------------------------------------------
    [System.IO.File]::WriteAllText((Join-Path $FxLaz 'ide\packages\ideconfig\version.inc'), ("'{0}'`r`n" -f $LazVersion))
    [System.IO.File]::WriteAllText((Join-Path $FxLaz 'ide\revision.inc'),
        ("// Created by Svn2RevisionInc`r`nconst RevisionStr = '{0}';`r`n" -f $LazRevision))
    foreach ($exe in @('lazarus.exe', 'lazbuild.exe', 'startlazarus.exe')) {
        [System.IO.File]::WriteAllText((Join-Path $FxLaz $exe), ("MZ fixture {0} of Lazarus {1}" -f $exe, $LazVersion))
        # HIS binaries are older than ours, which is the state a real install leaves:
        # he installed Lazarus some time ago, we built ours just now. Getting this
        # backwards would make every scenario report the startlazarus trap.
        (Get-Item -LiteralPath (Join-Path $FxLaz $exe)).LastWriteTime = (Get-Date).AddHours(-2)
    }

    # -- his config: the install list the detector compares against -------
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<?xml version="1.0" encoding="UTF-8"?>')
    [void]$sb.AppendLine('<CONFIG>')
    [void]$sb.AppendLine('  <MiscellaneousOptions>')
    [void]$sb.AppendLine('    <BuildLazarusOptions>')
    [void]$sb.AppendLine(('      <StaticAutoInstallPackages Count="{0}">' -f @($HisPackages).Count))
    $ix = 0
    foreach ($p in @($HisPackages)) { $ix++; [void]$sb.AppendLine(('        <Item{0} Value="{1}"/>' -f $ix, $p)) }
    [void]$sb.AppendLine('      </StaticAutoInstallPackages>')
    [void]$sb.AppendLine('    </BuildLazarusOptions>')
    [void]$sb.AppendLine('  </MiscellaneousOptions>')
    [void]$sb.AppendLine('</CONFIG>')
    [System.IO.File]::WriteAllText((Join-Path $FxUserPcp 'miscellaneousoptions.xml'), $sb.ToString())
    [System.IO.File]::WriteAllText((Join-Path $FxUserPcp 'environmentoptions.xml'),
        "<?xml version=`"1.0`" encoding=`"UTF-8`"?>`r`n<CONFIG><EnvironmentOptions><Version Value=`"110`" Lazarus=`"$LazVersion`"/></EnvironmentOptions></CONFIG>`r`n")
    [System.IO.File]::WriteAllText((Join-Path $FxUserPcp 'editoroptions.xml'),
        "<?xml version=`"1.0`" encoding=`"UTF-8`"?>`r`n<CONFIG><UserData Value=`"his colours and key mappings`"/></CONFIG>`r`n")

    # -- the payload ({app}): where a missing runtime DLL comes back from --
    foreach ($dll in (Get-AefosIsolatedPayloadDlls -SourceRoot $FxPayload)) {
        [System.IO.File]::WriteAllText((Join-Path $FxPayload $dll.Name), ("payload {0}" -f $dll.Name))
    }

    # -- our install ------------------------------------------------------
    [System.IO.File]::WriteAllText((Join-Path $binDir 'lazarus.exe'), ("MZ Aefos IDE built against Lazarus {0}" -f $LazVersion))
    foreach ($dll in (Get-AefosIsolatedPayloadDlls -SourceRoot $FxPayload)) {
        [System.IO.File]::WriteAllText((Join-Path $binDir $dll.Name), ("payload {0}" -f $dll.Name))
    }
    [System.IO.File]::WriteAllText((Join-Path $FxOurPcp 'environmentoptions.xml'),
        "<?xml version=`"1.0`" encoding=`"UTF-8`"?>`r`n<CONFIG>`r`n  <EnvironmentOptions>`r`n    <Version Value=`"110`" Lazarus=`"$LazVersion`"/>`r`n    <LazarusDirectory Value=`"$FxLaz`"/>`r`n  </EnvironmentOptions>`r`n</CONFIG>`r`n")

    # The stamp is derived through the SAME function the installer uses, not written
    # by hand: a fixture that formats a field differently from production would test
    # the fixture. (Revision, for one, is the raw contents of revision.inc.)
    $fxTree = Get-AefosLazarusTreeInfo -LazarusDir $FxLaz
    $hisExe = Get-Item -LiteralPath (Join-Path $FxLaz 'lazarus.exe')
    $stamp = [ordered]@{
        schema          = $StampSchema
        builtUtc        = ([DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'))
        lazarusDir      = $FxLaz
        lazarusVersion  = $fxTree.Version
        lazarusRevision = $fxTree.Revision
        fpcVersion      = $fxTree.FpcVersion
    }
    if ($StampSchema -ge 2) {
        $stamp['lazarusExeSize'] = $hisExe.Length
        $stamp['lazarusExeMtimeUtc'] = $hisExe.LastWriteTimeUtc.ToString('yyyy-MM-ddTHH:mm:ssZ')
    }
    $stamp['builtAgainst'] = ("{0}/{1}" -f $fxTree.Version, $fxTree.Revision)
    $stamp['userPcp']      = $FxUserPcp
    $stamp['sourceRoot']   = $FxPayload
    $stamp['ideExe']       = (Join-Path $binDir 'lazarus.exe')
    $stamp['importOutcome']= 'Imported'
    $stamp['imported']     = @($HisPackages)
    $stamp['leftOut']      = @()
    [System.IO.File]::WriteAllText((Join-Path $FxOurPcp 'aefos-ide.json'),
        (([pscustomobject]$stamp | ConvertTo-Json -Depth 4) + "`r`n"))

    # Our exe must not look self-rebuilt: the stamp is written last in a real
    # install, so the exe is always the older of the two by a moment.
    (Get-Item -LiteralPath (Join-Path $binDir 'lazarus.exe')).LastWriteTime = (Get-Date).AddMinutes(-5)
}

# ---------------------------------------------------------------------------
# Scenario harness
# ---------------------------------------------------------------------------

<#
.SYNOPSIS
    Assert the exact shape of a detector result: the findings that must be there,
    the ones that must not, and the headline status.
#>
function Test-Drift {
    param(
        [string]$Id,
        $Drift,
        [string[]]$Expect = @(),
        [string[]]$Forbid = @(),
        [string]$Status
    )
    $ids = @(@($Drift.Findings) | ForEach-Object { $_.Id })
    $missing = @($Expect | Where-Object { $ids -notcontains $_ })
    $unwanted = @($Forbid | Where-Object { $ids -contains $_ })
    $statusOk = $true
    if (-not [string]::IsNullOrWhiteSpace($Status)) { $statusOk = ($Drift.Status -eq $Status) }
    $ok = ($missing.Count -eq 0) -and ($unwanted.Count -eq 0) -and $statusOk
    $detail = ("status={0} findings=[{1}]" -f $Drift.Status, ($ids -join ', '))
    if ($missing.Count)  { $detail += ("  MISSING: " + ($missing -join ', ')) }
    if ($unwanted.Count) { $detail += ("  UNWANTED: " + ($unwanted -join ', ')) }
    if (-not $statusOk)  { $detail += ("  EXPECTED status=" + $Status) }
    Add-Check -Id $Id -Ok $ok -Detail $detail
    return $ok
}

<#
.SYNOPSIS
    One finding by Id, or $null when the detector did not report it.
.DESCRIPTION
    Exists because `@(...)[0]` on an EMPTY array throws "Index was outside the
    bounds of the array" under the Set-StrictMode -Version Latest this file turns
    on at :98 (without it the same expression quietly yields $null - which is why
    the trap is invisible until the day a finding actually goes missing). It
    ABORTED this gate mid-run the first time one did. A gate that
    crashes instead of reporting turns a precise failure ("SelfRebuilt is
    missing") into a stack trace, and it silently skips every check after it -
    the run that found the real defect below reported 2 failures where there were
    5 checks left to run. A gate must always reach its verdict.
#>
function Get-DriftFinding {
    param($Drift, [string]$Id)
    $hits = @(@($Drift.Findings) | Where-Object { $_.Id -eq $Id })
    if ($hits.Count -eq 0) { return $null }
    return $hits[0]
}

<#
.SYNOPSIS
    Run the RECONCILER exactly as a user or Inno would: the shipped script, through
    powershell.exe, with -File. Returns the exit code; the transcript goes to the
    console and to a log.
#>
function Invoke-Reconciler {
    param([string[]]$EngineArgs, [string]$LogName)
    $log = Join-Path $RunStageRoot ($LogName + '.log')
    & $PowerShellHost -NoProfile -ExecutionPolicy Bypass -File $Reconciler @EngineArgs *>&1 |
        Tee-Object -FilePath $log | Out-Null
    return $LASTEXITCODE
}

# The user side, fingerprinted around every scenario. Reconciling is not a licence
# to write on his side, and this is where that stops being a promise.
function Get-UserSide {
    return [pscustomobject]@{ Tree = (New-Fingerprint -Root $FxLaz); Pcp = (New-Fingerprint -Root $FxUserPcp) }
}
function Test-UserSideUntouched {
    param([string]$Id, $Before)
    $now = Get-UserSide
    $diffs = @()
    $diffs += @(Compare-Fingerprint -Before $Before.Tree -After $now.Tree | ForEach-Object { 'tree: ' + $_ })
    $diffs += @(Compare-Fingerprint -Before $Before.Pcp -After $now.Pcp | ForEach-Object { 'config: ' + $_ })
    Add-Check -Id $Id -Ok ($diffs.Count -eq 0) `
        -Detail $(if ($diffs.Count) { ("{0} change(s) on HIS side: {1}" -f $diffs.Count, (($diffs | Select-Object -First 6) -join '; ')) }
                  else { 'his tree and his config are byte-identical' })
}

Write-Host '=================================================================='
Write-Host ' Aefos AI - Lazarus ISOLATED IDE : DRIFT + RECONCILE GATE (F6/F7)'
Write-Host '=================================================================='
Write-Host "repo root : $RepoRoot"
Write-Host "stage     : $RunStageRoot"
if ($RunSabotage.Count -gt 0) {
    Write-Warn ("SABOTAGE ACTIVE : {0}  <-- a FAIL below is INJECTED, not a real defect" -f ($RunSabotage -join ', '))
}

# ===========================================================================
# STATIC CHECKS
# ===========================================================================
Write-Head '-- Static checks on the shipped engines --'
$Asts = @{}
foreach ($engine in @($DriftLib, $Reconciler, $InstallEng)) {
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($engine, [ref]$tokens, [ref]$errors)
    $Asts[$engine] = $ast
    Add-Check -Id ('PARSE:' + (Split-Path -Leaf $engine)) -Ok (@($errors).Count -eq 0) -Detail ("{0} parse error(s)" -f @($errors).Count)
}

# THE DETECTOR IS READ-ONLY. It runs at IDE startup, on every start, and a detector
# that writes is a detector that can corrupt the thing it is inspecting -- and one
# that cannot be run twice safely. Enforced structurally, not by reading it.
$WriteCmds = @('Copy-Item', 'Move-Item', 'Set-Content', 'Add-Content', 'Out-File',
               'New-ItemProperty', 'Remove-Item', 'New-Item', 'Rename-Item', 'Write-AefosSeedFile',
               'Copy-AefosIsolatedPayload')
$DriftWrites = @()
foreach ($cmd in $Asts[$DriftLib].FindAll({
        param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)) {
    $name = $cmd.GetCommandName()
    if ($null -eq $name) { continue }
    if ($WriteCmds -contains $name) { $DriftWrites += ("{0} at line {1}" -f $name, $cmd.Extent.StartLineNumber) }
}
Add-Check -Id 'DETECTOR-READONLY' -Ok ($DriftWrites.Count -eq 0) `
    -Detail $(if ($DriftWrites.Count) { "the detector writes: $($DriftWrites -join '; ')" }
              else { 'the detector reads only -- no write, create, move or delete anywhere in it' })

# The reconciler must write ONLY through the guarded helpers, exactly like the
# install engine. A bare Set-Content there would be a hole in the same wall.
$RawWrites = @()
foreach ($cmd in $Asts[$Reconciler].FindAll({
        param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)) {
    $name = $cmd.GetCommandName()
    if ($null -eq $name) { continue }
    if (@('Copy-Item', 'Move-Item', 'Set-Content', 'Add-Content', 'Out-File', 'New-ItemProperty') -contains $name) {
        $RawWrites += ("{0} at line {1}" -f $name, $cmd.Extent.StartLineNumber)
    }
}
Add-Check -Id 'RECONCILE-WRITES-GUARDED' -Ok ($RawWrites.Count -eq 0) `
    -Detail $(if ($RawWrites.Count) { "unguarded write(s): $($RawWrites -join '; ')" }
              else { 'the reconciler writes only through Write-AefosSeedFile / Copy-AefosIsolatedPayload' })

# THE STAMP TIMESTAMP MUST READ THE SAME ON EVERY HOST AND IN EVERY LOCALE.
# This gate used to PASS under powershell.exe and FAIL under pwsh on the same
# tree, because ConvertFrom-Json hands 'builtUtc' back as a STRING on Windows
# PowerShell 5.1 and as a [DateTime] on PowerShell 7 - and the old
# [DateTime]::Parse([string]$field) threw on the 7 rendering ("07/28/2026
# 14:21:16") in every day-first culture. The throw was swallowed, the timestamp
# became "unknown", and SelfRebuilt / VersionStampArmed could never be reported.
# So both shapes are fed to the reader here, in-process, on whatever host is
# running this gate: it is the one check that fails on the machine of whoever
# reintroduces it, instead of only on somebody else's.
$StampCases = @(
    @{ What = 'the ISO string 5.1 produces';    Value = '2026-07-28T14:21:16Z' },
    @{ What = 'the [DateTime] 7.x produces';    Value = ([DateTime]::SpecifyKind([DateTime]::new(2026, 7, 28, 14, 21, 16), [DateTimeKind]::Utc)) },
    @{ What = 'a local-kind [DateTime]';        Value = ([DateTime]::SpecifyKind([DateTime]::new(2026, 7, 28, 14, 21, 16), [DateTimeKind]::Utc)).ToLocalTime() }
)
$StampBad = @()
foreach ($case in $StampCases) {
    $got = Get-AefosStampUtc -Value $case.Value
    if (($null -eq $got) -or ($got.ToString('yyyy-MM-ddTHH:mm:ssZ') -ne '2026-07-28T14:21:16Z')) {
        $StampBad += ("{0} -> {1}" -f $case.What, $(if ($null -eq $got) { 'unreadable' } else { $got.ToString('o') }))
    }
}
Add-Check -Id 'STAMP-UTC-HOST-PROOF' -Ok ($StampBad.Count -eq 0) `
    -Detail $(if ($StampBad.Count) { "the stamp timestamp does not survive: $($StampBad -join '; ')" }
              else { ("all 3 shapes read as the same instant on {0} / culture {1}" -f $PSVersionTable.PSVersion, (Get-Culture).Name) })
# And the round trip through the real serialiser of THIS host, which is the step
# that actually changes shape.
$StampRoundTrip = ('{"builtUtc":"2026-07-28T14:21:16Z"}' | ConvertFrom-Json)
$StampRtUtc = Get-AefosStampUtc -Value $StampRoundTrip.builtUtc
Add-Check -Id 'STAMP-UTC-JSON-ROUNDTRIP' -Ok (($null -ne $StampRtUtc) -and ($StampRtUtc.ToString('yyyy-MM-ddTHH:mm:ssZ') -eq '2026-07-28T14:21:16Z')) `
    -Detail ("ConvertFrom-Json here yields [{0}] and it reads back as {1}" -f `
        $StampRoundTrip.builtUtc.GetType().Name,
        $(if ($null -eq $StampRtUtc) { 'UNREADABLE' } else { $StampRtUtc.ToString('yyyy-MM-ddTHH:mm:ssZ') }))

# No elevation surface, same rule as the install engines.
$AdminSurface = @('-Verb\s+RunAs', 'HKLM:', 'HKEY_LOCAL_MACHINE', '\$env:ProgramData', '\$env:ALLUSERSPROFILE')
$Found = @()
foreach ($engine in @($DriftLib, $Reconciler)) {
    $text = Get-Content -LiteralPath $engine -Raw
    foreach ($rule in $AdminSurface) { if ($text -match $rule) { $Found += ((Split-Path -Leaf $engine) + ': ' + $rule) } }
}
Add-Check -Id 'NOADMIN-NO-SURFACE' -Ok ($Found.Count -eq 0) `
    -Detail $(if ($Found.Count) { ($Found -join '; ') } else { 'no elevation request and no machine-wide target in either engine' })

# The stamp the install writes must carry every field the detector reads, or the
# detector silently loses a comparison the day someone edits one of the two.
$StampFields = @('lazarusVersion', 'lazarusRevision', 'fpcVersion', 'lazarusDir', 'builtUtc',
                 'lazarusExeSize', 'lazarusExeMtimeUtc', 'userPcp', 'imported', 'leftOut')
$InstallText = Get-Content -LiteralPath $InstallEng -Raw
$AbsentFields = @($StampFields | Where-Object { $InstallText -notmatch [Regex]::Escape($_) })
Add-Check -Id 'STAMP-FIELDS-WRITTEN' -Ok ($AbsentFields.Count -eq 0) `
    -Detail $(if ($AbsentFields.Count) { "the install engine never writes: $($AbsentFields -join ', ')" }
              else { ("all {0} stamp field(s) the detector reads are written by the install engine" -f $StampFields.Count) })

# ---------------------------------------------------------------------------
# THE USED-INSTALL REGRESSION. Found by running the F7 rebuild against an install
# that had actually been STARTED: the IDE seed-copies his settings into our pcp on
# first start and keeps its own bookkeeping there, so codetoolsoptions.xml,
# editoroptions.xml, laz_indentation.pas and projectsessions\ appear -- none of them
# ours. The layout check called them undeclared and the install engine exited 3,
# which means every REAL user's second rebuild would have failed while every gate
# stayed green (no gate had ever started the IDE before rebuilding).
# ---------------------------------------------------------------------------
Write-Head '-- The install after he has actually USED it --'
Reset-DriftFixture
foreach ($ideFile in @('editoroptions.xml', 'codetoolsoptions.xml', 'helpoptions.xml',
                       'inputhistory.xml', 'codetemplates.dci', 'laz_indentation.pas',
                       'anchordockingoptions.xml', 'jcfsettings.cfg')) {
    [System.IO.File]::WriteAllText((Join-Path $FxOurPcp $ideFile), 'written by the IDE itself')
}
New-Item -ItemType Directory -Force -Path (Join-Path $FxOurPcp 'projectsessions') | Out-Null
$Undeclared = Get-AefosIsolatedUndeclared -Pcp $FxOurPcp
Add-Check -Id 'USEDINSTALL-DECLARED' -Ok ($Undeclared.Count -eq 0) `
    -Detail $(if ($Undeclared.Count) { ("the IDE own config still reads as undeclared: {0}" -f (@($Undeclared | ForEach-Object { $_.Name }) -join ', ')) }
              else { 'the 9 config entries the IDE writes for itself are covered, so a rebuild of a USED install is not refused' })
# ...and the asymmetry that keeps the check worth having: a pattern is for HIS IDE's
# files, never a back door for OURS.
[System.IO.File]::WriteAllText((Join-Path $FxOurPcp 'aefos-undeclared.xml'), 'ours, and nobody declared it')
[System.IO.File]::WriteAllText((Join-Path $FxOurPcp 'mystery.exe'), 'not config, not declared')
[System.IO.File]::WriteAllText((Join-Path $FxOurPcp 'bin\stray.xml'), 'an xml in bin is NOT the IDE config surface')
# ASSIGNED first, never piped: Get-AefosIsolatedUndeclared returns with the leading
# comma so an empty result survives, and piping that hands ForEach-Object the whole
# array as ONE item (which then stringifies into nonsense). Its own documented
# calling convention, and the second time this file paid for it.
$Raw2 = Get-AefosIsolatedUndeclared -Pcp $FxOurPcp
$Undeclared2 = @($Raw2 | ForEach-Object { $_.Scope + ':' + $_.Name })
Add-Check -Id 'USEDINSTALL-STILL-STRICT' -Ok (($Undeclared2 -contains 'Pcp:aefos-undeclared.xml') -and
    ($Undeclared2 -contains 'Pcp:mystery.exe') -and ($Undeclared2 -contains 'Bin:stray.xml')) `
    -Detail ("an aefos* file, a stray exe and anything at all in <pcp>\bin are still refused: {0}" -f ($Undeclared2 -join ', '))

# ===========================================================================
# SCENARIOS
# ===========================================================================
$SabTouchTree = ($RunSabotage -contains 'TouchUserTree')
$SabTouchPcp  = ($RunSabotage -contains 'WriteIntoUserPcp')

function Invoke-Sabotage {
    param([string]$Where)
    if ($SabTouchTree) {
        $victim = Join-Path $FxLaz 'ide\packages\ideconfig\sabotage.inc'
        [System.IO.File]::WriteAllText($victim, "sabotage: something wrote into his tree during $Where")
        Write-Warn "  injected: wrote into HIS tree ($victim)"
    }
    if ($SabTouchPcp) {
        $victim = Join-Path $FxUserPcp 'aefos-sabotage.xml'
        [System.IO.File]::WriteAllText($victim, '<CONFIG/>')
        Write-Warn "  injected: wrote into HIS config ($victim)"
    }
}

# -- SCENARIO: nothing changed ---------------------------------------------
Write-Head '-- SCENARIO "NOTHING": he did not touch anything --'
Reset-DriftFixture
$before = Get-UserSide
$d = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
Invoke-Sabotage -Where 'NOTHING'
[void](Test-Drift -Id 'NOTHING' -Drift $d -Status 'Ok' `
    -Forbid @('LazarusVersion', 'LazarusRevision', 'FpcVersion', 'TreeMissing', 'VersionStampArmed',
              'MissingRuntime', 'PackagesAdded', 'HisIdeRebuilt', 'OurExeOlderThanHis'))
# Cold and warm, because the first number is mostly .NET warming up XmlDocument in
# this process and the second is what the work actually costs. The in-IDE reader is
# Pascal reading the same handful of small files, so both are upper bounds for it.
$warm = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
Add-Note -Id 'DETECT-COST' -Text ("{0:N1} ms cold, {1:N1} ms warm -- 4 small file reads, 2 XML loads, 3 stats, no hashing, no tree walk" -f $d.ElapsedMs, $warm.ElapsedMs)
# The budget exists to catch the day someone adds a tree walk or a hash of a 21 MB
# binary to a check that runs at every IDE start.
Add-Check -Id 'DETECT-CHEAP' -Ok ($warm.ElapsedMs -lt 250) -Detail ("{0:N1} ms warm (budget 250 ms)" -f $warm.ElapsedMs)
Test-UserSideUntouched -Id 'NOTHING-USERSIDE' -Before $before

# -- SCENARIO: he upgraded Lazarus -----------------------------------------
Write-Head '-- SCENARIO "UPGRADE": he updated Lazarus 4.8 -> 4.9 --'
Reset-DriftFixture
if ($RunSabotage -contains 'MuteVersionBump') {
    Write-Warn '  injected: the upgrade is NOT staged, so the detector has nothing to find'
} else {
    [System.IO.File]::WriteAllText((Join-Path $FxLaz 'ide\packages\ideconfig\version.inc'), "'4.9'`r`n")
    [System.IO.File]::WriteAllText((Join-Path $FxLaz 'ide\revision.inc'), "const RevisionStr = 'lazarus_4_9';`r`n")
}
# Snapshotted AFTER his own change: the invariant under test is that OUR operations
# leave his side alone, not that his side never changes -- his change IS the event.
$before = Get-UserSide
$d = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
Invoke-Sabotage -Where 'UPGRADE'
[void](Test-Drift -Id 'UPGRADE' -Drift $d -Status 'Stale' -Expect @('LazarusVersion') -Forbid @('TreeMissing'))
# The bomb is NOT armed by his upgrade alone -- our exe and our config both still say
# 4.8. Getting this wrong in either direction is the whole subtlety of the slice.
[void](Test-Drift -Id 'UPGRADE-NOT-ARMED' -Drift $d -Forbid @('VersionStampArmed'))
Test-UserSideUntouched -Id 'UPGRADE-USERSIDE' -Before $before
$code = Invoke-Reconciler -EngineArgs @('-TargetPcp', $FxOurPcp, '-SourceRoot', $FxPayload) -LogName 'upgrade-check'
Add-Check -Id 'UPGRADE-EXIT-STALE' -Ok ($code -eq 10) -Detail ("the reconciler reports STALE (exit {0}, expected 10)" -f $code)
Test-UserSideUntouched -Id 'UPGRADE-RECONCILE-USERSIDE' -Before $before

# -- SCENARIO: same version, new revision ----------------------------------
Write-Head '-- SCENARIO "REVISION": same version, different sources --'
Reset-DriftFixture
[System.IO.File]::WriteAllText((Join-Path $FxLaz 'ide\revision.inc'), "const RevisionStr = 'lazarus_4_8_1';`r`n")
$before = Get-UserSide
$d = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
[void](Test-Drift -Id 'REVISION' -Drift $d -Status 'Stale' -Expect @('LazarusRevision') -Forbid @('LazarusVersion'))
Test-UserSideUntouched -Id 'REVISION-USERSIDE' -Before $before

# -- SCENARIO: the FPC changed ---------------------------------------------
Write-Head '-- SCENARIO "FPC": the compiler that ships with his Lazarus changed --'
Reset-DriftFixture
Rename-Item -LiteralPath (Join-Path $FxLaz 'fpc\3.2.2') -NewName '3.4.0'
$before = Get-UserSide
$d = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
[void](Test-Drift -Id 'FPC' -Drift $d -Status 'Stale' -Expect @('FpcVersion'))
Test-UserSideUntouched -Id 'FPC-USERSIDE' -Before $before

# -- SCENARIO: he rebuilt his OWN IDE --------------------------------------
Write-Head '-- SCENARIO "HISREBUILD": he rebuilt his own Lazarus IDE --'
Reset-DriftFixture
$hisExePath = Join-Path $FxLaz 'lazarus.exe'
[System.IO.File]::WriteAllText($hisExePath, 'MZ his lazarus.exe, rebuilt by him, with his packages in it')
(Get-Item -LiteralPath $hisExePath).LastWriteTime = (Get-Date)
$before = Get-UserSide
$d = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
# His rebuild does NOT make our binary stale (they are independent), but it DOES
# make his exe the newer one, which is what makes his startlazarus pick the wrong
# IDE on a restart-after-package-install.
[void](Test-Drift -Id 'HISREBUILD' -Drift $d -Expect @('HisIdeRebuilt', 'OurExeOlderThanHis') `
    -Forbid @('LazarusVersion', 'FpcVersion') -Status 'Repairable')
Test-UserSideUntouched -Id 'HISREBUILD-USERSIDE' -Before $before
$code = Invoke-Reconciler -EngineArgs @('-TargetPcp', $FxOurPcp, '-SourceRoot', $FxPayload, '-Heal') -LogName 'hisrebuild-heal'
Add-Check -Id 'HISREBUILD-HEALED' -Ok ($code -eq 0) -Detail ("reconcile -Heal exits {0} (expected 0)" -f $code)
$d2 = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
[void](Test-Drift -Id 'HISREBUILD-AFTER' -Drift $d2 -Forbid @('OurExeOlderThanHis'))
Test-UserSideUntouched -Id 'HISREBUILD-HEAL-USERSIDE' -Before $before

# -- SCENARIO: he installed a package in HIS IDE ---------------------------
Write-Head '-- SCENARIO "PKGADD": he installed a package into his own IDE --'
Reset-DriftFixture -HisPackages @('rxtools', 'MetaDarkStyle')
$misc = Join-Path $FxUserPcp 'miscellaneousoptions.xml'
$xml = [xml](Get-Content -LiteralPath $misc -Raw)
$list = $xml.SelectSingleNode('//StaticAutoInstallPackages')
$item = $xml.CreateElement('Item3')
$item.SetAttribute('Value', 'virtualtreeview_package')
[void]$list.AppendChild($item)
$list.SetAttribute('Count', '3')
$xml.Save($misc)
$before = Get-UserSide
$d = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
[void](Test-Drift -Id 'PKGADD' -Drift $d -Status 'Stale' -Expect @('PackagesAdded') -Forbid @('PackagesRemoved'))
Add-Note -Id 'PKGADD-NAMES' -Text (@(@($d.Findings) | Where-Object { $_.Id -eq 'PackagesAdded' } | ForEach-Object { $_.Now }) -join ', ')
Test-UserSideUntouched -Id 'PKGADD-USERSIDE' -Before $before

# -- SCENARIO: he uninstalled one ------------------------------------------
Write-Head '-- SCENARIO "PKGREMOVE": he uninstalled a package from his own IDE --'
Reset-DriftFixture
$misc = Join-Path $FxUserPcp 'miscellaneousoptions.xml'
$xml = [xml](Get-Content -LiteralPath $misc -Raw)
$list = $xml.SelectSingleNode('//StaticAutoInstallPackages')
[void]$list.RemoveChild($list.SelectSingleNode('Item2'))
$list.SetAttribute('Count', '1')
$xml.Save($misc)
$before = Get-UserSide
$d = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
# Nothing broke: our IDE simply carries one package he no longer wants in his. It is
# reported and it does NOT nag for a rebuild.
[void](Test-Drift -Id 'PKGREMOVE' -Drift $d -Status 'Ok' -Expect @('PackagesRemoved') -Forbid @('PackagesAdded'))
Test-UserSideUntouched -Id 'PKGREMOVE-USERSIDE' -Before $before

# -- SCENARIO: his Lazarus is GONE -----------------------------------------
Write-Head '-- SCENARIO "TREEGONE": he uninstalled or moved Lazarus --'
Reset-DriftFixture
$before = Get-UserSide
$MovedTo = Join-Path $RunStageRoot 'lazarus-moved'
Rename-Item -LiteralPath $FxLaz -NewName 'lazarus-moved'
$d = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
[void](Test-Drift -Id 'TREEGONE' -Drift $d -Status 'Broken' -Expect @('TreeMissing'))
$code = Invoke-Reconciler -EngineArgs @('-TargetPcp', $FxOurPcp, '-SourceRoot', $FxPayload, '-Rebuild') -LogName 'treegone-rebuild'
Add-Check -Id 'TREEGONE-REFUSED' -Ok ($code -eq 11) `
    -Detail ("the reconciler REFUSES to rebuild with no tree to build against (exit {0}, expected 11)" -f $code)
$log = Get-Content -LiteralPath (Join-Path $RunStageRoot 'treegone-rebuild.log') -Raw
Add-Check -Id 'TREEGONE-EXPLAINED' -Ok (($log -match 'REFUSING to rebuild') -and ($log -match 'Reinstall Lazarus at the same path')) `
    -Detail 'it says what still works, what does not, and the three ways out'
Add-Check -Id 'TREEGONE-NO-GUESS' -Ok ($log -notmatch 'C:\\lazarus') `
    -Detail 'it does not go looking for some other Lazarus to build against'

# -- SCENARIO: he moved it and says where ----------------------------------
Write-Head '-- SCENARIO "TREEMOVED": he moved Lazarus and tells us where --'
$d = Get-AefosIdeDrift -Pcp $FxOurPcp -LazarusDir $MovedTo -SourceRoot $FxPayload
[void](Test-Drift -Id 'TREEMOVED' -Drift $d -Expect @('TreeMoved') -Forbid @('TreeMissing') -Status 'Stale')
Rename-Item -LiteralPath $MovedTo -NewName 'lazarus'
Test-UserSideUntouched -Id 'TREEGONE-USERSIDE' -Before $before

# -- SCENARIO: THE BOMB ----------------------------------------------------
Write-Head '-- SCENARIO "ARMED": our config stamp disagrees with our own exe --'
Reset-DriftFixture
$before = Get-UserSide
$ourEnv = Join-Path $FxOurPcp 'environmentoptions.xml'
$xml = [xml](Get-Content -LiteralPath $ourEnv -Raw)
$xml.SelectSingleNode('/CONFIG/EnvironmentOptions/Version').SetAttribute('Lazarus', '2.2.6')
$xml.Save($ourEnv)
# <pcp>\units is what main.pp deletes ENTIRELY (measured in F0). Planting something
# there proves the reconciler does the intent (drop the stale cache) rather than
# leaving it for the IDE to do with our bin\ in the blast radius.
New-Item -ItemType Directory -Force -Path (Join-Path $FxOurPcp 'units') | Out-Null
[System.IO.File]::WriteAllText((Join-Path $FxOurPcp 'units\stale.ppu'), 'a stale ppu from an older build')
$d = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
[void](Test-Drift -Id 'ARMED' -Drift $d -Status 'Repairable' -Expect @('VersionStampArmed'))
$armed = Get-DriftFinding -Drift $d -Id 'VersionStampArmed'
Add-Check -Id 'ARMED-EXPLAINS' -Ok (($null -ne $armed) -and ($armed.What -match 'main\.pp') -and ($armed.What -match 'DELETE')) `
    -Detail $(if ($null -eq $armed) { 'no VersionStampArmed finding to explain anything (see ARMED above)' }
              else { 'the finding names the code that would delete our own directory' })
$code = Invoke-Reconciler -EngineArgs @('-TargetPcp', $FxOurPcp, '-SourceRoot', $FxPayload) -LogName 'armed-report'
Add-Check -Id 'ARMED-REPORT-ONLY' -Ok (($code -eq 12) -and
    ((Get-Content -LiteralPath (Join-Path $FxOurPcp 'environmentoptions.xml') -Raw) -match '2\.2\.6')) `
    -Detail ("a run without -Heal changes nothing and asks (exit {0}, expected 12)" -f $code)
$code = Invoke-Reconciler -EngineArgs @('-TargetPcp', $FxOurPcp, '-SourceRoot', $FxPayload, '-Heal') -LogName 'armed-heal'
if ($RunSabotage -contains 'UnhealBomb') {
    $xml = [xml](Get-Content -LiteralPath $ourEnv -Raw)
    $xml.SelectSingleNode('/CONFIG/EnvironmentOptions/Version').SetAttribute('Lazarus', '2.2.6')
    $xml.Save($ourEnv)
    Write-Warn '  injected: the version stamp was re-armed after the heal'
}
Add-Check -Id 'ARMED-HEAL-EXIT' -Ok ($code -eq 0) -Detail ("reconcile -Heal exits {0} (expected 0)" -f $code)
$stampNow = ([xml](Get-Content -LiteralPath $ourEnv -Raw)).SelectSingleNode('/CONFIG/EnvironmentOptions/Version').GetAttribute('Lazarus')
Add-Check -Id 'ARMED-DISARMED' -Ok ($stampNow -eq '4.8') `
    -Detail ("<ourpcp>\environmentoptions.xml Version@Lazarus is now '{0}' (the version inside our exe)" -f $stampNow)
Add-Check -Id 'ARMED-UNITS-CLEARED' -Ok (-not (Test-Path -LiteralPath (Join-Path $FxOurPcp 'units'))) `
    -Detail 'the stale <pcp>\units cache is gone -- the same thing main.pp wanted, without <pcp>\bin going with it'
Add-Check -Id 'ARMED-BIN-INTACT' -Ok ((Test-Path -LiteralPath (Join-Path $FxOurPcp 'bin\lazarus.exe')) -and
    (@(Get-ChildItem -LiteralPath (Join-Path $FxOurPcp 'bin') -File).Count -ge 4)) `
    -Detail 'the Aefos IDE and its three runtime DLLs are untouched by the repair'
$d2 = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
[void](Test-Drift -Id 'ARMED-AFTER' -Drift $d2 -Status 'Ok' -Forbid @('VersionStampArmed'))
Test-UserSideUntouched -Id 'ARMED-USERSIDE' -Before $before

# -- SCENARIO: the IDE rebuilt ITSELF after his upgrade --------------------
Write-Head '-- SCENARIO "SELFREBUILT": he ran "Save and rebuild IDE" after upgrading --'
Reset-DriftFixture
# His tree is now 4.9, and the in-IDE rebuild produced a 4.9 exe into OUR bin --
# while our config still says 4.8, because the 4.8 exe wrote it. This is the exact
# path that arms the bomb with no installer anywhere near it.
[System.IO.File]::WriteAllText((Join-Path $FxLaz 'ide\packages\ideconfig\version.inc'), "'4.9'`r`n")
$before = Get-UserSide
$ourExePath = Join-Path $FxOurPcp 'bin\lazarus.exe'
[System.IO.File]::WriteAllText($ourExePath, 'MZ Aefos IDE rebuilt from inside the IDE against 4.9')
(Get-Item -LiteralPath $ourExePath).LastWriteTime = (Get-Date).AddMinutes(5)
$d = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
[void](Test-Drift -Id 'SELFREBUILT' -Drift $d -Expect @('SelfRebuilt', 'VersionStampArmed', 'LazarusVersion'))
Add-Check -Id 'SELFREBUILT-SOURCE' -Ok ($d.ExeVersion.Source -like 'tree*') `
    -Detail ("the version inside the exe is read from the TREE, not the stamp: '{0}' -> {1}" -f $d.ExeVersion.Source, $d.ExeVersion.Version)
$armed = Get-DriftFinding -Drift $d -Id 'VersionStampArmed'
Add-Check -Id 'SELFREBUILT-DIRECTION' -Ok (($null -ne $armed) -and ($armed.Was -eq '4.8') -and ($armed.Now -eq '4.9')) `
    -Detail $(if ($null -eq $armed) { 'no VersionStampArmed finding, so the direction of the heal cannot be judged (see SELFREBUILT above)' }
              else { ("config says {0}, binary is {1} -- healing the WRONG way here would arm it instead" -f $armed.Was, $armed.Now) })
$code = Invoke-Reconciler -EngineArgs @('-TargetPcp', $FxOurPcp, '-SourceRoot', $FxPayload, '-Heal') -LogName 'selfrebuilt-heal'
$stampNow = ([xml](Get-Content -LiteralPath (Join-Path $FxOurPcp 'environmentoptions.xml') -Raw)).SelectSingleNode('/CONFIG/EnvironmentOptions/Version').GetAttribute('Lazarus')
Add-Check -Id 'SELFREBUILT-HEALED' -Ok ($stampNow -eq '4.9') `
    -Detail ("the config now says '{0}' -- the version of the binary that is actually there (reconcile exit {1}, still STALE because the stamp is old)" -f $stampNow, $code)
Test-UserSideUntouched -Id 'SELFREBUILT-USERSIDE' -Before $before

# -- SCENARIO: a runtime DLL vanished --------------------------------------
Write-Head '-- SCENARIO "DLLGONE": a runtime DLL is missing from our bin --'
Reset-DriftFixture
$before = Get-UserSide
Remove-Item -LiteralPath (Join-Path $FxOurPcp 'bin\libvterm.dll') -Force
$d = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
[void](Test-Drift -Id 'DLLGONE' -Drift $d -Status 'Repairable' -Expect @('MissingRuntime'))
$code = Invoke-Reconciler -EngineArgs @('-TargetPcp', $FxOurPcp, '-SourceRoot', $FxPayload, '-Heal') -LogName 'dllgone-heal'
if ($RunSabotage -contains 'HideDll') {
    Remove-Item -LiteralPath (Join-Path $FxOurPcp 'bin\libvterm.dll') -Force -ErrorAction SilentlyContinue
    Write-Warn '  injected: the DLL was deleted again after the heal'
}
Add-Check -Id 'DLLGONE-HEALED' -Ok ((Test-Path -LiteralPath (Join-Path $FxOurPcp 'bin\libvterm.dll')) -and ($code -eq 0)) `
    -Detail ("libvterm.dll is back beside our exe (reconcile exit {0})" -f $code)
$d2 = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
[void](Test-Drift -Id 'DLLGONE-AFTER' -Drift $d2 -Status 'Ok' -Forbid @('MissingRuntime'))
Test-UserSideUntouched -Id 'DLLGONE-USERSIDE' -Before $before

# -- SCENARIO: a stamp from before this slice ------------------------------
Write-Head '-- SCENARIO "SCHEMA1": an install made before the stamp carried his exe --'
Reset-DriftFixture -StampSchema 1
[System.IO.File]::WriteAllText((Join-Path $FxLaz 'lazarus.exe'), 'MZ his lazarus.exe, rebuilt by him')
$before = Get-UserSide
$d = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
# The honest answer to a question we cannot answer is "I cannot answer it", never a
# clean bill of health.
[void](Test-Drift -Id 'SCHEMA1' -Drift $d -Expect @('HisIdeRebuiltUnknown') -Forbid @('HisIdeRebuilt'))
Test-UserSideUntouched -Id 'SCHEMA1-USERSIDE' -Before $before

# -- SCENARIO: nothing installed -------------------------------------------
Write-Head '-- SCENARIO "NOTINSTALLED": there is no isolated IDE here --'
Reset-DriftFixture
Remove-Item -LiteralPath $FxOurPcp -Recurse -Force
$d = Get-AefosIdeDrift -Pcp $FxOurPcp -SourceRoot $FxPayload
Add-Check -Id 'NOTINSTALLED' -Ok ($d.Status -eq 'NotInstalled') -Detail ("status={0}" -f $d.Status)
$code = Invoke-Reconciler -EngineArgs @('-TargetPcp', $FxOurPcp, '-SourceRoot', $FxPayload, '-Heal') -LogName 'notinstalled'
Add-Check -Id 'NOTINSTALLED-EXIT' -Ok ($code -eq 2) -Detail ("the reconciler says so and stops (exit {0}, expected 2)" -f $code)

# ===========================================================================
# LIVE -- the two things a fixture cannot prove
# ===========================================================================
if ($RunLive) {
    Write-Head '-- LIVE: a real built isolated IDE --'
    $LiveOurPcp = ''
    $LiveTree   = ''
    if (-not [string]::IsNullOrWhiteSpace($RunLiveStage)) {
        foreach ($candidate in @('aefospcp', 'profile\AppData\Local\Aefos\lazarus')) {
            $p = Join-Path $RunLiveStage $candidate
            if (Test-Path -LiteralPath (Join-Path $p 'bin\lazarus.exe')) { $LiveOurPcp = $p; break }
        }
        foreach ($candidate in @('lazarus')) {
            $p = Join-Path $RunLiveStage $candidate
            if (Test-Path -LiteralPath (Join-Path $p 'lazbuild.exe')) { $LiveTree = $p; break }
        }
    }
    if ([string]::IsNullOrWhiteSpace($LiveOurPcp) -or [string]::IsNullOrWhiteSpace($LiveTree)) {
        Add-Skip -Id 'LIVE' -Why "no built isolated IDE to run: pass -LiveStage <stage with aefospcp\bin\lazarus.exe and lazarus\>. The F0 probe (tests\lazarus-installer\run-isolated-ide-probe.ps1 -Experiment Exp2) is what produces one."
    }
    elseif (Test-AefosIsolatedSamePath $LiveOurPcp $RealOurPcp) {
        Add-Skip -Id 'LIVE' -Why 'the live stage IS the real installed IDE. Refusing to experiment on it.'
    }
    else {
        Write-Host ("live IDE  : {0}" -f (Join-Path $LiveOurPcp 'bin\lazarus.exe'))
        Write-Host ("live tree : {0}" -f $LiveTree)

        # The modal is a real modal on the IDE main thread; nothing happens until a
        # button is pressed. BM_CLICK on the child button works on an unfocused
        # window, so the gate never has to fight for the foreground.
        Add-Type -Namespace AefosDrift -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
[DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr hWnd, EnumWindowsProc lpEnumFunc, IntPtr lParam);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr hWnd, System.Text.StringBuilder s, int n);
[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr hWnd, System.Text.StringBuilder s, int n);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
[DllImport("user32.dll")] public static extern IntPtr SendMessageW(IntPtr hWnd, uint msg, IntPtr wp, IntPtr lp);
public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
public static string Caption(IntPtr h) {
    var sb = new System.Text.StringBuilder(512); GetWindowTextW(h, sb, sb.Capacity); return sb.ToString();
}
public static string ClassOf(IntPtr h) {
    var sb = new System.Text.StringBuilder(256); GetClassNameW(h, sb, sb.Capacity); return sb.ToString();
}
public static System.Collections.Generic.List<IntPtr> TopWindows(uint wantPid) {
    var res = new System.Collections.Generic.List<IntPtr>();
    EnumWindows(delegate(IntPtr h, IntPtr l) {
        uint pid; GetWindowThreadProcessId(h, out pid);
        if (pid == wantPid && IsWindowVisible(h)) res.Add(h);
        return true; }, IntPtr.Zero);
    return res;
}
public static System.Collections.Generic.List<IntPtr> Children(IntPtr parent) {
    var res = new System.Collections.Generic.List<IntPtr>();
    EnumChildWindows(parent, delegate(IntPtr h, IntPtr l) { res.Add(h); return true; }, IntPtr.Zero);
    return res;
}
public static bool ClickButton(IntPtr parent, string captionPart) {
    foreach (IntPtr c in Children(parent)) {
        if (ClassOf(c).IndexOf("Button", System.StringComparison.OrdinalIgnoreCase) >= 0 &&
            Caption(c).Replace("&","").IndexOf(captionPart, System.StringComparison.OrdinalIgnoreCase) >= 0) {
            SendMessageW(c, 0x00F5, IntPtr.Zero, IntPtr.Zero);
            return true;
        }
    }
    return false;
}
'@

        $LiveBin  = Join-Path $LiveOurPcp 'bin'
        $LiveExe  = Join-Path $LiveBin 'lazarus.exe'
        $LiveUnits= Join-Path $LiveOurPcp 'units'
        $LiveEnv  = Join-Path $LiveOurPcp 'environmentoptions.xml'

        function Get-LiveNames {
            param([string]$Root)
            if (-not (Test-Path -LiteralPath $Root)) { return , @() }
            $full = [System.IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
            return , @([System.IO.Directory]::EnumerateFiles($Root, '*', [System.IO.SearchOption]::AllDirectories) |
                ForEach-Object { $_.Substring($full.Length) } | Sort-Object)
        }

        function Start-LiveIde {
            param([string]$Label, [string[]]$Buttons, [int]$WaitSeconds = 40)
            $binBefore   = Get-LiveNames -Root $LiveBin
            $unitsBefore = Get-LiveNames -Root $LiveUnits
            $log = Join-Path $RunStageRoot ('live-' + $Label + '.log')
            # The IDE we are starting has the Aefos package INSIDE it, and that package
            # opens the shared brain (%APPDATA%\Aefos: memory, settings, sessions,
            # aefos.db) at startup. A gate must not write in the owner's real brain to
            # make a point, so the profile is redirected into the stage for the child
            # process and restored afterwards. The pcp is passed explicitly, so this
            # only moves what our own package would touch.
            $saveProfile = $env:USERPROFILE
            $saveAppData = $env:APPDATA
            $saveLocal   = $env:LOCALAPPDATA
            $sandbox = Join-Path $RunStageRoot 'live-profile'
            New-Item -ItemType Directory -Force -Path @($sandbox, (Join-Path $sandbox 'AppData\Roaming'), (Join-Path $sandbox 'AppData\Local')) | Out-Null
            $env:USERPROFILE  = $sandbox
            $env:APPDATA      = (Join-Path $sandbox 'AppData\Roaming')
            $env:LOCALAPPDATA = (Join-Path $sandbox 'AppData\Local')
            $proc = $null
            try {
                $proc = Start-Process -FilePath $LiveExe -PassThru -ErrorAction Stop -ArgumentList @(
                    "--pcp=$LiveOurPcp", "--debug-log=$log", '--no-splash-screen')
            } finally {
                $env:USERPROFILE  = $saveProfile
                $env:APPDATA      = $saveAppData
                $env:LOCALAPPDATA = $saveLocal
            }
            $windows = @()
            $clicked = @()
            try {
                $deadline = (Get-Date).AddSeconds($WaitSeconds)
                while ((Get-Date) -lt $deadline) {
                    Start-Sleep -Milliseconds 700
                    if ($proc.HasExited) { break }
                    foreach ($h in [AefosDrift.Win]::TopWindows([uint32]$proc.Id)) {
                        $cap = [AefosDrift.Win]::Caption($h)
                        if ([string]::IsNullOrWhiteSpace($cap)) { continue }
                        if ($windows -notcontains $cap) { $windows += $cap }
                        foreach ($b in $Buttons) {
                            if ([AefosDrift.Win]::ClickButton($h, $b)) { $clicked += ($cap + ' -> [' + $b + ']'); Start-Sleep -Milliseconds 1200; break }
                        }
                    }
                }
                Start-Sleep -Seconds 3
            } finally {
                try { if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } } catch { }
                Start-Sleep -Milliseconds 800
            }
            $binAfter = Get-LiveNames -Root $LiveBin
            return [pscustomobject]@{
                Windows   = $windows
                Clicked   = $clicked
                BinLost   = @($binBefore | Where-Object { $binAfter -notcontains $_ })
                UnitsLost = @($unitsBefore | Where-Object { (Get-LiveNames -Root $LiveUnits) -notcontains $_ })
                UnitsGone = (-not (Test-Path -LiteralPath $LiveUnits))
                ExeThere  = (Test-Path -LiteralPath $LiveExe)
            }
        }

        # ---- LIVE-BOMB -------------------------------------------------
        Write-Head '-- LIVE-BOMB: a divergent stamp, and what is left of <pcp>\bin --'
        $treeInfo = Get-AefosLazarusTreeInfo -LazarusDir $LiveTree
        $hisExeInfo = Get-Item -LiteralPath $treeInfo.LazarusExe
        $liveStamp = [ordered]@{
            schema = 2; builtUtc = ([DateTime]::UtcNow.AddMinutes(-10).ToString('yyyy-MM-ddTHH:mm:ssZ'))
            lazarusDir = $treeInfo.LazarusDir; lazarusVersion = $treeInfo.Version
            lazarusRevision = $treeInfo.Revision; fpcVersion = $treeInfo.FpcVersion
            lazarusExeSize = $hisExeInfo.Length
            lazarusExeMtimeUtc = $hisExeInfo.LastWriteTimeUtc.ToString('yyyy-MM-ddTHH:mm:ssZ')
            builtAgainst = ("{0}/{1}" -f $treeInfo.Version, $treeInfo.Revision)
            userPcp = ''; sourceRoot = $RunSourceRoot; ideExe = $LiveExe
            importOutcome = 'Imported'; imported = @(); leftOut = @()
        }
        [System.IO.File]::WriteAllText((Join-Path $LiveOurPcp 'aefos-ide.json'),
            (([pscustomobject]$liveStamp | ConvertTo-Json -Depth 4) + "`r`n"))
        # Our exe must not read as self-rebuilt for this experiment.
        (Get-Item -LiteralPath $LiveExe).LastWriteTime = (Get-Date).AddMinutes(-30)

        # Canaries: one name that sorts BEFORE lazarus.exe, one AFTER, one inside
        # <pcp>\units. Where a file sorts is what decides whether it lives.
        New-Item -ItemType Directory -Force -Path $LiveUnits | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $LiveBin 'aaa-aefos-canary.dll'), 'sorts BEFORE lazarus.exe')
        [System.IO.File]::WriteAllText((Join-Path $LiveBin 'zzz-aefos-canary.dll'), 'sorts AFTER lazarus.exe')
        [System.IO.File]::WriteAllText((Join-Path $LiveUnits 'aefos-canary.txt'), 'in <pcp>\units')

        $xml = [xml](Get-Content -LiteralPath $LiveEnv -Raw)
        $xml.SelectSingleNode('/CONFIG/EnvironmentOptions/Version').SetAttribute('Lazarus', '2.2.6')
        $xml.Save($LiveEnv)

        $dLive = Get-AefosIdeDrift -Pcp $LiveOurPcp -SourceRoot $RunSourceRoot
        Add-Check -Id 'LIVE-DETECT-ARMED' -Ok (@(@($dLive.Findings) | Where-Object { $_.Id -eq 'VersionStampArmed' }).Count -eq 1) `
            -Detail ("the detector calls it before the IDE ever starts: status={0}" -f $dLive.Status)

        $runA = Start-LiveIde -Label 'armed' -Buttons @('Upgrade', 'Downgrade')
        Write-Host ("  windows : {0}" -f ($runA.Windows -join ' | '))
        Write-Host ("  clicked : {0}" -f $(if ($runA.Clicked.Count) { ($runA.Clicked -join ' ; ') } else { '(none)' }))
        Add-Note -Id 'LIVE-BIN-LOST' -Text ("{0} file(s) lost from <pcp>\bin: {1}" -f $runA.BinLost.Count,
            $(if ($runA.BinLost.Count) { ($runA.BinLost -join ', ') } else { 'none' }))
        Add-Note -Id 'LIVE-UNITS' -Text ("<pcp>\units gone = {0}" -f $runA.UnitsGone)
        # THE ANSWER TO "does <pcp>\bin survive": the exe and everything sorting after
        # it does, because the running exe is locked and the delete loop exits on the
        # first failure. Anything sorting BEFORE it does not.
        Add-Check -Id 'LIVE-BOMB-FIRED' -Ok (($runA.BinLost -contains 'aaa-aefos-canary.dll') -or $runA.UnitsGone) `
            -Detail 'with a divergent stamp the IDE really does run the delete'
        Add-Check -Id 'LIVE-EXE-SURVIVED' -Ok $runA.ExeThere -Detail 'our lazarus.exe survived (it is locked, and it sorts first)'
        Add-Check -Id 'LIVE-LATE-SURVIVED' -Ok ($runA.BinLost -notcontains 'zzz-aefos-canary.dll') `
            -Detail 'a file sorting AFTER lazarus.exe survived -- which is exactly why the DLL names are checked before every copy'

        # ---- LIVE-HEAL --------------------------------------------------
        Write-Head '-- LIVE-HEAL: reconcile, then start it again --'
        [System.IO.File]::WriteAllText((Join-Path $LiveBin 'aaa-aefos-canary.dll'), 'sorts BEFORE lazarus.exe')
        New-Item -ItemType Directory -Force -Path $LiveUnits | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $LiveUnits 'aefos-canary.txt'), 'in <pcp>\units')
        $code = Invoke-Reconciler -EngineArgs @('-TargetPcp', $LiveOurPcp, '-SourceRoot', $RunSourceRoot, '-Heal') -LogName 'live-heal'
        Add-Check -Id 'LIVE-HEAL-EXIT' -Ok ($code -eq 0) -Detail ("reconcile -Heal exits {0}" -f $code)
        $runB = Start-LiveIde -Label 'healed' -Buttons @('Upgrade', 'Downgrade')
        Write-Host ("  windows : {0}" -f ($runB.Windows -join ' | '))
        Add-Check -Id 'LIVE-NO-PROMPT' -Ok (@($runB.Windows | Where-Object { $_ -match 'grade' }).Count -eq 0) `
            -Detail 'no Upgrade/Downgrade window at all on the healed start'
        Add-Check -Id 'LIVE-NOTHING-LOST' -Ok ($runB.BinLost.Count -eq 0) `
            -Detail ("nothing was deleted from <pcp>\bin on the healed start ({0} lost)" -f $runB.BinLost.Count)

        # ---- LIVE-GONE ---------------------------------------------------
        Write-Head '-- LIVE-GONE: his Lazarus is not there any more. Does ours still start? --'
        $treeParent = Split-Path -Parent $LiveTree
        $treeLeaf   = Split-Path -Leaf $LiveTree
        $movedLeaf  = $treeLeaf + '-moved-by-gate'
        Rename-Item -LiteralPath $LiveTree -NewName $movedLeaf
        try {
            $dGone = Get-AefosIdeDrift -Pcp $LiveOurPcp -SourceRoot $RunSourceRoot
            Add-Check -Id 'LIVE-GONE-DETECTED' -Ok (@(@($dGone.Findings) | Where-Object { $_.Id -eq 'TreeMissing' }).Count -eq 1) `
                -Detail ("status={0}" -f $dGone.Status)
            $runC = Start-LiveIde -Label 'treegone' -Buttons @('OK', 'Ignore', 'Continue') -WaitSeconds 45
            Write-Host ("  windows : {0}" -f ($runC.Windows -join ' | '))
            Add-Note -Id 'LIVE-GONE-WINDOWS' -Text ($runC.Windows -join ' | ')
            Add-Check -Id 'LIVE-GONE-STARTS' -Ok ($runC.Windows.Count -gt 0) `
                -Detail 'the Aefos IDE still comes up with his Lazarus missing (it cannot compile, and the reconciler says so)'
        } finally {
            Rename-Item -LiteralPath (Join-Path $treeParent $movedLeaf) -NewName $treeLeaf
        }
    }
} else {
    Add-Skip -Id 'LIVE' -Why 'the live proofs (the real IDE deleting <pcp>\bin, and starting with his tree gone) were not requested. Pass -Live -LiveStage <stage>.'
}

# ===========================================================================
# THE REAL MACHINE GUARD
# ===========================================================================
Write-Head '-- Guard: this run must not have touched the real IDE or the real brain --'
$touched = @()
foreach ($f in $RealGuard.Keys) {
    if (-not (Test-Path -LiteralPath $f)) { $touched += ('deleted ' + $f); continue }
    if ((Get-Sha256 -Path $f) -ne $RealGuard[$f]) { $touched += ('modified ' + $f) }
}
Add-Check -Id 'REALIDE-UNTOUCHED' -Ok ($touched.Count -eq 0) `
    -Detail $(if ($touched.Count) { ($touched -join '; ') } else { ("{0} real file(s) verified unchanged" -f $RealGuard.Count) })

# ===========================================================================
# VERDICT
# ===========================================================================
Write-Host ''
Write-Host '=================================================================='
if ($Script:Notes.Count -gt 0) {
    Write-Host 'MEASUREMENTS'
    foreach ($n in $Script:Notes) { Write-Host ("  {0,-24} {1}" -f $n.Id, $n.Text) }
    Write-Host '=================================================================='
}
if ($Script:Skipped.Count -gt 0) {
    Write-Warn 'UNANSWERED CHECKS:'
    foreach ($s in $Script:Skipped) {
        Write-Warn ("  * {0}" -f $s.Id)
        Write-Host ("      {0}" -f $s.Why) -ForegroundColor DarkYellow
    }
    Write-Host '=================================================================='
}
$failed = @($Script:Checks | Where-Object { -not $_.Ok })
Write-Host ("checks: {0} passed, {1} failed, {2} skipped" -f `
    @($Script:Checks | Where-Object { $_.Ok }).Count, $failed.Count, $Script:Skipped.Count)
if ($RunSabotage.Count -gt 0) {
    Write-Warn ("SABOTAGE WAS ACTIVE ({0}) - a failure here is the DETECTOR working, not a product defect." -f ($RunSabotage -join ', '))
}
if (-not $RunKeepStage) {
    Remove-Item -LiteralPath $RunStageRoot -Recurse -Force -ErrorAction SilentlyContinue
} else {
    Write-Host "stage kept: $RunStageRoot"
}
if ($failed.Count -gt 0) {
    foreach ($f in $failed) { Write-Bad ("  FAILED: {0} - {1}" -f $f.Id, $f.Detail) }
    Write-Bad 'DRIFT + RECONCILE GATE: FAIL.'
    exit 1
}
Write-Ok 'DRIFT + RECONCILE GATE: PASS - every event on his side is detected, reconciling fixes what it says it fixes, and his side never moved.'
exit 0
