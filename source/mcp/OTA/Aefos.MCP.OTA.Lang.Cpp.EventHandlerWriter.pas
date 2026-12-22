unit Aefos.MCP.OTA.Lang.Cpp.EventHandlerWriter;

{
  C++ implementation of IEventHandlerWriter: lets IDesigner.CreateMethod
  declare the handler in .h and emit the empty definition in .cpp, then
  splices any requested body into .cpp through the change review gutter.
}

interface

uses
  Aefos.MCP.OTA.Lang.Contracts;

function NewCppEventHandlerWriter: IEventHandlerWriter;

implementation

uses
  System.SysUtils,
  System.Rtti,
  ToolsAPI,
  Aefos.MCP.Cpp.Methods,
  Aefos.MCP.OTA.FacadeShared,
  Aefos.MCP.OTA.ReviewedReplace;

type
  TCppEventHandlerWriter = class(TInterfacedObject, IEventHandlerWriter)
  public
    function ResolveSourceEditor(const AModule: IOTAModule): IOTASourceEditor;
    procedure PrepareBeforeCreateMethod(const ASource: IOTASourceEditor;
      const AFormClass, AHandlerName, ABody: string;
      const AEventType: TRttiType; out AState: TEventHandlerWriteState);
    function CompleteAfterCreateMethod(const ASource: IOTASourceEditor;
      const ABody: string; const AState: TEventHandlerWriteState;
      out AErrorReason: string): Boolean;
  end;

function TCppEventHandlerWriter.ResolveSourceEditor(
  const AModule: IOTAModule): IOTASourceEditor;
var
  LCppFile: string;
begin
  Result := nil;
  if not Assigned(AModule) then Exit;
  if SameText(ExtractFileExt(AModule.FileName), '.h') or
     SameText(ExtractFileExt(AModule.FileName), '.hpp') then
    LCppFile := ChangeFileExt(AModule.FileName, '.cpp')
  else
    LCppFile := AModule.FileName;
  Result := TFacadeShared.SourceEditorForFile(AModule, LCppFile);
end;

procedure TCppEventHandlerWriter.PrepareBeforeCreateMethod(
  const ASource: IOTASourceEditor;
  const AFormClass, AHandlerName, ABody: string;
  const AEventType: TRttiType; out AState: TEventHandlerWriteState);
var
  LBufBefore: string;
  LCppInfo: TCppMethodInfo;
begin
  AState := Default(TEventHandlerWriteState);
  AState.FormClass := AFormClass;
  AState.HandlerName := AHandlerName;
  if (Trim(ABody) <> '') and Assigned(ASource) then
  begin
    LBufBefore := TFacadeShared.ReadBytes(ASource.CreateReader);
    AState.ExistedNonEmpty :=
      FindCppMethodDefinition(LBufBefore, AFormClass, AHandlerName, LCppInfo) and
      not IsCppBodyEmpty(LBufBefore, LCppInfo);
  end;
end;

function TCppEventHandlerWriter.CompleteAfterCreateMethod(
  const ASource: IOTASourceEditor; const ABody: string;
  const AState: TEventHandlerWriteState; out AErrorReason: string): Boolean;
var
  LBuf, LOldBlock, LNewBlock: string;
  LCppInfo: TCppMethodInfo;
begin
  AErrorReason := '';
  if (Trim(ABody) = '') or AState.ExistedNonEmpty then
    Exit(True);
  if not Assigned(ASource) then
  begin
    AErrorReason := Format(
      'cpp-handler-body-not-written: event wired, definition of %s::%s not found in .cpp',
      [AState.FormClass, AState.HandlerName]);
    Exit(False);
  end;
  LBuf := TFacadeShared.ReadBytes(ASource.CreateReader);
  if not FindCppMethodDefinition(LBuf, AState.FormClass, AState.HandlerName, LCppInfo) then
  begin
    AErrorReason := Format(
      'cpp-handler-body-not-written: event wired, definition of %s::%s not found in %s',
      [AState.FormClass, AState.HandlerName, ExtractFileName(ASource.FileName)]);
    Exit(False);
  end;
  if IsCppBodyEmpty(LBuf, LCppInfo) then
  begin
    PlanCppBody(LBuf, LCppInfo, ABody, LOldBlock, LNewBlock);
    if LOldBlock <> LNewBlock then
      ReviewAndSpliceBlock(ASource, LOldBlock, LNewBlock, LCppInfo.Line);
  end;
  Result := True;
end;

function NewCppEventHandlerWriter: IEventHandlerWriter;
begin
  Result := TCppEventHandlerWriter.Create;
end;

end.
