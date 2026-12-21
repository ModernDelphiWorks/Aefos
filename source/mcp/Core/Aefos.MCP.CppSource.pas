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

  TCppSymbolRef = record
    Name: string;
    Kind: string; // 'class', 'struct', 'function', 'var', 'const', 'type'
    Line: Integer;
  end;

  TCppMemberRef = record
    Name: string;
    Kind: string;       // 'field', 'method', 'property', 'const', 'type'
    Visibility: string; // 'published', 'private', 'protected', 'public'
    Line: Integer;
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

// Plans InsertMethod for a C++Builder header + source pair.
// Reasons on failure: 'class-not-found', 'method-exists', 'malformed-signature',
// 'unbalanced-source'.
function PlanCppMethodInsertion(const AHeaderSource, ACppSource, AClassName,
  ASignature, ABody: string; out ANewHeader, ANewCpp, AMethodName,
  AReason: string): Boolean;

// Returns the #include names in ASource as written (without <> or "").
// Skips #include lines inside comments and string/raw-string literals.
function ParseCppIncludes(const ASource: string): TArray<string>;

// Formats AUnitToAdd as an #include target (<...> or "..."):
// keeps <> or "" when given; project units -> "Foo.h"; dotted RTL/VCL/FMX
// names -> <System.JSON.hpp>; other names -> "Foo.h" (or <Name> if no dot/ext).
function FormatCppInclude(const AUnitToAdd: string;
  const AProjectUnits: TArray<string>): string;

// Inserts an #include line into ASource (AIsHeader=True for .h, False for .cpp).
// Returns True with AChanged=False if the include is already present in either
// <> or "" form.
function PlanCppAddInclude(const ASource, AIncludeExpr: string;
  const AIsHeader: Boolean; out ANewSource: string;
  out AChanged: Boolean): Boolean;

// True if AUnitToRemove is a required include (the unit's own header, <vcl.h>,
// or <fmx.h>).
function IsCppRequiredInclude(const AUnitFileName,
  AUnitToRemove: string): Boolean;

// Removes the #include line matching AUnitToRemove from ASource.
function PlanCppRemoveInclude(const ASource, AUnitToRemove: string;
  out ANewSource: string; out AChanged: Boolean): Boolean;

// Extracts top-level symbols from a C++ .h or .cpp source.
function FindCppSymbolsInUnit(const ASource: string): TArray<TCppSymbolRef>;

// Extracts members (fields, methods, properties, types) of AClassName from a
// C++ header, preserving declaration order (including overloads).
function FindCppClassMembers(const AHeaderSource,
  AClassName: string): TArray<TCppMemberRef>;

// Returns the body inside { ... } of Class::Method (or unqualified Method)
// from a C++ .cpp source, or '' if not found.
function FindCppMethodBody(const ACppSource,
  AMethodName: string): string;

// Returns the first base class name in `class AClassName : public Base` from
// AHeaderSource, or '' if not found or no base class.
function FindCppParentClassName(const AHeaderSource,
  AClassName: string): string;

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

// Scans from P (positioned right after the parameter list's ')') across
// optional qualifiers, trailing return type, or constructor member initialiser
// list to the method body's opening '{'. Returns False on a declaration (';'),
// call (',' or ')' outside an initialiser list), '=', or unbalanced delimiters.
function _FindCppBodyOpenBrace(const ASource: string; P: Integer;
  out AOpenBrace: Integer): Boolean;
var
  N, LClose: Integer;
  LInInitList, LNeedCommaOrBody: Boolean;
begin
  Result := False;
  AOpenBrace := 0;
  N := Length(ASource);
  LInInitList := False;
  LNeedCommaOrBody := False;
  while P <= N do
  begin
    _SkipTrivia(ASource, P);
    if P > N then
      Break;
    if ASource[P] = '{' then
    begin
      if LInInitList and (not LNeedCommaOrBody) then
      begin
        if not _SkipBalancedBraces(ASource, P, LClose) then
          Exit(False);
        P := LClose + 1;
        LNeedCommaOrBody := True;
        Continue;
      end;
      AOpenBrace := P;
      Exit(True);
    end;
    if (ASource[P] = ';') or (ASource[P] = ')') or
       (ASource[P] = '=') or (ASource[P] = '}') then
      Exit(False);
    if ASource[P] = ',' then
    begin
      if not LInInitList then
        Exit(False);
      LNeedCommaOrBody := False;
      Inc(P);
      Continue;
    end;
    if ASource[P] = ':' then
    begin
      if (P + 1 <= N) and (ASource[P + 1] = ':') then
      begin
        Inc(P, 2);
        Continue;
      end;
      if not LInInitList then
      begin
        LInInitList := True;
        LNeedCommaOrBody := False;
        Inc(P);
        Continue;
      end;
      Exit(False);
    end;
    if ASource[P] = '(' then
    begin
      if not _SkipBalancedParens(ASource, P) then
        Exit(False);
      if LInInitList then
        LNeedCommaOrBody := True;
      Continue;
    end;
    if _IsIdentStart(ASource[P]) then
    begin
      while (P <= N) and _IsIdentPart(ASource[P]) do
        Inc(P);
      Continue;
    end;
    if (ASource[P] = '&') or (ASource[P] = '-') or
       (ASource[P] = '>') or (ASource[P] = '*') or
       (ASource[P] = '<') then
    begin
      Inc(P);
      Continue;
    end;
    Exit(False);
  end;
end;

function FindCppMethodDefinition(const ASource, AClassName,
  AMethodName: string; out AInfo: TCppMethodInfo): Boolean;
var
  I, N, P, LIdentStart, LIdentEnd, LOpenBrace, LCloseBrace: Integer;
  LIdent, LMethod: string;
  LIsDestr: Boolean;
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
          LIsDestr := False;
          if (P <= N) and (ASource[P] = '~') then
          begin
            LIsDestr := True;
            Inc(P);
            _SkipTrivia(ASource, P);
          end;
          if (P <= N) and _IsIdentStart(ASource[P]) then
          begin
            LIdentStart := P;
            while (P + 1 <= N) and _IsIdentPart(ASource[P + 1]) do
              Inc(P);
            LMethod := Copy(ASource, LIdentStart, P - LIdentStart + 1);
            if LIsDestr then
              LMethod := '~' + LMethod;
            Inc(P);
            if LMethod = AMethodName then
            begin
              _SkipTrivia(ASource, P);
              if (P <= N) and (ASource[P] = '(') then
              begin
                if not _SkipBalancedParens(ASource, P) then
                  Exit(False);

                if _FindCppBodyOpenBrace(ASource, P, LOpenBrace) then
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

