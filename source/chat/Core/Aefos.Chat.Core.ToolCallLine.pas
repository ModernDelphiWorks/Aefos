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
  LBase: string;
begin
  LBase := ExtractFileName(Trim(AValue));
  if LBase = '' then
    LBase := Trim(AValue);
  Result := ChangeFileExt(LBase, '');
  if Result = '' then
    Result := LBase;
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

    // 1. SetComponentProperty-like shape: unit · component.property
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
