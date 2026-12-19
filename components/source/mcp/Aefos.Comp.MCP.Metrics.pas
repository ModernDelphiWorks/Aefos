unit Aefos.Comp.MCP.Metrics;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  {$IFDEF FPC}
  Windows,
  {$ELSE}
  Winapi.Windows,
  {$ENDIF}
  SyncObjs,
  Generics.Collections,
  Aefos.Compat.Json;

const
  AEFOS_MCP_METRICS_BUCKET_COUNT = 11;
  AEFOS_MCP_METRICS_BUCKETS_MS: array[0..AEFOS_MCP_METRICS_BUCKET_COUNT - 1] of Int64 = (
    5, 10, 25, 50, 100, 250, 500, 1000, 2500, 5000, 10000
  );
  AEFOS_MCP_METRICS_BUCKET_LABELS: array[0..AEFOS_MCP_METRICS_BUCKET_COUNT - 1] of string = (
    '0.005', '0.01', '0.025', '0.05', '0.1', '0.25', '0.5', '1', '2.5', '5', '10'
  );

type
  TAefosMCPMethodMetricSnapshot = record
    Method: string;
    Count: Int64;
  end;

  TAefosMCPToolMetricSnapshot = record
    ToolName: string;
    Calls: Int64;
    Errors: Int64;
    Denied: Int64;
    CacheHits: Int64;
    TotalMs: Int64;
    MaxMs: Int64;
    DurationCount: Int64;
    Buckets: array[0..AEFOS_MCP_METRICS_BUCKET_COUNT] of Int64;
  end;

  TAefosMCPMetricsSnapshot = record
    StartTimeUtc: TDateTime;
    UptimeSeconds: Double;
    Methods: array of TAefosMCPMethodMetricSnapshot;
    Tools: array of TAefosMCPToolMetricSnapshot;
  end;

  TAefosMCPMetrics = class
  private
    FLock: SyncObjs.TCriticalSection;
    FStartTimeUtc: TDateTime;
    FStartTick: UInt64;
    FMethodCounts: TDictionary<string, Int64>;
    FToolMetrics: TDictionary<string, TAefosMCPToolMetricSnapshot>;
    function UtcNow: TDateTime;
    function NormalizeMethodName(const AMethod: string): string;
    procedure IncrementMethodLocked(const ANormalizedMethod: string);
    function GetOrCreateToolLocked(const AToolName: string): TAefosMCPToolMetricSnapshot;
    procedure RecordDurationLocked(var AEntry: TAefosMCPToolMetricSnapshot;
      ADurationMs: Int64);
    procedure SortMethods(var AMethods: array of TAefosMCPMethodMetricSnapshot);
    procedure SortTools(var ATools: array of TAefosMCPToolMetricSnapshot);
    function EscapePrometheusLabel(const AValue: string): string;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Reset;
    procedure RecordRequest(const AMethod: string);
    procedure RecordInvalidRequest;
    procedure RecordUnknownTool;
    procedure RecordToolSuccess(const AToolName: string; ADurationMs: Int64;
      ACacheHit: Boolean = False);
    procedure RecordToolError(const AToolName: string; ADurationMs: Int64;
      AExecuted: Boolean = True);
    procedure RecordToolDenied(const AToolName: string);
    function Snapshot: TAefosMCPMetricsSnapshot;
    function AsJson: string;
    function AsPrometheus: string;
  end;

implementation

{$IF not Declared(GetTickCount64)}
function GetTickCount64: UInt64; stdcall; external 'kernel32.dll' name 'GetTickCount64';
{$IFEND}

const
  CKnownMethods: array[0..10] of string = (
    'initialize',
    'notifications/initialized',
    'ping',
    'server/discover',
    'tools/list',
    'tools/call',
    'resources/list',
    'resources/templates/list',
    'resources/read',
    'prompts/list',
    'prompts/get'
  );

  CReservedOtherMethod = '_other';
  CReservedInvalidMethod = '_invalid';
  CReservedUnknownTool = '_unknown';

{ TAefosMCPMetrics }

constructor TAefosMCPMetrics.Create;
begin
  inherited Create;
  FLock := SyncObjs.TCriticalSection.Create;
  FMethodCounts := TDictionary<string, Int64>.Create;
  FToolMetrics := TDictionary<string, TAefosMCPToolMetricSnapshot>.Create;
  FStartTimeUtc := UtcNow;
  FStartTick := GetTickCount64;
