unit Tests.MCP.ReadOnlyTools;

{
  Pure headless tests for TMCPReadOnlyTools and TMCPServer tools/list
  annotations (annotations.readOnlyHint).
}

interface

type
  TCheckProc = procedure(const AName: string; const ACond: Boolean);

procedure RunReadOnlyToolsTests(const ACheck: TCheckProc);

implementation

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  Aefos.MCP.Types,
  Aefos.MCP.Server,
  Aefos.MCP.ReadOnlyTools;

var
  GCheck: TCheckProc;

procedure AssertTrue(const ACond: Boolean; const AMsg: string);
begin
  GCheck('read-only tools: ' + AMsg, ACond);
end;

type
  TNullTransport = class(TInterfacedObject, IMCPTransport)
  public
    procedure Start(const APipeName: string);
    procedure Stop;
    procedure Send(const AFrame: string);
    procedure SetOnFrame(const ACallback: TMCPFrameCallback);
  end;

procedure TNullTransport.Start(const APipeName: string);
begin
end;

procedure TNullTransport.Stop;
begin
end;

procedure TNullTransport.Send(const AFrame: string);
begin
end;

procedure TNullTransport.SetOnFrame(const ACallback: TMCPFrameCallback);
begin
end;

function _MakeEmptySchema: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('type', 'object');
  Result.AddPair('properties', TJSONObject.Create);
end;

procedure TestReadToolsAreReadOnly;
const
  CReaders: array[0..15] of string = (
    'GetBuildStatus',
    'GetCompilerErrors',
    'GetActiveProject',
    'GetOpenEditorFiles',
    'GetFormProperties',
    'ReadUnit',
    'IsUnitOpen',
    'FindSymbolUsages',
    'FindInProject',
    'FindInEditor',
    'GetSelection',
    'QueryAuditLog',
    'ListProjectForms',
    'GetDebugState',
    'ListSkills',
    'GetPendingReviews'
  );
var
  LName: string;
begin
  for LName in CReaders do
    AssertTrue(TMCPReadOnlyTools.IsReadOnly(LName),
      LName + ' is read-only');
  AssertTrue(TMCPReadOnlyTools.IsReadOnly('getactiveproject'),
    'lookup is case-insensitive');
end;

procedure TestWritersAndUnknownsAreNotReadOnly;
const
  CNonReaders: array[0..13] of string = (
    'RunBuild',
    'SaveAllFiles',
    'SetFormProperty',
    'EditUnit',
    'UndoEditor',
    'CleanProject',
    'OpenFormDesigner',
    'OpenUnitInEditor',
    'EvaluateExpression',
    'StepOver',
    'InspectLocals',
    'GetReviewFeedback',
    'UnknownToolName',
    ''
  );
var
  LName: string;
begin
  for LName in CNonReaders do
    AssertTrue(not TMCPReadOnlyTools.IsReadOnly(LName),
      '"' + LName + '" is not read-only');
end;

procedure TestNoMutatingVerbPrefixesAndSorted;
const
  CMutatingPrefixes: array[0..22] of string = (
    'Add', 'Set', 'Remove', 'Insert', 'Replace', 'Overwrite', 'Delete',
    'Rename', 'Move', 'Fix', 'Create', 'Save', 'Run', 'Open', 'Close',
    'Undo', 'Execute', 'Send', 'Step', 'Clean', 'Build', 'Stop', 'Show'
  );
var
  LNames: TArray<string>;
  LName, LPrefix: string;
  LIndex: Integer;
begin
  LNames := TMCPReadOnlyTools.AllNames;
  AssertTrue(Length(LNames) > 0, 'read-only list is non-empty');
  for LIndex := 0 to High(LNames) do
  begin
    LName := LNames[LIndex];
    for LPrefix in CMutatingPrefixes do
      AssertTrue(
        not SameText(Copy(LName, 1, Length(LPrefix)), LPrefix),
        LName + ' does not start with mutating prefix ' + LPrefix);
    if LIndex > 0 then
      AssertTrue(CompareText(LNames[LIndex - 1], LName) < 0,
        LNames[LIndex - 1] + ' precedes ' + LName + ' alphabetically');
  end;
