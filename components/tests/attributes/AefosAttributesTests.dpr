program AefosAttributesTests;

{$APPTYPE CONSOLE}
{$R+}

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.SyncObjs,
  System.Generics.Collections,
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Http.Dispatch,
  Aefos.Comp.MCP.Server,
  Aefos.Comp.MCP.ToolSet,
  Aefos.Comp.MCP.Fluent,
  Aefos.Comp.MCP.Attributes;

var
  GTotalTests: Integer = 0;
  GPassedTests: Integer = 0;
  GFailedTests: Integer = 0;

procedure AssertTrue(ACondition: Boolean; const AMessage: string);
begin
  Inc(GTotalTests);
  if ACondition then
    Inc(GPassedTests)
  else
  begin
    Inc(GFailedTests);
    WriteLn('  [FAIL] ', AMessage);
  end;
end;

procedure AssertEquals(const AExpected, AActual, AMessage: string);
begin
  Inc(GTotalTests);
  if AExpected = AActual then
    Inc(GPassedTests)
  else
  begin
    Inc(GFailedTests);
    WriteLn(Format('  [FAIL] %s: expected "%s" got "%s"',
      [AMessage, AExpected, AActual]));
  end;
end;

procedure AssertEqualsInt(AExpected, AActual: Integer; const AMessage: string);
begin
  Inc(GTotalTests);
  if AExpected = AActual then
    Inc(GPassedTests)
  else
  begin
    Inc(GFailedTests);
    WriteLn(Format('  [FAIL] %s: expected %d got %d',
      [AMessage, AExpected, AActual]));
  end;
end;

// The Win64 RTL converts with one unit of error in the last digit, so the text is
// compared with a tolerance; the caller also checks that digits were not dropped.
function ParsesBackTo(const AText: string; const AExpected: Double): Boolean;
var
  LFormat: TFormatSettings;
  LValue: Double;
begin
  LFormat := TFormatSettings.Create;
  LFormat.DecimalSeparator := '.';
  Result := TryStrToFloat(AText, LValue, LFormat) and (Abs(LValue - AExpected) < 1E-16);
end;

function ContainsTextCI(const AHaystack, ANeedle: string): Boolean;
begin
  Result := Pos(LowerCase(ANeedle), LowerCase(AHaystack)) > 0;
end;

