<#
.SYNOPSIS
    ROUND-TRIP GATE for the Aefos AI Lazarus edition: install then uninstall on a
    disposable Lazarus, and PROVE the IDE came back the way it was found.

.DESCRIPTION
    WHY THIS FILE EXISTS
    --------------------
    Lazarus releases are frozen because our install/uninstall damaged a REAL
    user's IDE. Two field incidents, both paid for in someone else's working day:

      * packagefiles.xml was rewritten with Count="0" (the PowerShell XML adapter
        shadows XmlNode.Name with the <Name> child, so a filter on 'Item*' matched
        nothing). Lazarus reads that list BY INDEX, so the IDE loaded ZERO package
        links and silently dropped every third-party component package the user
        had installed.
      * A stale package left in <StaticAutoInstallPackages> aborted every later
        IDE rebuild the user attempted ("Unable to open the package ...").

    Both engines now carry long comments explaining the fix. Comments are not a
    test. The maintainer's acceptance criterion is one sentence:

        "Uninstalling Aefos must leave the user's IDE EXACTLY as it was before."

    Today that is an opinion. This script makes it an executable verdict, and it
    is meant to be a PERMANENT RELEASE GATE for the Lazarus edition -- the twin of
    the "prove the installer INSTALLS" rule that already rides in
    installer\lazarus\Aefos-Lazarus.iss (a packaging hole passes the dev gate and
    only a real install catches it). This is the other half: prove it UNINSTALLS
    WITHOUT A TRACE.

    WHAT IT DOES
    ------------
      1. STAGE a disposable copy of a Lazarus tree (never C:\lazarus, never
         %LOCALAPPDATA%\lazarus), with any residue of a PREVIOUS Aefos install
         stripped from the copy so the baseline is an Aefos-free IDE.
      2. PLANT realistic third-party state into an isolated pcp: package links with
         the names from the field report (rxtools, MetaDarkStyle,
         virtualtreeview_package) pointing at real .lpk files, an IDE install list
         holding a package that is NOT ours, user preferences in
         environmentoptions.xml (including the three debugger/disk-diff keys the
         installer used to overwrite before the 2026-07-27 only-ADD rule), and a
         PREEXISTING sqlite3.dll beside lazarus.exe whose bytes are NOT ours.
      3. SNAPSHOT BEFORE (size + mtime for the whole tree, SHA-256 for every file
         that can carry state: the Lazarus dir root and the entire pcp).
      4. Run the SHIPPED installer/uninstaller engines, through the SAME
         powershell.exe host and the SAME parameters Inno Setup uses
         ([Run]/[UninstallRun] in Aefos-Lazarus.iss).
      5. SNAPSHOT AFTER, DIFF, and fail on any difference that is not on an
         explicitly justified allowlist, plus a set of semantic checks on the
         config files Lazarus reads BY INDEX.

    THE RULE THIS SCRIPT OBEYS
    --------------------------
    It EXERCISES the shipped scripts; it does not reimplement them. A test that
    copies the code under test only tests the copy. The single place it reaches
    INSIDE a shipped file is a static check, done through the PowerShell AST
    (FunctionDefinitionAst), asserting the twin copies of Set-AefosIndexedList in
    the two engines are still identical -- the engines ship standalone, so that
    helper is duplicated on purpose and drifting copies would be a silent
    regression of the exact bug that started all of this.

    DECISION 1 -- THE REAL IDE REBUILD IS ALWAYS RUN. NO "FAST MODE".
    ----------------------------------------------------------------
    A Lazarus design package is STATICALLY LINKED into lazarus.exe: installing is
    a `lazbuild --build-ide`, which takes minutes and needs FPC. It is tempting to
    offer a flag that skips it and exercises "everything else". It is not offered,
    because the rebuild is the ONLY step that can destroy the user's IDE: it is
    what replaces lazarus.exe, what consumes <StaticAutoInstallPackages>, and what
    rewrites packagefiles.xml. A run without it would be a green light for the
    part that was never dangerous. The cost of iterating is paid instead by
    -KeepStage + -VerifyOnly (below), which re-runs the DETECTOR in seconds
    against the state a real round-trip left behind.

    DECISION 2 -- WHERE THE DISPOSABLE LAZARUS COMES FROM.
    -----------------------------------------------------
    -LazarusSource (default D:\lazarus, the partner-machine copy already used as a
    sandbox here) is COPIED to a scratch stage; the source is only read. Nothing
    assumes that tree exists: if it is missing, or has no lazbuild.exe /
    lazarus.exe / fpc\<ver>, the script fails with the exact path it wanted. The
    script also REFUSES to run against the machine's real Lazarus (the one named
    in %LOCALAPPDATA%\lazarus\environmentoptions.xml) and re-verifies at the end
    that the real IDE binary and the real pcp were not touched.

    WHAT THIS GATE DOES NOT COVER -- read before trusting it
    --------------------------------------------------------
      * Inno Setup itself. The [Files]/[UninstallRun] wiring, the {app} tree
        removal, the wizard, elevation and the per-user vs elevated %LOCALAPPDATA%
        split are NOT exercised; only the two PowerShell engines Inno calls are.
        A packaging hole is still the sibling "prove it INSTALLS" gate's job.
      * The .lpk source tree is taken from the repo, not from a packed {app}.
      * %APPDATA%\Aefos\ (mcp-bridge.ps1, aefos.db, the about logo, the bundled
        addon) is written by the .iss, not by these engines, and is out of scope.
      * -Method Rebuild. The uninstaller's opt-in rebuild path is deliberately not
        exercised: Inno never selects it, and running it needs a second full IDE
        rebuild.
      * A restore whose backup is MISSING (the "could not finish" notice path).
      * Registry, Start-menu, PATH.
      * CONTENT of files deep inside the Lazarus tree. Every file is fingerprinted,
        but SHA-256 is computed only where state can hide - the Lazarus dir ROOT
        (lazarus.exe and every DLL we drop) and the whole pcp. Deeper files are
        judged by size + last-write time, which catches any write but could in
        principle miss a same-size, same-timestamp rewrite.
      * Whether the ACCEPTED DIVERGENCES at the end are acceptable. The gate only
        guarantees the list cannot grow without someone editing Get-AllowList.
      * Anything about whether the installed IDE is USABLE -- that is the install
        engine's own runnable gate, not this one.

.PARAMETER LazarusSource
    Lazarus tree to clone into the stage. Read-only. Default D:\lazarus.

.PARAMETER StageRoot
    Where the disposable copy lives. Default %TEMP%\aefos-laz-roundtrip-<rand>.

.PARAMETER SourceRoot
    Root holding packages\Lazarus\Aefos.Lazarus.IDE.lpk. Default: the repo root.

