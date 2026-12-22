unit Aefos.MCP.OTA.PairedWrite;

{
  Reusable two-file reviewed write with automatic rollback of the first file
  when the second file is rejected or fails to apply.
}

interface

uses
  ToolsAPI;

// Applies AFirstNew to AFirstPath (via review gate or silent live replace),
// then applies ASecondNew to ASecondPath and reveals ASecondRevealLine on
// ASecondEditor. If the second write is rejected or fails, rolls AFirstPath
// back to AFirstCurrent and reports the outcome in AReason.
function ExecutePairedWrite(const AFirstPath, AFirstCurrent, AFirstNew,
  ASecondPath, ASecondCurrent, ASecondNew: string;
  const ASecondEditor: IOTASourceEditor; const ASecondRevealLine: Integer;
  out AReason: string): Boolean;

implementation

uses
  System.SysUtils,
  System.Classes,
  Aefos.Harness.View,
  Aefos.MCP.Types,
  Aefos.MCP.OTA.ReviewGate;

function _FormatFirstRejectedReason(const ADiffReason: string): string;
begin
  if ADiffReason <> '' then
    Result := 'change rejected by the user in the inline diff: ' + ADiffReason
  else
    Result := 'change rejected by the user in the inline diff';
end;

function _FormatSecondRejectedReason(const ARollbackOk: Boolean;
  const ADiffReason: string): string;
begin
  if ARollbackOk then
    Result := 'cpp change rejected by the user in the inline diff (header rolled back)'
  else
    Result := 'cpp change rejected by the user in the inline diff (header still holds the declaration; rollback failed)';
  if ADiffReason <> '' then
    Result := Result + ': ' + ADiffReason;
end;

function _ApplyFirstFile(const APath, ACurrent, ANew: string;
  out AReason: string): Boolean;
var
  LDiffReason, LReason: string;
  LChanged: Boolean;
begin
  AReason := '';
  case TReviewGate.ReviewBufferChange(APath, ACurrent, ANew, LDiffReason) of
    ddApplied:
      Exit(True);
    ddRejected:
      begin
        AReason := _FormatFirstRejectedReason(LDiffReason);
        Exit(False);
      end;
  end;
  LReason := 'edit-failed';
  Result := THarnessView.WithLiveSource(APath, lsCodeMutation,
    procedure(const Ctx: ILiveSourceContext)
    begin
      if not Ctx.ReplaceWhole(ANew) then
        Ctx.Fail('edit-failed');
    end,
    LChanged, LReason);
  if not Result then
    AReason := LReason;
end;

function _RollbackFirstFile(const APath, ACurrent: string): Boolean;
var
  LChanged: Boolean;
  LReason: string;
begin
  try
    TThread.Synchronize(nil, procedure
    begin
      if TReviewGate.ReviewPendingForUnit(APath) then
        TReviewGate.AcceptReviewForUnit(APath);
    end);
  except
  end;
  Result := THarnessView.WithLiveSource(APath, lsCodeMutation,
    procedure(const Ctx: ILiveSourceContext)
    begin
      if not Ctx.ReplaceWhole(ACurrent) then
        Ctx.Fail('rollback-failed');
    end,
    LChanged, LReason);
end;

function _ApplySecondFile(const APath, ACurrent, ANew: string;
  const AEditor: IOTASourceEditor; const ARevealLine: Integer;
  out ARejected: Boolean; out AReason: string): Boolean;
var
  LDiffReason, LReason: string;
  LChanged: Boolean;
begin
  ARejected := False;
  AReason := '';
  case TReviewGate.ReviewBufferChange(APath, ACurrent, ANew, LDiffReason) of
    ddApplied:
      begin
        try
          TThread.Synchronize(nil, procedure
          begin
            THarnessView.EnsureCodeView(AEditor, ARevealLine);
          end);
        except
        end;
        Exit(True);
      end;
    ddRejected:
      begin
        ARejected := True;
        AReason := LDiffReason;
        Exit(False);
      end;
  end;
  LReason := 'edit-failed';
  Result := THarnessView.WithLiveSource(APath, lsCodeMutation,
    procedure(const Ctx: ILiveSourceContext)
    begin
      if Ctx.ReplaceWhole(ANew) then
        Ctx.RevealLine(ARevealLine)
      else
        Ctx.Fail('edit-failed');
    end,
    LChanged, LReason);
  if not Result then
    AReason := LReason;
end;

function ExecutePairedWrite(const AFirstPath, AFirstCurrent, AFirstNew,
  ASecondPath, ASecondCurrent, ASecondNew: string;
  const ASecondEditor: IOTASourceEditor; const ASecondRevealLine: Integer;
  out AReason: string): Boolean;
var
  LRejected, LRollbackOk: Boolean;
  LSecondReason: string;
begin
  // Both files go through TReviewGate.ReviewBufferChange so both register
  // pending reviews. GutterReview tracks pending changes per UnitPath in
  // GChanges, so the .h and the .cpp stay pending together.
  AReason := '';
  if not _ApplyFirstFile(AFirstPath, AFirstCurrent, AFirstNew, AReason) then
    Exit(False);

  if _ApplySecondFile(ASecondPath, ASecondCurrent, ASecondNew,
    ASecondEditor, ASecondRevealLine, LRejected, LSecondReason) then
    Exit(True);

  LRollbackOk := _RollbackFirstFile(AFirstPath, AFirstCurrent);
  if LRejected then
    AReason := _FormatSecondRejectedReason(LRollbackOk, LSecondReason)
  else if LRollbackOk then
    AReason := 'cpp write failed (header rolled back): ' + LSecondReason
  else
    AReason := 'cpp write failed (header still holds the declaration; rollback failed): ' +
      LSecondReason;
  Result := False;
end;

end.
