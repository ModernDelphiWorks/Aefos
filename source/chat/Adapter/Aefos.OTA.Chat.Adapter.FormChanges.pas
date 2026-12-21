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
    class procedure Trace(const AMsg: string); static;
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

class procedure TAefosFormChangesAdapter.Trace(const AMsg: string);
const
  CMaxBytes = 1024 * 1024;
  CKeepBytes = 200 * 1024;
var
  LAppData, LDir, LPath, LLine: string;
  LBytes, LTail: TBytes;
  LMode: Word;
  LStream: TFileStream;
  LKeepStart, LIdx: Integer;
begin
  try
    LAppData := GetEnvironmentVariable('APPDATA');
    if LAppData = '' then
      LAppData := TPath.GetHomePath;
    LDir := TPath.Combine(LAppData, 'Aefos');
    if not TDirectory.Exists(LDir) then
      TDirectory.CreateDirectory(LDir);
    LPath := TPath.Combine(LDir, 'aefos-form-changes.log');
    LLine := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss.zzz', Now) + ' ' +
      AMsg + sLineBreak;
    LBytes := TEncoding.UTF8.GetBytes(LLine);
    if TFile.Exists(LPath) then
      LMode := fmOpenReadWrite or fmShareDenyNone
    else
      LMode := fmCreate or fmShareDenyNone;
    LStream := TFileStream.Create(LPath, LMode);
    try
      if LStream.Size > CMaxBytes then
      begin
        SetLength(LTail, CKeepBytes);
        LStream.Seek(-CKeepBytes, soEnd);
        LStream.ReadBuffer(LTail[0], CKeepBytes);
        LKeepStart := 0;
        for LIdx := 0 to High(LTail) do
          if LTail[LIdx] = 10 then
          begin
            LKeepStart := LIdx + 1;
            Break;
          end;
        if LKeepStart >= Length(LTail) then
          LKeepStart := 0;
        LStream.Size := 0;
        LStream.Position := 0;
        if Length(LTail) - LKeepStart > 0 then
          LStream.WriteBuffer(LTail[LKeepStart], Length(LTail) - LKeepStart);
      end
      else
        LStream.Seek(0, soEnd);
      if Length(LBytes) > 0 then
        LStream.WriteBuffer(LBytes[0], Length(LBytes));
    finally
      LStream.Free;
    end;
  except
    // Never raise from trace logging.
  end;
end;

procedure TAefosFormChangesAdapter.InstallHook;
begin
  Trace('InstallHook');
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
  Trace('BeginTurn');
end;

procedure TAefosFormChangesAdapter._OnBeforeDesignMutation(
  const AModuleFileName: string; const AForm: TComponent);
var
  LFormId, LTitle, LDfmBefore, LImgId, LReason, LKey: string;
  LModule: IOTAModule;
  LForm: TComponent;
  LPngBytes: TBytes;
  LResolved, LCaptureOk: Boolean;
begin
  try
    if not FTurn.Active then
    begin
      Trace(Format('Hook: module="%s" active=False', [AModuleFileName]));
      Exit;
    end;
    LFormId := Trim(AModuleFileName);
    if LFormId = '' then
    begin
      Trace('Hook: module="" active=True (empty)');
      Exit;
    end;
    if FTurn.HasNote(LFormId) then
    begin
      Trace(Format('Hook: module="%s" active=True hasNote=True', [LFormId]));
      Exit;
    end;

    LModule := nil;
    LResolved := TFacadeShared.ResolveUnitModule(LFormId, LModule);
    LDfmBefore := _ReadDfmForModule(LModule, LFormId);

    LForm := AForm;
    if not Assigned(LForm) then
      LForm := _RootFormOfModule(LModule);

    if Assigned(LForm) and (LForm.Name <> '') then
      LTitle := LForm.Name
    else
      LTitle := ChangeFileExt(ExtractFileName(LFormId), '');

    LImgId := '';
    LReason := '';
    SetLength(LPngBytes, 0);
    LCaptureOk := Assigned(LForm)
      and TFacadeShared.TryCaptureFormPng(LForm, LPngBytes, LReason, 4000);
    if LCaptureOk then
    begin
      LKey := LowerCase(LFormId);
      if not FBeforePngByForm.ContainsKey(LKey) then
      begin
        LImgId := _NextImageId;
        FBeforePngByForm.Add(LKey, LPngBytes);
        FBeforeImgIdByForm.Add(LKey, LImgId);
      end;
    end;

    Trace(Format(
      'Hook: module="%s" active=True hasNote=False resolve=%s dfmLen=%d capture=%s reason="%s" imgId="%s"',
      [LFormId, BoolToStr(LResolved, True), Length(LDfmBefore),
       BoolToStr(LCaptureOk, True), LReason, LImgId]));

    FTurn.NoteBefore(LFormId, LTitle, LDfmBefore, LImgId);
  except
    // Never raise into a tool call.
  end;
