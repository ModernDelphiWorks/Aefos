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
function LanguageOfProject(const APersonality, AProjectFile: string): TSourceLanguage;
function TryParseLanguageName(const AValue: string;
  out ALang: TSourceLanguage): Boolean;
function SourceLanguageToken(const ALang: TSourceLanguage): string;
function NormalizeProjectFramework(const AFrameworkType: string): string;
function ComposeProjectType(const AApplicationType, AFrameworkType,
  APersonality: string): string;
function IsExplicitSourceFile(const APath: string): Boolean;
function SelectSourceEditorIndex(const ARequestedName: string;
  const AEditorFiles: TArray<string>): Integer;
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

function LanguageOfProject(const APersonality, AProjectFile: string): TSourceLanguage;
var
  LPers, LExt: string;
begin
  LPers := LowerCase(Trim(APersonality));
  if LPers <> '' then
  begin
    if (Pos('cplusplusbuilder', LPers) > 0) or (Pos('cbuilder', LPers) > 0) then
      Exit(slCpp);
    if Pos('delphi', LPers) > 0 then
      Exit(slPascal);
  end;
  LExt := LowerCase(ExtractFileExt(Trim(AProjectFile)));
  if LExt = '.cbproj' then
    Result := slCpp
  else if (LExt = '.dproj') or (LExt = '.dpr') or (LExt = '.dpk') then
    Result := slPascal
  else
    Result := slUnknown;
end;

function TryParseLanguageName(const AValue: string;
  out ALang: TSourceLanguage): Boolean;
var
  LToken: string;
begin
  LToken := LowerCase(Trim(AValue));
  if (LToken = '') or (LToken = 'delphi') then
  begin
    ALang := slPascal;
    Result := True;
  end
  else if (LToken = 'cpp') or (LToken = 'c++') or (LToken = 'cppbuilder') then
  begin
    ALang := slCpp;
    Result := True;
  end
  else
  begin
    ALang := slUnknown;
    Result := False;
  end;
end;

function SourceLanguageToken(const ALang: TSourceLanguage): string;
begin
  case ALang of
    slCpp: Result := 'cpp';
    slPascal: Result := 'delphi';
  else
    Result := 'delphi';
  end;
end;

function NormalizeProjectFramework(const AFrameworkType: string): string;
var
  LFw: string;
begin
  LFw := LowerCase(Trim(AFrameworkType));
  if LFw = 'vcl' then
    Result := 'vcl'
  else if LFw = 'fmx' then
    Result := 'fmx'
  else
    Result := 'none';
end;

function ComposeProjectType(const AApplicationType, AFrameworkType,
  APersonality: string): string;
var
  LApp, LFw: string;
begin
  LApp := Trim(AApplicationType);
  LFw := NormalizeProjectFramework(AFrameworkType);
  if SameText(LApp, 'Application') then
  begin
    if LFw = 'vcl' then
      Result := 'VCL Application'
    else if LFw = 'fmx' then
      Result := 'FMX Application'
    else
      Result := 'Application';
  end
  else if LApp <> '' then
    Result := LApp
  else
    Result := Trim(APersonality);
end;

function IsExplicitSourceFile(const APath: string): Boolean;
var
  LExt: string;
begin
  LExt := LowerCase(ExtractFileExt(Trim(APath)));
  Result := (LanguageOfFile(APath) <> slUnknown) or (LExt = '.inc');
end;

function SelectSourceEditorIndex(const ARequestedName: string;
  const AEditorFiles: TArray<string>): Integer;
var
  LReq, LReqFile, LPas, LCpp, LEdFile: string;
  LI: Integer;
begin
  Result := -1;
  if Length(AEditorFiles) = 0 then
    Exit;
  LReq := Trim(ARequestedName);
  if LReq = '' then
    Exit(0);

  if IsExplicitSourceFile(LReq) then
  begin
    for LI := 0 to High(AEditorFiles) do
      if SameText(Trim(AEditorFiles[LI]), LReq) then
        Exit(LI);
    // A full path names one file: a same-named file elsewhere is not it.
    if (Pos(':', LReq) > 0) or (Copy(LReq, 1, 2) = '\\') then
      Exit(-1);
    LReqFile := ExtractFileName(LReq);
    for LI := 0 to High(AEditorFiles) do
      if SameText(ExtractFileName(Trim(AEditorFiles[LI])), LReqFile) then
        Exit(LI);
    Exit(-1);
  end;

  // Bare unit name: keep .pas then .cpp preference, else first editor.
  LPas := LReq + '.pas';
  LCpp := LReq + '.cpp';
  for LI := 0 to High(AEditorFiles) do
  begin
    LEdFile := ExtractFileName(Trim(AEditorFiles[LI]));
    if SameText(LEdFile, LPas) then
      Exit(LI);
  end;
  for LI := 0 to High(AEditorFiles) do
  begin
    LEdFile := ExtractFileName(Trim(AEditorFiles[LI]));
    if SameText(LEdFile, LCpp) then
      Exit(LI);
  end;
  Result := 0;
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
