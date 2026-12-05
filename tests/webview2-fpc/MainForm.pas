unit MainForm;

{$mode delphi}{$H+}

{
  Spike host form for the WebView2-on-FPC probe (Lazarus/FPC 3.2.2, risk R1a).

  Minimal WINDOWED WebView2 host: the LCL form's own HWND is the WebView2
  controller's parent window (ICoreWebView2Controller, NOT the composition
  controller). This is the v1 hosting mode the port plan calls for
  (meta/lazarus-port/webview4delphi-study.md, sections 1.2 and 3): plain
  TWinControl HWND + Set_Bounds/Set_IsVisible, no DirectComposition.

  The three WebView2 async callbacks (environment created -> controller created
  -> navigation completed) are implemented as ordinary TInterfacedObject classes
  -- NOT via the SDK's Callback<> anonymous-method adapter, which FPC 3.2.2
  cannot compile. This is the pattern the real phase-M LCL host will use.
}

interface

uses
  Windows, ActiveX, SysUtils, Classes, Forms, Controls, ExtCtrls,
  Aefos.Win.WebView2;

type
  TMainForm = class;

  // Windowed controller-completed handler.
  // Microsoft ABI: ICoreWebView2CreateCoreWebView2ControllerCompletedHandler,
  // IID {6C4819F3-C9B7-4260-8127-C9F5BDE7F68C}, single method
  //   Invoke(errorCode: HRESULT; createdController: ICoreWebView2Controller).
  // Ref: https://learn.microsoft.com/en-us/microsoft-edge/webview2/reference/win32/icorewebview2createcorewebview2controllercompletedhandler
  // The SDK unit (Aefos.Win.WebView2) declares only the COMPOSITION controller
  // handler; windowed hosting needs this one. Declared here in probe territory.
  // Phase-M: add it to the SDK proper via webview2-specialist (MS-ABI cited).
  ICoreWebView2CreateCoreWebView2ControllerCompletedHandler = interface(IUnknown)
    ['{6C4819F3-C9B7-4260-8127-C9F5BDE7F68C}']
    function Invoke(errorCode: HResult;
      const createdController: ICoreWebView2Controller): HResult; stdcall;
  end;

  // Each handler class implements EXACTLY ONE WebView2 handler interface, so its
  // interface pointer coincides with the IUnknown pointer WebView2 receives --
  // the same single-Invoke layout the SDK's Callback<> reinterpret relies on.
  TEnvHandler = class(TInterfacedObject,
    ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler)
  private
    FOwner: TMainForm;
  public
    constructor Create(AOwner: TMainForm);
    function Invoke(errorCode: HResult;
      const AResult: ICoreWebView2Environment): HResult; stdcall;
  end;

  TCtrlHandler = class(TInterfacedObject,
    ICoreWebView2CreateCoreWebView2ControllerCompletedHandler)
  private
    FOwner: TMainForm;
  public
    constructor Create(AOwner: TMainForm);
    function Invoke(errorCode: HResult;
      const createdController: ICoreWebView2Controller): HResult; stdcall;
  end;

  TNavHandler = class(TInterfacedObject,
    ICoreWebView2NavigationCompletedEventHandler)
  private
    FOwner: TMainForm;
  public
    constructor Create(AOwner: TMainForm);
    function Invoke(const sender: ICoreWebView2;
      const args: ICoreWebView2NavigationCompletedEventArgs): HResult; stdcall;
  end;

  TMainForm = class(TForm)
  private
    FEnv: ICoreWebView2Environment;
    FController: ICoreWebView2Controller;
    FWebView: ICoreWebView2;
    FNavToken: EventRegistrationToken;
    FEnvH: ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler;
    FCtrlH: ICoreWebView2CreateCoreWebView2ControllerCompletedHandler;
    FNavH: ICoreWebView2NavigationCompletedEventHandler;
    FProbe: Boolean;
    FShouldClose: Boolean;
    FSafety: TTimer;
    FLogPath: string;
    FExeDir: string;
    procedure Log(const AText: string);
    procedure WriteResult(const AName, AContent: string);
    procedure OnSafety(Sender: TObject);
    procedure Fail(const AWhy: string);
  protected
    procedure Resize; override;
  public
    procedure SetupAndStart(AProbe: Boolean);
    function EnvCompleted(AHr: HResult;
      const AEnv: ICoreWebView2Environment): HResult;
    function CtrlCompleted(AHr: HResult;
      const ACtrl: ICoreWebView2Controller): HResult;
    function NavCompleted(
      const AArgs: ICoreWebView2NavigationCompletedEventArgs): HResult;
  end;

