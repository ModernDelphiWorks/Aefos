unit Tests.CommandSkills;

{
  Contract tests for declared skill resolution in COMMAND.md (front 3:
  ENCARGO-commands-resolve-skills.md).

  Covers:
    1. Frontmatter `skill:` parsing + additive proof (commands without `skill:`
       and free-form chat text behave unchanged; factory is not touched).
    2. Unknown frontmatter keys remain ignored.
    3. Declared skill resolves and its stripped body reaches the assembled prompt.
    4. Injected block carries origin (addon slug, version, trust) and the
       catalogue's verbatim UNTRUSTED_CONTENT_NOTICE.
    5. Supporting files are listed with reachable absolute paths.
    6. An unresolvable declared skill fails visibly with its reason and NEVER
       degrades into plain chat text.
    7. A skill file tampered after install fails the catalogue's per-file
       SHA-256 check and surfaces as the command's failure reason.
    8. `skill:` survives a SaveCommand / LoadCommand round-trip.
}

interface

type
  TCheckProc = procedure(const AName: string; const ACond: Boolean);

procedure RunCommandSkillTests(const ACheck: TCheckProc);

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Aefos.Addons.Types,
  Aefos.Addons.Paths,
  Aefos.Addons.Ledger,
  Aefos.MCP.Skills,
  Aefos.Provider.Types,
  Aefos.Provider.Registry,
  Aefos.Executor.Models,
  Aefos.OTA.Chat.Core.Config.Types,
  Aefos.OTA.Chat.Core.Dispatcher.Types,
  Aefos.OTA.Chat.Core.CLIDispatcher,
  Aefos.OTA.Chat.Core.ProjectContextBuilder.Types,
  Aefos.OTA.Chat.Core.CommandRegistry.Types,
  Aefos.OTA.Chat.Core.CommandRegistry,
  Aefos.OTA.Chat.Core.CommandExecutor,
  Aefos.OTA.Chat.UI.OutputPanel.Edge;

var
  GTempSeq: Integer = 0;

function _MakeTempDir(const ALabel: string): string;
begin
  Inc(GTempSeq);
  Result := TPath.Combine(TPath.GetTempPath,
    Format('aefos_cmd_skills_%d_%s_%d',
      [GTempSeq, ALabel, TThread.GetTickCount64]));
  if TDirectory.Exists(Result) then
    TDirectory.Delete(Result, True);
  TDirectory.CreateDirectory(Result);
end;

procedure _RemoveDirQuiet(const ADir: string);
begin
  try
    if (ADir <> '') and TDirectory.Exists(ADir) then
      TDirectory.Delete(ADir, True);
  except
    // Best-effort temp cleanup.
  end;
end;

procedure _WriteUtf8NoBom(const APath, AText: string);
var
  LDir: string;
  LBytes: TBytes;
begin
  LDir := TPath.GetDirectoryName(APath);
  if (LDir <> '') and (not TDirectory.Exists(LDir)) then
    TDirectory.CreateDirectory(LDir);
  LBytes := TEncoding.UTF8.GetBytes(AText);
  TFile.WriteAllBytes(APath, LBytes);
end;

function _WriteCommandFile(const ARoot, AName, AContent: string): string;
begin
  Result := TPath.Combine(
    TPath.Combine(TPath.Combine(ARoot, '.aefos\commands'), AName),
    'COMMAND.md');
  _WriteUtf8NoBom(Result, AContent);
end;

function _WriteSkillDir(const ASkillsRoot, ADirName, AFrontmatterName,
  ADescription, ABody: string; const AExtraFrontmatter: string = ''): string;
var
  LText: string;
begin
  Result := TPath.Combine(ASkillsRoot, ADirName);
  TDirectory.CreateDirectory(Result);
  LText := '---' + #10 +
    'name: ' + AFrontmatterName + #10 +
    'description: ' + ADescription + #10;
  if AExtraFrontmatter <> '' then
    LText := LText + AExtraFrontmatter + #10;
  LText := LText + '---' + #10 + #10 + ABody + #10;
  _WriteUtf8NoBom(TPath.Combine(Result, SKILL_FILE_NAME), LText);
end;

procedure _WriteAddonLedger(const ALedgerPath, ASlug, AVersion: string;
  const ATrust: TAddonTrust; const ASkillDir: string);
var
  LFiles: TArray<string>;
  LItem: TInstalledAddon;
begin
  LFiles := TDirectory.GetFiles(ASkillDir, '*', TSearchOption.soAllDirectories);
  LItem := Default(TInstalledAddon);
  LItem.Slug := ASlug;
  LItem.Version := AVersion;
  LItem.Trust := ATrust;
  LItem.Sha256 := StringOfChar('a', 64);
  LItem.InstalledAt := '2026-12-04T00:00:00Z';
  LItem.Artifacts.HasSkill := True;
  LItem.Files := LFiles;
  LItem.FileDigests := TAddonLedger.ComputeFileDigests(LFiles);
  SetLength(LItem.Roots, 1);
  LItem.Roots[0] := ExcludeTrailingPathDelimiter(TPath.GetFullPath(ASkillDir));
  _WriteUtf8NoBom(ALedgerPath, TAddonLedger.Serialize([LItem]));
end;

function _MakeOrigin(const AKind, ASlug, AVersion: string;
  const ATrust: TAddonTrust; const ARoot: string): TSkillOrigin;
begin
  Result := Default(TSkillOrigin);
  Result.Kind := AKind;
  Result.AddonSlug := ASlug;
  Result.Version := AVersion;
  Result.Trust := ATrust;
  Result.Root := ARoot;
end;

function _MakeCatalogueFactory(const ASkillsRoot: string;
  const ALedgerPath: string = '';
  const ACallCounter: PInteger = nil): TFunc<TSkillCatalogue>;
begin
  Result :=
    function: TSkillCatalogue
    var
      LSources: TArray<ISkillSource>;
    begin
      if ACallCounter <> nil then
        Inc(ACallCounter^);
      SetLength(LSources, 1);
      LSources[0] := TLocalSkillSource.Create(
        _MakeOrigin('local', 'user-skills', '', atCommunity, ASkillsRoot),
        ASkillsRoot, ALedgerPath);
      Result := TSkillCatalogue.Create(LSources);
    end;
end;

