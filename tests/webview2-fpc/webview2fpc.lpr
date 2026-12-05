program webview2fpc;

{$mode delphi}{$H+}

{
  WebView2-on-FPC spike entry point (Lazarus/FPC 3.2.2, i386-win32).

  A minimal LCL app that hosts a WINDOWED WebView2 in a form via Aefos's own
  clean-room SDK (source/webview/Aefos.Win.WebView2.pas). Run with --probe to
  auto-verify: it writes probe-ok.txt (or probe-fail.txt) next to the exe and
  closes itself once NavigationCompleted fires. Without --probe it just shows
  the page interactively.
}

uses
  Interfaces,   // LCL widgetset
  Forms,
  ActiveX,
  Windows,
  SysUtils,
  MainForm;

  function WantProbe: Boolean;
  var
    LI: Integer;
  begin
    Result := False;
    for LI := 1 to ParamCount do
      if SameText(ParamStr(LI), '--probe') then
        Exit(True);
  end;

var
  LForm: TMainForm;
begin
  // WebView2 requires an STA. LCL does not CoInitialize for us.
  CoInitializeEx(nil, COINIT_APARTMENTTHREADED);
  try
    Application.Scaled := True;
    Application.Initialize;
    LForm := TMainForm.CreateNew(Application);
    LForm.Show;                 // realise the HWND before the async controller create
    LForm.SetupAndStart(WantProbe);
    Application.Run;
  finally
    CoUninitialize;
  end;
end.
