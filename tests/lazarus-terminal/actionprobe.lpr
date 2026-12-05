{ actionprobe - headless proof of the DECOUPLED Action Center Core under FPC:
  the catalog guards (Aefos.OTA.Terminal.Core.Actions), the dollar-brace name
  placeholder scanner/substituter (Aefos.OTA.Terminal.Core.ActionPlaceholders) and
  the runner
  (Aefos.OTA.Terminal.Core.ActionRunner) driving an action's script lines into a
  STUB ITerminalInput -- no VCL, no OTA, no PTY, no LCL.

  This is the exact contract the Lazarus terminal control satisfies
  (TAefosLazTerminalControl implements ITerminalInput): each non-empty script line
  is sent CR-terminated, ConfirmBeforeRun gates the run, and a placeholder-bearing
  action needs a resolver. Proves the shared Core compiles AND behaves under FPC
  3.2.2 with the `of object` callback twins.

  The store's JSON round-trip is proven by the two-compiler package builds (the
  same Core unit the Delphi edition ships), so it is not re-exercised here (it
  would drag LCLProc for the shortcut token into a console link).

  BUILD + RUN (repo root):
    fpc -Mdelphi -O2 -Fu source\terminal\Core -FU <tempdir> \
      tests\lazarus-terminal\actionprobe.lpr
    tests\lazarus-terminal\actionprobe.exe
      ->  AEFOS_ACTION_OK (all N checks passed) }
program actionprobe;

{$mode delphi}{$H+}

uses
  SysUtils, Classes, Generics.Collections,
  Aefos.OTA.Terminal.Core.Actions,
  Aefos.OTA.Terminal.Core.ActionPlaceholders,
  Aefos.OTA.Terminal.Core.ActionRunner;

type
  { Captures every SendInput payload so the test can assert the runner sent the
    right, CR-terminated lines. Always active. }
  TStubInput = class(TInterfacedObject, ITerminalInput)
  private
    FSent: TStringList;
  public
    constructor Create;
    destructor Destroy; override;
    function IsActive: Boolean;
    procedure SendInput(const AText: string);
    property Sent: TStringList read FSent;
  end;

  { Holds the `of object` confirm + resolve callbacks the runner needs on FPC. }
  TGates = class
  public
    ConfirmResult: Boolean;
    ProvideValues: Boolean;
    function Confirm(const AAction: TTerminalAction): Boolean;
    function Resolve(const AAction: TTerminalAction;
      const ANames: TArray<string>;
      out AValues: TDictionary<string, string>): Boolean;
  end;

var
  GFailures: Integer = 0;
  GChecks: Integer = 0;

constructor TStubInput.Create;
begin
  inherited Create;
  FSent := TStringList.Create;
end;

destructor TStubInput.Destroy;
begin
  FSent.Free;
  inherited Destroy;
end;

function TStubInput.IsActive: Boolean;
begin
  Result := True;
end;

procedure TStubInput.SendInput(const AText: string);
begin
  FSent.Add(AText);
end;

function TGates.Confirm(const AAction: TTerminalAction): Boolean;
begin
  Result := ConfirmResult;
end;

function TGates.Resolve(const AAction: TTerminalAction;
  const ANames: TArray<string>;
  out AValues: TDictionary<string, string>): Boolean;
var
  LName: string;
begin
  AValues := nil;
  if not ProvideValues then
    Exit(False);
  AValues := TDictionary<string, string>.Create;
  for LName in ANames do
    AValues.AddOrSetValue(LName, 'X');
  Result := True;
end;

procedure Check(const ACond: Boolean; const AName: string);
begin
  Inc(GChecks);
  if ACond then
    WriteLn('  ok   ', AName)
  else
  begin
    Inc(GFailures);
    WriteLn('  FAIL ', AName);
  end;
end;

function MakeAction(const AName, ACategory: string;
  const ALines: TArray<string>; const AConfirm: Boolean): TTerminalAction;
