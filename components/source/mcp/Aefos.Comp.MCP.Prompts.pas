unit Aefos.Comp.MCP.Prompts;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  Generics.Collections,
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Server;

type
  TAefosMCPPromptSet = class;

  TAefosMCPPromptGetEvent = procedure(Sender: TObject;
    const AArguments: TJSONObject; const AContext: IAefosMCPToolContext;
    var AResult: TAefosMCPPromptResult) of object;

  TAefosMCPPromptArgumentItem = class(TCollectionItem)
  private
    FName: string;
    FDescription: string;
    FRequired: Boolean;
    procedure SetName(const AValue: string);
    procedure SetRequired(AValue: Boolean);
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
    property Required: Boolean read FRequired write SetRequired default True;
  end;

  TAefosMCPPromptArgumentCollection = class(TOwnedCollection)
  private
    function GetItem(Index: Integer): TAefosMCPPromptArgumentItem;
    procedure SetItem(Index: Integer; const AValue: TAefosMCPPromptArgumentItem);
  public
    constructor Create(AOwner: TPersistent);
    function Add: TAefosMCPPromptArgumentItem;
    function FindByName(const AName: string): TAefosMCPPromptArgumentItem;
    property Items[Index: Integer]: TAefosMCPPromptArgumentItem read GetItem write SetItem; default;
  end;

  TAefosMCPPromptItem = class(TCollectionItem)
  private
    FName: string;
    FTitle: string;
    FDescription: string;
    FArguments: TAefosMCPPromptArgumentCollection;
    FTemplate: string;
    FEnabled: Boolean;
    FRequiredScopes: string;
    FOnGet: TAefosMCPPromptGetEvent;
    FFluent: Boolean;
    procedure SetName(const AValue: string);
    procedure SetEnabled(AValue: Boolean);
    procedure SetArguments(const AValue: TAefosMCPPromptArgumentCollection);
    procedure SetTemplate(const AValue: string);
    procedure SetOnGet(const AValue: TAefosMCPPromptGetEvent);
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
    property Fluent: Boolean read FFluent write FFluent;
  published
    property Name: string read FName write SetName;
    property Title: string read FTitle write FTitle;
    property Description: string read FDescription write FDescription;
    property Arguments: TAefosMCPPromptArgumentCollection read FArguments write SetArguments;
    property Template: string read FTemplate write SetTemplate;
    property Enabled: Boolean read FEnabled write SetEnabled default True;
    property RequiredScopes: string read FRequiredScopes write FRequiredScopes;
    property OnGet: TAefosMCPPromptGetEvent read FOnGet write SetOnGet;
  end;

  TAefosMCPPromptCollection = class(TOwnedCollection)
  private
    function GetItem(Index: Integer): TAefosMCPPromptItem;
    procedure SetItem(Index: Integer; const AValue: TAefosMCPPromptItem);
  protected
    procedure Update(Item: TCollectionItem); override;
  public
    constructor Create(AOwner: TAefosMCPPromptSet);
    function Add: TAefosMCPPromptItem;
    function FindByName(const AName: string): TAefosMCPPromptItem;
    property Items[Index: Integer]: TAefosMCPPromptItem read GetItem write SetItem; default;
  end;

  IAefosMCPPromptBuilder = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4012}']
    function Add(const AName: string; const ADescription: string = ''): IAefosMCPPromptBuilder;
    function Title(const ATitle: string): IAefosMCPPromptBuilder;
    function Arg(const AName: string; const ADescription: string = '';
      ARequired: Boolean = True): IAefosMCPPromptBuilder;
    function Template(const AText: string): IAefosMCPPromptBuilder;
    function OnGet(AHandler: TAefosMCPPromptGetEvent): IAefosMCPPromptBuilder;
    function Prompt: TCollectionItem;
    function Scopes(const AScopes: string): IAefosMCPPromptBuilder;
  end;

  TAefosMCPPromptSet = class(TComponent)
  private
    FServer: TAefosMCPServer;
    FPrompts: TAefosMCPPromptCollection;
    FRegisteredNames: TList<string>;
    FUpdating: Integer;
    procedure SetServer(const AValue: TAefosMCPServer);
    procedure SetPrompts(const AValue: TAefosMCPPromptCollection);
    procedure UnregisterAll;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Loaded; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SyncPrompts;
    function Fluent: IAefosMCPPromptBuilder;
    procedure BeginUpdate;
    procedure EndUpdate;
  published
    property Server: TAefosMCPServer read FServer write SetServer;
    property Prompts: TAefosMCPPromptCollection read FPrompts write SetPrompts;
  end;

