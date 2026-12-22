# Aefos AI Components Suite

> **Suite nativa de componentes para Delphi e Lazarus/Free Pascal**  
> Servidor MCP (*Model Context Protocol*) embarcado dentro da sua aplicação ERP + Cliente de IA com arquitetura extensível inspirada no FireDAC (*ProviderLink*).

[![Delphi](https://img.shields.io/badge/Delphi-10%20Seattle%20..%2013-blue.svg)](https://www.embarcadero.com/products/delphi)
[![Lazarus/FPC](https://img.shields.io/badge/Lazarus-FPC%203.2.2+-brightgreen.svg)](https://www.lazarus-ide.org/)
[![MCP Protocol](https://img.shields.io/badge/MCP-2025--06--18-orange.svg)](https://modelcontextprotocol.io/)
[![Pure RTL](https://img.shields.io/badge/RTL-Zero%20VCL%20%2F%20ToolsAPI%20deps-purple.svg)]()
[![Licença](https://img.shields.io/badge/licen%C3%A7a-GPL%20v3%20%2B%20exce%C3%A7%C3%A3o%20de%20incorpora%C3%A7%C3%A3o-lightgrey.svg)](#licença--você-pode-embarcar-esta-suite-em-produto-fechado)

---

## Destaques da Suite

- 🚀 **Servidor MCP In-Process para ERPs**: Exponha métodos de faturamento, estoque e regras de negócio do seu ERP diretamente para IAs como Google Antigravity, Claude Code, Cursor e Codex CLI via HTTP Streamable ou stdio (especificação oficial `2025-06-18`).
- 💬 **Prompts MCP Reutilizáveis (`TAefosMCPPromptSet`)**: Exponha comandos prontos com templates `{{arg}}` em passagem única, argumentos tipados e manipuladores `OnGet` ricos (texto, imagem, recursos embutidos e links).
- 🛡️ **Guardiões e Níveis de Permissão (Regra #1 da Aefos)**: Toda ferramenta de mutação é sua própria guardiã. Suporte a níveis de risco (`mrlReadOnly`, `mrlWrite`, `mrlDestructive`, `mrlAdmin`), confirmação humana interativa (*Human-in-the-Loop*), limites de frequência (`RateLimit`), validação de ferramentas prévias (`RequirePriorTool`) e retorno de erro estruturado `-32004` com dica de recuperação (`recovery_hint`).
- 🧩 **Cliente de IA Estilo FireDAC**: `TAefosAIConnection` conectado a links desacoplados (`TAefosAIOllamaLink`, `TAefosAIOpenAILink`, `TAefosAIACPLink`), com suporte a chamadas assíncronas em thread de background, streaming em tempo real (`OnChunk`), histórico automático de sessão e injeção do servidor MCP local.
- ⚡ **Zero-Config Provisioning**: Configuração instantânea de clientes de IA (`mctAntigravity`, `mctClaudeCode`, `mctCursor`, `mctCodex`) via `TAefosMCPProvision`.
- ⚖️ **Embarcável em produto fechado**: GPL v3 **com exceção de incorporação** — você pode incorporar, ajustar sem publicar a alteração, e distribuir o seu produto sob termos proprietários e comerciais. Detalhes em [Licença](#licença--você-pode-embarcar-esta-suite-em-produto-fechado).
- 📦 **Pure RTL**: Sem qualquer dependência da IDE (`ToolsAPI`) ou de frameworks visuais (`VCL`/`FMX`) no runtime — funciona em serviços Windows, daemons, consoles e aplicações com interface gráfica.

---

## Estrutura do Diretório

```
d:\Ecossistema-Delphi\Aefos-AI\components\
├── docs/
│   └── MANUAL.md                    # Manual completo do desenvolvedor (arquitetura, APIs e tutoriais)
├── source/
│   ├── mcp/                         # Servidor MCP, Engine, Transporte HTTP, Guards, API fluente e Provisioning
│   ├── ai/                          # Cliente de IA, TAefosAIConnection e ProviderLinks (Ollama, OpenAI, ACP)
│   └── design/                      # Registro da paleta de componentes "Aefos AI"
├── package/
│   ├── Delphi/                      # Aefos.Components.dpk (Runtime) e dclAefosComponents.dpk (Designtime)
│   └── Lazarus/                     # AefosComponents.lpk (Runtime) e dclAefosComponents.lpk (Designtime)
├── demos/
│   ├── ERP-MCP/                     # Demo em modo Console (ErpMcpDemo.dpr) com API fluente e ToolSet
│   └── ERP-MCP-Visual/              # Demo visual VCL (ErpMcpVisualDemo.dpr) com Grids, Guards e HITL
├── tests/
│   └── AefosComponentsTests.dpr     # Suite de testes unitários e de ponta a ponta
└── README.md                        # Este documento
```

---

## Início Rápido — Servidor MCP por Registro Fluente

A classe do ERP não carrega nenhum atributo: a ferramenta é descrita na linha em que é registrada, e o código é o mesmo em Delphi e em Lazarus.

```pascal
unit uMeuServicoERP;

interface

uses
  SysUtils, Classes, Aefos.Compat.Json, Aefos.Comp.MCP.Types;

type
  TErpServico = class
  public
    procedure ConsultarCliente(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
  end;

implementation

procedure TErpServico.ConsultarCliente(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LId: Integer;
begin
  LId := AContext.AsInteger('id');
  AResult := TAefosMCPToolResult.Text(
    Format('{"id":%d,"nome":"Cliente Alpha Ltda","limite":50000.00}', [LId]));
end;

end.
```

No seu formulário ou DataModule (`uses Aefos.Comp.MCP.Types, Aefos.Comp.MCP.Server, Aefos.Comp.MCP.ToolSet, Aefos.Comp.MCP.Fluent, Aefos.Comp.MCP.Provision, uMeuServicoERP`), com `FServico: TErpServico` declarado como campo — ele precisa viver enquanto o servidor estiver ativo:

```pascal
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
begin
  FServico := TErpServico.Create;
  LServer := TAefosMCPServer.Create(Self);
  LToolSet := TAefosMCPToolSet.Create(Self);
  LToolSet.Server := LServer;

  // 1. Registra a ferramenta
  LToolSet.Fluent
    .Add('erp_consultar_cliente', 'Consulta dados e limite do cliente')
      .Param('id', 'ID numérico do cliente').AsInteger.Required
      .Risk(mrlReadOnly)
      .Execute(FServico.ConsultarCliente);

  // 2. Inicia o servidor HTTP MCP na porta 8765
  LServer.Port := 8765;
  LServer.Active := True;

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

1. Compile antes o pacote runtime compartilhado em `packages\Delphi\Aefos.Compat.dpk` (ele contém `Aefos.Compat.Json` e `Aefos.Compat.JsonFormat`, compartilhados com o plugin para evitar conflito de unit duplicada na mesma IDE). Se você já compilou o grupo do plugin (`scripts\build-packages.ps1`), esse pacote já está pronto.
2. Em `package\Delphi\`, compile o runtime: `Aefos.Components.dpk`
3. Instale o pacote de design: `dclAefosComponents.dpk`

Via linha de comando (após `scripts\build-packages.ps1`): `pwsh -File scripts\build-components.ps1`

### Lazarus / Free Pascal (FPC 3.2.2+)

Abra os pacotes localizados em `package\Lazarus\`:
1. Compile o runtime: `AefosComponents.lpk`
2. Instale o pacote de design: `dclAefosComponents.lpk`

Após a instalação, a paleta **Aefos AI** estará disponível com os componentes `TAefosMCPServer`, `TAefosMCPToolSet`, `TAefosMCPResourceSet`, `TAefosMCPGuardSet`, `TAefosAIConnection`, `TAefosAIOllamaLink`, `TAefosAIOpenAILink` e `TAefosAIACPLink`.

---

## Demos e Testes

- **`demos\ERP-MCP\ErpMcpDemo.dpr`**: Demonstração de console leve ilustrando a API fluente, `TAefosMCPToolSet`, recursos dinâmicos e modo `--serve`.
- **`demos\ERP-MCP-Visual\ErpMcpVisualDemo.dpr`**: Aplicação VCL completa com visualização em grid ao vivo de dados do ERP, interceptação de autorizações interativas (*Human-In-The-Loop*), guardiões de pré-requisito e bloqueio por estado de tela.
- **`tests\AefosComponentsTests.dpr`**: Suite de testes automatizados cobrindo transporte HTTP, JSON-RPC 2.0, API fluente, ciclo de vida, guardiões, provedores de IA e concorrência.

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

---

## Licença — você PODE embarcar esta suite em produto fechado

A suite é **GPL v3**, como todo o Aefos AI — mas o `components/` tem uma
**exceção de incorporação** escrita justamente para o caso de uso dela. Veja a
seção 3 de [`ADDITIONAL-PERMISSIONS.md`](../ADDITIONAL-PERMISSIONS.md).

**O que você pode fazer, sem nenhuma obrigação de abrir o seu código:**

- ✅ Incorporar as units no seu aplicativo — ligando estática ou dinamicamente,
  compilando junto, ou **distribuindo o fonte delas dentro do fonte do seu
  produto**.
- ✅ **Ajustar as units do Aefos** para o que o seu produto precisa, **sem ter
  que publicar a alteração nem contribuir de volta**.
- ✅ Distribuir o produto resultante **sob os termos que você quiser, inclusive
  proprietários e comerciais**.

Um ERP, um PDV, um sistema de estoque, um sistema de clínica ou um pacote
contábil que embarca um servidor MCP para um agente operá-lo está **exatamente**
no caso que a exceção existe para atender. Nada do seu código vira GPL.

**O que a exceção não cobre:** usar estas units para construir um **produto
concorrente do próprio Aefos** — um assistente de IA, chat, terminal, ou um
servidor/cliente MCP vendido *como ferramenta de desenvolvimento*, ou um plugin
de IDE que faça isso. Construir isso **é permitido**, com outro nome inclusive,
mas aí vale a GPL v3 pura: o fonte do seu produto sai aberto, com os créditos.

**O único pedido, em qualquer caso** (seção 4): mantenha os avisos de copyright
nos arquivos, e cite o Aefos AI onde o seu produto já lista os componentes de
terceiros que usa — tela "sobre", arquivo `NOTICE`, ou a documentação, como você
preferir. Sem splash, sem selo na interface, sem menção no marketing.

> Includes the Aefos AI Components Suite — Copyright © 2026 Isaque de Souza
> Pinheiro — https://github.com/ModernDelphiWorks/Aefos

O nome **"Aefos AI"** e o logo não entram na licença do código — ver
[`TRADEMARK.md`](../TRADEMARK.md).
