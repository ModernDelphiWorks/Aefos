unit Aefos.MCP.UnitGenerators;
{$IFDEF FPC}{$mode delphiunicode}{$H+}{$ENDIF}

{
  Pure unit and form source generators for Delphi (Pascal) and C++Builder
  (C++), shared by CreateNewUnit and AddUnit.

  Compiles on both Delphi (12/13) and FPC. No ToolsAPI, no VCL/FMX.
  Delphi VCL output is kept byte-for-byte identical to the original
  ProjectLifecycleService generators.
}

interface

uses
  {$IFDEF FPC}
  SysUtils;
  {$ELSE}
  System.SysUtils;
  {$ENDIF}

procedure DeriveFormIdentifiers(const AUnitName: string;
  out AUnitIdent, AFormBase, AFormClass, AInstance: string);

function CppIncludeGuardName(const AUnitName: string): string;

// Pascal generators
function GeneratePascalPlainUnit(const AUnitName: string): string;
function GeneratePascalVclFormUnit(const AUnitName, AFormBase, AInstance: string): string;
function GeneratePascalVclFormDfm(const AFormBase, AInstance: string): string;
function GeneratePascalFmxFormUnit(const AUnitName, AFormBase, AInstance: string): string;
function GeneratePascalFmxFormFmx(const AFormBase, AInstance: string): string;

// C++ generators
function GenerateCppPlainHeader(const AUnitName: string): string;
function GenerateCppPlainSource(const AHeaderFileName: string): string;
function GenerateCppVclFormHeader(const AUnitName, AFormBase, AInstance: string): string;
function GenerateCppVclFormSource(const AHeaderFileName, AFormBase, AInstance: string): string;
function GenerateCppFmxFormHeader(const AUnitName, AFormBase, AInstance: string): string;
function GenerateCppFmxFormSource(const AHeaderFileName, AFormBase, AInstance: string): string;

// C++ form names. USEFORM in the project source declares the class as
// 'T' + instance, so the instance must be the class name without the 'T'
// (a C++ unit name is not an identifier: it cannot collide as in Pascal).
procedure DeriveCppFormIdentifiers(const AUnitName: string;
  out AUnitIdent, AFormBase, AFormClass, AInstance: string);

implementation

function _EndsWithText(const AStr, ASuffix: string): Boolean;
var
  LLen, LSufLen: Integer;
begin
  LLen := Length(AStr);
  LSufLen := Length(ASuffix);
  if (LSufLen = 0) or (LLen < LSufLen) then
    Exit(False);
  Result := SameText(Copy(AStr, LLen - LSufLen + 1, LSufLen), ASuffix);
end;

procedure DeriveFormIdentifiers(const AUnitName: string;
  out AUnitIdent, AFormBase, AFormClass, AInstance: string);
begin
  AUnitIdent := StringReplace(AUnitName, '.', '_', [rfReplaceAll]);
  AFormBase := AUnitIdent;
  if _EndsWithText(AFormBase, 'Form') and (Length(AFormBase) > 4) then
    AFormBase := Copy(AFormBase, 1, Length(AFormBase) - 4);
  AInstance := AFormBase + 'Form';
  if SameText(AInstance, AUnitIdent) then
    AInstance := 'frm' + AFormBase;
  // The Form Designer renames a form whose class is not 'T' + its name, and
  // then the form no longer matches its variable.
  AFormClass := 'T' + AInstance;
end;

procedure DeriveCppFormIdentifiers(const AUnitName: string;
  out AUnitIdent, AFormBase, AFormClass, AInstance: string);
begin
  DeriveFormIdentifiers(AUnitName, AUnitIdent, AFormBase, AFormClass, AInstance);
  AInstance := AFormBase + 'Form';
  AFormClass := 'T' + AInstance;
end;

function CppIncludeGuardName(const AUnitName: string): string;
begin
  Result := StringReplace(Trim(AUnitName), '.', '_', [rfReplaceAll]) + 'H';
end;

function GeneratePascalPlainUnit(const AUnitName: string): string;
begin
  Result :=
    'unit ' + AUnitName + ';' + sLineBreak + sLineBreak +
    'interface' + sLineBreak + sLineBreak +
    'implementation' + sLineBreak + sLineBreak +
    'end.' + sLineBreak;
end;

