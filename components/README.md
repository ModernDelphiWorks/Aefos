# Aefos AI Components Suite

> **Suite nativa de componentes para Delphi e Lazarus/Free Pascal**  
> Servidor MCP (*Model Context Protocol*) embarcado dentro da sua aplicação ERP + Cliente de IA com arquitetura extensível inspirada no FireDAC (*ProviderLink*).

[![Delphi](https://img.shields.io/badge/Delphi-10%20Seattle%20..%2013-blue.svg)](https://www.embarcadero.com/products/delphi)
[![Lazarus/FPC](https://img.shields.io/badge/Lazarus-FPC%203.2.2+-brightgreen.svg)](https://www.lazarus-ide.org/)
[![MCP Protocol](https://img.shields.io/badge/MCP-2025--06--18-orange.svg)](https://modelcontextprotocol.io/)
[![Pure RTL](https://img.shields.io/badge/RTL-Zero%20VCL%20%2F%20ToolsAPI%20deps-purple.svg)]()

---

## Destaques da Suite

- 🚀 **Servidor MCP In-Process para ERPs**: Exponha métodos de faturamento, estoque e regras de negócio do seu ERP diretamente para IAs como Google Antigravity, Claude Code, Cursor e Codex CLI via HTTP Streamable (especificação oficial `2025-06-18`).
- 🛡️ **Guardiões e Níveis de Permissão (Regra #1 da Aefos)**: Toda ferramenta de mutação é sua própria guardiã. Suporte a níveis de risco (`mrlReadOnly`, `mrlWrite`, `mrlDestructive`, `mrlAdmin`), confirmação humana interativa (*Human-in-the-Loop*), limites de frequência (`RateLimit`), validação de ferramentas prévias (`RequirePriorTool`) e retorno de erro estruturado `-32004` com dica de recuperação (`recovery_hint`).
- 🧩 **Cliente de IA Estilo FireDAC**: `TAefosAIConnection` conectado a links desacoplados (`TAefosAIOllamaLink`, `TAefosAIOpenAILink`, `TAefosAIACPLink`), com suporte a chamadas assíncronas em thread de background, streaming em tempo real (`OnChunk`), histórico automático de sessão e injeção do servidor MCP local.
- ⚡ **Zero-Config Provisioning**: Configuração instantânea de clientes de IA (`mctAntigravity`, `mctClaudeCode`, `mctCursor`, `mctCodex`) via `TAefosMCPProvision`.
- 📦 **Pure RTL**: Sem qualquer dependência da IDE (`ToolsAPI`) ou de frameworks visuais (`VCL`/`FMX`) no runtime — funciona em serviços Windows, daemons, consoles e aplicações com interface gráfica.

---

## Estrutura do Diretório

```
d:\Ecossistema-Delphi\Aefos-AI\components\
├── docs/
│   └── MANUAL.md                    # Manual completo do desenvolvedor (arquitetura, APIs e tutoriais)
├── source/
│   ├── mcp/                         # Servidor MCP, Engine, Transporte HTTP, Guards, RTTI e Provisioning
│   ├── ai/                          # Cliente de IA, TAefosAIConnection e ProviderLinks (Ollama, OpenAI, ACP)
│   └── design/                      # Registro da paleta de componentes "Aefos AI"
├── package/
│   ├── Delphi/                      # Aefos.Components.dpk (Runtime) e dclAefosComponents.dpk (Designtime)
│   └── Lazarus/                     # AefosComponents.lpk (Runtime) e dclAefosComponents.lpk (Designtime)
├── demos/
│   ├── ERP-MCP/                     # Demo em modo Console (ErpMcpDemo.dpr) com RTTI e ToolSet
│   └── ERP-MCP-Visual/              # Demo visual VCL (ErpMcpVisualDemo.dpr) com Grids, Guards e HITL
├── tests/
│   └── AefosComponentsTests.dpr     # Suite com 22 testes unitários de ponta a ponta
└── README.md                        # Este documento
```

---

## Início Rápido — Servidor MCP via RTTI em 3 Linhas

```pascal
unit uMeuServicoERP;

interface

uses
  SysUtils, Classes, Aefos.Comp.MCP.Rtti, Aefos.Comp.MCP.Types, Aefos.Comp.MCP.Server;

type
  TErpServico = class
  public
    [MCPTool('consultar_cliente', 'Consulta dados e limite do cliente')]
    function ConsultarCliente(
      [MCPParam('id', 'ID numérico do cliente', True)] AId: Integer
    ): string;
  end;

implementation

function TErpServico.ConsultarCliente(AId: Integer): string;
begin
  Result := Format('{"id":%d,"nome":"Cliente Alpha Ltda","limite":50000.00}', [AId]);
end;

end.
```

No seu código de inicialização:

```pascal
var
  LServer: TAefosMCPServer;
  LServico: TErpServico;
begin
  LServer := TAefosMCPServer.Create(Self);
  LServico := TErpServico.Create;

  // 1. Inicia o servidor HTTP MCP na porta 8765
  LServer.Port := 8765;
  LServer.Active := True;

  // 2. Registra o objeto ERP via reflexão RTTI
  LServer.RegisterObject(LServico, 'erp_');

  // 3. Provisiona o Google Antigravity automaticamente
  LServer.InstallClientConfig(mctAntigravity, 'meu-erp');
end;
```

---

## Início Rápido — Cliente de IA (Ollama / OpenAI / ACP)

```pascal
var
  LConn: TAefosAIConnection;
  LLink: TAefosAIOllamaLink;
  LResposta: string;
begin
  LConn := TAefosAIConnection.Create(nil);
  LLink := TAefosAIOllamaLink.Create(nil);
  try
    LLink.BaseUrl := 'http://127.0.0.1:11434';
    LLink.DefaultModel := 'llama3.2';

    LConn.ProviderLink := LLink;
    LConn.Connect;

    LResposta := LConn.SendPrompt('Qual o status do pedido #1042?');
    ShowMessage(LResposta);
  finally
    LLink.Free;
    LConn.Free;
  end;
end;
```

---

## Pacotes de Instalação

### Delphi (10 Seattle até Delphi 13)

Abra os pacotes localizados em `package\Delphi\`:
1. Compile o runtime: `Aefos.Components.dpk`
2. Instale o pacote de design: `dclAefosComponents.dpk`

### Lazarus / Free Pascal (FPC 3.2.2+)

Abra os pacotes localizados em `package\Lazarus\`:
1. Compile o runtime: `AefosComponents.lpk`
2. Instale o pacote de design: `dclAefosComponents.lpk`

Após a instalação, a paleta **Aefos AI** estará disponível com os componentes `TAefosMCPServer`, `TAefosMCPToolSet`, `TAefosMCPResourceSet`, `TAefosMCPGuardSet`, `TAefosAIConnection`, `TAefosAIOllamaLink`, `TAefosAIOpenAILink` e `TAefosAIACPLink`.

---

## Demos e Testes

- **`demos\ERP-MCP\ErpMcpDemo.dpr`**: Demonstração de console leve ilustrando RTTI, `TAefosMCPToolSet`, recursos dinâmicos e modo `--serve`.
- **`demos\ERP-MCP-Visual\ErpMcpVisualDemo.dpr`**: Aplicação VCL completa com visualização em grid ao vivo de dados do ERP, interceptação de autorizações interativas (*Human-In-The-Loop*), guardiões de pré-requisito e bloqueio por estado de tela.
- **`tests\AefosComponentsTests.dpr`**: Suite com 22 baterias de testes automatizados cobrindo transporte HTTP, JSON-RPC 2.0, RTTI, ciclo de vida, guardiões, provedores de IA e concorrência.

### Compilação via Linha de Comando (Delphi)

```powershell
# Rodar os testes unitários
dcc32 -B -Q -NSSystem;Winapi;System.Win -E"tests" -I"..\source\compat;source\mcp;source\ai" -U"..\source\compat;source\mcp;source\ai" tests\AefosComponentsTests.dpr
.\tests\AefosComponentsTests.exe

# Rodar o demo ERP Console
dcc32 -B -Q -NSSystem;Winapi;System.Win -E"demos\ERP-MCP" -I"..\source\compat;source\mcp;source\ai" -U"..\source\compat;source\mcp;source\ai" demos\ERP-MCP\ErpMcpDemo.dpr
.\demos\ERP-MCP\ErpMcpDemo.exe --serve
```

---

## Documentação Completa

Para a referência técnica aprofundada, exemplos detalhados de código sem inline vars, arquitetura de threads e guia de criação de novos DriverLinks, consulte o documento oficial:

📖 **[Manual do Desenvolvedor Aefos Components](docs/MANUAL.md)**
