unit Aefos.MCP.OTA.ModulePickPolicy;
{$IFDEF FPC}{$mode delphiunicode}{$H+}{$ENDIF}

{
  Pure module-disambiguation policy for ResolveUnitModule and FormDesignerService.

  When multiple projects are open in the IDE, two modules can share the same
  bare unit name (e.g. MainForm.pas in ProjectA and ProjectB). This unit
  resolves a target unit name or path deterministically without ToolsAPI:
    - A path target (contains \, /, or :) matches ONLY that exact path.
    - A bare name (with or without extension; .pas before .cpp) prefers:
        1. a matching file in the active project,
        2. the current editor module,
        3. a single match anywhere (or single .pas match when bare),
        4. otherwise returns False with the candidate paths in AAmbiguous.
}

interface

uses
  {$IFDEF FPC}
  SysUtils;
  {$ELSE}
  System.SysUtils;
  {$ENDIF}

function IsModulePathTarget(const ATarget: string): Boolean;
function SameNormalizedModulePath(const A, B: string): Boolean;
// The active project's own file for a bare ATarget ('' when it has none), open
// or not. While it exists, a same-named module of another project never answers.
function ActiveProjectFileFor(const ATarget: string;
  const AActiveProjectPaths: TArray<string>): string;

function PickModule(const ATarget: string;
  const AOpenPaths, AActiveProjectPaths: TArray<string>;
  const ACurrentPath: string;
  out AIndex: Integer; out AAmbiguous: TArray<string>): Boolean;

implementation

