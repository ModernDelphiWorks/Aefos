unit Aefos.Comp.AI.ProviderLink;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  Aefos.Comp.AI.Types,
  Aefos.Comp.AI.HttpClient;

type
  TAefosAIProviderLink = class(TComponent)
  private
    FBaseUrl: string;
    FApiKey: string;
    FDefaultModel: string;
    FTimeoutMs: Integer;
    FCustomHttpClient: IAefosAIHttpClient;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    function CreateProvider: IAefosAIProvider; virtual; abstract;
    function ProviderId: string; virtual; abstract;
    procedure SetCustomHttpClient(const AClient: IAefosAIHttpClient);
    function ResolveHttpClient: IAefosAIHttpClient;
  published
    property BaseUrl: string read FBaseUrl write FBaseUrl;
    property ApiKey: string read FApiKey write FApiKey;
    property DefaultModel: string read FDefaultModel write FDefaultModel;
    property TimeoutMs: Integer read FTimeoutMs write FTimeoutMs default 60000;
  end;

implementation

{ TAefosAIProviderLink }

constructor TAefosAIProviderLink.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FTimeoutMs := 60000;
end;

destructor TAefosAIProviderLink.Destroy;
begin
  FCustomHttpClient := nil;
  inherited Destroy;
end;

procedure TAefosAIProviderLink.SetCustomHttpClient(const AClient: IAefosAIHttpClient);
begin
  FCustomHttpClient := AClient;
end;

function TAefosAIProviderLink.ResolveHttpClient: IAefosAIHttpClient;
begin
  if Assigned(FCustomHttpClient) then
    Result := FCustomHttpClient
  else
    Result := TAefosAIHttpClient.Create;
end;

end.
