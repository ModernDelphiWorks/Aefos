unit Aefos.MCP.OTA.Lang.Cpp.UsesEditor;

{
  C++ implementation of IUsesEditor: manages #include directives across .h/.cpp
  pairs via Aefos.MCP.Cpp.Includes.
}

interface

uses
  Aefos.MCP.OTA.Lang.Contracts;

function NewCppUsesEditor: IUsesEditor;

implementation

uses
  System.SysUtils,
  System.Classes,
  Aefos.Compat.IO,
  ToolsAPI,
  Aefos.Harness.View,
  Aefos.MCP.Types,
  Aefos.MCP.SourceLanguage,
  Aefos.MCP.Cpp.Includes,
  Aefos.MCP.OTA.FacadeShared,
  Aefos.MCP.OTA.ReviewGate;

type
  TCppUsesEditor = class(TInterfacedObject, IUsesEditor)
  public
    function GetUnitUses(const AUnitName: string;
      out AInterfaceUses, AImplementationUses: TArray<string>): Boolean;
    function AddToUses(const ATargetUnit, AUnitToAdd, ASection: string;
      out AChanged: Boolean): Boolean;
    function RemoveFromUses(const ATargetUnit, AUnitToRemove: string;
      out AChanged: Boolean; out AReason: string): Boolean;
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

function _NormalizeUsesSection(const ASection: string): string;
begin
  Result := LowerCase(Trim(ASection));
  if Result = '' then
    Result := 'interface';
  if (Result <> 'interface') and (Result <> 'implementation') then
    Result := '';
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

function _ResolveCompanionHeaderPath(const APath: string): string;
var
  LComp: TArray<string>;
begin
  LComp := CompanionSourceFiles(APath);
  if Length(LComp) >= 2 then
    Result := LComp[1]
  else
    Result := ChangeFileExt(APath, '.h');
end;

function _ReadCppIncludesSource(const AUnitName: string;
  const AAskedHeader: Boolean): string;
var
  LFilePath, LTargetPath, LSource: string;
begin
  Result := '';
  LFilePath := '';
  LSource := '';
  try
    TThread.Synchronize(nil, procedure
    var
      LSrcEd: IOTASourceEditor;
      LLive: string;
    begin
      LFilePath := TFacadeShared.FindUnitPath(AUnitName);
      if LFilePath = '' then Exit;
      if AAskedHeader then
        LTargetPath := _ResolveCompanionHeaderPath(LFilePath)
      else
        LTargetPath := LFilePath;
      if TFacadeShared.FindSourceForPath(LTargetPath, LSrcEd, LLive) and (LLive <> '') then
        LSource := TReviewGate.AcceptedView(LSrcEd.FileName, LLive)
      else
        LFilePath := LTargetPath;
    end);
  except
    Exit('');
  end;
  if LFilePath = '' then Exit('');
  if LSource = '' then
    try
      LSource := TAefosText.ReadAllUtf8(LFilePath);
    except
      LSource := '';
    end;
  Result := LSource;
end;

function TCppUsesEditor.GetUnitUses(const AUnitName: string;
  out AInterfaceUses, AImplementationUses: TArray<string>): Boolean;
var
  LReqExt, LSource: string;
  LAskedHeader: Boolean;
begin
  AInterfaceUses := [];
  AImplementationUses := [];
  Result := False;
  LReqExt := LowerCase(ExtractFileExt(Trim(AUnitName)));
  LAskedHeader := (LReqExt = '.h') or (LReqExt = '.hpp');
  LSource := _ReadCppIncludesSource(AUnitName, LAskedHeader);
  if LSource = '' then Exit;
  try
    if LAskedHeader then
      AInterfaceUses := ParseCppIncludes(LSource)
    else
      AImplementationUses := ParseCppIncludes(LSource);
    Result := True;
  except
    Result := False;
  end;
end;

function _SwitchToTargetEditor(const AIsHeader: Boolean;
  var AEditor: IOTASourceEditor; var APath, ACurrent: string): Boolean;
var
  LTargetFile: string;
begin
  Result := True;
  if AIsHeader then
  begin
    LTargetFile := _ResolveCompanionHeaderPath(APath);
    if not TFacadeShared.OpenSourceForWrite(LTargetFile, AEditor, ACurrent) then
      Exit(False);
    APath := AEditor.FileName;
  end
  else if SameText(ExtractFileExt(APath), '.h') or
          SameText(ExtractFileExt(APath), '.hpp') then
  begin
    LTargetFile := ChangeFileExt(APath, '.cpp');
    if not TFacadeShared.OpenSourceForWrite(LTargetFile, AEditor, ACurrent) then
      Exit(False);
    APath := AEditor.FileName;
  end;
end;

