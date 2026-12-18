unit Aefos.Comp.MCP.OAuth.Jose;
{$IFDEF FPC}{$MESSAGE ERROR 'Aefos.Comp.MCP.OAuth.Jose requires Delphi and the JOSE library'}{$ENDIF}

interface

uses
  System.SysUtils,
  System.JSON,
  JOSE.Types.Bytes,
  JOSE.Types.JSON,
  JOSE.Core.JWT,
  JOSE.Core.JWK,
  JOSE.Core.Builder,
  Aefos.Comp.MCP.Types;

type
  TAefosMCPJoseValidationMode = (jvmHmac, jvmJwks);

  TAefosMCPJoseTokenValidator = class(TInterfacedObject, IAefosMCPTokenValidator)
  private
    FMode: TAefosMCPJoseValidationMode;
    FSecret: string;
    FKeySet: TJSONWebKeySet;
    FAllowedAlgorithms: TArray<string>;
    procedure InitAlgorithms(const AAlgorithms: array of string;
      const ADefaultAlg: string);
    function IsAlgorithmAllowed(const AAlg: string): Boolean;
  public
    constructor CreateHmac(const ASecret: string;
      const AAlgorithms: array of string);
    constructor CreateJwks(const AJwksJson: string;
      const AAlgorithms: array of string);
    destructor Destroy; override;
    function ValidateToken(const AToken: string; out AClaims: TAefosMCPTokenClaims;
      out AError: string): Boolean;
  end;

implementation

{ TAefosMCPJoseTokenValidator }

procedure TAefosMCPJoseTokenValidator.InitAlgorithms(
  const AAlgorithms: array of string; const ADefaultAlg: string);
var
  LIdx: Integer;
  LCount: Integer;
  LAlg: string;
begin
  if Length(AAlgorithms) = 0 then
  begin
    SetLength(FAllowedAlgorithms, 1);
    FAllowedAlgorithms[0] := ADefaultAlg;
    Exit;
  end;

  SetLength(FAllowedAlgorithms, Length(AAlgorithms));
  LCount := 0;
  for LIdx := 0 to High(AAlgorithms) do
  begin
    LAlg := Trim(AAlgorithms[LIdx]);
    if (LAlg <> '') and (not SameText(LAlg, 'none')) then
    begin
      FAllowedAlgorithms[LCount] := LAlg;
      Inc(LCount);
    end;
  end;
  SetLength(FAllowedAlgorithms, LCount);
end;

function TAefosMCPJoseTokenValidator.IsAlgorithmAllowed(const AAlg: string): Boolean;
var
  LIdx: Integer;
begin
  if (AAlg = '') or SameText(AAlg, 'none') then
    Exit(False);
  for LIdx := 0 to Length(FAllowedAlgorithms) - 1 do
  begin
    if FAllowedAlgorithms[LIdx] = AAlg then
      Exit(True);
  end;
  Result := False;
end;

constructor TAefosMCPJoseTokenValidator.CreateHmac(const ASecret: string;
  const AAlgorithms: array of string);
begin
  inherited Create;
  FMode := jvmHmac;
  FSecret := ASecret;
  FKeySet := nil;
  InitAlgorithms(AAlgorithms, 'HS256');
end;

constructor TAefosMCPJoseTokenValidator.CreateJwks(const AJwksJson: string;
  const AAlgorithms: array of string);
begin
  inherited Create;
  FMode := jvmJwks;
  FSecret := '';
  FKeySet := TJSONWebKeySet.FromJSON(AJwksJson);
  InitAlgorithms(AAlgorithms, 'RS256');
end;

destructor TAefosMCPJoseTokenValidator.Destroy;
begin
  FreeAndNil(FKeySet);
  inherited Destroy;
end;

function TAefosMCPJoseTokenValidator.ValidateToken(const AToken: string;
  out AClaims: TAefosMCPTokenClaims; out AError: string): Boolean;
var
  LTokenBytes: TJOSEBytes;
  LToken: TJWT;
  LAlg: string;
  LScopeVal: TJSONValue;
  LScpVal: TJSONValue;
  LScpArr: TJSONArray;
  LIdx: Integer;
  LScopeJoined: string;
  LExp: Int64;
  LNbf: Int64;
begin
  Result := False;
  AError := '';
  AClaims.Subject := '';
  AClaims.Issuer := '';
  SetLength(AClaims.Audiences, 0);
  AClaims.Scope := '';
  AClaims.ExpiresAt := 0;
  AClaims.NotBefore := 0;

  try
    LTokenBytes := AToken;
    LToken := TJOSE.DeserializeOnly(LTokenBytes);
    if not Assigned(LToken) then
    begin
      AError := 'Malformed JWT';
      Exit(False);
    end;
    try
      LAlg := LToken.Header.Algorithm;
    finally
      LToken.Free;
    end;

    if not IsAlgorithmAllowed(LAlg) then
    begin
      AError := Format('Disallowed JWT algorithm: %s', [LAlg]);
      Exit(False);
    end;

    if FMode = jvmHmac then
      LToken := TJOSE.VerifyOrRaise(TJOSEBytes(FSecret), LTokenBytes)
    else
      LToken := TJOSE.VerifyOrRaise(FKeySet, LTokenBytes);

    if not Assigned(LToken) then
    begin
      AError := 'JWT verification returned nil';
      Exit(False);
    end;

    try
      AClaims.Subject := LToken.Claims.Subject;
      AClaims.Issuer := LToken.Claims.Issuer;
      AClaims.Audiences := LToken.Claims.AudienceArray;

      LScopeVal := LToken.Claims.JSON.GetValue('scope');
      if Assigned(LScopeVal) and (LScopeVal is TJSONString) then
        AClaims.Scope := TJSONString(LScopeVal).Value
      else
      begin
        LScpVal := LToken.Claims.JSON.GetValue('scp');
        if Assigned(LScpVal) and (LScpVal is TJSONArray) then
        begin
          LScpArr := TJSONArray(LScpVal);
          LScopeJoined := '';
          for LIdx := 0 to LScpArr.Count - 1 do
          begin
            if LScpArr.Items[LIdx] is TJSONString then
            begin
              if LScopeJoined <> '' then
                LScopeJoined := LScopeJoined + ' ';
              LScopeJoined := LScopeJoined + TJSONString(LScpArr.Items[LIdx]).Value;
            end;
          end;
          AClaims.Scope := LScopeJoined;
        end;
      end;

      if not TJSONUtils.TryGetJSONValueAsEpochSeconds('exp', LToken.Claims.JSON, LExp) then
        LExp := 0;
      AClaims.ExpiresAt := LExp;

      if not TJSONUtils.TryGetJSONValueAsEpochSeconds('nbf', LToken.Claims.JSON, LNbf) then
        LNbf := 0;
      AClaims.NotBefore := LNbf;
    finally
      LToken.Free;
    end;

    Result := True;
  except
    on E: Exception do
    begin
      AError := E.Message;
      Result := False;
    end;
  end;
end;

end.
