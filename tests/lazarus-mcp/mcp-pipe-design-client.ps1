<#
.SYNOPSIS
    Headless LIVE FORM DESIGNER proof for the Lazarus hosted MCP server (Phase J).

.DESCRIPTION
    The moat, proven end to end over the named pipe. Requires the test IDE
    launched with a FORM unit open and:
      AEFOS_LAZ_MCP_AUTOSTART=1            (server listening)
      AEFOS_LAZ_MCP_CONSENT_AUTOGRANT=1    (design mutations are consent-gated)

    Sequence (each an NDJSON JSON-RPC frame):
      1. initialize                     -> serverInfo.name = 'aefos-mcp'.
      2. tools/list                     -> the Phase J design tools are present.
      3. OpenFormDesigner (active form) -> flips the IDE into Design view so the
                                           tiDesign guard passes (RULE #1).
      4. AddComponent TButton           -> isError=false AND applied=true: the
                                           button LANDED on the live form.
      5. GetDFMContent (live .lfm)      -> the .lfm carries `object <name>: TButton`
                                           (the control exists on the LIVE form).
      6. GetEditorFullContent           -> the .pas carries the published field
                                           `<name>: TButton` (the IDE declared it).
      7. SetComponentProperty Caption   -> isError=false AND applied=true.
      8. GetDFMContent (live .lfm)      -> the new Caption reflects in the .lfm.
      9. AddEventHandler OnClick        -> applied=true AND the handler decl lands
                                           in the PUBLISHED section of the .pas
                                           (C3 happy path + published invariant).
     10. AddComponent <bogus class>     -> applied=false AND reason=
                                           'class-not-registered' - a
                                           non-registered class no longer silently
                                           succeeds (C1 fix; the old GetClass
                                           fallback would have wrongly succeeded).

    Exit 0 = all assertions passed; 1 = a failure; 2 = could not connect.

.PARAMETER Pipe
    Pipe name without the \\.\pipe\ prefix. Default: aefos-mcp-lazarus.

.PARAMETER TimeoutMs
    Connect timeout in milliseconds. Default: 8000.

.PARAMETER Component
    The name given to the sprouted button. Default: AefosProofButton.
#>
[CmdletBinding()]
param(
    [string]$Pipe = 'aefos-mcp-lazarus',
    [int]$TimeoutMs = 8000,
    [string]$Component = 'AefosProofButton'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Write-Step($msg) { Write-Host "  $msg" }

Write-Host "== Aefos AI - Lazarus LIVE FORM DESIGNER proof (Phase J) ==" -ForegroundColor Cyan
Write-Host "pipe: \\.\pipe\$Pipe ; component: $Component"

# --- connect ---------------------------------------------------------------
$client = [System.IO.Pipes.NamedPipeClientStream]::new(
    '.', $Pipe,
    [System.IO.Pipes.PipeDirection]::InOut,
    [System.IO.Pipes.PipeOptions]::None)
try {
    $client.Connect($TimeoutMs)
} catch {
    Write-Host "CONNECT FAILED: the server is not listening on \\.\pipe\$Pipe." -ForegroundColor Red
    Write-Host "  Launch the IDE with a form open + AEFOS_LAZ_MCP_AUTOSTART=1 AND" -ForegroundColor Yellow
    Write-Host "  AEFOS_LAZ_MCP_CONSENT_AUTOGRANT=1 for this headless design proof." -ForegroundColor Yellow
    exit 2
}

$enc    = [System.Text.UTF8Encoding]::new($false)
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

# Extract the first content text of a tools/call response, or ''.
function Result-Text($resp) {
    if (($null -eq $resp) -or ($null -eq $resp.result)) { return '' }
    if ($null -eq $resp.result.content) { return '' }
    return [string]$resp.result.content[0].text
}

try {
    # --- 1. initialize -----------------------------------------------------
    Write-Step "-> initialize"
    $init = Invoke-Rpc '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"laz-design-proof","version":"0.1"}}}' 1
    Write-Host "     serverInfo: $($init.result.serverInfo.name) $($init.result.serverInfo.version)"
    Assert ($init.result.serverInfo.name -eq 'aefos-mcp') "serverInfo.name = aefos-mcp"
    Invoke-Rpc '{"jsonrpc":"2.0","method":"notifications/initialized"}' $null | Out-Null

    # --- 2. tools/list -----------------------------------------------------
    Write-Step "-> tools/list"
    $list = Invoke-Rpc '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' 2
    $names = @($list.result.tools | ForEach-Object { $_.name })
    Write-Host "     $($names.Count) tools"
    foreach ($t in @('OpenFormDesigner','AddComponent','RemoveComponent',
                     'SetComponentProperty','SetFormProperty','AddEventHandler',
                     'GetDFMContent','ListFormComponents')) {
        Assert ($names -contains $t) "design tool $t present"
    }

    # --- 3. OpenFormDesigner (flip to Design so the tiDesign guard passes) --
    Write-Step "-> tools/call OpenFormDesigner (active form)"
    $ofd = Invoke-Rpc '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"OpenFormDesigner","arguments":{"unit_name":""}}}' 3
    Assert ($ofd.result.isError -eq $false) "OpenFormDesigner isError = false"
    Write-Host "     $((Result-Text $ofd))"

    # --- 4. AddComponent TButton (SPROUT live + published field) -----------
    Write-Step "-> tools/call AddComponent TButton"
    $addReq = '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"AddComponent","arguments":{"unit_name":"","component_class":"TButton","component_name":"' + $Component + '","parent":"","left":24,"top":24,"width":90,"height":30}}}'
    $add = Invoke-Rpc $addReq 4
    $addText = Result-Text $add
    Write-Host "     $addText"
    Assert ($add.result.isError -eq $false) "AddComponent isError = false (guard passed, not rejected)"
    $addObj = $addText | ConvertFrom-Json
    Assert ($addObj.applied -eq $true) "AddComponent applied = true (button landed) [reason: $($addObj.reason)]"

    # --- 5. GetDFMContent: the button is on the LIVE form ------------------
    Write-Step "-> tools/call GetDFMContent (live .lfm)"
    $dfm1 = Invoke-Rpc '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"GetDFMContent","arguments":{"unit_name":""}}}' 5
    $lfmText1 = (Result-Text $dfm1 | ConvertFrom-Json).content
    Write-Host "     live .lfm (first 200): $($lfmText1.Substring(0, [Math]::Min(200, $lfmText1.Length)))"
    Assert ($lfmText1 -match ("object\s+" + [Regex]::Escape($Component) + "\s*:\s*TButton")) "live .lfm declares 'object ${Component}: TButton'"

    # --- 6. GetEditorFullContent: the PUBLISHED FIELD landed in the .pas ---
    Write-Step "-> tools/call GetEditorFullContent (.pas field)"
    $src = Invoke-Rpc '{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"GetEditorFullContent","arguments":{}}}' 6
    $srcText = (Result-Text $src | ConvertFrom-Json).value
    Assert ($srcText -match ([Regex]::Escape($Component) + "\s*:\s*TButton")) "published field '${Component}: TButton' declared in the .pas"

    # --- 7. SetComponentProperty Caption ----------------------------------
    Write-Step "-> tools/call SetComponentProperty Caption"
    $setReq = '{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"SetComponentProperty","arguments":{"unit_name":"","component_name":"' + $Component + '","prop_name":"Caption","prop_value":"Aefos Proof"}}}'
    $set = Invoke-Rpc $setReq 7
    $setText = Result-Text $set
    Write-Host "     $setText"
    Assert ($set.result.isError -eq $false) "SetComponentProperty isError = false"
    $setObj = $setText | ConvertFrom-Json
    Assert ($setObj.applied -eq $true) "SetComponentProperty applied = true [reason: $($setObj.reason)]"

    # --- 8. GetDFMContent: the Caption reflects in the live .lfm -----------
    Write-Step "-> tools/call GetDFMContent (Caption reflected)"
    $dfm2 = Invoke-Rpc '{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"GetDFMContent","arguments":{"unit_name":""}}}' 8
    $lfmText2 = (Result-Text $dfm2 | ConvertFrom-Json).content
    Assert ($lfmText2 -match "Caption\s*=\s*'Aefos Proof'") "live .lfm reflects Caption = 'Aefos Proof'"

    # --- 9. AddEventHandler: a WIRED handler lands in the PUBLISHED section --
    # Proves C3's happy path (a valid name yields a non-null method that wires)
    # AND the published-section invariant (the decl sits in the auto-managed
    # published block with the field, NOT in an explicit public/private section).
    $handler = "${Component}Click"
    Write-Step "-> tools/call AddEventHandler OnClick ($handler)"
    $aehReq = '{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"AddEventHandler","arguments":{"unit_name":"","component_name":"' + $Component + '","event_name":"OnClick","handler_name":"' + $handler + '","body":""}}}'
    $aeh = Invoke-Rpc $aehReq 9
    $aehText = Result-Text $aeh
    Write-Host "     $aehText"
    Assert ($aeh.result.isError -eq $false) "AddEventHandler isError = false"
    $aehObj = $aehText | ConvertFrom-Json
    Assert ($aehObj.applied -eq $true) "AddEventHandler applied = true (handler wired) [reason: $($aehObj.reason)]"

    Write-Step "-> tools/call GetEditorFullContent (handler in published section)"
    $src2 = Invoke-Rpc '{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"GetEditorFullContent","arguments":{}}}' 10
    $srcText2 = (Result-Text $src2 | ConvertFrom-Json).value
    $declRx   = [Regex]::new('procedure\s+' + [Regex]::Escape($handler) + '\s*\(')
    $declM    = $declRx.Match($srcText2)
    Assert ($declM.Success) "handler decl 'procedure ${handler}(' present in the .pas"
    # Published-section proof: the decl must sit BEFORE the first explicit
    # visibility specifier of the form class (the auto-managed published block is
    # the implicit region between 'class(' and the first private/public/etc).
    $classM = [Regex]::Match($srcText2, '=\s*class\s*\(')
    $visM   = [Regex]::Match($srcText2.Substring($classM.Index), '(?m)^\s*(private|public|protected|published)\b')
    $visIdx = if ($visM.Success) { $classM.Index + $visM.Index } else { [int]::MaxValue }
    Assert ($declM.Success -and ($declM.Index -lt $visIdx)) "handler decl is in the PUBLISHED section (before the first explicit visibility specifier)"

    # --- 10. NEGATIVE: a non-registered class must NOT silently succeed ------
    # Proves C1's fix: the old GetClass fallback would have wrongly reported
    # success (orphan control, no field). It must now reject clean.
    Write-Step "-> tools/call OpenFormDesigner (flip back to Design after the code jump)"
    $ofd2 = Invoke-Rpc '{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"OpenFormDesigner","arguments":{"unit_name":""}}}' 11
    Assert ($ofd2.result.isError -eq $false) "OpenFormDesigner (second) isError = false"

    Write-Step "-> tools/call AddComponent TNoSuchClass_Aefos (must be rejected)"
    $badReq = '{"jsonrpc":"2.0","id":12,"method":"tools/call","params":{"name":"AddComponent","arguments":{"unit_name":"","component_class":"TNoSuchClass_Aefos","component_name":"AefosBogus","parent":"","left":10,"top":10,"width":40,"height":20}}}'
    $bad = Invoke-Rpc $badReq 12
    $badText = Result-Text $bad
    Write-Host "     $badText"
    $badObj = $badText | ConvertFrom-Json
    Assert ($bad.result.isError -eq $false) "AddComponent(bogus) isError = false (clean rejection, not a crash)"
    Assert ($badObj.applied -eq $false) "AddComponent(bogus) applied = false (no phantom success) [reason: $($badObj.reason)]"
    Assert ($badObj.reason -eq 'class-not-registered') "AddComponent(bogus) reason = class-not-registered"
}
finally {
    foreach ($d in @($writer, $reader, $client)) {
        try { if ($null -ne $d) { $d.Dispose() } } catch {}
    }
}

Write-Host ""
if ($fail -eq 0) {
    Write-Host "ALL ASSERTIONS PASSED - a component sprouted on the live form, the IDE declared its published field, and a property set reflected. The moat holds on Lazarus." -ForegroundColor Green
    exit 0
} else {
    Write-Host "$fail assertion(s) FAILED." -ForegroundColor Red
    exit 1
}
