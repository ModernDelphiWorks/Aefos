unit Aefos.Comp.MCP.Fluent;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types;

type
  IAefosMCPToolBuilder = interface;
  IAefosMCPParamBuilder = interface;

  EAefosMCPFluentError = Aefos.Comp.MCP.Types.EAefosMCPFluentError;
  EAefosMCPDuplicateTool = Aefos.Comp.MCP.Types.EAefosMCPDuplicateTool;
  EAefosMCPInvalidToolName = Aefos.Comp.MCP.Types.EAefosMCPInvalidToolName;
  EAefosMCPMissingHandler = Aefos.Comp.MCP.Types.EAefosMCPMissingHandler;

  IAefosMCPToolBuilder = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4010}']
    function Add(const AName: string; const ADescription: string = ''): IAefosMCPToolBuilder;
    function Param(const AName: string; const ADescription: string = ''): IAefosMCPParamBuilder;
    function Risk(ARiskLevel: TAefosMCPRiskLevel): IAefosMCPToolBuilder;
    function Guard(const AGuard: IAefosMCPToolGuard): IAefosMCPToolBuilder; overload;
    function Guard(const AName, AInstruction: string;
      const AOnCheck: TAefosMCPGuardCheckEvent;
      const ARecoveryHint: string = '';
      const ASuggestedTool: string = ''): IAefosMCPToolBuilder; overload;
    function Enabled(AEnabled: Boolean = True): IAefosMCPToolBuilder;
    function Execute(AHandler: TAefosMCPToolExecuteEvent): IAefosMCPToolBuilder;
    function Validate: IAefosMCPToolBuilder;
    function ToolItem: TCollectionItem;
    function ToolSet: TComponent;
    function Title(const ATitle: string): IAefosMCPToolBuilder;
    function Idempotent(AIdempotent: Boolean = True): IAefosMCPToolBuilder;
    function OpenWorld(AOpenWorld: Boolean = True): IAefosMCPToolBuilder;
    function Output(const AName: string; const ADescription: string = ''): IAefosMCPParamBuilder;
    function Scopes(const AScopes: string): IAefosMCPToolBuilder;
    function Ui(const AResourceUri: string): IAefosMCPToolBuilder;
    function UiVisibility(AVisibility: TAefosMCPUiVisibility): IAefosMCPToolBuilder;
    function Cache(ASeconds: Integer): IAefosMCPToolBuilder;
  end;

  IAefosMCPParamBuilder = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4011}']
    function AsString: IAefosMCPParamBuilder;
    function AsInteger: IAefosMCPParamBuilder;
    function AsInt64: IAefosMCPParamBuilder;
    function AsFloat: IAefosMCPParamBuilder;
    function AsNumber: IAefosMCPParamBuilder;
    function AsBoolean: IAefosMCPParamBuilder;
    function AsDate: IAefosMCPParamBuilder;
    function AsDateTime: IAefosMCPParamBuilder;
    function AsObject: IAefosMCPParamBuilder;
    function AsArray: IAefosMCPParamBuilder;

    function Required: IAefosMCPParamBuilder; overload;
    function Required(ARequired: Boolean): IAefosMCPParamBuilder; overload;
    function Optional: IAefosMCPParamBuilder;
    function Desc(const ADescription: string): IAefosMCPParamBuilder;
    function Description(const ADescription: string): IAefosMCPParamBuilder;
    function DefaultValue(const AValue: string): IAefosMCPParamBuilder;

    function Param(const AName: string; const ADescription: string = ''): IAefosMCPParamBuilder;
    function Risk(ARiskLevel: TAefosMCPRiskLevel): IAefosMCPToolBuilder;
    function Guard(const AGuard: IAefosMCPToolGuard): IAefosMCPToolBuilder; overload;
    function Guard(const AName, AInstruction: string;
      const AOnCheck: TAefosMCPGuardCheckEvent;
      const ARecoveryHint: string = '';
      const ASuggestedTool: string = ''): IAefosMCPToolBuilder; overload;
    function Enabled(AEnabled: Boolean = True): IAefosMCPToolBuilder;
    function Execute(AHandler: TAefosMCPToolExecuteEvent): IAefosMCPToolBuilder;
    function Add(const AName: string; const ADescription: string = ''): IAefosMCPToolBuilder;
    function Tool: IAefosMCPToolBuilder;
    function ParamItem: TCollectionItem;
    function Title(const ATitle: string): IAefosMCPToolBuilder;
    function Idempotent(AIdempotent: Boolean = True): IAefosMCPToolBuilder;
    function OpenWorld(AOpenWorld: Boolean = True): IAefosMCPToolBuilder;
    function Output(const AName: string; const ADescription: string = ''): IAefosMCPParamBuilder;
    function Enum(const AValues: array of string): IAefosMCPParamBuilder;
    function ArrayOf(AItemType: TAefosMCPParamType): IAefosMCPParamBuilder;
    function Field(const AName: string; const ADescription: string = ''): IAefosMCPParamBuilder;
    function EndObject: IAefosMCPParamBuilder;
    function Ui(const AResourceUri: string): IAefosMCPToolBuilder;
    function UiVisibility(AVisibility: TAefosMCPUiVisibility): IAefosMCPToolBuilder;
    function Cache(ASeconds: Integer): IAefosMCPToolBuilder;
  end;