type
  TTestOrderStatus = (osPending, osApproved, osCancelled);
  TTestFlagSet = set of TTestOrderStatus;

  TTestLineRecord = record
    FSku: string;
    FQty: Integer;
    Flag: Boolean;
  end;

  TTestHeaderRecord = record
    FOrderId: Int64;
    FTotalAmount: Double;
    FStatus: TTestOrderStatus;
    FLines: TArray<TTestLineRecord>;
  end;

  TDepth9 = record FVal: Integer; end;
  TDepth8 = record FNext: TDepth9; end;
  TDepth7 = record FNext: TDepth8; end;
  TDepth6 = record FNext: TDepth7; end;
  TDepth5 = record FNext: TDepth6; end;
  TDepth4 = record FNext: TDepth5; end;
  TDepth3 = record FNext: TDepth4; end;
  TDepth2 = record FNext: TDepth3; end;
  TDepth1 = record FNext: TDepth2; end;

  TBadFieldRecord = record
    FBadTime: TTime;
  end;

  TNanRecord = record
    FVal: Double;
  end;

  TEmptyRecord = record
  end;

  TAllTypesTool = class
  public
    [MCPTool('echo_ints', 'Tests integer types', mrlReadOnly)]
    function EchoInts(
      AByte: Byte;
      AShort: ShortInt;
      AWord: Word;
      ASmall: SmallInt;
      ACardinal: Cardinal;
      AInt: Integer;
      AInt64: Int64;
      AUInt64: UInt64): string;

    [MCPTool('echo_floats', 'Tests float types', mrlReadOnly)]
    function EchoFloats(
      ADbl: Double;
      ASng: Single;
      AExt: Extended;
      ACurr: Currency): Double;

    [MCPTool('echo_scalars', 'Tests string, boolean, date, datetime, enum', mrlReadOnly)]
    function EchoScalars(
      const AStr: string;
      ABool: Boolean;
      ADate: TDate;
      ADateTime: TDateTime;
      AStatus: TTestOrderStatus): string;

    [MCPTool('echo_arrays_json', 'Tests dynamic arrays and JSON parameters', mrlReadOnly)]
    function EchoArraysJson(
      const ANums: TArray<Integer>;
      const AStrs: TArray<string>;
      AObj: TJSONObject;
      AArr: TJSONArray): string;

    [MCPTool('opt_params', 'Tests optional parameters', mrlReadOnly)]
    function OptParams(
      [MCPOptional('42')] AWithDef: Integer;
      [MCPOptional] ANoDefInt: Integer;
      [MCPOptional] ANoDefStr: string;
      [MCPOptional] ANoDefObj: TJSONObject;
      [MCPOptional] ANoDefArr: TArray<Integer>;
      [MCPOptional('osapproved')] ADefEnum: TTestOrderStatus): string;

    [MCPTool('ctx_first', 'Tests context injected first', mrlReadOnly)]
    function CtxFirst(ACtx: IAefosMCPToolContext; AVal: Integer): string;

    [MCPTool('ctx_middle', 'Tests context injected middle', mrlReadOnly)]
    function CtxMiddle(AFirst: string; ACtx: IAefosMCPToolContext; ALast: Integer): string;

    [MCPTool('ctx_last', 'Tests context injected last', mrlReadOnly)]
    function CtxLast(AVal: Integer; ACtx: IAefosMCPToolContext): string;

    [MCPTool('proc_ok', 'Procedure returning OK', mrlReadOnly)]
    procedure ProcOk;

    [MCPTool('ret_int', 'Returns integer', mrlReadOnly)]
    function RetInt(AX: Integer): Integer;

    [MCPTool('ret_uint64', 'Returns uint64', mrlReadOnly)]
    function RetUInt64: UInt64;

    [MCPTool('ret_bool', 'Returns boolean', mrlReadOnly)]
    function RetBool(AV: Boolean): Boolean;

    [MCPTool('ret_date', 'Returns date', mrlReadOnly)]
    function RetDate: TDate;

    [MCPTool('ret_datetime', 'Returns datetime', mrlReadOnly)]
    function RetDateTime: TDateTime;

    [MCPTool('ret_enum', 'Returns enum', mrlReadOnly)]
    function RetEnum: TTestOrderStatus;

    [MCPTool('ret_tool_result', 'Returns TAefosMCPToolResult', mrlReadOnly)]
    function RetToolResult: TAefosMCPToolResult;

    [MCPTool('ret_json_obj', 'Returns TJSONObject', mrlReadOnly)]
    function RetJsonObj(AReturnNil: Boolean): TJSONObject;

    [MCPTool('ret_json_arr', 'Returns TJSONArray', mrlReadOnly)]
    function RetJsonArr(AReturnNil: Boolean): TJSONArray;

    [MCPTool('ret_record', 'Returns nested record', mrlReadOnly)]
    function RetRecord: TTestHeaderRecord;

    [MCPTool('ret_dyn_scalars', 'Returns dynamic array of scalars', mrlReadOnly)]
    function RetDynScalars: TArray<Integer>;

    [MCPTool('ret_dyn_records', 'Returns dynamic array of records', mrlReadOnly)]
    function RetDynRecords: TArray<TTestLineRecord>;

    [MCPTool('meta_tool', 'Metadata and scopes tool', mrlWrite)]
    [MCPTitle('Metadata Tool Title')]
    [MCPIdempotent]
    [MCPClosedWorld]
    [MCPScopes('erp.write')]
    function MetaTool(
      [MCPParam('custom_x', 'Custom X param')] AX: Integer): string;

    [MCPTool('raise_err', 'Raises an exception', mrlReadOnly)]
    function RaiseErr: string;

    [MCPTool('thread_sum', 'Thread safe calculation', mrlReadOnly)]
    function ThreadSum(AA, AB: Integer): Integer;

    [MCPTool('ret_double_sum', 'Returns 0.1 + 0.2', mrlReadOnly)]
    function RetDoubleSum: Double;

    [MCPTool('ret_one_third', 'Returns 1.0 / 3.0', mrlReadOnly)]
    function RetOneThird: Double;

    [MCPTool('ret_single_01', 'Returns Single(0.1)', mrlReadOnly)]
    function RetSingle01: Single;

    [MCPTool('ret_curr_01234', 'Returns Currency 0.1234', mrlReadOnly)]
    function RetCurr01234: Currency;

    [MCPTool('ret_curr_max', 'Returns max Currency', mrlReadOnly)]
    function RetCurrMax: Currency;

    [MCPTool('ret_nan_record', 'Returns record with NaN', mrlReadOnly)]
    function RetNanRecord: TNanRecord;

    [MCPTool('ret_nan_scalar', 'Returns scalar NaN', mrlReadOnly)]
    function RetNanScalar: Double;

    [MCPTool('stdcall_arr', 'Stdcall with array parameters', mrlReadOnly)]
    function StdcallArr(const ANums: TArray<Integer>; const AStrs: TArray<string>): string; stdcall;

    [MCPTool('echo_curr_arr', 'Sums currency array', mrlReadOnly)]
    function EchoCurrArr(const AVals: TArray<Currency>): Currency;
  end;

  TBaseTool = class
  public
    [MCPTool('base_only', 'Inherited base tool', mrlReadOnly)]
    function BaseOnly: string;
    [MCPTool('virt_overridden_with_attr', 'Base virtual', mrlReadOnly)]
    function VirtWithAttr: string; virtual;
    [MCPTool('virt_overridden_no_attr', 'Base virtual no attr on override', mrlReadOnly)]
    function VirtNoAttr: string; virtual;
  end;

  TDerivedTool = class(TBaseTool)
  public
    [MCPTool('virt_overridden_with_attr', 'Derived virtual', mrlWrite)]
    function VirtWithAttr: string; override;
    function VirtNoAttr: string; override;
  end;

  TDynamicBaseTool = class
  public
    [MCPTool('dyn_tool', 'Base dynamic', mrlReadOnly)]
    function DynMethod: string; dynamic;
  end;

  TDynamicDerivedTool = class(TDynamicBaseTool)
  public
    [MCPTool('dyn_tool', 'Derived dynamic', mrlWrite)]
    function DynMethod: string; override;
  end;

  TOwnerDataModule = class(TComponent)
  public
    FToolSet: TAefosMCPToolSet;
    constructor Create(AOwner: TComponent); override;
    [MCPTool('dm_ping', 'DataModule ping', mrlReadOnly)]
    function Ping: string;
  end;

  TTestComponentTool = class(TComponent)
  public
    [MCPTool('comp_ping', 'Component ping', mrlReadOnly)]
    function Ping: string;
  end;

  TPlainOwnedTool = class
  public
    FFreedFlag: PBoolean;
    destructor Destroy; override;
    [MCPTool('owned_ping', 'Owned ping', mrlReadOnly)]
    function Ping: string;
  end;

  { Error test classes }
  TErrNoTools = class
  public
    function PlainMethod: Integer;
  end;

  TErrPrivateOnly = class
  private
    [MCPTool('priv_tool', 'Private tool', mrlReadOnly)]
    function PrivTool: Integer;
  end;

  {$RTTI EXPLICIT METHODS([vcPrivate, vcPublic])}
  TErrPrivateWithRtti = class
  private
    [MCPTool('priv_rtti_tool', 'Private tool with RTTI', mrlReadOnly)]
    function PrivTool: Integer;
  end;
  {$RTTI INHERIT}

  TErrCtor = class
  public
    [MCPTool('ctor_tool', 'Ctor', mrlReadOnly)]
    constructor Create;
  end;

  TErrDtor = class
  public
    [MCPTool('dtor_tool', 'Dtor', mrlReadOnly)]
    destructor Destroy; override;
  end;

  TErrClassMethod = class
  public
    [MCPTool('cls_tool', 'Class method', mrlReadOnly)]
    class function ClsFunc: Integer;
  end;

  TErrStaticMethod = class
  public
    [MCPTool('static_tool', 'Static method', mrlReadOnly)]
    class function StaticFunc: Integer; static;
  end;

  TErrMultiAttr = class
  public
    [MCPTool('t1', 'First', mrlReadOnly)]
    [MCPTool('t2', 'Second', mrlReadOnly)]
    function Multi: Integer;
  end;

  TErrOrphanTitle = class
  public
    [MCPTitle('Orphan')]
    function Foo: Integer;
  end;

  TErrOrphanParam = class
  public
    function Foo([MCPParam('Orphan param')] AX: Integer): Integer;
  end;

  TErrEmptyDesc = class
  public
    [MCPTool('empty_desc', '   ', mrlReadOnly)]
    function Foo: Integer;
  end;

  TErrInvalidName = class
  public
    [MCPTool('bad name!', 'Desc', mrlReadOnly)]
    function Foo: Integer;
  end;

  TErrDupInClass = class
  public
    [MCPTool('dup_tool', 'Desc 1', mrlReadOnly)]
    function Foo1: Integer;
    [MCPTool('dup_tool', 'Desc 2', mrlReadOnly)]
    function Foo2: Integer;
  end;

  TErrVarParam = class
  public
    [MCPTool('var_p', 'Desc', mrlReadOnly)]
    function Foo(var AX: Integer): Integer;
  end;

  TErrOutParam = class
  public
    [MCPTool('out_p', 'Desc', mrlReadOnly)]
    function Foo(out AX: Integer): Integer;
  end;

  TErrUntypedParam = class
  public
    [MCPTool('untyped_p', 'Desc', mrlReadOnly)]
    function Foo(const AX): Integer;
  end;

  TErrOpenArrayParam = class
  public
    [MCPTool('open_arr', 'Desc', mrlReadOnly)]
    function Foo(const AX: array of Integer): Integer;
  end;

  TErrUnsupportedParam = class
  public
    [MCPTool('bad_param', 'Desc', mrlReadOnly)]
    function Foo(ATime: TTime): Integer;
  end;

  TErrUnsupportedSetParam = class
  public
    [MCPTool('bad_set', 'Desc', mrlReadOnly)]
    function Foo(ASet: TTestFlagSet): Integer;
  end;

  TErrDupExposedParam = class
  public
    [MCPTool('dup_param', 'Desc', mrlReadOnly)]
    function Foo(
      [MCPParam('same', 'First')] AA: Integer;
      [MCPParam('same', 'Second')] AB: Integer): Integer;
  end;

  TErrBadDefault = class
  public
    [MCPTool('bad_def', 'Desc', mrlReadOnly)]
    function Foo([MCPOptional('not_an_int')] AX: Integer): Integer;
  end;

  TErrDefaultOnJson = class
  public
    [MCPTool('def_json', 'Desc', mrlReadOnly)]
    function Foo([MCPOptional('{}')] AObj: TJSONObject): Integer;
  end;

  TErrDefaultOnArray = class
  public
    [MCPTool('def_arr', 'Desc', mrlReadOnly)]
    function Foo([MCPOptional('[1]')] AArr: TArray<Integer>): Integer;
  end;

  TErrContextDecorated = class
  public
    [MCPTool('ctx_dec', 'Desc', mrlReadOnly)]
    function Foo([MCPParam('Ctx')] ACtx: IAefosMCPToolContext): Integer;
  end;

  TErrTwoContexts = class
  public
    [MCPTool('two_ctx', 'Desc', mrlReadOnly)]
    function Foo(ACtx1, ACtx2: IAefosMCPToolContext): Integer;
  end;

  TErrUnsupportedReturn = class
  public
    [MCPTool('bad_ret', 'Desc', mrlReadOnly)]
    function Foo: TTime;
  end;

  TErrBadRecordField = class
  public
    [MCPTool('bad_rec', 'Desc', mrlReadOnly)]
    function Foo: TBadFieldRecord;
  end;

  TErrDeepRecord = class
  public
    [MCPTool('deep_rec', 'Desc', mrlReadOnly)]
    function Foo: TDepth1;
  end;

  TErrAllOrNothing = class
  public
    [MCPTool('aon_first_valid', 'Valid tool', mrlReadOnly)]
    function FirstValid: Integer;
    [MCPTool('aon_second_invalid', 'Invalid tool', mrlReadOnly)]
    function SecondInvalid(AX: Variant): Integer;
  end;

  TErrLongBool = class
  public
    [MCPTool('longbool_p', 'Desc', mrlReadOnly)]
    function Foo(AB: LongBool): Integer;
  end;

  TErrEmptyRecord = class
  public
    [MCPTool('empty_rec', 'Desc', mrlReadOnly)]
    function Foo: TEmptyRecord;
  end;

  TErrUInt64Default = class
  public
    [MCPTool('u64_def', 'Desc', mrlReadOnly)]
    function Foo([MCPOptional('18446744073709551615')] AX: UInt64): Integer;
  end;

  TErrDupMCPParam = class
  public
    [MCPTool('dup_mcpparam', 'Desc', mrlReadOnly)]
    function Foo([MCPParam('One')] [MCPParam('Two')] AX: Integer): Integer;
  end;

  TErrDupMCPOptional = class
  public
    [MCPTool('dup_mcpopt', 'Desc', mrlReadOnly)]
    function Foo([MCPOptional('1')] [MCPOptional('2')] AX: Integer): Integer;
  end;

  TErrEmptyParamDesc = class
  public
    [MCPTool('empty_pdesc', 'Desc', mrlReadOnly)]
    function Foo([MCPParam('   ')] AX: Integer): Integer;
  end;

  TErrEmptyParamName = class
  public
    [MCPTool('empty_pname', 'Desc', mrlReadOnly)]
    function Foo([MCPParam('  ', 'Valid desc')] AX: Integer): Integer;
  end;

  TErrCurrDefaultOverflow = class
  public
    [MCPTool('curr_def_ovf', 'Desc', mrlReadOnly)]
    function Foo([MCPOptional('1e300')] ACurr: Currency): Integer;
  end;

{ TAllTypesTool }

function TAllTypesTool.EchoInts(AByte: Byte; AShort: ShortInt; AWord: Word;
  ASmall: SmallInt; ACardinal: Cardinal; AInt: Integer; AInt64: Int64;
  AUInt64: UInt64): string;
begin
  Result := Format('%d|%d|%d|%d|%u|%d|%d|%u',
    [AByte, AShort, AWord, ASmall, ACardinal, AInt, AInt64, AUInt64]);
end;

function TAllTypesTool.EchoFloats(ADbl: Double; ASng: Single; AExt: Extended;
  ACurr: Currency): Double;
begin
  Result := ADbl + ASng + Double(AExt) + Double(ACurr);
end;

function TAllTypesTool.EchoScalars(const AStr: string; ABool: Boolean;
  ADate: TDate; ADateTime: TDateTime; AStatus: TTestOrderStatus): string;
