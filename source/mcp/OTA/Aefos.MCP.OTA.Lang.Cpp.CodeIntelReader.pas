unit Aefos.MCP.OTA.Lang.Cpp.CodeIntelReader;

{
  C++ implementation of ICodeIntelReader via Aefos.MCP.Cpp.Classes and
  Aefos.MCP.Cpp.Methods.
}

interface

uses
  Aefos.MCP.OTA.Lang.Contracts;

function NewCppCodeIntelReader: ICodeIntelReader;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Aefos.Compat.IO,
  ToolsAPI,
  Aefos.MCP.Types,
  Aefos.MCP.SourceLanguage,
  Aefos.MCP.Cpp.Classes,
  Aefos.MCP.Cpp.Methods,
  Aefos.MCP.OTA.FacadeShared,
  Aefos.MCP.OTA.ReviewGate;

type
  TCppCodeIntelReader = class(TInterfacedObject, ICodeIntelReader)
  public
    function GetSymbolsInUnit(const AUnitName: string;
      out ASymbols: TArray<TMCPRecordUnitSymbol>): Boolean;
    function GetClassMembers(const AUnitName, AClassName: string;
      out AMembers: TArray<TMCPRecordClassMember>): Boolean;
    function GetMethodBody(const AUnitName, AMethodName: string;
      out ABody: string): Boolean;
    function LookupParentClass(const AFilePath, AClassName: string): string;
  end;

function _ResolveCppSourceTarget(const AFilePath, AReqExt: string;
  const APreferHeader: Boolean): string;
var
  LExt: string;
  LComp: TArray<string>;
begin
  Result := AFilePath;
  if APreferHeader then
  begin
    LExt := LowerCase(ExtractFileExt(AFilePath));
    if (LExt <> '.h') and (LExt <> '.hpp') then
    begin
      LComp := CompanionSourceFiles(AFilePath);
      if Length(LComp) >= 2 then
        Result := LComp[1];
    end;
    Exit;
  end;
  if (AReqExt <> '.cpp') and (AReqExt <> '.cc') and (AReqExt <> '.cxx') then
  begin
    LComp := CompanionSourceFiles(AFilePath);
    if (Length(LComp) >= 2) and TFile.Exists(LComp[1]) then
      Result := LComp[1];
  end;
end;

function _ReadCppTargetSource(const AUnitName: string;
  const APreferHeader, AForceCppExt: Boolean): string;
var
  LFilePath, LTargetPath, LSource, LReqExt, LExt: string;
begin
  Result := '';
  LFilePath := '';
  LSource := '';
  LReqExt := LowerCase(ExtractFileExt(Trim(AUnitName)));
  try
    TThread.Synchronize(nil, procedure
    var
      LSrcEd: IOTASourceEditor;
      LLive: string;
    begin
      LFilePath := TFacadeShared.FindUnitPath(AUnitName);
      if LFilePath = '' then Exit;
      if AForceCppExt then
      begin
        LExt := LowerCase(ExtractFileExt(LFilePath));
        if (LExt = '.h') or (LExt = '.hpp') then
          LFilePath := ChangeFileExt(LFilePath, '.cpp');
        LTargetPath := LFilePath;
      end
      else
        LTargetPath := _ResolveCppSourceTarget(LFilePath, LReqExt, APreferHeader);
      if TFacadeShared.FindSourceForPath(LTargetPath, LSrcEd, LLive) and (LLive <> '') then
        LSource := TReviewGate.AcceptedView(LSrcEd.FileName, LLive)
      else
        LFilePath := LTargetPath;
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

function TCppCodeIntelReader.GetSymbolsInUnit(const AUnitName: string;
  out ASymbols: TArray<TMCPRecordUnitSymbol>): Boolean;
var
  LSource: string;
  LCppRefs: TArray<TCppSymbolRef>;
  LFor: Integer;
begin
  ASymbols := [];
  Result := False;
  LSource := _ReadCppTargetSource(AUnitName, False, False);
  if LSource = '' then Exit;
  try
    LCppRefs := FindCppSymbolsInUnit(LSource);
    SetLength(ASymbols, Length(LCppRefs));
    for LFor := 0 to High(LCppRefs) do
    begin
      ASymbols[LFor].Name := LCppRefs[LFor].Name;
      ASymbols[LFor].Kind := LCppRefs[LFor].Kind;
      ASymbols[LFor].Line := LCppRefs[LFor].Line;
    end;
    Result := True;
  except
    ASymbols := [];
    Result := False;
  end;
end;

function TCppCodeIntelReader.GetClassMembers(const AUnitName,
  AClassName: string; out AMembers: TArray<TMCPRecordClassMember>): Boolean;
var
  LSource: string;
  LCppRefs: TArray<TCppMemberRef>;
  LFor: Integer;
begin
  AMembers := [];
  Result := False;
  LSource := _ReadCppTargetSource(AUnitName, True, False);
  if LSource = '' then Exit;
  try
    LCppRefs := FindCppClassMembers(LSource, AClassName);
    SetLength(AMembers, Length(LCppRefs));
    for LFor := 0 to High(LCppRefs) do
    begin
      AMembers[LFor].Name       := LCppRefs[LFor].Name;
      AMembers[LFor].Kind       := LCppRefs[LFor].Kind;
      AMembers[LFor].Visibility := LCppRefs[LFor].Visibility;
      AMembers[LFor].Line       := LCppRefs[LFor].Line;
    end;
    Result := Length(AMembers) > 0;
  except
    AMembers := [];
    Result := False;
  end;
end;

function TCppCodeIntelReader.GetMethodBody(const AUnitName,
  AMethodName: string; out ABody: string): Boolean;
var
  LSource: string;
begin
  ABody := '';
  Result := False;
  LSource := _ReadCppTargetSource(AUnitName, False, True);
  if LSource = '' then Exit;
  try
    ABody := FindCppMethodBody(LSource, AMethodName);
    Result := ABody <> '';
  except
    ABody := '';
    Result := False;
  end;
end;

function TCppCodeIntelReader.LookupParentClass(const AFilePath,
  AClassName: string): string;
var
  LHeaderPath, LSource: string;
  LComp: TArray<string>;
begin
  Result := '';
  LComp := CompanionSourceFiles(AFilePath);
  if Length(LComp) >= 2 then
    LHeaderPath := LComp[1]
  else
    LHeaderPath := ChangeFileExt(AFilePath, '.h');
  try
    LSource := TAefosText.ReadAllUtf8(LHeaderPath);
  except
    Exit('');
  end;
  Result := FindCppParentClassName(LSource, AClassName);
end;

function NewCppCodeIntelReader: ICodeIntelReader;
begin
  Result := TCppCodeIntelReader.Create;
end;

end.
