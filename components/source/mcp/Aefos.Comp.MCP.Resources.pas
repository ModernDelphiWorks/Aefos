unit Aefos.Comp.MCP.Resources;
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
  TAefosMCPResourceSet = class;

  TAefosMCPUiOptions = class(TPersistent)
  private
    FConnectDomains: TStrings;
    FResourceDomains: TStrings;
    FFrameDomains: TStrings;
    FBaseUriDomains: TStrings;
    FPermissions: TAefosMCPUiPermissions;
    FDomain: string;
    FPrefersBorder: TAefosMCPUiPrefersBorder;
    procedure SetConnectDomains(const AValue: TStrings);
    procedure SetResourceDomains(const AValue: TStrings);
    procedure SetFrameDomains(const AValue: TStrings);
    procedure SetBaseUriDomains(const AValue: TStrings);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Assign(Source: TPersistent); override;
    function BuildUiMeta: TJSONObject;
  published
    property ConnectDomains: TStrings read FConnectDomains write SetConnectDomains;
    property ResourceDomains: TStrings read FResourceDomains write SetResourceDomains;
    property FrameDomains: TStrings read FFrameDomains write SetFrameDomains;
    property BaseUriDomains: TStrings read FBaseUriDomains write SetBaseUriDomains;
    property Permissions: TAefosMCPUiPermissions read FPermissions write FPermissions default [];
    property Domain: string read FDomain write FDomain;
    property PrefersBorder: TAefosMCPUiPrefersBorder read FPrefersBorder write FPrefersBorder default mubDefault;
  end;

  TAefosMCPResourceReadEvent = procedure(Sender: TObject;
    const AContext: IAefosMCPToolContext; var AContent: string) of object;

  TAefosMCPResourceReadContentEvent = procedure(Sender: TObject;
    const AUri: string; const AContext: IAefosMCPToolContext;
    var AResult: TAefosMCPResourceResult) of object;

  TAefosMCPResourceItem = class(TCollectionItem)
  private
    FUri: string;
    FName: string;
    FTitle: string;
    FDescription: string;
    FMimeType: string;
    FStaticContent: string;
    FFileName: string;
    FMaxFileBytes: Int64;
    FEnabled: Boolean;
    FRequiredScopes: string;
    FUi: TAefosMCPUiOptions;
    FOnRead: TAefosMCPResourceReadEvent;
    FOnReadContent: TAefosMCPResourceReadContentEvent;
    procedure SetUri(const AValue: string);
    procedure SetEnabled(AValue: Boolean);
    procedure SetUi(const AValue: TAefosMCPUiOptions);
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
  published
    property Uri: string read FUri write SetUri;
    property Name: string read FName write FName;
    property Title: string read FTitle write FTitle;
    property Description: string read FDescription write FDescription;
    property MimeType: string read FMimeType write FMimeType;
    property StaticContent: string read FStaticContent write FStaticContent;
    property FileName: string read FFileName write FFileName;
    property MaxFileBytes: Int64 read FMaxFileBytes write FMaxFileBytes default 16777216;
    property Enabled: Boolean read FEnabled write SetEnabled default True;
    property RequiredScopes: string read FRequiredScopes write FRequiredScopes;
    property Ui: TAefosMCPUiOptions read FUi write SetUi;
    property OnRead: TAefosMCPResourceReadEvent read FOnRead write FOnRead;
    property OnReadContent: TAefosMCPResourceReadContentEvent read FOnReadContent write FOnReadContent;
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
    FRegisteredTemplates: TList<string>;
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
    RequestUri: string;
    Context: IAefosMCPToolContext;
    ResResult: TAefosMCPResourceResult;
    HasError: Boolean;
    IsMCPError: Boolean;
    ErrorCode: Integer;
    ErrorMsg: string;
    procedure InvokeOnMainThread;
  end;

  TAefosMCPResourceItemAdapter = class(TInterfacedObject, IAefosMCPResource, IAefosMCPResourceEx, IAefosMCPScoped, IAefosMCPResourceUi)
  private
    FOwnerSet: TAefosMCPResourceSet;
    FItem: TAefosMCPResourceItem;
  public
    constructor Create(AOwnerSet: TAefosMCPResourceSet; AItem: TAefosMCPResourceItem);
    function GetUri: string;
    function GetName: string;
    function GetTitle: string;
    function GetDescription: string;
    function GetMimeType: string;
    function GetSize: Int64;
    function Read(const AContext: IAefosMCPToolContext): string;
    function ReadContent(const AUri: string; const AContext: IAefosMCPToolContext): TAefosMCPResourceResult;
    function GetRequiredScopes: string;
    function BuildUiMeta: TJSONObject;
  end;

  TAefosMCPResourceTemplateAdapter = class(TInterfacedObject, IAefosMCPResourceTemplate, IAefosMCPScoped)
  private
    FOwnerSet: TAefosMCPResourceSet;
    FItem: TAefosMCPResourceItem;
  public
    constructor Create(AOwnerSet: TAefosMCPResourceSet; AItem: TAefosMCPResourceItem);
    function GetUriTemplate: string;
    function GetName: string;
    function GetTitle: string;
    function GetDescription: string;
    function GetMimeType: string;
    function ReadContent(const AUri: string; const AContext: IAefosMCPToolContext): TAefosMCPResourceResult;
    function GetRequiredScopes: string;
  end;