begin
  Result := TTerminalAction.Create;
  Result.Name := AName;
  Result.Category := ACategory;
  Result.ScriptLines := ALines;
  Result.ConfirmBeforeRun := AConfirm;
end;

procedure TestCatalogGuards;
var
  LCat: TActionCatalog;
  LErr: string;
begin
  WriteLn('[catalog guards]');
  LCat := TActionCatalog.Create;
  try
    Check(LCat.Add(MakeAction('Build', 'Dev', ['make'], False)), 'add valid');
    Check(LCat.Count = 1, 'count = 1 after add');
    // Duplicate name in the same effective category is rejected (Add frees it).
    Check(not LCat.Add(MakeAction('Build', 'Dev', ['make all'], False)),
      'duplicate name+category rejected');
    Check(LCat.Count = 1, 'count still 1 after dup');
    // Same name, different category is allowed.
    Check(LCat.Add(MakeAction('Build', 'CI', ['make ci'], False)),
      'same name other category allowed');
    // Empty name / empty script are invalid.
    Check(not LCat.Validate(MakeAction('', 'X', ['cmd'], False), LErr),
      'empty name invalid');
    Check(not LCat.Validate(MakeAction('N', 'X', [''], False), LErr),
      'empty script invalid');
    // Blank category resolves to General.
    Check(LCat.Add(MakeAction('Ls', '', ['ls'], False)), 'add blank category');
    Check(LCat.ActionsInCategory('General')[0].Name = 'Ls',
      'blank category -> General');
  finally
    LCat.Free;
  end;
end;

procedure TestPlaceholders;
var
  LNames: TArray<string>;
  LOut: TArray<string>;
  LVals: TDictionary<string, string>;
begin
  WriteLn('[placeholders]');
  LNames := TActionPlaceholders.Scan(['echo ${host} ${port} ${host}']);
  Check(Length(LNames) = 2, 'scan dedups to 2 names');
  Check((Length(LNames) = 2) and (LNames[0] = 'host') and (LNames[1] = 'port'),
    'scan order host,port');
  LVals := TDictionary<string, string>.Create;
  try
    LVals.Add('host', 'srv1');
    LVals.Add('port', '22');
    LOut := TActionPlaceholders.Substitute(['ssh ${host} -p ${port}'], LVals);
    Check((Length(LOut) = 1) and (LOut[0] = 'ssh srv1 -p 22'),
      'substitute replaces tokens');
  finally
    LVals.Free;
  end;
end;

procedure TestRunner;
var
  LRunner: TActionRunner;
  LStub: TStubInput;
  LInput: ITerminalInput;
  LGates: TGates;
  LResult: TActionRunResult;
  LAction: TTerminalAction;
