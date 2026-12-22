unit Aefos.MCP.OTA.BuildService;

{
  Build / compile operations, extracted from the TMCPWorkspaceFacade god-object as
  a focused service of the SOLID split (audit S6 / facade split).

  Owns StartBuild, QueryBuildResult, CancelBuild, GetCompilerMessages and
  CleanProject, plus the build-only _ReadStructureViewErrors fallback. Crucially it
  also OWNS the build STATE (FBuildState / FBuildErrorLog / FJob) the facade used
  to hold: StartBuild launches an asynchronous msbuild job off the main thread and
  returns immediately; QueryBuildResult / GetCompilerMessages read the thread-safe
  job state back without blocking the IDE. No other domain touches that state, so
  the service is self-contained — no IFacadeContext needed.

  Shared work comes from already-separate units: TryProject / TryModuleServices /
  TryBuffer / IsModuleModified (FacadeShared), NormalizeBuildMode (BuildRunPolicy),
  and TMCPBuildJob (Aefos.MCP.OTA.BuildJob).
}

interface

uses
  Aefos.MCP.Types;

type
  IMCPBuildService = interface
    ['{8C2A1E94-6D75-4B30-9F38-2A6C1E5B8D74}']
    function StartBuild(const AMode: string; out AError: string): Boolean;
    function QueryBuildResult: TMCPBuildState;
    function CancelBuild: Boolean;
    function GetCompilerMessages: TArray<TMCPCompilerMessage>;
    function CleanProject: Boolean;
  end;

// Factory — the facade calls this once in its constructor.
function NewMCPBuildService: IMCPBuildService;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.IOUtils,
  System.Win.Registry,
  System.Generics.Collections,
  System.RegularExpressions,
  Winapi.Windows,
  ToolsAPI,
  StructureViewAPI,
  Aefos.MCP.SourceLanguage,
  Aefos.MCP.BuildDiagnostics,
  Aefos.MCP.OTA.FacadeShared,
  Aefos.MCP.OTA.BuildRunPolicy,
  Aefos.MCP.OTA.BuildJob,
  Aefos.MCP.OTA.CppBuildEnvironment;

type
  TMCPBuildService = class(TInterfacedObject, IMCPBuildService)
  private
    FLock: TCriticalSection;
    FJob: TMCPBuildJob;
    // Outcome of the last StartBuild (ESP-091, S2), updated from FJob under FLock.
    FBuildState: TMCPBuildState;
    // Deterministic path of the last build's diagnostics log written by StartBuild
    // (msbuild file logger). GetCompilerMessages re-reads + parses it on demand.
    FBuildErrorLog: string;
    FLastError: string;
    procedure _SyncFromJobLocked;
  public
    constructor Create;
    destructor Destroy; override;
    function StartBuild(const AMode: string; out AError: string): Boolean;
    function QueryBuildResult: TMCPBuildState;
    function CancelBuild: Boolean;
    function GetCompilerMessages: TArray<TMCPCompilerMessage>;
    function CleanProject: Boolean;
  end;

// OTA-native, BUILD-FREE error read: the IDE Structure view ('Structure' pane)
// carries an 'Errors' root node populated by Error Insight for the ACTIVE unit
// (ToolsAPI 37.0 — BorlandIDEServices supports IOTAStructureView; the node types
// live in StructureViewAPI, ErrorsNodeType). We walk the live structure context,
// find the 'Errors' root and read each child caption (e.g.
// "E2003 Undeclared identifier: 'cur' at line 70 (70:5)"), parsing the (line:col)
// tail. This is the instant, no-build complement to the msbuild-log read: it sees
// only the active file and Error-Insight-flavoured diagnostics (it will miss
// link/cross-unit errors like F2063 that a full build reports), so it is used as a
// FALLBACK when no build log exists. All on the main thread (BR7).
function _ReadStructureViewErrors: TArray<TMCPCompilerMessage>;
var
  LResult: TArray<TMCPCompilerMessage>;
