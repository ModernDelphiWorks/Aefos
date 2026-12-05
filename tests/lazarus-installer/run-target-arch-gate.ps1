<#
.SYNOPSIS
    Prove the installer refuses a Lazarus whose architecture it cannot serve,
    BEFORE it builds anything -- and that an i386 target is untouched by the
    machinery that added the refusal.

.DESCRIPTION
    WHY THIS GATE EXISTS -- THE 0.24.7 "GREEN INSTALL, DEAD IDE" POST-MORTEM
    -----------------------------------------------------------------------
    A partner installed 0.24.7-beta on a 64-bit Lazarus (C:\lazarus64). The
    wizard ran to the end. The IDE was BUILT: FPC compiled every Aefos unit for
    x86_64 without one complaint, the installer said "Aefos AI (Lazarus)
    installed", and the two-IDE explanation dialog appeared. Then Windows put up

        lazarus.exe - O aplicativo nao pode ser inicializado corretamente
        (0xc000007b)

    STATUS_INVALID_IMAGE_FORMAT, raised by the loader before a single line of our
    code runs. The cause is structural, not a typo: this installer does NOT ship
    an IDE, it BUILDS one with the user's own FPC, so the product's architecture
    is HIS. The three runtime DLLs it does ship are fixed binaries, and all three
    are i386 (scripts\build-libvterm-fpc.ps1 and build-sqlite-fpc.ps1 refuse a
    64-bit gcc to this day). libvterm.dll is imported at LOAD TIME -- every
    vterm_* is `external cLibVTerm` in
    source\terminal\Core\Aefos.OTA.Terminal.Core.LibVTerm.pas -- so a 64-bit exe
    beside a 32-bit libvterm.dll cannot start at all.

    THE LESSON THE GATE ENCODES: every gate we had measured the wrong artifact.
    "Did it compile" was green. "Did the exe get produced" was green. What
    decides whether the IDE starts is the machine word of three C DLLs, and
    nobody was reading it. Worse, the one gate that could have caught it -- the
    runnable gate -- only ever ran on the architecture where the bug does not
    exist.

    WHAT THIS GATE DOES *NOT* CLAIM. It proves DETECTION and REFUSAL. It does not
    prove that a 64-bit Aefos IDE works, because it never builds one: there is no
    x86_64 payload yet. When the 64-bit DLLs exist, a real x86_64 Lazarus
    baseline still has to run the isolated round-trip gate. A fabricated tree can
    prove we say no correctly; only a real one can prove we say yes correctly.

.NOTES
    Exit 0 = every check passed. Exit 1 = at least one failed (each is named).
#>
[CmdletBinding()]
param(
    [string]$StageRoot = ''
)

$ErrorActionPreference = 'Stop'
$Here     = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent (Split-Path -Parent $Here)

. (Join-Path $RepoRoot 'scripts\aefos-laz-isolated-layout.ps1')
. (Join-Path $RepoRoot 'scripts\aefos-laz-seed-pcp.ps1')

if ([string]::IsNullOrWhiteSpace($StageRoot)) {
    $StageRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('aefos-arch-gate-' + [System.Guid]::NewGuid().ToString('N').Substring(0, 8))
}

$Script:Failures = 0
function Assert-That {
    param([string]$What, [bool]$Ok, [string]$Detail = '')
    if ($Ok) {
        Write-Host ("  ok    {0}" -f $What) -ForegroundColor Green
    } else {
        $Script:Failures++
        Write-Host ("  FAIL  {0}" -f $What) -ForegroundColor Red
        if ($Detail) { Write-Host ("        {0}" -f $Detail) -ForegroundColor Red }
    }
}

<#
.SYNOPSIS
    A Lazarus tree that is real enough for every question this gate asks, and
    fabricated on purpose.
.DESCRIPTION
    The files that matter here are read for their PE machine word and their
    directory names, never executed, so stock Windows binaries of the wanted
    architecture stand in for lazbuild/lazarus/fpc. That is what makes an x86_64
    case testable on a machine that has no 64-bit Lazarus -- and not having one
    is exactly why this defect shipped.
