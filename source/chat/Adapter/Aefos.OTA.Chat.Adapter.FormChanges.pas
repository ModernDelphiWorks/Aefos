unit Aefos.OTA.Chat.Adapter.FormChanges;

{
  IDE adapter for the "form changes" chat card (stage 1: capture, diff, send).
  Hooks THarnessView.SetBeforeDesignMutation on the main thread, captures the
  before/after live DFM text and VCL form PNGs only while a chat turn of this
  panel is active, and pushes images + payload to the panel.

  Never holds a TForm, TComponent, or OTA interface between before and after:
  only strings and raw PNG byte arrays. Never raises into a tool call.
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  Aefos.Chat.Core.FormChanges;

type
  TFormChangesImagePushProc = reference to procedure(const AImageId,
    ADataUri: string);
  TFormChangesPayloadPushProc = reference to procedure(
    const APayloadJson: string);

  TAefosFormChangesAdapter = class sealed
  private
    FTurn: TAefosFormChangesTurn;
    FBeforePngByForm: TDictionary<string, TBytes>;
    FBeforeImgIdByForm: TDictionary<string, string>;
    FImgSeq: Integer;
    FOnImage: TFormChangesImagePushProc;
    FOnPayload: TFormChangesPayloadPushProc;
    procedure _OnBeforeDesignMutation(const AModuleFileName: string;
      const AForm: TComponent);
    function _NextImageId: string;
  public
    constructor Create(const AOnImage: TFormChangesImagePushProc;
      const AOnPayload: TFormChangesPayloadPushProc);
    destructor Destroy; override;
    procedure InstallHook;
    procedure UninstallHook;
    procedure BeginTurn;
    procedure FinishTurn;
  end;

implementation

uses
  System.IOUtils,
  System.NetEncoding,
  ToolsAPI,
  Aefos.Compat.IO,
  Aefos.Harness.View,
  Aefos.MCP.OTA.FacadeShared;

function _SameBytes(const A, B: TBytes): Boolean;
var
  LIdx: Integer;
begin
  if Length(A) <> Length(B) then
    Exit(False);
  for LIdx := 0 to High(A) do
    if A[LIdx] <> B[LIdx] then
      Exit(False);
  Result := True;
end;

function _RootFormOfModule(const AModule: IOTAModule): TComponent;
var
  LFormEditor: IOTAFormEditor;
  LRoot: IOTAComponent;
  LInta: INTAComponent;
begin
  Result := nil;
  if not Assigned(AModule) then
    Exit;
  LFormEditor := THarnessView.FirstFormEditor(AModule);
  if not Assigned(LFormEditor) then
    Exit;
  LRoot := LFormEditor.GetRootComponent;
  if Assigned(LRoot) and Supports(LRoot, INTAComponent, LInta) then
    Result := LInta.GetComponent;
end;

function _ReadDfmForModule(const AModule: IOTAModule;
  const AModuleFileName: string): string;
var
  LDfmPath: string;
begin
  Result := '';
  if Assigned(AModule) and TFacadeShared.TryModuleLiveDfmText(AModule, Result) then
    Exit;
  if AModuleFileName <> '' then
  begin
    LDfmPath := ChangeFileExt(AModuleFileName, '.dfm');
    if TFile.Exists(LDfmPath) then
    try
      Result := TAefosText.ReadAllUtf8(LDfmPath);
    except
      Result := '';
    end;
  end;
end;

{ TAefosFormChangesAdapter }

constructor TAefosFormChangesAdapter.Create(
  const AOnImage: TFormChangesImagePushProc;
  const AOnPayload: TFormChangesPayloadPushProc);
begin
  inherited Create;
  FTurn := TAefosFormChangesTurn.Create;
  FBeforePngByForm := TDictionary<string, TBytes>.Create;
  FBeforeImgIdByForm := TDictionary<string, string>.Create;
  FImgSeq := 0;
  FOnImage := AOnImage;
  FOnPayload := AOnPayload;
end;

destructor TAefosFormChangesAdapter.Destroy;
begin
  UninstallHook;
  FBeforeImgIdByForm.Free;
  FBeforePngByForm.Free;
  FTurn.Free;
  inherited;
end;

procedure TAefosFormChangesAdapter.InstallHook;
begin
  THarnessView.SetBeforeDesignMutation(
    procedure(const AModuleFileName: string; const AForm: TComponent)
    begin
      _OnBeforeDesignMutation(AModuleFileName, AForm);
    end);
end;

procedure TAefosFormChangesAdapter.UninstallHook;
begin
  THarnessView.SetBeforeDesignMutation(nil);
end;

function TAefosFormChangesAdapter._NextImageId: string;
begin
  Inc(FImgSeq);
  Result := 'fcimg-' + IntToStr(FImgSeq);
end;

procedure TAefosFormChangesAdapter.BeginTurn;
begin
  FBeforePngByForm.Clear;
  FBeforeImgIdByForm.Clear;
  FTurn.BeginTurn;
end;

procedure TAefosFormChangesAdapter._OnBeforeDesignMutation(
  const AModuleFileName: string; const AForm: TComponent);
var
  LFormId, LTitle, LDfmBefore, LImgId, LReason, LKey: string;
  LModule: IOTAModule;
  LForm: TComponent;
  LPngBytes: TBytes;
begin
  try
    if not FTurn.Active then
      Exit;
    LFormId := Trim(AModuleFileName);
    if LFormId = '' then
      Exit;
    if FTurn.HasNote(LFormId) then
      Exit;

    LModule := nil;
    TFacadeShared.ResolveUnitModule(LFormId, LModule);
    LDfmBefore := _ReadDfmForModule(LModule, LFormId);

    LForm := AForm;
    if not Assigned(LForm) then
      LForm := _RootFormOfModule(LModule);

    if Assigned(LForm) and (LForm.Name <> '') then
      LTitle := LForm.Name
    else
      LTitle := ChangeFileExt(ExtractFileName(LFormId), '');

    LImgId := '';
    SetLength(LPngBytes, 0);
    if Assigned(LForm) and TFacadeShared.TryCaptureFormPng(LForm, LPngBytes, LReason, 4000) then
    begin
      LKey := LowerCase(LFormId);
      if not FBeforePngByForm.ContainsKey(LKey) then
      begin
        LImgId := _NextImageId;
        FBeforePngByForm.Add(LKey, LPngBytes);
        FBeforeImgIdByForm.Add(LKey, LImgId);
      end;
    end;

    FTurn.NoteBefore(LFormId, LTitle, LDfmBefore, LImgId);
  except
    // Never raise into a tool call.
  end;
end;

procedure TAefosFormChangesAdapter.FinishTurn;
var
  LForms: TArray<string>;
  LFormId, LKey, LDfmAfter, LBeforeImgId, LAfterImgId, LReason, LPayload: string;
  LModule: IOTAModule;
  LForm: TComponent;
  LBeforeBytes, LAfterBytes: TBytes;
  LHasBefore, LHasAfter: Boolean;
begin
  try
    if not FTurn.Active then
      Exit;
    LForms := FTurn.Forms;
    for LFormId in LForms do
    begin
      LModule := nil;
      if not TFacadeShared.ResolveUnitModule(LFormId, LModule) then
        Continue; // closed during the turn -> drop it
      LDfmAfter := _ReadDfmForModule(LModule, LFormId);
      if LDfmAfter = '' then
        Continue;

      LKey := LowerCase(LFormId);
      LHasBefore := FBeforePngByForm.TryGetValue(LKey, LBeforeBytes)
        and FBeforeImgIdByForm.TryGetValue(LKey, LBeforeImgId);
      if not LHasBefore then
        LBeforeImgId := '';

      LForm := _RootFormOfModule(LModule);
      SetLength(LAfterBytes, 0);
      LHasAfter := Assigned(LForm)
        and TFacadeShared.TryCaptureFormPng(LForm, LAfterBytes, LReason, 4000);

      if LHasBefore and LHasAfter and _SameBytes(LBeforeBytes, LAfterBytes) then
        LAfterImgId := LBeforeImgId
      else if LHasBefore and LHasAfter then
        LAfterImgId := _NextImageId
      else
        LAfterImgId := '';

      LPayload := FTurn.Finish(LFormId, LDfmAfter, LAfterImgId);
      if LPayload = '' then
        Continue;

      if LHasBefore and LHasAfter and (LBeforeImgId <> LAfterImgId)
        and (LAfterImgId <> '') and Assigned(FOnImage) then
      begin
        FOnImage(LBeforeImgId, 'data:image/png;base64,' +
          TNetEncoding.Base64.EncodeBytesToString(LBeforeBytes));
        FOnImage(LAfterImgId, 'data:image/png;base64,' +
          TNetEncoding.Base64.EncodeBytesToString(LAfterBytes));
      end;

      if Assigned(FOnPayload) then
        FOnPayload(LPayload);
    end;
    FTurn.EndTurn;
    FBeforePngByForm.Clear;
    FBeforeImgIdByForm.Clear;
  except
    // Never raise on turn completion.
    try
      FTurn.EndTurn;
      FBeforePngByForm.Clear;
      FBeforeImgIdByForm.Clear;
    except
    end;
  end;
end;

end.
