unit Aefos.MCP.OTA.CppBuildEnvironment;
{$IFDEF FPC}{$mode delphiunicode}{$H+}{$ENDIF}

{
  Pure C++Builder MSBuild environment builder (macro expansion, per-platform
  CBuilder* path variables, Win32 Clang default library folders, and
  LinkPackageImports).

  No ToolsAPI, no Winapi/Registry, no VCL/FMX. Compiles headless in
  Aefos.PureLogic.Tests as well as Aefos.MCP.Tools.OTA.
}

interface

uses
  System.SysUtils,
  System.Generics.Collections;

type
  TCppIdePaths = record
    IncludePath: string;
    LibraryPath: string;
    Clang32IncludePath: string;
    Clang32LibraryPath: string;
  end;

function ExpandIdeMacros(const AText, ABds, ACommonDir, APlatform,
  AConfig: string): string;

function BuildCppEnvironment(const APlatform, AConfig, ABds, ACommonDir,
  AFramework: string; const APaths: TCppIdePaths): TArray<TPair<string, string>>;

implementation

function _TrimTrailingSep(const APath: string): string;
begin
  Result := ExcludeTrailingPathDelimiter(Trim(APath));
end;

function _NormPathKey(const APath: string): string;
begin
  Result := LowerCase(ExcludeTrailingPathDelimiter(
    StringReplace(Trim(APath), '/', '\', [rfReplaceAll])));
end;

function _BuildWin32ClangLibraryPath(const ABds, ARawClangLib: string): string;
var
  LBds: string;
  LSeen: TDictionary<string, Boolean>;
  LOut: TList<string>;
  LDefaults: array[0..3] of string;
  LParts: TArray<string>;
  LI: Integer;
  LEntry, LKey: string;

  procedure AddUnique(const AItem: string);
  var
    LTrimmed, LNormKey: string;
  begin
    LTrimmed := Trim(AItem);
    if LTrimmed = '' then
      Exit;
    LNormKey := _NormPathKey(LTrimmed);
    if LSeen.ContainsKey(LNormKey) then
      Exit;
    LSeen.Add(LNormKey, True);
    LOut.Add(LTrimmed);
  end;

begin
  LBds := _TrimTrailingSep(ABds);
  LSeen := TDictionary<string, Boolean>.Create;
  LOut := TList<string>.Create;
  try
    if LBds <> '' then
    begin
      LDefaults[0] := LBds + '\lib\win32c\release';
      LDefaults[1] := LBds + '\lib\win32c\release\psdk';
      LDefaults[2] := LBds + '\lib\win32\release';
      LDefaults[3] := LBds + '\lib\win32\release\psdk';
      for LI := Low(LDefaults) to High(LDefaults) do
        AddUnique(LDefaults[LI]);
    end;
    LParts := ARawClangLib.Split([';']);
    for LEntry in LParts do
      AddUnique(LEntry);
    Result := '';
    for LI := 0 to LOut.Count - 1 do
    begin
      if LI > 0 then
        Result := Result + ';';
      LKey := LOut[LI];
      Result := Result + LKey;
    end;
  finally
    LOut.Free;
    LSeen.Free;
  end;
end;

function _LinkPackageImportsFor(const AFramework: string): string;
var
  LFw: string;
begin
  LFw := LowerCase(Trim(AFramework));
  if LFw = 'fmx' then
    Result := 'rtl.bpi;fmx.bpi'
  else if LFw = 'vcl' then
    Result := 'rtl.bpi;vcl.bpi'
  else
    Result := 'rtl.bpi';
end;

function ExpandIdeMacros(const AText, ABds, ACommonDir, APlatform,
  AConfig: string): string;
var
  LBds, LBdsLib, LBdsInc, LCommon: string;
begin
  Result := AText;
  if Result = '' then
    Exit;
  LBds := _TrimTrailingSep(ABds);
  if LBds <> '' then
  begin
    LBdsLib := LBds + '\lib';
    LBdsInc := LBds + '\include';
  end
  else
  begin
    LBdsLib := '';
    LBdsInc := '';
  end;
  LCommon := _TrimTrailingSep(ACommonDir);

  Result := StringReplace(Result, '$(BDSLIB)', LBdsLib, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '$(BDSINCLUDE)', LBdsInc, [rfReplaceAll, rfIgnoreCase]);
  // Unknown here: leave it for msbuild, where rsvars.bat defines it.
  if LCommon <> '' then
    Result := StringReplace(Result, '$(BDSCOMMONDIR)', LCommon, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '$(BDS)', LBds, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '$(Platform)', Trim(APlatform), [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '$(Config)', Trim(AConfig), [rfReplaceAll, rfIgnoreCase]);
end;

function BuildCppEnvironment(const APlatform, AConfig, ABds, ACommonDir,
  AFramework: string; const APaths: TCppIdePaths): TArray<TPair<string, string>>;
var
  LPlat, LInc, LLib, LClangInc, LClangLib, LImports: string;
  LList: TList<TPair<string, string>>;
begin
  LPlat := Trim(APlatform);
  LInc := ExpandIdeMacros(APaths.IncludePath, ABds, ACommonDir, LPlat, AConfig);
  LLib := ExpandIdeMacros(APaths.LibraryPath, ABds, ACommonDir, LPlat, AConfig);
  LClangInc := ExpandIdeMacros(APaths.Clang32IncludePath, ABds, ACommonDir, LPlat, AConfig);
  LClangLib := ExpandIdeMacros(APaths.Clang32LibraryPath, ABds, ACommonDir, LPlat, AConfig);
  LImports := _LinkPackageImportsFor(AFramework);

  LList := TList<TPair<string, string>>.Create;
  try
    if SameText(LPlat, 'Win32') then
    begin
      LList.Add(TPair<string, string>.Create('CBuilderIncludePath_Clang32', LClangInc));
      LList.Add(TPair<string, string>.Create('CBuilderLibraryPath_Clang32',
        _BuildWin32ClangLibraryPath(ABds, LClangLib)));
      LList.Add(TPair<string, string>.Create('CBuilderWin32IncludePath', LInc));
      LList.Add(TPair<string, string>.Create('CBuilderWin32LibraryPath', LLib));
    end
    else if SameText(LPlat, 'Win64') or SameText(LPlat, 'Win64x') then
    begin
      LList.Add(TPair<string, string>.Create('CBuilderIncludePath', LInc));
      LList.Add(TPair<string, string>.Create('CBuilderLibraryPath', LLib));
    end;
    LList.Add(TPair<string, string>.Create('LinkPackageImports', LImports));
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

end.
