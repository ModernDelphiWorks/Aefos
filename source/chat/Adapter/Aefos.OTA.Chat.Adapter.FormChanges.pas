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
  TFormChangesResultPushProc = reference to procedure(
    const AResultJson: string);

  TFormAfterCapture = record
    DfmAfter: string;
    HasAfterPng: Boolean;
    AfterPng: TBytes;
    SourceTexts: TArray<string>;
  end;

  TAefosFormChangesAdapter = class sealed
  private
    FTurn: TAefosFormChangesTurn;
    FBeforePngByForm: TDictionary<string, TBytes>;
    FBeforeImgIdByForm: TDictionary<string, string>;
    FSourcesBeforeByForm: TDictionary<string, TArray<TFormSourceFileWrite>>;
    FAfterByForm: TDictionary<string, TFormAfterCapture>;
    FCardStore: TAefosFormChangeCardStore;
    FImgSeq: Integer;
    FSuspended: Boolean;
    FOnImage: TFormChangesImagePushProc;
    FOnPayload: TFormChangesPayloadPushProc;
    FOnResult: TFormChangesResultPushProc;
    procedure _OnBeforeDesignMutation(const AModuleFileName: string;
      const AForm: TComponent);
    procedure _OnBeforeModuleClose(const AModuleFileName: string);
    function _CaptureAfter(const AFormId: string): Boolean;
    procedure _EmitCard(const AFormId: string);
    function _NextImageId: string;
    procedure _EmitResult(const AResultJson: string);
  public
    constructor Create(const AOnImage: TFormChangesImagePushProc;
      const AOnPayload: TFormChangesPayloadPushProc;
      const AOnResult: TFormChangesResultPushProc = nil);
    destructor Destroy; override;
    procedure InstallHook;
    procedure UninstallHook;
    procedure BeginTurn;
    procedure FinishTurn;
    procedure HandleAction(const AMessage: string);
    class procedure Trace(const AMsg: string); static;
  end;

implementation

uses
  System.IOUtils,
  System.NetEncoding,
  ToolsAPI,
  Aefos.Compat.IO,
  Aefos.Harness.View,
  Aefos.MCP.OTA.FacadeShared,
  Aefos.MCP.OTA.ReviewGate,
  Aefos.MCP.SourceLanguage;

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
    LDfmPath := DesignFileFor(AModuleFileName);
    if TFile.Exists(LDfmPath) then
    try
      Result := TAefosText.ReadAllUtf8(LDfmPath);
    except
      Result := '';
    end;
  end;
end;

function _FindSourceEditorByFileName(const AModule: IOTAModule;
  const AFileName: string): IOTASourceEditor;
var
  LIdx: Integer;
  LEditor: IOTAEditor;
  LSource: IOTASourceEditor;
begin
  Result := nil;
  if (not Assigned(AModule)) or (AFileName = '') then
    Exit;
  for LIdx := 0 to AModule.GetModuleFileCount - 1 do
  begin
    LEditor := AModule.GetModuleFileEditor(LIdx);
    if Supports(LEditor, IOTASourceEditor, LSource) and
       SameText(LSource.FileName, AFileName) then
      Exit(LSource);
  end;
  for LIdx := 0 to AModule.GetModuleFileCount - 1 do
  begin
    LEditor := AModule.GetModuleFileEditor(LIdx);
    if Supports(LEditor, IOTASourceEditor, LSource) and
       SameText(ExtractFileName(LSource.FileName), ExtractFileName(AFileName)) then
      Exit(LSource);
  end;
end;

function _ReadSourceFileForModule(const AModule: IOTAModule;
  const AFileName: string): string;
var
  LSource: IOTASourceEditor;
  LReader: IOTAEditReader;
begin
  Result := '';
  if Assigned(AModule) and (AFileName <> '') then
  begin
    LSource := _FindSourceEditorByFileName(AModule, AFileName);
    if Assigned(LSource) then
    begin
      LReader := LSource.CreateReader;
      if Assigned(LReader) then
      begin
        Result := TReviewGate.AcceptedView(LSource.FileName,
          TFacadeShared.ReadBytes(LReader));
        Exit;
      end;
    end;
  end;
  if (AFileName <> '') and TFile.Exists(AFileName) then
  try
    Result := TAefosText.ReadAllUtf8(AFileName);
  except
    Result := '';
  end;
end;

{ TAefosFormChangesAdapter }

constructor TAefosFormChangesAdapter.Create(
  const AOnImage: TFormChangesImagePushProc;
  const AOnPayload: TFormChangesPayloadPushProc;
  const AOnResult: TFormChangesResultPushProc);
