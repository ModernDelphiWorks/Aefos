unit Aefos.Comp.MCP.ToolSet;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  Generics.Collections,
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Server,
  Aefos.Comp.MCP.Fluent;

type
  TAefosMCPToolSet = class;
  TAefosMCPToolItem = class;

  TAefosMCPToolExecuteEvent = Aefos.Comp.MCP.Types.TAefosMCPToolExecuteEvent;

  TAefosMCPParamItem = class(TCollectionItem)
  private
    FName: string;
    FDescription: string;
    FParamType: TAefosMCPParamType;
    FRequired: Boolean;
    FDefaultValue: string;
    procedure SetName(const AValue: string);
  protected
    // See Aefos.Comp.MCP.Guards.pas for why.
    {$IFDEF FPC}
    function GetDisplayName: AnsiString; override;
    {$ELSE}
    function GetDisplayName: string; override;
    {$ENDIF}
  public
    constructor Create(Collection: TCollection); override;
    procedure Assign(Source: TPersistent); override;
  published
    property Name: string read FName write SetName;
    property Description: string read FDescription write FDescription;
    property ParamType: TAefosMCPParamType read FParamType write FParamType default mptString;
    property Required: Boolean read FRequired write FRequired default True;
    property DefaultValue: string read FDefaultValue write FDefaultValue;
  end;

  TAefosMCPParamCollection = class(TOwnedCollection)
  private
    function GetItem(Index: Integer): TAefosMCPParamItem;
    procedure SetItem(Index: Integer; const AValue: TAefosMCPParamItem);
  public
    constructor Create(AOwner: TPersistent);
    function Add: TAefosMCPParamItem;
    property Items[Index: Integer]: TAefosMCPParamItem read GetItem write SetItem; default;
  end;

  TAefosMCPToolItem = class(TCollectionItem)
  private
    FName: string;
    FTitle: string;
    FDescription: string;
    FParams: TAefosMCPParamCollection;
    FOutputParams: TAefosMCPParamCollection;
    FEnabled: Boolean;
    FRiskLevel: TAefosMCPRiskLevel;
    FRiskDeclared: Boolean;
    FIdempotent: Boolean;
    FOpenWorld: Boolean;
    FOnExecute: TAefosMCPToolExecuteEvent;
    FFluent: Boolean;
    procedure SetName(const AValue: string);
    procedure SetEnabled(AValue: Boolean);
    procedure SetRiskLevel(AValue: TAefosMCPRiskLevel);
    procedure SetParams(const AValue: TAefosMCPParamCollection);
    procedure SetOutputParams(const AValue: TAefosMCPParamCollection);
    function BuildSchemaFromParams(const AParams: TAefosMCPParamCollection): TJSONObject;
  protected
    // See Aefos.Comp.MCP.Guards.pas for why.
    {$IFDEF FPC}
    function GetDisplayName: AnsiString; override;
    {$ELSE}
    function GetDisplayName: string; override;
    {$ENDIF}
  public
    constructor Create(Collection: TCollection); override;
    destructor Destroy; override;
    procedure Assign(Source: TPersistent); override;
    function BuildInputSchema: TJSONObject;
    function BuildOutputSchema: TJSONObject;
    property Fluent: Boolean read FFluent write FFluent;
    property RiskDeclared: Boolean read FRiskDeclared;
  published
    property Name: string read FName write SetName;
    property Title: string read FTitle write FTitle;
    property Description: string read FDescription write FDescription;
    property Params: TAefosMCPParamCollection read FParams write SetParams;
    property OutputParams: TAefosMCPParamCollection read FOutputParams write SetOutputParams;
    property Enabled: Boolean read FEnabled write SetEnabled default True;
    property RiskLevel: TAefosMCPRiskLevel read FRiskLevel write SetRiskLevel stored FRiskDeclared;
    property Idempotent: Boolean read FIdempotent write FIdempotent default False;
    property OpenWorld: Boolean read FOpenWorld write FOpenWorld default True;
    property OnExecute: TAefosMCPToolExecuteEvent read FOnExecute write FOnExecute;
  end;

  TAefosMCPToolCollection = class(TOwnedCollection)
  private
    function GetItem(Index: Integer): TAefosMCPToolItem;
    procedure SetItem(Index: Integer; const AValue: TAefosMCPToolItem);
  protected
    procedure Update(Item: TCollectionItem); override;
  public
    constructor Create(AOwner: TAefosMCPToolSet);
    function Add: TAefosMCPToolItem;
    function FindByName(const AName: string): TAefosMCPToolItem;
    property Items[Index: Integer]: TAefosMCPToolItem read GetItem write SetItem; default;
  end;

  TAefosMCPToolSet = class(TComponent)
  private
    FServer: TAefosMCPServer;
    FTools: TAefosMCPToolCollection;
    FRegisteredNames: TList<string>;
    FGuards: TList<IAefosMCPToolGuard>;
    FUpdating: Integer;
    procedure SetServer(const AValue: TAefosMCPServer);
    procedure SetTools(const AValue: TAefosMCPToolCollection);
    procedure UnregisterAll;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Loaded; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SyncTools;
    procedure AddGuard(const AGuard: IAefosMCPToolGuard);
    function Fluent: IAefosMCPToolBuilder;
    procedure BeginUpdate;
    procedure EndUpdate;
  published
    property Server: TAefosMCPServer read FServer write SetServer;
    property Tools: TAefosMCPToolCollection read FTools write SetTools;
  end;

