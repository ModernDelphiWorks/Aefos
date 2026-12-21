unit Aefos.MCP.Cpp.Lexer;
{$IFDEF FPC}{$mode delphiunicode}{$H+}{$ENDIF}

{
  Pure C++ lexical and structural scanning helpers (trivia, literals, raw
  strings, balanced delimiters, preprocessor lines, fragment tokenizer, EOL and
  indent detection).

  Compiles on both Delphi (12/13) and FPC 3.2.2. No ToolsAPI, no VCL/LCL.
  No inline variable declarations, no string helpers.
}

interface

uses
  {$IFDEF FPC}
  SysUtils;
  {$ELSE}
  System.SysUtils;
  {$ENDIF}

function CppIsIdentStart(const C: Char): Boolean;
function CppIsIdentPart(const C: Char): Boolean;
function CppIsWhitespace(const C: Char): Boolean;
function CppIsHorizWs(const C: Char): Boolean;

// Skips a comment (// or /* */), string literal ("..."), char literal ('...'),
// or raw string literal (R"...(...)...") at AIndex. Returns True if skipped.
function CppTrySkipCommentOrLiteral(const ASource: string;
  var AIndex: Integer): Boolean;

// Skips only whitespace and // or /* */ comments (not string/char literals).
procedure CppSkipTrivia(const ASource: string; var AIndex: Integer);

function CppSkipBalancedParens(const ASource: string;
  var AIndex: Integer): Boolean;
function CppSkipBalancedBraces(const ASource: string; const AOpenBrace: Integer;
  out ACloseBrace: Integer): Boolean;

function CppSkipLineEnd(const ASource: string; var AIndex: Integer): Boolean;
function CppLineStartOfOffset(const ASource: string;
  const AOffset: Integer): Integer;
function CppLineOfOffset(const ASource: string;
  const AOffset: Integer): Integer;
function CppLeadingWhitespace(const ALine: string): string;

function CppDetectEol(const ASource: string): string;
function CppDetectIndent(const ASource: string): string;

function CppHasBalancedDelimiters(const ASource: string): Boolean;
function CppTrySkipPreprocessor(const ASource: string; var AIndex: Integer;
  const AAtLineStart: Boolean): Boolean;
function CppDirectiveKeyword(const ALine: string; out ARest: string): string;

// Tokenizes a C++ fragment into non-trivia tokens (comments/whitespace stripped).
function CppTokenizeFragment(const AText: string): TArray<string>;

implementation

function CppIsIdentStart(const C: Char): Boolean;
begin
  Result := ((C >= 'A') and (C <= 'Z')) or
            ((C >= 'a') and (C <= 'z')) or
            (C = '_');
end;

function CppIsIdentPart(const C: Char): Boolean;
begin
  Result := CppIsIdentStart(C) or ((C >= '0') and (C <= '9'));
end;