end;

destructor TAefosMCPMetrics.Destroy;
begin
  FLock.Enter;
  try
    FToolMetrics.Clear;
    FMethodCounts.Clear;
  finally
    FLock.Leave;
  end;
  FreeAndNil(FToolMetrics);
  FreeAndNil(FMethodCounts);
  FreeAndNil(FLock);
  inherited Destroy;
end;

function TAefosMCPMetrics.UtcNow: TDateTime;
var
  LSysTime: TSystemTime;
begin
  GetSystemTime(LSysTime);
  Result := SystemTimeToDateTime(LSysTime);
end;

function TAefosMCPMetrics.NormalizeMethodName(const AMethod: string): string;
var
  LIdx: Integer;
begin
  for LIdx := Low(CKnownMethods) to High(CKnownMethods) do
  begin
    if AMethod = CKnownMethods[LIdx] then
      Exit(AMethod);
  end;
  Result := CReservedOtherMethod;
end;

procedure TAefosMCPMetrics.IncrementMethodLocked(const ANormalizedMethod: string);
var
  LCount: Int64;
begin
  if not FMethodCounts.TryGetValue(ANormalizedMethod, LCount) then
    LCount := 0;
  FMethodCounts.AddOrSetValue(ANormalizedMethod, LCount + 1);
end;

function TAefosMCPMetrics.GetOrCreateToolLocked(
  const AToolName: string): TAefosMCPToolMetricSnapshot;
var
  LIdx: Integer;
begin
  if not FToolMetrics.TryGetValue(AToolName, Result) then
  begin
    Result.ToolName := AToolName;
    Result.Calls := 0;
    Result.Errors := 0;
    Result.Denied := 0;
    Result.CacheHits := 0;
    Result.TotalMs := 0;
    Result.MaxMs := 0;
    Result.DurationCount := 0;
    for LIdx := 0 to AEFOS_MCP_METRICS_BUCKET_COUNT do
      Result.Buckets[LIdx] := 0;
  end;
end;

procedure TAefosMCPMetrics.RecordDurationLocked(
  var AEntry: TAefosMCPToolMetricSnapshot; ADurationMs: Int64);
var
  LMs: Int64;
  LIdx: Integer;
begin
  if ADurationMs < 0 then
    LMs := 0
  else
    LMs := ADurationMs;

  Inc(AEntry.DurationCount);
  Inc(AEntry.TotalMs, LMs);
  if (AEntry.DurationCount = 1) or (LMs > AEntry.MaxMs) then
    AEntry.MaxMs := LMs;

  for LIdx := 0 to AEFOS_MCP_METRICS_BUCKET_COUNT - 1 do
  begin
    if LMs <= AEFOS_MCP_METRICS_BUCKETS_MS[LIdx] then
      Inc(AEntry.Buckets[LIdx]);
  end;
  Inc(AEntry.Buckets[AEFOS_MCP_METRICS_BUCKET_COUNT]);
end;

procedure TAefosMCPMetrics.Reset;
begin
  FLock.Enter;
  try
    FMethodCounts.Clear;
    FToolMetrics.Clear;
    FStartTimeUtc := UtcNow;
    FStartTick := GetTickCount64;
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPMetrics.RecordRequest(const AMethod: string);
var
  LKey: string;
begin
  LKey := NormalizeMethodName(AMethod);
  FLock.Enter;
  try
    IncrementMethodLocked(LKey);
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPMetrics.RecordInvalidRequest;
begin
  FLock.Enter;
  try
    IncrementMethodLocked(CReservedInvalidMethod);
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPMetrics.RecordUnknownTool;
var
  LEntry: TAefosMCPToolMetricSnapshot;
begin
  FLock.Enter;
  try
    LEntry := GetOrCreateToolLocked(CReservedUnknownTool);
    Inc(LEntry.Calls);
    FToolMetrics.AddOrSetValue(CReservedUnknownTool, LEntry);
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPMetrics.RecordToolSuccess(const AToolName: string;
  ADurationMs: Int64; ACacheHit: Boolean);
var
  LEntry: TAefosMCPToolMetricSnapshot;
