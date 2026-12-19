program AefosComponentsDUnitX;

{$APPTYPE CONSOLE}
{$R+}

uses
  SysUtils,
  Classes,
  DUnitX.TestFramework,
  DUnitX.Loggers.Console,
  DUnitX.Loggers.Xml.NUnit,
  AefosComponents.TestCases;

type
  [TestFixture]
  TAefosComponentsFixture = class
  private
    procedure RunCase(const AIndex: Integer);
  public
    [Test] procedure Case01_Handshake;
    [Test] procedure Case02_ToolSetAndValidation;
    [Test] procedure Case03_LifecycleSafety;
    [Test] procedure Case04_ResourceSet;
    [Test] procedure Case06_SecurityAndAudit;
    [Test] procedure Case07_EndToEndHttp;
    [Test] procedure Case08_AIConnectionLifecycle;
    [Test] procedure Case09_OllamaProvider;
    [Test] procedure Case10_OpenAIProvider;
    [Test] procedure Case11_AcpProviderWithMcp;
    [Test] procedure Case12_CustomProviderLinkOcp;
    [Test] procedure Case13_TypesAndCollectionCoverage;
    [Test] procedure Case14_ProvisionAndCors;
    [Test] procedure Case15_RealHttpClientRoundTrip;
    [Test] procedure Case16_RealAcpStdioTransport;
    [Test] procedure Case17_GuardsAndGuardSet;
    [Test] procedure Case18_PermissionLevels;
    [Test] procedure Case20_ServerEngineToolResGuardHttpEdgeCases;
    [Test] procedure Case21_AIConnectionOllamaOpenAIEdgeCases;
    [Test] procedure Case22_AcpProviderEdgeCases;
    [Test] procedure Case23_DateTimeFirstClassMcp;
    [Test] procedure Case24_ToolContextTypedAccessors;
    [Test] procedure Case25_MCPFluentRegistration;
    [Test] procedure Case26_FluentJsonBuilder;
    [Test] procedure Case27_ConversationLayerAndAttachments;
    [Test] procedure Case28_OriginSessionPrincipal;
    [Test] procedure Case29_CallerScopeAndExposure;
    [Test] procedure Case30_StdioTransport;
    [Test] procedure Case31_ToolResults;
    [Test] procedure Case32_RichSchemas;
    [Test] procedure Case33_Prompts;
    [Test] procedure Case34_ResourceTemplatesAndFiles;
    [Test] procedure Case35_Protocol2026;
    [Test] procedure Case36_Scopes;
    [Test] procedure Case37_OAuth;
    [Test] procedure Case38_Https;
    [Test] procedure Case39_HttpDispatch;
    [Test] procedure Case40_ChunkedBodies;
    [Test] procedure Case41_McpApps;
    [Test] procedure Case42_McpClientHttp;
    [Test] procedure Case43_ToolResultCache;
    [Test] procedure Case44_UsageMetrics;
  end;

procedure TAefosComponentsFixture.RunCase(const AIndex: Integer);
var
  LProc: TAefosTestProc;
  LMsg: string;
begin
  ResetTestCounters;
  LProc := TestCaseProc(AIndex);
  Assert.IsTrue(Assigned(LProc), 'Test procedure must be assigned');
  LProc();
  if Assigned(GFailureLog) and (GFailureLog.Count > 0) then
    LMsg := GFailureLog.Text
  else
    LMsg := Format('Failed assertions: %d', [GFailedTests]);
  Assert.AreEqual(0, GFailedTests, LMsg);
end;

procedure TAefosComponentsFixture.Case01_Handshake;
begin
  RunCase(0);
end;

procedure TAefosComponentsFixture.Case02_ToolSetAndValidation;
begin
  RunCase(1);
end;

procedure TAefosComponentsFixture.Case03_LifecycleSafety;
begin
  RunCase(2);
end;

procedure TAefosComponentsFixture.Case04_ResourceSet;
begin
  RunCase(3);
end;

procedure TAefosComponentsFixture.Case06_SecurityAndAudit;
begin
  RunCase(4);
end;

procedure TAefosComponentsFixture.Case07_EndToEndHttp;
begin
  RunCase(5);
end;

procedure TAefosComponentsFixture.Case08_AIConnectionLifecycle;
begin
  RunCase(6);
end;

procedure TAefosComponentsFixture.Case09_OllamaProvider;
begin
  RunCase(7);
end;

procedure TAefosComponentsFixture.Case10_OpenAIProvider;
begin
  RunCase(8);
end;

procedure TAefosComponentsFixture.Case11_AcpProviderWithMcp;
begin
  RunCase(9);
end;

