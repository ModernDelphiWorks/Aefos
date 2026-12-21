unit Aefos.MCP.OTA.CodeIntelReadService;

{
  Code-intelligence read service: resolves the target unit path, selects the
  language strategy via TLangRegistry, and delegates GetSymbolsInUnit,
  GetClassMembers, GetMethodBody, and GetInheritanceChain parent lookup.
}

interface

uses
  Aefos.MCP.Types;

type
  IMCPCodeIntelReadService = interface
    ['{6F2C1E94-8D73-4B50-9A38-3C6A1B5E8D40}']
    function GetSymbolsInUnit(const AUnitName: string;
      out ASymbols: TArray<TMCPRecordUnitSymbol>): Boolean;
    function GetClassMembers(const AUnitName, AClassName: string;
      out AMembers: TArray<TMCPRecordClassMember>): Boolean;
    function FindSymbolUsages(const ASymbol: string;
      out AUsages: TArray<TMCPRecordSymbolUsage>): Boolean;
    function GetMethodBody(const AUnitName, AMethodName: string;
      out ABody: string): Boolean;
    function GetInheritanceChain(const AClassName: string;
      out AChain: TArray<string>): Boolean;
  end;

// Factory — the facade calls this once in its constructor.
function NewMCPCodeIntelReadService: IMCPCodeIntelReadService;

implementation

uses
  System.SysUtils,
  System.Classes,
  Aefos.Compat.IO,
  System.Generics.Collections,
  Aefos.MCP.PasParser,
  Aefos.MCP.SourceLanguage,
  Aefos.MCP.OTA.FacadeShared,
  Aefos.MCP.OTA.Lang.Registry;

type
  TMCPCodeIntelReadService = class(TInterfacedObject, IMCPCodeIntelReadService)
  public
    function GetSymbolsInUnit(const AUnitName: string;
      out ASymbols: TArray<TMCPRecordUnitSymbol>): Boolean;
    function GetClassMembers(const AUnitName, AClassName: string;
      out AMembers: TArray<TMCPRecordClassMember>): Boolean;
    function FindSymbolUsages(const ASymbol: string;
      out AUsages: TArray<TMCPRecordSymbolUsage>): Boolean;
    function GetMethodBody(const AUnitName, AMethodName: string;
      out ABody: string): Boolean;
    function GetInheritanceChain(const AClassName: string;
      out AChain: TArray<string>): Boolean;
  end;

function _ResolveUnitPath(const AUnitName: string): string;
var
  LPath: string;
begin
  LPath := '';
  try
    TThread.Synchronize(nil, procedure
    begin
      LPath := TFacadeShared.FindUnitPath(AUnitName);
    end);
  except
    LPath := '';
  end;
  Result := LPath;
end;

function TMCPCodeIntelReadService.GetSymbolsInUnit(const AUnitName: string;
  out ASymbols: TArray<TMCPRecordUnitSymbol>): Boolean;
var
  LFilePath: string;
begin
  ASymbols := [];
  LFilePath := _ResolveUnitPath(AUnitName);
  if LFilePath = '' then
    Exit(False);
  Result := TLangRegistry.CodeIntelReaderFor(LanguageOfFile(LFilePath)).GetSymbolsInUnit(
    AUnitName, ASymbols);
end;

function TMCPCodeIntelReadService.GetClassMembers(const AUnitName,
  AClassName: string; out AMembers: TArray<TMCPRecordClassMember>): Boolean;
var
  LFilePath: string;
begin
  AMembers := [];
  LFilePath := _ResolveUnitPath(AUnitName);
  if LFilePath = '' then
    Exit(False);
  Result := TLangRegistry.CodeIntelReaderFor(LanguageOfFile(LFilePath)).GetClassMembers(
    AUnitName, AClassName, AMembers);
end;

function TMCPCodeIntelReadService.FindSymbolUsages(const ASymbol: string;
  out AUsages: TArray<TMCPRecordSymbolUsage>): Boolean;
