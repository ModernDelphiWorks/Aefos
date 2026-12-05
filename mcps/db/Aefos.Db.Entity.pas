unit Aefos.Db.Entity;

{
  Table -> annotated Delphi entity generator (feat/ota-db-tools).

  Emits a class decorated for the JANUS ORM. The decoration is NOT invented: the
  attributes live in MetaDbDiff (`MetaDbDiff.Mapping.Attributes`), which Janus
  consumes, and the shapes below mirror the real, shipped example entity
  `Janus\Examples\Delphi\Data\Models\Janus.Model.Master.pas`. Load-bearing rules
  taken from that contract:

    - `[ForeignKey]` belongs on the SCALAR fk column property (which also keeps
      its `[Column]`). `[Association]` belongs ONLY on the navigation property
      (the object). Putting `[Association]` on a scalar raises EInvalidCast at
      runtime inside Janus's command executor.
    - A nullable column wraps its type in `Nullable<T>` — EXCEPT TBlob, which is
      never wrapped.
    - A NOT NULL column carries `[Restrictions([TRestriction.NotNull])]`.
    - `TRegisterClass.RegisterEntity(...)` in `initialization` is MANDATORY; an
      unregistered entity is invisible to Janus.
    - Two FKs to the same table would collide on the navigation property name —
      a bug in Janus's own shipped generator. We disambiguate with the FK column.

  Returns SOURCE TEXT. It never writes a file: in Aefos, the MCP server KNOWS
  and the IDE plugin ACTS. Writing into the user's project is the plugin's job.

  Pure / RTL-only: no FireDAC here, so the generator is unit-testable from a
  hand-built TDbTable with no database in sight.
}

interface

uses
  System.SysUtils,
  System.Classes,
  System.StrUtils,
  Aefos.Db.Types;

type
  TDbEntityOptions = record
    ClassName_: string;   // default: 'T' + PascalCase(table)
    UnitName_: string;    // default: 'Model.' + PascalCase(table)
    UnitPrefix: string;   // default: 'Model.'  (also used for FK-referenced units)
    GenerateNullable: Boolean;
    class function Default: TDbEntityOptions; static;
  end;

// Renders the entity unit for ATable. AllTables is unused today but kept out of
// the signature deliberately: child (OneToMany) collections are NOT derivable
// from one table's own metadata, so we do not fabricate them.
function DbGenerateJanusEntity(const ATable: TDbTable;
  const AOptions: TDbEntityOptions): string;

// Exposed for tests and for the JSON layer's type reporting.
function DbPascalCase(const AName: string): string;
procedure DbMapType(const AColumn: TDbColumn;
  out ADelphiType, AFieldType: string);

// Turns a raw column name into a VALID Delphi identifier: non-identifier
// characters (space, hyphen, dot, ...) become '_', a leading digit is prefixed,
// and an empty result gets a fallback. Reserved words are NOT escaped here (the
// caller decides — a field is 'F'+ident and is safe, a property needs the '&').
// The raw name is what goes into [Column('...')]; this only shapes the Pascal
// identifier the generated code declares. Exposed for tests.
function DbSanitizeIdent(const AName: string): string;

// True when AWord (case-insensitively) is a Delphi reserved word and so cannot
// stand as a bare property name — it must be escaped with a leading '&'.
function DbIsReservedWord(const AWord: string): Boolean;

implementation

{ TDbEntityOptions }

class function TDbEntityOptions.Default: TDbEntityOptions;
begin
  Result.ClassName_ := '';
  Result.UnitName_ := '';
  Result.UnitPrefix := 'Model.';
  Result.GenerateNullable := True;
end;

// CUSTOMER -> Customer ; ORDER_ITEM -> OrderItem ; tb_nota_fiscal -> TbNotaFiscal
function DbPascalCase(const AName: string): string;
var
  LIndex: Integer;
  LUpperNext: Boolean;
  LChar: Char;