begin
  if AToolName = '' then
    Exit;
  FLock.Enter;
  try
    LEntry := GetOrCreateToolLocked(AToolName);
    Inc(LEntry.Calls);
    if ACacheHit then
      Inc(LEntry.CacheHits);
    RecordDurationLocked(LEntry, ADurationMs);
    FToolMetrics.AddOrSetValue(AToolName, LEntry);
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPMetrics.RecordToolError(const AToolName: string;
  ADurationMs: Int64; AExecuted: Boolean);
var
  LEntry: TAefosMCPToolMetricSnapshot;
begin
  if AToolName = '' then
    Exit;
  FLock.Enter;
  try
    LEntry := GetOrCreateToolLocked(AToolName);
    Inc(LEntry.Calls);
    Inc(LEntry.Errors);
    if AExecuted then
      RecordDurationLocked(LEntry, ADurationMs);
    FToolMetrics.AddOrSetValue(AToolName, LEntry);
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPMetrics.RecordToolDenied(const AToolName: string);
var
  LEntry: TAefosMCPToolMetricSnapshot;
begin
  if AToolName = '' then
    Exit;
  FLock.Enter;
  try
    LEntry := GetOrCreateToolLocked(AToolName);
    Inc(LEntry.Calls);
    Inc(LEntry.Denied);
    FToolMetrics.AddOrSetValue(AToolName, LEntry);
  finally
    FLock.Leave;
  end;
end;

procedure TAefosMCPMetrics.SortMethods(
  var AMethods: array of TAefosMCPMethodMetricSnapshot);
var
  LI: Integer;
  LJ: Integer;
  LKey: TAefosMCPMethodMetricSnapshot;
begin
  for LI := 1 to High(AMethods) do
  begin
    LKey := AMethods[LI];
    LJ := LI - 1;
    while (LJ >= 0) and (CompareStr(AMethods[LJ].Method, LKey.Method) > 0) do
    begin
      AMethods[LJ + 1] := AMethods[LJ];
      Dec(LJ);
    end;
    AMethods[LJ + 1] := LKey;
  end;
end;

procedure TAefosMCPMetrics.SortTools(
  var ATools: array of TAefosMCPToolMetricSnapshot);
var
  LI: Integer;
  LJ: Integer;
  LKey: TAefosMCPToolMetricSnapshot;
begin
  for LI := 1 to High(ATools) do
  begin
    LKey := ATools[LI];
    LJ := LI - 1;
    while (LJ >= 0) and (CompareStr(ATools[LJ].ToolName, LKey.ToolName) > 0) do
    begin
      ATools[LJ + 1] := ATools[LJ];
      Dec(LJ);
    end;
    ATools[LJ + 1] := LKey;
  end;
end;

function TAefosMCPMetrics.Snapshot: TAefosMCPMetricsSnapshot;
var
  LNowTick: UInt64;
  LPairM: TPair<string, Int64>;
  LPairT: TPair<string, TAefosMCPToolMetricSnapshot>;
  LIdx: Integer;
begin
  FLock.Enter;
  try
    Result.StartTimeUtc := FStartTimeUtc;
    LNowTick := GetTickCount64;
    if LNowTick >= FStartTick then
      Result.UptimeSeconds := (LNowTick - FStartTick) / 1000.0
    else
      Result.UptimeSeconds := 0.0;

    SetLength(Result.Methods, FMethodCounts.Count);
    LIdx := 0;
    for LPairM in FMethodCounts do
    begin
      Result.Methods[LIdx].Method := LPairM.Key;
      Result.Methods[LIdx].Count := LPairM.Value;
      Inc(LIdx);
    end;

    SetLength(Result.Tools, FToolMetrics.Count);
    LIdx := 0;
    for LPairT in FToolMetrics do
    begin
      Result.Tools[LIdx] := LPairT.Value;
      Inc(LIdx);
    end;
  finally
    FLock.Leave;
  end;

  if Length(Result.Methods) > 1 then
    SortMethods(Result.Methods);
  if Length(Result.Tools) > 1 then
    SortTools(Result.Tools);
end;

function TAefosMCPMetrics.AsJson: string;
var
  LSnap: TAefosMCPMetricsSnapshot;
  LRoot: TJSONObject;
  LReqObj: TJSONObject;
  LToolsObj: TJSONObject;
  LToolObj: TJSONObject;
  LBucketsObj: TJSONObject;
  LIdx: Integer;
  LBIdx: Integer;
