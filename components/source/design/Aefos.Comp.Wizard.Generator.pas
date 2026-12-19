unit Aefos.Comp.Wizard.Generator;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections;

type
  EAefosWizardError = class(Exception);

  TAefosWizardProjectKind = (
    wpkConsole,
    wpkService,
    wpkIsapi,
    wpkDataModule
  );

  TAefosWizardTransport = (
    wtHttp,
    wtStdio
  );

  TAefosWizardToolStyle = (
    wtsFluent,
    wtsAttributes
  );

  TAefosWizardOptions = record
    ProjectKind: TAefosWizardProjectKind;
    Transport: TAefosWizardTransport;
    Host: string;
    Port: Word;
    AuthToken: string;
    ToolStyle: TAefosWizardToolStyle;
    ProjectName: string;
    ProjectFolder: string;
    AefosFolder: string;
  end;

  TAefosWizardGeneratedFile = record
    RelativePath: string;
    Content: string;
  end;

  TAefosWizardGeneratedFiles = TArray<TAefosWizardGeneratedFile>;

function DefaultAefosWizardOptions: TAefosWizardOptions;
function IsValidPascalIdentifier(const AName: string): Boolean;
procedure ValidateAefosWizardOptions(const AOptions: TAefosWizardOptions);
function ValidateAefosFolderOnDisk(const AAefosFolder: string; out AError: string): Boolean;
function GetAefosWizardSearchPaths(const AOptions: TAefosWizardOptions): TArray<string>;
function GenerateAefosWizardFiles(const AOptions: TAefosWizardOptions): TAefosWizardGeneratedFiles;

implementation

uses
  System.IOUtils;

const
  CReservedWords: array[0..64] of string = (
    'and', 'array', 'as', 'asm', 'begin', 'case', 'class', 'const',
    'constructor', 'destructor', 'dispinterface', 'div', 'do', 'downto',
    'else', 'end', 'except', 'exports', 'file', 'finalization', 'finally',
    'for', 'function', 'goto', 'if', 'implementation', 'in', 'inherited',
    'initialization', 'inline', 'interface', 'is', 'label', 'library',
    'mod', 'nil', 'not', 'object', 'of', 'or', 'out', 'packed',
    'procedure', 'program', 'property', 'raise', 'record', 'repeat',
    'resourcestring', 'set', 'shl', 'shr', 'string', 'then', 'threadvar',
    'to', 'try', 'type', 'unit', 'until', 'uses', 'var', 'while', 'with',
    'xor'
  );

function DefaultAefosWizardOptions: TAefosWizardOptions;
begin
  Result.ProjectKind := wpkConsole;
  Result.Transport := wtHttp;
  Result.Host := '127.0.0.1';
  Result.Port := 8765;
  Result.AuthToken := '';
  Result.ToolStyle := wtsFluent;
  Result.ProjectName := 'AefosMcpServer';
  Result.ProjectFolder := '';
  Result.AefosFolder := '';
end;

function IsReservedPascalWord(const AName: string): Boolean;
var
  LLower: string;
  LIdx: Integer;
begin
  LLower := LowerCase(AName);
  for LIdx := Low(CReservedWords) to High(CReservedWords) do
  begin
    if LLower = CReservedWords[LIdx] then
      Exit(True);
  end;
  Result := False;
end;

function IsValidPascalIdentifier(const AName: string): Boolean;
var
  LIdx: Integer;
  LCh: Char;
begin
  if AName = '' then
    Exit(False);
  LCh := AName[1];
  if not CharInSet(LCh, ['A'..'Z', 'a'..'z', '_']) then
    Exit(False);
  for LIdx := 2 to Length(AName) do
  begin
    LCh := AName[LIdx];
    if not CharInSet(LCh, ['A'..'Z', 'a'..'z', '0'..'9', '_']) then
      Exit(False);
  end;
  Result := not IsReservedPascalWord(AName);
end;

function EscapePascalString(const AValue: string): string;
begin
  Result := '''' + StringReplace(AValue, '''', '''''', [rfReplaceAll]) + '''';
end;

function EscapeDfmString(const AValue: string): string;
begin
  Result := '''' + StringReplace(AValue, '''', '''''', [rfReplaceAll]) + '''';
end;

