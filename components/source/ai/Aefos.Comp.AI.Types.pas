unit Aefos.Comp.AI.Types;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes;

type
  TAefosAIRole = (
    airSystem,
    airUser,
    airAssistant,
    airTool
  );

  TAefosAIAttachmentKind = (aakImage, aakFile, aakText);

  TAefosAIAttachment = record
    Kind: TAefosAIAttachmentKind;
    MimeType: string;
    FileName: string;
    Base64: string;     // conteudo embutido
    Uri: string;        // ou referencia, quando o provedor aceitar
    class function CreateImage(const AFileName, AMimeType, ABase64: string;
      const AUri: string = ''): TAefosAIAttachment; static;
    class function CreateFile(const AFileName, AMimeType, ABase64: string;
      const AUri: string = ''): TAefosAIAttachment; static;
    class function CreateText(const AContent: string;
      const AFileName: string = ''): TAefosAIAttachment; static;
  end;

  TAefosAIMessage = record
    Role: TAefosAIRole;
    Content: string;
    ToolCallId: string;
    ToolName: string;
    Attachments: TArray<TAefosAIAttachment>;
    class function System(const AContent: string): TAefosAIMessage; static;
    class function User(const AContent: string): TAefosAIMessage; static;
    class function Assistant(const AContent: string): TAefosAIMessage; static;
    class function Tool(const AContent: string; const AToolCallId: string = '';
      const AToolName: string = ''): TAefosAIMessage; static;
    class function UserWithAttachments(const AContent: string;
      const AAttachments: TArray<TAefosAIAttachment>): TAefosAIMessage; static;
  end;

  TAefosAIRequest = record
    Model: string;
    SystemPrompt: string;
    Messages: TArray<TAefosAIMessage>;
    Temperature: Double;
    MaxTokens: Integer;
    SessionId: string;
    McpServerUrl: string;
    McpAuthToken: string;
  end;

  TAefosAIChunk = record
    Delta: string;
    Done: Boolean;
    FullText: string;
    SessionId: string;
    Error: string;
    Kind: TAefosAIAttachmentKind;
    MimeType: string;
    Base64: string;
    function HasImage: Boolean;
    class function TextChunk(const ADelta: string; const ASessionId: string = ''): TAefosAIChunk; static;
    class function ImageChunk(const AMimeType, ABase64: string; const ASessionId: string = ''): TAefosAIChunk; static;
    class function DoneChunk(const AFullText: string; const ASessionId: string = ''): TAefosAIChunk; static;
    class function ErrorChunk(const AError: string; const ASessionId: string = ''): TAefosAIChunk; static;
  end;

  TAefosAIHeader = record
    Name: string;
    Value: string;
    class function Create(const AName, AValue: string): TAefosAIHeader; static;
  end;

  IAefosAIAskBuilder = interface
    ['{8B2F1D10-4A21-4E5B-9C11-2F4A7B8C9004}']
    function Text(const AText: string): IAefosAIAskBuilder;
    function Image(const AFilePath: string): IAefosAIAskBuilder; overload;
    function Image(AStream: TStream; const AMimeType: string; const AFileName: string = ''): IAefosAIAskBuilder; overload;
    function File_(const AFilePath: string; const AMimeType: string = ''): IAefosAIAskBuilder; overload;
    function File_(AStream: TStream; const AFileName: string; const AMimeType: string = ''): IAefosAIAskBuilder; overload;
    function Attach(const AAttachment: TAefosAIAttachment): IAefosAIAskBuilder;
    function FromDataSet(ADataSet: TObject): IAefosAIAskBuilder;
    function Send: string;
    procedure SendAsync;
    function BuildMessage: TAefosAIMessage;
  end;

  TAefosAIAskDataSetConverter = procedure(const ABuilder: IAefosAIAskBuilder; ADataSet: TObject);

  TAefosAIChunkCallback = procedure(const AChunk: TAefosAIChunk) of object;
  TAefosAIHttpStreamCallback = function(const ABytes: TBytes): Boolean of object;

  IAefosAIHttpClient = interface
    ['{8B2F1D10-4A21-4E5B-9C11-2F4A7B8C9001}']
    function GetJson(const AUrl: string; const AHeaders: TArray<TAefosAIHeader>;
      ATimeoutMs: Integer; out AStatusCode: Integer;
      out AResponseBody, AError: string): Boolean;
    function PostJson(const AUrl, ABody: string; const AHeaders: TArray<TAefosAIHeader>;
      ATimeoutMs: Integer; out AStatusCode: Integer;
      out AResponseBody, AError: string): Boolean;
    function PostJsonStream(const AUrl, ABody: string; const AHeaders: TArray<TAefosAIHeader>;
      ATimeoutMs: Integer; const AOnBytes: TAefosAIHttpStreamCallback;
      out AStatusCode: Integer; out AError: string): Boolean;
  end;

  IAefosAIProvider = interface
    ['{8B2F1D10-4A21-4E5B-9C11-2F4A7B8C9002}']
    function ProviderId: string;
    function Connect(out AError: string): Boolean;
    procedure Disconnect;
    function IsConnected: Boolean;
    function SendPrompt(const ARequest: TAefosAIRequest;
      const AOnChunk: TAefosAIChunkCallback): Boolean;
    procedure Cancel;
    function ListModels(out AModels: TArray<string>; out AError: string): Boolean;
  end;

  EAefosAIError = class(Exception);

