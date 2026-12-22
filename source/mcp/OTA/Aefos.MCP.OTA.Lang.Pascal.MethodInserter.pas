unit Aefos.MCP.OTA.Lang.Pascal.MethodInserter;

{
  Pascal implementation of IMethodInserter (moved verbatim from
  Aefos.MCP.OTA.CodeInsightWriteService).
}

interface

uses
  Aefos.MCP.OTA.Lang.Contracts;

function NewPascalMethodInserter: IMethodInserter;

implementation

uses
  System.SysUtils,
  System.Classes,
  ToolsAPI,
  Aefos.Harness.View,
  Aefos.MCP.Types,
  Aefos.MCP.OTA.FacadeShared,
  Aefos.MCP.OTA.ReviewGate,
  Aefos.MCP.OTA.ContentWritePolicy;

type
  TPascalMethodInserter = class(TInterfacedObject, IMethodInserter)
  public
    function InsertMethod(const AUnitName, AClassName, ASignature, ABody: string;
      out AChanged: Boolean; out AReason: string): Boolean;
  end;

function _PlanPascalInsert(const AUnitName, AClassName, ASignature, ABody: string;
  out AUnitPath, ACurrent, ANew, AMethodName, AReason: string;
  out AHasEditor: Boolean): Boolean;
var
  LPlanOk, LFoundEditor: Boolean;
  LPath, LCur, LNewCode, LMName, LPlanReason: string;
begin
  LPlanOk := False;
  LFoundEditor := False;
  LPath := '';
  LCur := '';
  LNewCode := '';
  LMName := '';
  LPlanReason := '';
  TThread.Synchronize(nil, procedure
  var
    LModule: IOTAModule;
    LEditorRef: IOTASourceEditor;
  begin
    LEditorRef := nil;
    if (Trim(AUnitName) <> '') and TFacadeShared.ResolveUnitModule(AUnitName, LModule) then
      LEditorRef := TFacadeShared.SourceEditorForTarget(LModule, AUnitName);
    if not Assigned(LEditorRef) then
      if not TFacadeShared.ActiveSourceEditor(LEditorRef) then
        Exit;
    LFoundEditor := True;
    LPath := LEditorRef.FileName;
    if TReviewGate.ReviewPendingForUnit(LPath) then
      TReviewGate.AcceptReviewForUnit(LPath);
    LCur := TFacadeShared.ReadBytes(LEditorRef.CreateReader);
    LPlanOk := TContentWritePolicy.PlanMethodInsertion(LCur, AClassName,
      ASignature, ABody, LNewCode, LMName, LPlanReason);
  end);
  AHasEditor := LFoundEditor;
  AUnitPath := LPath;
  ACurrent := LCur;
  ANew := LNewCode;
  AMethodName := LMName;
  AReason := LPlanReason;
  Result := LPlanOk;
end;

function TPascalMethodInserter.InsertMethod(const AUnitName, AClassName,
  ASignature, ABody: string;
  out AChanged: Boolean; out AReason: string): Boolean;
var
  LChanged, LPlanOk, LHasEditor: Boolean;
  LReason, LCurrent, LNew, LMethodName, LPlanReason, LUnitPath, LDiffReason: string;
begin
  try
    LPlanOk := _PlanPascalInsert(AUnitName, AClassName, ASignature, ABody,
      LUnitPath, LCurrent, LNew, LMethodName, LPlanReason, LHasEditor);
  except
    on E: Exception do
    begin
      AChanged := False; AReason := E.Message; Exit(False);
    end;
  end;
  if not LHasEditor then
  begin
    AChanged := False; AReason := 'no-active-editor'; Exit(False);
  end;
  if not LPlanOk then
  begin
    AChanged := False; AReason := LPlanReason; Exit(False);
  end;

  case TReviewGate.ReviewBufferChange(LUnitPath, LCurrent, LNew, LDiffReason) of
    ddApplied:
      begin
        AChanged := True; AReason := ''; Exit(True);
      end;
    ddRejected:
      begin
        AChanged := False;
        if LDiffReason <> '' then
          AReason := 'change rejected by the user in the inline diff: ' + LDiffReason
        else
          AReason := 'change rejected by the user in the inline diff';
        Exit(False);
      end;
  end;

  LReason := 'edit-failed';
  Result := THarnessView.WithLiveSource(LUnitPath, lsCodeMutation,
    procedure(const Ctx: ILiveSourceContext)
    begin
      if Ctx.ReplaceWhole(LNew) then
        Ctx.RevealLine(TFacadeShared.LineOfOffset(LNew, Pos(AClassName + '.' + LMethodName, LNew)))
      else
        Ctx.Fail('edit-failed');
    end,
    LChanged, LReason);
  AChanged := Result;
  AReason  := LReason;
end;

function NewPascalMethodInserter: IMethodInserter;
begin
  Result := TPascalMethodInserter.Create;
end;

end.