function CppIsWhitespace(const C: Char): Boolean;
begin
  Result := (C = ' ') or (C = #9) or (C = #10) or (C = #13);
end;

function CppIsHorizWs(const C: Char): Boolean;
begin
  Result := (C = ' ') or (C = #9);
end;

// If AIndex points to the start of a C++ raw string literal (R"delim(...)delim"
// or prefixed with L/u/U/u8), advances AIndex past the closing '"' and returns
// True. Otherwise leaves AIndex unchanged and returns False.
function _TrySkipRawString(const ASource: string;
  var AIndex: Integer): Boolean;
var
  N, LQuote, LParen, LDelimStart, LDelimLen, K: Integer;
  LPrefixOk: Boolean;
  LDelim: string;
begin
  Result := False;
  N := Length(ASource);
  if (AIndex < 1) or (AIndex + 1 > N) then
    Exit;
  if (ASource[AIndex] <> 'R') or (ASource[AIndex + 1] <> '"') then
    Exit;

  // Ensure 'R' is not the tail of an unrelated identifier (allow L, u, U, u8).
  LPrefixOk := (AIndex = 1) or not CppIsIdentPart(ASource[AIndex - 1]);
  if not LPrefixOk then
  begin
    if (AIndex = 2) and ((ASource[1] = 'L') or (ASource[1] = 'u') or (ASource[1] = 'U')) then
      LPrefixOk := True
    else if (AIndex >= 3) and
            ((ASource[AIndex - 1] = 'L') or (ASource[AIndex - 1] = 'u') or (ASource[AIndex - 1] = 'U')) and
            not CppIsIdentPart(ASource[AIndex - 2]) then
      LPrefixOk := True
    else if (AIndex = 3) and (ASource[1] = 'u') and (ASource[2] = '8') then
      LPrefixOk := True
    else if (AIndex >= 4) and (ASource[AIndex - 2] = 'u') and (ASource[AIndex - 1] = '8') and
            not CppIsIdentPart(ASource[AIndex - 3]) then
      LPrefixOk := True;
  end;
  if not LPrefixOk then
    Exit;

  LQuote := AIndex + 1;
  LDelimStart := LQuote + 1;
  LParen := LDelimStart;
  while (LParen <= N) and (ASource[LParen] <> '(') do
  begin
    if CppIsWhitespace(ASource[LParen]) or (ASource[LParen] = ')') or
       (ASource[LParen] = '\') or (ASource[LParen] = '"') then
      Exit;
    Inc(LParen);
  end;
  if LParen > N then
    Exit;

  LDelimLen := LParen - LDelimStart;
  LDelim := Copy(ASource, LDelimStart, LDelimLen);
  K := LParen + 1;
  while K <= N do
  begin
    if ASource[K] = ')' then
    begin
      if (K + LDelimLen + 1 <= N) and
         (Copy(ASource, K + 1, LDelimLen) = LDelim) and
         (ASource[K + 1 + LDelimLen] = '"') then
      begin
        AIndex := K + LDelimLen + 2;
        Exit(True);
      end;
    end;
    Inc(K);
  end;
  // Unclosed raw string: consume to end of source.
  AIndex := N + 1;
  Result := True;
end;

// True when the apostrophe at AIndex sits inside a numeric literal, i.e. the
// token it belongs to starts with a digit (so L'x' and u8'x' stay literals).
function _IsDigitSeparator(const ASource: string; const AIndex: Integer): Boolean;
var
  LStart: Integer;
begin
  Result := False;
  if (ASource[AIndex] <> '''') or (AIndex <= 1) or (AIndex >= Length(ASource)) then
    Exit;
  if (not CppIsIdentPart(ASource[AIndex - 1])) or (not CppIsIdentPart(ASource[AIndex + 1])) then
    Exit;
  LStart := AIndex - 1;
  while (LStart > 1) and (CppIsIdentPart(ASource[LStart - 1]) or
    ((ASource[LStart - 1] = '''') and (LStart > 2) and CppIsIdentPart(ASource[LStart - 2]))) do
    Dec(LStart);
  Result := (ASource[LStart] >= '0') and (ASource[LStart] <= '9');
end;

function CppTrySkipCommentOrLiteral(const ASource: string;
  var AIndex: Integer): Boolean;
var
  N: Integer;
  LQuote: Char;
begin
  Result := False;
  N := Length(ASource);
  if AIndex > N then
    Exit;

  // Line comment
  if (ASource[AIndex] = '/') and (AIndex + 1 <= N) and (ASource[AIndex + 1] = '/') then
  begin
    Inc(AIndex, 2);
    while (AIndex <= N) and (ASource[AIndex] <> #10) and (ASource[AIndex] <> #13) do
      Inc(AIndex);
    Exit(True);
  end;

  // Block comment
  if (ASource[AIndex] = '/') and (AIndex + 1 <= N) and (ASource[AIndex + 1] = '*') then
  begin
    Inc(AIndex, 2);
    while AIndex <= N do
    begin
      if (ASource[AIndex] = '*') and (AIndex + 1 <= N) and (ASource[AIndex + 1] = '/') then
      begin
        Inc(AIndex, 2);
        Exit(True);
      end;
      Inc(AIndex);
    end;
    Exit(True);
  end;

  // Raw string literal (must be checked before normal identifier/quote handling)
  if _TrySkipRawString(ASource, AIndex) then
    Exit(True);

  // 1'000'000: the apostrophe inside a number is a digit separator.
  if _IsDigitSeparator(ASource, AIndex) then
  begin
    Inc(AIndex);
    Exit(True);
  end;

  // String or char literal. It cannot span lines (only a backslash continues
  // it), so a stray quote (#error don't) never swallows the rest of the file.
  if (ASource[AIndex] = '"') or (ASource[AIndex] = '''') then
  begin
    LQuote := ASource[AIndex];
    Inc(AIndex);
    while AIndex <= N do
    begin
      if ASource[AIndex] = '\' then
      begin
        // A continued line may end in CRLF: skip both characters.
        if (AIndex + 2 <= N) and (ASource[AIndex + 1] = #13) and
           (ASource[AIndex + 2] = #10) then
          Inc(AIndex);
        Inc(AIndex, 2);
      end
      else if ASource[AIndex] = LQuote then
      begin
        Inc(AIndex);
        Break;
      end
      else if (ASource[AIndex] = #10) or (ASource[AIndex] = #13) then
        Break
      else
        Inc(AIndex);
    end;
    Exit(True);
  end;
end;

procedure CppSkipTrivia(const ASource: string; var AIndex: Integer);
var
  N: Integer;
begin
  N := Length(ASource);
  while AIndex <= N do
  begin
    if CppIsWhitespace(ASource[AIndex]) then
      Inc(AIndex)
    else if (ASource[AIndex] = '/') and (AIndex + 1 <= N) and
            ((ASource[AIndex + 1] = '/') or (ASource[AIndex + 1] = '*')) then
      CppTrySkipCommentOrLiteral(ASource, AIndex)
    else
      Break;
  end;
end;

function CppSkipBalancedParens(const ASource: string;
  var AIndex: Integer): Boolean;
var
  N, LDepth: Integer;
begin
  Result := False;
  N := Length(ASource);
  if (AIndex > N) or (ASource[AIndex] <> '(') then
    Exit;
  LDepth := 1;
  Inc(AIndex);
  while (AIndex <= N) and (LDepth > 0) do
  begin
    if CppTrySkipCommentOrLiteral(ASource, AIndex) then
      Continue;
    if ASource[AIndex] = '(' then
      Inc(LDepth)
    else if ASource[AIndex] = ')' then
      Dec(LDepth);
    Inc(AIndex);
  end;
  Result := LDepth = 0;
end;

function CppSkipBalancedBraces(const ASource: string; const AOpenBrace: Integer;
  out ACloseBrace: Integer): Boolean;
var
  N, LDepth, P: Integer;
begin
  Result := False;
  ACloseBrace := 0;
  N := Length(ASource);
  if (AOpenBrace < 1) or (AOpenBrace > N) or (ASource[AOpenBrace] <> '{') then
    Exit;
  LDepth := 1;
  P := AOpenBrace + 1;
  while (P <= N) and (LDepth > 0) do
  begin
    if CppTrySkipCommentOrLiteral(ASource, P) then
      Continue;
    if ASource[P] = '{' then
      Inc(LDepth)
    else if ASource[P] = '}' then
      Dec(LDepth);
    Inc(P);
  end;
  if LDepth = 0 then
  begin
    ACloseBrace := P - 1;
    Result := True;
  end;
end;

function CppSkipLineEnd(const ASource: string; var AIndex: Integer): Boolean;
var
  N: Integer;
begin
  Result := False;
  N := Length(ASource);
  if AIndex > N then
    Exit;
  if ASource[AIndex] = #13 then
  begin
    Inc(AIndex);
    if (AIndex <= N) and (ASource[AIndex] = #10) then
      Inc(AIndex);
    Result := True;
  end
  else if ASource[AIndex] = #10 then
  begin
    Inc(AIndex);
    Result := True;
  end;
end;

function CppLineStartOfOffset(const ASource: string;
  const AOffset: Integer): Integer;
begin
  Result := AOffset;
  while (Result > 1) and (ASource[Result - 1] <> #10) and (ASource[Result - 1] <> #13) do
    Dec(Result);
end;

function CppLineOfOffset(const ASource: string;
  const AOffset: Integer): Integer;
var
  K: Integer;
begin
  Result := 1;
  for K := 1 to AOffset - 1 do
  begin
    if K > Length(ASource) then
      Break;
    if ASource[K] = #10 then
      Inc(Result)
    else if (ASource[K] = #13) and ((K = Length(ASource)) or (ASource[K + 1] <> #10)) then
      Inc(Result);
  end;
end;

function CppLeadingWhitespace(const ALine: string): string;
var
  I: Integer;
begin
  I := 1;
  while (I <= Length(ALine)) and ((ALine[I] = ' ') or (ALine[I] = #9)) do
    Inc(I);
  Result := Copy(ALine, 1, I - 1);
end;

function CppDetectEol(const ASource: string): string;
begin
  if Pos(#13#10, ASource) > 0 then
    Result := #13#10
  else if Pos(#10, ASource) > 0 then
    Result := #10
  else
    Result := #13#10;
end;

function CppDetectIndent(const ASource: string): string;
var
  I, N, LSpaces, LMinSpaces: Integer;
  LHasTab: Boolean;
begin
  N := Length(ASource);
  LHasTab := False;
  LMinSpaces := MaxInt;
  I := 1;
  while I <= N do
  begin
    if ASource[I] = #9 then
    begin
      // Ignore blank lines
      while (I <= N) and ((ASource[I] = #9) or (ASource[I] = ' ')) do
        Inc(I);
      if (I <= N) and (ASource[I] <> #10) and (ASource[I] <> #13) then
      begin
        LHasTab := True;
        Break;
      end;
    end
    else if ASource[I] = ' ' then
    begin
      LSpaces := 0;
      while (I <= N) and (ASource[I] = ' ') do
      begin
        Inc(LSpaces);
        Inc(I);
      end;
      if (I <= N) and (ASource[I] <> #10) and (ASource[I] <> #13) and
         (ASource[I] <> '*') then
      begin
        if (LSpaces > 0) and (LSpaces < LMinSpaces) then
          LMinSpaces := LSpaces;
      end;
    end;
    while (I <= N) and (ASource[I] <> #10) and (ASource[I] <> #13) do
      Inc(I);
    if (I <= N) and (ASource[I] = #13) then
      Inc(I);
    if (I <= N) and (ASource[I] = #10) then
      Inc(I);
  end;

  if LHasTab then
    Result := #9
  else if LMinSpaces < MaxInt then
    Result := StringOfChar(' ', LMinSpaces)
  else
    Result := '    ';
end;

function CppHasBalancedDelimiters(const ASource: string): Boolean;
var
  I, N, LBrace, LParen: Integer;
  LAtLineStart: Boolean;
begin
  N := Length(ASource);
  LBrace := 0;
  LParen := 0;
  I := 1;
  LAtLineStart := True;
  while I <= N do
  begin
    if CppTrySkipCommentOrLiteral(ASource, I) then
    begin
      LAtLineStart := False;
      Continue;
    end;
    if LAtLineStart and (ASource[I] = '#') then
    begin
      // Skip preprocessor directive (including backslash-continued lines)
      while I <= N do
      begin
        if (ASource[I] = '\') and (I + 1 <= N) and
           ((ASource[I + 1] = #13) or (ASource[I + 1] = #10)) then
        begin
          Inc(I);
          CppSkipLineEnd(ASource, I);
          Continue;
        end;
        if (ASource[I] = #13) or (ASource[I] = #10) then
        begin
          CppSkipLineEnd(ASource, I);
          Break;
        end;
        Inc(I);
      end;
      LAtLineStart := True;
      Continue;
    end;
    if (ASource[I] = #13) or (ASource[I] = #10) then
    begin
      CppSkipLineEnd(ASource, I);
      LAtLineStart := True;
      Continue;
    end;
    if not CppIsHorizWs(ASource[I]) then
      LAtLineStart := False;
    if ASource[I] = '{' then
      Inc(LBrace)
    else if ASource[I] = '}' then
    begin
      Dec(LBrace);
      if LBrace < 0 then
        Exit(False);
    end
    else if ASource[I] = '(' then
      Inc(LParen)
    else if ASource[I] = ')' then
    begin
      Dec(LParen);
      if LParen < 0 then
        Exit(False);
    end;
    Inc(I);
  end;
  Result := (LBrace = 0) and (LParen = 0);
end;

function CppTrySkipPreprocessor(const ASource: string; var AIndex: Integer;
  const AAtLineStart: Boolean): Boolean;
var
  N: Integer;
begin
  Result := False;
  N := Length(ASource);
  if (not AAtLineStart) or (AIndex > N) or (ASource[AIndex] <> '#') then
    Exit;
  while AIndex <= N do
  begin
    if (ASource[AIndex] = '\') and (AIndex + 1 <= N) and
       ((ASource[AIndex + 1] = #13) or (ASource[AIndex + 1] = #10)) then
    begin
      Inc(AIndex);
      CppSkipLineEnd(ASource, AIndex);
      Continue;
    end;
    if (ASource[AIndex] = #13) or (ASource[AIndex] = #10) then
      Break;
    Inc(AIndex);
  end;
  Result := True;
end;

function CppDirectiveKeyword(const ALine: string; out ARest: string): string;
var
  I, N, LStart: Integer;
begin
  Result := '';
  ARest := '';
  N := Length(ALine);
  I := 1;
  while (I <= N) and CppIsHorizWs(ALine[I]) do
    Inc(I);
  if (I > N) or (ALine[I] <> '#') then
    Exit;
  Inc(I);
  while (I <= N) and CppIsHorizWs(ALine[I]) do
    Inc(I);
  LStart := I;
  while (I <= N) and CppIsIdentPart(ALine[I]) do
    Inc(I);
  Result := Copy(ALine, LStart, I - LStart);
  ARest := Trim(Copy(ALine, I, MaxInt));
end;

function CppTokenizeFragment(const AText: string): TArray<string>;
var
  I, N, LStart, LCount, LCap: Integer;
  LTok: string;
  procedure AddTok(const T: string);
  begin
    if LCount >= LCap then
    begin
      if LCap = 0 then
        LCap := 16
      else
        LCap := LCap * 2;
      SetLength(Result, LCap);
    end;
    Result[LCount] := T;
    Inc(LCount);
  end;
begin
  SetLength(Result, 0);
  LCount := 0;
  LCap := 0;
  N := Length(AText);
  I := 1;
  while I <= N do
  begin
    if CppIsWhitespace(AText[I]) then
    begin
      Inc(I);
      Continue;
    end;
    if (AText[I] = '/') and (I + 1 <= N) and
       ((AText[I + 1] = '/') or (AText[I + 1] = '*')) then
    begin
      CppTrySkipCommentOrLiteral(AText, I);
      Continue;
    end;
    if (AText[I] = '"') or (AText[I] = '''') or
       ((AText[I] = 'R') and (I + 1 <= N) and (AText[I + 1] = '"')) then
    begin
      LStart := I;
      CppTrySkipCommentOrLiteral(AText, I);
      AddTok(Copy(AText, LStart, I - LStart));
      Continue;
    end;
    if CppIsIdentStart(AText[I]) then
    begin
      LStart := I;
      while (I <= N) and CppIsIdentPart(AText[I]) do
        Inc(I);
      AddTok(Copy(AText, LStart, I - LStart));
      Continue;
    end;
    if (AText[I] >= '0') and (AText[I] <= '9') then
    begin
      LStart := I;
      while (I <= N) and (CppIsIdentPart(AText[I]) or (AText[I] = '''') or (AText[I] = '.')) do
        Inc(I);
      AddTok(Copy(AText, LStart, I - LStart));
      Continue;
    end;
    if (I + 1 <= N) and
       (((AText[I] = ':') and (AText[I + 1] = ':')) or
        ((AText[I] = '&') and (AText[I + 1] = '&')) or
        ((AText[I] = '-') and (AText[I + 1] = '>'))) then
    begin
      LTok := Copy(AText, I, 2);
      AddTok(LTok);
      Inc(I, 2);
      Continue;
    end;
    AddTok(AText[I]);
    Inc(I);
  end;
  SetLength(Result, LCount);
end;

end.
