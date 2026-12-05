program ErpMcpVisualDemo;

uses
  Vcl.Forms,
  uErpVisualForm in 'uErpVisualForm.pas' {ErpVisualForm};

begin
  ReportMemoryLeaksOnShutdown := True;
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.Title := 'Aefos ERP Demo - Live MCP Server';
  Application.CreateForm(TErpVisualForm, ErpVisualForm);
  ErpVisualForm.Show;
  Application.Run;
end.
