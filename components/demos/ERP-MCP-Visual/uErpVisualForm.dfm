object ErpVisualForm: TErpVisualForm
  Left = 0
  Top = 0
  Caption = 'Aefos ERP Demo - Live MCP Server'
  ClientHeight = 661
  ClientWidth = 1064
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poScreenCenter
  OnClose = FormClose
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  TextHeight = 15
  object TopPanel: TPanel
    Left = 0
    Top = 0
    Width = 1064
    Height = 84
    Align = alTop
    BevelOuter = bvNone
    Color = 16119544
    ParentBackground = False
    TabOrder = 0
    object StatusLabel: TLabel
      Left = 14
      Top = 14
      Width = 57
      Height = 17
      Caption = 'STOPPED'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -13
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object PortLabel: TLabel
      Left = 332
      Top = 15
      Width = 25
      Height = 15
      Caption = 'Port:'
    end
    object CallsLabel: TLabel
      Left = 802
      Top = 15
      Width = 74
      Height = 17
      Caption = 'MCP Calls: 0'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -13
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object PermLabel: TLabel
      Left = 14
      Top = 51
      Width = 98
      Height = 15
      Caption = 'Permission Policy:'
    end
    object PortEdit: TEdit
      Left = 366
      Top = 11
      Width = 56
      Height = 23
      TabOrder = 0
      Text = '8088'
    end
    object ToggleBtn: TButton
      Left = 430
      Top = 10
      Width = 76
      Height = 27
      Caption = 'Start'
      TabOrder = 1
      OnClick = StartStopBtnClick
    end
    object CopyConfigBtn: TButton
      Left = 516
      Top = 10
      Width = 124
      Height = 27
      Caption = 'Copy MCP Config'
      TabOrder = 2
      OnClick = CopyConfigBtnClick
    end
    object InstallAntigravityBtn: TButton
      Left = 648
      Top = 10
      Width = 132
      Height = 27
      Caption = 'Install Antigravity'
      TabOrder = 3
      OnClick = InstallAntigravityBtnClick
    end
    object PermCombo: TComboBox
      Left = 124
      Top = 47
      Width = 180
      Height = 23
      Style = csDropDownList
      ItemIndex = 1
      TabOrder = 4
      Text = 'Ask on Destructive'
      OnChange = PermComboChange
      Items.Strings = (
        'Allow All'
        'Ask on Destructive'
        'Ask on Write'
        'Ask All'
        'Read-Only Only')
    end
    object InEditCheck: TCheckBox
      Left = 332
      Top = 50
      Width = 210
      Height = 17
      Caption = 'Customer in Edit Mode'
      TabOrder = 5
    end
  end
  object LogGroup: TGroupBox
    Left = 0
    Top = 476
    Width = 1064
    Height = 185
    Align = alBottom
    Caption = ' Live MCP Activity Log '
    TabOrder = 1
    object LogMemo: TMemo
      AlignWithMargins = True
      Left = 5
      Top = 20
      Width = 1054
      Height = 160
      Align = alClient
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -12
      Font.Name = 'Consolas'
      Font.Style = []
      ParentFont = False
      ReadOnly = True
      ScrollBars = ssVertical
      TabOrder = 0
      WordWrap = False
    end
  end
  object GridContainer: TPanel
    Left = 0
    Top = 84
    Width = 1064
    Height = 392
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 2
    OnResize = FormResize
    object ProductsGroup: TGroupBox
      Left = 0
      Top = 0
      Width = 340
      Height = 392
      Align = alLeft
      Caption = ' Products '
      TabOrder = 0
      object ProductsList: TListView
        AlignWithMargins = True
        Left = 5
        Top = 20
        Width = 330
        Height = 367
        Align = alClient
        Columns = <
          item
            Caption = 'SKU'
            Width = 76
          end
          item
            Caption = 'Product'
            Width = 132
          end
          item
            Alignment = taRightJustify
            Caption = 'Price'
            Width = 72
          end
          item
            Alignment = taRightJustify
            Caption = 'Stock'
            Width = 48
          end>
        GridLines = True
        HideSelection = False
        ReadOnly = True
        RowSelect = True
        TabOrder = 0
        ViewStyle = vsReport
      end
    end
    object CustomersGroup: TGroupBox
      Left = 340
      Top = 0
      Width = 350
      Height = 392
      Align = alLeft
      Caption = ' Customers '
      TabOrder = 1
      object CustomersList: TListView
        AlignWithMargins = True
        Left = 5
        Top = 20
        Width = 340
        Height = 367
        Align = alClient
        Columns = <
          item
            Caption = 'ID'
            Width = 36
          end
          item
            Caption = 'Name'
            Width = 124
          end
          item
            Caption = 'Document'
            Width = 112
          end
          item
            Alignment = taRightJustify
            Caption = 'Credit Limit'
            Width = 74
          end>
        GridLines = True
        HideSelection = False
        ReadOnly = True
        RowSelect = True
        TabOrder = 0
        ViewStyle = vsReport
      end
    end
    object OrdersGroup: TGroupBox
      Left = 690
      Top = 0
      Width = 374
      Height = 392
      Align = alClient
      Caption = ' Orders '
      TabOrder = 2
      object OrdersList: TListView
        AlignWithMargins = True
        Left = 5
        Top = 20
        Width = 364
        Height = 367
        Align = alClient
        Columns = <
          item
            Caption = 'Order #'
            Width = 58
          end
          item
            Caption = 'Customer'
            Width = 98
          end
          item
            Caption = 'SKU'
            Width = 68
          end
          item
            Alignment = taRightJustify
            Caption = 'Qty'
            Width = 36
          end
          item
            Alignment = taRightJustify
            Caption = 'Total'
            Width = 70
          end
          item
            Caption = 'Status'
            Width = 78
          end>
        GridLines = True
        HideSelection = False
        ReadOnly = True
        RowSelect = True
        TabOrder = 0
        ViewStyle = vsReport
      end
    end
  end
end