procedure AppendLine(ABuilder: TStringBuilder; const AText: string = '');
begin
  ABuilder.Append(AText);
  ABuilder.Append(#13#10);
end;

procedure ValidateAefosWizardOptions(const AOptions: TAefosWizardOptions);
begin
  case AOptions.ProjectKind of
    wpkConsole:
      ; // HTTP or stdio allowed
    wpkService:
      if AOptions.Transport <> wtHttp then
        raise EAefosWizardError.Create('Windows service projects only support HTTP transport.');
    wpkIsapi:
      if AOptions.Transport <> wtHttp then
        raise EAefosWizardError.Create('ISAPI DLL projects use hosted HTTP transport only.');
    wpkDataModule:
      if AOptions.Transport <> wtHttp then
        raise EAefosWizardError.Create('Data module projects only support HTTP transport.');
  end;

  if (AOptions.Transport = wtHttp) and (AOptions.ProjectKind <> wpkIsapi) then
  begin
    if AOptions.Port = 0 then
      raise EAefosWizardError.Create('HTTP port must be between 1 and 65535.');
    if Trim(AOptions.Host) = '' then
      raise EAefosWizardError.Create('HTTP bind host cannot be empty.');
  end;

  if Trim(AOptions.AuthToken) = '' then
    raise EAefosWizardError.Create('Access token cannot be empty.');
  if (Pos(#13, AOptions.AuthToken) > 0) or (Pos(#10, AOptions.AuthToken) > 0) then
    raise EAefosWizardError.Create('Access token cannot contain line breaks.');

  if not IsValidPascalIdentifier(Trim(AOptions.ProjectName)) then
    raise EAefosWizardError.Create('Project name must be a valid Pascal identifier.');

  if (AOptions.ProjectKind <> wpkDataModule) and (Trim(AOptions.ProjectFolder) = '') then
    raise EAefosWizardError.Create('Project folder cannot be empty.');

  if Trim(AOptions.AefosFolder) = '' then
    raise EAefosWizardError.Create('Aefos folder cannot be empty.');
end;

function ValidateAefosFolderOnDisk(const AAefosFolder: string; out AError: string): Boolean;
var
  LBase: string;
begin
  AError := '';
  LBase := Trim(AAefosFolder);
  if LBase = '' then
  begin
    AError := 'Aefos folder cannot be empty.';
    Exit(False);
  end;
  if not TDirectory.Exists(LBase) then
  begin
    AError := Format('Aefos folder does not exist: %s', [LBase]);
    Exit(False);
  end;
  if not TFile.Exists(TPath.Combine(LBase, 'source\compat\Aefos.Compat.Json.pas')) then
  begin
    AError := 'Could not find source\compat\Aefos.Compat.Json.pas in the Aefos folder.';
    Exit(False);
  end;
  if not TFile.Exists(TPath.Combine(LBase, 'components\source\mcp\Aefos.Comp.MCP.Server.pas')) then
  begin
    AError := 'Could not find components\source\mcp\Aefos.Comp.MCP.Server.pas in the Aefos folder.';
    Exit(False);
  end;
  if not TFile.Exists(TPath.Combine(LBase, 'components\source\mcp\Aefos.Comp.MCP.ToolSet.pas')) then
  begin
    AError := 'Could not find components\source\mcp\Aefos.Comp.MCP.ToolSet.pas in the Aefos folder.';
    Exit(False);
  end;
  if not TFile.Exists(TPath.Combine(LBase, 'components\source\mcp\Aefos.Comp.MCP.Fluent.pas')) then
  begin
    AError := 'Could not find components\source\mcp\Aefos.Comp.MCP.Fluent.pas in the Aefos folder.';
    Exit(False);
  end;
  Result := True;
end;

function GetAefosWizardSearchPaths(const AOptions: TAefosWizardOptions): TArray<string>;
var
  LList: TList<string>;
  LBase: string;
begin
  LBase := ExcludeTrailingPathDelimiter(Trim(AOptions.AefosFolder));
  LList := TList<string>.Create;
  try
    LList.Add(TPath.Combine(LBase, 'source\compat'));
    LList.Add(TPath.Combine(LBase, 'components\source\mcp'));
    if (AOptions.ProjectKind = wpkIsapi) or (AOptions.ToolStyle = wtsAttributes) then
      LList.Add(TPath.Combine(LBase, 'components\source\optional'));
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

function BuildHelloToolsPas: string;
var
  LSB: TStringBuilder;
begin
  LSB := TStringBuilder.Create;
  try
    AppendLine(LSB, 'unit uMcpHelloTools;');
    AppendLine(LSB);
    AppendLine(LSB, '{$WARN UNKNOWN_CUSTOM_ATTRIBUTE ERROR}');
    AppendLine(LSB);
    AppendLine(LSB, 'interface');
    AppendLine(LSB);
    AppendLine(LSB, 'uses');
    AppendLine(LSB, '  Aefos.Comp.MCP.Types,');
    AppendLine(LSB, '  Aefos.Comp.MCP.Attributes;');
    AppendLine(LSB);
    AppendLine(LSB, 'type');
    AppendLine(LSB, '  TMcpHelloTools = class');
    AppendLine(LSB, '  public');
    AppendLine(LSB, '    [MCPTool(''hello'', ''Returns a greeting for the given name'', mrlReadOnly)]');
    AppendLine(LSB, '    function Hello(');
    AppendLine(LSB, '      [MCPParam(''name'', ''Name to greet'')] const AName: string): string;');
    AppendLine(LSB, '  end;');
    AppendLine(LSB);
    AppendLine(LSB, 'implementation');
    AppendLine(LSB);
    AppendLine(LSB, '{ TMcpHelloTools }');
    AppendLine(LSB);
    AppendLine(LSB, 'function TMcpHelloTools.Hello(const AName: string): string;');
    AppendLine(LSB, 'begin');
    AppendLine(LSB, '  // Put your ERP business logic calls here.');
    AppendLine(LSB, '  Result := ''Hello, '' + AName;');
    AppendLine(LSB, 'end;');
    AppendLine(LSB);
    AppendLine(LSB, 'end.');
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function BuildServerModuleDfm(const AOptions: TAefosWizardOptions): string;
var
  LSB: TStringBuilder;
begin
  LSB := TStringBuilder.Create;
  try
    AppendLine(LSB, 'object McpServerModule: TMcpServerModule');
    AppendLine(LSB, '  OnCreate = DataModuleCreate');
    AppendLine(LSB, '  OnDestroy = DataModuleDestroy');
    AppendLine(LSB, '  Height = 200');
    AppendLine(LSB, '  Width = 320');
    AppendLine(LSB, '  object MCPServer: TAefosMCPServer');
    AppendLine(LSB, '    ServerName = ' + EscapeDfmString(Trim(AOptions.ProjectName)));
    AppendLine(LSB, '    ServerVersion = ''1.0.0''');
    if AOptions.ProjectKind = wpkIsapi then
    begin
      AppendLine(LSB, '    EndpointPath = ''/mcp''');
      AppendLine(LSB, '    TransportKind = mtkHosted');
      AppendLine(LSB, '    MarshalToMainThread = False');
    end
    else if AOptions.Transport = wtStdio then
    begin
      AppendLine(LSB, '    TransportKind = mtkStdio');
      AppendLine(LSB, '    MarshalToMainThread = False');
    end
    else
    begin
      AppendLine(LSB, '    Host = ' + EscapeDfmString(Trim(AOptions.Host)));
      AppendLine(LSB, '    Port = ' + IntToStr(AOptions.Port));
      AppendLine(LSB, '    EndpointPath = ''/mcp''');
      if AOptions.ProjectKind = wpkService then
        AppendLine(LSB, '    MarshalToMainThread = False');
    end;
    AppendLine(LSB, '    Left = 64');
    AppendLine(LSB, '    Top = 48');
    AppendLine(LSB, '  end');
    AppendLine(LSB, '  object MCPToolSet: TAefosMCPToolSet');
    AppendLine(LSB, '    Server = MCPServer');
    AppendLine(LSB, '    Left = 184');
    AppendLine(LSB, '    Top = 48');
    AppendLine(LSB, '  end');
    AppendLine(LSB, 'end');
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function BuildServerModulePas(const AOptions: TAefosWizardOptions): string;
var
  LSB: TStringBuilder;
  LIsIsapi: Boolean;
  LIsAttr: Boolean;
begin
  LIsIsapi := AOptions.ProjectKind = wpkIsapi;
  LIsAttr := AOptions.ToolStyle = wtsAttributes;
  LSB := TStringBuilder.Create;
  try
    AppendLine(LSB, 'unit uMcpServerModule;');
    AppendLine(LSB);
    AppendLine(LSB, 'interface');
    AppendLine(LSB);
    AppendLine(LSB, 'uses');
    AppendLine(LSB, '  System.SysUtils,');
    AppendLine(LSB, '  System.Classes,');
    if LIsIsapi then
      AppendLine(LSB, '  System.SyncObjs,');
    AppendLine(LSB, '  Aefos.Compat.Json,');
    AppendLine(LSB, '  Aefos.Comp.MCP.Types,');
    AppendLine(LSB, '  Aefos.Comp.MCP.Server,');
    if LIsAttr then
    begin
      AppendLine(LSB, '  Aefos.Comp.MCP.ToolSet,');
      AppendLine(LSB, '  Aefos.Comp.MCP.Attributes,');
      AppendLine(LSB, '  uMcpHelloTools;');
    end
    else
    begin
      AppendLine(LSB, '  Aefos.Comp.MCP.ToolSet,');
      AppendLine(LSB, '  Aefos.Comp.MCP.Fluent;');
    end;
    AppendLine(LSB);
    AppendLine(LSB, 'type');
    AppendLine(LSB, '  TMcpServerModule = class(TDataModule)');
    AppendLine(LSB, '    MCPServer: TAefosMCPServer;');
    AppendLine(LSB, '    MCPToolSet: TAefosMCPToolSet;');
    AppendLine(LSB, '    procedure DataModuleCreate(Sender: TObject);');
    AppendLine(LSB, '    procedure DataModuleDestroy(Sender: TObject);');
    if LIsAttr then
    begin
      AppendLine(LSB, '  private');
      AppendLine(LSB, '    FHelloTools: TMcpHelloTools;');
    end
    else
    begin
      AppendLine(LSB, '  private');
      AppendLine(LSB, '    procedure HandleHelloTool(Sender: TObject; const AParams: TJSONObject;');
      AppendLine(LSB, '      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);');
    end;
    AppendLine(LSB, '  end;');
    if LIsIsapi then
    begin
      AppendLine(LSB);
      AppendLine(LSB, 'function GetSharedMCPServer: TAefosMCPServer;');
    end;
    AppendLine(LSB);
    AppendLine(LSB, 'implementation');
    AppendLine(LSB);
    AppendLine(LSB, '{%CLASSGROUP ''System.Classes.TPersistent''}');
    AppendLine(LSB);
    AppendLine(LSB, '{$R *.dfm}');
    if LIsIsapi then
    begin
      AppendLine(LSB);
      AppendLine(LSB, 'var');
      AppendLine(LSB, '  GLock: TCriticalSection = nil;');
      AppendLine(LSB, '  GServerModule: TMcpServerModule = nil;');
      AppendLine(LSB);
      AppendLine(LSB, '{ WebBroker pools TWebModule instances across concurrent worker threads in IIS.');
      AppendLine(LSB, '  Keep a single TMcpServerModule per process, started once under GLock. }');
      AppendLine(LSB, 'function GetSharedMCPServer: TAefosMCPServer;');
      AppendLine(LSB, 'begin');
      AppendLine(LSB, '  GLock.Enter;');
      AppendLine(LSB, '  try');
      AppendLine(LSB, '    if GServerModule = nil then');
      AppendLine(LSB, '    begin');
      AppendLine(LSB, '      GServerModule := TMcpServerModule.Create(nil);');
      AppendLine(LSB, '      GServerModule.MCPServer.Start;');
      AppendLine(LSB, '    end;');
      AppendLine(LSB, '    Result := GServerModule.MCPServer;');
      AppendLine(LSB, '  finally');
      AppendLine(LSB, '    GLock.Leave;');
      AppendLine(LSB, '  end;');
      AppendLine(LSB, 'end;');
    end;
    AppendLine(LSB);
    AppendLine(LSB, '{ TMcpServerModule }');
    AppendLine(LSB);
    AppendLine(LSB, 'procedure TMcpServerModule.DataModuleCreate(Sender: TObject);');
    AppendLine(LSB, 'var');
    AppendLine(LSB, '  LEnvToken: string;');
    AppendLine(LSB, 'begin');
    AppendLine(LSB, '  LEnvToken := GetEnvironmentVariable(''AEFOS_MCP_TOKEN'');');
    AppendLine(LSB, '  if LEnvToken <> '''' then');
    AppendLine(LSB, '    MCPServer.AuthToken := LEnvToken');
    AppendLine(LSB, '  else');
    AppendLine(LSB, '    // Move this fallback token out of source code before shipping to production.');
    AppendLine(LSB, '    MCPServer.AuthToken := ' + EscapePascalString(AOptions.AuthToken) + ';');
    AppendLine(LSB);
    if LIsAttr then
    begin
      AppendLine(LSB, '  FHelloTools := TMcpHelloTools.Create;');
      AppendLine(LSB, '  TAefosMCPAttributeTools.Register(MCPToolSet, FHelloTools);');
    end
    else
    begin
      AppendLine(LSB, '  // Register your ERP tools here.');
      AppendLine(LSB, '  MCPToolSet.Fluent');
      AppendLine(LSB, '    .Add(''hello'', ''Returns a greeting for the given name'')');
      AppendLine(LSB, '      .Param(''name'', ''Name to greet'').AsString.Required');
      AppendLine(LSB, '      .Risk(mrlReadOnly)');
      AppendLine(LSB, '      .Execute(HandleHelloTool);');
    end;
    AppendLine(LSB, 'end;');
    AppendLine(LSB);
    AppendLine(LSB, 'procedure TMcpServerModule.DataModuleDestroy(Sender: TObject);');
    AppendLine(LSB, 'begin');
    AppendLine(LSB, '  if MCPServer.Active then');
    AppendLine(LSB, '    MCPServer.Stop;');
    if LIsAttr then
      AppendLine(LSB, '  FreeAndNil(FHelloTools);');
    AppendLine(LSB, 'end;');
    if not LIsAttr then
    begin
      AppendLine(LSB);
      AppendLine(LSB, 'procedure TMcpServerModule.HandleHelloTool(Sender: TObject;');
      AppendLine(LSB, '  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;');
      AppendLine(LSB, '  var AResult: TAefosMCPToolResult);');
      AppendLine(LSB, 'var');
      AppendLine(LSB, '  LName: string;');
      AppendLine(LSB, 'begin');
      AppendLine(LSB, '  LName := AContext.AsString(''name'');');
      AppendLine(LSB, '  // Put your ERP business logic calls here.');
      AppendLine(LSB, '  AResult := TAefosMCPToolResult.Text(''Hello, '' + LName);');
      AppendLine(LSB, 'end;');
    end;
    if LIsIsapi then
    begin
      AppendLine(LSB);
      AppendLine(LSB, 'initialization');
      AppendLine(LSB, '  GLock := TCriticalSection.Create;');
      AppendLine(LSB);
      AppendLine(LSB, 'finalization');
      AppendLine(LSB, '  if Assigned(GLock) then');
      AppendLine(LSB, '  begin');
      AppendLine(LSB, '    GLock.Enter;');
      AppendLine(LSB, '    try');
      AppendLine(LSB, '      if Assigned(GServerModule) then');
      AppendLine(LSB, '      begin');
      AppendLine(LSB, '        if GServerModule.MCPServer.Active then');
      AppendLine(LSB, '          GServerModule.MCPServer.Stop;');
      AppendLine(LSB, '        FreeAndNil(GServerModule);');
      AppendLine(LSB, '      end;');
      AppendLine(LSB, '    finally');
      AppendLine(LSB, '      GLock.Leave;');
      AppendLine(LSB, '    end;');
      AppendLine(LSB, '    FreeAndNil(GLock);');
      AppendLine(LSB, '  end;');
    end;
    AppendLine(LSB);
    AppendLine(LSB, 'end.');
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function BuildConsoleDpr(const AOptions: TAefosWizardOptions): string;
var
  LSB: TStringBuilder;
begin
  LSB := TStringBuilder.Create;
  try
    AppendLine(LSB, 'program ' + Trim(AOptions.ProjectName) + ';');
    AppendLine(LSB);
    AppendLine(LSB, '{$APPTYPE CONSOLE}');
    AppendLine(LSB);
    AppendLine(LSB, 'uses');
    AppendLine(LSB, '  System.SysUtils,');
    if AOptions.Transport = wtHttp then
    begin
      AppendLine(LSB, '  System.Classes,');
      AppendLine(LSB, '  Winapi.Windows,');
    end;
    if AOptions.ToolStyle = wtsAttributes then
      AppendLine(LSB, '  uMcpHelloTools in ''uMcpHelloTools.pas'',');
    AppendLine(LSB, '  uMcpServerModule in ''uMcpServerModule.pas'' {McpServerModule: TDataModule};');
    AppendLine(LSB);
    if AOptions.Transport = wtHttp then
    begin
      AppendLine(LSB, 'function EnterPressedOnConsole: Boolean;');
      AppendLine(LSB, 'var');
      AppendLine(LSB, '  LHandle: THandle;');
      AppendLine(LSB, '  LRec: TInputRecord;');
      AppendLine(LSB, '  LCount: DWORD;');
      AppendLine(LSB, 'begin');
      AppendLine(LSB, '  Result := False;');
      AppendLine(LSB, '  LHandle := GetStdHandle(STD_INPUT_HANDLE);');
      AppendLine(LSB, '  if LHandle = INVALID_HANDLE_VALUE then');
      AppendLine(LSB, '    Exit;');
      AppendLine(LSB, '  while PeekConsoleInput(LHandle, LRec, 1, LCount) and (LCount > 0) do');
      AppendLine(LSB, '  begin');
      AppendLine(LSB, '    ReadConsoleInput(LHandle, LRec, 1, LCount);');
      AppendLine(LSB, '    if (LRec.EventType = KEY_EVENT) and LRec.Event.KeyEvent.bKeyDown and');
      AppendLine(LSB, '       (LRec.Event.KeyEvent.wVirtualKeyCode = VK_RETURN) then');
      AppendLine(LSB, '      Exit(True);');
      AppendLine(LSB, '  end;');
      AppendLine(LSB, 'end;');
      AppendLine(LSB);
    end;
    AppendLine(LSB, 'var');
    AppendLine(LSB, '  LModule: TMcpServerModule;');
    AppendLine(LSB, 'begin');
    AppendLine(LSB, '  ReportMemoryLeaksOnShutdown := True;');
    AppendLine(LSB, '  LModule := TMcpServerModule.Create(nil);');
    AppendLine(LSB, '  try');
    AppendLine(LSB, '    try');
    AppendLine(LSB, '      LModule.MCPServer.Start;');
    if AOptions.Transport = wtStdio then
      AppendLine(LSB, '      LModule.MCPServer.RunUntilClosed;')
    else
    begin
      AppendLine(LSB, '      WriteLn(''MCP server listening at '', LModule.MCPServer.GetEndpointUrl);');
      AppendLine(LSB, '      WriteLn(''Press ENTER to stop...'');');
      AppendLine(LSB, '      while not EnterPressedOnConsole do');
      AppendLine(LSB, '        CheckSynchronize(50);');
    end;
    AppendLine(LSB, '      LModule.MCPServer.Stop;');
    AppendLine(LSB, '    except');
    AppendLine(LSB, '      on E: Exception do');
    AppendLine(LSB, '      begin');
    if AOptions.Transport = wtStdio then
      AppendLine(LSB, '        WriteLn(ErrOutput, ''Error: '', E.ClassName, '': '', E.Message);')
    else
      AppendLine(LSB, '        WriteLn(''Error: '', E.ClassName, '': '', E.Message);');
    AppendLine(LSB, '        ExitCode := 1;');
    AppendLine(LSB, '      end;');
    AppendLine(LSB, '    end;');
    AppendLine(LSB, '  finally');
    AppendLine(LSB, '    LModule.Free;');
    AppendLine(LSB, '  end;');
    AppendLine(LSB, 'end.');
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function BuildServiceDpr(const AOptions: TAefosWizardOptions): string;
var
  LSB: TStringBuilder;
begin
  LSB := TStringBuilder.Create;
  try
    AppendLine(LSB, 'program ' + Trim(AOptions.ProjectName) + ';');
    AppendLine(LSB);
    AppendLine(LSB, 'uses');
    AppendLine(LSB, '  Vcl.SvcMgr,');
    if AOptions.ToolStyle = wtsAttributes then
      AppendLine(LSB, '  uMcpHelloTools in ''uMcpHelloTools.pas'',');
    AppendLine(LSB, '  uMcpService in ''uMcpService.pas'' {McpService: TService},');
    AppendLine(LSB, '  uMcpServerModule in ''uMcpServerModule.pas'' {McpServerModule: TDataModule};');
    AppendLine(LSB);
    AppendLine(LSB, 'begin');
    AppendLine(LSB, '  if not Application.DelayInitialize or Application.Installing then');
    AppendLine(LSB, '    Application.Initialize;');
    AppendLine(LSB, '  Application.CreateForm(TMcpService, McpService);');
    AppendLine(LSB, '  Application.Run;');
    AppendLine(LSB, 'end.');
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function BuildServicePas: string;
var
  LSB: TStringBuilder;
begin
  LSB := TStringBuilder.Create;
  try
    AppendLine(LSB, 'unit uMcpService;');
    AppendLine(LSB);
    AppendLine(LSB, 'interface');
    AppendLine(LSB);
    AppendLine(LSB, 'uses');
    AppendLine(LSB, '  Winapi.Windows,');
    AppendLine(LSB, '  System.SysUtils,');
    AppendLine(LSB, '  System.Classes,');
    AppendLine(LSB, '  Vcl.SvcMgr,');
    AppendLine(LSB, '  uMcpServerModule;');
    AppendLine(LSB);
    AppendLine(LSB, 'type');
    AppendLine(LSB, '  TMcpService = class(TService)');
    AppendLine(LSB, '    procedure ServiceStart(Sender: TService; var Started: Boolean);');
    AppendLine(LSB, '    procedure ServiceStop(Sender: TService; var Stopped: Boolean);');
    AppendLine(LSB, '  private');
    AppendLine(LSB, '    FServerModule: TMcpServerModule;');
    AppendLine(LSB, '  public');
    AppendLine(LSB, '    function GetServiceController: TServiceController; override;');
    AppendLine(LSB, '  end;');
    AppendLine(LSB);
    AppendLine(LSB, 'var');
    AppendLine(LSB, '  McpService: TMcpService;');
    AppendLine(LSB);
    AppendLine(LSB, 'implementation');
    AppendLine(LSB);
    AppendLine(LSB, '{$R *.dfm}');
    AppendLine(LSB);
    AppendLine(LSB, 'procedure ServiceController(CtrlCode: DWord); stdcall;');
    AppendLine(LSB, 'begin');
    AppendLine(LSB, '  McpService.Controller(CtrlCode);');
    AppendLine(LSB, 'end;');
    AppendLine(LSB);
    AppendLine(LSB, 'function TMcpService.GetServiceController: TServiceController;');
    AppendLine(LSB, 'begin');
    AppendLine(LSB, '  Result := ServiceController;');
    AppendLine(LSB, 'end;');
    AppendLine(LSB);
    AppendLine(LSB, 'procedure TMcpService.ServiceStart(Sender: TService; var Started: Boolean);');
    AppendLine(LSB, 'begin');
    AppendLine(LSB, '  FServerModule := TMcpServerModule.Create(nil);');
    AppendLine(LSB, '  FServerModule.MCPServer.Start;');
    AppendLine(LSB, '  Started := True;');
    AppendLine(LSB, 'end;');
    AppendLine(LSB);
    AppendLine(LSB, 'procedure TMcpService.ServiceStop(Sender: TService; var Stopped: Boolean);');
    AppendLine(LSB, 'begin');
    AppendLine(LSB, '  if Assigned(FServerModule) then');
    AppendLine(LSB, '  begin');
    AppendLine(LSB, '    if FServerModule.MCPServer.Active then');
    AppendLine(LSB, '      FServerModule.MCPServer.Stop;');
    AppendLine(LSB, '    FreeAndNil(FServerModule);');
    AppendLine(LSB, '  end;');
    AppendLine(LSB, '  Stopped := True;');
    AppendLine(LSB, 'end;');
    AppendLine(LSB);
    AppendLine(LSB, 'end.');
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function BuildServiceDfm(const AOptions: TAefosWizardOptions): string;
var
  LSB: TStringBuilder;
begin
  LSB := TStringBuilder.Create;
  try
    AppendLine(LSB, 'object McpService: TMcpService');
    AppendLine(LSB, '  DisplayName = ' + EscapeDfmString(Trim(AOptions.ProjectName)));
    AppendLine(LSB, '  OnStart = ServiceStart');
    AppendLine(LSB, '  OnStop = ServiceStop');
    AppendLine(LSB, '  Height = 150');
    AppendLine(LSB, '  Width = 215');
    AppendLine(LSB, 'end');
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function BuildIsapiDpr(const AOptions: TAefosWizardOptions): string;
var
  LSB: TStringBuilder;
begin
  LSB := TStringBuilder.Create;
  try
    AppendLine(LSB, 'library ' + Trim(AOptions.ProjectName) + ';');
    AppendLine(LSB);
    AppendLine(LSB, 'uses');
    AppendLine(LSB, '  Winapi.ActiveX,');
    AppendLine(LSB, '  System.Win.ComObj,');
    AppendLine(LSB, '  Web.WebBroker,');
    AppendLine(LSB, '  Web.Win.ISAPIApp,');
    AppendLine(LSB, '  Web.Win.ISAPIThreadPool,');
    AppendLine(LSB, '  Aefos.Comp.MCP.WebBroker.Isapi,');
    if AOptions.ToolStyle = wtsAttributes then
      AppendLine(LSB, '  uMcpHelloTools in ''uMcpHelloTools.pas'',');
    AppendLine(LSB, '  uMcpServerModule in ''uMcpServerModule.pas'' {McpServerModule: TDataModule},');
    AppendLine(LSB, '  uMcpWebModule in ''uMcpWebModule.pas'' {McpWebModule: TWebModule};');
    AppendLine(LSB);
    AppendLine(LSB, 'exports');
    AppendLine(LSB, '  GetExtensionVersion,');
    AppendLine(LSB, '  HttpExtensionProc,');
    AppendLine(LSB, '  TerminateExtension;');
    AppendLine(LSB);
    AppendLine(LSB, 'begin');
    AppendLine(LSB, '  CoInitFlags := COINIT_MULTITHREADED;');
    AppendLine(LSB, '  Application.Initialize;');
    AppendLine(LSB, '  Application.WebModuleClass := WebModuleClass;');
    AppendLine(LSB, '  Application.Run;');
    AppendLine(LSB, 'end.');
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function BuildWebModulePas: string;
var
  LSB: TStringBuilder;
begin
  LSB := TStringBuilder.Create;
  try
    AppendLine(LSB, 'unit uMcpWebModule;');
    AppendLine(LSB);
    AppendLine(LSB, 'interface');
    AppendLine(LSB);
    AppendLine(LSB, 'uses');
    AppendLine(LSB, '  System.SysUtils,');
    AppendLine(LSB, '  System.Classes,');
    AppendLine(LSB, '  Web.HTTPApp,');
    AppendLine(LSB, '  Aefos.Comp.MCP.WebBroker;');
    AppendLine(LSB);
    AppendLine(LSB, 'type');
    AppendLine(LSB, '  TMcpWebModule = class(TWebModule)');
    AppendLine(LSB, '    MCPDispatcher: TAefosMCPWebBrokerDispatcher;');
    AppendLine(LSB, '    procedure WebModuleCreate(Sender: TObject);');
    AppendLine(LSB, '  end;');
    AppendLine(LSB);
    AppendLine(LSB, 'var');
    AppendLine(LSB, '  WebModuleClass: TComponentClass = TMcpWebModule;');
    AppendLine(LSB);
    AppendLine(LSB, 'implementation');
    AppendLine(LSB);
    AppendLine(LSB, 'uses');
    AppendLine(LSB, '  uMcpServerModule;');
    AppendLine(LSB);
    AppendLine(LSB, '{%CLASSGROUP ''System.Classes.TPersistent''}');
    AppendLine(LSB);
    AppendLine(LSB, '{$R *.dfm}');
    AppendLine(LSB);
    AppendLine(LSB, '{ TMcpWebModule }');
    AppendLine(LSB);
    AppendLine(LSB, 'procedure TMcpWebModule.WebModuleCreate(Sender: TObject);');
    AppendLine(LSB, 'begin');
    AppendLine(LSB, '  MCPDispatcher.Server := GetSharedMCPServer;');
    AppendLine(LSB, 'end;');
    AppendLine(LSB);
    AppendLine(LSB, 'end.');
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function BuildWebModuleDfm: string;
var
  LSB: TStringBuilder;
begin
  LSB := TStringBuilder.Create;
  try
    AppendLine(LSB, 'object McpWebModule: TMcpWebModule');
    AppendLine(LSB, '  OnCreate = WebModuleCreate');
    AppendLine(LSB, '  Actions = <>');
    AppendLine(LSB, '  Height = 230');
    AppendLine(LSB, '  Width = 415');
    AppendLine(LSB, '  object MCPDispatcher: TAefosMCPWebBrokerDispatcher');
    AppendLine(LSB, '    Left = 160');
    AppendLine(LSB, '    Top = 72');
    AppendLine(LSB, '  end');
    AppendLine(LSB, 'end');
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function GenerateAefosWizardFiles(const AOptions: TAefosWizardOptions): TAefosWizardGeneratedFiles;
var
  LList: TList<TAefosWizardGeneratedFile>;

  procedure AddFile(const ARelativePath, AContent: string);
  var
    LFile: TAefosWizardGeneratedFile;
  begin
    LFile.RelativePath := ARelativePath;
    LFile.Content := AContent;
    LList.Add(LFile);
  end;

begin
  ValidateAefosWizardOptions(AOptions);
  LList := TList<TAefosWizardGeneratedFile>.Create;
  try
    case AOptions.ProjectKind of
      wpkConsole:
        AddFile(Trim(AOptions.ProjectName) + '.dpr', BuildConsoleDpr(AOptions));
      wpkService:
        begin
          AddFile(Trim(AOptions.ProjectName) + '.dpr', BuildServiceDpr(AOptions));
          AddFile('uMcpService.pas', BuildServicePas);
          AddFile('uMcpService.dfm', BuildServiceDfm(AOptions));
        end;
      wpkIsapi:
        begin
          AddFile(Trim(AOptions.ProjectName) + '.dpr', BuildIsapiDpr(AOptions));
          AddFile('uMcpWebModule.pas', BuildWebModulePas);
          AddFile('uMcpWebModule.dfm', BuildWebModuleDfm);
        end;
      wpkDataModule:
        ; // Host owns the application
    end;

    AddFile('uMcpServerModule.pas', BuildServerModulePas(AOptions));
    AddFile('uMcpServerModule.dfm', BuildServerModuleDfm(AOptions));

    if AOptions.ToolStyle = wtsAttributes then
      AddFile('uMcpHelloTools.pas', BuildHelloToolsPas);

    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

end.
