<#
.SYNOPSIS
    MIGRATION GATE: stage a disposable Lazarus, install the OLD IN-PLACE edition
    into it for real, then prove scripts\aefos-laz-migrate.ps1 hands that IDE
    back - including the cases where it CANNOT, where it must fail loudly
    instead of handing back a mutilated IDE.

.DESCRIPTION
    WHY THIS FILE EXISTS
    --------------------
    Milestone 2 stops installing into the user's IDE. That is worthless to the
    people who already have the in-place model on disk - the maintainer and a
    partner, today. Migrating them is the risky part: the same operations that
    damaged a real user's Lazarus (rebuilding his IDE, rewriting his package
    lists, deleting DLLs that were his) are the operations a migration performs.
    So the migration gets a gate of its own, and the gate's job is not to show
    the happy path working: it is to pin down what happens when the machine is
    NOT the happy path.

    WHAT IT DOES
    ------------
      1. STATIC checks: all three engines parse, and the migration engine
         contains no path to `--build-ide` / `-Method Rebuild` (rule 2, checked
         by AST + text, so it cannot regress silently).
      2. STAGE a disposable Lazarus (never C:\lazarus, never the real pcp), with
         any previous Aefos residue stripped, and PLANT realistic user state:
         third-party package links, a third-party package on the IDE install
         list, user preferences, and a PREEXISTING sqlite3.dll of the user's
         sitting exactly where our install wants to drop one of ours.
      3. Run the SHIPPED aefos-laz-install.ps1 for real. This is the only way to
         reach the state we must migrate from; a hand-built fixture would be a
         test of the fixture.
      4. SNAPSHOT that installed state so every scenario can start from it.
      5. Replay the scenarios below, each one perturbing the installed state,
         running the migration engine, and judging the disk.

    THE SCENARIOS (the hard cases are the point)
    --------------------------------------------
      Happy          full in-place install present, backup intact.
      NoBackup       the stock exe backup is GONE (the partner's case: a
                     third-party cleaner ate it). MUST fail loud, must NOT
                     rebuild, must leave a WORKING IDE.
      Legacy         an install older than aefos-laz-install-state.json: no
                     record of what was the user's. What can and cannot come
                     back, and whether we say so.
      OrphanBak      the state file is gone but the user's displaced DLL is
                     still parked under our .bak name.
      ResumeStaged   interrupted after the safeguard, before the undo.
      ResumeConsumed interrupted after the exe was restored and the backup
                     consumed - the window where the shipped engine alone would
                     report "could not restore" on a machine that IS restored.
      ResumeNoJournal same disk state, journal lost too.
      Refuse         a resumed machine whose exe is neither the one we started
                     from nor the stock one, with no copy left: must STOP.
      UserSwapped    the user replaced one of our DLLs after the install.
      VersionMismatch the stock backup is an OLDER Lazarus than the tree it sits
                     in (the maintainer's own machine, 2026-07-27: a 2.2.6
                     binary from 2023 backed up inside a 4.8 tree). The restore
                     is still byte-exact - and the migration must SAY that his
                     next Lazarus start will offer to downgrade his config.
      CleanMachine   no in-place install at all: the migration must be a pure
                     no-op (this is what runs on every new customer's machine).
      Sabotage       the verifier itself is fault-injected, to prove it fails.

    SCOPE, HONESTLY
    ---------------
      * Fingerprints cover the Lazarus dir ROOT (where lazarus.exe and every DLL
        we drop live) and the WHOLE pcp. Files deeper in the Lazarus tree are
        `--build-ide` output: regenerable, not state, and already covered
        wholesale by run-roundtrip-gate.ps1's allowlist. This gate does not
        re-litigate them.
      * Inno Setup is not exercised (F5 does not wire the installer yet).
      * The report's WORDING is checked for the load-bearing sentences only.
      * %APPDATA%\Aefos (the brain shared with the RAD Studio edition) is
        guarded byte-for-byte but never sabotaged - there is no honest way to
        fault-inject a check whose subject is the real user's data.

.PARAMETER LazarusSource
    Disposable Lazarus tree to clone. Read-only. Default D:\lazarus.

.PARAMETER Scenario
    Run only these scenarios (default: all).

.PARAMETER StageRoot
    Where the disposable copy lives. Default %TEMP%\aefos-laz-migrate-<rand>.

.PARAMETER ReuseStage
    Reuse the stage of a previous run (skips the copy and the real install).
    Requires that run to have used -KeepStage.

.PARAMETER KeepStage
    Do not delete the stage at the end.
#>

[CmdletBinding()]
param(
    [string]$LazarusSource = 'D:\lazarus',
    [string]$StageRoot,
    [string]$SourceRoot,
    [ValidateSet('Happy', 'NoBackup', 'Legacy', 'OrphanBak', 'ResumeStaged', 'ResumeConsumed',
                 'ResumeNoJournal', 'Refuse', 'UserSwapped', 'VersionMismatch', 'CleanMachine',
                 'Sabotage')]
    [string[]]$Scenario = @(),
    [switch]$ReuseStage,
    [switch]$KeepStage
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$PkgName = 'Aefos.Lazarus.IDE'
$ThirdPartyPkgs      = @('rxtools', 'MetaDarkStyle', 'virtualtreeview_package')
$ThirdPartyInstalled = @('rxtools')
$OurDlls = @('WebView2Loader.dll', 'sqlite3.dll', 'libvterm.dll')

$Script:Checks  = @()
$Script:Skipped = @()

$Script:Sha = [System.Security.Cryptography.SHA256]::Create()
function Get-Sha256 {
    param([string]$Path)
    $stream = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try { return [BitConverter]::ToString($Script:Sha.ComputeHash($stream)).Replace('-', '') }
    finally { $stream.Dispose() }
}

# ---------------------------------------------------------------------------
# Restamp a PE's version resource. Used to build the ONE fixture this gate
# cannot stage any other way: a stock lazarus.exe backup that says it is an
# older Lazarus than the tree it lives in.
#
# It patches VS_FIXEDFILEINFO in place - dwSignature 0xFEEF04BD, then
# dwStrucVersion, dwFileVersionMS/LS, dwProductVersionMS/LS - so the file stays
# a real PE with a real version resource and the engine reads it the same way it
# reads a genuine 2.2.6 IDE. Nothing here is ever executed.
#
# The StringFileInfo "FileVersion" text is deliberately NOT touched: leaving it
# saying 4.8.0.0 while the fixed block says 2.2.6 is what proves the engine
# reads the fixed block (the one a build can never omit) and not the string.
#
# Returns how many version blocks were restamped; 0 means the fixture could not
# be built and the caller must SKIP rather than pass.
# ---------------------------------------------------------------------------
function Set-PeFixedFileVersion {
    param([string]$Path, [int]$Major, [int]$Minor, [int]$Revision, [int]$Build = 0)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $latin = [System.Text.Encoding]::GetEncoding(28591)   # 1 byte <-> 1 char, all 256
    $text = $latin.GetString($bytes)
    $needle = $latin.GetString([byte[]]@(0xBD, 0x04, 0xEF, 0xFE))
    $ms = [uint32](($Major -shl 16) -bor $Minor)
    $ls = [uint32](($Revision -shl 16) -bor $Build)
    $patched = 0
    $idx = $text.IndexOf($needle, [System.StringComparison]::Ordinal)
    while ($idx -ge 0) {
        if (($idx + 24) -le $bytes.Length) {
            $struc = [BitConverter]::ToUInt32($bytes, $idx + 4)
            # dwStrucVersion is 0x00010000 in every VS_FIXEDFILEINFO ever emitted;
            # anything else at this offset is the signature bytes appearing by
            # chance inside 21 MB of code.
            if ($struc -eq 0x00010000) {
                [Array]::Copy([BitConverter]::GetBytes($ms), 0, $bytes, $idx + 8,  4)
                [Array]::Copy([BitConverter]::GetBytes($ls), 0, $bytes, $idx + 12, 4)
                [Array]::Copy([BitConverter]::GetBytes($ms), 0, $bytes, $idx + 16, 4)
                [Array]::Copy([BitConverter]::GetBytes($ls), 0, $bytes, $idx + 20, 4)
                $patched++
            }
        }
        $idx = $text.IndexOf($needle, $idx + 4, [System.StringComparison]::Ordinal)
    }
    if ($patched -gt 0) { [System.IO.File]::WriteAllBytes($Path, $bytes) }
    return $patched
}

function Get-PeFixedFileVersionText {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return '' }
    $info = $null
    try { $info = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($Path) } catch { return '' }
    if ($null -eq $info) { return '' }
    return ("{0}.{1}.{2}.{3}" -f $info.FileMajorPart, $info.FileMinorPart, $info.FileBuildPart, $info.FilePrivatePart)
}

function Write-Head($m) { Write-Host ''; Write-Host $m -ForegroundColor Cyan }
function Write-Ok($m)   { Write-Host $m -ForegroundColor Green }
function Write-Warn($m) { Write-Host $m -ForegroundColor Yellow }
function Write-Bad($m)  { Write-Host $m -ForegroundColor Red }

function Add-Check {
    param([string]$Id, [bool]$Ok, [string]$Detail, [switch]$ExpectFail)
    # ExpectFail inverts the verdict: used by the Sabotage scenario, where a
    # detector that PASSES is the defect.
    $effective = if ($ExpectFail) { -not $Ok } else { $Ok }
    $Script:Checks += [pscustomobject]@{ Id = $Id; Ok = $effective; Detail = $Detail }
    if ($effective) { Write-Host ("  [PASS] {0,-28} {1}" -f $Id, $Detail) -ForegroundColor Green }
    else            { Write-Host ("  [FAIL] {0,-28} {1}" -f $Id, $Detail) -ForegroundColor Red }
}

function Add-Skip {
    param([string]$Id, [string]$Why)
    $Script:Skipped += [pscustomobject]@{ Id = $Id; Why = $Why }
    Write-Host ("  [SKIP] {0,-28} {1}" -f $Id, $Why) -ForegroundColor Yellow
}

# ---------------------------------------------------------------------------
# Snapshot/restore of the state-bearing surface: the Lazarus dir ROOT (files
# only, no recursion) plus the whole pcp. Everything deeper is --build-ide
# output. Restoring is how one real install serves eleven scenarios: the tree
# below the root is left as the install produced it, which is exactly what a
# migrating machine looks like.
# ---------------------------------------------------------------------------
function New-RootSnapshot {
    param([string]$LazDir, [string]$PcpDir, [string]$Dest)
    if (Test-Path -LiteralPath $Dest) { Remove-Item -LiteralPath $Dest -Recurse -Force }
    New-Item -ItemType Directory -Force -Path (Join-Path $Dest 'lazroot'), (Join-Path $Dest 'pcp') | Out-Null
    foreach ($f in @(Get-ChildItem -LiteralPath $LazDir -File -ErrorAction SilentlyContinue)) {
        Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $Dest 'lazroot') -Force
    }
    & robocopy.exe $PcpDir (Join-Path $Dest 'pcp') '/MIR' '/NFL' '/NDL' '/NJH' '/NJS' '/NP' '/R:1' '/W:1' | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed snapshotting the pcp (exit $LASTEXITCODE)." }
}

function Restore-RootSnapshot {
    param([string]$LazDir, [string]$PcpDir, [string]$Src)
    $srcRoot = Join-Path $Src 'lazroot'
    $wanted = @{}
    foreach ($f in @(Get-ChildItem -LiteralPath $srcRoot -File)) { $wanted[$f.Name] = $f.FullName }
    foreach ($f in @(Get-ChildItem -LiteralPath $LazDir -File -ErrorAction SilentlyContinue)) {
        if (-not $wanted.ContainsKey($f.Name)) { Remove-Item -LiteralPath $f.FullName -Force }
    }
    foreach ($name in $wanted.Keys) {
        $dest = Join-Path $LazDir $name
        $copy = $true
        if (Test-Path -LiteralPath $dest) { $copy = ((Get-Sha256 -Path $dest) -ne (Get-Sha256 -Path $wanted[$name])) }
        if ($copy) { Copy-Item -LiteralPath $wanted[$name] -Destination $dest -Force }
    }
    & robocopy.exe (Join-Path $Src 'pcp') $PcpDir '/MIR' '/NFL' '/NDL' '/NJH' '/NJS' '/NP' '/R:1' '/W:1' | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed restoring the pcp (exit $LASTEXITCODE)." }
}

