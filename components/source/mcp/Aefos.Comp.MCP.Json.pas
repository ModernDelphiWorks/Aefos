unit Aefos.Comp.MCP.Json;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types;

type
  IAefosMCPJsonBuilder = interface;
  IAefosMCPJsonRowsBuilder = interface;
  IAefosMCPJsonRowBuilder = interface;
  IAefosMCPJsonObjectBuilder = interface;
  IAefosMCPJsonRowObjectBuilder = interface;

  IAefosMCPJsonBuilder = interface
    ['{8A2B3C4D-5E6F-7A8B-9C0D-1E2F3A4B5C01}']
    function Add(const AName: string; const AValue: string): IAefosMCPJsonBuilder; overload;
    function Add(const AName: string; AValue: Integer): IAefosMCPJsonBuilder; overload;
    function Add(const AName: string; AValue: Int64): IAefosMCPJsonBuilder; overload;
    function Add(const AName: string; const AValue: Double): IAefosMCPJsonBuilder; overload;
    function Add(const AName: string; AValue: Boolean): IAefosMCPJsonBuilder; overload;
    function Add(const AName: string; AValue: TJSONValue): IAefosMCPJsonBuilder; overload;
    function AddNull(const AName: string): IAefosMCPJsonBuilder;
    function AddDate(const AName: string; const AValue: TDateTime): IAefosMCPJsonBuilder;
    function AddDateTime(const AName: string; const AValue: TDateTime): IAefosMCPJsonBuilder;

    function Rows(const AName: string): IAefosMCPJsonRowsBuilder;
    function BeginObject(const AName: string): IAefosMCPJsonObjectBuilder;
    function FromDataSet(const AName: string; ADataSet: TObject): IAefosMCPJsonBuilder;

    function AsJson: string;
    function AsObject: TJSONObject;
    function Done: TAefosMCPToolResult;
    function DoneStructured: TAefosMCPToolResult;
  end;

  IAefosMCPJsonRowsBuilder = interface
    ['{8A2B3C4D-5E6F-7A8B-9C0D-1E2F3A4B5C02}']
    function Row: IAefosMCPJsonRowBuilder;
    function EndRows: IAefosMCPJsonBuilder;
  end;

  IAefosMCPJsonRowBuilder = interface
    ['{8A2B3C4D-5E6F-7A8B-9C0D-1E2F3A4B5C03}']
    function Add(const AName: string; const AValue: string): IAefosMCPJsonRowBuilder; overload;
    function Add(const AName: string; AValue: Integer): IAefosMCPJsonRowBuilder; overload;
    function Add(const AName: string; AValue: Int64): IAefosMCPJsonRowBuilder; overload;
    function Add(const AName: string; const AValue: Double): IAefosMCPJsonRowBuilder; overload;
    function Add(const AName: string; AValue: Boolean): IAefosMCPJsonRowBuilder; overload;
    function Add(const AName: string; AValue: TJSONValue): IAefosMCPJsonRowBuilder; overload;
    function AddNull(const AName: string): IAefosMCPJsonRowBuilder;
    function AddDate(const AName: string; const AValue: TDateTime): IAefosMCPJsonRowBuilder;
    function AddDateTime(const AName: string; const AValue: TDateTime): IAefosMCPJsonRowBuilder;

    function BeginObject(const AName: string): IAefosMCPJsonRowObjectBuilder;
    function EndRow: IAefosMCPJsonRowsBuilder;
  end;

  IAefosMCPJsonObjectBuilder = interface
    ['{8A2B3C4D-5E6F-7A8B-9C0D-1E2F3A4B5C04}']
    function Add(const AName: string; const AValue: string): IAefosMCPJsonObjectBuilder; overload;
    function Add(const AName: string; AValue: Integer): IAefosMCPJsonObjectBuilder; overload;
    function Add(const AName: string; AValue: Int64): IAefosMCPJsonObjectBuilder; overload;
    function Add(const AName: string; const AValue: Double): IAefosMCPJsonObjectBuilder; overload;
    function Add(const AName: string; AValue: Boolean): IAefosMCPJsonObjectBuilder; overload;
    function Add(const AName: string; AValue: TJSONValue): IAefosMCPJsonObjectBuilder; overload;
    function AddNull(const AName: string): IAefosMCPJsonObjectBuilder;
    function AddDate(const AName: string; const AValue: TDateTime): IAefosMCPJsonObjectBuilder;
    function AddDateTime(const AName: string; const AValue: TDateTime): IAefosMCPJsonObjectBuilder;

    function EndObject: IAefosMCPJsonBuilder;
  end;

  IAefosMCPJsonRowObjectBuilder = interface
    ['{8A2B3C4D-5E6F-7A8B-9C0D-1E2F3A4B5C05}']
    function Add(const AName: string; const AValue: string): IAefosMCPJsonRowObjectBuilder; overload;
    function Add(const AName: string; AValue: Integer): IAefosMCPJsonRowObjectBuilder; overload;
    function Add(const AName: string; AValue: Int64): IAefosMCPJsonRowObjectBuilder; overload;
    function Add(const AName: string; const AValue: Double): IAefosMCPJsonRowObjectBuilder; overload;
    function Add(const AName: string; AValue: Boolean): IAefosMCPJsonRowObjectBuilder; overload;
    function Add(const AName: string; AValue: TJSONValue): IAefosMCPJsonRowObjectBuilder; overload;
    function AddNull(const AName: string): IAefosMCPJsonRowObjectBuilder;
    function AddDate(const AName: string; const AValue: TDateTime): IAefosMCPJsonRowObjectBuilder;
    function AddDateTime(const AName: string; const AValue: TDateTime): IAefosMCPJsonRowObjectBuilder;

    function EndObject: IAefosMCPJsonRowBuilder;
  end;

  TAefosMCPJson = class
  public
    class function Build: IAefosMCPJsonBuilder; static;
  end;

  TAefosMCPToolResultJsonHelper = record helper for TAefosMCPToolResult
    class function Build: IAefosMCPJsonBuilder; static;
  end;

  TAefosMCPDataSetConverter = procedure(const ABuilder: IAefosMCPJsonBuilder;
    const AName: string; ADataSet: TObject);

