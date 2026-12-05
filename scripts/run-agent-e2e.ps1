<#
.SYNOPSIS
  End-to-end harness for the Aefos Agent CLI: real exe vs a scripted fake Ollama.

.DESCRIPTION
  Compiles AefosAgent.exe and tests\cli\FakeOllama.dpr, boots the fake on a
  private port, then drives the REAL binary through the scenario matrix -
  asserting stdout, stderr, exit codes, timing and the session files on disk.
  Fully deterministic: no live model, no network. This is the calibration rig
  ("reins in hand") that every phase extends before code reaches the IDE.

.EXAMPLE
  pwsh -NoProfile -File scripts/run-agent-e2e.ps1
#>
[CmdletBinding()]
param(
  [int] $Port = 11599,
  [string] $Version
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot

# --- compile both sides -------------------------------------------------------
$candidates = if ($Version) { @($Version) } else { @('37.0', '23.0') }
$rsvars = $null
foreach ($v in $candidates) {
  $p = "C:\Program Files (x86)\Embarcadero\Studio\$v\bin\rsvars.bat"
  if (Test-Path $p) { $rsvars = $p; break }
}
if (-not $rsvars) { throw "No installed RAD Studio (looked for: $($candidates -join ', '))." }

& (Join-Path $PSScriptRoot 'build-agent-cli.ps1') | Out-Host

$fakeOut = Join-Path $repo 'tests\cli\.build'
New-Item -ItemType Directory -Force -Path $fakeOut | Out-Null
foreach ($name in 'FakeOllama', 'FakeMcpServer') {
  $fakeDpr = Join-Path $repo "tests\cli\$name.dpr"
  Write-Host "== compiling $name ==" -ForegroundColor Cyan
  $cmd = "call `"$rsvars`" && dcc32 -B -E`"$fakeOut`" -NU`"$fakeOut`" `"$fakeDpr`""
  $compile = cmd /c $cmd 2>&1
  $compile | Select-Object -Last 3
  if ($LASTEXITCODE -ne 0) { $compile; throw "$name compilation FAILED." }
}

$agent = Join-Path $repo 'cli\bin\AefosAgent.exe'
$fake  = Join-Path $fakeOut 'FakeOllama.exe'
$fakeMcp = Join-Path $fakeOut 'FakeMcpServer.exe'

# --- boot the fakes -----------------------------------------------------------
$mcpPipe = 'aefos-agent-e2e'
$server = Start-Process -FilePath $fake -ArgumentList $Port -PassThru -WindowStyle Hidden
$mcpServer = Start-Process -FilePath $fakeMcp -ArgumentList $mcpPipe -PassThru -WindowStyle Hidden
try {
  $up = $false
  foreach ($i in 1..40) {
    try {
      $c = New-Object Net.Sockets.TcpClient
      $c.Connect('127.0.0.1', $Port); $c.Close(); $up = $true; break
    } catch { Start-Sleep -Milliseconds 250 }
  }
  if (-not $up) { throw "FakeOllama did not open port $Port." }
  Write-Host "== fake up on $Port; running matrix ==" -ForegroundColor Cyan

  $endpoint = "http://127.0.0.1:$Port"
  $sess = Join-Path ([IO.Path]::GetTempPath()) ("aefos-e2e-" + [guid]::NewGuid().ToString('N'))
  $script:pass = 0; $script:fail = 0

  function Assert([string]$name, [bool]$cond, [string]$detail = '') {
    if ($cond) { $script:pass++; Write-Host "  [PASS] $name" }
    else { $script:fail++; Write-Host "  [FAIL] $name  $detail" -ForegroundColor Red }
  }

  function RunAgent([string[]]$agentArgs) {
    $so = [IO.Path]::GetTempFileName(); $se = [IO.Path]::GetTempFileName()
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process -FilePath $agent -ArgumentList $agentArgs -NoNewWindow -Wait -PassThru `
      -RedirectStandardOutput $so -RedirectStandardError $se
    $sw.Stop()
    $r = [pscustomobject]@{
      Out  = [IO.File]::ReadAllText($so, [Text.Encoding]::UTF8)
      Err  = [IO.File]::ReadAllText($se, [Text.Encoding]::UTF8)
      Code = $p.ExitCode
      Ms   = $sw.ElapsedMilliseconds
    }
    Remove-Item $so, $se -Force -ErrorAction SilentlyContinue
    return $r
  }

  function SessionIdOf($r) {
    if ($r.Err -match 'session: ([0-9a-f-]+)') { return $Matches[1] }
    return $null
  }

  # 1) happy path: streamed reassembly + session persisted with both roles
  $r = RunAgent @('ping', '--model', 'sc-happy', '--endpoint', $endpoint, '--sessions-root', $sess)
  Assert 'happy: exit 0' ($r.Code -eq 0) "code=$($r.Code) err=$($r.Err)"
  Assert 'happy: stdout is the reassembled stream' ($r.Out.TrimEnd() -eq 'Hello world') "out=[$($r.Out)]"
  $id = SessionIdOf $r
  Assert 'happy: session id on stderr' ($null -ne $id)
  $sfile = Join-Path $sess "$id.json"
  Assert 'happy: session file written' (Test-Path $sfile)
  $json = Get-Content $sfile -Raw | ConvertFrom-Json
  Assert 'happy: session holds user+assistant' (
    $json.messages.Count -eq 2 -and $json.messages[0].role -eq 'user' `
    -and $json.messages[1].role -eq 'assistant' -and $json.messages[1].content -eq 'Hello world')

  # 2) resume chain: server echoes the MESSAGE COUNT it received
  $r = RunAgent @('primeiro', '--model', 'sc-echo-count', '--endpoint', $endpoint, '--sessions-root', $sess)
  $id = SessionIdOf $r
  Assert 'echo: first turn sends 1 message' ($r.Out.TrimEnd() -eq '1') "out=[$($r.Out)]"
  $r = RunAgent @('segundo', '--model', 'sc-echo-count', '--endpoint', $endpoint, '--sessions-root', $sess, '--resume', $id)
  Assert 'echo: resumed turn sends 3 messages (history replayed!)' ($r.Out.TrimEnd() -eq '3') "out=[$($r.Out)]"
  $r = RunAgent @('terceiro', '--model', 'sc-echo-count', '--endpoint', $endpoint, '--sessions-root', $sess, '--resume', $id)
  Assert 'echo: third turn sends 5 messages' ($r.Out.TrimEnd() -eq '5') "out=[$($r.Out)]"
  $json = Get-Content (Join-Path $sess "$id.json") -Raw | ConvertFrom-Json
  Assert 'echo: session file holds the full 6-message thread' ($json.messages.Count -eq 6)

  # 3) UTF-8 split mid-emoji across paced writes
  $r = RunAgent @('ping', '--model', 'sc-split-utf8', '--endpoint', $endpoint, '--sessions-root', $sess)
  Assert 'utf8-split: exit 0' ($r.Code -eq 0)
  Assert 'utf8-split: emoji survives the cut' ($r.Out.Contains("ab$([char]0xD83E)$([char]0xDD99)cd")) "out=[$($r.Out)]"

  # 4) volume: 2000 deltas
  $r = RunAgent @('ping', '--model', 'sc-big', '--endpoint', $endpoint, '--sessions-root', $sess)
  Assert 'big: exit 0' ($r.Code -eq 0)
  Assert 'big: all 2000 deltas landed' ($r.Out.TrimEnd() -eq ('x' * 2000)) "len=$($r.Out.TrimEnd().Length)"

  # 5) pacing: slow stream still completes in order
  $r = RunAgent @('ping', '--model', 'sc-slow', '--endpoint', $endpoint, '--sessions-root', $sess)
  Assert 'slow: exit 0, ordered' ($r.Code -eq 0 -and $r.Out.TrimEnd() -eq '12345') "out=[$($r.Out)]"
  Assert 'slow: took at least the scripted 1.6s' ($r.Ms -ge 1600) "ms=$($r.Ms)"

  # 6) empty completion
  $r = RunAgent @('ping', '--model', 'sc-empty', '--endpoint', $endpoint, '--sessions-root', $sess)
  Assert 'empty: exit 0 with empty text' ($r.Code -eq 0 -and $r.Out.Trim() -eq '')

  # 7) server-reported mid-stream error
  $r = RunAgent @('ping', '--model', 'sc-mid-error', '--endpoint', $endpoint, '--sessions-root', $sess, '--turn-timeout', '10')
  $id = SessionIdOf $r
  Assert 'mid-error: exit 1' ($r.Code -eq 1) "code=$($r.Code)"
  Assert 'mid-error: message surfaced on stderr' ($r.Err.Contains('scripted mid-stream failure')) "err=[$($r.Err)]"
  Assert 'mid-error: failed turn is NOT persisted' (-not (Test-Path (Join-Path $sess "$id.json")))

  # 8) HTTP 404 (model-not-found shape)
  $r = RunAgent @('ping', '--model', 'sc-http404', '--endpoint', $endpoint, '--sessions-root', $sess, '--turn-timeout', '10')
  Assert 'http404: exit 1' ($r.Code -eq 1) "code=$($r.Code) err=[$($r.Err)]"
  Assert 'http404: error mentions the model' ($r.Err.Contains('not found')) "err=[$($r.Err)]"

  # 9) hang + --turn-timeout
  $r = RunAgent @('ping', '--model', 'sc-hang', '--endpoint', $endpoint, '--sessions-root', $sess, '--turn-timeout', '3')
  Assert 'hang: exit 1 via watchdog' ($r.Code -eq 1) "code=$($r.Code)"
  Assert 'hang: gave up in bounded time' ($r.Ms -ge 2900 -and $r.Ms -lt 15000) "ms=$($r.Ms)"

  # 10) endpoint down entirely (nothing listens on port+1)
  $r = RunAgent @('ping', '--model', 'x', '--endpoint', "http://127.0.0.1:$($Port + 1)", '--sessions-root', $sess, '--turn-timeout', '10')
  Assert 'down: exit 1 with a clean message' ($r.Code -eq 1 -and $r.Err.Contains('error:')) "code=$($r.Code) err=[$($r.Err)]"

  # 11) usage errors end-to-end (exit 2, nothing on stdout)
  $r = RunAgent @('ping')
  Assert 'usage: no model -> exit 2' ($r.Code -eq 2 -and $r.Out -eq '')
  $r = RunAgent @('--model', 'x', 'oi', '--resume', '..\evil')
  Assert 'usage: traversal session id -> exit 2' ($r.Code -eq 2)
  $r = RunAgent @('--frobnicate')
  Assert 'usage: unknown flag -> exit 2' ($r.Code -eq 2)
  $r = RunAgent @('--help')
  Assert 'usage: --help exits 0 and prints usage' ($r.Code -eq 0 -and $r.Out.Contains('Usage:'))

  # 12) MCP probe against the REAL pipe transport (fake server on the wire)
  $r = RunAgent @('--mcp-probe', '--mcp-pipe', $mcpPipe)
  Assert 'mcp-probe: exit 0' ($r.Code -eq 0) "code=$($r.Code) err=[$($r.Err)]"
  Assert 'mcp-probe: handshake + catalog counted' ($r.Out.Contains('aefos MCP: 2 tools (fake-aefos-mcp)')) "out=[$($r.Out)]"
  $r = RunAgent @('--mcp-probe', '--mcp-pipe', 'aefos-pipe-que-nao-existe')
  Assert 'mcp-probe: absent pipe -> exit 1, clean message' ($r.Code -eq 1 -and $r.Err.Contains('not available')) "code=$($r.Code) err=[$($r.Err)]"
  # Two probes in sequence prove the fake accepts reconnection (sequential clients).
  $r = RunAgent @('--mcp-probe', '--mcp-pipe', $mcpPipe)
  Assert 'mcp-probe: server accepts a second client' ($r.Code -eq 0)

  # 13) FULL AGENT LOOP end to end: model asks for Add(2,3) -> CLI runs the
  #     tool over the REAL pipe against FakeMcpServer -> model answers with it.
  $r = RunAgent @('resolva 2+3', '--model', 'sc-agent', '--endpoint', $endpoint, '--mcp-pipe', $mcpPipe, '--sessions-root', $sess, '--turn-timeout', '20')
  $id = SessionIdOf $r
  Assert 'agent-loop: exit 0' ($r.Code -eq 0) "code=$($r.Code) err=[$($r.Err)]"
  Assert 'agent-loop: final answer streamed' ($r.Out.Contains('The sum is 5.')) "out=[$($r.Out)]"
  Assert 'agent-loop: tool notice on stderr' ($r.Err.Contains('> tool: Add')) "err=[$($r.Err)]"
  $json = Get-Content (Join-Path $sess "$id.json") -Raw | ConvertFrom-Json
  # user, assistant(tool_calls), tool(result), assistant(final)
  Assert 'agent-loop: session persisted the tool exchange' (
    $json.messages.Count -eq 4 -and
    ($json.messages | Where-Object { $_.role -eq 'tool' }).Count -eq 1) "count=$($json.messages.Count)"
  # De-tautologized (review B3): the tool message must carry the REAL result
  # FakeMcpServer computed (Add(2,3)=5), not just exist; and the assistant
  # tool_calls + tool_name must survive persistence (review S1).
  $toolMsg = $json.messages | Where-Object { $_.role -eq 'tool' } | Select-Object -First 1
  Assert 'agent-loop: tool result value really is 5' ($toolMsg.content -eq '5') "content=[$($toolMsg.content)]"
  Assert 'agent-loop: tool message kept tool_name (S1)' ($toolMsg.tool_name -eq 'Add') "tool_name=[$($toolMsg.tool_name)]"
  $asst = $json.messages | Where-Object { $_.tool_calls } | Select-Object -First 1
  Assert 'agent-loop: assistant tool_calls persisted (S1)' ($null -ne $asst) "no assistant with tool_calls"

  # 13b) TWO tool calls in one hop, streamed as separate chunks -> BOTH run (S2)
  $r = RunAgent @('use duas tools', '--model', 'sc-two-tools', '--endpoint', $endpoint, '--mcp-pipe', $mcpPipe, '--sessions-root', $sess, '--turn-timeout', '20')
  Assert 'two-tools: exit 0' ($r.Code -eq 0) "code=$($r.Code) err=[$($r.Err)]"
  Assert 'two-tools: BOTH tool notices on stderr' ($r.Err.Contains('> tool: Echo') -and $r.Err.Contains('> tool: Add')) "err=[$($r.Err)]"
  Assert 'two-tools: final answer streamed' ($r.Out.Contains('both tools ran')) "out=[$($r.Out)]"
  $id2 = SessionIdOf $r
  $json2 = Get-Content (Join-Path $sess "$id2.json") -Raw | ConvertFrom-Json
  Assert 'two-tools: session has 2 tool results' (($json2.messages | Where-Object { $_.role -eq 'tool' }).Count -eq 2) "count=$(($json2.messages | Where-Object { $_.role -eq 'tool' }).Count)"

  # 13c) resume after an agent turn: history with tool fields round-trips clean
  $r = RunAgent @('continue', '--model', 'sc-happy', '--endpoint', $endpoint, '--sessions-root', $sess, '--resume', $id)
  Assert 'agent-resume: exit 0 (tool history replays without error)' ($r.Code -eq 0) "code=$($r.Code) err=[$($r.Err)]"

  # 14) agent flag but tool-less model -> graceful chat + a note (no tool run)
  $r = RunAgent @('oi', '--model', 'sc-happy', '--endpoint', $endpoint, '--mcp-pipe', $mcpPipe, '--sessions-root', $sess, '--turn-timeout', '20')
  Assert 'agent-degrade: exit 0 as chat' ($r.Code -eq 0) "code=$($r.Code) err=[$($r.Err)]"
  Assert 'agent-degrade: answered as plain chat' ($r.Out.TrimEnd() -eq 'Hello world')
  Assert 'agent-degrade: note explains the fallback' ($r.Err.Contains('does not advertise tool support')) "err=[$($r.Err)]"

  Write-Host ''
  if ($script:fail -eq 0) {
    Write-Host "AGENT CLI E2E: ALL $($script:pass) PASSED" -ForegroundColor Green
  } else {
    Write-Host "AGENT CLI E2E: $($script:fail) FAILED / $($script:pass) passed" -ForegroundColor Red
  }
  Remove-Item -Recurse -Force $sess -ErrorAction SilentlyContinue
  if ($script:fail -gt 0) { exit 1 }
  exit 0
}
finally {
  if ($server -and -not $server.HasExited) { Stop-Process -Id $server.Id -Force }
  if ($mcpServer -and -not $mcpServer.HasExited) { Stop-Process -Id $mcpServer.Id -Force }
}