implementation

type
  TToolExecuteCarrier = class
  public
    OwnerSet: TAefosMCPToolSet;
    Item: TAefosMCPToolItem;
    Params: TJSONObject;
    Context: IAefosMCPToolContext;
    ResultVal: TAefosMCPToolResult;
    HasError: Boolean;
    IsMCPError: Boolean;
    ErrorCode: Integer;
    ErrorMsg: string;
    procedure InvokeOnMainThread;
  end;

  TAefosMCPToolItemAdapter = class(TInterfacedObject, IAefosMCPTool, IAefosMCPToolValidator, IAefosMCPToolMetadata)
  private
    FOwnerSet: TAefosMCPToolSet;
    FItem: TAefosMCPToolItem;
  public
    constructor Create(AOwnerSet: TAefosMCPToolSet; AItem: TAefosMCPToolItem);
    function GetName: string;
    function GetDescription: string;
    function BuildInputSchema: TJSONObject;
    function Execute(const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext): TAefosMCPToolResult;
    function HasExecuteHandler: Boolean;
    function IsEnabled: Boolean;
    function GetTitle: string;
    function BuildOutputSchema: TJSONObject;
    function RiskDeclared: Boolean;
    function IsIdempotent: Boolean;
    function IsOpenWorld: Boolean;
  end;

{ TToolExecuteCarrier }

procedure TToolExecuteCarrier.InvokeOnMainThread;
begin
  HasError := False;
  IsMCPError := False;
  ErrorCode := 0;
  ErrorMsg := '';
  try
    if Assigned(Item.OnExecute) then
      Item.OnExecute(OwnerSet, Params, Context, ResultVal)
    else
      ResultVal := TAefosMCPToolResult.Error(
        Format('Tool "%s" has no OnExecute handler', [Item.Name]));
  except
    on E: EAefosMCPError do
    begin
      HasError := True;
      IsMCPError := True;
      ErrorCode := E.Code;
      ErrorMsg := E.Message;
    end;
    on E: Exception do
    begin
      HasError := True;
      IsMCPError := False;
      ErrorMsg := E.Message;
    end;
  end;
end;

{ TAefosMCPToolItemAdapter }

constructor TAefosMCPToolItemAdapter.Create(AOwnerSet: TAefosMCPToolSet;
  AItem: TAefosMCPToolItem);
begin
  inherited Create;
  FOwnerSet := AOwnerSet;
  FItem := AItem;
end;

function TAefosMCPToolItemAdapter.GetName: string;
begin
  Result := FItem.Name;
end;

function TAefosMCPToolItemAdapter.GetDescription: string;
begin
  Result := FItem.Description;
end;

function TAefosMCPToolItemAdapter.BuildInputSchema: TJSONObject;
begin
  Result := FItem.BuildInputSchema;
end;

function TAefosMCPToolItemAdapter.Execute(const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext): TAefosMCPToolResult;
var
  LCarrier: TToolExecuteCarrier;
  LEffectiveContext: IAefosMCPToolContext;