procedure RegisterAefosMCPDataSetConverter(AConverter: TAefosMCPDataSetConverter);

implementation

var
  GAefosMCPDataSetConverter: TAefosMCPDataSetConverter = nil;

procedure RegisterAefosMCPDataSetConverter(AConverter: TAefosMCPDataSetConverter);
begin
  GAefosMCPDataSetConverter := AConverter;
end;

type
  TAefosMCPJsonBuilder = class(TInterfacedObject, IAefosMCPJsonBuilder)
  private
    FRoot: TJSONObject;
  public
    constructor Create;
    destructor Destroy; override;

    function Add(const AName: string; const AValue: string): IAefosMCPJsonBuilder; overload;
    function Add(const AName: string; AValue: Integer): IAefosMCPJsonBuilder; overload;
    function Add(const AName: string; AValue: Int64): IAefosMCPJsonBuilder; overload;
    function Add(const AName: string; const AValue: Double): IAefosMCPJsonBuilder; overload;
    function Add(const AName: string; AValue: Boolean): IAefosMCPJsonBuilder; overload;
    function Add(const AName: string; AValue: TJSONValue): IAefosMCPJsonBuilder; overload;
    function AddNull(const AName: string): IAefosMCPJsonBuilder;
    function AddDate(const AName: string; const AValue: TDateTime): IAefosMCPJsonBuilder;
    function AddDateTime(const AName: string; const AValue: TDateTime): IAefosMCPJsonBuilder;

    function Rows(const AName: string): IAefosMCPJsonRowsBuilder;
    function BeginObject(const AName: string): IAefosMCPJsonObjectBuilder;
    function FromDataSet(const AName: string; ADataSet: TObject): IAefosMCPJsonBuilder;

    function AsJson: string;
    function AsObject: TJSONObject;
    function Done: TAefosMCPToolResult;
    function DoneStructured: TAefosMCPToolResult;
  end;

  TAefosMCPJsonRowsBuilder = class(TInterfacedObject, IAefosMCPJsonRowsBuilder)
  private
    FParent: IAefosMCPJsonBuilder;
    FArray: TJSONArray;
  public
    constructor Create(const AParent: IAefosMCPJsonBuilder; AArray: TJSONArray);
    function Row: IAefosMCPJsonRowBuilder;
    function EndRows: IAefosMCPJsonBuilder;
  end;

  TAefosMCPJsonRowBuilder = class(TInterfacedObject, IAefosMCPJsonRowBuilder)
  private
    FRows: IAefosMCPJsonRowsBuilder;
    FRowObj: TJSONObject;
  public
    constructor Create(const ARows: IAefosMCPJsonRowsBuilder; ARowObj: TJSONObject);

    function Add(const AName: string; const AValue: string): IAefosMCPJsonRowBuilder; overload;
    function Add(const AName: string; AValue: Integer): IAefosMCPJsonRowBuilder; overload;
    function Add(const AName: string; AValue: Int64): IAefosMCPJsonRowBuilder; overload;
    function Add(const AName: string; const AValue: Double): IAefosMCPJsonRowBuilder; overload;
    function Add(const AName: string; AValue: Boolean): IAefosMCPJsonRowBuilder; overload;
    function Add(const AName: string; AValue: TJSONValue): IAefosMCPJsonRowBuilder; overload;
    function AddNull(const AName: string): IAefosMCPJsonRowBuilder;
    function AddDate(const AName: string; const AValue: TDateTime): IAefosMCPJsonRowBuilder;
    function AddDateTime(const AName: string; const AValue: TDateTime): IAefosMCPJsonRowBuilder;

    function BeginObject(const AName: string): IAefosMCPJsonRowObjectBuilder;
    function EndRow: IAefosMCPJsonRowsBuilder;
  end;

  TAefosMCPJsonObjectBuilder = class(TInterfacedObject, IAefosMCPJsonObjectBuilder)
  private
    FParent: IAefosMCPJsonBuilder;
    FObj: TJSONObject;
  public
    constructor Create(const AParent: IAefosMCPJsonBuilder; AObj: TJSONObject);

    function Add(const AName: string; const AValue: string): IAefosMCPJsonObjectBuilder; overload;
    function Add(const AName: string; AValue: Integer): IAefosMCPJsonObjectBuilder; overload;
    function Add(const AName: string; AValue: Int64): IAefosMCPJsonObjectBuilder; overload;
    function Add(const AName: string; const AValue: Double): IAefosMCPJsonObjectBuilder; overload;
    function Add(const AName: string; AValue: Boolean): IAefosMCPJsonObjectBuilder; overload;
    function Add(const AName: string; AValue: TJSONValue): IAefosMCPJsonObjectBuilder; overload;
    function AddNull(const AName: string): IAefosMCPJsonObjectBuilder;
    function AddDate(const AName: string; const AValue: TDateTime): IAefosMCPJsonObjectBuilder;
    function AddDateTime(const AName: string; const AValue: TDateTime): IAefosMCPJsonObjectBuilder;

    function EndObject: IAefosMCPJsonBuilder;
  end;

  TAefosMCPJsonRowObjectBuilder = class(TInterfacedObject, IAefosMCPJsonRowObjectBuilder)
  private
    FRow: IAefosMCPJsonRowBuilder;
    FObj: TJSONObject;
  public
    constructor Create(const ARow: IAefosMCPJsonRowBuilder; AObj: TJSONObject);

    function Add(const AName: string; const AValue: string): IAefosMCPJsonRowObjectBuilder; overload;
    function Add(const AName: string; AValue: Integer): IAefosMCPJsonRowObjectBuilder; overload;
    function Add(const AName: string; AValue: Int64): IAefosMCPJsonRowObjectBuilder; overload;
    function Add(const AName: string; const AValue: Double): IAefosMCPJsonRowObjectBuilder; overload;
    function Add(const AName: string; AValue: Boolean): IAefosMCPJsonRowObjectBuilder; overload;
    function Add(const AName: string; AValue: TJSONValue): IAefosMCPJsonRowObjectBuilder; overload;
    function AddNull(const AName: string): IAefosMCPJsonRowObjectBuilder;
    function AddDate(const AName: string; const AValue: TDateTime): IAefosMCPJsonRowObjectBuilder;
    function AddDateTime(const AName: string; const AValue: TDateTime): IAefosMCPJsonRowObjectBuilder;

    function EndObject: IAefosMCPJsonRowBuilder;
  end;

