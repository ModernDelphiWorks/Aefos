unit Aefos.Comp.Wizard.Dialog;

interface

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Aefos.Comp.Wizard.Generator;

type
  TAefosWizardDialog = class(TForm)
  private
    FHasActiveProject: Boolean;
    FActiveProjectName: string;
    FKindGroup: TGroupBox;
    FRbConsole: TRadioButton;
    FRbService: TRadioButton;
    FRbIsapi: TRadioButton;
    FRbDataModule: TRadioButton;
    FTransportGroup: TGroupBox;
    FRbHttp: TRadioButton;
    FRbStdio: TRadioButton;
    FLblHost: TLabel;
    FEdtHost: TEdit;
    FLblPort: TLabel;
    FEdtPort: TEdit;
    FLblHostedNote: TLabel;
    FLblToken: TLabel;
    FEdtToken: TEdit;
    FBtnNewToken: TButton;
    FToolGroup: TGroupBox;
    FRbFluent: TRadioButton;
    FRbAttributes: TRadioButton;
    FLblProjectName: TLabel;
    FEdtProjectName: TEdit;
    FLblProjectFolder: TLabel;
    FEdtProjectFolder: TEdit;
    FBtnBrowseProject: TButton;
    FLblAefosFolder: TLabel;
    FEdtAefosFolder: TEdit;
    FBtnBrowseAefos: TButton;
    FBtnOk: TButton;
    FBtnCancel: TButton;
    procedure BuildControls;
    procedure KindChanged(Sender: TObject);
    procedure TransportChanged(Sender: TObject);
    procedure NewTokenClick(Sender: TObject);
    procedure BrowseProjectClick(Sender: TObject);
    procedure BrowseAefosClick(Sender: TObject);
    procedure OkClick(Sender: TObject);
    procedure UpdateControlStates;
    function SelectedProjectKind: TAefosWizardProjectKind;
    function BuildOptions(out AOptions: TAefosWizardOptions; out AError: string): Boolean;
    function LoadLastAefosFolder: string;
    procedure SaveLastAefosFolder(const AFolder: string);
  public
    constructor CreateDialog(AOwner: TComponent; AHasActiveProject: Boolean;
      const AActiveProjectName: string);
    class function Execute(AHasActiveProject: Boolean;
      const AActiveProjectName: string; out AOptions: TAefosWizardOptions): Boolean;
  end;

function GenerateAefosRandomHexToken: string;

implementation

uses
  System.IOUtils,
  System.Win.Registry,
  Vcl.Dialogs,
  Vcl.FileCtrl;

const
  CBcryptUseSystemPreferredRng = $00000002;
  CWizardRegKey = 'Software\Aefos\Wizard';
  CWizardRegAefosFolder = 'AefosFolder';

function BCryptGenRandom(hAlgorithm: THandle; pbBuffer: PByte;
  cbBuffer: ULONG; dwFlags: ULONG): LongInt; stdcall; external 'bcrypt.dll';

function GenerateAefosRandomHexToken: string;
var
  LBytes: array[0..31] of Byte;
  LStatus: LongInt;
  LIdx: Integer;
  LSB: TStringBuilder;
begin
  LStatus := BCryptGenRandom(0, @LBytes[0], SizeOf(LBytes), CBcryptUseSystemPreferredRng);
  if LStatus <> 0 then
    raise EAefosWizardError.CreateFmt('BCryptGenRandom failed with status 0x%x.', [LStatus]);

  LSB := TStringBuilder.Create(64);
  try
    for LIdx := Low(LBytes) to High(LBytes) do
      LSB.Append(LowerCase(IntToHex(LBytes[LIdx], 2)));
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function IsFolderEmptyOrNew(const AFolder: string): Boolean;
var
  LFiles: TArray<string>;
  LDirs: TArray<string>;
