unit Aefos.Comp.MCP.Provision;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  Aefos.Compat.Json,
  Aefos.Compat.JsonFormat;

type
  TAefosMCPClientTarget = (
    mctAntigravity,
    mctClaudeCode,
    mctCursor,
    mctCodex
  );

  TAefosMCPProvision = class sealed
  private
    class function NormalizeKeyName(const AKeyName: string): string; static;
    class function EscapeTomlString(const AValue: string): string; static;
    class function BuildServerEntryObject(ATarget: TAefosMCPClientTarget;
      const AEndpointUrl, AAuthToken: string): TJSONObject; static;
    class function BuildTomlSectionText(const AKeyName, AEndpointUrl,
      AAuthToken: string): string; static;
    class function ReadUtf8NoBom(const AFilePath: string): string; static;
    class procedure WriteUtf8NoBom(const AFilePath, AContent: string); static;
    class function MergeTomlConfig(const AExistingText, AKeyName,
      ASectionText: string): string; static;
  public
    class function BuildEndpointUrl(const AHost: string; APort: Word;
      const AEndpointPath: string): string; static;
    class function ResolveDefaultConfigPath(ATarget: TAefosMCPClientTarget): string; static;
    class function BuildClientConfigText(ATarget: TAefosMCPClientTarget;
      const AKeyName, AEndpointUrl, AAuthToken: string): string; static;
    class function InstallClientConfig(ATarget: TAefosMCPClientTarget;
      const AKeyName, AEndpointUrl, AAuthToken: string;
      const ACustomFilePath: string = ''): string; static;
  end;

implementation

{ TAefosMCPProvision }

class function TAefosMCPProvision.NormalizeKeyName(const AKeyName: string): string;
begin
  Result := Trim(AKeyName);
  if Result = '' then
    Result := 'aefos-erp';
end;