{ TAefosMCPJson }

class function TAefosMCPJson.Build: IAefosMCPJsonBuilder;
begin
  Result := TAefosMCPJsonBuilder.Create;
end;

{ TAefosMCPToolResultJsonHelper }

class function TAefosMCPToolResultJsonHelper.Build: IAefosMCPJsonBuilder;
begin
  Result := TAefosMCPJson.Build;
end;

{ TAefosMCPJsonBuilder }

constructor TAefosMCPJsonBuilder.Create;
begin
  inherited Create;
  FRoot := TJSONObject.Create;
end;

destructor TAefosMCPJsonBuilder.Destroy;
begin
  FreeAndNil(FRoot);
  inherited Destroy;
end;

function TAefosMCPJsonBuilder.Add(const AName: string; const AValue: string): IAefosMCPJsonBuilder;
begin
  FRoot.AddPair(AName, AValue);
  Result := Self;
end;

function TAefosMCPJsonBuilder.Add(const AName: string; AValue: Integer): IAefosMCPJsonBuilder;
begin
  FRoot.AddPair(AName, TJSONNumber.Create(AValue));
  Result := Self;
end;

function TAefosMCPJsonBuilder.Add(const AName: string; AValue: Int64): IAefosMCPJsonBuilder;
begin
  FRoot.AddPair(AName, TJSONNumber.Create(AValue));
  Result := Self;
