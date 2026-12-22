unit Tests.Cpp.ProjectUnits;

{ Units of a C++Builder project: language of the project, generators, create,
  rename, move and delete plans. Headless, run by Aefos.PureLogic.Tests. }

interface

type
  TCheckProc = procedure(const AName: string; const AOk: Boolean);

procedure RunCppProjectUnitsTests(const ACheck: TCheckProc);

implementation

uses
  System.SysUtils,
  Aefos.MCP.SourceLanguage,
  Aefos.MCP.UnitGenerators,
  Aefos.MCP.Cpp.Methods,
  Aefos.MCP.Cpp.Includes,
  Aefos.MCP.OTA.CppRenamePolicy,
  Aefos.MCP.OTA.UnitCreatePolicy,
  Aefos.MCP.OTA.StructuralWritePolicy;

var
  GCheck: TCheckProc;

procedure AssertTrue(const ACond: Boolean; const AMsg: string);
begin
  GCheck('cpp project: ' + AMsg, ACond);
end;

procedure AssertEq(const AExpected, AActual, AMsg: string);
begin
  GCheck('cpp project: ' + AMsg + ' [' + AActual + ']', AExpected = AActual);
end;

procedure AssertIntEq(const AExpected, AActual: Integer; const AMsg: string);
begin
  GCheck('cpp project: ' + AMsg, AExpected = AActual);
end;

procedure TestLanguageOfProjectAndType;
begin
  AssertTrue(LanguageOfProject('CPlusPlusBuilder.Personality', 'App.cbproj') = slCpp,
    'Personality CPlusPlusBuilder -> slCpp');
  AssertTrue(LanguageOfProject('Delphi.Personality', 'App.dproj') = slPascal,
    'Personality Delphi -> slPascal');
  AssertTrue(LanguageOfProject('', 'Project7.cbproj') = slCpp,
    'Fallback .cbproj -> slCpp');
  AssertTrue(LanguageOfProject('', 'Project1.dproj') = slPascal,
    'Fallback .dproj -> slPascal');
  AssertTrue(LanguageOfProject('', 'Project1.dpr') = slPascal,
    'Fallback .dpr -> slPascal');
  AssertTrue(LanguageOfProject('', 'Pkg1.dpk') = slPascal,
    'Fallback .dpk -> slPascal');
  AssertTrue(LanguageOfProject('', 'Unknown.txt') = slUnknown,
    'Fallback .txt -> slUnknown');

  AssertEq('VCL Application', ComposeProjectType('Application', 'VCL', ''),
    'Compose VCL Application');
  AssertEq('FMX Application', ComposeProjectType('Application', 'FMX', ''),
    'Compose FMX Application');
  AssertEq('Application', ComposeProjectType('Application', '', ''),
    'Compose plain Application');
  AssertEq('Console', ComposeProjectType('Console', 'None', ''),
    'Compose Console');
  AssertEq('Library', ComposeProjectType('Library', '', ''),
    'Compose Library');
  AssertEq('Package', ComposeProjectType('Package', '', ''),
    'Compose Package');
end;

procedure TestUnitGenerators;
var
  LUnitIdent, LFormBase, LFormClass, LInstance: string;
  LHdr, LCpp: string;