end;

procedure TAefosFormChangesAdapter.FinishTurn;
var
  LForms: TArray<string>;
  LFormId, LKey, LDfmAfter, LBeforeImgId, LAfterImgId, LReason, LPayload: string;
  LPayloadInfo: string;
  LModule: IOTAModule;
  LForm: TComponent;
  LBeforeBytes, LAfterBytes: TBytes;
  LHasBefore, LHasAfter, LResolved: Boolean;
begin
  try
    if not FTurn.Active then
    begin
      Trace('FinishTurn start: active=False forms=0');
      Exit;
    end;
    LForms := FTurn.Forms;
    Trace(Format('FinishTurn start: active=True forms=%d', [Length(LForms)]));
    for LFormId in LForms do
    begin
      LModule := nil;
      LResolved := TFacadeShared.ResolveUnitModule(LFormId, LModule);
      if not LResolved then
      begin
        Trace(Format('FinishTurn form="%s": resolve=False', [LFormId]));
        Continue; // closed during the turn -> drop it
      end;
      LDfmAfter := _ReadDfmForModule(LModule, LFormId);
      if LDfmAfter = '' then
      begin
        Trace(Format('FinishTurn form="%s": resolve=True dfmAfterLen=0', [LFormId]));
        Continue;
      end;

      LKey := LowerCase(LFormId);
      LHasBefore := FBeforePngByForm.TryGetValue(LKey, LBeforeBytes)
        and FBeforeImgIdByForm.TryGetValue(LKey, LBeforeImgId);
      if not LHasBefore then
        LBeforeImgId := '';

      LForm := _RootFormOfModule(LModule);
      LReason := '';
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
        LPayloadInfo := 'no change'
      else
        LPayloadInfo := IntToStr(Length(LPayload));
      Trace(Format(
        'FinishTurn form="%s": resolve=True dfmAfterLen=%d afterCapture=%s reason="%s" payload=%s',
        [LFormId, Length(LDfmAfter), BoolToStr(LHasAfter, True),
         LReason, LPayloadInfo]));
      if LPayload = '' then
        Continue;

      if LHasBefore and LHasAfter and (LBeforeImgId <> LAfterImgId)
        and (LAfterImgId <> '') and Assigned(FOnImage) then
      begin
        Trace(Format('FOnImage id="%s" bytes=%d', [LBeforeImgId, Length(LBeforeBytes)]));
        FOnImage(LBeforeImgId, 'data:image/png;base64,' +
          TNetEncoding.Base64.EncodeBytesToString(LBeforeBytes));
        Trace(Format('FOnImage id="%s" bytes=%d', [LAfterImgId, Length(LAfterBytes)]));
        FOnImage(LAfterImgId, 'data:image/png;base64,' +
          TNetEncoding.Base64.EncodeBytesToString(LAfterBytes));
      end;

      if Assigned(FOnPayload) then
      begin
        Trace(Format('FOnPayload len=%d', [Length(LPayload)]));
        FOnPayload(LPayload);
      end;
    end;
    FTurn.EndTurn;
    FBeforePngByForm.Clear;
    FBeforeImgIdByForm.Clear;
    Trace('EndTurn');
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