begin
  LSnap := Snapshot;
  LRoot := TJSONObject.Create;
  try
    LRoot.AddPair('uptimeSeconds', TJSONNumber.Create(LSnap.UptimeSeconds));

    LReqObj := TJSONObject.Create;
    for LIdx := 0 to Length(LSnap.Methods) - 1 do
      LReqObj.AddPair(LSnap.Methods[LIdx].Method, TJSONNumber.Create(LSnap.Methods[LIdx].Count));
    LRoot.AddPair('requests', LReqObj);

    LToolsObj := TJSONObject.Create;
    for LIdx := 0 to Length(LSnap.Tools) - 1 do
    begin
      LToolObj := TJSONObject.Create;
      LToolObj.AddPair('calls', TJSONNumber.Create(LSnap.Tools[LIdx].Calls));
      LToolObj.AddPair('errors', TJSONNumber.Create(LSnap.Tools[LIdx].Errors));
      LToolObj.AddPair('denied', TJSONNumber.Create(LSnap.Tools[LIdx].Denied));
      LToolObj.AddPair('cacheHits', TJSONNumber.Create(LSnap.Tools[LIdx].CacheHits));
      LToolObj.AddPair('totalMs', TJSONNumber.Create(LSnap.Tools[LIdx].TotalMs));
      LToolObj.AddPair('maxMs', TJSONNumber.Create(LSnap.Tools[LIdx].MaxMs));
      LToolObj.AddPair('durationCount', TJSONNumber.Create(LSnap.Tools[LIdx].DurationCount));

      LBucketsObj := TJSONObject.Create;
      for LBIdx := 0 to AEFOS_MCP_METRICS_BUCKET_COUNT - 1 do
        LBucketsObj.AddPair(AEFOS_MCP_METRICS_BUCKET_LABELS[LBIdx],
          TJSONNumber.Create(LSnap.Tools[LIdx].Buckets[LBIdx]));
      LBucketsObj.AddPair('+Inf',
        TJSONNumber.Create(LSnap.Tools[LIdx].Buckets[AEFOS_MCP_METRICS_BUCKET_COUNT]));
      LToolObj.AddPair('buckets', LBucketsObj);

      LToolsObj.AddPair(LSnap.Tools[LIdx].ToolName, LToolObj);
    end;
    LRoot.AddPair('tools', LToolsObj);

    Result := LRoot.ToJSON;
  finally
    LRoot.Free;
  end;
end;

function TAefosMCPMetrics.EscapePrometheusLabel(const AValue: string): string;
var
  LIdx: Integer;
  LCh: Char;
begin
  Result := '';
  for LIdx := 1 to Length(AValue) do
  begin
    LCh := AValue[LIdx];
    if LCh = '\' then
      Result := Result + '\\'
    else if LCh = '"' then
      Result := Result + '\"'
    else if LCh = #10 then
      Result := Result + '\n'
    else
      Result := Result + LCh;
  end;
end;

function TAefosMCPMetrics.AsPrometheus: string;
var
  LSnap: TAefosMCPMetricsSnapshot;
  LBuilder: TStringBuilder;
  LFormat: TFormatSettings;
  LIdx: Integer;
  LBIdx: Integer;
  LEscTool: string;
