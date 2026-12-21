unit Aefos.MCP.OTA.Lang.Pascal.UsesEditor;

{
  Pascal implementation of IUsesEditor (moved verbatim from
  Aefos.MCP.OTA.UsesWriteService).
}

interface

uses
  Aefos.MCP.OTA.Lang.Contracts;

function NewPascalUsesEditor: IUsesEditor;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  Aefos.Compat.IO,
  ToolsAPI,
  Aefos.Harness.View,
  Aefos.MCP.Types,
  Aefos.MCP.OTA.FacadeShared,
  Aefos.MCP.OTA.ReviewGate,
  Aefos.MCP.OTA.FormUsesWritePolicy;

type
  TPascalUsesEditor = class(TInterfacedObject, IUsesEditor)
  public
    function GetUnitUses(const AUnitName: string;
      out AInterfaceUses, AImplementationUses: TArray<string>): Boolean;
    function AddToUses(const ATargetUnit, AUnitToAdd, ASection: string;
      out AChanged: Boolean): Boolean;
    function RemoveFromUses(const ATargetUnit, AUnitToRemove: string;
      out AChanged: Boolean; out AReason: string): Boolean;
  end;

// Strips an optional `in '<path>'` qualifier and adds the bare unit name.
procedure _FlushUsesEntry(const ABuf: TStringBuilder;
  const AResult: TList<string>);
var
  LBare: string;
  LInPos: Integer;
begin
  LBare := Trim(ABuf.ToString);
  if LBare <> '' then
  begin
    LInPos := Pos(' in ', LowerCase(LBare));
    if LInPos > 0 then
      LBare := Trim(Copy(LBare, 1, LInPos - 1));
    if LBare <> '' then
      AResult.Add(LBare);
  end;
  ABuf.Clear;
end;

// Lexes one uses-clause char, tracking comment state and flushing on commas.
procedure _StepUsesChar(const ABody: string; const APos: Integer;
  var ABraceComment, ALineComment: Boolean;
  const ABuf: TStringBuilder; const AResult: TList<string>);
var
  LCh: Char;
