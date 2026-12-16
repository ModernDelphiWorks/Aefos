unit Aefos.Addons.Ledger;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

{
  Aefos Addons - the installed-addon ledger (~/.aefos\addons\installed.json).

  The record of what install laid down, so update/uninstall/list are exact.
  Serialisation is split from I/O: Serialize/Deserialize are pure (asserted by
  the suite); Load/Save add atomic UTF-8 (no BOM) disk I/O on top.
}

interface

uses
  Aefos.Addons.Types;

type
  { Static, sealed namespace for the installed-addon ledger. Never instantiated;
    the class IS the namespace, so the old 'Ledger' name suffix is gone. }
  TAddonLedger = class sealed
  public
    { Pure: ledger records <-> JSON text. }
    class function Serialize(const AItems: TArray<TInstalledAddon>): string; static;
    class function Deserialize(const AJson: string): TArray<TInstalledAddon>; static;

    { Reads installed.json; returns an empty array when the file is absent or
      unreadable (a missing ledger is "nothing installed", never an error). }
    class function Load: TArray<TInstalledAddon>; static;

    { Reads a ledger from an explicit path (testable without touching %USERPROFILE%). }
    class function LoadFrom(const APath: string): TArray<TInstalledAddon>; static;

    { Computes per-file SHA-256 (via TAefosSha256.HexDigestFile) and byte size
      for every existing file in AFiles. }
    class function ComputeFileDigests(
      const AFiles: TArray<string>): TArray<TInstalledFileDigest>; static;

    { Writes installed.json atomically (temp + rename), UTF-8 without BOM. }
    class procedure Save(const AItems: TArray<TInstalledAddon>); static;

    { Finds ASlug in AItems (case-insensitive); returns True + the record. }
    class function TryFind(const AItems: TArray<TInstalledAddon>;
      const ASlug: string; out AItem: TInstalledAddon): Boolean; static;

    { Returns AItems without any entry whose slug matches ASlug (case-insensitive). }
    class function Remove(const AItems: TArray<TInstalledAddon>;
      const ASlug: string): TArray<TInstalledAddon>; static;

    { Returns AItems with AItem added, replacing any existing same-slug entry. }
    class function Upsert(const AItems: TArray<TInstalledAddon>;
      const AItem: TInstalledAddon): TArray<TInstalledAddon>; static;
  end;

implementation

uses
  SysUtils,
  Classes,
  Aefos.Compat.IO,
  Aefos.Compat.Json,
  Aefos.Compat.Sha256,
  Generics.Collections,
  Aefos.Addons.Paths,
  Aefos.Compat.JsonFormat;

{ 10 Seattle's System.IOUtils.TFile has no GetSize - it arrived in a later RTL,
  and Aefos.Compat.IO only fills that gap for FPC (its Delphi branch aliases the
  RTL type, so the gap stays open on old Delphi). Opening read-only and asking
  the stream is the portable route to the same number. fmShareDenyNone on
  purpose: the file may be written by someone else while we measure it, and a
  size reading is never worth failing a tool over. Same pattern already in
  Aefos.MCP.InspectorBridge and the terminal dock form. }
function _FileSizeOf(const APath: string): Int64;
var
  LStream: TFileStream;
begin
  LStream := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    Result := LStream.Size;
  finally
    LStream.Free;
  end;
end;

function _ArtifactsToJson(const A: TAddonArtifacts): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('command', TJSONBool.Create(A.HasCommand));
  Result.AddPair('skill', TJSONBool.Create(A.HasSkill));
  Result.AddPair('mcp', TJSONBool.Create(A.HasMcp));
  Result.AddPair('tools', TJSONBool.Create(A.HasTools));
  Result.AddPair('templates', TJSONBool.Create(A.HasTemplates));
end;

function _ItemToJson(const AItem: TInstalledAddon): TJSONObject;
var
  LFiles: TJSONArray;
  LDigests: TJSONArray;
  LDigestObj: TJSONObject;
  LIndex: Integer;
begin
  Result := TJSONObject.Create;
  Result.AddPair('slug', AItem.Slug);
  Result.AddPair('version', AItem.Version);
  Result.AddPair('trust', AItem.Trust.ToStr);
  Result.AddPair('sha256', AItem.Sha256);
  Result.AddPair('installedAt', AItem.InstalledAt);
  Result.AddPair('source', AItem.Source);
  // Only written when the addon was linked, so a copied one's record keeps the
  // shape it has always had.
  if AItem.Origin <> '' then
    Result.AddPair('origin', AItem.Origin);
  Result.AddPair('artifacts', _ArtifactsToJson(AItem.Artifacts));
  LFiles := TJSONArray.Create;
  for LIndex := 0 to High(AItem.Files) do
    LFiles.Add(AItem.Files[LIndex]);
  Result.AddPair('files', LFiles);
  if Length(AItem.FileDigests) > 0 then
  begin
    LDigests := TJSONArray.Create;
    for LIndex := 0 to High(AItem.FileDigests) do
    begin
      LDigestObj := TJSONObject.Create;
      LDigestObj.AddPair('path', AItem.FileDigests[LIndex].Path);
      LDigestObj.AddPair('sha256', LowerCase(AItem.FileDigests[LIndex].Sha256));
      LDigestObj.AddPair('size', TJSONNumber.Create(AItem.FileDigests[LIndex].Size));
      LDigests.AddElement(LDigestObj);
    end;
    Result.AddPair('fileDigests', LDigests);
  end;
  LFiles := TJSONArray.Create;
  for LIndex := 0 to High(AItem.Roots) do
    LFiles.Add(AItem.Roots[LIndex]);
  Result.AddPair('roots', LFiles);
