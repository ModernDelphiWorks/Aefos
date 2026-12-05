unit Aefos.Comp.MCP.Json.DataSet;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  {$IFDEF FPC}
  db,
  {$ELSE}
  Data.DB,
  {$ENDIF}
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Json;

procedure PopulateRowsFromDataSet(const ARowsBuilder: IAefosMCPJsonRowsBuilder; ADataSet: TDataSet);
function DataSetToJsonArray(ADataSet: TDataSet): TJSONArray;
function ToolResultFromDataSet(ADataSet: TDataSet; const AArrayName: string = 'items'): TAefosMCPToolResult;

implementation

procedure PopulateRowFromFields(const ARow: IAefosMCPJsonRowBuilder; AFields: TFields);
var
  LIdx: Integer;
  LField: TField;
begin
  for LIdx := 0 to AFields.Count - 1 do
  begin
    LField := AFields[LIdx];
    if LField.IsNull then
      ARow.AddNull(LField.FieldName)
    else
    begin
      case LField.DataType of
        ftSmallint, ftInteger, ftWord, ftAutoInc
        // Note: ftShortint, ftByte and ftLongWord exist only in Delphi (Data.DB), not in FPC
        {$IFNDEF FPC}, ftShortint, ftByte, ftLongWord{$ENDIF}:
          ARow.Add(LField.FieldName, LField.AsInteger);
        ftLargeint:
          ARow.Add(LField.FieldName, LField.AsLargeInt);
        ftFloat, ftCurrency, ftBCD, ftFMTBcd
        // Note: ftSingle and ftExtended exist only in Delphi (Data.DB), not in FPC
        {$IFNDEF FPC}, ftSingle, ftExtended{$ENDIF}:
          ARow.Add(LField.FieldName, LField.AsFloat);
        ftBoolean:
          ARow.Add(LField.FieldName, LField.AsBoolean);
        ftDate:
          ARow.AddDate(LField.FieldName, LField.AsDateTime);
        ftDateTime, ftTimeStamp:
          ARow.AddDateTime(LField.FieldName, LField.AsDateTime);
        ftTime:
          ARow.Add(LField.FieldName, FormatDateTime('hh:nn:ss', LField.AsDateTime));
      else
        ARow.Add(LField.FieldName, LField.AsString);
      end;
    end;
  end;
end;

procedure PopulateRowsFromDataSet(const ARowsBuilder: IAefosMCPJsonRowsBuilder; ADataSet: TDataSet);
var
  LRow: IAefosMCPJsonRowBuilder;
begin
  if (not Assigned(ARowsBuilder)) or (not Assigned(ADataSet)) then
    Exit;
  ADataSet.DisableControls;
  try
    if not ADataSet.Active then
      ADataSet.Open;
    ADataSet.First;
    while not ADataSet.Eof do
    begin
      LRow := ARowsBuilder.Row;
      PopulateRowFromFields(LRow, ADataSet.Fields);
      LRow.EndRow;
      ADataSet.Next;
    end;
  finally
    ADataSet.EnableControls;
  end;
end;

function DataSetToJsonArray(ADataSet: TDataSet): TJSONArray;
var
  LBuilder: IAefosMCPJsonBuilder;
  LVal: TJSONValue;
begin
  Result := nil;
  if not Assigned(ADataSet) then
    Exit(TJSONArray.Create);
  LBuilder := TAefosMCPJson.Build;
  LBuilder.FromDataSet('items', ADataSet);
  LVal := LBuilder.AsObject.GetValue('items');
  if Assigned(LVal) then
    Result := TJSONArray(LVal.Clone)
  else
    Result := TJSONArray.Create;
end;

function ToolResultFromDataSet(ADataSet: TDataSet; const AArrayName: string): TAefosMCPToolResult;
var
  LName: string;
begin
  LName := Trim(AArrayName);
  if LName = '' then
    LName := 'items';
  Result := TAefosMCPJson.Build
    .FromDataSet(LName, ADataSet)
    .Done;
end;

procedure DataSetConverterBridge(const ABuilder: IAefosMCPJsonBuilder;
  const AName: string; ADataSet: TObject);
begin
  if not (ADataSet is TDataSet) then
    raise EAefosMCPError.Create(AEFOS_MCP_ERR_INVALID_PARAMS,
      'Object passed to FromDataSet is not a TDataSet');
  PopulateRowsFromDataSet(ABuilder.Rows(AName), TDataSet(ADataSet));
end;

initialization
  RegisterAefosMCPDataSetConverter(DataSetConverterBridge);
finalization
  RegisterAefosMCPDataSetConverter(nil);
end.