begin
  LResult := [];
  try
    TThread.Synchronize(nil, procedure
    var
      LView: IOTAStructureView;
      LCtx: IOTAStructureContext;
      LRoot, LChild: IOTAStructureNode;
      LBuffer: IOTAEditBuffer;
      LPath, LCaption: string;
      LFor, LChildFor: Integer;
      LMsg: TMCPCompilerMessage;
      LMatch: TMatch;
      LList: TList<TMCPCompilerMessage>;
    begin
      if not Supports(BorlandIDEServices, IOTAStructureView, LView) then Exit;
      LCtx := LView.GetStructureContext;
      if not Assigned(LCtx) then Exit;
      LPath := '';
      if TFacadeShared.TryBuffer(LBuffer) then LPath := LBuffer.FileName;
      LList := TList<TMCPCompilerMessage>.Create;
      try
        for LFor := 0 to LCtx.RootNodeCount - 1 do
        begin
          LRoot := LCtx.GetRootStructureNode(LFor);
          if not Assigned(LRoot) then Continue;
          if not SameText(LRoot.Caption, 'Errors') then Continue;
          for LChildFor := 0 to LRoot.ChildCount - 1 do
          begin
            LChild := LRoot.Child[LChildFor];
            if not Assigned(LChild) then Continue;
            LCaption := LChild.Caption;
            if Trim(LCaption) = '' then Continue;
            LMsg := Default(TMCPCompilerMessage);
            LMsg.Path     := LPath;
            LMsg.Severity := csError;
            LMsg.Text     := LCaption;
            LMatch := TRegEx.Match(LCaption, '\((\d+):(\d+)\)');
            if LMatch.Success then
            begin
              LMsg.Line   := StrToIntDef(LMatch.Groups[1].Value, 0);
              LMsg.Column := StrToIntDef(LMatch.Groups[2].Value, 0);
            end;
            LList.Add(LMsg);
          end;
        end;
        LResult := LList.ToArray;
      finally
        LList.Free;
      end;
    end);
  except
    LResult := [];
  end;
  Result := LResult;
end;

constructor TMCPBuildService.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  // No build started yet — QueryBuildResult reports cancelled until StartBuild
  // launches a real compiler job (ESP-091, S2).
  FBuildState := bsCancelled;
end;

destructor TMCPBuildService.Destroy;
var
  LJob: TMCPBuildJob;
begin
  FLock.Enter;
  try
    LJob := FJob;
    FJob := nil;
  finally
    FLock.Leave;
  end;
  // Cancel and join the background build thread before the BPL unmaps.
  LJob.Free;
  FLock.Free;
  inherited;
end;

procedure TMCPBuildService._SyncFromJobLocked;
var
  LRunning: Boolean;
  LState: TMCPBuildState;
  LError, LLog: string;
begin
  if not Assigned(FJob) then
    Exit;
  FJob.Snapshot(LRunning, LState, LError, LLog);
  FBuildState := LState;
  FBuildErrorLog := LLog;
  FLastError := LError;
end;

function _ReadCppIdePathsFromRegistry(const ABaseRegKey,
  APlatform: string): TCppIdePaths;
var
  LReg: TRegistry;
  LKey: string;