.PARAMETER Sabotage
    FAULT INJECTION, applied AFTER the uninstall, to prove the detector has teeth.
    A gate that never fails is not a gate. Values:
      DropUserPackage   - delete one of the USER'S package links (the field bug).
      PackageLinkCount  - write Count="0" on UserPkgLinks (the field bug's cause).
      InstallListCount  - write a too-small Count on StaticAutoInstallPackages.
      ExeMismatch       - append a byte to lazarus.exe (restore not byte-exact).
      LeaveFile         - drop a stray file beside lazarus.exe.
      WipeUserPref      - flip one unrelated user preference in environmentoptions.

.PARAMETER VerifyOnly
    Skip stage/plant/install/uninstall; load the BEFORE snapshot from an existing
    stage (-StageRoot) and re-run sabotage + snapshot + diff. Seconds, not minutes.
    Requires a previous run with -KeepStage.

.PARAMETER KeepStage
    Do not delete the stage at the end (required to later use -VerifyOnly).

.PARAMETER NoForeignSqlite
    Do not plant a preexisting third-party sqlite3.dll beside lazarus.exe. Only
    for isolating a failure -- the plant is part of the gate.

.EXAMPLE
    pwsh -File tests\lazarus-installer\run-roundtrip-gate.ps1 -KeepStage
    Full round-trip on a disposable Lazarus. This is THE gate.

.EXAMPLE
    pwsh -File tests\lazarus-installer\run-roundtrip-gate.ps1 -VerifyOnly `
         -StageRoot <stage from a previous run> -Sabotage PackageLinkCount
    Re-run only the detector, with a fault injected: proves the gate fails.
#>

[CmdletBinding()]
param(
    [string]$LazarusSource = 'D:\lazarus',
    [string]$StageRoot,
    [string]$SourceRoot,
    [ValidateSet('DropUserPackage', 'PackageLinkCount', 'InstallListCount',
                 'ExeMismatch', 'LeaveFile', 'WipeUserPref')]
    [string[]]$Sabotage = @(),
    [switch]$VerifyOnly,
    [switch]$KeepStage,
    [switch]$NoForeignSqlite
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PkgName = 'Aefos.Lazarus.IDE'

# Package links planted in the pcp. The names are the ones from the field report;
# two of them are links only (never built), one is also in the IDE install list so
# the rebuild really has to carry a package that is NOT ours.
$ThirdPartyPkgs      = @('rxtools', 'MetaDarkStyle', 'virtualtreeview_package')
$ThirdPartyInstalled = @('rxtools')

$Script:Checks   = @()   # {Id, Ok, Detail}
$Script:Residues = @()   # accepted-but-real divergences, printed loudly at the end
$Script:Skipped  = @()   # checks the environment could not answer - never silent

# SHA-256 through .NET rather than Get-FileHash: the gate must run identically
# from a plain console, from a CI step and from a POSIX shell wrapper (Git Bash
# rewrites PSModulePath, and PowerShell then cannot autoload Utility at all).
# It is also several times faster over the ~60k files of a Lazarus tree.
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
    if ($Ok) { Write-Host ("  [PASS] {0,-22} {1}" -f $Id, $Detail) -ForegroundColor Green }
    else     { Write-Host ("  [FAIL] {0,-22} {1}" -f $Id, $Detail) -ForegroundColor Red }
}

function Add-Residue {
    param([string]$What, [string]$Why)
    $Script:Residues += [pscustomobject]@{ What = $What; Why = $Why }
}

# A check the environment made unanswerable. It does not fail the gate, but it is
# NEVER swallowed: an unanswered check that nobody notices is worse than no check.
function Add-Skip {
    param([string]$Id, [string]$Why)
    $Script:Skipped += [pscustomobject]@{ Id = $Id; Why = $Why }
    Write-Host ("  [SKIP] {0,-22} {1}" -f $Id, $Why) -ForegroundColor Yellow
}

# ---------------------------------------------------------------------------
# THE ALLOWLIST. Every entry is a promise about what MAY differ after a
# round-trip. Read it as the definition of "exactly as it was": anything not
# matched here fails the gate. Kinds:
#   Ours       - a file we create and remove again; the diff is our own churn.
#   Rebuild    - compiler output of `lazbuild --build-ide`. An IDE rebuild is what
#                "install" MEANS on Lazarus, and the user's own Package >
#                Install/Uninstall Packages rewrites exactly the same files. Not
#                restorable, and not state: it is regenerated output.
#   Regenerated- rewritten from scratch by a tool on every run (timestamps, etc.);
#                its CONTENT is judged by a semantic CFG-* check instead.
#   Residue    - a divergence we currently ACCEPT but should not: a promise we are
#                not keeping. Printed in a loud block at the end so the list can
#                never grow quietly.
# ---------------------------------------------------------------------------
function Get-AllowList {
    @(
        # -- Lazarus directory ------------------------------------------------
        [pscustomobject]@{ Scope='Laz'; Pattern='lazarus.old.exe'; Change='Any'; Kind='Rebuild'
            Why='lazbuild renames the previous lazarus.exe aside on EVERY --build-ide, including the user own rebuilds. It is lazbuild rolling backup, not user state.' }
        [pscustomobject]@{ Scope='Laz'; Pattern='aefos-laz-buildide.log'; Change='Added'; Kind='Residue'
            Why='The install engine writes its lazbuild transcript into the Lazarus dir (aefos-laz-install.ps1 LogPath) and the uninstaller never deletes it. Harmless, but it is a file of ours left in the user tree.' }
        [pscustomobject]@{ Scope='Laz'; Pattern='AEFOS-UNINSTALL-README.txt'; Change='Added'; Kind='Residue'
            Why='Only on the could-not-restore path. Deliberate (the console closes before anyone reads it), and it is still a file of ours left behind.' }
        [pscustomobject]@{ Scope='Laz'; Pattern='units\*'; Change='Any'; Kind='Rebuild'
            Why='IDE unit output (.ppu/.o) rewritten by --build-ide.' }
        [pscustomobject]@{ Scope='Laz'; Pattern='ide\*'; Change='Any'; Kind='Rebuild'
            Why='IDE build tree: units, revision.inc, generated includes. Rewritten by --build-ide.' }
        [pscustomobject]@{ Scope='Laz'; Pattern='*\units\*'; Change='Any'; Kind='Rebuild'
            Why='Per-package unit output inside the Lazarus tree (lcl\units, packager\units, components\...\units).' }
        [pscustomobject]@{ Scope='Laz'; Pattern='*\lib\*'; Change='Any'; Kind='Rebuild'
            Why='Per-package lib output inside the Lazarus tree.' }
        [pscustomobject]@{ Scope='Laz'; Pattern='*.ppu'; Change='Any'; Kind='Rebuild'; Why='Compiler output.' }
        [pscustomobject]@{ Scope='Laz'; Pattern='*.o';   Change='Any'; Kind='Rebuild'; Why='Compiler output.' }
        [pscustomobject]@{ Scope='Laz'; Pattern='*.a';   Change='Any'; Kind='Rebuild'; Why='Compiler output.' }
        [pscustomobject]@{ Scope='Laz'; Pattern='*.compiled'; Change='Any'; Kind='Rebuild'; Why='lazbuild package build stamp.' }

        # -- pcp (the user's config) ------------------------------------------
        [pscustomobject]@{ Scope='Pcp'; Pattern='packagefiles.xml'; Change='Modified'; Kind='Regenerated'
            Why='lazbuild rewrites this file whole on every invocation (LastUsed timestamps + the 60-odd GlobalPkgLinks it discovers), so a byte diff is not evidence. Its CONTENT is judged by CFG-LINK-*.' }
        [pscustomobject]@{ Scope='Pcp'; Pattern='miscellaneousoptions.xml'; Change='Modified'; Kind='Regenerated'
            Why='Same: rewritten by lazbuild when it edits the install list. Judged by CFG-INSTALL-*.' }
        [pscustomobject]@{ Scope='Pcp'; Pattern='environmentoptions.xml'; Change='Modified'; Kind='Regenerated'
            Why='Rewritten by lazbuild (the installer itself no longer writes it). Judged leaf-by-leaf by CFG-ENVOPT-KEPT.' }
        [pscustomobject]@{ Scope='Pcp'; Pattern='staticpackages.inc'; Change='Any'; Kind='Residue'
            Why='Left on purpose by the uninstaller (it is generated from StaticAutoInstallPackages on the next rebuild and it lists EVERYONE packages). Real residue: until the user rebuilds, that file still names Aefos.' }
        [pscustomobject]@{ Scope='Pcp'; Pattern='*.bak'; Change='Any'; Kind='Regenerated'
            Why='Lazarus own config backups.' }
        [pscustomobject]@{ Scope='Pcp'; Pattern='compilertest.pas'; Change='Any'; Kind='Regenerated'
            Why='Probe file the IDE/lazbuild writes to test the compiler.' }
        [pscustomobject]@{ Scope='Pcp'; Pattern='fpcdefines.xml'; Change='Any'; Kind='Regenerated'
            Why='Compiler-defines cache rebuilt by lazbuild.' }
        [pscustomobject]@{ Scope='Pcp'; Pattern='idemake.cfg'; Change='Any'; Kind='Regenerated'
            Why='Generated by the IDE build.' }
        [pscustomobject]@{ Scope='Pcp'; Pattern='lib\*'; Change='Any'; Kind='Rebuild'
            Why='pcp-local build output.' }
        [pscustomobject]@{ Scope='Pcp'; Pattern='units\*'; Change='Any'; Kind='Rebuild'
            Why='pcp-local build output.' }
    )
}

function Test-AllowMatch {
    param([string]$Scope, [string]$Rel, [string]$Change, [object[]]$Allow)
    foreach ($rule in $Allow) {
        if ($rule.Scope -ne $Scope) { continue }
        if ($rule.Change -ne 'Any' -and $rule.Change -ne $Change) { continue }
        if ($Rel -like $rule.Pattern) { return $rule }
    }
    return $null
}

# ---------------------------------------------------------------------------
# Fingerprinting. Size + mtime for the whole tree (cheap over ~60k files), plus
# SHA-256 wherever state can actually hide: the Lazarus dir ROOT (that is where
# lazarus.exe and every DLL we drop live) and the whole pcp.
# ---------------------------------------------------------------------------
function Test-ShouldHash {
    param([string]$Scope, [string]$Rel)
    if ($Scope -eq 'Pcp') { return $true }
    return (-not $Rel.Contains('\'))
}

function New-TreeFingerprint {
    param([string]$Root, [string]$Scope)
    $list = New-Object System.Collections.Generic.List[object]
    if (-not (Test-Path -LiteralPath $Root)) { return $list }
    $full = [System.IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    foreach ($path in [System.IO.Directory]::EnumerateFiles($Root, '*', [System.IO.SearchOption]::AllDirectories)) {
        $rel = $path.Substring($full.Length)
        $info = New-Object System.IO.FileInfo($path)
        $sha = ''
        if (Test-ShouldHash -Scope $Scope -Rel $rel) {
            try { $sha = Get-Sha256 -Path $path } catch { $sha = 'UNREADABLE' }
        }
        $list.Add([pscustomobject]@{
            rel = $rel
            len = $info.Length
            mt  = $info.LastWriteTimeUtc.Ticks
            sha = $sha
        })
    }
    return $list
}

function ConvertTo-FingerprintMap {
    param($Records)
    $map = @{}
    foreach ($r in $Records) { $map[$r.rel] = $r }
    return $map
}

# TSV, not JSON: 60k records serialize/parse in a blink here and take seconds in
# ConvertTo-Json/ConvertFrom-Json. No path in a Lazarus tree carries a tab.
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
    foreach ($line in [System.IO.File]::ReadAllLines($Path)) {
        if ([string]::IsNullOrEmpty($line)) { continue }
        $parts = $line -split "`t", 4
        $list.Add([pscustomobject]@{ rel = $parts[0]; len = $parts[1]; mt = $parts[2]; sha = $parts[3] })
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
        if ($x.len -ne $y.len) { $changed = $true; $why = ("size {0} -> {1}" -f $x.len, $y.len) }
        elseif ($x.sha -and $y.sha -and $x.sha -ne $y.sha) { $changed = $true; $why = 'content (sha256)' }
        elseif ((-not $x.sha) -and $x.mt -ne $y.mt) { $changed = $true; $why = 'timestamp' }
        if ($changed) { $diffs.Add([pscustomobject]@{ rel = $rel; change = 'Modified'; detail = $why }) }
    }
    return $diffs
}