end;

procedure TestServerToolsListAnnotations;
var
  LServer: TMCPServer;
  LRespFrame, LToolName: string;
  LRootVal, LToolsVal, LAnnVal, LHintVal: TJSONValue;
  LRootObj, LResultObj, LToolObj, LAnnObj: TJSONObject;
  LToolsArr: TJSONArray;
  LIndex: Integer;
  LReadChecked, LWriteChecked: Boolean;
begin
  LServer := TMCPServer.Create(
    function: IMCPTransport
    begin
      Result := TNullTransport.Create;
    end,
    procedure(const AProc: TThreadProcedure)
    begin
      if Assigned(AProc) then
        AProc();
    end,
    '1.0.0-test');
  try
    LServer.RegisterTool(TMCPToolDescriptor.Create(
      'GetActiveProject',
      'Get active project',
      'Reads active project metadata.',
      _MakeEmptySchema,
      nil,
      function(const AParams: TJSONObject;
        const AContext: IMCPToolContext): TMCPToolResult
      begin
        Result := TMCPToolResult.Text('{}');
      end));
    LServer.RegisterTool(TMCPToolDescriptor.Create(
      'RunBuild',
      'Run build',
      'Starts a background build.',
      _MakeEmptySchema,
      nil,
      function(const AParams: TJSONObject;
        const AContext: IMCPToolContext): TMCPToolResult
      begin
        Result := TMCPToolResult.Text('{}');
      end));

    LRespFrame := LServer.DispatchInspectorFrame(
      '{"jsonrpc":"2.0","id":1,"method":"tools/list"}');
    LRootVal := TJSONObject.ParseJSONValue(LRespFrame);
    try
      AssertTrue(LRootVal is TJSONObject, 'tools/list returned a JSON object');
      LRootObj := TJSONObject(LRootVal);
      LResultObj := LRootObj.GetValue('result') as TJSONObject;
      AssertTrue(Assigned(LResultObj), 'tools/list has result');
      LToolsVal := LResultObj.GetValue('tools');
      AssertTrue(LToolsVal is TJSONArray, 'tools/list has tools array');
      LToolsArr := TJSONArray(LToolsVal);

      LReadChecked := False;
      LWriteChecked := False;
      for LIndex := 0 to LToolsArr.Count - 1 do
      begin
        LToolObj := LToolsArr.Items[LIndex] as TJSONObject;
        LToolName := (LToolObj.GetValue('name') as TJSONString).Value;
        LAnnVal := LToolObj.GetValue('annotations');
        if LToolName = 'GetActiveProject' then
        begin
          LReadChecked := True;
          AssertTrue(LAnnVal is TJSONObject,
            'read tool has annotations object');
          LAnnObj := TJSONObject(LAnnVal);
          LHintVal := LAnnObj.GetValue('readOnlyHint');
          AssertTrue((LHintVal is TJSONBool) and TJSONBool(LHintVal).AsBoolean,
            'read tool has annotations.readOnlyHint = true');
        end
        else if LToolName = 'RunBuild' then
        begin
          LWriteChecked := True;
          AssertTrue(not Assigned(LAnnVal),
            'writer tool has no annotations key');
        end;
      end;
      AssertTrue(LReadChecked and LWriteChecked,
        'both read and writer tools appeared in tools/list');
    finally
      LRootVal.Free;
    end;
  finally
    LServer.Free;
  end;
end;

procedure RunReadOnlyToolsTests(const ACheck: TCheckProc);
begin
  GCheck := ACheck;
  Writeln('-- TMCPReadOnlyTools & tools/list annotations --');
  TestReadToolsAreReadOnly;
  TestWritersAndUnknownsAreNotReadOnly;
  TestNoMutatingVerbPrefixesAndSorted;
  TestServerToolsListAnnotations;
end;

end.
