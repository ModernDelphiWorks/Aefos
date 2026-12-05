<#
.SYNOPSIS
    MILESTONE 2 / SLICE F1 -- headless tests for scripts\aefos-laz-seed-pcp.ps1.

.DESCRIPTION
    The live proof (tests\lazarus-installer\run-isolated-ide-probe.ps1 -UseSeeder)
    costs a 1.5 GB stage and two IDE builds. These tests cost a second, and they
    cover the guarantees a build run cannot isolate:

      * the version stamp is DERIVED from the tree and never a literal (the bomb
        of ide\main.pp:1341-1379, which deletes <pcp>\bin and <pcp>\units);
      * the seed writes NOTHING on the user's side -- not into his tree, not into
        his config -- and REFUSES a destination outside our pcp;
      * <BuildMatrix> lands at the XML ROOT, not inside <EnvironmentOptions>,
        where environmentopts.pp would ignore it in silence;
      * "only ADD": the user's own keys and his own BuildMatrix entries survive,
        and a re-seed does not wipe the install list lazbuild wrote into our file;
      * the <pcp>\bin sort-order invariant catches a planted file AND a planted
        directory (both are lethal: DeleteDirectory recurses before it hits the
        locked exe);
      * lazarus.old.exe is swept.

    The Lazarus "tree" here is a MINIMAL FAKE (empty lazbuild.exe/lazarus.exe, a
    real version.inc, an fpc\<ver> directory): the seeder only READS those, so a
    fake is enough and the test never needs a 1.5 GB copy. Nothing outside the
    scratch directory is touched.

.EXAMPLE
    pwsh -File tests\lazarus-installer\run-pcp-seed-tests.ps1
#>