begin
  Result := Format('%s|%s|%s|%s|%d',
    [AStr, BoolToStr(ABool, True), FormatDateTime('yyyy-mm-dd', ADate) + Copy('+time', 1, 5 * Ord(Frac(ADate) <> 0)),
     FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', ADateTime), Ord(AStatus)]);
end;

function TAllTypesTool.EchoArraysJson(const ANums: TArray<Integer>;
  const AStrs: TArray<string>; AObj: TJSONObject; AArr: TJSONArray): string;
var
  LSum: Integer;
  LIdx: Integer;
begin
  LSum := 0;
  for LIdx := 0 to High(ANums) do
    Inc(LSum, ANums[LIdx]);
  Result := Format('%d|%d|%s|%d',
    [LSum, Length(AStrs), AObj.GetString('k', ''), AArr.Count]);
end;

function TAllTypesTool.OptParams(AWithDef, ANoDefInt: Integer;
  ANoDefStr: string; ANoDefObj: TJSONObject; ANoDefArr: TArray<Integer>;
  ADefEnum: TTestOrderStatus): string;
begin
  Result := Format('%d|%d|%s|%s|%d|%d',
    [AWithDef, ANoDefInt, ANoDefStr,
     BoolToStr(ANoDefObj = nil, True), Length(ANoDefArr), Ord(ADefEnum)]);
end;

function TAllTypesTool.CtxFirst(ACtx: IAefosMCPToolContext; AVal: Integer): string;
begin
  Result := ACtx.GetPrincipal + ':' + IntToStr(AVal);
end;

function TAllTypesTool.CtxMiddle(AFirst: string; ACtx: IAefosMCPToolContext;
  ALast: Integer): string;
begin
  Result := AFirst + '|' + ACtx.GetRemoteAddress + '|' + IntToStr(ALast);
end;

function TAllTypesTool.CtxLast(AVal: Integer; ACtx: IAefosMCPToolContext): string;
begin
  Result := IntToStr(AVal) + ':' + ACtx.GetServerName;
end;

procedure TAllTypesTool.ProcOk;
begin
end;

function TAllTypesTool.RetInt(AX: Integer): Integer;
begin
  Result := AX * 2;
end;

function TAllTypesTool.RetUInt64: UInt64;
begin
  Result := High(UInt64);
end;

function TAllTypesTool.RetBool(AV: Boolean): Boolean;
begin
  Result := not AV;
end;

function TAllTypesTool.RetDate: TDate;
begin
  Result := EncodeDate(2026, 12, 19);
end;

function TAllTypesTool.RetDateTime: TDateTime;
begin
  Result := EncodeDate(2026, 12, 19) + EncodeTime(14, 30, 0, 0);
end;

function TAllTypesTool.RetEnum: TTestOrderStatus;
begin
  Result := osCancelled;
end;

function TAllTypesTool.RetToolResult: TAefosMCPToolResult;
begin
  Result := TAefosMCPToolResult.Text('custom-result');
end;

function TAllTypesTool.RetJsonObj(AReturnNil: Boolean): TJSONObject;
begin
  if AReturnNil then
    Exit(nil);
  Result := TJSONObject.Create;
  Result.AddPair('ok', TJSONBool.Create(True));
end;

function TAllTypesTool.RetJsonArr(AReturnNil: Boolean): TJSONArray;
begin
  if AReturnNil then
    Exit(nil);
  Result := TJSONArray.Create;
  Result.Add('a');
  Result.Add('b');
end;

function TAllTypesTool.RetRecord: TTestHeaderRecord;
begin
  Result.FOrderId := 9001;
  Result.FTotalAmount := 123.5;
  Result.FStatus := osApproved;
  SetLength(Result.FLines, 1);
  Result.FLines[0].FSku := 'SKU-1';
  Result.FLines[0].FQty := 3;
  Result.FLines[0].Flag := True;
end;

function TAllTypesTool.RetDynScalars: TArray<Integer>;
begin
  SetLength(Result, 3);
  Result[0] := 10;
  Result[1] := 20;
  Result[2] := 30;
end;

function TAllTypesTool.RetDynRecords: TArray<TTestLineRecord>;
begin
  SetLength(Result, 2);
  Result[0].FSku := 'A';
  Result[0].FQty := 1;
  Result[0].Flag := False;
  Result[1].FSku := 'B';
  Result[1].FQty := 2;
  Result[1].Flag := True;
end;

function TAllTypesTool.MetaTool(AX: Integer): string;
begin
  Result := 'meta:' + IntToStr(AX);
end;

function TAllTypesTool.RaiseErr: string;
begin
  raise Exception.Create('boom from method');
end;

function TAllTypesTool.ThreadSum(AA, AB: Integer): Integer;
begin
  Result := AA + AB;
end;

function TAllTypesTool.RetDoubleSum: Double;
begin
  Result := 0.30000000000000004;
end;

function TAllTypesTool.RetOneThird: Double;
begin
  Result := 1.0 / 3.0;
end;

function TAllTypesTool.RetSingle01: Single;
begin
  Result := 0.1;
end;

function TAllTypesTool.RetCurr01234: Currency;
begin
  Result := 0.1234;
end;

function TAllTypesTool.RetCurrMax: Currency;
begin
  Result := 922337203685477.5807;
end;

function TAllTypesTool.RetNanRecord: TNanRecord;
begin
  Result.FVal := NaN;
end;

function TAllTypesTool.RetNanScalar: Double;
begin
  Result := NaN;
end;

function TAllTypesTool.StdcallArr(const ANums: TArray<Integer>;
  const AStrs: TArray<string>): string;
var
  LSum: Integer;
  LIdx: Integer;
begin
  LSum := 0;
  for LIdx := 0 to High(ANums) do
    Inc(LSum, ANums[LIdx]);
  Result := Format('%d|%d', [LSum, Length(AStrs)]);
end;

function TAllTypesTool.EchoCurrArr(const AVals: TArray<Currency>): Currency;
var
  LIdx: Integer;
begin
  Result := 0;
  for LIdx := 0 to High(AVals) do
    Result := Result + AVals[LIdx];
end;

{ Inheritance }

function TDynamicBaseTool.DynMethod: string;
begin
  Result := 'base_dyn';
end;

function TDynamicDerivedTool.DynMethod: string;
begin
  Result := 'derived_dyn';
end;

constructor TOwnerDataModule.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FToolSet := TAefosMCPToolSet.Create(Self);
end;

function TOwnerDataModule.Ping: string;
begin
  Result := 'dm_pong';
end;

function TBaseTool.BaseOnly: string;
begin
  Result := 'base';
end;

function TBaseTool.VirtWithAttr: string;
begin
  Result := 'base_virt';
end;

function TBaseTool.VirtNoAttr: string;
begin
  Result := 'base_virt_no_attr';
end;

function TDerivedTool.VirtWithAttr: string;
begin
  Result := 'derived_virt';
end;

function TDerivedTool.VirtNoAttr: string;
begin
  Result := 'derived_virt_no_attr';
end;

{ TTestComponentTool & TPlainOwnedTool }

function TTestComponentTool.Ping: string;
begin
  Result := 'comp_pong';
end;

destructor TPlainOwnedTool.Destroy;
begin
  if Assigned(FFreedFlag) then
    FFreedFlag^ := True;
  inherited Destroy;
end;

function TPlainOwnedTool.Ping: string;
begin
  Result := 'owned_pong';
end;

{ Error classes }

function TErrNoTools.PlainMethod: Integer; begin Result := 0; end;
function TErrPrivateOnly.PrivTool: Integer; begin Result := 0; end;
function TErrPrivateWithRtti.PrivTool: Integer; begin Result := 0; end;
constructor TErrCtor.Create; begin inherited Create; end;
destructor TErrDtor.Destroy; begin inherited Destroy; end;
class function TErrClassMethod.ClsFunc: Integer; begin Result := 0; end;
class function TErrStaticMethod.StaticFunc: Integer; begin Result := 0; end;
function TErrMultiAttr.Multi: Integer; begin Result := 0; end;
function TErrOrphanTitle.Foo: Integer; begin Result := 0; end;
function TErrOrphanParam.Foo(AX: Integer): Integer; begin Result := AX; end;
function TErrEmptyDesc.Foo: Integer; begin Result := 0; end;
function TErrInvalidName.Foo: Integer; begin Result := 0; end;
function TErrDupInClass.Foo1: Integer; begin Result := 0; end;
function TErrDupInClass.Foo2: Integer; begin Result := 0; end;
function TErrVarParam.Foo(var AX: Integer): Integer; begin Result := AX; end;
function TErrOutParam.Foo(out AX: Integer): Integer; begin AX := 1; Result := 1; end;
function TErrUntypedParam.Foo(const AX): Integer; begin Result := 0; end;
function TErrOpenArrayParam.Foo(const AX: array of Integer): Integer; begin Result := Length(AX); end;
function TErrUnsupportedParam.Foo(ATime: TTime): Integer; begin Result := 0; end;
function TErrUnsupportedSetParam.Foo(ASet: TTestFlagSet): Integer; begin Result := 0; end;
function TErrDupExposedParam.Foo(AA, AB: Integer): Integer; begin Result := AA + AB; end;
function TErrBadDefault.Foo(AX: Integer): Integer; begin Result := AX; end;
function TErrDefaultOnJson.Foo(AObj: TJSONObject): Integer; begin Result := 0; end;
function TErrDefaultOnArray.Foo(AArr: TArray<Integer>): Integer; begin Result := 0; end;
function TErrContextDecorated.Foo(ACtx: IAefosMCPToolContext): Integer; begin Result := 0; end;
function TErrTwoContexts.Foo(ACtx1, ACtx2: IAefosMCPToolContext): Integer; begin Result := 0; end;
function TErrUnsupportedReturn.Foo: TTime; begin Result := 0; end;
function TErrBadRecordField.Foo: TBadFieldRecord; begin Result.FBadTime := 0; end;
function TErrDeepRecord.Foo: TDepth1; begin FillChar(Result, SizeOf(Result), 0); end;
function TErrAllOrNothing.FirstValid: Integer; begin Result := 1; end;
function TErrAllOrNothing.SecondInvalid(AX: Variant): Integer; begin Result := 0; end;
function TErrLongBool.Foo(AB: LongBool): Integer; begin Result := 0; end;
function TErrEmptyRecord.Foo: TEmptyRecord; begin FillChar(Result, SizeOf(Result), 0); end;
function TErrUInt64Default.Foo(AX: UInt64): Integer; begin Result := 0; end;
function TErrDupMCPParam.Foo(AX: Integer): Integer; begin Result := AX; end;
function TErrDupMCPOptional.Foo(AX: Integer): Integer; begin Result := AX; end;
function TErrEmptyParamDesc.Foo(AX: Integer): Integer; begin Result := AX; end;
function TErrEmptyParamName.Foo(AX: Integer): Integer; begin Result := AX; end;
function TErrCurrDefaultOverflow.Foo(ACurr: Currency): Integer; begin Result := 0; end;

{ HTTP helper }

function SendMcp(AServer: TAefosMCPServer; const ABody: string;
  const AToken: string = ''): TJSONObject;
var
  LReq: TAefosMCPHttpRequest;
  LResp: TAefosMCPHttpResponse;
  LVal: TJSONValue;
begin
  LReq := Default(TAefosMCPHttpRequest);
  LReq.Method := 'POST';
  LReq.Path := '/mcp';
  LReq.RemoteAddress := '127.0.0.1';
  LReq.Body := ABody;
  LReq.BearerToken := AToken;
  AServer.ProcessHttpRequest(LReq, LResp);
  LVal := TJSONObject.ParseJSONValue(LResp.Body);
  if LVal is TJSONObject then
    Result := TJSONObject(LVal)
  else
  begin
    LVal.Free;
    Result := nil;
  end;
end;

function CallTool(AServer: TAefosMCPServer; const AToolName, AArgsJson: string;
  const AToken: string = ''): TJSONObject;
var
  LBody: string;
begin
  LBody := Format('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"%s","arguments":%s}}',
    [AToolName, AArgsJson]);
  Result := SendMcp(AServer, LBody, AToken);
end;

function GetToolText(AResp: TJSONObject): string;
begin
  Result := AResp.GetString('result.content[0].text', '');
end;

function FindToolInList(AListResp: TJSONObject; const AName: string): TJSONObject;
var
  LArr: TJSONArray;
  LIdx: Integer;
  LObj: TJSONObject;
begin
  Result := nil;
  if not AListResp.TryGetArray('result.tools', LArr) then
    Exit;
  for LIdx := 0 to LArr.Count - 1 do
  begin
    if LArr.Items[LIdx] is TJSONObject then
    begin
      LObj := TJSONObject(LArr.Items[LIdx]);
      if LObj.GetString('name', '') = AName then
        Exit(LObj);
    end;
  end;
end;

procedure ExpectRegError(AToolSet: TAefosMCPToolSet; AInstance: TObject;
  const AExpectedSubstr1, AExpectedSubstr2, ATestName: string;
  AOwnsInstance: Boolean = False);
var
  LRaised: Boolean;
  LMsg: string;
begin
  LRaised := False;
  LMsg := '';
  try
    TAefosMCPAttributeTools.Register(AToolSet, AInstance, AOwnsInstance);
  except
    on E: EAefosMCPAttributeError do
    begin
      LRaised := True;
      LMsg := E.Message;
    end;
  end;
  AssertTrue(LRaised, ATestName + ' raised EAefosMCPAttributeError');
  if AExpectedSubstr1 <> '' then
    AssertTrue(ContainsTextCI(LMsg, AExpectedSubstr1),
      Format('%s msg contains "%s" (got "%s")', [ATestName, AExpectedSubstr1, LMsg]));
  if AExpectedSubstr2 <> '' then
    AssertTrue(ContainsTextCI(LMsg, AExpectedSubstr2),
      Format('%s msg contains "%s" (got "%s")', [ATestName, AExpectedSubstr2, LMsg]));
end;

type
  TWorkerThread = class(TThread)
  private
    FServer: TAefosMCPServer;
    FThreadIndex: Integer;
    FAllOk: Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(AServer: TAefosMCPServer; AThreadIndex: Integer);
    property AllOk: Boolean read FAllOk;
  end;

constructor TWorkerThread.Create(AServer: TAefosMCPServer; AThreadIndex: Integer);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FServer := AServer;
  FThreadIndex := AThreadIndex;
  FAllOk := True;
end;

procedure TWorkerThread.Execute;
var
  LIdx: Integer;
  LResp: TJSONObject;
  LExpected: string;
begin
  for LIdx := 1 to 50 do
  begin
    LResp := CallTool(FServer, 'thread_sum',
      Format('{"a":%d,"b":%d}', [FThreadIndex, LIdx]), 'full-token');
    try
      LExpected := IntToStr(FThreadIndex + LIdx);
      if (not Assigned(LResp)) or (GetToolText(LResp) <> LExpected) then
      begin
        FAllOk := False;
        Break;
      end;
    finally
      LResp.Free;
    end;
  end;
end;

procedure RunParamNameTests;
begin
  WriteLn('--- ParamNameFromPascal ---');
  AssertEquals('product', AefosMCPParamNameFromPascal('AProduct'), 'AProduct');
  AssertEquals('branch_id', AefosMCPParamNameFromPascal('ABranchId'), 'ABranchId');
  AssertEquals('xml_data', AefosMCPParamNameFromPascal('XMLData'), 'XMLData');
  AssertEquals('id', AefosMCPParamNameFromPascal('ID'), 'ID');
  AssertEquals('a', AefosMCPParamNameFromPascal('A'), 'A');
  AssertEquals('amount', AefosMCPParamNameFromPascal('Amount'), 'Amount');
  AssertEquals('user_id', AefosMCPParamNameFromPascal('UserID'), 'UserID');
end;

procedure RunAllTypesAndServerTests;
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LUser: TAefosMCPUserItem;
  LTools: TAllTypesTool;
  LReg: TAefosMCPAttributeTools;
  LResp: TJSONObject;
  LToolObj: TJSONObject;
  LArr: TJSONArray;
  LWorkers: array[0..7] of TWorkerThread;
  LIdx: Integer;
  LAllThreadsOk: Boolean;
  LSchemaProps: TJSONObject;
begin
  WriteLn('--- All Types, Schemas, Policies, Scopes, Concurrency ---');
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LTools := TAllTypesTool.Create;
  try
    LServer.TransportKind := mtkHosted;
    LServer.ServerName := 'AttrTestServer';
    LUser := LServer.Users.Add;
    LUser.Name := 'reader';
    LUser.Token := 'read-token';
    LUser.Scopes := 'erp.read';
    LUser := LServer.Users.Add;
    LUser.Name := 'writer';
    LUser.Token := 'full-token';
    LUser.Scopes := 'erp.read erp.write';
    LServer.ReloadUsers;

    LToolSet.Server := LServer;
    LReg := TAefosMCPAttributeTools.Register(LToolSet, LTools);
    AssertTrue(LReg.ToolCount > 10, 'Registered tool count > 10');

    LServer.Start;
    try
      // 1. tools/list with read-only scopes hides meta_tool
      LResp := SendMcp(LServer, '{"jsonrpc":"2.0","id":1,"method":"tools/list"}', 'read-token');
      try
        AssertTrue(FindToolInList(LResp, 'meta_tool') = nil, 'meta_tool hidden without erp.write scope');
        AssertTrue(FindToolInList(LResp, 'echo_ints') <> nil, 'echo_ints visible');
      finally
        LResp.Free;
      end;

      // 2. tools/list with full scopes shows meta_tool metadata
      LResp := SendMcp(LServer, '{"jsonrpc":"2.0","id":1,"method":"tools/list"}', 'full-token');
      try
        LToolObj := FindToolInList(LResp, 'meta_tool');
        AssertTrue(Assigned(LToolObj), 'meta_tool visible with erp.write scope');
        AssertEquals('Metadata Tool Title', LToolObj.GetString('title', ''), 'MCPTitle');
        AssertTrue(LToolObj.GetBoolean('annotations.idempotentHint', False), 'MCPIdempotent');
        AssertTrue(not LToolObj.GetBoolean('annotations.openWorldHint', True), 'MCPClosedWorld');
        AssertTrue(LToolObj.TryGetObject('inputSchema.properties.custom_x', LToolObj), 'MCPParam custom name');

        // Check ctx_first absent from schema
        LToolObj := FindToolInList(LResp, 'ctx_first');
        AssertTrue(Assigned(LToolObj), 'ctx_first found');
        AssertTrue(LToolObj.GetNode('inputSchema.properties.ctx') = nil, 'IAefosMCPToolContext absent from schema');
        AssertTrue(LToolObj.TryGetObject('inputSchema.properties', LSchemaProps) and (LSchemaProps.Count = 1),
          'ctx_first schema has only the val property');
        AssertTrue(LToolObj.GetNode('inputSchema.properties.val') <> nil, 'val present in schema');

        // Check enum schema
        LToolObj := FindToolInList(LResp, 'echo_scalars');
        AssertTrue(LToolObj.TryGetArray('inputSchema.properties.status.enum', LArr) and (LArr.Count = 3),
          'enum values in schema');
      finally
        LResp.Free;
      end;

      // 3. Integers & range errors
      LResp := CallTool(LServer, 'echo_ints',
        '{"byte":255,"short":-128,"word":65535,"small":-32768,"cardinal":4294967295,"int":-2147483648,"int64":-9000000000000,"u_int64":18446744073709551615}',
        'full-token');
      try
        AssertEquals('255|-128|65535|-32768|4294967295|-2147483648|-9000000000000|18446744073709551615',
          GetToolText(LResp), 'All integer types');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'echo_ints',
        '{"byte":256,"short":0,"word":0,"small":0,"cardinal":0,"int":0,"int64":0,"u_int64":0}',
        'full-token');
      try
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LResp.GetInteger('error.code', 0), 'Byte overflow -> -32602');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'byte'), 'Byte overflow names parameter');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'echo_ints',
        '{"byte":0,"short":-129,"word":0,"small":0,"cardinal":0,"int":0,"int64":0,"u_int64":0}',
        'full-token');
      try
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LResp.GetInteger('error.code', 0), 'ShortInt underflow -> -32602');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'short'), 'ShortInt underflow names parameter');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'echo_ints',
        '{"byte":0,"short":0,"word":65536,"small":0,"cardinal":0,"int":0,"int64":0,"u_int64":0}',
        'full-token');
      try
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LResp.GetInteger('error.code', 0), 'Word overflow -> -32602');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'word'), 'Word overflow names parameter');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'echo_ints',
        '{"byte":0,"short":0,"word":0,"small":32768,"cardinal":0,"int":0,"int64":0,"u_int64":0}',
        'full-token');
      try
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LResp.GetInteger('error.code', 0), 'SmallInt overflow -> -32602');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'small'), 'SmallInt overflow names parameter');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'echo_ints',
        '{"byte":0,"short":0,"word":0,"small":0,"cardinal":-1,"int":0,"int64":0,"u_int64":0}',
        'full-token');
      try
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LResp.GetInteger('error.code', 0), 'Cardinal underflow -> -32602');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'cardinal'), 'Cardinal underflow names parameter');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'echo_ints',
        '{"byte":0,"short":0,"word":0,"small":0,"cardinal":0,"int":0,"int64":1e30,"u_int64":0}',
        'full-token');
      try
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LResp.GetInteger('error.code', 0), 'Int64 overflow -> -32602');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'int64'), 'Int64 overflow names parameter');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'echo_ints',
        '{"byte":0,"short":0,"word":0,"small":0,"cardinal":0,"int":0,"int64":0,"u_int64":1e30}',
        'full-token');
      try
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LResp.GetInteger('error.code', 0), 'UInt64 overflow -> -32602');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'u_int64'), 'UInt64 overflow names parameter');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'echo_ints',
        '{"byte":0,"short":0,"word":0,"small":0,"cardinal":0,"int":0,"int64":0,"u_int64":-1}',
        'full-token');
      try
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LResp.GetInteger('error.code', 0), 'UInt64 underflow -> -32602');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'u_int64'), 'UInt64 underflow names parameter');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'echo_ints',
        '{"byte":0,"short":0,"word":0,"small":0,"cardinal":0,"int":1.5,"int64":0,"u_int64":0}',
        'full-token');
      try
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LResp.GetInteger('error.code', 0), 'Fractional int -> -32602');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'int'), 'Fractional int names parameter');
      finally
        LResp.Free;
      end;

      // 4. Floats & range errors & precision
      LResp := CallTool(LServer, 'echo_floats',
        '{"dbl":1.5,"sng":2.5,"ext":3.5,"curr":4.25}', 'full-token');
      try
        AssertEquals('11.75', GetToolText(LResp), 'All float types');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'echo_floats',
        '{"dbl":1.5,"sng":2.5,"ext":3.5,"curr":1e300}', 'full-token');
      try
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LResp.GetInteger('error.code', 0), 'Currency overflow -> -32602');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'curr'), 'Currency overflow names parameter');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'out of range'), 'Currency overflow says out of range');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'echo_floats',
        '{"dbl":1.5,"sng":1e300,"ext":3.5,"curr":4.25}', 'full-token');
      try
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LResp.GetInteger('error.code', 0), 'Single overflow -> -32602');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'sng'), 'Single overflow names parameter');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'out of range'), 'Single overflow says out of range');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'echo_curr_arr', '{"vals":[1.5,922337203685477.5807]}', 'full-token');
      try
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LResp.GetInteger('error.code', 0), 'Currency array overflow -> -32602');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'vals'), 'Currency array overflow names parameter');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'out of range'), 'Currency array overflow says out of range');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'ret_double_sum', '{}', 'full-token');
      try AssertTrue((GetToolText(LResp) <> '0.3') and ParsesBackTo(GetToolText(LResp), 0.30000000000000004), '0.1 + 0.2 Double round-trip'); finally LResp.Free; end;

      LResp := CallTool(LServer, 'ret_one_third', '{}', 'full-token');
      try AssertEquals('0.3333333333333333', GetToolText(LResp), '1/3 Double round-trip'); finally LResp.Free; end;

      LResp := CallTool(LServer, 'ret_single_01', '{}', 'full-token');
      try AssertEquals('0.1', GetToolText(LResp), 'Single 0.1 shortest text'); finally LResp.Free; end;

      LResp := CallTool(LServer, 'ret_curr_01234', '{}', 'full-token');
      try AssertEquals('0.1234', GetToolText(LResp), 'Currency 0.1234'); finally LResp.Free; end;

      LResp := CallTool(LServer, 'ret_curr_max', '{}', 'full-token');
      try AssertEquals('922337203685477.5807', GetToolText(LResp), 'Currency max value'); finally LResp.Free; end;

      LResp := CallTool(LServer, 'ret_nan_record', '{}', 'full-token');
      try
        AssertTrue(LResp.GetNode('result.structuredContent.val') is TJSONNull, 'NaN inside record is null');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'ret_nan_scalar', '{}', 'full-token');
      try
        AssertTrue(ContainsTextCI(LResp.ToJSON, 'non-finite'), 'Scalar NaN raises error');
      finally
        LResp.Free;
      end;

      // 5. Scalars + exact-case enum (lower-case refused)
      LResp := CallTool(LServer, 'echo_scalars',
        '{"str":"hello","bool":true,"date":"2026-12-19","date_time":"2026-12-19T10:20:30","status":"osApproved"}',
        'full-token');
      try
        AssertEquals('hello|True|2026-12-19|2026-12-19T10:20:30|1', GetToolText(LResp), 'Scalars + enum');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'echo_scalars',
        '{"str":"hello","bool":true,"date":"2026-12-19T10:20:30","date_time":"2026-12-19T10:20:30","status":"osApproved"}',
        'full-token');
      try
        AssertEquals('hello|True|2026-12-19|2026-12-19T10:20:30|1', GetToolText(LResp), 'TDate drops the time part');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'echo_scalars',
        '{"str":"hello","bool":true,"date":"2026-12-19","date_time":"2026-12-19T10:20:30","status":"osapproved"}',
        'full-token');
      try
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LResp.GetInteger('error.code', 0), 'Lower-case enum refused -> -32602');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'status'), 'Lower-case enum error names parameter');
      finally
        LResp.Free;
      end;

      // 6. Dynamic arrays + JSON object/array + stdcall with array params
      LResp := CallTool(LServer, 'echo_arrays_json',
        '{"nums":[10,20,30],"strs":["a","b"],"obj":{"k":"v"},"arr":[1,2,3,4]}',
        'full-token');
      try
        AssertEquals('60|2|v|4', GetToolText(LResp), 'DynArrays + JSON params');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'stdcall_arr',
        '{"nums":[1,2,3],"strs":["x","y"]}', 'full-token');
      try
        AssertEquals('6|2', GetToolText(LResp), 'stdcall with array parameters');
      finally
        LResp.Free;
      end;

      // 7. Optional: absent (case-insensitive default), explicit null refused, present
      LResp := CallTool(LServer, 'opt_params', '{}', 'full-token');
      try
        AssertEquals('42|0||True|0|1', GetToolText(LResp), 'Optional absent uses defaults/zeros (incl. case-insensitive enum default)');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'opt_params',
        '{"with_def":null}',
        'full-token');
      try
        AssertEqualsInt(AEFOS_MCP_ERR_INVALID_PARAMS, LResp.GetInteger('error.code', 0), 'Explicit null for optional refused -> -32602');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'with_def'), 'Explicit null error names parameter');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'opt_params',
        '{"with_def":7,"no_def_int":9,"no_def_str":"x","no_def_obj":{"a":1},"no_def_arr":[1,2],"def_enum":"osCancelled"}',
        'full-token');
      try
        AssertEquals('7|9|x|False|2|2', GetToolText(LResp), 'Optional present overrides');
      finally
        LResp.Free;
      end;

      // 8. Context injection positions
      LResp := CallTool(LServer, 'ctx_first', '{"val":5}', 'full-token');
      try
        AssertEquals('writer:5', GetToolText(LResp), 'Context first');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'ctx_middle', '{"first":"hi","last":8}', 'full-token');
      try
        AssertEquals('hi|127.0.0.1|8', GetToolText(LResp), 'Context middle');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'ctx_last', '{"val":3}', 'full-token');
      try
        AssertEquals('3:AttrTestServer', GetToolText(LResp), 'Context last');
      finally
        LResp.Free;
      end;

      // 9. All result types
      LResp := CallTool(LServer, 'proc_ok', '{}', 'full-token');
      try AssertEquals('OK', GetToolText(LResp), 'Procedure -> OK'); finally LResp.Free; end;

      LResp := CallTool(LServer, 'ret_int', '{"x":21}', 'full-token');
      try AssertEquals('42', GetToolText(LResp), 'Integer result'); finally LResp.Free; end;

      LResp := CallTool(LServer, 'ret_uint64', '{}', 'full-token');
      try AssertEquals('18446744073709551615', GetToolText(LResp), 'UInt64 result'); finally LResp.Free; end;

      LResp := CallTool(LServer, 'ret_bool', '{"v":false}', 'full-token');
      try AssertEquals('true', GetToolText(LResp), 'Boolean result'); finally LResp.Free; end;

      LResp := CallTool(LServer, 'ret_date', '{}', 'full-token');
      try AssertEquals('2026-12-19', GetToolText(LResp), 'Date result'); finally LResp.Free; end;

      LResp := CallTool(LServer, 'ret_datetime', '{}', 'full-token');
      try AssertEquals('2026-12-19T14:30:00', GetToolText(LResp), 'DateTime result'); finally LResp.Free; end;

      LResp := CallTool(LServer, 'ret_enum', '{}', 'full-token');
      try AssertEquals('osCancelled', GetToolText(LResp), 'Enum result'); finally LResp.Free; end;

      LResp := CallTool(LServer, 'ret_tool_result', '{}', 'full-token');
      try AssertEquals('custom-result', GetToolText(LResp), 'TAefosMCPToolResult result'); finally LResp.Free; end;

      LResp := CallTool(LServer, 'ret_json_obj', '{"return_nil":false}', 'full-token');
      try
        AssertTrue(LResp.GetBoolean('result.structuredContent.ok', False), 'TJSONObject -> structuredContent');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'ret_json_obj', '{"return_nil":true}', 'full-token');
      try
        AssertTrue(LResp.GetBoolean('result.isError', False), 'TJSONObject nil -> isError');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'ret_json_arr', '{"return_nil":false}', 'full-token');
      try
        AssertEquals('["a","b"]', GetToolText(LResp), 'TJSONArray -> JSON text');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'ret_json_arr', '{"return_nil":true}', 'full-token');
      try
        AssertTrue(LResp.GetBoolean('result.isError', False), 'TJSONArray nil -> isError');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'ret_record', '{}', 'full-token');
      try
        AssertEqualsInt(9001, LResp.GetInteger('result.structuredContent.order_id', 0), 'Record field order_id');
        AssertEquals('osApproved', LResp.GetString('result.structuredContent.status', ''), 'Record enum field');
        AssertEquals('SKU-1', LResp.GetString('result.structuredContent.lines[0].sku', ''), 'Record nested dyn array');
        AssertTrue(LResp.GetBoolean('result.structuredContent.lines[0].flag', False), 'Record Flag -> flag');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'ret_dyn_scalars', '{}', 'full-token');
      try
        AssertEquals('[10,20,30]', GetToolText(LResp), 'DynArray of scalars result');
      finally
        LResp.Free;
      end;

      LResp := CallTool(LServer, 'ret_dyn_records', '{}', 'full-token');
      try
        AssertTrue(ContainsTextCI(GetToolText(LResp), '"sku":"A"') and
                   ContainsTextCI(GetToolText(LResp), '"qty":2'), 'DynArray of records result');
      finally
        LResp.Free;
      end;

      // 10. Exception propagation
      LResp := CallTool(LServer, 'raise_err', '{}', 'full-token');
      try
        AssertTrue((LResp.GetInteger('error.code', 0) <> 0) or
                   LResp.GetBoolean('result.isError', False), 'Method exception reaches caller');
        AssertTrue(ContainsTextCI(LResp.ToJSON, 'boom from method'), 'Exception message preserved');
      finally
        LResp.Free;
      end;

      // 11. Permission policy mppReadOnlyOnly blocks mrlWrite
      LServer.PermissionPolicy := mppReadOnlyOnly;
      LResp := CallTool(LServer, 'meta_tool', '{"custom_x":1}', 'full-token');
      try
        AssertTrue(LResp.GetInteger('error.code', 0) <> 0, 'mppReadOnlyOnly blocks mrlWrite tool');
      finally
        LResp.Free;
      end;
      LServer.PermissionPolicy := mppAllowAll;

      // 12. 8 threads x 50 calls with MarshalToMainThread := False
      LServer.MarshalToMainThread := False;
      for LIdx := 0 to 7 do
        LWorkers[LIdx] := TWorkerThread.Create(LServer, LIdx + 1);
      for LIdx := 0 to 7 do
        LWorkers[LIdx].Start;
      LAllThreadsOk := True;
      for LIdx := 0 to 7 do
      begin
        LWorkers[LIdx].WaitFor;
        if not LWorkers[LIdx].AllOk then
          LAllThreadsOk := False;
        LWorkers[LIdx].Free;
      end;
      AssertTrue(LAllThreadsOk, '8 threads x 50 calls succeeded');
    finally
      LServer.Stop;
    end;
  finally
    LToolSet.Free;
    LServer.Free;
    LTools.Free;
  end;