begin
  inherited Create;
  FTurn := TAefosFormChangesTurn.Create;
  FBeforePngByForm := TDictionary<string, TBytes>.Create;
  FBeforeImgIdByForm := TDictionary<string, string>.Create;
  FSourcesBeforeByForm := TDictionary<string, TArray<TFormSourceFileWrite>>.Create;
  FAfterByForm := TDictionary<string, TFormAfterCapture>.Create;
  FCardStore := TAefosFormChangeCardStore.Create(FORM_CHANGES_MAX_CARDS);
  FImgSeq := 0;
  FSuspended := False;
  FOnImage := AOnImage;
  FOnPayload := AOnPayload;
  FOnResult := AOnResult;
end;

destructor TAefosFormChangesAdapter.Destroy;
begin
  UninstallHook;
  FCardStore.Free;
  FAfterByForm.Free;
  FSourcesBeforeByForm.Free;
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
  GOnBeforeModuleClose :=
    procedure(const AModuleFileName: string)
    begin
      _OnBeforeModuleClose(AModuleFileName);
    end;
end;

procedure TAefosFormChangesAdapter.UninstallHook;
begin
  THarnessView.SetBeforeDesignMutation(nil);
  GOnBeforeModuleClose := nil;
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
  FSourcesBeforeByForm.Clear;
  FAfterByForm.Clear;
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
  LCompanions: TArray<string>;
  LBeforeSources: TArray<TFormSourceFileWrite>;
  LIdx: Integer;
begin
  try
    if FSuspended then
    begin
      Trace(Format('Hook: module="%s" suspended=True', [AModuleFileName]));
      Exit;
    end;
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
    LCompanions := CompanionSourceFiles(LFormId);
    SetLength(LBeforeSources, Length(LCompanions));
    for LIdx := 0 to High(LCompanions) do
    begin
      LBeforeSources[LIdx].FileName := LCompanions[LIdx];
      LBeforeSources[LIdx].Text := _ReadSourceFileForModule(LModule, LCompanions[LIdx]);
    end;
    LKey := LowerCase(LFormId);
    FSourcesBeforeByForm.AddOrSetValue(LKey, LBeforeSources);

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

function TAefosFormChangesAdapter._CaptureAfter(const AFormId: string): Boolean;
var
  LKey, LDfmAfter, LReason: string;
  LModule: IOTAModule;
  LForm: TComponent;
  LCapture: TFormAfterCapture;
  LStoredBefore: TArray<TFormSourceFileWrite>;
  LCompanions: TArray<string>;
  LIdx: Integer;
begin
  Result := False;
  LModule := nil;
  if not TFacadeShared.ResolveUnitModule(AFormId, LModule) then
  begin
    Trace(Format('CaptureAfter form="%s": resolve=False', [AFormId]));
    Exit;
  end;
  LDfmAfter := _ReadDfmForModule(LModule, AFormId);
  if LDfmAfter = '' then
  begin
    Trace(Format('CaptureAfter form="%s": resolve=True dfmAfterLen=0', [AFormId]));
    Exit;
  end;

  LKey := LowerCase(AFormId);
  LCapture := Default(TFormAfterCapture);
  LCapture.DfmAfter := LDfmAfter;

  LForm := _RootFormOfModule(LModule);
  LReason := '';
  LCapture.HasAfterPng := Assigned(LForm)
    and TFacadeShared.TryCaptureFormPng(LForm, LCapture.AfterPng, LReason, 4000);

  if not FSourcesBeforeByForm.TryGetValue(LKey, LStoredBefore) then
    SetLength(LStoredBefore, 0);
  if Length(LStoredBefore) > 0 then
  begin
    SetLength(LCapture.SourceTexts, Length(LStoredBefore));
    for LIdx := 0 to High(LStoredBefore) do
      LCapture.SourceTexts[LIdx] := _ReadSourceFileForModule(
        LModule, LStoredBefore[LIdx].FileName);
  end
  else
  begin
    LCompanions := CompanionSourceFiles(AFormId);
    SetLength(LCapture.SourceTexts, Length(LCompanions));
    for LIdx := 0 to High(LCompanions) do
      LCapture.SourceTexts[LIdx] := _ReadSourceFileForModule(
        LModule, LCompanions[LIdx]);
  end;

  FAfterByForm.AddOrSetValue(LKey, LCapture);
  Trace(Format(
    'CaptureAfter form="%s": dfmAfterLen=%d afterCapture=%s reason="%s"',
    [AFormId, Length(LDfmAfter), BoolToStr(LCapture.HasAfterPng, True), LReason]));
  Result := True;
end;

procedure TAefosFormChangesAdapter._EmitCard(const AFormId: string);
var
  LKey, LBeforeImgId, LAfterImgId, LPayload, LPayloadInfo: string;
  LBeforeBytes: TBytes;
  LCapture: TFormAfterCapture;
  LHasBefore: Boolean;
  LSnapshot: TFormChangeSnapshot;
  LStoredBefore: TArray<TFormSourceFileWrite>;
  LCompanions: TArray<string>;
  LSnapSources: TArray<TFormSourceFileSnapshot>;
  LIdx: Integer;