[CmdletBinding()]
param(
    [string]$WorkRoot
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$RepoRoot  = Split-Path -Parent (Split-Path -Parent $ScriptDir)
$Engine    = Join-Path $RepoRoot 'scripts\aefos-laz-seed-pcp.ps1'
if (-not (Test-Path -LiteralPath $Engine)) { throw "Seeding engine not found at '$Engine'." }

$Script:Checks = @()
function Add-Check {
    param([string]$Id, [bool]$Ok, [string]$Detail)
    $Script:Checks += [pscustomobject]@{ Id = $Id; Ok = $Ok; Detail = $Detail }
    if ($Ok) { Write-Host ("  [PASS] {0,-26} {1}" -f $Id, $Detail) -ForegroundColor Green }
    else     { Write-Host ("  [FAIL] {0,-26} {1}" -f $Id, $Detail) -ForegroundColor Red }
}
function Write-Head($m) { Write-Host ''; Write-Host $m -ForegroundColor Cyan }

if ([string]::IsNullOrWhiteSpace($WorkRoot)) {
    $WorkRoot = Join-Path $env:TEMP ('aefos-seed-tests-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
}
if (Test-Path -LiteralPath $WorkRoot) { Remove-Item -LiteralPath $WorkRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $WorkRoot | Out-Null

Write-Host '=================================================================='
Write-Host ' Aefos AI - MILESTONE 2 / F1 - isolated pcp seeder: headless tests'
Write-Host '=================================================================='
Write-Host "engine    : $Engine"
Write-Host "work root : $WorkRoot"

. $Engine

# ---------------------------------------------------------------------------
# Fixtures
# ---------------------------------------------------------------------------
$FakeVersion = '4.8'

function New-FakeLazarusTree {
    param([string]$Root, [string]$Version = $FakeVersion)
    New-Item -ItemType Directory -Force -Path $Root | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $Root 'ide\packages\ideconfig') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $Root 'fpc\3.2.2\bin\i386-win32') | Out-Null
    foreach ($exe in @('lazbuild.exe', 'lazarus.exe')) {
        Set-Content -LiteralPath (Join-Path $Root $exe) -Value 'not a real exe' -Encoding Ascii
    }
    # Byte-for-byte the shape of the real file: a quoted Pascal string constant,
    # because lazconf.pp:54 does LazarusVersionStr = {$I version.inc}.
    Set-Content -LiteralPath (Join-Path $Root 'ide\packages\ideconfig\version.inc') -Value ("'" + $Version + "'") -Encoding Ascii
    Set-Content -LiteralPath (Join-Path $Root 'ide\revision.inc') -Value "'lazarus_4_8'" -Encoding Ascii
    return $Root
}

function New-FakeUserPcp {
    param([string]$Root, [string]$LazDir)
    New-Item -ItemType Directory -Force -Path $Root | Out-Null
    $body = @"
<?xml version="1.0" encoding="UTF-8"?>
<CONFIG>
  <EnvironmentOptions>
    <Version Value="110" Lazarus="$FakeVersion"/>
    <LazarusDirectory Value="$LazDir"/>
    <CompilerFilename Value="C:\his-own-fpc\fpc.exe"/>
    <Language ID="de"/>
    <Desktop>
      <ObjectInspectorOptions>
        <GridBackgroundColor Value="16777215"/>
      </ObjectInspectorOptions>
    </Desktop>
  </EnvironmentOptions>
  <BuildMatrix Count="1">
    <Item1 ID="HisOwnEntry" Targets="*" Modes="default" Type="IDEMacro" MacroName="Hello" Value="World"/>
  </BuildMatrix>
</CONFIG>
"@
    [System.IO.File]::WriteAllText((Join-Path $Root 'environmentoptions.xml'), $body, (New-Object System.Text.UTF8Encoding($false)))
    Set-Content -LiteralPath (Join-Path $Root 'packagefiles.xml') -Value '<?xml version="1.0"?><CONFIG><UserPkgLinks Count="0"/></CONFIG>' -Encoding Ascii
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

# ---------------------------------------------------------------------------
# 1. The version stamp is DERIVED, and the engine carries no version literal
# ---------------------------------------------------------------------------
Write-Head '-- 1. version stamp: derived from the tree, never a literal --'

$treeA = New-FakeLazarusTree -Root (Join-Path $WorkRoot 'tree-a')
$pcpA  = Join-Path $WorkRoot 'pcp-a'
$seedA = New-AefosIsolatedPcpSeed -LazarusDir $treeA -TargetPcp $pcpA
$stampA = Test-AefosIsolatedPcpStamp -TargetPcp $pcpA -LazarusDir $treeA
Add-Check -Id 'STAMP-DERIVED' -Ok ($stampA.Ok -and ($stampA.Seeded -eq $FakeVersion)) `
    -Detail ("seeded '{0}' from ide\packages\ideconfig\version.inc" -f $stampA.Seeded)

# A DIFFERENT tree version must produce a different stamp with no code change --
# that is what "derived" means.
$treeB = New-FakeLazarusTree -Root (Join-Path $WorkRoot 'tree-b') -Version '5.1'
$pcpB  = Join-Path $WorkRoot 'pcp-b'
[void](New-AefosIsolatedPcpSeed -LazarusDir $treeB -TargetPcp $pcpB)
$stampB = Test-AefosIsolatedPcpStamp -TargetPcp $pcpB -LazarusDir $treeB
Add-Check -Id 'STAMP-FOLLOWS-TREE' -Ok ($stampB.Seeded -eq '5.1') `
    -Detail ("a 5.1 tree seeds '{0}' (an 4.8 tree seeded '{1}')" -f $stampB.Seeded, $stampA.Seeded)

# Static guard against the regression that build-lazarus.ps1:529 IS today: no
# string constant in the engine may look like a Lazarus version.
$parseErrors = $null; $tokens = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($Engine, [ref]$tokens, [ref]$parseErrors)
Add-Check -Id 'ENGINE-PARSES' -Ok (@($parseErrors).Count -eq 0) -Detail ("{0} parse error(s)" -f @($parseErrors).Count)
$literals = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) |
    ForEach-Object { $_.Value } | Where-Object { $_ -match '^\s*\d+\.\d+(\.\d+)?\s*$' })
