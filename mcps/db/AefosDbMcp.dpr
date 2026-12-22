program AefosDbMcp;

{
  Aefos DB — an MCP server for the developer's real database (feat/ota-db-tools).

  WHY THIS IS A SEPARATE PROCESS (the load-bearing architectural decision):
  the ToolsAPI offers nothing useful for databases, so the schema has to come
  from FireDAC directly. But a native database client library (Oracle's OCI,
  Firebird's fbclient, ...) loaded INTO the RAD Studio process can crash the
  customer's IDE with an AV, and a heavy query on the wrong thread can freeze it.
  So this runs OUT of process, over stdio, and the IDE never loads a DB driver:

      Aefos (in the IDE)  ACTS   — it writes the unit into the project
      This server         KNOWS  — it reads the schema and generates the code

  It reuses the very same TMCPServer core as the in-IDE server (Aefos.MCP.Server),
  swapping only the transport (stdio instead of a named pipe), so the JSON-RPC
  dialect, the tool-descriptor shape and the error codes are identical BY
  CONSTRUCTION rather than by imitation.

  Usage (as an MCP server, spawned by the client):
      AefosDbMcp.exe [--defs <path to FDConnectionDefs.ini>]

  --defs overrides the connection-def file. Omitted, FireDAC resolves the IDE's
  own file — which is the whole point: the user configures the connection once,
  in the Data Explorer, and the agent just sees it.
}

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  // FireDAC drivers must be LINKED IN to be registered. Each `uses` here is a
  // database the server can actually talk to; drop one and the driver silently
  // does not exist at runtime.
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef,
  FireDAC.Phys.IB,
  FireDAC.Phys.IBDef,
  FireDAC.Phys.FB,
  FireDAC.Phys.FBDef,
  FireDAC.Phys.PG,
  FireDAC.Phys.PGDef,
  FireDAC.Phys.MySQL,
  FireDAC.Phys.MySQLDef,
  FireDAC.Phys.MSSQL,
  FireDAC.Phys.MSSQLDef,
  FireDAC.Phys.ODBC,
  FireDAC.Phys.ODBCDef,
  FireDAC.DApt,
  FireDAC.Stan.Def,
  FireDAC.Stan.Async,
  FireDAC.Comp.Client,
  Aefos.MCP.Types in '..\..\source\mcp\Core\Aefos.MCP.Types.pas',
  Aefos.MCP.IntentGuard in '..\..\source\mcp\Core\Aefos.MCP.IntentGuard.pas',
  Aefos.MCP.ReadOnlyTools in '..\..\source\mcp\Core\Aefos.MCP.ReadOnlyTools.pas',
  Aefos.MCP.FlowGuide in '..\..\source\mcp\Core\Aefos.MCP.FlowGuide.pas',
  Aefos.MCP.InspectorBridge in '..\..\source\mcp\Core\Aefos.MCP.InspectorBridge.pas',
  Aefos.MCP.Server in '..\..\source\mcp\Core\Aefos.MCP.Server.pas',
  Aefos.MCP.Transport.Stdio in 'Aefos.MCP.Transport.Stdio.pas',
  Aefos.Db.Types in 'Aefos.Db.Types.pas',
  Aefos.Db.SqlGuard in 'Aefos.Db.SqlGuard.pas',
  Aefos.Db.Permissions in 'Aefos.Db.Permissions.pas',
  Aefos.Db.Audit in 'Aefos.Db.Audit.pas',
  Aefos.Db.Connections in 'Aefos.Db.Connections.pas',
  Aefos.Db.Schema in 'Aefos.Db.Schema.pas',
  Aefos.Db.Query in 'Aefos.Db.Query.pas',
  Aefos.Db.Entity in 'Aefos.Db.Entity.pas',
  Aefos.Db.Json in 'Aefos.Db.Json.pas',
  Aefos.Db.Tools in 'Aefos.Db.Tools.pas';

const
  SERVER_VERSION = '0.1.0';

function _ArgValue(const AName: string): string;
var
  LIndex: Integer;
begin
  Result := '';
  for LIndex := 1 to ParamCount - 1 do
    if SameText(ParamStr(LIndex), AName) then
      Exit(ParamStr(LIndex + 1));
end;

var
  GTransport: TMCPStdioTransport;
  GTransportRef: IMCPTransport;
  GServer: TMCPServer;
  GConnections: TDbConnections;
begin
  try
    GConnections := TDbConnections.Create(_ArgValue('--defs'));
    try
      GTransport := TMCPStdioTransport.Create;
      GTransportRef := GTransport;   // interface ref keeps it alive

      // No IDE here, so there is no main thread to marshal to: the marshal is
      // the identity. (In the in-IDE server this hops to the OTA main thread.)
      GServer := TMCPServer.Create(
        function: IMCPTransport
        begin
          Result := GTransportRef;
        end,
        procedure(const AProc: TThreadProcedure)
        begin
          AProc();
        end,
        SERVER_VERSION);
      try
        DbRegisterTools(GServer, GConnections);
        GServer.Start('');           // stdio ignores the pipe name
        GTransport.Run;              // blocks until the client closes stdin
        GServer.Stop;
      finally
        GServer.Free;
      end;
    finally
      GConnections.Free;
    end;
    ExitCode := 0;
  except
    on E: Exception do
    begin
      // stdout belongs to the protocol — a crash report goes to stderr.
      StdioLog('fatal: ' + E.ClassName + ': ' + E.Message);
      ExitCode := 1;
    end;
  end;
end.