begin
  DeriveFormIdentifiers('Unit2', LUnitIdent, LFormBase, LFormClass, LInstance);
  AssertEq('TUnit2Form', LFormClass, 'Unit2 form class');
  AssertEq('Unit2Form', LInstance, 'Unit2 instance');

  DeriveFormIdentifiers('MainForm', LUnitIdent, LFormBase, LFormClass, LInstance);
  AssertEq('TfrmMain', LFormClass, 'MainForm class is T + instance');
  AssertEq('frmMain', LInstance, 'MainForm instance avoids MainForm collision');
  AssertTrue((Pos('object frmMain: TfrmMain', GeneratePascalVclFormDfm(LFormBase, LInstance)) = 1) and
    (Pos('frmMain: TfrmMain;', GeneratePascalVclFormUnit('MainForm', LFormBase, LInstance)) > 0) and
    (Pos('object frmMain: TfrmMain', GeneratePascalFmxFormFmx(LFormBase, LInstance)) = 1) and
    (Pos('frmMain: TfrmMain;', GeneratePascalFmxFormUnit('MainForm', LFormBase, LInstance)) > 0),
    'form file and unit agree on class and name (VCL and FMX)');

  DeriveCppFormIdentifiers('MainForm', LUnitIdent, LFormBase, LFormClass, LInstance);
  AssertTrue((LFormClass = 'TMainForm') and (LInstance = 'MainForm'),
    'C++ form: class is T + instance (USEFORM)');

  DeriveFormIdentifiers('My.Sub.Unit', LUnitIdent, LFormBase, LFormClass, LInstance);
  AssertEq('TMy_Sub_UnitForm', LFormClass, 'Dotted unit form class');
  AssertEq('My_Sub_UnitForm', LInstance, 'Dotted unit instance');
  AssertEq('My_Sub_UnitH', CppIncludeGuardName('My.Sub.Unit'), 'Dotted guard');

  LHdr := GenerateCppPlainHeader('Unit2');
  AssertTrue(Pos('#ifndef Unit2H', LHdr) > 0, 'C++ plain header #ifndef');
  AssertTrue(Pos('#define Unit2H', LHdr) > 0, 'C++ plain header #define');

  LCpp := GenerateCppPlainSource('Unit2.h');
  AssertTrue(Pos('#pragma hdrstop', LCpp) > 0, 'C++ plain source hdrstop');
  AssertTrue(Pos('#include "Unit2.h"', LCpp) > 0, 'C++ plain source include');
  AssertTrue(Pos('#pragma package(smart_init)', LCpp) > 0, 'C++ plain source smart_init');

  LHdr := GenerateCppVclFormHeader('Unit2', 'Unit2', 'Unit2Form');
  AssertTrue(Pos('class TUnit2Form : public TForm', LHdr) > 0, 'C++ VCL form class');
  AssertTrue(Pos('extern PACKAGE TUnit2Form *Unit2Form;', LHdr) > 0, 'C++ VCL extern PACKAGE');

  LCpp := GenerateCppVclFormSource('Unit2.h', 'Unit2', 'Unit2Form');
  AssertTrue(Pos('#include <vcl.h>', LCpp) > 0, 'C++ VCL #include <vcl.h>');
  AssertTrue(Pos('#pragma resource "*.dfm"', LCpp) > 0, 'C++ VCL #pragma resource');

  LHdr := GenerateCppFmxFormHeader('Unit2', 'Unit2', 'Unit2Form');
  AssertTrue(Pos('#include <FMX.Forms.hpp>', LHdr) > 0, 'C++ FMX header include');

  LCpp := GenerateCppFmxFormSource('Unit2.h', 'Unit2', 'Unit2Form');
  AssertTrue(Pos('#include <fmx.h>', LCpp) > 0, 'C++ FMX #include <fmx.h>');
  AssertTrue(Pos('#pragma resource "*.fmx"', LCpp) > 0, 'C++ FMX #pragma resource');
end;

function _NoFiles(const APath: string): Boolean;
begin
  Result := False;
end;

procedure TestResolveUnitCreate;
const
  CRoot = 'C:\Proj';
var
  LPlan: TUnitCreatePlan;
