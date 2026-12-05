program lazchatproof;

{$mode delphi}{$H+}

{
  Runtime-proof entry point for the FULL LCL chat loop (phase M payoff, Ollama
  path). Hosts the real TAefosLazWebView + TAefosLazChatController loading the
  real chat shell and drives a turn by simulating the shell's JS->Pascal send.

  Run with --probe to auto-verify (writes probe-ok.txt / probe-fail.txt next to
  the exe and self-closes); without --probe it stays open for interactive poking.
  The real end-to-end turn uses the model named by --model=<name> (or the
  AEFOS_CHAT_MODEL env var), defaulting to qwen2.5:0.5b.

  FPC 3.2.2 / i386-win32. Needs the x86 WebView2Loader.dll beside the exe and the
  installed WebView2 Runtime (same prerequisites the phase-M webview proof used).
}

uses
  Interfaces,   // LCL widgetset
  Forms,
  ActiveX,
  Windows,
  SysUtils,
  ChatProofForm;

  function HasParam(const AName: string): Boolean;
  var
    LI: Integer;
  begin
    Result := False;
    for LI := 1 to ParamCount do
      if SameText(ParamStr(LI), AName) then
        Exit(True);
  end;

  function ParamValue(const APrefix, ADefault: string): string;
  var
    LI: Integer;
    LArg: string;
  begin
    Result := ADefault;
    for LI := 1 to ParamCount do
    begin
      LArg := ParamStr(LI);
      if Copy(LArg, 1, Length(APrefix)) = APrefix then
        Exit(Copy(LArg, Length(APrefix) + 1, MaxInt));
    end;
  end;

var
  LForm: TChatProofForm;
  LModel: string;
begin
  LModel := ParamValue('--model=', GetEnvironmentVariable('AEFOS_CHAT_MODEL'));
  if LModel = '' then
    LModel := 'qwen2.5:0.5b';
  // WebView2 requires an STA; the host CoInitializes defensively too, but owning
  // the apartment on the main thread first mirrors the phase-M proof.
  CoInitializeEx(nil, COINIT_APARTMENTTHREADED);
  try
    Application.Scaled := True;
    Application.Initialize;
    LForm := TChatProofForm.CreateNew(Application);   // no .lfm resource
    LForm.Show;                 // realise the HWND before the async controller create
    LForm.SetupAndStart(HasParam('--probe'), LModel);
    Application.Run;
  finally
    CoUninitialize;
  end;
end.