begin
  if Assigned(AContext) then
    LEffectiveContext := AContext
  else
    LEffectiveContext := TAefosMCPToolContext.Create(AParams);

  LCarrier := TToolExecuteCarrier.Create;
  try
    LCarrier.OwnerSet := FOwnerSet;
    LCarrier.Item := FItem;
    LCarrier.Params := AParams;
    LCarrier.Context := LEffectiveContext;
    LCarrier.ResultVal := TAefosMCPToolResult.Text('');

    if Assigned(LEffectiveContext) then
      LEffectiveContext.MarshalToMainThread(LCarrier.InvokeOnMainThread)
    else
      LCarrier.InvokeOnMainThread;

    if LCarrier.HasError then
    begin
      if LCarrier.IsMCPError then
        raise EAefosMCPError.Create(LCarrier.ErrorCode, LCarrier.ErrorMsg)
      else
        raise Exception.Create(LCarrier.ErrorMsg);
    end;

    Result := LCarrier.ResultVal;
  finally
    LCarrier.Free;
  end;
end;

function TAefosMCPToolItemAdapter.HasExecuteHandler: Boolean;
begin
  Result := Assigned(FItem) and Assigned(FItem.OnExecute);
end;

function TAefosMCPToolItemAdapter.IsEnabled: Boolean;
begin
  Result := Assigned(FItem) and FItem.Enabled;
end;

function TAefosMCPToolItemAdapter.GetTitle: string;
begin
  Result := FItem.Title;
end;

function TAefosMCPToolItemAdapter.BuildOutputSchema: TJSONObject;
begin
  Result := FItem.BuildOutputSchema;
end;

function TAefosMCPToolItemAdapter.RiskDeclared: Boolean;
begin
  Result := FItem.RiskDeclared;
end;

function TAefosMCPToolItemAdapter.IsIdempotent: Boolean;
begin
  Result := FItem.Idempotent;
end;

function TAefosMCPToolItemAdapter.IsOpenWorld: Boolean;
begin
  Result := FItem.OpenWorld;
end;

{ TAefosMCPParamItem }

constructor TAefosMCPParamItem.Create(Collection: TCollection);
begin
  inherited Create(Collection);
  FParamType := mptString;
  FRequired := True;
end;

procedure TAefosMCPParamItem.Assign(Source: TPersistent);
var
  LSrc: TAefosMCPParamItem;
begin
  if Source is TAefosMCPParamItem then
  begin
    LSrc := TAefosMCPParamItem(Source);
    FName := LSrc.Name;
    FDescription := LSrc.Description;
    FParamType := LSrc.ParamType;
    FRequired := LSrc.Required;
    FDefaultValue := LSrc.DefaultValue;
    Changed(False);
  end
  else
    inherited Assign(Source);
end;

{$IFDEF FPC}
function TAefosMCPParamItem.GetDisplayName: AnsiString;
{$ELSE}
function TAefosMCPParamItem.GetDisplayName: string;
{$ENDIF}
begin
  if FName <> '' then
    Result := FName
  else
    Result := inherited GetDisplayName;
end;

procedure TAefosMCPParamItem.SetName(const AValue: string);
begin
  if FName <> AValue then
  begin
    FName := AValue;
    Changed(False);
  end;
end;

{ TAefosMCPParamCollection }

constructor TAefosMCPParamCollection.Create(AOwner: TPersistent);
begin
  inherited Create(AOwner, TAefosMCPParamItem);
end;

function TAefosMCPParamCollection.Add: TAefosMCPParamItem;
begin
  Result := TAefosMCPParamItem(inherited Add);
end;

function TAefosMCPParamCollection.GetItem(Index: Integer): TAefosMCPParamItem;
begin
  Result := TAefosMCPParamItem(inherited GetItem(Index));
end;

procedure TAefosMCPParamCollection.SetItem(Index: Integer;
  const AValue: TAefosMCPParamItem);
begin
  inherited SetItem(Index, AValue);
end;

{ TAefosMCPToolItem }

constructor TAefosMCPToolItem.Create(Collection: TCollection);
begin
  inherited Create(Collection);
  FParams := TAefosMCPParamCollection.Create(Self);
  FOutputParams := TAefosMCPParamCollection.Create(Self);
  FEnabled := True;
  FRiskLevel := mrlReadOnly;
  FRiskDeclared := False;
  FIdempotent := False;
  FOpenWorld := True;
  FFluent := False;
end;

destructor TAefosMCPToolItem.Destroy;
begin
  FreeAndNil(FOutputParams);
  FreeAndNil(FParams);
  inherited Destroy;
end;

procedure TAefosMCPToolItem.Assign(Source: TPersistent);
var
  LSrc: TAefosMCPToolItem;