implementation

uses
  Aefos.Comp.MCP.Fluent;

type
  TPromptGetCarrier = class
  public
    OwnerSet: TAefosMCPPromptSet;
    Item: TAefosMCPPromptItem;
    Arguments: TJSONObject;
    Context: IAefosMCPToolContext;
    ResultVal: TAefosMCPPromptResult;
    HasError: Boolean;
    IsMCPError: Boolean;
    ErrorCode: Integer;
    ErrorMsg: string;
    procedure InvokeOnMainThread;
  end;

  TAefosMCPPromptItemAdapter = class(TInterfacedObject, IAefosMCPPrompt, IAefosMCPScoped)
  private
    FOwnerSet: TAefosMCPPromptSet;
    FItem: TAefosMCPPromptItem;
  public
    constructor Create(AOwnerSet: TAefosMCPPromptSet; AItem: TAefosMCPPromptItem);
    function GetName: string;
    function GetTitle: string;
    function GetDescription: string;
    function GetArguments: TAefosMCPPromptArguments;
    function Get(const AArguments: TJSONObject;
      const AContext: IAefosMCPToolContext): TAefosMCPPromptResult;
    function GetRequiredScopes: string;
  end;

  TAefosMCPPromptBuilder = class(TInterfacedObject, IAefosMCPPromptBuilder)
  private
    FPromptSet: TAefosMCPPromptSet;
    FCurrentPrompt: TAefosMCPPromptItem;
  public
    constructor Create(APromptSet: TAefosMCPPromptSet);
    function Add(const AName: string; const ADescription: string = ''): IAefosMCPPromptBuilder;
    function Title(const ATitle: string): IAefosMCPPromptBuilder;
    function Arg(const AName: string; const ADescription: string = '';
      ARequired: Boolean = True): IAefosMCPPromptBuilder;
    function Template(const AText: string): IAefosMCPPromptBuilder;
    function OnGet(AHandler: TAefosMCPPromptGetEvent): IAefosMCPPromptBuilder;
    function Prompt: TCollectionItem;
    function Scopes(const AScopes: string): IAefosMCPPromptBuilder;
  end;

function BuildPromptArgumentsArray(const AItem: TAefosMCPPromptItem): TAefosMCPPromptArguments;
var
  LIdx: Integer;
  LCount: Integer;
  LArg: TAefosMCPPromptArgumentItem;
begin
  LCount := 0;
  SetLength(Result, AItem.Arguments.Count);
  for LIdx := 0 to AItem.Arguments.Count - 1 do
  begin
    LArg := AItem.Arguments[LIdx];
    if Trim(LArg.Name) = '' then
      Continue;
    Result[LCount].Name := LArg.Name;
    Result[LCount].Description := LArg.Description;
    Result[LCount].Required := LArg.Required;
    Inc(LCount);
  end;
  SetLength(Result, LCount);
end;

function ExpandPromptTemplate(const ATemplate: string;
  const ADeclaredArgs: TAefosMCPPromptArguments;
  const AArguments: TJSONObject): string;
var
  LPos: Integer;
  LLen: Integer;
  LClosePos: Integer;
  LKey: string;
  LVal: string;
  LFound: Boolean;
  LIdx: Integer;
  LJsonVal: TJSONValue;
