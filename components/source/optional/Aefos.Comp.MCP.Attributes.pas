unit Aefos.Comp.MCP.Attributes;
{$IFDEF FPC}{$FATAL 'Aefos.Comp.MCP.Attributes is Delphi only; use the fluent registration'}{$ENDIF}

{
  Optional Delphi-only attribute-based MCP tool registration.

  Kept out of all .dpk packages (like Aefos.Comp.MCP.OAuth.Jose.pas) because
  Lazarus/FPC does not support this RTTI/attribute pattern and projects using
  the default fluent registration should not pull in System.Rtti unnecessarily.
  Add components\source\optional to the project Search Path and include
  Aefos.Comp.MCP.Attributes in the uses clause of units declaring decorated
  tool classes.
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.TypInfo,
  System.Rtti,
  System.Generics.Collections,
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.ToolSet,
  Aefos.Comp.MCP.Fluent;

type
  EAefosMCPAttributeError = class(EAefosMCPFluentError);

  MCPToolAttribute = class(TCustomAttribute)
  private
    FName: string;
    FDescription: string;
    FRisk: TAefosMCPRiskLevel;
  public
    constructor Create(const AName, ADescription: string; ARisk: TAefosMCPRiskLevel);
    property Name: string read FName;
    property Description: string read FDescription;
    property Risk: TAefosMCPRiskLevel read FRisk;
  end;

  MCPTitleAttribute = class(TCustomAttribute)
  private
    FTitle: string;
  public
    constructor Create(const ATitle: string);
    property Title: string read FTitle;
  end;

  MCPIdempotentAttribute = class(TCustomAttribute)
  end;

  MCPClosedWorldAttribute = class(TCustomAttribute)
  end;

  MCPScopesAttribute = class(TCustomAttribute)
  private
    FScopes: string;
  public
    constructor Create(const AScopes: string);
    property Scopes: string read FScopes;
  end;

  MCPUiAttribute = class(TCustomAttribute)
  private
    FResourceUri: string;
    FVisibility: string;
    FHasVisibility: Boolean;
  public
    constructor Create(const AResourceUri: string); overload;
    constructor Create(const AResourceUri, AVisibility: string); overload;
    property ResourceUri: string read FResourceUri;
    property Visibility: string read FVisibility;
    property HasVisibility: Boolean read FHasVisibility;
  end;

  MCPCacheAttribute = class(TCustomAttribute)
  private
    FSeconds: Integer;
  public
    constructor Create(ASeconds: Integer);
    property Seconds: Integer read FSeconds;
  end;

  MCPParamAttribute = class(TCustomAttribute)
  private
    FName: string;
    FDescription: string;
    FHasExplicitName: Boolean;
  public
    constructor Create(const ADescription: string); overload;
    constructor Create(const AName, ADescription: string); overload;
    property Name: string read FName;
    property Description: string read FDescription;
    property HasExplicitName: Boolean read FHasExplicitName;
  end;

  MCPOptionalAttribute = class(TCustomAttribute)
  private
    FDefaultValue: string;
    FHasDefault: Boolean;
  public
    constructor Create; overload;
    constructor Create(const ADefault: string); overload;
    property DefaultValue: string read FDefaultValue;
    property HasDefault: Boolean read FHasDefault;
  end;

  TAefosMCPAttributeTools = class(TComponent)
  private
    FToolSet: TAefosMCPToolSet;
    FInstance: TObject;
    FOwnsInstance: Boolean;
    FRttiContext: TRttiContext;
    FBinders: TObjectList<TObject>;
    FToolNames: TList<string>;
    function GetToolCount: Integer;
    function GetToolName(AIndex: Integer): string;
    procedure RemoveRegisteredTools;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { Registers all public/published decorated methods of AInstance into AToolSet.
      For a plain TObject (AOwnsInstance = False), AInstance must outlive this
      registration component; pass AOwnsInstance = True to transfer ownership. }
    class function Register(AToolSet: TAefosMCPToolSet; AInstance: TObject;
      AOwnsInstance: Boolean = False): TAefosMCPAttributeTools;
    property ToolCount: Integer read GetToolCount;
    property ToolNames[Index: Integer]: string read GetToolName;
  end;

function AefosMCPParamNameFromPascal(const APascalName: string): string;

implementation

uses
  System.Math,
  System.DateUtils;

const
  CMaxRecordDepth = 8;

type
  TAttrValueKind = (
    avkNone,
    avkInteger,
    avkInt64,
    avkUInt64,
    avkFloat,
    avkString,
    avkBoolean,
    avkDateTime,
    avkDate,
    avkEnum,
    avkDynArray,
    avkJsonObject,
    avkJsonArray,
    avkContext,
    avkToolResult,
    avkRecord
  );

  TAttrFieldSpec = class;

  TAttrTypeSpec = class
  public
    Kind: TAttrValueKind;
    RttiType: TRttiType;
    ParamType: TAefosMCPParamType;
    OrdMin: Int64;
    OrdMax: Int64;
    FloatType: TFloatType;
    EnumNames: TArray<string>;
    ElementSpec: TAttrTypeSpec;
    Fields: TObjectList<TAttrFieldSpec>;
    constructor Create;
    destructor Destroy; override;
  end;

  TAttrFieldSpec = class
  public
    Field: TRttiField;
    JsonName: string;
    TypeSpec: TAttrTypeSpec;
    destructor Destroy; override;
  end;

  TAttrParamSpec = class
  public
    PascalName: string;
    ExposedName: string;
    Description: string;
    Required: Boolean;
    HasDefault: Boolean;
    DefaultText: string;
    DefaultValue: TValue;
    TypeSpec: TAttrTypeSpec;
    destructor Destroy; override;
  end;

  TAttrMethodSpec = class
  public
    Method: TRttiMethod;
    ToolName: string;
    Title: string;
    Description: string;
    Risk: TAefosMCPRiskLevel;
    Idempotent: Boolean;
    OpenWorld: Boolean;
    RequiredScopes: string;
    UiResourceUri: string;
    UiVisibility: TAefosMCPUiVisibility;
    CacheTtlSeconds: Integer;
    Params: TObjectList<TAttrParamSpec>;
    ReturnSpec: TAttrTypeSpec;
    constructor Create;
    destructor Destroy; override;
  end;

  TAefosMCPMethodBinder = class
  private
    FInstance: TObject;
    FMethod: TRttiMethod;
    FToolName: string;
    FParams: TObjectList<TAttrParamSpec>;
    FReturnSpec: TAttrTypeSpec;
  public
    constructor Create(AInstance: TObject; AMethod: TRttiMethod;
      const AToolName: string; AParams: TObjectList<TAttrParamSpec>;
      AReturnSpec: TAttrTypeSpec);
    destructor Destroy; override;
    procedure Execute(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
  end;

function IsAsciiUpper(ACh: Char): Boolean;
begin
  Result := (ACh >= 'A') and (ACh <= 'Z');
end;

function IsAsciiLower(ACh: Char): Boolean;
begin
  Result := (ACh >= 'a') and (ACh <= 'z');
end;

function IsAsciiDigit(ACh: Char): Boolean;
begin
  Result := (ACh >= '0') and (ACh <= '9');
end;

function ToAsciiLower(ACh: Char): Char;
begin
  if IsAsciiUpper(ACh) then
    Result := Chr(Ord(ACh) + 32)
  else
    Result := ACh;
end;

function SnakeCaseFromPascal(const APascalName: string; AStripPrefix: Char): string;
var
  LWork: string;
  LIdx: Integer;
  LLen: Integer;
  LCh: Char;
  LPrev: Char;
  LHasNextLower: Boolean;
  LBuilder: TStringBuilder;
begin
  if (Length(APascalName) >= 2) and (APascalName[1] = AStripPrefix) and
     IsAsciiUpper(APascalName[2]) then
    LWork := Copy(APascalName, 2, MaxInt)
  else
    LWork := APascalName;

  LLen := Length(LWork);
  if LLen = 0 then
    Exit('');

  LBuilder := TStringBuilder.Create(LLen + 8);
  try
    LPrev := #0;
    for LIdx := 1 to LLen do
    begin
      LCh := LWork[LIdx];
      if IsAsciiUpper(LCh) then
      begin
        LHasNextLower := (LIdx < LLen) and IsAsciiLower(LWork[LIdx + 1]);
        if (LIdx > 1) and (LPrev <> '_') and
           (IsAsciiLower(LPrev) or IsAsciiDigit(LPrev) or (IsAsciiUpper(LPrev) and LHasNextLower)) then
          LBuilder.Append('_');
        LBuilder.Append(ToAsciiLower(LCh));
      end
      else
        LBuilder.Append(LCh);
      LPrev := LCh;
    end;
    Result := LBuilder.ToString;
  finally
    LBuilder.Free;
  end;
end;

function AefosMCPParamNameFromPascal(const APascalName: string): string;
begin
  Result := SnakeCaseFromPascal(APascalName, 'A');
end;

function InvariantFormatSettings: TFormatSettings;
begin
  Result := TFormatSettings.Create;
  Result.DecimalSeparator := '.';
  Result.ThousandSeparator := #0;
end;

function TryParseInvariantDouble(const AText: string; out AValue: Double): Boolean;
var
  LTrimmed: string;
begin
  LTrimmed := Trim(AText);
  if LTrimmed = '' then
    Exit(False);
  Result := TryStrToFloat(LTrimmed, AValue, InvariantFormatSettings);
end;

function TryFloatToInvariantString(const AValue: TValue; AFloatType: TFloatType;
  out AText: string): Boolean;
const
  CSinglePrecisions: array[0..2] of Integer = (7, 8, 9);
  CDoublePrecisions: array[0..2] of Integer = (15, 16, 17);
  CExtendedPrecisions: array[0..4] of Integer = (15, 16, 17, 18, 19);
var
  LFormat: TFormatSettings;
  LSingle: Single;
  LParsedSingle: Single;
  LDouble: Double;
  LParsedDouble: Double;
  LExt: Extended;
  LParsedExt: Extended;
  LIdx: Integer;
begin
  LFormat := InvariantFormatSettings;
  case AFloatType of
    ftSingle:
      begin
        LSingle := AValue.AsType<Single>;
        if IsNan(LSingle) or IsInfinite(LSingle) then
          Exit(False);
        for LIdx := 0 to High(CSinglePrecisions) do
        begin
          AText := FloatToStrF(LSingle, ffGeneral, CSinglePrecisions[LIdx], 0, LFormat);
          if TryStrToFloat(AText, LParsedSingle, LFormat) and (LParsedSingle = LSingle) then
            Exit(True);
        end;
        AText := FloatToStrF(LSingle, ffGeneral, 9, 0, LFormat);
        Result := True;
      end;
    ftDouble:
      begin
        LDouble := AValue.AsType<Double>;
        if IsNan(LDouble) or IsInfinite(LDouble) then
          Exit(False);
        for LIdx := 0 to High(CDoublePrecisions) do
        begin
          AText := FloatToStrF(LDouble, ffGeneral, CDoublePrecisions[LIdx], 0, LFormat);
          if TryStrToFloat(AText, LParsedDouble, LFormat) and (LParsedDouble = LDouble) then
            Exit(True);
        end;
        AText := FloatToStrF(LDouble, ffGeneral, 17, 0, LFormat);
        Result := True;
      end;
    ftExtended:
      begin
        LExt := AValue.AsType<Extended>;
        if IsNan(LExt) or IsInfinite(LExt) then
          Exit(False);
        for LIdx := 0 to High(CExtendedPrecisions) do
        begin
          AText := FloatToStrF(LExt, ffGeneral, CExtendedPrecisions[LIdx], 0, LFormat);
          if TryStrToFloat(AText, LParsedExt, LFormat) and (LParsedExt = LExt) then
            Exit(True);
        end;
        AText := FloatToStrF(LExt, ffGeneral, 19, 0, LFormat);
        Result := True;
      end;
    ftCurr:
      begin
        AText := CurrToStr(AValue.AsType<Currency>, LFormat);
        Result := True;
      end;
  else
    begin
      LExt := AValue.AsExtended;
      if IsNan(LExt) or IsInfinite(LExt) then
        Exit(False);
      AText := FloatToStrF(LExt, ffGeneral, 19, 0, LFormat);
      Result := True;
    end;
  end;
end;

procedure GetOrdinalBounds(AType: TRttiOrdinalType; out AMin, AMax: Int64);
begin
  case AType.OrdType of
    otSByte: begin AMin := -128; AMax := 127; end;
    otUByte: begin AMin := 0; AMax := 255; end;
    otSWord: begin AMin := -32768; AMax := 32767; end;
    otUWord: begin AMin := 0; AMax := 65535; end;
    otSLong: begin AMin := -2147483648; AMax := 2147483647; end;
    otULong: begin AMin := 0; AMax := 4294967295; end;
  else
    AMin := AType.MinValue;
    AMax := AType.MaxValue;
  end;
end;

function TryParseJsonNumberToInt64(ANum: TJSONNumber; out AValue: Int64): Boolean;
var
  LText: string;
  LDbl: Double;
begin
  LText := Trim(ANum.Value);
  if TryStrToInt64(LText, AValue) then
    Exit(True);
  LDbl := ANum.AsDouble;
  if Frac(LDbl) <> 0 then
    Exit(False);
  if (LDbl < -9223372036854775808.0) or (LDbl >= 9223372036854775808.0) then
    Exit(False);
  AValue := Trunc(LDbl);
  Result := True;
end;

function TryParseJsonNumberToUInt64(ANum: TJSONNumber; out AValue: UInt64): Boolean;
var
  LText: string;
  LDbl: Double;
begin
  LText := Trim(ANum.Value);
  if TryStrToUInt64(LText, AValue) then
    Exit(True);
  LDbl := ANum.AsDouble;
  if (Frac(LDbl) <> 0) or (LDbl < 0) or (LDbl >= 18446744073709551616.0) then
    Exit(False);
  AValue := Trunc(LDbl);
  Result := True;
end;

function BuildScalarOrEnumSpec(AType: TRttiType; out AReason: string): TAttrTypeSpec;
var
  LOrdType: TRttiOrdinalType;
  LIdx: Integer;
  LEnumIdx: Integer;
  LFloatType: TFloatType;
begin
  Result := nil;
  AReason := '';
  if not Assigned(AType) then
  begin
    AReason := 'missing RTTI';
    Exit;
  end;

  case AType.TypeKind of
    tkInteger:
      begin
        Result := TAttrTypeSpec.Create;
        Result.Kind := avkInteger;
        Result.RttiType := AType;
        Result.ParamType := mptInteger;
        GetOrdinalBounds(TRttiOrdinalType(AType), Result.OrdMin, Result.OrdMax);
      end;
    tkInt64:
      begin
        Result := TAttrTypeSpec.Create;
        Result.RttiType := AType;
        Result.ParamType := mptInteger;
        if AType.Handle = TypeInfo(UInt64) then
          Result.Kind := avkUInt64
        else
          Result.Kind := avkInt64;
      end;
    tkFloat:
      begin
        if AType.Handle = TypeInfo(TTime) then
        begin
          AReason := 'TTime is not supported';
          Exit;
        end;
        if AType.Handle = TypeInfo(TDateTime) then
        begin
          Result := TAttrTypeSpec.Create;
          Result.Kind := avkDateTime;
          Result.RttiType := AType;
          Result.ParamType := mptDateTime;
          Exit;
        end;
        if AType.Handle = TypeInfo(TDate) then
        begin
          Result := TAttrTypeSpec.Create;
          Result.Kind := avkDate;
          Result.RttiType := AType;
          Result.ParamType := mptDate;
          Exit;
        end;
        LFloatType := TRttiFloatType(AType).FloatType;
        if not (LFloatType in [ftSingle, ftDouble, ftExtended, ftCurr]) then
        begin
          AReason := Format('unsupported float type "%s"', [AType.Name]);
          Exit;
        end;
        Result := TAttrTypeSpec.Create;
        Result.Kind := avkFloat;
        Result.RttiType := AType;
        Result.ParamType := mptNumber;
        Result.FloatType := LFloatType;
      end;
    tkUString:
      begin
        Result := TAttrTypeSpec.Create;
        Result.Kind := avkString;
        Result.RttiType := AType;
        Result.ParamType := mptString;
      end;
    tkEnumeration:
      begin
        if AType.Handle = TypeInfo(Boolean) then
        begin
          Result := TAttrTypeSpec.Create;
          Result.Kind := avkBoolean;
          Result.RttiType := AType;
          Result.ParamType := mptBoolean;
          Exit;
        end;
        if (AType.Handle = TypeInfo(ByteBool)) or
           (AType.Handle = TypeInfo(WordBool)) or
           (AType.Handle = TypeInfo(LongBool)) then
        begin
          AReason := Format('"%s" is not supported; use Boolean', [AType.Name]);
          Exit;
        end;
        LOrdType := TRttiOrdinalType(AType);
        if (LOrdType.MinValue < 0) or (LOrdType.MaxValue < LOrdType.MinValue) then
        begin
          AReason := Format('enumeration "%s" has invalid RTTI bounds', [AType.Name]);
          Exit;
        end;
        Result := TAttrTypeSpec.Create;
        Result.Kind := avkEnum;
        Result.RttiType := AType;
        Result.ParamType := mptString;
        Result.OrdMin := LOrdType.MinValue;
        Result.OrdMax := LOrdType.MaxValue;
        SetLength(Result.EnumNames, LOrdType.MaxValue - LOrdType.MinValue + 1);
        LIdx := 0;
        for LEnumIdx := LOrdType.MinValue to LOrdType.MaxValue do
        begin
          Result.EnumNames[LIdx] := GetEnumName(AType.Handle, LEnumIdx);
          Inc(LIdx);
        end;
      end;
  else
    AReason := Format('unsupported type "%s"', [AType.Name]);
  end;
end;

function BuildRecordOrFieldSpec(AType: TRttiType; ADepth: Integer;
  out AReason: string): TAttrTypeSpec; forward;

function BuildDynArraySpec(AType: TRttiType; AAllowRecords: Boolean; ADepth: Integer;
  out AReason: string): TAttrTypeSpec;
var
  LElemType: TRttiType;
  LElemSpec: TAttrTypeSpec;
begin
  Result := nil;
  AReason := '';
  if not (AType is TRttiDynamicArrayType) then
  begin
    AReason := Format('missing dynamic array RTTI for "%s"', [AType.Name]);
    Exit;
  end;
  LElemType := TRttiDynamicArrayType(AType).ElementType;
  if not Assigned(LElemType) then
  begin
    AReason := Format('missing element RTTI for "%s"', [AType.Name]);
    Exit;
  end;

  if AAllowRecords and (LElemType.TypeKind = tkRecord) then
  begin
    if ADepth + 1 > CMaxRecordDepth then
    begin
      AReason := Format('record nesting exceeds maximum depth of %d', [CMaxRecordDepth]);
      Exit;
    end;
    LElemSpec := BuildRecordOrFieldSpec(LElemType, ADepth + 1, AReason);
  end
  else
    LElemSpec := BuildScalarOrEnumSpec(LElemType, AReason);

  if not Assigned(LElemSpec) then
    Exit;

  Result := TAttrTypeSpec.Create;
  Result.Kind := avkDynArray;
  Result.RttiType := AType;
  Result.ParamType := mptArray;
  Result.ElementSpec := LElemSpec;
end;

function BuildRecordOrFieldSpec(AType: TRttiType; ADepth: Integer;
  out AReason: string): TAttrTypeSpec;
var
  LRecType: TRttiRecordType;
  LFields: TArray<TRttiField>;
  LIdx: Integer;
  LField: TRttiField;
  LFieldSpec: TAttrTypeSpec;
  LFieldEntry: TAttrFieldSpec;
begin
  Result := nil;
  AReason := '';
  if ADepth > CMaxRecordDepth then
  begin
    AReason := Format('record nesting exceeds maximum depth of %d', [CMaxRecordDepth]);
    Exit;
  end;

  if AType.TypeKind = tkRecord then
  begin
    LRecType := AType.AsRecord;
    LFields := LRecType.GetFields;
    if Length(LFields) = 0 then
    begin
      AReason := Format('record "%s" has no fields in RTTI', [AType.Name]);
      Exit;
    end;
    Result := TAttrTypeSpec.Create;
    try
      Result.Kind := avkRecord;
      Result.RttiType := AType;
      Result.ParamType := mptObject;
      for LIdx := 0 to High(LFields) do
      begin
        LField := LFields[LIdx];
        if not Assigned(LField.FieldType) then
        begin
          AReason := Format('field "%s" has no RTTI', [LField.Name]);
          FreeAndNil(Result);
          Exit;
        end;
        LFieldSpec := BuildRecordOrFieldSpec(LField.FieldType, ADepth + 1, AReason);
        if not Assigned(LFieldSpec) then
        begin
          AReason := Format('field "%s": %s', [LField.Name, AReason]);
          FreeAndNil(Result);
          Exit;
        end;
        LFieldEntry := TAttrFieldSpec.Create;
        LFieldEntry.Field := LField;
        LFieldEntry.JsonName := SnakeCaseFromPascal(LField.Name, 'F');
        LFieldEntry.TypeSpec := LFieldSpec;
        Result.Fields.Add(LFieldEntry);
      end;
    except
      Result.Free;
      raise;
    end;
    Exit;
  end;

  if AType.TypeKind = tkDynArray then
  begin
    Result := BuildDynArraySpec(AType, True, ADepth, AReason);
    Exit;
  end;

  Result := BuildScalarOrEnumSpec(AType, AReason);
end;

function BuildParamTypeSpec(AType: TRttiType; out AReason: string): TAttrTypeSpec;
var
  LClass: TClass;
  LIntfType: TRttiInterfaceType;
begin
  Result := nil;
  AReason := '';
  if not Assigned(AType) then
  begin
    AReason := 'missing RTTI';
    Exit;
  end;

  if AType.TypeKind = tkClass then
  begin
    LClass := TRttiInstanceType(AType).MetaclassType;
    if LClass = TJSONObject then
    begin
      Result := TAttrTypeSpec.Create;
      Result.Kind := avkJsonObject;
      Result.RttiType := AType;
      Result.ParamType := mptObject;
      Exit;
    end;
    if LClass = TJSONArray then
    begin
      Result := TAttrTypeSpec.Create;
      Result.Kind := avkJsonArray;
      Result.RttiType := AType;
      Result.ParamType := mptArray;
      Exit;
    end;
    AReason := Format('unsupported class parameter type "%s"', [AType.Name]);
    Exit;
  end;

  if AType.TypeKind = tkInterface then
  begin
    LIntfType := TRttiInterfaceType(AType);
    if (ifHasGuid in LIntfType.IntfFlags) and
       IsEqualGUID(LIntfType.GUID, IAefosMCPToolContext) then
    begin
      Result := TAttrTypeSpec.Create;
      Result.Kind := avkContext;
      Result.RttiType := AType;
      Exit;
    end;
    AReason := Format('unsupported interface parameter type "%s"', [AType.Name]);
    Exit;
  end;

  if AType.TypeKind = tkDynArray then
  begin
    Result := BuildDynArraySpec(AType, False, 0, AReason);
    Exit;
  end;

  Result := BuildScalarOrEnumSpec(AType, AReason);
end;

function BuildReturnTypeSpec(AType: TRttiType; out AReason: string): TAttrTypeSpec;
var
  LClass: TClass;
begin
  Result := nil;
  AReason := '';
  if not Assigned(AType) then
  begin
    Result := TAttrTypeSpec.Create;
    Result.Kind := avkNone;
    Exit;
  end;

  if AType.Handle = TypeInfo(TAefosMCPToolResult) then
  begin
    Result := TAttrTypeSpec.Create;
    Result.Kind := avkToolResult;
    Result.RttiType := AType;
    Exit;
  end;

  if AType.TypeKind = tkClass then
  begin
    LClass := TRttiInstanceType(AType).MetaclassType;
    if LClass = TJSONObject then
    begin
      Result := TAttrTypeSpec.Create;
      Result.Kind := avkJsonObject;
      Result.RttiType := AType;
      Exit;
    end;
    if LClass = TJSONArray then
    begin
      Result := TAttrTypeSpec.Create;
      Result.Kind := avkJsonArray;
      Result.RttiType := AType;
      Exit;
    end;
    AReason := Format('unsupported return class "%s"', [AType.Name]);
    Exit;
  end;

  if AType.TypeKind = tkRecord then
  begin
    Result := BuildRecordOrFieldSpec(AType, 1, AReason);
    Exit;
  end;

  if AType.TypeKind = tkDynArray then
  begin
    Result := BuildDynArraySpec(AType, True, 0, AReason);
    Exit;
  end;

  Result := BuildScalarOrEnumSpec(AType, AReason);
end;

function TryMakeFloatValue(AFloatType: TFloatType; ADouble: Double; out AValue: TValue): Boolean;
const
  // A Double near the Currency limit is a multiple of 0.125. The exact limit
  // would round up on Win64 and let an overflow turn into a negative amount.
  CCurrencyLimit = 922337203685477.5;
var
  LSingle: Single;
  LExt: Extended;
  LCurr: Currency;
begin
  if IsNan(ADouble) or IsInfinite(ADouble) then
    Exit(False);
  Result := True;
  case AFloatType of
    ftSingle:
      begin
        if Abs(ADouble) > MaxSingle then
          Exit(False);
        LSingle := ADouble;
        AValue := TValue.From<Single>(LSingle);
      end;
    ftDouble:
      AValue := TValue.From<Double>(ADouble);
    ftExtended:
      begin
        LExt := ADouble;
        AValue := TValue.From<Extended>(LExt);
      end;
    ftCurr:
      begin
        if Abs(ADouble) >= CCurrencyLimit then
          Exit(False);
        LCurr := ADouble;
        AValue := TValue.From<Currency>(LCurr);
      end;
  else
    Result := False;
  end;
end;

function TryConvertDefaultToValue(ASpec: TAttrTypeSpec; var ADefaultText: string;
  out AValue: TValue): Boolean;
var
  LTrimmed: string;
  LInt64Val: Int64;
  LUInt64Val: UInt64;
  LDblVal: Double;
  LDtVal: TDateTime;
  LIdx: Integer;
  LOrdVal: Int64;
begin
  Result := False;
  AValue := TValue.Empty;
  LTrimmed := Trim(ADefaultText);

  case ASpec.Kind of
    avkInteger:
      begin
        if not TryStrToInt64(LTrimmed, LInt64Val) then
          Exit(False);
        if (LInt64Val < ASpec.OrdMin) or (LInt64Val > ASpec.OrdMax) then
          Exit(False);
        AValue := TValue.FromOrdinal(ASpec.RttiType.Handle, LInt64Val);
        Result := True;
      end;
    avkInt64:
      begin
        if not TryStrToInt64(LTrimmed, LInt64Val) then
          Exit(False);
        AValue := TValue.From<Int64>(LInt64Val);
        Result := True;
      end;
    avkUInt64:
      begin
        if not TryStrToUInt64(LTrimmed, LUInt64Val) then
          Exit(False);
        AValue := TValue.From<UInt64>(LUInt64Val);
        Result := True;
      end;
    avkFloat:
      begin
        if not TryParseInvariantDouble(LTrimmed, LDblVal) then
          Exit(False);
        Result := TryMakeFloatValue(ASpec.FloatType, LDblVal, AValue);
      end;
    avkString:
      begin
        AValue := TValue.From<string>(ADefaultText);
        Result := True;
      end;
    avkBoolean:
      begin
        if SameText(LTrimmed, 'true') or (LTrimmed = '1') then
        begin
          AValue := TValue.From<Boolean>(True);
          Result := True;
        end
        else if SameText(LTrimmed, 'false') or (LTrimmed = '0') then
        begin
          AValue := TValue.From<Boolean>(False);
          Result := True;
        end;
      end;
    avkDateTime:
      begin
        if not TryParseIsoDateTime(ADefaultText, LDtVal) then
          Exit(False);
        TValue.Make(@LDtVal, ASpec.RttiType.Handle, AValue);
        Result := True;
      end;
    avkDate:
      begin
        if not TryParseIsoDateTime(ADefaultText, LDtVal) then
          Exit(False);
        LDtVal := Trunc(LDtVal);
        TValue.Make(@LDtVal, ASpec.RttiType.Handle, AValue);
        Result := True;
      end;
    avkEnum:
      begin
        for LIdx := 0 to High(ASpec.EnumNames) do
        begin
          if SameText(ASpec.EnumNames[LIdx], ADefaultText) then
          begin
            ADefaultText := ASpec.EnumNames[LIdx];
            LOrdVal := ASpec.OrdMin + LIdx;
            AValue := TValue.FromOrdinal(ASpec.RttiType.Handle, LOrdVal);
            Exit(True);
          end;
        end;
      end;
  end;
end;

function JsonToTValue(ASpec: TAttrTypeSpec; AJsonVal: TJSONValue;
  const AParamName: string): TValue;
var
  LInt64Val: Int64;
  LUInt64Val: UInt64;
  LDblVal: Double;
  LDtVal: TDateTime;
  LIdx: Integer;
  LFound: Boolean;
  LArr: TJSONArray;
  LLen: NativeInt;
  LElemVal: TValue;
  LStr: string;
begin
  Result := TValue.Empty;
  case ASpec.Kind of
    avkInteger:
      begin
        if not (AJsonVal is TJSONNumber) then
          raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be integer', [AParamName]);
        if not TryParseJsonNumberToInt64(TJSONNumber(AJsonVal), LInt64Val) then
          raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be integer', [AParamName]);
        if (LInt64Val < ASpec.OrdMin) or (LInt64Val > ASpec.OrdMax) then
          raise EAefosMCPInvalidParams.CreateFmt(
            'Parameter "%s" value %d is out of range [%d..%d]',
            [AParamName, LInt64Val, ASpec.OrdMin, ASpec.OrdMax]);
        Result := TValue.FromOrdinal(ASpec.RttiType.Handle, LInt64Val);
      end;
    avkInt64:
      begin
        if not (AJsonVal is TJSONNumber) then
          raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be integer', [AParamName]);
        if not TryParseJsonNumberToInt64(TJSONNumber(AJsonVal), LInt64Val) then
          raise EAefosMCPInvalidParams.CreateFmt(
            'Parameter "%s" is out of Int64 range or not an integer', [AParamName]);
        Result := TValue.From<Int64>(LInt64Val);
      end;
    avkUInt64:
      begin
        if not (AJsonVal is TJSONNumber) then
          raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be integer', [AParamName]);
        if not TryParseJsonNumberToUInt64(TJSONNumber(AJsonVal), LUInt64Val) then
          raise EAefosMCPInvalidParams.CreateFmt(
            'Parameter "%s" is out of UInt64 range or not an integer', [AParamName]);
        Result := TValue.From<UInt64>(LUInt64Val);
      end;
    avkFloat:
      begin
        if not (AJsonVal is TJSONNumber) then
          raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be number', [AParamName]);
        if not TryParseInvariantDouble(TJSONNumber(AJsonVal).Value, LDblVal) then
          raise EAefosMCPInvalidParams.CreateFmt(
            'Parameter "%s" value is out of range', [AParamName]);
        if not TryMakeFloatValue(ASpec.FloatType, LDblVal, Result) then
          raise EAefosMCPInvalidParams.CreateFmt(
            'Parameter "%s" value is out of range', [AParamName]);
      end;
    avkString:
      begin
        if not AefosMCPIsJsonString(AJsonVal) then
          raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be string', [AParamName]);
        Result := TValue.From<string>(TJSONString(AJsonVal).Value);
      end;
    avkBoolean:
      begin
        if not (AJsonVal is TJSONBool) then
          raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be boolean', [AParamName]);
        Result := TValue.From<Boolean>(TJSONBool(AJsonVal).AsBoolean);
      end;
    avkDateTime:
      begin
        if not AefosMCPIsJsonString(AJsonVal) then
          raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be an ISO 8601 date', [AParamName]);
        if not TryParseIsoDateTime(TJSONString(AJsonVal).Value, LDtVal) then
          raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be an ISO 8601 date', [AParamName]);
        TValue.Make(@LDtVal, ASpec.RttiType.Handle, Result);
      end;
    avkDate:
      begin
        if not AefosMCPIsJsonString(AJsonVal) then
          raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be an ISO 8601 date', [AParamName]);
        if not TryParseIsoDateTime(TJSONString(AJsonVal).Value, LDtVal) then
          raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be an ISO 8601 date', [AParamName]);
        LDtVal := Trunc(LDtVal);
        TValue.Make(@LDtVal, ASpec.RttiType.Handle, Result);
      end;
    avkEnum:
      begin
        if not AefosMCPIsJsonString(AJsonVal) then
          raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be string', [AParamName]);
        LStr := TJSONString(AJsonVal).Value;
        LFound := False;
        for LIdx := 0 to High(ASpec.EnumNames) do
        begin
          if SameText(ASpec.EnumNames[LIdx], LStr) then
          begin
            Result := TValue.FromOrdinal(ASpec.RttiType.Handle, ASpec.OrdMin + LIdx);
            LFound := True;
            Break;
          end;
        end;
        if not LFound then
          raise EAefosMCPInvalidParams.CreateFmt(
            'Parameter "%s" has invalid enum value "%s"', [AParamName, LStr]);
      end;
    avkJsonObject:
      begin
        if not (AJsonVal is TJSONObject) then
          raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be object', [AParamName]);
        Result := TValue.From<TJSONObject>(TJSONObject(AJsonVal));
      end;
    avkJsonArray:
      begin
        if not (AJsonVal is TJSONArray) then
          raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be array', [AParamName]);
        Result := TValue.From<TJSONArray>(TJSONArray(AJsonVal));
      end;
    avkDynArray:
      begin
        if not (AJsonVal is TJSONArray) then
          raise EAefosMCPInvalidParams.CreateFmt('Parameter "%s" must be array', [AParamName]);
        LArr := TJSONArray(AJsonVal);
        TValue.Make(nil, ASpec.RttiType.Handle, Result);
        LLen := LArr.Count;
        if LLen > 0 then
        begin
          DynArraySetLength(PPointer(Result.GetReferenceToRawData)^,
            ASpec.RttiType.Handle, 1, @LLen);
          for LIdx := 0 to LArr.Count - 1 do
          begin
            LElemVal := JsonToTValue(ASpec.ElementSpec, LArr.Items[LIdx],
              Format('%s[%d]', [AParamName, LIdx]));
            Result.SetArrayElement(LIdx, LElemVal);
          end;
        end;
      end;
  end;
end;

function TValueToJsonValue(ASpec: TAttrTypeSpec; const AValue: TValue): TJSONValue;
var
  LObj: TJSONObject;
  LArr: TJSONArray;
  LIdx: Integer;
  LFieldEntry: TAttrFieldSpec;
  LFieldVal: TValue;
  LLen: Integer;
  LElemVal: TValue;
  LUIntVal: UInt64;
  LFloatStr: string;
begin
  case ASpec.Kind of
    avkInteger, avkInt64:
      Result := TJSONNumber.Create(AValue.AsInt64);
    avkUInt64:
      begin
        LUIntVal := AValue.AsType<UInt64>;
        if LUIntVal <= UInt64(High(Int64)) then
          Result := TJSONNumber.Create(Int64(LUIntVal))
        else
          Result := TJSONNumber.Create(UIntToStr(LUIntVal));
      end;
    avkFloat:
      begin
        if TryFloatToInvariantString(AValue, ASpec.FloatType, LFloatStr) then
          Result := TJSONNumber.Create(LFloatStr)
        else
          Result := TJSONNull.Create;
      end;
    avkString:
      Result := TJSONString.Create(AValue.AsString);
    avkBoolean:
      Result := TJSONBool.Create(AValue.AsBoolean);
    avkDateTime:
      Result := TJSONString.Create(DateTimeToIsoString(AValue.AsType<TDateTime>, False));
    avkDate:
      Result := TJSONString.Create(DateTimeToIsoString(AValue.AsType<TDate>, True));
    avkEnum:
      Result := TJSONString.Create(GetEnumName(ASpec.RttiType.Handle, AValue.AsOrdinal));
    avkRecord:
      begin
        LObj := TJSONObject.Create;
        try
          for LIdx := 0 to ASpec.Fields.Count - 1 do
          begin
            LFieldEntry := ASpec.Fields[LIdx];
            LFieldVal := LFieldEntry.Field.GetValue(AValue.GetReferenceToRawData);
            LObj.AddPair(LFieldEntry.JsonName,
              TValueToJsonValue(LFieldEntry.TypeSpec, LFieldVal));
          end;
        except
          LObj.Free;
          raise;
        end;
        Result := LObj;
      end;
    avkDynArray:
      begin
        LArr := TJSONArray.Create;
        try
          LLen := AValue.GetArrayLength;
          for LIdx := 0 to LLen - 1 do
          begin
            LElemVal := AValue.GetArrayElement(LIdx);
            LArr.AddElement(TValueToJsonValue(ASpec.ElementSpec, LElemVal));
          end;
        except
          LArr.Free;
          raise;
        end;
        Result := LArr;
      end;
  else
    Result := TJSONNull.Create;
  end;
end;

function TValueToToolResult(ASpec: TAttrTypeSpec; const AValue: TValue;
  const AToolName: string): TAefosMCPToolResult;
var
  LObj: TJSONObject;
  LArr: TJSONArray;
  LFloatStr: string;
begin
  case ASpec.Kind of
    avkNone:
      Result := TAefosMCPToolResult.Text('OK');
    avkString:
      Result := TAefosMCPToolResult.Text(AValue.AsString);
    avkInteger, avkInt64:
      Result := TAefosMCPToolResult.Text(IntToStr(AValue.AsInt64));
    avkUInt64:
      Result := TAefosMCPToolResult.Text(UIntToStr(AValue.AsType<UInt64>));
    avkFloat:
      begin
        if not TryFloatToInvariantString(AValue, ASpec.FloatType, LFloatStr) then
          raise EAefosMCPAttributeError.CreateFmt(
            'Tool "%s" returned non-finite float (NaN or Infinity)', [AToolName]);
        Result := TAefosMCPToolResult.Text(LFloatStr);
      end;
    avkBoolean:
      if AValue.AsBoolean then
        Result := TAefosMCPToolResult.Text('true')
      else
        Result := TAefosMCPToolResult.Text('false');
    avkDateTime:
      Result := TAefosMCPToolResult.Text(DateTimeToIsoString(AValue.AsType<TDateTime>, False));
    avkDate:
      Result := TAefosMCPToolResult.Text(DateTimeToIsoString(AValue.AsType<TDate>, True));
    avkEnum:
      Result := TAefosMCPToolResult.Text(GetEnumName(ASpec.RttiType.Handle, AValue.AsOrdinal));
    avkToolResult:
      Result := AValue.AsType<TAefosMCPToolResult>;
    avkJsonObject:
      begin
        LObj := AValue.AsType<TJSONObject>;
        if not Assigned(LObj) then
          Result := TAefosMCPToolResult.Error(
            Format('Tool "%s" returned nil', [AToolName]))
        else
          Result := TAefosMCPToolResult.Structured(LObj, True);
      end;
    avkJsonArray:
      begin
        LArr := AValue.AsType<TJSONArray>;
        if not Assigned(LArr) then
          Result := TAefosMCPToolResult.Error(
            Format('Tool "%s" returned nil', [AToolName]))
        else
          Result := TAefosMCPToolResult.Json(LArr, True);
      end;
    avkRecord:
      begin
        LObj := TJSONObject(TValueToJsonValue(ASpec, AValue));
        Result := TAefosMCPToolResult.Structured(LObj, True);
      end;
    avkDynArray:
      begin
        LArr := TJSONArray(TValueToJsonValue(ASpec, AValue));
        Result := TAefosMCPToolResult.Json(LArr, True);
      end;
  else
    Result := TAefosMCPToolResult.Error(
      Format('Tool "%s" has unsupported return kind', [AToolName]));
  end;
end;

{ Attributes }

constructor MCPToolAttribute.Create(const AName, ADescription: string;
  ARisk: TAefosMCPRiskLevel);
begin
  inherited Create;
  FName := AName;
  FDescription := ADescription;
  FRisk := ARisk;
end;

constructor MCPTitleAttribute.Create(const ATitle: string);
begin
  inherited Create;
  FTitle := ATitle;
end;

constructor MCPScopesAttribute.Create(const AScopes: string);
begin
  inherited Create;
  FScopes := AScopes;
end;

constructor MCPUiAttribute.Create(const AResourceUri: string);
begin
  inherited Create;
  FResourceUri := AResourceUri;
  FVisibility := '';
  FHasVisibility := False;
end;

constructor MCPUiAttribute.Create(const AResourceUri, AVisibility: string);
begin
  inherited Create;
  FResourceUri := AResourceUri;
  FVisibility := AVisibility;
  FHasVisibility := True;
end;

constructor MCPCacheAttribute.Create(ASeconds: Integer);
begin
  inherited Create;
  FSeconds := ASeconds;
end;

constructor MCPParamAttribute.Create(const ADescription: string);
begin
  inherited Create;
  FName := '';
  FDescription := ADescription;
  FHasExplicitName := False;
end;

constructor MCPParamAttribute.Create(const AName, ADescription: string);
begin
  inherited Create;
  FName := AName;
  FDescription := ADescription;
  FHasExplicitName := True;
end;

constructor MCPOptionalAttribute.Create;
begin
  inherited Create;
  FDefaultValue := '';
  FHasDefault := False;
end;

constructor MCPOptionalAttribute.Create(const ADefault: string);
begin
  inherited Create;
  FDefaultValue := ADefault;
  FHasDefault := True;
end;

{ Spec classes }

constructor TAttrTypeSpec.Create;
begin
  inherited Create;
  Fields := TObjectList<TAttrFieldSpec>.Create(True);
end;

destructor TAttrTypeSpec.Destroy;
begin
  FreeAndNil(ElementSpec);
  FreeAndNil(Fields);
  inherited Destroy;
end;

destructor TAttrFieldSpec.Destroy;
begin
  FreeAndNil(TypeSpec);
  inherited Destroy;
end;

destructor TAttrParamSpec.Destroy;
begin
  FreeAndNil(TypeSpec);
  inherited Destroy;
end;

constructor TAttrMethodSpec.Create;
begin
  inherited Create;
  OpenWorld := True;
  Params := TObjectList<TAttrParamSpec>.Create(True);
end;

destructor TAttrMethodSpec.Destroy;
begin
  FreeAndNil(ReturnSpec);
  FreeAndNil(Params);
  inherited Destroy;
end;

{ TAefosMCPMethodBinder }

constructor TAefosMCPMethodBinder.Create(AInstance: TObject; AMethod: TRttiMethod;
  const AToolName: string; AParams: TObjectList<TAttrParamSpec>;
  AReturnSpec: TAttrTypeSpec);
begin
  inherited Create;
  FInstance := AInstance;
  FMethod := AMethod;
  FToolName := AToolName;
  FParams := AParams;
  FReturnSpec := AReturnSpec;
end;

destructor TAefosMCPMethodBinder.Destroy;
begin
  FreeAndNil(FReturnSpec);
  FreeAndNil(FParams);
  inherited Destroy;
end;

procedure TAefosMCPMethodBinder.Execute(Sender: TObject;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var AResult: TAefosMCPToolResult);
var
  LArgs: TArray<TValue>;
  LIdx: Integer;
  LParamSpec: TAttrParamSpec;
  LJsonVal: TJSONValue;
  LRetVal: TValue;
begin
  SetLength(LArgs, FParams.Count);
  for LIdx := 0 to FParams.Count - 1 do
  begin
    LParamSpec := FParams[LIdx];
    if LParamSpec.TypeSpec.Kind = avkContext then
    begin
      LArgs[LIdx] := TValue.From<IAefosMCPToolContext>(AContext);
      Continue;
    end;

    LJsonVal := nil;
    if Assigned(AParams) then
      LJsonVal := AParams.GetValue(LParamSpec.ExposedName);

    if (not Assigned(LJsonVal)) or (LJsonVal is TJSONNull) then
    begin
      if LParamSpec.Required then
        raise EAefosMCPInvalidParams.CreateFmt(
          'Parameter "%s" is required', [LParamSpec.ExposedName]);
      if LParamSpec.HasDefault then
        LArgs[LIdx] := LParamSpec.DefaultValue
      else
        TValue.Make(nil, LParamSpec.TypeSpec.RttiType.Handle, LArgs[LIdx]);
    end
    else
      LArgs[LIdx] := JsonToTValue(LParamSpec.TypeSpec, LJsonVal, LParamSpec.ExposedName);
  end;

  LRetVal := FMethod.Invoke(FInstance, LArgs);
  AResult := TValueToToolResult(FReturnSpec, LRetVal, FToolName);
end;

{ Inspection & Validation }

function FindOrphanToolAttrName(const AAttrs: TArray<TCustomAttribute>): string;
var
  LIdx: Integer;
  LAttr: TCustomAttribute;
begin
  Result := '';
  for LIdx := 0 to High(AAttrs) do
  begin
    LAttr := AAttrs[LIdx];
    if (LAttr is MCPTitleAttribute) or (LAttr is MCPIdempotentAttribute) or
       (LAttr is MCPClosedWorldAttribute) or (LAttr is MCPScopesAttribute) or
       (LAttr is MCPUiAttribute) or (LAttr is MCPCacheAttribute) then
      Exit(LAttr.ClassName);
  end;
end;

function ParseUiVisibilityString(const AClassName, AMethodName, AValue: string): TAefosMCPUiVisibility;
var
  LParts: TArray<string>;
  LIdx: Integer;
  LToken: string;
begin
  Result := [];
  if Trim(AValue) = '' then
    raise EAefosMCPAttributeError.CreateFmt(
      '%s.%s: MCPUi visibility cannot be empty', [AClassName, AMethodName]);
  LParts := AValue.Split([',']);
  for LIdx := 0 to High(LParts) do
  begin
    LToken := LowerCase(Trim(LParts[LIdx]));
    if LToken = 'model' then
      Include(Result, muvModel)
    else if LToken = 'app' then
      Include(Result, muvApp)
    else
      raise EAefosMCPAttributeError.CreateFmt(
        '%s.%s: invalid MCPUi visibility "%s" (expected model, app, or model,app)',
        [AClassName, AMethodName, AValue]);
  end;
  if Result = [] then
    raise EAefosMCPAttributeError.CreateFmt(
      '%s.%s: MCPUi visibility cannot be empty', [AClassName, AMethodName]);
end;

function InspectMethod(const AClassName: string; AMethod: TRttiMethod;
  AToolSet: TAefosMCPToolSet; ASeenToolNames: TList<string>;
  AOutList: TObjectList<TAttrMethodSpec>): Boolean;
var
  LAttrs: TArray<TCustomAttribute>;
  LToolAttr: MCPToolAttribute;
  LToolCount: Integer;
  LUiAttr: MCPUiAttribute;
  LUiCount: Integer;
  LCacheAttr: MCPCacheAttribute;
  LCacheCount: Integer;
  LTitle: string;
  LIdempotent: Boolean;
  LOpenWorld: Boolean;
  LScopes: string;
  LUiUri: string;
  LUiVisibility: TAefosMCPUiVisibility;
  LCacheSeconds: Integer;
  LIdx: Integer;
  LAttr: TCustomAttribute;
  LOrphanAttr: string;
  LRttiParams: TArray<TRttiParameter>;
  LParam: TRttiParameter;
  LPAttrs: TArray<TCustomAttribute>;
  LPAttrIdx: Integer;
  LParamAttr: MCPParamAttribute;
  LOptAttr: MCPOptionalAttribute;
  LSpec: TAttrMethodSpec;
  LParamSpec: TAttrParamSpec;
  LTypeSpec: TAttrTypeSpec;
  LReason: string;
  LContextCount: Integer;
  LExposedNames: TList<string>;
  LExposedIdx: Integer;
  LNameIdx: Integer;
  LDefaultText: string;
  LDefaultVal: TValue;
begin
  Result := False;
  LAttrs := AMethod.GetAttributes;
  LToolAttr := nil;
  LToolCount := 0;
  LUiAttr := nil;
  LUiCount := 0;
  LCacheAttr := nil;
  LCacheCount := 0;
  LTitle := '';
  LIdempotent := False;
  LOpenWorld := True;
  LScopes := '';
  LUiUri := '';
  LUiVisibility := [muvModel, muvApp];
  LCacheSeconds := 0;

  for LIdx := 0 to High(LAttrs) do
  begin
    LAttr := LAttrs[LIdx];
    if LAttr is MCPToolAttribute then
    begin
      Inc(LToolCount);
      if LToolAttr = nil then
        LToolAttr := MCPToolAttribute(LAttr);
    end
    else if LAttr is MCPTitleAttribute then
      LTitle := MCPTitleAttribute(LAttr).Title
    else if LAttr is MCPIdempotentAttribute then
      LIdempotent := True
    else if LAttr is MCPClosedWorldAttribute then
      LOpenWorld := False
    else if LAttr is MCPScopesAttribute then
      LScopes := MCPScopesAttribute(LAttr).Scopes
    else if LAttr is MCPUiAttribute then
    begin
      Inc(LUiCount);
      if LUiAttr = nil then
        LUiAttr := MCPUiAttribute(LAttr);
    end
    else if LAttr is MCPCacheAttribute then
    begin
      Inc(LCacheCount);
      if LCacheAttr = nil then
        LCacheAttr := MCPCacheAttribute(LAttr);
    end;
  end;

  if LToolCount > 1 then
    raise EAefosMCPAttributeError.CreateFmt(
      '%s.%s: multiple MCPTool attributes are not allowed on the same method',
      [AClassName, AMethod.Name]);

  if LUiCount > 1 then
    raise EAefosMCPAttributeError.CreateFmt(
      '%s.%s: multiple MCPUi attributes are not allowed on the same method',
      [AClassName, AMethod.Name]);

  if LCacheCount > 1 then
    raise EAefosMCPAttributeError.CreateFmt(
      '%s.%s: multiple MCPCache attributes are not allowed on the same method',
      [AClassName, AMethod.Name]);

  LRttiParams := AMethod.GetParameters;

  if LToolAttr = nil then
  begin
    LOrphanAttr := FindOrphanToolAttrName(LAttrs);
    if LOrphanAttr <> '' then
      raise EAefosMCPAttributeError.CreateFmt(
        '%s.%s: %s requires MCPTool on the method',
        [AClassName, AMethod.Name, LOrphanAttr]);

    for LIdx := 0 to High(LRttiParams) do
    begin
      LParam := LRttiParams[LIdx];
      LPAttrs := LParam.GetAttributes;
      for LPAttrIdx := 0 to High(LPAttrs) do
      begin
        if (LPAttrs[LPAttrIdx] is MCPParamAttribute) or
           (LPAttrs[LPAttrIdx] is MCPOptionalAttribute) then
          raise EAefosMCPAttributeError.CreateFmt(
            '%s.%s (parameter %s): %s requires MCPTool on the method',
            [AClassName, AMethod.Name, LParam.Name, LPAttrs[LPAttrIdx].ClassName]);
      end;
    end;
    Exit(False);
  end;

  if (AMethod.MethodKind in [mkConstructor, mkDestructor, mkClassProcedure, mkClassFunction]) or
     AMethod.IsClassMethod or AMethod.IsStatic then
    raise EAefosMCPAttributeError.CreateFmt(
      '%s.%s: MCPTool cannot be applied to a constructor, destructor, class method, or static method',
      [AClassName, AMethod.Name]);

  if not IsValidMCPToolName(LToolAttr.Name) then
    raise EAefosMCPAttributeError.CreateFmt(
      '%s.%s: invalid tool name "%s"', [AClassName, AMethod.Name, LToolAttr.Name]);

  if Trim(LToolAttr.Description) = '' then
    raise EAefosMCPAttributeError.CreateFmt(
      '%s.%s: tool description cannot be empty', [AClassName, AMethod.Name]);

  if AToolSet.Tools.FindByName(LToolAttr.Name) <> nil then
    raise EAefosMCPAttributeError.CreateFmt(
      '%s.%s: duplicate tool name "%s" already exists in tool set',
      [AClassName, AMethod.Name, LToolAttr.Name]);

  for LNameIdx := 0 to ASeenToolNames.Count - 1 do
  begin
    if SameText(ASeenToolNames[LNameIdx], LToolAttr.Name) then
      raise EAefosMCPAttributeError.CreateFmt(
        '%s.%s: duplicate tool name "%s" in class',
        [AClassName, AMethod.Name, LToolAttr.Name]);
  end;
  ASeenToolNames.Add(LToolAttr.Name);

  if Assigned(LUiAttr) then
  begin
    LUiUri := Trim(LUiAttr.ResourceUri);
    if Copy(LUiUri, 1, 5) <> 'ui://' then
      raise EAefosMCPAttributeError.CreateFmt(
        '%s.%s: MCPUi resource URI "%s" must start with "ui://"',
        [AClassName, AMethod.Name, LUiAttr.ResourceUri]);
    if LUiAttr.HasVisibility then
      LUiVisibility := ParseUiVisibilityString(AClassName, AMethod.Name, LUiAttr.Visibility)
    else
      LUiVisibility := [muvModel, muvApp];
  end;

  if Assigned(LCacheAttr) then
  begin
    if LCacheAttr.Seconds <= 0 then
      raise EAefosMCPAttributeError.CreateFmt(
        '%s.%s: MCPCache TTL must be greater than 0 seconds (got %d)',
        [AClassName, AMethod.Name, LCacheAttr.Seconds]);
    LCacheSeconds := LCacheAttr.Seconds;
  end;

  LSpec := TAttrMethodSpec.Create;
  LExposedNames := TList<string>.Create;
  try
    LSpec.Method := AMethod;
    LSpec.ToolName := LToolAttr.Name;
    LSpec.Title := LTitle;
    LSpec.Description := LToolAttr.Description;
    LSpec.Risk := LToolAttr.Risk;
    LSpec.Idempotent := LIdempotent;
    LSpec.OpenWorld := LOpenWorld;
    LSpec.RequiredScopes := LScopes;
    LSpec.UiResourceUri := LUiUri;
    LSpec.UiVisibility := LUiVisibility;
    LSpec.CacheTtlSeconds := LCacheSeconds;

    LContextCount := 0;
    for LIdx := 0 to High(LRttiParams) do
    begin
      LParam := LRttiParams[LIdx];

      if (pfVar in LParam.Flags) or (pfOut in LParam.Flags) then
        raise EAefosMCPAttributeError.CreateFmt(
          '%s.%s (parameter %s): var and out parameters are not supported',
          [AClassName, AMethod.Name, LParam.Name]);

      if pfArray in LParam.Flags then
        raise EAefosMCPAttributeError.CreateFmt(
          '%s.%s (parameter %s): open array parameters are not supported',
          [AClassName, AMethod.Name, LParam.Name]);

      if not Assigned(LParam.ParamType) then
        raise EAefosMCPAttributeError.CreateFmt(
          '%s.%s (parameter %s): untyped parameter or missing RTTI',
          [AClassName, AMethod.Name, LParam.Name]);

      LTypeSpec := BuildParamTypeSpec(LParam.ParamType, LReason);
      if not Assigned(LTypeSpec) then
        raise EAefosMCPAttributeError.CreateFmt(
          '%s.%s (parameter %s): %s', [AClassName, AMethod.Name, LParam.Name, LReason]);

      LPAttrs := LParam.GetAttributes;
      LParamAttr := nil;
      LOptAttr := nil;
      for LPAttrIdx := 0 to High(LPAttrs) do
      begin
        if LPAttrs[LPAttrIdx] is MCPParamAttribute then
        begin
          if LParamAttr <> nil then
          begin
            LTypeSpec.Free;
            raise EAefosMCPAttributeError.CreateFmt(
              '%s.%s (parameter %s): multiple MCPParam attributes are not allowed on the same parameter',
              [AClassName, AMethod.Name, LParam.Name]);
          end;
          LParamAttr := MCPParamAttribute(LPAttrs[LPAttrIdx]);
        end
        else if LPAttrs[LPAttrIdx] is MCPOptionalAttribute then
        begin
          if LOptAttr <> nil then
          begin
            LTypeSpec.Free;
            raise EAefosMCPAttributeError.CreateFmt(
              '%s.%s (parameter %s): multiple MCPOptional attributes are not allowed on the same parameter',
              [AClassName, AMethod.Name, LParam.Name]);
          end;
          LOptAttr := MCPOptionalAttribute(LPAttrs[LPAttrIdx]);
        end;
      end;

      if LTypeSpec.Kind = avkContext then
      begin
        if Assigned(LParamAttr) or Assigned(LOptAttr) then
        begin
          LTypeSpec.Free;
          raise EAefosMCPAttributeError.CreateFmt(
            '%s.%s (parameter %s): injected IAefosMCPToolContext cannot have MCPParam or MCPOptional',
            [AClassName, AMethod.Name, LParam.Name]);
        end;
        Inc(LContextCount);
        if LContextCount > 1 then
        begin
          LTypeSpec.Free;
          raise EAefosMCPAttributeError.CreateFmt(
            '%s.%s (parameter %s): at most one IAefosMCPToolContext parameter is allowed',
            [AClassName, AMethod.Name, LParam.Name]);
        end;
        LParamSpec := TAttrParamSpec.Create;
        LParamSpec.PascalName := LParam.Name;
        LParamSpec.TypeSpec := LTypeSpec;
        LSpec.Params.Add(LParamSpec);
        Continue;
      end;

      LParamSpec := TAttrParamSpec.Create;
      try
        LParamSpec.PascalName := LParam.Name;
        LParamSpec.TypeSpec := LTypeSpec;
        if Assigned(LParamAttr) then
        begin
          if Trim(LParamAttr.Description) = '' then
            raise EAefosMCPAttributeError.CreateFmt(
              '%s.%s (parameter %s): MCPParam description cannot be empty',
              [AClassName, AMethod.Name, LParam.Name]);
          LParamSpec.Description := LParamAttr.Description;
          if LParamAttr.HasExplicitName then
          begin
            if Trim(LParamAttr.Name) = '' then
              raise EAefosMCPAttributeError.CreateFmt(
                '%s.%s (parameter %s): MCPParam explicit name cannot be empty',
                [AClassName, AMethod.Name, LParam.Name]);
            LParamSpec.ExposedName := LParamAttr.Name;
          end
          else
            LParamSpec.ExposedName := AefosMCPParamNameFromPascal(LParam.Name);
        end
        else
          LParamSpec.ExposedName := AefosMCPParamNameFromPascal(LParam.Name);

        for LExposedIdx := 0 to LExposedNames.Count - 1 do
        begin
          if SameText(LExposedNames[LExposedIdx], LParamSpec.ExposedName) then
            raise EAefosMCPAttributeError.CreateFmt(
              '%s.%s (parameter %s): duplicate exposed parameter name "%s"',
              [AClassName, AMethod.Name, LParam.Name, LParamSpec.ExposedName]);
        end;
        LExposedNames.Add(LParamSpec.ExposedName);

        if Assigned(LOptAttr) then
        begin
          LParamSpec.Required := False;
          LParamSpec.HasDefault := LOptAttr.HasDefault;
          LDefaultText := LOptAttr.DefaultValue;
          if LOptAttr.HasDefault then
          begin
            if LTypeSpec.Kind in [avkJsonObject, avkJsonArray, avkDynArray] then
              raise EAefosMCPAttributeError.CreateFmt(
                '%s.%s (parameter %s): MCPOptional default value is not supported for JSON or array parameters',
                [AClassName, AMethod.Name, LParam.Name]);
            if not TryConvertDefaultToValue(LTypeSpec, LDefaultText, LDefaultVal) then
              raise EAefosMCPAttributeError.CreateFmt(
                '%s.%s (parameter %s): default value "%s" does not convert to %s',
                [AClassName, AMethod.Name, LParam.Name, LOptAttr.DefaultValue, LParam.ParamType.Name]);
            LParamSpec.DefaultText := LDefaultText;
            LParamSpec.DefaultValue := LDefaultVal;
          end;
        end
        else
          LParamSpec.Required := True;

        LSpec.Params.Add(LParamSpec);
      except
        LParamSpec.Free;
        raise;
      end;
    end;

    LSpec.ReturnSpec := BuildReturnTypeSpec(AMethod.ReturnType, LReason);
    if not Assigned(LSpec.ReturnSpec) then
      raise EAefosMCPAttributeError.CreateFmt(
        '%s.%s: %s', [AClassName, AMethod.Name, LReason]);

    AOutList.Add(LSpec);
    LSpec := nil;
    Result := True;
  finally
    LExposedNames.Free;
    LSpec.Free;
  end;
end;

procedure PopulateToolParamItem(AItem: TAefosMCPParamItem; AParm: TAttrParamSpec);
var
  LIdx: Integer;
  LEnumTarget: TAttrTypeSpec;
begin
  AItem.Name := AParm.ExposedName;
  AItem.Description := AParm.Description;
  AItem.ParamType := AParm.TypeSpec.ParamType;
  AItem.Required := AParm.Required;
  if AParm.HasDefault then
    AItem.DefaultValue := AParm.DefaultText;

  if AParm.TypeSpec.Kind = avkDynArray then
  begin
    AItem.ItemType := AParm.TypeSpec.ElementSpec.ParamType;
    LEnumTarget := AParm.TypeSpec.ElementSpec;
  end
  else
    LEnumTarget := AParm.TypeSpec;

  if LEnumTarget.Kind = avkEnum then
  begin
    for LIdx := 0 to High(LEnumTarget.EnumNames) do
      AItem.EnumValues.Add(LEnumTarget.EnumNames[LIdx]);
  end;
end;

{ TAefosMCPAttributeTools }

constructor TAefosMCPAttributeTools.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FRttiContext := TRttiContext.Create;
  FBinders := TObjectList<TObject>.Create(True);
  FToolNames := TList<string>.Create;
end;

destructor TAefosMCPAttributeTools.Destroy;
begin
  RemoveRegisteredTools;
  if Assigned(FToolSet) then
  begin
    FToolSet.RemoveFreeNotification(Self);
    FToolSet := nil;
  end;
  if Assigned(FInstance) and (FInstance is TComponent) then
    TComponent(FInstance).RemoveFreeNotification(Self);
  if FOwnsInstance and Assigned(FInstance) then
    FreeAndNil(FInstance)
  else
    FInstance := nil;
  FreeAndNil(FBinders);
  FreeAndNil(FToolNames);
  FRttiContext.Free;
  inherited Destroy;
end;

procedure TAefosMCPAttributeTools.Notification(AComponent: TComponent;
  Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if Operation = opRemove then
  begin
    if AComponent = FInstance then
    begin
      RemoveRegisteredTools;
      FInstance := nil;
      FOwnsInstance := False;
    end
    else if AComponent = FToolSet then
    begin
      FToolNames.Clear;
      FToolSet := nil;
    end;
  end;
end;

procedure TAefosMCPAttributeTools.RemoveRegisteredTools;
var
  LIdx: Integer;
  LItem: TAefosMCPToolItem;
  LHandler: TAefosMCPToolExecuteEvent;
  LMethod: TMethod;
begin
  if (not Assigned(FToolSet)) or (csDestroying in FToolSet.ComponentState) then
    Exit;
  if FBinders.Count = 0 then
    Exit;

  FToolSet.BeginUpdate;
  try
    for LIdx := FToolSet.Tools.Count - 1 downto 0 do
    begin
      LItem := FToolSet.Tools[LIdx];
      LHandler := LItem.OnExecute;
      LMethod := TMethod(LHandler);
      if Assigned(LMethod.Data) and (FBinders.IndexOf(TObject(LMethod.Data)) >= 0) then
        LItem.Free;
    end;
    FToolNames.Clear;
  finally
    FToolSet.EndUpdate;
  end;
end;

function TAefosMCPAttributeTools.GetToolCount: Integer;
begin
  Result := FToolNames.Count;
end;

function TAefosMCPAttributeTools.GetToolName(AIndex: Integer): string;
begin
  Result := FToolNames[AIndex];
end;

function MethodHasMCPToolAttr(AMethod: TRttiMethod): Boolean;
var
  LAttrs: TArray<TCustomAttribute>;
  LIdx: Integer;
begin
  LAttrs := AMethod.GetAttributes;
  for LIdx := 0 to High(LAttrs) do
  begin
    if LAttrs[LIdx] is MCPToolAttribute then
      Exit(True);
  end;
  Result := False;
end;

class function TAefosMCPAttributeTools.Register(AToolSet: TAefosMCPToolSet;
  AInstance: TObject; AOwnsInstance: Boolean): TAefosMCPAttributeTools;
var
  LReg: TAefosMCPAttributeTools;
  LRttiType: TRttiType;
  LMethods: TArray<TRttiMethod>;
  LMethod: TRttiMethod;
  LPending: TObjectList<TAttrMethodSpec>;
  LSeenToolNames: TList<string>;
  LSeenVTableSlots: TList<Integer>;
  LSeenDynamicSlots: TList<Integer>;
  LIdx: Integer;
  LSpec: TAttrMethodSpec;
  LBinder: TAefosMCPMethodBinder;
  LToolItem: TAefosMCPToolItem;
  LPIdx: Integer;
  LParamSpec: TAttrParamSpec;
  LSchema: TJSONObject;
begin
  if not Assigned(AToolSet) then
    raise EAefosMCPAttributeError.Create('AToolSet cannot be nil');
  if not Assigned(AInstance) then
    raise EAefosMCPAttributeError.Create('AInstance cannot be nil');

  LReg := TAefosMCPAttributeTools.Create(AToolSet);
  LPending := TObjectList<TAttrMethodSpec>.Create(True);
  LSeenToolNames := TList<string>.Create;
  LSeenVTableSlots := TList<Integer>.Create;
  LSeenDynamicSlots := TList<Integer>.Create;
  try
    try
      LReg.FToolSet := AToolSet;
      LRttiType := LReg.FRttiContext.GetType(AInstance.ClassType);
      if not Assigned(LRttiType) then
        raise EAefosMCPAttributeError.CreateFmt(
          'No RTTI available for class %s', [AInstance.ClassName]);

      LMethods := LRttiType.GetMethods;
      for LIdx := 0 to High(LMethods) do
      begin
        LMethod := LMethods[LIdx];
        if not (LMethod.Visibility in [mvPublic, mvPublished]) then
        begin
          if MethodHasMCPToolAttr(LMethod) then
            raise EAefosMCPAttributeError.CreateFmt(
              '%s.%s: MCPTool method must be public or published',
              [AInstance.ClassName, LMethod.Name]);
          Continue;
        end;
        if (LMethod.DispatchKind = dkVtable) and
           LSeenVTableSlots.Contains(LMethod.VirtualIndex) then
          Continue;
        if (LMethod.DispatchKind = dkDynamic) and
           LSeenDynamicSlots.Contains(LMethod.VirtualIndex) then
          Continue;
        if InspectMethod(AInstance.ClassName, LMethod, AToolSet, LSeenToolNames, LPending) then
        begin
          if LMethod.DispatchKind = dkVtable then
            LSeenVTableSlots.Add(LMethod.VirtualIndex)
          else if LMethod.DispatchKind = dkDynamic then
            LSeenDynamicSlots.Add(LMethod.VirtualIndex);
        end;
      end;

      if LPending.Count = 0 then
        raise EAefosMCPAttributeError.CreateFmt(
          'No decorated MCP tool methods found on %s (public visibility is required and Aefos.Comp.MCP.Attributes must be in the uses clause of the unit declaring the class, because Delphi ignores unknown attributes with only a warning)',
          [AInstance.ClassName]);

      AToolSet.BeginUpdate;
      try
        try
          for LIdx := 0 to LPending.Count - 1 do
          begin
            LSpec := LPending[LIdx];
            LBinder := TAefosMCPMethodBinder.Create(AInstance, LSpec.Method,
              LSpec.ToolName, LSpec.Params, LSpec.ReturnSpec);
            LSpec.Params := nil;
            LSpec.ReturnSpec := nil;
            LReg.FBinders.Add(LBinder);

            LToolItem := AToolSet.Tools.Add;
            LToolItem.Name := LSpec.ToolName;
            LToolItem.Title := LSpec.Title;
            LToolItem.Description := LSpec.Description;
            LToolItem.RiskLevel := LSpec.Risk;
            LToolItem.Idempotent := LSpec.Idempotent;
            LToolItem.OpenWorld := LSpec.OpenWorld;
            LToolItem.RequiredScopes := LSpec.RequiredScopes;
            LToolItem.UiResourceUri := LSpec.UiResourceUri;
            LToolItem.UiVisibility := LSpec.UiVisibility;
            LToolItem.CacheTtlSeconds := LSpec.CacheTtlSeconds;
            LToolItem.Enabled := True;
            LToolItem.Fluent := True;
            LToolItem.OnExecute := LBinder.Execute;

            for LPIdx := 0 to LBinder.FParams.Count - 1 do
            begin
              LParamSpec := LBinder.FParams[LPIdx];
              if LParamSpec.TypeSpec.Kind = avkContext then
                Continue;
              PopulateToolParamItem(LToolItem.Params.Add, LParamSpec);
            end;

            try
              LSchema := LToolItem.BuildInputSchema;
              LSchema.Free;
            except
              on E: EAefosMCPAttributeError do
                raise;
              on E: EAefosMCPError do
                raise EAefosMCPAttributeError.CreateFmt('%s.%s: %s',
                  [AInstance.ClassName, LSpec.Method.Name, E.Message]);
            end;

            LReg.FToolNames.Add(LSpec.ToolName);
          end;
        except
          LReg.RemoveRegisteredTools;
          raise;
        end;
      finally
        AToolSet.EndUpdate;
      end;

      LReg.FInstance := AInstance;
      LReg.FOwnsInstance := AOwnsInstance;
      if AInstance is TComponent then
        TComponent(AInstance).FreeNotification(LReg);
      AToolSet.FreeNotification(LReg);
      Result := LReg;
    except
      LReg.FOwnsInstance := False;
      LReg.Free;
      raise;
    end;
  finally
    LSeenDynamicSlots.Free;
    LSeenVTableSlots.Free;
    LSeenToolNames.Free;
    LPending.Free;
  end;
end;

end.