end;

procedure RunRegistrationErrorsAndAllOrNothingTests;
var
  LToolSet: TAefosMCPToolSet;
  LValidObj: TAllTypesTool;
  LErrNoTools: TErrNoTools;
  LErrPriv: TErrPrivateOnly;
  LErrPrivRtti: TErrPrivateWithRtti;
  LErrCtor: TErrCtor;
  LErrDtor: TErrDtor;
  LErrCls: TErrClassMethod;
  LErrStatic: TErrStaticMethod;
  LErrMulti: TErrMultiAttr;
  LErrOrpTitle: TErrOrphanTitle;
  LErrOrpParam: TErrOrphanParam;
  LErrEmptyDesc: TErrEmptyDesc;
  LErrInvName: TErrInvalidName;
  LErrDupCls: TErrDupInClass;
  LErrVar: TErrVarParam;
  LErrOut: TErrOutParam;
  LErrUntyped: TErrUntypedParam;
  LErrOpenArr: TErrOpenArrayParam;
  LErrUnsup: TErrUnsupportedParam;
  LErrSet: TErrUnsupportedSetParam;
  LErrDupParam: TErrDupExposedParam;
  LErrBadDef: TErrBadDefault;
  LErrDefJson: TErrDefaultOnJson;
  LErrDefArr: TErrDefaultOnArray;
  LErrCtxDec: TErrContextDecorated;
  LErrTwoCtx: TErrTwoContexts;
  LErrBadRet: TErrUnsupportedReturn;
  LErrBadRec: TErrBadRecordField;
  LErrDeepRec: TErrDeepRecord;
  LErrAon: TErrAllOrNothing;
  LErrLongBool: TErrLongBool;
  LErrEmptyRec: TErrEmptyRecord;
  LErrU64Def: TErrUInt64Default;
  LErrDupMCPParam: TErrDupMCPParam;
  LErrDupMCPOpt: TErrDupMCPOptional;
  LErrEmptyPDesc: TErrEmptyParamDesc;
  LErrEmptyPName: TErrEmptyParamName;
  LErrCurrDefOvf: TErrCurrDefaultOverflow;
  LBeforeCount: Integer;