begin
  Result := '';
  LPos := 1;
  LLen := Length(ATemplate);
  while LPos <= LLen do
  begin
    if (LPos + 1 <= LLen) and (ATemplate[LPos] = '{') and (ATemplate[LPos + 1] = '{') then
    begin
      LClosePos := Pos('}}', Copy(ATemplate, LPos + 2, LLen - LPos - 1));
      if LClosePos > 0 then
      begin
        LKey := Copy(ATemplate, LPos + 2, LClosePos - 1);
        LFound := False;
        for LIdx := 0 to Length(ADeclaredArgs) - 1 do
        begin
          if ADeclaredArgs[LIdx].Name = LKey then
          begin
            LFound := True;
            Break;
          end;
        end;
        if LFound then
        begin
          LVal := '';
          if Assigned(AArguments) then
          begin
            LJsonVal := AArguments.GetValue(LKey);
            if Assigned(LJsonVal) and AefosMCPIsJsonString(LJsonVal) then
              LVal := TJSONString(LJsonVal).Value;
          end;
          Result := Result + LVal;
          LPos := LPos + 2 + LClosePos + 1;
          Continue;
        end;
      end;
    end;
    Result := Result + ATemplate[LPos];
    Inc(LPos);
  end;
end;

{ TPromptGetCarrier }

procedure TPromptGetCarrier.InvokeOnMainThread;
var
  LDeclared: TAefosMCPPromptArguments;
begin
  HasError := False;
  IsMCPError := False;
  ErrorCode := 0;
  ErrorMsg := '';
  ResultVal.Description := Item.Description;
  SetLength(ResultVal.Messages, 0);
  if Item.Template <> '' then
  begin
    LDeclared := BuildPromptArgumentsArray(Item);
    ResultVal.AddUserText(ExpandPromptTemplate(Item.Template, LDeclared, Arguments));
  end;
  try
    if Assigned(Item.OnGet) then
      Item.OnGet(OwnerSet, Arguments, Context, ResultVal);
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

{ TAefosMCPPromptItemAdapter }

constructor TAefosMCPPromptItemAdapter.Create(AOwnerSet: TAefosMCPPromptSet;
  AItem: TAefosMCPPromptItem);
begin
  inherited Create;
  FOwnerSet := AOwnerSet;
  FItem := AItem;
end;

function TAefosMCPPromptItemAdapter.GetName: string;
begin
  Result := FItem.Name;
end;

function TAefosMCPPromptItemAdapter.GetTitle: string;
begin
  Result := FItem.Title;
end;

function TAefosMCPPromptItemAdapter.GetDescription: string;
begin
  Result := FItem.Description;
end;

function TAefosMCPPromptItemAdapter.GetArguments: TAefosMCPPromptArguments;
begin
  Result := BuildPromptArgumentsArray(FItem);
end;

function TAefosMCPPromptItemAdapter.GetRequiredScopes: string;
begin
  Result := FItem.RequiredScopes;
end;

function TAefosMCPPromptItemAdapter.Get(const AArguments: TJSONObject;
  const AContext: IAefosMCPToolContext): TAefosMCPPromptResult;
var
  LCarrier: TPromptGetCarrier;
  LEffectiveContext: IAefosMCPToolContext;
begin
  if Assigned(AContext) then
    LEffectiveContext := AContext
  else
    LEffectiveContext := TAefosMCPToolContext.Create(AArguments);

  LCarrier := TPromptGetCarrier.Create;
  try
    LCarrier.OwnerSet := FOwnerSet;
    LCarrier.Item := FItem;
    LCarrier.Arguments := AArguments;
    LCarrier.Context := LEffectiveContext;
    LCarrier.ResultVal.Description := '';
    SetLength(LCarrier.ResultVal.Messages, 0);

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

{ TAefosMCPPromptBuilder }

constructor TAefosMCPPromptBuilder.Create(APromptSet: TAefosMCPPromptSet);
begin
  inherited Create;
  FPromptSet := APromptSet;
  FCurrentPrompt := nil;
end;