begin
  Result := '';
  LUpperNext := True;
  for LIndex := 1 to Length(AName) do
  begin
    LChar := AName[LIndex];
    if CharInSet(LChar, ['_', ' ', '-', '.']) then
    begin
      LUpperNext := True;
      Continue;
    end;
    if LUpperNext then
    begin
      Result := Result + UpCase(LChar);
      LUpperNext := False;
    end
    else
      Result := Result + LowerCase(LChar)[1];
  end;
  if Result = '' then
    Result := 'Entity';
end;

function DbIsReservedWord(const AWord: string): Boolean;
const
  // Delphi reserved words. A property named with any of these will not compile
  // unless escaped with '&'. Columns called type/end/unit/object/set/file/label/
  // case/on are all common in real databases.
  CReserved: array[0..64] of string = (
    'AND', 'ARRAY', 'AS', 'ASM', 'BEGIN', 'CASE', 'CLASS', 'CONST',
    'CONSTRUCTOR', 'DESTRUCTOR', 'DISPINTERFACE', 'DIV', 'DO', 'DOWNTO',
    'ELSE', 'END', 'EXCEPT', 'EXPORTS', 'FILE', 'FINALIZATION', 'FINALLY',
    'FOR', 'FUNCTION', 'GOTO', 'IF', 'IMPLEMENTATION', 'IN', 'INHERITED',
    'INITIALIZATION', 'INLINE', 'INTERFACE', 'IS', 'LABEL', 'LIBRARY', 'MOD',
    'NIL', 'NOT', 'OBJECT', 'OF', 'OR', 'OUT', 'PACKED', 'PROCEDURE',
    'PROGRAM', 'PROPERTY', 'RAISE', 'RECORD', 'REPEAT', 'RESOURCESTRING',
    'SET', 'SHL', 'SHR', 'STRING', 'THEN', 'THREADVAR', 'TO', 'TRY', 'TYPE',
    'UNIT', 'UNTIL', 'USES', 'VAR', 'WHILE', 'WITH', 'XOR');
var
  LUpper: string;
  LIndex: Integer;
begin
  Result := False;
  LUpper := UpperCase(Trim(AWord));
  for LIndex := Low(CReserved) to High(CReserved) do
    if LUpper = CReserved[LIndex] then
      Exit(True);
end;

function DbSanitizeIdent(const AName: string): string;
var
  LIndex: Integer;
  LChar: Char;
begin
  Result := '';
  for LIndex := 1 to Length(AName) do
  begin
    LChar := AName[LIndex];
    if CharInSet(LChar, ['A'..'Z', 'a'..'z', '0'..'9', '_']) then
      Result := Result + LChar
    else
      Result := Result + '_';   // space / hyphen / dot / anything else
  end;
  // A Delphi identifier cannot start with a digit.
  if (Result <> '') and CharInSet(Result[1], ['0'..'9']) then
    Result := '_' + Result;
  if Result = '' then
    Result := 'Col';
end;

// Normalized DB type -> (Delphi type, the ftXxx written into [Column]).
//
// Two judgement calls worth reviewing, both flagged because the Janus sources
// are genuinely ambiguous here (its two internal maps disagree):
//   - int64 -> Int64/ftLargeint. Janus's own generator collapses ftLargeint to
//     Integer, which silently truncates a BIGINT primary key. We do not copy
//     that bug.
//   - bcd (NUMERIC/DECIMAL) -> Double/ftBCD, matching Janus's Schema map.
procedure DbMapType(const AColumn: TDbColumn;
  out ADelphiType, AFieldType: string);
var
  LType: string;