procedure TAefosComponentsFixture.Case12_CustomProviderLinkOcp;
begin
  RunCase(10);
end;

procedure TAefosComponentsFixture.Case13_TypesAndCollectionCoverage;
begin
  RunCase(11);
end;

procedure TAefosComponentsFixture.Case14_ProvisionAndCors;
begin
  RunCase(12);
end;

procedure TAefosComponentsFixture.Case15_RealHttpClientRoundTrip;
begin
  RunCase(13);
end;

procedure TAefosComponentsFixture.Case16_RealAcpStdioTransport;
begin
  RunCase(14);
end;

procedure TAefosComponentsFixture.Case17_GuardsAndGuardSet;
begin
  RunCase(15);
end;

procedure TAefosComponentsFixture.Case18_PermissionLevels;
begin
  RunCase(16);
end;

procedure TAefosComponentsFixture.Case20_ServerEngineToolResGuardHttpEdgeCases;
begin
  RunCase(17);
end;

procedure TAefosComponentsFixture.Case21_AIConnectionOllamaOpenAIEdgeCases;
begin
  RunCase(18);
end;

procedure TAefosComponentsFixture.Case22_AcpProviderEdgeCases;
begin
  RunCase(19);
end;

procedure TAefosComponentsFixture.Case23_DateTimeFirstClassMcp;
begin
  RunCase(20);
end;

procedure TAefosComponentsFixture.Case24_ToolContextTypedAccessors;
begin
  RunCase(21);
end;

procedure TAefosComponentsFixture.Case25_MCPFluentRegistration;
begin
  RunCase(22);
end;

procedure TAefosComponentsFixture.Case26_FluentJsonBuilder;
begin
  RunCase(23);
end;

procedure TAefosComponentsFixture.Case27_ConversationLayerAndAttachments;
begin
  RunCase(24);
end;

procedure TAefosComponentsFixture.Case28_OriginSessionPrincipal;
begin
  RunCase(25);
end;

procedure TAefosComponentsFixture.Case29_CallerScopeAndExposure;
begin
  RunCase(26);
end;

procedure TAefosComponentsFixture.Case30_StdioTransport;
begin
  RunCase(27);
end;

procedure TAefosComponentsFixture.Case31_ToolResults;
begin
  RunCase(28);
end;

procedure TAefosComponentsFixture.Case32_RichSchemas;
begin
  RunCase(29);
end;

procedure TAefosComponentsFixture.Case33_Prompts;
begin
  RunCase(30);
end;

procedure TAefosComponentsFixture.Case34_ResourceTemplatesAndFiles;
begin
  RunCase(31);
end;

procedure TAefosComponentsFixture.Case35_Protocol2026;
begin
  RunCase(32);
end;

procedure TAefosComponentsFixture.Case36_Scopes;
begin
  RunCase(33);
end;

procedure TAefosComponentsFixture.Case37_OAuth;
begin
  RunCase(34);
end;

procedure TAefosComponentsFixture.Case38_Https;
begin
  RunCase(35);
end;

procedure TAefosComponentsFixture.Case39_HttpDispatch;
begin
  RunCase(36);
end;

procedure TAefosComponentsFixture.Case40_ChunkedBodies;
begin
  RunCase(37);
end;

procedure TAefosComponentsFixture.Case41_McpApps;
begin
  RunCase(38);
end;

procedure TAefosComponentsFixture.Case42_McpClientHttp;
begin
  RunCase(39);
end;

procedure TAefosComponentsFixture.Case43_ToolResultCache;
begin
  RunCase(40);
end;

procedure TAefosComponentsFixture.Case44_UsageMetrics;
begin
  RunCase(41);
end;

var
  LRunner: ITestRunner;
  LResults: IRunResults;
  LLogger: ITestLogger;
  LNUnitLogger: ITestLogger;
begin
  if RunStdioChildIfRequested then
    Exit;
  try
    ReportMemoryLeaksOnShutdown := True;
    TDUnitX.CheckCommandLine;
    TDUnitX.RegisterTestFixture(TAefosComponentsFixture);

    LRunner := TDUnitX.CreateRunner;
    LRunner.UseRTTI := True;

    LLogger := TDUnitXConsoleLogger.Create(True);
    LRunner.AddLogger(LLogger);

    LNUnitLogger := TDUnitXXMLNUnitFileLogger.Create(TDUnitX.Options.XMLOutputFile);
    LRunner.AddLogger(LNUnitLogger);

    LResults := LRunner.Execute;
    if not LResults.AllPassed then
      ExitCode := 1
    else
      ExitCode := 0;
  except
    on E: Exception do
    begin
      WriteLn(E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
