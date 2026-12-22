unit Aefos.MCP.OTA.ReviewedReplace;

{
  Shared OTA helpers for language-strategy editors: active-project membership
  check, uses-section normalization, and change-review whole-buffer / block
  replacement. Extracted from Lang.Pascal.UsesEditor, Lang.Cpp.UsesEditor, and
  FormDesignerService so there is one copy of each.
}

interface

uses
  ToolsAPI;

function IsActiveProjectModule(const APath: string): Boolean;
function NormalizeUsesSection(const ASection: string;
  const ADefaultSection: string = 'interface'): string;
function ApplyReviewedReplace(const APath, ACurrent, ANew: string;
  const AChanged: Boolean; out AOutChanged: Boolean): Boolean;
procedure ReviewAndSpliceBlock(const ASource: IOTASourceEditor;
  const AOldBlock, ANewBlock: string; const ARevealLine: Integer);

implementation

uses
  System.SysUtils,
  Aefos.Harness.View,
  Aefos.MCP.Types,
  Aefos.MCP.OTA.FacadeShared,
  Aefos.MCP.OTA.ReviewGate;

function IsActiveProjectModule(const APath: string): Boolean;
var
  LPaths: TArray<string>;
  LFor: Integer;
begin
  Result := False;
  if APath = '' then Exit;
  LPaths := TFacadeShared.EnumProjectUnitPaths;
  for LFor := 0 to High(LPaths) do
    if SameText(LPaths[LFor], APath) then
      Exit(True);
end;

function NormalizeUsesSection(const ASection: string;
  const ADefaultSection: string): string;
begin
  Result := LowerCase(Trim(ASection));
  if Result = '' then
    Result := LowerCase(Trim(ADefaultSection));
  if (Result <> 'interface') and (Result <> 'implementation') then
    Result := '';
end;

function ApplyReviewedReplace(const APath, ACurrent, ANew: string;
  const AChanged: Boolean; out AOutChanged: Boolean): Boolean;
var
  LDiffReason, LReason: string;
  LApplied: Boolean;
begin
  AOutChanged := False;
  if not AChanged then
    Exit(True);
  case TReviewGate.ReviewBufferChange(APath, ACurrent, ANew, LDiffReason) of
    ddApplied:
      begin
        AOutChanged := True;
        Exit(True);
      end;
    ddRejected:
      Exit(False);
  end;
  LReason := 'edit-failed';
  Result := THarnessView.WithLiveSource(APath, lsCodeMutation,
    procedure(const Ctx: ILiveSourceContext)
    begin
      if not Ctx.ReplaceWhole(ANew) then
        Ctx.Fail('edit-failed');
    end,
    LApplied, LReason);
  AOutChanged := Result;
end;

procedure ReviewAndSpliceBlock(const ASource: IOTASourceEditor;
  const AOldBlock, ANewBlock: string; const ARevealLine: Integer);
var
  LDiffReason, LBuf: string;
  LApprover: IMCPDiffApprover;
  LDecision: TMCPDiffDecision;
begin
  if not Assigned(ASource) then Exit;
  LDiffReason := '';
  LApprover := TReviewGate.GlobalDiffApprover;
  if Assigned(LApprover) then
    LDecision := LApprover.ReviewEdit(ASource.FileName, AOldBlock,
      ANewBlock, LDiffReason)
  else
    LDecision := ddUnavailable;
  if LDecision = ddUnavailable then
  begin
    LBuf := TFacadeShared.ReadBytes(ASource.CreateReader);
    LBuf := StringReplace(LBuf, AOldBlock, ANewBlock, []);
    TFacadeShared.ReplaceWholeBuffer(ASource, LBuf);
  end;
  THarnessView.EnsureCodeView(ASource, ARevealLine);
end;

end.