function CreateMCPFluent(AToolSet: TComponent): IAefosMCPToolBuilder;
function IsValidMCPToolName(const AName: string): Boolean;

implementation

uses
  Aefos.Comp.MCP.ToolSet,
  Aefos.Comp.MCP.Guards;

function IsValidMCPToolName(const AName: string): Boolean;
var
  LIdx: Integer;
  LChar: Char;
begin
  if (Length(AName) < 1) or (Length(AName) > 64) then
    Exit(False);
  for LIdx := 1 to Length(AName) do
  begin
    LChar := AName[LIdx];
    case LChar of
      'a'..'z', 'A'..'Z', '0'..'9', '_', '-':
        { valid };
    else
      Exit(False);
    end;
  end;
  Result := True;
end;

type
  TAefosMCPToolBuilder = class(TInterfacedObject, IAefosMCPToolBuilder)
  private
    FToolSet: TAefosMCPToolSet;
    FCurrentTool: TAefosMCPToolItem;
  public
    constructor Create(AToolSet: TAefosMCPToolSet);
    destructor Destroy; override;
    function Add(const AName: string; const ADescription: string = ''): IAefosMCPToolBuilder;
    function Param(const AName: string; const ADescription: string = ''): IAefosMCPParamBuilder;
    function Risk(ARiskLevel: TAefosMCPRiskLevel): IAefosMCPToolBuilder;
    function Guard(const AGuard: IAefosMCPToolGuard): IAefosMCPToolBuilder; overload;
    function Guard(const AName, AInstruction: string;
      const AOnCheck: TAefosMCPGuardCheckEvent;
      const ARecoveryHint: string = '';
      const ASuggestedTool: string = ''): IAefosMCPToolBuilder; overload;
    function Enabled(AEnabled: Boolean = True): IAefosMCPToolBuilder;
    function Execute(AHandler: TAefosMCPToolExecuteEvent): IAefosMCPToolBuilder;
    function Validate: IAefosMCPToolBuilder;
    function ToolItem: TCollectionItem;
    function ToolSet: TComponent;
    function Title(const ATitle: string): IAefosMCPToolBuilder;
    function Idempotent(AIdempotent: Boolean = True): IAefosMCPToolBuilder;
    function OpenWorld(AOpenWorld: Boolean = True): IAefosMCPToolBuilder;
    function Output(const AName: string; const ADescription: string = ''): IAefosMCPParamBuilder;
    function Scopes(const AScopes: string): IAefosMCPToolBuilder;
    function Ui(const AResourceUri: string): IAefosMCPToolBuilder;
    function UiVisibility(AVisibility: TAefosMCPUiVisibility): IAefosMCPToolBuilder;
    function Cache(ASeconds: Integer): IAefosMCPToolBuilder;
  end;

  TAefosMCPParamBuilder = class(TInterfacedObject, IAefosMCPParamBuilder)
  private
    FToolBuilder: IAefosMCPToolBuilder;
    FParentBuilder: IAefosMCPParamBuilder;
    FParamItem: TAefosMCPParamItem;
  public
    constructor Create(const AToolBuilder: IAefosMCPToolBuilder;
      AParamItem: TAefosMCPParamItem;
      const AParentBuilder: IAefosMCPParamBuilder = nil);
    function AsString: IAefosMCPParamBuilder;
    function AsInteger: IAefosMCPParamBuilder;
    function AsInt64: IAefosMCPParamBuilder;
    function AsFloat: IAefosMCPParamBuilder;
    function AsNumber: IAefosMCPParamBuilder;
    function AsBoolean: IAefosMCPParamBuilder;
    function AsDate: IAefosMCPParamBuilder;
    function AsDateTime: IAefosMCPParamBuilder;
    function AsObject: IAefosMCPParamBuilder;
    function AsArray: IAefosMCPParamBuilder;

    function Required: IAefosMCPParamBuilder; overload;
    function Required(ARequired: Boolean): IAefosMCPParamBuilder; overload;
    function Optional: IAefosMCPParamBuilder;
    function Desc(const ADescription: string): IAefosMCPParamBuilder;
    function Description(const ADescription: string): IAefosMCPParamBuilder;
    function DefaultValue(const AValue: string): IAefosMCPParamBuilder;

    function Param(const AName: string; const ADescription: string = ''): IAefosMCPParamBuilder;
    function Risk(ARiskLevel: TAefosMCPRiskLevel): IAefosMCPToolBuilder;
    function Guard(const AGuard: IAefosMCPToolGuard): IAefosMCPToolBuilder; overload;
    function Guard(const AName, AInstruction: string;
      const AOnCheck: TAefosMCPGuardCheckEvent;
      const ARecoveryHint: string = '';
      const ASuggestedTool: string = ''): IAefosMCPToolBuilder; overload;
    function Enabled(AEnabled: Boolean = True): IAefosMCPToolBuilder;
    function Execute(AHandler: TAefosMCPToolExecuteEvent): IAefosMCPToolBuilder;
    function Add(const AName: string; const ADescription: string = ''): IAefosMCPToolBuilder;
    function Tool: IAefosMCPToolBuilder;
    function ParamItem: TCollectionItem;
    function Title(const ATitle: string): IAefosMCPToolBuilder;
    function Idempotent(AIdempotent: Boolean = True): IAefosMCPToolBuilder;
    function OpenWorld(AOpenWorld: Boolean = True): IAefosMCPToolBuilder;
    function Output(const AName: string; const ADescription: string = ''): IAefosMCPParamBuilder;
    function Enum(const AValues: array of string): IAefosMCPParamBuilder;
    function ArrayOf(AItemType: TAefosMCPParamType): IAefosMCPParamBuilder;
    function Field(const AName: string; const ADescription: string = ''): IAefosMCPParamBuilder;
    function EndObject: IAefosMCPParamBuilder;
    function Ui(const AResourceUri: string): IAefosMCPToolBuilder;
    function UiVisibility(AVisibility: TAefosMCPUiVisibility): IAefosMCPToolBuilder;
    function Cache(ASeconds: Integer): IAefosMCPToolBuilder;
  end;

