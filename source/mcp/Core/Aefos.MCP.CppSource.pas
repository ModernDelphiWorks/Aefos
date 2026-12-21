unit Aefos.MCP.CppSource;
{$IFDEF FPC}{$mode delphiunicode}{$H+}{$ENDIF}

{
  Pure C++ source-inspection and method-body planning helpers for C++Builder
  form modules.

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

type
  TCppMethodInfo = record
    HeaderStart: Integer; // 1-based offset of start of the header line
    OpenBrace: Integer;   // 1-based offset of '{'
    CloseBrace: Integer;  // 1-based offset of '}'
    Line: Integer;        // 1-based line number of HeaderStart
  end;

// Locates `AClassName::AMethodName (...) { ... }` as a C++ method definition
// in ASource. Skips comments, string/char literals, and raw string literals;
// rejects declarations (;) and calls. Returns False if not found or unbalanced.
function FindCppMethodDefinition(const ASource, AClassName,
  AMethodName: string; out AInfo: TCppMethodInfo): Boolean;

// True when only whitespace exists between AInfo.OpenBrace and AInfo.CloseBrace.
// Any comment or token makes the body non-empty.
function IsCppBodyEmpty(const ASource: string;
  const AInfo: TCppMethodInfo): Boolean;

// Plans an edit block replacing the empty stub from HeaderStart..CloseBrace
// with the same header and ABody indented to match the file (tab or spaces,
// default 4 spaces). Preserves the buffer's EOL and strips one outer { } pair
// from ABody if present.
procedure PlanCppBody(const ASource: string; const AInfo: TCppMethodInfo;
  const ABody: string; out AOldBlock, ANewBlock: string);

implementation

function _IsIdentStart(const C: Char): Boolean;
begin
  Result := ((C >= 'A') and (C <= 'Z')) or
            ((C >= 'a') and (C <= 'z')) or
            (C = '_');
end;

function _IsIdentPart(const C: Char): Boolean;
begin
  Result := _IsIdentStart(C) or ((C >= '0') and (C <= '9'));
end;

function _IsWhitespace(const C: Char): Boolean;
begin
  Result := (C = ' ') or (C = #9) or (C = #10) or (C = #13);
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
  LPrefixOk := (AIndex = 1) or not _IsIdentPart(ASource[AIndex - 1]);
  if not LPrefixOk then
  begin
    if (AIndex = 2) and ((ASource[1] = 'L') or (ASource[1] = 'u') or (ASource[1] = 'U')) then
      LPrefixOk := True
    else if (AIndex >= 3) and
            ((ASource[AIndex - 1] = 'L') or (ASource[AIndex - 1] = 'u') or (ASource[AIndex - 1] = 'U')) and
            not _IsIdentPart(ASource[AIndex - 2]) then
      LPrefixOk := True
    else if (AIndex = 3) and (ASource[1] = 'u') and (ASource[2] = '8') then
      LPrefixOk := True
    else if (AIndex >= 4) and (ASource[AIndex - 2] = 'u') and (ASource[AIndex - 1] = '8') and
            not _IsIdentPart(ASource[AIndex - 3]) then
      LPrefixOk := True;
  end;
  if not LPrefixOk then
    Exit;

  LQuote := AIndex + 1;
  LDelimStart := LQuote + 1;
  LParen := LDelimStart;
  while (LParen <= N) and (ASource[LParen] <> '(') do
  begin
    if _IsWhitespace(ASource[LParen]) or (ASource[LParen] = ')') or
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
  if (not _IsIdentPart(ASource[AIndex - 1])) or (not _IsIdentPart(ASource[AIndex + 1])) then
    Exit;
  LStart := AIndex - 1;
  while (LStart > 1) and (_IsIdentPart(ASource[LStart - 1]) or
    ((ASource[LStart - 1] = '''') and (LStart > 2) and _IsIdentPart(ASource[LStart - 2]))) do
    Dec(LStart);
  Result := (ASource[LStart] >= '0') and (ASource[LStart] <= '9');
end;

// Skips a comment (// or /* */), string literal ("..."), char literal ('...'),
// or raw string literal (R"...(...)...") at AIndex. Returns True if skipped.
function _TrySkipCommentOrLiteral(const ASource: string;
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

// Skips only whitespace and // or /* */ comments (not string/char literals).
procedure _SkipTrivia(const ASource: string; var AIndex: Integer);
var
  N: Integer;
begin
  N := Length(ASource);
  while AIndex <= N do
  begin
    if _IsWhitespace(ASource[AIndex]) then
      Inc(AIndex)
    else if (ASource[AIndex] = '/') and (AIndex + 1 <= N) and
            ((ASource[AIndex + 1] = '/') or (ASource[AIndex + 1] = '*')) then
      _TrySkipCommentOrLiteral(ASource, AIndex)
    else
      Break;
  end;
end;

function _SkipBalancedParens(const ASource: string;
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
    if _TrySkipCommentOrLiteral(ASource, AIndex) then
      Continue;
    if ASource[AIndex] = '(' then
      Inc(LDepth)
    else if ASource[AIndex] = ')' then
      Dec(LDepth);
    Inc(AIndex);
  end;
  Result := LDepth = 0;
end;

function _SkipBalancedBraces(const ASource: string; const AOpenBrace: Integer;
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
    if _TrySkipCommentOrLiteral(ASource, P) then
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

function _LineStartOfOffset(const ASource: string; const AOffset: Integer): Integer;
begin
  Result := AOffset;
  while (Result > 1) and (ASource[Result - 1] <> #10) and (ASource[Result - 1] <> #13) do
    Dec(Result);
end;

function _LineOfOffset(const ASource: string; const AOffset: Integer): Integer;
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

function FindCppMethodDefinition(const ASource, AClassName,
  AMethodName: string; out AInfo: TCppMethodInfo): Boolean;
var
  I, N, P, LIdentStart, LIdentEnd, LOpenBrace, LCloseBrace: Integer;
  LIdent, LMethod: string;
  LRejected: Boolean;
begin
  Result := False;
  AInfo := Default(TCppMethodInfo);
  if (ASource = '') or (AClassName = '') or (AMethodName = '') then
    Exit;

  N := Length(ASource);
  I := 1;
  while I <= N do
  begin
    if _TrySkipCommentOrLiteral(ASource, I) then
      Continue;

    if _IsIdentStart(ASource[I]) then
    begin
      LIdentStart := I;
      LIdentEnd := I;
      while (LIdentEnd + 1 <= N) and _IsIdentPart(ASource[LIdentEnd + 1]) do
        Inc(LIdentEnd);
      LIdent := Copy(ASource, LIdentStart, LIdentEnd - LIdentStart + 1);

      if LIdent = AClassName then
      begin
        P := LIdentEnd + 1;
        _SkipTrivia(ASource, P);
        if (P + 1 <= N) and (ASource[P] = ':') and (ASource[P + 1] = ':') then
        begin
          Inc(P, 2);
          _SkipTrivia(ASource, P);
          if (P <= N) and _IsIdentStart(ASource[P]) then
          begin
            LIdentStart := P;
            while (P + 1 <= N) and _IsIdentPart(ASource[P + 1]) do
              Inc(P);
            LMethod := Copy(ASource, LIdentStart, P - LIdentStart + 1);
            Inc(P);
            if LMethod = AMethodName then
            begin
              _SkipTrivia(ASource, P);
              if (P <= N) and (ASource[P] = '(') then
              begin
                if not _SkipBalancedParens(ASource, P) then
                  Exit(False);

                // Scan optional post-parameter qualifiers until '{' (definition)
                // or ';' / ')' / ',' / '=' (declaration or call).
                LOpenBrace := 0;
                LRejected := False;
                while P <= N do
                begin
                  _SkipTrivia(ASource, P);
                  if P > N then
                    Break;
                  if ASource[P] = '{' then
                  begin
                    LOpenBrace := P;
                    Break;
                  end;
                  if (ASource[P] = ';') or (ASource[P] = ')') or
                     (ASource[P] = ',') or (ASource[P] = '=') or
                     (ASource[P] = '}') then
                  begin
                    LRejected := True;
                    Break;
                  end;
                  if ASource[P] = '(' then
                  begin
                    if not _SkipBalancedParens(ASource, P) then
                      Exit(False);
                  end
                  else if _IsIdentStart(ASource[P]) then
                  begin
                    while (P <= N) and _IsIdentPart(ASource[P]) do
                      Inc(P);
                  end
                  else if (ASource[P] = '&') or (ASource[P] = '-') or
                          (ASource[P] = '>') or (ASource[P] = '*') or
                          (ASource[P] = ':') or (ASource[P] = '<') then
                    Inc(P)
                  else
                  begin
                    LRejected := True;
                    Break;
                  end;
                end;

                if (not LRejected) and (LOpenBrace > 0) then
                begin
                  if not _SkipBalancedBraces(ASource, LOpenBrace, LCloseBrace) then
                    Exit(False);
                  AInfo.HeaderStart := _LineStartOfOffset(ASource, I);
                  AInfo.OpenBrace := LOpenBrace;
                  AInfo.CloseBrace := LCloseBrace;
                  AInfo.Line := _LineOfOffset(ASource, AInfo.HeaderStart);
                  Exit(True);
                end;
              end;
            end;
          end;
        end;
      end;

      I := LIdentEnd + 1;
      Continue;
    end;

    Inc(I);
  end;
end;

function IsCppBodyEmpty(const ASource: string;
  const AInfo: TCppMethodInfo): Boolean;
var
  K: Integer;
begin
  Result := False;
  if (AInfo.OpenBrace < 1) or (AInfo.CloseBrace <= AInfo.OpenBrace) or
     (AInfo.CloseBrace > Length(ASource)) then
    Exit;
  for K := AInfo.OpenBrace + 1 to AInfo.CloseBrace - 1 do
    if not _IsWhitespace(ASource[K]) then
      Exit(False);
  Result := True;
end;

function _DetectEol(const ASource: string): string;
begin
  if Pos(#13#10, ASource) > 0 then
    Result := #13#10
  else if Pos(#10, ASource) > 0 then
    Result := #10
  else
    Result := #13#10;
end;

function _DetectIndent(const ASource: string): string;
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

function _StripOuterBraces(const ABody: string): string;
var
  LTrimmed: string;
  I, N, LDepth: Integer;
  LMatchesOuter: Boolean;
begin
  LTrimmed := Trim(ABody);
  N := Length(LTrimmed);
  if (N >= 2) and (LTrimmed[1] = '{') and (LTrimmed[N] = '}') then
  begin
    LDepth := 1;
    I := 2;
    LMatchesOuter := True;
    while I < N do
    begin
      if _TrySkipCommentOrLiteral(LTrimmed, I) then
      begin
        if I >= N then
        begin
          LMatchesOuter := False;
          Break;
        end;
        Continue;
      end;
      if LTrimmed[I] = '{' then
        Inc(LDepth)
      else if LTrimmed[I] = '}' then
      begin
        Dec(LDepth);
        if LDepth = 0 then
        begin
          LMatchesOuter := False;
          Break;
        end;
      end;
      Inc(I);
    end;
    if LMatchesOuter and (LDepth = 1) then
      Exit(Copy(LTrimmed, 2, N - 2));
  end;
  Result := ABody;
end;

function _IndentBodyLines(const ABody, AIndent, ALinePrefix, AEol: string): string;
var
  LNorm: string;
  LLines: TArray<string>;
  LCount, LStart, LEnd, I, K, LFirstNonEmpty, LLastNonEmpty: Integer;
  LMinIndent, LCurIndent: Integer;
  LTrimLine: string;
begin
  Result := '';
  LNorm := StringReplace(ABody, #13#10, #10, [rfReplaceAll]);
  LNorm := StringReplace(LNorm, #13, #10, [rfReplaceAll]);

  // Split on #10 without string helpers.
  LCount := 0;
  SetLength(LLines, 0);
  LStart := 1;
  for I := 1 to Length(LNorm) do
  begin
    if LNorm[I] = #10 then
    begin
      SetLength(LLines, LCount + 1);
      LLines[LCount] := Copy(LNorm, LStart, I - LStart);
      Inc(LCount);
      LStart := I + 1;
    end;
  end;
  SetLength(LLines, LCount + 1);
  LLines[LCount] := Copy(LNorm, LStart, Length(LNorm) - LStart + 1);
  Inc(LCount);

  // Strip leading and trailing blank lines.
  LFirstNonEmpty := 0;
  while (LFirstNonEmpty < LCount) and (Trim(LLines[LFirstNonEmpty]) = '') do
    Inc(LFirstNonEmpty);
  if LFirstNonEmpty >= LCount then
    Exit('');

  LLastNonEmpty := LCount - 1;
  while (LLastNonEmpty > LFirstNonEmpty) and (Trim(LLines[LLastNonEmpty]) = '') do
    Dec(LLastNonEmpty);

  // Compute common leading whitespace width (in characters) on non-blank lines.
  LMinIndent := MaxInt;
  for I := LFirstNonEmpty to LLastNonEmpty do
  begin
    if Trim(LLines[I]) = '' then
      Continue;
    LCurIndent := 0;
    K := 1;
    while (K <= Length(LLines[I])) and ((LLines[I][K] = ' ') or (LLines[I][K] = #9)) do
    begin
      Inc(LCurIndent);
      Inc(K);
    end;
    if LCurIndent < LMinIndent then
      LMinIndent := LCurIndent;
  end;
  if LMinIndent = MaxInt then
    LMinIndent := 0;

  for I := LFirstNonEmpty to LLastNonEmpty do
  begin
    if I > LFirstNonEmpty then
      Result := Result + AEol;
    if Trim(LLines[I]) = '' then
      Continue;
    LTrimLine := Copy(LLines[I], LMinIndent + 1, MaxInt);
    Result := Result + ALinePrefix + AIndent + LTrimLine;
  end;
end;

function _LeadingWhitespace(const ALine: string): string;
var
  I: Integer;
begin
  I := 1;
  while (I <= Length(ALine)) and ((ALine[I] = ' ') or (ALine[I] = #9)) do
    Inc(I);
  Result := Copy(ALine, 1, I - 1);
end;

procedure PlanCppBody(const ASource: string; const AInfo: TCppMethodInfo;
  const ABody: string; out AOldBlock, ANewBlock: string);
var
  LRawHeader, LEol, LIndent, LPrefix, LStripped, LIndented: string;
begin
  AOldBlock := Copy(ASource, AInfo.HeaderStart,
    AInfo.CloseBrace - AInfo.HeaderStart + 1);
  LRawHeader := Copy(ASource, AInfo.HeaderStart,
    AInfo.OpenBrace - AInfo.HeaderStart);
  LEol := _DetectEol(ASource);
  LIndent := _DetectIndent(ASource);
  LPrefix := _LeadingWhitespace(LRawHeader);
  LStripped := _StripOuterBraces(ABody);
  LIndented := _IndentBodyLines(LStripped, LIndent, LPrefix, LEol);
  if LIndented = '' then
    ANewBlock := LRawHeader + '{' + LEol + LPrefix + '}'
  else
    ANewBlock := LRawHeader + '{' + LEol + LIndented + LEol + LPrefix + '}';
end;

end.
