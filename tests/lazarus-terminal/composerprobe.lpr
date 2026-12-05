{ composerprobe - headless proof of the terminal AI composer's PURE logic:
  TAefosLazComposerAI.Sanitize (reduce a chatty model reply to one runnable
  command line) and BuildPrompt (the cmd.exe shell-command-generator framing).

  The AI ROUND-TRIP itself needs a live IDE + a configured provider (that is the
  owner's live-verify gate); this probe pins the deterministic string logic that
  is easy to regress. No LCL widgetset, no network: pure class functions.

  BUILD + RUN (repo root, AFTER scripts\build-lazarus.ps1 has built the package
  units into packages\Lazarus\lib\i386-win32):
    C:\lazarus\fpc\3.2.2\bin\i386-win32\fpc.exe -Mdelphi -O2 ^
      -Fu packages\Lazarus\lib\i386-win32 ^
      -Fu C:\lazarus\components\lazutils\lib\i386-win32 ^
      tests\lazarus-terminal\composerprobe.lpr
    tests\lazarus-terminal\composerprobe.exe
      ->  AEFOS_COMPOSER_OK <n> cases }
program composerprobe;
{$mode delphi}{$H+}
uses
  SysUtils, Classes,
  Aefos.Lazarus.ComposerAI;

var
  GFails: Integer;

procedure Check(const ACaseName, AGot, AWant: string);
begin
  if AGot <> AWant then
  begin
    WriteLn('FAIL [', ACaseName, '] got="', AGot, '" want="', AWant, '"');
    Inc(GFails);
  end;
end;

procedure Emit(const AMsg: string);
begin
  WriteLn(AMsg);
  with TStringList.Create do
  try
    Add(AMsg);
    SaveToFile(ExtractFilePath(ParamStr(0)) + 'composerprobe-result.txt');
  finally
    Free;
  end;
end;

begin
  GFails := 0;

  // 1) a bare command passes through unchanged.
  Check('bare', TAefosLazComposerAI.Sanitize('dir *.dll'), 'dir *.dll');
  // 2) surrounding whitespace / blank lines are trimmed away.
  Check('whitespace', TAefosLazComposerAI.Sanitize('   dir *.dll   '), 'dir *.dll');
  Check('blanklead', TAefosLazComposerAI.Sanitize(#13#10#13#10'dir *.dll'), 'dir *.dll');
  // 3) a fenced code block: take the content inside the fence.
  Check('fence-plain',
    TAefosLazComposerAI.Sanitize('```'#13#10'dir *.dll'#13#10'```'), 'dir *.dll');
  Check('fence-lang',
    TAefosLazComposerAI.Sanitize('```cmd'#13#10'dir *.dll'#13#10'```'), 'dir *.dll');
  // 4) prose lead-in that ends with ':' then the command on the next line.
  Check('prose-colon',
    TAefosLazComposerAI.Sanitize('Here is the command:'#13#10'dir *.dll'),
    'dir *.dll');
  // 5) prose lead-in + fenced command (both wrappers at once).
  Check('prose-fence',
    TAefosLazComposerAI.Sanitize(
      'Sure, run this:'#13#10'```'#13#10'dir *.dll'#13#10'```'), 'dir *.dll');
  // 6) a leading shell prompt sigil is stripped.
  Check('sigil-dollar', TAefosLazComposerAI.Sanitize('$ dir *.dll'), 'dir *.dll');
  Check('sigil-gt', TAefosLazComposerAI.Sanitize('> dir *.dll'), 'dir *.dll');
  Check('sigil-ps', TAefosLazComposerAI.Sanitize('PS> dir *.dll'), 'dir *.dll');
  // 7) inline wrapping backticks are stripped.
  Check('backticks', TAefosLazComposerAI.Sanitize('`dir *.dll`'), 'dir *.dll');
  // 8) empty / all-fence input yields empty (the caller then shows a notice).
  Check('empty', TAefosLazComposerAI.Sanitize(''), '');
  Check('all-fence', TAefosLazComposerAI.Sanitize('```'#13#10'```'), '');

  // 9) BuildPrompt targets cmd.exe, demands a single line, and carries the request.
  if Pos('cmd.exe', TAefosLazComposerAI.BuildPrompt('list dll files')) = 0 then
  begin
    WriteLn('FAIL [prompt-cmd] BuildPrompt does not mention cmd.exe');
    Inc(GFails);
  end;
  if Pos('list dll files', TAefosLazComposerAI.BuildPrompt('list dll files')) = 0 then
  begin
    WriteLn('FAIL [prompt-req] BuildPrompt does not carry the request text');
    Inc(GFails);
  end;

  if GFails = 0 then
    Emit('AEFOS_COMPOSER_OK 15 cases')
  else
  begin
    Emit('AEFOS_COMPOSER_FAIL ' + IntToStr(GFails) + ' case(s) failed');
    Halt(1);
  end;
end.