end;

function TAefosMCPJsonBuilder.Add(const AName: string; const AValue: Double): IAefosMCPJsonBuilder;
begin
  FRoot.AddPair(AName, TJSONNumber.Create(AValue));
  Result := Self;
end;

function TAefosMCPJsonBuilder.Add(const AName: string; AValue: Boolean): IAefosMCPJsonBuilder;
begin
  FRoot.AddPair(AName, TJSONBool.Create(AValue));
  Result := Self;
end;

function TAefosMCPJsonBuilder.Add(const AName: string; AValue: TJSONValue): IAefosMCPJsonBuilder;
begin
  if Assigned(AValue) then
    FRoot.AddPair(AName, AValue)
  else
    FRoot.AddPair(AName, TJSONNull.Create);
  Result := Self;
end;

function TAefosMCPJsonBuilder.AddNull(const AName: string): IAefosMCPJsonBuilder;
begin
  FRoot.AddPair(AName, TJSONNull.Create);
  Result := Self;
end;

function TAefosMCPJsonBuilder.AddDate(const AName: string; const AValue: TDateTime): IAefosMCPJsonBuilder;
begin
  FRoot.AddPair(AName, FormatDateTime('yyyy-mm-dd', AValue));
  Result := Self;
end;

function TAefosMCPJsonBuilder.AddDateTime(const AName: string; const AValue: TDateTime): IAefosMCPJsonBuilder;
begin
  FRoot.AddPair(AName, FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', AValue));
  Result := Self;
end;

function TAefosMCPJsonBuilder.Rows(const AName: string): IAefosMCPJsonRowsBuilder;
var
  LArray: TJSONArray;
begin
  LArray := TJSONArray.Create;
  FRoot.AddPair(AName, LArray);
  Result := TAefosMCPJsonRowsBuilder.Create(Self, LArray);
end;

function TAefosMCPJsonBuilder.BeginObject(const AName: string): IAefosMCPJsonObjectBuilder;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  FRoot.AddPair(AName, LObj);
  Result := TAefosMCPJsonObjectBuilder.Create(Self, LObj);
end;

function TAefosMCPJsonBuilder.FromDataSet(const AName: string; ADataSet: TObject): IAefosMCPJsonBuilder;
begin
  if not Assigned(ADataSet) then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS, 'FromDataSet requires a non-nil dataset');
  if not Assigned(GAefosMCPDataSetConverter) then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INTERNAL,
      'Aefos.Comp.MCP.Json.DataSet unit must be included in uses to use FromDataSet');
  GAefosMCPDataSetConverter(Self, AName, ADataSet);
  Result := Self;
end;

function TAefosMCPJsonBuilder.AsJson: string;
begin
  if Assigned(FRoot) then
    Result := FRoot.ToJSON
  else
    Result := '{}';
end;

function TAefosMCPJsonBuilder.AsObject: TJSONObject;
begin
  Result := FRoot;
end;

function TAefosMCPJsonBuilder.Done: TAefosMCPToolResult;
begin
  Result := TAefosMCPToolResult.Json(AsJson);
end;

function TAefosMCPJsonBuilder.DoneStructured: TAefosMCPToolResult;
begin
  Result := TAefosMCPToolResult.Structured(AsJson);
end;

{ TAefosMCPJsonRowsBuilder }

constructor TAefosMCPJsonRowsBuilder.Create(const AParent: IAefosMCPJsonBuilder; AArray: TJSONArray);
begin
  inherited Create;
  FParent := AParent;
  FArray := AArray;
end;

function TAefosMCPJsonRowsBuilder.Row: IAefosMCPJsonRowBuilder;
var
  LRowObj: TJSONObject;
