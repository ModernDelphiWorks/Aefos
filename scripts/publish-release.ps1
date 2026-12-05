<#
  publish-release.ps1 - the ONE way to publish an Aefos public release.

  Encapsulates the release STANDARD so every release is identical and goes to the
  RIGHT place: the PUBLIC repo ModernDelphiWorks/Aefos - NEVER the code repo
  Aefos-AI (the local git remote). This is the only sanctioned way to ship a
  release; do not run `gh release create` by hand.

  What it guarantees, every time:
    - target repo = ModernDelphiWorks/Aefos (public), tag vX.Y.Z, marked Latest
    - title       = "Aefos AI X.Y.Z"  (or "Aefos AI X.Y.Z-beta" with -Beta)
    - standard notes: intro + What's new (from -NotesFile) + Install (download
      from the Assets, NOT from pubpascal.dev) + SHA-256 + Full changelog link
      + "Learn more about Aefos: www.pubpascal.dev" (a site link, never a download)
    - uploads the installer + a freshly computed .sha256
    - idempotent: if the tag already exists it EDITS it (notes/title/assets), so
      it can also bring an already-published release up to standard.
    - public CHANGELOG.md: after publishing it commits the release section
      ("## [X.Y.Z] - date" + the same notes) under [Unreleased] in the PUBLIC
      repo's CHANGELOG.md and refreshes the compare link refs, so the
      "Full changelog" link in the notes is never stale. Idempotent: an existing
      section for the version is replaced (in-place republish pattern).

  It does NOT build BPLs. Build first (scripts\build-packages.ps1 +
  installer\build-installer.ps1), then run this.

  Usage:
    pwsh -File scripts\publish-release.ps1 -NotesFile docs\release-notes\0.24.1.md
    pwsh -File scripts\publish-release.ps1 -NotesFile ... -DryRun     # preview only
    pwsh -File scripts\publish-release.ps1 -NotesFile ... -Beta       # pre-release (adds -beta)
    pwsh -File scripts\publish-release.ps1 -NotesFile ... -ChangelogOnly  # backfill/retry
                                          # just the public CHANGELOG.md commit
#>
[CmdletBinding()]
param(
  # Version to ship. Default: read from installer\Aefos.iss (#define AppVer), so it
  # always matches the build you just made.
  [string]$Version = '',
  # Markdown file with this release's "What's new" bullets (the only per-release text).
  [Parameter(Mandatory = $true)] [string]$NotesFile,
  # Installer path. Default: installer\Output\Aefos-Setup-<Version>.exe
  [string]$Installer = '',
  # PUBLIC release repo. Hard default so the target is never wrong by accident.
  [string]$Repo = 'ModernDelphiWorks/Aefos',
  # Pre-release: adds the -beta suffix and the GitHub pre-release flag. The
  # DEFAULT is GA -- the product stopped being beta at 1.5.2, and a default that
  # says otherwise ships the wrong label the moment someone forgets a switch.
  [switch]$Beta,
  # Print the exact release that WOULD be published, then stop.
  [switch]$DryRun,
  # Publish the release but leave the public CHANGELOG.md alone.
  [switch]$SkipChangelog,
  # Only commit the CHANGELOG.md section (no installer needed, nothing published).
  # For backfilling a missed entry or retrying after a failed changelog commit.
  [switch]$ChangelogOnly,
  # CHANGELOG entry date (yyyy-MM-dd). Default: today. Override when backfilling
  # an entry for a release published on an earlier day.
  [string]$Date = ''
)

$ErrorActionPreference = 'Stop'
if ($SkipChangelog -and $ChangelogOnly) { throw "-SkipChangelog and -ChangelogOnly are mutually exclusive." }
$root = Split-Path -Parent $PSScriptRoot
$iss  = Join-Path $root 'installer\Aefos.iss'

# 1) Version - from Aefos.iss unless overridden, so it matches the staged build.
if (-not $Version) {
  if (-not (Test-Path $iss)) { throw "Aefos.iss not found at $iss" }
  $m = Select-String -Path $iss -Pattern '#define\s+AppVer\s+"([0-9.]+)"'
  if (-not $m) { throw "Could not read AppVer from $iss" }
  $Version = $m.Matches[0].Groups[1].Value
}
if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "Version must be x.y.z. Got: '$Version'" }