function GeneratePascalVclFormUnit(const AUnitName, AFormBase, AInstance: string): string;
begin
  Result :=
    'unit ' + AUnitName + ';' + sLineBreak + sLineBreak +
    'interface' + sLineBreak + sLineBreak +
    'uses' + sLineBreak +
    '  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants,' + sLineBreak +
    '  System.Classes, Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs;' + sLineBreak + sLineBreak +
    'type' + sLineBreak +
    '  T' + AInstance + ' = class(TForm)' + sLineBreak +
    '  private' + sLineBreak +
    '    { Private declarations }' + sLineBreak +
    '  public' + sLineBreak +
    '    { Public declarations }' + sLineBreak +
    '  end;' + sLineBreak + sLineBreak +
    'var' + sLineBreak +
    '  ' + AInstance + ': T' + AInstance + ';' + sLineBreak + sLineBreak +
    'implementation' + sLineBreak + sLineBreak +
    '{$R *.dfm}' + sLineBreak + sLineBreak +
    'end.' + sLineBreak;
end;

function GeneratePascalVclFormDfm(const AFormBase, AInstance: string): string;
begin
  Result :=
    'object ' + AInstance + ': T' + AInstance + sLineBreak +
    '  Left = 0' + sLineBreak +
    '  Top = 0' + sLineBreak +
    '  Caption = ''' + AFormBase + '''' + sLineBreak +
    '  ClientHeight = 300' + sLineBreak +
    '  ClientWidth = 400' + sLineBreak +
    '  Font.Charset = DEFAULT_CHARSET' + sLineBreak +
    '  Font.Color = clWindowText' + sLineBreak +
    '  Font.Height = -12' + sLineBreak +
    '  Font.Name = ''Segoe UI''' + sLineBreak +
    '  Font.Style = []' + sLineBreak +
    '  PixelsPerInch = 96' + sLineBreak +
    '  TextHeight = 15' + sLineBreak +
    'end' + sLineBreak;
end;

function GeneratePascalFmxFormUnit(const AUnitName, AFormBase, AInstance: string): string;
begin
  Result :=
    'unit ' + AUnitName + ';' + sLineBreak + sLineBreak +
    'interface' + sLineBreak + sLineBreak +
    'uses' + sLineBreak +
    '  System.SysUtils, System.Types, System.UITypes, System.Classes,' + sLineBreak +
    '  System.Variants, FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics,' + sLineBreak +
    '  FMX.Dialogs, FMX.Controls.Presentation, FMX.StdCtrls;' + sLineBreak + sLineBreak +
    'type' + sLineBreak +
    '  T' + AInstance + ' = class(TForm)' + sLineBreak +
    '  private' + sLineBreak +
    '    { Private declarations }' + sLineBreak +
    '  public' + sLineBreak +
    '    { Public declarations }' + sLineBreak +
    '  end;' + sLineBreak + sLineBreak +
    'var' + sLineBreak +
    '  ' + AInstance + ': T' + AInstance + ';' + sLineBreak + sLineBreak +
    'implementation' + sLineBreak + sLineBreak +
    '{$R *.fmx}' + sLineBreak + sLineBreak +
    'end.' + sLineBreak;
end;

