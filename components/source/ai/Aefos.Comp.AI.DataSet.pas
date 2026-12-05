unit Aefos.Comp.AI.DataSet;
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
  Aefos.Comp.AI.Types;

function DataSetToMarkdownTable(ADataSet: TDataSet): string;
procedure AppendDataSetToAsk(const ABuilder: IAefosAIAskBuilder; ADataSet: TDataSet);

implementation

function DataSetToMarkdownTable(ADataSet: TDataSet): string;
var
  LSb: TStringBuilder;
  I: Integer;
  LField: TField;
  LVal: string;
begin
  Result := '';
  if not Assigned(ADataSet) then
    Exit;
  LSb := TStringBuilder.Create;
  try
    ADataSet.DisableControls;
    try
      if not ADataSet.Active then
        ADataSet.Open;

      if ADataSet.Fields.Count = 0 then
        Exit('');

      // Header row
      LSb.Append('| ');
      for I := 0 to ADataSet.Fields.Count - 1 do
      begin
        LSb.Append(ADataSet.Fields[I].FieldName);
        LSb.Append(' | ');
      end;
      LSb.AppendLine;

      // Separator row
      LSb.Append('| ');
      for I := 0 to ADataSet.Fields.Count - 1 do
      begin
        LSb.Append('--- | ');
      end;
      LSb.AppendLine;

      // Data rows
      ADataSet.First;
      while not ADataSet.Eof do
      begin
        LSb.Append('| ');
        for I := 0 to ADataSet.Fields.Count - 1 do
        begin
          LField := ADataSet.Fields[I];
          if LField.IsNull then
            LVal := 'NULL'
          else
          begin
            case LField.DataType of
              ftDate:
                LVal := FormatDateTime('yyyy-mm-dd', LField.AsDateTime);
              ftDateTime, ftTimeStamp:
                LVal := FormatDateTime('yyyy-mm-dd hh:nn:ss', LField.AsDateTime);
              ftTime:
                LVal := FormatDateTime('hh:nn:ss', LField.AsDateTime);
              ftBoolean:
                if LField.AsBoolean then
                  LVal := 'true'
                else
                  LVal := 'false';
            else
              LVal := LField.AsString;
            end;
          end;
          LVal := StringReplace(LVal, '|', '\|', [rfReplaceAll]);
          LSb.Append(LVal);
          LSb.Append(' | ');
        end;
        LSb.AppendLine;
        ADataSet.Next;
      end;
    finally
      ADataSet.EnableControls;
    end;
    Result := LSb.ToString;
  finally
    LSb.Free;
  end;
end;

procedure AppendDataSetToAsk(const ABuilder: IAefosAIAskBuilder; ADataSet: TDataSet);
var
  LTable: string;
begin
  if (not Assigned(ABuilder)) or (not Assigned(ADataSet)) then
    Exit;
  LTable := DataSetToMarkdownTable(ADataSet);
  if LTable <> '' then
    ABuilder.Text(LTable);
end;

procedure DataSetAskConverterBridge(const ABuilder: IAefosAIAskBuilder; ADataSet: TObject);
begin
  if not (ADataSet is TDataSet) then
    raise EAefosAIError.Create('Object passed to FromDataSet is not a TDataSet');
  AppendDataSetToAsk(ABuilder, TDataSet(ADataSet));
end;

initialization
  RegisterAefosAIAskDataSetConverter(DataSetAskConverterBridge);
finalization
  RegisterAefosAIAskDataSetConverter(nil);
end.