var
  LPaths: TArray<string>;
  LFor, LHit: Integer;
  LSource: string;
  LTokens: TArray<TPasToken>;
  LHits: TArray<TPasIdentifierUsage>;
  LList: TList<TMCPRecordSymbolUsage>;
  LItem: TMCPRecordSymbolUsage;
begin
  AUsages := [];
  Result := False;
  if Trim(ASymbol) = '' then Exit;
  LPaths := nil;
  try
    TThread.Synchronize(nil, procedure
    begin
      LPaths := TFacadeShared.EnumProjectUnitPaths;
    end);
  except
    LPaths := nil;
  end;
  if Length(LPaths) = 0 then Exit;
  LList := TList<TMCPRecordSymbolUsage>.Create;
  try
    for LFor := 0 to High(LPaths) do
    begin
      try
        LSource := TAefosText.ReadAllUtf8(LPaths[LFor]);
      except
        Continue;
      end;
      LTokens := TPasParser.Tokenize(LSource);
      LHits := TPasParser.EnumerateIdentifierUsages(LSource, LTokens, ASymbol);
      for LHit := 0 to High(LHits) do
      begin
        LItem := Default(TMCPRecordSymbolUsage);
        LItem.FilePath := LPaths[LFor];
        LItem.Line     := LHits[LHit].Line;
        LItem.Column   := LHits[LHit].Column;
        LItem.Context  := LHits[LHit].Context;
        LList.Add(LItem);
      end;
    end;
    AUsages := LList.ToArray;
    Result := True;
  finally
    LList.Free;
  end;
end;

function TMCPCodeIntelReadService.GetMethodBody(const AUnitName,
  AMethodName: string; out ABody: string): Boolean;
var
  LFilePath: string;
begin
  ABody := '';
  LFilePath := _ResolveUnitPath(AUnitName);
  if LFilePath = '' then
    Exit(False);
  Result := TLangRegistry.CodeIntelReaderFor(LanguageOfFile(LFilePath)).GetMethodBody(
    AUnitName, AMethodName, ABody);
end;

function _LookupParentClass(const APaths: TArray<string>;
  const AClassName: string): string;
var
  LFor: Integer;
begin
  Result := '';
  for LFor := 0 to High(APaths) do
  begin
    Result := TLangRegistry.CodeIntelReaderFor(LanguageOfFile(APaths[LFor]))
      .LookupParentClass(APaths[LFor], AClassName);
    if Result <> '' then
      Exit;
  end;
end;

function TMCPCodeIntelReadService.GetInheritanceChain(
  const AClassName: string; out AChain: TArray<string>): Boolean;
const
  CChainSafetyLimit = 32;
var
  LPaths: TArray<string>;
  LCurrent, LParent: string;
  LList: TList<string>;
  LSafety: Integer;
  LFound: Boolean;
begin
  AChain := [];
  Result := False;
  if Trim(AClassName) = '' then Exit;
  LPaths := nil;
  try
    TThread.Synchronize(nil, procedure
    begin
      LPaths := TFacadeShared.EnumProjectUnitPaths;
    end);
  except
    LPaths := nil;
  end;
  if Length(LPaths) = 0 then Exit;
  LList := TList<string>.Create;
  try
    LCurrent := AClassName;
    LFound := _LookupParentClass(LPaths, LCurrent) <> '';
    LList.Add(LCurrent);
    LSafety := 0;
    while LSafety < CChainSafetyLimit do
    begin
      LParent := _LookupParentClass(LPaths, LCurrent);
      if LParent = '' then Break;
      LList.Add(LParent);
      LCurrent := LParent;
      Inc(LSafety);
    end;
    if (LList.Count > 0) and not SameText(LList.Last, 'TObject') then
      LList.Add('TObject');
    if not LFound and (LList.Count = 1) then
    begin
      AChain := [];
      Result := False;
      Exit;
    end;
    AChain := LList.ToArray;
    Result := True;
  finally
    LList.Free;
  end;
end;

function NewMCPCodeIntelReadService: IMCPCodeIntelReadService;
begin
  Result := TMCPCodeIntelReadService.Create;
end;

end.
