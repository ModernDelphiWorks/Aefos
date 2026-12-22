unit Aefos.MCP.OTA.Lang.Pascal.UnitFactory;

{
  Pascal implementation of IUnitFactory: produces .pas (+ .dfm/.fmx when
  requested), delegating text generation to Aefos.MCP.UnitGenerators.
}

interface

uses
  Aefos.MCP.OTA.Lang.Contracts;

function NewPascalUnitFactory: IUnitFactory;

implementation

uses
  System.SysUtils,
  Aefos.MCP.UnitGenerators;

type
  TPascalUnitFactory = class(TInterfacedObject, IUnitFactory)
  public
    function PrimaryExtension: string;
    function BuildUnitFiles(const AUnitName, APrimaryPath: string;
      const AWithForm: Boolean; const AFramework: string): TArray<TGeneratedUnitFile>;
  end;

function _MakeFile(const APath, AContent: string;
  const AAddToProject: Boolean): TGeneratedUnitFile;
begin
  Result.FilePath := APath;
  Result.Content := AContent;
  Result.AddToProject := AAddToProject;
end;

function TPascalUnitFactory.PrimaryExtension: string;
begin
  Result := '.pas';
end;

function TPascalUnitFactory.BuildUnitFiles(const AUnitName, APrimaryPath: string;
  const AWithForm: Boolean; const AFramework: string): TArray<TGeneratedUnitFile>;
var
  LUnitIdent, LFormBase, LFormClass, LInstance: string;
begin
  if not AWithForm then
  begin
    Result := [_MakeFile(APrimaryPath, GeneratePascalPlainUnit(AUnitName), True)];
    Exit;
  end;
  DeriveFormIdentifiers(AUnitName, LUnitIdent, LFormBase, LFormClass, LInstance);
  if SameText(Trim(AFramework), 'fmx') then
  begin
    Result := [
      _MakeFile(APrimaryPath, GeneratePascalFmxFormUnit(AUnitName, LFormBase, LInstance), True),
      _MakeFile(ChangeFileExt(APrimaryPath, '.fmx'), GeneratePascalFmxFormFmx(LFormBase, LInstance), False)
    ];
  end
  else
  begin
    Result := [
      _MakeFile(APrimaryPath, GeneratePascalVclFormUnit(AUnitName, LFormBase, LInstance), True),
      _MakeFile(ChangeFileExt(APrimaryPath, '.dfm'), GeneratePascalVclFormDfm(LFormBase, LInstance), False)
    ];
  end;
end;

function NewPascalUnitFactory: IUnitFactory;
begin
  Result := TPascalUnitFactory.Create;
end;

end.
