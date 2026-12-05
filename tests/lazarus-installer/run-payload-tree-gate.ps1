<#
.SYNOPSIS
    MILESTONE 2 / SLICE F8 -- prove the INSTALLER'S OWN PAYLOAD is complete, by
    staging the tree Inno really deposits into {app} and running the engines FROM
    IT. Nothing here reads the repo except to copy the files the [Files] section
    names.

.DESCRIPTION
    WHY THIS GATE EXISTS -- IT IS THE 0.21.7 POST-MORTEM, EXECUTABLE
    ---------------------------------------------------------------
    0.24.7-beta's own header says it in one line: "these [Files] entries MUST cover
    EVERY directory in the .lpk's OtherUnitFiles. A missing one compiles fine in the
    dev gate (which builds from the full repo) but FAILS the on-machine build". It
    happened twice, in a row:

      0.21.7-beta   source\terminal\UI was on the .lpk search path and not in
                    [Files]. Every single install died with "Can't find unit
                    Aefos.OTA.Terminal.UI.ComposerHtml". The release was
                    UNINSTALLABLE FOR EVERYONE and every dev gate was green.
      before that   the cli\ tree, added by the Agent-mode slice.

    Both were the same defect: a gate that runs the engines out of a full checkout
    can never see a hole in the payload. So this gate never runs anything from the
    repo. It:

      1. PARSES installer\lazarus\Aefos-Lazarus.iss [Files] itself (line
         continuations, DestDir, DestName, Flags, Excludes) -- so the gate measures
         what the installer SAYS, not what a second list here would claim.
      2. MATERIALISES {app} from exactly those entries, and {tmp} from the dontcopy
         ones. Nothing else is copied. A path used but not listed is simply absent.
      3. Runs the SHIPPED engines FROM THAT TREE:
           * statically -- every $ScriptDir sibling each engine dot-sources must be
             present in the stage (the loaders `throw` on a missing one, so this is
             a hard dependency, not a nicety);
           * for real -- the isolated round-trip gate is re-run with -SourceRoot
             AND -EngineRoot pointed at the stage, which builds an IDE out of the
             staged sources against a cloned Lazarus tree. That is the step that
             would have caught both incidents above, minutes into the build,
             before a user ever saw it.

    WHAT IT DOES NOT DO
    -------------------
    It does not run Inno. Whether ISCC accepts the script is a separate check
    (installer\lazarus\build-lazarus-installer.ps1 / ISCC exit code); this gate is
    about whether the payload that script describes is SUFFICIENT.

.PARAMETER StageRoot
    Where to materialise {app} and {tmp}. Default: a scratch folder under %TEMP%.

.PARAMETER NoRoundTrip
    Skip the (long) real install/uninstall round-trip and run only the parse +
    materialise + static + cheap dynamic checks. Seconds instead of minutes. The
    payload hole this gate exists to catch shows up in the ROUND-TRIP, so a green
    -NoRoundTrip run is not a release gate.

.PARAMETER LazarusSource
    Passed through to the round-trip gate: the Lazarus tree it clones. Read-only.

.EXAMPLE
    pwsh -File tests\lazarus-installer\run-payload-tree-gate.ps1

.EXAMPLE
    pwsh -File tests\lazarus-installer\run-payload-tree-gate.ps1 -NoRoundTrip -KeepStage
#>

