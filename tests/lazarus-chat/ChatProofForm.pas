unit ChatProofForm;

{$mode delphi}{$H+}

{
  Runtime proof of the FULL LCL chat loop (phase M payoff, Ollama path).

  Hosts the REAL stack: TAefosLazWebView (windowed WebView2) + TAefosLazChatController
  loading the REAL chat shell (HTML_SHELL). It drives the loop end to end by
  SIMULATING the shell's JS->Pascal postMessage -- calling the controller's
  HandleHostMessage('send:<text>') exactly as the WebView2 bridge would -- and
  proves the reply streams back and renders:

    1. Header model selector (field bug, 2026-07-17): the shell showed the
       literal placeholder "model" and an EMPTY dropdown because nothing answered
       its 'hdr:models' post. The proof drives the reported configuration
       (executor = an external CLI, i.e. the shared-store path, NOT Ollama) and
       asserts (a) a window.dsModels script is emitted carrying the store's list +
       the configured model as "current", (b) picking one via 'hdr:model:<id>'
       persists and is what the next 'hdr:models' reports, and (c) the DOM
       actually shows the model name instead of "model", with a POPULATED list.
       The store is redirected to the temp root, so this asserts real values
       deterministically and never touches the developer's %APPDATA%\Aefos.

    2. Deterministic turn (fake transport): a scripted transport streams
       "Hello" + " world". The proof asserts (a) the dispatcher ran (dsClear +
       dsAppend scripts were emitted), (b) each streamed chunk became a
       window.dsAppend ExecuteScript carrying its exact text, and (c) the text
       actually rendered into the shell DOM (read back via ExecuteScript).

    3. Agent-mode honesty (no MCP host): this is a standalone exe, so it links
       no IDE and no MCP host provider is installed -- the IDE tools cannot be
       reachable. Posting the 'hdr:mode:agent' pill and sending must surface an
       in-chat notice saying the MCP server is unavailable and must restore the
       composer. It must NOT quietly answer as a plain chat: a mode that claims
       to act on the IDE while it cannot is the one outcome this forbids.
       (Stage 2 posts 'hdr:mode:chat' first, so the two stages together prove the
       pill actually STEERS the dispatch rather than only repainting the header.)
       NOT proven here: the tool loop itself against a live host and a
       tools-capable model -- that needs the real IDE.

    4. Real end-to-end turn (real transport): if a local Ollama model is
       configured/reachable, a real /api/chat stream answers a short prompt; the
       proof captures the rendered reply text.

  Config is written to a TEMP root (never the user's %APPDATA%\Aefos), executor =
  ollama. With --probe it writes probe-ok.txt / probe-fail.txt next to the exe and
  self-closes (a 40s safety ceiling fails rather than hangs). Closing is deferred
  to the timer, never from inside a WebView2 callback.
}

interface

uses
  Windows, SysUtils, Classes, Forms, Controls, ExtCtrls, LazUTF8,
  Aefos.Win.WebView2, Aefos.Lazarus.WebViewHost, Aefos.Lazarus.ChatController,
  Aefos.Provider.Ollama, Aefos.Executor.Models, FakeOllama;

type
  TProofStage = (psWaitShell, psModels, psModelsVerify, psFakeTurn, psFakeVerify,
    psAgentTurn, psAgentVerify, psRealStart, psRealWait, psRealVerify,
    psFinished);

  TChatProofForm = class(TForm)
  private
    FWeb: TAefosLazWebView;
    FController: TAefosLazChatController;
    FFake: IOllamaTransport;
    FStage: TProofStage;
    FScripts: TStringList;
    FTempRoot: string;
    FModelsFirstPayload: string;
    FModelsSecondPayload: string;
    FRealModel: string;
    FShellReady: Boolean;
    FModelsOk: Boolean;
    FFakeOk: Boolean;
    // Agent mode surfaced its honest "no tools here" notice instead of faking a
    // plain-chat answer (see psAgentVerify).
    FAgentOk: Boolean;
    FRealOk: Boolean;
    FRealReply: string;
    FRealStartTick: QWord;
    FTicks: Integer;
    FProbe: Boolean;
    FDone: Boolean;
    FShouldClose: Boolean;
    FTimer: TTimer;
    FExeDir: string;
    FLogPath: string;
    procedure Log(const AText: string);
    procedure WriteResult(const AName, AContent: string);
    procedure WriteConfig(const AModel: string);
    procedure WriteConfigFor(const AExecutor, AModel: string);
    procedure CaptureScript(const AScript: string);
    procedure OnTick(Sender: TObject);
    procedure WebFailed(const AHResult: HRESULT);
    procedure ShellProbeResult(const AErrorCode: HRESULT; const AResultJson: string);
    procedure ModelsHeaderResult(const AErrorCode: HRESULT; const AResultJson: string);
    procedure FakeFeedResult(const AErrorCode: HRESULT; const AResultJson: string);
    procedure RealFeedResult(const AErrorCode: HRESULT; const AResultJson: string);
    function ScriptsContain(const ANeedle: string): Boolean;
    procedure Finish(ASuccess: Boolean; const AWhy: string);
  public
    procedure SetupAndStart(AProbe: Boolean; const ARealModel: string);
  end;

implementation

const
  CFakePrompt = 'fake ping';
  CRealPrompt = 'Reply with exactly one short word.';
  // Read the assistant text out of the feed (skips user bubbles).
  CFeedReadJs =
    '(function(){var f=document.getElementById("ds-feed");if(!f)return "";' +
    'var m=f.querySelectorAll(".ds-msg");var s="";' +
    'for(var i=0;i<m.length;i++){s+=m[i].innerText;}return s;})()';
  // The two things the field report described: the selector's label (which read
  // the literal placeholder "model") and the dropdown's item count (which was 0,
  // i.e. the blank white popup). Returned as "<label>|<count>".
  CModelHeaderReadJs =
    '(function(){var n=document.getElementById("ds-hd-model-name");' +
    'var l=document.getElementById("ds-hd-mlist");' +
    'return (n?n.textContent:"?") + "|" + (l?l.children.length:-1);})()';
  // The proof drives the REPORTED config: an external CLI executor, whose list
  // comes from the shared store (no Ollama, no network) — exactly the owner's
  // Executor=Codex / Model=gpt-5.5 case.
  CModelsExecutor = 'codex';
  CModelsConfigured = 'gpt-5.5';   // must surface as "current" on a fresh store
  CModelsPicked = 'gpt-5.4';       // a different seeded id, to prove the pick

{ TChatProofForm }

procedure TChatProofForm.Log(const AText: string);
var
  LFile: TextFile;
begin
  try
    AssignFile(LFile, FLogPath);
    if FileExists(FLogPath) then Append(LFile) else Rewrite(LFile);
    try
      Writeln(LFile, FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + AText);
    finally
      CloseFile(LFile);
    end;
  except
    // best-effort
  end;
end;

procedure TChatProofForm.WriteResult(const AName, AContent: string);
var
  LFile: TextFile;
begin
  AssignFile(LFile, FExeDir + AName);
  Rewrite(LFile);
  try
    Write(LFile, AContent);
  finally
    CloseFile(LFile);
  end;
end;

procedure TChatProofForm.WriteConfig(const AModel: string);
begin
  // executor=ollama drives the local-model path; model must be non-empty.
  WriteConfigFor('ollama', AModel);
end;

procedure TChatProofForm.WriteConfigFor(const AExecutor, AModel: string);
var
  LDir: string;
  LFile: TextFile;
begin
  LDir := FTempRoot + '\.aefos';
  ForceDirectories(LDir);
  AssignFile(LFile, LDir + '\config.json');
  Rewrite(LFile);
  try
    Writeln(LFile, '{');
    Writeln(LFile, '  "executor": "' + AExecutor + '",');
    Writeln(LFile, '  "model": "' + AModel + '",');
    Writeln(LFile, '  "ollama_base_url": ""');
    Writeln(LFile, '}');
  finally
    CloseFile(LFile);
  end;
  Log('config written -> ' + LDir + '\config.json (executor=' + AExecutor
    + ' model=' + AModel + ')');
end;

procedure TChatProofForm.CaptureScript(const AScript: string);
begin
  // The controller's OnScript hook: record every Pascal->JS script so the render
  // protocol can be asserted independent of DOM timing.
  FScripts.Add(AScript);
  Log('  JS<- ' + Copy(AScript, 1, 120));
end;

function TChatProofForm.ScriptsContain(const ANeedle: string): Boolean;
var
  LI: Integer;
begin
  Result := False;
  for LI := 0 to FScripts.Count - 1 do
    if Pos(ANeedle, FScripts[LI]) > 0 then
      Exit(True);
end;

procedure TChatProofForm.SetupAndStart(AProbe: Boolean; const ARealModel: string);
begin
  FProbe := AProbe;
  FRealModel := ARealModel;
  FExeDir := ExtractFilePath(ParamStr(0));
  FLogPath := FExeDir + 'lazarus-chat-proof.log';
  if FileExists(FLogPath) then DeleteFile(FLogPath);
  FScripts := TStringList.Create;
  FStage := psWaitShell;

  Caption := 'Aefos AI - LCL chat loop proof';
  Width := 720; Height := 640; Position := poScreenCenter;

  FTempRoot := FExeDir + 'cfg-' + FormatDateTime('hhnnsszzz', Now);
  ForceDirectories(FTempRoot);
  // Redirect the SHARED models.json store into the temp root too, so the model
  // selector stage asserts real store values deterministically (a fresh root
  // seeds the known curated list) and the developer's real %APPDATA%\Aefos
  // models.json is never read or written. Cleared again in Finish.
  TExecutorModelStore.RootOverride := UTF8Decode(FTempRoot);
  Log('models.json store redirected -> ' + FTempRoot);
  // The fake path only needs a non-empty model; the real path uses ARealModel.
  if FRealModel <> '' then
    WriteConfig(FRealModel)
  else
    WriteConfig('qwen2.5:0.5b');

  // Point the SDK loader at the x86 WebView2Loader.dll shipped next to the exe.
  SetWebView2Path(UTF8Decode(FExeDir + 'WebView2Loader.dll'));
  Log('loader -> ' + FExeDir + 'WebView2Loader.dll (exists='
    + BoolToStr(FileExists(FExeDir + 'WebView2Loader.dll'), True) + ')');

  FWeb := TAefosLazWebView.Create(Self);
  FWeb.Parent := Self;
  FWeb.Align := alClient;
  FWeb.OnFailed := WebFailed;

  FController := TAefosLazChatController.Create(FWeb);
  FController.ConfigRoot := UTF8Decode(FTempRoot);
  FController.OnScript := CaptureScript;
  FController.AttachAndLoad;   // queues the REAL shell; host flushes when ready
  Log('controller attached; real shell queued');

  FTimer := TTimer.Create(Self);
  FTimer.Interval := 150;
  FTimer.OnTimer := OnTick;
  FTimer.Enabled := True;
end;

procedure TChatProofForm.WebFailed(const AHResult: HRESULT);
begin
  Log(Format('OnFailed hr=0x%.8x', [AHResult]));
  Finish(False, Format('WebView2 failed hr=0x%.8x (runtime/loader missing?)', [AHResult]));
end;

procedure TChatProofForm.OnTick(Sender: TObject);
begin
  // Pump the main-thread synchronize queue so the Ollama transport's worker
  // (which marshals every chunk via TThread.Synchronize) is serviced. The real
  // Lazarus IDE main loop services this itself; a bare standalone LCL app does
  // not reliably, so the proof harness pumps it explicitly.
  CheckSynchronize(0);
  Inc(FTicks);
  // Hard ceiling: 150ms * 266 ~ 40s.
  if FTicks > 266 then
  begin
    Finish(False, 'timeout at stage ' + IntToStr(Ord(FStage)));
    Exit;
  end;
  if FShouldClose then
  begin
    FTimer.Enabled := False;
    Application.Terminate;
    Exit;
  end;

  case FStage of
    psWaitShell:
      // Poll the shell for readiness (dsClear defined) without assuming a nav hook.
      FWeb.ExecuteScript('(typeof window.dsClear==="function")?1:0', ShellProbeResult);

    psModels:
      begin
        FStage := psModelsVerify;
        // Drive the REPORTED configuration: an external-CLI executor, so the
        // list comes from the shared store and no transport is involved.
        WriteConfigFor(CModelsExecutor, CModelsConfigured);
        FScripts.Clear;
        Log('MODELS: HandleHostMessage(hdr:models) executor=' + CModelsExecutor);
        FController.HandleHostMessage('hdr:models');
        FModelsFirstPayload := FScripts.Text;

        // Now pick a different model exactly as the shell does, and re-ask. The
        // second payload must report the PICK as current — that is the
        // persistence half (the pick must survive a reopen, and must be what the
        // next dispatch sends).
        FScripts.Clear;
        Log('MODELS: HandleHostMessage(hdr:model:' + CModelsPicked + ')');
        FController.HandleHostMessage('hdr:model:' + CModelsPicked);
        FController.HandleHostMessage('hdr:models');
        FModelsSecondPayload := FScripts.Text;

        // Restore the Ollama config the turn stages need. The store root stays
        // redirected for the whole run (it holds no ollama pick, so the turn
        // still resolves the configured model).
        if FRealModel <> '' then
          WriteConfig(FRealModel)
        else
          WriteConfig('qwen2.5:0.5b');
      end;

    psModelsVerify:
      // Let the selector render, then read the two reported symptoms back.
      FWeb.ExecuteScript(CModelHeaderReadJs, ModelsHeaderResult);

    psFakeTurn:
      begin
        FStage := psFakeVerify;
        FScripts.Clear;
        FFake := TFakeOllamaTransport.Create;
        FController.TestTransport := FFake;
        // Chat mode explicitly: the controller now DEFAULTS to Agent (mirroring
        // the Delphi panel), and Agent routes the turn to the in-process tool
        // loop instead of this transport. Posting the pill exactly as the shell
        // does is also half the mode proof -- the flag must actually steer the
        // dispatch, not just repaint the header.
        Log('FAKE turn: HandleHostMessage(hdr:mode:chat) then send');
        FController.HandleHostMessage('hdr:mode:chat');
        FController.HandleHostMessage('send:' + CFakePrompt);
        Log('  captured ' + IntToStr(FScripts.Count) + ' scripts; busy='
          + BoolToStr(FController.Busy, True));
      end;

    psAgentTurn:
      begin
        // The HONESTY proof for Agent mode. This harness is a standalone exe: it
        // links no IDE, so no MCP host provider is installed and the tools cannot
        // possibly be reachable. Agent mode must SAY SO and settle the turn --
        // never silently answer as a plain chat and never strand the composer.
        // (The tool loop itself against a live host + a tools-capable model is
        // NOT proven here; that needs the real IDE. See the report.)
        FStage := psAgentVerify;
        FScripts.Clear;
        FController.TestTransport := FFake;
        Log('AGENT turn: HandleHostMessage(hdr:mode:agent) then send');
        FController.HandleHostMessage('hdr:mode:agent');
        FController.HandleHostMessage('send:' + CFakePrompt);
        Log('  captured ' + IntToStr(FScripts.Count) + ' scripts; busy='
          + BoolToStr(FController.Busy, True));
      end;

    psAgentVerify:
      begin
        // Synchronous path (no worker is ever started without a host), so the
        // scripts are already captured.
        FAgentOk := ScriptsContain('dsClear') and ScriptsContain('dsFooter')
          and ScriptsContain('MCP server') and (not FController.Busy);
        Log(Format('AGENT verify: honestNotice=%s busyReset=%s',
          [BoolToStr(ScriptsContain('MCP server'), True),
           BoolToStr(not FController.Busy, True)]));
        if not FAgentOk then
        begin
          Finish(False, 'agent-mode honesty assertion failed '
            + '(expected an in-chat "MCP server" notice + composer restored)');
          Exit;
        end;
        FStage := psRealStart;
      end;

    psFakeVerify:
      // Give the debounced DOM render a beat, then read the feed back.
      FWeb.ExecuteScript(CFeedReadJs, FakeFeedResult);

    psRealStart:
      begin
        // Clean the feed so the next readback is only the real reply.
        FWeb.ExecuteScript('window.dsResetThread && window.dsResetThread();');
        FController.TestTransport := nil;   // use the REAL HTTP transport
        // Back to Chat: psAgentTurn left the pill on Agent, and this stage proves
        // the REAL /api/chat stream. Without this reset the turn would take the
        // agent path and "pass" on the no-host notice instead of a model reply --
        // a false green this proof actually produced before the reset was added.
        FController.HandleHostMessage('hdr:mode:chat');
        FScripts.Clear;
        FRealStartTick := GetTickCount64;
        FStage := psRealWait;
        Log('REAL turn: HandleHostMessage(send:' + CRealPrompt
          + ') model=' + FRealModel);
        FController.HandleHostMessage('send:' + CRealPrompt);
      end;

    psRealWait:
      // The real stream runs on a worker + marshals to the main thread; the turn
      // is done when the controller is no longer busy (dsFooter fired).
      if not FController.Busy then
      begin
        FStage := psRealVerify;
        FWeb.ExecuteScript(CFeedReadJs, RealFeedResult);
      end
      else if GetTickCount64 - FRealStartTick > 30000 then
      begin
        Log('REAL turn timed out (30s) - reading whatever rendered');
        FController.HandleHostMessage('stop:');
        FStage := psRealVerify;
        FWeb.ExecuteScript(CFeedReadJs, RealFeedResult);
      end;

    psFinished: ;
  end;
end;

procedure TChatProofForm.ShellProbeResult(const AErrorCode: HRESULT;
  const AResultJson: string);
begin
  if FStage <> psWaitShell then
    Exit;
  if (AErrorCode = S_OK) and (Pos('1', AResultJson) > 0) then
  begin
    FShellReady := True;
    Log('shell ready (dsClear defined) json=' + AResultJson);
    FStage := psModels;
  end;
end;

procedure TChatProofForm.ModelsHeaderResult(const AErrorCode: HRESULT;
  const AResultJson: string);
var
  LFirstOk, LPickOk, LDomOk: Boolean;
begin
  if FStage <> psModelsVerify then
    Exit;
  // (a) The first hdr:models must have answered with a dsModels script carrying
  // the store's codex list, the vendor display name, and the CONFIGURED model as
  // current — the fix for "the selector shows the placeholder".
  // effortSupported is TRUE here: the configured executor is Codex, the one kind
  // that exposes reasoning effort (TExecutorCapabilities.SupportsReasoningEffort),
  // and once external-CLI dispatch existed the payload reports the REAL capability
  // rather than the hard-false it carried while no CLI could receive the flag.
  LFirstOk := (Pos('dsModels', FModelsFirstPayload) > 0)
    and (Pos('"current":"' + CModelsConfigured + '"', FModelsFirstPayload) > 0)
    and (Pos('"executor":"Codex"', FModelsFirstPayload) > 0)
    and (Pos('"' + CModelsPicked + '"', FModelsFirstPayload) > 0)
    and (Pos('"effortSupported":true', FModelsFirstPayload) > 0);
  // (b) After hdr:model:<id> the NEXT hdr:models must report the pick as current.
  LPickOk := (Pos('"current":"' + CModelsPicked + '"', FModelsSecondPayload) > 0);
  // (c) The DOM: the label must be the model (never the literal "model"
  // placeholder) and the dropdown must actually hold items (never the blank
  // white popup). The codex seed is a trio, so expect 3.
  LDomOk := (AErrorCode = S_OK) and (Pos(CModelsPicked, AResultJson) > 0)
    and (Pos('|3', AResultJson) > 0) and (Pos('"model|', AResultJson) = 0);
  FModelsOk := LFirstOk and LPickOk and LDomOk;
  Log(Format('MODELS verify: firstPayload=%s pickPersisted=%s dom=%s DOM=%s',
    [BoolToStr(LFirstOk, True), BoolToStr(LPickOk, True),
     BoolToStr(LDomOk, True), AResultJson]));
  if not FModelsOk then
  begin
    Finish(False, 'header model selector assertion failed'
      + ' (first=' + BoolToStr(LFirstOk, True)
      + ' pick=' + BoolToStr(LPickOk, True)
      + ' dom=' + BoolToStr(LDomOk, True) + ' read=' + AResultJson + ')');
    Exit;
  end;
  FStage := psFakeTurn;
end;

procedure TChatProofForm.FakeFeedResult(const AErrorCode: HRESULT;
  const AResultJson: string);
var
  LExpected: string;
  LScriptsOk, LDomOk, LBusyReset: Boolean;
begin
  if FStage <> psFakeVerify then
    Exit;
  LExpected := UTF16ToUTF8(FakeOllamaExpectedReply);   // "Hello world"
  // (a) dispatcher ran: dsClear opened the turn. (b) chunks -> dsAppend carrying
  // the exact scripted text. (c) it rendered into the DOM feed.
  LScriptsOk := ScriptsContain('dsClear')
    and ScriptsContain('dsAppend') and ScriptsContain('Hello')
    and ScriptsContain('world') and ScriptsContain('dsFooter');
  LDomOk := (AErrorCode = S_OK) and (Pos(LExpected, AResultJson) > 0);
  LBusyReset := not FController.Busy;   // dsFooter must have cleared busy
  FFakeOk := LScriptsOk and LDomOk and LBusyReset;
  Log(Format('FAKE verify: scripts=%s domRead=%s busyReset=%s DOM=%s',
    [BoolToStr(LScriptsOk, True), BoolToStr(LDomOk, True),
     BoolToStr(LBusyReset, True), Copy(AResultJson, 1, 80)]));
  if not FFakeOk then
  begin
    Finish(False, 'fake turn assertion failed (scripts/dom/busy)');
    Exit;
  end;
  FStage := psAgentTurn;
end;

procedure TChatProofForm.RealFeedResult(const AErrorCode: HRESULT;
  const AResultJson: string);
var
  LReply: string;
begin
  if FStage <> psRealVerify then
    Exit;
  LReply := AResultJson;
  // Strip the outer JSON quotes ExecuteScript wraps the string result in.
  if (Length(LReply) >= 2) and (LReply[1] = '"')
    and (LReply[Length(LReply)] = '"') then
    LReply := Copy(LReply, 2, Length(LReply) - 2);
  FRealReply := Trim(LReply);
  // Real end-to-end succeeds if a non-empty reply actually rendered. Streaming
  // scripts (dsAppend) prove the chunks flowed through the render protocol.
  // Guard against the false green this stage actually produced once: if the mode
  // were left on Agent, the no-host NOTICE would render as a perfectly good
  // "reply" and pass. A real model answer is never our own notice text.
  FRealOk := (AErrorCode = S_OK) and (FRealReply <> '')
    and ScriptsContain('dsAppend')
    and (Pos('MCP server', FRealReply) = 0);
  Log('REAL verify: ok=' + BoolToStr(FRealOk, True)
    + ' reply="' + Copy(FRealReply, 1, 200) + '"');
  FStage := psFinished;
  // The whole proof passes on the deterministic stages (the model selector + the
  // fake turn); the real turn is a bonus captured when a model is reachable.
  Finish(FModelsOk and FFakeOk and FAgentOk, '');
end;

procedure TChatProofForm.Finish(ASuccess: Boolean; const AWhy: string);
var
  LContent: string;
begin
  if FDone then
    Exit;
  FDone := True;
  // Never leave the store's test seam armed: anything that ran later in this
  // process would otherwise read the temp root instead of the real config.
  TExecutorModelStore.RootOverride := '';
  if ASuccess then
    Log('RESULT: PASS')
  else
    Log('RESULT: FAIL ' + AWhy);
  if FProbe then
  begin
    if ASuccess then
    begin
      LContent := 'OK'
        + ' model_selector=' + BoolToStr(FModelsOk, True)
        + ' fake_turn=' + BoolToStr(FFakeOk, True)
        + ' agent_honesty=' + BoolToStr(FAgentOk, True)
        + ' real_turn=' + BoolToStr(FRealOk, True)
        + ' scripts_captured=' + IntToStr(FScripts.Count)
        + ' real_reply=' + FRealReply;
      WriteResult('probe-ok.txt', LContent);
    end
    else
      WriteResult('probe-fail.txt', 'FAIL ' + AWhy
        + ' (models=' + BoolToStr(FModelsOk, True)
        + ' fake=' + BoolToStr(FFakeOk, True)
        + ' agent=' + BoolToStr(FAgentOk, True)
        + ' real=' + BoolToStr(FRealOk, True) + ')');
    FShouldClose := True;   // OnTick closes after this callback returns
  end;
end;

end.
