unit Aefos.MCP.OTA.Lang.Cpp.MethodInserter;

{
  C++ implementation of IMethodInserter: plans header + source edits via
  Aefos.MCP.Cpp.Methods and executes the two-file write with rollback via
  Aefos.MCP.OTA.PairedWrite.
}

interface

uses
  Aefos.MCP.OTA.Lang.Contracts;

function NewCppMethodInserter: IMethodInserter;

implementation

uses
  System.SysUtils,
  System.Classes,
  ToolsAPI,
  Aefos.MCP.SourceLanguage,
  Aefos.MCP.Cpp.Methods,
  Aefos.MCP.OTA.FacadeShared,
  Aefos.MCP.OTA.ReviewGate,
  Aefos.MCP.OTA.PairedWrite;

type
  TCppMethodInserter = class(TInterfacedObject, IMethodInserter)
  public
    function InsertMethod(const AUnitName, AClassName, ASignature, ABody: string;
      out AChanged: Boolean; out AReason: string): Boolean;
  end;

type
  TCppInsertPlan = record
    HasEditor: Boolean;
    PlanOk: Boolean;
    HPath: string;
    CppPath: string;
    HCurrent: string;
    HNew: string;
    CppCurrent: string;
    CppNew: string;
    MethodName: string;
    Reason: string;
    CppEditor: IOTASourceEditor;
  end;

procedure _ResolveCppPairPaths(const AUnitPath: string;
  out AHPath, ACppPath: string);
var
  LExt: string;
  LComp: TArray<string>;
begin
  LExt := LowerCase(ExtractFileExt(AUnitPath));
  if (LExt = '.h') or (LExt = '.hpp') then
  begin
    AHPath := AUnitPath;
    ACppPath := ChangeFileExt(AUnitPath, '.cpp');
    Exit;
  end;
  ACppPath := AUnitPath;
  LComp := CompanionSourceFiles(ACppPath);
  if Length(LComp) >= 2 then
    AHPath := LComp[1]
  else
    AHPath := ChangeFileExt(ACppPath, '.h');
end;

function _OpenAndAccept(const APath: string; out AEditor: IOTASourceEditor;
  out AContent: string): Boolean;
begin
  Result := TFacadeShared.OpenSourceForWrite(APath, AEditor, AContent);
  if not Result then
    Exit;
  if TReviewGate.ReviewPendingForUnit(APath) then
  begin
    TReviewGate.AcceptReviewForUnit(APath);
    AContent := TFacadeShared.ReadBytes(AEditor.CreateReader);
  end;
end;

function _PlanCppInsert(const AUnitName, AClassName, ASignature,
  ABody: string): TCppInsertPlan;
var
  LPlan: TCppInsertPlan;
begin
  LPlan := Default(TCppInsertPlan);
  TThread.Synchronize(nil, procedure
  var
    LModule: IOTAModule;
    LEditorRef, LHEditor: IOTASourceEditor;
  begin
    LEditorRef := nil;
    if (Trim(AUnitName) <> '') and TFacadeShared.ResolveUnitModule(AUnitName, LModule) then
      LEditorRef := TFacadeShared.SourceEditorForTarget(LModule, AUnitName);
    if not Assigned(LEditorRef) then
      if not TFacadeShared.ActiveSourceEditor(LEditorRef) then
        Exit;
    LPlan.HasEditor := True;
    _ResolveCppPairPaths(LEditorRef.FileName, LPlan.HPath, LPlan.CppPath);
    if not _OpenAndAccept(LPlan.HPath, LHEditor, LPlan.HCurrent) then
    begin
      LPlan.Reason := 'header-not-found';
      Exit;
    end;
    if not _OpenAndAccept(LPlan.CppPath, LPlan.CppEditor, LPlan.CppCurrent) then
    begin
      LPlan.Reason := 'unit-not-found';
      Exit;
    end;
    LPlan.PlanOk := PlanCppMethodInsertion(LPlan.HCurrent, LPlan.CppCurrent,
      AClassName, ASignature, ABody, LPlan.HNew, LPlan.CppNew,
      LPlan.MethodName, LPlan.Reason);
  end);
  Result := LPlan;
end;

function TCppMethodInserter.InsertMethod(const AUnitName, AClassName,
  ASignature, ABody: string;
  out AChanged: Boolean; out AReason: string): Boolean;
var
  LPlan: TCppInsertPlan;
  LCppLine: Integer;
begin
  try
    LPlan := _PlanCppInsert(AUnitName, AClassName, ASignature, ABody);
  except
    on E: Exception do
    begin
      AChanged := False; AReason := E.Message; Exit(False);
    end;
  end;
  if not LPlan.HasEditor then
  begin
    AChanged := False; AReason := 'no-active-editor'; Exit(False);
  end;
  if not LPlan.PlanOk then
  begin
    AChanged := False; AReason := LPlan.Reason; Exit(False);
  end;

  LCppLine := TFacadeShared.LineOfOffset(LPlan.CppNew,
    Pos(AClassName + '::' + LPlan.MethodName, LPlan.CppNew));
  Result := ExecutePairedWrite(LPlan.HPath, LPlan.HCurrent, LPlan.HNew,
    LPlan.CppPath, LPlan.CppCurrent, LPlan.CppNew, LPlan.CppEditor,
    LCppLine, AReason);
  AChanged := Result;
end;

function NewCppMethodInserter: IMethodInserter;
begin
  Result := TCppMethodInserter.Create;
end;

end.