procedure RegisterAefosAIAskDataSetConverter(AConverter: TAefosAIAskDataSetConverter);
{ The converter the DataSet unit registered, or nil when that unit is not in uses.
  Read it through here: the variable itself stays private to this unit. }
function AefosAIAskDataSetConverter: TAefosAIAskDataSetConverter;
function AIRoleToString(ARole: TAefosAIRole): string;
function AefosEncodeBase64(const ABytes: TBytes): string;
function AefosStreamToBase64(AStream: TStream): string;
function AefosFileToBase64(const AFilePath: string): string;
function AefosDetectMimeType(const AFileName: string; const ADefault: string = 'application/octet-stream'): string;

implementation

var
  GAefosAIAskDataSetConverter: TAefosAIAskDataSetConverter = nil;

const
  Base64Chars: array[0..63] of Char =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

procedure RegisterAefosAIAskDataSetConverter(AConverter: TAefosAIAskDataSetConverter);
begin
  GAefosAIAskDataSetConverter := AConverter;
end;

function AefosAIAskDataSetConverter: TAefosAIAskDataSetConverter;
begin
  Result := GAefosAIAskDataSetConverter;
end;

function AIRoleToString(ARole: TAefosAIRole): string;
begin
  case ARole of
    airSystem:    Result := 'system';
    airUser:      Result := 'user';
    airAssistant: Result := 'assistant';
    airTool:      Result := 'tool';
  else
    Result := 'user';
  end;
end;

function AefosEncodeBase64(const ABytes: TBytes): string;
var
  LInLen, LOutLen, I, J: Integer;
  B0, B1, B2: Byte;
begin
  LInLen := Length(ABytes);
  if LInLen = 0 then
    Exit('');
  LOutLen := ((LInLen + 2) div 3) * 4;
  SetLength(Result, LOutLen);
  I := 0;
  J := 1;
  while I < LInLen do
  begin
    B0 := ABytes[I];
    Inc(I);
    Result[J] := Base64Chars[(B0 shr 2) and $3F];
    Inc(J);
    if I < LInLen then
    begin
      B1 := ABytes[I];
      Inc(I);
      Result[J] := Base64Chars[(((B0 and $03) shl 4) or ((B1 and $F0) shr 4)) and $3F];
      Inc(J);
      if I < LInLen then
      begin
        B2 := ABytes[I];
        Inc(I);
        Result[J] := Base64Chars[(((B1 and $0F) shl 2) or ((B2 and $C0) shr 6)) and $3F];
        Inc(J);
        Result[J] := Base64Chars[B2 and $3F];
        Inc(J);
      end
      else
      begin
        Result[J] := Base64Chars[((B1 and $0F) shl 2) and $3F];
        Inc(J);
        Result[J] := '=';
        Inc(J);
      end;
    end
    else
    begin
      Result[J] := Base64Chars[((B0 and $03) shl 4) and $3F];
      Inc(J);
      Result[J] := '=';
      Inc(J);
      Result[J] := '=';
      Inc(J);
    end;
  end;
