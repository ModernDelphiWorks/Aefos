unit Aefos.MCP.BuildWait;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

{
  Bounded wait helper for GetBuildStatus and GetCompilerErrors.

  Waits up to ATimeoutMs (default 20 s) in ASliceMs (50 ms) slices on the
  server worker thread without blocking the IDE main thread. Exits immediately
  when the build finishes, when AIsStopping returns True (server shutdown), or
  when called on the main thread (inspector). Pure RTL, Delphi + FPC.
}

interface

uses
  Aefos.MCP.Types;

const
  MCP_BUILD_WAIT_TIMEOUT_MS = 20000;
  MCP_BUILD_WAIT_SLICE_MS   = 50;

type
{$IFDEF FPC}
  TBuildStateQueryFunc = function: TMCPBuildState of object;
  TBuildClockFunc = function: UInt64 of object;
  TBuildStoppingFunc = function: Boolean of object;
  TBuildSleepProc = procedure(const AMs: Cardinal) of object;
{$ELSE}
  TBuildStateQueryFunc = reference to function: TMCPBuildState;
  TBuildClockFunc = reference to function: UInt64;
  TBuildStoppingFunc = reference to function: Boolean;
  TBuildSleepProc = reference to procedure(const AMs: Cardinal);
{$ENDIF}

function WaitForBuildCompletion(
  const AQuery: TBuildStateQueryFunc;
  const AIsStopping: TBuildStoppingFunc;
  const AIsMainThread: Boolean;
  const ATimeoutMs: Cardinal = MCP_BUILD_WAIT_TIMEOUT_MS;
  const ASliceMs: Cardinal = MCP_BUILD_WAIT_SLICE_MS;
  const AClock: TBuildClockFunc = nil;
  const ASleep: TBuildSleepProc = nil): TMCPBuildState;

implementation

uses
  SysUtils,
  Classes
  {$IFDEF MSWINDOWS}
  , {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF}
  {$ENDIF};

{$IF not Declared(GetTickCount64)}
function GetTickCount64: UInt64; stdcall; external 'kernel32.dll' name 'GetTickCount64';
{$IFEND}

function _NowMs(const AClock: TBuildClockFunc): UInt64;
begin
  if Assigned(AClock) then
    Result := AClock()
  else
    Result := GetTickCount64;
end;

procedure _SleepMs(const ASleep: TBuildSleepProc; const AMs: Cardinal);
begin
  if Assigned(ASleep) then
    ASleep(AMs)
  else
    Sleep(AMs);
end;

function WaitForBuildCompletion(
  const AQuery: TBuildStateQueryFunc;
  const AIsStopping: TBuildStoppingFunc;
  const AIsMainThread: Boolean;
  const ATimeoutMs: Cardinal;
  const ASliceMs: Cardinal;
  const AClock: TBuildClockFunc;
  const ASleep: TBuildSleepProc): TMCPBuildState;
var
  LStart, LElapsed, LRemaining: UInt64;
  LWait: Cardinal;
begin
  if not Assigned(AQuery) then
    Exit(bsFailed);
  Result := AQuery();
  if (Result <> bsRunning) or AIsMainThread then
    Exit;
  if Assigned(AIsStopping) and AIsStopping() then
    Exit;
  if ATimeoutMs = 0 then
    Exit;

  LStart := _NowMs(AClock);
  while Result = bsRunning do
  begin
    LElapsed := _NowMs(AClock) - LStart;
    if LElapsed >= ATimeoutMs then
      Exit;
    LRemaining := ATimeoutMs - LElapsed;
    if (ASliceMs = 0) or (LRemaining < ASliceMs) then
      LWait := Cardinal(LRemaining)
    else
      LWait := ASliceMs;
    if LWait > 0 then
      _SleepMs(ASleep, LWait);
    if Assigned(AIsStopping) and AIsStopping() then
      Exit(AQuery());
    Result := AQuery();
  end;
end;

end.