begin
  WriteLn('--- Registration Errors & All-or-Nothing ---');
  LToolSet := TAefosMCPToolSet.Create(nil);
  LValidObj := TAllTypesTool.Create;
  LErrNoTools := TErrNoTools.Create;
  LErrPriv := TErrPrivateOnly.Create;
  LErrPrivRtti := TErrPrivateWithRtti.Create;
  LErrCtor := TErrCtor.Create;
  LErrDtor := TErrDtor.Create;
  LErrCls := TErrClassMethod.Create;
  LErrStatic := TErrStaticMethod.Create;
  LErrMulti := TErrMultiAttr.Create;
  LErrOrpTitle := TErrOrphanTitle.Create;
  LErrOrpParam := TErrOrphanParam.Create;
  LErrEmptyDesc := TErrEmptyDesc.Create;
  LErrInvName := TErrInvalidName.Create;
  LErrDupCls := TErrDupInClass.Create;
  LErrVar := TErrVarParam.Create;
  LErrOut := TErrOutParam.Create;
  LErrUntyped := TErrUntypedParam.Create;
  LErrOpenArr := TErrOpenArrayParam.Create;
  LErrUnsup := TErrUnsupportedParam.Create;
  LErrSet := TErrUnsupportedSetParam.Create;
  LErrDupParam := TErrDupExposedParam.Create;
  LErrBadDef := TErrBadDefault.Create;
  LErrDefJson := TErrDefaultOnJson.Create;
  LErrDefArr := TErrDefaultOnArray.Create;
  LErrCtxDec := TErrContextDecorated.Create;
  LErrTwoCtx := TErrTwoContexts.Create;
  LErrBadRet := TErrUnsupportedReturn.Create;
  LErrBadRec := TErrBadRecordField.Create;
  LErrDeepRec := TErrDeepRecord.Create;
  LErrAon := TErrAllOrNothing.Create;
  LErrLongBool := TErrLongBool.Create;
  LErrEmptyRec := TErrEmptyRecord.Create;
  LErrU64Def := TErrUInt64Default.Create;
  LErrDupMCPParam := TErrDupMCPParam.Create;
  LErrDupMCPOpt := TErrDupMCPOptional.Create;
  LErrEmptyPDesc := TErrEmptyParamDesc.Create;
  LErrEmptyPName := TErrEmptyParamName.Create;
  LErrCurrDefOvf := TErrCurrDefaultOverflow.Create;
  try
    ExpectRegError(nil, LValidObj, 'AToolSet', '', 'nil ToolSet');
    ExpectRegError(LToolSet, nil, 'AInstance', '', 'nil Instance');
    ExpectRegError(LToolSet, LErrNoTools, 'public visibility', 'Aefos.Comp.MCP.Attributes', 'no decorated methods');
    ExpectRegError(LToolSet, LErrPriv, 'public visibility', 'Aefos.Comp.MCP.Attributes', 'private only');
    ExpectRegError(LToolSet, LErrPrivRtti, 'TErrPrivateWithRtti.PrivTool', 'public', 'private with RTTI');
    ExpectRegError(LToolSet, LErrCtor, 'TErrCtor.Create', 'constructor', 'MCPTool on constructor');
    ExpectRegError(LToolSet, LErrDtor, 'TErrDtor.Destroy', 'destructor', 'MCPTool on destructor');
    ExpectRegError(LToolSet, LErrCls, 'TErrClassMethod.ClsFunc', 'class method', 'MCPTool on class method');
    ExpectRegError(LToolSet, LErrStatic, 'TErrStaticMethod.StaticFunc', 'static', 'MCPTool on static method');
    ExpectRegError(LToolSet, LErrMulti, 'TErrMultiAttr.Multi', 'multiple MCPTool', 'multiple MCPTool');
    ExpectRegError(LToolSet, LErrOrpTitle, 'TErrOrphanTitle.Foo', 'MCPTitleAttribute', 'orphan MCPTitle');
    ExpectRegError(LToolSet, LErrOrpParam, 'TErrOrphanParam.Foo', 'AX', 'orphan MCPParam');
    ExpectRegError(LToolSet, LErrEmptyDesc, 'TErrEmptyDesc.Foo', 'description', 'empty description');
    ExpectRegError(LToolSet, LErrInvName, 'TErrInvalidName.Foo', 'invalid tool name', 'invalid tool name');
    ExpectRegError(LToolSet, LErrDupCls, 'TErrDupInClass.Foo2', 'duplicate tool name', 'duplicate in class');

    ExpectRegError(LToolSet, LErrVar, 'TErrVarParam.Foo', 'AX', 'var param');
    ExpectRegError(LToolSet, LErrOut, 'TErrOutParam.Foo', 'AX', 'out param');
    ExpectRegError(LToolSet, LErrUntyped, 'TErrUntypedParam.Foo', 'AX', 'untyped param');
    ExpectRegError(LToolSet, LErrOpenArr, 'TErrOpenArrayParam.Foo', 'AX', 'open array param');
    ExpectRegError(LToolSet, LErrUnsup, 'TErrUnsupportedParam.Foo', 'ATime', 'TTime param');
    ExpectRegError(LToolSet, LErrSet, 'TErrUnsupportedSetParam.Foo', 'ASet', 'set param');
    ExpectRegError(LToolSet, LErrDupParam, 'TErrDupExposedParam.Foo', 'same', 'duplicate exposed param');
    ExpectRegError(LToolSet, LErrBadDef, 'TErrBadDefault.Foo', 'not_an_int', 'bad default');
    ExpectRegError(LToolSet, LErrDefJson, 'TErrDefaultOnJson.Foo', 'AObj', 'default on JSON');
    ExpectRegError(LToolSet, LErrDefArr, 'TErrDefaultOnArray.Foo', 'AArr', 'default on array');
    ExpectRegError(LToolSet, LErrCtxDec, 'TErrContextDecorated.Foo', 'ACtx', 'decorated context');
    ExpectRegError(LToolSet, LErrTwoCtx, 'TErrTwoContexts.Foo', 'ACtx2', 'two contexts');
    ExpectRegError(LToolSet, LErrBadRet, 'TErrUnsupportedReturn.Foo', 'TTime', 'unsupported return');
    ExpectRegError(LToolSet, LErrBadRec, 'TErrBadRecordField.Foo', 'FBadTime', 'bad record field');
    ExpectRegError(LToolSet, LErrDeepRec, 'TErrDeepRecord.Foo', 'depth', 'record depth > 8');
    ExpectRegError(LToolSet, LErrLongBool, 'TErrLongBool.Foo', 'Boolean', 'LongBool param');
    ExpectRegError(LToolSet, LErrEmptyRec, 'TErrEmptyRecord.Foo', 'no fields', 'empty record return');
    ExpectRegError(LToolSet, LErrU64Def, 'TErrUInt64Default.Foo', '', 'UInt64 default > High(Int64)');
    ExpectRegError(LToolSet, LErrDupMCPParam, 'TErrDupMCPParam.Foo', 'multiple MCPParam', 'duplicate MCPParam');
    ExpectRegError(LToolSet, LErrDupMCPOpt, 'TErrDupMCPOptional.Foo', 'multiple MCPOptional', 'duplicate MCPOptional');
    ExpectRegError(LToolSet, LErrEmptyPDesc, 'TErrEmptyParamDesc.Foo', 'description', 'empty MCPParam description');
    ExpectRegError(LToolSet, LErrEmptyPName, 'TErrEmptyParamName.Foo', 'name', 'empty MCPParam name');
    ExpectRegError(LToolSet, LErrCurrDefOvf, 'TErrCurrDefaultOverflow.Foo', 'ACurr', 'Currency default overflow');

    // Duplicate against existing tool set
    TAefosMCPAttributeTools.Register(LToolSet, LValidObj);
    ExpectRegError(LToolSet, LValidObj, 'duplicate tool name', '', 'duplicate in tool set');

    // All-or-nothing and AOwnsInstance=True does NOT free on error
    LBeforeCount := LToolSet.Tools.Count;
    ExpectRegError(LToolSet, LErrAon, 'TErrAllOrNothing.SecondInvalid', 'AX', 'all-or-nothing', True);
    AssertEqualsInt(LBeforeCount, LToolSet.Tools.Count, 'All-or-nothing keeps Tools.Count unchanged');
    AssertEqualsInt(1, LErrAon.FirstValid, 'AOwnsInstance=True did not free instance on Register failure');
  finally
    LErrCurrDefOvf.Free;
    LErrEmptyPName.Free;
    LErrEmptyPDesc.Free;
    LErrDupMCPOpt.Free;
    LErrDupMCPParam.Free;
    LErrU64Def.Free;
    LErrEmptyRec.Free;
    LErrLongBool.Free;
    LErrAon.Free;
    LErrDeepRec.Free;
    LErrBadRec.Free;
    LErrBadRet.Free;
    LErrTwoCtx.Free;
    LErrCtxDec.Free;
    LErrDefArr.Free;
    LErrDefJson.Free;
    LErrBadDef.Free;
    LErrDupParam.Free;
    LErrSet.Free;
    LErrUnsup.Free;
    LErrOpenArr.Free;
    LErrUntyped.Free;
    LErrOut.Free;
    LErrVar.Free;
    LErrDupCls.Free;
    LErrInvName.Free;
    LErrEmptyDesc.Free;
    LErrOrpParam.Free;
    LErrOrpTitle.Free;
    LErrMulti.Free;
    LErrStatic.Free;
    LErrCls.Free;
    LErrDtor.Free;
    LErrCtor.Free;
    LErrPrivRtti.Free;
    LErrPriv.Free;
    LErrNoTools.Free;
    LValidObj.Free;
    LToolSet.Free;
  end;
