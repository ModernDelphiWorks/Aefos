<#
.SYNOPSIS
    Headless MCP pipe-client proof for the Lazarus hosted server.

.DESCRIPTION
    Connects to the named pipe the Lazarus MCP host opens
    (MCP_PIPE_PREFIX + 'lazarus' = \\.\pipe\aefos-mcp-lazarus), speaks the
    NDJSON JSON-RPC the transport expects (each frame is one UTF-8 line
    terminated by \n), and PROVES the server actually serves:

      1. initialize  handshake  -> asserts serverInfo.name = 'aefos-mcp' and a
                                    protocolVersion is returned.
      2. tools/list             -> asserts the read+editor tools are present
                                    (GetEditorActiveFile + EditUnit at least).
      3. tools/call one READ    -> GetEditorActiveFile (needs no open editor);
                                    asserts isError=false and a content payload.

    This is the client half of the runtime proof: the server must be listening
    (start it via the Aefos AI menu toggle, or launch the IDE with
    AEFOS_LAZ_MCP_AUTOSTART=1). Exit 0 = all assertions passed; 1 = a failure;
    2 = could not connect (server not listening).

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

Write-Host "== Aefos AI - Lazarus MCP pipe-client proof ==" -ForegroundColor Cyan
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
    Write-Host "  Start it via the 'Start Aefos MCP server' menu toggle, or launch" -ForegroundColor Yellow
    Write-Host "  the IDE with AEFOS_LAZ_MCP_AUTOSTART=1." -ForegroundColor Yellow
    exit 2
}

$enc    = [System.Text.UTF8Encoding]::new($false)   # UTF-8, no BOM
$reader = [System.IO.StreamReader]::new($client, $enc)
$writer = [System.IO.StreamWriter]::new($client, $enc)
$writer.AutoFlush = $true
$writer.NewLine = "`n"

# Send a JSON-RPC frame (one NDJSON line) and, when $expectId is given, read
# lines until the response with that id arrives (skipping any notifications).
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
        # else: a notification or another id — keep reading.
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
    $initReq = '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"laz-pipe-proof","version":"0.1"}}}'
    $init = Invoke-Rpc $initReq 1
    Write-Host "     serverInfo: $($init.result.serverInfo.name) $($init.result.serverInfo.version); protocol $($init.result.protocolVersion)"
    Assert ($null -ne $init.result) "initialize returned a result"
    Assert ($init.result.serverInfo.name -eq 'aefos-mcp') "serverInfo.name = aefos-mcp"
    Assert (-not [string]::IsNullOrWhiteSpace($init.result.protocolVersion)) "protocolVersion negotiated"

    # notifications/initialized — no response expected.
    Invoke-Rpc '{"jsonrpc":"2.0","method":"notifications/initialized"}' $null | Out-Null

    # --- 2. tools/list -----------------------------------------------------
    Write-Step "-> tools/list"
    $list = Invoke-Rpc '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' 2
    $names = @($list.result.tools | ForEach-Object { $_.name })
    Write-Host "     $($names.Count) tools: $($names -join ', ')"
    Assert ($names.Count -ge 15) "at least 15 tools registered ($($names.Count))"
    Assert ($names -contains 'GetEditorActiveFile') "read tool GetEditorActiveFile present"
    Assert ($names -contains 'GetCursorPosition')   "read tool GetCursorPosition present"
    Assert ($names -contains 'EditUnit')            "editor tool EditUnit present"
    Assert ($names -contains 'SetEditorFullContent') "editor tool SetEditorFullContent present"
    # NOT-live members must NOT leak in.
    Assert (-not ($names -contains 'CloseFile'))     "not-live CloseFile absent"
    Assert (-not ($names -contains 'SendKeystroke')) "not-live SendKeystroke absent"

    # --- 3. tools/call one read -------------------------------------------
    Write-Step "-> tools/call GetEditorActiveFile"
    $callReq = '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"GetEditorActiveFile","arguments":{}}}'
    $call = Invoke-Rpc $callReq 3
    Assert ($null -ne $call.result) "tools/call returned a result"
    Assert ($call.result.isError -eq $false) "isError = false"
    $text = $call.result.content[0].text
    Write-Host "     content: $text"
    Assert (-not [string]::IsNullOrWhiteSpace($text)) "a content payload came back"
    # The structured payload must be a JSON object with name+path keys.
    $payload = $text | ConvertFrom-Json
    Assert ($payload.PSObject.Properties.Name -contains 'name') "payload has 'name'"
    Assert ($payload.PSObject.Properties.Name -contains 'path') "payload has 'path'"
}
finally {
    # The reader and writer wrap the SAME pipe stream; disposing one closes it,
    # so the other's flush would throw "Cannot access a closed pipe". Swallow the
    # cleanup noise so the exit code reflects the assertions, not teardown order.
    foreach ($d in @($writer, $reader, $client)) {
        try { if ($null -ne $d) { $d.Dispose() } } catch {}
    }
}

Write-Host ""
if ($fail -eq 0) {
    Write-Host "ALL ASSERTIONS PASSED — the Lazarus MCP server serves." -ForegroundColor Green
    exit 0
} else {
    Write-Host "$fail assertion(s) FAILED." -ForegroundColor Red
    exit 1
}
