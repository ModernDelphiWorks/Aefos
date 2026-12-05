<#
.SYNOPSIS
  Assembles the "desktop" MCP addon bundle, zips it, computes the sha256, and
  emits a registry.json into a dist tree ready to be served.

.DESCRIPTION
  Produces the exact on-the-wire artifacts the Aefos CLI (aefos.exe) consumes
  (meta\aefos-addons-contract.md):

    <DistDir>\registry.json
    <DistDir>\addons\desktop\desktop-0.1.0.zip

  The zip carries a single top-level "desktop\" folder (the CLI validates this):

    desktop\addon.json
    desktop\mcp\server.json         (-> ~/.aefos\addons\desktop\mcp.json)
    desktop\tools\AefosDesktopMcp.exe  (-> ~/.aefos\addons\desktop\tools\...)

  The manifest declares artifacts { mcp:true, tools:true }: the installer's
  fixed-layout path renames mcp\server.json to addons\desktop\mcp.json AND
  refreshes the aggregate, while tools\ carries the EXE so the server binary
  travels with the bundle. Both land under ~/.aefos\addons\desktop.

.PARAMETER BaseUrl
  URL prefix the registry's `url` is built from. Defaults to the portal path;
  the local E2E overrides it to the http.server root. Pass an EMPTY string (or
  use -Local) to emit a RELATIVE `url` ("addons/<slug>/<zip>") instead of an
  absolute one: the offline installer bundles this dist beside registry.json and
  aefos.exe resolves the relative url against the registry's own directory (fully
  local, no download).

.PARAMETER Local
  Shortcut for -BaseUrl '' : emit a relative `url` for an offline/bundled dist.

.EXAMPLE
  pwsh -NoProfile -File mcps/desktop/addon/pack-desktop-addon.ps1 -DistDir out

.EXAMPLE
  # Offline bundle for the installer (relative url):
  pwsh -NoProfile -File mcps/desktop/addon/pack-desktop-addon.ps1 -Local
#>
[CmdletBinding()]
param(
  [string] $DistDir,
  [string] $BaseUrl = 'https://raw.githubusercontent.com/ModernDelphiWorks/aefos-addons/main',
  [string] $Version, # defaults to the addon.json version
  [switch] $Local    # emit a relative url (offline/bundled dist)
)

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path      # ...\mcps\desktop\addon
$mcpDir = Split-Path -Parent $here                            # ...\mcps\desktop
$repo = Split-Path -Parent (Split-Path -Parent $mcpDir)      # repo root

$slug = 'desktop'
$version = $Version
if (-not $version) {
  $version = (Get-Content (Join-Path $here 'addon.json') -Raw | ConvertFrom-Json).version
}
$exe = Join-Path $mcpDir 'bin\AefosDesktopMcp.exe'
if (-not (Test-Path $exe)) {
  throw "Server EXE not built: $exe  (run scripts/build-desktop-mcp.ps1 first)."
}

if (-not $DistDir) { $DistDir = Join-Path $mcpDir 'dist' }
$DistDir = [System.IO.Path]::GetFullPath($DistDir)

# --- clean staging + dist ---------------------------------------------------
$stage = Join-Path ([System.IO.Path]::GetTempPath()) ("aefos-pack-desktop-" + [guid]::NewGuid().ToString('N'))
$bundle = Join-Path $stage $slug
New-Item -ItemType Directory -Force -Path (Join-Path $bundle 'mcp')   | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $bundle 'tools') | Out-Null

Copy-Item (Join-Path $here 'addon.json')       (Join-Path $bundle 'addon.json')            -Force
Copy-Item (Join-Path $here 'mcp\server.json')  (Join-Path $bundle 'mcp\server.json')       -Force
Copy-Item $exe                                 (Join-Path $bundle 'tools\AefosDesktopMcp.exe') -Force

# --- zip (single top-level desktop\ folder) ---------------------------------
$zipRel = "addons/$slug/$slug-$version.zip"
$zipOut = Join-Path $DistDir ($zipRel -replace '/', '\')
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $zipOut) | Out-Null
if (Test-Path $zipOut) { Remove-Item $zipOut -Force }
Compress-Archive -Path $bundle -DestinationPath $zipOut -Force

# --- sha256 (lowercase hex) -------------------------------------------------
$sha = (Get-FileHash -Algorithm SHA256 -Path $zipOut).Hash.ToLower()

# --- registry url: absolute (portal/http) or relative (offline/bundled) ------
# -Local (or an empty -BaseUrl) emits a RELATIVE url so the bundled offline
# installer's aefos.exe resolves it against registry.json's own directory.
if ($Local -or [string]::IsNullOrWhiteSpace($BaseUrl)) {
  $url = $zipRel
} else {
  $url = "$($BaseUrl.TrimEnd('/'))/$zipRel"
}

# --- registry.json ----------------------------------------------------------
$addonJson = Get-Content (Join-Path $here 'addon.json') -Raw | ConvertFrom-Json
$registry = [ordered]@{
  schema = 1
  addons = @(
    [ordered]@{
      slug         = $slug
      name         = $addonJson.name
      version      = $version
      description  = $addonJson.description
      type         = 'mcp'
      trust        = 'official'
      url          = $url
      sha256       = $sha
      requirements = [ordered]@{ aefos_version = $addonJson.requirements.aefos_version }
    }
  )
}
$registryPath = Join-Path $DistDir 'registry.json'
$registry | ConvertTo-Json -Depth 8 | Set-Content -Path $registryPath -Encoding utf8

Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue

Write-Host "zip      : $zipOut" -ForegroundColor Green
Write-Host "sha256   : $sha" -ForegroundColor Green
Write-Host "registry : $registryPath" -ForegroundColor Green
Write-Host "url      : $url"

# Emit the sha for callers that capture stdout.
$sha