begin
  LType := LowerCase(AColumn.DataType);
  if LType = DB_T_BOOLEAN then
  begin
    ADelphiType := 'Boolean';
    AFieldType := 'ftBoolean';
  end
  else if (LType = DB_T_INT16) or (LType = DB_T_BYTE) then
  begin
    ADelphiType := 'Integer';
    AFieldType := 'ftSmallint';
  end
  else if LType = DB_T_INT32 then
  begin
    ADelphiType := 'Integer';
    AFieldType := 'ftInteger';
  end
  else if LType = DB_T_INT64 then
  begin
    ADelphiType := 'Int64';
    AFieldType := 'ftLargeint';
  end
  else if (LType = DB_T_SINGLE) or (LType = DB_T_DOUBLE) then
  begin
    ADelphiType := 'Double';
    AFieldType := 'ftFloat';
  end
  else if LType = DB_T_CURRENCY then
  begin
    ADelphiType := 'Currency';
    AFieldType := 'ftCurrency';
  end
  else if LType = DB_T_BCD then
  begin
    ADelphiType := 'Double';
    AFieldType := 'ftBCD';
  end
  else if LType = DB_T_DATE then
  begin
    ADelphiType := 'TDate';
    AFieldType := 'ftDate';
  end
  else if LType = DB_T_TIME then
  begin
    ADelphiType := 'TTime';
    AFieldType := 'ftTime';
  end
  else if LType = DB_T_DATETIME then
  begin
    ADelphiType := 'TDateTime';
    AFieldType := 'ftDateTime';
  end
  else if LType = DB_T_GUID then
  begin
    ADelphiType := 'String';
    AFieldType := 'ftGuid';
  end
  else if LType = DB_T_MEMO then
  begin
    ADelphiType := 'TBlob';
    AFieldType := 'ftMemo';
  end
  else if (LType = DB_T_BLOB) or (LType = DB_T_BYTES) then
  begin
    ADelphiType := 'TBlob';
    AFieldType := 'ftBlob';
  end
  else
  begin
    // string / wstring / unknown all land on String — the safe default.
    ADelphiType := 'String';
    AFieldType := 'ftString';
  end;
end;

function _Join(const AItems: TArray<string>; const ASep: string): string;
var
  LIndex: Integer;
begin
  Result := '';
  for LIndex := 0 to High(AItems) do
  begin
    if LIndex > 0 then
      Result := Result + ASep;
    Result := Result + AItems[LIndex];
  end;
end;

// The property NAME for a sanitized identifier: escaped with '&' when it is a
// reserved word (so `type` becomes `&type`, which compiles). The field is always
// 'F'+ident and never needs escaping.
function _PropName(const AIdent: string): string;
begin
  if DbIsReservedWord(AIdent) then
    Result := '&' + AIdent
  else
    Result := AIdent;
end;

// The [Column] overload is chosen by what the driver actually told us:
// size wins over precision/scale (mirrors Janus's own engine).
function _ColumnAttr(const AColumn: TDbColumn; const AFieldType: string): string;
begin
  if AColumn.Size > 0 then
    Result := Format('[Column(''%s'', %s, %d)]',
      [AColumn.Name, AFieldType, AColumn.Size])
  else if (AColumn.Precision > 0) and (AColumn.Scale > 0) then
    Result := Format('[Column(''%s'', %s, %d, %d)]',
      [AColumn.Name, AFieldType, AColumn.Precision, AColumn.Scale])
  else
    Result := Format('[Column(''%s'', %s)]', [AColumn.Name, AFieldType]);
end;

// True when the scalar column participates in AFk.
function _ColumnInFk(const AFk: TDbForeignKey; const AColumnName: string): Boolean;
var
  LIndex: Integer;
begin
  Result := False;
  for LIndex := 0 to High(AFk.Columns) do
    if SameText(AFk.Columns[LIndex], AColumnName) then
      Exit(True);
end;

// Navigation property name for AFk. Janus's shipped generator names it after the
// referenced table alone, so two FKs to the same table emit a DUPLICATE property
// and the unit will not compile. We disambiguate with the FK's own column.
function _NavName(const ATable: TDbTable; const AFkIndex: Integer): string;
var
  LFk: TDbForeignKey;
  LOther: Integer;
  LCollides: Boolean;
