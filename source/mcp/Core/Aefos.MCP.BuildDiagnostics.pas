unit Aefos.MCP.BuildDiagnostics;
{$IFDEF FPC}{$mode delphiunicode}{$H+}{$ENDIF}

{
  Pure, RTL-only msbuild / compiler / linker diagnostic line parser (Delphi + FPC).

  Parses DCC32, BRCC32, Clang/lld (C++Builder), and ilink32/ilink64 diagnostic
  lines without regex or ToolsAPI dependencies. Handles:
    - Standard `Path(Line[,Col]): <sev> [Code]: <text> [project]` lines
    - Code-optional linker errors on `.Targets` lines (strips `ld.lld: error:`
      and `Error:` prefixes; reports the `[project]` path with line/col 0)
    - Duplicate removal across inline + msbuild summary sections
    - Failed-build fallback: when a build failed and no structured error
      matched, appends one error entry with up to the last 20 non-empty
      error-looking lines of the log.

  No inline var, no string helpers.
}

interface

uses
  Aefos.MCP.Types;

// Parse a single msbuild diagnostic line. Relative paths are resolved against
// ABaseDir when non-empty. Returns True when ALine is a recognized diagnostic.
function TryParseDiagnosticLine(const ALine, ABaseDir: string;
  out AMsg: TMCPCompilerMessage): Boolean;

// Parse a full msbuild log, deduplicating repeated diagnostics. When
// ABuildFailed is True and no structured ERROR matched (nothing, or warnings
// only), appends one csError entry containing the last error-looking lines (max 20) so a failed
// build never yields an empty list.
function ParseBuildDiagnostics(const ALogText, ABaseDir: string;
  const ABuildFailed: Boolean): TArray<TMCPCompilerMessage>;

implementation

uses
  {$IFDEF FPC}
  SysUtils,
  Classes,
  Generics.Collections;
  {$ELSE}
  System.SysUtils,
  System.Classes,
  System.Generics.Collections;
  {$ENDIF}

