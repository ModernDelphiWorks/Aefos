program AefosComponentsFPCUnit;

{$mode delphiunicode}
{$H+}

uses
  Classes,
  SysUtils,
  fpcunit,
  testregistry,
  consoletestrunner,
  AefosComponents.TestCases;

type
  TAefosComponentsTestCase = class(TTestCase)
  private
    procedure RunCase(const AIndex: Integer);
  published
    procedure Case01_Handshake;
    procedure Case02_ToolSetAndValidation;
    procedure Case03_LifecycleSafety;
    procedure Case04_ResourceSet;
    procedure Case06_SecurityAndAudit;
    procedure Case07_EndToEndHttp;
    procedure Case08_AIConnectionLifecycle;
    procedure Case09_OllamaProvider;
    procedure Case10_OpenAIProvider;
    procedure Case11_AcpProviderWithMcp;
    procedure Case12_CustomProviderLinkOcp;
    procedure Case13_TypesAndCollectionCoverage;
    procedure Case14_ProvisionAndCors;
    procedure Case15_RealHttpClientRoundTrip;
    procedure Case16_RealAcpStdioTransport;
    procedure Case17_GuardsAndGuardSet;
    procedure Case18_PermissionLevels;
    procedure Case20_ServerEngineToolResGuardHttpEdgeCases;
    procedure Case21_AIConnectionOllamaOpenAIEdgeCases;
    procedure Case22_AcpProviderEdgeCases;
    procedure Case23_DateTimeFirstClassMcp;
    procedure Case24_ToolContextTypedAccessors;
    procedure Case25_MCPFluentRegistration;
    procedure Case26_FluentJsonBuilder;
    procedure Case27_ConversationLayerAndAttachments;
    procedure Case28_OriginSessionPrincipal;
    procedure Case29_CallerScopeAndExposure;
    procedure Case30_StdioTransport;
    procedure Case31_ToolResults;
    procedure Case32_RichSchemas;
    procedure Case33_Prompts;
    procedure Case34_ResourceTemplatesAndFiles;
    procedure Case35_Protocol2026;
    procedure Case36_Scopes;
    procedure Case37_OAuth;
    procedure Case38_Https;
    procedure Case39_HttpDispatch;
    procedure Case40_ChunkedBodies;
    procedure Case41_McpApps;
    procedure Case42_McpClientHttp;
    procedure Case43_ToolResultCache;
    procedure Case44_UsageMetrics;
  end;

procedure TAefosComponentsTestCase.RunCase(const AIndex: Integer);
var
  LProc: TAefosTestProc;
  LMsg: string;
begin
  ResetTestCounters;
  LProc := TestCaseProc(AIndex);
  AssertTrue('Test procedure must be assigned', Assigned(LProc));
  LProc();
  if Assigned(GFailureLog) and (GFailureLog.Count > 0) then
    LMsg := GFailureLog.Text
  else
    LMsg := Format('Failed assertions: %d', [GFailedTests]);
  CheckEquals(0, GFailedTests, LMsg);
end;

procedure TAefosComponentsTestCase.Case01_Handshake;
begin
  RunCase(0);
end;

procedure TAefosComponentsTestCase.Case02_ToolSetAndValidation;
begin
  RunCase(1);
end;

procedure TAefosComponentsTestCase.Case03_LifecycleSafety;
begin
  RunCase(2);
end;

procedure TAefosComponentsTestCase.Case04_ResourceSet;
begin
  RunCase(3);
end;

procedure TAefosComponentsTestCase.Case06_SecurityAndAudit;
begin
  RunCase(4);
end;

procedure TAefosComponentsTestCase.Case07_EndToEndHttp;
begin
  RunCase(5);
end;

procedure TAefosComponentsTestCase.Case08_AIConnectionLifecycle;
begin
  RunCase(6);
end;

procedure TAefosComponentsTestCase.Case09_OllamaProvider;
begin
  RunCase(7);
end;

procedure TAefosComponentsTestCase.Case10_OpenAIProvider;
begin
  RunCase(8);
end;

procedure TAefosComponentsTestCase.Case11_AcpProviderWithMcp;
begin
  RunCase(9);