begin
  LFk := ATable.ForeignKeys[AFkIndex];
  Result := DbPascalCase(LFk.RefTable);
  LCollides := False;
  for LOther := 0 to High(ATable.ForeignKeys) do
    if (LOther <> AFkIndex) and
       SameText(ATable.ForeignKeys[LOther].RefTable, LFk.RefTable) then
      LCollides := True;
  if LCollides and (Length(LFk.Columns) > 0) then
    Result := Result + '_' + DbPascalCase(LFk.Columns[0]);
  // Never let the nav name shadow a real column property.
  Result := 'obj' + Result;
end;

// A valid, UNIQUE Delphi identifier per column, parallel to ATable.Columns.
// Two distinct raw names can sanitize to the same identifier (`unit price` and
// `unit_price`), so a collision gets a numeric suffix. Nav property names are
// seeded as taken too, so a column can never shadow a navigation property.
function _ColumnIdents(const ATable: TDbTable): TArray<string>;
var
  LTaken: TStringList;
  LIndex, LSuffix: Integer;
  LBase, LCandidate: string;
begin
  SetLength(Result, Length(ATable.Columns));
  LTaken := TStringList.Create;
  try
    LTaken.CaseSensitive := False;
    for LIndex := 0 to High(ATable.ForeignKeys) do
      LTaken.Add(_NavName(ATable, LIndex));
    for LIndex := 0 to High(ATable.Columns) do
    begin
      LBase := DbSanitizeIdent(ATable.Columns[LIndex].Name);
      LCandidate := LBase;
      LSuffix := 1;
      while LTaken.IndexOf(LCandidate) >= 0 do
      begin
        Inc(LSuffix);
        LCandidate := LBase + '_' + IntToStr(LSuffix);
      end;
      LTaken.Add(LCandidate);
      Result[LIndex] := LCandidate;
    end;
  finally
    LTaken.Free;
  end;
end;

function DbGenerateJanusEntity(const ATable: TDbTable;
  const AOptions: TDbEntityOptions): string;
var
  LSb: TStringBuilder;
  LClass, LUnit, LPrefix: string;
  LIndex, LFkIndex: Integer;
  LCol: TDbColumn;
  LFk: TDbForeignKey;
  LDelphiType, LFieldType, LPropType: string;
  LUsesRel: TStringList;
  LRefUnit, LNav, LNavType: string;
  LNeedsBlob, LHasNav: Boolean;
  LOwnerFk: Integer;
  LIdents: TArray<string>;
  LIdent: string;