end;

class function TAddonLedger.Serialize(
  const AItems: TArray<TInstalledAddon>): string;
var
  LRoot: TJSONObject;
  LArr: TJSONArray;
  LIndex: Integer;
begin
  LRoot := TJSONObject.Create;
  try
    LRoot.AddPair('schema', TJSONNumber.Create(1));
    LArr := TJSONArray.Create;
    for LIndex := 0 to High(AItems) do
      LArr.AddElement(_ItemToJson(AItems[LIndex]));
    LRoot.AddPair('installed', LArr);
    Result := LRoot.Format(2);
  finally
    LRoot.Free;
  end;
end;

function _Str(const AObj: TJSONObject; const AKey: string): string;
var
  LVal: TJSONValue;
begin
  Result := '';
  if AObj = nil then
    Exit;
  LVal := AObj.Values[AKey];
  if LVal is TJSONString then
    Result := TJSONString(LVal).Value;
end;

function _Bool(const AObj: TJSONObject; const AKey: string): Boolean;
begin
  Result := (AObj <> nil) and (AObj.Values[AKey] is TJSONBool) and
    TJSONBool(AObj.Values[AKey]).AsBoolean;
end;

function _Int64(const AObj: TJSONObject; const AKey: string): Int64;
var
  LVal: TJSONValue;
begin
  Result := 0;
  if AObj = nil then
    Exit;
  LVal := AObj.Values[AKey];
  if LVal is TJSONNumber then
    Result := StrToInt64Def(TJSONNumber(LVal).ToString, 0);
end;

function _ItemFromJson(const AObj: TJSONObject): TInstalledAddon;
var
  LArt, LFiles, LDigestsVal: TJSONValue;
  LArtObj, LDigestObj: TJSONObject;
  LArr: TJSONArray;
  LIndex: Integer;
  LList: TList<string>;
  LDigestList: TList<TInstalledFileDigest>;
  LDigestRec: TInstalledFileDigest;
begin
  Result := Default(TInstalledAddon);
  Result.Slug := _Str(AObj, 'slug');
  Result.Version := _Str(AObj, 'version');
  Result.Trust := TAddonTrust.Parse(_Str(AObj, 'trust'));
  Result.Sha256 := _Str(AObj, 'sha256');
  Result.InstalledAt := _Str(AObj, 'installedAt');
  // Absent in a ledger written before stores existed. Empty means "wherever it
  // can be found", which is what that older install actually meant.
  Result.Source := _Str(AObj, 'source');
  // Absent for a copied addon, which is every record written before linking
  // existed - so empty keeps meaning exactly what it meant: this one was copied.
  Result.Origin := _Str(AObj, 'origin');
  LArt := AObj.Values['artifacts'];
  if LArt is TJSONObject then
  begin
    LArtObj := TJSONObject(LArt);
    Result.Artifacts.HasCommand := _Bool(LArtObj, 'command');
    Result.Artifacts.HasSkill := _Bool(LArtObj, 'skill');
    Result.Artifacts.HasMcp := _Bool(LArtObj, 'mcp');
    Result.Artifacts.HasTools := _Bool(LArtObj, 'tools');
    Result.Artifacts.HasTemplates := _Bool(LArtObj, 'templates');
  end;
  LFiles := AObj.Values['files'];
  if LFiles is TJSONArray then
  begin
    LArr := TJSONArray(LFiles);
    LList := TList<string>.Create;
    try
      for LIndex := 0 to LArr.Count - 1 do
        if LArr.Items[LIndex] is TJSONString then
          LList.Add(TJSONString(LArr.Items[LIndex]).Value);
      Result.Files := LList.ToArray;
    finally
      LList.Free;
    end;
  end;
  LDigestsVal := AObj.Values['fileDigests'];
  if LDigestsVal is TJSONArray then
  begin
    LArr := TJSONArray(LDigestsVal);
    LDigestList := TList<TInstalledFileDigest>.Create;
    try
      for LIndex := 0 to LArr.Count - 1 do
        if LArr.Items[LIndex] is TJSONObject then
        begin
          LDigestObj := TJSONObject(LArr.Items[LIndex]);
          LDigestRec := Default(TInstalledFileDigest);
          LDigestRec.Path := _Str(LDigestObj, 'path');
          LDigestRec.Sha256 := LowerCase(_Str(LDigestObj, 'sha256'));
          LDigestRec.Size := _Int64(LDigestObj, 'size');
          if LDigestRec.Path <> '' then
            LDigestList.Add(LDigestRec);
        end;
      Result.FileDigests := LDigestList.ToArray;
    finally
      LDigestList.Free;
    end;
  end;
  LFiles := AObj.Values['roots'];
  if LFiles is TJSONArray then
  begin
    LArr := TJSONArray(LFiles);
    LList := TList<string>.Create;
    try
      for LIndex := 0 to LArr.Count - 1 do
        if LArr.Items[LIndex] is TJSONString then
          LList.Add(TJSONString(LArr.Items[LIndex]).Value);
      Result.Roots := LList.ToArray;
    finally
      LList.Free;
    end;
  end;