{ TAefosMCPToolBuilder }

constructor TAefosMCPToolBuilder.Create(AToolSet: TAefosMCPToolSet);
begin
  inherited Create;
  FToolSet := AToolSet;
  FCurrentTool := nil;
end;

destructor TAefosMCPToolBuilder.Destroy;
begin
  inherited Destroy;
end;

function TAefosMCPToolBuilder.Add(const AName, ADescription: string): IAefosMCPToolBuilder;
begin
  if Assigned(FCurrentTool) and FCurrentTool.Enabled and (not Assigned(FCurrentTool.OnExecute)) then
    raise EAefosMCPMissingHandler.Create(FCurrentTool.Name);

  if not IsValidMCPToolName(AName) then
    raise EAefosMCPInvalidToolName.Create(AName);

  if FToolSet.Tools.FindByName(AName) <> nil then
    raise EAefosMCPDuplicateTool.Create(AName);

  FToolSet.BeginUpdate;
  try
    FCurrentTool := FToolSet.Tools.Add;
    FCurrentTool.Name := AName;
    FCurrentTool.Description := ADescription;
    FCurrentTool.Enabled := True;
    FCurrentTool.Fluent := True;
  finally
    FToolSet.EndUpdate;
  end;
  Result := Self;
end;

function TAefosMCPToolBuilder.Param(const AName, ADescription: string): IAefosMCPParamBuilder;
var
  LParam: TAefosMCPParamItem;
begin
  if not Assigned(FCurrentTool) then
    raise EAefosMCPFluentError.Create('Cannot add parameter: no tool has been added yet. Call Add first.');
  LParam := FCurrentTool.Params.Add;
  LParam.Name := AName;
  LParam.Description := ADescription;
  LParam.ParamType := mptString;
  LParam.Required := True;
  Result := TAefosMCPParamBuilder.Create(Self, LParam);
