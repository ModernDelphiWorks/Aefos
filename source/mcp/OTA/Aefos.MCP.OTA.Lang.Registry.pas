unit Aefos.MCP.OTA.Lang.Registry;

{
  Central language-to-strategy registry (OCP): the ONLY OTA unit that maps
  TSourceLanguage to language-specific implementations. Adding a language
  requires one new implementation unit and one line per factory below.
  slUnknown preserves the historical Pascal fallback. No unit-level globals
  are retained, keeping IDE unload/reload clean.
}

interface

uses
  Aefos.MCP.SourceLanguage,
  Aefos.MCP.OTA.Lang.Contracts;

type
  TLangRegistry = class sealed
  public
    class function MethodInserterFor(
      const ALang: TSourceLanguage): IMethodInserter; static;
    class function UsesEditorFor(
      const ALang: TSourceLanguage): IUsesEditor; static;
    class function CodeIntelReaderFor(
      const ALang: TSourceLanguage): ICodeIntelReader; static;
    class function EventHandlerWriterFor(
      const ALang: TSourceLanguage): IEventHandlerWriter; static;
    class function UnitFactoryFor(
      const ALang: TSourceLanguage): IUnitFactory; static;
    class function UnitFileSetFor(
      const ALang: TSourceLanguage): IUnitFileSet; static;
    class function ProjectCreatorFor(
      const ALang: TSourceLanguage;
      const ACreateUnitEx: TCreateNewUnitExProc): IProjectCreator; static;
  end;

implementation

uses
  Aefos.MCP.OTA.Lang.Pascal.MethodInserter,
  Aefos.MCP.OTA.Lang.Pascal.UsesEditor,
  Aefos.MCP.OTA.Lang.Pascal.CodeIntelReader,
  Aefos.MCP.OTA.Lang.Pascal.EventHandlerWriter,
  Aefos.MCP.OTA.Lang.Pascal.UnitFactory,
  Aefos.MCP.OTA.Lang.Pascal.UnitFileSet,
  Aefos.MCP.OTA.Lang.Pascal.ProjectCreator,
  Aefos.MCP.OTA.Lang.Cpp.MethodInserter,
  Aefos.MCP.OTA.Lang.Cpp.UsesEditor,
  Aefos.MCP.OTA.Lang.Cpp.CodeIntelReader,
  Aefos.MCP.OTA.Lang.Cpp.EventHandlerWriter,
  Aefos.MCP.OTA.Lang.Cpp.UnitFactory,
  Aefos.MCP.OTA.Lang.Cpp.UnitFileSet,
  Aefos.MCP.OTA.Lang.Cpp.ProjectCreator;

class function TLangRegistry.MethodInserterFor(
  const ALang: TSourceLanguage): IMethodInserter;
begin
  case ALang of
    slCpp: Result := NewCppMethodInserter;
  else
    Result := NewPascalMethodInserter;
  end;
end;

class function TLangRegistry.UsesEditorFor(
  const ALang: TSourceLanguage): IUsesEditor;
begin
  case ALang of
    slCpp: Result := NewCppUsesEditor;
  else
    Result := NewPascalUsesEditor;
  end;
end;

class function TLangRegistry.CodeIntelReaderFor(
  const ALang: TSourceLanguage): ICodeIntelReader;
begin
  case ALang of
    slCpp: Result := NewCppCodeIntelReader;
  else
    Result := NewPascalCodeIntelReader;
  end;
end;

class function TLangRegistry.EventHandlerWriterFor(
  const ALang: TSourceLanguage): IEventHandlerWriter;
begin
  case ALang of
    slCpp: Result := NewCppEventHandlerWriter;
  else
    Result := NewPascalEventHandlerWriter;
  end;
end;

class function TLangRegistry.UnitFactoryFor(
  const ALang: TSourceLanguage): IUnitFactory;
begin
  case ALang of
    slCpp: Result := NewCppUnitFactory;
  else
    Result := NewPascalUnitFactory;
  end;
end;

class function TLangRegistry.UnitFileSetFor(
  const ALang: TSourceLanguage): IUnitFileSet;
begin
  case ALang of
    slCpp: Result := NewCppUnitFileSet;
  else
    Result := NewPascalUnitFileSet;
  end;
end;

class function TLangRegistry.ProjectCreatorFor(
  const ALang: TSourceLanguage;
  const ACreateUnitEx: TCreateNewUnitExProc): IProjectCreator;
begin
  case ALang of
    slCpp: Result := NewCppProjectCreator;
  else
    Result := NewPascalProjectCreator(ACreateUnitEx);
  end;
end;

end.