end;

procedure RunInheritanceAndLifetimeTests;
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LDerived: TDerivedTool;
  LDynDerived: TDynamicDerivedTool;
  LDm: TOwnerDataModule;
  LReg: TAefosMCPAttributeTools;
  LResp: TJSONObject;
  LComp: TTestComponentTool;
  LOwned: TPlainOwnedTool;
  LFreed: Boolean;
begin
  WriteLn('--- Inheritance & Lifetime Orders ---');

  // 1. Inheritance & Override (virtual + dynamic)
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LDerived := TDerivedTool.Create;
  try
    LServer.TransportKind := mtkHosted;
    LServer.AllowUnauthenticatedNetwork := True;
    LToolSet.Server := LServer;
    LReg := TAefosMCPAttributeTools.Register(LToolSet, LDerived);
    AssertEqualsInt(3, LReg.ToolCount, 'Derived class has 3 tools (not 4)');
    LServer.Start;
    try
      LResp := CallTool(LServer, 'base_only', '{}');
      try AssertEquals('base', GetToolText(LResp), 'Inherited base_only'); finally LResp.Free; end;

      LResp := CallTool(LServer, 'virt_overridden_with_attr', '{}');
      try AssertEquals('derived_virt', GetToolText(LResp), 'Override with attr reaches derived'); finally LResp.Free; end;

      LResp := CallTool(LServer, 'virt_overridden_no_attr', '{}');
      try AssertEquals('derived_virt_no_attr', GetToolText(LResp), 'Override without attr reaches derived'); finally LResp.Free; end;
    finally
      LServer.Stop;
    end;
  finally
    LToolSet.Free;
    LServer.Free;
    LDerived.Free;
  end;

  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LDynDerived := TDynamicDerivedTool.Create;
  try
    LServer.TransportKind := mtkHosted;
    LServer.AllowUnauthenticatedNetwork := True;
    LToolSet.Server := LServer;
    LReg := TAefosMCPAttributeTools.Register(LToolSet, LDynDerived);
    AssertEqualsInt(1, LReg.ToolCount, 'Dynamic override has 1 tool');
    LServer.Start;
    try
      LResp := CallTool(LServer, 'dyn_tool', '{}');
      try AssertEquals('derived_dyn', GetToolText(LResp), 'Dynamic override reaches derived'); finally LResp.Free; end;
    finally
      LServer.Stop;
    end;
  finally
    LToolSet.Free;
    LServer.Free;
    LDynDerived.Free;
  end;

  // 2. Free order: TComponent instance freed first -> tools removed & tools/call returns unknown tool
  LServer := TAefosMCPServer.Create(nil);
  LToolSet := TAefosMCPToolSet.Create(nil);
  LComp := TTestComponentTool.Create(nil);
  try
    LServer.TransportKind := mtkHosted;
    LServer.AllowUnauthenticatedNetwork := True;
    LToolSet.Server := LServer;
    TAefosMCPAttributeTools.Register(LToolSet, LComp);
    AssertEqualsInt(1, LToolSet.Tools.Count, 'Component tool registered');
    LServer.Start;
    try
      FreeAndNil(LComp);
      AssertEqualsInt(0, LToolSet.Tools.Count, 'Component freed first -> tool removed');
      LResp := CallTool(LServer, 'comp_ping', '{}');
      try
        AssertTrue(LResp.GetInteger('error.code', 0) <> 0, 'tools/call after component free fails');
        AssertTrue(ContainsTextCI(LResp.GetString('error.message', ''), 'unknown tool'),
          'tools/call after component free returns unknown tool');
      finally
        LResp.Free;
      end;
    finally
      LServer.Stop;
    end;
  finally
    LComp.Free;
    LToolSet.Free;
    LServer.Free;
  end;

  // 3. Free order: Registration freed first -> removes only its tools (even if renamed), leaves fluent tool
  LToolSet := TAefosMCPToolSet.Create(nil);
  LComp := TTestComponentTool.Create(nil);
  try
    LToolSet.Fluent.Add('fluent_keep', 'Kept').Risk(mrlReadOnly);
    LReg := TAefosMCPAttributeTools.Register(LToolSet, LComp);
    AssertEqualsInt(2, LToolSet.Tools.Count, 'Fluent + attribute tool');
    LToolSet.Tools.FindByName('comp_ping').Name := 'renamed_ping';
    LReg.Free;
    AssertEqualsInt(1, LToolSet.Tools.Count, 'Registration freed -> renamed attribute tool still removed');
    AssertTrue(LToolSet.Tools.FindByName('fluent_keep') <> nil, 'Fluent tool still present');
  finally
    LComp.Free;
    LToolSet.Free;
  end;

  // 4. Free order: AOwnsInstance=True -> freeing registration frees plain TObject
  LFreed := False;
  LToolSet := TAefosMCPToolSet.Create(nil);
  LOwned := TPlainOwnedTool.Create;
  LOwned.FFreedFlag := @LFreed;
  try
    LReg := TAefosMCPAttributeTools.Register(LToolSet, LOwned, True);
    LReg.Free;
    AssertTrue(LFreed, 'AOwnsInstance=True freed instance on registration destroy');
  finally
    LToolSet.Free;
  end;

  // 5. Free order: ToolSet freed first (with owned registration) -> no AV
  LToolSet := TAefosMCPToolSet.Create(nil);
  LComp := TTestComponentTool.Create(nil);
  try
    TAefosMCPAttributeTools.Register(LToolSet, LComp);
    FreeAndNil(LToolSet);
  finally
    LComp.Free;
    LToolSet.Free;
  end;

  // 6. DataModule-like TComponent owner of ToolSet and registered instance itself
  LDm := TOwnerDataModule.Create(nil);
  try
    LReg := TAefosMCPAttributeTools.Register(LDm.FToolSet, LDm);
    AssertEqualsInt(1, LReg.ToolCount, 'DataModule owner registered 1 tool');
    FreeAndNil(LDm);
  finally
    LDm.Free;
  end;
