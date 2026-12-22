unit Aefos.MCP.Cpp.Includes;
{$IFDEF FPC}{$mode delphiunicode}{$H+}{$ENDIF}

{
  Pure C++ #include parsing, formatting, insertion, removal, and required-include
  checks for C++Builder modules.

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

implementation

uses
  Aefos.MCP.Cpp.Lexer;

function _ExtractIncludeName(const ALine: string; out AName: string): Boolean;
var
  I, N, LStart, LEnd: Integer;
  LClose: Char;
begin
  Result := False;
  AName := '';
  N := Length(ALine);
  I := 1;
  while (I <= N) and CppIsHorizWs(ALine[I]) do
    Inc(I);
  if (I > N) or (ALine[I] <> '#') then
    Exit;
  Inc(I);
  while (I <= N) and CppIsHorizWs(ALine[I]) do
    Inc(I);
  if Copy(ALine, I, 7) <> 'include' then
    Exit;
  Inc(I, 7);
  if (I <= N) and CppIsIdentPart(ALine[I]) then
    Exit;
  while (I <= N) and CppIsHorizWs(ALine[I]) do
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
    if CppTrySkipCommentOrLiteral(ASource, I) then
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
      CppSkipLineEnd(ASource, I);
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

  LEol := CppDetectEol(ASource);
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
    if CppTrySkipCommentOrLiteral(ASource, I) then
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
      CppSkipLineEnd(ASource, I);
      LLineEnd := I;
      LDir := CppDirectiveKeyword(LLine, LRest);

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
      CppSkipLineEnd(ASource, I);
      LAtLineStart := True;
      Continue;
    end;
    if not CppIsHorizWs(ASource[I]) then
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
    if CppTrySkipCommentOrLiteral(ASource, I) then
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
      CppSkipLineEnd(ASource, I);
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
      CppSkipLineEnd(ASource, I);
      LAtLineStart := True;
      LFullLineStart := I;
      Continue;
    end;
    if not CppIsHorizWs(ASource[I]) then
      LAtLineStart := False;
    Inc(I);
  end;
  Result := True;
end;

end.