type
  TFakeRunHandle = class(TInterfacedObject, IDispatcherRunHandle)
  private
    FId: TGUID;
  public
    constructor Create;
    function IsRunning: Boolean;
    procedure Cancel;
    function WaitFor(const ATimeoutMs: Cardinal): Boolean;
    function RunId: TGUID;
    function StderrText: string;
  end;

  TRecordingDispatcher = class(TInterfacedObject, ICLIDispatcher)
  public
    DispatchCount: Integer;
    LastRequest: TDispatchRequest;
    LastPrompt: string;
    procedure Reset;
    function Dispatch(const ARequest: TDispatchRequest;
      const AOnOutput: TDispatcherChunkCallback;
      const AOnComplete: TDispatcherCompleteCallback;
      const AOnError: TDispatcherErrorCallback): IDispatcherRunHandle; reintroduce;
  end;

  TRecordingSurface = class(TInterfacedObject, IOutputPanelSurface)
  public
    Shown: Boolean;
    Cleared: Boolean;
    ErrorCount: Integer;
    LastErrorClass: string;
    LastErrorMessage: string;
    LastErrorCode: string;
    LastErrorSkill: string;
    procedure Reset;
    procedure Show;
    procedure Clear;
    procedure AppendChunk(const AText: string; const AStream: TStdStream);
    procedure ReportComplete(const AExitCode: Integer);
    procedure ReportError(const AException: Exception);
  end;

  TFakeContextBuilder = class(TInterfacedObject, IProjectContextBuilder)
  public
    function Build(const ASelection: string): TProjectContext;
    function Render(const AContext: TProjectContext): string;
  end;

  TExecutorHarness = record
    AppDataDir: string;
    ModelsDir: string;
    OldAppData: string;
    HadAppData: Boolean;
    OldModelsOverride: string;
    Dispatcher: TRecordingDispatcher;
    DispatcherRef: ICLIDispatcher;
    Surface: TRecordingSurface;
    SurfaceRef: IOutputPanelSurface;
    BuilderRef: IProjectContextBuilder;
    ResolverCalls: Integer;
    Executor: ICommandExecutor;
    procedure Init(const ABaseDir: string; const ARegistry: ICommandRegistry);
    procedure Done;
  end;

constructor TFakeRunHandle.Create;
begin
  inherited Create;
  CreateGUID(FId);
end;

function TFakeRunHandle.IsRunning: Boolean;
begin
  Result := False;
end;

procedure TFakeRunHandle.Cancel;
begin
end;

function TFakeRunHandle.WaitFor(const ATimeoutMs: Cardinal): Boolean;
begin
  Result := True;
end;

function TFakeRunHandle.RunId: TGUID;
begin
  Result := FId;
end;

function TFakeRunHandle.StderrText: string;
begin
  Result := '';
end;

procedure TRecordingDispatcher.Reset;
begin
  DispatchCount := 0;
  LastRequest := Default(TDispatchRequest);
  LastPrompt := '';
end;

function TRecordingDispatcher.Dispatch(const ARequest: TDispatchRequest;
  const AOnOutput: TDispatcherChunkCallback;
  const AOnComplete: TDispatcherCompleteCallback;
  const AOnError: TDispatcherErrorCallback): IDispatcherRunHandle;
begin
  Inc(DispatchCount);
  LastRequest := ARequest;
  LastPrompt := ARequest.Prompt;
  Result := TFakeRunHandle.Create;
end;

procedure TRecordingSurface.Reset;
begin
  Shown := False;
  Cleared := False;
  ErrorCount := 0;
  LastErrorClass := '';
  LastErrorMessage := '';
  LastErrorCode := '';
  LastErrorSkill := '';
end;

procedure TRecordingSurface.Show;
begin
  Shown := True;
end;

procedure TRecordingSurface.Clear;
begin
  Cleared := True;
end;

procedure TRecordingSurface.AppendChunk(const AText: string;
  const AStream: TStdStream);
begin
end;

procedure TRecordingSurface.ReportComplete(const AExitCode: Integer);
begin
end;

procedure TRecordingSurface.ReportError(const AException: Exception);
begin
  Inc(ErrorCount);
  if Assigned(AException) then
  begin
    LastErrorClass := AException.ClassName;
    LastErrorMessage := AException.Message;
    if AException is ECommandSkillResolutionError then
    begin
      LastErrorCode := ECommandSkillResolutionError(AException).ReasonCode;
      LastErrorSkill := ECommandSkillResolutionError(AException).SkillName;
    end;
  end;
end;

function TFakeContextBuilder.Build(const ASelection: string): TProjectContext;
begin
  Result := Default(TProjectContext);
  Result.ProjectName := 'TestProject';
  Result.Selection := ASelection;
end;

function TFakeContextBuilder.Render(const AContext: TProjectContext): string;
begin
  Result := '## Project context' + sLineBreak + sLineBreak +
    'Project: ' + AContext.ProjectName;
end;

procedure TExecutorHarness.Init(const ABaseDir: string;
  const ARegistry: ICommandRegistry);
var
  LProfile: IExecutorProfile;
  LCallsPtr: PInteger;
begin
  AppDataDir := TPath.Combine(ABaseDir, 'appdata');
  ModelsDir := TPath.Combine(ABaseDir, 'models');
  TDirectory.CreateDirectory(AppDataDir);
  TDirectory.CreateDirectory(ModelsDir);
  OldAppData := GetEnvironmentVariable('APPDATA');
  HadAppData := OldAppData <> '';
  {$IFDEF MSWINDOWS}
  SetEnvironmentVariable('APPDATA', PChar(AppDataDir));
  {$ENDIF}
  OldModelsOverride := TExecutorModelStore.RootOverride;
  TExecutorModelStore.RootOverride := ModelsDir;

  Dispatcher := TRecordingDispatcher.Create;
  DispatcherRef := Dispatcher;
  Surface := TRecordingSurface.Create;
  SurfaceRef := Surface;
  BuilderRef := TFakeContextBuilder.Create;
  ResolverCalls := 0;
  LCallsPtr := @ResolverCalls;
  LProfile := TProviderRegistry.ResolveExecutorProfile(ekClaude);

  Executor := TCommandExecutor.Create(
    ARegistry,
    BuilderRef,
    DispatcherRef,
    SurfaceRef,
    function: string
    begin
      Inc(LCallsPtr^);
      Result := 'C:\fake\claude.exe';
    end,
    LProfile,
    function: TConfig
    begin
      Result := DefaultConfig;
      Result.Executor := ekClaude;
    end,
    function: string
    begin
      Result := ABaseDir;
    end);
end;

procedure TExecutorHarness.Done;
begin
  Executor := nil;
  DispatcherRef := nil;
  SurfaceRef := nil;
  BuilderRef := nil;
  TExecutorModelStore.RootOverride := OldModelsOverride;
  {$IFDEF MSWINDOWS}
  if HadAppData then
    SetEnvironmentVariable('APPDATA', PChar(OldAppData))
  else
    SetEnvironmentVariable('APPDATA', nil);
  {$ENDIF}
end;

function _MakeRegistry(const AProjectRoot, AGlobalRoot: string;
  const AFactory: TFunc<TSkillCatalogue> = nil): ICommandRegistry;
begin
  Result := TCommandRegistry.Create(
    function: string
    begin
      Result := AProjectRoot;
    end,
    function: string
    begin
      Result := AGlobalRoot;
    end,
    AFactory);
end;

function _FindRepoRoot: string;
var
  LCur: string;
  LI: Integer;
begin
  LCur := ExtractFileDir(ParamStr(0));
  for LI := 0 to 6 do
  begin
    if TFile.Exists(TPath.Combine(LCur, 'AGENTS.md')) then
      Exit(LCur);
    LCur := TPath.GetDirectoryName(LCur);
    if LCur = '' then
      Break;
  end;
  Result := '';
end;

// ---------------------------------------------------------------------------
// 1. COMMAND.md declaring skill: parses it; one without still parses and every
//    existing command (and free-form chat fallback) is unaffected.
// ---------------------------------------------------------------------------
procedure Case1_ParseSkillAndAdditiveProof(const ACheck: TCheckProc);
var
  LBase, LProj, LGlobal, LSkills, LRepoRoot, LSeedPath: string;
  LFactoryCalls: Integer;
  LReg: ICommandRegistry;
  LCmd: TCanonicalCommand;
  LMeta: TCommandMetadata;
  LHarness: TExecutorHarness;
