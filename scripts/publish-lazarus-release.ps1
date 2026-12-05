<#
  publish-lazarus-release.ps1 - the ONE way to publish an Aefos LAZARUS release.

  Twin of scripts\publish-release.ps1 (the Delphi one), for the Lazarus edition.
  Both editions ship from the SAME public repo (ModernDelphiWorks/Aefos), kept
  apart by EDITION-DISTINCT tags so their versions never collide:
    - Delphi : tag vX.Y.Z            (publish-release.ps1)
    - Lazarus: tag lazarus-vX.Y.Z    (this script)
  The Lazarus edition versions INDEPENDENTLY of the Delphi one (its own 0.x beta
  line; 1.0.0 is reserved for its GA, mirroring the Delphi edition's history).

  Publishing target is HARD-DEFAULTED to the PUBLIC repo ModernDelphiWorks/Aefos -
  NEVER the code repo Aefos-AI (the local git remote), which holds only source.

  What it does:
    - version = AppVer read from installer\lazarus\Aefos-Lazarus.iss (matches the
      installer you just built), e.g. "0.21.7-beta". Override with -Version.
    - installer = installer\lazarus\Output\Aefos-Lazarus-Setup-<ver>.exe (default).
    - uploads the installer + a freshly computed .sha256 sidecar.
    - tag "lazarus-v<ver>", title "Aefos AI (Lazarus) <ver>".
    - pre-release unless -Stable (or the version has no -beta/-alpha/-rc suffix
      AND -Stable is passed).
    - idempotent: if the tag exists it EDITS it (title/notes/assets --clobber).

  Usage:
    pwsh -File scripts\publish-lazarus-release.ps1 -NotesFile installer\lazarus\RELEASE-NOTES-<ver>.md
    pwsh -File scripts\publish-lazarus-release.ps1 -NotesFile ... -DryRun    # print, do not publish
    pwsh -File scripts\publish-lazarus-release.ps1 -Version 0.21.7-beta -NotesFile ...
#>
[CmdletBinding()]
param(
  # Version to ship. Default: AppVer from installer\lazarus\Aefos-Lazarus.iss.
  [string]$Version = '',
  # Markdown file with this release's notes.
  [Parameter(Mandatory = $true)] [string]$NotesFile,
  # Installer path. Default: installer\lazarus\Output\Aefos-Lazarus-Setup-<Version>.exe
  [string]$Installer = '',
  # PUBLIC release repo. Hard default so the target is never wrong by accident.
  [string]$Repo = 'ModernDelphiWorks/Aefos',
  # GA release: not flagged as pre-release on GitHub. (Use a version WITHOUT a
  # -beta suffix for a real GA.)
  [switch]$Stable,
  # Print the exact release that WOULD be published, then stop.
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$iss  = Join-Path $root 'installer\lazarus\Aefos-Lazarus.iss'

# Never target the source repo by accident.
if ($Repo -match 'Aefos-AI') {
  throw "Refusing to publish to '$Repo': Aefos-AI holds ONLY source. Releases go to ModernDelphiWorks/Aefos."
}

# 1) Version - from Aefos-Lazarus.iss unless overridden (matches the built installer).
if (-not $Version) {
  if (-not (Test-Path $iss)) { throw "Aefos-Lazarus.iss not found at $iss" }
  $m = Select-String -Path $iss -Pattern '#define\s+AppVer\s+"([^"]+)"'
  if (-not $m) { throw "Could not read AppVer from $iss" }
  $Version = $m.Matches[0].Groups[1].Value
}
# Accept x.y.z optionally with a -beta / -alpha / -rc[.n] suffix (the Lazarus .iss
# carries the suffix in AppVer, unlike the Delphi one).
if ($Version -notmatch '^\d+\.\d+\.\d+(-(beta|alpha|rc)(\.\d+)?)?$') {
  throw "Version must be x.y.z or x.y.z-beta/-alpha/-rc. Got: '$Version'"
}

$isPre = -not $Stable
if ($Stable -and ($Version -match '-(beta|alpha|rc)')) {
  throw "-Stable was passed but the version '$Version' carries a pre-release suffix. Drop the suffix for a GA."
}

# 2) Installer + freshly computed sha256 sidecar.
if (-not $Installer) {
  $Installer = Join-Path $root "installer\lazarus\Output\Aefos-Lazarus-Setup-$Version.exe"
}
if (-not (Test-Path $Installer)) {
  throw "Installer not found: $Installer`nBuild it first: installer\lazarus\build-lazarus-installer.ps1."
}
if (-not (Test-Path $NotesFile)) { throw "Notes file not found: $NotesFile" }

$exeName = Split-Path $Installer -Leaf
$shaFile = "$Installer.sha256"
$sha = (Get-FileHash $Installer -Algorithm SHA256).Hash.ToLower()
"$sha  $exeName" | Set-Content $shaFile -Encoding ascii

$tag   = "lazarus-v$Version"
$title = "Aefos AI (Lazarus) $Version"

Write-Host "Repo      : $Repo" -ForegroundColor Cyan
Write-Host "Tag       : $tag"
Write-Host "Title     : $title"
Write-Host "Prerelease: $isPre"
Write-Host "Installer : $exeName ($([math]::Round((Get-Item $Installer).Length/1MB,2)) MB)"
Write-Host "sha256    : $sha"
Write-Host "Notes     : $NotesFile"

if ($DryRun) { Write-Host "`n[DryRun] Nothing published." -ForegroundColor Yellow; return }

# 3) Publish (idempotent): edit the tag if it already exists, else create it.
& gh release view $tag --repo $Repo *> $null
if ($LASTEXITCODE -eq 0) {
  Write-Host "`nTag exists -> editing." -ForegroundColor DarkGray
  & gh release edit $tag --repo $Repo --title $title --notes-file $NotesFile --prerelease="$($isPre.ToString().ToLower())"
  if ($LASTEXITCODE -ne 0) { throw "gh release edit failed ($LASTEXITCODE)" }
  & gh release upload $tag $Installer $shaFile --repo $Repo --clobber
  if ($LASTEXITCODE -ne 0) { throw "gh release upload failed ($LASTEXITCODE)" }
} else {
  $createArgs = @('release','create',$tag,$Installer,$shaFile,'--repo',$Repo,'--title',$title,'--notes-file',$NotesFile)
  if ($isPre) { $createArgs += '--prerelease' }
  & gh @createArgs
  if ($LASTEXITCODE -ne 0) { throw "gh release create failed ($LASTEXITCODE)" }
}

Write-Host "`nPublished -> https://github.com/$Repo/releases/tag/$tag" -ForegroundColor Green