end;

function AefosStreamToBase64(AStream: TStream): string;
var
  LBytes: TBytes;
  LSize: Int64;
  LRead: Integer;
begin
  if not Assigned(AStream) then
    Exit('');
  if (AStream.Position > 0) and (AStream.Position = AStream.Size) then
    AStream.Position := 0;
  LSize := AStream.Size - AStream.Position;
  if LSize <= 0 then
    Exit('');
  SetLength(LBytes, LSize);
  LRead := AStream.Read(LBytes[0], Integer(LSize));
  if LRead < LSize then
    SetLength(LBytes, LRead);
  Result := AefosEncodeBase64(LBytes);
end;

function AefosFileToBase64(const AFilePath: string): string;
var
  LStream: TFileStream;
begin
  if not FileExists(AFilePath) then
    raise EAefosAIError.CreateFmt('File not found: "%s"', [AFilePath]);
  LStream := TFileStream.Create(AFilePath, fmOpenRead or fmShareDenyWrite);
  try
    Result := AefosStreamToBase64(LStream);
  finally
    LStream.Free;
  end;
end;

function AefosDetectMimeType(const AFileName: string; const ADefault: string): string;
var
  LExt: string;
begin
  LExt := LowerCase(ExtractFileExt(AFileName));
  if LExt = '.png' then
    Result := 'image/png'
  else if (LExt = '.jpg') or (LExt = '.jpeg') then
    Result := 'image/jpeg'
  else if LExt = '.gif' then
    Result := 'image/gif'
  else if LExt = '.webp' then
    Result := 'image/webp'
  else if LExt = '.bmp' then
    Result := 'image/bmp'
  else if LExt = '.svg' then
    Result := 'image/svg+xml'
  else if LExt = '.pdf' then
    Result := 'application/pdf'
  else if LExt = '.json' then
    Result := 'application/json'
  else if LExt = '.xml' then
    Result := 'application/xml'
  else if LExt = '.csv' then
    Result := 'text/csv'
  else if (LExt = '.txt') or (LExt = '.text') or (LExt = '.log') or
          (LExt = '.pas') or (LExt = '.inc') or (LExt = '.dpr') or
          (LExt = '.md') then
    Result := 'text/plain'
  else
    Result := ADefault;
end;

{ TAefosAIAttachment }

class function TAefosAIAttachment.CreateImage(const AFileName, AMimeType,
  ABase64: string; const AUri: string): TAefosAIAttachment;
begin
  Result.Kind := aakImage;
  Result.FileName := AFileName;
  Result.MimeType := AMimeType;
  if Result.MimeType = '' then
    Result.MimeType := 'image/png';
  Result.Base64 := ABase64;
  Result.Uri := AUri;
end;

class function TAefosAIAttachment.CreateFile(const AFileName, AMimeType,
  ABase64: string; const AUri: string): TAefosAIAttachment;
begin
  Result.Kind := aakFile;
  Result.FileName := AFileName;
  Result.MimeType := AMimeType;
  if Result.MimeType = '' then
    Result.MimeType := AefosDetectMimeType(AFileName, 'application/octet-stream');
  Result.Base64 := ABase64;
  Result.Uri := AUri;
end;

class function TAefosAIAttachment.CreateText(const AContent: string;
  const AFileName: string): TAefosAIAttachment;
