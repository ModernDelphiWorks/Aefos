unit Aefos.Chat.Core.FormChanges;

{$IFDEF FPC}{$mode delphiunicode}{$H+}{$ENDIF}

{
  Pure Form Changes model: text DFM parser, component/property diff,
  line diff, and per-turn state machine with JSON serialization.

  Compiles on both Delphi (12/13) and FPC. No ToolsAPI, no VCL/LCL, no I/O.
  Pure ASCII, no inline variable declarations.
}

interface

uses
  {$IFDEF FPC}
  SysUtils,
  Classes;
  {$ELSE}
  System.SysUtils,
  System.Classes;
  {$ENDIF}

const
  FORM_CHANGES_MAX_ENTRIES = 200;
  FORM_CHANGES_MAX_DIFF_LINES = 400;
  FORM_CHANGES_MAX_VALUE_LEN = 60;
  FORM_CHANGES_MAX_CARDS = 20;

type
  TDfmProperty = record
    Name: string;
    Value: string;
    IsOpaque: Boolean; // True for {...} binary, (...) lists, <...> collections
  end;

  TDfmComponent = record
    Name: string;
    ClassName: string;
    ParentName: string;
    Properties: TArray<TDfmProperty>;
  end;

  TDfmParseResult = record
    Ok: Boolean;
    Reason: string;
    Components: TArray<TDfmComponent>;
  end;

  TFormChangeKind = (
    fckAdded,
    fckRemoved,
    fckClassChanged,
    fckParentChanged,
    fckGeometryChanged,
    fckPropAdded,
    fckPropRemoved,
    fckPropChanged
  );

  TFormChangeEntry = record
    ComponentName: string;
    Kind: TFormChangeKind;
    LabelText: string;
    BeforeValue: string;
    AfterValue: string;
    IsOpaque: Boolean;
  end;

  TFormDiffResult = record
    Comparable: Boolean;
    Reason: string;
    TotalCount: Integer;
    MoreCount: Integer;
    Entries: TArray<TFormChangeEntry>;
    DiffLines: TArray<string>;
    DiffTruncated: Boolean;
  end;

  TFormBeforeNote = record
    FormId: string;
    Title: string;
    DfmBefore: string;
    ImageIdBefore: string;
    Finished: Boolean;
  end;

  TFormChangeActionKind = (
    fcaUndo,
    fcaRedo
  );

  TFormChangeDecisionStatus = (
    fcdsWrite,
    fcdsChanged,
    fcdsError
  );

  TFormSourceFileSnapshot = record
    FileName: string;
    BeforeText: string;
    AfterText: string;
  end;

  TFormSourceFileWrite = record
    FileName: string;
    Text: string;
  end;

  TFormChangeSnapshot = record
    CardId: string;
    ModuleFileName: string;
    SourceFiles: TArray<TFormSourceFileSnapshot>;
    DfmBefore: string;
    DfmAfter: string;
  end;

  TFormChangeDecision = record
    Status: TFormChangeDecisionStatus;
    TargetSourceFiles: TArray<TFormSourceFileWrite>;
    TargetDfm: string;
    ErrorMessage: string;
  end;

  TAefosFormChangeCardStore = class sealed
  private
    FMaxCards: Integer;
    FItems: TArray<TFormChangeSnapshot>;
  public
    constructor Create(const AMaxCards: Integer = FORM_CHANGES_MAX_CARDS);
    procedure Add(const ASnapshot: TFormChangeSnapshot);
    function TryFind(const ACardId: string;
      out ASnapshot: TFormChangeSnapshot): Boolean;
    procedure Clear;
    function Count: Integer;
  end;

  TAefosFormChangesTurn = class sealed
  private
    FActive: Boolean;
    FTurnSeq: Integer;
    FNotes: TArray<TFormBeforeNote>;
    FLastCardId: string;
    FLastDfmBefore: string;
    function _FindNoteIndex(const AFormId: string): Integer;
  public
    constructor Create;
    procedure BeginTurn;
    procedure EndTurn;
    function HasNote(const AFormId: string): Boolean;
    procedure NoteBefore(const AFormId, ATitle, ADfm, AImageId: string);
    function Forms: TArray<string>;
    function Finish(const AFormId, ADfmAfter, AImageIdAfter: string): string;
    property Active: Boolean read FActive;
    property LastCardId: string read FLastCardId;
    property LastDfmBefore: string read FLastDfmBefore;
  end;

function ParseTextDfm(const ADfmText: string): TDfmParseResult;
function DiffTextDfms(const ABeforeDfm, ANewDfm: string): TFormDiffResult;
function BuildDfmLineDiff(const AOldText, ANewText: string;
  out ATruncated: Boolean): TArray<string>;
function JsonEscapeString(const AText: string): string;
function NormalizeFormText(const AText: string): string;
function DecideFormChangeAction(const AAction: TFormChangeActionKind;
  const AForced: Boolean; const ACurrentSources: TArray<string>;
  const ACurrentDfm: string;
  const ASnapshot: TFormChangeSnapshot): TFormChangeDecision;
function DecideFormChangeForCard(const AStore: TAefosFormChangeCardStore;
  const ACardId: string; const AAction: TFormChangeActionKind;
  const AForced: Boolean; const ACurrentSources: TArray<string>;
  const ACurrentDfm: string;
  out ASnapshot: TFormChangeSnapshot): TFormChangeDecision;
function BuildFormChangeResultJson(const ACardId, AAction, AStatus,
  AMessage: string): string;
function TryParseFormChangeMessage(const AMessage: string;
  out AAction: TFormChangeActionKind; out AForced: Boolean;
  out ACardId: string): Boolean;

implementation

type
  TComponentBuild = record
    Name: string;
    ClassName: string;
    ParentName: string;
    Properties: TArray<TDfmProperty>;
    PropCount: Integer;
  end;

function _MinInt(const A, B: Integer): Integer;
begin
  if A < B then
    Result := A
  else
    Result := B;
end;

function _MaxInt(const A, B: Integer): Integer;
begin
  if A > B then
    Result := A
  else
    Result := B;
end;

