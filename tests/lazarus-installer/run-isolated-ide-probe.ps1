<#
.SYNOPSIS
    MILESTONE 2 / SLICE F0 -- measurement probe for the ISOLATED Lazarus IDE.
    Not a product. Not a gate (yet). It MEASURES two things nobody can answer by
    reading source, and it prints the numbers.

.DESCRIPTION
    WHY THIS FILE EXISTS
    --------------------
    Milestone 2 replaces the in-place install (rebuild the user's lazarus.exe)
    with an ISOLATED IDE: our own lazarus.exe living in OUR primary config path
    (<pcp>\bin\lazarus.exe), built with --lazarusdir pointing at the user's own
    Lazarus tree. The design rests on two claims that are cheap to state and
    expensive to be wrong about:

      EXP-1  "We do not modify your IDE."
             The IDE binary and units are redirected by the build profile's
             TargetDirectory (ide\buildlazdialog.pas CalcTargets, case 1). But
             PACKAGE output is NOT redirected by that: a package compiles into
             its own output directory and only falls back to <pcp>\lib when that
             directory is NOT writable (ide\packages\idepackager\packagesystem.pas
             ~3630-3650 + ide\buildmanager.pas MacroFuncFallbackOutputRoot). A
             normal user tree IS writable. So a redirected build still writes
             SOMETHING into the user's tree. How much? Which files? Is any of it
             state the user would miss, or is it all regenerable cache? Nobody
             knows until it is measured. This script measures it.

      EXP-2  "Our binary cannot delete itself."
             ide\main.pp TMainIDE.LoadGlobalOptions: when the config's
             EnvironmentOptions/Version@Lazarus differs from the version compiled
             into the running lazarus.exe, the IDE asks Upgrade/Downgrade and then
             runs DeleteDirectory(PCP+'bin') and DeleteDirectory(PCP+'units').
             Our exe is REQUIRED to live in <pcp>\bin (ide\lazarusmanager.pas:314
             is the only place startlazarus looks). So a wrong version stamp aims
             a delete at our own install. On Windows the RUNNING exe is locked --
             but DeleteDirectory (components\lazutils\fileutil.inc) walks the
             directory in FindFirst order and EXITS on the FIRST failure, so what
             survives depends on where lazarus.exe sorts relative to our DLLs.
             That is an accident, not a design. This script measures the accident.

    WHAT IT DOES NOT DO
    -------------------
      * It writes NO production state. Our "pcp" is inside the disposable stage,
        never %LOCALAPPDATA%\Aefos\lazarus.
      * It does not touch installer\ or scripts\. It reproduces the build command
        line those scripts use, on a DISPOSABLE COPY of a Lazarus tree.
      * It does not judge usability. The owner's live-verify is the final ruler.

    SAFETY -- the same mechanism as run-roundtrip-gate.ps1
    ------------------------------------------------------
      * -LazarusSource is COPIED (robocopy) to a scratch stage; the source is only
        read. The script REFUSES to run when the stage or the source resolves to
        the machine's REAL Lazarus (the one named in
        %LOCALAPPDATA%\lazarus\environmentoptions.xml).
      * Every binary/config of the REAL IDE is SHA-256'd before and after, and the
        run fails if any of them changed.
      * Every lazbuild / lazarus.exe invoked is the STAGE's copy, never C:\lazarus.

.PARAMETER LazarusSource
    Lazarus tree to clone into the stage. Read-only. Default D:\lazarus.

.PARAMETER StageRoot
    Where the disposable copy lives. Default %TEMP%\aefos-laz-iso-<rand>.

.PARAMETER SourceRoot
    Root holding packages\Lazarus\Aefos.Lazarus.IDE.lpk. Default: the repo root.

.PARAMETER Experiment
    Exp1 (build + tree impact), Exp2 (the self-delete), Exp3 (the F2 slice: the
    user's THIRD-PARTY packages), or Both (= Exp1 + Exp2, the default).
    Exp2 and Exp3 alone require a stage from a previous -KeepStage run.

    EXP-3 is the measurement F0 left open and that decides slice F2. F0 proved
    ZERO files written into the user's tree, but only with the two DOCKING packages
    in play. Nobody had measured whether the BuildMatrix Targets="*" entry still
    holds the output on our side once the user's OWN component packages are in the
    install list -- packages that live in his tree (Online Package Manager drops
    them under <lazdir>\components) or in a folder of his own, each with its own
    <UnitOutputDirectory>. This plants realistic ones (the field names: rxtools,
    MetaDarkStyle, virtualtreeview_package), imports them through the F2 engine and
    re-measures. With -PoisonInstallList it also plants a package that RESOLVES and
    then fails to compile, which is the only way to prove the automatic fallback.

.PARAMETER ForcePkgOutDir
    Seed an EnvironmentOptions/BuildMatrix entry of type OutDir (targets '*',
    mode 'default') so EVERY package compiles into <ourpcp>\lib\<pkg> instead of
    its own directory inside the user's tree. This is the candidate mitigation for
    whatever EXP-1 measures; run the script twice (with and without) to compare.

.PARAMETER BaselineUserBuild
    Before the BEFORE snapshot, run a plain `lazbuild --build-ide=` (no extra
    options, none of our packages, no TargetDirectory) so the stage ends up in the
    state the USER'S OWN "Package > Install/Uninstall Packages > Save and rebuild
    IDE" would leave it in, AT THE STAGE'S PATH. Without this the baseline is a
    tree whose .compiled stamps still name the ORIGINAL directory, every stamp
    mismatches, and the measurement blames US for what the copy caused.

.PARAMETER IdeOpts
    The string passed as `--build-ide=<opts>`. Default '-g- -Xs' (what
    scripts\build-lazarus.ps1 uses). Pass '' to measure a build whose package
    compiler parameters are IDENTICAL to the user's own.

.PARAMETER UseSeeder
    Seed OUR pcp through scripts\aefos-laz-seed-pcp.ps1 (the F1 engine) instead of
    the inline XML this probe used to measure F0. This is what proves the ENGINE --
    not a one-off here-string -- produces a pcp that builds into <pcp>\bin, derives
    the version stamp from the user's tree and writes nothing on his side. With it,
    -ForcePkgOutDir selects whether the engine redirects package output.

.PARAMETER Sabotage
    Inject a fault AFTER a real build, to prove the new checks can actually fail:
      BinSortOrder      plant a file in <pcp>\bin whose name sorts BEFORE
                        lazarus.exe -- main.pp's DeleteDirectory would destroy it
                        before the locked exe stops the loop (measured in F0).
      StaleVersionStamp rewrite our Version@Lazarus to the literal "2.2.6" that
                        scripts\build-lazarus.ps1:529 hardcodes today.
    A sabotaged run is EXPECTED to exit 1.
    Pass more than one through `pwsh -Command`, not `pwsh -File`: with -File every
    argument arrives as a single STRING, so "-Sabotage A,B" binds as one bogus
    value and ValidateSet rejects it before anything runs.

.PARAMETER SkipIncremental
    Do not run the second, incremental build (risk R10: is a rebuild cheap?).

.PARAMETER KeepStage
    Keep the stage (needed to re-run with -Experiment Exp2).

.EXAMPLE
    pwsh -File tests\lazarus-installer\run-isolated-ide-probe.ps1 -KeepStage
#>

[CmdletBinding()]
param(
    [string]$LazarusSource = 'D:\lazarus',
    [string]$StageRoot,
    [string]$SourceRoot,
    [ValidateSet('Exp1', 'Exp2', 'Exp3', 'Both')]
    [string]$Experiment = 'Both',
    [switch]$PoisonInstallList,
    [switch]$NoCulpritRetry,
    [switch]$ForcePkgOutDir,
    [switch]$BaselineUserBuild,
    [string]$IdeOpts = '-g- -Xs',
    [switch]$UseSeeder,
    [ValidateSet('BinSortOrder', 'StaleVersionStamp')]
    [string[]]$Sabotage = @(),
    [switch]$SkipIncremental,
    [switch]$KeepStage
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PkgName = 'Aefos.Lazarus.IDE'

$Script:Checks = @()
$Script:Notes  = @()

# SHA-256 through .NET, not Get-FileHash: identical behaviour from a console, a CI
# step and a POSIX shell wrapper (Git Bash rewrites PSModulePath and PowerShell
# then cannot autoload Utility), and several times faster over ~40k files.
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
    if ($Ok) { Write-Host ("  [PASS] {0,-24} {1}" -f $Id, $Detail) -ForegroundColor Green }
    else     { Write-Host ("  [FAIL] {0,-24} {1}" -f $Id, $Detail) -ForegroundColor Red }
}

# A measured fact that is neither pass nor fail. The whole point of F0 is numbers,
# and a number that is only true sometimes must say so out loud.
function Add-Note {
    param([string]$Id, [string]$Text)
    $Script:Notes += [pscustomobject]@{ Id = $Id; Text = $Text }
    Write-Host ("  [MEAS] {0,-24} {1}" -f $Id, $Text) -ForegroundColor Cyan
}

# ---------------------------------------------------------------------------
# Fingerprinting. Size + mtime everywhere (cheap over ~40k files), SHA-256 only
# where state can hide and a same-size/same-mtime rewrite would be plausible: the
# tree ROOT (lazarus.exe and the DLLs) and every config directory. Compiler output
# always moves its mtime, so size+mtime is a sufficient WRITE detector there.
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
            $diffs.Add([pscustomobject]@{ rel = $rel; change = 'Added'; bytes = [int64]$a[$rel].len; detail = 'new file' })
        }
    }
    foreach ($rel in $b.Keys) {
        if (-not $a.ContainsKey($rel)) {
            $diffs.Add([pscustomobject]@{ rel = $rel; change = 'Removed'; bytes = [int64]$b[$rel].len; detail = 'was there before' })
            continue
        }
        $x = $b[$rel]; $y = $a[$rel]
        $changed = $false
        $why = ''
        if ([int64]$x.len -ne [int64]$y.len) { $changed = $true; $why = ("size {0} -> {1}" -f $x.len, $y.len) }
        elseif ($x.sha -and $y.sha -and $x.sha -ne $y.sha) { $changed = $true; $why = 'content (sha256)' }
        elseif ((-not $x.sha) -and $x.mt -ne $y.mt) { $changed = $true; $why = 'rewritten (mtime)' }
        if ($changed) {
            $diffs.Add([pscustomobject]@{ rel = $rel; change = 'Modified'; bytes = [int64]$y.len; detail = $why })
        }
    }
    # Leading comma: an EMPTY result must reach the caller as an empty array, not as
    # "nothing". Without it $x = Compare-Fingerprint... is $null on a clean run,
    # @($null) counts as ONE element and the report claims "1 changed file" and then
    # dies on $null.rel -- i.e. the perfect result would be reported as a defect.
    return ,$diffs.ToArray()
}