# ---------------------------------------------------------------------------
# XML helpers. NOTE the deliberate use of SelectSingleNode/GetAttribute and never
# $node.Name: PowerShell's XML adapter shadows XmlNode.Name with a <Name> child
# element. That shadowing is what wrote Count="0" into a real user's config.
# ---------------------------------------------------------------------------
function Get-IndexedItems {
    param([System.Xml.XmlNode]$ListNode)
    if (-not $ListNode) { return @() }
    return @($ListNode.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element })
}

function Test-IndexedListConsistent {
    param([System.Xml.XmlNode]$ListNode, [string]$Label)
    if (-not $ListNode) { return "missing list node" }
    $items = @(Get-IndexedItems -ListNode $ListNode)
    $count = $ListNode.GetAttribute('Count')
    $problems = @()
    if ([string]::IsNullOrWhiteSpace($count)) {
        $problems += "no Count attribute (Lazarus reads it as 0 and loads NOTHING)"
    } elseif ([int]$count -ne $items.Count) {
        $problems += ("Count={0} but {1} <ItemN> present" -f $count, $items.Count)
    }
    for ($i = 0; $i -lt $items.Count; $i++) {
        $want = 'Item' + ($i + 1)
        if ($items[$i].LocalName -ne $want) {
            $problems += ("numbering hole: expected <{0}>, found <{1}>" -f $want, $items[$i].LocalName)
            break
        }
    }
    if ($problems.Count -eq 0) { return '' }
    return ($Label + ': ' + ($problems -join '; '))
}

function Get-UserLinkNames {
    param([string]$Path)
    $names = @()
    if (-not (Test-Path -LiteralPath $Path)) { return $names }
    [xml]$doc = Get-Content -LiteralPath $Path -Raw
    $list = $doc.SelectSingleNode('//UserPkgLinks')
    foreach ($item in (Get-IndexedItems -ListNode $list)) {
        $n = $item.SelectSingleNode('Name')
        if ($n) { $names += $n.GetAttribute('Value') }
    }
    return $names
}

function Get-InstallListNames {
    param([string]$Path)
    $names = @()
    if (-not (Test-Path -LiteralPath $Path)) { return $names }
    [xml]$doc = Get-Content -LiteralPath $Path -Raw
    $list = $doc.SelectSingleNode('//StaticAutoInstallPackages')
    foreach ($item in (Get-IndexedItems -ListNode $list)) {
        $names += $item.GetAttribute('Value')
    }
    return $names
}

# Flatten an XML document into "path@attr = value" pairs so two revisions can be
# compared leaf by leaf even when the file was rewritten whole.
function ConvertTo-XmlLeafMap {
    param([System.Xml.XmlNode]$Node, [string]$Prefix, [hashtable]$Acc)
    foreach ($child in $Node.ChildNodes) {
        if ($child.NodeType -ne [System.Xml.XmlNodeType]::Element) { continue }
        $path = $Prefix + '/' + $child.LocalName
        if ($child.Attributes) {
            foreach ($attr in $child.Attributes) { $Acc[($path + '@' + $attr.LocalName)] = $attr.Value }
        }
        ConvertTo-XmlLeafMap -Node $child -Prefix $path -Acc $Acc
    }
}

function Get-XmlLeaves {
    param([string]$Path)
    $acc = @{}
    if (-not (Test-Path -LiteralPath $Path)) { return $acc }
    [xml]$doc = Get-Content -LiteralPath $Path -Raw
    ConvertTo-XmlLeafMap -Node $doc.DocumentElement -Prefix '' -Acc $acc
    return $acc
}

# ---------------------------------------------------------------------------
# Resolve paths + refuse to run against the machine's real IDE.
# ---------------------------------------------------------------------------
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$RepoRoot  = Split-Path -Parent (Split-Path -Parent $ScriptDir)
if ([string]::IsNullOrWhiteSpace($SourceRoot)) { $SourceRoot = $RepoRoot }

$InstallEngine   = Join-Path $RepoRoot 'installer\lazarus\aefos-laz-install.ps1'
$UninstallEngine = Join-Path $RepoRoot 'installer\lazarus\aefos-laz-uninstall.ps1'
$WebView2Loader  = Join-Path $RepoRoot 'installer\lazarus\WebView2Loader.dll'
$PowerShellHost  = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

foreach ($needed in @($InstallEngine, $UninstallEngine)) {
    if (-not (Test-Path -LiteralPath $needed)) { throw "Shipped engine not found: $needed" }
}