class function TAefosMCPProvision.EscapeTomlString(const AValue: string): string;
begin
  Result := StringReplace(AValue, '\', '\\', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '\"', [rfReplaceAll]);
end;

class function TAefosMCPProvision.BuildEndpointUrl(const AHost: string;
  APort: Word; const AEndpointPath: string): string;
var
  LHost: string;
  LPath: string;
begin
  LHost := Trim(AHost);
  if (LHost = '') or (LHost = '0.0.0.0') then
    LHost := '127.0.0.1';

  LPath := Trim(AEndpointPath);
  if LPath = '' then
    LPath := '/mcp'
  else if LPath[1] <> '/' then
    LPath := '/' + LPath;

  Result := Format('http://%s:%d%s', [LHost, APort, LPath]);
end;

class function TAefosMCPProvision.ResolveDefaultConfigPath(
  ATarget: TAefosMCPClientTarget): string;
var
  LHome: string;
begin
  LHome := Trim(SysUtils.GetEnvironmentVariable('USERPROFILE'));
  if LHome = '' then
    LHome := Trim(SysUtils.GetEnvironmentVariable('HOME'));
  LHome := ExcludeTrailingPathDelimiter(LHome);

  case ATarget of
    mctAntigravity:
      Result := IncludeTrailingPathDelimiter(LHome) + '.gemini' + PathDelim +
        'antigravity' + PathDelim + 'mcp_config.json';
    mctClaudeCode:
      Result := IncludeTrailingPathDelimiter(LHome) + '.claude.json';
    mctCursor:
      Result := IncludeTrailingPathDelimiter(LHome) + '.cursor' + PathDelim +
        'mcp.json';
    mctCodex:
      Result := IncludeTrailingPathDelimiter(LHome) + '.codex' + PathDelim +
        'config.toml';
  else
    Result := '';
  end;
end;

class function TAefosMCPProvision.BuildServerEntryObject(
  ATarget: TAefosMCPClientTarget; const AEndpointUrl,
  AAuthToken: string): TJSONObject;
var
  LHeaders: TJSONObject;
  LToken: string;
begin
  Result := TJSONObject.Create;
  if ATarget = mctAntigravity then
    Result.AddPair('serverUrl', AEndpointUrl)
  else
  begin
    Result.AddPair('type', 'http');
    Result.AddPair('url', AEndpointUrl);
  end;

  LToken := Trim(AAuthToken);
  if LToken <> '' then
  begin
    LHeaders := TJSONObject.Create;
    LHeaders.AddPair('Authorization', 'Bearer ' + LToken);
    Result.AddPair('headers', LHeaders);
  end;
end;

class function TAefosMCPProvision.BuildTomlSectionText(const AKeyName,
  AEndpointUrl, AAuthToken: string): string;
var
  LKey: string;
  LToken: string;
begin
  LKey := NormalizeKeyName(AKeyName);
  LToken := Trim(AAuthToken);
  Result := '[mcp_servers.' + LKey + ']' + sLineBreak +
    'url = "' + EscapeTomlString(AEndpointUrl) + '"' + sLineBreak;
  if LToken <> '' then
    Result := Result + 'http_headers = { Authorization = "Bearer ' +
      EscapeTomlString(LToken) + '" }' + sLineBreak;
end;

class function TAefosMCPProvision.BuildClientConfigText(
  ATarget: TAefosMCPClientTarget; const AKeyName, AEndpointUrl,
  AAuthToken: string): string;
var
  LKey: string;
  LRoot: TJSONObject;
  LServers: TJSONObject;
begin
  LKey := NormalizeKeyName(AKeyName);
  if ATarget = mctCodex then
  begin
    Result := BuildTomlSectionText(LKey, AEndpointUrl, AAuthToken);
    Exit;
  end;

  LRoot := TJSONObject.Create;
  try
    LServers := TJSONObject.Create;
    LServers.AddPair(LKey, BuildServerEntryObject(ATarget, AEndpointUrl, AAuthToken));
    LRoot.AddPair('mcpServers', LServers);
    Result := LRoot.Format(2) + sLineBreak;
  finally
    LRoot.Free;
  end;
end;

class function TAefosMCPProvision.ReadUtf8NoBom(const AFilePath: string): string;
var
  LStream: TFileStream;
  LBytes: TBytes;
  LOffset: Integer;
begin
  Result := '';
  if not FileExists(AFilePath) then
    Exit;
  LStream := TFileStream.Create(AFilePath, fmOpenRead or fmShareDenyNone);
  try
    if LStream.Size <= 0 then
      Exit;
    SetLength(LBytes, LStream.Size);
    LStream.ReadBuffer(LBytes[0], LStream.Size);
  finally
    LStream.Free;
  end;

  LOffset := 0;
  if (Length(LBytes) >= 3) and (LBytes[0] = $EF) and
     (LBytes[1] = $BB) and (LBytes[2] = $BF) then
    LOffset := 3;

  if Length(LBytes) > LOffset then
    Result := TEncoding.UTF8.GetString(LBytes, LOffset, Length(LBytes) - LOffset);
end;

class procedure TAefosMCPProvision.WriteUtf8NoBom(const AFilePath,
  AContent: string);
var
  LDir: string;
  LBytes: TBytes;
  LStream: TFileStream;
begin
  LDir := ExtractFileDir(AFilePath);
  if (LDir <> '') and (not DirectoryExists(LDir)) then
    ForceDirectories(LDir);

  LBytes := TEncoding.UTF8.GetBytes(AContent);
  LStream := TFileStream.Create(AFilePath, fmCreate);
  try
    if Length(LBytes) > 0 then
      LStream.WriteBuffer(LBytes[0], Length(LBytes));
  finally
    LStream.Free;
  end;
end;

class function TAefosMCPProvision.MergeTomlConfig(const AExistingText,
  AKeyName, ASectionText: string): string;
var
  LTargetHeader: string;
  LLines: TStringList;
  LOut: TStringList;
  LIdx: Integer;
  LTrimmed: string;
  LInTarget: Boolean;
  LReplaced: Boolean;
  LSecLines: TStringList;
  LJ: Integer;
begin
  LTargetHeader := '[mcp_servers.' + NormalizeKeyName(AKeyName) + ']';
  if Trim(AExistingText) = '' then
  begin
    Result := ASectionText;
    Exit;
  end;

  LLines := TStringList.Create;
  LOut := TStringList.Create;
  LSecLines := TStringList.Create;
  try
    LLines.Text := AExistingText;
    LSecLines.Text := ASectionText;
    LInTarget := False;
    LReplaced := False;

    for LIdx := 0 to LLines.Count - 1 do
    begin
      LTrimmed := Trim(LLines[LIdx]);
      if (Length(LTrimmed) >= 2) and (LTrimmed[1] = '[') then
      begin
        if LInTarget then
          LInTarget := False;
        if LTrimmed = LTargetHeader then
        begin
          LInTarget := True;
          if not LReplaced then
          begin
            for LJ := 0 to LSecLines.Count - 1 do
              LOut.Add(LSecLines[LJ]);
            LReplaced := True;
          end;
          Continue;
        end;
      end;

      if not LInTarget then
        LOut.Add(LLines[LIdx]);
    end;

    if not LReplaced then
    begin
      if (LOut.Count > 0) and (Trim(LOut[LOut.Count - 1]) <> '') then
        LOut.Add('');
      for LJ := 0 to LSecLines.Count - 1 do
        LOut.Add(LSecLines[LJ]);
    end;

    Result := LOut.Text;
  finally
    LSecLines.Free;
    LOut.Free;
    LLines.Free;
  end;
end;

class function TAefosMCPProvision.InstallClientConfig(
  ATarget: TAefosMCPClientTarget; const AKeyName, AEndpointUrl,
  AAuthToken: string; const ACustomFilePath: string): string;
var
  LPath: string;
  LKey: string;
  LExisting: string;
  LRootVal: TJSONValue;
  LRoot: TJSONObject;
  LServersVal: TJSONValue;
  LServers: TJSONObject;
  LOutText: string;
begin
  LKey := NormalizeKeyName(AKeyName);
  LPath := Trim(ACustomFilePath);
  if LPath = '' then
    LPath := ResolveDefaultConfigPath(ATarget);

  LExisting := ReadUtf8NoBom(LPath);

  if ATarget = mctCodex then
  begin
    LOutText := MergeTomlConfig(LExisting, LKey,
      BuildTomlSectionText(LKey, AEndpointUrl, AAuthToken));
    WriteUtf8NoBom(LPath, LOutText);
    Exit(LPath);
  end;

  LRoot := nil;
  try
    if Trim(LExisting) <> '' then
    begin
      LRootVal := TJSONObject.ParseJSONValue(LExisting);
      if not (LRootVal is TJSONObject) then
      begin
        LRootVal.Free;
        raise Exception.CreateFmt(
          'Existing MCP config file "%s" does not contain a valid JSON object', [LPath]);
      end;
      LRoot := TJSONObject(LRootVal);
    end
    else
      LRoot := TJSONObject.Create;

    LServersVal := LRoot.GetValue('mcpServers');
    if LServersVal is TJSONObject then
      LServers := TJSONObject(LServersVal)
    else
    begin
      if Assigned(LServersVal) then
        LRoot.RemovePair('mcpServers').Free;
      LServers := TJSONObject.Create;
      LRoot.AddPair('mcpServers', LServers);
    end;

    LServers.RemovePair(LKey).Free;
    LServers.AddPair(LKey, BuildServerEntryObject(ATarget, AEndpointUrl, AAuthToken));

    LOutText := LRoot.Format(2) + sLineBreak;
    WriteUtf8NoBom(LPath, LOutText);
    Result := LPath;
  finally
    LRoot.Free;
  end;
end;

end.