Add-Check -Id 'NO-VERSION-LITERAL' -Ok ($literals.Count -eq 0) `
    -Detail ("{0} version-looking string constant(s) in the engine: {1}" -f $literals.Count, (($literals | Select-Object -Unique) -join ', '))

# A tree without version.inc must THROW, never fall back to a guess.
$treeNoVer = New-FakeLazarusTree -Root (Join-Path $WorkRoot 'tree-noversion')
Remove-Item -LiteralPath (Join-Path $treeNoVer 'ide\packages\ideconfig\version.inc') -Force
$threw = $false
try { [void](New-AefosIsolatedPcpSeed -LazarusDir $treeNoVer -TargetPcp (Join-Path $WorkRoot 'pcp-noversion')) }
catch { $threw = $true }
Add-Check -Id 'NO-VERSION-NO-GUESS' -Ok $threw -Detail 'a tree without version.inc is refused, not guessed'

# ---------------------------------------------------------------------------
# 2. The seed writes NOTHING on the user's side
# ---------------------------------------------------------------------------
Write-Head '-- 2. containment: nothing of the user is written --'

$treeC = New-FakeLazarusTree -Root (Join-Path $WorkRoot 'tree-c')
$userC = New-FakeUserPcp -Root (Join-Path $WorkRoot 'userpcp-c') -LazDir $treeC
$pcpC  = Join-Path $WorkRoot 'pcp-c'
$treeDigestBefore = Get-DirDigest -Root $treeC
$userDigestBefore = Get-DirDigest -Root $userC
$seedC = New-AefosIsolatedPcpSeed -LazarusDir $treeC -TargetPcp $pcpC -UserPcp $userC
Add-Check -Id 'USER-TREE-UNTOUCHED' -Ok ((Get-DirDigest -Root $treeC) -eq $treeDigestBefore) `
    -Detail "the user's Lazarus tree is byte-identical after seeding"
Add-Check -Id 'USER-PCP-UNTOUCHED' -Ok ((Get-DirDigest -Root $userC) -eq $userDigestBefore) `
    -Detail "the user's config directory is byte-identical after seeding"

$outside = @($seedC.FilesWritten | Where-Object {
    -not ([System.IO.Path]::GetFullPath($_)).StartsWith(([System.IO.Path]::GetFullPath($pcpC).TrimEnd('\') + '\'), [System.StringComparison]::OrdinalIgnoreCase)
})
Add-Check -Id 'WRITES-CONTAINED' -Ok ($outside.Count -eq 0) `
    -Detail ("{0} file(s) written, all under <ourpcp>" -f @($seedC.FilesWritten).Count)

# The guard is structural: ask it to write outside and it must refuse.
$refused = $false
try {
    $sink = New-Object System.Collections.Generic.List[string]
    Write-AefosSeedFile -Root $pcpC -Path (Join-Path $userC 'environmentoptions.xml') -Content 'x' -Written $sink
} catch { $refused = $true }
Add-Check -Id 'WRITE-GUARD-REFUSES' -Ok $refused -Detail 'Write-AefosSeedFile refuses a path outside the target pcp'

# And the whole seed refuses a pcp that would land inside his tree / on his config.
$refusedInside = $false
try { [void](New-AefosIsolatedPcpSeed -LazarusDir $treeC -TargetPcp (Join-Path $treeC 'aefospcp')) } catch { $refusedInside = $true }
Add-Check -Id 'REFUSE-PCP-IN-TREE' -Ok $refusedInside -Detail 'a target pcp inside the user tree is refused'
$refusedHisPcp = $false
try { [void](New-AefosIsolatedPcpSeed -LazarusDir $treeC -TargetPcp $userC -UserPcp $userC) } catch { $refusedHisPcp = $true }
Add-Check -Id 'REFUSE-PCP-IS-HIS' -Ok $refusedHisPcp -Detail "a target pcp equal to the user's config dir is refused"

# ---------------------------------------------------------------------------
# 3. Shape: BuildMatrix at the ROOT, profile pointing at <pcp>\bin
# ---------------------------------------------------------------------------
Write-Head '-- 3. XML shape (the two silent-failure traps) --'