begin
  if not TDirectory.Exists(AFolder) then
    Exit(True);
  LFiles := TDirectory.GetFiles(AFolder);
  if Length(LFiles) > 0 then
    Exit(False);
  LDirs := TDirectory.GetDirectories(AFolder);
  Result := Length(LDirs) = 0;
end;

{ TAefosWizardDialog }

constructor TAefosWizardDialog.CreateDialog(AOwner: TComponent;
  AHasActiveProject: Boolean; const AActiveProjectName: string);
begin
  inherited CreateNew(AOwner);
  FHasActiveProject := AHasActiveProject;
  FActiveProjectName := Trim(AActiveProjectName);
  BuildControls;
  FEdtToken.Text := GenerateAefosRandomHexToken;
  FEdtAefosFolder.Text := LoadLastAefosFolder;
  UpdateControlStates;
end;

class function TAefosWizardDialog.Execute(AHasActiveProject: Boolean;
  const AActiveProjectName: string; out AOptions: TAefosWizardOptions): Boolean;
var
  LDlg: TAefosWizardDialog;
  LError: string;
begin
  AOptions := DefaultAefosWizardOptions;
  LDlg := TAefosWizardDialog.CreateDialog(nil, AHasActiveProject, AActiveProjectName);
  try
    Result := LDlg.ShowModal = mrOk;
    if Result then
    begin
      if not LDlg.BuildOptions(AOptions, LError) then
      begin
        MessageDlg(LError, mtError, [mbOK], 0);
        Result := False;
      end;
    end;
  finally
    LDlg.Free;
  end;
end;