begin
  LKey := LowerCase(AFormId);
  if not FAfterByForm.TryGetValue(LKey, LCapture) then
    Exit;

  LHasBefore := FBeforePngByForm.TryGetValue(LKey, LBeforeBytes)
    and FBeforeImgIdByForm.TryGetValue(LKey, LBeforeImgId);
  if not LHasBefore then
    LBeforeImgId := '';

  if LHasBefore and LCapture.HasAfterPng and
     _SameBytes(LBeforeBytes, LCapture.AfterPng) then
    LAfterImgId := LBeforeImgId
  else if LHasBefore and LCapture.HasAfterPng then
    LAfterImgId := _NextImageId
  else
    LAfterImgId := '';

  LPayload := FTurn.Finish(AFormId, LCapture.DfmAfter, LAfterImgId);
  if LPayload = '' then
    LPayloadInfo := 'no change'
  else
    LPayloadInfo := IntToStr(Length(LPayload));
  Trace(Format('EmitCard form="%s": payload=%s', [AFormId, LPayloadInfo]));
  if LPayload = '' then
    Exit;

  LSnapshot := Default(TFormChangeSnapshot);
  LSnapshot.CardId := FTurn.LastCardId;
  LSnapshot.ModuleFileName := AFormId;
  if not FSourcesBeforeByForm.TryGetValue(LKey, LStoredBefore) then
    SetLength(LStoredBefore, 0);
  if Length(LStoredBefore) > 0 then
  begin
    SetLength(LSnapSources, Length(LStoredBefore));
    for LIdx := 0 to High(LStoredBefore) do
    begin
      LSnapSources[LIdx].FileName := LStoredBefore[LIdx].FileName;
      LSnapSources[LIdx].BeforeText := LStoredBefore[LIdx].Text;
      if LIdx <= High(LCapture.SourceTexts) then
        LSnapSources[LIdx].AfterText := LCapture.SourceTexts[LIdx]
      else
        LSnapSources[LIdx].AfterText := '';
    end;
  end
  else
  begin
    LCompanions := CompanionSourceFiles(AFormId);
    SetLength(LSnapSources, Length(LCompanions));
    for LIdx := 0 to High(LCompanions) do
    begin
      LSnapSources[LIdx].FileName := LCompanions[LIdx];
      LSnapSources[LIdx].BeforeText := '';
      if LIdx <= High(LCapture.SourceTexts) then
        LSnapSources[LIdx].AfterText := LCapture.SourceTexts[LIdx]
      else
        LSnapSources[LIdx].AfterText := '';
    end;
  end;
  LSnapshot.SourceFiles := LSnapSources;
  LSnapshot.DfmBefore := FTurn.LastDfmBefore;
  LSnapshot.DfmAfter := LCapture.DfmAfter;
  FCardStore.Add(LSnapshot);

  if LHasBefore and LCapture.HasAfterPng and (LBeforeImgId <> LAfterImgId)
    and (LAfterImgId <> '') and Assigned(FOnImage) then
  begin
    Trace(Format('FOnImage id="%s" bytes=%d', [LBeforeImgId, Length(LBeforeBytes)]));
    FOnImage(LBeforeImgId, 'data:image/png;base64,' +
      TNetEncoding.Base64.EncodeBytesToString(LBeforeBytes));
    Trace(Format('FOnImage id="%s" bytes=%d', [LAfterImgId, Length(LCapture.AfterPng)]));
    FOnImage(LAfterImgId, 'data:image/png;base64,' +
      TNetEncoding.Base64.EncodeBytesToString(LCapture.AfterPng));
  end;

  if Assigned(FOnPayload) then
  begin
    Trace(Format('FOnPayload len=%d', [Length(LPayload)]));
    FOnPayload(LPayload);
  end;
end;

procedure TAefosFormChangesAdapter._OnBeforeModuleClose(
  const AModuleFileName: string);
var
  LForms: TArray<string>;
  LFormId: string;
begin
  try
    if FSuspended or (not FTurn.Active) then
      Exit;
    if AModuleFileName <> '' then
    begin
      if FTurn.HasNote(AModuleFileName) then
        _CaptureAfter(AModuleFileName);
      Exit;
    end;
    LForms := FTurn.Forms;
    // Always re-read an open form: an earlier capture may be out of date. A
    // form already closed does not resolve, so its capture is kept.
    for LFormId in LForms do
      _CaptureAfter(LFormId);
  except
    // Never raise into a tool call.
  end;
end;

