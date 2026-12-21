unit Aefos.MCP.Cpp.Classes;
{$IFDEF FPC}{$mode delphiunicode}{$H+}{$ENDIF}

{
  Pure C++ class-span, member, top-level symbol, and base-class extraction for
  C++Builder headers and sources.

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

// Locates `class ... AClassName` or `struct ... AClassName` at outer scope
// (ignoring forward declarations and nested classes).
function CppFindClassSpan(const ASource, AClassName: string;
  out AClassStart, AHeadEnd, AOpenBrace, ACloseBrace: Integer;
  out ABasesText: string): Boolean;

// Extracts top-level symbols from a C++ .h or .cpp source.
function FindCppSymbolsInUnit(const ASource: string): TArray<TCppSymbolRef>;

// Extracts members (fields, methods, properties, types) of AClassName from a
// C++ header, preserving declaration order (including overloads).
function FindCppClassMembers(const AHeaderSource,
  AClassName: string): TArray<TCppMemberRef>;

// Returns the first base class name in `class AClassName : public Base` from
// AHeaderSource, or '' if not found or no base class.
function FindCppParentClassName(const AHeaderSource,
  AClassName: string): string;

implementation

uses
  Aefos.MCP.Cpp.Lexer;

function CppFindClassSpan(const ASource, AClassName: string;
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
    if CppTrySkipCommentOrLiteral(ASource, I) then
    begin
      LAtLineStart := False;
      Continue;
    end;
    if CppTrySkipPreprocessor(ASource, I, LAtLineStart) then
    begin
      LAtLineStart := False;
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

    if CppIsIdentStart(ASource[I]) then
    begin
      LIdentStart := I;
      LIdentEnd := I;
      while (LIdentEnd + 1 <= N) and CppIsIdentPart(ASource[LIdentEnd + 1]) do
        Inc(LIdentEnd);
      LIdent := Copy(ASource, LIdentStart, LIdentEnd - LIdentStart + 1);

      if (LIdent = 'class') or (LIdent = 'struct') then
      begin
        P := LIdentEnd + 1;
        LLastIdent := '';
        LColonPos := 0;
        while P <= N do
        begin
          CppSkipTrivia(ASource, P);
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
              if not CppSkipBalancedBraces(ASource, P, ACloseBrace) then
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
              if not CppSkipBalancedBraces(ASource, P, ACloseBrace) then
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
          if CppIsIdentStart(ASource[P]) then
          begin
            LIdentStart := P;
            while (P + 1 <= N) and CppIsIdentPart(ASource[P + 1]) do
              Inc(P);
            LIdent := Copy(ASource, LIdentStart, P - LIdentStart + 1);
            Inc(P);
            if (LColonPos = 0) and (LIdent <> 'final') then
              LLastIdent := LIdent;
            Continue;
          end;
          if ASource[P] = '(' then
          begin
            if not CppSkipBalancedParens(ASource, P) then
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
    CppSkipTrivia(ASource, I);
    if I > N then
      Break;
    if ASource[I] = '#' then
    begin
      CppTrySkipPreprocessor(ASource, I, True);
      CppSkipLineEnd(ASource, I);
      Continue;
    end;
    if (ASource[I] = '"') or (ASource[I] = '''') then
    begin
      CppTrySkipCommentOrLiteral(ASource, I);
      Continue;
    end;

    LStmtStart := I;
    LLine := CppLineOfOffset(ASource, LStmtStart);
    LOpenParen := 0;
    LIsDecl := False;
    while I <= N do
    begin
      if CppTrySkipCommentOrLiteral(ASource, I) then
        Continue;
      if ASource[I] = '(' then
      begin
        if LOpenParen = 0 then
          LOpenParen := I;
        if not CppSkipBalancedParens(ASource, I) then
          Break;
        Continue;
      end;
      if ASource[I] = '{' then
      begin
        if not CppSkipBalancedBraces(ASource, I, LClose) then
          Break;
        LToks := CppTokenizeFragment(Copy(ASource, LStmtStart, I - LStmtStart));
        if (Length(LToks) >= 2) and ((LToks[0] = 'class') or (LToks[0] = 'struct')) then
        begin
          LKind := LToks[0];
          LName := '';
          P := 1;
          while P < Length(LToks) do
          begin
            if LToks[P] = ':' then
              Break;
            if CppIsIdentStart(LToks[P][1]) and (LToks[P] <> 'final') then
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
          LToks := CppTokenizeFragment(Copy(ASource, LStmtStart, LOpenParen - LStmtStart));
          if Length(LToks) > 0 then
          begin
            LName := LToks[High(LToks)];
            if (High(LToks) >= 2) and (LToks[High(LToks) - 1] = '::') then
              LName := LToks[High(LToks) - 2] + '::' + LName;
            AddSym(LName, 'function', LLine);
          end;
        end;
        I := LClose + 1;
        CppSkipTrivia(ASource, I);
        if (I <= N) and (ASource[I] = ';') then
          Inc(I);
        LIsDecl := True;
        Break;
      end;
      if ASource[I] = ';' then
      begin
        LToks := CppTokenizeFragment(Copy(ASource, LStmtStart, I - LStmtStart));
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
              LToks := CppTokenizeFragment(Copy(ASource, LStmtStart, LOpenParen - LStmtStart));
              if Length(LToks) > 0 then
                AddSym(LToks[High(LToks)], 'function', LLine);
            end
            else if (Length(LToks) >= 2) and CppIsIdentStart(LToks[High(LToks)][1]) then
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
    if (Length(AToks[K]) > 0) and CppIsIdentStart(AToks[K][1]) then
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
    if CppTrySkipCommentOrLiteral(APart, I) then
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
  LToks := CppTokenizeFragment(Copy(APart, 1, LCut - 1));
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
    if CppTrySkipCommentOrLiteral(AStmtText, I) then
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
  if not CppFindClassSpan(AHeaderSource, AClassName, LClassStart, LHeadEnd,
    LOpenBrace, LCloseBrace, LBases) then
    Exit;

  if Copy(AHeaderSource, LClassStart, 6) = 'struct' then
    LCurVis := 'public'
  else
    LCurVis := 'private';

  I := LOpenBrace + 1;
  while I < LCloseBrace do
  begin
    CppSkipTrivia(AHeaderSource, I);
    if I >= LCloseBrace then
      Break;
    if AHeaderSource[I] = '#' then
    begin
      CppTrySkipPreprocessor(AHeaderSource, I, True);
      Continue;
    end;

    if CppIsIdentStart(AHeaderSource[I]) then
    begin
      P := I;
      while (P + 1 < LCloseBrace) and CppIsIdentPart(AHeaderSource[P + 1]) do
        Inc(P);
      LWord := Copy(AHeaderSource, I, P - I + 1);
      K := P + 1;
      while (K < LCloseBrace) and CppIsHorizWs(AHeaderSource[K]) do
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
    LLine := CppLineOfOffset(AHeaderSource, LStmtStart);
    LOpenParen := 0;
    LStmtEnd := 0;
    while I < LCloseBrace do
    begin
      if CppTrySkipCommentOrLiteral(AHeaderSource, I) then
        Continue;
      if AHeaderSource[I] = '(' then
      begin
        if LOpenParen = 0 then
          LOpenParen := I;
        if not CppSkipBalancedParens(AHeaderSource, I) then
          Exit;
        Continue;
      end;
      if AHeaderSource[I] = '{' then
      begin
        if not CppSkipBalancedBraces(AHeaderSource, I, LDummyClose) then
          Exit;
        LStmtEnd := LDummyClose;
        I := LDummyClose + 1;
        while (I < LCloseBrace) and CppIsHorizWs(AHeaderSource[I]) do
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
        LToks := CppTokenizeFragment(LBefore);
        if (Length(LToks) > 0) and (LToks[0] = 'friend') then
          Continue;

        LParenEnd := LOpenParen;
        if CppSkipBalancedParens(AHeaderSource, LParenEnd) then
        begin
          LInnerToks := CppTokenizeFragment(
            Copy(AHeaderSource, LOpenParen + 1, LParenEnd - LOpenParen - 2));
          LHasPtr := False;
          for K := 0 to High(LInnerToks) do
            if (LInnerToks[K] = '*') or (LInnerToks[K] = '^') then
              LHasPtr := True;
          LAfterParen := LParenEnd;
          CppSkipTrivia(AHeaderSource, LAfterParen);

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
        LToks := CppTokenizeFragment(LStmtText);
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
              if CppIsIdentStart(LToks[K][1]) then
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

function FindCppParentClassName(const AHeaderSource,
  AClassName: string): string;
var
  LClassStart, LHeadEnd, LOpenBrace, LCloseBrace, I: Integer;
  LBases: string;
  LToks: TArray<string>;
begin
  Result := '';
  if not CppFindClassSpan(AHeaderSource, AClassName, LClassStart, LHeadEnd,
    LOpenBrace, LCloseBrace, LBases) then
    Exit;
  if LBases = '' then
    Exit;
  LToks := CppTokenizeFragment(LBases);
  for I := 0 to High(LToks) do
  begin
    if (LToks[I] = 'public') or (LToks[I] = 'protected') or
       (LToks[I] = 'private') or (LToks[I] = 'virtual') then
      Continue;
    if CppIsIdentStart(LToks[I][1]) then
      Exit(LToks[I]);
  end;
end;

end.