procedure TAefosWizardDialog.BuildControls;
begin
  Caption := 'New Aefos MCP Server Project';
  BorderStyle := bsDialog;
  Position := poScreenCenter;
  ClientWidth := 560;
  ClientHeight := 520;

  // 1. Project kind
  FKindGroup := TGroupBox.Create(Self);
  FKindGroup.Parent := Self;
  FKindGroup.SetBounds(16, 12, 528, 108);
  FKindGroup.Caption := 'Project Kind';

  FRbConsole := TRadioButton.Create(Self);
  FRbConsole.Parent := FKindGroup;
  FRbConsole.SetBounds(14, 22, 230, 18);
  FRbConsole.Caption := 'Console application';
  FRbConsole.Checked := True;
  FRbConsole.OnClick := KindChanged;

  FRbService := TRadioButton.Create(Self);
  FRbService.Parent := FKindGroup;
  FRbService.SetBounds(270, 22, 230, 18);
  FRbService.Caption := 'Windows service';
  FRbService.OnClick := KindChanged;

  FRbIsapi := TRadioButton.Create(Self);
  FRbIsapi.Parent := FKindGroup;
  FRbIsapi.SetBounds(14, 48, 230, 18);
  FRbIsapi.Caption := 'ISAPI DLL for IIS';
  FRbIsapi.OnClick := KindChanged;

  FRbDataModule := TRadioButton.Create(Self);
  FRbDataModule.Parent := FKindGroup;
  FRbDataModule.SetBounds(14, 74, 490, 18);
  FRbDataModule.Caption := 'Data module added to the current project';
  FRbDataModule.Enabled := FHasActiveProject;
  FRbDataModule.OnClick := KindChanged;

  // 2. Transport
  FTransportGroup := TGroupBox.Create(Self);
  FTransportGroup.Parent := Self;
  FTransportGroup.SetBounds(16, 128, 528, 88);
  FTransportGroup.Caption := 'Transport';

  FRbHttp := TRadioButton.Create(Self);
  FRbHttp.Parent := FTransportGroup;
  FRbHttp.SetBounds(14, 24, 90, 18);
  FRbHttp.Caption := 'HTTP';
  FRbHttp.Checked := True;
  FRbHttp.OnClick := TransportChanged;

  FLblHost := TLabel.Create(Self);
  FLblHost.Parent := FTransportGroup;
  FLblHost.SetBounds(114, 26, 56, 16);
  FLblHost.Caption := 'Bind host:';

  FEdtHost := TEdit.Create(Self);
  FEdtHost.Parent := FTransportGroup;
  FEdtHost.SetBounds(174, 22, 160, 22);
  FEdtHost.Text := '127.0.0.1';

  FLblPort := TLabel.Create(Self);
  FLblPort.Parent := FTransportGroup;
  FLblPort.SetBounds(354, 26, 32, 16);
  FLblPort.Caption := 'Port:';

  FEdtPort := TEdit.Create(Self);
  FEdtPort.Parent := FTransportGroup;
  FEdtPort.SetBounds(390, 22, 70, 22);
  FEdtPort.Text := '8765';

  FRbStdio := TRadioButton.Create(Self);
  FRbStdio.Parent := FTransportGroup;
  FRbStdio.SetBounds(14, 54, 90, 18);
  FRbStdio.Caption := 'stdio';
  FRbStdio.OnClick := TransportChanged;

  FLblHostedNote := TLabel.Create(Self);
  FLblHostedNote.Parent := FTransportGroup;
  FLblHostedNote.SetBounds(114, 56, 390, 16);
  FLblHostedNote.Caption := 'Hosted by IIS (transport fixed)';
  FLblHostedNote.Visible := False;

  // 3. Access token
  FLblToken := TLabel.Create(Self);
  FLblToken.Parent := Self;
  FLblToken.SetBounds(16, 228, 120, 16);
  FLblToken.Caption := 'Access token:';

  FEdtToken := TEdit.Create(Self);
  FEdtToken.Parent := Self;
  FEdtToken.SetBounds(16, 246, 444, 22);

  FBtnNewToken := TButton.Create(Self);
  FBtnNewToken.Parent := Self;
  FBtnNewToken.SetBounds(468, 245, 76, 24);
  FBtnNewToken.Caption := 'New';
  FBtnNewToken.OnClick := NewTokenClick;

  // 4. Example tool
  FToolGroup := TGroupBox.Create(Self);
  FToolGroup.Parent := Self;
  FToolGroup.SetBounds(16, 278, 528, 54);
  FToolGroup.Caption := 'Example Tool ("hello")';

  FRbFluent := TRadioButton.Create(Self);
  FRbFluent.Parent := FToolGroup;
  FRbFluent.SetBounds(14, 22, 200, 18);
  FRbFluent.Caption := 'Fluent (default)';
  FRbFluent.Checked := True;

  FRbAttributes := TRadioButton.Create(Self);
  FRbAttributes.Parent := FToolGroup;
  FRbAttributes.SetBounds(270, 22, 220, 18);
  FRbAttributes.Caption := 'Attributes (Delphi only)';

  // 5. Project name and folder
  FLblProjectName := TLabel.Create(Self);
  FLblProjectName.Parent := Self;
  FLblProjectName.SetBounds(16, 342, 160, 16);
  FLblProjectName.Caption := 'Project name:';

  FEdtProjectName := TEdit.Create(Self);
  FEdtProjectName.Parent := Self;
  FEdtProjectName.SetBounds(16, 360, 240, 22);
  FEdtProjectName.Text := 'AefosMcpServer';

  FLblProjectFolder := TLabel.Create(Self);
  FLblProjectFolder.Parent := Self;
  FLblProjectFolder.SetBounds(16, 390, 200, 16);
  FLblProjectFolder.Caption := 'Project folder (empty or new):';

  FEdtProjectFolder := TEdit.Create(Self);
  FEdtProjectFolder.Parent := Self;
  FEdtProjectFolder.SetBounds(16, 408, 444, 22);

  FBtnBrowseProject := TButton.Create(Self);
  FBtnBrowseProject.Parent := Self;
  FBtnBrowseProject.SetBounds(468, 407, 76, 24);
  FBtnBrowseProject.Caption := 'Browse...';
  FBtnBrowseProject.OnClick := BrowseProjectClick;

  // 6. Aefos folder
  FLblAefosFolder := TLabel.Create(Self);
  FLblAefosFolder.Parent := Self;
  FLblAefosFolder.SetBounds(16, 438, 300, 16);
  FLblAefosFolder.Caption := 'Aefos folder (contains "components" and "source"):';

  FEdtAefosFolder := TEdit.Create(Self);
  FEdtAefosFolder.Parent := Self;
  FEdtAefosFolder.SetBounds(16, 456, 444, 22);

  FBtnBrowseAefos := TButton.Create(Self);
  FBtnBrowseAefos.Parent := Self;
  FBtnBrowseAefos.SetBounds(468, 455, 76, 24);
  FBtnBrowseAefos.Caption := 'Browse...';
  FBtnBrowseAefos.OnClick := BrowseAefosClick;

  // Buttons
  FBtnOk := TButton.Create(Self);
  FBtnOk.Parent := Self;
  FBtnOk.SetBounds(380, 486, 78, 25);
  FBtnOk.Caption := 'OK';
  FBtnOk.Default := True;
  FBtnOk.OnClick := OkClick;

  FBtnCancel := TButton.Create(Self);
  FBtnCancel.Parent := Self;
  FBtnCancel.SetBounds(466, 486, 78, 25);
  FBtnCancel.Caption := 'Cancel';
  FBtnCancel.Cancel := True;
  FBtnCancel.ModalResult := mrCancel;
