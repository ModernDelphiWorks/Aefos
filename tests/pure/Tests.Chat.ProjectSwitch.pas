unit Tests.Chat.ProjectSwitch;

{
  Headless pure-logic tests for:
    1. PlanReResolve (full 16-state truth table)
    2. SessionWorkDir (pinned vs live working directory)
    3. QueuedConsentInherits (permission queue inheritance rule)
    4. MCPConsentKind (routine allowlist, SetEditorFullContent, and separate tools)
    5. Non-ASCII string literal guard for BOM-less .pas files in source/chat & source/mcp
}

interface

type
  TCheckProc = procedure(const AName: string; const ACond: Boolean);

procedure RunChatProjectSwitchTests(const ACheck: TCheckProc);

implementation

uses
  System.SysUtils,
  System.IOUtils,
  System.Classes,
  Aefos.Chat.Core.ReResolvePlan,
  Aefos.OTA.Chat.Core.CommandExecutor,
  Aefos.MCP.Types,
  Aefos.MCP.Consent,
  Aefos.MCP.ConsentView;

function _FindRepoRoot: string;
var
  LDir, LParent: string;
  LCandidates: array[0..1] of string;
  LI: Integer;
begin
  Result := '';
  LCandidates[0] := ExtractFilePath(ParamStr(0));
  LCandidates[1] := GetCurrentDir;
  for LI := 0 to High(LCandidates) do
  begin
    LDir := ExcludeTrailingPathDelimiter(LCandidates[LI]);
    while LDir <> '' do
    begin
      if TDirectory.Exists(TPath.Combine(LDir, 'source\chat')) and
         TDirectory.Exists(TPath.Combine(LDir, 'source\mcp')) then
        Exit(LDir);
      LParent := ExtractFileDir(LDir);
      if LParent = LDir then
        Break;
      LDir := LParent;
    end;
  end;
end;

function _FindFirstNonAsciiInStringLiteral(const ABytes: TBytes;
  out ALine: Integer): Boolean;
type
  TScanState = (ssCode, ssLineComment, ssBraceComment, ssParenComment, ssString);
var
  LIdx, LLen: Integer;
  LState: TScanState;
  LB: Byte;