#>
function New-FakeLazarusTree {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][ValidateSet('i386', 'x86_64')][string]$Cpu
    )
    $triple = if ($Cpu -eq 'x86_64') { 'x86_64-win64' } else { 'i386-win32' }
    $donor  = if ($Cpu -eq 'x86_64') { "$env:SystemRoot\System32\where.exe" } else { "$env:SystemRoot\SysWOW64\where.exe" }
    if (-not (Test-Path -LiteralPath $donor)) { throw "No $Cpu donor binary at '$donor'." }
    New-Item -ItemType Directory -Force -Path (Join-Path $Path 'ide\packages\ideconfig') | Out-Null
    $binDir = Join-Path $Path ('fpc\3.2.2\bin\' + $triple)
    New-Item -ItemType Directory -Force -Path $binDir | Out-Null
    foreach ($n in @('lazbuild.exe', 'lazarus.exe')) { Copy-Item -LiteralPath $donor -Destination (Join-Path $Path $n) -Force }
    foreach ($n in @('fpc.exe', 'make.exe')) { Copy-Item -LiteralPath $donor -Destination (Join-Path $binDir $n) -Force }
    Set-Content -LiteralPath (Join-Path $Path 'ide\packages\ideconfig\version.inc') -Value "'4.8'" -NoNewline
    return $Path
}

Write-Host '=================================================================='
Write-Host ' Aefos AI - Lazarus edition - TARGET ARCHITECTURE gate'
Write-Host '=================================================================='
Write-Host ("stage : {0}" -f $StageRoot)