end;

class function TAddonLedger.Deserialize(
  const AJson: string): TArray<TInstalledAddon>;
var
  LRoot: TJSONValue;
  LObj: TJSONObject;
  LArr: TJSONArray;
  LIndex: Integer;
  LList: TList<TInstalledAddon>;
begin
  if Trim(AJson) = '' then
    Exit(nil);
  LRoot := TJSONObject.ParseJSONValue(AJson);
  if not (LRoot is TJSONObject) then
  begin
    LRoot.Free;
    Exit(nil);
  end;
  try
    LObj := TJSONObject(LRoot);
    if not (LObj.Values['installed'] is TJSONArray) then
      Exit(nil);
    LArr := TJSONArray(LObj.Values['installed']);
    LList := TList<TInstalledAddon>.Create;
    try
      for LIndex := 0 to LArr.Count - 1 do
        if LArr.Items[LIndex] is TJSONObject then
          LList.Add(_ItemFromJson(TJSONObject(LArr.Items[LIndex])));
      Result := LList.ToArray;
    finally
      LList.Free;
    end;
  finally
    LRoot.Free;
  end;
end;

class function TAddonLedger.LoadFrom(const APath: string): TArray<TInstalledAddon>;
begin
  if (APath = '') or (not TFile.Exists(APath)) then
    Exit(nil);
  try
    Result := TAddonLedger.Deserialize(TAefosText.ReadAllUtf8(APath));
  except
    on E: Exception do
      Result := nil; // an unreadable ledger reads as "nothing installed"
  end;
end;

class function TAddonLedger.ComputeFileDigests(
  const AFiles: TArray<string>): TArray<TInstalledFileDigest>;
var
  LIndex: Integer;
  LList: TList<TInstalledFileDigest>;
  LRec: TInstalledFileDigest;
  LPath: string;
begin
  LList := TList<TInstalledFileDigest>.Create;
  try
    for LIndex := 0 to High(AFiles) do
    begin
      LPath := AFiles[LIndex];
      if (LPath = '') or (not TFile.Exists(LPath)) then
        Continue;
      LRec := Default(TInstalledFileDigest);
      LRec.Path := LPath;
      LRec.Sha256 := TAefosSha256.HexDigestFile(LPath);
      LRec.Size := _FileSizeOf(LPath);
      LList.Add(LRec);
    end;
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

class function TAddonLedger.Load: TArray<TInstalledAddon>;
begin
  Result := TAddonLedger.LoadFrom(TAddonPaths.LedgerPath);
end;

class procedure TAddonLedger.Save(const AItems: TArray<TInstalledAddon>);
var
  LPath, LTemp, LDir: string;
  LBytes: TBytes;
  LStream: TFileStream;
begin
  LPath := TAddonPaths.LedgerPath;
  LDir := ExtractFileDir(LPath);
  if not ForceDirectories(LDir) then
    raise EAddonError.CreateFmt('cannot create "%s".', [LDir]);
  LTemp := LPath + '.tmp';
  LBytes := TEncoding.UTF8.GetBytes(TAddonLedger.Serialize(AItems));
  LStream := TFileStream.Create(LTemp, fmCreate);
  try
    if Length(LBytes) > 0 then
      LStream.WriteBuffer(LBytes[0], Length(LBytes));
  finally
    LStream.Free;
  end;
  if TFile.Exists(LPath) then
    TFile.Delete(LPath);
  TFile.Move(LTemp, LPath);
end;

class function TAddonLedger.TryFind(const AItems: TArray<TInstalledAddon>;
  const ASlug: string; out AItem: TInstalledAddon): Boolean;
var
  LIndex: Integer;
begin
  for LIndex := 0 to High(AItems) do
    if SameText(AItems[LIndex].Slug, ASlug) then
    begin
      AItem := AItems[LIndex];
      Exit(True);
    end;
  AItem := Default(TInstalledAddon);
  Result := False;
end;

class function TAddonLedger.Remove(const AItems: TArray<TInstalledAddon>;
  const ASlug: string): TArray<TInstalledAddon>;
var
  LIndex: Integer;
  LList: TList<TInstalledAddon>;
begin
  LList := TList<TInstalledAddon>.Create;
  try
    for LIndex := 0 to High(AItems) do
      if not SameText(AItems[LIndex].Slug, ASlug) then
        LList.Add(AItems[LIndex]);
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

class function TAddonLedger.Upsert(const AItems: TArray<TInstalledAddon>;
  const AItem: TInstalledAddon): TArray<TInstalledAddon>;
begin
  Result := TAddonLedger.Remove(AItems, AItem.Slug) + [AItem];
end;

end.