begin
  Result := Default(TCppIdePaths);
  if (Trim(ABaseRegKey) = '') or (Trim(APlatform) = '') then
    Exit;
  LKey := ExcludeTrailingPathDelimiter(ABaseRegKey);
  if (LKey <> '') and (LKey[1] = '\') then
    Delete(LKey, 1, 1);
  LKey := LKey + '\C++\Paths\' + Trim(APlatform);
  LReg := TRegistry.Create(KEY_READ);
  try
    LReg.RootKey := HKEY_CURRENT_USER;
    if not LReg.OpenKeyReadOnly(LKey) then
      Exit;
    if LReg.ValueExists('IncludePath') then
      Result.IncludePath := LReg.ReadString('IncludePath');
    if LReg.ValueExists('LibraryPath') then
      Result.LibraryPath := LReg.ReadString('LibraryPath');
    if LReg.ValueExists('IncludePath_Clang32') then
      Result.Clang32IncludePath := LReg.ReadString('IncludePath_Clang32');
    if LReg.ValueExists('LibraryPath_Clang32') then
      Result.Clang32LibraryPath := LReg.ReadString('LibraryPath_Clang32');
  finally
    LReg.Free;
  end;
end;

function TMCPBuildService.StartBuild(const AMode: string;
  out AError: string): Boolean;
const
  CBuildTimeoutMs = 300000; // 5 min hard cap (child tree is killed past this)
var
  LFullBuild, LIsCpp: Boolean;
  LReason, LDProj, LConfig, LPlatform, LRoot, LLog, LComSpec, LArgs,
    LTarget, LDir, LBaseRegKey, LFramework, LCommonDir: string;
  LCppPaths: TCppIdePaths;
  LExtraEnv: TArray<TPair<string, string>>;
  LJobParams: TMCPBuildJobParams;
  LOldJob: TMCPBuildJob;
begin
  LOldJob := nil;
  FLock.Enter;
  try
    _SyncFromJobLocked;
    if Assigned(FJob) and FJob.IsRunning then
    begin
      AError := 'build-in-progress';
      Exit(False);
    end;
    LOldJob := FJob;
    FJob := nil;
    FBuildErrorLog := '';
    FLastError := '';
  finally
    FLock.Leave;
  end;
  LOldJob.Free;

  if not TBuildRunPolicy.NormalizeBuildMode(AMode, LFullBuild, LReason) then
  begin
    FLock.Enter;
    try
      FBuildState := bsFailed;
    finally
      FLock.Leave;
    end;
    AError := LReason;
    Exit(False);
  end;
  // We intentionally spawn msbuild off the main thread instead of calling
  // IOTAProjectBuilder.BuildProject: OTA's BuildProject runs synchronously on the
  // IDE main thread (freezing the IDE and chat for the entire compile) and
  // gives no way to read back compiler diagnostics from IOTAMessageServices.
  // Flush unsaved editor buffers, then resolve the .dproj path, active
  // config/platform and the IDE root — all on the main thread (OTA, BR7).
  // msbuild compiles DISK state, so without the save it would build the stale
  // on-disk source and miss the agent's just-made edits. Sentinel-degrade on
  // any failure (BR3).
  LDProj := ''; LConfig := ''; LPlatform := ''; LRoot := '';
  LIsCpp := False; LBaseRegKey := ''; LFramework := '';
  try
    TThread.Synchronize(nil, procedure
    var
      LProject: IOTAProject;
      LServices: IOTAServices;
      LMS: IOTAModuleServices;
      LIdx: Integer;
      LModule: IOTAModule;
    begin
      if TFacadeShared.TryModuleServices(LMS) then
        for LIdx := 0 to LMS.ModuleCount - 1 do
        begin
          LModule := LMS.Modules[LIdx];
          if TFacadeShared.IsModuleModified(LModule) then
            LModule.Save(False, True);
        end;
      if TFacadeShared.TryProject(LProject) then
      begin
        LDProj     := LProject.FileName;
        LConfig    := LProject.CurrentConfiguration;
        LPlatform  := LProject.CurrentPlatform;
        LIsCpp     := TFacadeShared.ProjectLanguage(LProject) = slCpp;
        LFramework := TFacadeShared.ProjectFramework(LProject);
      end;
      if Supports(BorlandIDEServices, IOTAServices, LServices) then
      begin
        LRoot       := LServices.GetRootDirectory;
        LBaseRegKey := LServices.GetBaseRegistryKey;
      end;
    end);
  except
    LDProj := '';
  end;
  if (LDProj = '') or not TFile.Exists(LDProj) then
  begin
    FLock.Enter;
    try
      FBuildState := bsFailed;
    finally
      FLock.Leave;
    end;
    AError := 'no-active-project';
    Exit(False);
  end;
  if LRoot = '' then
  begin
    FLock.Enter;
    try
      FBuildState := bsFailed;
    finally
      FLock.Leave;
    end;
    AError := 'no-ide-root';
    Exit(False);
  end;
  if LConfig = '' then LConfig := 'Debug';
  if LPlatform = '' then LPlatform := 'Win32';
  if LFullBuild then LTarget := 'Build' else LTarget := 'Make';
  LDir := TPath.GetDirectoryName(LDProj);
  LLog := TPath.Combine(LDir, '__aefos-build-errors.log');
  try TFile.Delete(LLog); except end;

  LComSpec := GetEnvironmentVariable('ComSpec');
  if LComSpec = '' then LComSpec := 'cmd.exe';
  // cmd /s /c "<rsvars> && msbuild ...": with /s, cmd strips only the outermost
  // pair of quotes and runs the rest verbatim, so the inner "quoted paths" survive.
  LArgs := Format('/s /c ""%s\bin\rsvars.bat" && msbuild "%s" /t:%s ' +
    '/p:Config=%s /p:Platform=%s /nologo /noconlog ' +
    '/flp:LogFile="%s";Verbosity=normal"',
    [LRoot, LDProj, LTarget, LConfig, LPlatform, LLog]);

  LExtraEnv := nil;
  if LIsCpp then
  begin
    LCppPaths := _ReadCppIdePathsFromRegistry(LBaseRegKey, LPlatform);
    LCommonDir := GetEnvironmentVariable('BDSCOMMONDIR');
    LExtraEnv := BuildCppEnvironment(LPlatform, LConfig, LRoot, LCommonDir,
      LFramework, LCppPaths);
  end;

  LJobParams := Default(TMCPBuildJobParams);
  LJobParams.ComSpec   := LComSpec;
  LJobParams.Args      := LArgs;
  LJobParams.WorkDir   := LDir;
  LJobParams.ExtraEnv  := LExtraEnv;
  LJobParams.LogPath   := LLog;
  LJobParams.TimeoutMs := CBuildTimeoutMs;

  FLock.Enter;
  try
    FBuildState    := bsRunning;
    FBuildErrorLog := LLog;
    FLastError     := '';
    FJob           := TMCPBuildJob.Create(LJobParams);
  finally
    FLock.Leave;
  end;
  AError := '';
  Result := True;
end;

function TMCPBuildService.QueryBuildResult: TMCPBuildState;
begin
  FLock.Enter;
  try
    _SyncFromJobLocked;
    Result := FBuildState;
  finally
    FLock.Leave;
  end;
end;

function TMCPBuildService.CancelBuild: Boolean;
begin
  FLock.Enter;
  try
    if Assigned(FJob) and FJob.IsRunning then
    begin
      FJob.Cancel;
      Result := True;
    end
    else
      Result := False;
  finally
    FLock.Leave;
  end;
end;

// Parse the diagnostics log written by the last StartBuild (msbuild file logger).
// OTA still has no way to read back the Messages/Build pane — every
// IOTAMessageServices method is add-only and the compile notifiers report only
// pass/fail (verified against ToolsAPI 37.0) — so the build, not a read, is what
// captures the text. This read just parses the cached file and NEVER triggers a
// build (BR8). '' / missing log (no build yet) -> honest []. Relative paths
// resolve against the .dproj/.cbproj directory; pure parsing lives in
// Aefos.MCP.BuildDiagnostics.
function TMCPBuildService.GetCompilerMessages: TArray<TMCPCompilerMessage>;
var
  LLog, LText, LDir, LError: string;
  LState: TMCPBuildState;
  LMsg: TMCPCompilerMessage;
begin
  Result := [];
  FLock.Enter;
  try
    _SyncFromJobLocked;
    LLog   := FBuildErrorLog;
    LState := FBuildState;
    LError := FLastError;
  finally
    FLock.Leave;
  end;

  if (LState = bsFailed) and
     ((LError = 'build-spawn-error') or (LError = 'build-timeout')) then
  begin
    LMsg := Default(TMCPCompilerMessage);
    LMsg.Severity := csError;
    LMsg.Text := LError;
    Result := [LMsg];
    Exit;
  end;

  // No build log yet (never built this session, or it was cleared) -> fall back to
  // the live, build-free Structure-view Error Insight read for the active unit.
  // After a build the log is authoritative (full project, incl. link/cross-unit
  // errors the structure pane does not show), so it takes precedence.
  if (LLog = '') or not TFile.Exists(LLog) then
    Exit(_ReadStructureViewErrors);
  try
    LText := TFile.ReadAllText(LLog);
  except
    Exit;
  end;
  LDir := TPath.GetDirectoryName(LLog);
  Result := ParseBuildDiagnostics(LText, LDir, LState = bsFailed);
end;

// Clean the scratch project's build output via IOTAProjectBuilder (ESP-091, S2 /
// ADR-091-07 / R7). cmOTAClean removes the output files the build generated;
// the effect is read-verified by GetProjectOutputDir / GetDCUOutputDir plus a
// filesystem check that the .exe / .dcu artifacts are gone. Scratch-scoped: the
// active project is the campaign's scratch project; RADShell is never cleaned.
function TMCPBuildService.CleanProject: Boolean;
var
  LOk: Boolean;
begin
  if QueryBuildResult = bsRunning then
    Exit(False);
  LOk := False;
  // The clean compile mode is not offered by every ToolsAPI - 10 Seattle's has
  // no such member. Declared() asks the ToolsAPI in hand.
  //
  // Where it is missing the answer is a plain False: the tool reports that it
  // could not clean, which is TRUE, rather than pretending success or silently
  // doing a normal build in its place. An agent told "cleaned" when nothing was
  // cleaned would go on to trust stale output.
  {$IF Declared(cmOTAClean)}
  try
    TThread.Synchronize(nil, procedure
    var
      LProject: IOTAProject;
      LBuilder: IOTAProjectBuilder;
    begin
      if not TFacadeShared.TryProject(LProject) then Exit;
      LBuilder := LProject.ProjectBuilder;
      if not Assigned(LBuilder) then Exit;
      LOk := LBuilder.BuildProject(cmOTAClean, False, True);
    end);
  except
    LOk := False;
  end;
  {$IFEND}
  Result := LOk;
end;

function NewMCPBuildService: IMCPBuildService;
begin
  Result := TMCPBuildService.Create;
end;

end.