# 2) Installer + freshly computed sha256 sidecar (not needed for -ChangelogOnly).
if (-not $ChangelogOnly) {
  if (-not $Installer) { $Installer = Join-Path $root "installer\Output\Aefos-Setup-$Version.exe" }
  if (-not (Test-Path $Installer)) {
    throw "Installer not found: $Installer`nBuild it first: build-packages.ps1 then installer\build-installer.ps1."
  }
  $exeName = Split-Path $Installer -Leaf
  $hash    = (Get-FileHash $Installer -Algorithm SHA256).Hash.ToLower()
  $shaFile = "$Installer.sha256"
  "$hash  $exeName" | Set-Content $shaFile -Encoding ascii
}

# 3) Per-release "What's new".
if (-not (Test-Path $NotesFile)) { throw "Notes file not found: $NotesFile" }
$whatsNew = (Get-Content $NotesFile -Raw).Trim()
if (-not $whatsNew) { throw "Notes file is empty: $NotesFile" }

# 4) Standard notes (single-quoted template + token replace = no PS escaping traps).
$template = @'
In-process MCP server + Chat + Terminal for RAD Studio, from **Delphi 10 Seattle (BDS 17.0) through Delphi 13 (BDS 37.0)** — including Delphi 13's separate 64-bit IDE. The installer detects your installed versions and lets you pick.

> **Aefos AI is free software, licensed under the GNU GPL v3** (with two additional
> permissions — see `ADDITIONAL-PERMISSIONS.md`). You may use it to build proprietary,
> closed-source software: the code Aefos writes for you is yours.
> The "Source code (zip / tar.gz)" archives below are auto-generated by GitHub: they
> are a snapshot of this repository at the tag, and since the code was opened they
> ARE the product source. To build it yourself, see "Build from source" in the README.
> 👉 To install: close RAD Studio, then download **{EXE}** from the Assets below and run it.

### What's new
{WHATSNEW}

### Supply chain / integrity
- 📦 **SBOM** (CycloneDX 1.5): https://github.com/{REPO}/tree/main/sbom
- 🔒 **Security policy**: https://github.com/{REPO}/blob/main/SECURITY.md
- **SHA-256** (`{EXE}`): `{HASH}`

---
**Full changelog:** https://github.com/{REPO}/blob/main/CHANGELOG.md
Learn more about Aefos: www.pubpascal.dev
'@
$tag   = "v$Version"
$title = if ($Beta) { "Aefos AI $Version-beta" } else { "Aefos AI $Version" }
$label = if ($Beta) { "$Version-beta" } else { $Version }   # CHANGELOG heading, e.g. [1.5.2] / [0.30.0-beta]

$body = $null
if (-not $ChangelogOnly) {
  $body = $template.Replace('{WHATSNEW}', $whatsNew).Replace('{EXE}', $exeName).Replace('{HASH}', $hash).Replace('{REPO}', $Repo)
}

# 5) Public CHANGELOG.md - compute the new content (committed after the publish).
#    The section is the same NotesFile text under "## [label] - date", inserted
#    right below "## [Unreleased]"; the compare link refs at the bottom are
#    refreshed. If the section already exists it is REPLACED (in-place republish).
$clNew = $null
$clSha = $null
$clPath = "repos/$Repo/contents/CHANGELOG.md"
if (-not $SkipChangelog) {
  $clRaw = & gh api $clPath
  if ($LASTEXITCODE -ne 0) { throw "Could not fetch CHANGELOG.md from $Repo ($LASTEXITCODE)" }
  $clJson = $clRaw | ConvertFrom-Json
  $clSha  = $clJson.sha
  $clText = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($clJson.content -replace '\s', '')))

  if (-not $Date) { $Date = Get-Date -Format 'yyyy-MM-dd' }
  if ($Date -notmatch '^\d{4}-\d{2}-\d{2}$') { throw "-Date must be yyyy-MM-dd. Got: '$Date'" }
  $section = "## [$label] - $Date`n`n$whatsNew"
  $labelRx = [regex]::Escape($label)
  if ($clText -match "(?m)^## \[$labelRx\]") {
    # Section exists: replace it whole (up to the next section or the link-ref block).
    $clNew = [regex]::Replace($clText, "(?ms)^## \[$labelRx\].*?(?=^## \[|^\[Unreleased\]:)", ("$section`n`n" -replace '\$', '$$$$'))
  } else {
    $unrel = '## [Unreleased]'
    $pos = $clText.IndexOf($unrel)
    if ($pos -lt 0) { throw "CHANGELOG.md has no '## [Unreleased]' marker - refusing to guess where the section goes." }
    $clNew = $clText.Insert($pos + $unrel.Length, "`n`n$section")
  }

  # Link refs: [Unreleased] compares from the NEW tag; the new label gets prev...new.
  if ($clNew -match '(?m)^\[Unreleased\]:\s*\S*?/compare/v([0-9][0-9.]*)\.\.\.HEAD\s*$') {
    $prev = $Matches[1]
    if ($prev -ne $Version) {
      $refLines = "[Unreleased]: https://github.com/$Repo/compare/v$Version...HEAD`n" +
                  "[$label]: https://github.com/$Repo/compare/v$prev...v$Version"
      $clNew = $clNew -replace '(?m)^\[Unreleased\]:.*$', $refLines
    }
  } else {
    Write-Warning "CHANGELOG.md link refs not recognized - section updated, refs left untouched."
  }
}

