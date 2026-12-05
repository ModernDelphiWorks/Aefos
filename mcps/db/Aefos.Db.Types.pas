unit Aefos.Db.Types;

{
  Schema vocabulary for the out-of-process DB MCP server (feat/ota-db-tools).

  RTL-only ON PURPOSE. The introspection layer (Aefos.Db.Schema) translates
  FireDAC's TFDDataType into the NORMALIZED type names below, so everything
  downstream — the JSON writer and the Janus entity generator — stays pure and
  unit-testable without a database driver in the process.

  The normalized vocabulary is OURS and is the stable contract an LLM reads:
    boolean int16 int32 int64 byte single double currency bcd
    date time datetime string wstring bytes blob memo guid unknown
}

interface

uses
  System.SysUtils;

type
  // A column as the agent sees it. Size/Precision/Scale are 0 when the driver
  // reports nothing meaningful for that column kind.
  TDbColumn = record
    Name: string;
    DataType: string;    // normalized (see header)
    NativeType: string;  // the RDBMS's own spelling, e.g. 'varchar', 'numeric'
    Nullable: Boolean;
    Size: Integer;
    Precision: Integer;
    Scale: Integer;
    Position: Integer;
    AutoInc: Boolean;
  end;

  // One foreign key. Columns and RefColumns are parallel arrays (position i of
  // Columns references position i of RefColumns) — a composite FK keeps its
  // pairing that way.
  TDbForeignKey = record
    Name: string;
    Columns: TArray<string>;
    RefTable: string;
    RefColumns: TArray<string>;
    DeleteRule: string;
    UpdateRule: string;
  end;

  TDbIndex = record
    Name: string;
    Columns: TArray<string>;
    Unique: Boolean;
    PrimaryKey: Boolean;
  end;

  TDbTable = record
    Name: string;
    Schema: string;
    Columns: TArray<TDbColumn>;
    PrimaryKey: TArray<string>;
    ForeignKeys: TArray<TDbForeignKey>;
    Indexes: TArray<TDbIndex>;
    function FindColumn(const AName: string; out AColumn: TDbColumn): Boolean;
  end;

  TDbSchema = record
    ConnectionName: string;
    DriverID: string;
    Tables: TArray<TDbTable>;
  end;

  TDbNameValue = record
    Name: string;
    Value: string;
  end;

  // A connection definition as configured in the IDE. Params NEVER carries a
  // password — Aefos.Db.Connections filters secrets out (DbIsSecretParam) before
  // this record is built, so a leak cannot happen by forgetting to filter at the
  // JSON edge. This is the LIVE choke point: db_list_connections emits Params.
  TDbConnectionInfo = record
    Name: string;
    DriverID: string;
    Database: string;
    Server: string;
    UserName: string;
    Persistent: Boolean;
    Params: TArray<TDbNameValue>;
  end;

  TDbQueryResult = record
    Columns: TArray<string>;
    ColumnTypes: TArray<string>;
    // Rows[r][c]; a NULL cell is represented by ANull (see IsNull below) so the
    // JSON writer can emit a real JSON null rather than an empty string.
    Rows: TArray<TArray<string>>;
    Nulls: TArray<TArray<Boolean>>;
    RowCount: Integer;
    Truncated: Boolean;  // more rows existed than max_rows allowed
    ElapsedMs: Int64;
  end;

const
  // Normalized type names. Kept as constants so a typo cannot silently create a
  // new "type" the entity generator does not know.
  DB_T_BOOLEAN  = 'boolean';
  DB_T_INT16    = 'int16';
  DB_T_INT32    = 'int32';
  DB_T_INT64    = 'int64';
  DB_T_BYTE     = 'byte';
  DB_T_SINGLE   = 'single';
  DB_T_DOUBLE   = 'double';
  DB_T_CURRENCY = 'currency';
  DB_T_BCD      = 'bcd';
  DB_T_DATE     = 'date';
  DB_T_TIME     = 'time';
  DB_T_DATETIME = 'datetime';
  DB_T_STRING   = 'string';
  DB_T_WSTRING  = 'wstring';
  DB_T_BYTES    = 'bytes';
  DB_T_BLOB     = 'blob';
  DB_T_MEMO     = 'memo';
  DB_T_GUID     = 'guid';
  DB_T_UNKNOWN  = 'unknown';

implementation

{ TDbTable }

function TDbTable.FindColumn(const AName: string; out AColumn: TDbColumn): Boolean;
var
  LIndex: Integer;
begin
  Result := False;
  for LIndex := 0 to High(Columns) do
    if SameText(Columns[LIndex].Name, AName) then
    begin
      AColumn := Columns[LIndex];
      Exit(True);
    end;
end;

end.