begin
  LRowObj := TJSONObject.Create;
  FArray.AddElement(LRowObj);
  Result := TAefosMCPJsonRowBuilder.Create(Self, LRowObj);
end;

function TAefosMCPJsonRowsBuilder.EndRows: IAefosMCPJsonBuilder;
begin
  Result := FParent;
end;

{ TAefosMCPJsonRowBuilder }

constructor TAefosMCPJsonRowBuilder.Create(const ARows: IAefosMCPJsonRowsBuilder; ARowObj: TJSONObject);
begin
  inherited Create;
  FRows := ARows;
  FRowObj := ARowObj;
end;

function TAefosMCPJsonRowBuilder.Add(const AName: string; const AValue: string): IAefosMCPJsonRowBuilder;
begin
  FRowObj.AddPair(AName, AValue);
  Result := Self;
end;

function TAefosMCPJsonRowBuilder.Add(const AName: string; AValue: Integer): IAefosMCPJsonRowBuilder;
begin
  FRowObj.AddPair(AName, TJSONNumber.Create(AValue));
  Result := Self;
end;

function TAefosMCPJsonRowBuilder.Add(const AName: string; AValue: Int64): IAefosMCPJsonRowBuilder;
begin
  FRowObj.AddPair(AName, TJSONNumber.Create(AValue));
  Result := Self;
end;

function TAefosMCPJsonRowBuilder.Add(const AName: string; const AValue: Double): IAefosMCPJsonRowBuilder;
begin
  FRowObj.AddPair(AName, TJSONNumber.Create(AValue));
  Result := Self;
end;

function TAefosMCPJsonRowBuilder.Add(const AName: string; AValue: Boolean): IAefosMCPJsonRowBuilder;
begin
  FRowObj.AddPair(AName, TJSONBool.Create(AValue));
  Result := Self;
end;

function TAefosMCPJsonRowBuilder.Add(const AName: string; AValue: TJSONValue): IAefosMCPJsonRowBuilder;
begin
  if Assigned(AValue) then
    FRowObj.AddPair(AName, AValue)
  else
    FRowObj.AddPair(AName, TJSONNull.Create);
  Result := Self;
end;

function TAefosMCPJsonRowBuilder.AddNull(const AName: string): IAefosMCPJsonRowBuilder;
begin
  FRowObj.AddPair(AName, TJSONNull.Create);
  Result := Self;
end;

function TAefosMCPJsonRowBuilder.AddDate(const AName: string; const AValue: TDateTime): IAefosMCPJsonRowBuilder;
begin
  FRowObj.AddPair(AName, FormatDateTime('yyyy-mm-dd', AValue));
  Result := Self;
end;