function TAefosMCPPromptBuilder.Add(const AName, ADescription: string): IAefosMCPPromptBuilder;
begin
  if not IsValidMCPToolName(AName) then
    raise EAefosMCPInvalidToolName.Create(AName);

  if FPromptSet.Prompts.FindByName(AName) <> nil then
    raise EAefosMCPFluentError.CreateFmt('Prompt "%s" is already registered', [AName]);

  FPromptSet.BeginUpdate;
  try
    FCurrentPrompt := FPromptSet.Prompts.Add;
    FCurrentPrompt.Name := AName;
    FCurrentPrompt.Description := ADescription;
    FCurrentPrompt.Enabled := True;
    FCurrentPrompt.Fluent := True;
  finally
    FPromptSet.EndUpdate;
  end;
  Result := Self;
end;

function TAefosMCPPromptBuilder.Title(const ATitle: string): IAefosMCPPromptBuilder;
begin
  if not Assigned(FCurrentPrompt) then
    raise EAefosMCPFluentError.Create('Cannot set Title: no prompt has been added yet. Call Add first.');
  FCurrentPrompt.Title := ATitle;
  Result := Self;
end;

function TAefosMCPPromptBuilder.Arg(const AName, ADescription: string;
  ARequired: Boolean): IAefosMCPPromptBuilder;
var
  LArg: TAefosMCPPromptArgumentItem;
begin
  if not Assigned(FCurrentPrompt) then
    raise EAefosMCPFluentError.Create('Cannot add argument: no prompt has been added yet. Call Add first.');
  if Trim(AName) = '' then
    raise EAefosMCPFluentError.Create('Prompt argument name cannot be empty');
  if FCurrentPrompt.Arguments.FindByName(AName) <> nil then
    raise EAefosMCPFluentError.CreateFmt('Duplicate prompt argument "%s" on prompt "%s"',
      [AName, FCurrentPrompt.Name]);

  FPromptSet.BeginUpdate;
  try
    LArg := FCurrentPrompt.Arguments.Add;
    LArg.Name := AName;
    LArg.Description := ADescription;
    LArg.Required := ARequired;
  finally
    FPromptSet.EndUpdate;
  end;
  Result := Self;
end;

function TAefosMCPPromptBuilder.Template(const AText: string): IAefosMCPPromptBuilder;
begin
  if not Assigned(FCurrentPrompt) then
    raise EAefosMCPFluentError.Create('Cannot set Template: no prompt has been added yet. Call Add first.');
  FCurrentPrompt.Template := AText;
  FPromptSet.SyncPrompts;
  Result := Self;
end;

function TAefosMCPPromptBuilder.OnGet(AHandler: TAefosMCPPromptGetEvent): IAefosMCPPromptBuilder;
begin
  if not Assigned(FCurrentPrompt) then
    raise EAefosMCPFluentError.Create('Cannot set OnGet handler: no prompt has been added yet. Call Add first.');
  FCurrentPrompt.OnGet := AHandler;
  FPromptSet.SyncPrompts;
  Result := Self;
end;

function TAefosMCPPromptBuilder.Prompt: TCollectionItem;
begin
  Result := FCurrentPrompt;
end;

function TAefosMCPPromptBuilder.Scopes(const AScopes: string): IAefosMCPPromptBuilder;
begin
  if not Assigned(FCurrentPrompt) then
    raise EAefosMCPFluentError.Create('Cannot set Scopes: no prompt has been added yet. Call Add first.');
  FCurrentPrompt.RequiredScopes := AScopes;
  Result := Self;
end;

{ TAefosMCPPromptArgumentItem }

constructor TAefosMCPPromptArgumentItem.Create(Collection: TCollection);
begin
  inherited Create(Collection);
  FRequired := True;
end;

procedure TAefosMCPPromptArgumentItem.Assign(Source: TPersistent);
var
  LSrc: TAefosMCPPromptArgumentItem;
begin
  if Source is TAefosMCPPromptArgumentItem then
  begin
    LSrc := TAefosMCPPromptArgumentItem(Source);
    FName := LSrc.Name;
    FDescription := LSrc.Description;
    FRequired := LSrc.Required;
    Changed(False);
  end
  else
    inherited Assign(Source);
end;