begin
  if Source is TAefosMCPToolItem then
  begin
    LSrc := TAefosMCPToolItem(Source);
    FName := LSrc.Name;
    FTitle := LSrc.Title;
    FDescription := LSrc.Description;
    FParams.Assign(LSrc.Params);
    FOutputParams.Assign(LSrc.OutputParams);
    FEnabled := LSrc.Enabled;
    FRiskLevel := LSrc.RiskLevel;
    FRiskDeclared := LSrc.RiskDeclared;
    FIdempotent := LSrc.Idempotent;
    FOpenWorld := LSrc.OpenWorld;
    FOnExecute := LSrc.OnExecute;
    FFluent := LSrc.Fluent;
    Changed(False);
  end
  else
    inherited Assign(Source);
end;

{$IFDEF FPC}
function TAefosMCPToolItem.GetDisplayName: AnsiString;
{$ELSE}
function TAefosMCPToolItem.GetDisplayName: string;
{$ENDIF}
begin
  if FName <> '' then
    Result := FName
  else
    Result := inherited GetDisplayName;
end;

procedure TAefosMCPToolItem.SetName(const AValue: string);
begin
  if FName <> AValue then
  begin
    FName := AValue;
    Changed(False);
  end;
end;

procedure TAefosMCPToolItem.SetEnabled(AValue: Boolean);
begin
  if FEnabled <> AValue then
  begin
    FEnabled := AValue;
    Changed(False);
  end;
end;

procedure TAefosMCPToolItem.SetRiskLevel(AValue: TAefosMCPRiskLevel);
begin
  FRiskDeclared := True;
  if FRiskLevel <> AValue then
  begin
    FRiskLevel := AValue;
    Changed(False);
  end;
end;

procedure TAefosMCPToolItem.SetParams(const AValue: TAefosMCPParamCollection);
begin
  FParams.Assign(AValue);
  Changed(False);
end;

procedure TAefosMCPToolItem.SetOutputParams(const AValue: TAefosMCPParamCollection);
begin
  FOutputParams.Assign(AValue);
  Changed(False);
end;

function TAefosMCPToolItem.BuildSchemaFromParams(const AParams: TAefosMCPParamCollection): TJSONObject;
var
  LProps: TJSONObject;
  LRequired: TJSONArray;
  LIdx: Integer;
  LParam: TAefosMCPParamItem;
  LPropObj: TJSONObject;
  LFormat: string;
begin
  Result := TJSONObject.Create;
  Result.AddPair('type', 'object');
  LProps := TJSONObject.Create;
  LRequired := TJSONArray.Create;

  for LIdx := 0 to AParams.Count - 1 do
  begin
    LParam := AParams[LIdx];
    if Trim(LParam.Name) = '' then
      Continue;
    LPropObj := TJSONObject.Create;
    LPropObj.AddPair('type', MCPParamTypeToJsonType(LParam.ParamType));
    LFormat := MCPParamTypeToJsonFormat(LParam.ParamType);
    if LFormat <> '' then
      LPropObj.AddPair('format', LFormat);
    if LParam.Description <> '' then
      LPropObj.AddPair('description', LParam.Description);
    if LParam.DefaultValue <> '' then
      LPropObj.AddPair('default', LParam.DefaultValue);
    LProps.AddPair(LParam.Name, LPropObj);
    if LParam.Required then
      LRequired.Add(LParam.Name);
  end;

  Result.AddPair('properties', LProps);
  Result.AddPair('required', LRequired);
end;

function TAefosMCPToolItem.BuildInputSchema: TJSONObject;
begin
  Result := BuildSchemaFromParams(FParams);
end;

function TAefosMCPToolItem.BuildOutputSchema: TJSONObject;
var
  LIdx: Integer;
  LHasNamed: Boolean;
begin
  LHasNamed := False;
  for LIdx := 0 to FOutputParams.Count - 1 do
  begin
    if Trim(FOutputParams[LIdx].Name) <> '' then
    begin
      LHasNamed := True;
      Break;
    end;
  end;
  if not LHasNamed then
    Exit(nil);
  Result := BuildSchemaFromParams(FOutputParams);
end;

{ TAefosMCPToolCollection }

constructor TAefosMCPToolCollection.Create(AOwner: TAefosMCPToolSet);
begin
  inherited Create(AOwner, TAefosMCPToolItem);
end;

function TAefosMCPToolCollection.Add: TAefosMCPToolItem;
begin
  Result := TAefosMCPToolItem(inherited Add);
end;

function TAefosMCPToolCollection.FindByName(const AName: string): TAefosMCPToolItem;
var
  LIdx: Integer;
begin
  Result := nil;
  for LIdx := 0 to Count - 1 do
  begin
    if SameText(Items[LIdx].Name, AName) then
      Exit(Items[LIdx]);
  end;
