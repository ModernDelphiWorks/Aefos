unit Aefos.MCP.OTA.Lang.Contracts;

{
  Language-strategy contracts (ISP): one focused interface per OTA domain
  need (method insertion, uses/include editing, code-intelligence reading).
}

interface

uses
  Aefos.MCP.Types;

type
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

implementation

end.