[CmdletBinding()]
param(
    [string]$StageRoot,
    [string]$LazarusSource = 'D:\lazarus',
    [switch]$NoRoundTrip,
    [switch]$KeepStage
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Write-Head($m) { Write-Host ''; Write-Host $m -ForegroundColor Cyan }
function Write-Ok($m)   { Write-Host $m -ForegroundColor Green }
function Write-Warn($m) { Write-Host $m -ForegroundColor Yellow }
function Write-Bad($m)  { Write-Host $m -ForegroundColor Red }

$Script:Checks = New-Object System.Collections.Generic.List[object]
function Add-Check {
    param([string]$Id, [bool]$Ok, [string]$Detail)
    $Script:Checks.Add([pscustomobject]@{ Id = $Id; Ok = $Ok; Detail = $Detail })
    if ($Ok) { Write-Host ("  [PASS] {0,-22} {1}" -f $Id, $Detail) -ForegroundColor Green }
    else     { Write-Host ("  [FAIL] {0,-22} {1}" -f $Id, $Detail) -ForegroundColor Red }
}

# ---------------------------------------------------------------------------
# 1. PARSE THE .iss [Files] SECTION
# ---------------------------------------------------------------------------

<#
.SYNOPSIS
    The [Files] entries of an Inno script, as objects. Understands the trailing
    backslash line continuation and the parameters this installer actually uses:
    Source, DestDir, DestName, Flags, Excludes.
.DESCRIPTION
    A section line is `Name: "value"; Name: "value"` with values optionally quoted.
    We split on ';' but NOT inside quotes -- Excludes values carry commas and
    backslashes, and one of them ("__history\*") ends in a character that would
    otherwise look like a continuation.

    ISPP CONDITIONALS. The architecture slice put entries inside
    `#if FileExists(...)` blocks: the per-CPU runtime DLLs are packed only when
    the build actually produced them, and the SAME FileExists computes the
    PayloadCpus the wizard refuses on, so the payload and the refusal cannot
    disagree. A parser that ignored the preprocessor would report those entries
    as broken sources on every machine that has not built a 64-bit payload --
    which is a false alarm, and a false alarm in a release gate is worse than no
    gate, because the next real one gets waved through too. So the condition is
    evaluated here exactly as ISCC evaluates it: entries under a false #if are
    not entries.
#>
function Get-AefosIssFileEntries {
    param([Parameter(Mandatory = $true)][string]$IssPath)

    $lines   = @(Get-Content -LiteralPath $IssPath)
    $issDir  = Split-Path -Parent (Resolve-Path -LiteralPath $IssPath)
    $inFiles = $false
    $joined = New-Object System.Collections.Generic.List[string]
    $pending = ''
    # One entry per open #if, $true when its body is live. Only the forms this
    # installer uses are understood; anything else is treated as live, so an
    # unrecognised condition can never silently DROP an entry from the gate.
    $ifStack = New-Object System.Collections.Generic.List[bool]
    foreach ($raw in $lines) {
        $line = $raw.TrimEnd()
        if ($line -match '^\s*\[([A-Za-z]+)\]\s*$') {
            $inFiles = ($Matches[1] -ieq 'Files')
            continue
        }
        if (-not $inFiles) { continue }
        $trimmed = $line.Trim()

        if ($trimmed -match '^#if\s+(.+)$') {
            $cond = $Matches[1]
            $live = $true
            # #if FileExists(AddBackslash(SourcePath) + "relative\path")
            if ($cond -match '(?i)^FileExists\s*\(.*?"([^"]+)"\s*\)\s*$') {
                $live = Test-Path -LiteralPath (Join-Path $issDir $Matches[1]) -PathType Leaf
            }
            $ifStack.Add($live)
            continue
        }
        if ($trimmed -match '^#endif\b') {
            if ($ifStack.Count -gt 0) { $ifStack.RemoveAt($ifStack.Count - 1) }
            continue
        }
        # Inside a block whose condition is false: ISCC never sees these lines.
        if (@($ifStack | Where-Object { -not $_ }).Count -gt 0) { continue }

        if ($trimmed -eq '' -or $trimmed.StartsWith(';')) { continue }
        if ($trimmed.EndsWith('\')) {
            $pending += $trimmed.Substring(0, $trimmed.Length - 1)
            continue
        }
        $joined.Add(($pending + $trimmed))
        $pending = ''
    }
    if ($pending -ne '') { $joined.Add($pending) }

    $entries = New-Object System.Collections.Generic.List[object]
    foreach ($stmt in $joined) {
        # Split on ';' outside quotes.
        $parts = New-Object System.Collections.Generic.List[string]
        $sb = New-Object System.Text.StringBuilder
        $inQuote = $false
        foreach ($ch in $stmt.ToCharArray()) {
            if ($ch -eq '"') { $inQuote = -not $inQuote; [void]$sb.Append($ch); continue }
            if (($ch -eq ';') -and (-not $inQuote)) { [void]$parts.Add($sb.ToString()); [void]$sb.Clear(); continue }
            [void]$sb.Append($ch)
        }
        if ($sb.Length -gt 0) { [void]$parts.Add($sb.ToString()) }

        $entry = [pscustomobject]@{
            Source = ''; DestDir = ''; DestName = ''; Flags = ''; Excludes = ''; Raw = $stmt
        }
        foreach ($part in $parts) {
            $p = $part.Trim()
            if ($p -eq '') { continue }
            $colon = $p.IndexOf(':')
            if ($colon -lt 1) { continue }
            $key = $p.Substring(0, $colon).Trim()
            $val = $p.Substring($colon + 1).Trim().Trim('"')
            switch -Regex ($key) {
                '^(?i)Source$'   { $entry.Source   = $val }
                '^(?i)DestDir$'  { $entry.DestDir  = $val }
                '^(?i)DestName$' { $entry.DestName = $val }
                '^(?i)Flags$'    { $entry.Flags    = $val }
                '^(?i)Excludes$' { $entry.Excludes = $val }
            }
        }
        if ($entry.Source -ne '') { $entries.Add($entry) }
    }
    return , $entries.ToArray()
}

<#
.SYNOPSIS
    Does this relative path match one of an entry's Excludes patterns? Inno matches
    an Excludes item against the full name and against any path segment; the subset
    this installer uses is "*.ext" and "dir\*", so both are handled explicitly.
#>
function Test-AefosIssExcluded {
    param([string]$RelPath, [string]$Excludes)
    if ([string]::IsNullOrWhiteSpace($Excludes)) { return $false }
    $rel = $RelPath.TrimStart('\')
    foreach ($pat in ($Excludes -split ',')) {
        $p = $pat.Trim().TrimStart('\')
        if ($p -eq '') { continue }
        if ($rel -like $p) { return $true }
        if ($rel -like ('*\' + $p)) { return $true }
        # 'dir\*' must also exclude everything below dir, at any depth.
        if ($p.EndsWith('\*')) {
            $dir = $p.Substring(0, $p.Length - 2)
            if (($rel -like ($dir + '\*')) -or ($rel -like ('*\' + $dir + '\*'))) { return $true }
        }
    }
    return $false
}

# ---------------------------------------------------------------------------
# 2. MATERIALISE
# ---------------------------------------------------------------------------
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$RepoRoot  = Split-Path -Parent (Split-Path -Parent $ScriptDir)
$IssDir    = Join-Path $RepoRoot 'installer\lazarus'
$IssPath   = Join-Path $IssDir 'Aefos-Lazarus.iss'
$RoundTrip = Join-Path $ScriptDir 'run-isolated-roundtrip-gate.ps1'

if (-not (Test-Path -LiteralPath $IssPath)) { throw "Installer script not found: $IssPath" }
if (-not (Test-Path -LiteralPath $RoundTrip)) { throw "Round-trip gate not found: $RoundTrip" }

if ([string]::IsNullOrWhiteSpace($StageRoot)) {
    $StageRoot = Join-Path $env:TEMP ('aefos-laz-payload-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
}
$AppDir  = Join-Path $StageRoot 'app'    # what Inno deposits in {app}
$TmpDir  = Join-Path $StageRoot 'tmp'    # what ExtractTemporaryFile would produce
$Scratch = Join-Path $StageRoot 'scratch'

Write-Host '=================================================================='
Write-Host ' Aefos AI - Lazarus edition - INSTALLER PAYLOAD TREE GATE'
Write-Host '=================================================================='
Write-Host "iss    : $IssPath"
Write-Host "stage  : $StageRoot"
Write-Host "{app}  : $AppDir"

Write-Head '-- 1. Parsing the [Files] section --'
# NOT @(...): the function returns `, $array` so that an EMPTY result survives as an
# empty array, and wrapping that in @() would give one element which IS the array.
$Entries = Get-AefosIssFileEntries -IssPath $IssPath
Write-Host ("  {0} [Files] entries" -f $Entries.Count)
Add-Check -Id 'ISS-PARSED' -Ok ($Entries.Count -gt 0) -Detail "parsed $($Entries.Count) entries from the installer script"

if (Test-Path -LiteralPath $StageRoot) { Remove-Item -LiteralPath $StageRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $AppDir, $TmpDir, $Scratch | Out-Null

Write-Head '-- 2. Materialising the tree the installer really deposits --'
$Missing = New-Object System.Collections.Generic.List[string]
$Copied = 0
$SkippedElsewhere = New-Object System.Collections.Generic.List[string]
foreach ($e in $Entries) {
    $isDontCopy = ($e.Flags -match '(?i)\bdontcopy\b')
    $isOptional = ($e.Flags -match '(?i)\bskipifsourcedoesntexist\b')
    $dest = ''
    if ($isDontCopy) {
        $dest = $TmpDir
    } elseif ($e.DestDir -like '{app}*') {
        $dest = Join-Path $AppDir ($e.DestDir.Substring(5).TrimStart('\'))
    } else {
        # {userappdata}\Aefos and friends: the shared brain, co-owned with the RAD
        # Studio edition. Not part of {app} and not what this gate is about, but
        # named out loud so nothing is silently ignored.
        [void]$SkippedElsewhere.Add(("{0} -> {1}" -f $e.Source, $e.DestDir))
        continue
    }

    $srcSpec = Join-Path $IssDir $e.Source     # Source is relative to the .iss
    $isWild  = $e.Source.EndsWith('\*')
    if ($isWild) {
        # GetFullPath first: Source is written relative to the .iss ("..\..\source\
        # lazarus\*"), and Get-ChildItem hands back RESOLVED FullNames. Without the
        # normalisation the relative-path arithmetic below subtracts a longer prefix
        # than the path it is cutting from.
        $srcDir = [System.IO.Path]::GetFullPath((Split-Path -Parent $srcSpec))
        if (-not (Test-Path -LiteralPath $srcDir)) {
            if (-not $isOptional) { [void]$Missing.Add($e.Source) }
            continue
        }
        foreach ($f in @(Get-ChildItem -LiteralPath $srcDir -Recurse -File -Force)) {
            $rel = $f.FullName.Substring($srcDir.Length).TrimStart('\')
            if (Test-AefosIssExcluded -RelPath $rel -Excludes $e.Excludes) { continue }
            $target = Join-Path $dest $rel
            $targetDir = Split-Path -Parent $target
            if (-not (Test-Path -LiteralPath $targetDir)) { New-Item -ItemType Directory -Force -Path $targetDir | Out-Null }
            Copy-Item -LiteralPath $f.FullName -Destination $target -Force
            $Copied++
        }
    } else {
        if (-not (Test-Path -LiteralPath $srcSpec)) {
            if (-not $isOptional) { [void]$Missing.Add($e.Source) }
            else { Write-Warn ("  optional payload not staged (skipifsourcedoesntexist): {0}" -f $e.Source) }
            continue
        }
        $name = if ($e.DestName -ne '') { $e.DestName } else { Split-Path -Leaf $srcSpec }
        if (-not (Test-Path -LiteralPath $dest)) { New-Item -ItemType Directory -Force -Path $dest | Out-Null }
        Copy-Item -LiteralPath $srcSpec -Destination (Join-Path $dest $name) -Force
        $Copied++
    }
}
# Braces are DOUBLED in every -f format string here: {app} and {tmp} are Inno
# constants, and a single brace is a .NET format placeholder ("Input string was not
# in a correct format").
Write-Host ("  {0:N0} file(s) staged into {{app}} + {{tmp}}" -f $Copied)
foreach ($s in $SkippedElsewhere) { Write-Host ("  not {{app}}: {0}" -f $s) -ForegroundColor DarkGray }
Add-Check -Id 'SOURCES-EXIST' -Ok ($Missing.Count -eq 0) `
    -Detail $(if ($Missing.Count) { "[Files] names sources that do not exist: $($Missing -join ', ')" }
              else { 'every non-optional [Files] source exists in this checkout' })

# ---------------------------------------------------------------------------
# 3. STATIC: every engine's $ScriptDir siblings must BE in the stage
# ---------------------------------------------------------------------------
Write-Head '-- 3. Engine dependencies, read out of the engines themselves --'
# The engines resolve their libraries as Join-Path $ScriptDir '<name>' and `throw`
# when one is absent, so this is exactly the failure a missing [Files] line causes.
# The names are extracted from the source, never listed here: a new dot-source in a
# future slice is then covered automatically.
$EngineFiles = @(Get-ChildItem -LiteralPath $AppDir -Filter 'aefos-laz-*.ps1' -File -ErrorAction SilentlyContinue)
Add-Check -Id 'ENGINES-STAGED' -Ok ($EngineFiles.Count -gt 0) `
    -Detail ("{0} engine(s) at the root of {{app}}: {1}" -f $EngineFiles.Count, (@($EngineFiles | ForEach-Object { $_.Name }) -join ', '))

<#
.SYNOPSIS
    The engine file names a script names IN CODE - comments stripped first.
.DESCRIPTION
    Comment-stripping is what makes this usable: every engine documents its
    siblings in prose (the migration engine's header alone names the legacy
    uninstall engine three times), and counting those would turn documentation
    into a dependency. What is left after the block and line comments go is
    executable text, and a sibling named there is a file that must ship.
#>
function Get-AefosEngineDeps {
    param([Parameter(Mandatory = $true)][string]$Path)
    $text = Get-Content -LiteralPath $Path -Raw
    $code = [Regex]::Replace($text, '(?s)<#.*?#>', '')
    $code = (@($code -split "`r?`n") | Where-Object { -not ($_.Trim().StartsWith('#')) }) -join "`n"
    $self = Split-Path -Leaf $Path
    $deps = New-Object System.Collections.Generic.List[string]
    foreach ($m in [Regex]::Matches($code, "'(aefos-laz-[A-Za-z0-9\-]+\.ps1)'")) {
        $name = $m.Groups[1].Value
        if (($name -ine $self) -and ($deps -notcontains $name)) { [void]$deps.Add($name) }
    }
    return , $deps.ToArray()
}

$DepMisses = New-Object System.Collections.Generic.List[string]
$DepSeen = 0
# {app} engines resolve siblings in {app}; the {tmp} pair resolves siblings in
# {tmp} (that is the whole reason the legacy uninstall engine is extracted with
# the migration and not left to be found in the install directory).
foreach ($pair in @(
    [pscustomobject]@{ Dir = $AppDir; Where = '{app}' },
    [pscustomobject]@{ Dir = $TmpDir; Where = '{tmp}' })) {
    foreach ($eng in @(Get-ChildItem -LiteralPath $pair.Dir -Filter 'aefos-laz-*.ps1' -File -ErrorAction SilentlyContinue)) {
        foreach ($d in (Get-AefosEngineDeps -Path $eng.FullName)) {
            $DepSeen++
            if (-not (Test-Path -LiteralPath (Join-Path $pair.Dir $d))) {
                [void]$DepMisses.Add(("{0} needs {1}, which is NOT beside it in {2}" -f $eng.Name, $d, $pair.Where))
            }
        }
    }
}
Add-Check -Id 'ENGINE-DEPS' -Ok ($DepMisses.Count -eq 0) `
    -Detail $(if ($DepMisses.Count) { ($DepMisses -join ' | ') }
              else { ("all {0} sibling reference(s) in the staged engines resolve inside the payload" -f $DepSeen) })

# The install engine's own preflight: the .lpk and the source spot-check it refuses
# to run without (aefos-laz-install-isolated.ps1:254-265), plus the three DLLs it
# copies (Get-AefosIsolatedPayloadDlls).
$Required = @(
    'packages\Lazarus\Aefos.Lazarus.IDE.lpk',
    'source\lazarus\ide\Aefos.Lazarus.Register.pas',
    'WebView2Loader.dll', 'sqlite3.dll', 'libvterm.dll')
$ReqMiss = @($Required | Where-Object { -not (Test-Path -LiteralPath (Join-Path $AppDir $_)) })
Add-Check -Id 'PREFLIGHT-PAYLOAD' -Ok ($ReqMiss.Count -eq 0) `
    -Detail $(if ($ReqMiss.Count) { "missing from {app}: $($ReqMiss -join ', ')" }
              else { 'the .lpk, the source spot-check and the three runtime DLLs are all in {app}' })

# The migration pair, in {tmp} and NOT in {app}.
$MigOk = (Test-Path -LiteralPath (Join-Path $TmpDir 'aefos-laz-migrate.ps1')) -and
         (Test-Path -LiteralPath (Join-Path $TmpDir 'aefos-laz-uninstall.ps1'))
Add-Check -Id 'MIGRATION-PAIR' -Ok $MigOk `
    -Detail 'aefos-laz-migrate.ps1 + the legacy aefos-laz-uninstall.ps1 are both extracted to {tmp} (:458 resolves the second beside the first)'
$LegacyInstaller = Test-Path -LiteralPath (Join-Path $AppDir 'aefos-laz-install.ps1')
Add-Check -Id 'NO-INPLACE-ENGINE' -Ok (-not $LegacyInstaller) `
    -Detail 'the in-place install engine (which relinks the user''s own lazarus.exe) is not shipped anywhere'

# The .lpk's search paths must EXIST in the payload. This is the 0.21.7 defect
# itself: OtherUnitFiles pointed at source\terminal\UI, [Files] did not ship it,
# and every install died minutes into the build.
Write-Head '-- 4. Every search path the .lpk names must exist in {app} --'
$LpkPath = Join-Path $AppDir 'packages\Lazarus\Aefos.Lazarus.IDE.lpk'
$PathMiss = New-Object System.Collections.Generic.List[string]
$PathSeen = 0
if (Test-Path -LiteralPath $LpkPath) {
    [xml]$lpk = Get-Content -LiteralPath $LpkPath -Raw
    $node = $lpk.SelectSingleNode('//SearchPaths/OtherUnitFiles')
    $value = ''
    if ($null -ne $node) { $value = [string]$node.GetAttribute('Value') }
    $lpkDir = Split-Path -Parent $LpkPath
    foreach ($p in ($value -split ';')) {
        $rel = $p.Trim()
        if ($rel -eq '') { continue }
        $PathSeen++
        $full = [System.IO.Path]::GetFullPath((Join-Path $lpkDir $rel))
        if (-not (Test-Path -LiteralPath $full)) { [void]$PathMiss.Add(("{0}  ->  {1}" -f $rel, $full)) }
    }
}
Add-Check -Id 'LPK-SEARCHPATHS' -Ok (($PathSeen -gt 0) -and ($PathMiss.Count -eq 0)) `
    -Detail $(if ($PathMiss.Count) { ("{0} of {1} OtherUnitFiles path(s) are NOT in the payload: {2}" -f $PathMiss.Count, $PathSeen, ($PathMiss -join ' | ')) }
              else { ("all {0} OtherUnitFiles path(s) of the .lpk exist under {{app}}" -f $PathSeen) })

# ---------------------------------------------------------------------------
# 5. DYNAMIC (cheap): run the staged engines, from the stage
# ---------------------------------------------------------------------------
Write-Head '-- 5. Running the staged engines FROM the staged tree --'
$PsHost = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

function Invoke-Staged {
    param([string]$Script, [string[]]$EngineArgs, [string]$LogName)
    $log = Join-Path $StageRoot $LogName
    $all = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $Script) + $EngineArgs
    $p = Start-Process -FilePath $PsHost -ArgumentList $all -NoNewWindow -PassThru -Wait `
        -RedirectStandardOutput $log -RedirectStandardError ($log + '.err')
    return [pscustomobject]@{ Exit = $p.ExitCode; Log = $log; Text = (Get-Content -LiteralPath $log -Raw -ErrorAction SilentlyContinue) }
}

# 5a. The uninstall engine, report-only, against an empty scratch target. Proves
#     aefos-laz-isolated-layout.ps1 loads from {app} and that an idempotent run on
#     a machine with nothing installed exits 0 instead of failing.
$EmptyPcp = Join-Path $Scratch 'Aefos\lazarus'
New-Item -ItemType Directory -Force -Path $EmptyPcp | Out-Null
$r = Invoke-Staged -Script (Join-Path $AppDir 'aefos-laz-uninstall-isolated.ps1') `
    -EngineArgs @('-ReportOnly', '-TargetPcp', $EmptyPcp) -LogName 'uninstall-report.log'
Add-Check -Id 'UNINSTALL-RUNS' -Ok ($r.Exit -eq 0) `
    -Detail ("staged aefos-laz-uninstall-isolated.ps1 -ReportOnly exit {0} (see {1})" -f $r.Exit, $r.Log)

# 5b. The reconcile engine against the same empty target: exit 2 is its documented
#     "nothing is installed here", and reaching that verdict means all FOUR of its
#     libraries dot-sourced successfully out of {app}.
$r = Invoke-Staged -Script (Join-Path $AppDir 'aefos-laz-reconcile-ide.ps1') `
    -EngineArgs @('-TargetPcp', $EmptyPcp, '-SourceRoot', $AppDir) -LogName 'reconcile.log'
Add-Check -Id 'RECONCILE-RUNS' -Ok ($r.Exit -eq 2) `
    -Detail ("staged aefos-laz-reconcile-ide.ps1 exit {0} (2 = nothing installed; anything else means a library did not load)" -f $r.Exit)

# 5c. The migration engine from {tmp}, detect-only, against a fake Lazarus with no
#     Aefos in it. Proves it finds the LEGACY uninstall engine beside itself -- the
#     dependency that makes it exit 4 when [Files] forgets it.
$FakeLaz = Join-Path $Scratch 'fake-lazarus'
New-Item -ItemType Directory -Force -Path $FakeLaz | Out-Null
Set-Content -LiteralPath (Join-Path $FakeLaz 'lazbuild.exe') -Value 'not a real lazbuild' -Encoding Ascii
$FakePcp = Join-Path $Scratch 'fake-pcp'
New-Item -ItemType Directory -Force -Path $FakePcp | Out-Null
$r = Invoke-Staged -Script (Join-Path $TmpDir 'aefos-laz-migrate.ps1') `
    -EngineArgs @('-DetectOnly', '-LazarusDir', $FakeLaz, '-Pcp', $FakePcp, '-AefosHome', (Join-Path $Scratch 'aefos-home')) `
    -LogName 'migrate-detect.log'
$EngineLine = @(($r.Text -split "`r?`n") | Where-Object { $_ -like 'engine *:*' })
$FoundLegacy = ($EngineLine.Count -gt 0) -and ($EngineLine[0] -like ('*' + (Split-Path -Leaf $TmpDir) + '*aefos-laz-uninstall.ps1'))
Add-Check -Id 'MIGRATE-RESOLVES' -Ok (($r.Exit -eq 0) -and $FoundLegacy) `
    -Detail ("staged aefos-laz-migrate.ps1 -DetectOnly exit {0}; resolved engine line: {1}" -f $r.Exit, $(if ($EngineLine.Count) { $EngineLine[0].Trim() } else { '<none>' }))

# ---------------------------------------------------------------------------
# 6. THE REAL THING: the round-trip, built out of the staged payload
# ---------------------------------------------------------------------------
$RoundTripExit = 0
if ($NoRoundTrip) {
    Write-Head '-- 6. Round-trip SKIPPED (-NoRoundTrip) --'
    Write-Warn 'The payload hole this gate exists to catch appears in the BUILD. A green run without'
    Write-Warn 'the round-trip is not a release gate.'
} else {
    Write-Head '-- 6. Round-trip gate, with {app} as BOTH the payload and the engine root --'
    Write-Host '  This builds a real IDE out of the staged tree. Minutes, not seconds.'
    $rtArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $RoundTrip,
                '-SourceRoot', $AppDir, '-EngineRoot', $AppDir, '-LazarusSource', $LazarusSource)
    $p = Start-Process -FilePath $PsHost -ArgumentList $rtArgs -NoNewWindow -PassThru -Wait
    $RoundTripExit = $p.ExitCode
    Add-Check -Id 'ROUNDTRIP-STAGED' -Ok ($RoundTripExit -eq 0) `
        -Detail ("run-isolated-roundtrip-gate.ps1 -SourceRoot <staged {{app}}> -EngineRoot <staged {{app}}> exit {0}" -f $RoundTripExit)
}

# ---------------------------------------------------------------------------
# 7. VERDICT
# ---------------------------------------------------------------------------
Write-Head '-- 7. Verdict --'
$Failed = @($Script:Checks | Where-Object { -not $_.Ok })
foreach ($c in $Script:Checks) {
    Write-Host ("  {0,-6} {1,-22} {2}" -f $(if ($c.Ok) { 'PASS' } else { 'FAIL' }), $c.Id, $c.Detail) `
        -ForegroundColor $(if ($c.Ok) { 'DarkGray' } else { 'Red' })
}
Write-Host ''
if (-not $KeepStage) {
    Remove-Item -LiteralPath $StageRoot -Recurse -Force -ErrorAction SilentlyContinue
} else {
    Write-Warn ("stage kept: {0}" -f $StageRoot)
}
if ($Failed.Count -gt 0) {
    Write-Bad ("PAYLOAD GATE FAILED - {0} of {1} check(s)." -f $Failed.Count, $Script:Checks.Count)
    exit 1
}
Write-Ok ("PAYLOAD GATE PASSED - {0} check(s). The tree the installer deposits is enough to build, install and remove Aefos." -f $Script:Checks.Count)
exit 0