{$IFDEF FPC}
function TAefosMCPPromptArgumentItem.GetDisplayName: AnsiString;
{$ELSE}
function TAefosMCPPromptArgumentItem.GetDisplayName: string;
{$ENDIF}
begin
  if FName <> '' then
    Result := FName
  else
    Result := inherited GetDisplayName;
end;

procedure TAefosMCPPromptArgumentItem.SetName(const AValue: string);
begin
  if FName <> AValue then
  begin
    FName := AValue;
    Changed(False);
  end;
end;

procedure TAefosMCPPromptArgumentItem.SetRequired(AValue: Boolean);
begin
  if FRequired <> AValue then
  begin
    FRequired := AValue;
    Changed(False);
  end;
end;

{ TAefosMCPPromptArgumentCollection }

constructor TAefosMCPPromptArgumentCollection.Create(AOwner: TPersistent);
begin
  inherited Create(AOwner, TAefosMCPPromptArgumentItem);
end;

function TAefosMCPPromptArgumentCollection.Add: TAefosMCPPromptArgumentItem;
begin
  Result := TAefosMCPPromptArgumentItem(inherited Add);
end;

function TAefosMCPPromptArgumentCollection.FindByName(const AName: string): TAefosMCPPromptArgumentItem;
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

function TAefosMCPPromptArgumentCollection.GetItem(Index: Integer): TAefosMCPPromptArgumentItem;
begin
  Result := TAefosMCPPromptArgumentItem(inherited GetItem(Index));
end;

procedure TAefosMCPPromptArgumentCollection.SetItem(Index: Integer;
  const AValue: TAefosMCPPromptArgumentItem);
begin
  inherited SetItem(Index, AValue);
end;

{ TAefosMCPPromptItem }

constructor TAefosMCPPromptItem.Create(Collection: TCollection);
begin
  inherited Create(Collection);
  FArguments := TAefosMCPPromptArgumentCollection.Create(Self);
  FEnabled := True;
end;

destructor TAefosMCPPromptItem.Destroy;
begin
  FreeAndNil(FArguments);
  inherited Destroy;
end;

procedure TAefosMCPPromptItem.Assign(Source: TPersistent);
var
  LSrc: TAefosMCPPromptItem;
begin
  if Source is TAefosMCPPromptItem then
  begin
    LSrc := TAefosMCPPromptItem(Source);
    FName := LSrc.Name;
    FTitle := LSrc.Title;
    FDescription := LSrc.Description;
    FArguments.Assign(LSrc.Arguments);
    FTemplate := LSrc.Template;
    FEnabled := LSrc.Enabled;
    FRequiredScopes := LSrc.RequiredScopes;
    FOnGet := LSrc.OnGet;
    FFluent := LSrc.Fluent;
    Changed(False);
  end
  else
    inherited Assign(Source);
end;

{$IFDEF FPC}
function TAefosMCPPromptItem.GetDisplayName: AnsiString;
{$ELSE}
function TAefosMCPPromptItem.GetDisplayName: string;
{$ENDIF}
begin
  if FName <> '' then
    Result := FName
  else
    Result := inherited GetDisplayName;
end;

procedure TAefosMCPPromptItem.SetName(const AValue: string);
begin
  if FName <> AValue then
  begin
    FName := AValue;
    Changed(False);
  end;
end;

procedure TAefosMCPPromptItem.SetEnabled(AValue: Boolean);
begin
  if FEnabled <> AValue then
  begin
    FEnabled := AValue;
    Changed(False);
  end;
end;

procedure TAefosMCPPromptItem.SetArguments(const AValue: TAefosMCPPromptArgumentCollection);
begin
  FArguments.Assign(AValue);
  Changed(False);
end;

procedure TAefosMCPPromptItem.SetTemplate(const AValue: string);
begin
  if FTemplate <> AValue then
  begin
    FTemplate := AValue;
    Changed(False);
  end;
end;

procedure TAefosMCPPromptItem.SetOnGet(const AValue: TAefosMCPPromptGetEvent);
begin
  FOnGet := AValue;
  Changed(False);
end;

{ TAefosMCPPromptCollection }