begin
  WriteLn('[runner]');
  LRunner := TActionRunner.Create;
  LGates := TGates.Create;
  try
    // --- plain two-line action: both lines sent, each CR-terminated ---------
    LStub := TStubInput.Create;
    LInput := LStub;   // interface ref keeps it alive
    LAction := MakeAction('Two', 'Dev', ['git pull', 'git status'], False);
    try
      LResult := LRunner.RunAction(LAction, LInput, LGates.Confirm);
      Check(LResult.IsSuccess, 'plain run succeeds');
      Check(LResult.LinesSent = 2, 'two lines sent');
      Check((LStub.Sent.Count = 2) and (LStub.Sent[0] = 'git pull'#13)
        and (LStub.Sent[1] = 'git status'#13), 'lines are CR-terminated');
    finally
      LAction.Free;
    end;
    LInput := nil;

    // --- blank lines are skipped -------------------------------------------
    LStub := TStubInput.Create;
    LInput := LStub;
    LAction := MakeAction('Gap', 'Dev', ['a', '', '  ', 'b'], False);
    try
      LResult := LRunner.RunAction(LAction, LInput, LGates.Confirm);
      Check(LResult.LinesSent = 2, 'blank/whitespace lines skipped');
    finally
      LAction.Free;
    end;
    LInput := nil;

    // --- ConfirmBeforeRun: cancel gate stops the run, sends nothing ---------
    LStub := TStubInput.Create;
    LInput := LStub;
    LGates.ConfirmResult := False;
    LAction := MakeAction('Danger', 'Dev', ['rm -rf x'], True);
    try
      LResult := LRunner.RunAction(LAction, LInput, LGates.Confirm);
      Check(LResult.Outcome = aroCancelled, 'confirm=False -> cancelled');
      Check(LStub.Sent.Count = 0, 'cancelled run sends nothing');
    finally
      LAction.Free;
    end;
    LInput := nil;

    // --- ConfirmBeforeRun: accept gate lets it run --------------------------
    LStub := TStubInput.Create;
    LInput := LStub;
    LGates.ConfirmResult := True;
    LAction := MakeAction('Push', 'Dev', ['git push'], True);
    try
      LResult := LRunner.RunAction(LAction, LInput, LGates.Confirm);
      Check(LResult.IsSuccess and (LStub.Sent.Count = 1),
        'confirm=True -> runs');
    finally
      LAction.Free;
    end;
    LInput := nil;

    // --- placeholder action, NO resolver -> needs-a-resolver cancel ---------
    LStub := TStubInput.Create;
    LInput := LStub;
    LAction := MakeAction('Ssh', 'Dev', ['ssh ${host}'], False);
    try
      LResult := LRunner.RunAction(LAction, LInput, LGates.Confirm, nil);
      Check(LResult.Outcome = aroCancelled, 'placeholder + nil resolver cancels');
      Check(LStub.Sent.Count = 0, 'no lines sent without resolver');
    finally
      LAction.Free;
    end;
    LInput := nil;

    // --- placeholder action WITH resolver -> substituted + sent -------------
    LStub := TStubInput.Create;
    LInput := LStub;
    LGates.ProvideValues := True;
    LAction := MakeAction('Ssh2', 'Dev', ['ssh ${host}'], False);
    try
      LResult := LRunner.RunAction(LAction, LInput, LGates.Confirm,
        LGates.Resolve);
      Check(LResult.IsSuccess and (LStub.Sent.Count = 1)
        and (LStub.Sent[0] = 'ssh X'#13), 'resolver substitutes then sends');
    finally
      LAction.Free;
    end;
    LInput := nil;

    // --- no active session --------------------------------------------------
    LAction := MakeAction('X', 'Dev', ['cmd'], False);
    try
      LResult := LRunner.RunAction(LAction, nil, LGates.Confirm);
      Check(LResult.Outcome = aroNoActiveSession, 'nil input -> no session');
    finally
      LAction.Free;
    end;
  finally
    LGates.Free;
    LRunner.Free;
  end;
end;

procedure WriteVerdict;
var
  LVerdict: string;
  LFile: TextFile;
  LPath: string;
begin
  if GFailures = 0 then
    LVerdict := Format('AEFOS_ACTION_OK (all %d checks passed)', [GChecks])
  else
    LVerdict := Format('AEFOS_ACTION_FAIL (%d of %d checks failed)',
      [GFailures, GChecks]);
  WriteLn;
  WriteLn(LVerdict);
  LPath := ExtractFilePath(ParamStr(0)) + 'actionprobe-result.txt';
  AssignFile(LFile, LPath);
  try
    Rewrite(LFile);
    WriteLn(LFile, LVerdict);
  finally
    CloseFile(LFile);
  end;
end;

begin
  try
    TestCatalogGuards;
    TestPlaceholders;
    TestRunner;
    WriteVerdict;
  except
    on E: Exception do
    begin
      WriteLn('EXCEPTION ', E.ClassName, ': ', E.Message);
      Halt(2);
    end;
  end;
  if GFailures <> 0 then
    Halt(1);
end.