begin
  Writeln('-- Command skills 1: frontmatter skill: parse + additive proof --');
  LBase := _MakeTempDir('case1');
  try
    LProj := TPath.Combine(LBase, 'proj');
    LGlobal := TPath.Combine(LBase, 'global');
    LSkills := TPath.Combine(LBase, 'skills');
    TDirectory.CreateDirectory(LProj);
    TDirectory.CreateDirectory(LGlobal);
    TDirectory.CreateDirectory(LSkills);

    _WriteCommandFile(LProj, 'with-skill',
      '---' + #10 +
      'name: with-skill' + #10 +
      'description: Command bound to a skill' + #10 +
      'version: 1.0.0' + #10 +
      'tags: orm, delphi' + #10 +
      'skill: delphi-janus-specialist' + #10 +
      '---' + #10 + #10 +
      'Inspect the entity mappings.');

    _WriteCommandFile(LProj, 'case-skill',
      '---' + #10 +
      'name: case-skill' + #10 +
      'description: Uppercase skill key' + #10 +
      'SKILL: upper-skill' + #10 +
      '---' + #10 +
      'Body line.');

    _WriteCommandFile(LProj, 'plain-cmd',
      '---' + #10 +
      'name: plain-cmd' + #10 +
      'description: Existing command without a skill' + #10 +
      'version: 2.1.0' + #10 +
      'tags: review' + #10 +
      '---' + #10 + #10 +
      'Review the active unit carefully.');

    _WriteCommandFile(LGlobal, 'shadowed-cmd',
      '---' + #10 +
      'name: shadowed-cmd' + #10 +
      'description: Global version' + #10 +
      'skill: global-skill' + #10 +
      '---' + #10 +
      'Global body.');

    _WriteCommandFile(LProj, 'shadowed-cmd',
      '---' + #10 +
      'name: shadowed-cmd' + #10 +
      'description: Project version' + #10 +
      'skill: project-skill' + #10 +
      '---' + #10 +
      'Project body.');

    LFactoryCalls := 0;
    LReg := _MakeRegistry(LProj, LGlobal,
      _MakeCatalogueFactory(LSkills, '', @LFactoryCalls));

    LCmd := LReg.LoadCommand('with-skill');
    ACheck('command with skill: parses Skill field',
      LCmd.Skill = 'delphi-janus-specialist');
    ACheck('command with skill: keeps Name and Description',
      (LCmd.Name = 'with-skill') and
      (LCmd.Description = 'Command bound to a skill'));
    ACheck('command with skill: keeps Instructions identical to LoadBody',
      (LCmd.Instructions = 'Inspect the entity mappings.') and
      (LReg.LoadBody('with-skill') = LCmd.Instructions));
    LMeta := LReg.Get('with-skill');
    ACheck('command with skill: Get/metadata remains intact',
      (LMeta.Name = 'with-skill') and (LMeta.Version = '1.0.0') and
      (Length(LMeta.Tags) = 2));

    ACheck('skill key is matched case-insensitively',
      LReg.LoadCommand('case-skill').Skill = 'upper-skill');

    LCmd := LReg.LoadCommand('plain-cmd');
    ACheck('command without skill: parses with empty Skill',
      LCmd.Skill = '');
    ACheck('command without skill: keeps Instructions identical to LoadBody',
      (LCmd.Instructions = 'Review the active unit carefully.') and
      (LReg.LoadBody('plain-cmd') = LCmd.Instructions));

    ACheck('project command shadows global command skill declaration',
      LReg.LoadCommand('shadowed-cmd').Skill = 'project-skill');

    // Additive check on shipped COMMAND.md files in this repository.
    LRepoRoot := _FindRepoRoot;
    if LRepoRoot <> '' then
    begin
      LSeedPath := TPath.Combine(LRepoRoot,
        'meta\addons-seed\janus-orm\command\COMMAND.md');
      if TFile.Exists(LSeedPath) then
      begin
        _WriteCommandFile(LProj, 'janus-orm',
          TEncoding.UTF8.GetString(TFile.ReadAllBytes(LSeedPath)));
        LCmd := LReg.LoadCommand('janus-orm');
        ACheck('existing janus-orm seed COMMAND.md still parses unchanged',
          (LCmd.Name = 'janus-orm') and (LCmd.Skill = '') and
          (LCmd.Instructions <> ''));
      end;
      LSeedPath := TPath.Combine(LRepoRoot,
        'assets\default-addons\aefos-addon-author\commands\create-addon\COMMAND.md');
      if TFile.Exists(LSeedPath) then
      begin
        _WriteCommandFile(LProj, 'create-addon',
          TEncoding.UTF8.GetString(TFile.ReadAllBytes(LSeedPath)));
        LCmd := LReg.LoadCommand('create-addon');
        ACheck('existing create-addon COMMAND.md still parses unchanged',
          (LCmd.Name = 'create-addon') and (LCmd.Skill = '') and
          (LCmd.Instructions <> ''));
      end;
    end;

    // Executing a command with no skill: never touches the skill catalogue or
    // appends a skill block; free-form text still degrades to chat text.
    LHarness.Init(LBase, LReg);
    try
      LHarness.Executor.Execute('plain-cmd', '');
      ACheck('plain command dispatches without error',
        (LHarness.Dispatcher.DispatchCount = 1) and
        (LHarness.Surface.ErrorCount = 0));
      ACheck('plain command body reaches prompt with no skill block',
        (Pos('Review the active unit carefully.', LHarness.Dispatcher.LastPrompt) > 0) and
        (Pos('BEGIN RESOLVED SKILL', LHarness.Dispatcher.LastPrompt) = 0));
      ACheck('plain command never instantiates the skill catalogue',
        LFactoryCalls = 0);

      LHarness.Dispatcher.Reset;
      LHarness.Surface.Reset;
      LHarness.Executor.Execute('What does C:\src\Main.pas do?', '');
      ACheck('free-form chat text with path chars still uses fallback',
        (LHarness.Dispatcher.DispatchCount = 1) and
        (LHarness.Surface.ErrorCount = 0) and
        (Pos('What does C:\src\Main.pas do?', LHarness.Dispatcher.LastPrompt) > 0));
    finally
      LHarness.Done;
    end;
  finally
    _RemoveDirQuiet(LBase);
  end;
end;

// ---------------------------------------------------------------------------
// 2. Unknown frontmatter keys are still silently ignored.
// ---------------------------------------------------------------------------
procedure Case2_UnknownFrontmatterKeyStillIgnored(const ACheck: TCheckProc);
var
  LBase, LProj, LGlobal: string;
  LReg: ICommandRegistry;
  LCmd: TCanonicalCommand;