constructor TAefosMCPPromptCollection.Create(AOwner: TAefosMCPPromptSet);
begin
  inherited Create(AOwner, TAefosMCPPromptItem);
end;

function TAefosMCPPromptCollection.Add: TAefosMCPPromptItem;
begin
  Result := TAefosMCPPromptItem(inherited Add);
end;

function TAefosMCPPromptCollection.FindByName(const AName: string): TAefosMCPPromptItem;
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

function TAefosMCPPromptCollection.GetItem(Index: Integer): TAefosMCPPromptItem;
begin
  Result := TAefosMCPPromptItem(inherited GetItem(Index));
end;

procedure TAefosMCPPromptCollection.SetItem(Index: Integer;
  const AValue: TAefosMCPPromptItem);
begin
  inherited SetItem(Index, AValue);
end;

procedure TAefosMCPPromptCollection.Update(Item: TCollectionItem);
var
  LOwner: TPersistent;
begin
  inherited Update(Item);
  LOwner := GetOwner;
  if LOwner is TAefosMCPPromptSet then
    TAefosMCPPromptSet(LOwner).SyncPrompts;
end;

{ TAefosMCPPromptSet }

constructor TAefosMCPPromptSet.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FPrompts := TAefosMCPPromptCollection.Create(Self);
  FRegisteredNames := TList<string>.Create;
end;

destructor TAefosMCPPromptSet.Destroy;
begin
  UnregisterAll;
  if Assigned(FServer) then
  begin
    FServer.RemoveFreeNotification(Self);
    FServer := nil;
  end;
  FreeAndNil(FPrompts);
  FreeAndNil(FRegisteredNames);
  inherited Destroy;
end;

procedure TAefosMCPPromptSet.Loaded;
begin
  inherited Loaded;
  SyncPrompts;
end;

procedure TAefosMCPPromptSet.Notification(AComponent: TComponent;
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

procedure TAefosMCPPromptSet.SetServer(const AValue: TAefosMCPServer);
begin
  if FServer = AValue then
    Exit;
  UnregisterAll;
  if Assigned(FServer) then
    FServer.RemoveFreeNotification(Self);
  FServer := AValue;
  if Assigned(FServer) then
    FServer.FreeNotification(Self);
  SyncPrompts;
end;

procedure TAefosMCPPromptSet.SetPrompts(const AValue: TAefosMCPPromptCollection);
begin
  FPrompts.Assign(AValue);
  SyncPrompts;
end;

procedure TAefosMCPPromptSet.UnregisterAll;
var
  LIdx: Integer;
begin
  if not Assigned(FRegisteredNames) then
    Exit;
  if Assigned(FServer) then
  begin
    for LIdx := 0 to FRegisteredNames.Count - 1 do
      FServer.UnregisterPrompt(FRegisteredNames[LIdx]);
  end;
  FRegisteredNames.Clear;
end;

function TAefosMCPPromptSet.Fluent: IAefosMCPPromptBuilder;
begin
  Result := TAefosMCPPromptBuilder.Create(Self);
end;

procedure TAefosMCPPromptSet.BeginUpdate;
begin
  Inc(FUpdating);
end;

procedure TAefosMCPPromptSet.EndUpdate;
begin
  if FUpdating > 0 then
  begin
    Dec(FUpdating);
    if FUpdating = 0 then
      SyncPrompts;
  end;
end;

procedure TAefosMCPPromptSet.SyncPrompts;
var
  LIdx: Integer;
  LItem: TAefosMCPPromptItem;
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
  for LIdx := 0 to FPrompts.Count - 1 do
  begin
    LItem := FPrompts[LIdx];
    LName := Trim(LItem.Name);
    // Prompts without both Template and OnGet are skipped (similar to a tool without OnExecute).
    if LItem.Enabled and (LName <> '') and
       ((LItem.Template <> '') or Assigned(LItem.OnGet)) then
    begin
      FServer.RegisterPrompt(TAefosMCPPromptItemAdapter.Create(Self, LItem));
      if FRegisteredNames.IndexOf(LName) < 0 then
        FRegisteredNames.Add(LName);
    end;
  end;
end;

end.