begin
  LCh := ABody[APos];
  if ALineComment then
  begin
    if (LCh = #10) or (LCh = #13) then
      ALineComment := False;
  end
  else if ABraceComment then
  begin
    if LCh = '}' then
      ABraceComment := False;
  end
  else if LCh = '{' then
    ABraceComment := True
  else if (LCh = '/') and (APos < Length(ABody)) and (ABody[APos + 1] = '/') then
    ALineComment := True
  else if LCh = ',' then
    _FlushUsesEntry(ABuf, AResult)
  else
    ABuf.Append(LCh);
end;

// Parses a uses-clause body into bare unit identifiers.
function _ParseUsesEntries(const AClauseBody: string): TArray<string>;
var
  LBuf: TStringBuilder;
  LFor: Integer;
  LInBraceComment, LInLineComment: Boolean;
  LResult: TList<string>;
begin
  LResult := TList<string>.Create;
  LBuf := TStringBuilder.Create;
  try
    LInBraceComment := False;
    LInLineComment := False;
    for LFor := 1 to Length(AClauseBody) do
      _StepUsesChar(AClauseBody, LFor, LInBraceComment, LInLineComment,
        LBuf, LResult);
    _FlushUsesEntry(LBuf, LResult);
    Result := LResult.ToArray;
  finally
    LBuf.Free;
    LResult.Free;
  end;
end;

// Returns the text between a section's `uses` and the next `;`.
function _FindUsesClause(const ASource, ASectionKeyword: string;
  out ABody: string): Boolean;
var
  LLower: string;
  LSectionAt, LUsesAt, LSemiAt, LBodyStart: Integer;
begin
  Result := False;
  ABody := '';
  LLower := LowerCase(ASource);
  LSectionAt := Pos(LowerCase(ASectionKeyword), LLower);
  if LSectionAt = 0 then Exit;
  LUsesAt := Pos('uses', LLower, LSectionAt + Length(ASectionKeyword));
  if LUsesAt = 0 then Exit;
  if SameText(ASectionKeyword, 'interface') then
  begin
    LSectionAt := Pos('implementation', LLower);
    if (LSectionAt > 0) and (LUsesAt > LSectionAt) then Exit;
  end;
  LSemiAt := Pos(';', ASource, LUsesAt + 4);
  if LSemiAt = 0 then Exit;
  LBodyStart := LUsesAt + 4;
  ABody := Copy(ASource, LBodyStart, LSemiAt - LBodyStart);
  Result := True;
end;

function _IsActiveProjectModule(const APath: string): Boolean;
var
  LPaths: TArray<string>;
  LFor: Integer;
begin
  Result := False;
  if APath = '' then Exit;
  LPaths := TFacadeShared.EnumProjectUnitPaths;
  for LFor := 0 to High(LPaths) do
    if SameText(LPaths[LFor], APath) then
      Exit(True);
end;

function _SpliceUsesClause(const ASource, ASectionKeyword, ANewBody: string;
  out ANewSource: string): Boolean;
var
  LLower: string;
  LSectionAt, LUsesAt, LSemiAt, LBodyStart, LImplAt: Integer;
begin
  Result := False;
  ANewSource := ASource;
  LLower := LowerCase(ASource);
  LSectionAt := Pos(LowerCase(ASectionKeyword), LLower);
  if LSectionAt = 0 then Exit;
  LUsesAt := Pos('uses', LLower, LSectionAt + Length(ASectionKeyword));
  if LUsesAt = 0 then Exit;
  if SameText(ASectionKeyword, 'interface') then
  begin
    LImplAt := Pos('implementation', LLower);
    if (LImplAt > 0) and (LUsesAt > LImplAt) then Exit;
  end;
  LSemiAt := Pos(';', ASource, LUsesAt + 4);
  if LSemiAt = 0 then Exit;
  LBodyStart := LUsesAt + 4;
  ANewSource := Copy(ASource, 1, LBodyStart - 1) + ANewBody +
    Copy(ASource, LSemiAt, MaxInt);
  Result := True;
end;

function _InsertUsesClause(const ASource, ASectionKeyword, AUnitToAdd: string;
  out ANewSource: string): Boolean;
var
  LLower: string;
  LSectionAt, LInsertAt: Integer;
  LNewBlock: string;
begin
  Result := False;
  ANewSource := ASource;
  if Trim(AUnitToAdd) = '' then Exit;
  LLower := LowerCase(ASource);
  LSectionAt := Pos(LowerCase(ASectionKeyword), LLower);
  if LSectionAt = 0 then Exit;
  LInsertAt := LSectionAt + Length(ASectionKeyword);
  while (LInsertAt <= Length(ASource)) and
    CharInSet(ASource[LInsertAt], [' ', #9]) do
    Inc(LInsertAt);
  if (LInsertAt <= Length(ASource)) and (ASource[LInsertAt] = #13) then
    Inc(LInsertAt);
  if (LInsertAt <= Length(ASource)) and (ASource[LInsertAt] = #10) then
    Inc(LInsertAt);
  LNewBlock := sLineBreak + 'uses' + sLineBreak + '  ' + Trim(AUnitToAdd) + ';' + sLineBreak;
  ANewSource := Copy(ASource, 1, LInsertAt - 1) + LNewBlock +
    Copy(ASource, LInsertAt, MaxInt);
  Result := True;
end;

function _NormalizeUsesSection(const ASection: string): string;
begin
  Result := LowerCase(Trim(ASection));
  if Result = '' then
    Result := 'interface';
  if (Result <> 'interface') and (Result <> 'implementation') then
    Result := '';
end;

function _ComputeAddToUses(const ASource, ASection, AUnitToAdd: string;
  out ANewSource: string; out AChanged: Boolean): Boolean;
var
  LClause, LNewBody: string;
  LEntries, LNewEntries: TArray<string>;
  LMerged: Boolean;
begin
  Result := False;
  AChanged := False;
  ANewSource := ASource;
  if ASource = '' then Exit;
  if not _FindUsesClause(ASource, ASection, LClause) then
  begin
    if not _InsertUsesClause(ASource, ASection, AUnitToAdd, ANewSource) then Exit;
    AChanged := True;
    Result := True;
    Exit;
  end;
  LEntries := _ParseUsesEntries(LClause);
  if not TFormUsesWritePolicy.MergeUsesUnit(LEntries, AUnitToAdd, LNewEntries, LMerged) then Exit;
  if not LMerged then
  begin
    Result := True;
    Exit;
  end;
  LNewBody := TFormUsesWritePolicy.BuildUsesClauseBody(LNewEntries);
  if not _SpliceUsesClause(ASource, ASection, LNewBody, ANewSource) then Exit;
  AChanged := True;
  Result := True;
end;

function _ComputeRemoveFromUses(const ASource, AUnitToRemove: string;
  out ANewSource: string; out AChanged: Boolean): Boolean;
const
  CSections: array[0..1] of string = ('interface', 'implementation');
var
  LClause, LNewBody, LSpliced: string;
  LEntries, LNewEntries: TArray<string>;
  LDropped: Boolean;
  LFor: Integer;
begin
  Result := False;
  AChanged := False;
  ANewSource := ASource;
  if ASource = '' then Exit;
  for LFor := Low(CSections) to High(CSections) do
  begin
    if not _FindUsesClause(ANewSource, CSections[LFor], LClause) then Continue;
    LEntries := _ParseUsesEntries(LClause);
    if not TFormUsesWritePolicy.RemoveUsesUnit(LEntries, AUnitToRemove, LNewEntries, LDropped) then
      Continue;
    if not LDropped then Continue;
    LNewBody := TFormUsesWritePolicy.BuildUsesClauseBody(LNewEntries);
    if _SpliceUsesClause(ANewSource, CSections[LFor], LNewBody, LSpliced) then
    begin
      ANewSource := LSpliced;
      AChanged := True;
    end;
  end;
  Result := True;
end;

function _ApplyReviewedReplace(const APath, ACurrent, ANew: string;
  const AChanged: Boolean; out AOutChanged: Boolean): Boolean;
var
  LDiffReason, LReason: string;
  LApplied: Boolean;
begin
  AOutChanged := False;
  if not AChanged then
    Exit(True);
  case TReviewGate.ReviewBufferChange(APath, ACurrent, ANew, LDiffReason) of
    ddApplied:
      begin
        AOutChanged := True;
        Exit(True);
      end;
    ddRejected:
      Exit(False);
  end;
  LReason := 'edit-failed';
  Result := THarnessView.WithLiveSource(APath, lsCodeMutation,
    procedure(const Ctx: ILiveSourceContext)
    begin
      if not Ctx.ReplaceWhole(ANew) then
        Ctx.Fail('edit-failed');
    end,
    LApplied, LReason);
  AOutChanged := Result;
end;

function _ResolvePascalEditor(const ATargetUnit: string;
  out APath, ACurrent: string): Boolean;
var
  LFound: Boolean;
  LPath, LCur: string;
begin
  LFound := False;
  LPath := '';
  LCur := '';
  TThread.Synchronize(nil, procedure
  var
    LModule: IOTAModule;
    LEditorRef: IOTASourceEditor;
  begin
    LEditorRef := nil;
    if (Trim(ATargetUnit) <> '') and TFacadeShared.ResolveUnitModule(ATargetUnit, LModule) then
      LEditorRef := TFacadeShared.FirstSourceEditor(LModule);
    if not Assigned(LEditorRef) then
      if not TFacadeShared.ActiveSourceEditor(LEditorRef) then
        Exit;
    LPath := LEditorRef.FileName;
    if not _IsActiveProjectModule(LPath) then
      Exit;
    if TReviewGate.ReviewPendingForUnit(LPath) then
      TReviewGate.AcceptReviewForUnit(LPath);
    LCur := TFacadeShared.ReadBytes(LEditorRef.CreateReader);
    LFound := True;
  end);
  APath := LPath;
  ACurrent := LCur;
  Result := LFound;
end;

function TPascalUsesEditor.GetUnitUses(const AUnitName: string;
  out AInterfaceUses, AImplementationUses: TArray<string>): Boolean;
var
  LFilePath, LSource, LClause: string;
begin
  AInterfaceUses := [];
  AImplementationUses := [];
  Result := False;
  LFilePath := '';
  try
    TThread.Synchronize(nil, procedure
    begin
      LFilePath := TFacadeShared.FindUnitPath(AUnitName);
    end);
  except
    LFilePath := '';
  end;
  if LFilePath = '' then Exit;
  try
    LSource := TAefosText.ReadAllUtf8(LFilePath);
    if _FindUsesClause(LSource, 'interface', LClause) then
      AInterfaceUses := _ParseUsesEntries(LClause);
    if _FindUsesClause(LSource, 'implementation', LClause) then
      AImplementationUses := _ParseUsesEntries(LClause);
    Result := True;
  except
    Result := False;
  end;
end;

function TPascalUsesEditor.AddToUses(const ATargetUnit, AUnitToAdd,
  ASection: string; out AChanged: Boolean): Boolean;
var
  LSection, LPath, LCurrent, LNew: string;
  LChanged: Boolean;
begin
  AChanged := False;
  LSection := _NormalizeUsesSection(ASection);
  if LSection = '' then Exit(False);
  try
    if not _ResolvePascalEditor(ATargetUnit, LPath, LCurrent) then
      Exit(False);
  except
    Exit(False);
  end;
  if not _ComputeAddToUses(LCurrent, LSection, AUnitToAdd, LNew, LChanged) then
    Exit(False);
  Result := _ApplyReviewedReplace(LPath, LCurrent, LNew, LChanged, AChanged);
end;

function TPascalUsesEditor.RemoveFromUses(const ATargetUnit,
  AUnitToRemove: string; out AChanged: Boolean; out AReason: string): Boolean;
var
  LPath, LCurrent, LNew: string;
  LChanged: Boolean;
begin
  AChanged := False;
  AReason := '';
  try
    if not _ResolvePascalEditor(ATargetUnit, LPath, LCurrent) then
      Exit(False);
  except
    Exit(False);
  end;
  if not _ComputeRemoveFromUses(LCurrent, AUnitToRemove, LNew, LChanged) then
    Exit(False);
  Result := _ApplyReviewedReplace(LPath, LCurrent, LNew, LChanged, AChanged);
end;

function NewPascalUsesEditor: IUsesEditor;
begin
  Result := TPascalUsesEditor.Create;
end;

end.
