<#
  Headless repro + fix proof for the Codex MCP "user cancelled" field bug
  (2026-07-15). codex-cli 0.144.4, ChatGPT-account backend.

  SYMPTOM (field report): in the chat with the Codex executor, gpt-5.5 answers
  but every aefos MCP tool call comes back "user cancelled MCP tool call"
  (GetIDEVersion, GetActiveProject). Nobody cancelled anything.

  ROOT CAUSE (proven below): `codex exec` HARD-FORCES `approval: never` and runs
  with `sandbox: read-only` by default. Overriding the approval policy is
  ignored (`-c approval_policy=on-request|untrusted` -> banner still shows
  `never`) and `workspace-write` is clamped back down to `read-only`. Under
  read-only + never, Codex classifies an MCP tool invocation as an action it
  cannot contain in the sandbox and, with no way to ask, AUTO-DENIES it — which
  the model sees as "user cancelled MCP tool call". The only sandbox `exec` lets
  through that permits the MCP call to run is `danger-full-access`.

  FIX (driver): when AgentMode wires the aefos MCP, add `--sandbox
  danger-full-access` to the `codex exec` args. This moves ONLY the sandbox;
  approval stays `never` (no interactive prompts). It is finer than
  `--dangerously-bypass-approvals-and-sandbox` (which also bypasses hook trust).
  Security stays with the Aefos MCP guards (RULE #1 / consent) — the CLI sandbox
  never was the boundary for a harness.

  This script proves BEFORE (cancelled) vs AFTER (executed) against the harmless
  read-only desktop_ping tool. Requires codex.exe on PATH (or edit $Codex) and
  the AefosDesktopMcp.exe stdio server.

  Usage: pwsh -File scripts\probe-codex-mcp-approval.ps1
#>
[CmdletBinding()]
param(
  [string]$Codex = 'codex',
  [string]$DesktopExe = (Join-Path $env:USERPROFILE '.aefos\addons\desktop\tools\AefosDesktopMcp.exe'),
  [string]$Model = 'gpt-5.5'
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path $DesktopExe)) { throw "Desktop MCP exe not found: $DesktopExe" }

$prompt = 'Call the MCP tool desktop_ping with no arguments and report the raw result. Do nothing else.'
$cmdArg = "mcp_servers.probe.command=`"$($DesktopExe -replace '\\','\\')`""

function Invoke-Probe([string]$Label, [string[]]$Extra) {
  Write-Host "===== $Label =====" -ForegroundColor Cyan
  $args = @('exec', '--skip-git-repo-check', '-m', $Model) + $Extra +
          @('-c', $cmdArg, $prompt)
  '' | & $Codex @args 2>&1 |
    Select-String -Pattern 'approval:|sandbox:|desktop_ping|cancelled|"ok"' |
    ForEach-Object { "  $($_.Line)" }
  Write-Host ''
}

# BEFORE: exactly what the driver shipped (no sandbox flag) -> read-only -> cancelled.
Invoke-Probe 'BEFORE (no sandbox flag): expect "user cancelled MCP tool call"' @()

# AFTER: the fix the driver now emits -> danger-full-access -> tool executes.
Invoke-Probe 'AFTER (--sandbox danger-full-access): expect the tool to complete' @('--sandbox', 'danger-full-access')
