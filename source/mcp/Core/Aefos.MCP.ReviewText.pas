unit Aefos.MCP.ReviewText;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

{
  Pure, RTL-only text logic for pending gutter-review blocks (Delphi + FPC).

  Provides:
    - LocateReview: verifies whether a tracked review pair (red + green) still
      sits at its stored 1-based line range or uniquely elsewhere, and guards
      against deleting green lines when the red block was already removed.
    - LocateGreen: locates a green ("after") block at its stored 1-based line
      range or uniquely elsewhere (used when rejecting after a save stripped red).
    - AcceptedText: returns the buffer text with all locatable red ("before")
      blocks removed, preserving EOLs and all surrounding bytes verbatim.
    - ExpandToLines: locates an anchor EOL-insensitively exactly once and
      expands it to complete buffer lines for stacked red/green review.

  No string helpers, no inline var, no ToolsAPI/VCL dependency.
}

interface

type
  TReviewTextBlock = record
    OldFrom: Integer;
    OldTo: Integer;
    OldText: string;
    NewText: string;
  end;

function LocateReview(const ARawText: string; const ABlock: TReviewTextBlock;
  out ARedFrom, ARedTo, AGreenFrom, AGreenTo: Integer): Boolean;

function LocateGreen(const ARawText: string;
  const AStoredFrom, AStoredTo: Integer; const ANewText: string;
  out AFrom, ATo: Integer): Boolean;

function AcceptedText(const ARawText: string;
  const ABlocks: array of TReviewTextBlock): string;

function ExpandToLines(const ABuffer, AOldText, ANewText: string;
  out AFrom, ATo: Integer; out AOldLines, ANewLines: string): Boolean;

function HasEmptyRoutineBody(const AText: string;
  const AIsCpp: Boolean): Boolean;

function PureInsertionAddedRange(const AOldLines, ANewLines: string;
  out AAddedFrom, AAddedTo: Integer): Boolean;

implementation

type
  TLineSpan = record
    StartIdx: Integer;
    TextEndIdx: Integer;
    FullEndIdx: Integer;
  end;

  TLineSpanArray = array of TLineSpan;
  TStringArray = array of string;

function _TrimWs(const S: string): string;
var
  LStart, LEnd: Integer;