function GeneratePascalFmxFormFmx(const AFormBase, AInstance: string): string;
begin
  Result :=
    'object ' + AInstance + ': T' + AInstance + sLineBreak +
    '  Left = 0' + sLineBreak +
    '  Top = 0' + sLineBreak +
    '  Caption = ''' + AFormBase + '''' + sLineBreak +
    '  ClientHeight = 480' + sLineBreak +
    '  ClientWidth = 640' + sLineBreak +
    '  FormFactor.Width = 320' + sLineBreak +
    '  FormFactor.Height = 480' + sLineBreak +
    '  FormFactor.Devices = [Desktop]' + sLineBreak +
    '  DesignerMasterStyle = 0' + sLineBreak +
    'end' + sLineBreak;
end;

function GenerateCppPlainHeader(const AUnitName: string): string;
var
  LGuard: string;
begin
  LGuard := CppIncludeGuardName(AUnitName);
  Result :=
    '//---------------------------------------------------------------------------' + sLineBreak + sLineBreak +
    '#ifndef ' + LGuard + sLineBreak +
    '#define ' + LGuard + sLineBreak +
    '//---------------------------------------------------------------------------' + sLineBreak +
    '#endif' + sLineBreak;
end;

function GenerateCppPlainSource(const AHeaderFileName: string): string;
begin
  Result :=
    '//---------------------------------------------------------------------------' + sLineBreak + sLineBreak +
    '#pragma hdrstop' + sLineBreak + sLineBreak +
    '#include "' + AHeaderFileName + '"' + sLineBreak +
    '//---------------------------------------------------------------------------' + sLineBreak +
    '#pragma package(smart_init)' + sLineBreak;
end;

function _GenerateCppFormHeader(const AUnitName, AFormBase, AInstance: string;
  const AIncludeLines: string): string;
var
  LGuard, LFormClass: string;
begin
  LGuard := CppIncludeGuardName(AUnitName);
  LFormClass := 'T' + AFormBase + 'Form';
  Result :=
    '//---------------------------------------------------------------------------' + sLineBreak + sLineBreak +
    '#ifndef ' + LGuard + sLineBreak +
    '#define ' + LGuard + sLineBreak +
    '//---------------------------------------------------------------------------' + sLineBreak +
    AIncludeLines +
    '//---------------------------------------------------------------------------' + sLineBreak +
    'class ' + LFormClass + ' : public TForm' + sLineBreak +
    '{' + sLineBreak +
    '__published:'#9'// IDE-managed Components' + sLineBreak +
    'private:'#9'// User declarations' + sLineBreak +
    'public:'#9#9'// User declarations' + sLineBreak +
    #9'__fastcall ' + LFormClass + '(TComponent* Owner);' + sLineBreak +
    '};' + sLineBreak +
    '//---------------------------------------------------------------------------' + sLineBreak +
    'extern PACKAGE ' + LFormClass + ' *' + AInstance + ';' + sLineBreak +
    '//---------------------------------------------------------------------------' + sLineBreak +
    '#endif' + sLineBreak;
end;

function _GenerateCppFormSource(const AFrameworkInclude, AHeaderFileName,
  AResourceExt, AFormBase, AInstance: string): string;
var
  LFormClass: string;
begin
  LFormClass := 'T' + AFormBase + 'Form';
  Result :=
    '//---------------------------------------------------------------------------' + sLineBreak + sLineBreak +
    '#include <' + AFrameworkInclude + '>' + sLineBreak +
    '#pragma hdrstop' + sLineBreak + sLineBreak +
    '#include "' + AHeaderFileName + '"' + sLineBreak +
    '//---------------------------------------------------------------------------' + sLineBreak +
    '#pragma package(smart_init)' + sLineBreak +
    '#pragma resource "*.' + AResourceExt + '"' + sLineBreak +
    LFormClass + ' *' + AInstance + ';' + sLineBreak +
    '//---------------------------------------------------------------------------' + sLineBreak +
    '__fastcall ' + LFormClass + '::' + LFormClass + '(TComponent* Owner)' + sLineBreak +
    #9': TForm(Owner)' + sLineBreak +
    '{' + sLineBreak +
    '}' + sLineBreak +
    '//---------------------------------------------------------------------------' + sLineBreak;
end;

function GenerateCppVclFormHeader(const AUnitName, AFormBase, AInstance: string): string;
begin
  Result := _GenerateCppFormHeader(AUnitName, AFormBase, AInstance,
    '#include <System.Classes.hpp>' + sLineBreak +
    '#include <Vcl.Controls.hpp>' + sLineBreak +
    '#include <Vcl.StdCtrls.hpp>' + sLineBreak +
    '#include <Vcl.Forms.hpp>' + sLineBreak);
end;

function GenerateCppVclFormSource(const AHeaderFileName, AFormBase, AInstance: string): string;
begin
  Result := _GenerateCppFormSource('vcl.h', AHeaderFileName, 'dfm',
    AFormBase, AInstance);
end;

function GenerateCppFmxFormHeader(const AUnitName, AFormBase, AInstance: string): string;
begin
  Result := _GenerateCppFormHeader(AUnitName, AFormBase, AInstance,
    '#include <System.Classes.hpp>' + sLineBreak +
    '#include <FMX.Controls.hpp>' + sLineBreak +
    '#include <FMX.Forms.hpp>' + sLineBreak);
end;

function GenerateCppFmxFormSource(const AHeaderFileName, AFormBase, AInstance: string): string;
begin
  Result := _GenerateCppFormSource('fmx.h', AHeaderFileName, 'fmx',
    AFormBase, AInstance);
end;

end.