try {
    New-Item -ItemType Directory -Force -Path $StageRoot | Out-Null

    # -- 1. the PE reader itself, with a positive control on BOTH answers ------
    # Windows keeps a 64-bit and a 32-bit build of the same DLL at known paths.
    # A reader that always returned 'i386' would pass a one-sided test.
    Write-Host "`n-- 1. PE machine word --" -ForegroundColor Cyan
    Assert-That 'System32\kernel32.dll reads as x86_64' `
        ((Get-AefosPeMachine -Path "$env:SystemRoot\System32\kernel32.dll") -eq 'x86_64')
    Assert-That 'SysWOW64\kernel32.dll reads as i386' `
        ((Get-AefosPeMachine -Path "$env:SystemRoot\SysWOW64\kernel32.dll") -eq 'i386')
    Assert-That 'a non-PE file reads as empty, not as a guess' `
        ((Get-AefosPeMachine -Path (Join-Path $RepoRoot 'installer\lazarus\Aefos-Lazarus.iss')) -eq '')
    Assert-That 'a missing file reads as empty' `
        ((Get-AefosPeMachine -Path (Join-Path $StageRoot 'no-such-file.dll')) -eq '')

    # -- 2. target CPU of a Lazarus tree --------------------------------------
    Write-Host "`n-- 2. Target CPU from the user's lazbuild.exe --" -ForegroundColor Cyan
    $Laz64 = New-FakeLazarusTree -Path (Join-Path $StageRoot 'laz64') -Cpu 'x86_64'
    $Laz32 = New-FakeLazarusTree -Path (Join-Path $StageRoot 'laz32') -Cpu 'i386'
    Assert-That 'a 64-bit tree reports x86_64' ((Get-AefosLazarusTargetCpu -LazarusDir $Laz64) -eq 'x86_64')
    Assert-That 'a 32-bit tree reports i386'   ((Get-AefosLazarusTargetCpu -LazarusDir $Laz32) -eq 'i386')
    Assert-That 'an empty path reports nothing (caller decides, we do not guess)' `
        ((Get-AefosLazarusTargetCpu -LazarusDir '') -eq '')

    # -- 3. the toolchain triple is READ, not assumed --------------------------
    # The historical literal was 'i386-win32' in three places; on a 64-bit tree
    # that names an fpc.exe which is not there.
    Write-Host "`n-- 3. FPC triple derived from the tree --" -ForegroundColor Cyan
    $i64 = Get-AefosLazarusTreeInfo -LazarusDir $Laz64
    $i32 = Get-AefosLazarusTreeInfo -LazarusDir $Laz32
    Assert-That '64-bit tree derives x86_64-win64' `
        (($i64.FpcTriple -eq 'x86_64-win64') -and ($i64.FpcCpu -eq 'x86_64') -and ($i64.FpcOs -eq 'win64')) `
        ("got '{0}' ({1}/{2})" -f $i64.FpcTriple, $i64.FpcCpu, $i64.FpcOs)
    Assert-That '32-bit tree derives i386-win32 (unchanged from the literal it replaced)' `
        (($i32.FpcTriple -eq 'i386-win32') -and ($i32.FpcCpu -eq 'i386') -and ($i32.FpcOs -eq 'win32')) `
        ("got '{0}' ({1}/{2})" -f $i32.FpcTriple, $i32.FpcCpu, $i32.FpcOs)
    foreach ($pair in @(@{ I = $i64; N = '64-bit' }, @{ I = $i32; N = '32-bit' })) {
        Assert-That ("the {0} triple names an fpc.exe that exists" -f $pair.N) `
            (Test-Path -LiteralPath (Join-Path $pair.I.FpcPrefix ('bin\' + $pair.I.FpcTriple + '\fpc.exe')))
    }

    # -- 4. NO REGRESSION for i386 --------------------------------------------
    # The per-CPU folders are searched first, so the one thing that must be
    # proven is that adding them changed nothing for the architecture that
    # already worked: same files resolved, same verdict.
    Write-Host "`n-- 4. i386 resolves exactly as it did before --" -ForegroundColor Cyan
    function Get-ResolvedSet {
        param([string]$Root, [string]$Cpu)
        $out = @()
        foreach ($d in (Get-AefosIsolatedPayloadDlls -SourceRoot $Root -TargetCpu $Cpu)) {
            $f = ''
            foreach ($c in $d.Candidates) { if (Test-Path -LiteralPath $c) { $f = $c; break } }
            $out += ('{0}={1}' -f $d.Name, $f)
        }
        return $out
    }
    $before = Get-ResolvedSet -Root $RepoRoot -Cpu ''
    $after  = Get-ResolvedSet -Root $RepoRoot -Cpu 'i386'
    Assert-That 'the same three DLLs resolve with and without a target CPU' `
        (@(Compare-Object $before $after).Count -eq 0) `
        (($before -join ' | ') + '  vs  ' + ($after -join ' | '))
    $ok32 = @(Test-AefosPayloadDllArchitecture -SourceRoot $RepoRoot -TargetCpu 'i386')
    Assert-That 'all three shipped DLLs satisfy an i386 target' `
        (($ok32.Count -eq 3) -and (@($ok32 | Where-Object { -not $_.Ok }).Count -eq 0))

    # -- 5. the mismatch is SEEN, and named correctly --------------------------
    #
    # STAGED, NOT $RepoRoot, AND THAT MATTERS. This gate was first written when the
    # repo had no 64-bit DLLs, so "an x86_64 target against the i386 payload" could
    # be asked of the checkout directly. The moment the x86_64 payload was actually
    # produced, that question started answering itself the other way -- the gate
    # would have gone green while testing nothing. A gate whose meaning depends on
    # what happens to be lying in the tree is not a gate, so the i386-only payload
    # is built here on purpose.
    #
    # The .lpk and the source spot-check are copied in because the install engine
    # refuses on THEIR absence first (exit 2 as well); without them, step 8 would
    # pass for the wrong reason and prove nothing about architecture.
    Write-Host "`n-- 5. An x86_64 target against an i386-only payload --" -ForegroundColor Cyan
    $only32 = Join-Path $StageRoot 'payload-i386'
    New-Item -ItemType Directory -Force -Path (Join-Path $only32 'packages\Lazarus') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $only32 'source\lazarus\ide') | Out-Null
    Copy-Item -LiteralPath (Join-Path $RepoRoot 'packages\Lazarus\Aefos.Lazarus.IDE.lpk') `
              -Destination (Join-Path $only32 'packages\Lazarus\Aefos.Lazarus.IDE.lpk') -Force
    Copy-Item -LiteralPath (Join-Path $RepoRoot 'source\lazarus\ide\Aefos.Lazarus.Register.pas') `
              -Destination (Join-Path $only32 'source\lazarus\ide\Aefos.Lazarus.Register.pas') -Force
    foreach ($n in @('libvterm.dll', 'sqlite3.dll', 'WebView2Loader.dll')) {
        $src = @((Join-Path $RepoRoot ('installer\lazarus\redist\' + $n)),
                 (Join-Path $RepoRoot ('installer\lazarus\' + $n))) |
               Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        Copy-Item -LiteralPath $src -Destination (Join-Path $only32 $n) -Force
    }
    Assert-That 'the staged payload really is i386-only' `
        ((@(Test-AefosPayloadDllArchitecture -SourceRoot $only32 -TargetCpu 'i386' | Where-Object { -not $_.Ok }).Count -eq 0) -and
         (-not (Test-Path -LiteralPath (Join-Path $only32 'x86_64'))))
    $bad = @(Test-AefosPayloadDllArchitecture -SourceRoot $only32 -TargetCpu 'x86_64')
    Assert-That 'every shipped DLL is rejected' (($bad.Count -eq 3) -and (@($bad | Where-Object { $_.Ok }).Count -eq 0))
    $vterm = $bad | Where-Object { $_.Name -ieq 'libvterm.dll' }
    Assert-That 'libvterm is called out as the LOAD-TIME import (the 0xc000007b one)' `
        (($null -ne $vterm) -and ($vterm.Detail -match 'LOAD TIME')) ("detail: {0}" -f $vterm.Detail)

    # -- 6. A FOLDER NAME IS A CLAIM, NOT A FACT ------------------------------
    # The sabotage that matters: a redist\x86_64\ directory holding a 32-bit DLL.
    # Resolution would happily pick it. Only the machine word catches it, and the
    # whole design rests on the guard reading bytes rather than trusting a path.
    Write-Host "`n-- 6. Sabotage: an x86_64 folder holding a 32-bit DLL --" -ForegroundColor Cyan
    $fakePayload = Join-Path $StageRoot 'payload'
    New-Item -ItemType Directory -Force -Path (Join-Path $fakePayload 'x86_64') | Out-Null
    foreach ($n in @('libvterm.dll', 'sqlite3.dll', 'WebView2Loader.dll')) {
        $src = @((Join-Path $RepoRoot ('installer\lazarus\redist\' + $n)),
                 (Join-Path $RepoRoot ('installer\lazarus\' + $n))) |
               Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        Copy-Item -LiteralPath $src -Destination (Join-Path $fakePayload ('x86_64\' + $n)) -Force
    }
    $sab = @(Test-AefosPayloadDllArchitecture -SourceRoot $fakePayload -TargetCpu 'x86_64')
    Assert-That 'the mislabelled folder is resolved (so the trap is armed)' `
        ((@($sab | Where-Object { $_.Path -like '*\x86_64\*' }).Count -eq 3))
    Assert-That 'and rejected anyway, on the machine word' `
        ((@($sab | Where-Object { $_.Ok }).Count -eq 0))

    # -- 7. the installer's declared payload cannot drift from what is on disk --
    # PayloadCpus in the .iss is computed by ISPP FileExists. If someone ever
    # replaces it with a hand-typed constant, this check is what notices.
    Write-Host "`n-- 7. Aefos-Lazarus.iss declares its architectures from disk --" -ForegroundColor Cyan
    $issText = Get-Content -LiteralPath (Join-Path $RepoRoot 'installer\lazarus\Aefos-Lazarus.iss') -Raw
    Assert-That 'PayloadCpus is derived with FileExists, not typed' `
        ($issText -match '(?s)#define\s+PayloadCpus\s+"i386".*?#if\s+FileExists\(.*?redist\\x86_64\\libvterm\.dll')
    Assert-That 'the wizard consults the architecture gate' `
        ($issText -match 'LazarusTargetCpuAccepted\(LazPage\.Values\[0\]\)')
    Assert-That 'the wizard reads the CPU through the shipped engine module, not a private copy' `
        ($issText -match 'Get-AefosLazarusTargetCpu')

    # -- 8. THE REFUSAL ITSELF, end to end ------------------------------------
    # The engine is run for real against the fabricated 64-bit tree. Two things
    # are asserted, and the second is the important one: refusing AFTER writing
    # would still leave the user with a half-installed product.
    Write-Host "`n-- 8. The engine refuses, and writes nothing --" -ForegroundColor Cyan
    $pcp  = Join-Path $StageRoot 'target-pcp'
    $user = Join-Path $StageRoot 'user-pcp'
    $engine = Join-Path $RepoRoot 'scripts\aefos-laz-install-isolated.ps1'
    $log = & powershell -NoProfile -ExecutionPolicy Bypass -File $engine `
        -LazarusDir $Laz64 -TargetPcp $pcp -UserPcp $user -SourceRoot $only32 -NoShortcut 2>&1
    $code = $LASTEXITCODE
    Assert-That 'exit code 2 (refused before building), not 1 (build failed)' ($code -eq 2) ("got exit {0}" -f $code)
    Assert-That 'the install target was never created' (-not (Test-Path -LiteralPath $pcp))
    Assert-That 'the refusal names the architecture it cannot serve' (($log -join "`n") -match 'no x86_64 build of the runtime libraries')
    Assert-That 'the refusal states the user tree was not touched' (($log -join "`n") -match 'your own Lazarus was not touched')
    # It must refuse for the RIGHT reason. The engine has other exit-2 paths (no
    # .lpk, incomplete source tree), and one of those firing instead would make
    # every assertion above pass while proving nothing.
    Assert-That 'it got as far as reading the target CPU (so it refused on architecture)' `
        (($log -join "`n") -match 'target CPU\s*:\s*x86_64')

    # -- 8b. AND IT STOPS REFUSING when the payload is there -------------------
    # The other half of the claim, and the one that decides whether shipping the
    # 64-bit DLLs actually changes anything. Same fabricated 64-bit tree, same
    # engine, a payload that now carries x86_64\: the architecture check must pass
    # and the engine must move ON to the build (which then fails for an unrelated
    # reason - the tree is fabricated, its lazbuild.exe is a stand-in - and that is
    # exactly the boundary this gate can reach; a real 64-bit build needs a real
    # 64-bit Lazarus).
    Write-Host "`n-- 8b. With an x86_64 payload, the refusal lifts --" -ForegroundColor Cyan
    $with64 = Join-Path $StageRoot 'payload-x86_64'
    Copy-Item -LiteralPath $only32 -Destination $with64 -Recurse -Force
    New-Item -ItemType Directory -Force -Path (Join-Path $with64 'x86_64') | Out-Null
    $have64 = $true
    foreach ($n in @('libvterm.dll', 'sqlite3.dll', 'WebView2Loader.dll')) {
        $src = Join-Path $RepoRoot ('installer\lazarus\redist\x86_64\' + $n)
        if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination (Join-Path $with64 ('x86_64\' + $n)) -Force }
        else { $have64 = $false }
    }
    if (-not $have64) {
        # Say it out loud rather than skip quietly: a silently absent half of the
        # claim reads as "covered" on a green run.
        Write-Host '  SKIP  no x86_64 payload in this checkout (build it with' -ForegroundColor DarkYellow
        Write-Host '        build-lazarus-installer.ps1 on a box with an x86_64 gcc)' -ForegroundColor DarkYellow
    } else {
        $ok64 = @(Test-AefosPayloadDllArchitecture -SourceRoot $with64 -TargetCpu 'x86_64')
        Assert-That 'all three x86_64 DLLs satisfy an x86_64 target' `
            (($ok64.Count -eq 3) -and (@($ok64 | Where-Object { -not $_.Ok }).Count -eq 0))
        Assert-That 'and the i386 flat copies still satisfy an i386 target (both served at once)' `
            (@(Test-AefosPayloadDllArchitecture -SourceRoot $with64 -TargetCpu 'i386' | Where-Object { -not $_.Ok }).Count -eq 0)
        $pcp2 = Join-Path $StageRoot 'target-pcp-64'
        $log2 = & powershell -NoProfile -ExecutionPolicy Bypass -File $engine `
            -LazarusDir $Laz64 -TargetPcp $pcp2 -UserPcp $user -SourceRoot $with64 -NoShortcut 2>&1
        Assert-That 'the engine no longer refuses on architecture' `
            (($log2 -join "`n") -match 'All 3 runtime libraries match your x86_64 Lazarus') `
            'the refusal did not lift with the payload present'
    }

    # -- 9. unknown architecture FAILS OPEN ------------------------------------
    # A tree whose lazbuild cannot be read must not become an unusable install:
    # the same policy the version gate follows, for the same reason.
    Write-Host "`n-- 9. An unreadable architecture does not block --" -ForegroundColor Cyan
    $weird = Join-Path $StageRoot 'weird'
    New-Item -ItemType Directory -Force -Path $weird | Out-Null
    Set-Content -LiteralPath (Join-Path $weird 'lazbuild.exe') -Value 'not a PE at all'
    Assert-That 'a non-PE lazbuild.exe yields no verdict rather than a wrong one' `
        ((Get-AefosLazarusTargetCpu -LazarusDir $weird) -eq '')

    Write-Host ''
    if ($Script:Failures -eq 0) {
        Write-Host 'TARGET ARCHITECTURE GATE PASSED.' -ForegroundColor Green
        Write-Host 'Note: this proves we refuse x86_64 correctly. It does NOT prove a 64-bit' -ForegroundColor DarkGray
        Write-Host 'Aefos IDE works - that needs a real x86_64 Lazarus and an x86_64 payload.' -ForegroundColor DarkGray
        exit 0
    }
    Write-Host ("TARGET ARCHITECTURE GATE FAILED: {0} check(s)." -f $Script:Failures) -ForegroundColor Red
    exit 1
} finally {
    Remove-Item -Recurse -Force $StageRoot -ErrorAction SilentlyContinue
}