end;

function TAefosWizardDialog.SelectedProjectKind: TAefosWizardProjectKind;
begin
  if FRbService.Checked then
    Result := wpkService
  else if FRbIsapi.Checked then
    Result := wpkIsapi
  else if FRbDataModule.Checked then
    Result := wpkDataModule
  else
    Result := wpkConsole;
end;

procedure TAefosWizardDialog.UpdateControlStates;
var
  LKind: TAefosWizardProjectKind;
  LAllowStdio: Boolean;
  LShowHostPort: Boolean;
  LIsDataModule: Boolean;
begin
  LKind := SelectedProjectKind;
  LAllowStdio := LKind = wpkConsole;
  if not LAllowStdio then
    FRbHttp.Checked := True;

  FRbStdio.Enabled := LAllowStdio;
  FRbHttp.Enabled := LKind <> wpkIsapi;
  FLblHostedNote.Visible := LKind = wpkIsapi;

  LShowHostPort := (LKind <> wpkIsapi) and FRbHttp.Checked;
  FLblHost.Enabled := LShowHostPort;
  FEdtHost.Enabled := LShowHostPort;
  FLblPort.Enabled := LShowHostPort;
  FEdtPort.Enabled := LShowHostPort;

  LIsDataModule := LKind = wpkDataModule;
  FLblProjectName.Enabled := not LIsDataModule;
  FEdtProjectName.Enabled := not LIsDataModule;
  FLblProjectFolder.Enabled := not LIsDataModule;
  FEdtProjectFolder.Enabled := not LIsDataModule;
  FBtnBrowseProject.Enabled := not LIsDataModule;
end;

procedure TAefosWizardDialog.KindChanged(Sender: TObject);
begin
  UpdateControlStates;
end;

procedure TAefosWizardDialog.TransportChanged(Sender: TObject);
begin
  UpdateControlStates;
end;

procedure TAefosWizardDialog.NewTokenClick(Sender: TObject);
begin
  FEdtToken.Text := GenerateAefosRandomHexToken;
end;

procedure TAefosWizardDialog.BrowseProjectClick(Sender: TObject);
var
  LDir: string;
begin
  LDir := Trim(FEdtProjectFolder.Text);
  if SelectDirectory('Select Project Folder', '', LDir, [sdNewUI, sdNewFolder], Self) then
    FEdtProjectFolder.Text := LDir;
end;

procedure TAefosWizardDialog.BrowseAefosClick(Sender: TObject);
var
  LDir: string;