function JsonEscapeString(const AText: string): string;
var
  LSB: TStringBuilder;
  LIdx: Integer;
  LCh: Char;
begin
  LSB := TStringBuilder.Create(Length(AText) + 16);
  try
    for LIdx := 1 to Length(AText) do
    begin
      LCh := AText[LIdx];
      case LCh of
        '\': LSB.Append('\\');
        '"': LSB.Append('\"');
        #8:  LSB.Append('\b');
        #9:  LSB.Append('\t');
        #10: LSB.Append('\n');
        #12: LSB.Append('\f');
        #13: LSB.Append('\r');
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

function _TruncateValue(const AValue: string): string;
var
  LSingleLine: string;
begin
  LSingleLine := StringReplace(AValue, #13#10, ' ', [rfReplaceAll]);
  LSingleLine := StringReplace(LSingleLine, #13, ' ', [rfReplaceAll]);
  LSingleLine := StringReplace(LSingleLine, #10, ' ', [rfReplaceAll]);
  LSingleLine := Trim(LSingleLine);
  if Length(LSingleLine) > FORM_CHANGES_MAX_VALUE_LEN then
    Result := Copy(LSingleLine, 1, FORM_CHANGES_MAX_VALUE_LEN - 3) + '...'
  else
    Result := LSingleLine;
end;

function _IsIdentChar(const ACh: Char): Boolean;
begin
  Result := ((ACh >= 'A') and (ACh <= 'Z'))
    or ((ACh >= 'a') and (ACh <= 'z'))
    or ((ACh >= '0') and (ACh <= '9'))
    or (ACh = '_') or (ACh = '.');
end;

function _IsSpaceChar(const ACh: Char): Boolean;
begin
  Result := (ACh = ' ') or (ACh = #9) or (ACh = #13) or (ACh = #10);
end;

function ParseTextDfm(const ADfmText: string): TDfmParseResult;
var
  LLen: Integer;
  LPos: Integer;
  LComps: TArray<TComponentBuild>;
  LCompCount: Integer;
  LStack: TArray<Integer>;
  LStackTop: Integer;

  procedure SkipSpacesAndNewlines;
  begin
    while (LPos <= LLen) and _IsSpaceChar(ADfmText[LPos]) do
      Inc(LPos);
  end;

  procedure SkipHorizontalSpaces;
  begin
    while (LPos <= LLen) and ((ADfmText[LPos] = ' ') or (ADfmText[LPos] = #9)) do
      Inc(LPos);
  end;

  function ReadWord: string;
  var
    LStart: Integer;
  begin
    LStart := LPos;
    while (LPos <= LLen) and _IsIdentChar(ADfmText[LPos]) do
      Inc(LPos);
    Result := Copy(ADfmText, LStart, LPos - LStart);
  end;

  function ReadToEol: string;
  var
    LStart: Integer;
  begin
    LStart := LPos;
    while (LPos <= LLen) and (ADfmText[LPos] <> #13) and (ADfmText[LPos] <> #10) do
      Inc(LPos);
    Result := Copy(ADfmText, LStart, LPos - LStart);
  end;

  function ScanQuotedString: Boolean;
  begin
    // Assumes ADfmText[LPos] = ''''
    Inc(LPos);
    while LPos <= LLen do
    begin
      if (ADfmText[LPos] = #13) or (ADfmText[LPos] = #10) then
        Exit(False); // unterminated string at EOL
      if ADfmText[LPos] = '''' then
      begin
        Inc(LPos);
        if (LPos <= LLen) and (ADfmText[LPos] = '''') then
          Inc(LPos) // escaped quote ''
        else
          Exit(True);
      end
      else
        Inc(LPos);
    end;
    Result := False;
  end;

  function ScanDelimited(const AOpen, AClose: Char;
    const AAllowStrings: Boolean): Boolean;
  var
    LDepth: Integer;
  begin
    // Assumes ADfmText[LPos] = AOpen
    LDepth := 1;
    Inc(LPos);
    while LPos <= LLen do
    begin
      if AAllowStrings and (ADfmText[LPos] = '''') then
      begin
        if not ScanQuotedString then
          Exit(False);
        Continue;
      end;
      if ADfmText[LPos] = AOpen then
        Inc(LDepth)
      else if ADfmText[LPos] = AClose then
      begin
        Dec(LDepth);
        if LDepth = 0 then
        begin
          Inc(LPos);
          Exit(True);
        end;
      end;
      Inc(LPos);
    end;
    Result := False;
  end;

  function ScanScalarOrPlusValue(out AValue: string;
    out AIsOpaque: Boolean): Boolean;
  var
    LSB: TStringBuilder;
    LLineStart: Integer;
    LStartPos: Integer;
    LLineText: string;
    LTrimmed: string;
    LContinued: Boolean;
    LLineCount: Integer;
  begin
    AIsOpaque := False;
    LSB := TStringBuilder.Create;
    try
      LLineCount := 0;
      repeat
        SkipHorizontalSpaces;
        if LPos > LLen then
          Exit(False);
        // Check if value starts with (, {, or <
        if (LLineCount = 0) and (ADfmText[LPos] = '(') then
        begin
          AIsOpaque := True;
          LStartPos := LPos;
          if not ScanDelimited('(', ')', True) then
            Exit(False);
          AValue := StringReplace(Copy(ADfmText, LStartPos, LPos - LStartPos),
            #13#10, #10, [rfReplaceAll]);
          AValue := StringReplace(AValue, #13, #10, [rfReplaceAll]);
          Exit(True);
        end;
        if (LLineCount = 0) and (ADfmText[LPos] = '{') then
        begin
          AIsOpaque := True;
          LStartPos := LPos;
          if not ScanDelimited('{', '}', False) then
            Exit(False);
          AValue := StringReplace(Copy(ADfmText, LStartPos, LPos - LStartPos),
            #13#10, #10, [rfReplaceAll]);
          AValue := StringReplace(AValue, #13, #10, [rfReplaceAll]);
          Exit(True);
        end;
        if (LLineCount = 0) and (ADfmText[LPos] = '<') then
        begin
          AIsOpaque := True;
          LStartPos := LPos;
          if not ScanDelimited('<', '>', True) then
            Exit(False);
          AValue := StringReplace(Copy(ADfmText, LStartPos, LPos - LStartPos),
            #13#10, #10, [rfReplaceAll]);
          AValue := StringReplace(AValue, #13, #10, [rfReplaceAll]);
          Exit(True);
        end;
        if (ADfmText[LPos] = #13) or (ADfmText[LPos] = #10) then
        begin
          // Value continues on the next line (e.g. "Prop =\r\n  '...'")
          if LLineCount = 0 then
          begin
            SkipSpacesAndNewlines;
            Continue;
          end;
          Exit(False);
        end;

        LLineStart := LPos;
        while (LPos <= LLen) and (ADfmText[LPos] <> #13) and (ADfmText[LPos] <> #10) do
        begin
          if ADfmText[LPos] = '''' then
          begin
            if not ScanQuotedString then
              Exit(False);
          end
          else
            Inc(LPos);
        end;
        LLineText := Copy(ADfmText, LLineStart, LPos - LLineStart);
        LTrimmed := TrimRight(LLineText);
        if LSB.Length > 0 then
          LSB.Append(' ');
        LSB.Append(Trim(LLineText));
        Inc(LLineCount);

        LContinued := (Length(LTrimmed) > 0) and (LTrimmed[Length(LTrimmed)] = '+');
        if LContinued then
        begin
          // Verify '+' is outside quotes: since we ended at EOL outside quotes,
          // the trailing '+' is outside quotes.
          SkipSpacesAndNewlines;
        end;
      until not LContinued;

      if LLineCount > 1 then
        AIsOpaque := True;
      AValue := LSB.ToString;
      Result := True;
    finally
      LSB.Free;
    end;
  end;

  procedure PushComponent(const AName, AClassName: string);
  var
    LParentName: string;
    LIdx: Integer;
  begin
    LParentName := '';
    if LStackTop >= 0 then
      LParentName := LComps[LStack[LStackTop]].Name;
    if LCompCount >= Length(LComps) then
      SetLength(LComps, _MaxInt(16, Length(LComps) * 2));
    LIdx := LCompCount;
    Inc(LCompCount);
    LComps[LIdx].Name := AName;
    LComps[LIdx].ClassName := AClassName;
    LComps[LIdx].ParentName := LParentName;
    SetLength(LComps[LIdx].Properties, 0);
    LComps[LIdx].PropCount := 0;

    Inc(LStackTop);
    if LStackTop >= Length(LStack) then
      SetLength(LStack, _MaxInt(16, Length(LStack) * 2));
    LStack[LStackTop] := LIdx;
  end;

  procedure AddProperty(const ACompIdx: Integer; const AName, AValue: string;
    const AIsOpaque: Boolean);
  var
    LPIdx: Integer;
  begin
    LPIdx := LComps[ACompIdx].PropCount;
    if LPIdx >= Length(LComps[ACompIdx].Properties) then
      SetLength(LComps[ACompIdx].Properties,
        _MaxInt(8, Length(LComps[ACompIdx].Properties) * 2));
    LComps[ACompIdx].Properties[LPIdx].Name := AName;
    LComps[ACompIdx].Properties[LPIdx].Value := AValue;
    LComps[ACompIdx].Properties[LPIdx].IsOpaque := AIsOpaque;
    Inc(LComps[ACompIdx].PropCount);
  end;

  function ParseObjectHeader(out AName, AClass: string): Boolean;
  var
    LRaw, LLeft, LRight: string;
    LColon, LBracket: Integer;
  begin
    SkipHorizontalSpaces;
    LRaw := Trim(ReadToEol);
    if LRaw = '' then
      Exit(False);
    LColon := Pos(':', LRaw);
    if LColon > 0 then
    begin
      LLeft := Trim(Copy(LRaw, 1, LColon - 1));
      LRight := Trim(Copy(LRaw, LColon + 1, MaxInt));
      LBracket := Pos('[', LRight);
      if LBracket > 0 then
        LRight := Trim(Copy(LRight, 1, LBracket - 1));
      AName := LLeft;
      AClass := LRight;
      Result := AClass <> '';
    end
    else
    begin
      AName := '';
      AClass := LRaw;
      LBracket := Pos('[', AClass);
      if LBracket > 0 then
        AClass := Trim(Copy(AClass, 1, LBracket - 1));
      Result := AClass <> '';
    end;
  end;

var
  LWord, LCompName, LCompClass, LPropVal: string;
  LOpaque: Boolean;
  LIdx: Integer;
begin
  Result.Ok := False;
  Result.Reason := 'not comparable';
  SetLength(Result.Components, 0);

  if Trim(ADfmText) = '' then
    Exit;

  // Reject binary DFM (TPF0) immediately.
  if (Length(ADfmText) >= 4) and (Copy(ADfmText, 1, 4) = 'TPF0') then
    Exit;

  LLen := Length(ADfmText);
  LPos := 1;
  LCompCount := 0;
  LStackTop := -1;
  SetLength(LComps, 0);
  SetLength(LStack, 0);

  while LPos <= LLen do
  begin
    SkipSpacesAndNewlines;
    if LPos > LLen then
      Break;

    LWord := ReadWord;
    if LWord = '' then
      Exit;

    if SameText(LWord, 'object') or SameText(LWord, 'inherited')
      or SameText(LWord, 'inline') then
    begin
      if not ParseObjectHeader(LCompName, LCompClass) then
        Exit;
      PushComponent(LCompName, LCompClass);
    end
    else if SameText(LWord, 'end') then
    begin
      SkipHorizontalSpaces;
      if (LPos <= LLen) and (ADfmText[LPos] <> #13) and (ADfmText[LPos] <> #10) then
        Exit;
      if LStackTop < 0 then
        Exit;
      Dec(LStackTop);
    end
    else
    begin
      if LStackTop < 0 then
        Exit;
      SkipHorizontalSpaces;
      if (LPos > LLen) or (ADfmText[LPos] <> '=') then
        Exit;
      Inc(LPos); // consume '='
      if not ScanScalarOrPlusValue(LPropVal, LOpaque) then
        Exit;
      AddProperty(LStack[LStackTop], LWord, LPropVal, LOpaque);
    end;
  end;

  if (LStackTop <> -1) or (LCompCount = 0) then
    Exit;

  SetLength(Result.Components, LCompCount);
  for LIdx := 0 to LCompCount - 1 do
  begin
    Result.Components[LIdx].Name := LComps[LIdx].Name;
    Result.Components[LIdx].ClassName := LComps[LIdx].ClassName;
    Result.Components[LIdx].ParentName := LComps[LIdx].ParentName;
    SetLength(LComps[LIdx].Properties, LComps[LIdx].PropCount);
    Result.Components[LIdx].Properties := LComps[LIdx].Properties;
  end;
  Result.Ok := True;
  Result.Reason := '';
end;

function _IsGeometryProp(const AName: string): Boolean;
begin
  Result := SameText(AName, 'Left') or SameText(AName, 'Top')
    or SameText(AName, 'Width') or SameText(AName, 'Height');
end;

function _FindProp(const AComp: TDfmComponent; const AName: string;
  out AProp: TDfmProperty): Boolean;
var
  LIdx: Integer;
begin
  for LIdx := 0 to High(AComp.Properties) do
    if SameText(AComp.Properties[LIdx].Name, AName) then
    begin
      AProp := AComp.Properties[LIdx];
      Exit(True);
    end;
  Result := False;
end;

function _FindCompByName(const AComps: TArray<TDfmComponent>;
  const AName: string; out AComp: TDfmComponent): Boolean;
var
  LIdx: Integer;
begin
  if AName = '' then
    Exit(False);
  for LIdx := 0 to High(AComps) do
    if SameText(AComps[LIdx].Name, AName) then
    begin
      AComp := AComps[LIdx];
      Exit(True);
    end;
  Result := False;
end;

function _FormatGeomSummary(const AProps: array of string;
  const AHasBefore: array of Boolean;
  const ABeforeVals: array of string;
  const AHasAfter: array of Boolean;
  const AAfterVals: array of string;
  out ABeforeOut, AAfterOut: string): Boolean;
var
  LIdx: Integer;
  LBef, LAft: TStringBuilder;
  LAny: Boolean;
begin
  LAny := False;
  LBef := TStringBuilder.Create;
  LAft := TStringBuilder.Create;
  try
    for LIdx := 0 to High(AProps) do
    begin
      if (AHasBefore[LIdx] <> AHasAfter[LIdx]) or
         (AHasBefore[LIdx] and (ABeforeVals[LIdx] <> AAfterVals[LIdx])) then
      begin
        LAny := True;
        if LBef.Length > 0 then
          LBef.Append(', ');
        if LAft.Length > 0 then
          LAft.Append(', ');
        if AHasBefore[LIdx] then
          LBef.Append(AProps[LIdx] + ' ' + ABeforeVals[LIdx])
        else
          LBef.Append(AProps[LIdx] + ' (none)');
        if AHasAfter[LIdx] then
          LAft.Append(AProps[LIdx] + ' ' + AAfterVals[LIdx])
        else
          LAft.Append(AProps[LIdx] + ' (none)');
      end;
    end;
    ABeforeOut := _TruncateValue(LBef.ToString);
    AAfterOut := _TruncateValue(LAft.ToString);
    Result := LAny;
  finally
    LBef.Free;
    LAft.Free;
  end;
end;

function _SplitNormalizedLines(const AText: string): TArray<string>;
var
  LNorm: string;
  LCount, LStart, LIdx: Integer;
begin
  if AText = '' then
    Exit(nil);
  LNorm := StringReplace(AText, #13#10, #10, [rfReplaceAll]);
  LNorm := StringReplace(LNorm, #13, #10, [rfReplaceAll]);
  // A plain loop, not string.Split: FPC 3.2.2 has no string helper here.
  SetLength(Result, 0);
  LCount := 0;
  LStart := 1;
  for LIdx := 1 to Length(LNorm) + 1 do
    if (LIdx > Length(LNorm)) or (LNorm[LIdx] = #10) then
    begin
      SetLength(Result, LCount + 1);
      Result[LCount] := Copy(LNorm, LStart, LIdx - LStart);
      Inc(LCount);
      LStart := LIdx + 1;
    end;
  if (LCount > 0) and (Result[LCount - 1] = '') then
    SetLength(Result, LCount - 1);
end;

function BuildDfmLineDiff(const AOldText, ANewText: string;
  out ATruncated: Boolean): TArray<string>;
var
  LOld, LNew: TArray<string>;
  LOldLen, LNewLen, LPrefix, LSuffix, LMidOld, LMidNew: Integer;
  LDp: array of array of Integer;
  LI, LJ, LOutLen: Integer;
  LRawOps: TArray<string>;
  LRawCount: Integer;
  LEmit: TArray<Boolean>;
  LStart, LEnd, LK: Integer;

  procedure AddLine(const ALine: string);
  begin
    if LRawCount >= Length(LRawOps) then
      SetLength(LRawOps, _MaxInt(32, Length(LRawOps) * 2));
    LRawOps[LRawCount] := ALine;
    Inc(LRawCount);
  end;

  procedure Backtrack(const AI, AJ: Integer);
  begin
    if (AI > 0) and (AJ > 0) and (LOld[LPrefix + AI - 1] = LNew[LPrefix + AJ - 1]) then
    begin
      Backtrack(AI - 1, AJ - 1);
      AddLine(' ' + LOld[LPrefix + AI - 1]);
    end
    else if (AJ > 0) and ((AI = 0) or (LDp[AI][AJ - 1] >= LDp[AI - 1][AJ])) then
    begin
      Backtrack(AI, AJ - 1);
      AddLine('+' + LNew[LPrefix + AJ - 1]);
    end
    else if AI > 0 then
    begin
      Backtrack(AI - 1, AJ);
      AddLine('-' + LOld[LPrefix + AI - 1]);
    end;
  end;

begin
  ATruncated := False;
  SetLength(Result, 0);
  LOld := _SplitNormalizedLines(AOldText);
  LNew := _SplitNormalizedLines(ANewText);
  LOldLen := Length(LOld);
  LNewLen := Length(LNew);

  LPrefix := 0;
  while (LPrefix < LOldLen) and (LPrefix < LNewLen)
    and (LOld[LPrefix] = LNew[LPrefix]) do
    Inc(LPrefix);

  LSuffix := 0;
  while (LSuffix < LOldLen - LPrefix) and (LSuffix < LNewLen - LPrefix)
    and (LOld[LOldLen - 1 - LSuffix] = LNew[LNewLen - 1 - LSuffix]) do
    Inc(LSuffix);

  LMidOld := LOldLen - LPrefix - LSuffix;
  LMidNew := LNewLen - LPrefix - LSuffix;
  if (LMidOld = 0) and (LMidNew = 0) then
    Exit;

  LRawCount := 0;
  SetLength(LRawOps, 0);

  for LI := _MaxInt(0, LPrefix - 2) to LPrefix - 1 do
    AddLine(' ' + LOld[LI]);

  if (LMidOld <= 600) and (LMidNew <= 600) then
  begin
    SetLength(LDp, LMidOld + 1, LMidNew + 1);
    for LI := 1 to LMidOld do
      for LJ := 1 to LMidNew do
        if LOld[LPrefix + LI - 1] = LNew[LPrefix + LJ - 1] then
          LDp[LI][LJ] := LDp[LI - 1][LJ - 1] + 1
        else
          LDp[LI][LJ] := _MaxInt(LDp[LI - 1][LJ], LDp[LI][LJ - 1]);
    Backtrack(LMidOld, LMidNew);
  end
  else
  begin
    for LI := 0 to LMidOld - 1 do
      AddLine('-' + LOld[LPrefix + LI]);
    for LJ := 0 to LMidNew - 1 do
      AddLine('+' + LNew[LPrefix + LJ]);
  end;

  for LI := LOldLen - LSuffix to _MinInt(LOldLen - 1, LOldLen - LSuffix + 1) do
    AddLine(' ' + LOld[LI]);

  // Keep only lines within 2 lines of a change
  SetLength(LEmit, LRawCount);
  for LI := 0 to LRawCount - 1 do
    LEmit[LI] := False;
  for LI := 0 to LRawCount - 1 do
    if (Length(LRawOps[LI]) > 0) and ((LRawOps[LI][1] = '-') or (LRawOps[LI][1] = '+')) then
    begin
      LStart := _MaxInt(0, LI - 2);
      LEnd := _MinInt(LRawCount - 1, LI + 2);
      for LK := LStart to LEnd do
        LEmit[LK] := True;
    end;

  LOutLen := 0;
  SetLength(Result, _MinInt(LRawCount, FORM_CHANGES_MAX_DIFF_LINES));
  for LI := 0 to LRawCount - 1 do
  begin
    if not LEmit[LI] then
      Continue;
    if LOutLen >= FORM_CHANGES_MAX_DIFF_LINES then
    begin
      ATruncated := True;
      Break;
    end;
    Result[LOutLen] := LRawOps[LI];
    Inc(LOutLen);
  end;
  SetLength(Result, LOutLen);
end;

function DiffTextDfms(const ABeforeDfm, ANewDfm: string): TFormDiffResult;
const
  CGeomNames: array[0..3] of string = ('Left', 'Top', 'Width', 'Height');
var
  LPBefore, LPAfter: TDfmParseResult;
  LAllEntries: TArray<TFormChangeEntry>;
  LTotal, LCompIdx, LPIdx, LGIdx: Integer;
  LAfterComp, LBeforeComp: TDfmComponent;
  LPropA, LPropB: TDfmProperty;
  LHasB, LHasA: array[0..3] of Boolean;
  LValsB, LValsA: array[0..3] of string;
  LGeomBef, LGeomAft: string;

  procedure AddEntry(const ACompName: string; const AKind: TFormChangeKind;
    const ALabel, ABefore, AAfter: string; const AIsOpaque: Boolean = False);
  begin
    if LTotal >= Length(LAllEntries) then
      SetLength(LAllEntries, _MaxInt(16, Length(LAllEntries) * 2));
    LAllEntries[LTotal].ComponentName := ACompName;
    LAllEntries[LTotal].Kind := AKind;
    LAllEntries[LTotal].LabelText := ALabel;
    LAllEntries[LTotal].BeforeValue := ABefore;
    LAllEntries[LTotal].AfterValue := AAfter;
    LAllEntries[LTotal].IsOpaque := AIsOpaque;
    Inc(LTotal);
  end;

begin
  Result.Comparable := False;
  Result.Reason := '';
  Result.TotalCount := 0;
  Result.MoreCount := 0;
  SetLength(Result.Entries, 0);
  SetLength(Result.DiffLines, 0);
  Result.DiffTruncated := False;

  if ABeforeDfm = ANewDfm then
  begin
    Result.Comparable := True;
    Exit;
  end;

  LPBefore := ParseTextDfm(ABeforeDfm);
  LPAfter := ParseTextDfm(ANewDfm);
  if (not LPBefore.Ok) or (not LPAfter.Ok) then
  begin
    Result.Comparable := False;
    Result.Reason := 'not comparable';
    Result.DiffLines := BuildDfmLineDiff(ABeforeDfm, ANewDfm, Result.DiffTruncated);
    Exit;
  end;

  Result.Comparable := True;
  LTotal := 0;
  SetLength(LAllEntries, 0);

  // Document order of the NEW form
  for LCompIdx := 0 to High(LPAfter.Components) do
  begin
    LAfterComp := LPAfter.Components[LCompIdx];
    if LAfterComp.Name = '' then
      Continue;
    if not _FindCompByName(LPBefore.Components, LAfterComp.Name, LBeforeComp) then
    begin
      AddEntry(LAfterComp.Name, fckAdded, '', '', _TruncateValue(LAfterComp.ClassName));
      Continue;
    end;

    if not SameText(LBeforeComp.ClassName, LAfterComp.ClassName) then
      AddEntry(LAfterComp.Name, fckClassChanged, 'class',
        _TruncateValue(LBeforeComp.ClassName), _TruncateValue(LAfterComp.ClassName));

    if not SameText(LBeforeComp.ParentName, LAfterComp.ParentName) then
      AddEntry(LAfterComp.Name, fckParentChanged, 'parent',
        _TruncateValue(LBeforeComp.ParentName), _TruncateValue(LAfterComp.ParentName));

    for LGIdx := 0 to 3 do
    begin
      LHasB[LGIdx] := _FindProp(LBeforeComp, CGeomNames[LGIdx], LPropB);
      if LHasB[LGIdx] then
        LValsB[LGIdx] := LPropB.Value
      else
        LValsB[LGIdx] := '';
      LHasA[LGIdx] := _FindProp(LAfterComp, CGeomNames[LGIdx], LPropA);
      if LHasA[LGIdx] then
        LValsA[LGIdx] := LPropA.Value
      else
        LValsA[LGIdx] := '';
    end;
    if _FormatGeomSummary(CGeomNames, LHasB, LValsB, LHasA, LValsA,
      LGeomBef, LGeomAft) then
      AddEntry(LAfterComp.Name, fckGeometryChanged, 'geometry', LGeomBef, LGeomAft);

    for LPIdx := 0 to High(LAfterComp.Properties) do
    begin
      LPropA := LAfterComp.Properties[LPIdx];
      if _IsGeometryProp(LPropA.Name) then
        Continue;
      if not _FindProp(LBeforeComp, LPropA.Name, LPropB) then
      begin
        if LPropA.IsOpaque then
          AddEntry(LAfterComp.Name, fckPropAdded, LPropA.Name, '', 'changed', True)
        else
          AddEntry(LAfterComp.Name, fckPropAdded, LPropA.Name, '',
            _TruncateValue(LPropA.Value));
      end
      else if (LPropA.Value <> LPropB.Value) or (LPropA.IsOpaque <> LPropB.IsOpaque) then
      begin
        if LPropA.IsOpaque or LPropB.IsOpaque then
          AddEntry(LAfterComp.Name, fckPropChanged, LPropA.Name, '', 'changed', True)
        else
          AddEntry(LAfterComp.Name, fckPropChanged, LPropA.Name,
            _TruncateValue(LPropB.Value), _TruncateValue(LPropA.Value));
      end;
    end;

    for LPIdx := 0 to High(LBeforeComp.Properties) do
    begin
      LPropB := LBeforeComp.Properties[LPIdx];
      if _IsGeometryProp(LPropB.Name) then
        Continue;
      if not _FindProp(LAfterComp, LPropB.Name, LPropA) then
      begin
        if LPropB.IsOpaque then
          AddEntry(LAfterComp.Name, fckPropRemoved, LPropB.Name, 'changed', '', True)
        else
          AddEntry(LAfterComp.Name, fckPropRemoved, LPropB.Name,
            _TruncateValue(LPropB.Value), '');
      end;
    end;
  end;

  // Removed components last (in document order of the OLD form)
  for LCompIdx := 0 to High(LPBefore.Components) do
  begin
    LBeforeComp := LPBefore.Components[LCompIdx];
    if LBeforeComp.Name = '' then
      Continue;
    if not _FindCompByName(LPAfter.Components, LBeforeComp.Name, LAfterComp) then
      AddEntry(LBeforeComp.Name, fckRemoved, '', _TruncateValue(LBeforeComp.ClassName), '');
  end;

  Result.TotalCount := LTotal;
  if LTotal > FORM_CHANGES_MAX_ENTRIES then
  begin
    Result.MoreCount := LTotal - FORM_CHANGES_MAX_ENTRIES;
    SetLength(Result.Entries, FORM_CHANGES_MAX_ENTRIES);
    for LPIdx := 0 to FORM_CHANGES_MAX_ENTRIES - 1 do
      Result.Entries[LPIdx] := LAllEntries[LPIdx];
  end
  else
  begin
    Result.MoreCount := 0;
    SetLength(Result.Entries, LTotal);
    for LPIdx := 0 to LTotal - 1 do
      Result.Entries[LPIdx] := LAllEntries[LPIdx];
  end;

  Result.DiffLines := BuildDfmLineDiff(ABeforeDfm, ANewDfm, Result.DiffTruncated);
end;

function _KindToken(const AKind: TFormChangeKind): string;
begin
  case AKind of
    fckAdded:           Result := 'added';
    fckRemoved:         Result := 'removed';
    fckClassChanged:    Result := 'class';
    fckParentChanged:   Result := 'parent';
    fckGeometryChanged: Result := 'geometry';
    fckPropAdded:       Result := 'prop-added';
    fckPropRemoved:     Result := 'prop-removed';
  else
    Result := 'prop-changed';
  end;
end;

{ TAefosFormChangesTurn }

constructor TAefosFormChangesTurn.Create;
begin
  inherited Create;
  FActive := False;
  FTurnSeq := 0;
  FLastCardId := '';
  FLastDfmBefore := '';
  SetLength(FNotes, 0);
end;

procedure TAefosFormChangesTurn.BeginTurn;
begin
  Inc(FTurnSeq);
  FActive := True;
  FLastCardId := '';
  FLastDfmBefore := '';
  SetLength(FNotes, 0);
end;

procedure TAefosFormChangesTurn.EndTurn;
begin
  FActive := False;
  FLastCardId := '';
  FLastDfmBefore := '';
  SetLength(FNotes, 0);
end;

function TAefosFormChangesTurn._FindNoteIndex(const AFormId: string): Integer;
var
  LIdx: Integer;
begin
  for LIdx := 0 to High(FNotes) do
    if SameText(FNotes[LIdx].FormId, AFormId) then
      Exit(LIdx);
  Result := -1;
end;

function TAefosFormChangesTurn.HasNote(const AFormId: string): Boolean;
begin
  Result := FActive and (Trim(AFormId) <> '') and (_FindNoteIndex(AFormId) >= 0);
end;

procedure TAefosFormChangesTurn.NoteBefore(const AFormId, ATitle, ADfm,
  AImageId: string);
var
  LIdx: Integer;
begin
  if not FActive then
    Exit;
  if Trim(AFormId) = '' then
    Exit;
  if _FindNoteIndex(AFormId) >= 0 then
    Exit; // keep only the FIRST note per form per turn
  LIdx := Length(FNotes);
  SetLength(FNotes, LIdx + 1);
  FNotes[LIdx].FormId := AFormId;
  FNotes[LIdx].Title := ATitle;
  FNotes[LIdx].DfmBefore := ADfm;
  FNotes[LIdx].ImageIdBefore := AImageId;
  FNotes[LIdx].Finished := False;
end;

function TAefosFormChangesTurn.Forms: TArray<string>;
var
  LIdx, LCount: Integer;
begin
  SetLength(Result, Length(FNotes));
  LCount := 0;
  for LIdx := 0 to High(FNotes) do
    if not FNotes[LIdx].Finished then
    begin
      Result[LCount] := FNotes[LIdx].FormId;
      Inc(LCount);
    end;
  SetLength(Result, LCount);
end;

function TAefosFormChangesTurn.Finish(const AFormId, ADfmAfter,
  AImageIdAfter: string): string;
var
  LIdx, LI: Integer;
  LNote: TFormBeforeNote;
  LDiff: TFormDiffResult;
  LBeforeImg, LAftImg, LPicState, LCardId: string;
  LSB: TStringBuilder;
begin
  Result := '';
  if not FActive then
    Exit;
  LIdx := _FindNoteIndex(AFormId);
  if (LIdx < 0) or FNotes[LIdx].Finished then
    Exit;

  FNotes[LIdx].Finished := True;
  LNote := FNotes[LIdx];

  LDiff := DiffTextDfms(LNote.DfmBefore, ADfmAfter);
  if LDiff.Comparable and (LDiff.TotalCount = 0) and (Length(LDiff.DiffLines) = 0) then
    Exit('');

  if (LNote.ImageIdBefore = '') or (AImageIdAfter = '') then
  begin
    LBeforeImg := '';
    LAftImg := '';
    LPicState := 'unavailable';
  end
  else if LNote.ImageIdBefore = AImageIdAfter then
  begin
    LBeforeImg := '';
    LAftImg := '';
    LPicState := 'unchanged';
  end
  else
  begin
    LBeforeImg := LNote.ImageIdBefore;
    LAftImg := AImageIdAfter;
    LPicState := 'pair';
  end;

  LCardId := IntToStr(FTurnSeq) + '-' + IntToStr(LIdx + 1);
  FLastCardId := LCardId;
  FLastDfmBefore := LNote.DfmBefore;
  LSB := TStringBuilder.Create;
  try
    LSB.Append('{"id":"');
    LSB.Append(JsonEscapeString(LCardId));
    LSB.Append('","cardId":"');
    LSB.Append(JsonEscapeString(LCardId));
    LSB.Append('","title":"');
    LSB.Append(JsonEscapeString(LNote.Title));
    LSB.Append('","count":');
    LSB.Append(LDiff.TotalCount);
    LSB.Append(',"more":');
    LSB.Append(LDiff.MoreCount);
    LSB.Append(',"comparable":');
    if LDiff.Comparable then
      LSB.Append('true')
    else
      LSB.Append('false');
    LSB.Append(',"reason":"');
    LSB.Append(JsonEscapeString(LDiff.Reason));
    LSB.Append('","pictureState":"');
    LSB.Append(LPicState);
    LSB.Append('","before":"');
    LSB.Append(JsonEscapeString(LBeforeImg));
    LSB.Append('","after":"');
    LSB.Append(JsonEscapeString(LAftImg));
    LSB.Append('","changes":[');
    for LI := 0 to High(LDiff.Entries) do
    begin
      if LI > 0 then
        LSB.Append(',');
      LSB.Append('{"comp":"');
      LSB.Append(JsonEscapeString(LDiff.Entries[LI].ComponentName));
      LSB.Append('","kind":"');
      LSB.Append(_KindToken(LDiff.Entries[LI].Kind));
      LSB.Append('","label":"');
      LSB.Append(JsonEscapeString(LDiff.Entries[LI].LabelText));
      LSB.Append('","before":"');
      LSB.Append(JsonEscapeString(LDiff.Entries[LI].BeforeValue));
      LSB.Append('","after":"');
      LSB.Append(JsonEscapeString(LDiff.Entries[LI].AfterValue));
      LSB.Append('","opaque":');
      if LDiff.Entries[LI].IsOpaque then
        LSB.Append('true')
      else
        LSB.Append('false');
      LSB.Append('}');
    end;
    LSB.Append('],"diff":[');
    for LI := 0 to High(LDiff.DiffLines) do
    begin
      if LI > 0 then
        LSB.Append(',');
      LSB.Append('"');
      LSB.Append(JsonEscapeString(LDiff.DiffLines[LI]));
      LSB.Append('"');
    end;
    LSB.Append('],"diffTruncated":');
    if LDiff.DiffTruncated then
      LSB.Append('true')
    else
      LSB.Append('false');
    LSB.Append('}');
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function NormalizeFormText(const AText: string): string;
var
  LLen: Integer;
begin
  Result := StringReplace(AText, #13#10, #10, [rfReplaceAll]);
  LLen := Length(Result);
  while (LLen > 0) and ((Result[LLen] = ' ') or (Result[LLen] = #9) or
    (Result[LLen] = #10) or (Result[LLen] = #13)) do
    Dec(LLen);
  if LLen < Length(Result) then
    Result := Copy(Result, 1, LLen);
end;

{ TAefosFormChangeCardStore }

constructor TAefosFormChangeCardStore.Create(const AMaxCards: Integer);
begin
  inherited Create;
  if AMaxCards < 1 then
    FMaxCards := 1
  else
    FMaxCards := AMaxCards;
  SetLength(FItems, 0);
end;

procedure TAefosFormChangeCardStore.Add(const ASnapshot: TFormChangeSnapshot);
var
  LIdx, LLen: Integer;
begin
  if Trim(ASnapshot.CardId) = '' then
    Exit;
  for LIdx := 0 to High(FItems) do
    if SameText(FItems[LIdx].CardId, ASnapshot.CardId) then
    begin
      FItems[LIdx] := ASnapshot;
      Exit;
    end;
  LLen := Length(FItems);
  if LLen >= FMaxCards then
  begin
    for LIdx := 0 to LLen - 2 do
      FItems[LIdx] := FItems[LIdx + 1];
    FItems[LLen - 1] := ASnapshot;
  end
  else
  begin
    SetLength(FItems, LLen + 1);
    FItems[LLen] := ASnapshot;
  end;
end;

function TAefosFormChangeCardStore.TryFind(const ACardId: string;
  out ASnapshot: TFormChangeSnapshot): Boolean;
var
  LIdx: Integer;
begin
  Result := False;
  ASnapshot := Default(TFormChangeSnapshot);
  if Trim(ACardId) = '' then
    Exit;
  for LIdx := 0 to High(FItems) do
    if SameText(FItems[LIdx].CardId, ACardId) then
    begin
      ASnapshot := FItems[LIdx];
      Exit(True);
    end;
end;

procedure TAefosFormChangeCardStore.Clear;
begin
  SetLength(FItems, 0);
end;

function TAefosFormChangeCardStore.Count: Integer;
begin
  Result := Length(FItems);
end;

function DecideFormChangeAction(const AAction: TFormChangeActionKind;
  const AForced: Boolean; const ACurrentSources: TArray<string>;
  const ACurrentDfm: string;
  const ASnapshot: TFormChangeSnapshot): TFormChangeDecision;
var
  LExpectedDfm, LExpectedSrc: string;
  LCount, LI: Integer;
begin
  Result := Default(TFormChangeDecision);
  LCount := Length(ASnapshot.SourceFiles);

  if not AForced then
  begin
    if AAction = fcaUndo then
      LExpectedDfm := ASnapshot.DfmAfter
    else
      LExpectedDfm := ASnapshot.DfmBefore;
    if NormalizeFormText(ACurrentDfm) <> NormalizeFormText(LExpectedDfm) then
    begin
      Result.Status := fcdsChanged;
      Exit;
    end;
    if Length(ACurrentSources) <> LCount then
    begin
      Result.Status := fcdsChanged;
      Exit;
    end;
    for LI := 0 to LCount - 1 do
    begin
      if AAction = fcaUndo then
        LExpectedSrc := ASnapshot.SourceFiles[LI].AfterText
      else
        LExpectedSrc := ASnapshot.SourceFiles[LI].BeforeText;
      if NormalizeFormText(ACurrentSources[LI]) <> NormalizeFormText(LExpectedSrc) then
      begin
        Result.Status := fcdsChanged;
        Exit;
      end;
    end;
  end;

  Result.Status := fcdsWrite;
  SetLength(Result.TargetSourceFiles, LCount);
  for LI := 0 to LCount - 1 do
  begin
    Result.TargetSourceFiles[LI].FileName := ASnapshot.SourceFiles[LI].FileName;
    if AAction = fcaUndo then
      Result.TargetSourceFiles[LI].Text := ASnapshot.SourceFiles[LI].BeforeText
    else
      Result.TargetSourceFiles[LI].Text := ASnapshot.SourceFiles[LI].AfterText;
  end;
  if AAction = fcaUndo then
    Result.TargetDfm := ASnapshot.DfmBefore
  else
    Result.TargetDfm := ASnapshot.DfmAfter;
  Result.ErrorMessage := '';
end;

function DecideFormChangeForCard(const AStore: TAefosFormChangeCardStore;
  const ACardId: string; const AAction: TFormChangeActionKind;
  const AForced: Boolean; const ACurrentSources: TArray<string>;
  const ACurrentDfm: string;
  out ASnapshot: TFormChangeSnapshot): TFormChangeDecision;
begin
  Result := Default(TFormChangeDecision);
  ASnapshot := Default(TFormChangeSnapshot);
  if (not Assigned(AStore)) or (not AStore.TryFind(ACardId, ASnapshot)) then
  begin
    Result.Status := fcdsError;
    Result.ErrorMessage := 'card-expired';
    Exit;
  end;
  Result := DecideFormChangeAction(AAction, AForced, ACurrentSources,
    ACurrentDfm, ASnapshot);
end;

function BuildFormChangeResultJson(const ACardId, AAction, AStatus,
  AMessage: string): string;
var
  LSB: TStringBuilder;
begin
  LSB := TStringBuilder.Create;
  try
    LSB.Append('{"cardId":"');
    LSB.Append(JsonEscapeString(ACardId));
    LSB.Append('","action":"');
    LSB.Append(JsonEscapeString(AAction));
    LSB.Append('","status":"');
    LSB.Append(JsonEscapeString(AStatus));
    LSB.Append('","message":"');
    LSB.Append(JsonEscapeString(AMessage));
    LSB.Append('"}');
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function TryParseFormChangeMessage(const AMessage: string;
  out AAction: TFormChangeActionKind; out AForced: Boolean;
  out ACardId: string): Boolean;
begin
  Result := False;
  AAction := fcaUndo;
  AForced := False;
  ACardId := '';
  if Copy(AMessage, 1, 8) = 'fc:undo:' then
  begin
    AAction := fcaUndo;
    AForced := False;
    ACardId := Copy(AMessage, 9, MaxInt);
    Result := ACardId <> '';
  end
  else if Copy(AMessage, 1, 14) = 'fc:undo-force:' then
  begin
    AAction := fcaUndo;
    AForced := True;
    ACardId := Copy(AMessage, 15, MaxInt);
    Result := ACardId <> '';
  end
  else if Copy(AMessage, 1, 8) = 'fc:redo:' then
  begin
    AAction := fcaRedo;
    AForced := False;
    ACardId := Copy(AMessage, 9, MaxInt);
    Result := ACardId <> '';
  end
  else if Copy(AMessage, 1, 14) = 'fc:redo-force:' then
  begin
    AAction := fcaRedo;
    AForced := True;
    ACardId := Copy(AMessage, 15, MaxInt);
    Result := ACardId <> '';
  end;
end;

end.
