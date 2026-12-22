unit Aefos.MCP.OTA.Lang.Contracts;

{
  Language-strategy contracts (ISP): one focused interface per OTA domain
  need (method insertion, uses/include editing, code-intelligence reading).
}

interface

uses
  System.Rtti,
  ToolsAPI,
  Aefos.MCP.Types,
  Aefos.MCP.SourceLanguage;

type
  TEventHandlerWriteState = record
    FormClass: string;
    HandlerName: string;
    OldBlock: string;
    NewBlock: string;
    RevealLine: Integer;
    WantBodyReview: Boolean;
    ExistedNonEmpty: Boolean;
  end;

  IEventHandlerWriter = interface
    ['{8A3E4C10-1F6B-4D2B-9E55-2C4B7A8D1004}']
    function ResolveSourceEditor(const AModule: IOTAModule): IOTASourceEditor;
    procedure PrepareBeforeCreateMethod(const ASource: IOTASourceEditor;
      const AFormClass, AHandlerName, ABody: string;
      const AEventType: TRttiType; out AState: TEventHandlerWriteState);
    function CompleteAfterCreateMethod(const ASource: IOTASourceEditor;
      const ABody: string; const AState: TEventHandlerWriteState;
      out AErrorReason: string): Boolean;
  end;

  IMethodInserter = interface
    ['{8A3E4C10-1F6B-4D2B-9E55-2C4B7A8D1001}']
    function InsertMethod(const AUnitName, AClassName, ASignature, ABody: string;
      out AChanged: Boolean; out AReason: string): Boolean;
  end;

  IUsesEditor = interface
    ['{8A3E4C10-1F6B-4D2B-9E55-2C4B7A8D1002}']
    function GetUnitUses(const AUnitName: string;
      out AInterfaceUses, AImplementationUses: TArray<string>): Boolean;
    function AddToUses(const ATargetUnit, AUnitToAdd, ASection: string;
      out AChanged: Boolean): Boolean;
    function RemoveFromUses(const ATargetUnit, AUnitToRemove: string;
      out AChanged: Boolean; out AReason: string): Boolean;
  end;

  ICodeIntelReader = interface
    ['{8A3E4C10-1F6B-4D2B-9E55-2C4B7A8D1003}']
    function GetSymbolsInUnit(const AUnitName: string;
      out ASymbols: TArray<TMCPRecordUnitSymbol>): Boolean;
    function GetClassMembers(const AUnitName, AClassName: string;
      out AMembers: TArray<TMCPRecordClassMember>): Boolean;
    function GetMethodBody(const AUnitName, AMethodName: string;
      out ABody: string): Boolean;
    function LookupParentClass(const AFilePath, AClassName: string): string;
  end;

  TGeneratedUnitFile = record
    FilePath: string;
    Content: string;
    AddToProject: Boolean;
  end;

  IUnitFactory = interface
    ['{8A3E4C10-1F6B-4D2B-9E55-2C4B7A8D1005}']
    function PrimaryExtension: string;
    function BuildUnitFiles(const AUnitName, APrimaryPath: string;
      const AWithForm: Boolean; const AFramework: string): TArray<TGeneratedUnitFile>;
  end;

  IUnitFileSet = interface
    ['{8A3E4C10-1F6B-4D2B-9E55-2C4B7A8D1006}']
    procedure RewriteMovedFiles(const AFiles: TArray<string>;
      const AOldBase, ANewName: string);
    function FindExternalReferences(const AProjectFiles, AMovedFiles: TArray<string>;
      const AOldBase: string): TArray<string>;
  end;

  TCreateNewUnitExProc = reference to function(const AUnitName: string;
    AWithForm: Boolean; const AFrameworkOverride: string;
    out AFilePath: string): Boolean;

  IProjectCreator = interface
    ['{8A3E4C10-1F6B-4D2B-9E55-2C4B7A8D1007}']
    function CreateProject(const AName, AProjectType, ADirectory: string;
      out AProjectPath, AReason: string): Boolean;
  end;

implementation

end.