begin
  Writeln('-- Command skills 2: unknown frontmatter keys remain ignored --');
  LBase := _MakeTempDir('case2');
  try
    LProj := TPath.Combine(LBase, 'proj');
    LGlobal := TPath.Combine(LBase, 'global');
    TDirectory.CreateDirectory(LProj);
    TDirectory.CreateDirectory(LGlobal);

    _WriteCommandFile(LProj, 'extra-keys',
      '---' + #10 +
      'name: extra-keys' + #10 +
      'description: Has unknown keys alongside skill' + #10 +
      'author: Jane Doe' + #10 +
      'custom_flag: true' + #10 +
      'skill: sample-skill' + #10 +
      'priority: 42' + #10 +
      '---' + #10 +
      'Body after unknown keys.');

    _WriteCommandFile(LProj, 'extra-keys-no-skill',
      '---' + #10 +
      'name: extra-keys-no-skill' + #10 +
      'description: Unknown keys only' + #10 +
      'experimental: yes' + #10 +
      '---' + #10 +
      'Plain body.');

    LReg := _MakeRegistry(LProj, LGlobal);
    LCmd := LReg.LoadCommand('extra-keys');
    ACheck('unknown keys alongside skill: do not raise and preserve fields',
      (LCmd.Name = 'extra-keys') and
      (LCmd.Description = 'Has unknown keys alongside skill') and
      (LCmd.Skill = 'sample-skill') and
      (LCmd.Instructions = 'Body after unknown keys.'));

    LCmd := LReg.LoadCommand('extra-keys-no-skill');
    ACheck('unknown keys without skill: parse cleanly with empty Skill',
      (LCmd.Name = 'extra-keys-no-skill') and
      (LCmd.Skill = '') and
      (LCmd.Instructions = 'Plain body.'));
  finally
    _RemoveDirQuiet(LBase);
  end;
end;

// ---------------------------------------------------------------------------
// 3. A declared skill is resolved and its body reaches the assembled body.
//    Also verifies unlisted skills and the CreateDefault fallback seam.
// ---------------------------------------------------------------------------
procedure Case3_DeclaredSkillResolvedAndReachesCommandBody(const ACheck: TCheckProc);
var
  LBase, LProj, LGlobal, LSkills, LLedger, LSkillDir: string;
  LFakeProfile, LOldProfile: string;
  LHadProfile: Boolean;
  LReg, LDefaultReg: ICommandRegistry;
  LHarness: TExecutorHarness;
  LLoaded: TLoadedSkill;
  LPrompt: string;
  LPosInstr, LPosBegin, LPosBody, LPosEnd: Integer;