begin
  LPlan := TUnitCreatePolicy.ResolveUnitCreate('Unit1.pas', CRoot, False, _NoFiles, slPascal);
  AssertTrue(LPlan.Accepted, '.pas in .dproj accepted');

  LPlan := TUnitCreatePolicy.ResolveUnitCreate('Unit1.pas', CRoot, False, _NoFiles, slCpp);
  AssertTrue(LPlan.Accepted, '.pas in .cbproj accepted');

  LPlan := TUnitCreatePolicy.ResolveUnitCreate('Unit2.cpp', CRoot, False, _NoFiles, slCpp);
  AssertTrue(LPlan.Accepted, '.cpp in .cbproj accepted');

  LPlan := TUnitCreatePolicy.ResolveUnitCreate('Unit2.h', CRoot, False, _NoFiles, slCpp);
  AssertTrue(LPlan.Accepted, '.h in .cbproj accepted');

  LPlan := TUnitCreatePolicy.ResolveUnitCreate('Unit2.cpp', CRoot, False, _NoFiles, slPascal);
  AssertTrue(not LPlan.Accepted, '.cpp in .dproj rejected');
  AssertEq('cpp-needs-cbproj', LPlan.Reason, '.cpp in .dproj reason');

  LPlan := TUnitCreatePolicy.ResolveUnitCreate('Unit2.h', CRoot, False, _NoFiles, slPascal);
  AssertTrue(not LPlan.Accepted, '.h in .dproj rejected');
  AssertEq('cpp-needs-cbproj', LPlan.Reason, '.h in .dproj reason');

  LPlan := TUnitCreatePolicy.ResolveUnitCreate('Notes.txt', CRoot, False, _NoFiles, slCpp);
  AssertTrue(not LPlan.Accepted, '.txt rejected');
  AssertEq('unsupported-extension', LPlan.Reason, '.txt reason');

  LPlan := TUnitCreatePolicy.ResolveUnitCreate('123Bad.cpp', CRoot, False, _NoFiles, slCpp);
  AssertTrue(not LPlan.Accepted, '123Bad.cpp rejected');
  AssertEq('invalid-unit-name', LPlan.Reason, '123Bad.cpp reason');
end;

procedure TestStructuralPlans;
const
  CRoot = 'C:\Proj';
var
  LPlan: TStructuralPlan;
  LExistsCppFull, LExistsCppHppFmx, LExistsCppBare, LExistsCollision,
  LExistsDelphi: TPathExistsFunc;
begin
  LExistsCppFull := function(const APath: string): Boolean
    begin
      Result := SameText(APath, 'C:\Proj\Unit5.cpp') or
                SameText(APath, 'C:\Proj\Unit5.h') or
                SameText(APath, 'C:\Proj\Unit5.dfm');
    end;

  LPlan := TStructuralWritePolicy.PlanUnitRename('C:\Proj\Unit5.cpp', 'Unit6', CRoot, LExistsCppFull);
  AssertTrue(LPlan.Accepted, 'C++ rename (.cpp+.h+.dfm) accepted');
  AssertIntEq(3, LPlan.MoveCount, 'C++ rename move count');
  AssertEq('C:\Proj\Unit6.cpp', LPlan.Moves[0].Dst, 'C++ rename dst 0');
  AssertEq('C:\Proj\Unit6.h', LPlan.Moves[1].Dst, 'C++ rename dst 1');
  AssertEq('C:\Proj\Unit6.dfm', LPlan.Moves[2].Dst, 'C++ rename dst 2');

  LExistsCppHppFmx := function(const APath: string): Boolean
    begin
      Result := SameText(APath, 'C:\Proj\Unit5.cpp') or
                SameText(APath, 'C:\Proj\Unit5.hpp') or
                SameText(APath, 'C:\Proj\Unit5.fmx');
    end;

  LPlan := TStructuralWritePolicy.PlanUnitMove('C:\Proj\Unit5.cpp', 'Sub', CRoot, LExistsCppHppFmx);
  AssertTrue(LPlan.Accepted, 'C++ move (.cpp+.hpp+.fmx) accepted');
  AssertIntEq(3, LPlan.MoveCount, 'C++ move count');
  AssertEq('C:\Proj\Sub\Unit5.cpp', LPlan.Moves[0].Dst, 'C++ move dst 0');
  AssertEq('C:\Proj\Sub\Unit5.hpp', LPlan.Moves[1].Dst, 'C++ move dst 1');
  AssertEq('C:\Proj\Sub\Unit5.fmx', LPlan.Moves[2].Dst, 'C++ move dst 2');

  LExistsCppBare := function(const APath: string): Boolean
    begin
      Result := SameText(APath, 'C:\Proj\Unit5.cpp');
    end;

  LPlan := TStructuralWritePolicy.PlanUnitDelete('C:\Proj\Unit5.cpp', CRoot, LExistsCppBare);
  AssertTrue(LPlan.Accepted, 'C++ bare delete accepted');
  AssertIntEq(1, Length(LPlan.TouchedFiles), 'C++ bare delete count');

  LExistsCollision := function(const APath: string): Boolean
    begin
      Result := LExistsCppFull(APath) or SameText(APath, 'C:\Proj\Unit6.h');
    end;

  LPlan := TStructuralWritePolicy.PlanUnitRename('C:\Proj\Unit5.cpp', 'Unit6', CRoot, LExistsCollision);
  AssertTrue(not LPlan.Accepted, 'C++ rename collision rejected');
  AssertEq('already-exists', LPlan.Reason, 'C++ rename collision reason');

  LExistsDelphi := function(const APath: string): Boolean
    begin
      Result := SameText(APath, 'C:\Proj\Unit1.pas') or
                SameText(APath, 'C:\Proj\Unit1.dfm');
    end;

  LPlan := TStructuralWritePolicy.PlanUnitRename('C:\Proj\Unit1.pas', 'Unit2', CRoot, LExistsDelphi);
  AssertTrue(LPlan.Accepted, 'Delphi rename accepted');
  AssertIntEq(2, LPlan.MoveCount, 'Delphi rename move count');
  AssertEq('C:\Proj\Unit2.pas', LPlan.Moves[0].Dst, 'Delphi rename dst 0');
  AssertEq('C:\Proj\Unit2.dfm', LPlan.Moves[1].Dst, 'Delphi rename dst 1');