begin
  LDir := Trim(FEdtAefosFolder.Text);
  if SelectDirectory('Select Aefos Folder', '', LDir, [sdNewUI], Self) then
    FEdtAefosFolder.Text := LDir;
end;

function TAefosWizardDialog.BuildOptions(out AOptions: TAefosWizardOptions;
  out AError: string): Boolean;
var
  LPortInt: Integer;
begin
  Result := False;
  AError := '';
  AOptions := DefaultAefosWizardOptions;
  AOptions.ProjectKind := SelectedProjectKind;

  if FRbStdio.Checked and (AOptions.ProjectKind = wpkConsole) then
    AOptions.Transport := wtStdio
  else
    AOptions.Transport := wtHttp;

  AOptions.Host := Trim(FEdtHost.Text);
  if (AOptions.Transport = wtHttp) and (AOptions.ProjectKind <> wpkIsapi) then
  begin
    if (not TryStrToInt(Trim(FEdtPort.Text), LPortInt)) or
       (LPortInt < 1) or (LPortInt > 65535) then
    begin
      AError := 'HTTP port must be an integer between 1 and 65535.';
      Exit;
    end;
    AOptions.Port := Word(LPortInt);
  end;

  AOptions.AuthToken := Trim(FEdtToken.Text);
  if FRbAttributes.Checked then
    AOptions.ToolStyle := wtsAttributes
  else
    AOptions.ToolStyle := wtsFluent;

  if AOptions.ProjectKind = wpkDataModule then
  begin
    if IsValidPascalIdentifier(FActiveProjectName) then
      AOptions.ProjectName := FActiveProjectName
    else
      AOptions.ProjectName := 'AefosMcpServer';
    AOptions.ProjectFolder := '';
  end
  else
  begin
    AOptions.ProjectName := Trim(FEdtProjectName.Text);
    AOptions.ProjectFolder := Trim(FEdtProjectFolder.Text);
  end;

  AOptions.AefosFolder := Trim(FEdtAefosFolder.Text);

  try
    ValidateAefosWizardOptions(AOptions);
  except
    on E: EAefosWizardError do
    begin
      AError := E.Message;
      Exit;
    end;
  end;

  if (AOptions.ProjectKind <> wpkDataModule) and
     (not IsFolderEmptyOrNew(AOptions.ProjectFolder)) then
  begin
    AError := 'Project folder must be empty or a new folder.';
    Exit;
  end;

  if not ValidateAefosFolderOnDisk(AOptions.AefosFolder, AError) then
    Exit;

  Result := True;
end;

procedure TAefosWizardDialog.OkClick(Sender: TObject);
var
  LOptions: TAefosWizardOptions;
  LError: string;
begin
  if not BuildOptions(LOptions, LError) then
  begin
    MessageDlg(LError, mtError, [mbOK], 0);
    Exit;
  end;
  SaveLastAefosFolder(LOptions.AefosFolder);
  ModalResult := mrOk;
end;

function TAefosWizardDialog.LoadLastAefosFolder: string;
var
  LReg: TRegistry;
begin
  Result := '';
  LReg := TRegistry.Create(KEY_READ);
  try
    LReg.RootKey := HKEY_CURRENT_USER;
    if LReg.OpenKeyReadOnly(CWizardRegKey) then
    begin
      if LReg.ValueExists(CWizardRegAefosFolder) then
        Result := LReg.ReadString(CWizardRegAefosFolder);
      LReg.CloseKey;
    end;
  finally
    LReg.Free;
  end;
end;

procedure TAefosWizardDialog.SaveLastAefosFolder(const AFolder: string);
var
  LReg: TRegistry;
begin
  LReg := TRegistry.Create(KEY_WRITE);
  try
    LReg.RootKey := HKEY_CURRENT_USER;
    if LReg.OpenKey(CWizardRegKey, True) then
    begin
      LReg.WriteString(CWizardRegAefosFolder, AFolder);
      LReg.CloseKey;
    end;
  finally
    LReg.Free;
  end;
end;

end.