function _IsPathRooted(const APath: string): Boolean;
begin
  Result := False;
  if APath = '' then
    Exit;
  if (APath[1] = '\') or (APath[1] = '/') then
    Exit(True);
  if (Length(APath) >= 2) and (APath[2] = ':') then
    Exit(True);
end;

function _CombinePath(const ABaseDir, ARelPath: string): string;
begin
  if (ABaseDir = '') or _IsPathRooted(ARelPath) then
    Result := ARelPath
  else
    Result := IncludeTrailingPathDelimiter(ABaseDir) + ARelPath;
end;

function _StartsWithText(const AText, APrefix: string): Boolean;
var
  LPfxLen: Integer;
begin
  LPfxLen := Length(APrefix);
  if Length(AText) < LPfxLen then
    Exit(False);
  Result := SameText(Copy(AText, 1, LPfxLen), APrefix);
end;

function _SkipSpaces(const S: string; const AStart: Integer): Integer;
var
  LI, LLen: Integer;
begin
  LI := AStart;
  LLen := Length(S);
  while (LI <= LLen) and ((S[LI] = ' ') or (S[LI] = #9)) do
    Inc(LI);
  Result := LI;
end;

function _IsAllDigits(const S: string): Boolean;
var
  LI: Integer;
begin
  if S = '' then
    Exit(False);
  for LI := 1 to Length(S) do
    if (S[LI] < '0') or (S[LI] > '9') then
      Exit(False);
  Result := True;
end;

function _IsDiagCode(const S: string): Boolean;
var
  LI, LStart: Integer;
begin
  if S = '' then
    Exit(False);
  LStart := 1;
  if ((S[1] >= 'A') and (S[1] <= 'Z')) or ((S[1] >= 'a') and (S[1] <= 'z')) then
    LStart := 2;
  if LStart > Length(S) then
    Exit(False);
  for LI := LStart to Length(S) do
    if (S[LI] < '0') or (S[LI] > '9') then
      Exit(False);
  Result := True;
end;

function _TryParseLineCol(const AInside: string;
  out ALine, ACol: Integer): Boolean;
var
  LComma: Integer;
  LPart1, LPart2: string;
begin
  ALine := 0;
  ACol := 0;
  LComma := Pos(',', AInside);
  if LComma = 0 then
  begin
    if not _IsAllDigits(AInside) then
      Exit(False);
    ALine := StrToIntDef(AInside, 0);
    Result := True;
  end
  else
  begin
    LPart1 := Copy(AInside, 1, LComma - 1);
    LPart2 := Copy(AInside, LComma + 1, MaxInt);
    if (not _IsAllDigits(LPart1)) or (not _IsAllDigits(LPart2)) then
      Exit(False);
    ALine := StrToIntDef(LPart1, 0);
    ACol := StrToIntDef(LPart2, 0);
    Result := True;
  end;
end;

function _TryParseSeverityAndCode(const AAfterColon: string;
  out ASeverity: TMCPCompilerSeverity; out ACode, ARest: string): Boolean;
var
  LIdx, LCodeStart, LCodeEnd: Integer;
  LTail, LCandidate: string;
begin
  Result := False;
  ASeverity := csError;
  ACode := '';
  ARest := '';
  LTail := TrimLeft(AAfterColon);
  if LTail = '' then
    Exit;

  if _StartsWithText(LTail, 'fatal error') then
  begin
    ASeverity := csError;
    LIdx := 12;
  end
  else if _StartsWithText(LTail, 'error') then
  begin
    ASeverity := csError;
    LIdx := 6;
  end
  else if _StartsWithText(LTail, 'warning') then
  begin
    ASeverity := csWarning;
    LIdx := 8;
  end
  else if _StartsWithText(LTail, 'hint') then
  begin
    ASeverity := csHint;
    LIdx := 5;
  end
  else if _StartsWithText(LTail, 'message') then
  begin
    ASeverity := csHint;
    LIdx := 8;
  end
  else
    Exit;

  // Must be followed by whitespace or ':' so words like "errors" do not match.
  if LIdx <= Length(LTail) then
  begin
    if (LTail[LIdx] <> ' ') and (LTail[LIdx] <> #9) and (LTail[LIdx] <> ':') then
      Exit;
  end;

  LIdx := _SkipSpaces(LTail, LIdx);
  if LIdx > Length(LTail) then
    Exit;

  if LTail[LIdx] = ':' then
  begin
    // No diagnostic code (e.g. `error : ld.lld: error: ...`).
    ARest := Trim(Copy(LTail, LIdx + 1, MaxInt));
    Result := True;
    Exit;
  end;

  // Optional diagnostic code before ':'.
  LCodeStart := LIdx;
  LCodeEnd := LCodeStart;
  while (LCodeEnd <= Length(LTail)) and (LTail[LCodeEnd] <> ':') and
        (LTail[LCodeEnd] <> ' ') and (LTail[LCodeEnd] <> #9) do
    Inc(LCodeEnd);
  LCandidate := Copy(LTail, LCodeStart, LCodeEnd - LCodeStart);
  if not _IsDiagCode(LCandidate) then
    Exit;

  LIdx := _SkipSpaces(LTail, LCodeEnd);
  if (LIdx > Length(LTail)) or (LTail[LIdx] <> ':') then
    Exit;

  ACode := LCandidate;
  ARest := Trim(Copy(LTail, LIdx + 1, MaxInt));
  Result := True;
end;

function _StripLinkerPrefix(const AText: string): string;
begin
  Result := Trim(AText);
  if _StartsWithText(Result, 'ld.lld: error:') then
    Result := Trim(Copy(Result, Length('ld.lld: error:') + 1, MaxInt))
  else if _StartsWithText(Result, 'error:') then
    Result := Trim(Copy(Result, Length('error:') + 1, MaxInt));
end;

function TryParseDiagnosticLine(const ALine, ABaseDir: string;
  out AMsg: TMCPCompilerMessage): Boolean;
var
  LTrimmed, LMain, LProjectFile, LPath, LInside, LCode, LRest, LText: string;
  LLen, LOpenBracket, LCloseIdx, LOpenIdx, LScan, LLine, LCol: Integer;
  LSev: TMCPCompilerSeverity;
begin
  Result := False;
  AMsg := Default(TMCPCompilerMessage);
  LTrimmed := Trim(ALine);
  if LTrimmed = '' then
    Exit;

  // Strip optional trailing `[C:\...\Proj.cbproj]` and capture the project path.
  LMain := LTrimmed;
  LProjectFile := '';
  LLen := Length(LTrimmed);
  if LTrimmed[LLen] = ']' then
  begin
    LOpenBracket := LLen - 1;
    while (LOpenBracket >= 1) and (LTrimmed[LOpenBracket] <> '[') and
          (LTrimmed[LOpenBracket] <> ']') do
      Dec(LOpenBracket);
    if (LOpenBracket >= 1) and (LTrimmed[LOpenBracket] = '[') then
    begin
      LProjectFile := Trim(Copy(LTrimmed, LOpenBracket + 1, LLen - LOpenBracket - 1));
      LMain := TrimRight(Copy(LTrimmed, 1, LOpenBracket - 1));
    end;
  end;

  // Scan for `(<line>[,<col>]): <severity> [<code>]: <text>`.
  // Scanning for `)` followed by `:` avoids false hits on `(x86)` in paths.
  LLen := Length(LMain);
  LCloseIdx := 1;
  while LCloseIdx <= LLen do
  begin
    if LMain[LCloseIdx] = ')' then
    begin
      LScan := _SkipSpaces(LMain, LCloseIdx + 1);
      if (LScan <= LLen) and (LMain[LScan] = ':') then
      begin
        LOpenIdx := LCloseIdx - 1;
        while (LOpenIdx >= 1) and (LMain[LOpenIdx] <> '(') do
          Dec(LOpenIdx);
        if LOpenIdx >= 2 then
        begin
          LInside := Copy(LMain, LOpenIdx + 1, LCloseIdx - LOpenIdx - 1);
          if _TryParseLineCol(LInside, LLine, LCol) and
             _TryParseSeverityAndCode(Copy(LMain, LScan + 1, MaxInt), LSev, LCode, LRest) then
          begin
            LPath := Trim(Copy(LMain, 1, LOpenIdx - 1));
            if LCode <> '' then
              LText := Trim(LCode + ': ' + LRest)
            else
              LText := _StripLinkerPrefix(LRest);

            // Linker errors emitted on .Targets files should report the project
            // file with line/col 0 rather than the .Targets file.
            if SameText(ExtractFileExt(LPath), '.targets') then
            begin
              if LProjectFile <> '' then
                LPath := _CombinePath(ABaseDir, LProjectFile)
              else
                LPath := '';
              LLine := 0;
              LCol := 0;
            end
            else
              LPath := _CombinePath(ABaseDir, LPath);

            AMsg.Path := LPath;
            AMsg.Line := LLine;
            AMsg.Column := LCol;
            AMsg.Severity := LSev;
            AMsg.Text := LText;
            Exit(True);
          end;
        end;
      end;
    end;
    Inc(LCloseIdx);
  end;
end;

function _LooksLikeErrorLine(const ALine: string): Boolean;
var
  LLow: string;
begin
  LLow := LowerCase(ALine);
  Result := (Pos('error', LLow) > 0) or
            (Pos('fatal', LLow) > 0) or
            (Pos('failed', LLow) > 0) or
            (Pos('unresolved', LLow) > 0) or
            (Pos('undefined', LLow) > 0) or
            (Pos('cannot ', LLow) > 0) or
            (Pos('unable ', LLow) > 0);
end;

function _SplitLines(const AText: string): TArray<string>;
var
  LI, LLen, LStart, LCount, LCap: Integer;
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
    if LCount >= LCap then
    begin
      if LCap = 0 then
        LCap := 32
      else
        LCap := LCap * 2;
      SetLength(Result, LCap);
    end;
    Result[LCount] := Copy(AText, LStart, LI - LStart);
    Inc(LCount);
    if LI <= LLen then
    begin
      if (AText[LI] = #13) and (LI < LLen) and (AText[LI + 1] = #10) then
        Inc(LI, 2)
      else
        Inc(LI);
    end;
  end;
  SetLength(Result, LCount);
end;

function _JoinLines(const ALines: TList<string>; const AStartIdx: Integer): string;
var
  LI: Integer;
begin
  Result := '';
  for LI := AStartIdx to ALines.Count - 1 do
  begin
    if Result <> '' then
      Result := Result + #10;
    Result := Result + ALines[LI];
  end;
end;

function ParseBuildDiagnostics(const ALogText, ABaseDir: string;
  const ABuildFailed: Boolean): TArray<TMCPCompilerMessage>;
var
  LLines: TArray<string>;
  LI, LStart: Integer;
  LTrimmed, LKey: string;
  LMsg: TMCPCompilerMessage;
  LList: TList<TMCPCompilerMessage>;
  LSeen, LErrorLines, LNonEmptyLines: TStringList;
  LFallbackLines: TList<string>;
  LHasError: Boolean;
begin
  SetLength(Result, 0);
  LHasError := False;
  LLines := _SplitLines(ALogText);
  LList := TList<TMCPCompilerMessage>.Create;
  LSeen := TStringList.Create;
  try
    for LI := 0 to High(LLines) do
    begin
      if not TryParseDiagnosticLine(LLines[LI], ABaseDir, LMsg) then
        Continue;
      LKey := Format('%s|%d|%d|%s', [LMsg.Path, LMsg.Line, LMsg.Column, LMsg.Text]);
      if LSeen.IndexOf(LKey) < 0 then
      begin
        LSeen.Add(LKey);
        LList.Add(LMsg);
        if LMsg.Severity = csError then
          LHasError := True;
      end;
    end;

    if ABuildFailed and not LHasError then
    begin
      LErrorLines := TStringList.Create;
      LNonEmptyLines := TStringList.Create;
      LFallbackLines := TList<string>.Create;
      try
        for LI := 0 to High(LLines) do
        begin
          LTrimmed := Trim(LLines[LI]);
          if LTrimmed = '' then
            Continue;
          LNonEmptyLines.Add(LTrimmed);
          if _LooksLikeErrorLine(LTrimmed) then
            LErrorLines.Add(LTrimmed);
        end;
        if LErrorLines.Count > 0 then
        begin
          for LI := 0 to LErrorLines.Count - 1 do
            LFallbackLines.Add(LErrorLines[LI]);
        end
        else
        begin
          for LI := 0 to LNonEmptyLines.Count - 1 do
            LFallbackLines.Add(LNonEmptyLines[LI]);
        end;
        LMsg := Default(TMCPCompilerMessage);
        LMsg.Path := '';
        LMsg.Line := 0;
        LMsg.Column := 0;
        LMsg.Severity := csError;
        if LFallbackLines.Count > 0 then
        begin
          LStart := LFallbackLines.Count - 20;
          if LStart < 0 then
            LStart := 0;
          LMsg.Text := _JoinLines(LFallbackLines, LStart);
        end
        else
          LMsg.Text := 'Build failed (no diagnostic output in log)';
        LList.Add(LMsg);
      finally
        LFallbackLines.Free;
        LNonEmptyLines.Free;
        LErrorLines.Free;
      end;
    end;

    Result := LList.ToArray;
  finally
    LSeen.Free;
    LList.Free;
  end;
end;

end.
