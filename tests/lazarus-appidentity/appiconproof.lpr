program appiconproof;

{ Headless proof for Aefos.Lazarus.AppIdentity.

  WHAT IT PROVES, AND WHY IT IS NOT OBVIOUS
  -----------------------------------------
  ApplyIcon swallows every failure on purpose (a picture may never cost the user
  his IDE), so a .ico the LCL cannot read would degrade SILENTLY to "no icon" -
  the exact bug the feature exists to fix, shipped invisibly. This binary is the
  one place that asserts the happy path really happened:

    1. WITH the icon staged, Application.Icon stops being empty and BOTH handles
       the widgetset needs (SmallIconHandle = taskbar/small, BigIconHandle =
       Alt+Tab/large) resolve to a real HICON. Those two handles are literally
       what TApplication.IconChanged hands to Widgetset.AppSetIcon.
    2. The MAIN FORM gets one too. TMainIDEBar loads its own 'WIN_MAIN' icon
       (ide\mainbar.pas:636), so it does NOT fall back to Application.Icon and
       needs the explicit second assignment - a main form standing in for the
       IDE bar is how that half is proven without an IDE.
    3. WITHOUT the file, the call is a clean no-op: Application.Icon stays empty,
       no exception escapes, and the IDE keeps the stock Lazarus icon.

  It runs the REAL unit against the REAL .ico the installer ships, through the
  REAL LCL reader - the reader IS the risk, and .NET being able to read the file
  proves nothing about the LCL.

  WHY IT READS THE FILE ITSELF FIRST, UNGUARDED
  ---------------------------------------------
  "Application.Icon is not empty" is NOT enough, and the first cut of this proof
  passed while the icon was broken. TCustomIcon.ReadStream adds frames as it goes
  and the first cut's .ico carried a 128x128 PNG frame, which the LCL feeds to
  its DIB reader (icon.inc:880 sniffs PNG only where the size byte is 0, i.e.
  256): it raised halfway through, ApplyIcon swallowed the exception exactly as
  designed, and what was left was a non-empty, HALF-LOADED icon. So the proof
  opens the shipped file in its own TIcon with NO try/except - a reader failure
  then escapes and fails the run - and asserts the FRAME COUNT, which is what
  "every frame was read" actually means.

  APPDATA is the seam: the unit resolves %APPDATA%\Aefos\aefos-lazarus.ico, so
  the runner points APPDATA at a scratch folder and never touches the real one. }

{$mode delphi}
{$H+}
{$APPTYPE CONSOLE}

uses
  Interfaces,   // the widgetset: TIcon needs one to produce an HICON
  Forms,
  Graphics,     // TIcon: the frame-by-frame read the guarded path would hide
  SysUtils,
  Aefos.Lazarus.AppIdentity;

const
  { Frames in installer\lazarus\aefos-lazarus.ico, per
    scripts\build-aefos-icon.ps1 $Sizes: 16/24/32/48/64/128 as DIB + 256 as PNG.
    Anything less means the reader stopped early. }
  cExpectedFrames = 7;

var
  GFailures: Integer = 0;
  { Stands in for TMainIDEBar: the first form created through
    Application.CreateForm becomes Application.MainForm
    (lcl\include\application.inc:2307 UpdateMainForm). }
  GMainForm: TForm = nil;

procedure Check(const AWhat: string; ACondition: Boolean);
begin
  if ACondition then
    WriteLn('  ok   : ', AWhat)
  else
  begin
    WriteLn('  FAIL : ', AWhat);
    Inc(GFailures);
  end;
end;

{ Opens the shipped .ico with NO exception guard and counts the frames. Called
  only in 'icon' mode; a reader failure escapes to the caller's handler and fails
  the run, which is the whole point. }
procedure CheckFileIsFullyReadable(const APath: string);
var
  LIcon: TIcon;
  LCount: Integer;
begin
  LIcon := TIcon.Create;
  try
    LIcon.LoadFromFile(APath);
    LCount := LIcon.Count;
  finally
    LIcon.Free;
  end;
  Check('the LCL reads EVERY frame of the shipped icon (' + IntToStr(LCount)
    + ' of ' + IntToStr(cExpectedFrames) + ')', LCount = cExpectedFrames);
end;

procedure RunProof;
var
  LExpectIcon: Boolean;
begin
  { argv[1] = 'icon' when the runner staged the file, 'noicon' when it did not. }
  LExpectIcon := (ParamCount >= 1) and SameText(ParamStr(1), 'icon');
  WriteLn('appiconproof: mode=', ParamStr(1), ' path=', TAefosLazAppIdentity.IconPath);

  Check('icon path resolves under APPDATA',
    Pos('\Aefos\aefos-lazarus.ico', TAefosLazAppIdentity.IconPath) > 0);
  Check('application icon starts empty', Application.Icon.Empty);
  Check('the stand-in main form is the application main form',
    Application.MainForm = GMainForm);
  Check('the main form has no icon before the call', GMainForm.Icon.Empty);

  TAefosLazAppIdentity.ApplyIcon;

  if LExpectIcon then
  begin
    CheckFileIsFullyReadable(TAefosLazAppIdentity.IconPath);
    Check('application icon is loaded', not Application.Icon.Empty);
    Check('every frame reached Application.Icon',
      Application.Icon.Count = cExpectedFrames);
    Check('small icon handle is real (taskbar)', Application.SmallIconHandle <> 0);
    Check('big icon handle is real (Alt+Tab)', Application.BigIconHandle <> 0);
    { The half TMainIDEBar's own 'WIN_MAIN' icon would otherwise defeat: the main
      window's title bar. An empty form icon here means the second assignment did
      not happen. }
    Check('the main window (title bar) icon was assigned too',
      (not GMainForm.Icon.Empty) and (GMainForm.Icon.Count = cExpectedFrames));
  end
  else
  begin
    Check('application icon stays empty when nothing is staged',
      Application.Icon.Empty);
    Check('no handle is invented when nothing is staged',
      Application.SmallIconHandle = 0);
    Check('the main window icon is left alone when nothing is staged',
      GMainForm.Icon.Empty);
  end;
end;

begin
  Application.Initialize;
  { Never shown - it exists only to BE Application.MainForm, the role
    TMainIDEBar plays in the IDE. }
  Application.CreateForm(TForm, GMainForm);
  try
    RunProof;
  except
    on E: Exception do
    begin
      WriteLn('  FAIL : an exception escaped ApplyIcon: ', E.ClassName, ': ', E.Message);
      Inc(GFailures);
    end;
  end;
  if GFailures = 0 then
  begin
    WriteLn('PASS');
    ExitCode := 0;
  end
  else
  begin
    WriteLn('FAIL (', GFailures, ')');
    ExitCode := 1;
  end;
end.
