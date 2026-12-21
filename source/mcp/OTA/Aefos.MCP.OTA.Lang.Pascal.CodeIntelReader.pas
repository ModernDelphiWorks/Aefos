unit Aefos.MCP.OTA.Lang.Pascal.CodeIntelReader;

{
  Pascal implementation of ICodeIntelReader (moved verbatim from
  Aefos.MCP.OTA.CodeIntelReadService).
}

interface

uses
  Aefos.MCP.OTA.Lang.Contracts;

function NewPascalCodeIntelReader: ICodeIntelReader;

implementation

uses
  System.SysUtils,
  System.Classes,
  Aefos.Compat.IO,
  ToolsAPI,
  Aefos.MCP.Types,
  Aefos.MCP.PasParser,
  Aefos.MCP.OTA.FacadeShared,
  Aefos.MCP.OTA.ReviewGate;

type
  TPascalCodeIntelReader = class(TInterfacedObject, ICodeIntelReader)
  public
    function GetSymbolsInUnit(const AUnitName: string;
      out ASymbols: TArray<TMCPRecordUnitSymbol>): Boolean;
    function GetClassMembers(const AUnitName, AClassName: string;
      out AMembers: TArray<TMCPRecordClassMember>): Boolean;
    function GetMethodBody(const AUnitName, AMethodName: string;
      out ABody: string): Boolean;
    function LookupParentClass(const AFilePath, AClassName: string): string;
  end;

function _ReadPascalUnitSource(const AUnitName: string): string;
var
  LFilePath, LSource: string;
begin
  Result := '';
  LFilePath := '';
  LSource := '';
  try
    TThread.Synchronize(nil, procedure
    var
      LSrcEd: IOTASourceEditor;
      LLive: string;
    begin
      LFilePath := TFacadeShared.FindUnitPath(AUnitName);
      if (LFilePath <> '') and TFacadeShared.FindSourceForPath(LFilePath, LSrcEd, LLive)
         and (LLive <> '') then
        LSource := TReviewGate.AcceptedView(LSrcEd.FileName, LLive);
    end);
  except
    Exit('');
  end;
  if LFilePath = '' then Exit('');
  if LSource = '' then
    try
      LSource := TAefosText.ReadAllUtf8(LFilePath);
    except
      LSource := '';
    end;
  Result := LSource;
end;

function TPascalCodeIntelReader.GetSymbolsInUnit(const AUnitName: string;
  out ASymbols: TArray<TMCPRecordUnitSymbol>): Boolean;
var
  LSource: string;
  LTokens: TArray<TPasToken>;
  LRefs: TArray<TPasSymbolRef>;
  LFor: Integer;
begin
  ASymbols := [];
  Result := False;
  LSource := _ReadPascalUnitSource(AUnitName);
  if LSource = '' then Exit;
  try
    LTokens := TPasParser.Tokenize(LSource);
    LRefs := TPasParser.FindUnitSymbols(LTokens);
    SetLength(ASymbols, Length(LRefs));
    for LFor := 0 to High(LRefs) do
    begin
      ASymbols[LFor].Name := LRefs[LFor].Name;
      ASymbols[LFor].Kind := TPasParser.SymbolKindToString(LRefs[LFor].Kind);
      ASymbols[LFor].Line := LRefs[LFor].Line;
    end;
    Result := True;
  except
    ASymbols := [];
    Result := False;
  end;
end;

function TPascalCodeIntelReader.GetClassMembers(const AUnitName,
  AClassName: string; out AMembers: TArray<TMCPRecordClassMember>): Boolean;
var
  LSource: string;
  LTokens: TArray<TPasToken>;
  LRefs: TArray<TPasMemberRef>;
  LFor: Integer;
begin
  AMembers := [];
  Result := False;
  LSource := _ReadPascalUnitSource(AUnitName);
  if LSource = '' then Exit;
  try
    LTokens := TPasParser.Tokenize(LSource);
    LRefs := TPasParser.FindClassMembers(LTokens, AClassName);
    SetLength(AMembers, Length(LRefs));
    for LFor := 0 to High(LRefs) do
    begin
      AMembers[LFor].Name       := LRefs[LFor].Name;
      AMembers[LFor].Kind       := TPasParser.MemberKindToString(LRefs[LFor].Kind);
      AMembers[LFor].Visibility := TPasParser.VisibilityToString(LRefs[LFor].Visibility);
      AMembers[LFor].Line       := LRefs[LFor].Line;
    end;
    Result := Length(AMembers) > 0;
  except
    AMembers := [];
    Result := False;
  end;
end;

function TPascalCodeIntelReader.GetMethodBody(const AUnitName,
  AMethodName: string; out ABody: string): Boolean;
var
  LSource: string;
  LTokens: TArray<TPasToken>;
begin
  ABody := '';
  Result := False;
  LSource := _ReadPascalUnitSource(AUnitName);
  if LSource = '' then Exit;
  try
    LTokens := TPasParser.Tokenize(LSource);
    ABody := TPasParser.FindMethodBody(LSource, LTokens, AMethodName);
    Result := ABody <> '';
  except
    ABody := '';
    Result := False;
  end;
end;

function TPascalCodeIntelReader.LookupParentClass(const AFilePath,
  AClassName: string): string;
var
  LSource: string;
  LTokens: TArray<TPasToken>;
begin
  Result := '';
  try
    LSource := TAefosText.ReadAllUtf8(AFilePath);
  except
    Exit('');
  end;
  LTokens := TPasParser.Tokenize(LSource);
  Result := TPasParser.FindParentClassName(LTokens, AClassName);
end;

function NewPascalCodeIntelReader: ICodeIntelReader;
begin
  Result := TPascalCodeIntelReader.Create;
end;

end.