end;

type
  TUiValidTools = class
  public
    [MCPTool('ui_default', 'UI tool with default visibility', mrlReadOnly)]
    [MCPUi('ui://demo/default')]
    function DefaultVis: string;

    [MCPTool('ui_app_only', 'UI tool with app visibility', mrlReadOnly)]
    [MCPUi('ui://demo/app-only', 'app')]
    function AppOnly: string;

    [MCPTool('ui_model_only', 'UI tool with model visibility', mrlReadOnly)]
    [MCPUi('ui://demo/model-only', 'model')]
    function ModelOnly: string;

    [MCPTool('ui_both', 'UI tool with explicit model,app visibility', mrlReadOnly)]
    [MCPUi('ui://demo/both', 'model,app')]
    function BothVis: string;
  end;

  TUiBadUriTool = class
  public
    [MCPTool('ui_bad_uri', 'Bad URI', mrlReadOnly)]
    [MCPUi('http://not-ui')]
    function BadUri: string;
  end;

  TUiBadVisTool = class
  public
    [MCPTool('ui_bad_vis', 'Bad visibility', mrlReadOnly)]
    [MCPUi('ui://demo/bad', 'model,unknown')]
    function BadVis: string;
  end;

  TUiEmptyVisTool = class
  public
    [MCPTool('ui_empty_vis', 'Empty visibility', mrlReadOnly)]
    [MCPUi('ui://demo/empty', '')]
    function EmptyVis: string;
  end;