implementation

const
  // about:blank replacement served straight from a string -- proves render +
  // NavigationCompleted + DocumentTitle round-trip without any file/network.
  CHtml: UnicodeString =
    '<!DOCTYPE html><html><head><meta charset="utf-8">' +
    '<title>Aefos AI - WebView2 on FPC</title></head>' +
    '<body style="margin:0;background:#1e1e1e;color:#e0e0e0;' +
    'font-family:Segoe UI,Arial,sans-serif;display:flex;' +
    'align-items:center;justify-content:center;height:100vh">' +
    '<h1>Aefos AI - WebView2 on FPC</h1></body></html>';

function HrFailed(AHr: HResult): Boolean;
begin
  // HRESULT failure = high (sign) bit set. Avoids depending on Failed()/Succeeded()
  // resolving identically across the RTLs.
  Result := AHr < 0;
end;

{ TEnvHandler }

constructor TEnvHandler.Create(AOwner: TMainForm);
begin
  inherited Create;
  FOwner := AOwner;
end;

function TEnvHandler.Invoke(errorCode: HResult;
  const AResult: ICoreWebView2Environment): HResult;
begin
  Result := FOwner.EnvCompleted(errorCode, AResult);
end;

{ TCtrlHandler }

constructor TCtrlHandler.Create(AOwner: TMainForm);
begin
  inherited Create;
  FOwner := AOwner;
end;

function TCtrlHandler.Invoke(errorCode: HResult;
  const createdController: ICoreWebView2Controller): HResult;
begin
  Result := FOwner.CtrlCompleted(errorCode, createdController);
end;

{ TNavHandler }

constructor TNavHandler.Create(AOwner: TMainForm);
begin
  inherited Create;
  FOwner := AOwner;
end;

function TNavHandler.Invoke(const sender: ICoreWebView2;
  const args: ICoreWebView2NavigationCompletedEventArgs): HResult;
begin
  Result := FOwner.NavCompleted(args);
end;

{ TMainForm }

procedure TMainForm.Log(const AText: string);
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

procedure TMainForm.WriteResult(const AName, AContent: string);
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

procedure TMainForm.SetupAndStart(AProbe: Boolean);
var
  LUserData: string;
  LLoader: string;
  LHr: HResult;
begin
  FProbe := AProbe;
  FExeDir := ExtractFilePath(ParamStr(0));
  FLogPath := FExeDir + 'webview2fpc-probe.log';
  if FileExists(FLogPath) then
    DeleteFile(FLogPath);
  Caption := 'Aefos AI - WebView2 on FPC (windowed)';
  Width := 720;
  Height := 480;
  Position := poScreenCenter;

  // Safety net: in probe mode this both (a) closes the app once a result is
  // written from inside the WebView2 callback (closing directly from the COM
  // callback would re-enter WebView2) and (b) fails the run if no callback ever
  // arrives, so the gate never hangs.
  FSafety := TTimer.Create(Self);
  FSafety.Interval := 500;
  FSafety.OnTimer := OnSafety;
  FSafety.Tag := 0;
  FSafety.Enabled := AProbe;

  // Point the SDK loader at the x86 WebView2Loader.dll shipped next to the exe.
  LLoader := FExeDir + 'WebView2Loader.dll';
  SetWebView2Path(LLoader);
  Log('loader path -> ' + LLoader + ' (exists=' + BoolToStr(FileExists(LLoader), True) + ')');

  LUserData := IncludeTrailingPathDelimiter(GetTempDir) + 'aefos-webview2-fpc-spike';
  ForceDirectories(LUserData);
  Log('user data -> ' + LUserData);

  FEnvH := TEnvHandler.Create(Self);
  // Windowed hosting with default options (nil): the WebView2 runtime is already
  // installed on this machine, so no options object / target version is needed.
  LHr := CreateCoreWebView2EnvironmentWithOptions(nil, PWideChar(UnicodeString(LUserData)),
    nil, FEnvH);
  Log(Format('CreateCoreWebView2EnvironmentWithOptions hr=%.8x', [LHr]));
  if HrFailed(LHr) then
    Fail('CreateEnvironment synchronous failure');
end;

function TMainForm.EnvCompleted(AHr: HResult;
  const AEnv: ICoreWebView2Environment): HResult;