end;

function TAefosMCPToolBuilder.Scopes(const AScopes: string): IAefosMCPToolBuilder;
begin
  if not Assigned(FCurrentTool) then
    raise EAefosMCPFluentError.Create('Cannot set Scopes: no tool has been added yet. Call Add first.');
  FCurrentTool.RequiredScopes := AScopes;
  Result := Self;
end;

function TAefosMCPToolBuilder.Ui(const AResourceUri: string): IAefosMCPToolBuilder;
var
  LUri: string;
begin
  if not Assigned(FCurrentTool) then
    raise EAefosMCPFluentError.Create('Cannot set Ui: no tool has been added yet. Call Add first.');
  LUri := Trim(AResourceUri);
  if Copy(LUri, 1, 5) <> 'ui://' then
    raise EAefosMCPFluentError.CreateFmt(
      'UI resource URI "%s" must start with "ui://"', [AResourceUri]);
  FCurrentTool.UiResourceUri := LUri;
  Result := Self;
end;

function TAefosMCPToolBuilder.UiVisibility(AVisibility: TAefosMCPUiVisibility): IAefosMCPToolBuilder;
begin
  if not Assigned(FCurrentTool) then
    raise EAefosMCPFluentError.Create('Cannot set UiVisibility: no tool has been added yet. Call Add first.');
  if AVisibility = [] then
    raise EAefosMCPFluentError.Create('UI visibility cannot be empty');
  FCurrentTool.UiVisibility := AVisibility;
  Result := Self;
end;

function TAefosMCPToolBuilder.Cache(ASeconds: Integer): IAefosMCPToolBuilder;
begin
  if not Assigned(FCurrentTool) then
    raise EAefosMCPFluentError.Create('Cannot set Cache: no tool has been added yet. Call Add first.');
  if ASeconds <= 0 then
    raise EAefosMCPFluentError.CreateFmt(
      'Cache TTL must be greater than 0 seconds (got %d)', [ASeconds]);
  FCurrentTool.CacheTtlSeconds := ASeconds;
  Result := Self;
end;

function TAefosMCPToolBuilder.Risk(ARiskLevel: TAefosMCPRiskLevel): IAefosMCPToolBuilder;
begin
  if not Assigned(FCurrentTool) then
    raise EAefosMCPFluentError.Create('Cannot set Risk: no tool has been added yet. Call Add first.');
  FCurrentTool.RiskLevel := ARiskLevel;
  Result := Self;
end;

function TAefosMCPToolBuilder.Guard(const AGuard: IAefosMCPToolGuard): IAefosMCPToolBuilder;
begin
  if not Assigned(FCurrentTool) then
    raise EAefosMCPFluentError.Create('Cannot add guard: no tool has been added yet. Call Add first.');
  if Assigned(AGuard) then
    FToolSet.AddGuard(AGuard);
  Result := Self;
end;

function TAefosMCPToolBuilder.Guard(const AName, AInstruction: string;
  const AOnCheck: TAefosMCPGuardCheckEvent;
  const ARecoveryHint, ASuggestedTool: string): IAefosMCPToolBuilder;
var
  LGuard: IAefosMCPToolGuard;
begin
  if not Assigned(FCurrentTool) then
    raise EAefosMCPFluentError.Create('Cannot add guard: no tool has been added yet. Call Add first.');
  LGuard := TAefosMCPStateGuard.Create(FToolSet, AName, FCurrentTool.Name,
    AInstruction, AOnCheck, ARecoveryHint, ASuggestedTool);
  FToolSet.AddGuard(LGuard);
  Result := Self;
end;

function TAefosMCPToolBuilder.Enabled(AEnabled: Boolean): IAefosMCPToolBuilder;
begin
  if not Assigned(FCurrentTool) then
    raise EAefosMCPFluentError.Create('Cannot set Enabled: no tool has been added yet. Call Add first.');
  FCurrentTool.Enabled := AEnabled;
  Result := Self;
end;

