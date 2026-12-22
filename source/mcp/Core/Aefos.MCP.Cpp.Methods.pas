unit Aefos.MCP.Cpp.Methods;
{$IFDEF FPC}{$mode delphiunicode}{$H+}{$ENDIF}

{
  Pure C++ method-definition lookup, body inspection/planning, signature
  parsing, and header+source method insertion planning for C++Builder modules.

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

// Plans InsertMethod for a C++Builder header + source pair.
// Reasons on failure: 'class-not-found', 'method-exists', 'malformed-signature',
// 'unbalanced-source'.
function PlanCppMethodInsertion(const AHeaderSource, ACppSource, AClassName,
  ASignature, ABody: string; out ANewHeader, ANewCpp, AMethodName,
  AReason: string): Boolean;

// Returns the body inside { ... } of Class::Method (or unqualified Method)
// from a C++ .cpp source, or '' if not found.
function FindCppMethodBody(const ACppSource,
  AMethodName: string): string;

implementation

uses
  Aefos.MCP.Cpp.Lexer,
  Aefos.MCP.Cpp.Classes;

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
    CppSkipTrivia(ASource, P);
    if P > N then
      Break;
    if ASource[P] = '{' then
    begin
      if LInInitList and (not LNeedCommaOrBody) then
      begin
        if not CppSkipBalancedBraces(ASource, P, LClose) then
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
      if not CppSkipBalancedParens(ASource, P) then
        Exit(False);
      if LInInitList then
        LNeedCommaOrBody := True;
      Continue;
    end;
    if CppIsIdentStart(ASource[P]) then
    begin
      while (P <= N) and CppIsIdentPart(ASource[P]) do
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
    if CppTrySkipCommentOrLiteral(ASource, I) then
      Continue;

    if CppIsIdentStart(ASource[I]) then
    begin
      LIdentStart := I;
      LIdentEnd := I;
      while (LIdentEnd + 1 <= N) and CppIsIdentPart(ASource[LIdentEnd + 1]) do
        Inc(LIdentEnd);
      LIdent := Copy(ASource, LIdentStart, LIdentEnd - LIdentStart + 1);

      if LIdent = AClassName then
      begin
        P := LIdentEnd + 1;
        CppSkipTrivia(ASource, P);
        if (P + 1 <= N) and (ASource[P] = ':') and (ASource[P + 1] = ':') then
        begin
          Inc(P, 2);
          CppSkipTrivia(ASource, P);
          LIsDestr := False;
          if (P <= N) and (ASource[P] = '~') then
          begin
            LIsDestr := True;
            Inc(P);
            CppSkipTrivia(ASource, P);
          end;
          if (P <= N) and CppIsIdentStart(ASource[P]) then
          begin
            LIdentStart := P;
            while (P + 1 <= N) and CppIsIdentPart(ASource[P + 1]) do
              Inc(P);
            LMethod := Copy(ASource, LIdentStart, P - LIdentStart + 1);
            if LIsDestr then
              LMethod := '~' + LMethod;
            Inc(P);
            if LMethod = AMethodName then
            begin
              CppSkipTrivia(ASource, P);
              if (P <= N) and (ASource[P] = '(') then
              begin
                if not CppSkipBalancedParens(ASource, P) then
                  Exit(False);

                if _FindCppBodyOpenBrace(ASource, P, LOpenBrace) then
                begin
                  if not CppSkipBalancedBraces(ASource, LOpenBrace, LCloseBrace) then
                    Exit(False);
                  AInfo.HeaderStart := CppLineStartOfOffset(ASource, I);
                  AInfo.OpenBrace := LOpenBrace;
                  AInfo.CloseBrace := LCloseBrace;
                  AInfo.Line := CppLineOfOffset(ASource, AInfo.HeaderStart);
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
    if not CppIsWhitespace(ASource[K]) then
      Exit(False);
  Result := True;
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
      if CppTrySkipCommentOrLiteral(LTrimmed, I) then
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
  LCount, LStart, I, K, LFirstNonEmpty, LLastNonEmpty: Integer;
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

procedure PlanCppBody(const ASource: string; const AInfo: TCppMethodInfo;
  const ABody: string; out AOldBlock, ANewBlock: string);
var
  LRawHeader, LEol, LIndent, LPrefix, LStripped, LIndented: string;
begin
  AOldBlock := Copy(ASource, AInfo.HeaderStart,
    AInfo.CloseBrace - AInfo.HeaderStart + 1);
  LRawHeader := Copy(ASource, AInfo.HeaderStart,
    AInfo.OpenBrace - AInfo.HeaderStart);
  LEol := CppDetectEol(ASource);
  LIndent := CppDetectIndent(ASource);
  LPrefix := CppLeadingWhitespace(LRawHeader);
  LStripped := _StripOuterBraces(ABody);
  LIndented := _IndentBodyLines(LStripped, LIndent, LPrefix, LEol);
  if LIndented = '' then
    ANewBlock := LRawHeader + '{' + LEol + LPrefix + '}'
  else
    ANewBlock := LRawHeader + '{' + LEol + LIndented + LEol + LPrefix + '}';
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
    if CppTrySkipCommentOrLiteral(AParamText, I) then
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

  LTips := CppTokenizeFragment(LNoDefault);
  LCount := Length(LTips);
  if LCount = 0 then
    Exit('');

  // Drop trailing parameter name if present
  if LCount >= 2 then
  begin
    LTok := LTips[LCount - 1];
    LPrev := LTips[LCount - 2];
    LLastIsIdent := (Length(LTok) > 0) and CppIsIdentStart(LTok[1]) and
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
    if CppTrySkipCommentOrLiteral(AParamsText, I) then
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
    if CppTrySkipCommentOrLiteral(AParamText, I) then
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
    if CppTrySkipCommentOrLiteral(LSig, I) then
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
  if not CppSkipBalancedParens(LSig, I) then
    Exit;
  LCloseParen := I - 1;

  LBefore := Trim(Copy(LSig, 1, LOpenParen - 1));
  LParams := Copy(LSig, LOpenParen + 1, LCloseParen - LOpenParen - 1);
  LAfter := Trim(Copy(LSig, LCloseParen + 1, MaxInt));
  if LBefore = '' then
    Exit;

  LToks := CppTokenizeFragment(LBefore);
  if Length(LToks) = 0 then
    Exit;

  LMethodIdx := High(LToks);
  LMethodTok := LToks[LMethodIdx];
  if (LMethodTok = '') or not CppIsIdentStart(LMethodTok[1]) then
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
  LAfterToks := CppTokenizeFragment(LAfter);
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

type
  TCppSectionEnd = record
    Found: Boolean;
    LabelLineStart: Integer;
    InsertOffset: Integer; // offset after the last member (or after label line)
    LabelIndent: string;
    MemberIndent: string;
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
    CppSkipTrivia(ASource, I);
    if I >= ACloseBrace then
      Break;
    if ASource[I] = '#' then
    begin
      LLineStart := I;
      CppTrySkipPreprocessor(ASource, I, True);
      LLine := Copy(ASource, LLineStart, I - LLineStart);
      CppSkipLineEnd(ASource, I);
      LDir := CppDirectiveKeyword(LLine, LRest);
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
    if CppIsIdentStart(ASource[I]) then
    begin
      P := I;
      while (P + 1 < ACloseBrace) and CppIsIdentPart(ASource[P + 1]) do
        Inc(P);
      LWord := Copy(ASource, I, P - I + 1);
      K := P + 1;
      while (K < ACloseBrace) and CppIsHorizWs(ASource[K]) do
        Inc(K);
      if (K < ACloseBrace) and (ASource[K] = ':') and
         ((K + 1 >= ACloseBrace) or (ASource[K + 1] <> ':')) and
         ((LWord = 'private') or (LWord = 'protected') or
          (LWord = 'public') or (LWord = '__published')) then
      begin
        LCurSec := LWord;
        LLineStart := CppLineStartOfOffset(ASource, I);
        LIndent := CppLeadingWhitespace(Copy(ASource, LLineStart, I - LLineStart));
        // Advance past ':' and optional trailing spaces/comment on same line
        I := K + 1;
        while (I < ACloseBrace) and CppIsHorizWs(ASource[I]) do
          Inc(I);
        if (I + 1 < ACloseBrace) and (ASource[I] = '/') and (ASource[I + 1] = '/') then
        begin
          while (I < ACloseBrace) and (ASource[I] <> #13) and (ASource[I] <> #10) do
            Inc(I);
        end;
        CppSkipLineEnd(ASource, I);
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
    LLineStart := CppLineStartOfOffset(ASource, LStmtStart);
    LIndent := CppLeadingWhitespace(Copy(ASource, LLineStart, LStmtStart - LLineStart));
    LOpenParen := 0;
    LCloseParen := 0;
    LStmtEnd := 0;
    LBodyBrace := 0;
    while I < ACloseBrace do
    begin
      if CppTrySkipCommentOrLiteral(ASource, I) then
        Continue;
      if ASource[I] = '(' then
      begin
        if LOpenParen = 0 then
          LOpenParen := I;
        if not CppSkipBalancedParens(ASource, I) then
          Exit;
        if LCloseParen = 0 then
          LCloseParen := I - 1;
        Continue;
      end;
      if ASource[I] = '{' then
      begin
        if LBodyBrace = 0 then
          LBodyBrace := I;
        if not CppSkipBalancedBraces(ASource, I, LDummyClose) then
          Exit;
        LStmtEnd := LDummyClose;
        I := LDummyClose + 1;
        // Optional trailing ';' on the same line after class/struct/enum/property
        while (I < ACloseBrace) and CppIsHorizWs(ASource[I]) do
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
      LToks := CppTokenizeFragment(LBefore);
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
            LAfterToks := CppTokenizeFragment(LAfterStr);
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
      while (I < ACloseBrace) and CppIsHorizWs(ASource[I]) do
        Inc(I);
      if (I + 1 < ACloseBrace) and (ASource[I] = '/') and (ASource[I + 1] = '/') then
        while (I < ACloseBrace) and (ASource[I] <> #13) and (ASource[I] <> #10) do
          Inc(I);
      CppSkipLineEnd(ASource, I);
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
    if CppTrySkipCommentOrLiteral(ASource, I) then
      Continue;
    if CppIsIdentStart(ASource[I]) then
    begin
      LIdentStart := I;
      LIdentEnd := I;
      while (LIdentEnd + 1 <= N) and CppIsIdentPart(ASource[LIdentEnd + 1]) do
        Inc(LIdentEnd);
      LIdent := Copy(ASource, LIdentStart, LIdentEnd - LIdentStart + 1);
      if LIdent = AClassName then
      begin
        P := LIdentEnd + 1;
        CppSkipTrivia(ASource, P);
        if (P + 1 <= N) and (ASource[P] = ':') and (ASource[P + 1] = ':') then
        begin
          Inc(P, 2);
          CppSkipTrivia(ASource, P);
          if (P <= N) and (ASource[P] = '~') then
          begin
            Inc(P);
            CppSkipTrivia(ASource, P);
          end;
          if (P <= N) and CppIsIdentStart(ASource[P]) then
          begin
            while (P + 1 <= N) and CppIsIdentPart(ASource[P + 1]) do
              Inc(P);
            Inc(P);
            CppSkipTrivia(ASource, P);
            if (P <= N) and (ASource[P] = '(') then
            begin
              if not CppSkipBalancedParens(ASource, P) then
                Exit;
              if _FindCppBodyOpenBrace(ASource, P, LOpenBrace) then
              begin
                if CppSkipBalancedBraces(ASource, LOpenBrace, LCloseBrace) then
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

  if not CppHasBalancedDelimiters(AHeaderSource) then
  begin
    AReason := 'unbalanced-source';
    Exit;
  end;
  if (ACppSource <> '') and (not CppHasBalancedDelimiters(ACppSource)) then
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

  if not CppFindClassSpan(AHeaderSource, AClassName, LClassStart, LHeadEnd,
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

  LHEol := CppDetectEol(AHeaderSource);
  LHIndent := CppDetectIndent(AHeaderSource);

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
      LLabelIndent := CppLeadingWhitespace(Copy(AHeaderSource,
        CppLineStartOfOffset(AHeaderSource, LClassStart),
        LClassStart - CppLineStartOfOffset(AHeaderSource, LClassStart)));
    LMemberIndent := LLabelIndent + LHIndent;
    LCloseLineStart := CppLineStartOfOffset(AHeaderSource, LCloseBrace);
    LInsertDecl := LLabelIndent + LParsed.Section + ':' + LHEol +
      LMemberIndent + LParsed.DeclText + ';' + LHEol;
    ANewHeader := Copy(AHeaderSource, 1, LCloseLineStart - 1) + LInsertDecl +
      Copy(AHeaderSource, LCloseLineStart, MaxInt);
  end;

  // Plan .cpp definition
  LCppEol := CppDetectEol(ACppSource);
  LCppIndent := CppDetectIndent(ACppSource);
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
    while (LAfterDef <= Length(ACppSource)) and CppIsHorizWs(ACppSource[LAfterDef]) do
      Inc(LAfterDef);
    CppSkipLineEnd(ACppSource, LAfterDef);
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
    if CppTrySkipCommentOrLiteral(ACppSource, I) then
      Continue;
    if CppIsIdentStart(ACppSource[I]) then
    begin
      LIdentStart := I;
      LIdentEnd := I;
      while (LIdentEnd + 1 <= N) and CppIsIdentPart(ACppSource[LIdentEnd + 1]) do
        Inc(LIdentEnd);
      LIdent := Copy(ACppSource, LIdentStart, LIdentEnd - LIdentStart + 1);
      P := LIdentEnd + 1;
      CppSkipTrivia(ACppSource, P);
      LMethodMatched := '';
      if (P + 1 <= N) and (ACppSource[P] = ':') and (ACppSource[P + 1] = ':') then
      begin
        Inc(P, 2);
        CppSkipTrivia(ACppSource, P);
        LIsDestr := False;
        if (P <= N) and (ACppSource[P] = '~') then
        begin
          LIsDestr := True;
          Inc(P);
          CppSkipTrivia(ACppSource, P);
        end;
        if (P <= N) and CppIsIdentStart(ACppSource[P]) then
        begin
          LIdentStart := P;
          while (P + 1 <= N) and CppIsIdentPart(ACppSource[P + 1]) do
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
        CppSkipTrivia(ACppSource, P);
        if (P <= N) and (ACppSource[P] = '(') then
        begin
          if not CppSkipBalancedParens(ACppSource, P) then
            Exit('');
          if _FindCppBodyOpenBrace(ACppSource, P, LOpenBrace) then
          begin
            if CppSkipBalancedBraces(ACppSource, LOpenBrace, LCloseBrace) then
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

end.