function TAefosMCPJsonRowBuilder.AddDateTime(const AName: string; const AValue: TDateTime): IAefosMCPJsonRowBuilder;
begin
  FRowObj.AddPair(AName, FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', AValue));
  Result := Self;
end;

function TAefosMCPJsonRowBuilder.BeginObject(const AName: string): IAefosMCPJsonRowObjectBuilder;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  FRowObj.AddPair(AName, LObj);
  Result := TAefosMCPJsonRowObjectBuilder.Create(Self, LObj);
end;

function TAefosMCPJsonRowBuilder.EndRow: IAefosMCPJsonRowsBuilder;
begin
  Result := FRows;
end;

{ TAefosMCPJsonObjectBuilder }

constructor TAefosMCPJsonObjectBuilder.Create(const AParent: IAefosMCPJsonBuilder; AObj: TJSONObject);
begin
  inherited Create;
  FParent := AParent;
  FObj := AObj;
end;

function TAefosMCPJsonObjectBuilder.Add(const AName: string; const AValue: string): IAefosMCPJsonObjectBuilder;
begin
  FObj.AddPair(AName, AValue);
  Result := Self;
end;

function TAefosMCPJsonObjectBuilder.Add(const AName: string; AValue: Integer): IAefosMCPJsonObjectBuilder;
begin
  FObj.AddPair(AName, TJSONNumber.Create(AValue));
  Result := Self;
end;

function TAefosMCPJsonObjectBuilder.Add(const AName: string; AValue: Int64): IAefosMCPJsonObjectBuilder;
begin
  FObj.AddPair(AName, TJSONNumber.Create(AValue));
  Result := Self;
end;

function TAefosMCPJsonObjectBuilder.Add(const AName: string; const AValue: Double): IAefosMCPJsonObjectBuilder;
begin
  FObj.AddPair(AName, TJSONNumber.Create(AValue));
  Result := Self;
end;

function TAefosMCPJsonObjectBuilder.Add(const AName: string; AValue: Boolean): IAefosMCPJsonObjectBuilder;
begin
  FObj.AddPair(AName, TJSONBool.Create(AValue));
  Result := Self;
end;

function TAefosMCPJsonObjectBuilder.Add(const AName: string; AValue: TJSONValue): IAefosMCPJsonObjectBuilder;
begin
  if Assigned(AValue) then
    FObj.AddPair(AName, AValue)
  else
    FObj.AddPair(AName, TJSONNull.Create);
  Result := Self;
end;

function TAefosMCPJsonObjectBuilder.AddNull(const AName: string): IAefosMCPJsonObjectBuilder;
begin
  FObj.AddPair(AName, TJSONNull.Create);
  Result := Self;
end;

function TAefosMCPJsonObjectBuilder.AddDate(const AName: string; const AValue: TDateTime): IAefosMCPJsonObjectBuilder;
begin
  FObj.AddPair(AName, FormatDateTime('yyyy-mm-dd', AValue));
  Result := Self;
end;

function TAefosMCPJsonObjectBuilder.AddDateTime(const AName: string; const AValue: TDateTime): IAefosMCPJsonObjectBuilder;
begin
  FObj.AddPair(AName, FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', AValue));
  Result := Self;
end;

function TAefosMCPJsonObjectBuilder.EndObject: IAefosMCPJsonBuilder;
begin
  Result := FParent;
end;

{ TAefosMCPJsonRowObjectBuilder }

constructor TAefosMCPJsonRowObjectBuilder.Create(const ARow: IAefosMCPJsonRowBuilder; AObj: TJSONObject);
begin
  inherited Create;
  FRow := ARow;
  FObj := AObj;
end;

function TAefosMCPJsonRowObjectBuilder.Add(const AName: string; const AValue: string): IAefosMCPJsonRowObjectBuilder;
begin
  FObj.AddPair(AName, AValue);
  Result := Self;
end;

function TAefosMCPJsonRowObjectBuilder.Add(const AName: string; AValue: Integer): IAefosMCPJsonRowObjectBuilder;
begin
  FObj.AddPair(AName, TJSONNumber.Create(AValue));
  Result := Self;
end;

function TAefosMCPJsonRowObjectBuilder.Add(const AName: string; AValue: Int64): IAefosMCPJsonRowObjectBuilder;
begin
  FObj.AddPair(AName, TJSONNumber.Create(AValue));
  Result := Self;
end;

function TAefosMCPJsonRowObjectBuilder.Add(const AName: string; const AValue: Double): IAefosMCPJsonRowObjectBuilder;
begin
  FObj.AddPair(AName, TJSONNumber.Create(AValue));
  Result := Self;
end;

function TAefosMCPJsonRowObjectBuilder.Add(const AName: string; AValue: Boolean): IAefosMCPJsonRowObjectBuilder;
begin
  FObj.AddPair(AName, TJSONBool.Create(AValue));
  Result := Self;
end;

function TAefosMCPJsonRowObjectBuilder.Add(const AName: string; AValue: TJSONValue): IAefosMCPJsonRowObjectBuilder;
begin
  if Assigned(AValue) then
    FObj.AddPair(AName, AValue)
  else
    FObj.AddPair(AName, TJSONNull.Create);
  Result := Self;
end;

function TAefosMCPJsonRowObjectBuilder.AddNull(const AName: string): IAefosMCPJsonRowObjectBuilder;
begin
  FObj.AddPair(AName, TJSONNull.Create);
  Result := Self;
end;

function TAefosMCPJsonRowObjectBuilder.AddDate(const AName: string; const AValue: TDateTime): IAefosMCPJsonRowObjectBuilder;
begin
  FObj.AddPair(AName, FormatDateTime('yyyy-mm-dd', AValue));
  Result := Self;
end;

function TAefosMCPJsonRowObjectBuilder.AddDateTime(const AName: string; const AValue: TDateTime): IAefosMCPJsonRowObjectBuilder;
begin
  FObj.AddPair(AName, FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', AValue));
  Result := Self;
end;

function TAefosMCPJsonRowObjectBuilder.EndObject: IAefosMCPJsonRowBuilder;
begin
  Result := FRow;
end;

end.
