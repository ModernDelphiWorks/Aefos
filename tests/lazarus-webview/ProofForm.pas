unit ProofForm;

{$mode delphi}{$H+}

{
  Two-way bridge proof for the LCL windowed WebView2 host (Aefos.Lazarus.WebViewHost).
  Exercises the FACADE (TAefosLazWebView), not raw COM, so it proves the phase-M
  host surface end to end:

    JS -> Pascal : the navigated page calls window.chrome.webview.postMessage(
                   'aefos-bridge-ok') on load; the host's OnMessageReceived must
                   fire with that exact UTF-8 payload.
    Pascal -> JS : the host runs ExecuteScript to SET document.title, then
                   ExecuteScript-with-result to READ it back; the returned JSON
                   must carry the value we set.

  With --probe it is auto-verifiable like the spike: it writes probe-ok.txt (or
  probe-fail.txt) next to the exe and self-closes. A 20s safety timer fails the
  run rather than hang a headless gate. Closing is deferred to the timer (never
  from inside a WebView2 callback, to avoid COM re-entrancy).
}

interface

uses
  Windows, SysUtils, Classes, Forms, Controls, ExtCtrls,
  Aefos.WebView.Types, Aefos.Win.WebView2, Aefos.Lazarus.WebViewHost;

type
  TProofForm = class(TForm)
  private
    FWeb: TAefosLazWebView;
    FProbe: Boolean;
    FMsgOk: Boolean;       // JS -> Pascal proven
    FRoundTripOk: Boolean; // Pascal -> JS (set + read back) proven
    FDone: Boolean;
    FShouldClose: Boolean;
    FSafety: TTimer;
    FLogPath: string;
    FExeDir: string;
    procedure Log(const AText: string);
    procedure WriteResult(const AName, AContent: string);
    procedure OnSafety(Sender: TObject);
    procedure Finish(ASuccess: Boolean; const AWhy: string);
    procedure TryFinish;
    // Host facade events (of object).
    procedure WebReady;
    procedure WebNav(const ASuccess: Boolean);
    procedure WebMsg(const AMessage: string);
    procedure WebFailed(const AHResult: HRESULT);
    procedure WebTitleRead(const AErrorCode: HRESULT; const AResultJson: string);
  public
    procedure SetupAndStart(AProbe: Boolean);
    // C1 regression: create the host, free it while WebView2 environment/controller
    // creation is still in flight, then pump the loop so the late async callbacks
    // land on a freed control. With the liveness token they are safe no-ops; without
    // it this is a use-after-free / AV. Writes race-ok.txt or race-fail.txt.
    class procedure RunTeardownRace(const AExeDir: string);
  end;

implementation

const
  // The navigated page: on load it fires the JS -> Pascal message. The title is a
  // known sentinel we then OVERWRITE from Pascal, so reading it back proves the
  // write actually reached the DOM (not just an echo of the original).
  CBridgeHtml: string =
    '<!DOCTYPE html><html><head><meta charset="utf-8">' +
    '<title>aefos-initial-title</title></head>' +
    '<body style="margin:0;background:#1e1e1e;color:#e0e0e0;' +
    'font-family:Segoe UI,Arial,sans-serif;display:flex;align-items:center;' +
    'justify-content:center;height:100vh">' +
    '<h1>Aefos AI - LCL bridge proof</h1>' +
    '<script>window.chrome.webview.postMessage("aefos-bridge-ok");</script>' +
    '</body></html>';

  CExpectMsg   = 'aefos-bridge-ok';
  CRoundTripValue = 'AEFOS_RT_OK';

{ TProofForm }

procedure TProofForm.Log(const AText: string);
var
  LFile: TextFile;
begin
  try
    AssignFile(LFile, FLogPath);
    if FileExists(FLogPath) then
      Append(LFile)
    else
      Rewrite(LFile);
    try
      Writeln(LFile, FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + AText);
    finally
      CloseFile(LFile);
    end;
  except
    // logging is best-effort
  end;
end;

procedure TProofForm.WriteResult(const AName, AContent: string);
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

procedure TProofForm.SetupAndStart(AProbe: Boolean);
var
  LLoader: string;
begin
  FProbe := AProbe;
  FExeDir := ExtractFilePath(ParamStr(0));
  FLogPath := FExeDir + 'lazarus-webview-proof.log';
  if FileExists(FLogPath) then
    DeleteFile(FLogPath);
  Caption := 'Aefos AI - LCL WebView2 bridge proof';
  Width := 720;
  Height := 480;
  Position := poScreenCenter;

  FSafety := TTimer.Create(Self);
  FSafety.Interval := 500;
  FSafety.OnTimer := OnSafety;
  FSafety.Tag := 0;
  FSafety.Enabled := AProbe;

  // Point the SDK loader at the x86 WebView2Loader.dll shipped next to the exe.
  LLoader := FExeDir + 'WebView2Loader.dll';
  // L8: cast explicitly across the {$mode delphi} (UTF-8) -> {$MODE DELPHIUNICODE}
  // (UTF-16) SDK seam instead of relying on an implicit AnsiString->UnicodeString.
  SetWebView2Path(UTF8Decode(LLoader));
  Log('loader path -> ' + LLoader + ' (exists=' + BoolToStr(FileExists(LLoader), True) + ')');

  FWeb := TAefosLazWebView.Create(Self);
  FWeb.Parent := Self;
  FWeb.Align := alClient;
  FWeb.OnReady := WebReady;
  FWeb.OnNavigationCompleted := WebNav;
  FWeb.OnMessageReceived := WebMsg;
  FWeb.OnFailed := WebFailed;
  // Queue the navigation; it flushes when the controller is ready.
  FWeb.NavigateToString(CBridgeHtml);
  Log('host created; navigation queued');