function _IsHorizWs(const C: Char): Boolean;
begin
  Result := (C = ' ') or (C = #9);
end;

function _SkipLineEnd(const ASource: string; var AIndex: Integer): Boolean;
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

function _HasBalancedDelimiters(const ASource: string): Boolean;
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
    if _TrySkipCommentOrLiteral(ASource, I) then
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
          _SkipLineEnd(ASource, I);
          Continue;
        end;
        if (ASource[I] = #13) or (ASource[I] = #10) then
        begin
          _SkipLineEnd(ASource, I);
          Break;
        end;
        Inc(I);
      end;
      LAtLineStart := True;
      Continue;
    end;
    if (ASource[I] = #13) or (ASource[I] = #10) then
    begin
      _SkipLineEnd(ASource, I);
      LAtLineStart := True;
      Continue;
    end;
    if not _IsHorizWs(ASource[I]) then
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

function _TrySkipPreprocessor(const ASource: string; var AIndex: Integer;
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
      _SkipLineEnd(ASource, AIndex);
      Continue;
    end;
    if (ASource[AIndex] = #13) or (ASource[AIndex] = #10) then
      Break;
    Inc(AIndex);
  end;
  Result := True;
end;

function _IsCppTypeKeyword(const S: string): Boolean;
begin
  Result := (S = 'void') or (S = 'bool') or (S = 'char') or (S = 'wchar_t') or
            (S = 'char16_t') or (S = 'char32_t') or (S = 'short') or
            (S = 'int') or (S = 'long') or (S = 'signed') or (S = 'unsigned') or
            (S = 'float') or (S = 'double') or (S = 'auto') or (S = 'const') or
            (S = 'volatile') or (S = 'struct') or (S = 'class') or
            (S = 'enum') or (S = 'typename');
end;

// Tokenizes a C++ fragment into non-trivia tokens (comments/whitespace stripped).
function _TokenizeCppFragment(const AText: string): TArray<string>;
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
    if _IsWhitespace(AText[I]) then
    begin
      Inc(I);
      Continue;
    end;
    if (AText[I] = '/') and (I + 1 <= N) and
       ((AText[I + 1] = '/') or (AText[I + 1] = '*')) then
    begin
      _TrySkipCommentOrLiteral(AText, I);
      Continue;
    end;
    if (AText[I] = '"') or (AText[I] = '''') or
       ((AText[I] = 'R') and (I + 1 <= N) and (AText[I + 1] = '"')) then
    begin
      LStart := I;
      _TrySkipCommentOrLiteral(AText, I);
      AddTok(Copy(AText, LStart, I - LStart));
      Continue;
    end;
    if _IsIdentStart(AText[I]) then
    begin
      LStart := I;
      while (I <= N) and _IsIdentPart(AText[I]) do
        Inc(I);
      AddTok(Copy(AText, LStart, I - LStart));
      Continue;
    end;
    if (AText[I] >= '0') and (AText[I] <= '9') then
    begin
      LStart := I;
      while (I <= N) and (_IsIdentPart(AText[I]) or (AText[I] = '''') or (AText[I] = '.')) do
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

function _NormalizeSingleParamType(const AParamText: string): string;
var
  LTips: TArray<string>;
  LCount, I, LEqIdx, LParen, LAngle, LBracket: Integer;
  LNoDefault, LTok, LPrev: string;
  LLastIsIdent: Boolean;
begin
  // Strip top-level '= default_value'
  LNoDefault := AParamText;
  LParen := 0;
  LAngle := 0;
  LBracket := 0;
  LEqIdx := 0;
  I := 1;
  while I <= Length(AParamText) do
  begin
    if _TrySkipCommentOrLiteral(AParamText, I) then
      Continue;
    if AParamText[I] = '(' then Inc(LParen)
    else if (AParamText[I] = ')') and (LParen > 0) then Dec(LParen)
    else if AParamText[I] = '<' then Inc(LAngle)
    else if (AParamText[I] = '>') and (LAngle > 0) then Dec(LAngle)
    else if AParamText[I] = '[' then Inc(LBracket)
    else if (AParamText[I] = ']') and (LBracket > 0) then Dec(LBracket)
    else if (AParamText[I] = '=') and (LParen = 0) and (LAngle = 0) and (LBracket = 0) then
    begin
      LEqIdx := I;
      Break;
    end;
    Inc(I);
  end;
  if LEqIdx > 0 then
    LNoDefault := Copy(AParamText, 1, LEqIdx - 1);

  LTips := _TokenizeCppFragment(LNoDefault);
  LCount := Length(LTips);
  if LCount = 0 then
    Exit('');

  // Drop trailing parameter name if present
  if LCount >= 2 then
  begin
    LTok := LTips[LCount - 1];
    LPrev := LTips[LCount - 2];
    LLastIsIdent := (Length(LTok) > 0) and _IsIdentStart(LTok[1]) and
                    (not _IsCppTypeKeyword(LTok)) and (LPrev <> '::');
    if LLastIsIdent then
      Dec(LCount);
  end;

  Result := '';
  for I := 0 to LCount - 1 do
  begin
    LTok := LTips[I];
    if Result = '' then
      Result := LTok
    else if (LTok = '*') or (LTok = '&') or (LTok = '&&') or
            (LTok = '::') or (LTok = '<') or (LTok = '>') or
            (LTok = '[') or (LTok = ']') or (LPrev = '::') or
            (LPrev = '<') then
      Result := Result + LTok
    else
      Result := Result + ' ' + LTok;
    LPrev := LTok;
  end;
end;

function _SplitTopLevelParams(const AParamsText: string): TArray<string>;
var
  I, N, LParen, LAngle, LBracket, LStart, LCount: Integer;
  LTrim: string;
begin
  SetLength(Result, 0);
  LTrim := Trim(AParamsText);
  if (LTrim = '') or (LTrim = 'void') then
    Exit;
  N := Length(AParamsText);
  I := 1;
  LStart := 1;
  LParen := 0;
  LAngle := 0;
  LBracket := 0;
  LCount := 0;
  while I <= N do
  begin
    if _TrySkipCommentOrLiteral(AParamsText, I) then
      Continue;
    if AParamsText[I] = '(' then Inc(LParen)
    else if (AParamsText[I] = ')') and (LParen > 0) then Dec(LParen)
    else if AParamsText[I] = '<' then Inc(LAngle)
    else if (AParamsText[I] = '>') and (LAngle > 0) then Dec(LAngle)
    else if AParamsText[I] = '[' then Inc(LBracket)
    else if (AParamsText[I] = ']') and (LBracket > 0) then Dec(LBracket)
    else if (AParamsText[I] = ',') and (LParen = 0) and (LAngle = 0) and (LBracket = 0) then
    begin
      SetLength(Result, LCount + 1);
      Result[LCount] := Trim(Copy(AParamsText, LStart, I - LStart));
      Inc(LCount);
      LStart := I + 1;
    end;
    Inc(I);
  end;
  SetLength(Result, LCount + 1);
  Result[LCount] := Trim(Copy(AParamsText, LStart, N - LStart + 1));
end;

function _NormalizeParamTypes(const AParamsText: string): TArray<string>;
var
  LRaw: TArray<string>;
  I: Integer;
begin
  LRaw := _SplitTopLevelParams(AParamsText);
  SetLength(Result, Length(LRaw));
  for I := 0 to High(LRaw) do
    Result[I] := _NormalizeSingleParamType(LRaw[I]);
end;

function _SameParamTypes(const A, B: TArray<string>): Boolean;
var
  I: Integer;
begin
  if Length(A) <> Length(B) then
    Exit(False);
  for I := 0 to High(A) do
    if A[I] <> B[I] then
      Exit(False);
  Result := True;
end;

function _StripDefaultArg(const AParamText: string): string;
var
  I, N, LParen, LAngle, LBracket: Integer;
begin
  N := Length(AParamText);
  I := 1;
  LParen := 0;
  LAngle := 0;
  LBracket := 0;
  while I <= N do
  begin
    if _TrySkipCommentOrLiteral(AParamText, I) then
      Continue;
    if AParamText[I] = '(' then Inc(LParen)
    else if (AParamText[I] = ')') and (LParen > 0) then Dec(LParen)
    else if AParamText[I] = '<' then Inc(LAngle)
    else if (AParamText[I] = '>') and (LAngle > 0) then Dec(LAngle)
    else if AParamText[I] = '[' then Inc(LBracket)
    else if (AParamText[I] = ']') and (LBracket > 0) then Dec(LBracket)
    else if (AParamText[I] = '=') and (LParen = 0) and (LAngle = 0) and (LBracket = 0) then
      Exit(Trim(Copy(AParamText, 1, I - 1)));
    Inc(I);
  end;
  Result := Trim(AParamText);
end;

type
  TParsedCppSig = record
    Section: string;       // 'private', 'protected', 'public'
    DeclText: string;      // declaration without trailing ';'
    DefHeader: string;     // qualified definition header for .cpp
    MethodName: string;    // e.g. 'DoIt' or '~TForm1'
    ParamTypes: TArray<string>;
    IsConst: Boolean;
  end;

function _ParseCppSignature(const ASignature, AClassName: string;
  out AParsed: TParsedCppSig): Boolean;
var
  LSig, LBefore, LParams, LAfter, LMethodTok: string;
  LColonPos, LOpenParen, LCloseParen, I, LMethodIdx, LQualStart: Integer;
  LPrefix, LTok, LCleanParams, LCleanAfter, LDeclPrefix, LDefPrefix: string;
  LToks, LRawParams, LAfterToks: TArray<string>;
  LDestr, LHasQual: Boolean;
begin
  Result := False;
  AParsed := Default(TParsedCppSig);
  LSig := Trim(ASignature);
  if LSig = '' then
    Exit;

  // Optional leading access specifier: private:, protected:, public:
  AParsed.Section := 'public';
  LColonPos := Pos(':', LSig);
  if (LColonPos > 0) and ((LColonPos = Length(LSig)) or (LSig[LColonPos + 1] <> ':')) then
  begin
    LPrefix := LowerCase(Trim(Copy(LSig, 1, LColonPos - 1)));
    if (LPrefix = 'private') or (LPrefix = 'protected') or (LPrefix = 'public') then
    begin
      AParsed.Section := LPrefix;
      LSig := Trim(Copy(LSig, LColonPos + 1, MaxInt));
    end
    else if LPrefix = '__published' then
      Exit(False);
  end;

  if (LSig <> '') and (LSig[Length(LSig)] = ';') then
    LSig := Trim(Copy(LSig, 1, Length(LSig) - 1));
  if LSig = '' then
    Exit;

  // Find parameter list '(' ... ')'
  LOpenParen := 0;
  I := 1;
  while I <= Length(LSig) do
  begin
    if _TrySkipCommentOrLiteral(LSig, I) then
      Continue;
    if LSig[I] = '(' then
    begin
      LOpenParen := I;
      Break;
    end;
    Inc(I);
  end;
  if LOpenParen = 0 then
    Exit;
  I := LOpenParen;
  if not _SkipBalancedParens(LSig, I) then
    Exit;
  LCloseParen := I - 1;

  LBefore := Trim(Copy(LSig, 1, LOpenParen - 1));
  LParams := Copy(LSig, LOpenParen + 1, LCloseParen - LOpenParen - 1);
  LAfter := Trim(Copy(LSig, LCloseParen + 1, MaxInt));
  if LBefore = '' then
    Exit;

  LToks := _TokenizeCppFragment(LBefore);
  if Length(LToks) = 0 then
    Exit;

  LMethodIdx := High(LToks);
  LMethodTok := LToks[LMethodIdx];
  if (LMethodTok = '') or not _IsIdentStart(LMethodTok[1]) then
    Exit;

  LDestr := (LMethodIdx > 0) and (LToks[LMethodIdx - 1] = '~');
  if LDestr then
  begin
    AParsed.MethodName := '~' + LMethodTok;
    LQualStart := LMethodIdx - 1;
  end
  else
  begin
    AParsed.MethodName := LMethodTok;
    LQualStart := LMethodIdx;
  end;

  LHasQual := (LQualStart >= 2) and (LToks[LQualStart - 1] = '::') and
              (LToks[LQualStart - 2] = AClassName);
  if LHasQual then
    Dec(LQualStart, 2);

  // Validate post-parameter tokens: reject '= default', '= delete', '= 0',
  // or any '{' / ';' after the parameter list.
  LAfterToks := _TokenizeCppFragment(LAfter);
  LCleanAfter := '';
  I := 0;
  while I < Length(LAfterToks) do
  begin
    LTok := LAfterToks[I];
    if (LTok = '{') or (LTok = ';') or (LTok = '=') then
      Exit(False);
    if LTok = 'const' then
      AParsed.IsConst := True;
    if (LTok = 'override') or (LTok = 'final') then
    begin
      Inc(I);
      Continue;
    end;
    if LCleanAfter = '' then
      LCleanAfter := LTok
    else
      LCleanAfter := LCleanAfter + ' ' + LTok;
    Inc(I);
  end;

  AParsed.ParamTypes := _NormalizeParamTypes(LParams);

  LDeclPrefix := '';
  LDefPrefix := '';
  for I := 0 to LQualStart - 1 do
  begin
    LTok := LToks[I];
    if LDeclPrefix = '' then
      LDeclPrefix := LTok
    else if (LTok = '*') or (LTok = '&') or (LTok = '&&') or
            (LTok = '::') or (LTok = '<') or (LTok = '>') or
            (LToks[I - 1] = '::') or (LToks[I - 1] = '<') then
      LDeclPrefix := LDeclPrefix + LTok
    else
      LDeclPrefix := LDeclPrefix + ' ' + LTok;

    if (LTok = 'static') or (LTok = 'virtual') or
       (LTok = 'explicit') or (LTok = 'inline') or (LTok = 'friend') then
      Continue;
    if LDefPrefix = '' then
      LDefPrefix := LTok
    else if (LTok = '*') or (LTok = '&') or (LTok = '&&') or
            (LTok = '::') or (LTok = '<') or (LTok = '>') or
            (LToks[I - 1] = '::') or (LToks[I - 1] = '<') then
      LDefPrefix := LDefPrefix + LTok
    else
      LDefPrefix := LDefPrefix + ' ' + LTok;
  end;

  if LHasQual then
  begin
    if LDeclPrefix <> '' then
      AParsed.DeclText := LDeclPrefix + ' ' + AParsed.MethodName
    else
      AParsed.DeclText := AParsed.MethodName;
    AParsed.DeclText := AParsed.DeclText + '(' + LParams + ')';
    if LAfter <> '' then
      AParsed.DeclText := AParsed.DeclText + ' ' + LAfter;
  end
  else
    AParsed.DeclText := LSig;

  LRawParams := _SplitTopLevelParams(LParams);
  LCleanParams := '';
  for I := 0 to High(LRawParams) do
  begin
    if I > 0 then
      LCleanParams := LCleanParams + ', ';
    LCleanParams := LCleanParams + _StripDefaultArg(LRawParams[I]);
  end;
  if (Length(LRawParams) = 0) and (Trim(LParams) = 'void') then
    LCleanParams := 'void';

  if LDefPrefix <> '' then
    AParsed.DefHeader := LDefPrefix + ' '
  else
    AParsed.DefHeader := '';
  AParsed.DefHeader := AParsed.DefHeader + AClassName + '::' +
    AParsed.MethodName + '(' + LCleanParams + ')';
  if LCleanAfter <> '' then
    AParsed.DefHeader := AParsed.DefHeader + ' ' + LCleanAfter;

  Result := True;
end;

// Locates `class ... AClassName` or `struct ... AClassName` at outer scope
// (ignoring forward declarations and nested classes).
function _FindCppClassSpan(const ASource, AClassName: string;
  out AClassStart, AHeadEnd, AOpenBrace, ACloseBrace: Integer;
  out ABasesText: string): Boolean;
var
  I, N, P, LIdentStart, LIdentEnd, LColonPos: Integer;
  LIdent, LLastIdent: string;
  LAtLineStart: Boolean;
begin
  Result := False;
  AClassStart := 0;
  AHeadEnd := 0;
  AOpenBrace := 0;
  ACloseBrace := 0;
  ABasesText := '';
  if (ASource = '') or (AClassName = '') then
    Exit;

  N := Length(ASource);
  I := 1;
  LAtLineStart := True;
  while I <= N do
  begin
    if _TrySkipCommentOrLiteral(ASource, I) then
    begin
      LAtLineStart := False;
      Continue;
    end;
    if _TrySkipPreprocessor(ASource, I, LAtLineStart) then
    begin
      LAtLineStart := False;
      Continue;
    end;
    if (ASource[I] = #13) or (ASource[I] = #10) then
    begin
      _SkipLineEnd(ASource, I);
      LAtLineStart := True;
      Continue;
    end;
    if not _IsHorizWs(ASource[I]) then
      LAtLineStart := False;

    if _IsIdentStart(ASource[I]) then
    begin
      LIdentStart := I;
      LIdentEnd := I;
      while (LIdentEnd + 1 <= N) and _IsIdentPart(ASource[LIdentEnd + 1]) do
        Inc(LIdentEnd);
      LIdent := Copy(ASource, LIdentStart, LIdentEnd - LIdentStart + 1);

      if (LIdent = 'class') or (LIdent = 'struct') then
      begin
        P := LIdentEnd + 1;
        LLastIdent := '';
        LColonPos := 0;
        while P <= N do
        begin
          _SkipTrivia(ASource, P);
          if P > N then
            Break;
          if ASource[P] = ';' then
          begin
            // Forward declaration
            Inc(P);
            Break;
          end;
          if ASource[P] = '{' then
          begin
            if LLastIdent = AClassName then
            begin
              if not _SkipBalancedBraces(ASource, P, ACloseBrace) then
                Exit(False);
              AClassStart := LIdentStart;
              AHeadEnd := P - 1;
              AOpenBrace := P;
              if LColonPos > 0 then
                ABasesText := Trim(Copy(ASource, LColonPos + 1, P - LColonPos - 1));
              Exit(True);
            end
            else
            begin
              if not _SkipBalancedBraces(ASource, P, ACloseBrace) then
                Exit(False);
              P := ACloseBrace + 1;
              Break;
            end;
          end;
          if (ASource[P] = ':') and (P + 1 <= N) and (ASource[P + 1] <> ':') then
          begin
            if LColonPos = 0 then
              LColonPos := P;
            Inc(P);
            Continue;
          end;
          if _IsIdentStart(ASource[P]) then
          begin
            LIdentStart := P;
            while (P + 1 <= N) and _IsIdentPart(ASource[P + 1]) do
              Inc(P);
            LIdent := Copy(ASource, LIdentStart, P - LIdentStart + 1);
            Inc(P);
            if (LColonPos = 0) and (LIdent <> 'final') then
              LLastIdent := LIdent;
            Continue;
          end;
          if ASource[P] = '(' then
          begin
            if not _SkipBalancedParens(ASource, P) then
              Exit(False);
            Continue;
          end;
          Inc(P);
        end;
        I := P;
        Continue;
      end;

      I := LIdentEnd + 1;
      Continue;
    end;

    Inc(I);
  end;
end;

type
  TCppSectionEnd = record
    Found: Boolean;
    LabelLineStart: Integer;
    InsertOffset: Integer; // offset after the last member (or after label line)
    LabelIndent: string;
    MemberIndent: string;
  end;

function _DirectiveKeyword(const ALine: string; out ARest: string): string;
var
  I, N, LStart: Integer;
begin
  Result := '';
  ARest := '';
  N := Length(ALine);
  I := 1;
  while (I <= N) and _IsHorizWs(ALine[I]) do
    Inc(I);
  if (I > N) or (ALine[I] <> '#') then
    Exit;
  Inc(I);
  while (I <= N) and _IsHorizWs(ALine[I]) do
    Inc(I);
  LStart := I;
  while (I <= N) and _IsIdentPart(ALine[I]) do
    Inc(I);
  Result := Copy(ALine, LStart, I - LStart);
  ARest := Trim(Copy(ALine, I, MaxInt));
end;

// Scans a class body (between AOpenBrace+1 and ACloseBrace-1) for:
// 1. Existing methods matching AMethodName + AParamTypes + AIsConst (AExists := True)
// 2. End offsets for private:, protected:, public: sections
procedure _ScanClassBodyForInsert(const ASource: string;
  const AOpenBrace, ACloseBrace: Integer; const AMethodName: string;
  const AParamTypes: TArray<string>; const AIsConst: Boolean;
  out AExists: Boolean; out ASecPrivate, ASecProtected,
  ASecPublic: TCppSectionEnd);
var
  I, P, LStmtStart, LStmtEnd, LBodyBrace, LDummyClose, LLineStart: Integer;
  LCurSec, LWord, LBefore, LParams, LAfterStr, LName, LIndent, LLine, LDir, LRest: string;
  LOpenParen, LCloseParen, K, LIfDepth: Integer;
  LToks, LAfterToks: TArray<string>;
  LMemIsConst: Boolean;
  procedure UpdateSectionEnd(const ASec: string; const AAfterOffset: Integer;
    const AMemIndent: string);
  begin
    if ASec = 'private' then
    begin
      ASecPrivate.InsertOffset := AAfterOffset;
      if (AMemIndent <> '') and (ASecPrivate.MemberIndent = '') then
        ASecPrivate.MemberIndent := AMemIndent;
    end
    else if ASec = 'protected' then
    begin
      ASecProtected.InsertOffset := AAfterOffset;
      if (AMemIndent <> '') and (ASecProtected.MemberIndent = '') then
        ASecProtected.MemberIndent := AMemIndent;
    end
    else if ASec = 'public' then
    begin
      ASecPublic.InsertOffset := AAfterOffset;
      if (AMemIndent <> '') and (ASecPublic.MemberIndent = '') then
        ASecPublic.MemberIndent := AMemIndent;
    end;
  end;
begin
  AExists := False;
  ASecPrivate := Default(TCppSectionEnd);
  ASecProtected := Default(TCppSectionEnd);
  ASecPublic := Default(TCppSectionEnd);
  LCurSec := 'private';
  LIfDepth := 0;
  I := AOpenBrace + 1;
  while I < ACloseBrace do
  begin
    _SkipTrivia(ASource, I);
    if I >= ACloseBrace then
      Break;
    if ASource[I] = '#' then
    begin
      LLineStart := I;
      _TrySkipPreprocessor(ASource, I, True);
      LLine := Copy(ASource, LLineStart, I - LLineStart);
      _SkipLineEnd(ASource, I);
      LDir := _DirectiveKeyword(LLine, LRest);
      if (LDir = 'if') or (LDir = 'ifdef') or (LDir = 'ifndef') then
        Inc(LIfDepth)
      else if LDir = 'endif' then
      begin
        if LIfDepth > 0 then
          Dec(LIfDepth);
        if LIfDepth = 0 then
          UpdateSectionEnd(LCurSec, I, '');
      end;
      Continue;
    end;

    // Check for access specifier label: private:, protected:, public:, __published:
    if _IsIdentStart(ASource[I]) then
    begin
      P := I;
      while (P + 1 < ACloseBrace) and _IsIdentPart(ASource[P + 1]) do
        Inc(P);
      LWord := Copy(ASource, I, P - I + 1);
      K := P + 1;
      while (K < ACloseBrace) and _IsHorizWs(ASource[K]) do
        Inc(K);
      if (K < ACloseBrace) and (ASource[K] = ':') and
         ((K + 1 >= ACloseBrace) or (ASource[K + 1] <> ':')) and
         ((LWord = 'private') or (LWord = 'protected') or
          (LWord = 'public') or (LWord = '__published')) then
      begin
        LCurSec := LWord;
        LLineStart := _LineStartOfOffset(ASource, I);
        LIndent := _LeadingWhitespace(Copy(ASource, LLineStart, I - LLineStart));
        // Advance past ':' and optional trailing spaces/comment on same line
        I := K + 1;
        while (I < ACloseBrace) and _IsHorizWs(ASource[I]) do
          Inc(I);
        if (I + 1 < ACloseBrace) and (ASource[I] = '/') and (ASource[I + 1] = '/') then
        begin
          while (I < ACloseBrace) and (ASource[I] <> #13) and (ASource[I] <> #10) do
            Inc(I);
        end;
        _SkipLineEnd(ASource, I);
        if LCurSec = 'private' then
        begin
          ASecPrivate.Found := True;
          ASecPrivate.LabelLineStart := LLineStart;
          ASecPrivate.InsertOffset := I;
          ASecPrivate.LabelIndent := LIndent;
        end
        else if LCurSec = 'protected' then
        begin
          ASecProtected.Found := True;
          ASecProtected.LabelLineStart := LLineStart;
          ASecProtected.InsertOffset := I;
          ASecProtected.LabelIndent := LIndent;
        end
        else if LCurSec = 'public' then
        begin
          ASecPublic.Found := True;
          ASecPublic.LabelLineStart := LLineStart;
          ASecPublic.InsertOffset := I;
          ASecPublic.LabelIndent := LIndent;
        end;
        Continue;
      end;
    end;

    // Scan one member statement up to ';' or '{ ... }'
    LStmtStart := I;
    LLineStart := _LineStartOfOffset(ASource, LStmtStart);
    LIndent := _LeadingWhitespace(Copy(ASource, LLineStart, LStmtStart - LLineStart));
    LOpenParen := 0;
    LCloseParen := 0;
    LStmtEnd := 0;
    LBodyBrace := 0;
    while I < ACloseBrace do
    begin
      if _TrySkipCommentOrLiteral(ASource, I) then
        Continue;
      if ASource[I] = '(' then
      begin
        if LOpenParen = 0 then
          LOpenParen := I;
        if not _SkipBalancedParens(ASource, I) then
          Exit;
        if LCloseParen = 0 then
          LCloseParen := I - 1;
        Continue;
      end;
      if ASource[I] = '{' then
      begin
        if LBodyBrace = 0 then
          LBodyBrace := I;
        if not _SkipBalancedBraces(ASource, I, LDummyClose) then
          Exit;
        LStmtEnd := LDummyClose;
        I := LDummyClose + 1;
        // Optional trailing ';' on the same line after class/struct/enum/property
        while (I < ACloseBrace) and _IsHorizWs(ASource[I]) do
          Inc(I);
        if (I < ACloseBrace) and (ASource[I] = ';') then
        begin
          LStmtEnd := I;
          Inc(I);
        end;
        Break;
      end;
      if ASource[I] = ';' then
      begin
        LStmtEnd := I;
        Inc(I);
        Break;
      end;
      Inc(I);
    end;

    if (LOpenParen > 0) and (LCloseParen > LOpenParen) then
    begin
      LBefore := Copy(ASource, LStmtStart, LOpenParen - LStmtStart);
      LToks := _TokenizeCppFragment(LBefore);
      if Length(LToks) > 0 then
      begin
        LName := LToks[High(LToks)];
        if (High(LToks) > 0) and (LToks[High(LToks) - 1] = '~') then
          LName := '~' + LName;
        if LName = AMethodName then
        begin
          LParams := Copy(ASource, LOpenParen + 1, LCloseParen - LOpenParen - 1);
          if _SameParamTypes(_NormalizeParamTypes(LParams), AParamTypes) then
          begin
            if LBodyBrace > LCloseParen then
              LAfterStr := Copy(ASource, LCloseParen + 1, LBodyBrace - LCloseParen - 1)
            else if LStmtEnd > LCloseParen then
              LAfterStr := Copy(ASource, LCloseParen + 1, LStmtEnd - LCloseParen - 1)
            else
              LAfterStr := '';
            LAfterToks := _TokenizeCppFragment(LAfterStr);
            LMemIsConst := False;
            for K := 0 to High(LAfterToks) do
              if LAfterToks[K] = 'const' then
                LMemIsConst := True;
            if LMemIsConst = AIsConst then
            begin
              AExists := True;
              Exit;
            end;
          end;
        end;
      end;
    end;

    // Advance past rest of statement's line ending
    if LStmtEnd > 0 then
    begin
      while (I < ACloseBrace) and _IsHorizWs(ASource[I]) do
        Inc(I);
      if (I + 1 < ACloseBrace) and (ASource[I] = '/') and (ASource[I + 1] = '/') then
        while (I < ACloseBrace) and (ASource[I] <> #13) and (ASource[I] <> #10) do
          Inc(I);
      _SkipLineEnd(ASource, I);
      UpdateSectionEnd(LCurSec, I, LIndent);
    end;
  end;
end;

function _FindLastCppMethodDefEnd(const ASource, AClassName: string): Integer;
var
  I, N, P, LIdentStart, LIdentEnd, LOpenBrace, LCloseBrace: Integer;
  LIdent: string;
begin
  Result := 0;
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
          if (P <= N) and (ASource[P] = '~') then
          begin
            Inc(P);
            _SkipTrivia(ASource, P);
          end;
          if (P <= N) and _IsIdentStart(ASource[P]) then
          begin
            while (P + 1 <= N) and _IsIdentPart(ASource[P + 1]) do
              Inc(P);
            Inc(P);
            _SkipTrivia(ASource, P);
            if (P <= N) and (ASource[P] = '(') then
            begin
              if not _SkipBalancedParens(ASource, P) then
                Exit;
              if _FindCppBodyOpenBrace(ASource, P, LOpenBrace) then
              begin
                if _SkipBalancedBraces(ASource, LOpenBrace, LCloseBrace) then
                begin
                  Result := LCloseBrace;
                  I := LCloseBrace + 1;
                  Continue;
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

function PlanCppMethodInsertion(const AHeaderSource, ACppSource, AClassName,
  ASignature, ABody: string; out ANewHeader, ANewCpp, AMethodName,
  AReason: string): Boolean;
var
  LParsed: TParsedCppSig;
  LClassStart, LHeadEnd, LOpenBrace, LCloseBrace, LCloseLineStart: Integer;
  LBases, LHEol, LHIndent, LCppEol, LCppIndent: string;
  LExists: Boolean;
  LSecPriv, LSecProt, LSecPub, LTargetSec: TCppSectionEnd;
  LLabelIndent, LMemberIndent, LInsertDecl, LDefBlock, LIndentedBody: string;
  LInsertAt, LLastDefClose, LAfterDef: Integer;
begin
  Result := False;
  ANewHeader := AHeaderSource;
  ANewCpp := ACppSource;
  AMethodName := '';
  AReason := '';

  if not _HasBalancedDelimiters(AHeaderSource) then
  begin
    AReason := 'unbalanced-source';
    Exit;
  end;
  if (ACppSource <> '') and (not _HasBalancedDelimiters(ACppSource)) then
  begin
    AReason := 'unbalanced-source';
    Exit;
  end;

  if not _ParseCppSignature(ASignature, AClassName, LParsed) then
  begin
    AReason := 'malformed-signature';
    Exit;
  end;
  AMethodName := LParsed.MethodName;

  if not _FindCppClassSpan(AHeaderSource, AClassName, LClassStart, LHeadEnd,
    LOpenBrace, LCloseBrace, LBases) then
  begin
    AReason := 'class-not-found';
    Exit;
  end;

  _ScanClassBodyForInsert(AHeaderSource, LOpenBrace, LCloseBrace,
    LParsed.MethodName, LParsed.ParamTypes, LParsed.IsConst, LExists,
    LSecPriv, LSecProt, LSecPub);
  if LExists then
  begin
    AReason := 'method-exists';
    Exit;
  end;

  LHEol := _DetectEol(AHeaderSource);
  LHIndent := _DetectIndent(AHeaderSource);

  if LParsed.Section = 'private' then
    LTargetSec := LSecPriv
  else if LParsed.Section = 'protected' then
    LTargetSec := LSecProt
  else
    LTargetSec := LSecPub;

  if LTargetSec.Found then
  begin
    LMemberIndent := LTargetSec.MemberIndent;
    if LMemberIndent = '' then
      LMemberIndent := LTargetSec.LabelIndent + LHIndent;
    LInsertAt := LTargetSec.InsertOffset;
    LInsertDecl := LMemberIndent + LParsed.DeclText + ';' + LHEol;
    if (LInsertAt > 1) and (AHeaderSource[LInsertAt - 1] <> #10) and
       (AHeaderSource[LInsertAt - 1] <> #13) then
      LInsertDecl := LHEol + LInsertDecl;
    ANewHeader := Copy(AHeaderSource, 1, LInsertAt - 1) + LInsertDecl +
      Copy(AHeaderSource, LInsertAt, MaxInt);
  end
  else
  begin
    // Create the missing section right before the closing brace line
    if LSecPub.Found then
      LLabelIndent := LSecPub.LabelIndent
    else if LSecPriv.Found then
      LLabelIndent := LSecPriv.LabelIndent
    else if LSecProt.Found then
      LLabelIndent := LSecProt.LabelIndent
    else
      LLabelIndent := _LeadingWhitespace(Copy(AHeaderSource,
        _LineStartOfOffset(AHeaderSource, LClassStart),
        LClassStart - _LineStartOfOffset(AHeaderSource, LClassStart)));
    LMemberIndent := LLabelIndent + LHIndent;
    LCloseLineStart := _LineStartOfOffset(AHeaderSource, LCloseBrace);
    LInsertDecl := LLabelIndent + LParsed.Section + ':' + LHEol +
      LMemberIndent + LParsed.DeclText + ';' + LHEol;
    ANewHeader := Copy(AHeaderSource, 1, LCloseLineStart - 1) + LInsertDecl +
      Copy(AHeaderSource, LCloseLineStart, MaxInt);
  end;

  // Plan .cpp definition
  LCppEol := _DetectEol(ACppSource);
  LCppIndent := _DetectIndent(ACppSource);
  LIndentedBody := _IndentBodyLines(_StripOuterBraces(ABody), LCppIndent, '', LCppEol);
  if LIndentedBody = '' then
    LDefBlock := LParsed.DefHeader + LCppEol + '{' + LCppEol + '}'
  else
    LDefBlock := LParsed.DefHeader + LCppEol + '{' + LCppEol +
      LIndentedBody + LCppEol + '}';

  LLastDefClose := _FindLastCppMethodDefEnd(ACppSource, AClassName);
  if LLastDefClose > 0 then
  begin
    LAfterDef := LLastDefClose + 1;
    while (LAfterDef <= Length(ACppSource)) and _IsHorizWs(ACppSource[LAfterDef]) do
      Inc(LAfterDef);
    _SkipLineEnd(ACppSource, LAfterDef);
    ANewCpp := Copy(ACppSource, 1, LAfterDef - 1) + LCppEol + LDefBlock +
      LCppEol + Copy(ACppSource, LAfterDef, MaxInt);
  end
  else
  begin
    if ACppSource = '' then
      ANewCpp := LDefBlock + LCppEol
    else if (ACppSource[Length(ACppSource)] = #10) or
            (ACppSource[Length(ACppSource)] = #13) then
      ANewCpp := ACppSource + LCppEol + LDefBlock + LCppEol
    else
      ANewCpp := ACppSource + LCppEol + LCppEol + LDefBlock + LCppEol;
  end;

  Result := True;
end;

function _ExtractIncludeName(const ALine: string; out AName: string): Boolean;
var
  I, N, LStart, LEnd: Integer;
  LClose: Char;
begin
  Result := False;
  AName := '';
  N := Length(ALine);
  I := 1;
  while (I <= N) and _IsHorizWs(ALine[I]) do
    Inc(I);
  if (I > N) or (ALine[I] <> '#') then
    Exit;
  Inc(I);
  while (I <= N) and _IsHorizWs(ALine[I]) do
    Inc(I);
  if Copy(ALine, I, 7) <> 'include' then
    Exit;
  Inc(I, 7);
  if (I <= N) and _IsIdentPart(ALine[I]) then
    Exit;
  while (I <= N) and _IsHorizWs(ALine[I]) do
    Inc(I);
  if I > N then
    Exit;
  if ALine[I] = '"' then
    LClose := '"'
  else if ALine[I] = '<' then
    LClose := '>'
  else
    Exit;
  LStart := I + 1;
  LEnd := LStart;
  while (LEnd <= N) and (ALine[LEnd] <> LClose) do
    Inc(LEnd);
  if LEnd > N then
    Exit;
  AName := Copy(ALine, LStart, LEnd - LStart);
  Result := AName <> '';
end;

function ParseCppIncludes(const ASource: string): TArray<string>;
var
  I, N, LLineStart, LCount: Integer;
  LLine, LName: string;
  LAtLineStart: Boolean;
begin
  SetLength(Result, 0);
  LCount := 0;
  N := Length(ASource);
  I := 1;
  LAtLineStart := True;
  while I <= N do
  begin
    if _TrySkipCommentOrLiteral(ASource, I) then
    begin
      LAtLineStart := False;
      Continue;
    end;
    if LAtLineStart and (ASource[I] = '#') then
    begin
      LLineStart := I;
      while (I <= N) and (ASource[I] <> #13) and (ASource[I] <> #10) do
        Inc(I);
      LLine := Copy(ASource, LLineStart, I - LLineStart);
      if _ExtractIncludeName(LLine, LName) then
      begin
        SetLength(Result, LCount + 1);
        Result[LCount] := LName;
        Inc(LCount);
      end;
      _SkipLineEnd(ASource, I);
      LAtLineStart := True;
      Continue;
    end;
    if (ASource[I] = #13) or (ASource[I] = #10) then
    begin
      _SkipLineEnd(ASource, I);
      LAtLineStart := True;
      Continue;
    end;
    if not _IsHorizWs(ASource[I]) then
      LAtLineStart := False;
    Inc(I);
  end;
end;

function _StripIncludeDelims(const AName: string): string;
var
  S: string;
  N: Integer;
begin
  S := Trim(AName);
  N := Length(S);
  if N >= 2 then
  begin
    if ((S[1] = '<') and (S[N] = '>')) or ((S[1] = '"') and (S[N] = '"')) then
      Exit(Copy(S, 2, N - 2));
  end;
  Result := S;
end;

function FormatCppInclude(const AUnitToAdd: string;
  const AProjectUnits: TArray<string>): string;
var
  S, LBase, LProjFile, LProjBase, LProjExt: string;
  N, I: Integer;
  LInProject: Boolean;
begin
  S := Trim(AUnitToAdd);
  N := Length(S);
  if N >= 2 then
  begin
    if ((S[1] = '<') and (S[N] = '>')) or ((S[1] = '"') and (S[N] = '"')) then
      Exit(S);
  end;
  if S = '' then
    Exit('');

  LBase := ChangeFileExt(ExtractFileName(S), '');
  LInProject := False;
  LProjBase := '';
  LProjExt := '';
  for I := 0 to High(AProjectUnits) do
  begin
    LProjFile := ExtractFileName(AProjectUnits[I]);
    LProjBase := ChangeFileExt(LProjFile, '');
    if SameText(LProjBase, LBase) or SameText(LProjBase, S) or SameText(LProjFile, S) then
    begin
      LProjExt := LowerCase(ExtractFileExt(AProjectUnits[I]));
      LInProject := True;
      Break;
    end;
  end;
  if LInProject then
  begin
    if SameText(ExtractFileExt(S), '.h') or SameText(ExtractFileExt(S), '.hpp') then
      Exit('"' + S + '"');
    if LProjExt = '.pas' then
      Exit('"' + LProjBase + '.hpp"');
    Exit('"' + LProjBase + '.h"');
  end;

  if SameText(ExtractFileExt(S), '.h') or SameText(ExtractFileExt(S), '.hpp') then
    Exit('"' + S + '"');

  // Dotted RTL/VCL/FMX name (e.g. System.JSON) -> <System.JSON.hpp>
  if Pos('.', S) > 0 then
    Exit('<' + S + '.hpp>');

  Result := '"' + S + '.h"';
end;

function PlanCppAddInclude(const ASource, AIncludeExpr: string;
  const AIsHeader: Boolean; out ANewSource: string;
  out AChanged: Boolean): Boolean;
var
  LExisting: TArray<string>;
  LTargetBare, LEol, LInsertLine: string;
  I, N, LLineStart, LLineEnd, LIfDepth, LGuardDepth, LHdrStopEnd, LInsertPos: Integer;
  LLine, LDir, LRest: string;
  LAtLineStart, LSawGuard, LHdrStopInIf: Boolean;
begin
  Result := False;
  AChanged := False;
  ANewSource := ASource;
  if (ASource = '') or (Trim(AIncludeExpr) = '') then
    Exit;

  LTargetBare := _StripIncludeDelims(AIncludeExpr);
  LExisting := ParseCppIncludes(ASource);
  for I := 0 to High(LExisting) do
    if SameText(LExisting[I], LTargetBare) then
    begin
      Result := True;
      AChanged := False;
      Exit;
    end;

  LEol := _DetectEol(ASource);
  LInsertLine := '#include ' + Trim(AIncludeExpr) + LEol;

  N := Length(ASource);
  I := 1;
  LAtLineStart := True;
  LIfDepth := 0;
  LGuardDepth := 0;
  LSawGuard := False;
  LHdrStopEnd := 0;
  LHdrStopInIf := False;
  LInsertPos := 0;

  while I <= N do
  begin
    if _TrySkipCommentOrLiteral(ASource, I) then
    begin
      LAtLineStart := False;
      Continue;
    end;
    if LAtLineStart and (ASource[I] = '#') then
    begin
      LLineStart := I;
      while (I <= N) and (ASource[I] <> #13) and (ASource[I] <> #10) do
        Inc(I);
      LLine := Copy(ASource, LLineStart, I - LLineStart);
      _SkipLineEnd(ASource, I);
      LLineEnd := I;
      LDir := _DirectiveKeyword(LLine, LRest);

      if (LDir = 'if') or (LDir = 'ifdef') or (LDir = 'ifndef') then
      begin
        Inc(LIfDepth);
        if AIsHeader and (not LSawGuard) and (LDir = 'ifndef') and (LIfDepth = 1) then
        begin
          LSawGuard := True;
          LGuardDepth := 1;
          LInsertPos := LLineEnd;
        end;
      end
      else if LDir = 'endif' then
      begin
        if LIfDepth > 0 then
          Dec(LIfDepth);
        if (not AIsHeader) and LHdrStopInIf and (LIfDepth = 0) then
        begin
          LHdrStopInIf := False;
          LHdrStopEnd := LLineEnd;
          LInsertPos := LLineEnd;
        end;
      end
      else if AIsHeader and LSawGuard and (LDir = 'define') and (LIfDepth = LGuardDepth) and
              (LInsertPos <= LLineEnd) then
      begin
        if LInsertPos = 0 then
          LInsertPos := LLineEnd
        else if LInsertPos < LLineEnd then
          LInsertPos := LLineEnd;
      end
      else if AIsHeader and (not LSawGuard) and (LDir = 'pragma') and
              (LowerCase(LRest) = 'once') then
      begin
        LSawGuard := True;
        LGuardDepth := LIfDepth;
        LInsertPos := LLineEnd;
      end
      else if (not AIsHeader) and (LDir = 'pragma') and
              (Pos('hdrstop', LowerCase(LRest)) = 1) then
      begin
        if LIfDepth = 0 then
        begin
          LHdrStopInIf := False;
          LHdrStopEnd := LLineEnd;
          LInsertPos := LLineEnd;
        end
        else
          LHdrStopInIf := True;
      end
      else if LDir = 'include' then
      begin
        if AIsHeader then
        begin
          if LIfDepth = LGuardDepth then
            LInsertPos := LLineEnd;
        end
        else
        begin
          if (LIfDepth = 0) and ((LHdrStopEnd = 0) or (LLineEnd > LHdrStopEnd)) then
            LInsertPos := LLineEnd;
        end;
      end;

      LAtLineStart := True;
      Continue;
    end;
    if (ASource[I] = #13) or (ASource[I] = #10) then
    begin
      _SkipLineEnd(ASource, I);
      LAtLineStart := True;
      Continue;
    end;
    if not _IsHorizWs(ASource[I]) then
      LAtLineStart := False;
    Inc(I);
  end;

  if LInsertPos = 0 then
    LInsertPos := 1;
  if (LInsertPos > 1) and (ASource[LInsertPos - 1] <> #10) and
     (ASource[LInsertPos - 1] <> #13) then
    LInsertLine := LEol + LInsertLine;
  ANewSource := Copy(ASource, 1, LInsertPos - 1) + LInsertLine +
    Copy(ASource, LInsertPos, MaxInt);
  AChanged := True;
  Result := True;
end;

function IsCppRequiredInclude(const AUnitFileName,
  AUnitToRemove: string): Boolean;
var
  LBare, LUnitBase, LUnitH, LUnitHpp: string;
begin
  LBare := _StripIncludeDelims(AUnitToRemove);
  if SameText(LBare, 'vcl.h') or SameText(LBare, 'vcl') or
     SameText(LBare, 'fmx.h') or SameText(LBare, 'fmx') then
    Exit(True);
  LUnitBase := ChangeFileExt(ExtractFileName(AUnitFileName), '');
  LUnitH := ChangeFileExt(ExtractFileName(AUnitFileName), '.h');
  LUnitHpp := ChangeFileExt(ExtractFileName(AUnitFileName), '.hpp');
  Result := SameText(LBare, LUnitH) or SameText(LBare, LUnitHpp) or
            SameText(LBare, LUnitBase);
end;

function _IncludeMatchesTarget(const AIncludeName, ATargetBare: string): Boolean;
begin
  Result := SameText(AIncludeName, ATargetBare) or
            SameText(AIncludeName, ATargetBare + '.h') or
            SameText(AIncludeName, ATargetBare + '.hpp');
end;

function PlanCppRemoveInclude(const ASource, AUnitToRemove: string;
  out ANewSource: string; out AChanged: Boolean): Boolean;
var
  LTargetBare, LLine, LName: string;
  I, N, LLineStart, LFullLineStart, LLineEnd: Integer;
  LAtLineStart: Boolean;
begin
  Result := False;
  AChanged := False;
  ANewSource := ASource;
  if (ASource = '') or (Trim(AUnitToRemove) = '') then
    Exit;

  LTargetBare := _StripIncludeDelims(AUnitToRemove);
  N := Length(ASource);
  I := 1;
  LAtLineStart := True;
  LFullLineStart := 1;
  while I <= N do
  begin
    if _TrySkipCommentOrLiteral(ASource, I) then
    begin
      LAtLineStart := False;
      Continue;
    end;
    if LAtLineStart and (ASource[I] = '#') then
    begin
      LLineStart := I;
      while (I <= N) and (ASource[I] <> #13) and (ASource[I] <> #10) do
        Inc(I);
      LLine := Copy(ASource, LLineStart, I - LLineStart);
      _SkipLineEnd(ASource, I);
      LLineEnd := I;
      if _ExtractIncludeName(LLine, LName) and _IncludeMatchesTarget(LName, LTargetBare) then
      begin
        ANewSource := Copy(ASource, 1, LFullLineStart - 1) +
          Copy(ASource, LLineEnd, MaxInt);
        AChanged := True;
        Exit(True);
      end;
      LAtLineStart := True;
      LFullLineStart := I;
      Continue;
    end;
    if (ASource[I] = #13) or (ASource[I] = #10) then
    begin
      _SkipLineEnd(ASource, I);
      LAtLineStart := True;
      LFullLineStart := I;
      Continue;
    end;
    if not _IsHorizWs(ASource[I]) then
      LAtLineStart := False;
    Inc(I);
  end;
  Result := True;
end;

function FindCppSymbolsInUnit(const ASource: string): TArray<TCppSymbolRef>;
var
  I, N, P, LStmtStart, LClose, LOpenParen, LCount, LCap, LLine: Integer;
  LIdent, LKind, LName: string;
  LIsDecl: Boolean;
  LToks: TArray<string>;
  procedure AddSym(const AName, AKind: string; const ALine: Integer);
  begin
    if AName = '' then
      Exit;
    if LCount >= LCap then
    begin
      if LCap = 0 then LCap := 16 else LCap := LCap * 2;
      SetLength(Result, LCap);
    end;
    Result[LCount].Name := AName;
    Result[LCount].Kind := AKind;
    Result[LCount].Line := ALine;
    Inc(LCount);
  end;
begin
  SetLength(Result, 0);
  LCount := 0;
  LCap := 0;
  N := Length(ASource);
  I := 1;
  while I <= N do
  begin
    _SkipTrivia(ASource, I);
    if I > N then
      Break;
    if ASource[I] = '#' then
    begin
      _TrySkipPreprocessor(ASource, I, True);
      _SkipLineEnd(ASource, I);
      Continue;
    end;
    if (ASource[I] = '"') or (ASource[I] = '''') then
    begin
      _TrySkipCommentOrLiteral(ASource, I);
      Continue;
    end;

    LStmtStart := I;
    LLine := _LineOfOffset(ASource, LStmtStart);
    LOpenParen := 0;
    LIsDecl := False;
    while I <= N do
    begin
      if _TrySkipCommentOrLiteral(ASource, I) then
        Continue;
      if ASource[I] = '(' then
      begin
        if LOpenParen = 0 then
          LOpenParen := I;
        if not _SkipBalancedParens(ASource, I) then
          Break;
        Continue;
      end;
      if ASource[I] = '{' then
      begin
        if not _SkipBalancedBraces(ASource, I, LClose) then
          Break;
        LToks := _TokenizeCppFragment(Copy(ASource, LStmtStart, I - LStmtStart));
        if (Length(LToks) >= 2) and ((LToks[0] = 'class') or (LToks[0] = 'struct')) then
        begin
          LKind := LToks[0];
          LName := '';
          P := 1;
          while P < Length(LToks) do
          begin
            if LToks[P] = ':' then
              Break;
            if _IsIdentStart(LToks[P][1]) and (LToks[P] <> 'final') then
              LName := LToks[P];
            Inc(P);
          end;
          AddSym(LName, LKind, LLine);
        end
        else if (Length(LToks) >= 2) and (LToks[0] = 'enum') then
        begin
          LName := LToks[1];
          if (LName = 'class') and (Length(LToks) >= 3) then
            LName := LToks[2];
          AddSym(LName, 'type', LLine);
        end
        else if LOpenParen > 0 then
        begin
          LToks := _TokenizeCppFragment(Copy(ASource, LStmtStart, LOpenParen - LStmtStart));
          if Length(LToks) > 0 then
          begin
            LName := LToks[High(LToks)];
            if (High(LToks) >= 2) and (LToks[High(LToks) - 1] = '::') then
              LName := LToks[High(LToks) - 2] + '::' + LName;
            AddSym(LName, 'function', LLine);
          end;
        end;
        I := LClose + 1;
        _SkipTrivia(ASource, I);
        if (I <= N) and (ASource[I] = ';') then
          Inc(I);
        LIsDecl := True;
        Break;
      end;
      if ASource[I] = ';' then
      begin
        LToks := _TokenizeCppFragment(Copy(ASource, LStmtStart, I - LStmtStart));
        if Length(LToks) > 0 then
        begin
          LIdent := LToks[0];
          if (LIdent = 'typedef') or (LIdent = 'using') then
            AddSym(LToks[High(LToks)], 'type', LLine)
          else if (LIdent <> 'class') and (LIdent <> 'struct') and
                  (LIdent <> 'namespace') then
          begin
            if LOpenParen > 0 then
            begin
              LToks := _TokenizeCppFragment(Copy(ASource, LStmtStart, LOpenParen - LStmtStart));
              if Length(LToks) > 0 then
                AddSym(LToks[High(LToks)], 'function', LLine);
            end
            else if (Length(LToks) >= 2) and _IsIdentStart(LToks[High(LToks)][1]) then
              AddSym(LToks[High(LToks)], 'var', LLine);
          end;
        end;
        Inc(I);
        LIsDecl := True;
        Break;
      end;
      Inc(I);
    end;
    if not LIsDecl then
      Inc(I);
  end;
  SetLength(Result, LCount);
end;

function _LastIdentInTokens(const AToks: TArray<string>;
  const AEndExclusive: Integer): string;
var
  K: Integer;
begin
  Result := '';
  for K := 0 to AEndExclusive - 1 do
    if (Length(AToks[K]) > 0) and _IsIdentStart(AToks[K][1]) then
      Result := AToks[K];
end;

function _ExtractFieldDeclaratorName(const APart: string): string;
var
  I, N, LParen, LAngle, LBracket, LBrace, LCut: Integer;
  LToks: TArray<string>;
begin
  Result := '';
  N := Length(APart);
  LParen := 0;
  LAngle := 0;
  LBracket := 0;
  LBrace := 0;
  LCut := N + 1;
  I := 1;
  while I <= N do
  begin
    if _TrySkipCommentOrLiteral(APart, I) then
      Continue;
    if APart[I] = '(' then Inc(LParen)
    else if (APart[I] = ')') and (LParen > 0) then Dec(LParen)
    else if APart[I] = '<' then Inc(LAngle)
    else if (APart[I] = '>') and (LAngle > 0) then Dec(LAngle)
    else if APart[I] = '[' then
    begin
      if (LParen = 0) and (LAngle = 0) and (LBracket = 0) and (LBrace = 0) then
      begin
        LCut := I;
        Break;
      end;
      Inc(LBracket);
    end
    else if (APart[I] = ']') and (LBracket > 0) then Dec(LBracket)
    else if APart[I] = '{' then
    begin
      if (LParen = 0) and (LAngle = 0) and (LBracket = 0) and (LBrace = 0) then
      begin
        LCut := I;
        Break;
      end;
      Inc(LBrace);
    end
    else if (APart[I] = '}') and (LBrace > 0) then Dec(LBrace)
    else if (LParen = 0) and (LAngle = 0) and (LBracket = 0) and (LBrace = 0) then
    begin
      if APart[I] = '=' then
      begin
        LCut := I;
        Break;
      end;
      if APart[I] = ':' then
      begin
        if (I + 1 <= N) and (APart[I + 1] = ':') then
        begin
          Inc(I, 2);
          Continue;
        end;
        LCut := I;
        Break;
      end;
    end;
    Inc(I);
  end;
  LToks := _TokenizeCppFragment(Copy(APart, 1, LCut - 1));
  Result := _LastIdentInTokens(LToks, Length(LToks));
end;

function _SplitTopLevelDecls(const AStmtText: string): TArray<string>;
var
  I, N, LParen, LAngle, LBracket, LBrace, LStart, LCount: Integer;
begin
  SetLength(Result, 0);
  N := Length(AStmtText);
  I := 1;
  LStart := 1;
  LParen := 0;
  LAngle := 0;
  LBracket := 0;
  LBrace := 0;
  LCount := 0;
  while I <= N do
  begin
    if _TrySkipCommentOrLiteral(AStmtText, I) then
      Continue;
    if AStmtText[I] = '(' then Inc(LParen)
    else if (AStmtText[I] = ')') and (LParen > 0) then Dec(LParen)
    else if AStmtText[I] = '<' then Inc(LAngle)
    else if (AStmtText[I] = '>') and (LAngle > 0) then Dec(LAngle)
    else if AStmtText[I] = '[' then Inc(LBracket)
    else if (AStmtText[I] = ']') and (LBracket > 0) then Dec(LBracket)
    else if AStmtText[I] = '{' then Inc(LBrace)
    else if (AStmtText[I] = '}') and (LBrace > 0) then Dec(LBrace)
    else if (AStmtText[I] = ',') and (LParen = 0) and (LAngle = 0) and
            (LBracket = 0) and (LBrace = 0) then
    begin
      SetLength(Result, LCount + 1);
      Result[LCount] := Trim(Copy(AStmtText, LStart, I - LStart));
      Inc(LCount);
      LStart := I + 1;
    end;
    Inc(I);
  end;
  SetLength(Result, LCount + 1);
  Result[LCount] := Trim(Copy(AStmtText, LStart, N - LStart + 1));
end;

function FindCppClassMembers(const AHeaderSource,
  AClassName: string): TArray<TCppMemberRef>;
var
  LClassStart, LHeadEnd, LOpenBrace, LCloseBrace: Integer;
  LBases, LCurVis, LWord, LName, LBefore, LStmtText: string;
  I, P, K, LStmtStart, LStmtEnd, LDummyClose, LOpenParen, LParenEnd, LAfterParen, LLine, LCount, LCap: Integer;
  LToks, LInnerToks, LParts: TArray<string>;
  LHasPtr: Boolean;
  procedure AddMem(const AName, AKind, AVis: string; const ALine: Integer);
  begin
    if AName = '' then
      Exit;
    if LCount >= LCap then
    begin
      if LCap = 0 then LCap := 16 else LCap := LCap * 2;
      SetLength(Result, LCap);
    end;
    Result[LCount].Name := AName;
    Result[LCount].Kind := AKind;
    Result[LCount].Visibility := AVis;
    Result[LCount].Line := ALine;
    Inc(LCount);
  end;
begin
  SetLength(Result, 0);
  LCount := 0;
  LCap := 0;
  if not _FindCppClassSpan(AHeaderSource, AClassName, LClassStart, LHeadEnd,
    LOpenBrace, LCloseBrace, LBases) then
    Exit;

  if Copy(AHeaderSource, LClassStart, 6) = 'struct' then
    LCurVis := 'public'
  else
    LCurVis := 'private';

  I := LOpenBrace + 1;
  while I < LCloseBrace do
  begin
    _SkipTrivia(AHeaderSource, I);
    if I >= LCloseBrace then
      Break;
    if AHeaderSource[I] = '#' then
    begin
      _TrySkipPreprocessor(AHeaderSource, I, True);
      Continue;
    end;

    if _IsIdentStart(AHeaderSource[I]) then
    begin
      P := I;
      while (P + 1 < LCloseBrace) and _IsIdentPart(AHeaderSource[P + 1]) do
        Inc(P);
      LWord := Copy(AHeaderSource, I, P - I + 1);
      K := P + 1;
      while (K < LCloseBrace) and _IsHorizWs(AHeaderSource[K]) do
        Inc(K);
      if (K < LCloseBrace) and (AHeaderSource[K] = ':') and
         ((K + 1 >= LCloseBrace) or (AHeaderSource[K + 1] <> ':')) and
         ((LWord = 'private') or (LWord = 'protected') or
          (LWord = 'public') or (LWord = '__published')) then
      begin
        if LWord = '__published' then
          LCurVis := 'published'
        else
          LCurVis := LWord;
        I := K + 1;
        Continue;
      end;
    end;

    LStmtStart := I;
    LLine := _LineOfOffset(AHeaderSource, LStmtStart);
    LOpenParen := 0;
    LStmtEnd := 0;
    while I < LCloseBrace do
    begin
      if _TrySkipCommentOrLiteral(AHeaderSource, I) then
        Continue;
      if AHeaderSource[I] = '(' then
      begin
        if LOpenParen = 0 then
          LOpenParen := I;
        if not _SkipBalancedParens(AHeaderSource, I) then
          Exit;
        Continue;
      end;
      if AHeaderSource[I] = '{' then
      begin
        if not _SkipBalancedBraces(AHeaderSource, I, LDummyClose) then
          Exit;
        LStmtEnd := LDummyClose;
        I := LDummyClose + 1;
        while (I < LCloseBrace) and _IsHorizWs(AHeaderSource[I]) do
          Inc(I);
        if (I < LCloseBrace) and (AHeaderSource[I] = ',') and (LOpenParen = 0) then
        begin
          Inc(I);
          Continue;
        end;
        if (I < LCloseBrace) and (AHeaderSource[I] = ';') then
        begin
          LStmtEnd := I;
          Inc(I);
        end;
        Break;
      end;
      if AHeaderSource[I] = ';' then
      begin
        LStmtEnd := I;
        Inc(I);
        Break;
      end;
      Inc(I);
    end;

    if LStmtEnd > LStmtStart then
    begin
      if LOpenParen > 0 then
      begin
        LBefore := Copy(AHeaderSource, LStmtStart, LOpenParen - LStmtStart);
        LToks := _TokenizeCppFragment(LBefore);
        if (Length(LToks) > 0) and (LToks[0] = 'friend') then
          Continue;

        LParenEnd := LOpenParen;
        if _SkipBalancedParens(AHeaderSource, LParenEnd) then
        begin
          LInnerToks := _TokenizeCppFragment(
            Copy(AHeaderSource, LOpenParen + 1, LParenEnd - LOpenParen - 2));
          LHasPtr := False;
          for K := 0 to High(LInnerToks) do
            if (LInnerToks[K] = '*') or (LInnerToks[K] = '^') then
              LHasPtr := True;
          LAfterParen := LParenEnd;
          _SkipTrivia(AHeaderSource, LAfterParen);

          if (Length(LToks) > 0) and (LToks[0] = 'typedef') then
          begin
            LName := _LastIdentInTokens(LInnerToks, Length(LInnerToks));
            AddMem(LName, 'type', LCurVis, LLine);
            Continue;
          end;

          if LHasPtr and (LAfterParen < LCloseBrace) and
             (AHeaderSource[LAfterParen] = '(') then
          begin
            LName := _LastIdentInTokens(LInnerToks, Length(LInnerToks));
            AddMem(LName, 'field', LCurVis, LLine);
            Continue;
          end;
        end;

        if Length(LToks) > 0 then
        begin
          LName := LToks[High(LToks)];
          if (High(LToks) > 0) and (LToks[High(LToks) - 1] = '~') then
            LName := '~' + LName;
          AddMem(LName, 'method', LCurVis, LLine);
        end;
      end
      else
      begin
        LStmtText := Copy(AHeaderSource, LStmtStart, LStmtEnd - LStmtStart);
        LToks := _TokenizeCppFragment(LStmtText);
        if Length(LToks) > 0 then
        begin
          if LToks[0] = 'friend' then
            Continue
          else if LToks[0] = '__property' then
          begin
            LName := '';
            for K := 1 to High(LToks) do
            begin
              if (LToks[K] = '=') or (LToks[K] = '[') or (LToks[K] = ';') then
                Break;
              if _IsIdentStart(LToks[K][1]) then
                LName := LToks[K];
            end;
            AddMem(LName, 'property', LCurVis, LLine);
          end
          else if LToks[0] = 'typedef' then
          begin
            K := 1;
            while (K <= High(LToks)) and (LToks[K] <> '[') do
              Inc(K);
            AddMem(_LastIdentInTokens(LToks, K), 'type', LCurVis, LLine);
          end
          else if (LToks[0] = 'using') or (LToks[0] = 'class') or
                  (LToks[0] = 'struct') or (LToks[0] = 'enum') then
          begin
            if (LToks[0] = 'enum') and (Length(LToks) >= 3) and (LToks[1] = 'class') then
              AddMem(LToks[2], 'type', LCurVis, LLine)
            else if Length(LToks) >= 2 then
              AddMem(LToks[1], 'type', LCurVis, LLine);
          end
          else
          begin
            LParts := _SplitTopLevelDecls(LStmtText);
            for K := 0 to High(LParts) do
            begin
              LName := _ExtractFieldDeclaratorName(LParts[K]);
              if LName <> '' then
                AddMem(LName, 'field', LCurVis, LLine);
            end;
          end;
        end;
      end;
    end;
  end;
  SetLength(Result, LCount);
end;

function FindCppMethodBody(const ACppSource,
  AMethodName: string): string;
var
  LPos, I, N, P, LIdentStart, LIdentEnd, LOpenBrace, LCloseBrace: Integer;
  LQuery, LClassName, LMethodName, LIdent, LMethodMatched: string;
  LInfo: TCppMethodInfo;
  LIsDestr: Boolean;
begin
  Result := '';
  if (ACppSource = '') or (Trim(AMethodName) = '') then
    Exit;

  LQuery := Trim(AMethodName);
  if (Pos('::', LQuery) = 0) and (Pos('.', LQuery) > 0) then
    LQuery := StringReplace(LQuery, '.', '::', [rfReplaceAll]);

  LPos := Pos('::', LQuery);
  if LPos > 0 then
  begin
    LClassName := Trim(Copy(LQuery, 1, LPos - 1));
    LMethodName := Trim(Copy(LQuery, LPos + 2, MaxInt));
    if FindCppMethodDefinition(ACppSource, LClassName, LMethodName, LInfo) then
      Result := Trim(Copy(ACppSource, LInfo.OpenBrace + 1,
        LInfo.CloseBrace - LInfo.OpenBrace - 1));
    Exit;
  end;

  // Unqualified method name: match either Class::Method or free Method(...)
  LMethodName := LQuery;
  N := Length(ACppSource);
  I := 1;
  while I <= N do
  begin
    if _TrySkipCommentOrLiteral(ACppSource, I) then
      Continue;
    if _IsIdentStart(ACppSource[I]) then
    begin
      LIdentStart := I;
      LIdentEnd := I;
      while (LIdentEnd + 1 <= N) and _IsIdentPart(ACppSource[LIdentEnd + 1]) do
        Inc(LIdentEnd);
      LIdent := Copy(ACppSource, LIdentStart, LIdentEnd - LIdentStart + 1);
      P := LIdentEnd + 1;
      _SkipTrivia(ACppSource, P);
      LMethodMatched := '';
      if (P + 1 <= N) and (ACppSource[P] = ':') and (ACppSource[P + 1] = ':') then
      begin
        Inc(P, 2);
        _SkipTrivia(ACppSource, P);
        LIsDestr := False;
        if (P <= N) and (ACppSource[P] = '~') then
        begin
          LIsDestr := True;
          Inc(P);
          _SkipTrivia(ACppSource, P);
        end;
        if (P <= N) and _IsIdentStart(ACppSource[P]) then
        begin
          LIdentStart := P;
          while (P + 1 <= N) and _IsIdentPart(ACppSource[P + 1]) do
            Inc(P);
          LMethodMatched := Copy(ACppSource, LIdentStart, P - LIdentStart + 1);
          if LIsDestr then
            LMethodMatched := '~' + LMethodMatched;
          Inc(P);
        end;
      end
      else
        LMethodMatched := LIdent;

      if LMethodMatched = LMethodName then
      begin
        _SkipTrivia(ACppSource, P);
        if (P <= N) and (ACppSource[P] = '(') then
        begin
          if not _SkipBalancedParens(ACppSource, P) then
            Exit('');
          if _FindCppBodyOpenBrace(ACppSource, P, LOpenBrace) then
          begin
            if _SkipBalancedBraces(ACppSource, LOpenBrace, LCloseBrace) then
              Exit(Trim(Copy(ACppSource, LOpenBrace + 1,
                LCloseBrace - LOpenBrace - 1)));
          end;
        end;
      end;
      I := LIdentEnd + 1;
      Continue;
    end;
    Inc(I);
  end;
end;

function FindCppParentClassName(const AHeaderSource,
  AClassName: string): string;
var
  LClassStart, LHeadEnd, LOpenBrace, LCloseBrace, I: Integer;
  LBases: string;
  LToks: TArray<string>;
begin
  Result := '';
  if not _FindCppClassSpan(AHeaderSource, AClassName, LClassStart, LHeadEnd,
    LOpenBrace, LCloseBrace, LBases) then
    Exit;
  if LBases = '' then
    Exit;
  LToks := _TokenizeCppFragment(LBases);
  for I := 0 to High(LToks) do
  begin
    if (LToks[I] = 'public') or (LToks[I] = 'protected') or
       (LToks[I] = 'private') or (LToks[I] = 'virtual') then
      Continue;
    if _IsIdentStart(LToks[I][1]) then
      Exit(LToks[I]);
  end;
end;

end.
