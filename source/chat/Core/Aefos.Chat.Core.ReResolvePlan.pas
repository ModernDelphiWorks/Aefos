unit Aefos.Chat.Core.ReResolvePlan;

{
  Pure decision logic for how the chat executor graph reacts to an IDE
  project-switch or configuration-change event (no ToolsAPI, no VCL).
}

interface

type
  TReResolveAction = (rraNone, rraRootOnly, rraRebuild, rraDefer);

// Decides what _ResolveExecutorGraph should do given the current graph state.
function PlanReResolve(const AHasGraph, AKindChanged, ARootChanged,
  ATurnRunning: Boolean): TReResolveAction;

implementation

function PlanReResolve(const AHasGraph, AKindChanged, ARootChanged,
  ATurnRunning: Boolean): TReResolveAction;
begin
  if not AHasGraph then
    Exit(rraRebuild);
  if AKindChanged and ATurnRunning then
    Exit(rraDefer);
  if AKindChanged then
    Exit(rraRebuild);
  if ARootChanged then
    Exit(rraRootOnly);
  Result := rraNone;
end;

end.
