unit Aefos.MCP.OTA.UsesWriteService;

{
  Uses-clause read+write service: resolves the target unit/editor, selects the
  language strategy via TLangRegistry, and delegates GetUnitUses, AddToUses,
  and RemoveFromUses / RemoveFromUsesEx.
}

interface

type
  IMCPUsesWriteService = interface
    ['{5E9C2A18-7D63-4B40-8F27-3A6C1B5E8D40}']
    function GetUnitUses(const AUnitName: string;
      out AInterfaceUses, AImplementationUses: TArray<string>): Boolean;
    function AddToUses(const ATargetUnit, AUnitToAdd, ASection: string;
      out AChanged: Boolean): Boolean;
    function RemoveFromUses(const ATargetUnit, AUnitToRemove: string;
      out AChanged: Boolean): Boolean;
    function RemoveFromUsesEx(const ATargetUnit, AUnitToRemove: string;
      out AChanged: Boolean; out AReason: string): Boolean;
  end;

// Factory — the facade calls this once in its constructor.
function NewMCPUsesWriteService: IMCPUsesWriteService;

implementation

uses
  System.SysUtils,
  System.Classes,
  ToolsAPI,
  Aefos.MCP.SourceLanguage,
  Aefos.MCP.OTA.FacadeShared,
  Aefos.MCP.OTA.Lang.Registry;

type
  TMCPUsesWriteService = class(TInterfacedObject, IMCPUsesWriteService)
  public
    function GetUnitUses(const AUnitName: string;
      out AInterfaceUses, AImplementationUses: TArray<string>): Boolean;
    function AddToUses(const ATargetUnit, AUnitToAdd, ASection: string;
      out AChanged: Boolean): Boolean;
    function RemoveFromUses(const ATargetUnit, AUnitToRemove: string;
      out AChanged: Boolean): Boolean;
    function RemoveFromUsesEx(const ATargetUnit, AUnitToRemove: string;
      out AChanged: Boolean; out AReason: string): Boolean;
  end;

function _ResolveTargetEditorPath(const ATargetUnit: string): string;
var
  LPath: string;
begin
  LPath := '';
  TThread.Synchronize(nil, procedure
  var
    LModule: IOTAModule;
    LEditorRef: IOTASourceEditor;
  begin
    LEditorRef := nil;
    if (Trim(ATargetUnit) <> '') and TFacadeShared.ResolveUnitModule(ATargetUnit, LModule) then
      LEditorRef := TFacadeShared.FirstSourceEditor(LModule);
    if not Assigned(LEditorRef) then
      if not TFacadeShared.ActiveSourceEditor(LEditorRef) then
        Exit;
    LPath := LEditorRef.FileName;
  end);
  Result := LPath;
end;

function TMCPUsesWriteService.GetUnitUses(const AUnitName: string;
  out AInterfaceUses, AImplementationUses: TArray<string>): Boolean;
var
  LFilePath: string;
begin
  AInterfaceUses := [];
  AImplementationUses := [];
  LFilePath := '';
  try
    TThread.Synchronize(nil, procedure
    begin
      LFilePath := TFacadeShared.FindUnitPath(AUnitName);
    end);
  except
    Exit(False);
  end;
  if LFilePath = '' then
    Exit(False);
  Result := TLangRegistry.UsesEditorFor(LanguageOfFile(LFilePath)).GetUnitUses(
    AUnitName, AInterfaceUses, AImplementationUses);
end;

function TMCPUsesWriteService.AddToUses(const ATargetUnit, AUnitToAdd,
  ASection: string; out AChanged: Boolean): Boolean;
var
  LPath: string;
begin
  AChanged := False;
  try
    LPath := _ResolveTargetEditorPath(ATargetUnit);
  except
    Exit(False);
  end;
  if LPath = '' then
    Exit(False);
  Result := TLangRegistry.UsesEditorFor(LanguageOfFile(LPath)).AddToUses(
    ATargetUnit, AUnitToAdd, ASection, AChanged);
end;

function TMCPUsesWriteService.RemoveFromUses(const ATargetUnit,
  AUnitToRemove: string; out AChanged: Boolean): Boolean;
var
  LDummyReason: string;
begin
  Result := RemoveFromUsesEx(ATargetUnit, AUnitToRemove, AChanged, LDummyReason);
end;

function TMCPUsesWriteService.RemoveFromUsesEx(const ATargetUnit,
  AUnitToRemove: string; out AChanged: Boolean; out AReason: string): Boolean;
var
  LPath: string;
begin
  AChanged := False;
  AReason := '';
  try
    LPath := _ResolveTargetEditorPath(ATargetUnit);
  except
    Exit(False);
  end;
  if LPath = '' then
    Exit(False);
  Result := TLangRegistry.UsesEditorFor(LanguageOfFile(LPath)).RemoveFromUses(
    ATargetUnit, AUnitToRemove, AChanged, AReason);
end;

function NewMCPUsesWriteService: IMCPUsesWriteService;
begin
  Result := TMCPUsesWriteService.Create;
end;

end.