function TAefosMCPToolBuilder.Execute(AHandler: TAefosMCPToolExecuteEvent): IAefosMCPToolBuilder;
begin
  if not Assigned(FCurrentTool) then
    raise EAefosMCPFluentError.Create('Cannot set Execute handler: no tool has been added yet. Call Add first.');
  if not Assigned(AHandler) then
    raise EAefosMCPMissingHandler.Create(FCurrentTool.Name);
  FCurrentTool.OnExecute := AHandler;
  FToolSet.SyncTools;
  Result := Self;
end;

function TAefosMCPToolBuilder.Validate: IAefosMCPToolBuilder;
begin
  if Assigned(FCurrentTool) and FCurrentTool.Enabled and (not Assigned(FCurrentTool.OnExecute)) then
    raise EAefosMCPMissingHandler.Create(FCurrentTool.Name);
  Result := Self;
end;

function TAefosMCPToolBuilder.ToolItem: TCollectionItem;
begin
  Result := FCurrentTool;
end;

function TAefosMCPToolBuilder.ToolSet: TComponent;
begin
  Result := FToolSet;
end;

function TAefosMCPToolBuilder.Title(const ATitle: string): IAefosMCPToolBuilder;
begin
  if not Assigned(FCurrentTool) then
    raise EAefosMCPFluentError.Create('Cannot set Title: no tool has been added yet. Call Add first.');
  FCurrentTool.Title := ATitle;
  Result := Self;
end;

function TAefosMCPToolBuilder.Idempotent(AIdempotent: Boolean): IAefosMCPToolBuilder;
begin
  if not Assigned(FCurrentTool) then
    raise EAefosMCPFluentError.Create('Cannot set Idempotent: no tool has been added yet. Call Add first.');
  FCurrentTool.Idempotent := AIdempotent;
  Result := Self;
end;

function TAefosMCPToolBuilder.OpenWorld(AOpenWorld: Boolean): IAefosMCPToolBuilder;
begin
  if not Assigned(FCurrentTool) then
    raise EAefosMCPFluentError.Create('Cannot set OpenWorld: no tool has been added yet. Call Add first.');
  FCurrentTool.OpenWorld := AOpenWorld;
  Result := Self;
end;

function TAefosMCPToolBuilder.Output(const AName, ADescription: string): IAefosMCPParamBuilder;
var
  LParam: TAefosMCPParamItem;
begin
  if not Assigned(FCurrentTool) then
    raise EAefosMCPFluentError.Create('Cannot add output field: no tool has been added yet. Call Add first.');
  LParam := FCurrentTool.OutputParams.Add;
  LParam.Name := AName;
  LParam.Description := ADescription;
  LParam.ParamType := mptString;
  LParam.Required := True;
  Result := TAefosMCPParamBuilder.Create(Self, LParam);
end;

{ TAefosMCPParamBuilder }

constructor TAefosMCPParamBuilder.Create(const AToolBuilder: IAefosMCPToolBuilder;
  AParamItem: TAefosMCPParamItem; const AParentBuilder: IAefosMCPParamBuilder);
begin
  inherited Create;
  FToolBuilder := AToolBuilder;
  FParentBuilder := AParentBuilder;
  FParamItem := AParamItem;
end;

function TAefosMCPParamBuilder.AsString: IAefosMCPParamBuilder;
begin
  FParamItem.ParamType := mptString;
  Result := Self;
end;

function TAefosMCPParamBuilder.AsInteger: IAefosMCPParamBuilder;
begin
  FParamItem.ParamType := mptInteger;
  Result := Self;
end;

function TAefosMCPParamBuilder.AsInt64: IAefosMCPParamBuilder;
begin
  FParamItem.ParamType := mptInteger;
  Result := Self;
end;

function TAefosMCPParamBuilder.AsFloat: IAefosMCPParamBuilder;
begin
  FParamItem.ParamType := mptNumber;
  Result := Self;
end;

function TAefosMCPParamBuilder.AsNumber: IAefosMCPParamBuilder;
begin
  FParamItem.ParamType := mptNumber;
  Result := Self;
end;

function TAefosMCPParamBuilder.AsBoolean: IAefosMCPParamBuilder;
begin
  FParamItem.ParamType := mptBoolean;
  Result := Self;
end;

function TAefosMCPParamBuilder.AsDate: IAefosMCPParamBuilder;
begin
  FParamItem.ParamType := mptDate;
  Result := Self;
end;

function TAefosMCPParamBuilder.AsDateTime: IAefosMCPParamBuilder;
begin
  FParamItem.ParamType := mptDateTime;
  Result := Self;
end;