[xml]$envC = Get-Content -LiteralPath (Join-Path $pcpC 'environmentoptions.xml') -Raw
$rootMatrix = $envC.SelectSingleNode('/CONFIG/BuildMatrix')
$nestedMatrix = $envC.SelectSingleNode('/CONFIG/EnvironmentOptions/BuildMatrix')
Add-Check -Id 'MATRIX-AT-ROOT' -Ok (($null -ne $rootMatrix) -and ($null -eq $nestedMatrix)) `
    -Detail 'BuildMatrix sits next to EnvironmentOptions, not inside it (environmentopts.pp:1579 + :943)'

$ourItem = $envC.SelectSingleNode("/CONFIG/BuildMatrix/*[@ID='AefosPkgOutDir']")
$modesOk = ($null -ne $ourItem) -and ($ourItem.GetAttribute('Modes') -eq 'default') -and
           ($ourItem.GetAttribute('Type') -eq 'OutDir') -and ($ourItem.GetAttribute('Targets') -eq '*')
Add-Check -Id 'MATRIX-FITS' -Ok $modesOk `
    -Detail 'Type=OutDir, Targets=*, Modes names a literal mode (an empty pattern never fits)'

[xml]$miscC = Get-Content -LiteralPath (Join-Path $pcpC 'miscellaneousoptions.xml') -Raw
$target = $miscC.SelectSingleNode('/CONFIG/MiscellaneousOptions/BuildLazarusOptions/Profiles/Profile0/TargetDirectory')
$revInc = $miscC.SelectSingleNode('/CONFIG/MiscellaneousOptions/BuildLazarusOptions/Profiles/Profile0/UpdateRevisionInc')
Add-Check -Id 'PROFILE-TARGETS-BIN' -Ok (($null -ne $target) -and ($target.GetAttribute('Value') -eq (Join-Path $pcpC 'bin'))) `
    -Detail ("TargetDirectory = {0} (startlazarus only looks in <pcp>\bin)" -f $(if ($target) { $target.GetAttribute('Value') } else { '(missing)' }))
Add-Check -Id 'PROFILE-NO-REVINC' -Ok (($null -ne $revInc) -and ($revInc.GetAttribute('Value') -eq 'False')) `
    -Detail 'UpdateRevisionInc=False -- regenerating ide\revision.inc would write into his tree'

# <pcp>\units is SCORCHED EARTH: main.pp:1377 deletes that directory WHOLE on a
# version mismatch, and F0 watched it disappear. Our units live in <pcp>\bin\units
# (which survives only because the locked lazarus.exe sorts first). The seed must
# never put anything at <pcp>\units.
Add-Check -Id 'SEED-NO-UNITS-DIR' -Ok (-not (Test-Path -LiteralPath (Join-Path $pcpC 'units'))) `
    -Detail 'the seed creates nothing at <pcp>\units (main.pp:1377 deletes that directory whole)'

$miscName = Test-Path -LiteralPath (Join-Path $pcpC 'miscellaneousoptions.xml')
Add-Check -Id 'PROFILE-FILE-NAME' -Ok $miscName `
    -Detail 'the profile is in miscellaneousoptions.xml (a file named miscoptions.xml is ignored in silence)'

# ---------------------------------------------------------------------------
# 4. "Only ADD" -- his settings survive
# ---------------------------------------------------------------------------
Write-Head '-- 4. only ADD: the user settings we copied are preserved --'

$lang = $envC.SelectSingleNode('/CONFIG/EnvironmentOptions/Language')
$comp = $envC.SelectSingleNode('/CONFIG/EnvironmentOptions/CompilerFilename')
$oi   = $envC.SelectSingleNode('/CONFIG/EnvironmentOptions/Desktop/ObjectInspectorOptions')
Add-Check -Id 'KEEPS-HIS-LANGUAGE' -Ok (($null -ne $lang) -and ($lang.GetAttribute('ID') -eq 'de')) `
    -Detail 'his IDE language survived the copy (we do not force English on him)'
Add-Check -Id 'KEEPS-HIS-COMPILER' -Ok (($null -ne $comp) -and ($comp.GetAttribute('Value') -eq 'C:\his-own-fpc\fpc.exe')) `
    -Detail 'a compiler HE chose is kept; only a missing one is derived from the tree'
Add-Check -Id 'KEEPS-HIS-DESKTOP' -Ok ($null -ne $oi) -Detail 'his desktop/object-inspector block survived'

