unit Aefos.MCP.OTA.Lang.Pascal.UnitFileSet;

{
  Pascal implementation of IUnitFileSet: collects .pas + optional .dfm/.fmx,
  rewrites `unit Old;` -> `unit New;` on rename, and leaves external uses
  clauses untouched.
}

interface

uses
  Aefos.MCP.OTA.Lang.Contracts;

function NewPascalUnitFileSet: IUnitFileSet;

implementation

uses
  System.SysUtils,
  System.IOUtils,
  System.RegularExpressions,
  Aefos.Compat.IO,
  Aefos.MCP.SourceLanguage;

type
  TPascalUnitFileSet = class(TInterfacedObject, IUnitFileSet)
  public
    procedure RewriteMovedFiles(const AFiles: TArray<string>;
      const AOldBase, ANewName: string);
    function FindExternalReferences(const AProjectFiles, AMovedFiles: TArray<string>;
      const AOldBase: string): TArray<string>;
  end;

procedure TPascalUnitFileSet.RewriteMovedFiles(const AFiles: TArray<string>;
  const AOldBase, ANewName: string);
var
  LFile, LSrc, LNew: string;
begin
  for LFile in AFiles do
  begin
    if not SameText(ExtractFileExt(LFile), '.pas') then
      Continue;
    if not TFile.Exists(LFile) then
      Continue;
    LSrc := TAefosText.ReadAllUtf8(LFile);
    LNew := TRegEx.Replace(LSrc,
      '(?im)^(\s*unit\s+)' + TRegEx.Escape(AOldBase) + '\b',
      '${1}' + ANewName);
    if LNew <> LSrc then
      TFile.WriteAllText(LFile, LNew, TEncoding.UTF8);
  end;
end;

function TPascalUnitFileSet.FindExternalReferences(
  const AProjectFiles, AMovedFiles: TArray<string>;
  const AOldBase: string): TArray<string>;
begin
  Result := [];
end;

function NewPascalUnitFileSet: IUnitFileSet;
begin
  Result := TPascalUnitFileSet.Create;
end;

end.