function IsAbsoluteResourcePath(const APath: string): Boolean;
begin
  if Length(APath) >= 2 then
  begin
    if APath[2] = ':' then
      Exit(True);
    if ((APath[1] = '\') or (APath[1] = '/')) and ((APath[2] = '\') or (APath[2] = '/')) then
      Exit(True);
  end;
  Result := (Length(APath) >= 1) and ((APath[1] = '\') or (APath[1] = '/'));
end;

function ResolveResourceFilePath(const AFileName: string): string;
var
  LTrimmed: string;
  LExeDir: string;
begin
  LTrimmed := Trim(AFileName);
  if LTrimmed = '' then
    Exit('');
  if IsAbsoluteResourcePath(LTrimmed) then
    Result := LTrimmed
  else
  begin
    LExeDir := ExtractFilePath(ParamStr(0));
    if LExeDir <> '' then
      Result := IncludeTrailingPathDelimiter(LExeDir) + LTrimmed
    else
      Result := LTrimmed;
  end;
end;

function MimeTypeFromExtension(const AExt: string): string;
var
  LExt: string;
begin
  LExt := LowerCase(AExt);
  if LExt = '.txt' then
    Result := 'text/plain'
  else if LExt = '.json' then
    Result := 'application/json'
  else if LExt = '.xml' then
    Result := 'application/xml'
  else if LExt = '.csv' then
    Result := 'text/csv'
  else if (LExt = '.html') or (LExt = '.htm') then
    Result := 'text/html'
  else if LExt = '.md' then
    Result := 'text/markdown'
  else if LExt = '.pdf' then
    Result := 'application/pdf'
  else if LExt = '.png' then
    Result := 'image/png'
  else if (LExt = '.jpg') or (LExt = '.jpeg') then
    Result := 'image/jpeg'
  else if LExt = '.gif' then
    Result := 'image/gif'
  else if LExt = '.zip' then
    Result := 'application/zip'
  else
    Result := 'application/octet-stream';
end;

function IsTextMimeType(const AMime: string): Boolean;
begin
  Result := SameText(Copy(AMime, 1, 5), 'text/') or
            SameText(AMime, 'application/json') or
            SameText(AMime, 'application/xml');
end;

function ExecuteCarrierRead(AOwnerSet: TAefosMCPResourceSet;
  AItem: TAefosMCPResourceItem; const AUri: string;
  const AContext: IAefosMCPToolContext): TAefosMCPResourceResult;
var
  LCarrier: TResourceReadCarrier;
begin
  LCarrier := TResourceReadCarrier.Create;
  try
    LCarrier.OwnerSet := AOwnerSet;
    LCarrier.Item := AItem;
    LCarrier.RequestUri := AUri;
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

    Result := LCarrier.ResResult;
  finally
    LCarrier.Free;
  end;
end;

{ TResourceReadCarrier }

procedure TResourceReadCarrier.InvokeOnMainThread;
var
  LPath: string;
  LStream: TFileStream;
  LSize: Int64;
  LBytes: TBytes;
  LMime: string;
  LText: string;
  LHasBom: Boolean;
begin
  HasError := False;
  IsMCPError := False;
  ErrorCode := 0;
  ErrorMsg := '';
  ResResult.SetText(Item.StaticContent);
  try
    if Trim(Item.FileName) <> '' then
    begin
      LPath := ResolveResourceFilePath(Item.FileName);
      if not FileExists(LPath) then
        raise EAefosMCPError.Create(AEFOS_MCP_ERR_RESOURCE_NOT_FOUND,
          Format('Resource file not found: %s', [RequestUri]));

      LStream := nil;
      try
        LStream := TFileStream.Create(LPath, fmOpenRead or fmShareDenyNone);
        try
          LSize := LStream.Size;
          if (Item.MaxFileBytes >= 0) and (LSize > Item.MaxFileBytes) then
            raise EAefosMCPError.Create(AEFOS_MCP_ERR_INTERNAL,
              Format('Resource file too large: %s', [RequestUri]));

          SetLength(LBytes, LSize);
          if LSize > 0 then
            LStream.ReadBuffer(LBytes[0], LSize);
        finally
          LStream.Free;
        end;
      except
        on E: EAefosMCPError do
          raise;
        on E: Exception do
          raise EAefosMCPError.Create(AEFOS_MCP_ERR_INTERNAL,
            Format('Resource file could not be read: %s', [RequestUri]));
      end;

      if (Trim(Item.MimeType) <> '') and (not SameText(Trim(Item.MimeType), 'text/plain')) then
        LMime := Trim(Item.MimeType)
      else
        LMime := MimeTypeFromExtension(ExtractFileExt(LPath));

      if IsTextMimeType(LMime) and AefosMCPIsValidUtf8(LBytes) then
      begin
        LHasBom := (Length(LBytes) >= 3) and
                   (LBytes[0] = $EF) and (LBytes[1] = $BB) and (LBytes[2] = $BF);
        if LHasBom then
          LText := TEncoding.UTF8.GetString(LBytes, 3, Length(LBytes) - 3)
        else if Length(LBytes) > 0 then
          LText := TEncoding.UTF8.GetString(LBytes)
        else
          LText := '';
        ResResult.SetText(LText, LMime);
      end
      else
        ResResult.SetBytes(LBytes, LMime);
    end;

    if (not ResResult.IsBinary) and Assigned(Item.OnRead) then
    begin
      LText := ResResult.Text;
      Item.OnRead(OwnerSet, Context, LText);
      ResResult.Text := LText;
    end;

    if Assigned(Item.OnReadContent) then
      Item.OnReadContent(OwnerSet, RequestUri, Context, ResResult);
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

function TAefosMCPResourceItemAdapter.GetTitle: string;
begin
  Result := FItem.Title;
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

function TAefosMCPResourceItemAdapter.GetSize: Int64;
var
  LPath: string;
  LStream: TFileStream;
begin
  Result := -1;
  if Trim(FItem.FileName) = '' then
    Exit;
  LPath := ResolveResourceFilePath(FItem.FileName);
  if not FileExists(LPath) then
    Exit;
  try
    LStream := TFileStream.Create(LPath, fmOpenRead or fmShareDenyNone);
    try
      Result := LStream.Size;
    finally
      LStream.Free;
    end;
  except
    Result := -1;
  end;
end;

function TAefosMCPResourceItemAdapter.Read(const AContext: IAefosMCPToolContext): string;
var
  LRes: TAefosMCPResourceResult;
begin
  LRes := ReadContent(FItem.Uri, AContext);
  if LRes.IsBinary then
    Result := ''
  else
    Result := LRes.Text;
end;

function TAefosMCPResourceItemAdapter.ReadContent(const AUri: string;
  const AContext: IAefosMCPToolContext): TAefosMCPResourceResult;
begin
  Result := ExecuteCarrierRead(FOwnerSet, FItem, AUri, AContext);
end;

function TAefosMCPResourceItemAdapter.GetRequiredScopes: string;
begin
  Result := FItem.RequiredScopes;
end;

function TAefosMCPResourceItemAdapter.BuildUiMeta: TJSONObject;
begin
  Result := FItem.Ui.BuildUiMeta;
end;

{ TAefosMCPResourceTemplateAdapter }

constructor TAefosMCPResourceTemplateAdapter.Create(AOwnerSet: TAefosMCPResourceSet;
  AItem: TAefosMCPResourceItem);
begin
  inherited Create;
  FOwnerSet := AOwnerSet;
  FItem := AItem;
end;

function TAefosMCPResourceTemplateAdapter.GetUriTemplate: string;
begin
  Result := FItem.Uri;
end;

function TAefosMCPResourceTemplateAdapter.GetName: string;
begin
  if FItem.Name <> '' then
    Result := FItem.Name
  else
    Result := FItem.Uri;
end;

function TAefosMCPResourceTemplateAdapter.GetTitle: string;
begin
  Result := FItem.Title;
end;

function TAefosMCPResourceTemplateAdapter.GetDescription: string;
begin
  Result := FItem.Description;
end;

function TAefosMCPResourceTemplateAdapter.GetMimeType: string;
begin
  if FItem.MimeType <> '' then
    Result := FItem.MimeType
  else
    Result := 'text/plain';
end;

function TAefosMCPResourceTemplateAdapter.ReadContent(const AUri: string;
  const AContext: IAefosMCPToolContext): TAefosMCPResourceResult;
begin
  Result := ExecuteCarrierRead(FOwnerSet, FItem, AUri, AContext);
end;

function TAefosMCPResourceTemplateAdapter.GetRequiredScopes: string;
begin
  Result := FItem.RequiredScopes;
end;

{ TAefosMCPUiOptions }

procedure AssignStringList(const ADest, ASrc: TStrings);
begin
  if Assigned(ASrc) then
    ADest.Assign(ASrc)
  else
    ADest.Clear;
end;

procedure AddDomainsIfNonEmpty(const ACspObj: TJSONObject; const AKey: string;
  const ADomains: TStrings);
var
  LArr: TJSONArray;
  LIdx: Integer;
  LVal: string;
begin
  if (not Assigned(ADomains)) or (ADomains.Count = 0) then
    Exit;
  LArr := TJSONArray.Create;
  try
    for LIdx := 0 to ADomains.Count - 1 do
    begin
      LVal := Trim(ADomains[LIdx]);
      if LVal <> '' then
        LArr.Add(LVal);
    end;
    if LArr.Count > 0 then
    begin
      ACspObj.AddPair(AKey, LArr);
      LArr := nil;
    end;
  finally
    LArr.Free;
  end;
end;

constructor TAefosMCPUiOptions.Create;
begin
  inherited Create;
  FConnectDomains := TStringList.Create;
  FResourceDomains := TStringList.Create;
  FFrameDomains := TStringList.Create;
  FBaseUriDomains := TStringList.Create;
  FPermissions := [];
  FPrefersBorder := mubDefault;
end;

destructor TAefosMCPUiOptions.Destroy;
begin
  FreeAndNil(FBaseUriDomains);
  FreeAndNil(FFrameDomains);
  FreeAndNil(FResourceDomains);
  FreeAndNil(FConnectDomains);
  inherited Destroy;
end;

procedure TAefosMCPUiOptions.SetConnectDomains(const AValue: TStrings);
begin
  AssignStringList(FConnectDomains, AValue);
end;

procedure TAefosMCPUiOptions.SetResourceDomains(const AValue: TStrings);
begin
  AssignStringList(FResourceDomains, AValue);
end;

procedure TAefosMCPUiOptions.SetFrameDomains(const AValue: TStrings);
begin
  AssignStringList(FFrameDomains, AValue);
end;

procedure TAefosMCPUiOptions.SetBaseUriDomains(const AValue: TStrings);
begin
  AssignStringList(FBaseUriDomains, AValue);
end;

procedure TAefosMCPUiOptions.Assign(Source: TPersistent);
var
  LSrc: TAefosMCPUiOptions;
begin
  if Source is TAefosMCPUiOptions then
  begin
    LSrc := TAefosMCPUiOptions(Source);
    FConnectDomains.Assign(LSrc.ConnectDomains);
    FResourceDomains.Assign(LSrc.ResourceDomains);
    FFrameDomains.Assign(LSrc.FrameDomains);
    FBaseUriDomains.Assign(LSrc.BaseUriDomains);
    FPermissions := LSrc.Permissions;
    FDomain := LSrc.Domain;
    FPrefersBorder := LSrc.PrefersBorder;
  end
  else
    inherited Assign(Source);
end;

function TAefosMCPUiOptions.BuildUiMeta: TJSONObject;
var
  LCspObj: TJSONObject;
  LPermObj: TJSONObject;
  LDomain: string;
begin
  Result := TJSONObject.Create;
  try
    LCspObj := TJSONObject.Create;
    try
      AddDomainsIfNonEmpty(LCspObj, 'connectDomains', FConnectDomains);
      AddDomainsIfNonEmpty(LCspObj, 'resourceDomains', FResourceDomains);
      AddDomainsIfNonEmpty(LCspObj, 'frameDomains', FFrameDomains);
      AddDomainsIfNonEmpty(LCspObj, 'baseUriDomains', FBaseUriDomains);
      if LCspObj.Count > 0 then
      begin
        Result.AddPair('csp', LCspObj);
        LCspObj := nil;
      end;
    finally
      LCspObj.Free;
    end;

    LPermObj := TJSONObject.Create;
    try
      if mupCamera in FPermissions then
        LPermObj.AddPair('camera', TJSONObject.Create);
      if mupMicrophone in FPermissions then
        LPermObj.AddPair('microphone', TJSONObject.Create);
      if mupGeolocation in FPermissions then
        LPermObj.AddPair('geolocation', TJSONObject.Create);
      if mupClipboardWrite in FPermissions then
        LPermObj.AddPair('clipboardWrite', TJSONObject.Create);
      if LPermObj.Count > 0 then
      begin
        Result.AddPair('permissions', LPermObj);
        LPermObj := nil;
      end;
    finally
      LPermObj.Free;
    end;

    LDomain := Trim(FDomain);
    if LDomain <> '' then
      Result.AddPair('domain', LDomain);

    if FPrefersBorder = mubYes then
      Result.AddPair('prefersBorder', TJSONBool.Create(True))
    else if FPrefersBorder = mubNo then
      Result.AddPair('prefersBorder', TJSONBool.Create(False));

    if Result.Count = 0 then
      FreeAndNil(Result);
  except
    Result.Free;
    raise;
  end;
end;

{ TAefosMCPResourceItem }

constructor TAefosMCPResourceItem.Create(Collection: TCollection);
begin
  inherited Create(Collection);
  FMimeType := 'text/plain';
  FMaxFileBytes := 16777216;
  FEnabled := True;
  FUi := TAefosMCPUiOptions.Create;
end;

destructor TAefosMCPResourceItem.Destroy;
begin
  FreeAndNil(FUi);
  inherited Destroy;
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
    FTitle := LSrc.Title;
    FDescription := LSrc.Description;
    FMimeType := LSrc.MimeType;
    FStaticContent := LSrc.StaticContent;
    FFileName := LSrc.FileName;
    FMaxFileBytes := LSrc.MaxFileBytes;
    FEnabled := LSrc.Enabled;
    FRequiredScopes := LSrc.RequiredScopes;
    FUi.Assign(LSrc.Ui);
    FOnRead := LSrc.OnRead;
    FOnReadContent := LSrc.OnReadContent;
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

procedure TAefosMCPResourceItem.SetUi(const AValue: TAefosMCPUiOptions);
begin
  FUi.Assign(AValue);
  Changed(False);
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
  FRegisteredTemplates := TList<string>.Create;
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
  FreeAndNil(FRegisteredTemplates);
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
    if Assigned(FRegisteredTemplates) then
      FRegisteredTemplates.Clear;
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
  if Assigned(FRegisteredUris) then
  begin
    if Assigned(FServer) then
    begin
      for LIdx := 0 to FRegisteredUris.Count - 1 do
        FServer.UnregisterResource(FRegisteredUris[LIdx]);
    end;
    FRegisteredUris.Clear;
  end;
  if Assigned(FRegisteredTemplates) then
  begin
    if Assigned(FServer) then
    begin
      for LIdx := 0 to FRegisteredTemplates.Count - 1 do
        FServer.UnregisterResourceTemplate(FRegisteredTemplates[LIdx]);
    end;
    FRegisteredTemplates.Clear;
  end;
end;

procedure TAefosMCPResourceSet.SyncResources;
var
  LIdx: Integer;
  LItem: TAefosMCPResourceItem;
  LUri: string;
  LErr: string;
  LItemLabel: string;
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
      if SameText(Trim(LItem.MimeType), AEFOS_MCP_APP_MIME_TYPE) and
         (Copy(LUri, 1, 5) <> 'ui://') then
        raise EAefosMCPInvalidParams.CreateFmt(
          'MCP App resource "%s" with mimeType "%s" must have a URI starting with "ui://"',
          [LUri, AEFOS_MCP_APP_MIME_TYPE]);
      if Pos('{', LUri) > 0 then
      begin
        if not AefosMCPValidateUriTemplate(LUri, LErr) then
        begin
          LItemLabel := Trim(LItem.Name);
          if LItemLabel = '' then
            LItemLabel := LUri;
          raise EAefosMCPInvalidParams.CreateFmt(
            'Invalid URI template in resource "%s": %s', [LItemLabel, LErr]);
        end;
        if Trim(LItem.FileName) <> '' then
          raise EAefosMCPInvalidParams.CreateFmt(
            'Resource template "%s" cannot use FileName', [LUri]);
        if Assigned(LItem.OnReadContent) or Assigned(LItem.OnRead) then
        begin
          FServer.RegisterResourceTemplate(TAefosMCPResourceTemplateAdapter.Create(Self, LItem));
          FRegisteredTemplates.Add(LUri);
        end;
      end
      else
      begin
        FServer.RegisterResource(TAefosMCPResourceItemAdapter.Create(Self, LItem));
        FRegisteredUris.Add(LUri);
      end;
    end;
  end;
end;

end.