begin
  Result := False;
  ALine := 1;
  LLen := Length(ABytes);
  LState := ssCode;
  LIdx := 0;
  while LIdx < LLen do
  begin
    LB := ABytes[LIdx];
    case LState of
      ssLineComment:
        begin
          if LB = 10 then
          begin
            Inc(ALine);
            LState := ssCode;
          end;
        end;
      ssBraceComment:
        begin
          if LB = 10 then
            Inc(ALine)
          else if LB = Ord('}') then
            LState := ssCode;
        end;
      ssParenComment:
        begin
          if LB = 10 then
            Inc(ALine)
          else if (LB = Ord('*')) and (LIdx + 1 < LLen) and
                  (ABytes[LIdx + 1] = Ord(')')) then
          begin
            Inc(LIdx);
            LState := ssCode;
          end;
        end;
      ssString:
        begin
          if (LB = 10) or (LB = 13) then
          begin
            if LB = 10 then
              Inc(ALine);
            LState := ssCode;
          end
          else if LB = Ord('''') then
          begin
            if (LIdx + 1 < LLen) and (ABytes[LIdx + 1] = Ord('''')) then
              Inc(LIdx)
            else
              LState := ssCode;
          end
          else if LB > 127 then
            Exit(True);
        end;
      ssCode:
        begin
          if LB = 10 then
            Inc(ALine)
          else if (LB = Ord('/')) and (LIdx + 1 < LLen) and
                  (ABytes[LIdx + 1] = Ord('/')) then
          begin
            Inc(LIdx);
            LState := ssLineComment;
          end
          else if LB = Ord('{') then
            LState := ssBraceComment
          else if (LB = Ord('(')) and (LIdx + 1 < LLen) and
                  (ABytes[LIdx + 1] = Ord('*')) then
          begin
            Inc(LIdx);
            LState := ssParenComment;
          end
          else if LB = Ord('''') then
            LState := ssString;
        end;
    end;
    Inc(LIdx);
  end;
end;

procedure _TestPlanReResolve(const ACheck: TCheckProc);
var
  LHasGraph, LKindChanged, LRootChanged, LTurnRunning: Boolean;
  LExpected, LActual: TReResolveAction;
  LLabel: string;
begin
  for LHasGraph := False to True do
    for LKindChanged := False to True do
      for LRootChanged := False to True do
        for LTurnRunning := False to True do
        begin
          if not LHasGraph then
            LExpected := rraRebuild
          else if LKindChanged and LTurnRunning then
            LExpected := rraDefer
          else if LKindChanged then
            LExpected := rraRebuild
          else if LRootChanged then
            LExpected := rraRootOnly
          else
            LExpected := rraNone;

          LActual := PlanReResolve(LHasGraph, LKindChanged, LRootChanged,
            LTurnRunning);
          LLabel := Format('PlanReResolve(graph=%s,kind=%s,root=%s,turn=%s)',
            [BoolToStr(LHasGraph, True), BoolToStr(LKindChanged, True),
             BoolToStr(LRootChanged, True), BoolToStr(LTurnRunning, True)]);
          ACheck(LLabel, LActual = LExpected);
        end;
end;

procedure _TestSessionWorkDir(const ACheck: TCheckProc);
begin
  ACheck('SessionWorkDir empty pinned -> live',
    SessionWorkDir('', 'C:\ProjB', False) = 'C:\ProjB');
  ACheck('SessionWorkDir pinned exists -> pinned',
    SessionWorkDir('C:\ProjA', 'C:\ProjB', True) = 'C:\ProjA');
  ACheck('SessionWorkDir pinned missing -> live',
    SessionWorkDir('C:\ProjA', 'C:\ProjB', False) = 'C:\ProjB');
  ACheck('SessionWorkDir both empty -> empty',
    SessionWorkDir('', '', False) = '');
  ACheck('SessionWorkDir pinned exists, live empty -> pinned',
    SessionWorkDir('C:\ProjA', '', True) = 'C:\ProjA');
end;

procedure _TestQueuedConsentInherits(const ACheck: TCheckProc);
begin
  ACheck('QueuedConsentInherits routine->routine cdAllowSession',
    QueuedConsentInherits('EditUnit', 'RunBuild', cdAllowSession));
  ACheck('QueuedConsentInherits routine->routine cdAllowSessionRemembered',
    QueuedConsentInherits('AddComponent', 'SaveAllFiles', cdAllowSessionRemembered));
  ACheck('QueuedConsentInherits routine->routine cdAllowOnce = False',
    not QueuedConsentInherits('EditUnit', 'RunBuild', cdAllowOnce));
  ACheck('QueuedConsentInherits routine->routine cdDenied = False',
    not QueuedConsentInherits('EditUnit', 'RunBuild', cdDenied));
  ACheck('QueuedConsentInherits routine->SetEditorFullContent = False',
    not QueuedConsentInherits('EditUnit', 'SetEditorFullContent', cdAllowSession));
  ACheck('QueuedConsentInherits routine->DeleteUnit = False',
    not QueuedConsentInherits('EditUnit', 'DeleteUnit', cdAllowSession));
  ACheck('QueuedConsentInherits DeleteUnit->DeleteUnit = False',
    not QueuedConsentInherits('DeleteUnit', 'DeleteUnit', cdAllowSession));
  ACheck('QueuedConsentInherits DeleteUnit->OverwriteFile = False',
    not QueuedConsentInherits('DeleteUnit', 'OverwriteFile', cdAllowSession));
  ACheck('QueuedConsentInherits ExecuteIDEAction->ExecuteIDEAction = False',
    not QueuedConsentInherits('ExecuteIDEAction', 'ExecuteIDEAction', cdAllowSession));
  ACheck('QueuedConsentInherits SetEditorFullContent->SetEditorFullContent = False',
    not QueuedConsentInherits('SetEditorFullContent', 'SetEditorFullContent', cdAllowSession));
end;

procedure _TestConsentKinds(const ACheck: TCheckProc);
const
  CRoutine: array[0..33] of string = (
    'OpenFormDesigner',
    'AddComponent',
    'SetComponentProperty',
    'SetFormProperty',
    'AddEventHandler',
    'RemoveComponent',
    'InsertMethod',
    'EditUnit',
    'ApplyTextEdits',
    'ReplaceInEditor',
    'InsertCodeAtCursor',
    'AddToUses',
    'RemoveFromUses',
    'ReplaceEditorSelection',
    'UndoEditor',
    'OpenUnitInEditor',
    'OpenDFMTextEditor',
    'CreateNewUnit',
    'AddUnitToProject',
    'CreateProjectVCL',
    'CreateProjectFMX',
    'CreateProjectConsole',
    'CreateProjectLibrary',
    'CreateProjectPackage',
    'CreateProjectDUnitX',
    'SaveActiveFile',
    'SaveAllFiles',
    'CloseFile',
    'RunBuild',
    'RunProject',
    'StopProject',
    'SetActiveProjectPlatform',
    'SetActiveConfiguration',
    'RefreshProjectManager'
  );
  CSeparate: array[0..21] of string = (
    'DeleteUnit',
    'OverwriteFile',
    'RenameUnit',
    'RenameComponent',
    'MoveUnitToFolder',
    'RemoveUnitFromProject',
    'RemoveProjectFromGroup',
    'CleanProject',
    'ReplaceInProject',
    'CloseAllProjects',
    'SetDPRContent',
    'SetDFMContent',
    'InstallPackage',
    'UninstallPackage',
    'AddToLibraryPath',
    'SetLibraryPath',
    'AddToSearchPath',
    'SetSearchPath',
    'ExecuteIDEAction',
    'RunExternalTool',
    'PyTool_Sample',
    'UnknownTool'
  );
var
  LI: Integer;
begin
  for LI := Low(CRoutine) to High(CRoutine) do
    ACheck('MCPConsentKind routine: ' + CRoutine[LI],
      MCPConsentKind(CRoutine[LI]) = CONSENT_KIND_ROUTINE);

  ACheck('MCPConsentKind SetEditorFullContent = code-edit',
    MCPConsentKind('SetEditorFullContent') = CONSENT_KIND_CODE_EDIT);

  for LI := Low(CSeparate) to High(CSeparate) do
    ACheck('MCPConsentKind separate: ' + CSeparate[LI],
      MCPConsentKind(CSeparate[LI]) = CSeparate[LI]);

  ACheck('ForTool routine button caption',
    TAefosConsentModel.ForTool('EditUnit', 'Edit').AllowSession =
    'Allow routine actions for this session');
end;

procedure _TestNoNonAsciiInBomlessPasStrings(const ACheck: TCheckProc);
var
  LRoot, LSub, LFile: string;
  LFiles: TArray<string>;
  LBytes: TBytes;
  LLine: Integer;
  LViolations: TStringList;
  LDirs: array[0..1] of string;
  LIdx: Integer;
begin
  LRoot := _FindRepoRoot;
  ACheck('Repo root found for non-ASCII scan', LRoot <> '');
  if LRoot = '' then
    Exit;

  LViolations := TStringList.Create;
  try
    LDirs[0] := TPath.Combine(LRoot, 'source\chat');
    LDirs[1] := TPath.Combine(LRoot, 'source\mcp');
    for LIdx := 0 to High(LDirs) do
    begin
      LSub := LDirs[LIdx];
      if not TDirectory.Exists(LSub) then
        Continue;
      LFiles := TDirectory.GetFiles(LSub, '*.pas', TSearchOption.soAllDirectories);
      for LFile in LFiles do
      begin
        LBytes := TFile.ReadAllBytes(LFile);
        if (Length(LBytes) >= 3) and (LBytes[0] = $EF) and
           (LBytes[1] = $BB) and (LBytes[2] = $BF) then
          Continue;
        if _FindFirstNonAsciiInStringLiteral(LBytes, LLine) then
          LViolations.Add(Format('%s:%d', [LFile, LLine]));
      end;
    end;
    if LViolations.Count > 0 then
      Writeln('    Non-ASCII string literals in BOM-less .pas: ',
        LViolations.CommaText);
    ACheck('No non-ASCII string literals in BOM-less source/chat & source/mcp .pas',
      LViolations.Count = 0);
  finally
    LViolations.Free;
  end;
end;

procedure RunChatProjectSwitchTests(const ACheck: TCheckProc);
begin
  Writeln('-- Chat ProjectSwitch / SessionWorkDir / Consent / Encoding Guard --');
  _TestPlanReResolve(ACheck);
  _TestSessionWorkDir(ACheck);
  _TestQueuedConsentInherits(ACheck);
  _TestConsentKinds(ACheck);
  _TestNoNonAsciiInBomlessPasStrings(ACheck);
end;

end.