begin
  LPrefix := AOptions.UnitPrefix;
  if LPrefix = '' then
    LPrefix := 'Model.';

  LClass := AOptions.ClassName_;
  if LClass = '' then
    LClass := 'T' + DbPascalCase(ATable.Name);
  LUnit := AOptions.UnitName_;
  if LUnit = '' then
    LUnit := LPrefix + DbPascalCase(ATable.Name);

  LHasNav := Length(ATable.ForeignKeys) > 0;
  // Valid, unique Delphi identifiers for the fields/properties. The RAW column
  // name still goes into every [Column('...')]; this only shapes what the code
  // DECLARES, so a column named `type` or `unit price` produces a unit that
  // compiles instead of one the user cannot build.
  LIdents := _ColumnIdents(ATable);

  // Does any column land on TBlob? Only then do we pull in Janus.Types.Blob.
  LNeedsBlob := False;
  for LIndex := 0 to High(ATable.Columns) do
  begin
    DbMapType(ATable.Columns[LIndex], LDelphiType, LFieldType);
    if LDelphiType = 'TBlob' then
      LNeedsBlob := True;
  end;

  LSb := TStringBuilder.Create;
  LUsesRel := TStringList.Create;
  try
    LUsesRel.Duplicates := dupIgnore;
    LUsesRel.Sorted := True;
    for LFkIndex := 0 to High(ATable.ForeignKeys) do
    begin
      LRefUnit := LPrefix + DbPascalCase(ATable.ForeignKeys[LFkIndex].RefTable);
      if not SameText(LRefUnit, LUnit) then  // a self-FK must not use itself
        LUsesRel.Add(LRefUnit);
    end;

    LSb.AppendLine('unit ' + LUnit + ';');
    LSb.AppendLine;
    LSb.AppendLine('// Generated by Aefos AI from table ' + ATable.Name + '.');
    LSb.AppendLine('// Janus ORM entity. Review before use: identity/generator');
    LSb.AppendLine('// strategy is NOT discoverable from database metadata (see the');
    LSb.AppendLine('// TODO on [PrimaryKey] below).');
    LSb.AppendLine;
    LSb.AppendLine('interface');
    LSb.AppendLine;
    LSb.AppendLine('uses');
    LSb.AppendLine('  Classes,');
    LSb.AppendLine('  DB,');
    LSb.AppendLine('  SysUtils,');
    LSb.AppendLine('  Generics.Collections,');
    LSb.AppendLine('  MetaDbDiff.Mapping.Attributes,');
    LSb.AppendLine('  MetaDbDiff.Types.Mapping,');
    LSb.AppendLine('  MetaDbDiff.Mapping.Register,');
    if LNeedsBlob then
      LSb.AppendLine('  Janus.Types.Blob,');
    for LIndex := 0 to LUsesRel.Count - 1 do
      LSb.AppendLine('  ' + LUsesRel[LIndex] + ',');
    LSb.AppendLine('  Janus.Types.Nullable;');
    LSb.AppendLine;
    LSb.AppendLine('type');
    LSb.AppendLine('  [Entity]');
    // [Table(AName, ADescription)] per MetaDbDiff.Mapping.Attributes — the 2nd
    // arg is a DESCRIPTION (left blank), NOT a schema/owner.
    LSb.AppendLine(Format('  [Table(''%s'', '''')]', [ATable.Name]));

    if Length(ATable.PrimaryKey) > 0 then
    begin
      LSb.AppendLine('  // TODO: if this key is database-generated, switch to');
      LSb.AppendLine('  // TAutoIncType.AutoInc (+ TGeneratorType.SequenceInc and a');
      LSb.AppendLine('  // [Sequence(''...'')] for Firebird/Oracle). Metadata cannot tell us.');
      LSb.AppendLine(Format(
        '  [PrimaryKey(''%s'', TAutoIncType.NotInc, TSortingOrder.NoSort, True, '''')]',
        [_Join(ATable.PrimaryKey, ', ')]));
    end
    else
    begin
      LSb.AppendLine('  // TODO: table has NO primary key in the database. Janus needs one —');
      LSb.AppendLine('  // add [PrimaryKey(''<column>'')] by hand.');
    end;

    LSb.AppendLine(Format('  %s = class', [LClass]));
    LSb.AppendLine('  private');
    for LIndex := 0 to High(ATable.Columns) do
    begin
      LCol := ATable.Columns[LIndex];
      DbMapType(LCol, LDelphiType, LFieldType);
      LPropType := LDelphiType;
      if AOptions.GenerateNullable and LCol.Nullable and (LDelphiType <> 'TBlob') then
        LPropType := 'Nullable<' + LDelphiType + '>';
      LSb.AppendLine(Format('    F%s: %s;', [LIdents[LIndex], LPropType]));
    end;
    for LFkIndex := 0 to High(ATable.ForeignKeys) do
    begin
      LNav := _NavName(ATable, LFkIndex);
      LNavType := 'T' + DbPascalCase(ATable.ForeignKeys[LFkIndex].RefTable);
      LSb.AppendLine(Format('    F%s: %s;', [LNav, LNavType]));
    end;
    LSb.AppendLine('  public');
    if LHasNav then
    begin
      LSb.AppendLine('    constructor Create;');
      LSb.AppendLine('    destructor Destroy; override;');
      LSb.AppendLine;
    end;

    for LIndex := 0 to High(ATable.Columns) do
    begin
      LCol := ATable.Columns[LIndex];
      DbMapType(LCol, LDelphiType, LFieldType);
      LPropType := LDelphiType;
      if AOptions.GenerateNullable and LCol.Nullable and (LDelphiType <> 'TBlob') then
        LPropType := 'Nullable<' + LDelphiType + '>';

      if not LCol.Nullable then
        LSb.AppendLine('    [Restrictions([TRestriction.NotNull])]');
      LSb.AppendLine('    ' + _ColumnAttr(LCol, LFieldType));

      // [ForeignKey] rides on the SCALAR column — never [Association].
      LOwnerFk := -1;
      for LFkIndex := 0 to High(ATable.ForeignKeys) do
        if _ColumnInFk(ATable.ForeignKeys[LFkIndex], LCol.Name) then
          LOwnerFk := LFkIndex;
      if LOwnerFk >= 0 then
      begin
        LFk := ATable.ForeignKeys[LOwnerFk];
        LSb.AppendLine(Format('    [ForeignKey(''%s'', ''%s'', ''%s'', ''%s'')]',
          [LFk.Name, _Join(LFk.Columns, ', '), LFk.RefTable,
           _Join(LFk.RefColumns, ', ')]));
      end;

      LIdent := LIdents[LIndex];
      LSb.AppendLine(Format('    property %s: %s read F%s write F%s;',
        [_PropName(LIdent), LPropType, LIdent, LIdent]));
      LSb.AppendLine;
    end;

    // [Association] rides ONLY on the navigation object.
    for LFkIndex := 0 to High(ATable.ForeignKeys) do
    begin
      LFk := ATable.ForeignKeys[LFkIndex];
      LNav := _NavName(ATable, LFkIndex);
      LNavType := 'T' + DbPascalCase(LFk.RefTable);
      LSb.AppendLine(Format(
        '    [Association(TMultiplicity.OneToOne, ''%s'', ''%s'', ''%s'')]',
        [_Join(LFk.Columns, ', '), LFk.RefTable, _Join(LFk.RefColumns, ', ')]));
      LSb.AppendLine(Format('    property %s: %s read F%s write F%s;',
        [LNav, LNavType, LNav, LNav]));
      LSb.AppendLine;
    end;

    LSb.AppendLine('  end;');
    LSb.AppendLine;
    LSb.AppendLine('implementation');
    LSb.AppendLine;
    if LHasNav then
    begin
      LSb.AppendLine(Format('constructor %s.Create;', [LClass]));
      LSb.AppendLine('begin');
      for LFkIndex := 0 to High(ATable.ForeignKeys) do
      begin
        LNav := _NavName(ATable, LFkIndex);
        LNavType := 'T' + DbPascalCase(ATable.ForeignKeys[LFkIndex].RefTable);
        LSb.AppendLine(Format('  F%s := %s.Create;', [LNav, LNavType]));
      end;
      LSb.AppendLine('end;');
      LSb.AppendLine;
      LSb.AppendLine(Format('destructor %s.Destroy;', [LClass]));
      LSb.AppendLine('begin');
      for LFkIndex := 0 to High(ATable.ForeignKeys) do
        LSb.AppendLine(Format('  F%s.Free;', [_NavName(ATable, LFkIndex)]));
      LSb.AppendLine('  inherited;');
      LSb.AppendLine('end;');
      LSb.AppendLine;
    end;
    // Mandatory: Janus builds its mapping repository from the registered classes.
    LSb.AppendLine('initialization');
    LSb.AppendLine(Format('  TRegisterClass.RegisterEntity(%s);', [LClass]));
    LSb.AppendLine;
    LSb.AppendLine('end.');

    Result := LSb.ToString;
  finally
    LUsesRel.Free;
    LSb.Free;
  end;
end;

end.
