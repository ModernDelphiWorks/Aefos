program AefosWizardTests;

{$APPTYPE CONSOLE}
{$R+}

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  Aefos.Comp.Wizard.Generator;

var
  GTotalTests: Integer = 0;
  GPassedTests: Integer = 0;
  GFailedTests: Integer = 0;

procedure AssertTrue(ACondition: Boolean; const AMessage: string);
begin
  Inc(GTotalTests);
  if ACondition then
    Inc(GPassedTests)
  else
  begin
    Inc(GFailedTests);
    WriteLn('  [FAIL] ', AMessage);
  end;
end;

procedure AssertEqualsInt(AExpected, AActual: Integer; const AMessage: string);
begin
  Inc(GTotalTests);
  if AExpected = AActual then
    Inc(GPassedTests)
  else
  begin
    Inc(GFailedTests);
    WriteLn(Format('  [FAIL] %s: expected %d got %d',
      [AMessage, AExpected, AActual]));
  end;
end;

procedure AssertContains(const AHaystack, ANeedle, AMessage: string);
begin
  AssertTrue(Pos(ANeedle, AHaystack) > 0,
    Format('%s (missing "%s")', [AMessage, ANeedle]));
end;

procedure AssertRefused(const AOptions: TAefosWizardOptions;
  const AExpectedMsgFragment, ACaseName: string);
var
  LRaised: Boolean;
  LMsg: string;
begin
  LRaised := False;
  LMsg := '';
  try
    GenerateAefosWizardFiles(AOptions);
  except
    on E: EAefosWizardError do
    begin
      LRaised := True;
      LMsg := E.Message;
    end;
  end;
  AssertTrue(LRaised, ACaseName + ': expected EAefosWizardError');
  if LRaised then
    AssertTrue(Pos(LowerCase(AExpectedMsgFragment), LowerCase(LMsg)) > 0,
      Format('%s: message "%s" did not contain "%s"',
        [ACaseName, LMsg, AExpectedMsgFragment]));
end;

function ValidBaseOptions: TAefosWizardOptions;
begin
  Result := DefaultAefosWizardOptions;
  Result.ProjectKind := wpkConsole;
  Result.Transport := wtHttp;
  Result.Host := '127.0.0.1';
  Result.Port := 18765;
  Result.AuthToken := 'test-token';
  Result.ToolStyle := wtsFluent;
  Result.ProjectName := 'TestMcpApp';
  Result.ProjectFolder := 'C:\Temp\TestMcpApp';
  Result.AefosFolder := 'C:\Aefos';
end;

function HasInlineVarAfterBegin(const ACode: string): Boolean;
var
  LLines: TStringList;
  LIdx: Integer;
  LTrimmed: string;
  LDepth: Integer;
begin
  Result := False;
  LLines := TStringList.Create;
  try
    LLines.Text := ACode;
    LDepth := 0;
    for LIdx := 0 to LLines.Count - 1 do
    begin
      LTrimmed := LowerCase(Trim(LLines[LIdx]));
      if LTrimmed = '' then
        Continue;

      if LDepth > 0 then
      begin
        if (Pos('var ', LTrimmed) = 1) or (Pos(' var ', LTrimmed) > 0) then
          Exit(True);
      end;

      if (LTrimmed = 'begin') or (Pos(' begin', LTrimmed) > 0) or
         (LTrimmed = 'try') or (Pos('case ', LTrimmed) = 1) then
        Inc(LDepth)
      else if (LTrimmed = 'end;') or (LTrimmed = 'end.') or (LTrimmed = 'end') then
      begin
        if LDepth > 0 then
          Dec(LDepth);
      end;
    end;
  finally
    LLines.Free;
  end;
end;

function EndsWithCrLf(const AText: string): Boolean;
var
  LLen: Integer;
