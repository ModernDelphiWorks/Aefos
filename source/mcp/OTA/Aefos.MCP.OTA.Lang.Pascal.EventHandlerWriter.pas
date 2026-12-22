unit Aefos.MCP.OTA.Lang.Pascal.EventHandlerWriter;

{
  Pascal implementation of IEventHandlerWriter: prepares an empty stub before
  IDesigner.CreateMethod and routes any requested body through the change
  review gutter afterwards.
}

interface

uses
  Aefos.MCP.OTA.Lang.Contracts;

function NewPascalEventHandlerWriter: IEventHandlerWriter;

implementation

uses
  System.SysUtils,
  System.Rtti,
  System.TypInfo,
  ToolsAPI,
  Aefos.MCP.OTA.FacadeShared,
  Aefos.MCP.OTA.ContentWritePolicy,
  Aefos.MCP.OTA.ReviewedReplace;

type
  TPascalEventHandlerWriter = class(TInterfacedObject, IEventHandlerWriter)
  public
    function ResolveSourceEditor(const AModule: IOTAModule): IOTASourceEditor;
    procedure PrepareBeforeCreateMethod(const ASource: IOTASourceEditor;
      const AFormClass, AHandlerName, ABody: string;
      const AEventType: TRttiType; out AState: TEventHandlerWriteState);
    function CompleteAfterCreateMethod(const ASource: IOTASourceEditor;
      const ABody: string; const AState: TEventHandlerWriteState;
      out AErrorReason: string): Boolean;
  end;

function _BuildEventSignature(const AHandlerName: string;
  const AEventType: TRttiType): string;
var
  LMethType: TRttiMethodType;
  LParams: TArray<TRttiParameter>;
  LParts: TArray<string>;
  LFor: Integer;
  LMod, LTypeName, LParamList: string;
begin
  if not (AEventType is TRttiMethodType) then
    Exit('procedure ' + AHandlerName + '(Sender: TObject);');
  LMethType := TRttiMethodType(AEventType);
  LParams := LMethType.GetParameters;
  SetLength(LParts, Length(LParams));
  for LFor := 0 to High(LParams) do
  begin
    LMod := '';
    if pfVar in LParams[LFor].Flags then
      LMod := 'var '
    else if pfConst in LParams[LFor].Flags then
      LMod := 'const '
    else if pfOut in LParams[LFor].Flags then
      LMod := 'out ';
    if Assigned(LParams[LFor].ParamType) then
      LTypeName := LParams[LFor].ParamType.Name
    else
      LTypeName := 'TObject';
    LParts[LFor] := LMod + LParams[LFor].Name + ': ' + LTypeName;
  end;
  LParamList := '';
  if Length(LParts) > 0 then
    LParamList := '(' + string.Join('; ', LParts) + ')';
  if (LMethType.MethodKind = mkFunction) and Assigned(LMethType.ReturnType) then
    Result := 'function ' + AHandlerName + LParamList + ': ' +
      LMethType.ReturnType.Name + ';'
  else
    Result := 'procedure ' + AHandlerName + LParamList + ';';
end;

function _MethodHeaderLine(const ABuf, AQualName: string): string;
var
  LPos, LStart, LEnd: Integer;
begin
  Result := '';
  LPos := Pos(AQualName, ABuf);
  if LPos = 0 then
    Exit;
  LStart := LPos;
  while (LStart > 1) and not CharInSet(ABuf[LStart - 1], [#10, #13]) do
    Dec(LStart);
  LEnd := LPos;
  while (LEnd <= Length(ABuf)) and not CharInSet(ABuf[LEnd], [#10, #13]) do
    Inc(LEnd);
  Result := Copy(ABuf, LStart, LEnd - LStart);
end;

function _BufferEol(const ABuf: string): string;
begin
  if Pos(#13#10, ABuf) > 0 then
    Result := #13#10
  else
    Result := #10;
end;

function TPascalEventHandlerWriter.ResolveSourceEditor(
  const AModule: IOTAModule): IOTASourceEditor;
begin
  if Assigned(AModule) then
    Result := TFacadeShared.FirstSourceEditor(AModule)
  else
    Result := nil;
end;

// Atomic body, still reviewable: first drop the EMPTY wired stub (published
// declaration + empty begin/end), the same boilerplate as the IDE double-click.
// The body goes in later through the review gutter (CompleteAfterCreateMethod),
// after the .dfm is wired, so buffer and designer never fight. The empty stub
// gives that diff one contiguous anchor. Live buffer only, no disk write; an
// existing implementation is never overwritten.
procedure TPascalEventHandlerWriter.PrepareBeforeCreateMethod(
  const ASource: IOTASourceEditor;
  const AFormClass, AHandlerName, ABody: string;
  const AEventType: TRttiType; out AState: TEventHandlerWriteState);
var
  LSig, LBuf, LNewBuf, LMName, LPlanReason, LHdr, LEol: string;
begin
  AState := Default(TEventHandlerWriteState);
  AState.FormClass := AFormClass;
  AState.HandlerName := AHandlerName;
  if (Trim(ABody) = '') or not Assigned(ASource) then
    Exit;
  LSig := _BuildEventSignature(AHandlerName, AEventType);
  LBuf := TFacadeShared.ReadBytes(ASource.CreateReader);
  if (Pos(AFormClass + '.' + AHandlerName, LBuf) = 0) and
     TContentWritePolicy.PlanMethodInsertion(LBuf, AFormClass, LSig, '', LNewBuf,
       LMName, LPlanReason) then
  begin
    LHdr := _MethodHeaderLine(LNewBuf, AFormClass + '.' + AHandlerName);
    LEol := _BufferEol(LNewBuf);
    AState.OldBlock := LHdr + LEol + 'begin' + LEol + 'end;';
    AState.NewBlock := LHdr + LEol + 'begin' + LEol +
      string.Join(LEol, TContentWritePolicy.IndentMethodBody(ABody)) + LEol + 'end;';
    TFacadeShared.ReplaceWholeBuffer(ASource, LNewBuf);
    AState.RevealLine := TFacadeShared.LineOfOffset(LNewBuf,
      Pos(AFormClass + '.' + AHandlerName, LNewBuf));
    AState.WantBodyReview := (LHdr <> '') and (AState.OldBlock <> AState.NewBlock);
  end;
end;

function TPascalEventHandlerWriter.CompleteAfterCreateMethod(
  const ASource: IOTASourceEditor; const ABody: string;
  const AState: TEventHandlerWriteState; out AErrorReason: string): Boolean;
begin
  AErrorReason := '';
  if AState.WantBodyReview and Assigned(ASource) then
    ReviewAndSpliceBlock(ASource, AState.OldBlock, AState.NewBlock,
      AState.RevealLine);
  Result := True;
end;

function NewPascalEventHandlerWriter: IEventHandlerWriter;
begin
  Result := TPascalEventHandlerWriter.Create;
end;

end.