end;

function TAefosMCPToolCollection.GetItem(Index: Integer): TAefosMCPToolItem;
begin
  Result := TAefosMCPToolItem(inherited GetItem(Index));
end;

procedure TAefosMCPToolCollection.SetItem(Index: Integer;
  const AValue: TAefosMCPToolItem);
begin
  inherited SetItem(Index, AValue);
end;

procedure TAefosMCPToolCollection.Update(Item: TCollectionItem);
var
  LOwner: TPersistent;
begin
  inherited Update(Item);
  LOwner := GetOwner;
  if LOwner is TAefosMCPToolSet then
    TAefosMCPToolSet(LOwner).SyncTools;
end;

{ TAefosMCPToolSet }

constructor TAefosMCPToolSet.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FTools := TAefosMCPToolCollection.Create(Self);
  FRegisteredNames := TList<string>.Create;
end;

destructor TAefosMCPToolSet.Destroy;
begin
  UnregisterAll;
  if Assigned(FServer) then
  begin
    FServer.RemoveFreeNotification(Self);
    FServer := nil;
  end;
  FreeAndNil(FTools);
  FreeAndNil(FRegisteredNames);
  FreeAndNil(FGuards);
  inherited Destroy;
end;

procedure TAefosMCPToolSet.Loaded;
begin
  inherited Loaded;
  SyncTools;
end;

procedure TAefosMCPToolSet.Notification(AComponent: TComponent;
  Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FServer) then
  begin
    if Assigned(FRegisteredNames) then
      FRegisteredNames.Clear;
    FServer := nil;
  end;
end;

procedure TAefosMCPToolSet.SetServer(const AValue: TAefosMCPServer);
begin
  if FServer = AValue then
    Exit;
  UnregisterAll;
  if Assigned(FServer) then
    FServer.RemoveFreeNotification(Self);
  FServer := AValue;
  if Assigned(FServer) then
    FServer.FreeNotification(Self);
  SyncTools;
end;

procedure TAefosMCPToolSet.SetTools(const AValue: TAefosMCPToolCollection);
begin
  FTools.Assign(AValue);
  SyncTools;
end;

procedure TAefosMCPToolSet.UnregisterAll;
var
  LIdx: Integer;
begin
  if not Assigned(FRegisteredNames) then
    Exit;
  if Assigned(FServer) then
  begin
    for LIdx := 0 to FRegisteredNames.Count - 1 do
      FServer.UnregisterTool(FRegisteredNames[LIdx]);
  end;
  FRegisteredNames.Clear;
end;

procedure TAefosMCPToolSet.AddGuard(const AGuard: IAefosMCPToolGuard);
begin
  if not Assigned(AGuard) then
    Exit;
  if not Assigned(FGuards) then
    FGuards := TList<IAefosMCPToolGuard>.Create;
  if not FGuards.Contains(AGuard) then
    FGuards.Add(AGuard);
  if Assigned(FServer) then
    FServer.AddGuard(AGuard);
end;

function TAefosMCPToolSet.Fluent: IAefosMCPToolBuilder;
begin
  Result := CreateMCPFluent(Self);
end;

procedure TAefosMCPToolSet.BeginUpdate;
begin
  Inc(FUpdating);
end;

procedure TAefosMCPToolSet.EndUpdate;
begin
  if FUpdating > 0 then
  begin
    Dec(FUpdating);
    if FUpdating = 0 then
      SyncTools;
  end;
end;

procedure TAefosMCPToolSet.SyncTools;
var
  LIdx: Integer;
  LItem: TAefosMCPToolItem;
  LName: string;
begin
  if csLoading in ComponentState then
    Exit;
  if csDesigning in ComponentState then
    Exit;
  if not Assigned(FServer) then
    Exit;
  if FUpdating > 0 then
    Exit;

  UnregisterAll;
  for LIdx := 0 to FTools.Count - 1 do
  begin
    LItem := FTools[LIdx];
    LName := Trim(LItem.Name);
    if LItem.Enabled and (LName <> '') then
    begin
      FServer.RegisterTool(TAefosMCPToolItemAdapter.Create(Self, LItem));
      FServer.Engine.SetToolRiskLevel(LName, LItem.RiskLevel);
      FRegisteredNames.Add(LName);
    end;
  end;

  if Assigned(FGuards) then
  begin
    for LIdx := 0 to FGuards.Count - 1 do
      FServer.AddGuard(FGuards[LIdx]);
  end;
end;

end.