if ($DryRun) {
  if (-not $ChangelogOnly) {
    Write-Host "=== DRY RUN - would publish to $Repo ===" -ForegroundColor Yellow
    Write-Host "tag:    $tag"
    Write-Host "title:  $title  (prerelease=$([bool]$Beta))"
    Write-Host "assets: $exeName + $($exeName).sha256"
    Write-Host "--- notes ---`n$body"
  }
  if (-not $SkipChangelog) {
    Write-Host "=== DRY RUN - would commit to $Repo CHANGELOG.md ===" -ForegroundColor Yellow
    if ($clNew -eq $clText) {
      Write-Host "(already up to date - no commit)"
    } else {
      Write-Host "--- section ---`n$section"
      Write-Host "--- link refs ---"
      ($clNew -split "`n") | Where-Object { $_ -match '^\[(Unreleased|' + $labelRx + ')\]:' } | ForEach-Object { Write-Host $_ }
    }
  }
  return
}

# 6) Publish - create, or EDIT if the tag already exists (idempotent / fix-up).
if (-not $ChangelogOnly) {
  $tmp = Join-Path ([System.IO.Path]::GetTempPath()) "aefos-relnotes-$Version.md"
  $body | Set-Content $tmp -Encoding utf8

  & gh release view $tag --repo $Repo *> $null
  $exists = ($LASTEXITCODE -eq 0)

  if ($exists) {
    Write-Host "Release $tag exists - editing to standard..." -ForegroundColor DarkGray
    $editArgs = @('release','edit',$tag,'--repo',$Repo,'--title',$title,'--notes-file',$tmp)
    if ($Beta) { $editArgs += @('--prerelease=true') } else { $editArgs += @('--prerelease=false', '--latest') }
    & gh @editArgs
    if ($LASTEXITCODE -ne 0) { throw "gh release edit failed ($LASTEXITCODE)" }
    & gh release upload $tag $Installer $shaFile --repo $Repo --clobber
    if ($LASTEXITCODE -ne 0) { throw "gh release upload failed ($LASTEXITCODE)" }
  } else {
    $createArgs = @('release','create',$tag,$Installer,$shaFile,'--repo',$Repo,'--title',$title,'--notes-file',$tmp)
    if ($Beta) { $createArgs += '--prerelease' } else { $createArgs += '--latest' }
    & gh @createArgs
    if ($LASTEXITCODE -ne 0) { throw "gh release create failed ($LASTEXITCODE)" }
  }

  Write-Host "Published $title  ->  https://github.com/$Repo/releases/tag/$tag" -ForegroundColor Green
}

# 7) Commit the CHANGELOG.md section to the public repo (the Full changelog link).
if (-not $SkipChangelog) {
  if ($clNew -eq $clText) {
    Write-Host "CHANGELOG.md already has the [$label] section - nothing to commit." -ForegroundColor DarkGray
  } else {
    try {
      $clPayload = Join-Path ([System.IO.Path]::GetTempPath()) "aefos-changelog-$Version.json"
      @{
        message = "docs(changelog): add $label"
        content = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($clNew))
        sha     = $clSha
      } | ConvertTo-Json | Set-Content $clPayload -Encoding ascii
      & gh api -X PUT $clPath --input $clPayload --jq '.commit.sha' | ForEach-Object {
        Write-Host "CHANGELOG.md updated ($label) - commit $_" -ForegroundColor Green
      }
      if ($LASTEXITCODE -ne 0) { throw "gh api PUT CHANGELOG.md failed ($LASTEXITCODE)" }
    } catch {
      if (-not $ChangelogOnly) {
        Write-Warning "Release IS published, but the CHANGELOG.md commit failed: $_"
        Write-Warning "Retry just this step: publish-release.ps1 -NotesFile <same> -ChangelogOnly $(if ($Beta) {'-Beta'})"
      }
      throw
    }
  }
}