# ---------------------------------------------------------------------------
# CLASSIFICATION. The verdict of EXP-1 is not "N files changed", it is "N files
# changed and here is what they ARE". Directory wins over extension: a .pas found
# under a package lib\ dir is still build output.
# ---------------------------------------------------------------------------
function Get-ChangeBucket {
    param([string]$Rel)
    $lower = $Rel.ToLowerInvariant()
    if ($lower -match '(^|\\)lib\\')     { return 'pkg-lib' }
    if ($lower -match '(^|\\)units\\')   { return 'pkg-units' }
    if ($lower -match '(^|\\)bin\\')     { return 'tree-bin' }
    switch ([System.IO.Path]::GetExtension($lower)) {
        '.ppu'      { return 'compiler-out' }
        '.o'        { return 'compiler-out' }
        '.a'        { return 'compiler-out' }
        '.or'       { return 'compiler-out' }
        '.res'      { return 'compiler-out' }
        '.compiled' { return 'compiler-out' }
        '.lpk'      { return 'package-manifest' }
        '.lps'      { return 'session' }
        '.xml'      { return 'config' }
        '.cfg'      { return 'config' }
        '.inc'      { return 'source-include' }
        '.pas'      { return 'source' }
        '.pp'       { return 'source' }
        '.lpr'      { return 'source' }
        '.exe'      { return 'binary' }
        '.dll'      { return 'binary' }
        '.log'      { return 'log' }
        default     { return 'other' }
    }
}

# Buckets that are regenerable compiler cache: losing them costs the user a
# rebuild, never data. Anything OUTSIDE this set is what the verdict hangs on.
$Script:CacheBuckets = @('pkg-lib', 'pkg-units', 'compiler-out')

