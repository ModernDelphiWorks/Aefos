unit Aefos.MCP.OTA.Lang.Cpp.UnitFactory;

{
  C++ implementation of IUnitFactory: produces .cpp + .h (+ .dfm/.fmx when
  requested), adding only the .cpp to the project (the IDE attaches .h).
}

interface

uses
  Aefos.MCP.OTA.Lang.Contracts;

function NewCppUnitFactory: IUnitFactory;

implementation

uses
  System.SysUtils,
  System.IOUtils,
  Aefos.MCP.UnitGenerators;

type
  TCppUnitFactory = class(TInterfacedObject, IUnitFactory)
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

function TCppUnitFactory.PrimaryExtension: string;
begin
  Result := '.cpp';
end;

function TCppUnitFactory.BuildUnitFiles(const AUnitName, APrimaryPath: string;
  const AWithForm: Boolean; const AFramework: string): TArray<TGeneratedUnitFile>;
var
  LHeaderPath, LHeaderFile, LUnitIdent, LFormBase, LFormClass, LInstance: string;
begin
  LHeaderPath := ChangeFileExt(APrimaryPath, '.h');
  LHeaderFile := TPath.GetFileName(LHeaderPath);
  if not AWithForm then
  begin
    Result := [
      _MakeFile(LHeaderPath, GenerateCppPlainHeader(AUnitName), False),
      _MakeFile(APrimaryPath, GenerateCppPlainSource(LHeaderFile), True)
    ];
    Exit;
  end;
  DeriveCppFormIdentifiers(AUnitName, LUnitIdent, LFormBase, LFormClass, LInstance);
  if SameText(Trim(AFramework), 'fmx') then
  begin
    Result := [
      _MakeFile(LHeaderPath, GenerateCppFmxFormHeader(AUnitName, LFormBase, LInstance), False),
      _MakeFile(APrimaryPath, GenerateCppFmxFormSource(LHeaderFile, LFormBase, LInstance), True),
      _MakeFile(ChangeFileExt(APrimaryPath, '.fmx'), GeneratePascalFmxFormFmx(LFormBase, LInstance), False)
    ];
  end
  else
  begin
    Result := [
      _MakeFile(LHeaderPath, GenerateCppVclFormHeader(AUnitName, LFormBase, LInstance), False),
      _MakeFile(APrimaryPath, GenerateCppVclFormSource(LHeaderFile, LFormBase, LInstance), True),
      _MakeFile(ChangeFileExt(APrimaryPath, '.dfm'), GeneratePascalVclFormDfm(LFormBase, LInstance), False)
    ];
  end;
end;

function NewCppUnitFactory: IUnitFactory;
begin
  Result := TCppUnitFactory.Create;
end;

end.
