unit Aefos.Comp.MCP.Resources;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  Generics.Collections,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Server;

type
  TAefosMCPResourceSet = class;

  TAefosMCPResourceReadEvent = procedure(Sender: TObject;
    const AContext: IAefosMCPToolContext; var AContent: string) of object;

  TAefosMCPResourceItem = class(TCollectionItem)
  private
    FUri: string;
    FName: string;
    FDescription: string;
    FMimeType: string;
    FStaticContent: string;
    FEnabled: Boolean;
    FOnRead: TAefosMCPResourceReadEvent;
    procedure SetUri(const AValue: string);
    procedure SetEnabled(AValue: Boolean);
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
    property Uri: string read FUri write SetUri;
    property Name: string read FName write FName;
    property Description: string read FDescription write FDescription;
    property MimeType: string read FMimeType write FMimeType;
    property StaticContent: string read FStaticContent write FStaticContent;
    property Enabled: Boolean read FEnabled write SetEnabled default True;
    property OnRead: TAefosMCPResourceReadEvent read FOnRead write FOnRead;
  end;

  TAefosMCPResourceCollection = class(TOwnedCollection)
  private
    function GetItem(Index: Integer): TAefosMCPResourceItem;
    procedure SetItem(Index: Integer; const AValue: TAefosMCPResourceItem);
  protected
    procedure Update(Item: TCollectionItem); override;
  public
    constructor Create(AOwner: TAefosMCPResourceSet);
    function Add: TAefosMCPResourceItem;
    function FindByUri(const AUri: string): TAefosMCPResourceItem;
    property Items[Index: Integer]: TAefosMCPResourceItem read GetItem write SetItem; default;
  end;

  TAefosMCPResourceSet = class(TComponent)
  private
    FServer: TAefosMCPServer;
    FResources: TAefosMCPResourceCollection;
    FRegisteredUris: TList<string>;
    procedure SetServer(const AValue: TAefosMCPServer);
    procedure SetResources(const AValue: TAefosMCPResourceCollection);
    procedure UnregisterAll;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Loaded; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SyncResources;
  published
    property Server: TAefosMCPServer read FServer write SetServer;
    property Resources: TAefosMCPResourceCollection read FResources write SetResources;
  end;

implementation

type
  TResourceReadCarrier = class
  public
    OwnerSet: TAefosMCPResourceSet;
    Item: TAefosMCPResourceItem;
    Context: IAefosMCPToolContext;
    Content: string;
    HasError: Boolean;
    IsMCPError: Boolean;
    ErrorCode: Integer;
    ErrorMsg: string;
    procedure InvokeOnMainThread;
  end;

  TAefosMCPResourceItemAdapter = class(TInterfacedObject, IAefosMCPResource)
  private
    FOwnerSet: TAefosMCPResourceSet;
    FItem: TAefosMCPResourceItem;
  public
    constructor Create(AOwnerSet: TAefosMCPResourceSet; AItem: TAefosMCPResourceItem);
    function GetUri: string;
    function GetName: string;
    function GetDescription: string;
    function GetMimeType: string;
    function Read(const AContext: IAefosMCPToolContext): string;
  end;

{ TResourceReadCarrier }

procedure TResourceReadCarrier.InvokeOnMainThread;
begin
  HasError := False;
  IsMCPError := False;
  ErrorCode := 0;
  ErrorMsg := '';
  Content := Item.StaticContent;
  try
    if Assigned(Item.OnRead) then
      Item.OnRead(OwnerSet, Context, Content);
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

{ TAefosMCPResourceItemAdapter }

constructor TAefosMCPResourceItemAdapter.Create(AOwnerSet: TAefosMCPResourceSet;
  AItem: TAefosMCPResourceItem);
begin
  inherited Create;
  FOwnerSet := AOwnerSet;
  FItem := AItem;
end;

function TAefosMCPResourceItemAdapter.GetUri: string;
begin
  Result := FItem.Uri;
end;

function TAefosMCPResourceItemAdapter.GetName: string;
begin
  if FItem.Name <> '' then
    Result := FItem.Name
  else
    Result := FItem.Uri;
end;

function TAefosMCPResourceItemAdapter.GetDescription: string;
begin
  Result := FItem.Description;
end;

function TAefosMCPResourceItemAdapter.GetMimeType: string;
begin
  if FItem.MimeType <> '' then
    Result := FItem.MimeType
  else
    Result := 'text/plain';
end;

function TAefosMCPResourceItemAdapter.Read(const AContext: IAefosMCPToolContext): string;
var
  LCarrier: TResourceReadCarrier;
begin
  LCarrier := TResourceReadCarrier.Create;
  try
    LCarrier.OwnerSet := FOwnerSet;
    LCarrier.Item := FItem;
    LCarrier.Context := AContext;

    if Assigned(AContext) then
      AContext.MarshalToMainThread(LCarrier.InvokeOnMainThread)
    else
      LCarrier.InvokeOnMainThread;

    if LCarrier.HasError then
    begin
      if LCarrier.IsMCPError then
        raise EAefosMCPError.Create(LCarrier.ErrorCode, LCarrier.ErrorMsg)
      else
        raise Exception.Create(LCarrier.ErrorMsg);
    end;

    Result := LCarrier.Content;
  finally
    LCarrier.Free;
  end;
end;

{ TAefosMCPResourceItem }

constructor TAefosMCPResourceItem.Create(Collection: TCollection);
begin
  inherited Create(Collection);
  FMimeType := 'text/plain';
  FEnabled := True;