var
  LHr: HResult;
begin
  Result := S_OK;
  Log(Format('EnvCompleted hr=%.8x env=%d', [AHr, Ord(AEnv <> nil)]));
  if HrFailed(AHr) or (AEnv = nil) then
  begin
    Fail('environment creation failed');
    Exit;
  end;
  FEnv := AEnv;
  FCtrlH := TCtrlHandler.Create(Self);
  // Windowed controller parented to the form's own HWND.
  LHr := FEnv.CreateCoreWebView2Controller(Handle, FCtrlH);
  Log(Format('CreateCoreWebView2Controller hr=%.8x', [LHr]));
  if HrFailed(LHr) then
    Fail('CreateController synchronous failure');
end;

function TMainForm.CtrlCompleted(AHr: HResult;
  const ACtrl: ICoreWebView2Controller): HResult;
var
  LRect: tagRECT;
  LHr: HResult;
begin
  Result := S_OK;
  Log(Format('CtrlCompleted hr=%.8x ctrl=%d', [AHr, Ord(ACtrl <> nil)]));
  if HrFailed(AHr) or (ACtrl = nil) then
  begin
    Fail('controller creation failed');
    Exit;
  end;
  FController := ACtrl;
  LHr := FController.Get_CoreWebView2(FWebView);
  Log(Format('Get_CoreWebView2 hr=%.8x wv=%d', [LHr, Ord(FWebView <> nil)]));
  if HrFailed(LHr) or (FWebView = nil) then
  begin
    Fail('Get_CoreWebView2 failed');
    Exit;
  end;

  LRect.Left := 0;
  LRect.Top := 0;
  LRect.right := ClientWidth;
  LRect.bottom := ClientHeight;
  FController.Set_Bounds(LRect);
  FController.Set_IsVisible(1);

  FNavH := TNavHandler.Create(Self);
  FWebView.add_NavigationCompleted(FNavH, FNavToken);
  LHr := FWebView.NavigateToString(PWideChar(CHtml));
  Log(Format('NavigateToString hr=%.8x', [LHr]));
  if HrFailed(LHr) then
    Fail('NavigateToString failed');
end;

function TMainForm.NavCompleted(
  const AArgs: ICoreWebView2NavigationCompletedEventArgs): HResult;
var
  LIsSuccess: Integer;
  LTitle: PWideChar;
  LTitleStr: UnicodeString;
begin
  Result := S_OK;
  LIsSuccess := 0;
  if AArgs <> nil then
    AArgs.Get_IsSuccess(LIsSuccess);
  LTitleStr := '';
  if (FWebView <> nil) and (FWebView.Get_DocumentTitle(LTitle) = S_OK) and (LTitle <> nil) then
  begin
    LTitleStr := LTitle;
    CoTaskMemFree(LTitle);
  end;
  Log(Format('NavCompleted success=%d title="%s"', [LIsSuccess, string(LTitleStr)]));

  if FProbe then
  begin
    WriteResult('probe-ok.txt',
      Format('OK success=%d title=%s', [LIsSuccess, string(LTitleStr)]));
    Log('wrote probe-ok.txt; scheduling close');
    FShouldClose := True; // OnSafety closes after this callback returns
  end;
end;

procedure TMainForm.Fail(const AWhy: string);
begin
  Log('FAIL: ' + AWhy);
  if FProbe then
  begin
    WriteResult('probe-fail.txt', 'FAIL ' + AWhy);
    FShouldClose := True;
  end;
end;

procedure TMainForm.OnSafety(Sender: TObject);
begin
  if FShouldClose then
  begin
    FSafety.Enabled := False;
    Application.Terminate;
    Exit;
  end;
  // 500ms * 40 = 20s hard ceiling: if no WebView2 callback ever arrives, fail
  // rather than hang the gate.
  FSafety.Tag := FSafety.Tag + 1;
  if FSafety.Tag >= 40 then
  begin
    FSafety.Enabled := False;
    Fail('timeout: no NavigationCompleted within 20s');
    Application.Terminate;
  end;
end;

procedure TMainForm.Resize;
var
  LRect: tagRECT;
begin
  inherited Resize;
  if FController <> nil then
  begin
    LRect.Left := 0;
    LRect.Top := 0;
    LRect.right := ClientWidth;
    LRect.bottom := ClientHeight;
    FController.Set_Bounds(LRect);
  end;
end;

end.