begin
  LSnap := Snapshot;
  {$IFDEF FPC}
  LFormat := DefaultFormatSettings;
  {$ELSE}
  LFormat := TFormatSettings.Create;
  {$ENDIF}
  LFormat.DecimalSeparator := '.';
  LFormat.ThousandSeparator := ',';

  LBuilder := TStringBuilder.Create;
  try
    LBuilder.Append('# HELP aefos_mcp_requests_total Total JSON-RPC requests by method.').Append(#10);
    LBuilder.Append('# TYPE aefos_mcp_requests_total counter').Append(#10);
    for LIdx := 0 to Length(LSnap.Methods) - 1 do
    begin
      LBuilder.Append('aefos_mcp_requests_total{method="')
        .Append(EscapePrometheusLabel(LSnap.Methods[LIdx].Method))
        .Append('"} ')
        .Append(IntToStr(LSnap.Methods[LIdx].Count))
        .Append(#10);
    end;

    LBuilder.Append('# HELP aefos_mcp_tool_calls_total Total tool calls by tool name.').Append(#10);
    LBuilder.Append('# TYPE aefos_mcp_tool_calls_total counter').Append(#10);
    for LIdx := 0 to Length(LSnap.Tools) - 1 do
    begin
      LBuilder.Append('aefos_mcp_tool_calls_total{tool="')
        .Append(EscapePrometheusLabel(LSnap.Tools[LIdx].ToolName))
        .Append('"} ')
        .Append(IntToStr(LSnap.Tools[LIdx].Calls))
        .Append(#10);
    end;

    LBuilder.Append('# HELP aefos_mcp_tool_errors_total Total tool call errors by tool name.').Append(#10);
    LBuilder.Append('# TYPE aefos_mcp_tool_errors_total counter').Append(#10);
    for LIdx := 0 to Length(LSnap.Tools) - 1 do
    begin
      LBuilder.Append('aefos_mcp_tool_errors_total{tool="')
        .Append(EscapePrometheusLabel(LSnap.Tools[LIdx].ToolName))
        .Append('"} ')
        .Append(IntToStr(LSnap.Tools[LIdx].Errors))
        .Append(#10);
    end;

    LBuilder.Append('# HELP aefos_mcp_tool_denied_total Total denied tool calls by tool name.').Append(#10);
    LBuilder.Append('# TYPE aefos_mcp_tool_denied_total counter').Append(#10);
    for LIdx := 0 to Length(LSnap.Tools) - 1 do
    begin
      LBuilder.Append('aefos_mcp_tool_denied_total{tool="')
        .Append(EscapePrometheusLabel(LSnap.Tools[LIdx].ToolName))
        .Append('"} ')
        .Append(IntToStr(LSnap.Tools[LIdx].Denied))
        .Append(#10);
    end;

    LBuilder.Append('# HELP aefos_mcp_tool_cache_hits_total Total tool result cache hits by tool name.').Append(#10);
    LBuilder.Append('# TYPE aefos_mcp_tool_cache_hits_total counter').Append(#10);
    for LIdx := 0 to Length(LSnap.Tools) - 1 do
    begin
      LBuilder.Append('aefos_mcp_tool_cache_hits_total{tool="')
        .Append(EscapePrometheusLabel(LSnap.Tools[LIdx].ToolName))
        .Append('"} ')
        .Append(IntToStr(LSnap.Tools[LIdx].CacheHits))
        .Append(#10);
    end;

    LBuilder.Append('# HELP aefos_mcp_tool_duration_seconds Tool execution duration in seconds.').Append(#10);
    LBuilder.Append('# TYPE aefos_mcp_tool_duration_seconds histogram').Append(#10);
    for LIdx := 0 to Length(LSnap.Tools) - 1 do
    begin
      LEscTool := EscapePrometheusLabel(LSnap.Tools[LIdx].ToolName);
      for LBIdx := 0 to AEFOS_MCP_METRICS_BUCKET_COUNT - 1 do
      begin
        LBuilder.Append('aefos_mcp_tool_duration_seconds_bucket{tool="')
          .Append(LEscTool)
          .Append('",le="')
          .Append(AEFOS_MCP_METRICS_BUCKET_LABELS[LBIdx])
          .Append('"} ')
          .Append(IntToStr(LSnap.Tools[LIdx].Buckets[LBIdx]))
          .Append(#10);
      end;
      LBuilder.Append('aefos_mcp_tool_duration_seconds_bucket{tool="')
        .Append(LEscTool)
        .Append('",le="+Inf"} ')
        .Append(IntToStr(LSnap.Tools[LIdx].Buckets[AEFOS_MCP_METRICS_BUCKET_COUNT]))
        .Append(#10);
      LBuilder.Append('aefos_mcp_tool_duration_seconds_sum{tool="')
        .Append(LEscTool)
        .Append('"} ')
        .Append(FormatFloat('0.######', LSnap.Tools[LIdx].TotalMs / 1000.0, LFormat))
        .Append(#10);
      LBuilder.Append('aefos_mcp_tool_duration_seconds_count{tool="')
        .Append(LEscTool)
        .Append('"} ')
        .Append(IntToStr(LSnap.Tools[LIdx].DurationCount))
        .Append(#10);
    end;

    LBuilder.Append('# HELP aefos_mcp_uptime_seconds Server uptime in seconds.').Append(#10);
    LBuilder.Append('# TYPE aefos_mcp_uptime_seconds gauge').Append(#10);
    LBuilder.Append('aefos_mcp_uptime_seconds ')
      .Append(FormatFloat('0.######', LSnap.UptimeSeconds, LFormat))
      .Append(#10);

    Result := LBuilder.ToString;
  finally
    LBuilder.Free;
  end;
end;

end.
