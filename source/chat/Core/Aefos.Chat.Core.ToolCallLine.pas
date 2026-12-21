unit Aefos.Chat.Core.ToolCallLine;

{$IFDEF FPC}{$mode delphiunicode}{$H+}{$ENDIF}

{
  Pure tool-call line payload builder (Delphi 12/13 + FPC, no VCL/OTA).

  Transforms TMCPToolCallObserver events into the JSON payload consumed by
  window.dsToolLine(payload) in the chat panel:
    (id, phase: "start"|"end", tool, target, kind, label, ms, sent, returned)
}

interface

uses
  {$IFDEF FPC}
  SysUtils,
  Classes,
  {$ELSE}
  System.SysUtils,
  System.Classes,
  {$ENDIF}
  Aefos.Compat.Json,
  Aefos.MCP.Types;

const
  TOOL_LINE_TARGET_MAX = 60;
  TOOL_LINE_MSG_MAX    = 160;
  TOOL_LINE_DETAIL_MAX = 4000;

function ToolOutcomeKind(const AOutcome: TMCPToolCallOutcome): string;
function ToolOutcomeLabel(const AOutcome: TMCPToolCallOutcome;
  const AMessage: string): string;
function SummarizeToolTarget(const AToolName, AArgumentsJson: string): string;
function TruncateToolDetail(const AText: string): string;
function ToolLineJsonEscape(const AText: string): string;

function BuildToolCallLineJson(const ACallId: string; const AStarted: Boolean;
  const AToolName, AArgumentsJson: string;
  const AOutcome: TMCPToolCallOutcome; const ADurationMs: Int64;
  const AReturnedText: string): string;

implementation

function _CollapseSingleLine(const AText: string): string;
var
  LIdx: Integer;
  LCh: Char;
  LSB: TStringBuilder;
  LPrevSpace: Boolean;
