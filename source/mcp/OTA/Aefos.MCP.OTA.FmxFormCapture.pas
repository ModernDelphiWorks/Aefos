unit Aefos.MCP.OTA.FmxFormCapture;

{
  Offscreen PNG capture for FireMonkey (FMX) design forms.
  Isolated in its own unit so VCL units never collide with FMX.Forms /
  FMX.Controls / FMX.Graphics symbol names.

  Requires `fmx` in Aefos.MCP.Tools.OTA (fmx<ver>.bpl is always present in the
  RAD Studio IDE — it hosts the FMX form designer in Delphi 12 (290) and
  Delphi 13 (370) on both Win32 and Win64).
}

interface

uses
  System.SysUtils,
  System.Classes;

// Returns True when AComponent is an FMX form (inherits FMX.Forms.TCommonCustomForm).
function IsFmxDesignForm(const AComponent: TComponent): Boolean;

// Captures an FMX design form offscreen into PNG bytes.
// False + AReason ('capture-unsupported: ...', 'capture-too-large', or
// 'capture-failed: <message>') on failure. Never raises. Main thread only.
function TryCaptureFmxFormPng(const AForm: TComponent;
  out APngBytes: TBytes; out AReason: string;
  const AMaxSide: Integer = 0): Boolean;

implementation

uses
  System.Types,
  System.UITypes,
  FMX.Types,
  FMX.Graphics,
  FMX.Controls,
  FMX.Forms;

function IsFmxDesignForm(const AComponent: TComponent): Boolean;
begin
  Result := AComponent is TCommonCustomForm;
end;

function TryCaptureFmxFormPng(const AForm: TComponent;
  out APngBytes: TBytes; out AReason: string;
  const AMaxSide: Integer): Boolean;
var
  LFmxForm: TCommonCustomForm;
  LCustomForm: TCustomForm;
  LBitmap: TBitmap;
  LStream: TMemoryStream;
  LWidth, LHeight, LIdx: Integer;
  LControl: TControl;
  LRect: TRectF;
begin
  SetLength(APngBytes, 0);
  AReason := '';
  Result := False;
  if not (AForm is TCommonCustomForm) then
  begin
    AReason := 'capture-unsupported: not an FMX form';
    Exit;
  end;
  LFmxForm := TCommonCustomForm(AForm);
  LWidth := LFmxForm.ClientWidth;
  LHeight := LFmxForm.ClientHeight;
  if LWidth <= 0 then
    LWidth := LFmxForm.Width;
  if LHeight <= 0 then
    LHeight := LFmxForm.Height;
  if (LWidth <= 0) or (LHeight <= 0) then
  begin
    AReason := 'capture-failed: form has zero dimensions';
    Exit;
  end;
  if (AMaxSide > 0) and ((LWidth > AMaxSide) or (LHeight > AMaxSide)) then
  begin
    AReason := 'capture-too-large';
    Exit;
  end;

  try
    LBitmap := TBitmap.Create(LWidth, LHeight);
    try
      if not LBitmap.Canvas.BeginScene then
      begin
        AReason := 'capture-failed: unable to begin FMX canvas scene';
        Exit;
      end;
      try
        // Clear to an opaque default surface before painting Fill, so forms
        // with Fill.Kind = TBrushKind.None still produce a clean opaque image.
        LBitmap.Canvas.Clear(TAlphaColors.White);
        if LFmxForm is TCustomForm then
        begin
          LCustomForm := TCustomForm(LFmxForm);
          if LCustomForm.Fill.Kind <> TBrushKind.None then
            LBitmap.Canvas.FillRect(RectF(0, 0, LWidth, LHeight), 0, 0,
              AllCorners, 1.0, LCustomForm.Fill);
        end;

        for LIdx := 0 to LFmxForm.ChildrenCount - 1 do
        begin
          if not (LFmxForm.Children[LIdx] is TControl) then
            Continue;
          LControl := TControl(LFmxForm.Children[LIdx]);
          if (not LControl.Visible) or (LControl.Width <= 0) or (LControl.Height <= 0) then
            Continue;
          LRect := RectF(
            LControl.Position.X,
            LControl.Position.Y,
            LControl.Position.X + LControl.Width,
            LControl.Position.Y + LControl.Height);
          LControl.PaintTo(LBitmap.Canvas, LRect);
        end;
      finally
        LBitmap.Canvas.EndScene;
      end;

      LStream := TMemoryStream.Create;
      try
        LBitmap.SaveToStream(LStream);
        if LStream.Size <= 0 then
        begin
          AReason := 'capture-failed: empty PNG stream';
          Exit;
        end;
        SetLength(APngBytes, LStream.Size);
        LStream.Position := 0;
        LStream.ReadBuffer(APngBytes[0], LStream.Size);
        Result := True;
      finally
        LStream.Free;
      end;
    finally
      LBitmap.Free;
    end;
  except
    on E: Exception do
    begin
      SetLength(APngBytes, 0);
      AReason := 'capture-failed: ' + E.Message;
      Result := False;
    end;
  end;
end;

end.