$hisItem = $envC.SelectSingleNode("/CONFIG/BuildMatrix/*[@ID='HisOwnEntry']")
$matrixCount = 0
[void][int]::TryParse($rootMatrix.GetAttribute('Count'), [ref]$matrixCount)
Add-Check -Id 'MATRIX-ADDITIVE' -Ok (($null -ne $hisItem) -and ($hisItem.Name -eq 'Item1') -and ($ourItem.Name -eq 'Item2') -and ($matrixCount -eq 2)) `
    -Detail ("his Item1 kept, ours appended as {0}, Count={1}" -f $(if ($ourItem) { $ourItem.Name } else { '?' }), $matrixCount)

# The stamp must be ours even when copied from a file that already had one.
$stampC = Test-AefosIsolatedPcpStamp -TargetPcp $pcpC -LazarusDir $treeC
Add-Check -Id 'STAMP-WINS-OVER-COPY' -Ok $stampC.Ok -Detail ("Version@Lazarus = '{0}' after copying his file" -f $stampC.Seeded)

# Re-seed: idempotent, and it must NOT wipe what lazbuild wrote into OUR file.
$miscPath = Join-Path $pcpC 'miscellaneousoptions.xml'
[xml]$injected = Get-Content -LiteralPath $miscPath -Raw
$buildOpts = $injected.SelectSingleNode('/CONFIG/MiscellaneousOptions/BuildLazarusOptions')
$list = $injected.CreateElement('StaticAutoInstallPackages')
$item = $injected.CreateElement('Item1')
$item.SetAttribute('Value', 'Aefos.Lazarus.IDE')
[void]$list.AppendChild($item)
$list.SetAttribute('Count', '1')
[void]$buildOpts.AppendChild($list)
$injected.Save($miscPath)

$seedC2 = New-AefosIsolatedPcpSeed -LazarusDir $treeC -TargetPcp $pcpC -UserPcp $userC
[xml]$miscC2 = Get-Content -LiteralPath $miscPath -Raw
$keptList = $miscC2.SelectSingleNode("/CONFIG/MiscellaneousOptions/BuildLazarusOptions/StaticAutoInstallPackages/Item1")
Add-Check -Id 'RESEED-KEEPS-LIST' -Ok (($null -ne $keptList) -and ($keptList.GetAttribute('Value') -eq 'Aefos.Lazarus.IDE')) `
    -Detail 'a re-seed preserves the install list lazbuild --add-package wrote into our file'
[xml]$envC2 = Get-Content -LiteralPath (Join-Path $pcpC 'environmentoptions.xml') -Raw
$matrixCount2 = 0
[void][int]::TryParse($envC2.SelectSingleNode('/CONFIG/BuildMatrix').GetAttribute('Count'), [ref]$matrixCount2)
Add-Check -Id 'RESEED-IDEMPOTENT' -Ok ($matrixCount2 -eq 2) `
    -Detail ("re-seeding updates our matrix entry in place; Count is still {0}" -f $matrixCount2)
Add-Check -Id 'RESEED-STILL-CONTAINED' -Ok (((Get-DirDigest -Root $userC) -eq $userDigestBefore) -and ((Get-DirDigest -Root $treeC) -eq $treeDigestBefore)) `
    -Detail ("{0} file(s) rewritten, still nothing on his side" -f @($seedC2.FilesWritten).Count)