end;

procedure TestRenameAndRoundTrip;
var
  LH, LC, LNewH, LNewC, LMethod, LReason: string;
begin
  LH := GenerateCppVclFormHeader('Unit5', 'Unit5', 'Unit5Form');
  LC := GenerateCppVclFormSource('Unit5.h', 'Unit5', 'Unit5Form');
  AssertTrue(PlanCppMethodInsertion(LH, LC, 'TUnit5Form', 'void __fastcall Go()', 'Close();',
    LNewH, LNewC, LMethod, LReason), 'our own form accepts InsertMethod');
  LC := LC + '#include "Unit50.h"'#13#10'#include "MyUnit5.h"'#13#10'// #include "Unit5.h"'#13#10 +
    'void F() { ShowMessage("Unit5.h"); }'#13#10'#pragma resource "Unit5.dfm"'#13#10;
  LNewH := RenameCppUnitText(LH, 'Unit5', 'Customer.Data');
  LNewC := RenameCppUnitText(LC, 'Unit5', 'Customer.Data');
  AssertTrue((Pos('#ifndef Customer_DataH'#13#10'#define Customer_DataH'#13#10, LNewH) > 0) and
    (Pos('Unit5H', LNewH) = 0), 'rename: include guard');
  AssertTrue((Pos('#include "Customer.Data.h"', LNewC) > 0) and
    (Pos('#pragma resource "Customer.Data.dfm"', LNewC) > 0), 'rename: own include and resource');
  AssertTrue((Pos('"Unit50.h"', LNewC) > 0) and (Pos('"MyUnit5.h"', LNewC) > 0) and
    (Pos('// #include "Unit5.h"', LNewC) > 0) and (Pos('ShowMessage("Unit5.h")', LNewC) > 0) and
    (Pos('TUnit5Form *Unit5Form;', LNewC) > 0) and (Pos('#pragma resource "*.dfm"', LNewC) > 0),
    'rename: nothing else changes');
  AssertTrue(IncludesCppUnit('#include "sub/Unit5.h"', 'Unit5') and
    IncludesCppUnit('  #include <Unit5.hpp>', 'Unit5') and
    (not IncludesCppUnit('#include "Unit50.h"', 'Unit5')) and
    (not IncludesCppUnit('#include "MyUnit5.h"', 'Unit5')) and
    (not IncludesCppUnit('// #include "Unit5.h"', 'Unit5')), 'rename: who includes the unit');
end;

procedure RunCppProjectUnitsTests(const ACheck: TCheckProc);
begin
  GCheck := ACheck;
  Writeln('-- Units of a C++Builder project --');
  TestLanguageOfProjectAndType;
  TestUnitGenerators;
  TestResolveUnitCreate;
  TestStructuralPlans;
  TestRenameAndRoundTrip;
end;

end.