end;

procedure TProofForm.WebReady;
begin
  Log('OnReady: controller live');
end;

procedure TProofForm.WebNav(const ASuccess: Boolean);
begin
  Log('OnNavigationCompleted success=' + BoolToStr(ASuccess, True));
  if not ASuccess then
    Exit;
  // Pascal -> JS: SET the title, then READ it back via a result-bearing script.
  FWeb.ExecuteScript('document.title="' + CRoundTripValue + '";');
  FWeb.ExecuteScript('document.title', WebTitleRead);
end;

procedure TProofForm.WebMsg(const AMessage: string);
begin
  // JS -> Pascal.
  Log('OnMessageReceived payload="' + AMessage + '"');
  if AMessage = CExpectMsg then
  begin
    FMsgOk := True;
    TryFinish;
  end;
end;

procedure TProofForm.WebTitleRead(const AErrorCode: HRESULT;
  const AResultJson: string);
begin
  // ExecuteScript returns the value JSON-encoded, e.g. "AEFOS_RT_OK" (with quotes).
  Log(Format('ExecuteScript title read hr=0x%.8x json=%s', [AErrorCode, AResultJson]));
  if (AErrorCode = S_OK) and (Pos(CRoundTripValue, AResultJson) > 0) then
  begin
    FRoundTripOk := True;
    TryFinish;
  end;
end;

procedure TProofForm.WebFailed(const AHResult: HRESULT);
begin
  Log(Format('OnFailed hr=0x%.8x', [AHResult]));
  Finish(False, Format('WebView2 failed (hr=0x%.8x) - runtime/loader missing?', [AHResult]));
end;

procedure TProofForm.TryFinish;
begin
  if FDone then
    Exit;
  if FMsgOk and FRoundTripOk then
    Finish(True, '');
end;

procedure TProofForm.Finish(ASuccess: Boolean; const AWhy: string);
begin
  if FDone then
    Exit;
  FDone := True;
  if ASuccess then
    Log('RESULT: PASS (JS->Pascal + Pascal->JS both proven)')
  else
    Log('RESULT: FAIL ' + AWhy);
  if FProbe then
  begin
    if ASuccess then
      WriteResult('probe-ok.txt',
        Format('OK js_to_pascal=%d pascal_to_js=%d msg=%s roundtrip=%s',
          [Ord(FMsgOk), Ord(FRoundTripOk), CExpectMsg, CRoundTripValue]))
    else
      WriteResult('probe-fail.txt', 'FAIL ' + AWhy);
    FShouldClose := True; // OnSafety closes after the current callback returns
  end;
end;

class procedure TProofForm.RunTeardownRace(const AExeDir: string);
var
  LForm: TForm;
  LWeb: TAefosLazWebView;
  LI: Integer;
  LOk: Boolean;
  LFile: TextFile;
  LResName: string;
begin
  LOk := False;
  try
    LForm := TForm.CreateNew(nil);
    try
      LForm.Caption := 'Aefos AI - teardown race';
      LForm.Width := 320;
      LForm.Height := 240;
      SetWebView2Path(UTF8Decode(AExeDir + 'WebView2Loader.dll'));
      LWeb := TAefosLazWebView.Create(LForm);
      LWeb.Parent := LForm;
      LWeb.Align := alClient;
      LForm.Show;          // realise HWND -> CreateWnd -> env creation kicks off async
      LWeb.HandleNeeded;
      // Free the control IMMEDIATELY -- env/controller creation is still pending.
      LWeb.Free;
      // Pump ~2s so the pending env/controller callbacks arrive on the freed control
      // and must hit the dead liveness token (no-op) instead of dangling Self.
      for LI := 1 to 40 do
      begin
        Application.ProcessMessages;
        Sleep(50);
      end;
      LOk := True;         // survived: no AV crossed the freed control
    finally
      LForm.Free;
    end;
  except
    LOk := False;
  end;
  if LOk then
    LResName := 'race-ok.txt'
  else
    LResName := 'race-fail.txt';
  AssignFile(LFile, AExeDir + LResName);
  Rewrite(LFile);
  try
    if LOk then
      Write(LFile, 'OK teardown-race: freed host mid-creation, no use-after-free')
    else
      Write(LFile, 'FAIL teardown-race');
  finally
    CloseFile(LFile);
  end;
end;

procedure TProofForm.OnSafety(Sender: TObject);
begin
  if FShouldClose then
  begin
    FSafety.Enabled := False;
    Application.Terminate;
    Exit;
  end;
  // 500ms * 40 = 20s hard ceiling.
  FSafety.Tag := FSafety.Tag + 1;
  if FSafety.Tag >= 40 then
  begin
    FSafety.Enabled := False;
    Finish(False, 'timeout: bridge did not complete within 20s'
      + ' (js_to_pascal=' + BoolToStr(FMsgOk, True)
      + ' pascal_to_js=' + BoolToStr(FRoundTripOk, True) + ')');
    Application.Terminate;
  end;
end;

end.
