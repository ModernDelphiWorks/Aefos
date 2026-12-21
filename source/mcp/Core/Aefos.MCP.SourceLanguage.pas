unit Aefos.MCP.SourceLanguage;
{$IFDEF FPC}{$mode delphiunicode}{$H+}{$ENDIF}

{
  Pure source-language classification and companion-file resolution for
  Delphi (Pascal) and C++Builder (C/C++) modules.

  Compiles on both Delphi (12/13) and FPC. No ToolsAPI, no VCL/LCL.
  No inline variable declarations, no string helpers.
}

interface

uses
  {$IFDEF FPC}
  SysUtils;
  {$ELSE}
  System.SysUtils;
  {$ENDIF}

type
  TSourceLanguage = (slUnknown, slPascal, slCpp);

{$IFNDEF FPC}
  TFileExistsFn = reference to function(const APath: string): Boolean;
{$ELSE}
  TFileExistsFn = function(const APath: string): Boolean;
{$ENDIF}

function LanguageOfFile(const APath: string): TSourceLanguage;
function UnitSourceCandidates(const ABareName: string): TArray<string>;
function IsUnitSourceFile(const APath: string): Boolean;

function CompanionSourceFiles(const AModuleFile: string;
  const AExistsFn: TFileExistsFn): TArray<string>; overload;
function CompanionSourceFiles(const AModuleFile: string): TArray<string>; overload;

function DesignFileFor(const AModuleFile: string;
  const AExistsFn: TFileExistsFn): string; overload;
function DesignFileFor(const AModuleFile: string): string; overload;

function SourceForDesignFile(const ADesignPath: string;
  const AExistsFn: TFileExistsFn): string; overload;
function SourceForDesignFile(const ADesignPath: string): string; overload;

implementation

function _DiskFileExists(const APath: string): Boolean;
begin
  Result := FileExists(APath);
end;

function LanguageOfFile(const APath: string): TSourceLanguage;
var
  LExt: string;
begin
  LExt := LowerCase(ExtractFileExt(Trim(APath)));
  if (LExt = '.pas') or (LExt = '.dpr') or (LExt = '.dpk') then
    Result := slPascal
  else if (LExt = '.cpp') or (LExt = '.cc') or (LExt = '.cxx') or
          (LExt = '.c') or (LExt = '.h') or (LExt = '.hpp') then
    Result := slCpp
  else
    Result := slUnknown;
end;

function UnitSourceCandidates(const ABareName: string): TArray<string>;
var
  LName: string;
begin
  LName := Trim(ABareName);
  if LName = '' then
  begin
    SetLength(Result, 0);
    Exit;
  end;
  SetLength(Result, 2);
  Result[0] := LName + '.pas';
  Result[1] := LName + '.cpp';
end;

function IsUnitSourceFile(const APath: string): Boolean;
var
  LExt: string;
begin
  LExt := LowerCase(ExtractFileExt(Trim(APath)));
  Result := (LExt = '.pas') or (LExt = '.cpp');
end;

function CompanionSourceFiles(const AModuleFile: string;
  const AExistsFn: TFileExistsFn): TArray<string>;
var
  LLang: TSourceLanguage;
  LH, LHpp, LHeader: string;
begin
  if Trim(AModuleFile) = '' then
  begin
    SetLength(Result, 0);
    Exit;
  end;
  LLang := LanguageOfFile(AModuleFile);
  case LLang of
    slPascal:
      begin
        SetLength(Result, 1);
        Result[0] := AModuleFile;
      end;
    slCpp:
      begin
        LH := ChangeFileExt(AModuleFile, '.h');
        LHpp := ChangeFileExt(AModuleFile, '.hpp');
        if Assigned(AExistsFn) and AExistsFn(LH) then
          LHeader := LH
        else if Assigned(AExistsFn) and AExistsFn(LHpp) then
          LHeader := LHpp
        else
          LHeader := LH;
        SetLength(Result, 2);
        Result[0] := AModuleFile;
        Result[1] := LHeader;
      end;
  else
    SetLength(Result, 0);
  end;
end;

function CompanionSourceFiles(const AModuleFile: string): TArray<string>;
begin
  Result := CompanionSourceFiles(AModuleFile, _DiskFileExists);
end;

function DesignFileFor(const AModuleFile: string;
  const AExistsFn: TFileExistsFn): string;
var
  LDfm, LFmx: string;
begin
  if Trim(AModuleFile) = '' then
    Exit('');
  LDfm := ChangeFileExt(AModuleFile, '.dfm');
  LFmx := ChangeFileExt(AModuleFile, '.fmx');
  if Assigned(AExistsFn) and AExistsFn(LDfm) then
    Exit(LDfm);
  if Assigned(AExistsFn) and AExistsFn(LFmx) then
    Exit(LFmx);
  Result := LDfm;
end;

function DesignFileFor(const AModuleFile: string): string;
begin
  Result := DesignFileFor(AModuleFile, _DiskFileExists);
end;

function SourceForDesignFile(const ADesignPath: string;
  const AExistsFn: TFileExistsFn): string;
var
  LPas, LCpp: string;
begin
  if Trim(ADesignPath) = '' then
    Exit('');
  LPas := ChangeFileExt(ADesignPath, '.pas');
  LCpp := ChangeFileExt(ADesignPath, '.cpp');
  if Assigned(AExistsFn) and AExistsFn(LPas) then
    Exit(LPas);
  if Assigned(AExistsFn) and AExistsFn(LCpp) then
    Exit(LCpp);
  Result := LPas;
end;

function SourceForDesignFile(const ADesignPath: string): string;
begin
  Result := SourceForDesignFile(ADesignPath, _DiskFileExists);
end;

end.