function TCppUsesEditor.AddToUses(const ATargetUnit, AUnitToAdd,
  ASection: string; out AChanged: Boolean): Boolean;
var
  LPath, LCurrent, LNew: string;
  LComputeOk, LChanged, LIsHeader: Boolean;
begin
  AChanged := False;
  if _NormalizeUsesSection(ASection) = '' then Exit(False);
  LComputeOk := False;
  LChanged := False;
  LIsHeader := SameText(Trim(ASection), 'interface');
  try
    TThread.Synchronize(nil, procedure
    var
      LModule: IOTAModule;
      LEditorRef: IOTASourceEditor;
      LIncludeExpr: string;
    begin
      LEditorRef := nil;
      if (Trim(ATargetUnit) <> '') and TFacadeShared.ResolveUnitModule(ATargetUnit, LModule) then
        LEditorRef := TFacadeShared.FirstSourceEditor(LModule);
      if not Assigned(LEditorRef) then
        if not TFacadeShared.ActiveSourceEditor(LEditorRef) then
          Exit;
      LPath := LEditorRef.FileName;
      if not _IsActiveProjectModule(LPath) then Exit;
      if not _SwitchToTargetEditor(LIsHeader, LEditorRef, LPath, LCurrent) then Exit;
      if TReviewGate.ReviewPendingForUnit(LPath) then
        TReviewGate.AcceptReviewForUnit(LPath);
      LCurrent := TFacadeShared.ReadBytes(LEditorRef.CreateReader);
      LIncludeExpr := FormatCppInclude(AUnitToAdd, TFacadeShared.EnumProjectUnitPaths);
      LComputeOk := PlanCppAddInclude(LCurrent, LIncludeExpr, LIsHeader, LNew, LChanged);
    end);
  except
    Exit(False);
  end;
  if not LComputeOk then Exit(False);
  Result := _ApplyReviewedReplace(LPath, LCurrent, LNew, LChanged, AChanged);
end;

procedure _PlanCppCompanionRemove(const APrimaryPath, AUnitToRemove: string;
  out AHPath, AHCurrent, AHNew: string; out AHChanged: Boolean);
var
  LHEditor: IOTASourceEditor;
begin
  AHChanged := False;
  AHPath := _ResolveCompanionHeaderPath(APrimaryPath);
  if not SameText(AHPath, APrimaryPath) and
     TFacadeShared.OpenSourceForWrite(AHPath, LHEditor, AHCurrent) then
  begin
    if TReviewGate.ReviewPendingForUnit(AHPath) then
    begin
      TReviewGate.AcceptReviewForUnit(AHPath);
      AHCurrent := TFacadeShared.ReadBytes(LHEditor.CreateReader);
    end;
    PlanCppRemoveInclude(AHCurrent, AUnitToRemove, AHNew, AHChanged);
  end;
end;

function TCppUsesEditor.RemoveFromUses(const ATargetUnit,
  AUnitToRemove: string; out AChanged: Boolean; out AReason: string): Boolean;
var
  LPath, LHPath, LCurrent, LHCurrent, LNew, LHNew, LPlanReason: string;
  LComputeOk, LChanged, LHChanged, LHOutChanged: Boolean;
begin
  AChanged := False;
  AReason := '';
  LComputeOk := False;
  LChanged := False;
  LHChanged := False;
  LPlanReason := '';
  try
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
      if not _IsActiveProjectModule(LPath) then Exit;
      if IsCppRequiredInclude(LPath, AUnitToRemove) then
      begin
        LPlanReason := 'required-include';
        Exit;
      end;
      if TReviewGate.ReviewPendingForUnit(LPath) then
        TReviewGate.AcceptReviewForUnit(LPath);
      LCurrent := TFacadeShared.ReadBytes(LEditorRef.CreateReader);
      LComputeOk := PlanCppRemoveInclude(LCurrent, AUnitToRemove, LNew, LChanged);
      _PlanCppCompanionRemove(LPath, AUnitToRemove, LHPath, LHCurrent, LHNew, LHChanged);
    end);
  except
    Exit(False);
  end;
  if LPlanReason <> '' then
  begin
    AReason := LPlanReason;
    Exit(False);
  end;
  if not LComputeOk then Exit(False);
  Result := _ApplyReviewedReplace(LPath, LCurrent, LNew, LChanged, AChanged);
  if Result and LHChanged then
  begin
    if _ApplyReviewedReplace(LHPath, LHCurrent, LHNew, True, LHOutChanged) then
    begin
      if LHOutChanged then
        AChanged := True;
    end
    else
    begin
      AReason := 'header edit refused: ' + ExtractFileName(LHPath);
      Result := AChanged;
    end;
  end;
end;

function NewCppUsesEditor: IUsesEditor;
begin
  Result := TCppUsesEditor.Create;
end;

end.
