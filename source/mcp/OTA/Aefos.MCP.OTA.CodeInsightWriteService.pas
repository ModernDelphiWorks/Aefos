unit Aefos.MCP.OTA.CodeInsightWriteService;

{
  Code-insight WRITE service: resolves the target unit/editor, selects the
  language strategy via TLangRegistry, and delegates InsertMethod.
}

interface

type
  IMCPCodeInsightWriteService = interface
    ['{4D7C1E94-8B53-4A20-9F38-2C6A1B5E8D70}']
    function InsertMethod(const AUnitName, AClassName, ASignature, ABody: string;
      out AChanged: Boolean; out AReason: string): Boolean;
  end;

// Factory — the facade calls this once in its constructor.
function NewMCPCodeInsightWriteService: IMCPCodeInsightWriteService;

implementation

uses
  System.SysUtils,
  System.Classes,
  ToolsAPI,
  Aefos.MCP.SourceLanguage,
  Aefos.MCP.OTA.FacadeShared,
  Aefos.MCP.OTA.Lang.Registry;

type
  TMCPCodeInsightWriteService = class(TInterfacedObject, IMCPCodeInsightWriteService)
  public
    function InsertMethod(const AUnitName, AClassName, ASignature, ABody: string;
      out AChanged: Boolean; out AReason: string): Boolean;
  end;

function TMCPCodeInsightWriteService.InsertMethod(const AUnitName, AClassName,
  ASignature, ABody: string;
  out AChanged: Boolean; out AReason: string): Boolean;
var
  LUnitPath: string;
begin
  LUnitPath := '';
  try
    TThread.Synchronize(nil, procedure
    var
      LModule: IOTAModule;
      LEditorRef: IOTASourceEditor;
    begin
      LEditorRef := nil;
      if (Trim(AUnitName) <> '') and TFacadeShared.ResolveUnitModule(AUnitName, LModule) then
        LEditorRef := TFacadeShared.SourceEditorForTarget(LModule, AUnitName);
      if not Assigned(LEditorRef) then
        if not TFacadeShared.ActiveSourceEditor(LEditorRef) then
          Exit;
      LUnitPath := LEditorRef.FileName;
    end);
  except
    on E: Exception do
    begin
      AChanged := False;
      AReason := E.Message;
      Exit(False);
    end;
  end;
  if LUnitPath = '' then
  begin
    AChanged := False;
    AReason := 'no-active-editor';
    Exit(False);
  end;
  Result := TLangRegistry.MethodInserterFor(LanguageOfFile(LUnitPath)).InsertMethod(
    AUnitName, AClassName, ASignature, ABody, AChanged, AReason);
end;

function NewMCPCodeInsightWriteService: IMCPCodeInsightWriteService;
begin
  Result := TMCPCodeInsightWriteService.Create;
end;

end.