begin
  LLen := Length(AText);
  Result := (LLen >= 2) and (AText[LLen - 1] = #13) and (AText[LLen] = #10);
end;

function FindFileContent(const AFiles: TAefosWizardGeneratedFiles;
  const ARelativePath: string; out AContent: string): Boolean;
var
  LIdx: Integer;
begin
  for LIdx := 0 to High(AFiles) do
  begin
    if SameText(AFiles[LIdx].RelativePath, ARelativePath) then
    begin
      AContent := AFiles[LIdx].Content;
      Exit(True);
    end;
  end;
  AContent := '';
  Result := False;
end;

procedure CheckFileRules(const AFiles: TAefosWizardGeneratedFiles;
  const ALabel: string);
var
  LIdx: Integer;
  LExt: string;
begin
  for LIdx := 0 to High(AFiles) do
  begin
    AssertTrue(EndsWithCrLf(AFiles[LIdx].Content),
      Format('%s [%s]: must end with CRLF', [ALabel, AFiles[LIdx].RelativePath]));
    LExt := LowerCase(ExtractFileExt(AFiles[LIdx].RelativePath));
    if (LExt = '.pas') or (LExt = '.dpr') then
      AssertTrue(not HasInlineVarAfterBegin(AFiles[LIdx].Content),
        Format('%s [%s]: must not contain inline var after begin',
          [ALabel, AFiles[LIdx].RelativePath]));
  end;
end;

procedure RunValidationTests;
var
  LOpt: TAefosWizardOptions;
begin
  WriteLn('Running validation tests...');

  LOpt := ValidBaseOptions;
  LOpt.ProjectKind := wpkService;
  LOpt.Transport := wtStdio;
  AssertRefused(LOpt, 'service', 'Service with stdio');

  LOpt := ValidBaseOptions;
  LOpt.ProjectKind := wpkIsapi;
  LOpt.Transport := wtStdio;
  AssertRefused(LOpt, 'isapi', 'ISAPI with stdio');

  LOpt := ValidBaseOptions;
  LOpt.ProjectKind := wpkDataModule;
  LOpt.Transport := wtStdio;
  AssertRefused(LOpt, 'data module', 'DataModule with stdio');

  LOpt := ValidBaseOptions;
  LOpt.Port := 0;
  AssertRefused(LOpt, 'port', 'HTTP with port 0');

  LOpt := ValidBaseOptions;
  LOpt.Host := '   ';
  AssertRefused(LOpt, 'host', 'HTTP with empty host');

  LOpt := ValidBaseOptions;
  LOpt.AuthToken := '';
  AssertRefused(LOpt, 'token', 'Empty token');

  LOpt := ValidBaseOptions;
  LOpt.AuthToken := 'abc'#13#10'def';
  AssertRefused(LOpt, 'line breaks', 'Token with CRLF');

  LOpt := ValidBaseOptions;
  LOpt.ProjectName := '';
  AssertRefused(LOpt, 'identifier', 'Empty project name');

  LOpt := ValidBaseOptions;
  LOpt.ProjectName := '1BadName';
  AssertRefused(LOpt, 'identifier', 'Digit-prefixed project name');

  LOpt := ValidBaseOptions;
  LOpt.ProjectName := 'begin';
  AssertRefused(LOpt, 'identifier', 'Reserved-word project name');

  LOpt := ValidBaseOptions;
  LOpt.ProjectName := 'bad-name';
  AssertRefused(LOpt, 'identifier', 'Hyphenated project name');

  LOpt := ValidBaseOptions;
  LOpt.ProjectFolder := '';
  AssertRefused(LOpt, 'project folder', 'Empty project folder for console');

  LOpt := ValidBaseOptions;
  LOpt.AefosFolder := '';
  AssertRefused(LOpt, 'aefos folder', 'Empty Aefos folder');
end;

procedure RunGenerationTests;
var
  LOpt: TAefosWizardOptions;
  LFiles: TAefosWizardGeneratedFiles;
  LContent: string;
  LPaths: TArray<string>;
begin
  WriteLn('Running generation tests...');

  // Console HTTP Fluent
  LOpt := ValidBaseOptions;
  LFiles := GenerateAefosWizardFiles(LOpt);
  AssertEqualsInt(3, Length(LFiles), 'Console+Fluent file count');
  AssertTrue(FindFileContent(LFiles, 'TestMcpApp.dpr', LContent), 'Console+Fluent has .dpr');
  AssertTrue(FindFileContent(LFiles, 'uMcpServerModule.pas', LContent), 'Console+Fluent has module .pas');
  AssertContains(LContent, 'test-token', 'Token reaches module .pas');
  AssertContains(LContent, 'AEFOS_MCP_TOKEN', 'Env var read in module .pas');
  AssertTrue(FindFileContent(LFiles, 'uMcpServerModule.dfm', LContent), 'Console+Fluent has module .dfm');
  AssertContains(LContent, 'Port = 18765', 'Port reaches module .dfm');
  CheckFileRules(LFiles, 'Console+Fluent');
  LPaths := GetAefosWizardSearchPaths(LOpt);
  AssertEqualsInt(2, Length(LPaths), 'Console+Fluent search path count');

  // Console stdio Attributes
  LOpt := ValidBaseOptions;
  LOpt.Transport := wtStdio;
  LOpt.ToolStyle := wtsAttributes;
  LFiles := GenerateAefosWizardFiles(LOpt);
  AssertEqualsInt(4, Length(LFiles), 'Console+Stdio+Attributes file count');
  AssertTrue(FindFileContent(LFiles, 'uMcpHelloTools.pas', LContent), 'Attributes has uMcpHelloTools.pas');
  AssertContains(LContent, '{$WARN UNKNOWN_CUSTOM_ATTRIBUTE ERROR}', 'Attributes has WARN directive');
  CheckFileRules(LFiles, 'Console+Stdio+Attributes');
  LPaths := GetAefosWizardSearchPaths(LOpt);
  AssertEqualsInt(3, Length(LPaths), 'Attributes search path count');

  // Service Fluent
  LOpt := ValidBaseOptions;
  LOpt.ProjectKind := wpkService;
  LFiles := GenerateAefosWizardFiles(LOpt);
  AssertEqualsInt(5, Length(LFiles), 'Service+Fluent file count');
  AssertTrue(FindFileContent(LFiles, 'uMcpService.pas', LContent), 'Service has uMcpService.pas');
  AssertTrue(FindFileContent(LFiles, 'uMcpService.dfm', LContent), 'Service has uMcpService.dfm');
  CheckFileRules(LFiles, 'Service+Fluent');

  // ISAPI Fluent
  LOpt := ValidBaseOptions;
  LOpt.ProjectKind := wpkIsapi;
  LFiles := GenerateAefosWizardFiles(LOpt);
  AssertEqualsInt(5, Length(LFiles), 'ISAPI+Fluent file count');
  AssertTrue(FindFileContent(LFiles, 'TestMcpApp.dpr', LContent), 'ISAPI has .dpr');
  AssertContains(LContent, 'Aefos.Comp.MCP.WebBroker.Isapi', 'ISAPI uses chunked reader unit');
  AssertTrue(FindFileContent(LFiles, 'uMcpWebModule.pas', LContent), 'ISAPI has uMcpWebModule.pas');
  AssertTrue(FindFileContent(LFiles, 'uMcpWebModule.dfm', LContent), 'ISAPI has uMcpWebModule.dfm');
  CheckFileRules(LFiles, 'ISAPI+Fluent');
  LPaths := GetAefosWizardSearchPaths(LOpt);
  AssertEqualsInt(3, Length(LPaths), 'ISAPI search path count');

  // DataModule Fluent (empty ProjectFolder allowed)
  LOpt := ValidBaseOptions;
  LOpt.ProjectKind := wpkDataModule;
  LOpt.ProjectFolder := '';
  LFiles := GenerateAefosWizardFiles(LOpt);
  AssertEqualsInt(2, Length(LFiles), 'DataModule+Fluent file count');
  CheckFileRules(LFiles, 'DataModule+Fluent');

  // DataModule Attributes
  LOpt := ValidBaseOptions;
  LOpt.ProjectKind := wpkDataModule;
  LOpt.ProjectFolder := '';
  LOpt.ToolStyle := wtsAttributes;
  LFiles := GenerateAefosWizardFiles(LOpt);
  AssertEqualsInt(3, Length(LFiles), 'DataModule+Attributes file count');
  CheckFileRules(LFiles, 'DataModule+Attributes');
end;

function BuildDataModuleHostDpr(const AProjectName: string;
  AToolStyle: TAefosWizardToolStyle): string;
var
  LSB: TStringBuilder;
begin
  LSB := TStringBuilder.Create;
  try
    LSB.Append('program ' + AProjectName + ';'#13#10);
    LSB.Append(#13#10);
    LSB.Append('{$APPTYPE CONSOLE}'#13#10);
    LSB.Append(#13#10);
    LSB.Append('uses'#13#10);
    LSB.Append('  System.SysUtils,'#13#10);
    LSB.Append('  System.Classes,'#13#10);
    LSB.Append('  Winapi.Windows,'#13#10);
    if AToolStyle = wtsAttributes then
      LSB.Append('  uMcpHelloTools in ''uMcpHelloTools.pas'','#13#10);
    LSB.Append('  uMcpServerModule in ''uMcpServerModule.pas'' {McpServerModule: TDataModule};'#13#10);
    LSB.Append(#13#10);
    LSB.Append('function EnterPressedOnConsole: Boolean;'#13#10);
    LSB.Append('var'#13#10);
    LSB.Append('  LHandle: THandle;'#13#10);
    LSB.Append('  LRec: TInputRecord;'#13#10);
    LSB.Append('  LCount: DWORD;'#13#10);
    LSB.Append('begin'#13#10);
    LSB.Append('  Result := False;'#13#10);
    LSB.Append('  LHandle := GetStdHandle(STD_INPUT_HANDLE);'#13#10);
    LSB.Append('  if LHandle = INVALID_HANDLE_VALUE then'#13#10);
    LSB.Append('    Exit;'#13#10);
    LSB.Append('  while PeekConsoleInput(LHandle, LRec, 1, LCount) and (LCount > 0) do'#13#10);
    LSB.Append('  begin'#13#10);
    LSB.Append('    ReadConsoleInput(LHandle, LRec, 1, LCount);'#13#10);
    LSB.Append('    if (LRec.EventType = KEY_EVENT) and LRec.Event.KeyEvent.bKeyDown and'#13#10);
    LSB.Append('       (LRec.Event.KeyEvent.wVirtualKeyCode = VK_RETURN) then'#13#10);
    LSB.Append('      Exit(True);'#13#10);
    LSB.Append('  end;'#13#10);
    LSB.Append('end;'#13#10);
    LSB.Append(#13#10);
    LSB.Append('var'#13#10);
    LSB.Append('  LModule: TMcpServerModule;'#13#10);
    LSB.Append('begin'#13#10);
    LSB.Append('  ReportMemoryLeaksOnShutdown := True;'#13#10);
    LSB.Append('  LModule := TMcpServerModule.Create(nil);'#13#10);
    LSB.Append('  try'#13#10);
    LSB.Append('    LModule.MCPServer.Start;'#13#10);
    LSB.Append('    WriteLn(''Host running at '', LModule.MCPServer.GetEndpointUrl);'#13#10);
    LSB.Append('    WriteLn(''Press ENTER to stop...'');'#13#10);
    LSB.Append('    while not EnterPressedOnConsole do'#13#10);
    LSB.Append('      CheckSynchronize(50);'#13#10);
    LSB.Append('    LModule.MCPServer.Stop;'#13#10);
    LSB.Append('  finally'#13#10);
    LSB.Append('    LModule.Free;'#13#10);
    LSB.Append('  end;'#13#10);
    LSB.Append('end.'#13#10);
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

procedure WriteAllCombinations(const AOutRoot: string);
type
  TComboSpec = record
    FolderName: string;
    Kind: TAefosWizardProjectKind;
    Transport: TAefosWizardTransport;
    ToolStyle: TAefosWizardToolStyle;
    KindLabel: string;
    TransportLabel: string;
  end;
const
  CCombos: array[0..9] of TComboSpec = (
    (FolderName: 'console_http_fluent'; Kind: wpkConsole; Transport: wtHttp; ToolStyle: wtsFluent; KindLabel: 'console'; TransportLabel: 'http'),
    (FolderName: 'console_http_attributes'; Kind: wpkConsole; Transport: wtHttp; ToolStyle: wtsAttributes; KindLabel: 'console'; TransportLabel: 'http'),
    (FolderName: 'console_stdio_fluent'; Kind: wpkConsole; Transport: wtStdio; ToolStyle: wtsFluent; KindLabel: 'console'; TransportLabel: 'stdio'),
    (FolderName: 'console_stdio_attributes'; Kind: wpkConsole; Transport: wtStdio; ToolStyle: wtsAttributes; KindLabel: 'console'; TransportLabel: 'stdio'),
    (FolderName: 'service_http_fluent'; Kind: wpkService; Transport: wtHttp; ToolStyle: wtsFluent; KindLabel: 'service'; TransportLabel: 'http'),
    (FolderName: 'service_http_attributes'; Kind: wpkService; Transport: wtHttp; ToolStyle: wtsAttributes; KindLabel: 'service'; TransportLabel: 'http'),
    (FolderName: 'isapi_hosted_fluent'; Kind: wpkIsapi; Transport: wtHttp; ToolStyle: wtsFluent; KindLabel: 'isapi'; TransportLabel: 'hosted'),
    (FolderName: 'isapi_hosted_attributes'; Kind: wpkIsapi; Transport: wtHttp; ToolStyle: wtsAttributes; KindLabel: 'isapi'; TransportLabel: 'hosted'),
    (FolderName: 'datamodule_http_fluent'; Kind: wpkDataModule; Transport: wtHttp; ToolStyle: wtsFluent; KindLabel: 'datamodule'; TransportLabel: 'http'),
    (FolderName: 'datamodule_http_attributes'; Kind: wpkDataModule; Transport: wtHttp; ToolStyle: wtsAttributes; KindLabel: 'datamodule'; TransportLabel: 'http')
  );
var
  LIdx: Integer;
  LFIdx: Integer;
  LOpt: TAefosWizardOptions;
  LFiles: TAefosWizardGeneratedFiles;
  LComboDir: string;
  LFilePath: string;
  LDprName: string;
  LCombosLog: TStringList;
begin
  if not TDirectory.Exists(AOutRoot) then
    TDirectory.CreateDirectory(AOutRoot);

  LCombosLog := TStringList.Create;
  try
    for LIdx := Low(CCombos) to High(CCombos) do
    begin
      LComboDir := TPath.Combine(AOutRoot, CCombos[LIdx].FolderName);
      if not TDirectory.Exists(LComboDir) then
        TDirectory.CreateDirectory(LComboDir);

      LOpt := DefaultAefosWizardOptions;
      LOpt.ProjectKind := CCombos[LIdx].Kind;
      LOpt.Transport := CCombos[LIdx].Transport;
      LOpt.Host := '127.0.0.1';
      LOpt.Port := 18765;
      LOpt.AuthToken := 'test-token';
      LOpt.ToolStyle := CCombos[LIdx].ToolStyle;
      LOpt.ProjectName := 'Mcp_' + CCombos[LIdx].FolderName;
      LOpt.ProjectFolder := LComboDir;
      LOpt.AefosFolder := AOutRoot;

      LFiles := GenerateAefosWizardFiles(LOpt);
      LDprName := '';
      for LFIdx := 0 to High(LFiles) do
      begin
        LFilePath := TPath.Combine(LComboDir, LFiles[LFIdx].RelativePath);
        TFile.WriteAllText(LFilePath, LFiles[LFIdx].Content, TEncoding.UTF8);
        if SameText(ExtractFileExt(LFiles[LFIdx].RelativePath), '.dpr') then
          LDprName := LFiles[LFIdx].RelativePath;
      end;

      if CCombos[LIdx].Kind = wpkDataModule then
      begin
        LDprName := LOpt.ProjectName + '.dpr';
        LFilePath := TPath.Combine(LComboDir, LDprName);
        TFile.WriteAllText(LFilePath,
          BuildDataModuleHostDpr(LOpt.ProjectName, CCombos[LIdx].ToolStyle),
          TEncoding.UTF8);
      end;

      LCombosLog.Add(Format('%s;%s;%s;%s',
        [CCombos[LIdx].FolderName, LDprName, CCombos[LIdx].KindLabel,
         CCombos[LIdx].TransportLabel]));
    end;

    TFile.WriteAllText(TPath.Combine(AOutRoot, 'combos.txt'),
      LCombosLog.Text, TEncoding.ASCII);
  finally
    LCombosLog.Free;
  end;
end;

begin
  ReportMemoryLeaksOnShutdown := True;
  try
    RunValidationTests;
    RunGenerationTests;
    if Trim(ParamStr(1)) <> '' then
      WriteAllCombinations(Trim(ParamStr(1)));
    WriteLn('');
    WriteLn(Format('Summary: %d/%d assertions passed, %d failed.',
      [GPassedTests, GTotalTests, GFailedTests]));
    if GFailedTests > 0 then
      ExitCode := 1
    else
      ExitCode := 0;
  except
    on E: Exception do
    begin
      WriteLn('UNHANDLED EXCEPTION: ', E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