if ([string]::IsNullOrWhiteSpace($StageRoot)) {
    $StageRoot = Join-Path $env:TEMP ('aefos-laz-roundtrip-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
}
$StageLaz  = Join-Path $StageRoot 'lazarus'
$StagePcp  = Join-Path $StageRoot 'pcp'
$StageThird= Join-Path $StageRoot 'thirdparty'
$StageMeta = Join-Path $StageRoot 'gate'

Write-Host '=================================================================='
Write-Host ' Aefos AI - Lazarus install/uninstall ROUND-TRIP GATE'
Write-Host '=================================================================='
Write-Host "repo root      : $RepoRoot"
Write-Host "source root    : $SourceRoot"
Write-Host "lazarus source : $LazarusSource"
Write-Host "stage          : $StageRoot"
if ($Sabotage.Count -gt 0) {
    Write-Warn ("SABOTAGE ACTIVE : {0}  <-- a FAIL below is INJECTED, not a real defect" -f ($Sabotage -join ', '))
}

# The real IDE of this machine, from the real pcp. Never a target, always a guard.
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
$GuardFiles = @()
if ($RealLazDir -and (Test-Path -LiteralPath $RealLazDir)) {
    $GuardFiles += (Join-Path $RealLazDir 'lazarus.exe')
}
foreach ($f in @('packagefiles.xml', 'miscellaneousoptions.xml', 'environmentoptions.xml', 'staticpackages.inc')) {
    $GuardFiles += (Join-Path $RealPcp $f)
}
$GuardFiles = @($GuardFiles | Where-Object { Test-Path -LiteralPath $_ })
$GuardBefore = @{}
foreach ($f in $GuardFiles) { $GuardBefore[$f] = Get-Sha256 -Path $f }

function Test-SamePath {
    param([string]$A, [string]$B)
    if ([string]::IsNullOrWhiteSpace($A) -or [string]::IsNullOrWhiteSpace($B)) { return $false }
    try {
        $ra = [System.IO.Path]::GetFullPath($A).TrimEnd('\')
        $rb = [System.IO.Path]::GetFullPath($B).TrimEnd('\')
        return ($ra -ieq $rb)
    } catch { return $false }
}

if (Test-SamePath $StageLaz $LazarusSource) { throw "Stage and source are the same tree. Refusing." }
if ($RealLazDir -and (Test-SamePath $StageLaz $RealLazDir)) {
    throw "The stage resolves to your REAL Lazarus ('$RealLazDir'). Refusing."
}
if ($RealLazDir -and (Test-SamePath $LazarusSource $RealLazDir)) {
    throw @"
-LazarusSource points at the Lazarus this machine actually uses ('$RealLazDir').
The stage is a copy, so it would still be read-only -- but the risk of a typo
later in the pipeline is not worth it. Point -LazarusSource at a disposable tree.
"@
}

# ---------------------------------------------------------------------------
# STATIC CHECKS on the shipped engines (cheap, always run, even in -VerifyOnly).
#   * both engines must parse clean;
#   * the twin copies of Set-AefosIndexedList must still be identical. They are
#     duplicated on purpose (each engine ships standalone) and that helper is the
#     one that decides whether the user's package list survives -- a silent drift
#     between the copies is how half the fix gets lost.
# ---------------------------------------------------------------------------
Write-Head '-- Static checks on the shipped engines --'
$Asts = @{}
foreach ($engine in @($InstallEngine, $UninstallEngine)) {
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($engine, [ref]$tokens, [ref]$errors)
    $Asts[$engine] = $ast
    $n = @($errors).Count
    Add-Check -Id ('PARSE:' + (Split-Path -Leaf $engine)) -Ok ($n -eq 0) -Detail ("{0} parse error(s)" -f $n)
}
$fnTexts = @()
foreach ($engine in @($InstallEngine, $UninstallEngine)) {
    $found = $Asts[$engine].FindAll({
        param($n)
        $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Set-AefosIndexedList'
    }, $true)
    if (@($found).Count -ne 1) {
        $fnTexts += ('<<missing in ' + (Split-Path -Leaf $engine) + '>>')
    } else {
        $fnTexts += (($found[0].Extent.Text -replace "`r", '') -replace '[ \t]+$', '')
    }
}
Add-Check -Id 'SRC-TWIN-HELPER' -Ok ($fnTexts[0] -eq $fnTexts[1]) `
    -Detail 'Set-AefosIndexedList identical in both shipped engines (extracted via FunctionDefinitionAst)'

# ---------------------------------------------------------------------------
# STAGE + PLANT + ROUND-TRIP (skipped by -VerifyOnly).
# ---------------------------------------------------------------------------
$BeforeLazFile = Join-Path $StageMeta 'before-laz.tsv'
$BeforePcpFile = Join-Path $StageMeta 'before-pcp.tsv'
$BaselineCfg   = Join-Path $StageMeta 'baseline-config'
$ForeignSha    = $null
$ForeignShaFile= Join-Path $StageMeta 'foreign-sqlite.sha'
$BaselineClean = $true

if (-not $VerifyOnly) {

    # -- preflight on the source tree ---------------------------------------
    foreach ($needed in @('lazbuild.exe', 'lazarus.exe')) {
        $p = Join-Path $LazarusSource $needed
        if (-not (Test-Path -LiteralPath $p)) {
            throw @"
'$LazarusSource' is not a usable Lazarus tree: '$needed' is missing.
This gate needs a DISPOSABLE Lazarus (it gets copied, installed into, and
uninstalled from). Pass -LazarusSource <path to a throwaway Lazarus install>.
"@
        }
    }
    $FpcRoot = Join-Path $LazarusSource 'fpc'
    $FpcVerDir = $null
    if (Test-Path -LiteralPath $FpcRoot) {
        $FpcVerDir = Get-ChildItem -LiteralPath $FpcRoot -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } | Sort-Object Name -Descending | Select-Object -First 1
    }
    if (-not $FpcVerDir) {
        throw "'$LazarusSource\fpc\<version>' not found. The gate needs the FPC that ships with that Lazarus (the IDE rebuild is the whole point)."
    }
    $FpcVer = $FpcVerDir.Name
    Write-Host "fpc version    : $FpcVer"

    if (Test-Path -LiteralPath $StageRoot) { Remove-Item -LiteralPath $StageRoot -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $StageRoot, $StagePcp, $StageThird, $StageMeta, $BaselineCfg | Out-Null

    # -- 1. stage a disposable Lazarus --------------------------------------
    # Residue of a PREVIOUS Aefos install is stripped from the copy: the baseline
    # must be an Aefos-FREE IDE, otherwise "nothing of ours left behind" is
    # measured against a tree that already had our files in it. The stray
    # environmentoptions.xml at the root of the partner-machine copy goes too --
    # it names another machine's paths and is not part of a stock install.
    Write-Head '-- 1. Staging a disposable Lazarus (copy; the source is only read) --'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    # robocopy /XF takes EITHER a full path OR a wildcard, never both in one
    # entry ("Invalid Parameter" + exit 16). The backup name is therefore matched
    # at every level; nothing else in a Lazarus tree is called that.
    $xf = @(
        'lazarus-aefos-backup-*.exe',
        (Join-Path $LazarusSource 'aefos-laz-buildide.log'),
        (Join-Path $LazarusSource 'AEFOS-UNINSTALL-README.txt'),
        (Join-Path $LazarusSource 'sqlite3.dll'),
        (Join-Path $LazarusSource 'libvterm.dll'),
        (Join-Path $LazarusSource 'WebView2Loader.dll'),
        (Join-Path $LazarusSource 'environmentoptions.xml')
    )
    $rcArgs = @($LazarusSource, $StageLaz, '/MIR', '/MT:16', '/NFL', '/NDL', '/NJH', '/NJS', '/NP', '/R:1', '/W:1', '/XF') + $xf
    & robocopy.exe @rcArgs | Out-Null
    $rc = $LASTEXITCODE
    if ($rc -ge 8) { throw "robocopy failed staging the Lazarus tree (exit $rc)." }
    $sw.Stop()
    Write-Ok ("Staged in {0:N0}s -> {1}" -f $sw.Elapsed.TotalSeconds, $StageLaz)

    $StageLazExe = Join-Path $StageLaz 'lazarus.exe'
    $BaselineClean = -not (Select-String -Path $StageLazExe -Pattern $PkgName -SimpleMatch -Quiet -ErrorAction SilentlyContinue)
    if (-not $BaselineClean) {
        Write-Warn "NOTE: the staged lazarus.exe already carries '$PkgName' (the source tree had Aefos installed)."
        Write-Warn "      EXE-NO-AEFOS will be skipped; EXE-RESTORED (byte-exact restore) still applies."
    }

    # -- 2. plant realistic third-party state -------------------------------
    Write-Head '-- 2. Planting third-party state (packages, links, install list, prefs, foreign DLL) --'

    # Minimal but REAL packages, so the links point at .lpk files that exist and
    # the one in the install list can actually be compiled by --build-ide.
    foreach ($name in $ThirdPartyPkgs) {
        $dir = Join-Path $StageThird $name
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        $unit = $name.Replace('.', '_').Replace('-', '_') + '_reg'
        $pas = @"
unit $unit;
{`$mode objfpc}{`$H+}
interface
procedure Register;
implementation
procedure Register;
begin
end;
end.
"@
        [System.IO.File]::WriteAllText((Join-Path $dir ($unit + '.pas')), $pas, (New-Object System.Text.UTF8Encoding($false)))
        # <UsageOptions><UnitPath Value="$(PkgOutDir)"/> is NOT decoration. lazbuild
        # generates a <pkgname>.pas registration unit and puts it in the package
        # output dir; staticpackages.inc then names that unit in lazarus.pp's uses
        # clause. Without the usage unit path the IDE link cannot see it and dies
        # with "Can't find unit rxtools used by Lazarus" -- i.e. the fixture, not
        # the product, would be the thing that failed.
        $lpk = @"
<?xml version="1.0" encoding="UTF-8"?>
<CONFIG>
  <Package Version="5">
    <Name Value="$name"/>
    <Type Value="RunAndDesignTime"/>
    <CompilerOptions>
      <Version Value="11"/>
      <PathDelim Value="\"/>
      <SearchPaths>
        <UnitOutputDirectory Value="lib\`$(TargetCPU)-`$(TargetOS)"/>
      </SearchPaths>
    </CompilerOptions>
    <Files Count="1">
      <Item1>
        <Filename Value="$unit.pas"/>
        <HasRegisterProc Value="True"/>
        <UnitName Value="$unit"/>
      </Item1>
    </Files>
    <RequiredPkgs Count="1">
      <Item1>
        <PackageName Value="LCL"/>
      </Item1>
    </RequiredPkgs>
    <UsageOptions>
      <UnitPath Value="`$(PkgOutDir)"/>
    </UsageOptions>
    <PublishOptions>
      <Version Value="2"/>
    </PublishOptions>
  </Package>
</CONFIG>
"@
        [System.IO.File]::WriteAllText((Join-Path $dir ($name + '.lpk')), $lpk, (New-Object System.Text.UTF8Encoding($false)))
    }
    Write-Host ("  planted {0} third-party package(s): {1}" -f $ThirdPartyPkgs.Count, ($ThirdPartyPkgs -join ', '))

    # packagefiles.xml -- the file the field incident destroyed. Shape copied from
    # a real pcp: UserPkgLinks + GlobalPkgLinks, both index-read with a Count.
    $sbLinks = New-Object System.Text.StringBuilder
    [void]$sbLinks.AppendLine('<?xml version="1.0" encoding="UTF-8"?>')
    [void]$sbLinks.AppendLine('<CONFIG>')
    [void]$sbLinks.AppendLine(('  <UserPkgLinks Version="3" Count="{0}">' -f $ThirdPartyPkgs.Count))
    for ($i = 0; $i -lt $ThirdPartyPkgs.Count; $i++) {
        $n = $ThirdPartyPkgs[$i]
        $f = Join-Path (Join-Path $StageThird $n) ($n + '.lpk')
        [void]$sbLinks.AppendLine(('    <Item{0}>' -f ($i + 1)))
        [void]$sbLinks.AppendLine(('      <Name Value="{0}"/>' -f $n))
        [void]$sbLinks.AppendLine('      <Version Major="1"/>')
        [void]$sbLinks.AppendLine(('      <Filename Value="{0}"/>' -f $f))
        [void]$sbLinks.AppendLine('      <LastUsed Value="2026/07/01 09:00:00"/>')
        [void]$sbLinks.AppendLine(('    </Item{0}>' -f ($i + 1)))
    }
    [void]$sbLinks.AppendLine('  </UserPkgLinks>')
    [void]$sbLinks.AppendLine('  <GlobalPkgLinks Version="3" Count="2">')
    [void]$sbLinks.AppendLine('    <Item1><Name Value="anchordocking"/><Version Major="1"/><LastUsed Value="2026/07/01 09:00:00"/></Item1>')
    [void]$sbLinks.AppendLine('    <Item2><Name Value="codetools"/><Version Major="1"/><LastUsed Value="2026/07/01 09:00:00"/></Item2>')
    [void]$sbLinks.AppendLine('  </GlobalPkgLinks>')
    [void]$sbLinks.AppendLine('</CONFIG>')
    [System.IO.File]::WriteAllText((Join-Path $StagePcp 'packagefiles.xml'), $sbLinks.ToString(), (New-Object System.Text.UTF8Encoding($false)))

    # miscellaneousoptions.xml -- build profiles (verbatim shape of a real pcp) +
    # an install list that holds a package that is NOT ours. NO TargetDirectory:
    # a real install rebuilds INTO the Lazarus dir (CalcTargets case 4), and that
    # is the case that must be survivable.
    $installItems = ''
    for ($i = 0; $i -lt $ThirdPartyInstalled.Count; $i++) {
        $installItems += ('        <Item{0} Value="{1}"/>{2}' -f ($i + 1), $ThirdPartyInstalled[$i], [Environment]::NewLine)
    }
    $misc = @"
<?xml version="1.0" encoding="UTF-8"?>
<CONFIG>
  <MiscellaneousOptions>
    <Version Value="3"/>
    <BuildLazarusOptions>
      <Profiles Count="2">
        <Profile0 Name="IDE normal">
          <LCLPlatform Value="win32"/>
          <IdeBuildMode Value="Build"/>
        </Profile0>
        <Profile1 Name="Clean Up + Build all">
          <LCLPlatform Value="win32"/>
          <IdeBuildMode Value="Clean All + Build"/>
        </Profile1>
      </Profiles>
      <StaticAutoInstallPackages Count="$($ThirdPartyInstalled.Count)">
$installItems      </StaticAutoInstallPackages>
    </BuildLazarusOptions>
  </MiscellaneousOptions>
</CONFIG>
"@
    [System.IO.File]::WriteAllText((Join-Path $StagePcp 'miscellaneousoptions.xml'), $misc, (New-Object System.Text.UTF8Encoding($false)))

    # environmentoptions.xml -- enough for lazbuild to work (LazarusDirectory,
    # compiler, FPC source, make: the six first-run-wizard checks, shape taken
    # from scripts\build-lazarus.ps1 stage 3) PLUS user preferences that must
    # survive us, PLUS the three debugger/disk-diff keys the installer used to
    # overwrite, seeded to the OPPOSITE of what it used to force -- so an install
    # that still touched them would be measurable (CFG-ENVOPT-KEPT).
    $lazDirXml = $StageLaz.Replace('/', '\').TrimEnd('\')
    $envOpts = @"
<?xml version="1.0" encoding="UTF-8"?>
<CONFIG>
  <EnvironmentOptions>
    <Version Value="110" Lazarus="4.8"/>
    <LazarusDirectory Value="$lazDirXml"/>
    <CompilerFilename Value="`$(Lazarusdir)\fpc\$FpcVer\bin\i386-win32\fpc.exe"/>
    <FPCSourceDirectory Value="`$(LazarusDir)\fpc\`$(FPCVer)\source"/>
    <MakeFilename Value="`$(Lazarusdir)\fpc\$FpcVer\bin\i386-win32\make.exe"/>
    <TestBuildDirectory Value="$($StageRoot.TrimEnd('\'))\testbuild\"/>
    <CheckDiskChangesWithLoading Value="False"/>
    <AutoSaveEditorFiles Value="True"/>
    <ShowCompileDialog Value="True"/>
    <CharcaseFileAction Value="uclfaAsk"/>
    <DebuggerOptions>
      <ShowStopMessage Value="True"/>
      <DebuggerShowExitCodeMessage Value="True"/>
    </DebuggerOptions>
    <Desktop>
      <ObjectInspectorOptions>
        <GridBackgroundColor Value="16777215"/>
      </ObjectInspectorOptions>
    </Desktop>
    <Language ID="pt_BR"/>
  </EnvironmentOptions>
</CONFIG>
"@
    [System.IO.File]::WriteAllText((Join-Path $StagePcp 'environmentoptions.xml'), $envOpts, (New-Object System.Text.UTF8Encoding($false)))

    # Inert user config files: nothing we do may touch them.
    foreach ($inert in @('editoroptions.xml', 'codetoolsoptions.xml', 'inputhistory.xml')) {
        $body = "<?xml version=""1.0"" encoding=""UTF-8""?>`r`n<CONFIG>`r`n  <UserData Value=""planted-by-roundtrip-gate""/>`r`n</CONFIG>`r`n"
        [System.IO.File]::WriteAllText((Join-Path $StagePcp $inert), $body, (New-Object System.Text.UTF8Encoding($false)))
    }

    # A PREEXISTING third-party sqlite3.dll beside lazarus.exe. Putting sqlite3.dll
    # next to the exe is what every Lazarus SQLdb tutorial tells users to do, so
    # this is not a contrived case: it is a file the user owns, sitting exactly
    # where the install engine wants to drop one of ours. USER-FILE-SQLITE asserts
    # the exact bytes that were there before are there afterwards. An earlier cut
    # of the install engine did a bare Copy-Item -Force over it and the uninstaller
    # then deleted it -- the user handed us a working DLL and got back nothing. The
    # engines now preserve and restore it; this plant is what keeps that true.
    if (-not $NoForeignSqlite) {
        $foreign = Join-Path $StageLaz 'sqlite3.dll'
        $bytes = New-Object byte[] 65536
        (New-Object System.Random(20260727)).NextBytes($bytes)
        [System.IO.File]::WriteAllBytes($foreign, $bytes)
        $ForeignSha = Get-Sha256 -Path $foreign
        Set-Content -LiteralPath $ForeignShaFile -Value $ForeignSha -Encoding Ascii
        Write-Host "  planted a foreign (non-Aefos) sqlite3.dll beside lazarus.exe"
    }

    foreach ($cfg in @('packagefiles.xml', 'miscellaneousoptions.xml', 'environmentoptions.xml')) {
        Copy-Item -LiteralPath (Join-Path $StagePcp $cfg) -Destination (Join-Path $BaselineCfg $cfg) -Force
    }

    # -- 3. snapshot BEFORE --------------------------------------------------
    Write-Head '-- 3. Snapshot BEFORE --'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $lazBefore = New-TreeFingerprint -Root $StageLaz -Scope 'Laz'
    $pcpBefore = New-TreeFingerprint -Root $StagePcp -Scope 'Pcp'
    $sw.Stop()
    Save-Fingerprint -Records $lazBefore -Path $BeforeLazFile
    Save-Fingerprint -Records $pcpBefore -Path $BeforePcpFile
    Write-Ok ("{0:N0} file(s) in the Lazarus tree, {1} in the pcp  ({2:N0}s)" -f @($lazBefore).Count, @($pcpBefore).Count, $sw.Elapsed.TotalSeconds)

    # -- 4. INSTALL (the shipped engine, Inno's exact command line) ----------
    Write-Head '-- 4. INSTALL (shipped aefos-laz-install.ps1, as Inno [Code] _RunRebuild calls it) --'
    $installLog = Join-Path $StageMeta 'install.log'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    & $PowerShellHost -NoProfile -ExecutionPolicy Bypass -File $InstallEngine `
        -SourceRoot $SourceRoot -LazarusDir $StageLaz -Pcp $StagePcp `
        -WebView2Loader $WebView2Loader *>&1 | Tee-Object -FilePath $installLog
    $installExit = $LASTEXITCODE
    $sw.Stop()
    Write-Host ("install engine exit={0} in {1:N0}s (log: {2})" -f $installExit, $sw.Elapsed.TotalSeconds, $installLog)
    Add-Check -Id 'INSTALL-EXIT' -Ok ($installExit -eq 0) -Detail ("aefos-laz-install.ps1 exit {0}" -f $installExit)
    if ($installExit -ne 0) {
        Write-Bad 'The install engine failed; the round-trip cannot be judged. See the log above.'
        if (-not $KeepStage) { Remove-Item -LiteralPath $StageRoot -Recurse -Force -ErrorAction SilentlyContinue }
        exit 2
    }

    # -- 5. UNINSTALL (the shipped engine, Inno's exact [UninstallRun] line) -
    Write-Head '-- 5. UNINSTALL (shipped aefos-laz-uninstall.ps1, as Inno [UninstallRun] calls it) --'
    $uninstallLog = Join-Path $StageMeta 'uninstall.log'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    & $PowerShellHost -NoProfile -ExecutionPolicy Bypass -File $UninstallEngine `
        -Method Restore -SourceRoot $SourceRoot -LazarusDir $StageLaz -Pcp $StagePcp `
        *>&1 | Tee-Object -FilePath $uninstallLog
    $uninstallExit = $LASTEXITCODE
    $sw.Stop()
    Write-Host ("uninstall engine exit={0} in {1:N0}s (log: {2})" -f $uninstallExit, $sw.Elapsed.TotalSeconds, $uninstallLog)
    Add-Check -Id 'UNINSTALL-EXIT' -Ok ($uninstallExit -eq 0) -Detail ("aefos-laz-uninstall.ps1 exit {0}" -f $uninstallExit)

    Set-Content -LiteralPath (Join-Path $StageMeta 'baseline-clean.txt') -Value ([string]$BaselineClean) -Encoding Ascii
}
else {
    if (-not (Test-Path -LiteralPath $BeforeLazFile)) {
        throw "-VerifyOnly needs a stage from a previous -KeepStage run. '$BeforeLazFile' not found."
    }
    Write-Head '-- VerifyOnly: reusing the BEFORE snapshot of a previous round-trip --'
    if (Test-Path -LiteralPath $ForeignShaFile) { $ForeignSha = (Get-Content -LiteralPath $ForeignShaFile -Raw).Trim() }
    $flagFile = Join-Path $StageMeta 'baseline-clean.txt'
    if (Test-Path -LiteralPath $flagFile) { $BaselineClean = ((Get-Content -LiteralPath $flagFile -Raw).Trim() -eq 'True') }
    $lazBefore = Import-Fingerprint -Path $BeforeLazFile
    $pcpBefore = Import-Fingerprint -Path $BeforePcpFile
}

# ---------------------------------------------------------------------------
# 6. FAULT INJECTION (only when asked). Applied here, after a REAL round-trip, so
# the detector is exercised against real state and not a mock.
# ---------------------------------------------------------------------------
if ($Sabotage.Count -gt 0) {
    # $sabDoc, never $doc/$d: `[xml]$x = ...` TYPE-CONSTRAINS $x for the rest of the
    # scope, so a short name reused later in the script blows up on assignment
    # ("Cannot convert value ... to type System.Xml.XmlDocument").
    Write-Head '-- 6. SABOTAGE (injected faults; these prove the gate can fail) --'
    $links   = Join-Path $StagePcp 'packagefiles.xml'
    $misc    = Join-Path $StagePcp 'miscellaneousoptions.xml'
    $envPath = Join-Path $StagePcp 'environmentoptions.xml'
    foreach ($s in $Sabotage) {
        switch ($s) {
            'DropUserPackage' {
                [xml]$sabDoc = Get-Content -LiteralPath $links -Raw
                $list = $sabDoc.SelectSingleNode('//UserPkgLinks')
                $items = @(Get-IndexedItems -ListNode $list)
                if ($items.Count -gt 0) {
                    [void]$list.RemoveChild($items[0])
                    $sabDoc.Save($links)
                    Write-Warn "  injected: removed one of the USER's package links"
                }
            }
            'PackageLinkCount' {
                [xml]$sabDoc = Get-Content -LiteralPath $links -Raw
                $list = $sabDoc.SelectSingleNode('//UserPkgLinks')
                $list.SetAttribute('Count', '0')
                $sabDoc.Save($links)
                Write-Warn "  injected: UserPkgLinks Count=0 (the exact field bug)"
            }
            'InstallListCount' {
                [xml]$sabDoc = Get-Content -LiteralPath $misc -Raw
                $list = $sabDoc.SelectSingleNode('//StaticAutoInstallPackages')
                $list.SetAttribute('Count', '99')
                $sabDoc.Save($misc)
                Write-Warn "  injected: StaticAutoInstallPackages Count=99"
            }
            'ExeMismatch' {
                $exe = Join-Path $StageLaz 'lazarus.exe'
                $fs = [System.IO.File]::Open($exe, 'Append', 'Write')
                $fs.WriteByte(0)
                $fs.Close()
                Write-Warn "  injected: appended a byte to lazarus.exe"
            }
            'LeaveFile' {
                Set-Content -LiteralPath (Join-Path $StageLaz 'aefos-orphan.dll') -Value 'not really a dll' -Encoding Ascii
                Write-Warn "  injected: stray aefos-orphan.dll beside lazarus.exe"
            }
            'WipeUserPref' {
                [xml]$sabDoc = Get-Content -LiteralPath $envPath -Raw
                $node = $sabDoc.SelectSingleNode('//Language')
                if ($node) { $node.SetAttribute('ID', 'de'); $sabDoc.Save($envPath) }
                Write-Warn "  injected: changed the user's IDE language preference"
            }
        }
    }
}

# ---------------------------------------------------------------------------
# 7. SNAPSHOT AFTER + DIFF
# ---------------------------------------------------------------------------
Write-Head '-- 7. Snapshot AFTER + diff --'
$lazAfter = New-TreeFingerprint -Root $StageLaz -Scope 'Laz'
$pcpAfter = New-TreeFingerprint -Root $StagePcp -Scope 'Pcp'

$Allow = Get-AllowList
$MatchCount = @{}
$Unmatched = New-Object System.Collections.Generic.List[object]

foreach ($pair in @(
    @{ Scope = 'Laz'; Before = $lazBefore; After = $lazAfter },
    @{ Scope = 'Pcp'; Before = $pcpBefore; After = $pcpAfter })) {
    $diffs = Compare-Fingerprint -Before $pair.Before -After $pair.After
    foreach ($diff in $diffs) {
        $rule = Test-AllowMatch -Scope $pair.Scope -Rel $diff.rel -Change $diff.change -Allow $Allow
        if ($rule) {
            $key = $pair.Scope + '|' + $rule.Pattern + '|' + $rule.Change
            if (-not $MatchCount.ContainsKey($key)) { $MatchCount[$key] = 0 }
            $MatchCount[$key] = $MatchCount[$key] + 1
        } else {
            $Unmatched.Add([pscustomobject]@{ scope = $pair.Scope; rel = $diff.rel; change = $diff.change; detail = $diff.detail })
        }
    }
}

Write-Host ''
Write-Host 'Allowlist coverage (every line is a documented, justified exception):'
foreach ($rule in $Allow) {
    $key = $rule.Scope + '|' + $rule.Pattern + '|' + $rule.Change
    $n = 0
    if ($MatchCount.ContainsKey($key)) { $n = $MatchCount[$key] }
    $tag = if ($n -eq 0) { '     .' } else { ('{0,6}' -f $n) }
    $color = if ($rule.Kind -eq 'Residue' -and $n -gt 0) { 'Yellow' } else { 'DarkGray' }
    Write-Host ("  {0} file(s)  [{1,-11}] {2}:{3} ({4})" -f $tag, $rule.Kind, $rule.Scope, $rule.Pattern, $rule.Change) -ForegroundColor $color
    if ($rule.Kind -eq 'Residue' -and $n -gt 0) { Add-Residue -What ($rule.Scope + ':' + $rule.Pattern) -Why $rule.Why }
}

Write-Host ''
if ($Unmatched.Count -eq 0) {
    Add-Check -Id 'TREE-NO-TRACE' -Ok $true -Detail 'no unexplained file added, removed or changed'
} else {
    Add-Check -Id 'TREE-NO-TRACE' -Ok $false -Detail ("{0} unexplained difference(s):" -f $Unmatched.Count)
    foreach ($u in ($Unmatched | Sort-Object scope, change, rel)) {
        Write-Host ("         {0,-4} {1,-9} {2}   [{3}]" -f $u.scope, $u.change, $u.rel, $u.detail) -ForegroundColor Red
    }
}

# ---------------------------------------------------------------------------
# 8. SEMANTIC CHECKS on the files Lazarus reads BY INDEX.
# ---------------------------------------------------------------------------
Write-Head '-- 8. Config semantics (the lists Lazarus reads BY INDEX) --'
$linksAfter = Join-Path $StagePcp 'packagefiles.xml'
$miscAfter  = Join-Path $StagePcp 'miscellaneousoptions.xml'
$envAfter   = Join-Path $StagePcp 'environmentoptions.xml'
$linksBase  = Join-Path $BaselineCfg 'packagefiles.xml'
$miscBase   = Join-Path $BaselineCfg 'miscellaneousoptions.xml'
$envBase    = Join-Path $BaselineCfg 'environmentoptions.xml'

if (Test-Path -LiteralPath $linksAfter) {
    [xml]$linksDoc = Get-Content -LiteralPath $linksAfter -Raw
    $userList = $linksDoc.SelectSingleNode('//UserPkgLinks')
    $problem = Test-IndexedListConsistent -ListNode $userList -Label 'UserPkgLinks'
    Add-Check -Id 'CFG-LINK-INDEX' -Ok ([string]::IsNullOrEmpty($problem)) `
        -Detail $(if ($problem) { $problem } else { 'UserPkgLinks Count matches Item1..ItemN, no holes' })

    $globalList = $linksDoc.SelectSingleNode('//GlobalPkgLinks')
    $problem = Test-IndexedListConsistent -ListNode $globalList -Label 'GlobalPkgLinks'
    Add-Check -Id 'CFG-GLOBAL-INDEX' -Ok ([string]::IsNullOrEmpty($problem)) `
        -Detail $(if ($problem) { $problem } else { 'GlobalPkgLinks Count matches Item1..ItemN, no holes' })

    # The extra @() around the pipeline is not noise: with Set-StrictMode Latest a
    # one-element result comes back as a bare string and $before.Count throws.
    $before = @(@(Get-UserLinkNames -Path $linksBase) | Where-Object { $_ -ne $PkgName })
    $after  = @(Get-UserLinkNames -Path $linksAfter)
    $lost   = @($before | Where-Object { $after -notcontains $_ })
    Add-Check -Id 'CFG-LINK-KEPT' -Ok ($lost.Count -eq 0) `
        -Detail $(if ($lost.Count) { "USER package link(s) LOST: $($lost -join ', ')" } else { "all $($before.Count) user link(s) survived: $($before -join ', ')" })

    $ours = @($after | Where-Object { $_ -eq $PkgName })
    Add-Check -Id 'CFG-LINK-NOAEFOS' -Ok ($ours.Count -eq 0) `
        -Detail $(if ($ours.Count) { "$($ours.Count) Aefos link left behind" } else { 'no Aefos package link left in packagefiles.xml' })
} else {
    Add-Check -Id 'CFG-LINK-INDEX' -Ok $false -Detail 'packagefiles.xml is GONE'
}

if (Test-Path -LiteralPath $miscAfter) {
    [xml]$miscDoc = Get-Content -LiteralPath $miscAfter -Raw
    $instList = $miscDoc.SelectSingleNode('//StaticAutoInstallPackages')
    $problem = Test-IndexedListConsistent -ListNode $instList -Label 'StaticAutoInstallPackages'
    Add-Check -Id 'CFG-INSTALL-INDEX' -Ok ([string]::IsNullOrEmpty($problem)) `
        -Detail $(if ($problem) { $problem } else { 'install list Count matches Item1..ItemN, no holes' })

    $before = @(@(Get-InstallListNames -Path $miscBase) | Where-Object { $_ -ne $PkgName })
    $after  = @(Get-InstallListNames -Path $miscAfter)
    $lost   = @($before | Where-Object { $after -notcontains $_ })
    Add-Check -Id 'CFG-INSTALL-KEPT' -Ok ($lost.Count -eq 0) `
        -Detail $(if ($lost.Count) { "USER install-list package(s) LOST: $($lost -join ', ')" } else { "all $($before.Count) user install-list package(s) survived: $($before -join ', ')" })

    $ours = @($after | Where-Object { $_ -eq $PkgName })
    Add-Check -Id 'CFG-INSTALL-NOAEFOS' -Ok ($ours.Count -eq 0) `
        -Detail $(if ($ours.Count) { 'Aefos still marked for installation - every future IDE rebuild of the user would abort on it' } else { 'Aefos is off the IDE install list' })

    # The build profiles are pure user state; nothing of ours has business there.
    $baseLeaves = Get-XmlLeaves -Path $miscBase
    $afterLeaves = Get-XmlLeaves -Path $miscAfter
    $profileKeys = @($baseLeaves.Keys | Where-Object { $_ -like '*/Profiles/*' })
    $bad = @()
    foreach ($key in $profileKeys) {
        if (-not $afterLeaves.ContainsKey($key)) { $bad += ('lost ' + $key) }
        elseif ($afterLeaves[$key] -ne $baseLeaves[$key]) { $bad += ('changed ' + $key) }
    }
    Add-Check -Id 'CFG-PROFILES-KEPT' -Ok ($bad.Count -eq 0) `
        -Detail $(if ($bad.Count) { ($bad -join '; ') } else { "all $($profileKeys.Count) build-profile setting(s) untouched" })
} else {
    Add-Check -Id 'CFG-INSTALL-INDEX' -Ok $false -Detail 'miscellaneousoptions.xml is GONE'
}

# environmentoptions.xml, leaf by leaf. NOTHING is exempt any more: since the
# 2026-07-27 only-ADD rule the installer does not write this file at all (the
# pipe-blocking modals are tamed at RUNTIME by Aefos.Lazarus.IdeSilence), so the
# three debugger/disk-diff keys are judged exactly like every other preference.
if (Test-Path -LiteralPath $envAfter) {
    $eb = Get-XmlLeaves -Path $envBase
    $ea = Get-XmlLeaves -Path $envAfter
    $changed = @()
    foreach ($key in $eb.Keys) {
        if (-not $ea.ContainsKey($key)) {
            $changed += ('lost ' + $key)
        } elseif ($ea[$key] -ne $eb[$key]) {
            $changed += ("{0}: '{1}' -> '{2}'" -f $key, $eb[$key], $ea[$key])
        }
    }
    Add-Check -Id 'CFG-ENVOPT-KEPT' -Ok ($changed.Count -eq 0) `
        -Detail $(if ($changed.Count) { ($changed -join ' | ') } else { "all $($eb.Count) user preference leaf/leaves preserved (no exemptions)" })
} else {
    Add-Check -Id 'CFG-ENVOPT-KEPT' -Ok $false -Detail 'environmentoptions.xml is GONE'
}

# ---------------------------------------------------------------------------
# 9. THE BINARY + the user's own files beside it.
# ---------------------------------------------------------------------------
Write-Head '-- 9. lazarus.exe and the files beside it --'
$bMap = ConvertTo-FingerprintMap $lazBefore
$aMap = ConvertTo-FingerprintMap $lazAfter
if ($bMap.ContainsKey('lazarus.exe') -and $aMap.ContainsKey('lazarus.exe')) {
    $same = ($bMap['lazarus.exe'].sha -eq $aMap['lazarus.exe'].sha)
    Add-Check -Id 'EXE-RESTORED' -Ok $same `
        -Detail $(if ($same) { 'lazarus.exe restored BYTE-EXACT (sha256 matches the pre-install binary)' } else { ("lazarus.exe differs: {0} -> {1}" -f $bMap['lazarus.exe'].sha.Substring(0,16), $aMap['lazarus.exe'].sha.Substring(0,16)) })
} else {
    Add-Check -Id 'EXE-RESTORED' -Ok $false -Detail 'lazarus.exe missing before or after'
}
if ($BaselineClean) {
    $carries = Select-String -Path (Join-Path $StageLaz 'lazarus.exe') -Pattern $PkgName -SimpleMatch -Quiet -ErrorAction SilentlyContinue
    Add-Check -Id 'EXE-NO-AEFOS' -Ok (-not $carries) `
        -Detail $(if ($carries) { "the restored lazarus.exe still carries '$PkgName'" } else { "the restored lazarus.exe carries no '$PkgName' string" })
} else {
    Add-Skip -Id 'EXE-NO-AEFOS' -Why "the staged baseline lazarus.exe ALREADY carried '$PkgName' (the -LazarusSource tree had Aefos installed once), so 'no Aefos left in the binary' cannot be asserted here. EXE-RESTORED (byte-exact) still holds. Point -LazarusSource at a pristine Lazarus to get this check back."
}
$backups = @(Get-ChildItem -LiteralPath $StageLaz -Filter 'lazarus-aefos-backup-*.exe' -ErrorAction SilentlyContinue)
Add-Check -Id 'EXE-BACKUP-GONE' -Ok ($backups.Count -eq 0) `
    -Detail $(if ($backups.Count) { "$($backups.Count) Aefos backup exe left in the Lazarus dir" } else { 'the timestamped Aefos backup exe was consumed and removed' })

if ($ForeignSha) {
    $foreign = Join-Path $StageLaz 'sqlite3.dll'
    if (-not (Test-Path -LiteralPath $foreign)) {
        Add-Check -Id 'USER-FILE-SQLITE' -Ok $false `
            -Detail "the user's PREEXISTING sqlite3.dll was DELETED (install overwrote it with ours, uninstall removed it)"
    } else {
        $now = Get-Sha256 -Path $foreign
        Add-Check -Id 'USER-FILE-SQLITE' -Ok ($now -eq $ForeignSha) `
            -Detail $(if ($now -eq $ForeignSha) { "the user's preexisting sqlite3.dll is intact" } else { "the user's preexisting sqlite3.dll was REPLACED (content differs from what was there before)" })
    }
}

# ---------------------------------------------------------------------------
# 10. THE REAL MACHINE GUARD.
# ---------------------------------------------------------------------------
Write-Head '-- 10. Guard: this run must not have touched the real IDE of this machine --'
$touched = @()
foreach ($f in $GuardFiles) {
    if (-not (Test-Path -LiteralPath $f)) { $touched += ("deleted " + $f); continue }
    $now = Get-Sha256 -Path $f
    if ($now -ne $GuardBefore[$f]) { $touched += ("modified " + $f) }
}
Add-Check -Id 'REALIDE-UNTOUCHED' -Ok ($touched.Count -eq 0) `
    -Detail $(if ($touched.Count) { ($touched -join '; ') } else { ("{0} real-IDE file(s) verified unchanged" -f $GuardFiles.Count) })

# ---------------------------------------------------------------------------
# VERDICT
# ---------------------------------------------------------------------------
Write-Host ''
Write-Host '=================================================================='
$failed = @($Script:Checks | Where-Object { -not $_.Ok })
if ($Script:Residues.Count -gt 0) {
    Write-Warn 'ACCEPTED DIVERGENCES (the gate passes on these; each one is a promise we do NOT keep):'
    foreach ($r in $Script:Residues) {
        Write-Warn ("  * {0}" -f $r.What)
        Write-Host ("      {0}" -f $r.Why) -ForegroundColor DarkYellow
    }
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
Write-Host ("checks: {0} passed, {1} failed, {2} skipped" -f `
    @($Script:Checks | Where-Object { $_.Ok }).Count, $failed.Count, $Script:Skipped.Count)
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
    Write-Bad 'ROUND-TRIP GATE: FAIL - uninstalling Aefos did NOT leave the IDE as it was.'
    exit 1
}
Write-Ok 'ROUND-TRIP GATE: PASS - the IDE came back the way it was found.'
exit 0