begin
  Writeln('-- Command skills 3: declared skill resolves into assembled body --');
  LBase := _MakeTempDir('case3');
  try
    LProj := TPath.Combine(LBase, 'proj');
    LGlobal := TPath.Combine(LBase, 'global');
    LSkills := TPath.Combine(LBase, 'skills');
    LLedger := TPath.Combine(LBase, 'addons\installed.json');
    TDirectory.CreateDirectory(LProj);
    TDirectory.CreateDirectory(LGlobal);

    LSkillDir := _WriteSkillDir(LSkills, 'delphi-janus-specialist',
      'delphi-janus-specialist', 'Janus ORM specialist reference',
      '# Janus Specialist Body' + #10 + 'Always verify column mapping attributes.');
    _WriteAddonLedger(LLedger, 'janus-orm', '1.4.0', atOfficial, LSkillDir);

    _WriteSkillDir(LSkills, 'private-skill',
      'private-skill', 'Unlisted internal skill',
      'SECRET_UNLISTED_SKILL_BODY', 'listed: false');

    _WriteCommandFile(LProj, 'janus-orm',
      '---' + #10 +
      'name: janus-orm' + #10 +
      'description: Run Janus ORM specialist' + #10 +
      'skill: delphi-janus-specialist' + #10 +
      '---' + #10 + #10 +
      'COMMAND_INSTRUCTIONS_MARKER: Check primary key mapping.');

    _WriteCommandFile(LProj, 'use-private',
      '---' + #10 +
      'name: use-private' + #10 +
      'description: Uses unlisted skill' + #10 +
      'skill: private-skill' + #10 +
      '---' + #10 +
      'Use the private skill.');

    LReg := _MakeRegistry(LProj, LGlobal, _MakeCatalogueFactory(LSkills, LLedger));
    LHarness.Init(LBase, LReg);
    try
      LHarness.Executor.Execute('janus-orm', 'TCustomer = class');
      LPrompt := LHarness.Dispatcher.LastPrompt;
      LPosInstr := Pos('COMMAND_INSTRUCTIONS_MARKER: Check primary key mapping.', LPrompt);
      LPosBegin := Pos('--- BEGIN RESOLVED SKILL: delphi-janus-specialist ---', LPrompt);
      LPosBody := Pos('Always verify column mapping attributes.', LPrompt);
      LPosEnd := Pos('--- END RESOLVED SKILL: delphi-janus-specialist ---', LPrompt);

      ACheck('skill-backed command dispatches with zero errors',
        (LHarness.Dispatcher.DispatchCount = 1) and
        (LHarness.Surface.ErrorCount = 0));
      ACheck('assembled prompt preserves instructions followed by delimited skill block',
        (LPosInstr > 0) and (LPosBegin > LPosInstr) and
        (LPosBody > LPosBegin) and (LPosEnd > LPosBody));
      ACheck('SKILL.md frontmatter is stripped from injected skill body',
        Pos('description: Janus ORM specialist reference', LPrompt) = 0);

      LHarness.Dispatcher.Reset;
      LHarness.Surface.Reset;
      LHarness.Executor.Execute('use-private', '');
      ACheck('unlisted skill declared by a command still resolves and injects',
        (LHarness.Dispatcher.DispatchCount = 1) and
        (LHarness.Surface.ErrorCount = 0) and
        (Pos('SECRET_UNLISTED_SKILL_BODY', LHarness.Dispatcher.LastPrompt) > 0));
    finally
      LHarness.Done;
    end;

    // Default factory (nil) uses TSkillCatalogue.CreateDefault (~/.aefos/skills + ledger).
    {$IFDEF MSWINDOWS}
    LFakeProfile := TPath.Combine(LBase, 'profile');
    TDirectory.CreateDirectory(LFakeProfile);
    LOldProfile := GetEnvironmentVariable('USERPROFILE');
    LHadProfile := LOldProfile <> '';
    SetEnvironmentVariable('USERPROFILE', PChar(LFakeProfile));
    try
      LSkillDir := _WriteSkillDir(TAddonPaths.SkillsRoot, 'default-seam-skill',
        'default-seam-skill', 'Loaded via CreateDefault',
        'DEFAULT_CATALOGUE_BODY');
      _WriteAddonLedger(TAddonPaths.LedgerPath, 'default-addon', '3.0.0',
        atOfficial, LSkillDir);
      LDefaultReg := _MakeRegistry(LProj, LGlobal, nil);
      LLoaded := LDefaultReg.ResolveSkill('default-seam-skill');
      ACheck('default factory delegates to TSkillCatalogue.CreateDefault with ledger',
        (LLoaded.Name = 'default-seam-skill') and
        (Pos('DEFAULT_CATALOGUE_BODY', LLoaded.Body) > 0) and
        (LLoaded.Origin.AddonSlug = 'default-addon') and
        (LLoaded.Origin.Version = '3.0.0') and
        (LLoaded.Origin.Trust = atOfficial) and
        (LLoaded.Integrity = SKILL_INTEGRITY_LEDGER_VERIFIED));
    finally
      if LHadProfile then
        SetEnvironmentVariable('USERPROFILE', PChar(LOldProfile))
      else
        SetEnvironmentVariable('USERPROFILE', nil);
    end;
    {$ENDIF}
  finally
    _RemoveDirQuiet(LBase);
  end;
end;

// ---------------------------------------------------------------------------
// 4. Injected block carries origin (slug, version, trust) and verbatim
//    UNTRUSTED_CONTENT_NOTICE.
// ---------------------------------------------------------------------------
procedure Case4_InjectedBlockCarriesOriginAndUntrustedNotice(const ACheck: TCheckProc);
var
  LBase, LProj, LGlobal, LSkillsOff, LLedgerOff, LSkillsCom, LLedgerCom: string;
  LSkillsLocal, LDirOff, LDirCom: string;
  LRegOff, LRegCom, LRegLocal: ICommandRegistry;
  LHarness: TExecutorHarness;
  LPrompt: string;
begin
  Writeln('-- Command skills 4: origin metadata + verbatim untrusted notice --');
  LBase := _MakeTempDir('case4');
  try
    LProj := TPath.Combine(LBase, 'proj');
    LGlobal := TPath.Combine(LBase, 'global');
    LSkillsOff := TPath.Combine(LBase, 'skills_off');
    LLedgerOff := TPath.Combine(LBase, 'ledger_off.json');
    LSkillsCom := TPath.Combine(LBase, 'skills_com');
    LLedgerCom := TPath.Combine(LBase, 'ledger_com.json');
    LSkillsLocal := TPath.Combine(LBase, 'skills_local');
    TDirectory.CreateDirectory(LProj);
    TDirectory.CreateDirectory(LGlobal);

    LDirOff := _WriteSkillDir(LSkillsOff, 'official-skill',
      'official-skill', 'Official addon skill', 'Official body text.');
    _WriteAddonLedger(LLedgerOff, 'acme-official', '2.5.1', atOfficial, LDirOff);

    LDirCom := _WriteSkillDir(LSkillsCom, 'community-skill',
      'community-skill', 'Community addon skill', 'Community body text.');
    _WriteAddonLedger(LLedgerCom, 'thirdparty-helper', '0.9.3', atCommunity, LDirCom);

    _WriteSkillDir(LSkillsLocal, 'local-skill',
      'local-skill', 'Unversioned local skill', 'Local body text.');

    _WriteCommandFile(LProj, 'cmd-off',
      '---' + #10 + 'name: cmd-off' + #10 + 'description: Official' + #10 +
      'skill: official-skill' + #10 + '---' + #10 + 'Run official.');
    _WriteCommandFile(LProj, 'cmd-com',
      '---' + #10 + 'name: cmd-com' + #10 + 'description: Community' + #10 +
      'skill: community-skill' + #10 + '---' + #10 + 'Run community.');
    _WriteCommandFile(LProj, 'cmd-local',
      '---' + #10 + 'name: cmd-local' + #10 + 'description: Local' + #10 +
      'skill: local-skill' + #10 + '---' + #10 + 'Run local.');

    LRegOff := _MakeRegistry(LProj, LGlobal, _MakeCatalogueFactory(LSkillsOff, LLedgerOff));
    LHarness.Init(LBase, LRegOff);
    try
      LHarness.Executor.Execute('cmd-off', '');
      LPrompt := LHarness.Dispatcher.LastPrompt;
      ACheck('official skill block carries addon slug, version, trust and origin label',
        (Pos('Addon slug: acme-official', LPrompt) > 0) and
        (Pos('Version: 2.5.1', LPrompt) > 0) and
        (Pos('Trust: official', LPrompt) > 0) and
        (Pos('Origin: addon:acme-official@2.5.1', LPrompt) > 0) and
        (Pos('Integrity: ' + SKILL_INTEGRITY_LEDGER_VERIFIED, LPrompt) > 0));
      ACheck('official skill block reuses verbatim UNTRUSTED_CONTENT_NOTICE',
        Pos(UNTRUSTED_CONTENT_NOTICE, LPrompt) > 0);
    finally
      LHarness.Done;
    end;

    LRegCom := _MakeRegistry(LProj, LGlobal, _MakeCatalogueFactory(LSkillsCom, LLedgerCom));
    LHarness.Init(LBase, LRegCom);
    try
      LHarness.Executor.Execute('cmd-com', '');
      LPrompt := LHarness.Dispatcher.LastPrompt;
      ACheck('community skill block carries slug, version, trust=community (not official)',
        (Pos('Addon slug: thirdparty-helper', LPrompt) > 0) and
        (Pos('Version: 0.9.3', LPrompt) > 0) and
        (Pos('Trust: community', LPrompt) > 0) and
        (Pos('Trust: official', LPrompt) = 0) and
        (Pos('Origin: addon:thirdparty-helper@0.9.3', LPrompt) > 0));
      ACheck('community skill block reuses verbatim UNTRUSTED_CONTENT_NOTICE',
        Pos(UNTRUSTED_CONTENT_NOTICE, LPrompt) > 0);
    finally
      LHarness.Done;
    end;

    LRegLocal := _MakeRegistry(LProj, LGlobal, _MakeCatalogueFactory(LSkillsLocal));
    LHarness.Init(LBase, LRegLocal);
    try
      LHarness.Executor.Execute('cmd-local', '');
      LPrompt := LHarness.Dispatcher.LastPrompt;
      ACheck('unversioned local skill reports explicit unversioned marker and community trust',
        (Pos('Version: (unversioned)', LPrompt) > 0) and
        (Pos('Trust: community', LPrompt) > 0) and
        (Pos(UNTRUSTED_CONTENT_NOTICE, LPrompt) > 0));
    finally
      LHarness.Done;
    end;
  finally
    _RemoveDirQuiet(LBase);
  end;
end;

// ---------------------------------------------------------------------------
// 5. Supporting files are listed with reachable absolute paths.
// ---------------------------------------------------------------------------
procedure Case5_SupportingFilesListedWithReachableAbsolutePaths(const ACheck: TCheckProc);
var
  LBase, LProj, LGlobal, LSkills, LLedger, LSkillDir: string;
  LIdxPath, LRulesPath, LPlaybookPath, LRootMdPath: string;
  LReg: ICommandRegistry;
  LHarness: TExecutorHarness;
  LPrompt: string;
begin
  Writeln('-- Command skills 5: supporting files have reachable absolute paths --');
  LBase := _MakeTempDir('case5');
  try
    LProj := TPath.Combine(LBase, 'proj');
    LGlobal := TPath.Combine(LBase, 'global');
    LSkills := TPath.Combine(LBase, 'skills');
    LLedger := TPath.Combine(LBase, 'installed.json');
    TDirectory.CreateDirectory(LProj);
    TDirectory.CreateDirectory(LGlobal);

    LSkillDir := _WriteSkillDir(LSkills, 'okf-skill',
      'okf-skill', 'Skill with supporting OKF files',
      'Read the supporting index for deep rules.');
    LIdxPath := TPath.GetFullPath(TPath.Combine(LSkillDir, 'okf\index.md'));
    LRulesPath := TPath.GetFullPath(TPath.Combine(LSkillDir, 'okf\rules.md'));
    LPlaybookPath := TPath.GetFullPath(TPath.Combine(LSkillDir, 'okf\playbooks\quickstart.md'));
    LRootMdPath := TPath.GetFullPath(TPath.Combine(LSkillDir, SKILL_FILE_NAME));
    _WriteUtf8NoBom(LIdxPath, '# OKF Index');
    _WriteUtf8NoBom(LRulesPath, '# OKF Rules');
    _WriteUtf8NoBom(LPlaybookPath, '# Quickstart');
    _WriteAddonLedger(LLedger, 'okf-addon', '1.0.0', atOfficial, LSkillDir);

    _WriteSkillDir(LSkills, 'solo-skill',
      'solo-skill', 'Skill with no supporting files',
      'Standalone body.');

    _WriteCommandFile(LProj, 'with-okf',
      '---' + #10 + 'name: with-okf' + #10 + 'description: OKF command' + #10 +
      'skill: okf-skill' + #10 + '---' + #10 + 'Follow OKF.');
    _WriteCommandFile(LProj, 'with-solo',
      '---' + #10 + 'name: with-solo' + #10 + 'description: Solo command' + #10 +
      'skill: solo-skill' + #10 + '---' + #10 + 'Follow solo.');

    LReg := _MakeRegistry(LProj, LGlobal, _MakeCatalogueFactory(LSkills, LLedger));
    LHarness.Init(LBase, LReg);
    try
      LHarness.Executor.Execute('with-okf', '');
      LPrompt := LHarness.Dispatcher.LastPrompt;
      ACheck('okf supporting file paths are absolute and exist on disk',
        TPath.IsPathRooted(LIdxPath) and TFile.Exists(LIdxPath) and
        TPath.IsPathRooted(LRulesPath) and TFile.Exists(LRulesPath) and
        TPath.IsPathRooted(LPlaybookPath) and TFile.Exists(LPlaybookPath));
      ACheck('prompt lists every supporting file with its exact absolute path',
        (Pos('- ' + LIdxPath, LPrompt) > 0) and
        (Pos('- ' + LRulesPath, LPrompt) > 0) and
        (Pos('- ' + LPlaybookPath, LPrompt) > 0));
      ACheck('root SKILL.md is named as Source file and not duplicated as a supporting bullet',
        (Pos('Source file: ' + LRootMdPath, LPrompt) > 0) and
        (Pos('- ' + LRootMdPath, LPrompt) = 0));

      LHarness.Dispatcher.Reset;
      LHarness.Surface.Reset;
      LHarness.Executor.Execute('with-solo', '');
      ACheck('skill without supporting files emits explicit none marker',
        (LHarness.Dispatcher.DispatchCount = 1) and
        (Pos('Supporting files: none', LHarness.Dispatcher.LastPrompt) > 0));
    finally
      LHarness.Done;
    end;
  finally
    _RemoveDirQuiet(LBase);
  end;
end;

// ---------------------------------------------------------------------------
// 6. A declared skill that cannot be resolved fails visibly and NEVER degrades
//    into plain chat text (guard against widening the free-form catch-all).
// ---------------------------------------------------------------------------
procedure Case6_UnresolvableDeclaredSkillFailsVisibly(const ACheck: TCheckProc);
var
  LBase, LProj, LGlobal, LSkills, LSkillsDup: string;
  LReg, LColReg, LNilReg: ICommandRegistry;
  LHarness: TExecutorHarness;
  LRaisedDirect: Boolean;
  LDirectCode, LDirectSkill: string;
begin
  Writeln('-- Command skills 6: unresolvable skill fails visibly (no chat fallback) --');
  LBase := _MakeTempDir('case6');
  try
    LProj := TPath.Combine(LBase, 'proj');
    LGlobal := TPath.Combine(LBase, 'global');
    LSkills := TPath.Combine(LBase, 'skills');
    LSkillsDup := TPath.Combine(LBase, 'skills_dup');
    TDirectory.CreateDirectory(LProj);
    TDirectory.CreateDirectory(LGlobal);
    TDirectory.CreateDirectory(LSkills);
    TDirectory.CreateDirectory(LSkillsDup);

    // Mismatched directory name vs frontmatter name.
    _WriteSkillDir(LSkills, 'wrong-folder', 'declared-mismatch',
      'Name mismatch fixture', 'Should never load.');

    // Same-name skill in two sources to force a collision.
    _WriteSkillDir(LSkills, 'dup-skill', 'dup-skill', 'Source A', 'Body A.');
    _WriteSkillDir(LSkillsDup, 'dup-skill', 'dup-skill', 'Source B', 'Body B.');

    _WriteCommandFile(LProj, 'broken-missing',
      '---' + #10 + 'name: broken-missing' + #10 +
      'description: Points to absent skill' + #10 +
      'skill: nonexistent-skill' + #10 + '---' + #10 +
      'Should never dispatch.');

    _WriteCommandFile(LProj, 'broken-traversal',
      '---' + #10 + 'name: broken-traversal' + #10 +
      'description: Unsafe skill reference' + #10 +
      'skill: ../escape' + #10 + '---' + #10 +
      'Should never dispatch.');

    _WriteCommandFile(LProj, 'broken-mismatch',
      '---' + #10 + 'name: broken-mismatch' + #10 +
      'description: Points to mismatched skill' + #10 +
      'skill: declared-mismatch' + #10 + '---' + #10 +
      'Should never dispatch.');

    _WriteCommandFile(LProj, 'broken-collision',
      '---' + #10 + 'name: broken-collision' + #10 +
      'description: Points to colliding skill' + #10 +
      'skill: dup-skill' + #10 + '---' + #10 +
      'Should never dispatch.');

    LReg := _MakeRegistry(LProj, LGlobal, _MakeCatalogueFactory(LSkills));

    LRaisedDirect := False;
    LDirectCode := '';
    LDirectSkill := '';
    try
      LReg.ResolveSkill('nonexistent-skill');
    except
      on E: ECommandSkillResolutionError do
      begin
        LRaisedDirect := True;
        LDirectCode := E.ReasonCode;
        LDirectSkill := E.SkillName;
      end;
    end;
    ACheck('ResolveSkill raises typed ECommandSkillResolutionError on missing skill',
      LRaisedDirect and (LDirectCode = SKILL_ERR_NOT_FOUND) and
      (LDirectSkill = 'nonexistent-skill'));

    LHarness.Init(LBase, LReg);
    try
      // Missing skill MUST fail visibly and MUST NOT spawn CLI or emit command name as chat text.
      LHarness.Executor.Execute('broken-missing', '');
      ACheck('missing declared skill does NOT dispatch CLI (no chat fallback)',
        (LHarness.Dispatcher.DispatchCount = 0) and
        (LHarness.Dispatcher.LastPrompt = '') and
        (LHarness.ResolverCalls = 0));
      ACheck('missing declared skill reports visible error on surface with reason',
        LHarness.Surface.Shown and
        (LHarness.Surface.ErrorCount = 1) and
        (LHarness.Surface.LastErrorClass = 'ECommandSkillResolutionError') and
        (LHarness.Surface.LastErrorCode = SKILL_ERR_NOT_FOUND) and
        (Pos('broken-missing', LHarness.Surface.LastErrorMessage) > 0) and
        (Pos('nonexistent-skill', LHarness.Surface.LastErrorMessage) > 0) and
        (Pos(SKILL_ERR_NOT_FOUND, LHarness.Surface.LastErrorMessage) > 0));

      // Path-traversal skill name MUST fail visibly.
      LHarness.Dispatcher.Reset;
      LHarness.Surface.Reset;
      LHarness.Executor.Execute('broken-traversal', '');
      ACheck('path-traversal declared skill fails visibly without dispatching',
        (LHarness.Dispatcher.DispatchCount = 0) and
        (LHarness.Surface.ErrorCount = 1) and
        (LHarness.Surface.LastErrorCode = SKILL_ERR_INVALID_REFERENCE) and
        (Pos(SKILL_ERR_INVALID_REFERENCE, LHarness.Surface.LastErrorMessage) > 0));

      // Name-vs-directory mismatch MUST fail visibly.
      LHarness.Dispatcher.Reset;
      LHarness.Surface.Reset;
      LHarness.Executor.Execute('broken-mismatch', '');
      ACheck('name-mismatched declared skill fails visibly without dispatching',
        (LHarness.Dispatcher.DispatchCount = 0) and
        (LHarness.Surface.ErrorCount = 1) and
        (LHarness.Surface.LastErrorCode = SKILL_ERR_NAME_MISMATCH) and
        (Pos(SKILL_ERR_NAME_MISMATCH, LHarness.Surface.LastErrorMessage) > 0));
    finally
      LHarness.Done;
    end;

    // Cross-source collision MUST fail visibly.
    LColReg := _MakeRegistry(LProj, LGlobal,
      function: TSkillCatalogue
      var
        LSources: TArray<ISkillSource>;
      begin
        SetLength(LSources, 2);
        LSources[0] := TLocalSkillSource.Create(
          _MakeOrigin('local', 'source-a', '', atCommunity, LSkills), LSkills, '');
        LSources[1] := TLocalSkillSource.Create(
          _MakeOrigin('workspace', 'source-b', '', atCommunity, LSkillsDup), LSkillsDup, '');
        Result := TSkillCatalogue.Create(LSources);
      end);
    LHarness.Init(LBase, LColReg);
    try
      LHarness.Executor.Execute('broken-collision', '');
      ACheck('colliding declared skill fails visibly without dispatching',
        (LHarness.Dispatcher.DispatchCount = 0) and
        (LHarness.Surface.ErrorCount = 1) and
        (LHarness.Surface.LastErrorCode = SKILL_ERR_NAME_COLLISION) and
        (Pos(SKILL_ERR_NAME_COLLISION, LHarness.Surface.LastErrorMessage) > 0));
    finally
      LHarness.Done;
    end;

    // Nil catalogue returned from factory MUST also fail visibly.
    LNilReg := _MakeRegistry(LProj, LGlobal,
      function: TSkillCatalogue
      begin
        Result := nil;
      end);
    LHarness.Init(LBase, LNilReg);
    try
      LHarness.Executor.Execute('broken-missing', '');
      ACheck('nil catalogue factory fails visibly without chat fallback',
        (LHarness.Dispatcher.DispatchCount = 0) and
        (LHarness.Surface.ErrorCount = 1) and
        (LHarness.Surface.LastErrorClass = 'ECommandSkillResolutionError'));
    finally
      LHarness.Done;
    end;
  finally
    _RemoveDirQuiet(LBase);
  end;
end;

// ---------------------------------------------------------------------------
// 7. Tampered skill file is refused by per-file SHA-256 check and surfaced as
//    the command's failure reason.
// ---------------------------------------------------------------------------
procedure Case7_TamperedSkillRefusedBySha256(const ACheck: TCheckProc);
var
  LBase, LProj, LGlobal, LSkills, LLedger, LSkillDir: string;
  LMdPath, LSupportPath, LOrigMd, LOrigSupport: string;
  LManifestSkills, LManifestDir, LManifestMd: string;
  LReg, LManifestReg: ICommandRegistry;
  LHarness: TExecutorHarness;
begin
  Writeln('-- Command skills 7: tampered skill refused by SHA-256 verification --');
  LBase := _MakeTempDir('case7');
  try
    LProj := TPath.Combine(LBase, 'proj');
    LGlobal := TPath.Combine(LBase, 'global');
    LSkills := TPath.Combine(LBase, 'skills');
    LLedger := TPath.Combine(LBase, 'installed.json');
    TDirectory.CreateDirectory(LProj);
    TDirectory.CreateDirectory(LGlobal);

    LSkillDir := _WriteSkillDir(LSkills, 'verified-skill',
      'verified-skill', 'Integrity verified skill',
      'Original safe instruction AAAA.');
    LSupportPath := TPath.Combine(LSkillDir, 'okf\index.md');
    _WriteUtf8NoBom(LSupportPath, 'Supporting index 1111.');
    _WriteAddonLedger(LLedger, 'verified-addon', '1.0.0', atOfficial, LSkillDir);

    LMdPath := TPath.Combine(LSkillDir, SKILL_FILE_NAME);
    LOrigMd := TEncoding.UTF8.GetString(TFile.ReadAllBytes(LMdPath));
    LOrigSupport := TEncoding.UTF8.GetString(TFile.ReadAllBytes(LSupportPath));

    _WriteCommandFile(LProj, 'run-verified',
      '---' + #10 + 'name: run-verified' + #10 +
      'description: Uses integrity-verified skill' + #10 +
      'skill: verified-skill' + #10 + '---' + #10 +
      'Execute safely.');

    LReg := _MakeRegistry(LProj, LGlobal, _MakeCatalogueFactory(LSkills, LLedger));
    LHarness.Init(LBase, LReg);
    try
      // Baseline: untampered skill succeeds.
      LHarness.Executor.Execute('run-verified', '');
      ACheck('untampered ledger-verified skill executes cleanly',
        (LHarness.Dispatcher.DispatchCount = 1) and
        (LHarness.Surface.ErrorCount = 0));

      // Same-length mutation of SKILL.md -> triggers SHA-256 digest mismatch.
      _WriteUtf8NoBom(LMdPath, StringReplace(LOrigMd, 'AAAA', 'ZZZZ', []));
      LHarness.Dispatcher.Reset;
      LHarness.Surface.Reset;
      LHarness.Executor.Execute('run-verified', '');
      ACheck('tampered SKILL.md is refused without dispatching CLI',
        (LHarness.Dispatcher.DispatchCount = 0) and
        (LHarness.Dispatcher.LastPrompt = ''));
      ACheck('tampered SKILL.md surfaces SHA-256 integrity mismatch reason',
        (LHarness.Surface.ErrorCount = 1) and
        (LHarness.Surface.LastErrorClass = 'ECommandSkillResolutionError') and
        (LHarness.Surface.LastErrorCode = SKILL_ERR_INTEGRITY_MISMATCH) and
        (Pos(SKILL_ERR_INTEGRITY_MISMATCH, LHarness.Surface.LastErrorMessage) > 0) and
        (Pos('SHA-256', LHarness.Surface.LastErrorMessage) > 0));

      // Restore SKILL.md, tamper supporting file with same byte length.
      _WriteUtf8NoBom(LMdPath, LOrigMd);
      _WriteUtf8NoBom(LSupportPath, StringReplace(LOrigSupport, '1111', '9999', []));
      LHarness.Dispatcher.Reset;
      LHarness.Surface.Reset;
      LHarness.Executor.Execute('run-verified', '');
      ACheck('tampered supporting file refuses command with file path in reason',
        (LHarness.Dispatcher.DispatchCount = 0) and
        (LHarness.Surface.ErrorCount = 1) and
        (LHarness.Surface.LastErrorCode = SKILL_ERR_INTEGRITY_MISMATCH) and
        (Pos('okf/index.md', LHarness.Surface.LastErrorMessage) > 0) and
        (Pos('SHA-256', LHarness.Surface.LastErrorMessage) > 0));
    finally
      LHarness.Done;
    end;

    // Local skill-manifest.json tamper (no addon ledger).
    LManifestSkills := TPath.Combine(LBase, 'manifest_skills');
    LManifestDir := _WriteSkillDir(LManifestSkills, 'verified-skill',
      'verified-skill', 'Manifest verified skill', 'Trusted line BBBB.');
    TSkillCatalogue.WriteSkillManifest(LManifestDir);
    LManifestMd := TPath.Combine(LManifestDir, SKILL_FILE_NAME);
    _WriteUtf8NoBom(LManifestMd,
      StringReplace(TEncoding.UTF8.GetString(TFile.ReadAllBytes(LManifestMd)),
        'BBBB', 'XXXX', []));
    LManifestReg := _MakeRegistry(LProj, LGlobal,
      _MakeCatalogueFactory(LManifestSkills));
    LHarness.Init(LBase, LManifestReg);
    try
      LHarness.Executor.Execute('run-verified', '');
      ACheck('manifest-verified tampered skill also fails visibly with integrity reason',
        (LHarness.Dispatcher.DispatchCount = 0) and
        (LHarness.Surface.ErrorCount = 1) and
        (LHarness.Surface.LastErrorCode = SKILL_ERR_INTEGRITY_MISMATCH) and
        (Pos('SHA-256', LHarness.Surface.LastErrorMessage) > 0));
    finally
      LHarness.Done;
    end;
  finally
    _RemoveDirQuiet(LBase);
  end;
end;

// ---------------------------------------------------------------------------
// 8. skill: survives a SaveCommand / LoadCommand round-trip of COMMAND.md.
// ---------------------------------------------------------------------------
procedure Case8_SkillRoundTrip(const ACheck: TCheckProc);
var
  LBase, LProj, LGlobal, LCmdPath, LRaw: string;
  LReg: ICommandRegistry;
  LToSave, LLoaded: TCanonicalCommand;
  LMeta: TCommandMetadata;
begin
  Writeln('-- Command skills 8: skill: survives write/read round-trip --');
  LBase := _MakeTempDir('case8');
  try
    LProj := TPath.Combine(LBase, 'proj');
    LGlobal := TPath.Combine(LBase, 'global');
    TDirectory.CreateDirectory(LProj);
    TDirectory.CreateDirectory(LGlobal);

    LReg := _MakeRegistry(LProj, LGlobal);

    // Save a brand-new command with skill:.
    LToSave := Default(TCanonicalCommand);
    LToSave.Name := 'rt-cmd';
    LToSave.Description := 'Round-trip skill command';
    LToSave.Skill := 'delphi-janus-specialist';
    LToSave.Instructions := 'First line.' + #10 + 'Second line.';
    LReg.SaveCommand(LToSave);

    LCmdPath := TPath.Combine(LProj, '.aefos\commands\rt-cmd\COMMAND.md');
    LRaw := TEncoding.UTF8.GetString(TFile.ReadAllBytes(LCmdPath));
    ACheck('SaveCommand emits skill: line in COMMAND.md frontmatter',
      Pos('skill: delphi-janus-specialist', LRaw) > 0);

    LLoaded := LReg.LoadCommand('rt-cmd');
    ACheck('LoadCommand reads back identical skill, metadata and instructions',
      (LLoaded.Name = 'rt-cmd') and
      (LLoaded.Description = 'Round-trip skill command') and
      (LLoaded.Skill = 'delphi-janus-specialist') and
      (LLoaded.Instructions = 'First line.' + #10 + 'Second line.'));

    // Seed existing tags + version, then update skill: explicitly.
    _WriteCommandFile(LProj, 'rt-carry',
      '---' + #10 +
      'name: rt-carry' + #10 +
      'description: Original description' + #10 +
      'tags: orm, db' + #10 +
      'version: 1.2.0' + #10 +
      'skill: skill-v1' + #10 +
      '---' + #10 +
      'Old body.');

    LToSave := Default(TCanonicalCommand);
    LToSave.Name := 'rt-carry';
    LToSave.Description := 'Updated description';
    LToSave.Skill := 'skill-v2';
    LToSave.Instructions := 'New body.';
    LReg.SaveCommand(LToSave);

    LLoaded := LReg.LoadCommand('rt-carry');
    LMeta := LReg.Get('rt-carry');
    ACheck('SaveCommand with new Skill updates skill: while keeping tags and version',
      (LLoaded.Skill = 'skill-v2') and
      (LLoaded.Description = 'Updated description') and
      (LLoaded.Instructions = 'New body.') and
      (LMeta.Version = '1.2.0') and
      (Length(LMeta.Tags) = 2));

    // Re-saving with empty Skill (legacy editor caller) carries existing skill: forward.
    LToSave := Default(TCanonicalCommand);
    LToSave.Name := 'rt-carry';
    LToSave.Description := 'Edited in legacy modal';
    LToSave.Skill := '';
    LToSave.Instructions := 'Edited body.';
    LReg.SaveCommand(LToSave);

    LLoaded := LReg.LoadCommand('rt-carry');
    LMeta := LReg.Get('rt-carry');
    ACheck('SaveCommand with empty Skill preserves existing skill:, tags and version',
      (LLoaded.Skill = 'skill-v2') and
      (LLoaded.Description = 'Edited in legacy modal') and
      (LLoaded.Instructions = 'Edited body.') and
      (LMeta.Version = '1.2.0') and
      (Length(LMeta.Tags) = 2));

    // Brand-new command with no skill omits the skill: header cleanly.
    LToSave := Default(TCanonicalCommand);
    LToSave.Name := 'rt-plain';
    LToSave.Description := 'No skill command';
    LToSave.Skill := '';
    LToSave.Instructions := 'Just instructions.';
    LReg.SaveCommand(LToSave);

    LCmdPath := TPath.Combine(LProj, '.aefos\commands\rt-plain\COMMAND.md');
    LRaw := TEncoding.UTF8.GetString(TFile.ReadAllBytes(LCmdPath));
    ACheck('SaveCommand without skill omits skill: line completely',
      (Pos('skill:', LRaw) = 0) and
      (LReg.LoadCommand('rt-plain').Skill = ''));
  finally
    _RemoveDirQuiet(LBase);
  end;
end;

procedure RunCommandSkillTests(const ACheck: TCheckProc);
begin
  Case1_ParseSkillAndAdditiveProof(ACheck);
  Case2_UnknownFrontmatterKeyStillIgnored(ACheck);
  Case3_DeclaredSkillResolvedAndReachesCommandBody(ACheck);
  Case4_InjectedBlockCarriesOriginAndUntrustedNotice(ACheck);
  Case5_SupportingFilesListedWithReachableAbsolutePaths(ACheck);
  Case6_UnresolvableDeclaredSkillFailsVisibly(ACheck);
  Case7_TamperedSkillRefusedBySha256(ACheck);
  Case8_SkillRoundTrip(ACheck);
end;

end.
