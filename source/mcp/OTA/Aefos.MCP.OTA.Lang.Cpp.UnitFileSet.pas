unit Aefos.MCP.OTA.Lang.Cpp.UnitFileSet;

{
  C++ implementation of IUnitFileSet: collects .cpp + companion .h/.hpp +
  optional .dfm/.fmx, rewrites #include "Old.h", include guard OldH, and
  explicit #pragma resource "Old.dfm/.fmx" on rename, and lists other project
  units that still #include the old header without modifying them.
}

interface

uses
  Aefos.MCP.OTA.Lang.Contracts;

function NewCppUnitFileSet: IUnitFileSet;

implementation

uses
  System.SysUtils,
  System.IOUtils,
  System.Generics.Collections,
  Aefos.Compat.IO,
  Aefos.MCP.SourceLanguage,
  Aefos.MCP.OTA.CppRenamePolicy;

type
  TCppUnitFileSet = class(TInterfacedObject, IUnitFileSet)
  public
    procedure RewriteMovedFiles(const AFiles: TArray<string>;
      const AOldBase, ANewName: string);
    function FindExternalReferences(const AProjectFiles, AMovedFiles: TArray<string>;
      const AOldBase: string): TArray<string>;
  end;

procedure TCppUnitFileSet.RewriteMovedFiles(const AFiles: TArray<string>;
  const AOldBase, ANewName: string);
var
  LFile, LSrc, LNew: string;
begin
  for LFile in AFiles do
  begin
    if (LanguageOfFile(LFile) <> slCpp) or (not TFile.Exists(LFile)) then
      Continue;
    LSrc := TAefosText.ReadAllUtf8(LFile);
    LNew := RenameCppUnitText(LSrc, AOldBase, ANewName);
    if LNew <> LSrc then
      TFile.WriteAllText(LFile, LNew, TEncoding.UTF8);
  end;
end;

function _ContainsPath(const AList: TArray<string>; const APath: string): Boolean;
var
  LItem: string;
begin
  for LItem in AList do
    if SameText(LItem, APath) then
      Exit(True);
  Result := False;
end;

function TCppUnitFileSet.FindExternalReferences(
  const AProjectFiles, AMovedFiles: TArray<string>;
  const AOldBase: string): TArray<string>;
var
  LRefs: TList<string>;
  LProjFile, LHeader, LSrc: string;
  LComp: TArray<string>;
  LCandidates: TList<string>;
begin
  LRefs := TList<string>.Create;
  LCandidates := TList<string>.Create;
  try
    for LProjFile in AProjectFiles do
    begin
      if _ContainsPath(AMovedFiles, LProjFile) then
        Continue;
      if LanguageOfFile(LProjFile) <> slCpp then
        Continue;
      LCandidates.Add(LProjFile);
      LComp := CompanionSourceFiles(LProjFile);
      if Length(LComp) >= 2 then
      begin
        LHeader := LComp[1];
        if (not _ContainsPath(AMovedFiles, LHeader)) and TFile.Exists(LHeader) then
          LCandidates.Add(LHeader);
      end;
    end;
    for LProjFile in LCandidates do
    begin
      if not TFile.Exists(LProjFile) then
        Continue;
      LSrc := TAefosText.ReadAllUtf8(LProjFile);
      if IncludesCppUnit(LSrc, AOldBase) then
        LRefs.Add(LProjFile);
    end;
    Result := LRefs.ToArray;
  finally
    LCandidates.Free;
    LRefs.Free;
  end;
end;

function NewCppUnitFileSet: IUnitFileSet;
begin
  Result := TCppUnitFileSet.Create;
end;

end.