function _NormalizePath(const APath: string): string;
begin
  Result := StringReplace(Trim(APath), '/', '\', [rfReplaceAll]);
end;

function IsModulePathTarget(const ATarget: string): Boolean;
var
  LTarget: string;
begin
  LTarget := Trim(ATarget);
  Result := (Pos('\', LTarget) > 0) or (Pos('/', LTarget) > 0) or
            (Pos(':', LTarget) > 0);
end;

function SameNormalizedModulePath(const A, B: string): Boolean;
var
  LA, LB: string;
begin
  LA := _NormalizePath(A);
  LB := _NormalizePath(B);
  Result := (LA <> '') and SameText(LA, LB);
end;

function _HasExplicitUnitExt(const ATarget: string): Boolean;
var
  LExt: string;
begin
  LExt := LowerCase(ExtractFileExt(Trim(ATarget)));
  Result := (LExt = '.pas') or (LExt = '.cpp') or (LExt = '.cc') or
            (LExt = '.cxx') or (LExt = '.c') or (LExt = '.h') or
            (LExt = '.hpp') or (LExt = '.dpr') or (LExt = '.dpk');
end;

function _MatchesBareName(const APath, ATarget: string;
  const AHasExplicitExt: Boolean): Boolean;
var
  LFileName: string;
begin
  LFileName := ExtractFileName(Trim(APath));
  Result := (LFileName <> '') and (SameText(LFileName, ATarget) or
    ((not AHasExplicitExt) and (SameText(LFileName, ATarget + '.pas') or
      SameText(LFileName, ATarget + '.cpp'))));
end;

function ActiveProjectFileFor(const ATarget: string;
  const AActiveProjectPaths: TArray<string>): string;
var
  LI: Integer;
begin
  Result := '';
  if (Trim(ATarget) = '') or IsModulePathTarget(ATarget) then
    Exit;
  for LI := 0 to High(AActiveProjectPaths) do
    if _MatchesBareName(AActiveProjectPaths[LI], Trim(ATarget),
      _HasExplicitUnitExt(ATarget)) then
      Exit(AActiveProjectPaths[LI]);
end;

function _InPathList(const APath: string; const AList: TArray<string>): Boolean;
var
  LI: Integer;
begin
  for LI := 0 to High(AList) do
    if SameNormalizedModulePath(APath, AList[LI]) then
      Exit(True);
  Result := False;
end;

function _PathsOfIndices(const AOpenPaths: TArray<string>;
  const AIndices: TArray<Integer>): TArray<string>;
var
  LI: Integer;
begin
  SetLength(Result, Length(AIndices));
  for LI := 0 to High(AIndices) do
    Result[LI] := AOpenPaths[AIndices[LI]];
end;

function _FilterByExt(const AOpenPaths: TArray<string>;
  const AIndices: TArray<Integer>; const AExt: string): TArray<Integer>;
var
  LI, LCount: Integer;
begin
  SetLength(Result, Length(AIndices));
  LCount := 0;
  for LI := 0 to High(AIndices) do
    if SameText(ExtractFileExt(Trim(AOpenPaths[AIndices[LI]])), AExt) then
    begin
      Result[LCount] := AIndices[LI];
      Inc(LCount);
    end;
  SetLength(Result, LCount);
end;

function _ResolveSubset(const AOpenPaths: TArray<string>;
  const AIndices: TArray<Integer>; const AHasExplicitExt: Boolean;
  out AIndex: Integer; out AAmbiguous: TArray<string>): Boolean;
var
  LPas, LCpp: TArray<Integer>;
begin
  AIndex := -1;
  SetLength(AAmbiguous, 0);
  if Length(AIndices) = 0 then
    Exit(False);
  if Length(AIndices) = 1 then
  begin
    AIndex := AIndices[0];
    Exit(True);
  end;
  if not AHasExplicitExt then
  begin
    LPas := _FilterByExt(AOpenPaths, AIndices, '.pas');
    if Length(LPas) = 1 then
    begin
      AIndex := LPas[0];
      Exit(True);
    end;
    if Length(LPas) >= 2 then
    begin
      AAmbiguous := _PathsOfIndices(AOpenPaths, LPas);
      Exit(False);
    end;
    LCpp := _FilterByExt(AOpenPaths, AIndices, '.cpp');
    if Length(LCpp) = 1 then
    begin
      AIndex := LCpp[0];
      Exit(True);
    end;
    if Length(LCpp) >= 2 then
    begin
      AAmbiguous := _PathsOfIndices(AOpenPaths, LCpp);
      Exit(False);
    end;
  end;
  AAmbiguous := _PathsOfIndices(AOpenPaths, AIndices);
  Result := False;
end;

function PickModule(const ATarget: string;
  const AOpenPaths, AActiveProjectPaths: TArray<string>;
  const ACurrentPath: string;
  out AIndex: Integer; out AAmbiguous: TArray<string>): Boolean;
var
  LTarget: string;
  LHasExplicitExt: Boolean;
  LMatches, LActive, LCurrent: TArray<Integer>;
  LMCount, LACount, LCCount, LI: Integer;
begin
  AIndex := -1;
  SetLength(AAmbiguous, 0);
  LTarget := Trim(ATarget);
  if LTarget = '' then
    Exit(False);

  if IsModulePathTarget(LTarget) then
  begin
    for LI := 0 to High(AOpenPaths) do
      if SameNormalizedModulePath(AOpenPaths[LI], LTarget) then
      begin
        AIndex := LI;
        Exit(True);
      end;
    Exit(False);
  end;

  LHasExplicitExt := _HasExplicitUnitExt(LTarget);
  SetLength(LMatches, Length(AOpenPaths));
  LMCount := 0;
  for LI := 0 to High(AOpenPaths) do
    if _MatchesBareName(AOpenPaths[LI], LTarget, LHasExplicitExt) then
    begin
      LMatches[LMCount] := LI;
      Inc(LMCount);
    end;
  SetLength(LMatches, LMCount);

  if LMCount = 0 then
    Exit(False);
  // Tier 1: active project
  SetLength(LActive, LMCount);
  LACount := 0;
  for LI := 0 to LMCount - 1 do
    if _InPathList(AOpenPaths[LMatches[LI]], AActiveProjectPaths) then
    begin
      LActive[LACount] := LMatches[LI];
      Inc(LACount);
    end;
  SetLength(LActive, LACount);
  if LACount > 0 then
    Exit(_ResolveSubset(AOpenPaths, LActive, LHasExplicitExt, AIndex, AAmbiguous));

  // The active project has this file but it is not open: another project's
  // module must not answer in its place.
  if ActiveProjectFileFor(LTarget, AActiveProjectPaths) <> '' then
    Exit(False);

  // Tier 2: current module
  if Trim(ACurrentPath) <> '' then
  begin
    SetLength(LCurrent, LMCount);
    LCCount := 0;
    for LI := 0 to LMCount - 1 do
      if SameNormalizedModulePath(AOpenPaths[LMatches[LI]], ACurrentPath) then
      begin
        LCurrent[LCCount] := LMatches[LI];
        Inc(LCCount);
      end;
    SetLength(LCurrent, LCCount);
    if LCCount > 0 then
      Exit(_ResolveSubset(AOpenPaths, LCurrent, LHasExplicitExt, AIndex, AAmbiguous));
  end;

  // Tier 3: single match anywhere (with .pas before .cpp for bare names)
  Result := _ResolveSubset(AOpenPaths, LMatches, LHasExplicitExt, AIndex, AAmbiguous);
end;

end.
