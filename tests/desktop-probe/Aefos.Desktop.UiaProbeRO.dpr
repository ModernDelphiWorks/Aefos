program Aefos.Desktop.UiaProbeRO;

{
  READ-ONLY UI Automation probe for the Aefos "Desktop MCP" frontier.

  PURPOSE
  -------
  Prove that the hand-written import Aefos.Win.UIAutomation closes the D11/D12
  gap (those IDEs do NOT ship Winapi.UIAutomation) by exercising the exact COM
  vtable slots the Desktop MCP needs - WITHOUT touching, mutating, or closing
  anything on the machine.

  It does ONLY three read-only things:
    [1] list_windows : GetRootElement -> FindAll(Children) over the UIA root,
                       reading each top-level window's Name / ControlType.
    [2] inspect      : walk the element tree of ONE already-open, benign window
                       (the Windows desktop shell, "Program Manager") via the
                       control-view TreeWalker, reading Name / ControlType /
                       AutomationId at each node.
    [3] signature    : print a compact, comparable summary line.

  IT NEVER: SetValue, Invoke, SendInput, launches an app, types, or closes /
  kills any window or process. Zero side effects. (The mutating probe once
  hijacked a user's open Notepad - never again.)

  ENGINE SELECTION (for the cross-proof)
  --------------------------------------
  Define USE_WINAPI_UIA to bind against the RTL's Winapi.UIAutomation (the
  known-good D13 reference ABI); leave it undefined to bind against our own
  Aefos.Win.UIAutomation. The SAME source compiled both ways must produce the
  SAME tree - that equality is the vtable-correctness proof.

  Exit code 0 = enumerate + walk both succeeded. 1 = a check failed. 2 = crash.
}

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  Winapi.ActiveX,
  System.SysUtils,
  System.Variants,
  System.Win.ComObj,
{$IFDEF USE_WINAPI_UIA}
  Winapi.UIAutomation;
{$ELSE}
  Aefos.Win.UIAutomation;
{$ENDIF}

const
{$IFDEF USE_WINAPI_UIA}
  ENGINE = 'Winapi.UIAutomation (RTL reference, D13-only)';
{$ELSE}
  ENGINE = 'Aefos.Win.UIAutomation (hand-written import)';
{$ENDIF}

var
  GFailures: Integer = 0;
  GTopLevelCount: Integer = 0;
  GProgmanNodes: Integer = 0;

procedure Check(const AName: string; ACondition: Boolean; const ADetail: string);
var
  LSuffix: string;
begin
  if ADetail = '' then
    LSuffix := ''
  else
    LSuffix := ' -> ' + ADetail;
  if ACondition then
    Writeln('  PASS  ', AName, LSuffix)
  else
  begin
    Writeln('  FAIL  ', AName, LSuffix);
    Inc(GFailures);
  end;
end;

// --- read-only property helpers (OleVariant: no manual BSTR frees) -----------

function ElName(const AEl: IUIAutomationElement): string;
var
  LVar: OleVariant;
begin
  Result := '';
  if AEl = nil then
    Exit;
  if Succeeded(AEl.GetCurrentPropertyValue(UIA_NamePropertyId, LVar)) then
    if not VarIsNull(LVar) and not VarIsEmpty(LVar) then
      Result := VarToStr(LVar);
end;

function ElAutoId(const AEl: IUIAutomationElement): string;
var
  LVar: OleVariant;
begin
  Result := '';
  if AEl = nil then
    Exit;
  if Succeeded(AEl.GetCurrentPropertyValue(UIA_AutomationIdPropertyId, LVar)) then
    if not VarIsNull(LVar) and not VarIsEmpty(LVar) then
      Result := VarToStr(LVar);
end;

function ElControlType(const AEl: IUIAutomationElement): Integer;
var
  LVar: OleVariant;
begin
  Result := 0;
  if AEl = nil then
    Exit;
  if Succeeded(AEl.GetCurrentPropertyValue(UIA_ControlTypePropertyId, LVar)) then
    if not VarIsNull(LVar) and not VarIsEmpty(LVar) then
      Result := LVar;
end;

function CtName(ACt: Integer): string;
begin
  case ACt of
    UIA_ButtonControlTypeId:   Result := 'Button';
    UIA_EditControlTypeId:     Result := 'Edit';
    UIA_MenuItemControlTypeId: Result := 'MenuItem';
    UIA_MenuBarControlTypeId:  Result := 'MenuBar';
    UIA_WindowControlTypeId:   Result := 'Window';
    UIA_TextControlTypeId:     Result := 'Text';
    UIA_ToolBarControlTypeId:  Result := 'ToolBar';
    UIA_GroupControlTypeId:    Result := 'Group';
    UIA_DocumentControlTypeId: Result := 'Document';
    UIA_PaneControlTypeId:     Result := 'Pane';
    UIA_TitleBarControlTypeId: Result := 'TitleBar';
  else
    Result := 'Ct#' + IntToStr(ACt);
  end;
end;

// [1] list_windows: enumerate top-level windows from the UIA root (read-only).
procedure ProbeListWindows(const AUia: IUIAutomation);
var
  LRoot, LChild: IUIAutomationElement;
  LTrue: IUIAutomationCondition;
  LArr: IUIAutomationElementArray;
  LCount, LIndex, LShown: Integer;
  LName: string;
