unit Aefos.MCP.OTA.BuildJob;

{
  Background build worker (thread owner).

  Owns the background TThread that runs the build subprocess via TProcessRunner
  and exposes thread-safe status, error, log path, cancellation, and a
  join-on-destroy lifecycle. Never touches ToolsAPI and never calls
  TThread.Synchronize or TThread.Queue.
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Generics.Collections,
  Winapi.Windows,
  Aefos.MCP.Types;

type
  TMCPBuildJobParams = record
    ComSpec: string;
    Args: string;
    WorkDir: string;
    ExtraEnv: TArray<TPair<string, string>>;
    LogPath: string;
    TimeoutMs: Cardinal;
  end;

  TMCPBuildJob = class
  private
    FParams: TMCPBuildJobParams;
    FLock: TCriticalSection;
    FCancelEvent: THandle;
    FThread: TThread;
    FRunning: Boolean;
    FState: TMCPBuildState;
    FError: string;
    procedure _Execute;
  public
    constructor Create(const AParams: TMCPBuildJobParams);
    destructor Destroy; override;
    function IsRunning: Boolean;
    function State: TMCPBuildState;
    function Error: string;
    function LogPath: string;
    procedure Snapshot(out ARunning: Boolean; out AState: TMCPBuildState;
      out AError, ALogPath: string);
    procedure Cancel;
  end;

implementation

uses
  Aefos.Tools.Process;

type
  TMCPBuildThread = class(TThread)
  private
    FJob: TMCPBuildJob;
  protected
    procedure Execute; override;
  public
    constructor Create(const AJob: TMCPBuildJob);
  end;

{ TMCPBuildThread }

constructor TMCPBuildThread.Create(const AJob: TMCPBuildJob);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FJob := AJob;
end;

procedure TMCPBuildThread.Execute;
begin
  FJob._Execute;
end;

{ TMCPBuildJob }

constructor TMCPBuildJob.Create(const AParams: TMCPBuildJobParams);
begin
  inherited Create;
  FParams := AParams;
  FLock := TCriticalSection.Create;
  FCancelEvent := CreateEvent(nil, True, False, nil);
  FRunning := True;
  FState := bsRunning;
  FError := '';
  FThread := TMCPBuildThread.Create(Self);
  FThread.Start;
end;

destructor TMCPBuildJob.Destroy;
begin
  Cancel;
  if Assigned(FThread) then
  begin
    FThread.WaitFor;
    FreeAndNil(FThread);
  end;
  if FCancelEvent <> 0 then
  begin
    CloseHandle(FCancelEvent);
    FCancelEvent := 0;
  end;
  FLock.Free;
  inherited;
end;

procedure TMCPBuildJob._Execute;
var
  LProc: TToolProcessResult;
  LState: TMCPBuildState;
  LError: string;
begin
  LState := bsFailed;
  LError := 'build-spawn-error';
  try
    LProc := TProcessRunner.Run(FParams.ComSpec, FParams.Args, '',
      FParams.WorkDir, FParams.TimeoutMs, FParams.ExtraEnv, FCancelEvent);
    case LProc.Outcome of
      poCompleted:
        begin
          if LProc.ExitCode = 0 then
            LState := bsSucceeded
          else
            LState := bsFailed;
          LError := '';
        end;
      poTimedOut:
        begin
          LState := bsFailed;
          LError := 'build-timeout';
        end;
      poCancelled:
        begin
          LState := bsCancelled;
          LError := '';
        end;
    else
      LState := bsFailed;
      LError := 'build-spawn-error';
    end;
  except
    LState := bsFailed;
    LError := 'build-spawn-error';
  end;

  FLock.Enter;
  try
    FState := LState;
    FError := LError;
    FRunning := False;
  finally
    FLock.Leave;
  end;
end;

function TMCPBuildJob.IsRunning: Boolean;
begin
  FLock.Enter;
  try
    Result := FRunning;
  finally
    FLock.Leave;
  end;
end;

function TMCPBuildJob.State: TMCPBuildState;
begin
  FLock.Enter;
  try
    Result := FState;
  finally
    FLock.Leave;
  end;
end;

function TMCPBuildJob.Error: string;
begin
  FLock.Enter;
  try
    Result := FError;
  finally
    FLock.Leave;
  end;
end;

function TMCPBuildJob.LogPath: string;
begin
  FLock.Enter;
  try
    Result := FParams.LogPath;
  finally
    FLock.Leave;
  end;
end;

procedure TMCPBuildJob.Snapshot(out ARunning: Boolean;
  out AState: TMCPBuildState; out AError, ALogPath: string);
begin
  FLock.Enter;
  try
    ARunning := FRunning;
    AState := FState;
    AError := FError;
    ALogPath := FParams.LogPath;
  finally
    FLock.Leave;
  end;
end;

procedure TMCPBuildJob.Cancel;
begin
  if FCancelEvent <> 0 then
    SetEvent(FCancelEvent);
end;

end.