begin
  LSB := TStringBuilder.Create;
  try
    LPrevSpace := False;
    for LIdx := 1 to Length(AText) do
    begin
      LCh := AText[LIdx];
      if (LCh = #13) or (LCh = #10) or (LCh = #9) or (LCh = ' ') then
      begin
        if not LPrevSpace then
        begin
          LSB.Append(' ');
          LPrevSpace := True;
        end;
      end
      else
      begin
        LSB.Append(string(LCh));
        LPrevSpace := False;
      end;
    end;
    Result := Trim(LSB.ToString);
  finally
    LSB.Free;
  end;
end;

function _CutAt(const AText: string; const AMaxLen: Integer;
  const ASuffix: string): string;
begin
  if Length(AText) <= AMaxLen then
    Result := AText
  else if AMaxLen <= Length(ASuffix) then
    Result := Copy(ASuffix, 1, AMaxLen)
  else
    Result := Copy(AText, 1, AMaxLen - Length(ASuffix)) + ASuffix;
end;

function _ShortUnitName(const AValue: string): string;
var
  LBase, LExt: string;
begin
  LBase := ExtractFileName(Trim(AValue));
  if LBase = '' then
    LBase := Trim(AValue);
  LExt := ExtractFileExt(LBase);
  if SameText(LExt, '.pas') or SameText(LExt, '.cpp') or
     SameText(LExt, '.h') or SameText(LExt, '.hpp') or
     SameText(LExt, '.dfm') or SameText(LExt, '.fmx') or
     SameText(LExt, '.dpr') or SameText(LExt, '.dpk') or
     SameText(LExt, '.dproj') or SameText(LExt, '.inc') then
    Result := ChangeFileExt(LBase, '')
  else
    Result := LBase;
  if Result = '' then
    Result := LBase;
end;

function _FileNameOnly(const AValue: string): string;
var
  LTrimmed: string;
begin
  LTrimmed := Trim(AValue);
  if LTrimmed = '' then
    Exit('');
  Result := ExtractFileName(LTrimmed);
  if Result = '' then
    Result := LTrimmed;
end;

function _JsonStr(const AObj: TJSONObject; const AKey: string): string;
var
  LVal: TJSONValue;
begin
  Result := '';
  if not Assigned(AObj) then
    Exit;
  LVal := AObj.GetValue(AKey);
  if LVal is TJSONString then
    Result := TJSONString(LVal).Value;
end;

function _FirstNonEmpty(const AObj: TJSONObject;
  const AKeys: array of string): string;
var
  LIdx: Integer;
begin
  Result := '';
  for LIdx := Low(AKeys) to High(AKeys) do
  begin
    Result := Trim(_JsonStr(AObj, AKeys[LIdx]));
    if Result <> '' then
      Exit;
  end;
end;

function ToolOutcomeKind(const AOutcome: TMCPToolCallOutcome): string;
begin
  case AOutcome of
    tcoOk:                Result := 'ok';
    tcoBadParams:         Result := 'bad-params';
    tcoWrongView:         Result := 'wrong-view';
    tcoUnknownTool:       Result := 'unknown-tool';
    tcoDenied:            Result := 'denied';
    tcoToolError:         Result := 'tool-error';
    tcoToolReportedError: Result := 'tool-reported-error';
  else
    Result := 'tool-error';
  end;
end;

function ToolOutcomeLabel(const AOutcome: TMCPToolCallOutcome;
  const AMessage: string): string;
var
  LMsg: string;
begin
  LMsg := _CutAt(_CollapseSingleLine(AMessage), TOOL_LINE_MSG_MAX, '...');
  case AOutcome of
    tcoOk:
      Result := '';
    tcoBadParams:
      if LMsg <> '' then
        Result := 'Agent sent a wrong parameter: ' + LMsg
      else
        Result := 'Agent sent a wrong parameter';
    tcoWrongView:
      if LMsg <> '' then
        Result := 'Wrong view: ' + LMsg
      else
        Result := 'Wrong view';
    tcoUnknownTool:
      Result := 'Unknown tool';
    tcoDenied:
      Result := 'Denied by you';
    tcoToolError:
      if LMsg <> '' then
        Result := 'Tool failed: ' + LMsg
      else
        Result := 'Tool failed';
    tcoToolReportedError:
      if LMsg <> '' then
        Result := 'Tool reported an error: ' + LMsg
      else
        Result := 'Tool reported an error';
  else
    Result := 'Tool failed';
  end;
end;

function _JoinArrow(const ALeft, ARight: string): string;
begin
  if (ALeft <> '') and (ARight <> '') then
    Result := ALeft + ' ' + #$2192 + ' ' + ARight
  else if ALeft <> '' then
    Result := ALeft
  else
    Result := ARight;
end;

function _JoinDot(const ALeft, ARight: string): string;
begin
  if (ALeft <> '') and (ARight <> '') then
    Result := ALeft + ' ' + #$00B7 + ' ' + ARight
  else if ALeft <> '' then
    Result := ALeft
  else
    Result := ARight;
end;

function _SummarizeKnownTool(const AToolName: string;
  const AObj: TJSONObject): string;
var
  LUnit, LComp, LProp, LValue, LClass, LEvent, LExtra, LFile: string;
begin
  Result := '';

  // Forms & DFM tools (Aefos.MCP.Tools.FormsDFM.pas)
  if SameText(AToolName, 'SetComponentProperty') then
  begin
    LComp := _FirstNonEmpty(AObj, ['CompName', 'ComponentName']);
    LProp := _FirstNonEmpty(AObj, ['Prop', 'Property']);
    LValue := _FirstNonEmpty(AObj, ['Value']);
    if (LComp <> '') and (LProp <> '') then
    begin
      Result := LComp + '.' + LProp;
      if LValue <> '' then
        Result := Result + ' = ' + LValue;
    end;
    Exit;
  end;

  if SameText(AToolName, 'SetFormProperty') then
  begin
    LProp := _FirstNonEmpty(AObj, ['Prop', 'Property']);
    LValue := _FirstNonEmpty(AObj, ['Value']);
    if LProp <> '' then
    begin
      Result := 'Form.' + LProp;
      if LValue <> '' then
        Result := Result + ' = ' + LValue;
    end;
    Exit;
  end;

  if SameText(AToolName, 'AddComponent') then
  begin
    LClass := _FirstNonEmpty(AObj, ['ComponentClass']);
    LComp := _FirstNonEmpty(AObj, ['ComponentName', 'CompName']);
    Result := _JoinArrow(LClass, LComp);
    Exit;
  end;

  if SameText(AToolName, 'RemoveComponent') then
  begin
    Result := _FirstNonEmpty(AObj, ['ComponentName', 'CompName']);
    Exit;
  end;

  if SameText(AToolName, 'GetComponentProperties') then
  begin
    LUnit := _FirstNonEmpty(AObj, ['UnitName']);
    LComp := _FirstNonEmpty(AObj, ['ComponentName', 'CompName']);
    if (LUnit <> '') and (LComp <> '') then
      Result := _JoinDot(_ShortUnitName(LUnit), LComp)
    else
      Result := LComp;
    Exit;
  end;

  if SameText(AToolName, 'AddEventHandler') then
  begin
    LComp := _FirstNonEmpty(AObj, ['ComponentName', 'CompName']);
    LEvent := _FirstNonEmpty(AObj, ['EventName']);
    if LEvent <> '' then
    begin
      if LComp <> '' then
        Result := LComp + '.' + LEvent
      else
        Result := 'Form.' + LEvent;
    end;
    Exit;
  end;

  if SameText(AToolName, 'GetDFMContent') or
     SameText(AToolName, 'SetDFMContent') or
     SameText(AToolName, 'GetFormProperties') or
     SameText(AToolName, 'ListFormComponents') or
     SameText(AToolName, 'OpenFormDesigner') or
     SameText(AToolName, 'OpenDFMTextEditor') or
     SameText(AToolName, 'CaptureForm') then
  begin
    LUnit := _FirstNonEmpty(AObj, ['UnitName']);
    if LUnit <> '' then
      Result := _ShortUnitName(LUnit);
    Exit;
  end;

  // Units tools (Aefos.MCP.Tools.Units.pas)
  if SameText(AToolName, 'IsUnitOpen') or
     SameText(AToolName, 'GetUnitUses') or
     SameText(AToolName, 'GetUnitFilePath') or
     SameText(AToolName, 'OpenUnitInEditor') or
     SameText(AToolName, 'RemoveUnitFromProject') or
     SameText(AToolName, 'CreateNewUnit') or
     SameText(AToolName, 'GetSymbolsInUnit') then
  begin
    LUnit := _FirstNonEmpty(AObj, ['UnitName']);
    if LUnit <> '' then
      Result := _ShortUnitName(LUnit);
    Exit;
  end;

  if SameText(AToolName, 'AddToUses') then
  begin
    LUnit := _FirstNonEmpty(AObj, ['TargetUnit']);
    LExtra := _FirstNonEmpty(AObj, ['UnitToAdd']);
    Result := _JoinDot(_ShortUnitName(LUnit), _ShortUnitName(LExtra));
    Exit;
  end;

  if SameText(AToolName, 'RemoveFromUses') then
  begin
    LUnit := _FirstNonEmpty(AObj, ['TargetUnit']);
    LExtra := _FirstNonEmpty(AObj, ['UnitToRemove']);
    Result := _JoinDot(_ShortUnitName(LUnit), _ShortUnitName(LExtra));
    Exit;
  end;

  if SameText(AToolName, 'CreateProjectVCL') or
     SameText(AToolName, 'CreateProjectFMX') or
     SameText(AToolName, 'CreateProjectConsole') or
     SameText(AToolName, 'CreateProjectPackage') or
     SameText(AToolName, 'CreateProjectLibrary') or
     SameText(AToolName, 'CreateProjectDUnitX') then
  begin
    Result := _FirstNonEmpty(AObj, ['Name']);
    Exit;
  end;

  // CodeInsight & Code tools (Aefos.MCP.Tools.CodeInsight.pas, Aefos.MCP.Tools.pas)
  if SameText(AToolName, 'InsertMethod') then
  begin
    LUnit := _FirstNonEmpty(AObj, ['UnitName']);
    LExtra := _FirstNonEmpty(AObj, ['Signature', 'MethodName', 'ClassName']);
    Result := _JoinDot(_ShortUnitName(LUnit), LExtra);
    Exit;
  end;

  if SameText(AToolName, 'GetMethodBody') then
  begin
    LUnit := _FirstNonEmpty(AObj, ['UnitName']);
    LExtra := _FirstNonEmpty(AObj, ['MethodName']);
    Result := _JoinDot(_ShortUnitName(LUnit), LExtra);
    Exit;
  end;

  if SameText(AToolName, 'GetClassMembers') then
  begin
    LUnit := _FirstNonEmpty(AObj, ['UnitName']);
    LExtra := _FirstNonEmpty(AObj, ['ClassName']);
    Result := _JoinDot(_ShortUnitName(LUnit), LExtra);
    Exit;
  end;

  if SameText(AToolName, 'FindSymbolUsages') then
  begin
    Result := _FirstNonEmpty(AObj, ['Symbol']);
    Exit;
  end;

  if SameText(AToolName, 'GetInheritanceChain') then
  begin
    Result := _FirstNonEmpty(AObj, ['ClassName']);
    Exit;
  end;

  if SameText(AToolName, 'EditUnit') then
  begin
    LUnit := _FirstNonEmpty(AObj, ['unit_path']);
    LExtra := _FirstNonEmpty(AObj, ['method_name', 'method', 'symbol']);
    if LUnit <> '' then
      Result := _JoinDot(_ShortUnitName(LUnit), LExtra);
    Exit;
  end;

  // File / path tools (filename only, no folder)
  if SameText(AToolName, 'ReadUnit') or
     SameText(AToolName, 'ApplyTextEdits') or
     SameText(AToolName, 'DeleteUnit') or
     SameText(AToolName, 'AddUnit') or
     SameText(AToolName, 'OverwriteFile') or
     SameText(AToolName, 'AddUnitToProject') or
     SameText(AToolName, 'CloseFile') or
     SameText(AToolName, 'SetActiveProject') or
     SameText(AToolName, 'AddProjectToGroup') or
     SameText(AToolName, 'RemoveProjectFromGroup') or
     SameText(AToolName, 'AddPackageToProject') or
     SameText(AToolName, 'AddResourceFile') or
     SameText(AToolName, 'GetFileDiff') then
  begin
    LFile := _FirstNonEmpty(AObj, [
      'unit_path', 'file_path', 'FilePath', 'filePath',
      'ProjectPath', 'PackagePath']);
    Result := _FileNameOnly(LFile);
    Exit;
  end;

  // Rename tools (Aefos.MCP.Tools.Rename.pas)
  if SameText(AToolName, 'RenameProject') then
  begin
    Result := _JoinArrow(
      _FirstNonEmpty(AObj, ['oldName']),
      _FirstNonEmpty(AObj, ['newName']));
    Exit;
  end;

  if SameText(AToolName, 'RenameUnit') then
  begin
    Result := _JoinArrow(
      _ShortUnitName(_FirstNonEmpty(AObj, ['unitName'])),
      _ShortUnitName(_FirstNonEmpty(AObj, ['newUnitName'])));
    Exit;
  end;

  if SameText(AToolName, 'MoveUnitToFolder') then
  begin
    Result := _JoinArrow(
      _ShortUnitName(_FirstNonEmpty(AObj, ['unitName'])),
      _FirstNonEmpty(AObj, ['targetFolder']));
    Exit;
  end;

  // Editor tools (Aefos.MCP.Tools.Editor.pas)
  if SameText(AToolName, 'FindInEditor') or
     SameText(AToolName, 'FindInProject') then
  begin
    Result := _FirstNonEmpty(AObj, ['Text']);
    Exit;
  end;

  if SameText(AToolName, 'ReplaceInEditor') then
  begin
    Result := _JoinArrow(
      _FirstNonEmpty(AObj, ['Find']),
      _FirstNonEmpty(AObj, ['Replace']));
    Exit;
  end;

  if SameText(AToolName, 'SetEditorCursorPosition') then
  begin
    LUnit := _FirstNonEmpty(AObj, ['Line']);
    LExtra := _FirstNonEmpty(AObj, ['Col']);
    if (LUnit <> '') and (LExtra <> '') then
      Result := LUnit + ':' + LExtra
    else
      Result := LUnit;
    Exit;
  end;

  if SameText(AToolName, 'InsertCodeAtCursor') then
  begin
    Result := _FirstNonEmpty(AObj, ['Code']);
    Exit;
  end;

  if SameText(AToolName, 'ReplaceEditorSelection') then
  begin
    Result := _FirstNonEmpty(AObj, ['NewText']);
    Exit;
  end;

  if SameText(AToolName, 'SetEditorFullContent') or
     SameText(AToolName, 'SetDPRContent') then
  begin
    Result := _FirstNonEmpty(AObj, ['Source']);
    Exit;
  end;

  if SameText(AToolName, 'SendKeystroke') then
  begin
    Result := _FirstNonEmpty(AObj, ['Keys']);
    Exit;
  end;

  // Project / Build / Packages / DPR / IDE / ProjectText / Scaffold / Skills / Audit / ChatInspector
  if SameText(AToolName, 'SetActiveProjectPlatform') then
  begin
    Result := _FirstNonEmpty(AObj, ['Platform']);
    Exit;
  end;

  if SameText(AToolName, 'SetActiveConfiguration') then
  begin
    Result := _FirstNonEmpty(AObj, ['ConfigName']);
    Exit;
  end;

  if SameText(AToolName, 'SetProjectDescription') then
  begin
    Result := _FirstNonEmpty(AObj, ['Description']);
    Exit;
  end;

  if SameText(AToolName, 'SetProjectOutputDir') or
     SameText(AToolName, 'SetDCUOutputDir') then
  begin
    Result := _FirstNonEmpty(AObj, ['Dir']);
    Exit;
  end;

  if SameText(AToolName, 'AddToSearchPath') or
     SameText(AToolName, 'AddToLibraryPath') then
  begin
    Result := _FirstNonEmpty(AObj, ['Path']);
    Exit;
  end;

  if SameText(AToolName, 'AddConditionalDefine') or
     SameText(AToolName, 'RemoveConditionalDefine') then
  begin
    Result := _FirstNonEmpty(AObj, ['Define']);
    Exit;
  end;

  if SameText(AToolName, 'RunBuild') then
  begin
    Result := _FirstNonEmpty(AObj, ['mode']);
    Exit;
  end;

  if SameText(AToolName, 'GetBuildStatus') then
  begin
    Result := _FirstNonEmpty(AObj, ['build_id']);
    Exit;
  end;

  if SameText(AToolName, 'RenameDPR') then
  begin
    Result := _FirstNonEmpty(AObj, ['NewName']);
    Exit;
  end;

  if SameText(AToolName, 'SetMainForm') then
  begin
    Result := _FirstNonEmpty(AObj, ['FormClass']);
    Exit;
  end;

  if SameText(AToolName, 'RemovePackageFromProject') then
  begin
    Result := _FirstNonEmpty(AObj, ['PackageName']);
    Exit;
  end;

  if SameText(AToolName, 'ShowMessage') then
  begin
    Result := _FirstNonEmpty(AObj, ['Text']);
    Exit;
  end;

  if SameText(AToolName, 'ExecuteIDEAction') then
  begin
    Result := _FirstNonEmpty(AObj, ['ActionName']);
    Exit;
  end;

  if SameText(AToolName, 'ListIDEActions') then
  begin
    Result := _FirstNonEmpty(AObj, ['filter']);
    Exit;
  end;

  if SameText(AToolName, 'RunExternalTool') then
  begin
    Result := _FirstNonEmpty(AObj, ['ToolName', 'Argv']);
    Exit;
  end;

  if SameText(AToolName, 'ReplaceInProject') then
  begin
    Result := _JoinArrow(
      _FirstNonEmpty(AObj, ['find']),
      _FirstNonEmpty(AObj, ['replace']));
    Exit;
  end;

  if SameText(AToolName, 'FixEncoding') then
  begin
    Result := _FirstNonEmpty(AObj, ['mask', 'encoding']);
    if Result = '' then
      Result := _FileNameOnly(_FirstNonEmpty(AObj, ['root']));
    Exit;
  end;

  if SameText(AToolName, 'CreateProjectFromTemplate') then
  begin
    Result := _JoinArrow(
      _FirstNonEmpty(AObj, ['template_id']),
      _FileNameOnly(_FirstNonEmpty(AObj, ['target_dir'])));
    Exit;
  end;

  if SameText(AToolName, 'ReadSkill') then
  begin
    Result := _FirstNonEmpty(AObj, ['name']);
    if Result = '' then
      Result := _FileNameOnly(_FirstNonEmpty(AObj, ['file', 'path']));
    Exit;
  end;

  if SameText(AToolName, 'QueryAuditLog') then
  begin
    Result := _FirstNonEmpty(AObj, ['tool', 'status', 'session_id']);
    Exit;
  end;

  if SameText(AToolName, 'EvalChatPanelScript') then
  begin
    Result := _FirstNonEmpty(AObj, ['script']);
    Exit;
  end;
end;

function SummarizeToolTarget(const AToolName, AArgumentsJson: string): string;
var
  LVal: TJSONValue;
  LObj: TJSONObject;
  LUnit, LComp, LProp, LClass, LFile: string;
  LPair: TJSONPair;
begin
  Result := '';
  if Trim(AArgumentsJson) = '' then
    Exit;
  LVal := nil;
  try
    LVal := TJSONObject.ParseJSONValue(AArgumentsJson);
  except
    LVal := nil;
  end;
  try
    if not (LVal is TJSONObject) then
      Exit;
    LObj := TJSONObject(LVal);

    // Known MCP tools mapped from their exact InputSchema parameter names.
    Result := _SummarizeKnownTool(AToolName, LObj);

    // Generic fallback for unknown / addon tools:
    // 1. SetComponentProperty-like shape: unit · component.property
    if Result = '' then
    begin
      LProp := _FirstNonEmpty(LObj, ['property_name', 'property', 'prop']);
      LComp := _FirstNonEmpty(LObj, ['component_name', 'component', 'control_name']);
      LUnit := _FirstNonEmpty(LObj, ['unit_name', 'form_name', 'unit_path', 'unit']);
      if (LComp <> '') and (LProp <> '') then
      begin
        if LUnit <> '' then
          Result := _ShortUnitName(LUnit) + ' ' + #$00B7 + ' ' + LComp + '.' + LProp
        else
          Result := LComp + '.' + LProp;
      end
      else
      begin
        // 2. AddComponent-like shape: TClass -> name
        LClass := _FirstNonEmpty(LObj, ['component_class', 'class_name', 'component_type', 'type']);
        if LComp = '' then
          LComp := _FirstNonEmpty(LObj, ['name']);
        if (LClass <> '') and (LComp <> '') then
          Result := LClass + ' ' + #$2192 + ' ' + LComp;
      end;
    end;

    // 3. File / path / unit tools
    if Result = '' then
    begin
      LFile := _FirstNonEmpty(LObj, [
        'unit_path', 'file_path', 'path', 'filename', 'file',
        'project_path', 'unit_name', 'unit', 'target']);
      if LFile <> '' then
      begin
        Result := ExtractFileName(LFile);
        if Result = '' then
          Result := LFile;
      end;
    end;

    // 4. Other named targets
    if Result = '' then
      Result := _FirstNonEmpty(LObj, [
        'symbol', 'query', 'pattern', 'command', 'title', 'name', 'uri', 'url']);

    // 5. Fallback: first non-empty string property value
    if Result = '' then
    begin
      for LPair in LObj do
        if LPair.JsonValue is TJSONString then
        begin
          Result := Trim(TJSONString(LPair.JsonValue).Value);
          if Result <> '' then
            Break;
        end;
    end;
  finally
    LVal.Free;
  end;
  Result := _CutAt(_CollapseSingleLine(Result), TOOL_LINE_TARGET_MAX, '...');
end;

function TruncateToolDetail(const AText: string): string;
begin
  Result := _CutAt(AText, TOOL_LINE_DETAIL_MAX, '... (truncated)');
end;

function ToolLineJsonEscape(const AText: string): string;
var
  LIdx: Integer;
  LCh: Char;
  LSB: TStringBuilder;
begin
  LSB := TStringBuilder.Create(Length(AText) + 16);
  try
    for LIdx := 1 to Length(AText) do
    begin
      LCh := AText[LIdx];
      case LCh of
        '"':  LSB.Append('\"');
        '\':  LSB.Append('\\');
        #8:   LSB.Append('\b');
        #9:   LSB.Append('\t');
        #10:  LSB.Append('\n');
        #12:  LSB.Append('\f');
        #13:  LSB.Append('\r');
        '<':  LSB.Append('\u003c');
        '>':  LSB.Append('\u003e');
      else
        if Ord(LCh) < 32 then
          LSB.Append('\u' + IntToHex(Ord(LCh), 4))
        else
          LSB.Append(string(LCh));
      end;
    end;
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function BuildToolCallLineJson(const ACallId: string; const AStarted: Boolean;
  const AToolName, AArgumentsJson: string;
  const AOutcome: TMCPToolCallOutcome; const ADurationMs: Int64;
  const AReturnedText: string): string;
var
  LPhase, LTarget, LKind, LLabel, LSent, LReturned: string;
  LMs: Int64;
  LSB: TStringBuilder;
begin
  if AStarted then
  begin
    LPhase := 'start';
    LKind := '';
    LLabel := '';
    LMs := 0;
    LReturned := '';
  end
  else
  begin
    LPhase := 'end';
    LKind := ToolOutcomeKind(AOutcome);
    LLabel := ToolOutcomeLabel(AOutcome, AReturnedText);
    if ADurationMs < 0 then
      LMs := 0
    else
      LMs := ADurationMs;
    LReturned := TruncateToolDetail(AReturnedText);
  end;
  LTarget := SummarizeToolTarget(AToolName, AArgumentsJson);
  LSent := TruncateToolDetail(AArgumentsJson);

  LSB := TStringBuilder.Create(256);
  try
    LSB.Append('{"id":"');
    LSB.Append(ToolLineJsonEscape(ACallId));
    LSB.Append('","phase":"');
    LSB.Append(LPhase);
    LSB.Append('","tool":"');
    LSB.Append(ToolLineJsonEscape(AToolName));
    LSB.Append('","target":"');
    LSB.Append(ToolLineJsonEscape(LTarget));
    LSB.Append('","kind":"');
    LSB.Append(ToolLineJsonEscape(LKind));
    LSB.Append('","label":"');
    LSB.Append(ToolLineJsonEscape(LLabel));
    LSB.Append('","ms":');
    LSB.Append(IntToStr(LMs));
    LSB.Append(',"sent":"');
    LSB.Append(ToolLineJsonEscape(LSent));
    LSB.Append('","returned":"');
    LSB.Append(ToolLineJsonEscape(LReturned));
    LSB.Append('"}');
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

end.