procedure TAefosFormChangesAdapter.FinishTurn;
var
  LForms: TArray<string>;
  LFormId: string;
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
      if _CaptureAfter(LFormId) or FAfterByForm.ContainsKey(LowerCase(LFormId)) then
        _EmitCard(LFormId);
    end;
    FTurn.EndTurn;
    FBeforePngByForm.Clear;
    FBeforeImgIdByForm.Clear;
    FSourcesBeforeByForm.Clear;
    FAfterByForm.Clear;
    Trace('EndTurn');
  except
    // Never raise on turn completion.
    try
      FTurn.EndTurn;
      FBeforePngByForm.Clear;
      FBeforeImgIdByForm.Clear;
      FSourcesBeforeByForm.Clear;
      FAfterByForm.Clear;
    except
    end;
  end;
end;

procedure TAefosFormChangesAdapter._EmitResult(const AResultJson: string);
begin
  if Assigned(FOnResult) then
    FOnResult(AResultJson);
end;

procedure TAefosFormChangesAdapter.HandleAction(const AMessage: string);
var
  LAction: TFormChangeActionKind;
  LForced: Boolean;
  LCardId, LActionStr, LCurrentDfm, LDfmPath: string;
  LCurrentSources: TArray<string>;
  LSnapshot: TFormChangeSnapshot;
  LDecision: TFormChangeDecision;
  LModule: IOTAModule;
  LFormEditor: IOTAFormEditor;
  LIdx: Integer;
begin
  LCardId := '';
  LActionStr := 'undo';
  try
    if not TryParseFormChangeMessage(AMessage, LAction, LForced, LCardId) then
      Exit;
    if LAction = fcaRedo then
      LActionStr := 'redo'
    else
      LActionStr := 'undo';

    if not FCardStore.TryFind(LCardId, LSnapshot) then
    begin
      _EmitResult(BuildFormChangeResultJson(LCardId, LActionStr, 'error',
        'card-expired'));
      Exit;
    end;

    LModule := nil;
    TFacadeShared.ResolveUnitModule(LSnapshot.ModuleFileName, LModule);
    SetLength(LCurrentSources, Length(LSnapshot.SourceFiles));
    for LIdx := 0 to High(LSnapshot.SourceFiles) do
      LCurrentSources[LIdx] := _ReadSourceFileForModule(
        LModule, LSnapshot.SourceFiles[LIdx].FileName);
    LCurrentDfm := _ReadDfmForModule(LModule, LSnapshot.ModuleFileName);

    LDecision := DecideFormChangeAction(LAction, LForced, LCurrentSources,
      LCurrentDfm, LSnapshot);
    if LDecision.Status = fcdsChanged then
    begin
      _EmitResult(BuildFormChangeResultJson(LCardId, LActionStr, 'changed', ''));
      Exit;
    end;
    if LDecision.Status = fcdsError then
    begin
      _EmitResult(BuildFormChangeResultJson(LCardId, LActionStr, 'error',
        LDecision.ErrorMessage));
      Exit;
    end;

    LDfmPath := DesignFileFor(LSnapshot.ModuleFileName);
    for LIdx := 0 to High(LDecision.TargetSourceFiles) do
      if LDecision.TargetSourceFiles[LIdx].FileName <> '' then
        TReviewGate.AcceptReviewForUnit(LDecision.TargetSourceFiles[LIdx].FileName);
    FSuspended := True;
    try
      // Write all companion source files + design file to disk first and refresh
      // the module once, because TFacadeShared.RefreshModuleFromDisk vetoes
      // Refresh(True) whenever a sibling buffer is dirty (_ModuleHasUnsavedSibling).
      // Writing together and refreshing once keeps sources and .dfm/.fmx consistent.
      for LIdx := 0 to High(LDecision.TargetSourceFiles) do
        if LDecision.TargetSourceFiles[LIdx].FileName <> '' then
          TFile.WriteAllText(LDecision.TargetSourceFiles[LIdx].FileName,
            LDecision.TargetSourceFiles[LIdx].Text, TEncoding.UTF8);
      TFile.WriteAllText(LDfmPath, LDecision.TargetDfm, TEncoding.UTF8);
      if Assigned(LModule) then
      begin
        LModule.Refresh(True);
        LFormEditor := THarnessView.FirstFormEditor(LModule);
        if Assigned(LFormEditor) then
          LFormEditor.Show;
      end;
    finally
      FSuspended := False;
    end;
    TReviewGate.PushReviewFeedback(
      TReviewGate.FormatCardFeedbackLine(LSnapshot.ModuleFileName,
        LAction <> fcaRedo));
    _EmitResult(BuildFormChangeResultJson(LCardId, LActionStr, 'done', ''));
  except
    on E: Exception do
    begin
      Trace(Format('HandleAction error card="%s": %s', [LCardId, E.Message]));
      try
        _EmitResult(BuildFormChangeResultJson(LCardId, LActionStr, 'error',
          E.Message));
      except
      end;
    end;
  end;
end;

end.