begin
  Writeln('[1] list_windows  (UIA root -> top-level windows)');
  Check('GetRootElement', Succeeded(AUia.GetRootElement(LRoot)) and (LRoot <> nil), '');
  if LRoot = nil then
    Exit;
  Check('CreateTrueCondition', Succeeded(AUia.CreateTrueCondition(LTrue)), '');
  Check('root.FindAll(Children)',
    Succeeded(LRoot.FindAll(TreeScope_Children, LTrue, LArr)) and (LArr <> nil), '');
  if LArr = nil then
    Exit;
  LArr.get_Length(LCount);
  GTopLevelCount := LCount;
  Check('at least one top-level window', LCount > 0, Format('%d element(s)', [LCount]));
  LShown := 0;
  for LIndex := 0 to LCount - 1 do
  begin
    if Failed(LArr.GetElement(LIndex, LChild)) or (LChild = nil) then
      Continue;
    LName := ElName(LChild);
    if (LName <> '') and (LShown < 10) then
    begin
      Writeln('        - [', CtName(ElControlType(LChild)), '] ', LName);
      Inc(LShown);
    end;
  end;
  Writeln;
end;

// Depth-first tree dump via the control-view walker (read-only inspect).
procedure DumpTree(const AUia: IUIAutomation; const AEl: IUIAutomationElement;
  ADepth, AMaxDepth, AMaxNodes: Integer; var ACount: Integer);
var
  LWalker: IUIAutomationTreeWalker;
  LChild, LNext: IUIAutomationElement;
  LPad, LAuto: string;
begin
  if (AEl = nil) or (ADepth > AMaxDepth) or (ACount > AMaxNodes) then
    Exit;
  if Failed(AUia.get_ControlViewWalker(LWalker)) or (LWalker = nil) then
    Exit;
  if Failed(LWalker.GetFirstChildElement(AEl, LChild)) then
    Exit;
  while (LChild <> nil) and (ACount <= AMaxNodes) do
  begin
    Inc(ACount);
    LPad := StringOfChar(' ', 8 + ADepth * 2);
    LAuto := ElAutoId(LChild);
    if LAuto <> '' then
      LAuto := '  (autoId=' + LAuto + ')';
    Writeln(LPad, '[', CtName(ElControlType(LChild)), '] "', ElName(LChild), '"', LAuto);
    DumpTree(AUia, LChild, ADepth + 1, AMaxDepth, AMaxNodes, ACount);
    if Failed(LWalker.GetNextSiblingElement(LChild, LNext)) then
      Break;
    LChild := LNext;
  end;
end;

// [2] inspect: walk a benign, already-open window's tree. The Windows desktop
// shell ("Program Manager" / class Progman) is always present and is NEVER
// touched - pure reads only.
procedure ProbeInspectBenign(const AUia: IUIAutomation);
var
  LProgman: IUIAutomationElement;
  LHwnd: HWND;
begin
  Writeln('[2] inspect benign window (desktop shell "Program Manager", read-only)');
  LHwnd := FindWindow('Progman', nil);
  Check('locate desktop shell HWND (Progman)', LHwnd <> 0, Format('hwnd=$%x', [LHwnd]));
  if LHwnd = 0 then
  begin
    Writeln;
    Exit;
  end;
  Check('ElementFromHandle (HWND -> element)',
    Succeeded(AUia.ElementFromHandle(LHwnd, LProgman)) and (LProgman <> nil), '');
  if LProgman = nil then
  begin
    Writeln;
    Exit;
  end;
  Writeln('        root: [', CtName(ElControlType(LProgman)), '] "', ElName(LProgman), '"');
  GProgmanNodes := 0;
  DumpTree(AUia, LProgman, 0, 3, 60, GProgmanNodes);
  Check('tree walk yielded elements', GProgmanNodes > 0, Format('%d node(s)', [GProgmanNodes]));
  Writeln;
end;

var
  LUia: IUIAutomation;
begin
  try
    Writeln('Aefos Desktop READ-ONLY probe (list_windows + inspect, no mutation)');
    Writeln('engine: ', ENGINE);
    Writeln;

    CoInitializeEx(nil, COINIT_MULTITHREADED);
    try
      LUia := CreateComObject(CLSID_CUIAutomation) as IUIAutomation;
      Check('CoCreateInstance(CLSID_CUIAutomation) as IUIAutomation', LUia <> nil, '');
      Writeln;
      if LUia <> nil then
      begin
        ProbeListWindows(LUia);
        ProbeInspectBenign(LUia);
      end;
    finally
      LUia := nil;
      CoUninitialize;
    end;

    Writeln('SIGNATURE  engine-agnostic: toplevel=', GTopLevelCount,
      ' progman_nodes=', GProgmanNodes);
    Writeln;
    if GFailures = 0 then
    begin
      Writeln('ALL PASS - read-only enumerate + tree walk succeeded via ', ENGINE, '.');
      ExitCode := 0;
    end
    else
    begin
      Writeln(Format('%d CHECK(S) FAILED (see above).', [GFailures]));
      ExitCode := 1;
    end;
  except
    on E: Exception do
    begin
      Writeln('EXCEPTION: ', E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