function Show-DiffClassified {
    param($Diffs, [string]$Title, [string]$TsvPath)

    $all = @($Diffs)
    Write-Head ("-- {0}: {1} changed file(s) --" -f $Title, $all.Count)
    if ($TsvPath) {
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.AppendLine("change`tbucket`ttop`tbytes`trel`tdetail")
        foreach ($d in $all) {
            $top = $d.rel.Split('\')[0]
            if ($d.rel -notlike '*\*') { $top = '<root>' }
            [void]$sb.AppendLine(("{0}`t{1}`t{2}`t{3}`t{4}`t{5}" -f $d.change, (Get-ChangeBucket $d.rel), $top, $d.bytes, $d.rel, $d.detail))
        }
        [System.IO.File]::WriteAllText($TsvPath, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
        Write-Host "  full list -> $TsvPath"
    }
    if ($all.Count -eq 0) {
        Write-Ok '  nothing changed.'
        return [pscustomobject]@{ Total = 0; NonCache = @(); Bytes = 0 }
    }

    Write-Host ''
    Write-Host '  by change type:'
    foreach ($grp in ($all | Group-Object change | Sort-Object Name)) {
        $mb = (($grp.Group | Measure-Object -Property bytes -Sum).Sum) / 1MB
        Write-Host ("    {0,-9} {1,7} file(s)  {2,10:N2} MB" -f $grp.Name, $grp.Count, $mb)
    }

    Write-Host ''
    Write-Host '  by nature (directory wins over extension):'
    foreach ($grp in ($all | Group-Object { Get-ChangeBucket $_.rel } | Sort-Object Count -Descending)) {
        $mb = (($grp.Group | Measure-Object -Property bytes -Sum).Sum) / 1MB
        $tag = if ($Script:CacheBuckets -contains $grp.Name) { 'cache    ' } else { 'NOT-CACHE' }
        $color = if ($Script:CacheBuckets -contains $grp.Name) { 'DarkGray' } else { 'Yellow' }
        Write-Host ("    [{0}] {1,-18} {2,7} file(s)  {3,10:N2} MB" -f $tag, $grp.Name, $grp.Count, $mb) -ForegroundColor $color
    }

    Write-Host ''
    Write-Host '  by top-level directory of the user tree:'
    foreach ($grp in ($all | Group-Object { if ($_.rel -like '*\*') { $_.rel.Split('\')[0] } else { '<root>' } } | Sort-Object Count -Descending)) {
        $mb = (($grp.Group | Measure-Object -Property bytes -Sum).Sum) / 1MB
        Write-Host ("    {0,-24} {1,7} file(s)  {2,10:N2} MB" -f $grp.Name, $grp.Count, $mb)
    }

    $nonCache = @($all | Where-Object { $Script:CacheBuckets -notcontains (Get-ChangeBucket $_.rel) })
    Write-Host ''
    if ($nonCache.Count -eq 0) {
        Write-Ok '  every changed file is regenerable compiler cache.'
    } else {
        Write-Warn ("  {0} changed file(s) are NOT compiler cache -- these are the ones that decide the verdict:" -f $nonCache.Count)
        foreach ($d in ($nonCache | Sort-Object change, rel | Select-Object -First 60)) {
            Write-Host ("    {0,-9} {1,-14} {2}   [{3}]" -f $d.change, (Get-ChangeBucket $d.rel), $d.rel, $d.detail) -ForegroundColor Yellow
        }
        if ($nonCache.Count -gt 60) { Write-Warn ("    ... and {0} more (see the TSV)" -f ($nonCache.Count - 60)) }
    }
    $totalMb = (($all | Measure-Object -Property bytes -Sum).Sum) / 1MB
    return [pscustomobject]@{ Total = $all.Count; NonCache = $nonCache; Bytes = $totalMb }
}

function Get-DirStats {
    param([string]$Root)
    if (-not (Test-Path -LiteralPath $Root)) { return [pscustomobject]@{ Files = 0; Mb = 0.0; MaxRel = 0 } }
    $n = 0; $bytes = [int64]0; $maxRel = 0
    $full = [System.IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    foreach ($p in [System.IO.Directory]::EnumerateFiles($Root, '*', [System.IO.SearchOption]::AllDirectories)) {
        $n++
        $bytes += (New-Object System.IO.FileInfo($p)).Length
        $rel = $p.Substring($full.Length)
        if ($rel.Length -gt $maxRel) { $maxRel = $rel.Length }
    }
    return [pscustomobject]@{ Files = $n; Mb = [Math]::Round($bytes / 1MB, 2); MaxRel = $maxRel }
}

# Returns the array WRAPPED IN A SINGLE-ELEMENT ARRAY (the leading comma). Without
# it PowerShell unrolls an EMPTY result to "nothing", the caller gets $null, and
# under Set-StrictMode the next .Count throws -- which is exactly what happened the
# first time EXP-2 ran, because the directory it was measuring had just been DELETED
# by the IDE. The measurement must survive the thing it is measuring.
function Get-FileNames {
    param([string]$Root)
    $names = @()
    if (Test-Path -LiteralPath $Root) {
        $full = [System.IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
        $names = @([System.IO.Directory]::EnumerateFiles($Root, '*', [System.IO.SearchOption]::AllDirectories) |
            ForEach-Object { $_.Substring($full.Length) } | Sort-Object)
    }
    return ,$names
}

# ---------------------------------------------------------------------------
# Win32 helper for EXP-2. The version-mismatch prompt is a MODAL IDEQuestionDialog
# on the IDE's main thread, so nothing happens until a human clicks. We click it
# with BM_CLICK on the child button whose caption matches -- SendMessage works on
# an unfocused window, so the probe does not have to fight for foreground (SendKeys
# would). If no button is found the run says so instead of guessing.
# ---------------------------------------------------------------------------
Add-Type -Namespace AefosProbe -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
[DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr hWnd, EnumWindowsProc lpEnumFunc, IntPtr lParam);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr hWnd, System.Text.StringBuilder s, int n);
[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr hWnd, System.Text.StringBuilder s, int n);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
[DllImport("user32.dll")] public static extern IntPtr SendMessageW(IntPtr hWnd, uint msg, IntPtr wp, IntPtr lp);
public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

public static string Caption(IntPtr h) {
    var sb = new System.Text.StringBuilder(512);
    GetWindowTextW(h, sb, sb.Capacity);
    return sb.ToString();
}
public static string ClassOf(IntPtr h) {
    var sb = new System.Text.StringBuilder(256);
    GetClassNameW(h, sb, sb.Capacity);
    return sb.ToString();
}
public static System.Collections.Generic.List<IntPtr> TopWindows(uint wantPid) {
    var res = new System.Collections.Generic.List<IntPtr>();
    EnumWindows(delegate(IntPtr h, IntPtr l) {
        uint pid; GetWindowThreadProcessId(h, out pid);
        if (pid == wantPid && IsWindowVisible(h)) res.Add(h);
        return true;
    }, IntPtr.Zero);
    return res;
}
public static System.Collections.Generic.List<IntPtr> Children(IntPtr parent) {
    var res = new System.Collections.Generic.List<IntPtr>();
    EnumChildWindows(parent, delegate(IntPtr h, IntPtr l) { res.Add(h); return true; }, IntPtr.Zero);
    return res;
}
public static bool ClickButton(IntPtr parent, string captionPart) {
    foreach (IntPtr c in Children(parent)) {
        string cls = ClassOf(c);
        string cap = Caption(c);
        if (cls.IndexOf("Button", System.StringComparison.OrdinalIgnoreCase) >= 0 &&
            cap.Replace("&", "").IndexOf(captionPart, System.StringComparison.OrdinalIgnoreCase) >= 0) {
            SendMessageW(c, 0x00F5 /* BM_CLICK */, IntPtr.Zero, IntPtr.Zero);
            return true;
        }
    }
    return false;
}
'@

function Get-ProcessWindowReport {
    param([int]$ProcessId)
    $out = @()
    foreach ($h in [AefosProbe.Win]::TopWindows([uint32]$ProcessId)) {
        $out += ("'" + [AefosProbe.Win]::Caption($h) + "' [" + [AefosProbe.Win]::ClassOf($h) + "]")
    }
    return $out
}

# ---------------------------------------------------------------------------
# Resolve paths + refuse to run against the machine's real IDE (same mechanism as
# run-roundtrip-gate.ps1: the real tree is READ to build a guard, never a target).
# ---------------------------------------------------------------------------
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$RepoRoot  = Split-Path -Parent (Split-Path -Parent $ScriptDir)
if ([string]::IsNullOrWhiteSpace($SourceRoot)) { $SourceRoot = $RepoRoot }

$Lpk = Join-Path $SourceRoot 'packages\Lazarus\Aefos.Lazarus.IDE.lpk'
if (-not (Test-Path -LiteralPath $Lpk)) { throw "Aefos package not found at '$Lpk'." }

# The F1 seeding engine. Dot-sourced HERE, before this script assigns any of its
# own path variables: dot-sourcing runs the other script IN THIS SCOPE, so its
# param() block creates $LazarusDir/$TargetPcp/$UserPcp/... as empty variables.
# Doing it later would silently blank this probe's own $UserPcp.
$SeedEngine = Join-Path $RepoRoot 'scripts\aefos-laz-seed-pcp.ps1'
if (-not (Test-Path -LiteralPath $SeedEngine)) { throw "Seeding engine not found at '$SeedEngine'." }
. $SeedEngine

# The F2 component-import engine, dot-sourced at the same site and for the same
# reason. Its file-scope parameters are deliberately named so none of them collides
# with a parameter of THIS script (it calls its build options -BuildIdeOptions, not
# -IdeOpts, precisely because $IdeOpts is a parameter here and dot-sourcing would
# blank it).
$ImportEngine = Join-Path $RepoRoot 'scripts\aefos-laz-import-components.ps1'
if (-not (Test-Path -LiteralPath $ImportEngine)) { throw "Import engine not found at '$ImportEngine'." }
. $ImportEngine

$SqliteDll  = Join-Path $RepoRoot 'source\data\ThirdParty\sqlite\bin\sqlite3.dll'
$VtermDll   = Join-Path $RepoRoot 'source\terminal\ThirdParty\libvterm\obj\libvterm.dll'
$WebViewDll = Join-Path $RepoRoot 'installer\lazarus\WebView2Loader.dll'

if ([string]::IsNullOrWhiteSpace($StageRoot)) {
    $StageRoot = Join-Path $env:TEMP ('aefos-laz-iso-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
}
$StageLaz  = Join-Path $StageRoot 'lazarus'      # the user's tree (disposable copy)
$UserPcp   = Join-Path $StageRoot 'userpcp'      # the user's config (must stay untouched)
$OurPcp    = Join-Path $StageRoot 'aefospcp'     # OUR pcp: <OurPcp>\bin\lazarus.exe
$StageMeta = Join-Path $StageRoot 'probe'

Write-Host '=================================================================='
Write-Host ' Aefos AI - MILESTONE 2 / F0 - isolated IDE measurement probe'
Write-Host '=================================================================='
Write-Host "repo root      : $RepoRoot"
Write-Host "lazarus source : $LazarusSource"
Write-Host "stage          : $StageRoot"
Write-Host "experiment     : $Experiment"
Write-Host ("force pkg out  : {0}" -f $ForcePkgOutDir.IsPresent)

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
foreach ($f in @('packagefiles.xml', 'miscellaneousoptions.xml', 'environmentoptions.xml', 'staticpackages.inc', 'editoroptions.xml')) {
    $GuardFiles += (Join-Path $RealPcp $f)
}
$GuardFiles = @($GuardFiles | Where-Object { Test-Path -LiteralPath $_ })
$GuardBefore = @{}
foreach ($f in $GuardFiles) { $GuardBefore[$f] = Get-Sha256 -Path $f }

function Test-SamePath {
    param([string]$A, [string]$B)
    if ([string]::IsNullOrWhiteSpace($A) -or [string]::IsNullOrWhiteSpace($B)) { return $false }
    try {
        return ([System.IO.Path]::GetFullPath($A).TrimEnd('\') -ieq [System.IO.Path]::GetFullPath($B).TrimEnd('\'))
    } catch { return $false }
}

if (Test-SamePath $StageLaz $LazarusSource) { throw 'Stage and source are the same tree. Refusing.' }
foreach ($ours in @($StageRoot, $StageLaz, $UserPcp, $OurPcp)) {
    if ($RealLazDir -and (Test-SamePath $ours $RealLazDir)) { throw "'$ours' resolves to your REAL Lazarus ('$RealLazDir'). Refusing." }
    if (Test-SamePath $ours $RealPcp) { throw "'$ours' resolves to your REAL Lazarus config ('$RealPcp'). Refusing." }
}
if ($RealLazDir -and (Test-SamePath $LazarusSource $RealLazDir)) {
    throw "-LazarusSource points at the Lazarus this machine actually uses ('$RealLazDir'). Point it at a disposable tree."
}

$BeforeLazFile  = Join-Path $StageMeta 'before-laz.tsv'
$BeforeUserFile = Join-Path $StageMeta 'before-userpcp.tsv'
$AfterLazFile   = Join-Path $StageMeta 'after-laz.tsv'

# ===========================================================================
# EXP-1
# ===========================================================================
if ($Experiment -in @('Exp1', 'Both')) {

    foreach ($needed in @('lazbuild.exe', 'lazarus.exe')) {
        $p = Join-Path $LazarusSource $needed
        if (-not (Test-Path -LiteralPath $p)) { throw "'$LazarusSource' is not a usable Lazarus tree: '$needed' missing." }
    }
    $FpcVerDir = Get-ChildItem -LiteralPath (Join-Path $LazarusSource 'fpc') -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } | Sort-Object Name -Descending | Select-Object -First 1
    if (-not $FpcVerDir) { throw "'$LazarusSource\fpc\<version>' not found; the probe needs the FPC that ships with that Lazarus." }
    $FpcVer = $FpcVerDir.Name
    $SrcVerInc = Join-Path $LazarusSource 'ide\packages\ideconfig\version.inc'
    $LazVersion = '0.0'
    if (Test-Path -LiteralPath $SrcVerInc) {
        $LazVersion = ((Get-Content -LiteralPath $SrcVerInc -Raw).Trim() -replace "^'", '' -replace "'$", '')
    }
    Write-Host "fpc version    : $FpcVer"
    Write-Host "laz version    : $LazVersion  (from ide\packages\ideconfig\version.inc)"

    if (Test-Path -LiteralPath $StageRoot) { Remove-Item -LiteralPath $StageRoot -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $StageRoot, $UserPcp, $OurPcp, $StageMeta | Out-Null

    # -- 1. stage a disposable Lazarus -------------------------------------
    Write-Head '-- EXP-1 step 1: stage a disposable copy of the user tree --'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    # Residue of a previous Aefos experiment is stripped from the COPY so the
    # baseline is an Aefos-free IDE (robocopy /XF takes either a full path or a
    # wildcard per entry, never both -- exit 16 otherwise).
    $xf = @(
        'lazarus-aefos-backup-*.exe',
        (Join-Path $LazarusSource 'aefos-laz-buildide.log'),
        (Join-Path $LazarusSource 'AEFOS-UNINSTALL-README.txt'),
        (Join-Path $LazarusSource 'environmentoptions.xml')
    )
    $rcArgs = @($LazarusSource, $StageLaz, '/MIR', '/MT:16', '/NFL', '/NDL', '/NJH', '/NJS', '/NP', '/R:1', '/W:1', '/XF') + $xf
    & robocopy.exe @rcArgs | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed staging the Lazarus tree (exit $LASTEXITCODE)." }
    $sw.Stop()
    $stageStats = Get-DirStats -Root $StageLaz
    Write-Ok ("staged {0:N0} file(s) / {1:N0} MB in {2:N0}s" -f $stageStats.Files, $stageStats.Mb, $sw.Elapsed.TotalSeconds)

    # -- 2. plant the user's config (never passed to any writer of ours) ----
    $userEnv = @"
<?xml version="1.0" encoding="UTF-8"?>
<CONFIG>
  <EnvironmentOptions>
    <Version Value="110" Lazarus="$LazVersion"/>
    <LazarusDirectory Value="$($StageLaz.TrimEnd('\'))"/>
    <Language ID="en"/>
    <Desktop>
      <ObjectInspectorOptions>
        <GridBackgroundColor Value="16777215"/>
      </ObjectInspectorOptions>
    </Desktop>
  </EnvironmentOptions>
</CONFIG>
"@
    [System.IO.File]::WriteAllText((Join-Path $UserPcp 'environmentoptions.xml'), $userEnv, (New-Object System.Text.UTF8Encoding($false)))
    foreach ($inert in @('editoroptions.xml', 'packagefiles.xml', 'miscellaneousoptions.xml', 'codetoolsoptions.xml')) {
        $body = "<?xml version=""1.0"" encoding=""UTF-8""?>`r`n<CONFIG>`r`n  <UserData Value=""planted-by-f0-probe""/>`r`n</CONFIG>`r`n"
        [System.IO.File]::WriteAllText((Join-Path $UserPcp $inert), $body, (New-Object System.Text.UTF8Encoding($false)))
    }

    # -- 2b. optional: put the stage in "the user just rebuilt his own IDE" state
    # A .compiled stamp records the ABSOLUTE paths and the exact compiler
    # parameters of the last build (proven by diffing one: only the path prefix and
    # the extra options differ). Staging changes every path, so a copied tree is
    # ALWAYS fully stale and a first build there rewrites everything -- which would
    # be measured as OUR damage. This step re-establishes the stamps at the stage's
    # own path, using a plain `--build-ide=` with none of our packages: exactly what
    # Package > Install/Uninstall Packages does on the user's machine.
    if ($BaselineUserBuild) {
        Write-Head '-- EXP-1 step 1b: reproduce "the user just rebuilt his own IDE" at the stage path --'
        $UserBuildPcp = Join-Path $StageRoot 'userbuildpcp'
        New-Item -ItemType Directory -Force -Path $UserBuildPcp | Out-Null
        $ubEnv = @"
<?xml version="1.0" encoding="UTF-8"?>
<CONFIG>
  <EnvironmentOptions>
    <Version Value="110" Lazarus="$LazVersion"/>
    <LazarusDirectory Value="$($StageLaz.TrimEnd('\'))"/>
    <CompilerFilename Value="`$(Lazarusdir)\fpc\$FpcVer\bin\i386-win32\fpc.exe"/>
    <FPCSourceDirectory Value="`$(LazarusDir)\fpc\`$(FPCVer)\source"/>
    <MakeFilename Value="`$(Lazarusdir)\fpc\$FpcVer\bin\i386-win32\make.exe"/>
    <TestBuildDirectory Value="$($StageRoot.TrimEnd('\'))\testbuild\"/>
    <Language ID="en"/>
  </EnvironmentOptions>
</CONFIG>
"@
        [System.IO.File]::WriteAllText((Join-Path $UserBuildPcp 'environmentoptions.xml'), $ubEnv, (New-Object System.Text.UTF8Encoding($false)))
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        & (Join-Path $StageLaz 'lazbuild.exe') "--pcp=$UserBuildPcp" "--lazarusdir=$StageLaz" '--build-ide=' *>&1 |
            Tee-Object -FilePath (Join-Path $StageMeta 'build-0-userstyle.log') | Out-Null
        $ubExit = $LASTEXITCODE
        $sw.Stop()
        Add-Check -Id 'BASELINE-BUILD' -Ok ($ubExit -eq 0) -Detail ("plain --build-ide= exit {0} in {1:N0}s" -f $ubExit, $sw.Elapsed.TotalSeconds)
    }

    # -- 3. snapshot BEFORE -------------------------------------------------
    Write-Head '-- EXP-1 step 2: snapshot BEFORE --'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $lazBefore  = New-TreeFingerprint -Root $StageLaz -Scope 'Laz'
    $userBefore = New-TreeFingerprint -Root $UserPcp  -Scope 'Pcp'
    $sw.Stop()
    Save-Fingerprint -Records $lazBefore  -Path $BeforeLazFile
    Save-Fingerprint -Records $userBefore -Path $BeforeUserFile
    Write-Ok ("{0:N0} file(s) fingerprinted in {1:N0}s" -f @($lazBefore).Count, $sw.Elapsed.TotalSeconds)
    $StageExeShaBefore = Get-Sha256 -Path (Join-Path $StageLaz 'lazarus.exe')

    # -- 4. seed OUR pcp ----------------------------------------------------
    # The file name is miscellaneousoptions.xml (ide\miscoptions.pas MiscOptsFilename);
    # seeding "miscoptions.xml" is silently ignored and the build falls back to
    # CalcTargets case 4, which writes INTO the user's tree.
    Write-Head '-- EXP-1 step 3: seed OUR pcp (TargetDirectory = <ourpcp>\bin) --'
    $OurBin = Join-Path $OurPcp 'bin'

if ($UseSeeder) {
    # F1 path: the ENGINE seeds, this probe only measures. -UserPcp is the config
    # the probe planted for "the user"; the engine reads it and patches a COPY on
    # our side. It must never write there -- USERPCP-UNTOUCHED below is the proof.
    Write-Host "  seeding through $SeedEngine"
    $seed = New-AefosIsolatedPcpSeed -LazarusDir $StageLaz -TargetPcp $OurPcp -UserPcp $UserPcp `
        -NoPkgOutDirRedirect:(-not $ForcePkgOutDir)
    $outside = @($seed.FilesWritten | Where-Object {
        -not ([System.IO.Path]::GetFullPath($_)).StartsWith(([System.IO.Path]::GetFullPath($OurPcp).TrimEnd('\') + '\'), [System.StringComparison]::OrdinalIgnoreCase)
    })
    Add-Check -Id 'SEED-CONTAINED' -Ok ($outside.Count -eq 0) `
        -Detail ("{0} file(s) written, {1} outside <ourpcp>" -f @($seed.FilesWritten).Count, $outside.Count)
    $stamp = Test-AefosIsolatedPcpStamp -TargetPcp $OurPcp -LazarusDir $StageLaz
    Add-Check -Id 'SEED-VERSION-STAMP' -Ok $stamp.Ok `
        -Detail ("Version@Lazarus seeded '{0}', tree says '{1}'" -f $stamp.Seeded, $stamp.Expected)
    Add-Note -Id 'SEED-ENV-SOURCE' -Text ("environmentoptions.xml seeded from: {0}" -f `
        $(if ($seed.SeededEnvFrom) { $seed.SeededEnvFrom } else { '(fresh)' }))
    Write-Ok "seeded by the F1 engine -> $OurPcp"
}
else {
    $matrixXml = ''
    if ($ForcePkgOutDir) {
        # The build matrix (ide\packages\ideconfig\modematrixopts.pas): an option of
        # Type=OutDir overrides -FU for every target it fits, which is the only
        # documented knob that can move PACKAGE output off the user's tree without
        # making that tree read-only.
        # TWO gotchas, both paid for by a run that measured no effect at all:
        #  * it does NOT live inside <EnvironmentOptions>. environmentopts.pp:1579
        #    creates FConfigStore as TXMLOptionsStorage.Create(FXMLCfg) with NO base
        #    path, so :944 AppendBasePath('BuildMatrix') resolves at the XML ROOT.
        #  * Modes must literally NAME a mode: BuildMatrixModeFits returns false for
        #    an empty pattern, and with no project loaded the active mode is 'default'.
        $matrixXml = @"
  <BuildMatrix Count="1">
    <Item1 ID="AefosF0OutDir" Targets="*" Modes="default" Type="OutDir" Value="$($OurPcp.TrimEnd('\'))\pkglib\`$(PkgName)\`$(TargetCPU)-`$(TargetOS)"/>
  </BuildMatrix>
"@
    }
    $ourEnv = @"
<?xml version="1.0" encoding="UTF-8"?>
<CONFIG>
  <EnvironmentOptions>
    <Version Value="110" Lazarus="$LazVersion"/>
    <LazarusDirectory Value="$($StageLaz.TrimEnd('\'))"/>
    <CompilerFilename Value="`$(Lazarusdir)\fpc\$FpcVer\bin\i386-win32\fpc.exe"/>
    <FPCSourceDirectory Value="`$(LazarusDir)\fpc\`$(FPCVer)\source"/>
    <MakeFilename Value="`$(Lazarusdir)\fpc\$FpcVer\bin\i386-win32\make.exe"/>
    <TestBuildDirectory Value="$($StageRoot.TrimEnd('\'))\testbuild\"/>
    <FppkgConfigFile Value="$($OurPcp.TrimEnd('\'))\fppkg\fppkg.cfg"/>
    <Debugger>
      <Configs>
        <Config ConfigName="FpDebug" ConfigClass="TFpDebugDebugger" Active="True" UID="{B843F352-7E49-4510-A431-3A26F3BC7E58}"/>
      </Configs>
    </Debugger>
    <Language ID="en"/>
  </EnvironmentOptions>
$matrixXml</CONFIG>
"@
    [System.IO.File]::WriteAllText((Join-Path $OurPcp 'environmentoptions.xml'), $ourEnv, (New-Object System.Text.UTF8Encoding($false)))

    $ourMisc = @"
<?xml version="1.0" encoding="UTF-8"?>
<CONFIG>
  <MiscellaneousOptions>
    <Version Value="3"/>
    <BuildLazarusOptions>
      <Profiles Count="1">
        <Profile0 Name="AefosIDE">
          <TargetDirectory Value="$($OurBin.TrimEnd('\'))"/>
          <IdeBuildMode Value="Build"/>
          <UpdateRevisionInc Value="False"/>
        </Profile0>
      </Profiles>
      <ProfileIndex Value="0"/>
    </BuildLazarusOptions>
  </MiscellaneousOptions>
</CONFIG>
"@
    [System.IO.File]::WriteAllText((Join-Path $OurPcp 'miscellaneousoptions.xml'), $ourMisc, (New-Object System.Text.UTF8Encoding($false)))

    # Isolated fppkg config so the first IDE launch (EXP-2) does not open the
    # first-run wizard. Shape mirrors scripts\build-lazarus.ps1 stage 3.
    $FppkgDir = Join-Path $OurPcp 'fppkg'
    $FppkgCfgDir = Join-Path $FppkgDir 'config'
    New-Item -ItemType Directory -Force -Path $FppkgCfgDir | Out-Null
    $FpcPrefix = (Join-Path (Join-Path $StageLaz 'fpc') $FpcVer).TrimEnd('\') + '\'
    $FppkgCfg = @'
[Defaults]
ConfigVersion=5
LocalRepository=__LOCALREPO__
BuildDir={LocalRepository}build\
ArchivesDir={LocalRepository}archives\
CompilerConfigDir={LocalRepository}config\
RemoteMirrors=https://www.freepascal.org/repository/mirrors.xml
RemoteRepository=auto
CompilerConfig=default
FPMakeCompilerConfig=default
Downloader=FPC
InstallRepository=user

[Repository]
Name=fpc
Description=Packages installed along with the Free Pascal Compiler
Path=__FPCPREFIX__
Prefix=__FPCPREFIX__

[Repository]
Name=user
Description=User-installed packages
Path={LocalRepository}
Prefix={LocalRepository}
'@
    $FppkgCfg = $FppkgCfg.Replace('__LOCALREPO__', ($FppkgDir.TrimEnd('\') + '\')).Replace('__FPCPREFIX__', $FpcPrefix)
    [System.IO.File]::WriteAllText((Join-Path $FppkgDir 'fppkg.cfg'), $FppkgCfg, (New-Object System.Text.UTF8Encoding($false)))
    $FppkgDefault = @'
[Defaults]
ConfigVersion=5
GlobalPrefix=__FPCPREFIX__
LocalPrefix={LocalRepository}
GlobalInstallDir={GlobalPrefix}
LocalInstallDir={LocalPrefix}
Compiler=__FPCPREFIX__bin\i386-win32\fpc.exe
OS=win32
CPU=i386
Version=__FPCVER__
'@
    $FppkgDefault = $FppkgDefault.Replace('__FPCPREFIX__', $FpcPrefix).Replace('__FPCVER__', $FpcVer)
    [System.IO.File]::WriteAllText((Join-Path $FppkgCfgDir 'default'), $FppkgDefault, (New-Object System.Text.UTF8Encoding($false)))
    Write-Ok "seeded environmentoptions.xml + miscellaneousoptions.xml + fppkg -> $OurPcp"
}

    # -- 5. THE BUILD -------------------------------------------------------
    Write-Head '-- EXP-1 step 4: redirected IDE build (the STAGE lazbuild, never the real one) --'
    $StageLazBuild = Join-Path $StageLaz 'lazbuild.exe'
    $DockPkgs = @(
        (Join-Path $StageLaz 'components\anchordocking\design\anchordockingdsgn.lpk'),
        (Join-Path $StageLaz 'components\dockedformeditor\dockedformeditor.lpk')
    )
    foreach ($dp in $DockPkgs) { if (-not (Test-Path -LiteralPath $dp)) { throw "docking package missing in the stage: $dp" } }

    & $StageLazBuild "--pcp=$OurPcp" --add-package-link $Lpk | Out-Null
    foreach ($dp in $DockPkgs) { & $StageLazBuild "--pcp=$OurPcp" --add-package-link $dp | Out-Null }

    $AddPkgArgs = @('--add-package', $Lpk)
    foreach ($dp in $DockPkgs) { $AddPkgArgs += @('--add-package', $dp) }
    $buildLog = Join-Path $StageMeta 'build-1.log'
    Write-Host "  lazbuild --pcp=$OurPcp --lazarusdir=$StageLaz <3 packages> --build-ide=$IdeOpts"
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    & $StageLazBuild "--pcp=$OurPcp" "--lazarusdir=$StageLaz" @AddPkgArgs "--build-ide=$IdeOpts" *>&1 |
        Tee-Object -FilePath $buildLog | Out-Null
    $buildExit = $LASTEXITCODE
    $sw.Stop()
    $buildSecs1 = $sw.Elapsed.TotalSeconds
    Write-Host ("  build exit={0} in {1:N0}s (log: {2})" -f $buildExit, $buildSecs1, $buildLog)
    Add-Check -Id 'BUILD-EXIT' -Ok ($buildExit -eq 0) -Detail ("lazbuild --build-ide exit {0}, {1:N0}s" -f $buildExit, $buildSecs1)

    # -- 6. snapshot AFTER + classify --------------------------------------
    Write-Head '-- EXP-1 step 5: snapshot AFTER --'
    $lazAfter  = New-TreeFingerprint -Root $StageLaz -Scope 'Laz'
    $userAfter = New-TreeFingerprint -Root $UserPcp  -Scope 'Pcp'
    Save-Fingerprint -Records $lazAfter -Path $AfterLazFile

    $lazDiff = Compare-Fingerprint -Before $lazBefore -After $lazAfter
    $summary = Show-DiffClassified -Diffs $lazDiff -Title 'USER TREE after ONE redirected build' `
        -TsvPath (Join-Path $StageMeta 'exp1-tree-diff.tsv')

    $userDiff = Compare-Fingerprint -Before $userBefore -After $userAfter
    Add-Check -Id 'USERPCP-UNTOUCHED' -Ok ($userDiff.Count -eq 0) `
        -Detail ("{0} change(s) in the user's own config dir" -f $userDiff.Count)
    foreach ($d in $userDiff) { Write-Bad ("    {0} {1} [{2}]" -f $d.change, $d.rel, $d.detail) }

    $StageExeShaAfter = Get-Sha256 -Path (Join-Path $StageLaz 'lazarus.exe')
    Add-Check -Id 'USER-EXE-UNTOUCHED' -Ok ($StageExeShaAfter -eq $StageExeShaBefore) `
        -Detail "the user's lazarus.exe SHA-256 is unchanged"

    Add-Note -Id 'TREE-CHANGED-FILES' -Text ("{0} file(s), {1:N2} MB written into the user tree by one redirected build" -f $summary.Total, $summary.Bytes)
    Add-Note -Id 'TREE-NONCACHE' -Text ("{0} of them are NOT regenerable compiler cache" -f $summary.NonCache.Count)

    # -- 7. what we produced ------------------------------------------------
    Write-Head '-- EXP-1 step 6: what landed on OUR side --'
    $OurExe = Join-Path $OurBin 'lazarus.exe'
    $exeMade = Test-Path -LiteralPath $OurExe
    Add-Check -Id 'OUR-EXE-PRODUCED' -Ok $exeMade -Detail "$OurExe"
    if ($exeMade) {
        $binStats = Get-DirStats -Root $OurBin
        $pcpStats = Get-DirStats -Root $OurPcp
        Add-Note -Id 'OUR-BIN' -Text ("{0:N0} file(s) / {1:N0} MB in <ourpcp>\bin; lazarus.exe = {2:N2} MB" -f `
            $binStats.Files, $binStats.Mb, ((Get-Item -LiteralPath $OurExe).Length / 1MB))
        Add-Note -Id 'OUR-PCP-TOTAL' -Text ("{0:N0} file(s) / {1:N0} MB under <ourpcp> (the whole install)" -f $pcpStats.Files, $pcpStats.Mb)
        # Risk R6: MAX_PATH. Project the deepest produced relative path onto the
        # real destination so the number means something in production.
        $prodRoot = Join-Path (Join-Path $env:LOCALAPPDATA 'Aefos') 'lazarus'
        Add-Note -Id 'MAX-PATH' -Text ("deepest produced path = {0} chars relative; {1} chars under the real destination '{2}'" -f `
            $binStats.MaxRel, ($prodRoot.Length + 1 + $binStats.MaxRel), $prodRoot)
        $staticInc = Join-Path $OurPcp 'staticpackages.inc'
        $linked = (Test-Path -LiteralPath $staticInc) -and ((Get-Content -LiteralPath $staticInc -Raw) -match [Regex]::Escape($PkgName)) -and
                  (Select-String -Path $OurExe -Pattern $PkgName -SimpleMatch -Quiet)
        Add-Check -Id 'AEFOS-LINKED' -Ok $linked -Detail "staticpackages.inc names $PkgName and the exe carries the string"
    }

    # -- 8. incremental rebuild (risk R10) ----------------------------------
    if (-not $SkipIncremental -and $buildExit -eq 0) {
        Write-Head '-- EXP-1 step 7: SECOND build, unchanged inputs (is a rebuild cheap?) --'
        $mid = New-TreeFingerprint -Root $StageLaz -Scope 'Laz'
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        & $StageLazBuild "--pcp=$OurPcp" "--lazarusdir=$StageLaz" @AddPkgArgs "--build-ide=$IdeOpts" *>&1 |
            Tee-Object -FilePath (Join-Path $StageMeta 'build-2.log') | Out-Null
        $exit2 = $LASTEXITCODE
        $sw.Stop()
        $lazAfter2 = New-TreeFingerprint -Root $StageLaz -Scope 'Laz'
        $diff2 = Compare-Fingerprint -Before $mid -After $lazAfter2
        Write-Host ("  second build exit={0} in {1:N0}s" -f $exit2, $sw.Elapsed.TotalSeconds)
        $sum2 = Show-DiffClassified -Diffs $diff2 -Title 'USER TREE after the SECOND (incremental) build' `
            -TsvPath (Join-Path $StageMeta 'exp1-tree-diff-2.tsv')
        Add-Note -Id 'REBUILD-CHURN' -Text ("second build: exit {0}, {1:N0}s, {2} file(s) / {3:N2} MB touched in the user tree" -f `
            $exit2, $sw.Elapsed.TotalSeconds, $sum2.Total, $sum2.Bytes)
    }

    # -- 9. <ourpcp>\bin hygiene + the sort-order invariant -----------------
    # Runs AFTER the second build on purpose: lazbuild rolls the previous exe aside
    # on every --build-ide, so lazarus.old.exe only exists from the second one on.
    Write-Head '-- EXP-1 step 8: <ourpcp>\bin hygiene and the DeleteDirectory sort-order invariant --'

    if ($Sabotage -contains 'BinSortOrder') {
        # A file that sorts before lazarus.exe. F0 proved with a canary that
        # main.pp's DeleteDirectory kills exactly this one before the locked exe
        # stops the loop -- so the check below MUST catch it.
        $planted = Join-Path $OurBin 'aaa-aefos-sabotage.dll'
        New-Item -ItemType Directory -Force -Path $OurBin | Out-Null
        Set-Content -LiteralPath $planted -Value 'sabotage: sorts before lazarus.exe' -Encoding Ascii
        Write-Warn "  injected: $planted"
    }
    if ($Sabotage -contains 'StaleVersionStamp') {
        $sabEnv = Join-Path $OurPcp 'environmentoptions.xml'
        [xml]$sabDoc = Get-Content -LiteralPath $sabEnv -Raw
        $sabNode = $sabDoc.SelectSingleNode('/CONFIG/EnvironmentOptions/Version')
        $sabNode.SetAttribute('Lazarus', '2.2.6')
        $sabDoc.Save($sabEnv)
        Write-Warn '  injected: Version@Lazarus = "2.2.6" (the literal build-lazarus.ps1:529 hardcodes)'
    }

    $cleared = Clear-AefosIsolatedBin -BinDir $OurBin
    Add-Note -Id 'BIN-STALE-CLEARED' -Text ("removed from <pcp>\bin: {0}" -f `
        $(if (@($cleared).Count) { (@($cleared) -join ', ') } else { 'nothing (no rolled-aside exe)' }))
    Add-Check -Id 'BIN-NO-OLD-EXE' -Ok (-not (Test-Path -LiteralPath (Join-Path $OurBin 'lazarus.old.exe'))) `
        -Detail 'lazarus.old.exe (20.9 MB per rebuild) is not left behind'

    # NOT @(...): the engine hands the array over as ONE pipeline item so an empty
    # result survives; re-wrapping would nest it and report N risks as 1.
    $binRisk = Get-AefosIsolatedBinRisk -BinDir $OurBin
    Add-Check -Id 'BIN-SORT-INVARIANT' -Ok ($binRisk.Count -eq 0) `
        -Detail ("{0} entry(ies) in <pcp>\bin sort before lazarus.exe" -f $binRisk.Count)
    foreach ($r in $binRisk) { Write-Bad ("    {0} ({1}) -- {2}" -f $r.Name, $r.Kind, $r.Reason) }

    $stampNow = Test-AefosIsolatedPcpStamp -TargetPcp $OurPcp -LazarusDir $StageLaz
    Add-Check -Id 'STAMP-AFTER-BUILD' -Ok $stampNow.Ok `
        -Detail ("Version@Lazarus is '{0}', the tree compiles '{1}' into the exe" -f $stampNow.Seeded, $stampNow.Expected)
}

# ===========================================================================
# EXP-2 -- the self-delete
# ===========================================================================
if ($Experiment -in @('Exp2', 'Both')) {
    Write-Head '-- EXP-2: does a wrong Version@Lazarus delete <ourpcp>\bin and <ourpcp>\units? --'
    $OurBin = Join-Path $OurPcp 'bin'
    $OurExe = Join-Path $OurBin 'lazarus.exe'
    if (-not (Test-Path -LiteralPath $OurExe)) {
        throw "EXP-2 needs the isolated exe at '$OurExe'. Run -Experiment Exp1 -KeepStage first."
    }
    $SrcVerInc = Join-Path $StageLaz 'ide\packages\ideconfig\version.inc'
    $LazVersion = ((Get-Content -LiteralPath $SrcVerInc -Raw).Trim() -replace "^'", '' -replace "'$", '')
    $FpcVerDir = Get-ChildItem -LiteralPath (Join-Path $StageLaz 'fpc') -Directory |
        Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } | Sort-Object Name -Descending | Select-Object -First 1
    $FpcVer = $FpcVerDir.Name

    # Ship the three runtime DLLs beside the exe, exactly like the installer would.
    # They are also the payload EXP-2 is about: if DeleteDirectory reaches them, chat
    # (WebView2Loader), the terminal (libvterm) and the shared brain (sqlite3) break
    # with no visible cause.
    foreach ($dll in @($SqliteDll, $VtermDll, $WebViewDll)) {
        if (Test-Path -LiteralPath $dll) { Copy-Item -LiteralPath $dll -Destination $OurBin -Force }
        else { Write-Warn "  runtime DLL not found, EXP-2 will under-report: $dll" }
    }

    # Canaries. DeleteDirectory walks in FindFirst order (NTFS = case-insensitive
    # name order) and EXITS on the first failure, so where a file sorts decides
    # whether it dies. 'aaa-' sorts before lazarus.exe, 'zzz-' after: the pair tells
    # us exactly how far the delete loop got.
    $CanaryEarly = Join-Path $OurBin 'aaa-aefos-canary.dll'
    $CanaryLate  = Join-Path $OurBin 'zzz-aefos-canary.dll'
    $OurUnits    = Join-Path $OurPcp 'units'
    New-Item -ItemType Directory -Force -Path $OurUnits | Out-Null
    $CanaryUnits = Join-Path $OurUnits 'aefos-canary.txt'

    function Reset-Canaries {
        New-Item -ItemType Directory -Force -Path $OurBin, $OurUnits | Out-Null
        Set-Content -LiteralPath $CanaryEarly -Value 'canary sorting BEFORE lazarus.exe' -Encoding Ascii
        Set-Content -LiteralPath $CanaryLate  -Value 'canary sorting AFTER lazarus.exe'  -Encoding Ascii
        Set-Content -LiteralPath $CanaryUnits -Value 'canary in <pcp>\units'             -Encoding Ascii
    }

    function Set-OurEnvVersion {
        param([string]$Version)
        $xml = @"
<?xml version="1.0" encoding="UTF-8"?>
<CONFIG>
  <EnvironmentOptions>
    <Version Value="110" Lazarus="$Version"/>
    <LazarusDirectory Value="$($StageLaz.TrimEnd('\'))"/>
    <CompilerFilename Value="`$(Lazarusdir)\fpc\$FpcVer\bin\i386-win32\fpc.exe"/>
    <FPCSourceDirectory Value="`$(LazarusDir)\fpc\`$(FPCVer)\source"/>
    <MakeFilename Value="`$(Lazarusdir)\fpc\$FpcVer\bin\i386-win32\make.exe"/>
    <TestBuildDirectory Value="$($StageRoot.TrimEnd('\'))\testbuild\"/>
    <FppkgConfigFile Value="$($OurPcp.TrimEnd('\'))\fppkg\fppkg.cfg"/>
    <LastCalledByLazarusFullPath Value="$($OurExe)"/>
    <Debugger>
      <Configs>
        <Config ConfigName="FpDebug" ConfigClass="TFpDebugDebugger" Active="True" UID="{B843F352-7E49-4510-A431-3A26F3BC7E58}"/>
      </Configs>
    </Debugger>
    <Language ID="en"/>
  </EnvironmentOptions>
</CONFIG>
"@
        [System.IO.File]::WriteAllText((Join-Path $OurPcp 'environmentoptions.xml'), $xml, (New-Object System.Text.UTF8Encoding($false)))
    }

    # Launch the isolated IDE, answer whatever modal blocks the startup, then report
    # what survived. --scp points at the USER's config so the seed-once copy path
    # (lazconf.pp CopySecondaryConfigFile) is exercised too; that directory is
    # re-fingerprinted afterwards to prove the IDE never wrote to it.
    function Invoke-IsolatedIde {
        param([string]$Label, [string[]]$ButtonCaptions, [int]$WaitSeconds = 45)

        $dbgLog = Join-Path $StageMeta ("ide-" + $Label + ".log")
        if (Test-Path -LiteralPath $dbgLog) { Remove-Item -LiteralPath $dbgLog -Force }
        # No @() around the call: Get-FileNames already returns the array as ONE
        # pipeline item (leading comma), and re-wrapping would nest it.
        $before = Get-FileNames -Root $OurBin
        $beforeUnits = Get-FileNames -Root $OurUnits

        $proc = Start-Process -FilePath $OurExe -PassThru -ErrorAction Stop -ArgumentList @(
            "--pcp=$OurPcp", "--scp=$UserPcp", "--debug-log=$dbgLog", '--no-splash-screen'
        )
        $clicked = @()
        $seenWindows = @()
        try {
            $deadline = (Get-Date).AddSeconds($WaitSeconds)
            while ((Get-Date) -lt $deadline) {
                Start-Sleep -Milliseconds 700
                if ($proc.HasExited) { break }
                foreach ($h in [AefosProbe.Win]::TopWindows([uint32]$proc.Id)) {
                    $cap = [AefosProbe.Win]::Caption($h)
                    if ([string]::IsNullOrWhiteSpace($cap)) { continue }
                    if ($seenWindows -notcontains $cap) { $seenWindows += $cap }
                    foreach ($btn in $ButtonCaptions) {
                        if ([AefosProbe.Win]::ClickButton($h, $btn)) {
                            $clicked += ("'" + $cap + "' -> [" + $btn + "]")
                            Start-Sleep -Milliseconds 1500
                            break
                        }
                    }
                }
            }
            Start-Sleep -Seconds 3
        } finally {
            try { if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } } catch { }
            Start-Sleep -Milliseconds 800
        }

        $after = Get-FileNames -Root $OurBin
        $afterUnits = Get-FileNames -Root $OurUnits
        $lost = @($before | Where-Object { $after -notcontains $_ })
        $lostUnits = @($beforeUnits | Where-Object { $afterUnits -notcontains $_ })
        $logText = ''
        if (Test-Path -LiteralPath $dbgLog) { $logText = Get-Content -LiteralPath $dbgLog -Raw }

        return [pscustomobject]@{
            Label      = $Label
            Windows    = $seenWindows
            Clicked    = $clicked
            BinBefore  = $before.Count
            BinAfter   = $after.Count
            BinLost    = $lost
            UnitsLost  = $lostUnits
            UnitsAfter = $afterUnits.Count
            BinDirGone = -not (Test-Path -LiteralPath $OurBin)
            UnitsGone  = -not (Test-Path -LiteralPath $OurUnits)
            Log        = $logText
        }
    }

    function Show-IdeRun {
        param($Run)
        Write-Host ("  windows seen : {0}" -f $(if ($Run.Windows.Count) { ($Run.Windows -join ' | ') } else { '(none)' }))
        Write-Host ("  buttons hit  : {0}" -f $(if ($Run.Clicked.Count) { ($Run.Clicked -join ' ; ') } else { '(none)' }))
        Write-Host ("  <pcp>\bin    : {0} file(s) before -> {1} after" -f $Run.BinBefore, $Run.BinAfter)
        if ($Run.BinLost.Count) { Write-Bad ("  DELETED from <pcp>\bin  : " + ($Run.BinLost -join ', ')) }
        if ($Run.UnitsLost.Count) { Write-Bad ("  DELETED from <pcp>\units: " + ($Run.UnitsLost -join ', ')) }
        if ($Run.BinDirGone) { Write-Bad '  <pcp>\bin DIRECTORY ITSELF IS GONE' }
        if ($Run.UnitsGone) { Write-Bad '  <pcp>\units DIRECTORY ITSELF IS GONE' }
        if ($Run.Log -match 'unable to delete directory') {
            Write-Warn '  the IDE logged "unable to delete directory" -- the delete DID run and was blocked'
        }
    }

    $userBefore2 = New-TreeFingerprint -Root $UserPcp -Scope 'Pcp'

    # --- A. WRONG version stamp (the bomb: build-lazarus.ps1 seeds "2.2.6") ---
    Write-Head '-- EXP-2 / A: WRONG Version@Lazarus ("2.2.6" against a real 4.x exe) --'
    Reset-Canaries
    Set-OurEnvVersion -Version '2.2.6'
    $runA = Invoke-IsolatedIde -Label 'wrongversion' -ButtonCaptions @('Upgrade', 'Downgrade', 'OK')
    Show-IdeRun -Run $runA
    $deleteRan = ($runA.BinLost.Count -gt 0) -or ($runA.UnitsLost.Count -gt 0) -or ($runA.Log -match 'unable to delete directory')
    Add-Note -Id 'EXP2-DELETE-RAN' -Text ("with a wrong stamp the delete {0}" -f $(if ($deleteRan) { 'RAN' } else { 'did NOT run (or could not be reached)' }))
    Add-Note -Id 'EXP2-BIN-LOST' -Text ("{0} file(s) lost from <pcp>\bin: {1}" -f $runA.BinLost.Count, $(if ($runA.BinLost.Count) { ($runA.BinLost -join ', ') } else { 'none' }))
    Add-Note -Id 'EXP2-UNITS-LOST' -Text ("{0} file(s) lost from <pcp>\units: {1}" -f $runA.UnitsLost.Count, $(if ($runA.UnitsLost.Count) { ($runA.UnitsLost -join ', ') } else { 'none' }))
    Add-Note -Id 'EXP2-DIRS-GONE' -Text ("<pcp>\bin gone = {0}; <pcp>\units gone = {1}" -f $runA.BinDirGone, $runA.UnitsGone)
    Add-Check -Id 'EXP2-EXE-SURVIVED' -Ok (Test-Path -LiteralPath $OurExe) -Detail 'our lazarus.exe still exists after the wrong-stamp start'

    # --- B. CORRECT version stamp (the control) ---
    Write-Head ("-- EXP-2 / B: CORRECT Version@Lazarus (`"{0}`") -- the control --" -f $LazVersion)
    Reset-Canaries
    if ($UseSeeder) {
        # Prove the ENGINE, not a literal: re-seeding loads the file run A just
        # poisoned with "2.2.6" and restores the stamp DERIVED from the tree.
        $seedB = New-AefosIsolatedPcpSeed -LazarusDir $StageLaz -TargetPcp $OurPcp -UserPcp $UserPcp `
            -NoPkgOutDirRedirect:(-not $ForcePkgOutDir)
        $stampB = Test-AefosIsolatedPcpStamp -TargetPcp $OurPcp -LazarusDir $StageLaz
        Add-Check -Id 'EXP2-RESEED-STAMP' -Ok $stampB.Ok `
            -Detail ("re-seeding repaired Version@Lazarus to '{0}' (tree: '{1}')" -f $stampB.Seeded, $stampB.Expected)
        Write-Host ("  re-seeded {0} file(s) through the F1 engine" -f @($seedB.FilesWritten).Count)
    }
    else {
        Set-OurEnvVersion -Version $LazVersion
    }
    $runB = Invoke-IsolatedIde -Label 'rightversion' -ButtonCaptions @('Upgrade', 'Downgrade')
    Show-IdeRun -Run $runB
    Add-Check -Id 'EXP2-CONTROL-CLEAN' -Ok (($runB.BinLost.Count -eq 0) -and ($runB.UnitsLost.Count -eq 0)) `
        -Detail 'with the right stamp nothing is deleted from <pcp>\bin or <pcp>\units'

    $userAfter2 = Compare-Fingerprint -Before $userBefore2 -After (New-TreeFingerprint -Root $UserPcp -Scope 'Pcp')
    Add-Check -Id 'USERPCP-UNTOUCHED-RUN' -Ok ($userAfter2.Count -eq 0) `
        -Detail ("{0} change(s) in the user's config dir after two IDE launches with --scp" -f $userAfter2.Count)
    foreach ($d in $userAfter2) { Write-Bad ("    {0} {1} [{2}]" -f $d.change, $d.rel, $d.detail) }
}

# ===========================================================================
# EXP-3 -- the user's THIRD-PARTY packages (slice F2)
#
# THE QUESTION: F0 measured ZERO files written into the user's tree, but only with
# the two DOCKING packages installed. Does the BuildMatrix OutDir entry still hold
# the output on OUR side when the install list carries HIS OWN component packages
# -- packages with their own <UnitOutputDirectory>, one of them living INSIDE his
# Lazarus folder (which is where Online Package Manager puts them) and one in a
# folder of his own?
#
# HOW THE NUMBER IS KEPT HONEST: a package that has never been compiled writes its
# first output wherever it is told to, and a fresh plant would blame US for the
# cost of HIS first compile (plus the package's generated main unit, which Lazarus
# creates in the package directory). So EXP-3 measures in two phases:
#     phase A  plant, then compile each package with HIS pcp  -> "he already had
#              them installed", the same reasoning as -BaselineUserBuild
#     phase B  run the F2 import engine and re-measure        -> OUR cost
# Phase A's delta is reported too, because it is the honest size of "the user
# installs a component" and it makes phase B's number meaningful.
# ===========================================================================
if ($Experiment -eq 'Exp3') {
    Write-Head '-- EXP-3: the user THIRD-PARTY component packages (slice F2) --'

    $StageLazBuild = Join-Path $StageLaz 'lazbuild.exe'
    if (-not (Test-Path -LiteralPath $StageLazBuild)) {
        throw "EXP-3 needs a staged tree at '$StageLaz'. Run -Experiment Exp1 -KeepStage first, then pass -StageRoot."
    }
    $OurBin = Join-Path $OurPcp 'bin'
    $ThirdPartyRoot = Join-Path $StageRoot 'thirdparty'      # his components, OUTSIDE the Lazarus tree
    $UserBuildPcp = Join-Path $StageRoot 'userbuildpcp'
    New-Item -ItemType Directory -Force -Path $UserBuildPcp, $StageMeta | Out-Null

    # -- a realistic, really compilable design-time package ----------------
    # <UnitOutputDirectory> is the conventional lib\<cpu>-<os>: that is the exact
    # directory the output lands in when the build matrix does NOT hold, so it is
    # also what the measurement is looking for.
    function New-ProbeComponentPackage {
        param([string]$Dir, [string]$Name, [switch]$Broken)

        # WIPED first: a re-run must start from a package that has never been
        # compiled here. Leaving the previous run's lib\ and generated main unit
        # behind would make the "first compile writes on his side" measurement come
        # back clean for the wrong reason.
        if (Test-Path -LiteralPath $Dir) { Remove-Item -LiteralPath $Dir -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $Dir | Out-Null
        $ident = ($Name -replace '[^A-Za-z0-9]', '')
        $unit  = 'AefosProbePkg' + $ident
        $body = @'
unit __UNIT__;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  TAefosProbe__IDENT__ = class(TComponent)
  private
    FTag: string;
  published
    property ProbeTag: string read FTag write FTag;
  end;

procedure Register;

implementation

__POISON__

procedure Register;
begin
  RegisterComponents('AefosProbe', [TAefosProbe__IDENT__]);
end;

end.
'@
        $poison = if ($Broken) { 'this line is not Pascal and must not compile;' } else { '' }
        $body = $body.Replace('__UNIT__', $unit).Replace('__IDENT__', $ident).Replace('__POISON__', $poison)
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
    <Description Value="Aefos probe fixture standing in for a real third-party component package"/>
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

    # -- 1. plant his components -------------------------------------------
    # rxtools INSIDE his Lazarus tree (Online Package Manager's own layout), the
    # other two in a folder of his own. Both placements have to be measured: the
    # first decides "we do not modify your IDE", the second decides whether we
    # scribble in his source folders.
    Write-Head '-- EXP-3 step 1: plant realistic third-party packages --'
    $Planted = @()
    $Planted += [pscustomobject]@{
        Name = 'rxtools'
        Lpk  = (New-ProbeComponentPackage -Dir (Join-Path $StageLaz 'components\rxtools') -Name 'rxtools')
        Where = 'inside the Lazarus tree'
    }
    $Planted += [pscustomobject]@{
        Name = 'MetaDarkStyle'
        Lpk  = (New-ProbeComponentPackage -Dir (Join-Path $ThirdPartyRoot 'MetaDarkStyle') -Name 'MetaDarkStyle')
        Where = 'his own folder'
    }
    $Planted += [pscustomobject]@{
        Name = 'virtualtreeview_package'
        Lpk  = (New-ProbeComponentPackage -Dir (Join-Path $ThirdPartyRoot 'virtualtreeview') -Name 'virtualtreeview_package')
        Where = 'his own folder'
    }
    $BrokenLpk = ''
    if ($PoisonInstallList) {
        # A package that RESOLVES (real .lpk, real link) and then does not compile.
        # Filtering cannot catch this one; only the fallback can.
        $BrokenLpk = New-ProbeComponentPackage -Dir (Join-Path $ThirdPartyRoot 'brokencomponents') -Name 'brokencomponents' -Broken
    }
    foreach ($p in $Planted) { Write-Host ("  planted {0,-26} {1}  ({2})" -f $p.Name, $p.Lpk, $p.Where) }
    if ($BrokenLpk) { Write-Warn "  planted brokencomponents (deliberately does NOT compile): $BrokenLpk" }

    # -- 2. write them into HIS config (the probe's fixture, not our engine) --
    # This is the probe playing "the user", exactly like the Exp1 planting step. It
    # happens BEFORE every snapshot, so nothing here is charged to the engine; from
    # here on his config must not move by one byte.
    $hisList = @($Planted | ForEach-Object { $_.Name })
    if ($PoisonInstallList) {
        # ConnectComponents = the partner's actual killer: a name in the install list
        # with no link and no .lpk anywhere. The FILTER must drop this one.
        $hisList = @('ConnectComponents') + $hisList + @('brokencomponents')
    }
    $lb = New-Object System.Text.StringBuilder
    [void]$lb.AppendLine('<?xml version="1.0" encoding="UTF-8"?>')
    [void]$lb.AppendLine('<CONFIG>')
    $linkList = @($Planted | Where-Object { $_.Name -ne 'rxtools' })
    if ($BrokenLpk) { $linkList = @($linkList) + @([pscustomobject]@{ Name = 'brokencomponents'; Lpk = $BrokenLpk }) }
    [void]$lb.AppendLine(('  <UserPkgLinks Count="{0}">' -f @($linkList).Count))
    $ix = 0
    foreach ($l in @($linkList)) {
        $ix++
        [void]$lb.AppendLine(("    <Item{0}>" -f $ix))
        [void]$lb.AppendLine(("      <Name Value=""{0}""/>" -f $l.Name))
        [void]$lb.AppendLine( "      <Version Major=""1""/>")
        [void]$lb.AppendLine(("      <Filename Value=""{0}""/>" -f $l.Lpk))
        [void]$lb.AppendLine(("    </Item{0}>" -f $ix))
    }
    [void]$lb.AppendLine('  </UserPkgLinks>')
    [void]$lb.AppendLine('</CONFIG>')
    [System.IO.File]::WriteAllText((Join-Path $UserPcp 'packagefiles.xml'), $lb.ToString(), (New-Object System.Text.UTF8Encoding($false)))

    $mb = New-Object System.Text.StringBuilder
    [void]$mb.AppendLine('<?xml version="1.0" encoding="UTF-8"?>')
    [void]$mb.AppendLine('<CONFIG>')
    [void]$mb.AppendLine('  <MiscellaneousOptions>')
    [void]$mb.AppendLine('    <Version Value="3"/>')
    [void]$mb.AppendLine('    <BuildLazarusOptions>')
    [void]$mb.AppendLine(('      <StaticAutoInstallPackages Count="{0}">' -f @($hisList).Count))
    $ix = 0
    foreach ($n in @($hisList)) {
        $ix++
        [void]$mb.AppendLine(('        <Item{0} Value="{1}"/>' -f $ix, $n))
    }
    [void]$mb.AppendLine('      </StaticAutoInstallPackages>')
    [void]$mb.AppendLine('    </BuildLazarusOptions>')
    [void]$mb.AppendLine('  </MiscellaneousOptions>')
    [void]$mb.AppendLine('</CONFIG>')
    [System.IO.File]::WriteAllText((Join-Path $UserPcp 'miscellaneousoptions.xml'), $mb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
    Write-Ok ("his install list now has {0} package(s): {1}" -f @($hisList).Count, ($hisList -join ', '))

    # -- 3. phase A: HE compiles them once (the baseline) -------------------
    Write-Head '-- EXP-3 step 2: phase A - the user compiles his own packages (baseline) --'
    $lazA0 = New-TreeFingerprint -Root $StageLaz -Scope 'Laz'
    $tpA0  = New-TreeFingerprint -Root $ThirdPartyRoot -Scope 'Laz'
    $ubEnv = @"
<?xml version="1.0" encoding="UTF-8"?>
<CONFIG>
  <EnvironmentOptions>
    <Version Value="110" Lazarus="$((Get-AefosLazarusTreeInfo -LazarusDir $StageLaz).Version)"/>
    <LazarusDirectory Value="$($StageLaz.TrimEnd('\'))"/>
    <TestBuildDirectory Value="$($StageRoot.TrimEnd('\'))\testbuild\"/>
    <Language ID="en"/>
  </EnvironmentOptions>
</CONFIG>
"@
    [System.IO.File]::WriteAllText((Join-Path $UserBuildPcp 'environmentoptions.xml'), $ubEnv, (New-Object System.Text.UTF8Encoding($false)))
    foreach ($p in $Planted) {
        & $StageLazBuild "--pcp=$UserBuildPcp" "--lazarusdir=$StageLaz" --add-package-link "$($p.Lpk)" *>&1 | Out-Null
    }
    $userPkgLog = Join-Path $StageMeta 'exp3-user-compiles.log'
    foreach ($p in $Planted) {
        & $StageLazBuild "--pcp=$UserBuildPcp" "--lazarusdir=$StageLaz" "$($p.Lpk)" *>&1 |
            Tee-Object -FilePath $userPkgLog -Append | Out-Null
        Add-Check -Id ('EXP3-USERBUILD-' + $p.Name) -Ok ($LASTEXITCODE -eq 0) `
            -Detail ("his own 'lazbuild {0}.lpk' exits {1}" -f $p.Name, $LASTEXITCODE)
    }
    $lazA1 = New-TreeFingerprint -Root $StageLaz -Scope 'Laz'
    $tpA1  = New-TreeFingerprint -Root $ThirdPartyRoot -Scope 'Laz'
    $phaseATree  = Compare-Fingerprint -Before $lazA0 -After $lazA1
    $phaseAThird = Compare-Fingerprint -Before $tpA0  -After $tpA1
    Add-Note -Id 'EXP3-PHASEA-TREE' -Text ("HIS OWN compile of the in-tree package wrote {0} file(s) into his Lazarus tree" -f @($phaseATree).Count)
    Add-Note -Id 'EXP3-PHASEA-THIRD' -Text ("HIS OWN compile wrote {0} file(s) into his own component folder" -f @($phaseAThird).Count)

    # -- 4. phase B: OUR build, through the F2 engine -----------------------
    Write-Head '-- EXP-3 step 3: phase B - the F2 import engine builds OUR IDE --'
    $lazB0  = New-TreeFingerprint -Root $StageLaz -Scope 'Laz'
    $tpB0   = New-TreeFingerprint -Root $ThirdPartyRoot -Scope 'Laz'
    $userB0 = New-TreeFingerprint -Root $UserPcp -Scope 'Pcp'
    $exeShaB0 = Get-Sha256 -Path (Join-Path $StageLaz 'lazarus.exe')

    $DockPkgs = @(
        (Join-Path $StageLaz 'components\anchordocking\design\anchordockingdsgn.lpk'),
        (Join-Path $StageLaz 'components\dockedformeditor\dockedformeditor.lpk')
    )
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    # NOT $build: the dot-sourced import engine's param() block puts a
    # [switch]-CONSTRAINED $RunBuild/$Build-family variable in this scope, and a
    # constrained variable rejects an object. Distinct name, no collision.
    # -MaxCulpritRetries 0 turns the escalation off, which is how the plain
    # all-or-nothing fallback path is still exercised on demand.
    $importRun = Invoke-AefosIsolatedIdeBuild -LazarusDir $StageLaz -TargetPcp $OurPcp -UserPcp $UserPcp `
        -AefosLpk $Lpk -ExtraPackageLpk $DockPkgs -IdeOpts $IdeOpts -NoPkgOutDirRedirect:(-not $ForcePkgOutDir) `
        -MaxCulpritRetries $(if ($NoCulpritRetry) { 0 } else { 2 })
    $sw.Stop()
    Write-Host ("  outcome={0} exit={1} in {2:N0}s" -f $importRun.Outcome, $importRun.ExitCode, $sw.Elapsed.TotalSeconds)
    foreach ($a in $importRun.Attempts) { Write-Host ("  attempt: {0}" -f $a) }

    $lazB1  = New-TreeFingerprint -Root $StageLaz -Scope 'Laz'
    $tpB1   = New-TreeFingerprint -Root $ThirdPartyRoot -Scope 'Laz'
    $userB1 = New-TreeFingerprint -Root $UserPcp -Scope 'Pcp'

    $treeDiff = Compare-Fingerprint -Before $lazB0 -After $lazB1
    $sumTree = Show-DiffClassified -Diffs $treeDiff -Title 'USER TREE after the import build (EXP-3)' `
        -TsvPath (Join-Path $StageMeta 'exp3-tree-diff.tsv')
    $thirdDiff = Compare-Fingerprint -Before $tpB0 -After $tpB1
    $sumThird = Show-DiffClassified -Diffs $thirdDiff -Title 'HIS COMPONENT FOLDER after the import build (EXP-3)' `
        -TsvPath (Join-Path $StageMeta 'exp3-thirdparty-diff.tsv')

    # THE MEASUREMENT the design is waiting for.
    Add-Note -Id 'EXP3-TREE-WRITES' -Text ("{0} file(s) / {1:N2} MB written into his Lazarus tree with HIS packages in the install list" -f $sumTree.Total, $sumTree.Bytes)
    Add-Note -Id 'EXP3-THIRDPARTY-WRITES' -Text ("{0} file(s) / {1:N2} MB written into his own component folder" -f $sumThird.Total, $sumThird.Bytes)

    # A write on his side is only acceptable if the engine SAW IT COMING. The plan
    # predicts exactly one class of file -- the generated package main unit of a
    # package that has never been compiled (Get-AefosPackageMainUnit) -- and the
    # report declares it. Anything else is an unknown, and an unknown here is the
    # whole risk of slice F2, so it fails.
    $predicted = @($importRun.Plan.FirstCompile | ForEach-Object { [System.IO.Path]::GetFileName($_.MainUnit) })
    Add-Note -Id 'EXP3-PREDICTED' -Text ("the plan predicted {0} file(s) on his side: {1}" -f `
        $predicted.Count, $(if ($predicted.Count) { ($predicted -join ', ') } else { 'none' }))
    $unpredicted = @(@($treeDiff) + @($thirdDiff) | Where-Object { $predicted -notcontains [System.IO.Path]::GetFileName($_.rel) })
    Add-Check -Id 'EXP3-WRITES-DECLARED' -Ok ($unpredicted.Count -eq 0) `
        -Detail ("{0} of {1} file(s) written on his side were NOT predicted by the plan{2}" -f `
            $unpredicted.Count, (@($treeDiff).Count + @($thirdDiff).Count), `
            $(if ($unpredicted.Count) { ': ' + (@($unpredicted | ForEach-Object { $_.rel }) -join ', ') } else { '' }))
    Add-Check -Id 'EXP3-TREE-ZERO' -Ok ($sumTree.Total -eq 0) `
        -Detail ("{0} file(s) written into his LAZARUS TREE (the 'we do not modify your IDE' claim)" -f $sumTree.Total)
    $userDiff3 = Compare-Fingerprint -Before $userB0 -After $userB1
    Add-Check -Id 'EXP3-USERPCP-UNTOUCHED' -Ok ($userDiff3.Count -eq 0) `
        -Detail ("{0} change(s) in his config dir (the engine only READS it)" -f $userDiff3.Count)
    foreach ($d in $userDiff3) { Write-Bad ("    {0} {1} [{2}]" -f $d.change, $d.rel, $d.detail) }
    Add-Check -Id 'EXP3-USEREXE-UNTOUCHED' -Ok ((Get-Sha256 -Path (Join-Path $StageLaz 'lazarus.exe')) -eq $exeShaB0) `
        -Detail "his lazarus.exe SHA-256 is unchanged"

    # -- 5. did his components actually get INTO our IDE? -------------------
    $staticInc = Join-Path $OurPcp 'staticpackages.inc'
    $staticTxt = ''
    if (Test-Path -LiteralPath $staticInc) { $staticTxt = Get-Content -LiteralPath $staticInc -Raw }
    $imported = @($importRun.Plan.Imported | ForEach-Object { $_.Name })
    $missing = @($imported | Where-Object { $staticTxt -notmatch [Regex]::Escape($_) })
    Add-Note -Id 'EXP3-STATICPKG' -Text ("staticpackages.inc: {0}" -f (($staticTxt -split "`r?`n" | Where-Object { $_ -match '\S' }) -join ' '))

    if ($PoisonInstallList) {
        $skipNames = @($importRun.Plan.Skipped | ForEach-Object { $_.Name })
        Add-Check -Id 'EXP3-FILTER-DROPS-DEAD' -Ok ($skipNames -contains 'ConnectComponents') `
            -Detail ("the unresolvable name is filtered out before the build: {0}" -f ($skipNames -join ', '))
        if ($NoCulpritRetry) {
            Add-Check -Id 'EXP3-FALLBACK-RAN' -Ok ($importRun.Outcome -eq 'Fallback') `
                -Detail ("with the escalation off, one bad package drops the whole import (outcome={0})" -f $importRun.Outcome)
            Add-Check -Id 'EXP3-FALLBACK-MINIMAL' -Ok (($staticTxt -notmatch 'rxtools') -and ($staticTxt -match 'Aefos.Lazarus.IDE')) `
                -Detail 'the IDE really was rebuilt with the minimum set'
        }
        else {
            # The escalation: ONE broken package must not cost him every component he
            # has. The build is retried without the package lazbuild blamed.
            Add-Check -Id 'EXP3-PARTIAL-RAN' -Ok ($importRun.Outcome -eq 'Partial') `
                -Detail ("outcome={0}: the offending package is dropped, the rest are kept" -f $importRun.Outcome)
            Add-Check -Id 'EXP3-PARTIAL-KEPT' -Ok ((@($imported).Count -eq 3) -and ($imported -notcontains 'brokencomponents')) `
                -Detail ("{0} package(s) survived: {1}" -f @($imported).Count, ($imported -join ', '))
            Add-Check -Id 'EXP3-PARTIAL-IN-IDE' -Ok (($staticTxt -match 'rxtools') -and ($staticTxt -notmatch 'brokencomponents')) `
                -Detail 'the IDE links his good packages and not the broken one'
        }
        Add-Check -Id 'EXP3-FALLBACK-IDE' -Ok ($importRun.IdeProduced) `
            -Detail 'the user still gets an IDE, whichever path was taken'
        $rep = ''
        if ($importRun.ReportPath -and (Test-Path -LiteralPath $importRun.ReportPath)) { $rep = Get-Content -LiteralPath $importRun.ReportPath -Raw }
        $headline = $(if ($NoCulpritRetry) { '*RESULT: FALLBACK*' } else { '*could not be.*' })
        Add-Check -Id 'EXP3-REPORT-NAMES' -Ok (($rep -like $headline) -and ($rep -like '*brokencomponents*') -and ($rep -like '*ConnectComponents*')) `
            -Detail ("import-report.txt carries the right headline and names the culprit AND the filtered package")
        # A compile failure has no 'Unable to open the package' line: the culprit has
        # to come out of the compile-failure pass. Without it the report blamed nobody.
        Add-Check -Id 'EXP3-CULPRIT-NAMED' -Ok (($importRun.Culprit -eq 'brokencomponents') -and ($rep -like '*the build stopped on : brokencomponents*')) `
            -Detail ("the package that failed to COMPILE is named: '{0}'" -f $importRun.Culprit)
    }
    else {
        Add-Check -Id 'EXP3-ALL-IMPORTED' -Ok (@($imported).Count -eq @($Planted).Count) `
            -Detail ("{0} of {1} planted package(s) imported: {2}" -f @($imported).Count, @($Planted).Count, ($imported -join ', '))
        Add-Check -Id 'EXP3-BUILD-OK' -Ok (($importRun.Outcome -eq 'Imported') -and $importRun.IdeProduced) `
            -Detail ("outcome={0}, exit={1}, exe produced={2}" -f $importRun.Outcome, $importRun.ExitCode, $importRun.IdeProduced)
        Add-Check -Id 'EXP3-LINKED-IN-IDE' -Ok ($missing.Count -eq 0) `
            -Detail ("his packages are named in staticpackages.inc (missing: {0})" -f $(if ($missing.Count) { ($missing -join ', ') } else { 'none' }))
    }

    # Where did the third-party output actually GO? The answer is the mechanism
    # behind the number above, and it must be said out loud, not inferred.
    $pkgLib = Join-Path $OurPcp 'pkglib'
    foreach ($p in $Planted) {
        $dst = Join-Path $pkgLib $p.Name
        $ours = (Test-Path -LiteralPath $dst)
        $his = @(Get-ChildItem -LiteralPath (Split-Path -Parent $p.Lpk) -Recurse -Filter '*.ppu' -ErrorAction SilentlyContinue).Count
        Add-Note -Id ('EXP3-OUT-' + $p.Name) -Text ("output in <ourpcp>\pkglib = {0}; .ppu left in his package dir = {1}" -f $ours, $his)
    }
    $pkgLibStats = Get-DirStats -Root $pkgLib
    Add-Note -Id 'EXP3-PKGLIB' -Text ("<ourpcp>\pkglib holds {0:N0} file(s) / {1:N0} MB" -f $pkgLibStats.Files, $pkgLibStats.Mb)
    $ourStats = Get-DirStats -Root $OurPcp
    Add-Note -Id 'EXP3-OUR-TOTAL' -Text ("<ourpcp> total {0:N0} file(s) / {1:N0} MB" -f $ourStats.Files, $ourStats.Mb)
    Add-Note -Id 'EXP3-REPORT-PATH' -Text ("{0}" -f $importRun.ReportPath)

    $binRisk3 = Get-AefosIsolatedBinRisk -BinDir $OurBin
    Add-Check -Id 'EXP3-BIN-INVARIANT' -Ok ($binRisk3.Count -eq 0) `
        -Detail ("{0} entry(ies) in <pcp>\bin sort before lazarus.exe" -f $binRisk3.Count)

    # "Delivers a USABLE IDE" is not "a file exists". Same runnable gate the
    # installer runs at aefos-laz-install.ps1:832-890, and for the same reason: a
    # link that "succeeds" is no proof the exe starts (the 236 MB PE that linked
    # fine and that Windows refused to load, 2026-07-18). Start it against a
    # throwaway pcp, confirm it is alive a moment, kill it.
    foreach ($dll in @($SqliteDll, $VtermDll, $WebViewDll)) {
        if (Test-Path -LiteralPath $dll) { Copy-Item -LiteralPath $dll -Destination $OurBin -Force }
    }
    $RunPcp3 = Join-Path $StageRoot ('rungate-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
    New-Item -ItemType Directory -Force -Path $RunPcp3 | Out-Null
    $alive = $false
    try {
        $rp = Start-Process -FilePath (Join-Path $OurBin 'lazarus.exe') -ArgumentList @("--pcp=$RunPcp3", '--no-splash-screen') `
            -PassThru -WindowStyle Hidden -ErrorAction Stop
        Start-Sleep -Seconds 5
        $alive = -not $rp.HasExited
        if ($alive) { Stop-Process -Id $rp.Id -Force -ErrorAction SilentlyContinue }
    } catch {
        $alive = $false
    }
    Add-Check -Id 'EXP3-IDE-RUNNABLE' -Ok $alive `
        -Detail 'the IDE this run produced actually starts (the fallback must deliver a USABLE IDE, not a file)'
}

# ===========================================================================
# REAL MACHINE GUARD + VERDICT
# ===========================================================================
Write-Head '-- Guard: this run must not have touched the real IDE of this machine --'
$touched = @()
foreach ($f in $GuardFiles) {
    if (-not (Test-Path -LiteralPath $f)) { $touched += ('deleted ' + $f); continue }
    if ((Get-Sha256 -Path $f) -ne $GuardBefore[$f]) { $touched += ('modified ' + $f) }
}
Add-Check -Id 'REALIDE-UNTOUCHED' -Ok ($touched.Count -eq 0) `
    -Detail $(if ($touched.Count) { ($touched -join '; ') } else { ("{0} real-IDE file(s) verified unchanged" -f $GuardFiles.Count) })

Write-Host ''
Write-Host '=================================================================='
Write-Host 'MEASUREMENTS'
foreach ($n in $Script:Notes) { Write-Host ("  {0,-24} {1}" -f $n.Id, $n.Text) }
Write-Host '=================================================================='
$failed = @($Script:Checks | Where-Object { -not $_.Ok })
Write-Host ("checks: {0} passed, {1} failed" -f @($Script:Checks | Where-Object { $_.Ok }).Count, $failed.Count)
if ($KeepStage) { Write-Host "stage kept: $StageRoot" }
else { Remove-Item -LiteralPath $StageRoot -Recurse -Force -ErrorAction SilentlyContinue }
if ($failed.Count -gt 0) {
    foreach ($f in $failed) { Write-Bad ("  FAILED: {0} - {1}" -f $f.Id, $f.Detail) }
    exit 1
}
Write-Ok 'PROBE COMPLETE.'
exit 0