function Get-RootFingerprint {
    param([string]$LazDir, [string]$PcpDir)
    $map = @{}
    foreach ($f in @(Get-ChildItem -LiteralPath $LazDir -File -ErrorAction SilentlyContinue)) {
        $map['laz:' + $f.Name] = Get-Sha256 -Path $f.FullName
    }
    if ($PcpDir -and (Test-Path -LiteralPath $PcpDir)) {
        $full = [System.IO.Path]::GetFullPath($PcpDir).TrimEnd('\') + '\'
        foreach ($p in [System.IO.Directory]::EnumerateFiles($PcpDir, '*', [System.IO.SearchOption]::AllDirectories)) {
            $map['pcp:' + $p.Substring($full.Length)] = Get-Sha256 -Path $p
        }
    }
    return $map
}

# XML readers - read-only twins of the migration engine's, deliberately written
# against LocalName/GetAttribute (the PowerShell XML adapter shadows .Name with
# the <Name> child; that shadowing is what wrote Count="0" into a real config).
function Get-ListNames {
    param([string]$Path, [string]$XPath, [switch]$FromNameChild)
    $names = @()
    if (-not (Test-Path -LiteralPath $Path)) { return $names }
    [xml]$doc = Get-Content -LiteralPath $Path -Raw
    $list = $doc.SelectSingleNode($XPath)
    if (-not $list) { return $names }
    foreach ($item in @($list.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element })) {
        if ($FromNameChild) {
            $n = $item.SelectSingleNode('Name')
            if ($n) { $names += $n.GetAttribute('Value') }
        } else {
            $names += $item.GetAttribute('Value')
        }
    }
    return $names
}

function Test-ListIndexOk {
    param([string]$Path, [string]$XPath)
    if (-not (Test-Path -LiteralPath $Path)) { return 'file missing' }
    [xml]$doc = Get-Content -LiteralPath $Path -Raw
    $list = $doc.SelectSingleNode($XPath)
    if (-not $list) { return '' }
    $items = @($list.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element })
    $count = $list.GetAttribute('Count')
    if ([string]::IsNullOrWhiteSpace($count)) { return 'no Count attribute' }
    if ([int]$count -ne $items.Count) { return ("Count={0} but {1} items" -f $count, $items.Count) }
    for ($i = 0; $i -lt $items.Count; $i++) {
        if ($items[$i].LocalName -ne ('Item' + ($i + 1))) { return ("hole at " + ($i + 1)) }
    }
    return ''
}

# ===========================================================================
# Paths + refusal to run against the real IDE
# ===========================================================================
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$RepoRoot  = Split-Path -Parent (Split-Path -Parent $ScriptDir)
if ([string]::IsNullOrWhiteSpace($SourceRoot)) { $SourceRoot = $RepoRoot }

$InstallEngine   = Join-Path $RepoRoot 'installer\lazarus\aefos-laz-install.ps1'
$UninstallEngine = Join-Path $RepoRoot 'installer\lazarus\aefos-laz-uninstall.ps1'
$MigrateEngine   = Join-Path $RepoRoot 'scripts\aefos-laz-migrate.ps1'
$WebView2Loader  = Join-Path $RepoRoot 'installer\lazarus\WebView2Loader.dll'
$PowerShellHost  = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

foreach ($needed in @($InstallEngine, $UninstallEngine, $MigrateEngine)) {
    if (-not (Test-Path -LiteralPath $needed)) { throw "Engine not found: $needed" }
}

