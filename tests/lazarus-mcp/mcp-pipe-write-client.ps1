<#
.SYNOPSIS
    Headless WRITE-CONSENT proof for the Lazarus hosted MCP server.

.DESCRIPTION
    The companion to mcp-pipe-client.ps1 (which proves the READ slice). This one
    proves the write-consent gate added for the CRITICAL security finding: the 8
    editor-write tools are gated behind a human Yes/No before the first buffer
    mutation of the IDE session (parity with the Delphi terminal host's
    _RequestGate).

    A headless run cannot click a dialog, so the IDE must be launched with the
    TEST-ONLY env var AEFOS_LAZ_MCP_CONSENT_AUTOGRANT=1 (which pre-grants the
    session at registrar construction). With consent pre-granted:

      1. initialize handshake       -> serverInfo.name = 'aefos-mcp'.
      2. tools/call InsertCodeAtCursor (a tiCode WRITE tool) with a code payload
         -> asserts isError = false. This is the crux: if the consent gate had
            DENIED the write, the handler would have raised EMCPUserDenied and the
            server would return isError = true with a "write consent" message.
            isError = false therefore proves the write PATH ran end to end with
            consent granted (the facade may report applied = false when no editor
            is open in the headless IDE - that is a graceful no-op, not a denial).
      3. asserts the returned content is the {value, applied, changed} write shape.

    GATE-IS-REAL (negative direction, NOT runnable headless and asserted by code
    reading): WITHOUT AEFOS_LAZ_MCP_CONSENT_AUTOGRANT, the very same call reaches
    _EnsureWriteConsent with FWritesAllowedThisSession = False, which marshals a
    MessageDlg('Aefos AI', '...wants to EDIT your code...', mtConfirmation,
    [mbYes, mbNo]) onto the IDE main thread and BLOCKS until a human answers. A No
    raises EMCPUserDenied -> isError = true. That path cannot be exercised without
    a human, by design - the gate is real precisely because it needs a click.

    Exit 0 = all assertions passed; 1 = a failure; 2 = could not connect.

.PARAMETER Pipe
    Pipe name without the \\.\pipe\ prefix. Default: aefos-mcp-lazarus.

.PARAMETER TimeoutMs
    Connect timeout in milliseconds. Default: 5000.
#>
[CmdletBinding()]
param(
    [string]$Pipe = 'aefos-mcp-lazarus',
    [int]$TimeoutMs = 5000
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Write-Step($msg) { Write-Host "  $msg" }

Write-Host "== Aefos AI - Lazarus MCP write-consent proof ==" -ForegroundColor Cyan
Write-Host "pipe: \\.\pipe\$Pipe"

# --- connect ---------------------------------------------------------------
$client = [System.IO.Pipes.NamedPipeClientStream]::new(
    '.', $Pipe,
    [System.IO.Pipes.PipeDirection]::InOut,
    [System.IO.Pipes.PipeOptions]::None)
try {
    $client.Connect($TimeoutMs)
} catch {
    Write-Host "CONNECT FAILED: the server is not listening on \\.\pipe\$Pipe." -ForegroundColor Red
    Write-Host "  Launch the IDE with AEFOS_LAZ_MCP_AUTOSTART=1 AND" -ForegroundColor Yellow
    Write-Host "  AEFOS_LAZ_MCP_CONSENT_AUTOGRANT=1 for this headless write proof." -ForegroundColor Yellow
    exit 2
}

$enc    = [System.Text.UTF8Encoding]::new($false)   # UTF-8, no BOM
$reader = [System.IO.StreamReader]::new($client, $enc)
$writer = [System.IO.StreamWriter]::new($client, $enc)
$writer.AutoFlush = $true
$writer.NewLine = "`n"

function Invoke-Rpc([string]$json, $expectId) {
    $writer.Write($json + "`n")
    if ($null -eq $expectId) { return $null }
    while ($true) {
        $line = $reader.ReadLine()
        if ($null -eq $line) { throw "pipe closed before a response to id=$expectId" }
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $obj = $line | ConvertFrom-Json
        if (($obj.PSObject.Properties.Name -contains 'id') -and ($obj.id -eq $expectId)) {
            return $obj
        }
    }
}

$fail = 0
function Assert($cond, $desc) {
    if ($cond) { Write-Host "  PASS  $desc" -ForegroundColor Green }
    else { Write-Host "  FAIL  $desc" -ForegroundColor Red; $script:fail++ }
}

try {
    # --- 1. initialize -----------------------------------------------------
    Write-Step "-> initialize"
    $initReq = '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"laz-write-proof","version":"0.1"}}}'
    $init = Invoke-Rpc $initReq 1
    Write-Host "     serverInfo: $($init.result.serverInfo.name) $($init.result.serverInfo.version); protocol $($init.result.protocolVersion)"
    Assert ($null -ne $init.result) "initialize returned a result"
    Assert ($init.result.serverInfo.name -eq 'aefos-mcp') "serverInfo.name = aefos-mcp"

    Invoke-Rpc '{"jsonrpc":"2.0","method":"notifications/initialized"}' $null | Out-Null

    # --- 2. tools/call a WRITE tool (consent pre-granted via env) ----------
    Write-Step "-> tools/call InsertCodeAtCursor (WRITE, consent pre-granted)"
    $callReq = '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"InsertCodeAtCursor","arguments":{"Code":"// aefos write-consent proof\n"}}}'
    $call = Invoke-Rpc $callReq 2
    Assert ($null -ne $call.result) "tools/call returned a result"
    # The crux: consent granted -> the handler did NOT raise EMCPUserDenied.
    Assert ($call.result.isError -eq $false) "isError = false (write consent granted, not denied)"
    $text = $call.result.content[0].text
    Write-Host "     content: $text"
    Assert (-not [string]::IsNullOrWhiteSpace($text)) "a content payload came back"
    # The write result shape is {value, applied, changed}.
    $payload = $text | ConvertFrom-Json
    Assert ($payload.PSObject.Properties.Name -contains 'applied') "payload has the write-shape 'applied' key"

    # --- 3. a second WRITE must also pass with NO new prompt ---------------
    # Session-wide grant: the first Yes (here, the autogrant) covers every later
    # write. A second write returning isError=false confirms the fast path.
    # ReplaceInEditor is a buffer-only find/replace (no disk write, no native
    # save dialog) so it can never block a headless run.
    Write-Step "-> tools/call ReplaceInEditor (second WRITE, session already granted)"
    $callReq2 = '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"ReplaceInEditor","arguments":{"Find":"__aefos_never_matches__","Replace":"x","All":true}}}'
    $call2 = Invoke-Rpc $callReq2 3
    Assert ($null -ne $call2.result) "second write returned a result"
    Assert ($call2.result.isError -eq $false) "second write isError = false (session grant sticks, no re-prompt)"
}
finally {
    foreach ($d in @($writer, $reader, $client)) {
        try { if ($null -ne $d) { $d.Dispose() } } catch {}
    }
}

Write-Host ""
if ($fail -eq 0) {
    Write-Host "ALL ASSERTIONS PASSED — write path runs with consent granted; the gate is the only thing standing between a raw pipe write and the buffer." -ForegroundColor Green
    exit 0
} else {
    Write-Host "$fail assertion(s) FAILED." -ForegroundColor Red
    exit 1
}