begin
  Result.Kind := aakText;
  Result.FileName := AFileName;
  Result.MimeType := 'text/plain';
  Result.Base64 := AContent;
  Result.Uri := '';
end;

{ TAefosAIMessage }

class function TAefosAIMessage.System(const AContent: string): TAefosAIMessage;
begin
  Result.Role := airSystem;
  Result.Content := AContent;
  Result.ToolCallId := '';
  Result.ToolName := '';
  SetLength(Result.Attachments, 0);
end;

class function TAefosAIMessage.User(const AContent: string): TAefosAIMessage;
begin
  Result.Role := airUser;
  Result.Content := AContent;
  Result.ToolCallId := '';
  Result.ToolName := '';
  SetLength(Result.Attachments, 0);
end;

class function TAefosAIMessage.Assistant(const AContent: string): TAefosAIMessage;
begin
  Result.Role := airAssistant;
  Result.Content := AContent;
  Result.ToolCallId := '';
  Result.ToolName := '';
  SetLength(Result.Attachments, 0);
end;

class function TAefosAIMessage.Tool(const AContent: string;
  const AToolCallId: string; const AToolName: string): TAefosAIMessage;
begin
  Result.Role := airTool;
  Result.Content := AContent;
  Result.ToolCallId := AToolCallId;
  Result.ToolName := AToolName;
  SetLength(Result.Attachments, 0);
end;

class function TAefosAIMessage.UserWithAttachments(const AContent: string;
  const AAttachments: TArray<TAefosAIAttachment>): TAefosAIMessage;
var
  LIdx: Integer;
begin
  Result.Role := airUser;
  Result.Content := AContent;
  Result.ToolCallId := '';
  Result.ToolName := '';
  SetLength(Result.Attachments, Length(AAttachments));
  for LIdx := 0 to Length(AAttachments) - 1 do
    Result.Attachments[LIdx] := AAttachments[LIdx];
end;

{ TAefosAIChunk }

function TAefosAIChunk.HasImage: Boolean;
begin
  Result := (Base64 <> '') and ((Kind = aakImage) or (Pos('image/', LowerCase(MimeType)) > 0));
end;

class function TAefosAIChunk.TextChunk(const ADelta: string;
  const ASessionId: string): TAefosAIChunk;
begin
  Result.Delta := ADelta;
  Result.Done := False;
  Result.FullText := '';
  Result.SessionId := ASessionId;
  Result.Error := '';
  Result.Kind := aakText;
  Result.MimeType := '';
  Result.Base64 := '';
end;

class function TAefosAIChunk.ImageChunk(const AMimeType, ABase64: string;
  const ASessionId: string): TAefosAIChunk;
begin
  Result.Delta := '';
  Result.Done := False;
  Result.FullText := '';
  Result.SessionId := ASessionId;
  Result.Error := '';
  Result.Kind := aakImage;
  Result.MimeType := AMimeType;
  Result.Base64 := ABase64;
end;

class function TAefosAIChunk.DoneChunk(const AFullText: string;
  const ASessionId: string): TAefosAIChunk;
begin
  Result.Delta := '';
  Result.Done := True;
  Result.FullText := AFullText;
  Result.SessionId := ASessionId;
  Result.Error := '';
  Result.Kind := aakText;
  Result.MimeType := '';
  Result.Base64 := '';
end;

class function TAefosAIChunk.ErrorChunk(const AError: string;
  const ASessionId: string): TAefosAIChunk;
begin
  Result.Delta := '';
  Result.Done := True;
  Result.FullText := '';
  Result.SessionId := ASessionId;
  Result.Error := AError;
  Result.Kind := aakText;
  Result.MimeType := '';
  Result.Base64 := '';
end;

{ TAefosAIHeader }

class function TAefosAIHeader.Create(const AName, AValue: string): TAefosAIHeader;
begin
  Result.Name := AName;
  Result.Value := AValue;
end;

end.