# The optional pre-seeded install list (used by the component-import slice):
# Item1..ItemN, real Count, no holes.
$pcpD = Join-Path $WorkRoot 'pcp-d'
[void](New-AefosIsolatedPcpSeed -LazarusDir $treeC -TargetPcp $pcpD -StaticAutoInstallPackages @('Aefos.Lazarus.IDE', 'anchordockingdsgn', ''))
[xml]$miscD = Get-Content -LiteralPath (Join-Path $pcpD 'miscellaneousoptions.xml') -Raw
$listD = $miscD.SelectSingleNode('/CONFIG/MiscellaneousOptions/BuildLazarusOptions/StaticAutoInstallPackages')
$namesD = @($listD.ChildNodes | ForEach-Object { $_.Name })
Add-Check -Id 'SEEDED-LIST-NO-HOLES' -Ok (($listD.GetAttribute('Count') -eq '2') -and ($namesD -join ',') -eq 'Item1,Item2') `
    -Detail ("Count={0}, items={1} (an empty entry is dropped, never left as a hole)" -f $listD.GetAttribute('Count'), ($namesD -join ','))

# ---------------------------------------------------------------------------
# 5. The <pcp>\bin sort-order invariant + hygiene
# ---------------------------------------------------------------------------
Write-Head '-- 5. <pcp>\bin: the DeleteDirectory sort-order invariant --'

$bin = Join-Path $WorkRoot 'bin-under-test'
New-Item -ItemType Directory -Force -Path $bin | Out-Null
foreach ($f in @('lazarus.exe', 'libvterm.dll', 'sqlite3.dll', 'WebView2Loader.dll', 'lazarus.old.exe')) {
    Set-Content -LiteralPath (Join-Path $bin $f) -Value 'x' -Encoding Ascii
}
New-Item -ItemType Directory -Force -Path (Join-Path $bin 'units') | Out-Null

# NOT @(...): the engine returns the array as one pipeline item (leading comma
# in its return), and re-wrapping would nest it -- 3 risks would report as 1.
$riskClean = Get-AefosIsolatedBinRisk -BinDir $bin
Add-Check -Id 'BIN-CLEAN-IS-CLEAN' -Ok ($riskClean.Count -eq 0) `
    -Detail 'the real payload (3 DLLs + units\ + lazarus.old.exe) all sort AFTER lazarus.exe'

$cleared = Clear-AefosIsolatedBin -BinDir $bin
Add-Check -Id 'CLEARS-OLD-EXE' -Ok (($cleared -contains 'lazarus.old.exe') -and
                                    (-not (Test-Path -LiteralPath (Join-Path $bin 'lazarus.old.exe'))) -and
                                    (Test-Path -LiteralPath (Join-Path $bin 'lazarus.exe'))) `
    -Detail ("removed {0}; lazarus.exe untouched" -f (($cleared -join ', ')))

# SABOTAGE. A gate that never fails is not a gate: plant exactly what F0 proved
# lethal -- a file that sorts before lazarus.exe, and a DIRECTORY that does, since
# DeleteDirectory recurses into it before it ever reaches the locked exe.
Set-Content -LiteralPath (Join-Path $bin 'aaa-aefos-sabotage.dll') -Value 'x' -Encoding Ascii
New-Item -ItemType Directory -Force -Path (Join-Path $bin 'addons') | Out-Null
Set-Content -LiteralPath (Join-Path $bin '0-first.json') -Value 'x' -Encoding Ascii
$riskSab = Get-AefosIsolatedBinRisk -BinDir $bin
$names = @($riskSab | ForEach-Object { $_.Name })
$caught = ($names -contains 'aaa-aefos-sabotage.dll') -and ($names -contains 'addons') -and ($names -contains '0-first.json')
Add-Check -Id 'BIN-SABOTAGE-CAUGHT' -Ok $caught `
    -Detail ("{0} planted entry(ies) detected: {1}" -f $riskSab.Count, ($names -join ', '))
$dirCaught = @($riskSab | Where-Object { $_.Kind -eq 'directory' }).Count -eq 1
Add-Check -Id 'BIN-SABOTAGE-DIR' -Ok $dirCaught -Detail 'a DIRECTORY sorting before the exe is caught too, not just files'

# And with no exe there is nothing to protect -- must not throw, must not lie.
$emptyBin = Join-Path $WorkRoot 'bin-empty'
New-Item -ItemType Directory -Force -Path $emptyBin | Out-Null
Set-Content -LiteralPath (Join-Path $emptyBin 'aaa.dll') -Value 'x' -Encoding Ascii
$riskEmpty = Get-AefosIsolatedBinRisk -BinDir $emptyBin
Add-Check -Id 'BIN-RISK-EMPTY-SAFE' -Ok ($riskEmpty.Count -eq 0) `
    -Detail 'no lazarus.exe yet => no risk reported (and no crash on an empty array)'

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
Write-Host 'SEEDER TESTS COMPLETE.' -ForegroundColor Green
exit 0