function TUiValidTools.DefaultVis: string; begin Result := 'ok'; end;
function TUiValidTools.AppOnly: string; begin Result := 'ok'; end;
function TUiValidTools.ModelOnly: string; begin Result := 'ok'; end;
function TUiValidTools.BothVis: string; begin Result := 'ok'; end;
function TUiBadUriTool.BadUri: string; begin Result := 'ok'; end;
function TUiBadVisTool.BadVis: string; begin Result := 'ok'; end;
function TUiEmptyVisTool.EmptyVis: string; begin Result := 'ok'; end;

procedure RunUiAttributeTests;
var
  LToolSet: TAefosMCPToolSet;
  LValid: TUiValidTools;
  LBadUri: TUiBadUriTool;
  LBadVis: TUiBadVisTool;
  LEmptyVis: TUiEmptyVisTool;
  LItem: TAefosMCPToolItem;
begin
  WriteLn('--- MCPUiAttribute ---');
  LToolSet := TAefosMCPToolSet.Create(nil);
  LValid := TUiValidTools.Create;
  LBadUri := TUiBadUriTool.Create;
  LBadVis := TUiBadVisTool.Create;
  LEmptyVis := TUiEmptyVisTool.Create;
  try
    TAefosMCPAttributeTools.Register(LToolSet, LValid);

    LItem := LToolSet.Tools.FindByName('ui_default');
    AssertTrue(LItem <> nil, 'ui_default registered');
    AssertEquals('ui://demo/default', LItem.UiResourceUri, 'ui_default URI');
    AssertTrue(LItem.UiVisibility = [muvModel, muvApp], 'ui_default visibility');

    LItem := LToolSet.Tools.FindByName('ui_app_only');
    AssertTrue(LItem <> nil, 'ui_app_only registered');
    AssertEquals('ui://demo/app-only', LItem.UiResourceUri, 'ui_app_only URI');
    AssertTrue(LItem.UiVisibility = [muvApp], 'ui_app_only visibility');

    LItem := LToolSet.Tools.FindByName('ui_model_only');
    AssertTrue(LItem <> nil, 'ui_model_only registered');
    AssertTrue(LItem.UiVisibility = [muvModel], 'ui_model_only visibility');

    LItem := LToolSet.Tools.FindByName('ui_both');
    AssertTrue(LItem <> nil, 'ui_both registered');
    AssertTrue(LItem.UiVisibility = [muvModel, muvApp], 'ui_both visibility');

    ExpectRegError(LToolSet, LBadUri, 'TUiBadUriTool.BadUri', 'ui://', 'MCPUi bad URI');
    ExpectRegError(LToolSet, LBadVis, 'TUiBadVisTool.BadVis', 'visibility', 'MCPUi bad visibility');
    ExpectRegError(LToolSet, LEmptyVis, 'TUiEmptyVisTool.EmptyVis', 'visibility', 'MCPUi empty visibility');
  finally
    LEmptyVis.Free;
    LBadVis.Free;
    LBadUri.Free;
    LValid.Free;
    LToolSet.Free;
  end;
end;

type
  TCacheValidTools = class
  public
    [MCPTool('cached_op', 'Cached operation', mrlReadOnly)]
    [MCPCache(30)]
    function CachedOp: string;
  end;

  TCacheZeroTool = class
  public
    [MCPTool('cache_zero', 'Zero TTL', mrlReadOnly)]
    [MCPCache(0)]
    function ZeroCache: string;
  end;

  TCacheNegTool = class
  public
    [MCPTool('cache_neg', 'Negative TTL', mrlReadOnly)]
    [MCPCache(-5)]
    function NegCache: string;
  end;

function TCacheValidTools.CachedOp: string; begin Result := 'ok'; end;
function TCacheZeroTool.ZeroCache: string; begin Result := 'ok'; end;
function TCacheNegTool.NegCache: string; begin Result := 'ok'; end;

procedure RunCacheAttributeTests;
var
  LToolSet: TAefosMCPToolSet;
  LValid: TCacheValidTools;
  LZero: TCacheZeroTool;
  LNeg: TCacheNegTool;
  LItem: TAefosMCPToolItem;
begin
  WriteLn('--- MCPCacheAttribute ---');
  LToolSet := TAefosMCPToolSet.Create(nil);
  LValid := TCacheValidTools.Create;
  LZero := TCacheZeroTool.Create;
  LNeg := TCacheNegTool.Create;
  try
    TAefosMCPAttributeTools.Register(LToolSet, LValid);
    LItem := LToolSet.Tools.FindByName('cached_op');
    AssertTrue(LItem <> nil, 'cached_op registered');
    AssertEqualsInt(30, LItem.CacheTtlSeconds, 'cached_op CacheTtlSeconds = 30');

    ExpectRegError(LToolSet, LZero, 'TCacheZeroTool.ZeroCache', 'MCPCache', 'MCPCache(0) rejected');
    ExpectRegError(LToolSet, LNeg, 'TCacheNegTool.NegCache', 'MCPCache', 'MCPCache(-5) rejected');
  finally
    LNeg.Free;
    LZero.Free;
    LValid.Free;
    LToolSet.Free;
  end;
end;

begin
  ReportMemoryLeaksOnShutdown := True;
  try
    RunParamNameTests;
    RunAllTypesAndServerTests;
    RunRegistrationErrorsAndAllOrNothingTests;
    RunInheritanceAndLifetimeTests;
    RunUiAttributeTests;
    RunCacheAttributeTests;
    WriteLn('');
    WriteLn(Format('Summary: %d/%d assertions passed, %d failed.',
      [GPassedTests, GTotalTests, GFailedTests]));
    if GFailedTests > 0 then
      ExitCode := 1
    else
      ExitCode := 0;
  except
    on E: Exception do
    begin
      WriteLn('UNHANDLED EXCEPTION: ', E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
