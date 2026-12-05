unit uErpVisualForm;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  Generics.Collections,
  Winapi.Windows,
  Vcl.Graphics,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vcl.ComCtrls,
  Vcl.Clipbrd,
  Vcl.Dialogs,
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types,
  Aefos.Comp.MCP.Provision,
  Aefos.Comp.MCP.Guards,
  Aefos.Comp.MCP.Server,
  Aefos.Comp.MCP.ToolSet,
  Aefos.Comp.MCP.Fluent,
  Aefos.Comp.MCP.Json,
  Aefos.Comp.MCP.Resources,
  Aefos.Comp.AI.Types,
  Aefos.Comp.AI.Connection,
  Aefos.Comp.AI.ProviderLink,
  Aefos.Comp.AI.Provider.Ollama,
  Aefos.Comp.AI.Provider.OpenAI,
  Aefos.Comp.AI.Provider.ACP;

type
  TErpProduct = record
    Sku: string;
    Name: string;
    Price: Double;
    Stock: Integer;
  end;

  TErpCustomer = record
    Id: Integer;
    Name: string;
    Document: string;
    CreditLimit: Double;
  end;

  TErpOrder = record
    OrderId: Integer;
    CustomerId: Integer;
    CustomerName: string;
    Sku: string;
    Quantity: Integer;
    Total: Double;
    Status: string;
    OrderDate: TDateTime;
  end;

  TErpVisualForm = class(TForm)
  published
    TopPanel: TPanel;
    StatusLabel: TLabel;
    PortLabel: TLabel;
    PortEdit: TEdit;
    ToggleBtn: TButton;
    CopyConfigBtn: TButton;
    InstallAntigravityBtn: TButton;
    CallsLabel: TLabel;
    PermLabel: TLabel;
    PermCombo: TComboBox;
    InEditCheck: TCheckBox;
    LogGroup: TGroupBox;
    LogMemo: TMemo;
    GridContainer: TPanel;
    ProductsGroup: TGroupBox;
    ProductsList: TListView;
    CustomersGroup: TGroupBox;
    CustomersList: TListView;
    OrdersGroup: TGroupBox;
    OrdersList: TListView;

    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure FormResize(Sender: TObject);
    procedure StartStopBtnClick(Sender: TObject);
    procedure CopyConfigBtnClick(Sender: TObject);
    procedure InstallAntigravityBtnClick(Sender: TObject);
    procedure PermComboChange(Sender: TObject);
  private
    FMCPServer: TAefosMCPServer;
    FToolSet: TAefosMCPToolSet;
    FResourceSet: TAefosMCPResourceSet;
    FGuardSet: TAefosMCPGuardSet;

    // In-ERP Chat components
    FAIConn: TAefosAIConnection;
    FOllamaLink: TAefosAIOllamaLink;
    FOpenAILink: TAefosAIOpenAILink;
    FACPLink: TAefosAIACPLink;

    // Chat UI controls (created at runtime via code)
    FChatGroup: TGroupBox;
    FProviderCombo: TComboBox;
    FPromptMemo: TMemo;
    FAttachBtn: TButton;
    FAttachLabel: TLabel;
    FAskBtn: TButton;
    FResponseMemo: TMemo;
    FAttachDialog: TOpenDialog;
    FAttachPath: string;

    FProducts: TList<TErpProduct>;
    FCustomers: TList<TErpCustomer>;
    FOrders: TList<TErpOrder>;
    FNextCustomerId: Integer;
    FNextOrderId: Integer;
    FCallCount: Integer;
    FClosing: Boolean;

    procedure SeedData;
    procedure SetupMcpComponents;
    procedure SetupAiComponents;
    procedure CreateChatUI;
    procedure RefreshProductsGrid(const AHighlightSku: string = '');
    procedure RefreshCustomersGrid(AHighlightId: Integer = 0);
    procedure RefreshOrdersGrid(AHighlightOrderId: Integer = 0);
    procedure HighlightOrdersSince(const ADate: TDateTime);
    procedure UpdateServerStatusUI;
    procedure AppendLogLine(const ALine: string);
    procedure StartServer;
    procedure StopServer;

    function FindProductIndex(const ASku: string): Integer;
    function FindCustomerIndex(AId: Integer): Integer;
    function FindOrderIndex(AOrderId: Integer): Integer;
    function IsImageFile(const APath: string): Boolean;

    // Chat UI actions
    procedure ProviderComboChange(Sender: TObject);
    procedure AttachBtnClick(Sender: TObject);
    procedure AskBtnClick(Sender: TObject);

    // AI Connection event listeners
    procedure HandleAIChunk(Sender: TObject; const AChunk: TAefosAIChunk);
    procedure HandleAIDone(Sender: TObject; const AFullText, ASessionId: string);
    procedure HandleAIError(Sender: TObject; const AError: string);

    // MCP server and guard callbacks
    procedure HandleMcpAudit(Sender: TObject; const AEntry: TAefosMCPAuditEntry);
    procedure HandleRequestPermission(Sender: TObject; const AToolName: string;
      ARiskLevel: TAefosMCPRiskLevel; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var ADecision: TAefosMCPPermissionDecision);
    procedure HandleCheckCustomerEditGuard(Sender: TObject; const AToolName: string;
      const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
      var AResult: TAefosMCPGuardResult);
    procedure HandleReadSummaryResource(Sender: TObject;
      const AContext: IAefosMCPToolContext; var AContent: string);

    // Fluent MCP tool handlers
    procedure ToolListProducts(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure ToolGetStock(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure ToolUpdateStock(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure ToolListCustomers(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure ToolCreateCustomer(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure ToolListOrders(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure ToolCreateOrder(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure ToolCancelOrder(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure ToolListOrdersSince(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
  end;

var
  ErpVisualForm: TErpVisualForm;

implementation

{$R *.dfm}

type
  TAuditLogCarrier = class
  public
    Form: TErpVisualForm;
    LogLine: string;
    procedure RunOnMainThread;
  end;

{ TAuditLogCarrier }

procedure TAuditLogCarrier.RunOnMainThread;
begin
  if Assigned(Form) and (not Form.FClosing) then
  begin
    Inc(Form.FCallCount);
    Form.CallsLabel.Caption := Format('MCP Calls: %d', [Form.FCallCount]);
    Form.AppendLogLine(LogLine);
  end;
end;

{ TErpVisualForm }

procedure TErpVisualForm.FormCreate(Sender: TObject);
var
  LDateCol: TListColumn;
begin
  FClosing := False;
  FCallCount := 0;
  FNextCustomerId := 1;
  FNextOrderId := 1001;
  FAttachPath := '';

  FProducts := TList<TErpProduct>.Create;
  FCustomers := TList<TErpCustomer>.Create;
  FOrders := TList<TErpOrder>.Create;

  OrdersList.MultiSelect := True;
  LDateCol := OrdersList.Columns.Add;
  LDateCol.Caption := 'Date';
  LDateCol.Width := 74;

  SeedData;
  RefreshProductsGrid;
  RefreshCustomersGrid;
  RefreshOrdersGrid;

  SetupMcpComponents;
  SetupAiComponents;
  CreateChatUI;
  StartServer;
end;

procedure TErpVisualForm.FormDestroy(Sender: TObject);
begin
  FClosing := True;
  StopServer;

  // Cancel any ongoing background AI prompt before freeing connection
  if Assigned(FAIConn) then
  begin
    try
      FAIConn.Cancel;
    except
      // Suppress during teardown
    end;
    FreeAndNil(FAIConn);
  end;
  FreeAndNil(FOllamaLink);
  FreeAndNil(FOpenAILink);
  FreeAndNil(FACPLink);
  FreeAndNil(FAttachDialog);

  FreeAndNil(FGuardSet);
  FreeAndNil(FResourceSet);
  FreeAndNil(FToolSet);
  FreeAndNil(FMCPServer);
  FreeAndNil(FOrders);
  FreeAndNil(FCustomers);
  FreeAndNil(FProducts);
end;

procedure TErpVisualForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  FClosing := True;
  if Assigned(FAIConn) then
  begin
    try
      FAIConn.Cancel;
    except
      // Suppress during close
    end;
  end;
  StopServer;
end;

procedure TErpVisualForm.FormResize(Sender: TObject);
var
  LThird: Integer;
begin
  if GridContainer.ClientWidth < 300 then
    Exit;
  LThird := GridContainer.ClientWidth div 3;
  ProductsGroup.Width := LThird;
  CustomersGroup.Width := LThird;
end;

procedure TErpVisualForm.StartStopBtnClick(Sender: TObject);
begin
  if Assigned(FMCPServer) and FMCPServer.Active then
    StopServer
  else
    StartServer;
end;

procedure TErpVisualForm.CopyConfigBtnClick(Sender: TObject);
var
  LCfg: string;
begin
  if not Assigned(FMCPServer) then
    Exit;
  LCfg := FMCPServer.BuildClientConfig(mctAntigravity, 'aefos-erp-demo');
  Clipboard.AsText := LCfg;
  AppendLogLine(Format('[%s] Copied Antigravity MCP config to clipboard (%s)',
    [FormatDateTime('hh:nn:ss', Now), FMCPServer.GetEndpointUrl]));
end;

procedure TErpVisualForm.InstallAntigravityBtnClick(Sender: TObject);
var
  LPath: string;
begin
  if not Assigned(FMCPServer) then
    Exit;
  try
    LPath := FMCPServer.InstallClientConfig(mctAntigravity, 'aefos-erp-demo');
    AppendLogLine(Format('[%s] Installed Antigravity MCP config at: %s',
      [FormatDateTime('hh:nn:ss', Now), LPath]));
  except
    on E: Exception do
      AppendLogLine(Format('[%s] Failed to install Antigravity config: %s',
        [FormatDateTime('hh:nn:ss', Now), E.Message]));
  end;
end;

procedure TErpVisualForm.PermComboChange(Sender: TObject);
var
  LPolicy: TAefosMCPPermissionPolicy;
  LLabel: string;
begin
  if not Assigned(FMCPServer) then
    Exit;
  case PermCombo.ItemIndex of
    0: LPolicy := mppAllowAll;
    1: LPolicy := mppAskOnDestructive;
    2: LPolicy := mppAskOnWrite;
    3: LPolicy := mppAskAll;
    4: LPolicy := mppReadOnlyOnly;
  else
    LPolicy := mppAskOnDestructive;
  end;
  FMCPServer.PermissionPolicy := LPolicy;
  FMCPServer.ResetSessionPermissions;
  LLabel := PermCombo.Text;
  AppendLogLine(Format('[%s] Permission policy set to: %s (session approvals reset)',
    [FormatDateTime('hh:nn:ss', Now), LLabel]));
end;

procedure TErpVisualForm.SeedData;
var
  LProd: TErpProduct;
  LCust: TErpCustomer;
  LOrder: TErpOrder;
begin
  LProd.Sku := 'NOTE-01';
  LProd.Name := 'Notebook Pro 15"';
  LProd.Price := 4850.00;
  LProd.Stock := 12;
  FProducts.Add(LProd);

  LProd.Sku := 'MON-27';
  LProd.Name := 'Monitor 27" 4K IPS';
  LProd.Price := 1890.00;
  LProd.Stock := 18;
  FProducts.Add(LProd);

  LProd.Sku := 'TEC-MEC';
  LProd.Name := 'Teclado Mecanico RGB';
  LProd.Price := 420.00;
  LProd.Stock := 35;
  FProducts.Add(LProd);

  LProd.Sku := 'MOU-PRO';
  LProd.Name := 'Mouse Wireless Pro';
  LProd.Price := 290.00;
  LProd.Stock := 40;
  FProducts.Add(LProd);

  LProd.Sku := 'SSD-1TB';
  LProd.Name := 'SSD NVMe 1TB';
  LProd.Price := 560.00;
  LProd.Stock := 25;
  FProducts.Add(LProd);

  LCust.Id := 1;
  LCust.Name := 'TechCorp Ltda';
  LCust.Document := '12.345.678/0001-90';
  LCust.CreditLimit := 50000.00;
  FCustomers.Add(LCust);

  LCust.Id := 2;
  LCust.Name := 'Comercio Alfa SA';
  LCust.Document := '98.765.432/0001-10';
  LCust.CreditLimit := 30000.00;
  FCustomers.Add(LCust);

  LCust.Id := 3;
  LCust.Name := 'Marina Silva ME';
  LCust.Document := '45.123.789/0001-55';
  LCust.CreditLimit := 15000.00;
  FCustomers.Add(LCust);

  FNextCustomerId := 4;

  LOrder.OrderId := 1001;
  LOrder.CustomerId := 1;
  LOrder.CustomerName := 'TechCorp Ltda';
  LOrder.Sku := 'NOTE-01';
  LOrder.Quantity := 1;
  LOrder.Total := 4850.00;
  LOrder.Status := 'CONFIRMED';
  LOrder.OrderDate := Date - 2;
  FOrders.Add(LOrder);

  LOrder.OrderId := 1002;
  LOrder.CustomerId := 2;
  LOrder.CustomerName := 'Comercio Alfa SA';
  LOrder.Sku := 'MON-27';
  LOrder.Quantity := 2;
  LOrder.Total := 3780.00;
  LOrder.Status := 'CONFIRMED';
  LOrder.OrderDate := Date;
  FOrders.Add(LOrder);

  FNextOrderId := 1003;
end;

procedure TErpVisualForm.SetupMcpComponents;
var
  LRes: TAefosMCPResourceItem;
  LGuard: TAefosMCPGuardItem;
begin
  FMCPServer := TAefosMCPServer.Create(nil);
  FMCPServer.ServerName := 'Aefos-ERP-Visual-Demo';
  FMCPServer.ServerVersion := '1.0.0';
  FMCPServer.Host := '127.0.0.1';
  FMCPServer.Port := 8088;
  FMCPServer.EndpointPath := '/mcp';
  FMCPServer.MarshalToMainThread := True;
  FMCPServer.PermissionPolicy := mppAskOnDestructive;
  FMCPServer.OnAudit := HandleMcpAudit;
  FMCPServer.OnRequestPermission := HandleRequestPermission;

  FToolSet := TAefosMCPToolSet.Create(nil);
  FToolSet.Server := FMCPServer;

  // Fluent registration with typed parameters, risk levels and execution handlers
  FToolSet.Fluent
    .Add('list_products', 'List all ERP products with SKU, name, price, and stock')
      .Risk(mrlReadOnly)
      .Execute(ToolListProducts)
    .Add('get_stock', 'Get product details and current stock for a SKU')
      .Param('sku', 'Product SKU code (e.g. NOTE-01)').AsString.Required
      .Risk(mrlReadOnly)
      .Execute(ToolGetStock)
    .Add('update_stock', 'Adjust product stock by a signed integer delta')
      .Param('sku', 'Product SKU code').AsString.Required
      .Param('delta', 'Stock adjustment delta (positive or negative)').AsInteger.Required
      .Risk(mrlWrite)
      .Execute(ToolUpdateStock)
    .Add('list_customers', 'List all registered ERP customers')
      .Risk(mrlReadOnly)
      .Execute(ToolListCustomers)
    .Add('create_customer', 'Create a new ERP customer')
      .Param('name', 'Customer legal or trade name').AsString.Required
      .Param('document', 'Tax ID / CNPJ / CPF document').AsString.Required
      .Param('credit_limit', 'Approved credit limit').AsFloat.Required
      .Risk(mrlWrite)
      .Execute(ToolCreateCustomer)
    .Add('list_orders', 'List all ERP sales orders')
      .Risk(mrlReadOnly)
      .Execute(ToolListOrders)
    .Add('create_order', 'Create a sales order, validating customer & stock and deducting inventory')
      .Param('customer_id', 'Customer numeric ID').AsInteger.Required
      .Param('sku', 'Product SKU code').AsString.Required
      .Param('quantity', 'Order quantity (must be > 0)').AsInteger.Required
      .Risk(mrlWrite)
      .Execute(ToolCreateOrder)
    .Add('cancel_order', 'Cancel a confirmed order and restore product stock')
      .Param('order_id', 'Order number to cancel').AsInteger.Required
      .Risk(mrlDestructive)
      .Execute(ToolCancelOrder)
    .Add('list_orders_since', 'List sales orders placed on or after a specified date')
      .Param('since', 'Filter date in ISO format (YYYY-MM-DD)').AsDate.Required
      .Risk(mrlReadOnly)
      .Execute(ToolListOrdersSince);

  FToolSet.SyncTools;

  FResourceSet := TAefosMCPResourceSet.Create(nil);
  FResourceSet.Server := FMCPServer;
  LRes := FResourceSet.Resources.Add;
  LRes.Uri := 'erp://summary';
  LRes.Name := 'ERP Summary';
  LRes.Description := 'Live counts of products, customers, orders, and revenue';
  LRes.MimeType := 'application/json';
  LRes.OnRead := HandleReadSummaryResource;
  FResourceSet.SyncResources;

  FGuardSet := TAefosMCPGuardSet.Create(nil);
  FGuardSet.Server := FMCPServer;

  LGuard := FGuardSet.Guards.Add;
  LGuard.Name := 'require_stock_before_order';
  LGuard.TargetTool := 'create_order';
  LGuard.GuardKind := mgkRequirePriorTool;
  LGuard.RequiredPriorTool := 'get_stock';
  LGuard.Instruction := 'Check product stock via get_stock before creating an order.';
  LGuard.RecoveryHint := 'Call get_stock for the product SKU first, then retry create_order.';

  LGuard := FGuardSet.Guards.Add;
  LGuard.Name := 'block_create_customer_in_edit';
  LGuard.TargetTool := 'create_customer';
  LGuard.GuardKind := mgkCustom;
  LGuard.Instruction := 'Cannot create a new customer while another customer record is being edited.';
  LGuard.OnCheck := HandleCheckCustomerEditGuard;

  FGuardSet.SyncGuards;
end;

procedure TErpVisualForm.SetupAiComponents;
var
  LUserProfile: string;
  LAgyPath: string;
begin
  // 1. Instantiate the three provider links
  FOllamaLink := TAefosAIOllamaLink.Create(Self);
  FOllamaLink.BaseUrl := 'http://127.0.0.1:11434';
  FOllamaLink.DefaultModel := 'llama3.2';

  FOpenAILink := TAefosAIOpenAILink.Create(Self);
  FOpenAILink.BaseUrl := 'https://api.openai.com/v1';
  FOpenAILink.DefaultModel := 'gpt-4o-mini';
  FOpenAILink.ApiKey := GetEnvironmentVariable('OPENAI_API_KEY');

  FACPLink := TAefosAIACPLink.Create(Self);
  LUserProfile := GetEnvironmentVariable('USERPROFILE');
  LAgyPath := LUserProfile + '\.gemini\bin\agy.exe';
  if FileExists(LAgyPath) then
    FACPLink.ExecutablePath := LAgyPath
  else
    FACPLink.ExecutablePath := 'agy.exe';
  FACPLink.Arguments := 'acp';
  FACPLink.PassMcpEnv := True;

  // 2. Instantiate AI Connection with local MCP server injection
  FAIConn := TAefosAIConnection.Create(Self);
  FAIConn.MCPServer := FMCPServer;
  FAIConn.KeepHistory := True;
  FAIConn.SynchronizeEvents := True;
  FAIConn.SystemPrompt :=
    'You are an intelligent assistant embedded inside the ERP system. ' +
    'You can query products, stock, customers, and orders using your available ERP tools. ' +
    'Provide concise, accurate and helpful business answers.';

  FAIConn.OnChunk := HandleAIChunk;
  FAIConn.OnDone := HandleAIDone;
  FAIConn.OnError := HandleAIError;

  // Default provider: Ollama
  FAIConn.ProviderLink := FOllamaLink;
  FAIConn.Model := FOllamaLink.DefaultModel;
end;

procedure TErpVisualForm.CreateChatUI;
var
  LProviderLabel: TLabel;
  LPromptLabel: TLabel;
  LResponseLabel: TLabel;
begin
  // 1. Right GroupBox container
  FChatGroup := TGroupBox.Create(Self);
  FChatGroup.Parent := Self;
  FChatGroup.Caption := ' Ask the AI about this ERP ';
  FChatGroup.Width := 360;
  FChatGroup.Align := alRight;
  FChatGroup.BringToFront;

  // 2. Provider ComboBox (read-only)
  LProviderLabel := TLabel.Create(Self);
  LProviderLabel.Parent := FChatGroup;
  LProviderLabel.Left := 12;
  LProviderLabel.Top := 22;
  LProviderLabel.Caption := 'AI Provider:';

  FProviderCombo := TComboBox.Create(Self);
  FProviderCombo.Parent := FChatGroup;
  FProviderCombo.Left := 12;
  FProviderCombo.Top := 40;
  FProviderCombo.Width := 334;
  FProviderCombo.Height := 24;
  FProviderCombo.Style := csDropDownList;
  FProviderCombo.Items.Add('Ollama');
  FProviderCombo.Items.Add('OpenAI');
  FProviderCombo.Items.Add('ACP (agy.exe)');
  FProviderCombo.ItemIndex := 0;
  FProviderCombo.Anchors := [akLeft, akTop, akRight];
  FProviderCombo.OnChange := ProviderComboChange;

  // 3. Question Memo
  LPromptLabel := TLabel.Create(Self);
  LPromptLabel.Parent := FChatGroup;
  LPromptLabel.Left := 12;
  LPromptLabel.Top := 72;
  LPromptLabel.Caption := 'Question / Prompt:';

  FPromptMemo := TMemo.Create(Self);
  FPromptMemo.Parent := FChatGroup;
  FPromptMemo.Left := 12;
  FPromptMemo.Top := 90;
  FPromptMemo.Width := 334;
  FPromptMemo.Height := 50;
  FPromptMemo.Lines.Text := 'How many products are in stock? List them with prices.';
  FPromptMemo.ScrollBars := ssVertical;
  FPromptMemo.Anchors := [akLeft, akTop, akRight];

  // 4. File Attachment Button & Label
  FAttachBtn := TButton.Create(Self);
  FAttachBtn.Parent := FChatGroup;
  FAttachBtn.Left := 12;
  FAttachBtn.Top := 148;
  FAttachBtn.Width := 80;
  FAttachBtn.Height := 26;
  FAttachBtn.Caption := 'Attach...';
  FAttachBtn.OnClick := AttachBtnClick;

  FAttachLabel := TLabel.Create(Self);
  FAttachLabel.Parent := FChatGroup;
  FAttachLabel.Left := 98;
  FAttachLabel.Top := 153;
  FAttachLabel.Width := 248;
  FAttachLabel.Height := 17;
  FAttachLabel.Caption := 'no attachment';
  FAttachLabel.Font.Color := clGrayText;
  FAttachLabel.ShowHint := True;
  FAttachLabel.Anchors := [akLeft, akTop, akRight];

  // 5. Ask Button
  FAskBtn := TButton.Create(Self);
  FAskBtn.Parent := FChatGroup;
  FAskBtn.Left := 12;
  FAskBtn.Top := 182;
  FAskBtn.Width := 100;
  FAskBtn.Height := 28;
  FAskBtn.Caption := 'Ask';
  FAskBtn.Font.Style := [fsBold];
  FAskBtn.OnClick := AskBtnClick;

  // 6. Response Memo (streaming, read-only Consolas)
  LResponseLabel := TLabel.Create(Self);
  LResponseLabel.Parent := FChatGroup;
  LResponseLabel.Left := 12;
  LResponseLabel.Top := 218;
  LResponseLabel.Caption := 'Response (Streaming):';

  FResponseMemo := TMemo.Create(Self);
  FResponseMemo.Parent := FChatGroup;
  FResponseMemo.Left := 12;
  FResponseMemo.Top := 236;
  FResponseMemo.Width := 334;
  FResponseMemo.Height := FChatGroup.ClientHeight - 248;
  FResponseMemo.Font.Name := 'Consolas';
  FResponseMemo.Font.Size := 9;
  FResponseMemo.ReadOnly := True;
  FResponseMemo.ScrollBars := ssVertical;
  FResponseMemo.WordWrap := True;
  FResponseMemo.Anchors := [akLeft, akTop, akRight, akBottom];
  FResponseMemo.Lines.Text := 'AI responses will stream here in real time...';
end;

procedure TErpVisualForm.ProviderComboChange(Sender: TObject);
begin
  if not Assigned(FAIConn) then
    Exit;

  try
    FAIConn.Cancel;
  except
    // Suppress
  end;

  case FProviderCombo.ItemIndex of
    0:
      begin
        FAIConn.ProviderLink := FOllamaLink;
        FAIConn.Model := FOllamaLink.DefaultModel;
      end;
    1:
      begin
        FAIConn.ProviderLink := FOpenAILink;
        FAIConn.Model := FOpenAILink.DefaultModel;
      end;
    2:
      begin
        FAIConn.ProviderLink := FACPLink;
        FAIConn.Model := '';
      end;
  end;

  AppendLogLine(Format('[%s] Switched AI provider to: %s',
    [FormatDateTime('hh:nn:ss', Now), FProviderCombo.Text]));
end;

procedure TErpVisualForm.AttachBtnClick(Sender: TObject);
begin
  if not Assigned(FAttachDialog) then
  begin
    FAttachDialog := TOpenDialog.Create(Self);
    FAttachDialog.Title := 'Select file to attach to AI prompt';
    FAttachDialog.Filter :=
      'All Supported Files|*.png;*.jpg;*.jpeg;*.webp;*.bmp;*.pdf;*.txt;*.json;*.csv;*.*|' +
      'Images (*.png;*.jpg;*.jpeg;*.webp)|*.png;*.jpg;*.jpeg;*.webp;*.bmp|' +
      'Documents (*.pdf;*.txt;*.json;*.csv)|*.pdf;*.txt;*.json;*.csv;*.xml|' +
      'All Files (*.*)|*.*';
  end;

  if FAttachDialog.Execute then
  begin
    FAttachPath := FAttachDialog.FileName;
    FAttachLabel.Caption := ExtractFileName(FAttachPath);
    FAttachLabel.Hint := FAttachPath;
    FAttachLabel.Font.Color := clWindowText;
  end;
end;

function TErpVisualForm.IsImageFile(const APath: string): Boolean;
var
  LExt: string;
begin
  LExt := LowerCase(ExtractFileExt(APath));
  Result := (LExt = '.png') or (LExt = '.jpg') or (LExt = '.jpeg') or
    (LExt = '.webp') or (LExt = '.bmp') or (LExt = '.gif');
end;

procedure TErpVisualForm.AskBtnClick(Sender: TObject);
var
  LPrompt: string;
  LAsk: IAefosAIAskBuilder;
begin
  LPrompt := Trim(FPromptMemo.Text);
  if LPrompt = '' then
  begin
    FResponseMemo.Lines.Text := '[Info] Please type a question in the prompt box above.';
    Exit;
  end;

  // Graceful pre-check: warn without modal dialogs if the selected provider lacks prerequisites
  if (FProviderCombo.ItemIndex = 1) and (Trim(FOpenAILink.ApiKey) = '') then
  begin
    FResponseMemo.Lines.Text :=
      '[AI Warning] OpenAI API key is missing. Set OPENAI_API_KEY environment variable or switch to Ollama / ACP.';
    AppendLogLine(Format('[%s] [AI] OpenAI API key missing; request skipped',
      [FormatDateTime('hh:nn:ss', Now)]));
    Exit;
  end;

  if (FProviderCombo.ItemIndex = 2) and (not FileExists(FACPLink.ExecutablePath)) and
     (FACPLink.ExecutablePath <> 'agy.exe') then
  begin
    FResponseMemo.Lines.Text :=
      Format('[AI Warning] ACP executable not found: %s. Switch to Ollama or OpenAI.',
        [FACPLink.ExecutablePath]);
    AppendLogLine(Format('[%s] [AI] ACP executable missing: %s',
      [FormatDateTime('hh:nn:ss', Now), FACPLink.ExecutablePath]));
    Exit;
  end;

  FResponseMemo.Lines.Clear;
  FResponseMemo.Lines.Add('[AI] Sending request to ' + FProviderCombo.Text + '...');
  FAskBtn.Enabled := False;

  try
    LAsk := FAIConn.Ask(LPrompt);
    if FAttachPath <> '' then
    begin
      if IsImageFile(FAttachPath) then
        LAsk := LAsk.Image(FAttachPath)
      else
        LAsk := LAsk.File_(FAttachPath);
    end;
    LAsk.SendAsync;
  except
    on E: Exception do
    begin
      FAskBtn.Enabled := True;
      FResponseMemo.Lines.Text := Format('[AI Error] %s: %s', [FProviderCombo.Text, E.Message]);
      AppendLogLine(Format('[%s] [AI Error] %s',
        [FormatDateTime('hh:nn:ss', Now), E.Message]));
    end;
  end;
end;

procedure TErpVisualForm.HandleAIChunk(Sender: TObject; const AChunk: TAefosAIChunk);
begin
  if FClosing then
    Exit;

  // Clear initial status line upon first streaming chunk
  if FResponseMemo.Lines.Count = 1 then
  begin
    if Pos('[AI] Sending', FResponseMemo.Lines[0]) = 1 then
      FResponseMemo.Lines.Clear;
  end;

  FResponseMemo.SelStart := Length(FResponseMemo.Text);
  FResponseMemo.SelText := AChunk.Delta;
end;

procedure TErpVisualForm.HandleAIDone(Sender: TObject; const AFullText, ASessionId: string);
var
  LHistory: TArray<TAefosAIMessage>;
begin
  FAskBtn.Enabled := True;
  if FClosing then
    Exit;

  // Prove history guarantee: reading FAIConn.GetHistory INSIDE OnDone returns the completed turn
  if Assigned(FAIConn) then
  begin
    LHistory := FAIConn.GetHistory;
    AppendLogLine(Format(
      '[%s] [AI] turn complete; history now holds %d messages (read inside OnDone)',
      [FormatDateTime('hh:nn:ss', Now), Length(LHistory)]));
  end;
end;

procedure TErpVisualForm.HandleAIError(Sender: TObject; const AError: string);
begin
  FAskBtn.Enabled := True;
  if FClosing then
    Exit;

  FResponseMemo.Lines.Text := Format('[AI Error] %s', [AError]);
  AppendLogLine(Format('[%s] [AI Error] %s',
    [FormatDateTime('hh:nn:ss', Now), AError]));
end;

procedure TErpVisualForm.RefreshProductsGrid(const AHighlightSku: string);
var
  LIdx: Integer;
  LProd: TErpProduct;
  LItem: TListItem;
  LSelItem: TListItem;
begin
  LSelItem := nil;
  ProductsList.Items.BeginUpdate;
  try
    ProductsList.Items.Clear;
    for LIdx := 0 to FProducts.Count - 1 do
    begin
      LProd := FProducts[LIdx];
      LItem := ProductsList.Items.Add;
      LItem.Caption := LProd.Sku;
      LItem.SubItems.Add(LProd.Name);
      LItem.SubItems.Add(FormatFloat('#,##0.00', LProd.Price));
      LItem.SubItems.Add(IntToStr(LProd.Stock));
      if (AHighlightSku <> '') and SameText(LProd.Sku, AHighlightSku) then
        LSelItem := LItem;
    end;
  finally
    ProductsList.Items.EndUpdate;
  end;
  if Assigned(LSelItem) then
  begin
    LSelItem.Selected := True;
    LSelItem.Focused := True;
    LSelItem.MakeVisible(False);
  end;
end;

procedure TErpVisualForm.RefreshCustomersGrid(AHighlightId: Integer);
var
  LIdx: Integer;
  LCust: TErpCustomer;
  LItem: TListItem;
  LSelItem: TListItem;
begin
  LSelItem := nil;
  CustomersList.Items.BeginUpdate;
  try
    CustomersList.Items.Clear;
    for LIdx := 0 to FCustomers.Count - 1 do
    begin
      LCust := FCustomers[LIdx];
      LItem := CustomersList.Items.Add;
      LItem.Caption := IntToStr(LCust.Id);
      LItem.SubItems.Add(LCust.Name);
      LItem.SubItems.Add(LCust.Document);
      LItem.SubItems.Add(FormatFloat('#,##0.00', LCust.CreditLimit));
      if (AHighlightId > 0) and (LCust.Id = AHighlightId) then
        LSelItem := LItem;
    end;
  finally
    CustomersList.Items.EndUpdate;
  end;
  if Assigned(LSelItem) then
  begin
    LSelItem.Selected := True;
    LSelItem.Focused := True;
    LSelItem.MakeVisible(False);
  end;
end;

procedure TErpVisualForm.RefreshOrdersGrid(AHighlightOrderId: Integer);
var
  LIdx: Integer;
  LOrder: TErpOrder;
  LItem: TListItem;
  LSelItem: TListItem;
begin
  LSelItem := nil;
  OrdersList.Items.BeginUpdate;
  try
    OrdersList.Items.Clear;
    for LIdx := 0 to FOrders.Count - 1 do
    begin
      LOrder := FOrders[LIdx];
      LItem := OrdersList.Items.Add;
      LItem.Caption := IntToStr(LOrder.OrderId);
      LItem.SubItems.Add(LOrder.CustomerName);
      LItem.SubItems.Add(LOrder.Sku);
      LItem.SubItems.Add(IntToStr(LOrder.Quantity));
      LItem.SubItems.Add(FormatFloat('#,##0.00', LOrder.Total));
      LItem.SubItems.Add(LOrder.Status);
      LItem.SubItems.Add(FormatDateTime('yyyy-mm-dd', LOrder.OrderDate));
      if (AHighlightOrderId > 0) and (LOrder.OrderId = AHighlightOrderId) then
        LSelItem := LItem;
    end;
  finally
    OrdersList.Items.EndUpdate;
  end;
  if Assigned(LSelItem) then
  begin
    LSelItem.Selected := True;
    LSelItem.Focused := True;
    LSelItem.MakeVisible(False);
  end;
end;

procedure TErpVisualForm.HighlightOrdersSince(const ADate: TDateTime);
var
  LIdx: Integer;
  LFirstItem: TListItem;
begin
  LFirstItem := nil;
  OrdersList.Items.BeginUpdate;
  try
    for LIdx := 0 to OrdersList.Items.Count - 1 do
    begin
      if (LIdx < FOrders.Count) and (Trunc(FOrders[LIdx].OrderDate) >= Trunc(ADate)) then
      begin
        OrdersList.Items[LIdx].Selected := True;
        if not Assigned(LFirstItem) then
          LFirstItem := OrdersList.Items[LIdx];
      end
      else
        OrdersList.Items[LIdx].Selected := False;
    end;
  finally
    OrdersList.Items.EndUpdate;
  end;
  if Assigned(LFirstItem) then
  begin
    LFirstItem.Focused := True;
    LFirstItem.MakeVisible(False);
  end;
end;

procedure TErpVisualForm.UpdateServerStatusUI;
begin
  if Assigned(FMCPServer) and FMCPServer.Active then
  begin
    StatusLabel.Caption := Format('ONLINE: http://%s:%d%s',
      [FMCPServer.Host, FMCPServer.Port, FMCPServer.EndpointPath]);
    StatusLabel.Font.Color := $00107C10;
    ToggleBtn.Caption := 'Stop';
    PortEdit.Enabled := False;
  end
  else
  begin
    StatusLabel.Caption := 'STOPPED';
    StatusLabel.Font.Color := $002020CC;
    ToggleBtn.Caption := 'Start';
    PortEdit.Enabled := True;
  end;
end;

procedure TErpVisualForm.AppendLogLine(const ALine: string);
begin
  if FClosing then
    Exit;
  LogMemo.Lines.Add(ALine);
end;

procedure TErpVisualForm.StartServer;
var
  LPortNum: Integer;
begin
  if not Assigned(FMCPServer) then
    Exit;
  if FMCPServer.Active then
    Exit;

  LPortNum := StrToIntDef(Trim(PortEdit.Text), 8088);
  if (LPortNum <= 0) or (LPortNum > 65535) then
  begin
    AppendLogLine(Format('[%s] ERROR invalid port "%s"',
      [FormatDateTime('hh:nn:ss', Now), PortEdit.Text]));
    UpdateServerStatusUI;
    Exit;
  end;

  FMCPServer.Port := Word(LPortNum);
  try
    FMCPServer.Start;
    AppendLogLine(Format('[%s] MCP Server started at http://%s:%d%s',
      [FormatDateTime('hh:nn:ss', Now), FMCPServer.Host, FMCPServer.Port, FMCPServer.EndpointPath]));
  except
    on E: Exception do
      AppendLogLine(Format('[%s] Start failed: %s',
        [FormatDateTime('hh:nn:ss', Now), E.Message]));
  end;
  UpdateServerStatusUI;
end;

procedure TErpVisualForm.StopServer;
begin
  if Assigned(FMCPServer) and FMCPServer.Active then
  begin
    FMCPServer.Stop;
    if not FClosing then
      AppendLogLine(Format('[%s] MCP Server stopped', [FormatDateTime('hh:nn:ss', Now)]));
  end;
  if not FClosing then
    UpdateServerStatusUI;
end;

procedure TErpVisualForm.HandleCheckCustomerEditGuard(Sender: TObject;
  const AToolName: string; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPGuardResult);
begin
  if Assigned(InEditCheck) and InEditCheck.Checked then
    AResult := TAefosMCPGuardResult.Deny(
      'record-in-edit',
      'A customer record is currently open in edit mode.',
      'Wait for the user to finish editing the current customer, then retry.',
      '')
  else
    AResult := TAefosMCPGuardResult.Allow;
end;

procedure TErpVisualForm.HandleRequestPermission(Sender: TObject;
  const AToolName: string; ARiskLevel: TAefosMCPRiskLevel;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var ADecision: TAefosMCPPermissionDecision);
var
  LRiskText: string;
  LArgsText: string;
  LPromptText: string;
  LDlgRes: Integer;
  LDecisionText: string;
begin
  case ARiskLevel of
    mrlReadOnly:    LRiskText := 'ReadOnly';
    mrlWrite:       LRiskText := 'Write';
    mrlDestructive: LRiskText := 'Destructive';
    mrlAdmin:       LRiskText := 'Admin';
  else
    LRiskText := 'Unknown';
  end;

  if Assigned(AParams) then
    LArgsText := AParams.ToJSON
  else
    LArgsText := '{}';

  Application.BringToFront;
  BringToFront;

  LPromptText := Format(
    'An external AI agent is requesting permission to run an ERP tool:' + sLineBreak + sLineBreak +
    'Tool: %s' + sLineBreak +
    'Risk Level: %s' + sLineBreak +
    'Arguments: %s' + sLineBreak + sLineBreak +
    'Yes = Allow Once | Yes to All = Allow for Session | No = Deny',
    [AToolName, LRiskText, LArgsText]);

  LDlgRes := MessageDlg(LPromptText, mtConfirmation, [mbYes, mbAll, mbNo], 0);
  case LDlgRes of
    mrYes:
      begin
        ADecision := mpdAllowOnce;
        LDecisionText := 'ALLOW ONCE';
      end;
    mrAll:
      begin
        ADecision := mpdAllowSession;
        LDecisionText := 'ALLOW SESSION';
      end;
  else
    ADecision := mpdDeny;
    LDecisionText := 'DENY';
  end;

  AppendLogLine(Format('[%s] PERMISSION %s (%s) -> %s',
    [FormatDateTime('hh:nn:ss', Now), AToolName, LRiskText, LDecisionText]));
end;

procedure TErpVisualForm.HandleMcpAudit(Sender: TObject;
  const AEntry: TAefosMCPAuditEntry);
var
  LStatus: string;
  LCarrier: TAuditLogCarrier;
begin
  if FClosing then
    Exit;

  if AEntry.Success then
    LStatus := 'OK'
  else
    LStatus := 'ERR: ' + AEntry.ErrorMessage;

  LCarrier := TAuditLogCarrier.Create;
  try
    LCarrier.Form := Self;
    LCarrier.LogLine := Format('[%s] CALL %s (%dms) -> %s',
      [FormatDateTime('hh:nn:ss', Now), AEntry.ToolName, AEntry.DurationMs, LStatus]);
    if TThread.CurrentThread.ThreadID = MainThreadID then
      LCarrier.RunOnMainThread
    else
      TThread.Synchronize(nil, LCarrier.RunOnMainThread);
  finally
    LCarrier.Free;
  end;
end;

function TErpVisualForm.FindProductIndex(const ASku: string): Integer;
var
  LIdx: Integer;
begin
  Result := -1;
  for LIdx := 0 to FProducts.Count - 1 do
  begin
    if SameText(FProducts[LIdx].Sku, Trim(ASku)) then
      Exit(LIdx);
  end;
end;

function TErpVisualForm.FindCustomerIndex(AId: Integer): Integer;
var
  LIdx: Integer;
begin
  Result := -1;
  for LIdx := 0 to FCustomers.Count - 1 do
  begin
    if FCustomers[LIdx].Id = AId then
      Exit(LIdx);
  end;
end;

function TErpVisualForm.FindOrderIndex(AOrderId: Integer): Integer;
var
  LIdx: Integer;
begin
  Result := -1;
  for LIdx := 0 to FOrders.Count - 1 do
  begin
    if FOrders[LIdx].OrderId = AOrderId then
      Exit(LIdx);
  end;
end;

procedure TErpVisualForm.ToolListProducts(Sender: TObject;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var AResult: TAefosMCPToolResult);
var
  LRows: IAefosMCPJsonRowsBuilder;
  LIdx: Integer;
  LProd: TErpProduct;
begin
  LRows := TAefosMCPToolResult.Build.Rows('products');
  for LIdx := 0 to FProducts.Count - 1 do
  begin
    LProd := FProducts[LIdx];
    LRows.Row
      .Add('sku', LProd.Sku)
      .Add('name', LProd.Name)
      .Add('price', LProd.Price)
      .Add('stock', LProd.Stock)
    .EndRow;
  end;
  AResult := LRows.EndRows.Done;
end;

procedure TErpVisualForm.ToolGetStock(Sender: TObject;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var AResult: TAefosMCPToolResult);
var
  LSku: string;
  LIdx: Integer;
  LProd: TErpProduct;
begin
  LSku := AContext.AsString('sku');
  LIdx := FindProductIndex(LSku);
  if LIdx < 0 then
  begin
    AResult := TAefosMCPToolResult.Error(Format('Product SKU not found: %s', [LSku]));
    Exit;
  end;

  LProd := FProducts[LIdx];
  RefreshProductsGrid(LProd.Sku);

  AResult := TAefosMCPToolResult.Build
    .Add('sku', LProd.Sku)
    .Add('name', LProd.Name)
    .Add('price', LProd.Price)
    .Add('stock', LProd.Stock)
    .Done;
end;

procedure TErpVisualForm.ToolUpdateStock(Sender: TObject;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var AResult: TAefosMCPToolResult);
var
  LSku: string;
  LDelta: Integer;
  LIdx: Integer;
  LProd: TErpProduct;
begin
  LSku := AContext.AsString('sku');
  LDelta := AContext.AsInteger('delta');

  LIdx := FindProductIndex(LSku);
  if LIdx < 0 then
  begin
    AResult := TAefosMCPToolResult.Error(Format('Product SKU not found: %s', [LSku]));
    Exit;
  end;

  LProd := FProducts[LIdx];
  if LProd.Stock + LDelta < 0 then
  begin
    AResult := TAefosMCPToolResult.Error(Format(
      'Insufficient stock for %s: current=%d, delta=%d', [LProd.Sku, LProd.Stock, LDelta]));
    Exit;
  end;

  LProd.Stock := LProd.Stock + LDelta;
  FProducts[LIdx] := LProd;
  RefreshProductsGrid(LProd.Sku);

  AResult := TAefosMCPToolResult.Build
    .Add('sku', LProd.Sku)
    .Add('name', LProd.Name)
    .Add('price', LProd.Price)
    .Add('stock', LProd.Stock)
    .Done;
end;

procedure TErpVisualForm.ToolListCustomers(Sender: TObject;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var AResult: TAefosMCPToolResult);
var
  LRows: IAefosMCPJsonRowsBuilder;
  LIdx: Integer;
  LCust: TErpCustomer;
begin
  LRows := TAefosMCPToolResult.Build.Rows('customers');
  for LIdx := 0 to FCustomers.Count - 1 do
  begin
    LCust := FCustomers[LIdx];
    LRows.Row
      .Add('id', LCust.Id)
      .Add('name', LCust.Name)
      .Add('document', LCust.Document)
      .Add('credit_limit', LCust.CreditLimit)
    .EndRow;
  end;
  AResult := LRows.EndRows.Done;
end;

procedure TErpVisualForm.ToolCreateCustomer(Sender: TObject;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var AResult: TAefosMCPToolResult);
var
  LName: string;
  LDoc: string;
  LCredit: Double;
  LCust: TErpCustomer;
begin
  LName := Trim(AContext.AsString('name'));
  LDoc := Trim(AContext.AsString('document'));
  LCredit := AContext.AsFloat('credit_limit');

  if LName = '' then
  begin
    AResult := TAefosMCPToolResult.Error('Customer name cannot be empty');
    Exit;
  end;

  LCust.Id := FNextCustomerId;
  Inc(FNextCustomerId);
  LCust.Name := LName;
  LCust.Document := LDoc;
  LCust.CreditLimit := LCredit;
  FCustomers.Add(LCust);

  RefreshCustomersGrid(LCust.Id);

  AResult := TAefosMCPToolResult.Build
    .Add('id', LCust.Id)
    .Add('name', LCust.Name)
    .Add('document', LCust.Document)
    .Add('credit_limit', LCust.CreditLimit)
    .Done;
end;

procedure TErpVisualForm.ToolListOrders(Sender: TObject;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var AResult: TAefosMCPToolResult);
var
  LRows: IAefosMCPJsonRowsBuilder;
  LIdx: Integer;
  LOrder: TErpOrder;
begin
  LRows := TAefosMCPToolResult.Build.Rows('orders');
  for LIdx := 0 to FOrders.Count - 1 do
  begin
    LOrder := FOrders[LIdx];
    LRows.Row
      .Add('order_id', LOrder.OrderId)
      .Add('customer_id', LOrder.CustomerId)
      .Add('customer_name', LOrder.CustomerName)
      .Add('sku', LOrder.Sku)
      .Add('quantity', LOrder.Quantity)
      .Add('total', LOrder.Total)
      .Add('status', LOrder.Status)
      .AddDate('order_date', LOrder.OrderDate)
    .EndRow;
  end;
  AResult := LRows.EndRows.Done;
end;

procedure TErpVisualForm.ToolCreateOrder(Sender: TObject;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var AResult: TAefosMCPToolResult);
var
  LCustId: Integer;
  LSku: string;
  LQty: Integer;
  LCustIdx: Integer;
  LProdIdx: Integer;
  LCust: TErpCustomer;
  LProd: TErpProduct;
  LOrder: TErpOrder;
begin
  LCustId := AContext.AsInteger('customer_id');
  LSku := Trim(AContext.AsString('sku'));
  LQty := AContext.AsInteger('quantity');

  if LQty <= 0 then
  begin
    AResult := TAefosMCPToolResult.Error('Order quantity must be greater than zero');
    Exit;
  end;

  LCustIdx := FindCustomerIndex(LCustId);
  if LCustIdx < 0 then
  begin
    AResult := TAefosMCPToolResult.Error(Format('Customer ID not found: %d', [LCustId]));
    Exit;
  end;

  LProdIdx := FindProductIndex(LSku);
  if LProdIdx < 0 then
  begin
    AResult := TAefosMCPToolResult.Error(Format('Product SKU not found: %s', [LSku]));
    Exit;
  end;

  LCust := FCustomers[LCustIdx];
  LProd := FProducts[LProdIdx];

  if LProd.Stock < LQty then
  begin
    AResult := TAefosMCPToolResult.Error(Format(
      'Insufficient stock for %s: available=%d, requested=%d',
      [LProd.Sku, LProd.Stock, LQty]));
    Exit;
  end;

  LProd.Stock := LProd.Stock - LQty;
  FProducts[LProdIdx] := LProd;

  LOrder.OrderId := FNextOrderId;
  Inc(FNextOrderId);
  LOrder.CustomerId := LCust.Id;
  LOrder.CustomerName := LCust.Name;
  LOrder.Sku := LProd.Sku;
  LOrder.Quantity := LQty;
  LOrder.Total := LProd.Price * LQty;
  LOrder.Status := 'CONFIRMED';
  LOrder.OrderDate := Date;
  FOrders.Add(LOrder);

  RefreshProductsGrid(LProd.Sku);
  RefreshOrdersGrid(LOrder.OrderId);

  AResult := TAefosMCPToolResult.Build
    .Add('order_id', LOrder.OrderId)
    .Add('customer_id', LOrder.CustomerId)
    .Add('customer_name', LOrder.CustomerName)
    .Add('sku', LOrder.Sku)
    .Add('quantity', LOrder.Quantity)
    .Add('total', LOrder.Total)
    .Add('status', LOrder.Status)
    .AddDate('order_date', LOrder.OrderDate)
    .Done;
end;

procedure TErpVisualForm.ToolCancelOrder(Sender: TObject;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var AResult: TAefosMCPToolResult);
var
  LOrderId: Integer;
  LOrderIdx: Integer;
  LOrder: TErpOrder;
  LProdIdx: Integer;
  LProd: TErpProduct;
begin
  LOrderId := AContext.AsInteger('order_id');
  LOrderIdx := FindOrderIndex(LOrderId);
  if LOrderIdx < 0 then
  begin
    AResult := TAefosMCPToolResult.Error(Format('Order # not found: %d', [LOrderId]));
    Exit;
  end;

  LOrder := FOrders[LOrderIdx];
  if SameText(LOrder.Status, 'CANCELED') then
  begin
    AResult := TAefosMCPToolResult.Error(Format('Order #%d is already CANCELED', [LOrderId]));
    Exit;
  end;

  LOrder.Status := 'CANCELED';
  FOrders[LOrderIdx] := LOrder;

  LProdIdx := FindProductIndex(LOrder.Sku);
  if LProdIdx >= 0 then
  begin
    LProd := FProducts[LProdIdx];
    LProd.Stock := LProd.Stock + LOrder.Quantity;
    FProducts[LProdIdx] := LProd;
    RefreshProductsGrid(LProd.Sku);
  end;

  RefreshOrdersGrid(LOrder.OrderId);

  AResult := TAefosMCPToolResult.Build
    .Add('order_id', LOrder.OrderId)
    .Add('customer_id', LOrder.CustomerId)
    .Add('customer_name', LOrder.CustomerName)
    .Add('sku', LOrder.Sku)
    .Add('quantity', LOrder.Quantity)
    .Add('total', LOrder.Total)
    .Add('status', LOrder.Status)
    .AddDate('order_date', LOrder.OrderDate)
    .Done;
end;

procedure TErpVisualForm.ToolListOrdersSince(Sender: TObject;
  const AParams: TJSONObject; const AContext: IAefosMCPToolContext;
  var AResult: TAefosMCPToolResult);
var
  LSince: TDateTime;
  LRows: IAefosMCPJsonRowsBuilder;
  LIdx: Integer;
  LOrder: TErpOrder;
  LMatchCount: Integer;
begin
  LSince := AContext.AsDate('since');
  LMatchCount := 0;

  LRows := TAefosMCPToolResult.Build
    .AddDate('since', LSince)
    .Rows('orders');

  for LIdx := 0 to FOrders.Count - 1 do
  begin
    LOrder := FOrders[LIdx];
    if Trunc(LOrder.OrderDate) >= Trunc(LSince) then
    begin
      Inc(LMatchCount);
      LRows.Row
        .Add('order_id', LOrder.OrderId)
        .Add('customer_id', LOrder.CustomerId)
        .Add('customer_name', LOrder.CustomerName)
        .Add('sku', LOrder.Sku)
        .Add('quantity', LOrder.Quantity)
        .Add('total', LOrder.Total)
        .Add('status', LOrder.Status)
        .AddDate('order_date', LOrder.OrderDate)
      .EndRow;
    end;
  end;

  HighlightOrdersSince(LSince);

  AResult := LRows.EndRows
    .Add('match_count', LMatchCount)
    .Done;
end;

procedure TErpVisualForm.HandleReadSummaryResource(Sender: TObject;
  const AContext: IAefosMCPToolContext; var AContent: string);
var
  LIdx: Integer;
  LTotalStock: Integer;
  LActiveOrders: Integer;
  LRevenue: Double;
  LObj: TJSONObject;
begin
  LTotalStock := 0;
  for LIdx := 0 to FProducts.Count - 1 do
    Inc(LTotalStock, FProducts[LIdx].Stock);

  LActiveOrders := 0;
  LRevenue := 0.0;
  for LIdx := 0 to FOrders.Count - 1 do
  begin
    if not SameText(FOrders[LIdx].Status, 'CANCELED') then
    begin
      Inc(LActiveOrders);
      LRevenue := LRevenue + FOrders[LIdx].Total;
    end;
  end;

  LObj := TJSONObject.Create;
  try
    LObj.AddPair('total_products', TJSONNumber.Create(FProducts.Count));
    LObj.AddPair('total_stock_units', TJSONNumber.Create(LTotalStock));
    LObj.AddPair('total_customers', TJSONNumber.Create(FCustomers.Count));
    LObj.AddPair('total_orders', TJSONNumber.Create(FOrders.Count));
    LObj.AddPair('active_orders', TJSONNumber.Create(LActiveOrders));
    LObj.AddPair('active_revenue', TJSONNumber.Create(LRevenue));
    AContent := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

end.