function TAefosMCPParamBuilder.AsObject: IAefosMCPParamBuilder;
begin
  FParamItem.ParamType := mptObject;
  Result := Self;
end;

function TAefosMCPParamBuilder.AsArray: IAefosMCPParamBuilder;
begin
  FParamItem.ParamType := mptArray;
  Result := Self;
end;

function TAefosMCPParamBuilder.Required: IAefosMCPParamBuilder;
begin
  FParamItem.Required := True;
  Result := Self;
end;

function TAefosMCPParamBuilder.Required(ARequired: Boolean): IAefosMCPParamBuilder;
begin
  FParamItem.Required := ARequired;
  Result := Self;
end;

function TAefosMCPParamBuilder.Optional: IAefosMCPParamBuilder;
begin
  FParamItem.Required := False;
  Result := Self;
end;

function TAefosMCPParamBuilder.Desc(const ADescription: string): IAefosMCPParamBuilder;
begin
  FParamItem.Description := ADescription;
  Result := Self;
end;

function TAefosMCPParamBuilder.Description(const ADescription: string): IAefosMCPParamBuilder;
begin
  FParamItem.Description := ADescription;
  Result := Self;
end;

function TAefosMCPParamBuilder.DefaultValue(const AValue: string): IAefosMCPParamBuilder;
var
  LDefaultVal: TJSONValue;
begin
  if AValue <> '' then
  begin
    LDefaultVal := AefosMCPParseDefaultJson(FParamItem.Name, FParamItem.ParamType,
      FParamItem.ItemType, AValue, FParamItem.EnumValues);
    LDefaultVal.Free;
  end;
  FParamItem.DefaultValue := AValue;
  Result := Self;
end;

function TAefosMCPParamBuilder.Param(const AName, ADescription: string): IAefosMCPParamBuilder;
begin
  Result := FToolBuilder.Param(AName, ADescription);
end;

function TAefosMCPParamBuilder.Risk(ARiskLevel: TAefosMCPRiskLevel): IAefosMCPToolBuilder;
begin
  Result := FToolBuilder.Risk(ARiskLevel);
end;

function TAefosMCPParamBuilder.Guard(const AGuard: IAefosMCPToolGuard): IAefosMCPToolBuilder;
begin
  Result := FToolBuilder.Guard(AGuard);
end;

function TAefosMCPParamBuilder.Guard(const AName, AInstruction: string;
  const AOnCheck: TAefosMCPGuardCheckEvent;
  const ARecoveryHint, ASuggestedTool: string): IAefosMCPToolBuilder;
begin
  Result := FToolBuilder.Guard(AName, AInstruction, AOnCheck, ARecoveryHint, ASuggestedTool);
end;

function TAefosMCPParamBuilder.Enabled(AEnabled: Boolean): IAefosMCPToolBuilder;
begin
  Result := FToolBuilder.Enabled(AEnabled);
end;

function TAefosMCPParamBuilder.Execute(AHandler: TAefosMCPToolExecuteEvent): IAefosMCPToolBuilder;
begin
  Result := FToolBuilder.Execute(AHandler);
end;

function TAefosMCPParamBuilder.Add(const AName, ADescription: string): IAefosMCPToolBuilder;
begin
  Result := FToolBuilder.Add(AName, ADescription);
end;

function TAefosMCPParamBuilder.Tool: IAefosMCPToolBuilder;
begin
  Result := FToolBuilder;
end;

function TAefosMCPParamBuilder.ParamItem: TCollectionItem;
begin
  Result := FParamItem;
end;

function TAefosMCPParamBuilder.Title(const ATitle: string): IAefosMCPToolBuilder;
begin
  Result := FToolBuilder.Title(ATitle);
end;

function TAefosMCPParamBuilder.Idempotent(AIdempotent: Boolean): IAefosMCPToolBuilder;
begin
  Result := FToolBuilder.Idempotent(AIdempotent);
end;

function TAefosMCPParamBuilder.OpenWorld(AOpenWorld: Boolean): IAefosMCPToolBuilder;
begin
  Result := FToolBuilder.OpenWorld(AOpenWorld);
end;

function TAefosMCPParamBuilder.Output(const AName, ADescription: string): IAefosMCPParamBuilder;
begin
  Result := FToolBuilder.Output(AName, ADescription);
end;