end;

procedure TAefosComponentsTestCase.Case12_CustomProviderLinkOcp;
begin
  RunCase(10);
end;

procedure TAefosComponentsTestCase.Case13_TypesAndCollectionCoverage;
begin
  RunCase(11);
end;

procedure TAefosComponentsTestCase.Case14_ProvisionAndCors;
begin
  RunCase(12);
end;

procedure TAefosComponentsTestCase.Case15_RealHttpClientRoundTrip;
begin
  RunCase(13);
end;

procedure TAefosComponentsTestCase.Case16_RealAcpStdioTransport;
begin
  RunCase(14);
end;

procedure TAefosComponentsTestCase.Case17_GuardsAndGuardSet;
begin
  RunCase(15);
end;

procedure TAefosComponentsTestCase.Case18_PermissionLevels;
begin
  RunCase(16);
end;

procedure TAefosComponentsTestCase.Case20_ServerEngineToolResGuardHttpEdgeCases;
begin
  RunCase(17);
end;

procedure TAefosComponentsTestCase.Case21_AIConnectionOllamaOpenAIEdgeCases;
begin
  RunCase(18);
end;

procedure TAefosComponentsTestCase.Case22_AcpProviderEdgeCases;
begin
  RunCase(19);
end;

procedure TAefosComponentsTestCase.Case23_DateTimeFirstClassMcp;
begin
  RunCase(20);
end;

procedure TAefosComponentsTestCase.Case24_ToolContextTypedAccessors;
begin
  RunCase(21);
end;

procedure TAefosComponentsTestCase.Case25_MCPFluentRegistration;
begin
  RunCase(22);
end;

procedure TAefosComponentsTestCase.Case26_FluentJsonBuilder;
begin
  RunCase(23);
end;

procedure TAefosComponentsTestCase.Case27_ConversationLayerAndAttachments;
begin
  RunCase(24);
end;

procedure TAefosComponentsTestCase.Case28_OriginSessionPrincipal;
begin
  RunCase(25);
end;

procedure TAefosComponentsTestCase.Case29_CallerScopeAndExposure;
begin
  RunCase(26);
end;

procedure TAefosComponentsTestCase.Case30_StdioTransport;
begin
  RunCase(27);
end;

procedure TAefosComponentsTestCase.Case31_ToolResults;
begin
  RunCase(28);
end;

procedure TAefosComponentsTestCase.Case32_RichSchemas;
begin
  RunCase(29);
end;

procedure TAefosComponentsTestCase.Case33_Prompts;
begin
  RunCase(30);
end;

procedure TAefosComponentsTestCase.Case34_ResourceTemplatesAndFiles;
begin
  RunCase(31);
end;

procedure TAefosComponentsTestCase.Case35_Protocol2026;
begin
  RunCase(32);
end;

procedure TAefosComponentsTestCase.Case36_Scopes;
begin
  RunCase(33);
end;

procedure TAefosComponentsTestCase.Case37_OAuth;
begin
  RunCase(34);
end;

procedure TAefosComponentsTestCase.Case38_Https;
begin
  RunCase(35);
end;

procedure TAefosComponentsTestCase.Case39_HttpDispatch;
begin
  RunCase(36);
end;

procedure TAefosComponentsTestCase.Case40_ChunkedBodies;
begin
  RunCase(37);
end;

procedure TAefosComponentsTestCase.Case41_McpApps;
begin
  RunCase(38);
end;

procedure TAefosComponentsTestCase.Case42_McpClientHttp;
begin
  RunCase(39);
end;

procedure TAefosComponentsTestCase.Case43_ToolResultCache;
begin
  RunCase(40);
end;

procedure TAefosComponentsTestCase.Case44_UsageMetrics;
begin
  RunCase(41);
end;

var
  LApp: TTestRunner;
begin
  if RunStdioChildIfRequested then
    Exit;
  RegisterTest(TAefosComponentsTestCase);
  LApp := TTestRunner.Create(nil);
  try
    LApp.Initialize;
    LApp.Title := 'Aefos Components FPCUnit Suite';
    LApp.Run;
  finally
    LApp.Free;
  end;
end.