begin
  LStart := 1;
  LEnd := Length(S);
  while (LStart <= LEnd) and ((S[LStart] = ' ') or (S[LStart] = #9)) do
    Inc(LStart);
  while (LEnd >= LStart) and ((S[LEnd] = ' ') or (S[LEnd] = #9)) do
    Dec(LEnd);
  if LStart > LEnd then
    Result := ''
  else
    Result := Copy(S, LStart, LEnd - LStart + 1);
end;

function _SplitLineSpans(const AText: string): TLineSpanArray;
var
  LI, LLen, LStart, LTextEnd, LCount, LCap: Integer;
begin
  SetLength(Result, 0);
  LLen := Length(AText);
  if LLen = 0 then
    Exit;
  LCount := 0;
  LCap := 0;
  LI := 1;
  while LI <= LLen do
  begin
    LStart := LI;
    while (LI <= LLen) and (AText[LI] <> #13) and (AText[LI] <> #10) do
      Inc(LI);
    LTextEnd := LI;
    if LI <= LLen then
    begin
      if (AText[LI] = #13) and (LI < LLen) and (AText[LI + 1] = #10) then
        Inc(LI, 2)
      else
        Inc(LI);
    end;
    if LCount >= LCap then
    begin
      if LCap = 0 then
        LCap := 16
      else
        LCap := LCap * 2;
      SetLength(Result, LCap);
    end;
    Result[LCount].StartIdx := LStart;
    Result[LCount].TextEndIdx := LTextEnd;
    Result[LCount].FullEndIdx := LI;
    Inc(LCount);
  end;
  SetLength(Result, LCount);
end;

function _ParseTrimmedLines(const AText: string): TStringArray;
var
  LSpans: TLineSpanArray;
  LFirst, LLast, LI, LCount: Integer;
begin
  SetLength(Result, 0);
  LSpans := _SplitLineSpans(AText);
  if Length(LSpans) = 0 then
    Exit;
  LFirst := 0;
  while (LFirst <= High(LSpans)) and
        (_TrimWs(Copy(AText, LSpans[LFirst].StartIdx,
          LSpans[LFirst].TextEndIdx - LSpans[LFirst].StartIdx)) = '') do
    Inc(LFirst);
  LLast := High(LSpans);
  while (LLast >= LFirst) and
        (_TrimWs(Copy(AText, LSpans[LLast].StartIdx,
          LSpans[LLast].TextEndIdx - LSpans[LLast].StartIdx)) = '') do
    Dec(LLast);
  if LFirst > LLast then
    Exit;
  LCount := LLast - LFirst + 1;
  SetLength(Result, LCount);
  for LI := 0 to LCount - 1 do
    Result[LI] := _TrimWs(Copy(AText, LSpans[LFirst + LI].StartIdx,
      LSpans[LFirst + LI].TextEndIdx - LSpans[LFirst + LI].StartIdx));
end;

function _NormalizeEol(const S: string): string;
var
  LI, LLen, LOut: Integer;
begin
  LLen := Length(S);
  if LLen = 0 then
  begin
    Result := '';
    Exit;
  end;
  SetLength(Result, LLen);
  LOut := 0;
  LI := 1;
  while LI <= LLen do
  begin
    if S[LI] = #13 then
    begin
      Inc(LOut);
      Result[LOut] := #10;
      if (LI < LLen) and (S[LI + 1] = #10) then
        Inc(LI);
    end
    else
    begin
      Inc(LOut);
      Result[LOut] := S[LI];
    end;
    Inc(LI);
  end;
  if LOut <> LLen then
    SetLength(Result, LOut);
end;

function _TrimEdgeBlank(const S: string): string;
var
  LStart, LEnd: Integer;
begin
  LStart := 1;
  LEnd := Length(S);
  while (LStart <= LEnd) and
        ((S[LStart] = #10) or (S[LStart] = ' ') or (S[LStart] = #9)) do
    Inc(LStart);
  while (LEnd >= LStart) and
        ((S[LEnd] = #10) or (S[LEnd] = ' ') or (S[LEnd] = #9)) do
    Dec(LEnd);
  if LStart > LEnd then
    Result := ''
  else
    Result := Copy(S, LStart, LEnd - LStart + 1);
end;

function _ParseGreenLines(const AText: string): TStringArray;
var
  LSpans: TLineSpanArray;
  LCount, LI: Integer;
begin
  SetLength(Result, 0);
  LSpans := _SplitLineSpans(AText);
  LCount := Length(LSpans);
  // Match _InsertBlockAfter: drop at most one trailing empty line, keep any
  // leading or remaining trailing blank lines, and trim spaces/tabs per line.
  if (LCount > 0) and
     (LSpans[LCount - 1].TextEndIdx = LSpans[LCount - 1].StartIdx) then
    Dec(LCount);
  if LCount <= 0 then
    Exit;
  SetLength(Result, LCount);
  for LI := 0 to LCount - 1 do
    Result[LI] := _TrimWs(Copy(AText, LSpans[LI].StartIdx,
      LSpans[LI].TextEndIdx - LSpans[LI].StartIdx));
end;

function _LinesMatchAt(const ARawText: string; const ARawLines: TLineSpanArray;
  const AStartLine: Integer; const ALines: TStringArray): Boolean;
var
  LI, LIdx: Integer;
  LRawLine: string;
begin
  Result := False;
  if (AStartLine < 1) or (AStartLine + Length(ALines) - 1 > Length(ARawLines)) then
    Exit;
  for LI := 0 to High(ALines) do
  begin
    LIdx := AStartLine - 1 + LI;
    LRawLine := _TrimWs(Copy(ARawText, ARawLines[LIdx].StartIdx,
      ARawLines[LIdx].TextEndIdx - ARawLines[LIdx].StartIdx));
    if LRawLine <> ALines[LI] then
      Exit;
  end;
  Result := True;
end;

function _LocateSingleBlock(const ARawText: string; const ARawLines: TLineSpanArray;
  const AStoredFrom, AStoredTo: Integer; const ALines: TStringArray;
  out AFrom, ATo: Integer): Boolean;
var
  LStart, LMaxStart, LMatchCount, LFirstMatch: Integer;
begin
  AFrom := 0;
  ATo := 0;
  Result := False;
  if Length(ALines) = 0 then
    Exit;
  if Length(ARawLines) < Length(ALines) then
    Exit;
  if (AStoredFrom >= 1) and (AStoredTo >= AStoredFrom) and
     (AStoredTo - AStoredFrom + 1 = Length(ALines)) and
     _LinesMatchAt(ARawText, ARawLines, AStoredFrom, ALines) then
  begin
    AFrom := AStoredFrom;
    ATo := AStoredTo;
    Exit(True);
  end;
  LMaxStart := Length(ARawLines) - Length(ALines) + 1;
  LMatchCount := 0;
  LFirstMatch := 0;
  for LStart := 1 to LMaxStart do
  begin
    if _LinesMatchAt(ARawText, ARawLines, LStart, ALines) then
    begin
      Inc(LMatchCount);
      if LMatchCount = 1 then
        LFirstMatch := LStart
      else
        Exit(False);
    end;
  end;
  if LMatchCount = 1 then
  begin
    AFrom := LFirstMatch;
    ATo := LFirstMatch + Length(ALines) - 1;
    Result := True;
  end;
end;

function _LocateReviewInLines(const ARawText: string; const ARawLines: TLineSpanArray;
  const ABlock: TReviewTextBlock;
  out ARedFrom, ARedTo, AGreenFrom, AGreenTo: Integer): Boolean;
var
  LOldLines, LGreenLines: TStringArray;
  LOldLen, LGreenLen, LStart, LMaxStart, LMatchCount, LFirstMatch: Integer;
begin
  ARedFrom := 0;
  ARedTo := 0;
  AGreenFrom := 0;
  AGreenTo := 0;
  Result := False;
  LOldLines := _ParseTrimmedLines(ABlock.OldText);
  if Length(LOldLines) = 0 then
    Exit;
  if Length(ARawLines) < Length(LOldLines) then
    Exit;
  LGreenLines := _ParseGreenLines(ABlock.NewText);
  LOldLen := Length(LOldLines);
  LGreenLen := Length(LGreenLines);
  if LGreenLen = 0 then
  begin
    Result := _LocateSingleBlock(ARawText, ARawLines, ABlock.OldFrom,
      ABlock.OldTo, LOldLines, ARedFrom, ARedTo);
    Exit;
  end;

  // Rule a: pair (red immediately followed by green) at the stored position.
  if (ABlock.OldFrom >= 1) and (ABlock.OldTo >= ABlock.OldFrom) and
     (ABlock.OldTo - ABlock.OldFrom + 1 = LOldLen) and
     _LinesMatchAt(ARawText, ARawLines, ABlock.OldFrom, LOldLines) and
     _LinesMatchAt(ARawText, ARawLines, ABlock.OldTo + 1, LGreenLines) then
  begin
    ARedFrom := ABlock.OldFrom;
    ARedTo := ABlock.OldTo;
    AGreenFrom := ABlock.OldTo + 1;
    AGreenTo := ABlock.OldTo + LGreenLen;
    Exit(True);
  end;

  // Rule b: pair exactly once anywhere -> found there; more than once -> not found.
  LMaxStart := Length(ARawLines) - (LOldLen + LGreenLen) + 1;
  LMatchCount := 0;
  LFirstMatch := 0;
  for LStart := 1 to LMaxStart do
  begin
    if _LinesMatchAt(ARawText, ARawLines, LStart, LOldLines) and
       _LinesMatchAt(ARawText, ARawLines, LStart + LOldLen, LGreenLines) then
    begin
      Inc(LMatchCount);
      if LMatchCount = 1 then
        LFirstMatch := LStart
      else
        Exit(False);
    end;
  end;
  if LMatchCount = 1 then
  begin
    ARedFrom := LFirstMatch;
    ARedTo := LFirstMatch + LOldLen - 1;
    AGreenFrom := ARedTo + 1;
    AGreenTo := ARedTo + LGreenLen;
    Exit(True);
  end;

  // Rule c: pair absent, green non-empty and complete text present anywhere -> red is gone.
  LMaxStart := Length(ARawLines) - LGreenLen + 1;
  for LStart := 1 to LMaxStart do
    if _LinesMatchAt(ARawText, ARawLines, LStart, LGreenLines) then
      Exit(False);

  // Rule d: green text absent (user edited it) -> red at stored position, else once anywhere.
  Result := _LocateSingleBlock(ARawText, ARawLines, ABlock.OldFrom,
    ABlock.OldTo, LOldLines, ARedFrom, ARedTo);
end;

function LocateReview(const ARawText: string; const ABlock: TReviewTextBlock;
  out ARedFrom, ARedTo, AGreenFrom, AGreenTo: Integer): Boolean;
var
  LRawLines: TLineSpanArray;
begin
  LRawLines := _SplitLineSpans(ARawText);
  Result := _LocateReviewInLines(ARawText, LRawLines, ABlock,
    ARedFrom, ARedTo, AGreenFrom, AGreenTo);
end;

function LocateGreen(const ARawText: string;
  const AStoredFrom, AStoredTo: Integer; const ANewText: string;
  out AFrom, ATo: Integer): Boolean;
var
  LRawLines: TLineSpanArray;
  LGreenLines: TStringArray;
begin
  AFrom := 0;
  ATo := 0;
  LGreenLines := _ParseGreenLines(ANewText);
  if Length(LGreenLines) = 0 then
    Exit(False);
  LRawLines := _SplitLineSpans(ARawText);
  Result := _LocateSingleBlock(ARawText, LRawLines, AStoredFrom, AStoredTo,
    LGreenLines, AFrom, ATo);
end;

function _FindUniqueMatch(const ABuf, ASub: string;
  out AMatchPos: Integer): Integer;
var
  LPos: Integer;
begin
  AMatchPos := 0;
  if (ASub = '') or (ABuf = '') then
    Exit(0);
  LPos := Pos(ASub, ABuf);
  if LPos = 0 then
    Exit(0);
  if Pos(ASub, Copy(ABuf, LPos + 1, MaxInt)) > 0 then
    Exit(2);
  AMatchPos := LPos;
  Result := 1;
end;

function ExpandToLines(const ABuffer, AOldText, ANewText: string;
  out AFrom, ATo: Integer; out AOldLines, ANewLines: string): Boolean;
var
  LBuf, LOld, LNew, LMatchedOld, LPrefix, LSuffix: string;
  LCount, LMatchPos, LMatchEnd, LLineStart, LLineEnd, LI, LLine: Integer;
  LTrimmedRetry: Boolean;
begin
  AFrom := 0;
  ATo := 0;
  AOldLines := '';
  ANewLines := '';
  Result := False;
  LBuf := _NormalizeEol(ABuffer);
  LOld := _NormalizeEol(AOldText);
  LMatchedOld := LOld;
  LTrimmedRetry := False;
  LCount := _FindUniqueMatch(LBuf, LMatchedOld, LMatchPos);
  if LCount > 1 then
    Exit;
  if LCount = 0 then
  begin
    LTrimmedRetry := True;
    LMatchedOld := _TrimEdgeBlank(LOld);
    if LMatchedOld = '' then
      Exit;
    if _FindUniqueMatch(LBuf, LMatchedOld, LMatchPos) <> 1 then
      Exit;
  end;
  LMatchEnd := LMatchPos + Length(LMatchedOld) - 1;

  LLine := 1;
  for LI := 1 to LMatchPos - 1 do
    if LBuf[LI] = #10 then
      Inc(LLine);
  AFrom := LLine;

  for LI := LMatchPos to LMatchEnd - 1 do
    if LBuf[LI] = #10 then
      Inc(LLine);
  ATo := LLine;

  LLineStart := LMatchPos;
  while (LLineStart > 1) and (LBuf[LLineStart - 1] <> #10) do
    Dec(LLineStart);
  LPrefix := Copy(LBuf, LLineStart, LMatchPos - LLineStart);

  if LBuf[LMatchEnd] = #10 then
  begin
    LLineEnd := LMatchEnd - 1;
    LSuffix := '';
  end
  else
  begin
    LLineEnd := LMatchEnd;
    while (LLineEnd < Length(LBuf)) and (LBuf[LLineEnd + 1] <> #10) do
      Inc(LLineEnd);
    LSuffix := Copy(LBuf, LMatchEnd + 1, LLineEnd - LMatchEnd);
  end;

  AOldLines := Copy(LBuf, LLineStart, LLineEnd - LLineStart + 1);
  LNew := _NormalizeEol(ANewText);
  if LTrimmedRetry then
    LNew := _TrimEdgeBlank(LNew);
  ANewLines := LPrefix + LNew + LSuffix;
  Result := True;
end;

function AcceptedText(const ARawText: string;
  const ABlocks: array of TReviewTextBlock): string;
var
  LRawLines: TLineSpanArray;
  LKeep: array of Boolean;
  LI, LJ, LRedFrom, LRedTo, LGreenFrom, LGreenTo, LTotalLen, LPos, LSliceLen: Integer;
  LAnyRemoved: Boolean;
begin
  if (ARawText = '') or (Length(ABlocks) = 0) then
  begin
    Result := ARawText;
    Exit;
  end;
  LRawLines := _SplitLineSpans(ARawText);
  if Length(LRawLines) = 0 then
  begin
    Result := ARawText;
    Exit;
  end;
  SetLength(LKeep, Length(LRawLines));
  for LI := 0 to High(LKeep) do
    LKeep[LI] := True;
  LAnyRemoved := False;
  for LI := Low(ABlocks) to High(ABlocks) do
  begin
    if _LocateReviewInLines(ARawText, LRawLines, ABlocks[LI],
         LRedFrom, LRedTo, LGreenFrom, LGreenTo) then
    begin
      for LJ := LRedFrom - 1 to LRedTo - 1 do
        LKeep[LJ] := False;
      LAnyRemoved := True;
    end;
  end;
  if not LAnyRemoved then
  begin
    Result := ARawText;
    Exit;
  end;
  LTotalLen := 0;
  for LI := 0 to High(LRawLines) do
    if LKeep[LI] then
      Inc(LTotalLen, LRawLines[LI].FullEndIdx - LRawLines[LI].StartIdx);
  if LTotalLen = 0 then
  begin
    Result := '';
    Exit;
  end;
  SetLength(Result, LTotalLen);
  LPos := 1;
  for LI := 0 to High(LRawLines) do
  begin
    if LKeep[LI] then
    begin
      LSliceLen := LRawLines[LI].FullEndIdx - LRawLines[LI].StartIdx;
      if LSliceLen > 0 then
      begin
        Move(ARawText[LRawLines[LI].StartIdx], Result[LPos],
          LSliceLen * SizeOf(Char));
        Inc(LPos, LSliceLen);
      end;
    end;
  end;
end;

type
  TBodyTokenKind = (btkNone, btkOpen, btkClose, btkOther);

function _IsWordChar(const C: Char): Boolean;
begin
  Result := ((C >= 'A') and (C <= 'Z')) or
            ((C >= 'a') and (C <= 'z')) or
            ((C >= '0') and (C <= '9')) or
            (C = '_');
end;

function _LowerAscii(const S: string): string;
var
  LI: Integer;
begin
  Result := S;
  for LI := 1 to Length(Result) do
    if (Result[LI] >= 'A') and (Result[LI] <= 'Z') then
      Result[LI] := Char(Ord(Result[LI]) + 32);
end;

function HasEmptyRoutineBody(const AText: string;
  const AIsCpp: Boolean): Boolean;
var
  LI, LLen, LStart: Integer;
  LPrev, LTok: TBodyTokenKind;
  LQuote: Char;
  LWord: string;
begin
  Result := False;
  LLen := Length(AText);
  if LLen = 0 then
    Exit;
  LPrev := btkNone;
  LI := 1;
  while LI <= LLen do
  begin
    if AText[LI] <= ' ' then
    begin
      Inc(LI);
      Continue;
    end;

    if (AText[LI] = '/') and (LI < LLen) and (AText[LI + 1] = '/') then
    begin
      Inc(LI, 2);
      while (LI <= LLen) and (AText[LI] <> #10) and (AText[LI] <> #13) do
        Inc(LI);
      Continue;
    end;

    if AIsCpp then
    begin
      if (AText[LI] = '/') and (LI < LLen) and (AText[LI + 1] = '*') then
      begin
        Inc(LI, 2);
        while (LI <= LLen) and
              not ((AText[LI] = '*') and (LI < LLen) and (AText[LI + 1] = '/')) do
          Inc(LI);
        if LI <= LLen then
          Inc(LI, 2);
        Continue;
      end;

      if (AText[LI] = '"') or (AText[LI] = '''') then
      begin
        LQuote := AText[LI];
        Inc(LI);
        while LI <= LLen do
        begin
          if AText[LI] = '\' then
            Inc(LI, 2)
          else if AText[LI] = LQuote then
          begin
            Inc(LI);
            Break;
          end
          else
            Inc(LI);
        end;
        LTok := btkOther;
      end
      else if AText[LI] = '{' then
      begin
        Inc(LI);
        LTok := btkOpen;
      end
      else if AText[LI] = '}' then
      begin
        Inc(LI);
        LTok := btkClose;
      end
      else
      begin
        Inc(LI);
        LTok := btkOther;
      end;
    end
    else
    begin
      if AText[LI] = '{' then
      begin
        if (LI < LLen) and (AText[LI + 1] = '$') then
        begin
          Inc(LI, 2);
          while (LI <= LLen) and (AText[LI] <> '}') do
            Inc(LI);
          if LI <= LLen then
            Inc(LI);
          LTok := btkOther;
        end
        else
        begin
          Inc(LI);
          while (LI <= LLen) and (AText[LI] <> '}') do
            Inc(LI);
          if LI <= LLen then
            Inc(LI);
          Continue;
        end;
      end
      else if (AText[LI] = '(') and (LI < LLen) and (AText[LI + 1] = '*') then
      begin
        if (LI + 1 < LLen) and (AText[LI + 2] = '$') then
        begin
          Inc(LI, 3);
          while (LI <= LLen) and
                not ((AText[LI] = '*') and (LI < LLen) and (AText[LI + 1] = ')')) do
            Inc(LI);
          if LI <= LLen then
            Inc(LI, 2);
          LTok := btkOther;
        end
        else
        begin
          Inc(LI, 2);
          while (LI <= LLen) and
                not ((AText[LI] = '*') and (LI < LLen) and (AText[LI + 1] = ')')) do
            Inc(LI);
          if LI <= LLen then
            Inc(LI, 2);
          Continue;
        end;
      end
      else if AText[LI] = '''' then
      begin
        Inc(LI);
        while LI <= LLen do
        begin
          if AText[LI] = '''' then
          begin
            if (LI < LLen) and (AText[LI + 1] = '''') then
              Inc(LI, 2)
            else
            begin
              Inc(LI);
              Break;
            end;
          end
          else
            Inc(LI);
        end;
        LTok := btkOther;
      end
      else if _IsWordChar(AText[LI]) then
      begin
        LStart := LI;
        while (LI <= LLen) and _IsWordChar(AText[LI]) do
          Inc(LI);
        LWord := _LowerAscii(Copy(AText, LStart, LI - LStart));
        if LWord = 'begin' then
          LTok := btkOpen
        else if LWord = 'end' then
          LTok := btkClose
        else
          LTok := btkOther;
      end
      else
      begin
        Inc(LI);
        LTok := btkOther;
      end;
    end;

    if (LPrev = btkOpen) and (LTok = btkClose) then
      Exit(True);
    LPrev := LTok;
  end;
end;

function _SplitExactLines(const AText: string): TStringArray;
var
  LSpans: TLineSpanArray;
  LCount, LI: Integer;
begin
  SetLength(Result, 0);
  LSpans := _SplitLineSpans(AText);
  LCount := Length(LSpans);
  if (LCount > 0) and
     (LSpans[LCount - 1].TextEndIdx = LSpans[LCount - 1].StartIdx) then
    Dec(LCount);
  if LCount <= 0 then
    Exit;
  SetLength(Result, LCount);
  for LI := 0 to LCount - 1 do
    Result[LI] := Copy(AText, LSpans[LI].StartIdx,
      LSpans[LI].TextEndIdx - LSpans[LI].StartIdx);
end;

function PureInsertionAddedRange(const AOldLines, ANewLines: string;
  out AAddedFrom, AAddedTo: Integer): Boolean;
var
  LOld, LNew: TStringArray;
  LM, LN, LP, LS: Integer;
begin
  AAddedFrom := 0;
  AAddedTo := 0;
  Result := False;
  LOld := _SplitExactLines(AOldLines);
  LNew := _SplitExactLines(ANewLines);
  LM := Length(LOld);
  LN := Length(LNew);
  if LN <= LM then
    Exit;
  LP := 0;
  while (LP < LM) and (LOld[LP] = LNew[LP]) do
    Inc(LP);
  LS := 0;
  while (LS < LM - LP) and (LOld[LM - 1 - LS] = LNew[LN - 1 - LS]) do
    Inc(LS);
  if LP + LS <> LM then
    Exit;
  AAddedFrom := LP + 1;
  AAddedTo := LN - LS;
  Result := AAddedFrom <= AAddedTo;
end;

end.