function TAefosMCPParamBuilder.Enum(const AValues: array of string): IAefosMCPParamBuilder;
var
  LList: TStringList;
  LIdx: Integer;
  LEffectiveType: TAefosMCPParamType;
  LEnumArr: TJSONArray;
  LDefaultVal: TJSONValue;
begin
  LList := TStringList.Create;
  try
    for LIdx := Low(AValues) to High(AValues) do
      LList.Add(AValues[LIdx]);

    if FParamItem.ParamType = mptArray then
      LEffectiveType := FParamItem.ItemType
    else
      LEffectiveType := FParamItem.ParamType;

    LEnumArr := AefosMCPBuildEnumArray(FParamItem.Name, LEffectiveType, LList);
    LEnumArr.Free;

    if FParamItem.DefaultValue <> '' then
    begin
      LDefaultVal := AefosMCPParseDefaultJson(FParamItem.Name, FParamItem.ParamType,
        FParamItem.ItemType, FParamItem.DefaultValue, LList);
      LDefaultVal.Free;
    end;

    FParamItem.EnumValues := LList;
  finally
    LList.Free;
  end;
  Result := Self;
end;

function TAefosMCPParamBuilder.ArrayOf(AItemType: TAefosMCPParamType): IAefosMCPParamBuilder;
begin
  FParamItem.ParamType := mptArray;
  FParamItem.ItemType := AItemType;
  Result := Self;
end;

function TAefosMCPParamBuilder.Field(const AName, ADescription: string): IAefosMCPParamBuilder;
var
  LIdx: Integer;
  LChild: TAefosMCPParamItem;
begin
  if Trim(AName) = '' then
    raise EAefosMCPFluentError.CreateFmt(
      'Field name cannot be empty in parameter "%s"', [FParamItem.Name]);
  // On a field that holds no fields itself, Field adds a sibling, as Param does at the top level.
  if Assigned(FParentBuilder) and (not ((FParamItem.ParamType = mptObject) or
    ((FParamItem.ParamType = mptArray) and FParamItem.ItemTypeDeclared and (FParamItem.ItemType = mptObject)))) then
    Exit(FParentBuilder.Field(AName, ADescription));
  if not ((FParamItem.ParamType = mptObject) or
    ((FParamItem.ParamType = mptArray) and FParamItem.ItemTypeDeclared and (FParamItem.ItemType = mptObject))) then
    raise EAefosMCPFluentError.CreateFmt(
      'Cannot add field "%s" to parameter "%s": parameter must be object or array of object',
      [AName, FParamItem.Name]);
  for LIdx := 0 to FParamItem.Properties.Count - 1 do
  begin
    if SameText(FParamItem.Properties[LIdx].Name, AName) then
      raise EAefosMCPFluentError.CreateFmt(
        'Duplicate field "%s" in parameter "%s"', [AName, FParamItem.Name]);
  end;

  LChild := FParamItem.Properties.Add;
  LChild.Name := AName;
  LChild.Description := ADescription;
  LChild.ParamType := mptString;
  LChild.Required := True;
  Result := TAefosMCPParamBuilder.Create(FToolBuilder, LChild, Self);
end;

function TAefosMCPParamBuilder.EndObject: IAefosMCPParamBuilder;
begin
  if not Assigned(FParentBuilder) then
    raise EAefosMCPFluentError.CreateFmt(
      'Cannot call EndObject on top-level parameter "%s"', [FParamItem.Name]);
  Result := FParentBuilder;
end;

function TAefosMCPParamBuilder.Ui(const AResourceUri: string): IAefosMCPToolBuilder;
begin
  Result := FToolBuilder.Ui(AResourceUri);
end;

function TAefosMCPParamBuilder.UiVisibility(AVisibility: TAefosMCPUiVisibility): IAefosMCPToolBuilder;
begin
  Result := FToolBuilder.UiVisibility(AVisibility);
end;

function TAefosMCPParamBuilder.Cache(ASeconds: Integer): IAefosMCPToolBuilder;
begin
  Result := FToolBuilder.Cache(ASeconds);
end;

function CreateMCPFluent(AToolSet: TComponent): IAefosMCPToolBuilder;
begin
  if not (AToolSet is TAefosMCPToolSet) then
    raise EAefosMCPFluentError.Create('CreateMCPFluent expects a TAefosMCPToolSet instance');
  Result := TAefosMCPToolBuilder.Create(TAefosMCPToolSet(AToolSet));
end;

end.
