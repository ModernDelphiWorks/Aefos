program lazwebviewproof;

{$mode delphi}{$H+}

{
  Runtime proof entry point for the LCL windowed WebView2 host (phase M, first
  slice). Hosts TAefosLazWebView (Aefos.Lazarus.WebViewHost) and proves the
  two-way JS<->Pascal bridge. Run with --probe to auto-verify (writes
  probe-ok.txt / probe-fail.txt next to the exe and self-closes); without --probe
  it shows the page interactively.

  FPC 3.2.2 / i386-win32. Needs the x86 WebView2Loader.dll beside the exe and the
  installed WebView2 Runtime (same prerequisites the merged spike used).
}

uses
  Interfaces,   // LCL widgetset
  Forms,
  ActiveX,
  Windows,
  SysUtils,
  ProofForm;

  function HasParam(const AName: string): Boolean;
  var
    LI: Integer;
  begin
    Result := False;
    for LI := 1 to ParamCount do
      if SameText(ParamStr(LI), AName) then
        Exit(True);
  end;

var
  LForm: TProofForm;
begin
  // WebView2 requires an STA; the host also calls CoInitializeEx defensively, but
  // doing it here first mirrors the spike and keeps the apartment owned by main.
  CoInitializeEx(nil, COINIT_APARTMENTTHREADED);
  try
    Application.Scaled := True;
    Application.Initialize;
    if HasParam('--race') then
    begin
      // C1 regression: free the host mid-creation and pump the loop; the run passes
      // if no use-after-free occurs (race-ok.txt written).
      TProofForm.RunTeardownRace(ExtractFilePath(ParamStr(0)));
      Application.Terminate;
    end
    else
    begin
      LForm := TProofForm.CreateNew(Application);
      LForm.Show;             // realise the HWND before the async controller create
      LForm.SetupAndStart(HasParam('--probe'));
      Application.Run;
    end;
  finally
    CoUninitialize;
  end;
end.