end;

procedure TAefosMCPResourceItem.Assign(Source: TPersistent);
var
  LSrc: TAefosMCPResourceItem;
begin
  if Source is TAefosMCPResourceItem then
  begin
    LSrc := TAefosMCPResourceItem(Source);
    FUri := LSrc.Uri;
    FName := LSrc.Name;
    FDescription := LSrc.Description;
    FMimeType := LSrc.MimeType;
    FStaticContent := LSrc.StaticContent;
    FEnabled := LSrc.Enabled;
    FOnRead := LSrc.OnRead;
    Changed(False);
  end
  else
    inherited Assign(Source);
end;

{$IFDEF FPC}
function TAefosMCPResourceItem.GetDisplayName: AnsiString;
{$ELSE}
function TAefosMCPResourceItem.GetDisplayName: string;
{$ENDIF}
begin
  if FName <> '' then
    Result := FName
  else if FUri <> '' then
    Result := FUri
  else
    Result := inherited GetDisplayName;
end;

procedure TAefosMCPResourceItem.SetUri(const AValue: string);
begin
  if FUri <> AValue then
  begin
    FUri := AValue;
    Changed(False);
  end;
end;

procedure TAefosMCPResourceItem.SetEnabled(AValue: Boolean);
begin
  if FEnabled <> AValue then
  begin
    FEnabled := AValue;
    Changed(False);
  end;
end;

{ TAefosMCPResourceCollection }

constructor TAefosMCPResourceCollection.Create(AOwner: TAefosMCPResourceSet);
begin
  inherited Create(AOwner, TAefosMCPResourceItem);
end;

function TAefosMCPResourceCollection.Add: TAefosMCPResourceItem;
begin
  Result := TAefosMCPResourceItem(inherited Add);
end;

function TAefosMCPResourceCollection.FindByUri(const AUri: string): TAefosMCPResourceItem;
var
  LIdx: Integer;
begin
  Result := nil;
  for LIdx := 0 to Count - 1 do
  begin
    if SameText(Items[LIdx].Uri, AUri) then
      Exit(Items[LIdx]);
  end;
end;

function TAefosMCPResourceCollection.GetItem(Index: Integer): TAefosMCPResourceItem;
begin
  Result := TAefosMCPResourceItem(inherited GetItem(Index));
end;

procedure TAefosMCPResourceCollection.SetItem(Index: Integer;
  const AValue: TAefosMCPResourceItem);
begin
  inherited SetItem(Index, AValue);
end;

procedure TAefosMCPResourceCollection.Update(Item: TCollectionItem);
var
  LOwner: TPersistent;
begin
  inherited Update(Item);
  LOwner := GetOwner;
  if LOwner is TAefosMCPResourceSet then
    TAefosMCPResourceSet(LOwner).SyncResources;
end;

{ TAefosMCPResourceSet }

constructor TAefosMCPResourceSet.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FResources := TAefosMCPResourceCollection.Create(Self);
  FRegisteredUris := TList<string>.Create;
end;

destructor TAefosMCPResourceSet.Destroy;
begin
  UnregisterAll;
  if Assigned(FServer) then
  begin
    FServer.RemoveFreeNotification(Self);
    FServer := nil;
  end;
  FreeAndNil(FResources);
  FreeAndNil(FRegisteredUris);
  inherited Destroy;
end;

procedure TAefosMCPResourceSet.Loaded;
begin
  inherited Loaded;
  SyncResources;
end;

procedure TAefosMCPResourceSet.Notification(AComponent: TComponent;
  Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FServer) then
  begin
    if Assigned(FRegisteredUris) then
      FRegisteredUris.Clear;
    FServer := nil;
  end;
end;

procedure TAefosMCPResourceSet.SetServer(const AValue: TAefosMCPServer);
begin
  if FServer = AValue then
    Exit;
  UnregisterAll;
  if Assigned(FServer) then
    FServer.RemoveFreeNotification(Self);
  FServer := AValue;
  if Assigned(FServer) then
    FServer.FreeNotification(Self);
  SyncResources;
end;

procedure TAefosMCPResourceSet.SetResources(const AValue: TAefosMCPResourceCollection);
begin
  FResources.Assign(AValue);
  SyncResources;
end;

procedure TAefosMCPResourceSet.UnregisterAll;
var
  LIdx: Integer;
begin
  if not Assigned(FRegisteredUris) then
    Exit;
  if Assigned(FServer) then
  begin
    for LIdx := 0 to FRegisteredUris.Count - 1 do
      FServer.UnregisterResource(FRegisteredUris[LIdx]);
  end;
  FRegisteredUris.Clear;
end;

procedure TAefosMCPResourceSet.SyncResources;
var
  LIdx: Integer;
  LItem: TAefosMCPResourceItem;
  LUri: string;
begin
  if csLoading in ComponentState then
    Exit;
  if csDesigning in ComponentState then
    Exit;
  if not Assigned(FServer) then
    Exit;

  UnregisterAll;
  for LIdx := 0 to FResources.Count - 1 do
  begin
    LItem := FResources[LIdx];
    LUri := Trim(LItem.Uri);
    if LItem.Enabled and (LUri <> '') then
    begin
      FServer.RegisterResource(TAefosMCPResourceItemAdapter.Create(Self, LItem));
      FRegisteredUris.Add(LUri);
    end;
  end;
end;

end.