if ([string]::IsNullOrWhiteSpace($StageRoot)) {
    $StageRoot = Join-Path $env:TEMP ('aefos-laz-migrate-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
}
$StageLaz   = Join-Path $StageRoot 'lazarus'
$StagePcp   = Join-Path $StageRoot 'pcp'
$StageThird = Join-Path $StageRoot 'thirdparty'
$StageMeta  = Join-Path $StageRoot 'gate'
$SnapStock  = Join-Path $StageRoot 'snap-stock'
$SnapInst   = Join-Path $StageRoot 'snap-installed'
$HomesRoot  = Join-Path $StageRoot 'aefos-homes'

Write-Host '=================================================================='
Write-Host ' Aefos AI - Lazarus IN-PLACE -> ISOLATED  MIGRATION GATE'
Write-Host '=================================================================='
Write-Host "repo root      : $RepoRoot"
Write-Host "lazarus source : $LazarusSource"
Write-Host "stage          : $StageRoot"

# The real IDE of this machine. Never a target; always a guard. NOTE: on the
# maintainer's machine C:\lazarus IS an in-place-installed Aefos IDE, which is
# exactly what this gate migrates - so touching it would destroy the very
# machine we are trying to protect.
$RealPcp    = Join-Path $env:LOCALAPPDATA 'lazarus'
$RealLazDir = $null
$RealEnvXml = Join-Path $RealPcp 'environmentoptions.xml'
if (Test-Path -LiteralPath $RealEnvXml) {
    try {
        [xml]$realDoc = Get-Content -LiteralPath $RealEnvXml -Raw
        $node = $realDoc.SelectSingleNode('//LazarusDirectory')
        if ($node) { $RealLazDir = $node.GetAttribute('Value') }
    } catch { }
}
function Test-SamePath {
    param([string]$A, [string]$B)
    if ([string]::IsNullOrWhiteSpace($A) -or [string]::IsNullOrWhiteSpace($B)) { return $false }
    try { return ([System.IO.Path]::GetFullPath($A).TrimEnd('\') -ieq [System.IO.Path]::GetFullPath($B).TrimEnd('\')) }
    catch { return $false }
}
if (Test-SamePath $StageLaz $LazarusSource) { throw 'Stage and source are the same tree. Refusing.' }
if ($RealLazDir -and (Test-SamePath $StageLaz $RealLazDir)) { throw "The stage resolves to your REAL Lazarus ('$RealLazDir'). Refusing." }
if ($RealLazDir -and (Test-SamePath $LazarusSource $RealLazDir)) {
    throw "-LazarusSource points at the Lazarus this machine actually uses ('$RealLazDir'). Point it at a disposable tree."
}

# Guarded files: the real IDE + the real pcp + the SHARED BRAIN. The brain is
# co-owned with the RAD Studio edition; a Lazarus-side operation that blinds the
# Delphi edition is a release-blocking defect, so it is measured, not assumed.
$GuardFiles = @()
if ($RealLazDir -and (Test-Path -LiteralPath $RealLazDir)) { $GuardFiles += (Join-Path $RealLazDir 'lazarus.exe') }
foreach ($f in @('packagefiles.xml', 'miscellaneousoptions.xml', 'environmentoptions.xml')) {
    $GuardFiles += (Join-Path $RealPcp $f)
}
$RealBrain = Join-Path $env:APPDATA 'Aefos'
foreach ($f in @('aefos.db', 'memory.md', 'models.json', 'mcp-bridge.ps1', 'bin\aefos.exe')) {
    $GuardFiles += (Join-Path $RealBrain $f)
}
$GuardFiles = @($GuardFiles | Where-Object { Test-Path -LiteralPath $_ })
$GuardBefore = @{}
foreach ($f in $GuardFiles) { $GuardBefore[$f] = Get-Sha256 -Path $f }
$RealIsolatedHome = Join-Path $env:LOCALAPPDATA 'Aefos\lazarus'
$RealIsolatedHomeExisted = Test-Path -LiteralPath $RealIsolatedHome

# ===========================================================================
# 1. STATIC CHECKS
# ===========================================================================
Write-Head '-- 1. Static checks on the engines --'
$Asts = @{}
foreach ($engine in @($InstallEngine, $UninstallEngine, $MigrateEngine)) {
    $tokens = $null; $errors = $null
    $Asts[$engine] = [System.Management.Automation.Language.Parser]::ParseFile($engine, [ref]$tokens, [ref]$errors)
    $n = @($errors).Count
    Add-Check -Id ('PARSE:' + (Split-Path -Leaf $engine)) -Ok ($n -eq 0) -Detail ("{0} parse error(s)" -f $n)
}

# RULE 2, enforced statically: nothing in the migration engine may reach a
# rebuild of the user's IDE. Checked two ways because either alone is weak - a
# text scan misses `-Method ('Re' + 'build')`, an AST scan misses a rebuild
# reached through a string variable. Both must be clean.
# Scanning the file as TEXT is not good enough and the first cut proved it: the
# engine's own report says "No lazbuild was run by this migration, at all", so a
# text scan flags the sentence that promises the opposite of what it looks for.
# Judge what EXECUTES instead, three ways:
#
#   (a) every command invocation, via CommandAst - the only construct that can
#       actually start lazbuild or pass --build-ide;
#   (b) the token stream with COMMENT and STRING tokens removed - catches a bare
#       --build-ide argument that some future edit drops into a command line;
#   (c) no Invoke-Expression, because (a) and (b) are both blind to a command
#       assembled at runtime out of strings.
$migTokens = $null; $migErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($MigrateEngine, [ref]$migTokens, [ref]$migErrors)

# NOTE the deliberate asymmetry: the engine is ALLOWED to mention lazbuild.exe
# as a path (Join-Path/Test-Path/Get-Command are how it finds the Lazarus
# directory, mirroring the shipped engines). What it may never do is INVOKE it,
# or pass a build-ide argument to anything.
$cmdHits = @()
foreach ($cmd in $Asts[$MigrateEngine].FindAll({
        param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)) {
    $name = ''
    try { $name = [string]$cmd.GetCommandName() } catch { }
    if ($name -match 'lazbuild|Start-Process|Invoke-Expression|^iex$|^cmd$') {
        $cmdHits += ("'$name' invoked at line " + $cmd.Extent.StartLineNumber)
    }
    # A build-ide ARGUMENT only counts on something that actually launches a
    # program: `& $exe "--build-ide=..."` or a call to an .exe. The engine's
    # evidence table quotes "aefos-laz-install.ps1:780 (--build-ide)" as prose
    # passed to an internal function, and the first cut of this check flagged
    # that citation - a check that fires on documentation is a check the next
    # person deletes.
    $isInvocation = ($cmd.InvocationOperator -ne [System.Management.Automation.Language.TokenKind]::Unknown) -or
                    ($name -match '\.exe$|lazbuild|Start-Process')
    if ($isInvocation) {
        $elements = @($cmd.CommandElements)
        for ($i = 1; $i -lt $elements.Count; $i++) {
            if ($elements[$i].Extent.Text -match 'build-ide') {
                $cmdHits += ("a build-ide argument at line " + $cmd.Extent.StartLineNumber)
            }
        }
    }
    if ($cmd.Extent.Text -match '(?s)-Method[,''"\s]+Rebuild') {
        $cmdHits += ("-Method Rebuild at line " + $cmd.Extent.StartLineNumber)
    }
}
Add-Check -Id 'NO-REBUILD-CMD' -Ok ($cmdHits.Count -eq 0) `
    -Detail $(if ($cmdHits.Count) { "a command in the migration engine can rebuild the IDE: $($cmdHits -join ', ')" } else { 'no command in the migration engine invokes lazbuild, passes --build-ide, or builds a command at runtime' })

$codeTokens = @($migTokens | Where-Object {
    $_.Kind -ne [System.Management.Automation.Language.TokenKind]::Comment -and
    $_.Kind -ne [System.Management.Automation.Language.TokenKind]::StringLiteral -and
    $_.Kind -ne [System.Management.Automation.Language.TokenKind]::StringExpandable -and
    $_.Kind -ne [System.Management.Automation.Language.TokenKind]::HereStringLiteral -and
    $_.Kind -ne [System.Management.Automation.Language.TokenKind]::HereStringExpandable })
$tokHits = @($codeTokens | Where-Object { $_.Text -match 'lazbuild|build-ide|^Rebuild$' })
Add-Check -Id 'NO-REBUILD-TOKEN' -Ok ($tokHits.Count -eq 0) `
    -Detail $(if ($tokHits.Count) { "executable token(s): $(($tokHits | ForEach-Object { $_.Text + '@' + $_.Extent.StartLineNumber }) -join ', ')" } else { 'no lazbuild / --build-ide / Rebuild token outside comments and strings' })

$methodArgs = @()
$Asts[$MigrateEngine].FindAll({
    param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst]
}, $true) | ForEach-Object { if ($_.Value -eq 'Rebuild') { $methodArgs += $_.Extent.StartLineNumber } }
Add-Check -Id 'NO-REBUILD-AST' -Ok ($methodArgs.Count -eq 0) `
    -Detail $(if ($methodArgs.Count) { "string literal 'Rebuild' at line(s) $($methodArgs -join ', ')" } else { "no 'Rebuild' string literal anywhere in the migration engine" })

# It must, however, really call the shipped engine with -Method Restore: "never
# rebuilds" is trivially satisfiable by doing nothing at all.
$migText = [System.IO.File]::ReadAllText($MigrateEngine)
Add-Check -Id 'USES-SHIPPED-ENGINE' -Ok ($migText -like "*'-Method', 'Restore'*" -and $migText -like '*aefos-laz-uninstall.ps1*') `
    -Detail 'the migration invokes the shipped aefos-laz-uninstall.ps1 with -Method Restore'

# ===========================================================================
# 2. STAGE + PLANT + REAL IN-PLACE INSTALL
# ===========================================================================
if (-not $ReuseStage) {
    foreach ($needed in @('lazbuild.exe', 'lazarus.exe')) {
        if (-not (Test-Path -LiteralPath (Join-Path $LazarusSource $needed))) {
            throw "'$LazarusSource' is not a usable Lazarus tree ('$needed' missing). Pass -LazarusSource <disposable Lazarus>."
        }
    }
    $FpcVerDir = Get-ChildItem -LiteralPath (Join-Path $LazarusSource 'fpc') -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } | Sort-Object Name -Descending | Select-Object -First 1
    if (-not $FpcVerDir) { throw "'$LazarusSource\fpc\<version>' not found; the in-place install really rebuilds the IDE." }
    $FpcVer = $FpcVerDir.Name

    if (Test-Path -LiteralPath $StageRoot) { Remove-Item -LiteralPath $StageRoot -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $StageRoot, $StagePcp, $StageThird, $StageMeta, $HomesRoot | Out-Null

    Write-Head '-- 2. Staging a disposable Lazarus --'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $xf = @(
        'lazarus-aefos-backup-*.exe',
        (Join-Path $LazarusSource 'aefos-laz-buildide.log'),
        (Join-Path $LazarusSource 'aefos-laz-install-state.json'),
        (Join-Path $LazarusSource 'AEFOS-UNINSTALL-README.txt'),
        (Join-Path $LazarusSource 'sqlite3.dll'),
        (Join-Path $LazarusSource 'libvterm.dll'),
        (Join-Path $LazarusSource 'WebView2Loader.dll'),
        (Join-Path $LazarusSource 'environmentoptions.xml')
    )
    & robocopy.exe @(@($LazarusSource, $StageLaz, '/MIR', '/MT:16', '/NFL', '/NDL', '/NJH', '/NJS', '/NP', '/R:1', '/W:1', '/XF') + $xf) | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed staging the Lazarus tree (exit $LASTEXITCODE)." }
    $sw.Stop()
    Write-Ok ("Staged in {0:N0}s -> {1}" -f $sw.Elapsed.TotalSeconds, $StageLaz)

    Write-Head '-- 3. Planting the user state a migration must not lose --'
    foreach ($name in $ThirdPartyPkgs) {
        $dir = Join-Path $StageThird $name
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        $unit = $name.Replace('.', '_').Replace('-', '_') + '_reg'
        $pas = "unit $unit;`r`n{`$mode objfpc}{`$H+}`r`ninterface`r`nprocedure Register;`r`nimplementation`r`nprocedure Register;`r`nbegin`r`nend;`r`nend.`r`n"
        [System.IO.File]::WriteAllText((Join-Path $dir ($unit + '.pas')), $pas, (New-Object System.Text.UTF8Encoding($false)))
        # <UsageOptions><UnitPath Value="$(PkgOutDir)"/> is load-bearing: lazbuild
        # generates a registration unit into the package output dir and
        # staticpackages.inc names it in lazarus.pp's uses clause. Without it the
        # IDE link dies with "Can't find unit <pkg> used by Lazarus" - the fixture
        # would be what failed, not the product.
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
    [void]$sbLinks.AppendLine('  <GlobalPkgLinks Version="3" Count="1">')
    [void]$sbLinks.AppendLine('    <Item1><Name Value="codetools"/><Version Major="1"/><LastUsed Value="2026/07/01 09:00:00"/></Item1>')
    [void]$sbLinks.AppendLine('  </GlobalPkgLinks>')
    [void]$sbLinks.AppendLine('</CONFIG>')
    [System.IO.File]::WriteAllText((Join-Path $StagePcp 'packagefiles.xml'), $sbLinks.ToString(), (New-Object System.Text.UTF8Encoding($false)))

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
      <Profiles Count="1">
        <Profile0 Name="IDE normal">
          <LCLPlatform Value="win32"/>
          <IdeBuildMode Value="Build"/>
        </Profile0>
      </Profiles>
      <StaticAutoInstallPackages Count="$($ThirdPartyInstalled.Count)">
$installItems      </StaticAutoInstallPackages>
    </BuildLazarusOptions>
  </MiscellaneousOptions>
</CONFIG>
"@
    [System.IO.File]::WriteAllText((Join-Path $StagePcp 'miscellaneousoptions.xml'), $misc, (New-Object System.Text.UTF8Encoding($false)))

    # The three debugger/disk-diff keys are seeded to the OPPOSITE of what the
    # pre-2026-07-27 installer used to force, so any engine that still writes
    # them is measurable - and so the Legacy scenario can prove the migration
    # only REPORTS them instead of inventing a default.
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
    <DebuggerOptions>
      <ShowStopMessage Value="True"/>
      <DebuggerShowExitCodeMessage Value="True"/>
    </DebuggerOptions>
    <Language ID="pt_BR"/>
  </EnvironmentOptions>
</CONFIG>
"@
    [System.IO.File]::WriteAllText((Join-Path $StagePcp 'environmentoptions.xml'), $envOpts, (New-Object System.Text.UTF8Encoding($false)))

    foreach ($inert in @('editoroptions.xml', 'codetoolsoptions.xml')) {
        $body = "<?xml version=""1.0"" encoding=""UTF-8""?>`r`n<CONFIG>`r`n  <UserData Value=""planted-by-migration-gate""/>`r`n</CONFIG>`r`n"
        [System.IO.File]::WriteAllText((Join-Path $StagePcp $inert), $body, (New-Object System.Text.UTF8Encoding($false)))
    }

    # The user's OWN sqlite3.dll, sitting exactly where our install drops one of
    # ours. Every Lazarus SQLdb tutorial tells people to keep one there.
    $foreign = Join-Path $StageLaz 'sqlite3.dll'
    $bytes = New-Object byte[] 65536
    (New-Object System.Random(20260727)).NextBytes($bytes)
    [System.IO.File]::WriteAllBytes($foreign, $bytes)
    $ForeignSha = Get-Sha256 -Path $foreign
    Set-Content -LiteralPath (Join-Path $StageMeta 'foreign-sqlite.sha') -Value $ForeignSha -Encoding Ascii
    Write-Ok ("planted {0} third-party package(s) + a foreign sqlite3.dll beside lazarus.exe" -f $ThirdPartyPkgs.Count)

    Write-Head '-- 4. Snapshot of the STOCK machine (before any Aefos install) --'
    New-RootSnapshot -LazDir $StageLaz -PcpDir $StagePcp -Dest $SnapStock
    $StockExeSha = Get-Sha256 -Path (Join-Path $StageLaz 'lazarus.exe')
    Set-Content -LiteralPath (Join-Path $StageMeta 'stock-exe.sha') -Value $StockExeSha -Encoding Ascii
    $StockExeHadAefos = [bool](Select-String -Path (Join-Path $StageLaz 'lazarus.exe') -Pattern $PkgName -SimpleMatch -Quiet -ErrorAction SilentlyContinue)
    Set-Content -LiteralPath (Join-Path $StageMeta 'stock-had-aefos.txt') -Value ([string]$StockExeHadAefos) -Encoding Ascii
    Write-Ok ("stock lazarus.exe sha {0}...  (carries '{1}': {2})" -f $StockExeSha.Substring(0, 16), $PkgName, $StockExeHadAefos)

    Write-Head '-- 5. Installing the OLD IN-PLACE edition for real (this is the state we must migrate) --'
    $installLog = Join-Path $StageMeta 'install.log'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    & $PowerShellHost -NoProfile -ExecutionPolicy Bypass -File $InstallEngine `
        -SourceRoot $SourceRoot -LazarusDir $StageLaz -Pcp $StagePcp `
        -WebView2Loader $WebView2Loader *>&1 | Tee-Object -FilePath $installLog
    $installExit = $LASTEXITCODE
    $sw.Stop()
    Add-Check -Id 'FIXTURE-INSTALL' -Ok ($installExit -eq 0) -Detail ("in-place install engine exit {0} in {1:N0}s" -f $installExit, $sw.Elapsed.TotalSeconds)
    if ($installExit -ne 0) {
        Write-Bad 'The in-place install failed, so there is nothing to migrate FROM. See the log above.'
        if (-not $KeepStage) { Remove-Item -LiteralPath $StageRoot -Recurse -Force -ErrorAction SilentlyContinue }
        exit 2
    }
    New-RootSnapshot -LazDir $StageLaz -PcpDir $StagePcp -Dest $SnapInst
    Write-Ok 'Installed state snapshotted; every scenario replays from it.'
}
else {
    if (-not (Test-Path -LiteralPath $SnapInst)) { throw "-ReuseStage needs a stage from a previous -KeepStage run ('$SnapInst' not found)." }
    Write-Head '-- Reusing the staged in-place install of a previous run --'
    $ForeignSha  = (Get-Content -LiteralPath (Join-Path $StageMeta 'foreign-sqlite.sha') -Raw).Trim()
    $StockExeSha = (Get-Content -LiteralPath (Join-Path $StageMeta 'stock-exe.sha') -Raw).Trim()
    $StockExeHadAefos = ((Get-Content -LiteralPath (Join-Path $StageMeta 'stock-had-aefos.txt') -Raw).Trim() -eq 'True')
}

$StageLazExe = Join-Path $StageLaz 'lazarus.exe'
$StageLinks  = Join-Path $StagePcp 'packagefiles.xml'
$StageMisc   = Join-Path $StagePcp 'miscellaneousoptions.xml'

# ===========================================================================
# SCENARIO PLUMBING
# ===========================================================================
function Reset-ToInstalled {
    Restore-RootSnapshot -LazDir $StageLaz -PcpDir $StagePcp -Src $SnapInst
}

function Invoke-Migration {
    # $homeDir and $psArgs, never $home/$args: both of those are automatic
    # PowerShell variables and shadowing them inside a function is a debugging
    # session nobody needs.
    param([string]$Name, [string[]]$ExtraArgs = @())
    $homeDir = Join-Path $HomesRoot $Name
    if (-not (Test-Path -LiteralPath $homeDir)) { New-Item -ItemType Directory -Force -Path $homeDir | Out-Null }
    $log = Join-Path $StageMeta ("migrate-$Name.log")
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $MigrateEngine,
                '-LazarusDir', $StageLaz, '-Pcp', $StagePcp, '-AefosHome', $homeDir,
                '-UninstallEngine', $UninstallEngine) + $ExtraArgs
    & $PowerShellHost @psArgs *>&1 | Tee-Object -FilePath $log | Out-Null
    $code = $LASTEXITCODE
    return [pscustomobject]@{
        Exit = $code
        Home = $homeDir
        Log  = $log
        Text = (Get-Content -LiteralPath $log -Raw -ErrorAction SilentlyContinue)
        Report = (Get-Content -LiteralPath (Join-Path $homeDir 'migration-report.txt') -Raw -ErrorAction SilentlyContinue)
    }
}

# THE assertion that matters most: prove by ABSENCE that no IDE rebuild
# happened. A rebuild leaves fingerprints even when it succeeds - lazbuild's
# transcript, its rolling backup, a fresh mtime on lazarus.exe - so absence is
# checked in the console transcript AND on disk.
function Test-NoRebuild {
    param([string]$Prefix, $Run)
    # THE ENGINE'S OWN PROSE IS SUBTRACTED FIRST, and that is not a loophole.
    #
    # The engine prints its report to the console, and that report legitimately
    # contains the words this check hunts for: it promises "No lazbuild was run by
    # this migration, at all", and since 2026-07-28 it can print the exact
    # `lazbuild --build-ide=` command the USER must run himself when the binary we
    # handed back is an older Lazarus than his tree. Telling him how to rebuild is
    # the opposite of rebuilding for him, so scanning that text would fail the
    # check on the very sentence that proves we did not do it.
    #
    # So every transcript line that appears VERBATIM in migration-report.txt is
    # engine prose and is dropped; what is left is what the run actually did.
    # Nothing a real lazbuild ever printed can be in a report the engine wrote
    # before lazbuild spoke, and Sabotage.NO-REBUILD (whose fixture has no report
    # at all) still proves the scan fires.
    $prose = @{}
    if ($Run.Report) {
        foreach ($line in ($Run.Report -split "`r?`n")) { $prose[$line.Trim()] = $true }
    }
    $scanned = @()
    if ($Run.Text) {
        foreach ($line in ($Run.Text -split "`r?`n")) {
            if (-not $prose.ContainsKey($line.Trim())) { $scanned += $line }
        }
    }
    $scannedText = ($scanned -join "`n")
    $hits = @()
    foreach ($needle in @('build-ide', 'lazbuild.exe', 'Rebuilding lazarus.exe')) {
        if ($scannedText -and ($scannedText -like ('*' + $needle + '*'))) { $hits += $needle }
    }
    if (Test-Path -LiteralPath (Join-Path $StageLaz 'aefos-laz-uninstall-buildide.log')) { $hits += 'aefos-laz-uninstall-buildide.log on disk' }
    Add-Check -Id "$Prefix.NO-REBUILD" -Ok ($hits.Count -eq 0) `
        -Detail $(if ($hits.Count) { "evidence of an IDE rebuild: $($hits -join ', ')" } else { 'no rebuild of the user IDE was attempted (transcript + disk)' })
}

function Test-UserStateSurvived {
    param([string]$Prefix)
    $links = @(Get-ListNames -Path $StageLinks -XPath '//UserPkgLinks' -FromNameChild)
    $lost  = @($ThirdPartyPkgs | Where-Object { $links -notcontains $_ })
    Add-Check -Id "$Prefix.USER-LINKS" -Ok ($lost.Count -eq 0) `
        -Detail $(if ($lost.Count) { "USER package link(s) LOST: $($lost -join ', ')" } else { "all $($ThirdPartyPkgs.Count) third-party link(s) survived" })

    $list = @(Get-ListNames -Path $StageMisc -XPath '//StaticAutoInstallPackages')
    $lostI = @($ThirdPartyInstalled | Where-Object { $list -notcontains $_ })
    Add-Check -Id "$Prefix.USER-INSTALLLIST" -Ok ($lostI.Count -eq 0) `
        -Detail $(if ($lostI.Count) { "USER install-list package(s) LOST: $($lostI -join ', ')" } else { "the user install list still holds: $($list -join ', ')" })

    $p1 = Test-ListIndexOk -Path $StageLinks -XPath '//UserPkgLinks'
    $p2 = Test-ListIndexOk -Path $StageMisc  -XPath '//StaticAutoInstallPackages'
    Add-Check -Id "$Prefix.LIST-INDEX" -Ok ([string]::IsNullOrEmpty($p1) -and [string]::IsNullOrEmpty($p2)) `
        -Detail $(if ($p1 -or $p2) { "index damage: $p1 $p2" } else { 'both lists are index-readable (Count matches Item1..ItemN)' })
}

function Test-NoAefosInConfig {
    param([string]$Prefix)
    $links = @(Get-ListNames -Path $StageLinks -XPath '//UserPkgLinks' -FromNameChild)
    $list  = @(Get-ListNames -Path $StageMisc -XPath '//StaticAutoInstallPackages')
    Add-Check -Id "$Prefix.CFG-NOAEFOS" -Ok (($links -notcontains $PkgName) -and ($list -notcontains $PkgName)) `
        -Detail $(if (($links -contains $PkgName) -or ($list -contains $PkgName)) { 'Aefos is STILL in the package link list and/or the IDE install list' } else { 'no Aefos entry left in packagefiles.xml or the IDE install list' })
}

function Test-ExeIsStock {
    param([string]$Prefix)
    $now = Get-Sha256 -Path $StageLazExe
    Add-Check -Id "$Prefix.EXE-RESTORED" -Ok ($now -eq $StockExeSha) `
        -Detail $(if ($now -eq $StockExeSha) { "lazarus.exe is byte-exact the pre-install binary (sha $($now.Substring(0,16))...)" } else { "lazarus.exe differs from the pre-install binary ($($now.Substring(0,16))... vs $($StockExeSha.Substring(0,16))...)" })
    if ($StockExeHadAefos) {
        Add-Skip -Id "$Prefix.EXE-NO-AEFOS" -Why "the staged baseline lazarus.exe already carried '$PkgName' (the -LazarusSource tree had Aefos installed once); byte-exactness still holds"
    } else {
        $carries = [bool](Select-String -Path $StageLazExe -Pattern $PkgName -SimpleMatch -Quiet -ErrorAction SilentlyContinue)
        Add-Check -Id "$Prefix.EXE-NO-AEFOS" -Ok (-not $carries) `
            -Detail $(if ($carries) { "the restored lazarus.exe still carries '$PkgName'" } else { 'the restored lazarus.exe carries no Aefos string' })
    }
}

function Test-NoAefosFilesLeft {
    param([string]$Prefix, [string[]]$Expected = @())
    $left = @()
    foreach ($f in @(Get-ChildItem -LiteralPath $StageLaz -File -ErrorAction SilentlyContinue)) {
        if ($f.Name -like 'lazarus-aefos-backup-*.exe' -or $f.Name -like 'aefos-laz-*' -or
            $f.Name -like 'AEFOS-*' -or $f.Name -like '*.aefos-preexisting-*') { $left += $f.Name }
    }
    foreach ($d in $OurDlls) { if (Test-Path -LiteralPath (Join-Path $StageLaz $d)) { $left += $d } }
    $unexpected = @($left | Where-Object { $Expected -notcontains $_ })
    Add-Check -Id "$Prefix.NO-RESIDUE" -Ok ($unexpected.Count -eq 0) `
        -Detail $(if ($unexpected.Count) { "unexpected Aefos file(s) left in the Lazarus folder: $($unexpected -join ', ')" } else { "nothing of ours left in the Lazarus folder$(if ($Expected.Count) { ' beyond the ' + $Expected.Count + ' deliberately kept: ' + ($Expected -join ', ') })" })
}

$Run = @{}   # scenario name -> run result, so Sabotage can reuse Happy's
$Selected = if ($Scenario.Count -gt 0) { $Scenario } else {
    @('Happy', 'NoBackup', 'Legacy', 'OrphanBak', 'ResumeStaged', 'ResumeConsumed',
      'ResumeNoJournal', 'Refuse', 'UserSwapped', 'VersionMismatch', 'CleanMachine',
      'Sabotage')
}

# ===========================================================================
# SCENARIO: Happy - a complete in-place install, backup intact.
# ===========================================================================
if ($Selected -contains 'Happy') {
    Write-Head '-- SCENARIO Happy: complete in-place install, stock backup present --'
    Reset-ToInstalled
    $r = Invoke-Migration -Name 'happy'
    $Run['Happy'] = $r
    Add-Check -Id 'Happy.EXIT' -Ok ($r.Exit -eq 0) -Detail ("migration exit {0} (0 = migrated and verified)" -f $r.Exit)
    Test-ExeIsStock -Prefix 'Happy'
    Test-UserStateSurvived -Prefix 'Happy'
    Test-NoAefosInConfig -Prefix 'Happy'
    Test-NoRebuild -Prefix 'Happy' -Run $r
    # sqlite3.dll is EXPECTED to be there afterwards: it is the USER'S, and the
    # engines restore his copy instead of deleting the file. Its bytes are
    # asserted next.
    Test-NoAefosFilesLeft -Prefix 'Happy' -Expected @('sqlite3.dll')

    # The user's own DLL, byte-for-byte. This is the check that failed for a real
    # user: he handed us a working sqlite3.dll and got back an empty folder.
    $foreignNow = Join-Path $StageLaz 'sqlite3.dll'
    if (Test-Path -LiteralPath $foreignNow) {
        $ok = ((Get-Sha256 -Path $foreignNow) -eq $ForeignSha)
        Add-Check -Id 'Happy.USER-SQLITE' -Ok $ok -Detail $(if ($ok) { "the user's own sqlite3.dll is back, byte-exact" } else { "the user's own sqlite3.dll was REPLACED" })
    } else {
        Add-Check -Id 'Happy.USER-SQLITE' -Ok $false -Detail "the user's own sqlite3.dll was DELETED"
    }

    # Everything that changed in the state-bearing surface, named. pcp files that
    # lazbuild regenerates are judged semantically above, not byte-wise.
    $after = Get-RootFingerprint -LazDir $StageLaz -PcpDir $StagePcp
    $stockFp = Get-RootFingerprint -LazDir (Join-Path $SnapStock 'lazroot') -PcpDir (Join-Path $SnapStock 'pcp')
    # Accepted, and each for a stated reason: the three config files lazbuild
    # rewrites WHOLE on every invocation (their CONTENT is judged semantically by
    # the checks above), its generated caches, the pcp-local build output, and
    # lazbuild's own rolling backup of the previous lazarus.exe - which every
    # IDE rebuild of the user's writes too.
    $regenerated = @('pcp:packagefiles.xml', 'pcp:miscellaneousoptions.xml', 'pcp:environmentoptions.xml',
                     'pcp:staticpackages.inc', 'pcp:fpcdefines.xml', 'pcp:idemake.cfg', 'pcp:compilertest.pas')
    function Test-Accepted($k) {
        if ($regenerated -contains $k) { return $true }
        if ($k -like 'pcp:lib\*' -or $k -like 'pcp:units\*' -or $k -like 'pcp:*.bak') { return $true }
        if ($k -eq 'laz:lazarus.old.exe') { return $true }
        return $false
    }
    $diff = @()
    foreach ($k in $stockFp.Keys) {
        if (-not $after.ContainsKey($k)) { if (-not (Test-Accepted $k)) { $diff += ('lost ' + $k) }; continue }
        if (($after[$k] -ne $stockFp[$k]) -and -not (Test-Accepted $k)) { $diff += ('changed ' + $k) }
    }
    foreach ($k in $after.Keys) {
        if ((-not $stockFp.ContainsKey($k)) -and -not (Test-Accepted $k)) { $diff += ('added ' + $k) }
    }
    Add-Check -Id 'Happy.SURFACE-CLEAN' -Ok ($diff.Count -eq 0) `
        -Detail $(if ($diff.Count) { "unexplained change(s) vs the stock machine: $($diff -join '; ')" } else { 'the Lazarus root and the pcp are back to the stock machine (bar regenerated build output)' })

    Add-Check -Id 'Happy.REPORT' -Ok ($r.Report -and $r.Report -like '*verdict     : MIGRATED*') `
        -Detail $(if ($r.Report) { 'migration-report.txt written, verdict MIGRATED' } else { 'no migration-report.txt' })
    $j = Join-Path $r.Home 'migration-state.json'
    $jok = $false
    if (Test-Path -LiteralPath $j) { $jok = ((Get-Content -LiteralPath $j -Raw | ConvertFrom-Json).phase -eq 'done') }
    Add-Check -Id 'Happy.JOURNAL-DONE' -Ok $jok -Detail 'the journal is closed (phase=done), so a re-run does not resume'
    Add-Check -Id 'Happy.SAFEGUARD-GONE' -Ok (-not (Test-Path -LiteralPath (Join-Path $r.Home 'migration'))) `
        -Detail 'the safeguarded copy of the stock exe was dropped once the machine was verified'
}

# ===========================================================================
# SCENARIO: NoBackup - the partner's machine. A third-party cleaner ate the
# stock backup. The ONLY acceptable behaviour is to fail loud with a WORKING
# IDE; rebuilding it "to clean up" is what stripped his components last time.
# ===========================================================================
if ($Selected -contains 'NoBackup') {
    Write-Head '-- SCENARIO NoBackup: the stock exe backup is GONE (the partner case) --'
    Reset-ToInstalled
    foreach ($b in @(Get-ChildItem -LiteralPath $StageLaz -Filter 'lazarus-aefos-backup-*.exe')) { Remove-Item -LiteralPath $b.FullName -Force }
    $exeBefore = Get-Sha256 -Path $StageLazExe
    $r = Invoke-Migration -Name 'nobackup'
    $Run['NoBackup'] = $r

    Add-Check -Id 'NoBackup.EXIT' -Ok ($r.Exit -eq 3) -Detail ("migration exit {0} (3 = PARTIAL, said so loudly)" -f $r.Exit)
    $exeAfter = Get-Sha256 -Path $StageLazExe
    Add-Check -Id 'NoBackup.EXE-UNTOUCHED' -Ok ($exeAfter -eq $exeBefore) `
        -Detail $(if ($exeAfter -eq $exeBefore) { 'the working (Aefos-linked) lazarus.exe was left EXACTLY as it was - no mutilated IDE' } else { 'lazarus.exe was changed although there was nothing to restore' })
    Test-NoRebuild -Prefix 'NoBackup' -Run $r
    Test-UserStateSurvived -Prefix 'NoBackup'
    Test-NoAefosInConfig -Prefix 'NoBackup'

    # The DLLs MUST stay: libvterm.dll is a load-time import of the still-linked
    # exe, so deleting it stops Windows from starting the IDE at all.
    $missing = @($OurDlls | Where-Object { -not (Test-Path -LiteralPath (Join-Path $StageLaz $_)) })
    Add-Check -Id 'NoBackup.DLLS-KEPT' -Ok ($missing.Count -eq 0) `
        -Detail $(if ($missing.Count) { "IDE-BREAKING: $($missing -join ', ') removed while lazarus.exe still imports them" } else { 'the three runtime DLLs were kept: the still-linked exe would not start without them' })

    $saysWhy = $r.Report -and ($r.Report -like '*still has Aefos compiled in*') -and ($r.Report -like '*Save and rebuild IDE*')
    Add-Check -Id 'NoBackup.REPORT-HONEST' -Ok ([bool]$saysWhy) `
        -Detail $(if ($saysWhy) { 'the report states the binary still carries Aefos and gives the one manual step' } else { 'the report does not say what is left or how to finish' })
    Add-Check -Id 'NoBackup.REPORT-VERDICT' -Ok ([bool]($r.Report -like '*verdict     : PARTIAL*')) -Detail 'verdict PARTIAL, not a green "migrated"'
}

# ===========================================================================
# SCENARIO: Legacy - an in-place install older than aefos-laz-install-state.json.
# Nothing recorded whose the DLLs were, or what the IDE preferences used to be.
# ===========================================================================
if ($Selected -contains 'Legacy') {
    Write-Head '-- SCENARIO Legacy: in-place install with NO aefos-laz-install-state.json --'
    Reset-ToInstalled
    Remove-Item -LiteralPath (Join-Path $StageLaz 'aefos-laz-install-state.json') -Force -ErrorAction SilentlyContinue
    # A genuinely old install never preserved the user's DLL either - it
    # overwrote it. Remove the .bak so the fixture is honest about that loss.
    foreach ($b in @(Get-ChildItem -LiteralPath $StageLaz -Filter '*.aefos-preexisting-*.bak' -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $b.FullName -Force
    }
    # An old install also forced three keys into the user's environmentoptions.xml
    # and recorded nothing about their previous values.
    $envPath = Join-Path $StagePcp 'environmentoptions.xml'
    [xml]$envDoc = Get-Content -LiteralPath $envPath -Raw
    $planted = 0
    foreach ($probe in @(
        @{ XPath = '//DebuggerOptions/ShowStopMessage';             Value = 'False' },
        @{ XPath = '//DebuggerOptions/DebuggerShowExitCodeMessage'; Value = 'False' },
        @{ XPath = '//CheckDiskChangesWithLoading';                 Value = 'True'  })) {
        $leaf = $envDoc.SelectSingleNode($probe.XPath)
        if ($leaf) { $leaf.SetAttribute('Value', $probe.Value); $planted++ }
    }
    $envDoc.Save($envPath)
    if ($planted -lt 3) {
        Add-Skip -Id 'Legacy.FIXTURE' -Why "lazbuild's rewrite of environmentoptions.xml did not keep all three keys ($planted/3 planted); the preference checks below judge only what survived"
    }

    $r = Invoke-Migration -Name 'legacy'
    $Run['Legacy'] = $r
    Add-Check -Id 'Legacy.EXIT' -Ok ($r.Exit -eq 0) -Detail ("migration exit {0}" -f $r.Exit)
    Test-ExeIsStock -Prefix 'Legacy'
    Test-UserStateSurvived -Prefix 'Legacy'
    Test-NoAefosInConfig -Prefix 'Legacy'
    Test-NoRebuild -Prefix 'Legacy' -Run $r
    # No Expected here: with no install-state file the shipped engine falls back
    # to its legacy behaviour and DELETES all three DLLs by name - including the
    # one that had overwritten the user's own copy. That loss is real and the
    # report has to own it (see Legacy.PREFS-DISCLOSED's sibling in the report).
    Test-NoAefosFilesLeft -Prefix 'Legacy'

    # What CANNOT come back must be SAID, not silently swallowed.
    $saysPrefs = $r.Report -and ($r.Report -like '*ShowStopMessage*') -and ($r.Report -like '*LEFT ALONE*')
    Add-Check -Id 'Legacy.PREFS-DISCLOSED' -Ok ([bool]$saysPrefs) `
        -Detail $(if ($saysPrefs) { 'the report names the three IDE preferences it could not restore and says why' } else { 'the report is silent about the preferences an old install changed' })

    # And they must be LEFT, not reset to a value we invented.
    [xml]$envAfter = Get-Content -LiteralPath (Join-Path $StagePcp 'environmentoptions.xml') -Raw
    $stillForced = ($envAfter.SelectSingleNode('//DebuggerOptions/ShowStopMessage').GetAttribute('Value') -eq 'False')
    Add-Check -Id 'Legacy.PREFS-NOT-INVENTED' -Ok $stillForced `
        -Detail $(if ($stillForced) { 'the preferences were left as they are (no default of our invention was written)' } else { 'a default was invented and written into the user config' })
}

# ===========================================================================
# SCENARIO: OrphanBak - the state file is gone but the user's displaced DLL is
# still parked under our .bak name. HIS file is the one in limbo.
# ===========================================================================
if ($Selected -contains 'OrphanBak') {
    Write-Head '-- SCENARIO OrphanBak: state file gone, the user displaced DLL still parked --'
    Reset-ToInstalled
    Remove-Item -LiteralPath (Join-Path $StageLaz 'aefos-laz-install-state.json') -Force -ErrorAction SilentlyContinue
    $bak = @(Get-ChildItem -LiteralPath $StageLaz -Filter '*.aefos-preexisting-*.bak' -ErrorAction SilentlyContinue)
    if ($bak.Count -eq 0) {
        Add-Skip -Id 'OrphanBak' -Why 'the install did not displace a DLL in this stage, so there is no orphan to test'
    } else {
        $bakSha = Get-Sha256 -Path $bak[0].FullName
        $r = Invoke-Migration -Name 'orphanbak'
        $Run['OrphanBak'] = $r
        Test-ExeIsStock -Prefix 'OrphanBak'
        Test-NoRebuild -Prefix 'OrphanBak' -Run $r
        $stillThere = @(Get-ChildItem -LiteralPath $StageLaz -Filter '*.aefos-preexisting-*.bak' -ErrorAction SilentlyContinue)
        $intact = ($stillThere.Count -gt 0) -and ((Get-Sha256 -Path $stillThere[0].FullName) -eq $bakSha)
        Add-Check -Id 'OrphanBak.USER-DLL-INTACT' -Ok $intact `
            -Detail $(if ($intact) { "the user's displaced DLL was not deleted (its bytes are untouched)" } else { "the user's displaced DLL was deleted or altered" })
        $named = $r.Report -and ($r.Report -like '*is still parked as*')
        Add-Check -Id 'OrphanBak.REPORTED' -Ok ([bool]$named) `
            -Detail $(if ($named) { 'the report names the parked file and tells him to rename it back' } else { "the report does not mention the user's parked DLL" })
        Add-Check -Id 'OrphanBak.EXIT' -Ok ($r.Exit -eq 3) -Detail ("migration exit {0} (3 = something only the user can finish)" -f $r.Exit)
    }
}

# ===========================================================================
# RESUME SCENARIOS.
#
# HONESTY NOTE: these simulate the interrupted STATE, not a physical power cut.
# Killing the engine mid-copy would be racy and would prove nothing repeatable.
# The states below are the ones a crash can actually leave, derived from the
# shipped engine's write order (aefos-laz-uninstall.ps1: restore exe :283,
# delete backup :284, edit links :314, edit install list :351, DLLs :587,
# delete state file :590).
# ===========================================================================
if ($Selected -contains 'ResumeStaged') {
    Write-Head '-- SCENARIO ResumeStaged: interrupted AFTER the safeguard, BEFORE the undo --'
    Reset-ToInstalled
    $homeDir = Join-Path $HomesRoot 'resumestaged'
    if (Test-Path -LiteralPath $homeDir) { Remove-Item -LiteralPath $homeDir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path (Join-Path $homeDir 'migration') | Out-Null
    $backup = @(Get-ChildItem -LiteralPath $StageLaz -Filter 'lazarus-aefos-backup-*.exe')[0]
    Copy-Item -LiteralPath $backup.FullName -Destination (Join-Path $homeDir ('migration\' + $backup.Name)) -Force
    @{ schema = 1; phase = 'safeguard'; attempts = 1; lazarusDir = $StageLaz; pcp = $StagePcp
       exeSha256AtStart = (Get-Sha256 -Path $StageLazExe); stockBackupName = $backup.Name
       stockSha256 = (Get-Sha256 -Path $backup.FullName)
       safeguardPath = (Join-Path $homeDir ('migration\' + $backup.Name)) } |
        ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $homeDir 'migration-state.json') -Encoding UTF8

    $r = Invoke-Migration -Name 'resumestaged'
    Add-Check -Id 'ResumeStaged.EXIT' -Ok ($r.Exit -eq 0) -Detail ("migration exit {0}" -f $r.Exit)
    Add-Check -Id 'ResumeStaged.SAW-RESUME' -Ok ([bool]($r.Text -like '*RESUMING an interrupted migration*')) -Detail 'the engine recognised the interrupted attempt'
    Test-ExeIsStock -Prefix 'ResumeStaged'
    Test-UserStateSurvived -Prefix 'ResumeStaged'
    Test-NoAefosInConfig -Prefix 'ResumeStaged'
    Test-NoRebuild -Prefix 'ResumeStaged' -Run $r
    Test-NoAefosFilesLeft -Prefix 'ResumeStaged' -Expected @('sqlite3.dll')
}

if ($Selected -contains 'ResumeConsumed') {
    Write-Head '-- SCENARIO ResumeConsumed: interrupted AFTER the exe was restored and the backup consumed --'
    Reset-ToInstalled
    $homeDir = Join-Path $HomesRoot 'resumeconsumed'
    if (Test-Path -LiteralPath $homeDir) { Remove-Item -LiteralPath $homeDir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path (Join-Path $homeDir 'migration') | Out-Null
    $backup = @(Get-ChildItem -LiteralPath $StageLaz -Filter 'lazarus-aefos-backup-*.exe')[0]
    $aefosExeSha = Get-Sha256 -Path $StageLazExe
    Copy-Item -LiteralPath $backup.FullName -Destination (Join-Path $homeDir ('migration\' + $backup.Name)) -Force
    # This IS the state the shipped engine cannot recover from on its own: exe
    # already stock, backup already deleted, everything else still ours.
    Copy-Item -LiteralPath $backup.FullName -Destination $StageLazExe -Force
    Remove-Item -LiteralPath $backup.FullName -Force
    @{ schema = 1; phase = 'revert'; attempts = 1; lazarusDir = $StageLaz; pcp = $StagePcp
       exeSha256AtStart = $aefosExeSha; stockBackupName = $backup.Name
       stockSha256 = (Get-Sha256 -Path $StageLazExe)
       safeguardPath = (Join-Path $homeDir ('migration\' + $backup.Name)) } |
        ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $homeDir 'migration-state.json') -Encoding UTF8

    $r = Invoke-Migration -Name 'resumeconsumed'
    Add-Check -Id 'ResumeConsumed.EXIT' -Ok ($r.Exit -eq 0) -Detail ("migration exit {0} (the shipped engine ALONE would report 'could not restore' here)" -f $r.Exit)
    Test-ExeIsStock -Prefix 'ResumeConsumed'
    Test-UserStateSurvived -Prefix 'ResumeConsumed'
    Test-NoAefosInConfig -Prefix 'ResumeConsumed'
    Test-NoRebuild -Prefix 'ResumeConsumed' -Run $r
    Test-NoAefosFilesLeft -Prefix 'ResumeConsumed' -Expected @('sqlite3.dll')
    $foreignNow = Join-Path $StageLaz 'sqlite3.dll'
    $ok = (Test-Path -LiteralPath $foreignNow) -and ((Get-Sha256 -Path $foreignNow) -eq $ForeignSha)
    Add-Check -Id 'ResumeConsumed.USER-SQLITE' -Ok $ok `
        -Detail $(if ($ok) { "the user's own sqlite3.dll came back byte-exact even on the resumed path" } else { "the resumed path did not give the user's sqlite3.dll back" })
}

if ($Selected -contains 'ResumeNoJournal') {
    # WHY THIS ONE USES A SYNTHETIC TREE INSTEAD OF THE STAGE.
    #
    # With the journal gone, the only evidence that the exe on disk is already
    # the user's stock binary is that it does NOT contain 'Aefos.Lazarus.IDE'.
    # The disposable Lazarus this gate clones had Aefos installed at some point,
    # so its "stock" baseline carries the string too (the same reason
    # EXE-NO-AEFOS is skipped everywhere above). On that stage the scenario
    # cannot be told apart from NoBackup - the engine correctly refuses to
    # assume, leaves the binary alone and reports PARTIAL, which NoBackup
    # already proves.
    #
    # So the completion path is proven where it CAN be proven: a small synthetic
    # Lazarus whose lazarus.exe is verifiably Aefos-free, carrying exactly the
    # residue an interrupted migration leaves (install-state file, our package
    # link, our install-list entry, our three DLLs, our build log). The shipped
    # uninstall engine is the real one; only the IDE is a stub, and nothing in
    # this path compiles anything.
    Write-Head '-- SCENARIO ResumeNoJournal: interrupted, journal LOST, exe already Aefos-free --'
    $synRoot = Join-Path $StageRoot 'syn'
    if (Test-Path -LiteralPath $synRoot) { Remove-Item -LiteralPath $synRoot -Recurse -Force }
    $synLaz = Join-Path $synRoot 'lazarus'
    $synPcp = Join-Path $synRoot 'pcp'
    New-Item -ItemType Directory -Force -Path $synLaz, $synPcp | Out-Null
    Set-Content -LiteralPath (Join-Path $synLaz 'lazarus.exe')  -Value 'stock lazarus binary, no package string here' -Encoding Ascii
    Set-Content -LiteralPath (Join-Path $synLaz 'lazbuild.exe') -Value 'stock lazbuild' -Encoding Ascii
    Set-Content -LiteralPath (Join-Path $synLaz 'aefos-laz-buildide.log') -Value 'our transcript' -Encoding Ascii
    $synStockSha = Get-Sha256 -Path (Join-Path $synLaz 'lazarus.exe')
    $dllRecords = @()
    foreach ($d in $OurDlls) {
        $p = Join-Path $synLaz $d
        Set-Content -LiteralPath $p -Value "our $d" -Encoding Ascii
        $dllRecords += @{ name = $d; preexisting = $false; backup = $null; ourSha256 = (Get-Sha256 -Path $p) }
    }
    @{ schema = 1; lazarusDir = $synLaz; pcp = $synPcp; dlls = $dllRecords; idePrefs = @() } |
        ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $synLaz 'aefos-laz-install-state.json') -Encoding UTF8

    $synLinks = @"
<?xml version="1.0" encoding="UTF-8"?>
<CONFIG>
  <UserPkgLinks Version="3" Count="2">
    <Item1><Name Value="rxtools"/><Version Major="1"/><Filename Value="$StageThird\rxtools\rxtools.lpk"/></Item1>
    <Item2><Name Value="$PkgName"/><Version Major="1"/><Filename Value="$RepoRoot\packages\Lazarus\Aefos.Lazarus.IDE.lpk"/></Item2>
  </UserPkgLinks>
</CONFIG>
"@
    [System.IO.File]::WriteAllText((Join-Path $synPcp 'packagefiles.xml'), $synLinks, (New-Object System.Text.UTF8Encoding($false)))
    $synMisc = @"
<?xml version="1.0" encoding="UTF-8"?>
<CONFIG>
  <MiscellaneousOptions>
    <BuildLazarusOptions>
      <StaticAutoInstallPackages Count="2">
        <Item1 Value="rxtools"/>
        <Item2 Value="$PkgName"/>
      </StaticAutoInstallPackages>
    </BuildLazarusOptions>
  </MiscellaneousOptions>
</CONFIG>
"@
    [System.IO.File]::WriteAllText((Join-Path $synPcp 'miscellaneousoptions.xml'), $synMisc, (New-Object System.Text.UTF8Encoding($false)))
    Copy-Item -LiteralPath (Join-Path $SnapStock 'pcp\environmentoptions.xml') -Destination $synPcp -Force

    $homeDir = Join-Path $HomesRoot 'resumenojournal'
    if (Test-Path -LiteralPath $homeDir) { Remove-Item -LiteralPath $homeDir -Recurse -Force }
    $synLog = Join-Path $StageMeta 'migrate-resumenojournal.log'
    & $PowerShellHost -NoProfile -ExecutionPolicy Bypass -File $MigrateEngine `
        -LazarusDir $synLaz -Pcp $synPcp -AefosHome $homeDir -UninstallEngine $UninstallEngine *>&1 |
        Tee-Object -FilePath $synLog | Out-Null
    $synExit = $LASTEXITCODE
    $synText = Get-Content -LiteralPath $synLog -Raw -ErrorAction SilentlyContinue

    Add-Check -Id 'ResumeNoJournal.EXIT' -Ok ($synExit -eq 0) -Detail ("migration exit {0} (recovered from disk evidence alone, no journal)" -f $synExit)
    Add-Check -Id 'ResumeNoJournal.EXE-UNTOUCHED' -Ok ((Get-Sha256 -Path (Join-Path $synLaz 'lazarus.exe')) -eq $synStockSha) `
        -Detail 'the already-stock binary was not altered while the rest was cleaned up'
    $synLinkNames = @(Get-ListNames -Path (Join-Path $synPcp 'packagefiles.xml') -XPath '//UserPkgLinks' -FromNameChild)
    $synListNames = @(Get-ListNames -Path (Join-Path $synPcp 'miscellaneousoptions.xml') -XPath '//StaticAutoInstallPackages')
    Add-Check -Id 'ResumeNoJournal.CFG-NOAEFOS' -Ok (($synLinkNames -notcontains $PkgName) -and ($synListNames -notcontains $PkgName)) `
        -Detail 'our link and our install-list entry are gone'
    Add-Check -Id 'ResumeNoJournal.USER-KEPT' -Ok (($synLinkNames -contains 'rxtools') -and ($synListNames -contains 'rxtools')) `
        -Detail "the user's own package survived in both lists"
    $synLeft = @()
    foreach ($f in @(Get-ChildItem -LiteralPath $synLaz -File)) {
        if ($f.Name -like 'aefos-laz-*' -or $f.Name -like 'AEFOS-*' -or ($OurDlls -contains $f.Name) -or $f.Name -like 'lazarus-aefos-backup-*') { $synLeft += $f.Name }
    }
    Add-Check -Id 'ResumeNoJournal.NO-RESIDUE' -Ok ($synLeft.Count -eq 0) `
        -Detail $(if ($synLeft.Count) { "left behind: $($synLeft -join ', ')" } else { 'install-state file, build log and all three DLLs cleaned up' })
    $synHits = @()
    foreach ($needle in @('build-ide', 'Rebuilding lazarus.exe')) { if ($synText -like ('*' + $needle + '*')) { $synHits += $needle } }
    Add-Check -Id 'ResumeNoJournal.NO-REBUILD' -Ok ($synHits.Count -eq 0) -Detail 'no rebuild was attempted on the resumed path either'
}

# ===========================================================================
# SCENARIO: Refuse - the machine is not what the journal describes and there is
# no stock copy left. Guessing here means overwriting work that is not ours.
# ===========================================================================
if ($Selected -contains 'Refuse') {
    Write-Head '-- SCENARIO Refuse: resumed machine whose exe is neither ours nor stock, nothing left to restore --'
    Reset-ToInstalled
    foreach ($b in @(Get-ChildItem -LiteralPath $StageLaz -Filter 'lazarus-aefos-backup-*.exe')) { Remove-Item -LiteralPath $b.FullName -Force }
    $homeDir = Join-Path $HomesRoot 'refuse'
    if (Test-Path -LiteralPath $homeDir) { Remove-Item -LiteralPath $homeDir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $homeDir | Out-Null
    @{ schema = 1; phase = 'revert'; attempts = 1; lazarusDir = $StageLaz; pcp = $StagePcp
       exeSha256AtStart = ('A' * 64); stockBackupName = 'lazarus-aefos-backup-19700101-000000.exe'
       stockSha256 = ('B' * 64) } |
        ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $homeDir 'migration-state.json') -Encoding UTF8

    $before = Get-RootFingerprint -LazDir $StageLaz -PcpDir $StagePcp
    $r = Invoke-Migration -Name 'refuse'
    $after = Get-RootFingerprint -LazDir $StageLaz -PcpDir $StagePcp
    Add-Check -Id 'Refuse.EXIT' -Ok ($r.Exit -eq 4) -Detail ("migration exit {0} (4 = refused, nothing changed)" -f $r.Exit)
    $changed = @()
    foreach ($k in $before.Keys) { if (-not $after.ContainsKey($k)) { $changed += "lost $k" } elseif ($after[$k] -ne $before[$k]) { $changed += "changed $k" } }
    foreach ($k in $after.Keys)  { if (-not $before.ContainsKey($k)) { $changed += "added $k" } }
    Add-Check -Id 'Refuse.NO-WRITE' -Ok ($changed.Count -eq 0) `
        -Detail $(if ($changed.Count) { "it wrote anyway: $($changed -join '; ')" } else { 'not one byte was changed in the Lazarus folder or the pcp' })
    Test-NoRebuild -Prefix 'Refuse' -Run $r
    Add-Check -Id 'Refuse.EXPLAINS' -Ok ([bool]($r.Text -like '*STOPPING: this machine is not in a state this migration can reason about*')) `
        -Detail 'it says what it could not reconcile instead of guessing'
}

# ===========================================================================
# SCENARIO: UserSwapped - the user replaced one of our DLLs after the install.
# It is his file now; the same rule the engines apply to a preference he changed.
# ===========================================================================
if ($Selected -contains 'UserSwapped') {
    Write-Head '-- SCENARIO UserSwapped: the user replaced one of our DLLs after the install --'
    Reset-ToInstalled
    $victim = Join-Path $StageLaz 'libvterm.dll'
    $bytes = New-Object byte[] 4096
    (New-Object System.Random(777)).NextBytes($bytes)
    [System.IO.File]::WriteAllBytes($victim, $bytes)
    $victimSha = Get-Sha256 -Path $victim

    $r = Invoke-Migration -Name 'userswapped'
    Test-ExeIsStock -Prefix 'UserSwapped'
    Test-NoRebuild -Prefix 'UserSwapped' -Run $r
    $kept = (Test-Path -LiteralPath $victim) -and ((Get-Sha256 -Path $victim) -eq $victimSha)
    Add-Check -Id 'UserSwapped.KEPT' -Ok $kept `
        -Detail $(if ($kept) { "the DLL the user swapped in was left untouched (it is no longer the copy we installed)" } else { "the user's replacement DLL was deleted or overwritten" })
}

# ===========================================================================
# SCENARIO: VersionMismatch - THE MAINTAINER'S OWN MACHINE, 2026-07-27.
#
# The migration did everything right: verdict MIGRATED, our name off his install
# list, his lazarus.exe back byte-exact. Then he opened Lazarus and got
#
#     Downgrade configuration -- Welcome to Lazarus 2.2.6. There is already a
#     configuration from version 4.8 ... will be downgraded/converted.
#
# because the backup the in-place install took captured a 2.2.6 binary from 2023
# sitting in a tree that is now 4.8. Confirming that prompt DeleteDirectory's his
# <pcp>\bin and <pcp>\units (ide\main.pp:1373-1378). The two numbers were both in
# the engine's hands and it said nothing.
#
# "Restore exactly what was there" can hand a user back a state that was already
# broken; the fixture here is that exact shape, and what is asserted is that the
# restore stays byte-exact AND that the consequence is stated before he opens the
# IDE. Nothing is "repaired": the mismatch is inherited, and inventing a version
# for someone else's binary is the one thing worse than the prompt.
# ===========================================================================
if ($Selected -contains 'VersionMismatch') {
    Write-Head '-- SCENARIO VersionMismatch: the stock backup is an OLDER Lazarus than his tree --'
    Reset-ToInstalled
    $backups = @(Get-ChildItem -LiteralPath $StageLaz -Filter 'lazarus-aefos-backup-*.exe')
    if ($backups.Count -eq 0) {
        Add-Skip -Id 'VersionMismatch' -Why 'no stock backup in this stage, so there is nothing to restamp'
    } else {
        $backupPath = $backups[0].FullName
        $stampedBlocks = Set-PeFixedFileVersion -Path $backupPath -Major 2 -Minor 2 -Revision 6
        $fixtureVer = Get-PeFixedFileVersionText -Path $backupPath
        if (($stampedBlocks -eq 0) -or ($fixtureVer -ne '2.2.6.0')) {
            Add-Skip -Id 'VersionMismatch.FIXTURE' -Why ("the staged backup could not be restamped to 2.2.6 (blocks={0}, reads '{1}'); the scenario would prove nothing" -f $stampedBlocks, $fixtureVer)
        } else {
            # The date is evidence too: the backup is OLDER than the tree it was
            # taken in, which is what the report has to explain to him.
            (Get-Item -LiteralPath $backupPath).LastWriteTime = [DateTime]::Parse('2023-05-14T10:22:00', [System.Globalization.CultureInfo]::InvariantCulture)
            $backupSha = Get-Sha256 -Path $backupPath
            $cfgVerBefore = ''
            [xml]$envBefore = Get-Content -LiteralPath (Join-Path $StagePcp 'environmentoptions.xml') -Raw
            $verNode = $envBefore.SelectSingleNode('/CONFIG/EnvironmentOptions/Version')
            if ($verNode) { $cfgVerBefore = $verNode.GetAttribute('Lazarus') }
            $treeVer = ((Get-Content -LiteralPath (Join-Path $StageLaz 'ide\packages\ideconfig\version.inc') -Raw).Trim() -replace "'", '').Trim()
            Write-Ok ("fixture: backup restamped 2.2.6 (dated 2023-05-14), tree is {0}, his config says {1}" -f $treeVer, $cfgVerBefore)

            $r = Invoke-Migration -Name 'versionmismatch'
            $Run['VersionMismatch'] = $r

            # (a) STILL BYTE-EXACT. The warning must never become an excuse to hand
            #     back something other than what was stored.
            $nowSha = Get-Sha256 -Path $StageLazExe
            Add-Check -Id 'VersionMismatch.EXE-RESTORED' -Ok ($nowSha -eq $backupSha) `
                -Detail $(if ($nowSha -eq $backupSha) { 'lazarus.exe is byte-exact the stored backup, older version and all' } else { 'the restored lazarus.exe does not match the stored backup' })
            Add-Check -Id 'VersionMismatch.EXE-NOT-RESTAMPED' -Ok ((Get-PeFixedFileVersionText -Path $StageLazExe) -eq '2.2.6.0') `
                -Detail 'the version inside his binary was left exactly as it was (nothing was "fixed" for him)'

            # (b) IT SAYS SO, and says it where he will see it.
            $rep = $r.Report
            # The exact sentences the engine prints. They are ENGLISH now (the
            # warning shipped bilingual and was converted - CLAUDE.md: nothing
            # user-facing in Aefos is written in Portuguese), and this gate is
            # where a language change would otherwise pass while measuring a
            # string that no longer exists.
            $saysAll = $rep -and
                       ($rep -like '*WARNING - THE NEXT TIME YOU OPEN YOUR LAZARUS IT WILL ASK TO CONVERT THE CONFIGURATION*') -and
                       ($rep -like '*DO NOT CLICK DOWNGRADE / CONVERT*') -and
                       ($rep -like '*2.2.6*')
            Add-Check -Id 'VersionMismatch.WARNED' -Ok ([bool]$saysAll) `
                -Detail $(if ($saysAll) { 'the report warns, names the version it handed back, and says not to accept the downgrade' } else { 'the report does not warn about the version mismatch' })
            $saysNumbers = $rep -and ($rep -like ('*' + $treeVer + '*')) -and ($rep -like '*version.inc*') -and ($rep -like '*environmentoptions.xml*')
            Add-Check -Id 'VersionMismatch.SHOWS-TRIANGLE' -Ok ([bool]$saysNumbers) `
                -Detail $(if ($saysNumbers) { "all three numbers are shown with the file each came from (binary / tree $treeVer / his config)" } else { 'the report does not show where the three versions came from' })
            $saysWhy = $rep -and ($rep -like '*PREDATES the update of your Lazarus*') -and ($rep -like '*bin and units folders*')
            Add-Check -Id 'VersionMismatch.EXPLAINS' -Ok ([bool]$saysWhy) `
                -Detail $(if ($saysWhy) { 'it says why (the backup predates his Lazarus update) and what accepting the prompt destroys' } else { 'it warns without saying why, or without saying what the prompt destroys' })
            $saysFix = $rep -and ($rep -like '*--build-ide=*') -and ($rep -like ('*' + $StagePcp + '*'))
            Add-Check -Id 'VersionMismatch.GIVES-FIX' -Ok ([bool]$saysFix) `
                -Detail $(if ($saysFix) { 'it prints the one command that puts binary, tree and config back in step, with HIS paths in it' } else { 'it does not give him the command that fixes it' })
            $whyRan = if ($rep) { $rep.IndexOf('WHY THIS RAN') } else { -1 }
            $warnAt = if ($rep) { $rep.IndexOf('WARNING - THE NEXT TIME YOU OPEN') } else { -1 }
            $firstOk = ($warnAt -ge 0) -and ($whyRan -gt $warnAt)
            Add-Check -Id 'VersionMismatch.REPORT-FIRST' -Ok $firstOk `
                -Detail $(if ($firstOk) { 'the warning is at the TOP of the report, not in an appendix under the history' } else { "the warning is not above 'WHY THIS RAN' (warning at $warnAt, history at $whyRan)" })
            $onConsole = [bool]($r.Text -like '*DO NOT CLICK DOWNGRADE / CONVERT*')
            Add-Check -Id 'VersionMismatch.ON-CONSOLE' -Ok $onConsole `
                -Detail $(if ($onConsole) { 'the same warning is on the engine transcript, which is what setup captures into migration-setup.log' } else { 'the transcript setup captures into migration-setup.log does not carry the warning' })

            # (c) the installer is MADE to show it: exit 3 is the only channel it
            #     has for "continue, but put the report in front of him".
            Add-Check -Id 'VersionMismatch.EXIT' -Ok ($r.Exit -eq 3) `
                -Detail ("migration exit {0} (3 = the installer shows the report; 0 would finish silently, which is the bug)" -f $r.Exit)
            Add-Check -Id 'VersionMismatch.VERDICT' -Ok ([bool]($rep -like '*verdict     : MIGRATED*')) `
                -Detail 'the verdict is still MIGRATED - the undo DID complete, and the warning is about a consequence, not a failure'

            # Nothing of his was rewritten to make the numbers agree.
            [xml]$envAfter = Get-Content -LiteralPath (Join-Path $StagePcp 'environmentoptions.xml') -Raw
            $cfgVerAfter = ''
            $verNodeAfter = $envAfter.SelectSingleNode('/CONFIG/EnvironmentOptions/Version')
            if ($verNodeAfter) { $cfgVerAfter = $verNodeAfter.GetAttribute('Lazarus') }
            Add-Check -Id 'VersionMismatch.CONFIG-UNTOUCHED' -Ok ($cfgVerAfter -eq $cfgVerBefore) `
                -Detail $(if ($cfgVerAfter -eq $cfgVerBefore) { "his config version stamp was left alone ('$cfgVerAfter')" } else { "the engine rewrote his config version stamp ('$cfgVerBefore' -> '$cfgVerAfter') - inventing a version is exactly what it must not do" })

            Test-UserStateSurvived -Prefix 'VersionMismatch'
            Test-NoAefosInConfig -Prefix 'VersionMismatch'
            Test-NoRebuild -Prefix 'VersionMismatch' -Run $r
            Test-NoAefosFilesLeft -Prefix 'VersionMismatch' -Expected @('sqlite3.dll')

            # THE TWIN CHECK. The migration engine ships alone in {tmp} and cannot
            # dot-source scripts\aefos-laz-seed-pcp.ps1 (it is installed to {app},
            # which does not exist yet at migration time, and it carries a param()
            # block that would blank the migration's own -LazarusDir/-Pcp). So it
            # has its own reader for ide\packages\ideconfig\version.inc, and the
            # only honest way to hold a second copy is to prove the two agree:
            # the engine's reader is lifted straight out of its AST and run beside
            # Get-AefosLazarusTreeInfo, in a child process so the dot-source cannot
            # blank anything of this gate's.
            $twinFns = ''
            foreach ($fn in $Asts[$MigrateEngine].FindAll({
                    param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
                if (@('Get-AefosVersionParts', 'Get-AefosVersionText', 'Get-AefosTreeVersionText') -contains $fn.Name) {
                    $twinFns += $fn.Extent.Text + "`r`n"
                }
            }
            if ([string]::IsNullOrWhiteSpace($twinFns)) {
                Add-Check -Id 'VersionMismatch.TREEVER-TWIN' -Ok $false -Detail 'the engine no longer defines Get-AefosTreeVersionText, so its reader could not be compared with the shipped one'
            } else {
                $twinScript = Join-Path $StageMeta 'treever-twin.ps1'
                $twinBody = @"
param([string]`$TreeDir, [string]`$SeedEngine)
`$ErrorActionPreference = 'Stop'
. `$SeedEngine
$twinFns
Write-Output ((Get-AefosLazarusTreeInfo -LazarusDir `$TreeDir).Version)
Write-Output (Get-AefosTreeVersionText -LazDir `$TreeDir)
"@
                [System.IO.File]::WriteAllText($twinScript, $twinBody, (New-Object System.Text.UTF8Encoding($false)))
                $twinOut = @(& $PowerShellHost -NoProfile -ExecutionPolicy Bypass -File $twinScript `
                    -TreeDir $StageLaz -SeedEngine (Join-Path $RepoRoot 'scripts\aefos-laz-seed-pcp.ps1') 2>&1 |
                    ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
                $twinOk = ($twinOut.Count -eq 2) -and ($twinOut[0] -eq $twinOut[1]) -and ($twinOut[0] -eq $treeVer)
                Add-Check -Id 'VersionMismatch.TREEVER-TWIN' -Ok $twinOk `
                    -Detail $(if ($twinOk) { "the migration's own version reader and Get-AefosLazarusTreeInfo agree on this tree ('$($twinOut[0])')" } else { "the two readers disagree: $($twinOut -join ' | ')" })
            }
        }
    }
}

# ===========================================================================
# SCENARIO: CleanMachine - what runs on every NEW customer's machine. A
# migration that writes anything here is a migration that can damage a machine
# that never had us.
# ===========================================================================
if ($Selected -contains 'CleanMachine') {
    Write-Head '-- SCENARIO CleanMachine: no in-place install anywhere; the migration must be a pure no-op --'
    $cleanLaz = Join-Path $StageRoot 'clean\lazarus'
    $cleanPcp = Join-Path $StageRoot 'clean\pcp'
    if (Test-Path -LiteralPath (Join-Path $StageRoot 'clean')) { Remove-Item -LiteralPath (Join-Path $StageRoot 'clean') -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $cleanLaz, $cleanPcp | Out-Null
    # Stand-ins, not a real IDE: the migration must decide from EVIDENCE, and the
    # evidence here is "there is none".
    Set-Content -LiteralPath (Join-Path $cleanLaz 'lazarus.exe') -Value 'stock lazarus, no aefos here' -Encoding Ascii
    Set-Content -LiteralPath (Join-Path $cleanLaz 'lazbuild.exe') -Value 'stock lazbuild' -Encoding Ascii
    Copy-Item -LiteralPath (Join-Path $SnapStock 'pcp\packagefiles.xml') -Destination $cleanPcp -Force
    Copy-Item -LiteralPath (Join-Path $SnapStock 'pcp\environmentoptions.xml') -Destination $cleanPcp -Force
    Copy-Item -LiteralPath (Join-Path $SnapStock 'pcp\miscellaneousoptions.xml') -Destination $cleanPcp -Force

    $homeDir = Join-Path $HomesRoot 'clean'
    if (Test-Path -LiteralPath $homeDir) { Remove-Item -LiteralPath $homeDir -Recurse -Force }
    $before = Get-RootFingerprint -LazDir $cleanLaz -PcpDir $cleanPcp
    $log = Join-Path $StageMeta 'migrate-clean.log'
    & $PowerShellHost -NoProfile -ExecutionPolicy Bypass -File $MigrateEngine `
        -LazarusDir $cleanLaz -Pcp $cleanPcp -AefosHome $homeDir -UninstallEngine $UninstallEngine *>&1 |
        Tee-Object -FilePath $log | Out-Null
    $code = $LASTEXITCODE
    $after = Get-RootFingerprint -LazDir $cleanLaz -PcpDir $cleanPcp

    Add-Check -Id 'CleanMachine.EXIT' -Ok ($code -eq 0) -Detail ("migration exit {0} (0 = nothing to migrate)" -f $code)
    $changed = @()
    foreach ($k in $before.Keys) { if (-not $after.ContainsKey($k)) { $changed += "lost $k" } elseif ($after[$k] -ne $before[$k]) { $changed += "changed $k" } }
    foreach ($k in $after.Keys)  { if (-not $before.ContainsKey($k)) { $changed += "added $k" } }
    Add-Check -Id 'CleanMachine.NO-WRITE' -Ok ($changed.Count -eq 0) `
        -Detail $(if ($changed.Count) { "it wrote into a machine that never had us: $($changed -join '; ')" } else { 'not one byte written into the Lazarus folder or the pcp' })
    Add-Check -Id 'CleanMachine.NO-HOME' -Ok (-not (Test-Path -LiteralPath $homeDir)) `
        -Detail $(if (Test-Path -LiteralPath $homeDir) { 'it created its own folder anyway' } else { 'it did not even create its own folder' })
}

# ===========================================================================
# SCENARIO: Sabotage - a gate that never fails is not a gate. Each injection is
# applied to a migrated machine and the SAME detector is re-run; every check
# below is expected to FAIL, and a PASS here is the defect.
# ===========================================================================
if ($Selected -contains 'Sabotage') {
    Write-Head '-- SCENARIO Sabotage: inject damage into a migrated machine; the detector MUST fail --'

    # (a) an Aefos link left behind in the user's config
    Reset-ToInstalled
    $r = Invoke-Migration -Name 'sab-a'
    [xml]$sabDoc = Get-Content -LiteralPath $StageLinks -Raw
    $list = $sabDoc.SelectSingleNode('//UserPkgLinks')
    $item = $sabDoc.CreateElement('Item' + (@($list.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element }).Count + 1))
    $nameEl = $sabDoc.CreateElement('Name'); $nameEl.SetAttribute('Value', $PkgName); [void]$item.AppendChild($nameEl)
    [void]$list.AppendChild($item)
    $list.SetAttribute('Count', [string](@($list.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element }).Count))
    $sabDoc.Save($StageLinks)
    Write-Warn '  injected: an Aefos package link back into packagefiles.xml'
    $links = @(Get-ListNames -Path $StageLinks -XPath '//UserPkgLinks' -FromNameChild)
    Add-Check -Id 'Sabotage.CFG-NOAEFOS' -Ok ($links -notcontains $PkgName) -ExpectFail `
        -Detail 'the "no Aefos left in the config" check fires when an Aefos link is put back'

    # (b) lazarus.exe not byte-exact
    Reset-ToInstalled
    $r = Invoke-Migration -Name 'sab-b'
    $fs = [System.IO.File]::Open($StageLazExe, 'Append', 'Write'); $fs.WriteByte(0); $fs.Close()
    Write-Warn '  injected: one byte appended to the restored lazarus.exe'
    Add-Check -Id 'Sabotage.EXE-RESTORED' -Ok ((Get-Sha256 -Path $StageLazExe) -eq $StockExeSha) -ExpectFail `
        -Detail 'the byte-exact restore check fires on a single appended byte'

    # (c) one of the USER'S package links dropped - the field bug
    Reset-ToInstalled
    $r = Invoke-Migration -Name 'sab-c'
    [xml]$sabDoc2 = Get-Content -LiteralPath $StageLinks -Raw
    $list2 = $sabDoc2.SelectSingleNode('//UserPkgLinks')
    $items2 = @($list2.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element })
    if ($items2.Count -gt 0) { [void]$list2.RemoveChild($items2[0]); $sabDoc2.Save($StageLinks) }
    Write-Warn "  injected: one of the USER'S package links removed"
    $links3 = @(Get-ListNames -Path $StageLinks -XPath '//UserPkgLinks' -FromNameChild)
    $lost = @($ThirdPartyPkgs | Where-Object { $links3 -notcontains $_ })
    Add-Check -Id 'Sabotage.USER-LINKS' -Ok ($lost.Count -eq 0) -ExpectFail `
        -Detail 'the "the user keeps his packages" check fires when one of his links disappears'

    # (d) evidence of an IDE rebuild in the transcript
    $fake = [pscustomobject]@{ Exit = 0; Home = ''; Log = ''; Text = 'some output ... lazbuild.exe --build-ide= ... done'; Report = '' }
    $hits = @()
    foreach ($needle in @('build-ide', 'lazbuild.exe')) { if ($fake.Text -like ('*' + $needle + '*')) { $hits += $needle } }
    Add-Check -Id 'Sabotage.NO-REBUILD' -Ok ($hits.Count -eq 0) -ExpectFail `
        -Detail 'the "no IDE rebuild happened" check fires when a rebuild appears in the transcript'

    # (e) a file of ours left in the user's Lazarus folder
    Reset-ToInstalled
    $r = Invoke-Migration -Name 'sab-e'
    Set-Content -LiteralPath (Join-Path $StageLaz 'aefos-laz-orphan.log') -Value 'left behind' -Encoding Ascii
    Write-Warn '  injected: a stray aefos-laz-orphan.log beside lazarus.exe'
    $left = @(Get-ChildItem -LiteralPath $StageLaz -File | Where-Object { $_.Name -like 'aefos-laz-*' })
    Add-Check -Id 'Sabotage.NO-RESIDUE' -Ok ($left.Count -eq 0) -ExpectFail `
        -Detail 'the "nothing of ours left behind" check fires on a stray file of ours'

    # (f) THE DOWNGRADE WARNING TAKEN OUT OF THE ENGINE ITSELF.
    #
    # Every injection above damages an ARTIFACT. This one damages the PRODUCT: a
    # copy of the migration engine whose version detector is disabled at source
    # (one line - the read of the version inside the restored binary), run against
    # exactly the fixture the VersionMismatch scenario uses. A migration that goes
    # back to finishing quietly on that machine is the defect the maintainer hit on
    # 2026-07-27, so the checks below are expected to FAIL, and a PASS is the bug.
    Reset-ToInstalled
    $sabBackups = @(Get-ChildItem -LiteralPath $StageLaz -Filter 'lazarus-aefos-backup-*.exe')
    $sabStamped = 0
    if ($sabBackups.Count -gt 0) { $sabStamped = Set-PeFixedFileVersion -Path $sabBackups[0].FullName -Major 2 -Minor 2 -Revision 6 }
    if ($sabStamped -eq 0) {
        Add-Skip -Id 'Sabotage.VERSION-WARNING' -Why 'the 2.2.6 fixture could not be built here either; see VersionMismatch.FIXTURE'
    } else {
        $engineText = [System.IO.File]::ReadAllText($MigrateEngine)
        $blindText = $engineText.Replace('    $exeVersion = Get-AefosExeVersionText -Path $ExePath', "    `$exeVersion = ''   # NEUTERED BY THE GATE")
        $blindEngine = Join-Path $StageMeta 'migrate-blind.ps1'
        [System.IO.File]::WriteAllText($blindEngine, $blindText, (New-Object System.Text.UTF8Encoding($false)))
        $blindErrors = $null
        $blindTokens = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($blindEngine, [ref]$blindTokens, [ref]$blindErrors)
        # Not inverted: a neutering that did not apply, or that broke the file,
        # would make the two inverted checks below pass for the wrong reason.
        Add-Check -Id 'Sabotage.INJECTION-APPLIED' -Ok (($blindText -ne $engineText) -and (@($blindErrors).Count -eq 0)) `
            -Detail 'the fault-injected copy of the engine differs from the real one and still parses'

        $blindHome = Join-Path $HomesRoot 'sab-f'
        if (Test-Path -LiteralPath $blindHome) { Remove-Item -LiteralPath $blindHome -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $blindHome | Out-Null
        $blindLog = Join-Path $StageMeta 'migrate-sab-f.log'
        & $PowerShellHost -NoProfile -ExecutionPolicy Bypass -File $blindEngine `
            -LazarusDir $StageLaz -Pcp $StagePcp -AefosHome $blindHome -UninstallEngine $UninstallEngine *>&1 |
            Tee-Object -FilePath $blindLog | Out-Null
        $blindExit = $LASTEXITCODE
        $blindReport = Get-Content -LiteralPath (Join-Path $blindHome 'migration-report.txt') -Raw -ErrorAction SilentlyContinue
        Write-Warn '  injected: the engine can no longer read the version inside the binary it restored'
        Add-Check -Id 'Sabotage.VERSION-WARNING' -Ok ([bool]($blindReport -like '*DO NOT CLICK DOWNGRADE / CONVERT*')) -ExpectFail `
            -Detail 'the "it warns about the downgrade prompt" check fires when the detection is removed from the engine'
        Add-Check -Id 'Sabotage.VERSION-EXIT' -Ok ($blindExit -eq 3) -ExpectFail `
            -Detail ("the 'the installer is made to show the report' check fires when the engine goes quiet again (it exited {0})" -f $blindExit)
    }
}

# ===========================================================================
# GUARDS
# ===========================================================================
Write-Head '-- Guard: the real machine --'
$touched = @()
foreach ($f in $GuardFiles) {
    if (-not (Test-Path -LiteralPath $f)) { $touched += ("deleted " + $f); continue }
    if ((Get-Sha256 -Path $f) -ne $GuardBefore[$f]) { $touched += ("modified " + $f) }
}
Add-Check -Id 'REALIDE-UNTOUCHED' -Ok ($touched.Count -eq 0) `
    -Detail $(if ($touched.Count) { ($touched -join '; ') } else { ("{0} real-IDE and shared-brain file(s) verified unchanged (%APPDATA%\Aefos is co-owned with the RAD Studio edition)" -f $GuardFiles.Count) })
Add-Check -Id 'REALHOME-UNTOUCHED' -Ok ((Test-Path -LiteralPath $RealIsolatedHome) -eq $RealIsolatedHomeExisted) `
    -Detail 'the real %LOCALAPPDATA%\Aefos\lazarus was not created or removed by this run (every scenario ran against its own -AefosHome)'

# ===========================================================================
# VERDICT
# ===========================================================================
Write-Host ''
Write-Host '=================================================================='
$failed = @($Script:Checks | Where-Object { -not $_.Ok })
if ($Script:Skipped.Count -gt 0) {
    Write-Warn 'UNANSWERED CHECKS:'
    foreach ($s in $Script:Skipped) { Write-Warn ("  * {0}: {1}" -f $s.Id, $s.Why) }
}
Write-Host ("checks: {0} passed, {1} failed, {2} skipped" -f `
    @($Script:Checks | Where-Object { $_.Ok }).Count, $failed.Count, $Script:Skipped.Count)
if (-not $KeepStage) { Remove-Item -LiteralPath $StageRoot -Recurse -Force -ErrorAction SilentlyContinue }
else { Write-Host "stage kept: $StageRoot" }
if ($failed.Count -gt 0) {
    foreach ($f in $failed) { Write-Bad ("  FAILED: {0} - {1}" -f $f.Id, $f.Detail) }
    Write-Bad 'MIGRATION GATE: FAIL'
    exit 1
}
Write-Ok 'MIGRATION GATE: PASS'
exit 0
