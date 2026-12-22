# Manual do Desenvolvedor — Aefos AI Components Suite

> **Suite de Componentes Nativos para Delphi e Lazarus/Free Pascal**  
> Servidor MCP (*Model Context Protocol*) Embarcado no ERP + Cliente de IA Estilo FireDAC (*ProviderLink*).  
> Pure RTL — Sem dependência de ToolsAPI ou VCL no runtime.

---

## Índice

1. [Visão Geral e Arquitetura](#1-visão-geral-e-arquitetura)
2. [Instalação e Uso](#2-instalação-e-uso)
   - [Assistente de Novo Projeto (File > New)](#assistente-de-novo-projeto-file--new)
3. [Início Rápido — Expondo um ERP via MCP em 3 Linhas (registro fluente)](#3-início-rápido--expondo-um-erp-via-mcp-em-3-linhas-registro-fluente)
4. [Lado Servidor MCP](#4-lado-servidor-mcp)
   - [TAefosMCPServer](#taefosmcpserver)
   - [Escopos por usuário](#escopos-por-usuário)
   - [Login com OAuth](#login-com-oauth)
   - [HTTPS](#https)
   - [IIS e Apache (WebBroker)](#iis-e-apache-webbroker)
   - [TAefosMCPToolSet](#taefosmcptoolset)
   - [Cache de resultado por ferramenta](#cache-de-resultado-por-ferramenta)
   - [Métricas de uso](#métricas-de-uso)
   - [TAefosMCPResourceSet](#taefosmcpresourceset)
   - [TAefosMCPPromptSet](#taefosmcppromptset)
   - [Registro Fluente (Aefos.Comp.MCP.Fluent)](#registro-fluente-aefoscompmcpfluent)
   - [Registro por Atributos (opcional, somente Delphi)](#registro-por-atributos-opcional-somente-delphi)
   - [Validação em Tempo de Registro](#validação-em-tempo-de-registro)
   - [Acessores Tipados do Contexto (IAefosMCPToolContext)](#acessores-tipados-do-contexto-iaefosmcptoolcontext)
   - [Construtor Fluente de Resultado (TAefosMCPJson)](#construtor-fluente-de-resultado-taefosmcpjson)
   - [Tipos de resposta](#tipos-de-resposta)
   - [MCP Apps (interface no chat)](#mcp-apps-interface-no-chat)
   - [Provisionamento Zero-Config (TAefosMCPProvision)](#provisionamento-zero-config-taefosmcpprovision)
5. [Guardiões e Níveis de Permissão (Regra #1 no ERP)](#5-guardiões-e-níveis-de-permissão-regra-1-no-erp)
   - [TAefosMCPGuardSet e IAefosMCPToolGuard](#taefosmcpguardset-e-iaefosmcptoolguard)
   - [Guardiões Prontos da Suite](#guardiões-prontos-da-suite)
   - [Níveis de Risco e Políticas de Permissão](#níveis-de-risco-e-políticas-de-permissão)
   - [Auto-Documentação e Erro Estruturado -32004](#auto-documentação-e-erro-estruturado--32004)
6. [Lado Cliente de IA (Estilo FireDAC)](#6-lado-cliente-de-ia-estilo-firedac)
   - [TAefosAIConnection](#taefosaiconnection)
   - [Camada de Conversa Fluente (IAefosAIAskBuilder)](#camada-de-conversa-fluente-iaefosaiaskbuilder)
   - [DriverLinks Prontos (Ollama, OpenAI, ACP)](#driverlinks-prontos-ollama-openai-acp)
   - [Conexão com Antigravity CLI via ACP (agy.exe acp)](#conexão-com-antigravity-cli-via-acp-agyexe-acp)
   - [Como Criar um Novo DriverLink (Herdando de TAefosAIProviderLink)](#como-criar-um-novo-driverlink-herdando-de-taefosaiproviderlink)
   - [Cliente MCP (TAefosMCPClient)](#cliente-mcp-taefosmcpclient)
7. [Demos e Testes Unitários](#7-demos-e-testes-unitários)
   - [ErpMcpDemo (Console)](#erpmcpdemo-console)
   - [ErpMcpVisualDemo (VCL)](#erpmcpvisualdemo-vcl)
   - [AefosComponentsTests (Suite com 42 Cenários)](#aefoscomponentstests-suite-com-42-cenários)
   - [Comandos de Compilação e Execução via Linha de Comando](#comandos-de-compilação-e-execução-via-linha-de-comando)
8. [Licença — Incorporação em Produtos Comerciais e Fechados](#8-licença--incorporação-em-produtos-comerciais-e-fechados)
   - [O que a exceção cobre (o "Components Runtime")](#81-o-que-a-exceção-cobre-o-components-runtime)
   - [O que você pode fazer](#82-o-que-você-pode-fazer)
   - [A única condição](#83-a-única-condição)
   - [Atribuição (seção 4 — a única obrigação)](#84-atribuição-seção-4--a-única-obrigação)
   - [O que a exceção não faz](#85-o-que-a-exceção-não-faz)

---

## 1. Visão Geral e Arquitetura

A **Aefos AI Components Suite** é uma biblioteca de componentes visuais e não-visuais projetada para conectar aplicações legadas e modernas em Object Pascal ao ecossistema de inteligência artificial de última geração.

A suite resolve dois desafios complementares no desenvolvimento Delphi e Lazarus:

```
┌────────────────────────────────────────────────────────────────────────┐
│                        ARQUITETURA AEFOS AI                            │
└────────────────────────────────────────────────────────────────────────┘

    [LLM / Assistente Externo]                   [LLM / Provedor de IA]
  (Antigravity, Claude, Cursor)                 (Ollama, OpenAI, ACP agy)
              │                                              ▲
   JSON-RPC   │ HTTP Streamable (2025-06-18)                 │ Streaming SSE / Stdio
              ▼                                              │
┌───────────────────────────┐                  ┌─────────────────────────┐
│     TAefosMCPServer       │                  │   TAefosAIConnection    │
│  (Servidor MCP Embarcado) │                  │  (Cliente IA FireDAC)   │
└─────────────┬─────────────┘                  └─────────────┬───────────┘
              │                                              │
     ┌────────┴────────┐                       ┌─────────────┴───────────┐
     ▼                 ▼                       ▼             ▼           ▼
TAefosMCPToolSet  TAefosMCPGuardSet         OllamaLink   OpenAILink   ACPLink
TAefosMCPResource
     │                 │
     ▼                 ▼
 ┌───────────────────────────────────────────────────────────────────────┐
 │                   LÓGICA DE NEGÓCIO DO ERP / BANCO                    │
 └───────────────────────────────────────────────────────────────────────┘
```

### Características Principais

1. **Servidor MCP Embarcado no ERP (In-Process)**:
   - Permite que o executável do seu ERP (VCL, FireMonkey, Console ou Windows Service) aja como um servidor MCP oficial (*Model Context Protocol*, especificação `2025-06-18`).
   - LLMs externas (Google Antigravity, Claude Code, Cursor, Codex CLI) podem invocar ferramentas de negócio, consultar tabelas e ler recursos do ERP em tempo de execução via HTTP Streamable com total segurança.

2. **Cliente de IA com Arquitetura FireDAC (ProviderLink)**:
   - Inspirado no desacoplamento consagrado do FireDAC (`TFDConnection` + `TFDPhys*DriverLink`), a suite fornece o componente `TAefosAIConnection` acoplável a qualquer `TAefosAIProviderLink` (`TAefosAIOllamaLink`, `TAefosAIOpenAILink`, `TAefosAIACPLink`).
   - Permite alternar de um LLM local rodando em Ollama para a OpenAI ou um agente autônomo ACP apenas trocando o componente de Link no Form/DataModule.

3. **Pure RTL (Zero Dependências de UI ou IDE)**:
   - O núcleo em runtime (`source\mcp\` e `source\ai\`) utiliza exclusivamente a RTL pura do Object Pascal (`SysUtils`, `Classes`, `SyncObjs`, `Generics.Collections`).
   - Não depende da Open Tools API (`ToolsAPI`), permitindo distribuição livre e legal com seu ERP compilado.
   - Não depende de `Vcl.Forms` nem `FMX.Forms`, funcionando perfeitamente em serviços de segundo plano, daemons e aplicações console.

4. **Compatibilidade Multiplataforma e Multiversão (Medida em Testes Automatizados)**:
   - **Delphi**: provado em **Delphi 13**, Win32, com **716/716 asserções**. O código
     usa apenas RTL e nenhuma sintaxe posterior ao **10 Seattle** (sem atributos
     personalizados, sem declaração de variável inline), então Seattle é o piso
     pretendido — mas isso **não foi medido** em versão anterior ao 13.
   - **Lazarus / Free Pascal**: FPC 3.2.2 ou superior (`$mode delphiunicode`). A suíte executa com **685/685 asserções** aprovadas tanto no FPC i386 quanto no x86_64.
   - **Transparência de Cobertura**: 31 asserções da suíte Delphi ainda não rodam no FPC (716 vs 685) devido a testes específicos de transporte que dependem de `System.Net.HttpClient` e particularidades exclusivas da RTL Windows/Delphi.

---

## 2. Instalação e Uso

Você pode utilizar a suite de duas formas: incluindo diretamente no Search Path do seu projeto ou instalando os pacotes na paleta da IDE.

### 2.1 Uso Direto via Search Path (Sem Instalação)

Ideal para integração rápida em pipelines de CI/CD ou quando você não deseja modificar a IDE do Delphi/Lazarus. Adicione os seguintes diretórios ao **Search Path** do seu projeto:

```
<Aefos-AI>\source\compat
<Aefos-AI>\components\source\mcp
<Aefos-AI>\components\source\ai
```

Basta declarar as units necessárias no `uses` e instanciar os componentes em código (runtime).

### 2.2 Pacotes Delphi (Win32 e Win64)

> **Forma mais fácil:** marque a opção opcional **Instalar componentes Aefos** no instalador do Aefos (`Aefos-Setup-<ver>.exe`). Ele instala as BPLs dos componentes na paleta da IDE (Win32), copia os fontes necessários para `{app}\sdk`, adiciona os diretórios ao *Library Search Path* (Win32 e Win64) e preenche a pasta padrão do assistente *MCP Server Project*.

O pacote runtime dos componentes compartilha as units de compatibilidade JSON com o plugin através do pacote `Aefos.Compat.dpk` (localizado em `packages\Delphi\`):

1. **`Aefos.Compat.dpk` (Runtime compartilhado, compilar primeiro)**:
   - Contém `Aefos.Compat.Json` e `Aefos.Compat.JsonFormat` para que o plugin e os componentes possam coexistir na mesma IDE Delphi sem conflito de unit duplicada.
   - Requer apenas `rtl`. (Já é compilado automaticamente por `scripts\build-packages.ps1`.)

Os pacotes da suite estão localizados em `components\package\Delphi\`:

2. **`Aefos.Components.dpk` (Runtime)**:
   - Contém a engine MCP, transporte HTTP, registro fluente de tools, gerenciador de guardiões e o cliente de IA com todos os links.
   - Requer `rtl`, `dbrtl` e `Aefos.Compat`.
   - Adicione este pacote (junto com `Aefos.Compat`) ao grupo de projetos do seu sistema.
3. **`dclAefosComponents.dpk` (Designtime)**:
   - Requer `rtl`, `vcl`, `designide` e `Aefos.Components`.
   - Registra todos os componentes na paleta da IDE na categoria **`Aefos AI`**.
   - Para instalar: Abra o pacote no Delphi, clique com o botão direito no Project Manager e selecione **Install**. Se preferir compilar pela linha de comando (`scripts\build-packages.ps1` e depois `scripts\build-components.ps1`), registre o `dclAefosComponents` gerado em **Component > Install Packages > Add**: o script não o registra.

### Assistente de Novo Projeto (File > New)

Disponível **somente no Delphi** (via `dclAefosComponents.dpk`), em **File > New > Other > Aefos AI > MCP Server Project**. O diálogo faz seis perguntas:

1. **Tipo de projeto**: Console, Windows Service, ISAPI DLL para IIS ou DataModule adicionado ao projeto aberto.
2. **Transporte**: HTTP (`Host` padrão `127.0.0.1` e `Port` padrão `8765`) ou `stdio` (somente Console; Service e DataModule usam HTTP; ISAPI usa modo hospedado).
3. **Token de acesso**: gerado com 32 bytes aleatórios (`BCryptGenRandom`) em 64 caracteres hexadecimais, com botão **New**.
4. **Ferramenta de exemplo (`hello`)**: **Fluent** (padrão) ou **Attributes** (unit separada com `Aefos.Comp.MCP.Attributes`).
5. **Nome e pasta do projeto**: identificador Pascal válido e pasta vazia ou nova (omitidos ao adicionar DataModule ao projeto atual).
6. **Pasta do Aefos**: diretório raiz contendo `components` e `source` (memorizado em `HKCU\Software\Aefos\Wizard`).

O assistente gera um `TDataModule` com `TAefosMCPServer` e `TAefosMCPToolSet` ligados no `.dfm`, lê a variável de ambiente `AEFOS_MCP_TOKEN` com fallback para o token gerado, cria a ferramenta `hello`, gera o `.dpr`/serviço/módulo Web correspondente e adiciona os diretórios necessários ao `DCC_UnitSearchPath` do projeto.

### 2.3 Pacotes Lazarus / Free Pascal

Os pacotes estão localizados em `components\package\Lazarus\`:

1. **`AefosComponents.lpk` (Runtime)**: Pacote em tempo de execução para Lazarus/FPC compilado em modo `Delphi`.
2. **`dclAefosComponents.lpk` (Designtime)**: Pacote de design que registra a paleta **`Aefos AI`** na barra de componentes do Lazarus.
   - Para instalar: No menu do Lazarus, acesse *Package -> Open Package File (.lpk)*, selecione `dclAefosComponents.lpk` e clique em *Use -> Install*.

### Componentes Registrados na Paleta "Aefos AI"

| Componente | Tipo | Descrição |
|---|---|---|
| `TAefosMCPServer` | Não-visual | Servidor HTTP MCP embutido com engine JSON-RPC 2.0 |
| `TAefosMCPToolSet` | Não-visual | Coleção declarativa de ferramentas e parâmetros |
| `TAefosMCPResourceSet` | Não-visual | Provedor de recursos estáticos ou dinâmicos (`URI`) |
| `TAefosMCPPromptSet` | Não-visual | Coleção declarativa e fluente de prompts MCP (`prompts/list`, `prompts/get`) |
| `TAefosMCPGuardSet` | Não-visual | Gerenciador de guardiões de segurança e pré-condições |
| `TAefosMCPClient` | Não-visual | Cliente MCP nativo (HTTP Streamable e stdio) para consumir servidores MCP externos |
| `TAefosAIConnection` | Não-visual | Cliente de comunicação e orquestração de LLMs |
| `TAefosAIOllamaLink` | Não-visual | DriverLink para instâncias locais do Ollama |
| `TAefosAIOpenAILink` | Não-visual | DriverLink para APIs REST da OpenAI (ou compatíveis) |
| `TAefosAIACPLink` | Não-visual | DriverLink para processos ACP (*Agent Client Protocol*) |

---

## 3. Início Rápido — Expondo um ERP via MCP em 3 Linhas (registro fluente)

Com a API fluente da suite (`Aefos.Comp.MCP.Fluent`), qualquer serviço de negócio do seu ERP é exposto para agentes inteligentes através de encadeamento tipado e seguro em código, sem dependência de RTTI e 100% compatível entre Delphi e Lazarus/FPC:

```pascal
unit uMinhaRegraERP;

interface

uses
  SysUtils,
  Classes,
  Aefos.Compat.Json,
  Aefos.Comp.MCP.Types;

type
  TErpFaturamento = class
  public
    procedure ConsultarCliente(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
    procedure EmitirPedido(Sender: TObject; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
  end;

implementation

procedure TErpFaturamento.ConsultarCliente(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LClienteId: Integer;
begin
  // Leitura com tipagem estrita do contexto (levanta -32602 se faltar ou tipo inválido)
  LClienteId := AContext.AsInteger('id_cliente');

  AResult := TAefosMCPToolResult.Text(
    Format('{"id":%d,"nome":"Indústria Alpha Ltda","limite":150000.00}', [LClienteId]));
end;

procedure TErpFaturamento.EmitirPedido(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LClienteId: Integer;
  LSku: string;
  LQuantidade: Integer;
begin
  LClienteId := AContext.AsInteger('id_cliente');
  LSku := AContext.AsString('sku');
  LQuantidade := AContext.AsInteger('quantidade');

  if LQuantidade <= 0 then
  begin
    AResult := TAefosMCPToolResult.Error('A quantidade deve ser maior que zero.');
    Exit;
  end;

  AResult := TAefosMCPToolResult.Text(
    Format('Pedido emitido com sucesso para o cliente %d: %d un de %s.', [LClienteId, LQuantidade, LSku]));
end;

end.
```

No seu `FormCreate`, DataModule ou Console, inicialize o servidor e registre as ferramentas de forma fluente:

```pascal
var
  LServer: TAefosMCPServer;
  LToolSet: TAefosMCPToolSet;
  LFaturamento: TErpFaturamento;
begin
  LServer := TAefosMCPServer.Create(Self);
  LToolSet := TAefosMCPToolSet.Create(Self);
  LFaturamento := TErpFaturamento.Create;

  // 1. Configura a porta e associa os componentes
  LServer.Port := 8765;
  LToolSet.Server := LServer;

  // 2. Registra as ferramentas via API fluente encadeada
  LToolSet.Fluent
    .Add('consultar_cliente', 'Consulta dados e limite de crédito por ID')
      .Param('id_cliente', 'Código numérico do cliente').AsInteger.Required
      .Risk(mrlReadOnly)
      .Execute(LFaturamento.ConsultarCliente)
    .Add('emitir_pedido', 'Gera um pedido de venda no faturamento')
      .Param('id_cliente', 'Código do cliente').AsInteger.Required
      .Param('sku', 'Código do produto').AsString.Required
      .Param('quantidade', 'Quantidade solicitada').AsInteger.Required
      .Risk(mrlWrite)
      .Execute(LFaturamento.EmitirPedido);

  // 3. Ativa o servidor e provisiona o cliente de IA
  LServer.Active := True;
  LServer.InstallClientConfig(mctAntigravity, 'meu-erp');
end;
```

A partir deste instante, o agente AI reconhece e invoca `consultar_cliente` e `emitir_pedido`.

---

## 4. Lado Servidor MCP

O lado servidor MCP transforma sua aplicação compilada em um endpoint padronizado capaz de negociar recursos, esquemas de entrada e chamadas de funções com inteligências artificiais.

### TAefosMCPServer

Componente central do servidor. Gerencia o transporte HTTP, autenticação, despacho JSON-RPC e ciclo de vida das ferramentas.

#### Propriedades Publicadas

| Propriedade | Tipo | Valor Padrão | Descrição |
|---|---|---|---|
| `ServerName` | `string` | `'Aefos-ERP-MCP'` | Nome anunciado no handshake `initialize` |
| `ServerVersion` | `string` | `'1.0.0'` | Versão do servidor MCP |
| `Host` | `string` | `'127.0.0.1'` | Endereço IP de escuta (loopback seguro por padrão) |
| `Port` | `Word` | `8765` | Porta TCP do servidor HTTP |
| `EndpointPath` | `string` | `'/mcp'` | Caminho base da URL para negociação MCP |
| `AuthToken` | `string` | `''` | Token Bearer opcional exigido nas requisições HTTP |
| `AllowedOrigins` | `string` | `''` | Sites que podem chamar o servidor pelo navegador, separados por vírgula ou ponto e vírgula. Vazio = nenhum |
| `AllowUnauthenticatedNetwork` | `Boolean` | `False` | Permite escutar fora de `127.0.0.1` sem nenhuma autenticação. Ligue só se a rede já for protegida de outra forma |
| `TransportKind` | `TAefosMCPTransportKind` | `mtkHttp` | `mtkHttp` escuta em uma porta; `mtkStdio` conversa pela entrada e saída padrão do processo |
| `StdioArguments` | `TStrings` | vazio | Argumentos que o cliente de IA deve passar ao abrir o programa em modo stdio |
| `Active` | `Boolean` | `False` | Ativa (`Start`) ou encerra (`Stop`) o listener HTTP |
| `MarshalToMainThread` | `Boolean` | `True` | Se `True`, executa `OnExecute`, `OnRead` e os handlers das tools na Main Thread |
| `PermissionPolicy` | `TAefosMCPPermissionPolicy` | `mppAllowAll` | Política de permissão interativa do servidor |
| `Instructions` | `string` | `''` | Instruções opcionais enviadas em `initialize` e `server/discover` |
| `CacheTtlMs` | `Integer` | `0` | TTL de cache em milissegundos (`2026-07-28`) para métodos cacheáveis (negativos são enviados como `0`) |
| `CachePublic` | `Boolean` | `False` | `False` envia `cacheScope: "private"`; `True` envia `"public"` (use apenas quando os dados não dependem do usuário) |

#### Eventos

- **`OnAuthenticate(Sender: TObject; const ARequest: TAefosMCPRequestContext; var APrincipal: string; var AAllowed: Boolean)`**:  
  Permite validar tokens customizados recebidos nos cabeçalhos `Authorization: Bearer <token>` ou `X-API-Key`.
- **`OnAuthorizeTool(Sender: TObject; const AToolName: string; const AContext: IAefosMCPToolContext; var AAllowed: Boolean; var AReason: string)`**:  
  Interceptação de nível de segurança antes de invocar uma ferramenta. Se `AAllowed := False`, o servidor retorna o erro JSON-RPC `-32002` (Forbidden).
- **`OnAudit(Sender: TObject; const AEntry: TAefosMCPAuditEntry)`**:  
  Notificação síncrona disparada após toda e qualquer chamada a uma ferramenta. Recebe o registro `TAefosMCPAuditEntry` com:
  - `TimestampUtc: TDateTime`
  - `ToolName: string`
  - `CallerToken: string`
  - `RemoteAddress: string`
  - `ArgumentsJson: string`
  - `Success: Boolean`
  - `ErrorMessage: string`
  - `DurationMs: Int64`
  - `Principal: string` (quem o `OnAuthenticate` identificou)
- **`OnRequestPermission(Sender: TObject; const AToolName: string; ARiskLevel: TAefosMCPRiskLevel; const AParams: TJSONObject; const AContext: IAefosMCPToolContext; var ADecision: TAefosMCPPermissionDecision)`**:  
  Disparado quando a ferramenta requer confirmação humana segundo a `PermissionPolicy`. Retorna `mpdAllowOnce`, `mpdAllowSession` ou `mpdDeny`.

#### Servidor Aberto para a Rede

Com `Host` fora de `127.0.0.1` / `localhost`, o servidor só inicia se houver autenticação: `AuthToken` preenchido ou `OnAuthenticate` atribuído. Sem nenhum dos dois, `Start` levanta `EAefosMCPInsecureBinding`. Para assumir o risco de propósito, ligue `AllowUnauthenticatedNetwork`.

#### Transporte Stdio

No modo stdio é o cliente de IA que abre o seu programa e conversa pela entrada e saída padrão: não há porta, endereço nem firewall. Quando o cliente fecha, o programa termina.

```pascal
LServer.TransportKind := mtkStdio;
LServer.StdioArguments.Add('--stdio');   // como o cliente deve abrir este programa
LServer.Start;
LServer.RunUntilClosed;                  // volta quando o cliente desconecta
LServer.Stop;
```

- **Quando usar cada um:** o stdio abre uma instância nova do programa a cada cliente. Para expor o ERP que o usuário já tem aberto na tela, use o HTTP.
- **`WriteLn` não quebra o protocolo:** a partir do `Start`, o que a aplicação escreve na saída padrão é desviado para a saída de erro. Antes do `Start`, não escreva nada.
- **Configuração do cliente:** `BuildClientConfig` e `InstallClientConfig` já geram a entrada com comando e argumentos quando `TransportKind = mtkStdio`.
- **Autenticação:** é opcional. Se `AuthToken` estiver preenchido, o cliente precisa trazer o mesmo valor na variável de ambiente `AEFOS_MCP_TOKEN`, que a configuração gerada já inclui.
- **Programa aberto sem entrada e saída redirecionadas** (dois cliques, por exemplo): `Start` levanta `EAefosMCPStdioUnavailable`.
- As chamadas são atendidas uma por vez, na ordem em que chegam.

Exemplo pronto: `demos\ERP-MCP\ErpMcpDemo.exe --stdio`.

#### Login com OAuth

O `TAefosMCPServer` suporta autenticação OAuth 2.1 como **resource server** (protocolo MCP `2026-07-28`, RFC 9728 e RFC 8707).

- **O que o servidor faz e NÃO faz**:
  - Ele **apenas valida** tokens recebidos em `Authorization: Bearer <token>` (nunca na query string e nunca em `X-API-Key`).
  - Ele **nunca** emite tokens, não exibe tela de login, não chama o servidor de autorização e não baixa chaves JWKS pela rede.
- **Configuração (`Server.OAuth`)**:
  - `Enabled: Boolean` (padrão `False`): ativa o modo OAuth no transporte HTTP (também conta como autenticação para liberar `Host` fora de loopback).
  - `ResourceUri: string`: URL pública do endpoint MCP como vista pelos clientes (ex.: `https://mcp.minhaempresa.com/mcp`). É a audiência (`aud`) esperada.
  - `AuthorizationServers: TStrings`: URLs dos servidores de autorização (uma por linha, `http://` ou `https://`).
  - `ScopesSupported: string`: escopos separados por espaço anunciados nos metadados (`offline_access` é filtrado automaticamente).
  - `RequiredScopes: string`: escopos obrigatórios em nível de servidor (se faltarem no token válido, responde `403 Forbidden`).
  - `ExpectedIssuer: string`: quando preenchido, exige que a claim `iss` do token seja exatamente igual.
  - `RequireExpiration: Boolean` (padrão `True`): rejeita tokens sem claim `exp`.
  - `ClockSkewSeconds: Integer` (padrão `60`, faixa `0..600`): tolerância de relógio para `exp` e `nbf`.
- **Descoberta de Metadados (RFC 9728)**:
  - Quando `OAuth.Enabled = True`, o transporte HTTP responde `GET` sem autenticação em `/.well-known/oauth-protected-resource<caminho-do-recurso>` e também em `/.well-known/oauth-protected-resource` (`OPTIONS` responde `204` e outros verbos respondem `405`).
- **Respostas `401` e `403`**:
  - Sem token válido, expirado ou inválido: `401 Unauthorized` com `WWW-Authenticate: Bearer resource_metadata="<url>"` (mais `scope="..."` se houver dica e `error="invalid_token"` quando um token Bearer foi enviado e rejeitado).
  - Token válido sem os escopos de `OAuth.RequiredScopes`: `403 Forbidden` com `WWW-Authenticate: Bearer error="insufficient_scope", scope="<required>", resource_metadata="<url>", error_description="..."`.
- **Validação de Audiência (RFC 8707)**:
  - Pelo menos uma audiência do token (`aud`) deve coincidir com `OAuth.ResourceUri` após normalização canônica (`AefosMCPCanonicalResourceUri`).
- **Validador e `OnValidateToken`**:
  - Atribua `Server.TokenValidator` (`IAefosMCPTokenValidator`) ou o evento `Server.OnValidateToken`. O validador verifica a assinatura e preenche `TAefosMCPTokenClaims`; o núcleo do servidor valida `exp`, `nbf`, `iss` e `aud`.
  - **Atenção (concorrência)**: tanto `TokenValidator.ValidateToken` quanto `OnValidateToken` executam nas **threads de transporte**, nunca na Main Thread.
- **Transporte `stdio`**:
  - O transporte `mtkStdio` **ignora** `OAuth` (credenciais continuam vindo do ambiente), mantendo o comportamento existente.
- **Adaptador JOSE opcional (somente Delphi)**:
  - A unit opcional `components\source\optional\Aefos.Comp.MCP.OAuth.Jose.pas` implementa `TAefosMCPJoseTokenValidator` (`CreateHmac` e `CreateJwks`). Ela **não** faz parte dos pacotes da suite: adicione os fontes da biblioteca `delphi-jose-jwt` e essa unit manualmente ao seu projeto Delphi.
  - `HS256` não precisa de DLLs externas; algoritmos assimétricos (`RS*`/`ES*`) exigem a OpenSSL configurada pela biblioteca JOSE.
- **Nota para Lazarus / Free Pascal**:
  - O adaptador JOSE não compila no FPC. No Lazarus, conecte sua própria verificação de JWT ou introspecção no evento `OnValidateToken` ou implemente `IAefosMCPTokenValidator`.

#### HTTPS

O `TAefosMCPServer` oferece suporte nativo a HTTPS no transporte HTTP usando o **Schannel** do próprio Windows (`secur32.dll` e `crypt32.dll`), sem DLLs extras nem OpenSSL para instalar. Funciona da mesma forma no Delphi e no Lazarus/Free Pascal no Windows.

- **Protocolo**: **TLS 1.2** (via `SCHANNEL_CRED` com `SCH_USE_STRONG_CRYPTO`; TLS 1.3 exigirá a estrutura `SCH_CREDENTIALS` em versão futura). Clientes que aceitam somente TLS 1.3 são recusados.
- **Configuração (`Server.Tls`)**:
  - `Enabled: Boolean` (padrão `False`): habilita TLS no transporte HTTP (`mtkStdio` e transportes customizados não são alterados).
  - **Opção 1 — Arquivo PFX (`.pfx` / `.p12`)**: preencha `CertificateFile` e `CertificatePassword` (o certificado deve conter chave privada).
    - Com PFX, o servidor nunca grava a chave com o nome que vem dentro do arquivo: ele faz uma cópia própria no repositório de chaves do usuário, com nome novo (`Aefos-MCP-TLS-<GUID>`), e apaga só essa cópia ao parar. Assim, um certificado do mesmo PFX já instalado no Windows nunca é tocado.
    - Se o processo for encerrado à força (sem `Stop`), essa cópia pode ficar para trás em `%APPDATA%\Microsoft\Crypto\Keys`.
  - **Opção 2 — Repositório de Certificados do Windows**: preencha `CertificateThumbprint` (SHA-1 hexadecimal, com ou sem espaços, maiúsculas ou minúsculas), `StoreLocation` (`tslCurrentUser` ou `tslLocalMachine`) e `CertificateStore` (padrão `'MY'`).
  - Preencher `CertificateFile` e `CertificateThumbprint` ao mesmo tempo, ou ligar `Tls.Enabled` sem nenhum dos dois, levanta `EAefosMCPError` em `Start` antes de abrir a porta.
- **Aviso de segurança (`.dfm` / `.lfm`)**: a senha gravada em `Tls.CertificatePassword` no formulário/datamodule fica legível para qualquer pessoa com acesso ao código-fonte. Prefira usar o thumbprint no repositório de certificados do Windows ou preencher a senha somente em tempo de execução.
- **URL e Autenticação**: quando `Tls.Enabled = True`, `GetEndpointUrl` e `InstallClientConfig` passam a gerar `https://`. O TLS **não** substitui autenticação: `Host` fora de loopback continua exigindo `AuthToken`, `Users`, `OAuth`, `OnAuthenticate` ou `AllowUnauthenticatedNetwork`.
- **Proxy reverso / IIS**: se o servidor já ficar atrás de IIS, Nginx ou outro proxy reverso que encerra o TLS, você pode manter o TLS no proxy e deixar `Tls.Enabled := False` no `TAefosMCPServer`.
- **Provedor customizado**: atribua `Server.TlsProvider` (`IAefosMCPTlsProvider`) para reutilizar credenciais entre instâncias ou conectar outro backend TLS no futuro.

##### Gerando um certificado de teste com PowerShell

```powershell
$cert = New-SelfSignedCertificate -DnsName "localhost" -CertStoreLocation "Cert:\CurrentUser\My" -NotAfter (Get-Date).AddYears(2)
$pwd = ConvertTo-SecureString -String "minha-senha-teste" -Force -AsPlainText
Export-PfxCertificate -Cert $cert -FilePath "C:\temp\localhost-test.pfx" -Password $pwd
```

#### Transporte HTTP Streamable (2025-06-18)

O componente `TAefosMCPHttpTransport` implementa a especificação oficial de transporte HTTP do Model Context Protocol:
- **Proteção contra chamadas do navegador**: requisição com cabeçalho `Origin` fora de `AllowedOrigins` recebe `403 Forbidden` antes de qualquer ferramenta rodar. Clientes de linha de comando não enviam `Origin` e continuam funcionando sem configurar nada.
- CORS (`OPTIONS` e respostas) só para as origens autorizadas, devolvendo a origem exata, nunca `*`.
- Cabeçalho de sessão `Mcp-Session-Id`: quem chega sem ele recebe um identificador novo e aleatório; quem o envia recebe o mesmo de volta.
- **Corpos de requisição (`Content-Length` e `Transfer-Encoding: chunked`)**: o servidor HTTP embarcado aceita `Transfer-Encoding: chunked` (RFC 9112 §7.1) além de `Content-Length`, com limite máximo de **16 MB** para o corpo decodificado e prazo total de 60 segundos para corpos chunked (`408 Request Timeout`). Requisições com `Content-Length` acima de 16 MB ou chunks que excedam o limite respondem `413 Payload Too Large`; combinações de `Content-Length` com `Transfer-Encoding` respondem `400 Bad Request`; outros valores de `Transfer-Encoding` respondem `501 Not Implemented`.
- Suporte a pool interno de sockets com encerramento gracioso via cancel events.

Para liberar um cliente MCP que roda dentro do navegador:

```pascal
LServer.AllowedOrigins := 'https://app.minhaempresa.com.br; http://localhost:6274';
```

A comparação é pela origem inteira (esquema, domínio e porta). `*` libera qualquer site e só deve ser usado em desenvolvimento; a origem `null` é sempre recusada.

> **Mudança de comportamento:** até a versão anterior, qualquer página aberta no navegador podia chamar o servidor. Se você tem um cliente web, informe a origem dele em `AllowedOrigins`.

#### Versões do Protocolo (`2025-06-18` e `2026-07-28`)

O `TAefosMCPServer` fala simultaneamente a especificação legada **`2025-06-18`** e a especificação **`2026-07-28`**:

- **Seleção automática por requisição**:
  - `initialize` seleciona sempre o fluxo legado **`2025-06-18`** (mesmo que traga `_meta` moderno) e emite `Mcp-Session-Id` no HTTP.
  - Requisições que trazem `_meta["io.modelcontextprotocol/protocolVersion"]` (ou cabeçalho HTTP `MCP-Protocol-Version` diferente das versões legadas `2024-11-05`, `2025-03-26`, `2025-06-18`, `2025-11-25`) entram no fluxo **`2026-07-28`**, sem `initialize`, sem `Mcp-Session-Id` e com status HTTP específicos (`400` / `404` / `202` / `200`).
- **Descoberta (`server/discover`)**: novo método do protocolo `2026-07-28` que retorna `supportedVersions`, `capabilities`, `instructions` (quando preenchido), `ttlMs`, `cacheScope` e `_meta["io.modelcontextprotocol/serverInfo"]`.
- **`Instructions`, `CacheTtlMs` e `CachePublic`**:
  - `Instructions` é enviado em `server/discover` e também em `initialize` (quando não vazio).
  - `CacheTtlMs` e `CachePublic` controlam `ttlMs` e `cacheScope` nos resultados de `server/discover`, `tools/list`, `resources/list`, `resources/templates/list`, `resources/read` e `prompts/list` (`tools/call` e `prompts/get` não recebem `ttlMs`/`cacheScope`).
  - **Atenção**: ative `CachePublic := True` **somente** quando as ferramentas, recursos e prompts do servidor não dependerem do usuário autenticado.
- **Código de acesso negado `-32010`**: no protocolo `2026-07-28`, recusas de autorização (`OnAuthorizeTool` ou `EAefosMCPError(-32002)`) retornam `-32010` (`AEFOS_MCP_ERR_ACCESS_DENIED`) em vez de `-32002`, e recurso não encontrado retorna `-32602` em vez de `-32003`.
- **Sem sessão no `2026-07-28`**: como o protocolo `2026-07-28` não possui `Mcp-Session-Id`, o histórico de pré-requisitos (`mgkRequirePriorTool`) e as aprovações `"allow for this session"` são mantidos **por usuário autenticado** (`Principal`) — todos os clientes anônimos compartilham o mesmo contexto.
- **O que NÃO implementamos da `2026-07-28`**: validação dos cabeçalhos `Mcp-Method` / `Mcp-Name`, assinaturas/escuta de recursos (`subscribe` / `listen`) e requisições do servidor para o cliente (MRTR / *elicitation* / *sampling* — o servidor nunca solicita entrada ao cliente).

---

### IIS e Apache (WebBroker)

O `TAefosMCPServer` pode ser hospedado dentro do **IIS (ISAPI)** ou do **Apache 2.4** usando o adaptador WebBroker opcional (**somente Delphi**; suporte a Lazarus/FPC é planejado para o futuro).

#### 1. Modo `mtkHosted` e o Adaptador WebBroker

- Defina `TAefosMCPServer.TransportKind := mtkHosted`. Nesse modo, `Start` prepara ferramentas, usuários e OAuth sem abrir nenhum socket TCP próprio e cria o despachante HTTP em memória (`ProcessHttpRequest`).
- **`GetEndpointUrl` e `InstallClientConfig`**: não se aplicam ao modo `mtkHosted` (permanecem inalterados), pois a URL pública é definida pelo site/virtual directory do IIS ou Apache.
- **TLS**: o TLS é encerrado pelo IIS ou Apache. `Start` recusa `Tls.Enabled = True` quando `TransportKind = mtkHosted`.
- **`MarshalToMainThread`**: deve ser `False` dentro de uma DLL (`IsLibrary = True`), pois IIS e Apache não possuem loop de mensagens de thread principal; `Start` recusa `MarshalToMainThread = True` em DLL. Em um executável standalone WebBroker (`.exe`), pode permanecer `True` se houver bombeamento de `CheckSynchronize`, mas `False` é o mais simples.
- **Autenticação obrigatória**: como o servidor hospedado é alcançável pela rede, `Start` recusa iniciar sem `AuthToken`, `Users`, `OAuth` ou `OnAuthenticate` (a menos que `AllowUnauthenticatedNetwork := True`).
- **Pacotes opcionais (Delphi)**:
  - Runtime: `components\package\Delphi\Aefos.Components.WebBroker.dpk` (contém `Aefos.Comp.MCP.WebBroker` com `TAefosMCPWebBrokerDispatcher`).
  - Designtime: `components\package\Delphi\dclAefosComponentsWebBroker.dpk` (registra `TAefosMCPWebBrokerDispatcher` na paleta **Aefos AI**).
- Arraste `TAefosMCPWebBrokerDispatcher` para o `TWebModule` e ligue a propriedade `Server` ao `TAefosMCPServer`. Outras ações (`TWebActionItem`) do mesmo `TWebModule` continuam funcionando normalmente para caminhos que não pertencem ao MCP.
- **Pool de módulos (ISAPI/Apache)**: o WebBroker cria e reutiliza várias instâncias de `TWebModule` por processo. **Não** chame `Server.Start` no `OnCreate` do `TWebModule` — mantenha uma única instância de `TAefosMCPServer` por processo, iniciada sob lock na primeira requisição e encerrada em `finalization`.

#### 2. Demos Inclusos (`components\demos\MCP-WebBroker\`)

- `Aefos.Demo.MCP.ServerModule.pas` / `.dfm`: `TDataModule` com `TAefosMCPServer` (`mtkHosted`) e `TAefosMCPToolSet`, instanciado e iniciado uma única vez por processo sob lock e encerrado em `finalization`.
- `Aefos.Demo.MCP.WebModule.pas` / `.dfm`: módulo Web com `TAefosMCPWebBrokerDispatcher`, ligado ao servidor compartilhado de `ServerModule` no `OnCreate`.
- `AefosMcpIsapi.dpr`: DLL ISAPI para IIS (`GetExtensionVersion`, `HttpExtensionProc`, `TerminateExtension`).
- `AefosMcpApache.dpr`: módulo para Apache 2.4 (`aefos_mcp_module`, handler `aefos-mcp-handler`).
- `AefosMcpStandalone.dpr`: executável de console com `TIdHTTPWebBrokerBridge` para testes locais sem IIS/Apache. O Indy recusa esquemas de `Authorization` diferentes de `Basic` a menos que `OnParseAuthentication` defina `VHandled := True` (o demo já faz isso) — qualquer projeto que hospede via `TIdHTTPWebBrokerBridge` precisa do mesmo manipulador.

#### 3. Publicação no IIS (ISAPI)

1. Habilite o recurso do Windows **ISAPI Extensions** (*Turn Windows features on or off* → *Internet Information Services* → *World Wide Web Services* → *Application Development Features* → *ISAPI Extensions*).
2. No **IIS Manager**, configure o **Application Pool** com **No Managed Code** e **Enable 32-Bit Applications** = `True` se a DLL for Win32 (`False` para Win64) — a arquitetura do pool deve coincidir com a DLL compilada.
3. No nível do servidor, abra **ISAPI and CGI Restrictions** e adicione o caminho completo de `AefosMcpIsapi.dll` como *Allowed*.
4. No site/aplicação, abra **Handler Mappings** → *Edit Feature Permissions* → marque **Execute** (necessário para o manipulador nativo `ISAPI-dll`, sem criar um *Module Mapping*).
5. Conceda permissão de leitura e execução na pasta da DLL para a identidade do pool (grupo `IIS_IUSRS`).
6. O endereço final do endpoint será `http(s)://host/AefosMcpIsapi.dll/mcp`. Para substituir a DLL posteriormente, pare o **Application Pool** antes, pois o IIS mantém o arquivo bloqueado em memória.

> **Requisições `Transfer-Encoding: chunked` no IIS:** adicione `Aefos.Comp.MCP.WebBroker.Isapi` ao `uses` do projeto ISAPI (essa unit não está incluída no pacote `Aefos.Components.WebBroker.dpk`); sem ela, requisições enviadas com `Transfer-Encoding: chunked` recebem `411 Length Required`.

#### 4. Publicação no Apache 2.4

No `httpd.conf` (usando a mesma arquitetura 32/64-bit do Apache):

```apache
LoadModule aefos_mcp_module "C:/caminho/para/AefosMcpApache.dll"
<Location /mcp>
    SetHandler aefos-mcp-handler
</Location>
```

#### 5. Metadados OAuth na Raiz do Host

Quando `OAuth.Enabled = True`, clientes MCP buscam `/.well-known/oauth-protected-resource/...` na **raiz do host**, mesmo que o módulo esteja montado em um subcaminho (ex.: `/api/AefosMcpIsapi.dll`).

- **IIS (URL Rewrite em `web.config`)**: no ISAPI o módulo recebe o `PathInfo` após o nome da DLL, então encaminhe a rota com uma regra de rewrite:

```xml
<configuration>
  <system.webServer>
    <rewrite>
      <rules>
        <rule name="MCP OAuth Metadata" stopProcessing="true">
          <match url="^\.well-known/oauth-protected-resource(.*)$" />
          <action type="Rewrite" url="/api/AefosMcpIsapi.dll/.well-known/oauth-protected-resource{R:1}" />
        </rule>
      </rules>
    </rewrite>
  </system.webServer>
</configuration>
```

- **Apache 2.4**: o Apache entrega ao módulo o `path_info` relativo à raiz do documento, então mapeie o caminho dos metadados diretamente para o handler do módulo (sem `mod_rewrite`):

```apache
<Location /mcp>
    SetHandler aefos-mcp-handler
</Location>
<Location /.well-known/oauth-protected-resource>
    SetHandler aefos-mcp-handler
</Location>
```

---

### TAefosMCPToolSet

Componente para registro declarativo de ferramentas via Object Inspector ou código.

```pascal
var
  LTool: TAefosMCPToolItem;
  LParam: TAefosMCPParamItem;
begin
  // Associa ao servidor
  AefosMCPToolSet1.Server := AefosMCPServer1;

  LTool := AefosMCPToolSet1.Tools.Add;
  LTool.Name := 'alterar_preco';
  LTool.Description := 'Atualiza o preço de venda de um item no estoque';
  LTool.RiskLevel := mrlWrite;
  LTool.OnExecute := DoAlterarPreco;

  LParam := LTool.Params.Add;
  LParam.Name := 'sku';
  LParam.Description := 'Código do item';
  LParam.ParamType := mptString;
  LParam.Required := True;

  LParam := LTool.Params.Add;
  LParam.Name := 'novo_preco';
  LParam.Description := 'Novo valor unitário em Reais';
  LParam.ParamType := mptNumber;
  LParam.Required := True;

  // Sincroniza as ferramentas com o servidor
  AefosMCPToolSet1.SyncTools;
end;
```

#### Propriedades Publicadas de `TAefosMCPToolItem`

| Propriedade | Tipo | Valor Padrão | Descrição |
|---|---|---|---|
| `Name` | `string` | `''` | Identificador da ferramenta (`^[a-zA-Z0-9_-]{1,64}$`) |
| `Title` | `string` | `''` | Título legível para exibição em clientes MCP (opcional) |
| `Description` | `string` | `''` | Descrição apresentada ao modelo |
| `Params` | `TAefosMCPParamCollection` | vazia | Parâmetros de entrada (`inputSchema`) |
| `OutputParams` | `TAefosMCPParamCollection` | vazia | Campos esperados na saída estruturada (`outputSchema`) |
| `Enabled` | `Boolean` | `True` | Habilita ou oculta a ferramenta |
| `RiskLevel` | `TAefosMCPRiskLevel` | `mrlReadOnly` (não gravado se não declarado) | Nível de risco da ferramenta; só é salvo no DFM/LFM e anunciado em `annotations` quando atribuído explicitamente |
| `Idempotent` | `Boolean` | `False` | Indica em `annotations.idempotentHint` que repetir a chamada não altera o efeito |
| `OpenWorld` | `Boolean` | `True` | Quando `False`, anuncia `annotations.openWorldHint: false` |
| `CacheTtlSeconds` | `Integer` | `0` | Tempo de vida em segundos do cache de resultado por ferramenta (`0` desabilita) |
| `OnExecute` | `TAefosMCPToolExecuteEvent` | `nil` | Manipulador executado em `tools/call` |

#### Tipos de Parâmetros Suportados (`TAefosMCPParamType`)

- `mptString`: Texto UTF-8 (`string`).
- `mptInteger`: Número inteiro (`Integer`, `Int64`).
- `mptNumber`: Ponto flutuante (`Double`, `Currency`).
- `mptBoolean`: Booleano (`Boolean`).
- `mptObject`: Objeto JSON estruturado (`TJSONObject`).
- `mptArray`: Lista ou array JSON (`TJSONArray`).
- `mptDateTime`: Data e hora completas no formato ISO 8601 (`TDateTime`).
- `mptDate`: Data no formato ISO 8601 (`YYYY-MM-DD`, `TDateTime`).

Propriedades adicionais de `TAefosMCPParamItem` para esquemas ricos:
- `ItemType: TAefosMCPParamType` (sem padrão gravado; só é salvo no DFM/LFM e anuncia `"items"` quando atribuído ou quando `EnumValues` está preenchido): tipo dos elementos quando `ParamType = mptArray` (emite `"items"` no JSON Schema). Com apenas `.AsArray`, `"items"` não é anunciado.
- `EnumValues: TStrings`: lista de valores permitidos (`"enum"`). Para `mptInteger` e `mptNumber` os itens são emitidos como números JSON (sem depender do separador decimal do sistema); em `mptArray`, o `enum` é emitido dentro de `items` usando `ItemType`.
- `Properties: TAefosMCPParamCollection`: campos aninhados quando `ParamType = mptObject`, ou campos de cada elemento quando `ParamType = mptArray` e `ItemType = mptObject` (recursivo até 32 níveis).
- `DefaultValue`: valor padrão agora emitido de forma tipada no esquema (`integer`, `number`, `boolean`, `object`, `array` ou `string`), validado na construção do esquema.

#### Assinatura do Evento OnExecute

```pascal
procedure TFormERP.DoAlterarPreco(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LSku: string;
  LPreco: Double;
begin
  LSku := AParams.GetValue<string>('sku', '');
  LPreco := AParams.GetValue<Double>('novo_preco', 0);

  // Atualiza banco de dados do ERP
  TabelaPrecos.Locate('SKU', LSku, []);
  TabelaPrecos.Edit;
  TabelaPrecos.FieldByName('PRECO').AsFloat := LPreco;
  TabelaPrecos.Post;

  AResult := TAefosMCPToolResult.Text(Format('SKU %s atualizado para R$ %.2f', [LSku, LPreco]));
end;
```

---

### Cache de resultado por ferramenta

Cada ferramenta pode armazenar em cache o resultado de chamadas bem-sucedidas definindo `CacheTtlSeconds > 0` no `TAefosMCPToolItem`, `.Cache(ASeconds)` no registro fluente (`Aefos.Comp.MCP.Fluent`) ou `[MCPCache(ASeconds)]` no registro por atributos (`Aefos.Comp.MCP.Attributes`).

> [!IMPORTANT]
> **Apenas ferramentas somente leitura (`mrlReadOnly`) devem usar cache.** O cache é mantido **em memória por processo de servidor** (não é compartilhado entre instâncias ou processos).

- **Chave e isolamento**: a chave combina o nome da ferramenta, os argumentos serializados de forma canônica (chaves ordenadas recursivamente) e o `Principal` autenticado (ou `''` para anônimo), garantindo que usuários diferentes nunca compartilhem entradas.
- **Segurança**: a consulta ao cache ocorre somente após validação de nome, esquema, escopos, `OnAuthorizeTool` e guardiões; chamadores negados recebem o erro de negação e nunca acessam o cache. Resultados com `isError = True`, exceções ou falhas de validação nunca são armazenados.
- **Controle no `TAefosMCPServer`**: `ToolCacheMaxEntries` (padrão `1000`; `0` desabilita o cache para todas as ferramentas) limita o total de entradas removendo a mais antiga quando cheio; `ClearToolCache` e `InvalidateToolCache(AToolName)` limpam o cache de forma segura entre threads.

---

### Métricas de uso

O `TAefosMCPServer` coleta contadores e histograma de duração por ferramenta e requisições por método JSON-RPC via `TAefosMCPMetrics` (`Aefos.Comp.MCP.Metrics`), com memória limitada (ferramentas desconhecidas contam em `_unknown`, métodos desconhecidos em `_other` e frames inválidos em `_invalid`).

#### Propriedades

| Propriedade | Tipo | Padrão | Descrição |
|---|---|---|---|
| `MetricsEnabled` | `Boolean` | `False` | Habilita a coleta de métricas na engine (`False` = não registra nada) |
| `MetricsPath` | `string` | `''` | Caminho HTTP do endpoint Prometheus (ex.: `'/metrics'`; vazio = desabilitado, retorna `404`) |
| `MetricsToken` | `string` | `''` | Token Bearer exclusivo exigido no endpoint de métricas (deve ser diferente de `AuthToken`) |
| `Metrics` | `TAefosMCPMetrics` | sempre atribuído | Acesso em memória via `Snapshot`, `AsJson`, `AsPrometheus` e `Reset` (somente leitura) |

> [!WARNING]
> **A página de métricas lista os nomes de todas as ferramentas chamadas** (e das registradas que receberam chamadas). Proteja sempre `MetricsPath` com um `MetricsToken` dedicado, distinto de `AuthToken`, e não exponha o endpoint publicamente sem necessidade. Requisições com cabeçalho `Origin` recebem `403 Forbidden` (sem CORS).

#### Exemplo em Pascal

```pascal
LServer.AuthToken := 'mcp-token-seguro';
LServer.MetricsEnabled := True;
LServer.MetricsPath := '/metrics';
LServer.MetricsToken := 'metrics-token-separado';
LServer.Start;

// Leitura programática em JSON ou snapshot:
WriteLn(LServer.Metrics.AsJson);
```

#### Exemplo de coleta no Prometheus (`prometheus.yml`)

```yaml
scrape_configs:
  - job_name: 'aefos-erp-mcp'
    metrics_path: '/metrics'
    authorization:
      type: Bearer
      credentials: 'metrics-token-separado'
    static_configs:
      - targets: ['127.0.0.1:8765']
```

---

### TAefosMCPResourceSet

Componente para expor recursos estáticos, dinâmicos, binários, arquivos locais ou templates parametrizados do ERP via URIs no protocolo MCP (ex: `erp://config`, `erp://relatorios/vendas`, `erp://clientes/{id}`).

- **Templates de URI (RFC 6570 nível 1)**: qualquer item cujo `Uri` contenha `{` é registrado automaticamente como template (`resources/templates/list`). Somente marcadores simples `{nome}` (`[A-Za-z0-9_]`) são suportados — sem aninhamento, nomes duplicados ou variáveis adjacentes (`{a}{b}`). O valor capturado nunca contém `'/'`, `'?'` ou `'#'`, é decodificado de `%XX` em UTF-8 e, após a decodificação, também é rejeitado caso contenha `'/'`, `'\'`, caracteres de controle (`< #32`) ou seja exatamente `'.'` ou `'..'`; o valor decodificado chega ao manipulador via `AContext.AsString('nome')`. Templates exigem `OnReadContent` ou `OnRead` (sem manipulador, não são registrados).
- **Conteúdo binário e `OnReadContent`**: o manipulador `OnReadContent(Sender, AUri, AContext, var AResult)` recebe `TAefosMCPResourceResult` e pode retornar texto (`AResult.SetText(...)`) ou bytes binários (`AResult.SetBytes(...)` / `AResult.SetBase64(...)`). Recursos estáticos/exatos que suportam `IAefosMCPResourceEx` também emitem `title` e `size` em `resources/list`.
- **Arquivos locais (`FileName` e `MaxFileBytes`)**: quando `FileName` está preenchido, o arquivo é lido com compartilhamento `fmShareDenyNone` (permite leitura mesmo aberto em outro processo). Caminhos relativos são resolvidos em relação à pasta do executável (`ExtractFilePath(ParamStr(0))`), nunca ao diretório corrente. `MaxFileBytes` (padrão `16777216` bytes = 16 MiB) limita o tamanho máximo lido. Arquivos de texto (`text/*`, `application/json`, `application/xml`) com UTF-8 válido são servidos como texto (removendo eventual BOM UTF-8); demais extensões ou bytes inválidos em UTF-8 são servidos em base64 (`blob`). **Templates não podem usar `FileName`** (levanta `EAefosMCPInvalidParams` no `SyncResources`), pois permitir que variáveis da URI escolham caminhos em disco criaria risco de travessia de diretório.
- **Autorização (`resource:<uri>`)**: antes de ler qualquer recurso ou template em `resources/read`, a engine consulta `OnAuthorizeTool` / `IAefosMCPAuthorizer` passando `'resource:' + AUri` (a URI concreta solicitada). Se negado, retorna `-32002` (`AEFOS_MCP_ERR_FORBIDDEN`) sem chamar o manipulador.

```pascal
var
  LRes: TAefosMCPResourceItem;
begin
  AefosMCPResourceSet1.Server := AefosMCPServer1;

  // 1. Recurso Estático
  LRes := AefosMCPResourceSet1.Resources.Add;
  LRes.Uri := 'erp://sistema/info';
  LRes.Name := 'Informações do Sistema';
  LRes.MimeType := 'application/json';
  LRes.StaticContent := '{"versao":"3.5.0","banco":"Firebird 4.0"}';

  // 2. Recurso Dinâmico (Lido sob demanda)
  LRes := AefosMCPResourceSet1.Resources.Add;
  LRes.Uri := 'erp://financeiro/resumo';
  LRes.Name := 'Resumo Diário do Caixa';
  LRes.MimeType := 'text/plain';
  LRes.OnRead := DoLerResumoCaixa;

  // 3. Template parametrizado
  LRes := AefosMCPResourceSet1.Resources.Add;
  LRes.Uri := 'erp://clientes/{id}';
  LRes.Name := 'Ficha do Cliente';
  LRes.Title := 'Cliente por ID';
  LRes.MimeType := 'application/json';
  LRes.OnReadContent := DoLerCliente;

  AefosMCPResourceSet1.SyncResources;
end;

procedure TFormERP.DoLerResumoCaixa(Sender: TObject;
  const AContext: IAefosMCPToolContext; var AContent: string);
begin
  AContent := Format('Data: %s | Total Entradas: R$ 45.230,00 | Saldo: R$ 12.100,00',
    [DateToStr(Now)]);
end;

procedure TFormERP.DoLerCliente(Sender: TObject; const AUri: string;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPResourceResult);
begin
  AResult.SetText(Format('{"id":"%s","status":"ativo"}', [AContext.AsString('id')]),
    'application/json');
end;
```

---

### TAefosMCPPromptSet

Para o usuário final do ERP, um **Prompt MCP** aparece no cliente de IA (Claude, Antigravity, Cursor) como um **comando pronto** (por exemplo `/resumo_cliente`), com argumentos guiados e preenchimento automático de contexto do negócio, sem precisar redigir instruções repetitivas.

#### Regra de Template e `OnGet`

- **Template (`Template`)**: quando preenchido, o prompt gera uma mensagem inicial do usuário (`mprUser`) substituindo cada marcador `{{argname}}` de um **argumento declarado** pelo valor recebido em `prompts/get` (argumentos opcionais ausentes viram `''`). A substituição ocorre em **passagem única** (um valor contendo `{{outro}}` não é re-expandido), e marcadores de nomes não declarados permanecem intactos.
- **Manipulador dinâmico (`OnGet`)**: quando atribuído, é executado na thread principal (via `Context.MarshalToMainThread`), recebe o resultado já preenchido pelo `Template` em `AResult` e pode alterá-lo ou adicionar mensagens (`AddUserText`, `AddAssistantText`, `AddImage`, `AddEmbeddedText`, `AddResourceLink`).
- **Itens sem `Template` e sem `OnGet`**: não são registrados na engine (mesmo comportamento de uma tool sem `OnExecute`).
- **Autorização**: antes de executar `Get`, a engine consulta `OnAuthorizeTool` / `IAefosMCPAuthorizer` passando `'prompt:' + NomeDoPrompt` como identificador.

#### Registro Fluente (`PromptSet.Fluent`)

```pascal
PromptSet.Server := AefosMCPServer1;
PromptSet.Fluent
  .Add('resumo_cliente', 'Resumo comercial do cliente ERP')
    .Title('Resumo de Cliente')
    .Arg('cliente_id', 'ID numérico do cliente', True)
    .OnGet(DoGetResumoCliente)
  .Add('relatorio_estoque', 'Relatório de estoque por armazém')
    .Title('Relatório de Estoque')
    .Arg('armazem', 'Código opcional do armazém', False)
    .Template('Gere um relatório consolidado para o armazém "{{armazem}}".');
```

---

### Registro Fluente (Aefos.Comp.MCP.Fluent)

A API fluente (`Aefos.Comp.MCP.Fluent`) substitui completamente o antigo registro por atributos e RTTI. Ela oferece um encadeamento por código fortemente tipado, com verificação imediata de conformidade, zero reflexão em runtime e paridade absoluta entre Delphi e Lazarus/Free Pascal.

O builder fluente é obtido diretamente a partir do componente `TAefosMCPToolSet` via método `ToolSet.Fluent` (ou pela função utilitária `CreateMCPFluent(ToolSet)`):

```pascal
ToolSet.Fluent
  .Add('consultar_estoque', 'Verifica saldo disponível de um item por SKU e armazém')
    .Param('sku', 'Código do item').AsString.Required
    .Param('armazem', 'Código do armazém de estocagem').AsString.Optional.DefaultValue('CENTRAL')
    .Risk(mrlReadOnly)
    .Execute(DoConsultarEstoque)
  .Add('ajustar_saldo', 'Realiza ajuste manual de estoque com auditoria')
    .Param('sku', 'Código do item').AsString.Required
    .Param('quantidade', 'Quantidade a ajustar').AsInteger.Required
    .Param('data_ajuste', 'Data contábil do ajuste (YYYY-MM-DD)').AsDate.Required
    .Risk(mrlWrite)
    .Execute(DoAjustarSaldo);
```

#### Encadeamento e Métodos do Builder (`IAefosMCPToolBuilder`)

- **`.Add(const AName: string; const ADescription: string = ''): IAefosMCPToolBuilder`**: Inicia a declaração de uma nova ferramenta no conjunto.
- **`.Title(const ATitle: string): IAefosMCPToolBuilder`**: Define o título amigável (`title`) da ferramenta anunciado em `tools/list`.
- **`.Param(const AName: string; const ADescription: string = ''): IAefosMCPParamBuilder`**: Adiciona um parâmetro à ferramenta e transiciona para o configurador fluente de parâmetros.
- **`.Output(const AName: string; const ADescription: string = ''): IAefosMCPParamBuilder`**: Adiciona um campo ao esquema de saída (`outputSchema` / `OutputParams`), aceitando os mesmos modificadores de tipo e obrigatoriedade (`AsInteger`, `Optional`, etc.).
- **`.Risk(ARiskLevel: TAefosMCPRiskLevel): IAefosMCPToolBuilder`**: Define o nível de risco de segurança da ferramenta para governança, Human-in-the-Loop e `annotations`.
- **`.Idempotent(AIdempotent: Boolean = True): IAefosMCPToolBuilder`**: Marca a ferramenta como idempotente (`idempotentHint: true`).
- **`.OpenWorld(AOpenWorld: Boolean = True): IAefosMCPToolBuilder`**: Define se a ferramenta interage com mundo aberto (`openWorldHint: false` quando `False`).
- **`.Guard(const AGuard: IAefosMCPToolGuard): IAefosMCPToolBuilder`** / **`.Guard(const AName, AInstruction: string; const AOnCheck: TAefosMCPGuardCheckEvent; const ARecoveryHint: string = ''; const ASuggestedTool: string = ''): IAefosMCPToolBuilder`**: Acopla um guardião de pré-condição declarativo ou com callback de verificação à ferramenta.
- **`.Enabled(AEnabled: Boolean = True): IAefosMCPToolBuilder`**: Habilita ou desabilita a ferramenta na exposição MCP.
- **`.Execute(AHandler: TAefosMCPToolExecuteEvent): IAefosMCPToolBuilder`**: Registra o procedimento responsável pela execução da regra de negócio.
- **`.Validate: IAefosMCPToolBuilder`**: Dispara a validação prévia de integridade de todas as ferramentas declaradas.
- **`.ToolItem: TCollectionItem`** / **`.ToolSet: TComponent`**: Retorna os ponteiros internos para a coleção ou componente hospedeiro.

#### Tipagem Fluente de Parâmetros (`IAefosMCPParamBuilder`)

Cada parâmetro encadeia seu tipo estrito através dos métodos `As<Tipo>` correspondentes:

- **`.AsString`**: Parâmetro string textual UTF-8.
- **`.AsInteger`**: Inteiro de 32 bits (`Integer`).
- **`.AsInt64`**: Inteiro longo de 64 bits (`Int64`).
- **`.AsFloat`**: Número de ponto flutuante (`Double`).
- **`.AsNumber`**: Número genérico (`Double`).
- **`.AsBoolean`**: Booleano (`Boolean`).
- **`.AsDate`**: Data no formato ISO 8601 (`YYYY-MM-DD`), convertida para `TDateTime`.
- **`.AsDateTime`**: Data e hora no formato ISO 8601 (`YYYY-MM-DDTHH:NN:SS`), convertida para `TDateTime`.
- **`.AsObject`**: Objeto estruturado (`TJSONObject`).
- **`.AsArray`**: Lista ou array JSON (`TJSONArray`).

Modificadores disponíveis para cada parâmetro:
- **`.Required`** / **`.Required(ARequired: Boolean)`**: Marca o parâmetro como obrigatório no esquema JSON-Schema.
- **`.Optional`**: Marca o parâmetro como opcional.
- **`.Desc(const ADescription: string)`** / **`.Description(const ADescription: string)`**: Define a documentação do parâmetro entregue ao modelo.
- **`.DefaultValue(const AValue: string)`**: Especifica o valor padrão tipado (convertido conforme o tipo do parâmetro: número, booleano, objeto/array JSON ou string) e validado imediatamente.
- **`.Enum(const AValues: array of string)`**: Define os valores permitidos (`enum`) para o parâmetro (ou para os elementos de um array), validando imediatamente contra o tipo e `DefaultValue`.
- **`.ArrayOf(AItemType: TAefosMCPParamType)`**: Define `ParamType = mptArray` e `ItemType = AItemType`, emitindo `"items"` no esquema (`"items"` só é anunciado quando `ArrayOf` ou `Enum` é usado).
- **`.Field(const AName: string; const ADescription: string = '')`**: Adiciona um campo filho em `Properties` (permitido em `mptObject` ou `ArrayOf(mptObject)`) e retorna o builder desse campo.
- **`.EndObject`**: Retorna ao builder do parâmetro pai após declarar campos com `.Field(...)`.

Exemplo ERP com enum, lista de itens (`sku`/`qty`) e objeto `endereco`:

```pascal
ToolSet.Fluent
  .Add('emitir_pedido', 'Emite um pedido de venda no ERP')
    .Param('status', 'Status inicial do pedido').AsString.Enum(['aberto', 'fechado']).DefaultValue('aberto')
    .Param('itens', 'Itens do pedido').ArrayOf(mptObject)
      .Field('sku', 'Código do produto').AsString
      .Field('qty', 'Quantidade').AsInteger
    .EndObject
    .Param('endereco', 'Endereço de entrega').AsObject
      .Field('rua', 'Logradouro').AsString
      .Field('cep', 'CEP').AsString.Optional
    .EndObject
    .Risk(mrlWrite)
    .Execute(DoEmitirPedido);
```

#### Níveis de Risco (`TAefosMCPRiskLevel`)

- **`mrlReadOnly`**: Operações de somente leitura, seguras e sem efeito colateral (ex: consultas de saldo e cadastros).
- **`mrlWrite`**: Inserções ou alterações rotineiras de dados (ex: emitir pedidos, atualizar contatos).
- **`mrlDestructive`**: Operações críticas com impacto financeiro ou exclusão (ex: cancelamento de notas, estornos).
- **`mrlAdmin`**: Operações administrativas e de manutenção estrutural do sistema (ex: reiniciar serviços).

---

### Registro por Atributos (opcional, somente Delphi)

Para projetos **somente Delphi** (10 Seattle ou superior), a unit opcional `Aefos.Comp.MCP.Attributes` permite expor métodos decorados diretamente para o `TAefosMCPToolSet`, mantendo intactos políticas de permissão, guardiões, escopos, auditoria e `MarshalToMainThread`. Em Lazarus/FPC e como padrão da suíte, permanece o registro fluente.

#### Como Habilitar

1. Adicione `components\source\optional` ao **Search Path** do projeto (a unit não integra nenhum `.dpk`).
2. Inclua `Aefos.Comp.MCP.Attributes` no `uses` da unit que declara a classe decorada e da unit que chama `Register`.

```pascal
type
  TStockTools = class
  public
    [MCPTool('stock_balance', 'Balance of a product in a branch', mrlReadOnly)]
    [MCPTitle('Stock Balance')]
    [MCPIdempotent]
    [MCPClosedWorld]
    function StockBalance(
      [MCPParam('Product code')] AProduct: Integer;
      [MCPParam('branch', 'Branch code')] [MCPOptional('1')] ABranchId: Integer): Double;
  end;

// No startup do servidor:
TAefosMCPAttributeTools.Register(AefosMCPToolSet1, FStockTools);
```

Atributos disponíveis: `[MCPTool(Nome, Descricao, Risco)]` (risco obrigatório), `[MCPTitle]`, `[MCPIdempotent]`, `[MCPClosedWorld]`, `[MCPScopes]`, `[MCPParam(Desc)]` / `[MCPParam(Nome, Desc)]` e `[MCPOptional]` / `[MCPOptional(Default)]`. Quando nenhum nome explícito é informado, o nome do parâmetro Pascal sem prefixo `A` seguido de maiúscula é convertido para `snake_case` (`ABranchId` → `branch_id`).

#### Mapeamento de Tipos

| Tipo Delphi (Parâmetro) | Esquema MCP | Observações |
|---|---|---|
| `Byte..Int64`, `Cardinal`, `UInt64` | `integer` | Verifica faixa exata do tipo (`-32602` fora da faixa) |
| `Double`, `Single`, `Extended`, `Currency` | `number` | Conversão com ponto invariante |
| `string`, `Boolean` | `string`, `boolean` | — |
| `TDateTime`, `TDate` | `string` (`date-time`, `date`) | ISO 8601 (`TTime` não suportado) |
| Enumerações | `string` (`enum`) | A entrada deve ser exatamente um dos nomes do esquema (apenas o padrão de `MCPOptional` ignora maiúsculas/minúsculas) |
| `TArray<Escalar>` | `array` | Elementos escalares suportados acima |
| `TJSONObject`, `TJSONArray` | `object`, `array` | Emprestados; o método não deve liberá-los |
| `IAefosMCPToolContext` | *(omitido do esquema)* | Injetado automaticamente (máx. 1 por método) |

**Tipos de retorno suportados:** `procedure` (`'OK'`), `string`, inteiros, floats (ponto invariante), `Boolean` (`'true'`/`'false'`), `TDateTime`/`TDate` (ISO 8601), enumeração, `TAefosMCPToolResult`, `TJSONObject` (`Structured`, liberado pelo binder), `TJSONArray` (`Json`, liberado pelo binder), `record` (até profundidade 8, campos sem prefixo `F` em `snake_case`, retornados como `Structured`) e `TArray<Escalar|Record>` (`Json`).

#### Validação e Ciclo de Vida

- **Registro tudo-ou-nada (`EAefosMCPAttributeError`)**: todos os métodos e tipos (inclusive campos de `record` de retorno) são validados antes de alterar o `TAefosMCPToolSet`. Qualquer erro informa `'Classe.Metodo'`, o parâmetro e o motivo, e nada é adicionado. Se `Register` falhar com `AOwnsInstance = True`, a instância **não** é liberada.
- **Tempo de vida da instância**: `Register` retorna um `TAefosMCPAttributeTools` pertencente ao `AToolSet`; destruí-lo remove apenas as ferramentas adicionadas por ele. Se a instância for `TComponent`, usa `FreeNotification` para remover as ferramentas automaticamente caso morra primeiro. Para `TObject` comum, garanta que ele sobreviva ao registro ou passe `AOwnsInstance = True`.
- **Parâmetros opcionais e `null`**: assim como no registro fluente, enviar `null` explícito para um parâmetro opcional é recusado (`-32602`) — omita o parâmetro quando não quiser informá-lo.

> [!WARNING]
> - **Decore uma classe de fachada feita para o agente**, nunca suas classes de domínio/negócio diretamente.
> - **Apenas métodos `public` ou `published`** são inspecionados via RTTI.
> - **Métodos invisíveis sem RTTI**: o Delphi não gera nenhuma RTTI para um método que use um tipo sem RTTI (por exemplo, uma enumeração com valores explícitos como `(a = 1, b = 5)`); esse método fica invisível e `Register` não consegue reportá-lo. Verifique `TAefosMCPAttributeTools.ToolCount` na inicialização da aplicação.
> - **Sem `Aefos.Comp.MCP.Attributes` no `uses`**, o compilador Delphi ignora atributos desconhecidos apenas com um *warning* e nenhuma ferramenta será registrada. Recomenda-se adicionar `{$WARN UNKNOWN_CUSTOM_ATTRIBUTE ERROR}` nas units com classes decoradas para transformar esse *warning* em erro de compilação (verificado no Delphi 13).
> - **Renomear um parâmetro** sem `[MCPParam('nome', ...)]` explícito altera o contrato JSON visto pelo agente.
> - **Com `MarshalToMainThread = False`**, chamadas ao objeto registrado podem ocorrer de forma concorrente em múltiplas threads.

---

### Validação em Tempo de Registro

Tanto o registro fluente quanto o registro por atributos validam todo o contrato **no momento do registro ou na ativação do servidor**:

1. **Nome Duplicado (`EAefosMCPDuplicateTool`)**:
   - Levantada imediatamente se uma ferramenta com o mesmo nome for registrada mais de uma vez no mesmo `TAefosMCPToolSet`. A propriedade `ToolName: string` da exceção identifica o identificador em conflito.
2. **Nome Fora do Padrão (`EAefosMCPInvalidToolName`)**:
   - Levantada imediatamente se o nome da ferramenta violar a especificação MCP (`^[a-zA-Z0-9_-]{1,64}$`, checado via `IsValidMCPToolName`). A propriedade `ToolName: string` indica o nome rejeitado.
3. **Ferramenta Sem Manipulador (`EAefosMCPMissingHandler`)**:
   - Disparada na chamada a `.Validate` ou quando o servidor é ativado (`TAefosMCPServer.Active := True` / `Start`). Se qualquer ferramenta habilitada não tiver um evento `.Execute(handler)` conectado, a inicialização falha imediatamente com `EAefosMCPMissingHandler`, evitando que o servidor suba em estado inconsistente.

---

### Acessores Tipados do Contexto (IAefosMCPToolContext)

Dentro do manipulador `TAefosMCPToolExecuteEvent`, o acesso aos argumentos enviados pela IA é feito através da interface `IAefosMCPToolContext`:

```pascal
procedure TFormERP.DoAjustarSaldo(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
var
  LSku: string;
  LQtd: Integer;
  LData: TDateTime;
begin
  // Leitura tipada estrita — levanta -32602 (Invalid Params) caso falte ou haja incompatibilidade
  LSku  := AContext.AsString('sku');
  LQtd  := AContext.AsInteger('quantidade');
  LData := AContext.AsDate('data_ajuste');
```

#### O Par Declarativo: Ensinando e Lendo

Existe um casamento perfeito entre a definição do parâmetro e a leitura do contexto:
- No registro: `.Param('data_ajuste', 'Data contábil do ajuste').AsDate.Required`  
  Informa ao agente o schema JSON `type: "string", format: "date"` (ensina o modelo a enviar o formato ISO `YYYY-MM-DD`).
- Na execução: `LData := AContext.AsDate('data_ajuste');`  
  Faz o parse automático da string ISO recebida para `TDateTime` nativo do Delphi/FPC.

#### Métodos de Acesso Tipado (`IAefosMCPToolContext`)

| Método | Tipo de Retorno | Comportamento |
|---|---|---|
| `AsString(AName)` | `string` | Retorna o valor como texto |
| `AsInteger(AName)` | `Integer` | Converte o valor para inteiro de 32 bits |
| `AsInt64(AName)` | `Int64` | Converte o valor para inteiro de 64 bits |
| `AsFloat(AName)` | `Double` | Converte o valor para ponto flutuante |
| `AsBoolean(AName)` | `Boolean` | Converte o valor para booleano |
| `AsDate(AName)` | `TDateTime` | Converte string ISO `YYYY-MM-DD` para `TDateTime` |
| `AsDateTime(AName)` | `TDateTime` | Converte string ISO 8601 completa para `TDateTime` |
| `AsObject(AName)` | `TJSONObject` | Retorna o nó como objeto JSON |
| `AsArray(AName)` | `TJSONArray` | Retorna o nó como array JSON |

#### Quem Está Chamando

- `GetPrincipal: string`: o nome que o seu `OnAuthenticate` devolveu em `APrincipal`. Sem esse evento, vale `bearer`, `apikey` ou `anonymous`. Nunca vem de um cabeçalho do cliente.
- `GetSessionId: string`: o `Mcp-Session-Id` da chamada; vazio em chamadas dentro do próprio processo (`ProcessFrame`).

#### Variantes com Fallback (`XxxOr`)

Caso um parâmetro opcional não tenha sido informado pelo modelo, utilize as variantes com valor padrão embutido, evitando condicionais manuais:
- `StringOr(AName, ADefault: string): string`
- `IntegerOr(AName, ADefault: Integer): Integer`
- `FloatOr(AName, ADefault: Double): Double`
- `BooleanOr(AName, ADefault: Boolean): Boolean`
- `DateTimeOr(AName, const ADefault: TDateTime): TDateTime`

Outros métodos do contexto:
- **`Has(const AName: string): Boolean`**: Verifica se o parâmetro foi transmitido na requisição.
- **`RawParams: TJSONObject`**: Retorna os parâmetros JSON brutos.
- **`GetCallerToken: string`**: Retorna o token de autenticação utilizado pelo cliente MCP.
- **`GetRemoteAddress: string`**: Retorna o endereço IP de origem da chamada HTTP.
- **`GetServerName: string`**: Retorna o nome do servidor MCP emissor.
- **`MarshalToMainThread(const AProc: TAefosMCPMainThreadProc)`**: Executa rotinas síncronas na thread principal da aplicação quando `MarshalToMainThread` estiver ativo.

---

### Construtor Fluente de Resultado (TAefosMCPJson)

Para retornar respostas estruturadas ao modelo em `AResult: TAefosMCPToolResult`, a suite disponibiliza a API fluente `TAefosMCPToolResult.Build` (via record helper de `TAefosMCPToolResult`) ou `TAefosMCPJson.Build`.

> [!NOTE]
> **Decisão Arquitetural Consciente**: O construtor fluente de JSON utiliza sobrecargas tipadas explícitas (`string`, `Integer`, `Int64`, `Double`, `Boolean`, `TJSONValue`, `TDateTime`), **sem o uso de `TValue`**. Essa escolha técnica deliberada garante que o núcleo permaneça estritamente desacoplado de RTTI e 100% compatível entre Delphi e Free Pascal.

```pascal
procedure TFormERP.DoConsultarEstoque(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Build
    .Add('sku', AContext.AsString('sku'))
    .Add('saldo_disponivel', 150)
    .Add('bloqueado', False)
    .AddDate('data_posicao', Date)
    .AddDateTime('atualizado_em', Now)
    .BeginObject('armazem')
      .Add('codigo', 'CENTRAL')
      .Add('descricao', 'Depósito Matriz')
    .EndObject
    .Done;
end;
```

Para arrays e listas de registros (`Rows`):

```pascal
AResult := TAefosMCPToolResult.Build
  .Rows('pedidos')
    .Row
      .Add('id', 101)
      .Add('total', 1500.50)
    .EndRow
    .Row
      .Add('id', 102)
      .Add('total', 420.00)
    .EndRow
  .EndRows
  .Done;
```

#### Integração Desacoplada com DataSets (`FromDataSet`)

Para serializar `TDataSet` diretamente na saída MCP sem acoplar o núcleo ao framework de banco de dados, utilize a unit especializada `Aefos.Comp.MCP.Json.DataSet`. 

Ao declarar essa unit no `uses`, o conversor de dataset é automaticamente registrado (`RegisterAefosMCPDataSetConverter`), habilitando o método fluente `.FromDataSet`:

```pascal
uses
  Aefos.Comp.MCP.Json,
  Aefos.Comp.MCP.Json.DataSet;

procedure TFormERP.DoListarClientes(Sender: TObject; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPToolResult);
begin
  AResult := TAefosMCPToolResult.Build
    .Add('status', 'ok')
    .FromDataSet('registros', QryClientes)
    .Done;
end;
```

A unit também fornece funções utilitárias diretas:
- **`ToolResultFromDataSet(ADataSet: TDataSet; const AArrayName: string = 'items'): TAefosMCPToolResult`**: Converte todo o dataset diretamente em um resultado MCP contendo o array JSON.
- **`PopulateRowsFromDataSet(const ARowsBuilder: IAefosMCPJsonRowsBuilder; ADataSet: TDataSet)`**: Preenche um construtor de linhas existente a partir dos campos do dataset.
- **`DataSetToJsonArray(ADataSet: TDataSet): TJSONArray`**: Converte os registros do dataset em uma instância de `TJSONArray`.

> [!NOTE]
> As duas units de DataSet (`Aefos.Comp.MCP.Json.DataSet` e
> `Aefos.Comp.AI.DataSet`) **fazem parte do pacote instalável**, tanto no Delphi
> (que por isso declara `dbrtl` no `requires`) quanto no Lazarus. Elas vivem em
> units separadas para que o **núcleo** nunca dependa de banco de dados — quem
> consome os fontes sem DB simplesmente não as declara no `uses`; quem instala o
> pacote já encontra o `.FromDataSet` pronto.

---

### Tipos de resposta

Além dos construtores clássicos (`TAefosMCPToolResult.Text`, `Json`, `Error`, `Image`), o registro `TAefosMCPToolResult` suporta múltiplos itens de conteúdo (`Items: TAefosMCPContentItems`) e conteúdo estruturado (`StructuredJson: string`), conforme a especificação MCP `2025-06-18`:

- **Múltiplos conteúdos no mesmo resultado**:
  - `AddText(AText)`
  - `AddImage(ABase64Data, AMimeType)` / `AddImage(ABytes, AMimeType)`
  - `AddAudio(ABase64Data, AMimeType = 'audio/wav')` / `AddAudio(ABytes, AMimeType = 'audio/wav')` (ou `TAefosMCPToolResult.Audio(...)`)
  - `AddResourceLink(AUri, AName, ADescription = '', AMimeType = '')`
  - `AddEmbeddedText(AUri, AText, AMimeType = 'text/plain')`
  - `AddEmbeddedBlob(AUri, ABase64Data, AMimeType = 'application/octet-stream')` / `AddEmbeddedBlob(AUri, ABytes, AMimeType)`
  A função `AefosMCPBytesToBase64(ABytes)` converte `TBytes` em Base64 de linha única (sem quebras de linha).
- **Saída estruturada (`structuredContent`)**:
  - `TAefosMCPToolResult.Structured(AJson)` / `Structured(AValue: TJSONObject; AOwnsValue: Boolean = False)` e `TAefosMCPJson.Build...DoneStructured` preenchem `Content` (cópia textual) e `StructuredJson` com o mesmo objeto JSON.
  - Quando a ferramenta declara `outputSchema` (via `OutputParams` ou `.Output(...)`), um retorno `TAefosMCPToolResult.Json(...)` também é promovido automaticamente para `structuredContent` e validado (campos obrigatórios e tipos). Em caso de divergência, o servidor registra a execução na auditoria com `Success = False` e responde erro JSON-RPC `-32603`.

---

### MCP Apps (interface no chat)

O suporte a **MCP Apps** (`io.modelcontextprotocol/ui`, especificação estável `2026-01-26`) permite que uma tool retorne dados estruturados e seja renderizada como uma interface HTML5 interativa diretamente dentro do chat do host (gráficos, painéis, formulários), sem perder a compatibilidade com clientes somente texto.

#### Exemplo (registro fluente + recurso com opções `Ui`)

```pascal
// 1. Recurso estático HTML5 com esquema ui:// e MIME exato
LRes := ResourceSet.Resources.Add;
LRes.Uri := 'ui://aefos-demo/stock-chart';
LRes.Name := 'Stock Chart UI';
LRes.MimeType := AEFOS_MCP_APP_MIME_TYPE; // 'text/html;profile=mcp-app'
LRes.FileName := 'stock-chart.html';
LRes.Ui.PrefersBorder := mubYes;
LRes.Ui.ConnectDomains.Add('https://api.exemplo.com');

// 2. Tool vinculada ao recurso via .Ui(...)
ToolSet.Fluent
  .Add('stock_chart', 'Estoque por filial com gráfico interativo')
  .Param('product', 'Produto').AsString.Optional
  .Ui('ui://aefos-demo/stock-chart')
  .UiVisibility([muvModel, muvApp]) // padrão; omitido no JSON quando igual ao padrão
  .Risk(mrlReadOnly)
  .Execute(DoStockChart);
```

No `DoStockChart`, retorne `TAefosMCPToolResult.Structured(...)` (que preenche `structuredContent` para a UI) mantendo um resumo textual em `Content` como fallback obrigatório.

#### Regras obrigatórias

- **Esquema `ui://` e MIME exato**: toda UI deve usar URI iniciada por `ui://` e `MimeType = 'text/html;profile=mcp-app'` (`AEFOS_MCP_APP_MIME_TYPE`). Em `TAefosMCPServer.Start`, toda tool com `UiResourceUri` exige que o recurso estático `ui://` correspondente esteja registrado (caso contrário, levanta `EAefosMCPError`).
- **Fallback em texto obrigatório**: uma tool com UI deve continuar retornando `content` textual significativo para clientes sem suporte visual; `structuredContent` transporta os dados para a interface HTML.
- **Visibilidade (`UiVisibility`)**: `[muvModel]` (apenas o modelo chama), `[muvApp]` (apenas a UI chama via host) ou `[muvModel, muvApp]` (padrão). Conjunto vazio é recusado.
- **CSP e permissões**: por padrão, o host bloqueia rede e recursos externos no iframe da App. Liste explicitamente em `Ui.ConnectDomains`, `ResourceDomains`, `FrameDomains` e `BaseUriDomains` os domínios que o HTML precisa acessar, e declare em `Ui.Permissions` apenas o necessário (`mupCamera`, `mupMicrophone`, `mupGeolocation`, `mupClipboardWrite`).
- **Sem filtragem por capacidade do cliente**: o servidor não filtra `_meta` com base em `capabilities.extensions["io.modelcontextprotocol/ui"].mimeTypes`; hosts sem suporte a MCP Apps simplesmente ignoram `_meta` e usam o fallback em `content`.

#### Demo

Veja `components\demos\MCP-Apps\AefosMcpAppsDemo.dpr` e `components\demos\MCP-Apps\stock-chart.html`: servidor HTTP na porta `8766` (token `demo-token`) expondo a tool `stock_chart` vinculada a `ui://aefos-demo/stock-chart`, com protocolo `ui/initialize`, `ui/notifications/initialized` e `ui/notifications/tool-result` via `window.parent.postMessage` (e dados de exemplo após 2 s quando aberto diretamente no navegador).

---

### Escopos por usuário

O servidor MCP suporta **escopos por usuário** no estilo OAuth (`scope`), controlando quem enxerga e quem pode invocar cada tool, prompt, resource ou resource template.

#### Modelo de escopos

- Um chamador possui um conjunto de escopos (`TAefosMCPRequestContext.Scopes`): uma string com tokens separados por espaço em branco (espaço, tab, CR ou LF).
- Os tokens são **sensíveis a maiúsculas e minúsculas** (*case-sensitive*) e comparados por token inteiro (`sales` não satisfaz `sales.write`, nem o contrário).
- O token `*` concede acesso a **todos** os escopos.
- Um item sem escopo exigido (`RequiredScopes = ''`) é visível para **todos**, mantendo o comportamento anterior. Quando há escopos exigidos, o chamador precisa possuir **todos** os tokens declarados (ou `*`).

#### Declarando `RequiredScopes` e `.Scopes(...)`

- **Declarativo**: `TAefosMCPToolItem`, `TAefosMCPPromptItem` e `TAefosMCPResourceItem` possuem a propriedade publicada `RequiredScopes: string` (padrão vazio). Em um resource template, o `RequiredScopes` vale para toda URI que casar com o template.
- **Fluente**: `IAefosMCPToolBuilder` e `IAefosMCPPromptBuilder` oferecem `.Scopes('sales admin')`.

#### Coleção `Users`, `AuthToken`, anônimo e `OnResolveScopes`

- `TAefosMCPServer.Users` (`TAefosMCPUserCollection` de `TAefosMCPUserItem`) define usuários com `Name`, `Token`, `Scopes` e `Enabled` (padrão `True`).
  > [!WARNING]
  > Tokens gravados no `.dfm` / `.lfm` são legíveis por qualquer pessoa com acesso ao código-fonte. Prefira preencher `Users` em tempo de execução a partir da sua configuração segura.
- **Atualização em tempo de execução (`ReloadUsers`)**: o servidor lê um snapshot interno dos usuários habilitados criado em `Start`. Para adicionar, remover, alterar ou desabilitar usuários em `Users` enquanto o servidor estiver ativo, altere `Users` em tempo de execução e chame `ReloadUsers`. Se a lista estiver inválida, `ReloadUsers` levanta `EAefosMCPError` e mantém o snapshot anterior.
- **Validação de `Users`**: em `Start` e `ReloadUsers`, usuários habilitados não podem ter `Name` ou `Token` vazios, `Token` repetido, `Name` duplicado (comparação sem distinção de maiúsculas/minúsculas) nem usar os nomes reservados `'bearer'`, `'apikey'` ou `'anonymous'`.
- **Ordem de autenticação** (`IAefosMCPAuthenticatorEx.AuthenticateWithScopes`):
  1. `OnAuthenticate` atribuído: autentica como antes, iniciando `Scopes` vazio (`''`).
  2. Caso contrário, havendo ao menos um usuário habilitado em `Users`: bearer token ou `X-API-Key` igual ao `Token` de um usuário habilitado define `Principal = Name` e `Scopes` do usuário.
  3. Se `AuthToken` não estiver vazio e corresponder ao token enviado: `Principal` é `'bearer'` ou `'apikey'` e `Scopes = '*'` (acesso total do proprietário).
  4. Sem correspondência quando há usuário habilitado ou `AuthToken` configurado: recusa (`401 Unauthorized`).
  5. Sem autenticação configurada: `Principal = 'anonymous'` e `Scopes = ''`.
- `OnResolveScopes` (quando atribuído) é chamado após a autenticação bem-sucedida e tem a palavra final sobre `AScopes`.

#### Inspecionando escopos na tool (`IAefosMCPToolContextScopes`)

Dentro de uma tool, recurso ou prompt, você pode consultar os escopos do chamador via `Supports(AContext, IAefosMCPToolContextScopes, LScopes)`:
- `LScopes.GetScopes`: retorna a string de escopos do chamador.
- `LScopes.HasScope('admin')`: verifica se o chamador possui o(s) escopo(s) informado(s).

#### Invisibilidade e cache

- **Invisibilidade**: itens que o chamador não pode usar são omitidos de `tools/list`, `prompts/list`, `resources/list` e `resources/templates/list`. Chamadas diretas (`tools/call`, `prompts/get`, `resources/read`) respondem **exatamente** como se o item não existisse (`Unknown tool: X`, `Unknown prompt: X`, `Resource not found: X`), **antes** da validação de argumentos (evitando vazamento de schema). No `tools/call`, é registrado um evento de auditoria com `Success = False` e mensagem `'Insufficient scope'`.
- **Cache**: quando qualquer item registrado declara um escopo não vazio, respostas cacheáveis do protocolo moderno (`server/discover`, as quatro listas e `resources/read`) passam a usar `cacheScope = "private"`, mesmo que `CachePublic` seja `True`.

---

### Provisionamento Zero-Config (TAefosMCPProvision)

A suite inclui um motor de auto-configuração de clientes de IA para eliminar o trabalho manual de editar arquivos JSON/TOML de configuração de MCP.

#### Métodos de Classe

```pascal
// Gera a URL completa do endpoint
LUrl := TAefosMCPProvision.BuildEndpointUrl('127.0.0.1', 8765, '/mcp');

// Retorna o caminho de configuração padrão do cliente no sistema operacional
LConfigPath := TAefosMCPProvision.ResolveDefaultConfigPath(mctAntigravity);

// Gera a string do JSON ou TOML configurado
LConfigText := TAefosMCPProvision.BuildClientConfigText(mctClaudeCode, 'erp-local', LUrl, 'meu-token');

// Escreve direto no arquivo de configuracao do cliente. Este e um metodo de
// INSTANCIA do componente (nao de classe): chame no servidor que voce largou
// no formulario, nao no tipo.
LArquivoGravado := AefosMCPServer1.InstallClientConfig(mctAntigravity, 'meu-erp');
```

#### Alvos de Clientes Suportados (`TAefosMCPClientTarget`)

| Enumerador | Software Alvo | Localização do Arquivo de Configuração | Formato |
|---|---|---|---|
| `mctAntigravity` | Google Antigravity | `%USERPROFILE%\.gemini\antigravity\mcp_config.json` | JSON |
| `mctClaudeCode` | Claude Code CLI | `%USERPROFILE%\.claude.json` | JSON |
| `mctCursor` | Cursor IDE | `%USERPROFILE%\.cursor\mcp.json` | JSON |
| `mctCodex` | Codex CLI | `%USERPROFILE%\.codex\config.toml` | TOML |

---

## 5. Guardiões e Níveis de Permissão (Regra #1 no ERP)

> [!IMPORTANT]
> **A Regra #1 da Aefos**: Toda ferramenta de mutação é sua própria guardiã. O estado do sistema deve corresponder estritamente à intenção da IA antes de qualquer execução destrutiva ou de escrita.

No ambiente de ERP, um agente autônomo não pode executar um cancelamento de nota, estorno financeiro ou baixa de estoque sem verificar condições prévias ou obter autorização do operador humano.

```
                  ┌──────────────────────────────┐
                  │    Chamada MCP tools/call    │
                  └──────────────┬───────────────┘
                                 │
                                 ▼
                  ┌──────────────────────────────┐
                  │   1. TAefosMCPPermissionGuard│  Políticas: mppAllowAll,
                  │      (Nível de Risco & HITL) │  mppAskOnDestructive, etc.
                  └──────────────┬───────────────┘
                                 │ Permitido
                                 ▼
                  ┌──────────────────────────────┐
                  │   2. TAefosMCPGuardSet       │  - mgkRequirePriorTool
                  │      (Guardiões de Estado)   │  - mgkRateLimit
                  └──────────────┬───────────────┘  - mgkCustom
                                 │
                    ┌────────────┴────────────┐
                    │ Aprovado                │ Bloqueado
                    ▼                         ▼
          ┌───────────────────┐    ┌───────────────────────────────────┐
          │ Execução da Tool  │    │ Retorno do Erro Estruturado       │
          │ (Regra de Negócio)│    │ Código -32004 com Recovery Hint   │
          └───────────────────┘    └───────────────────────────────────┘
```

### TAefosMCPGuardSet e IAefosMCPToolGuard

A interface `IAefosMCPToolGuard` rege qualquer guardião no ciclo de vida da engine:

```pascal
type
  IAefosMCPToolGuard = interface
    ['{7F43E321-3C1A-4A5E-9B9D-1A7D2A3F4005}']
    function GetName: string;
    function GetTargetTool: string;
    function GetInstruction: string;
    function Check(const AToolName: string; const AParams: TJSONObject;
      const AContext: IAefosMCPToolContext): TAefosMCPGuardResult;
  end;
```

### Guardiões Prontos da Suite

1. **`mgkRequirePriorTool` (`TAefosMCPRequirePriorToolGuard`)**:
   - Exige que uma ferramenta prévia tenha sido invocada antes da ferramenta alvo dentro de uma janela de tempo (ex: exige `consultar_estoque` antes de `baixar_estoque`).
   - Vale por cliente: a consulta feita por um não libera o outro. O cliente é reconhecido pelo usuário autenticado e pelo `Mcp-Session-Id`, que ele precisa devolver em cada chamada, como manda a especificação.
   - Na criação manual do guardião, a função de histórico recebe também o `AContext`; use `Engine.HasToolBeenExecutedByCaller`.
2. **`mgkRateLimit` (`TAefosMCPRateLimitGuard`)**:
   - Impede que uma ferramenta seja executada mais de `MaxCalls` vezes dentro de um intervalo de `WindowSeconds` segundos (proteção contra loops infinitos de agentes).
   - O limite é do servidor inteiro, de propósito: se fosse por sessão, bastaria trocar de sessão para escapar dele.
3. **`mgkCustom` (`TAefosMCPStateGuard`)**:
   - Permite plugar um evento Delphi (`OnCheck`) para inspecionar o estado da aplicação antes da chamada.
4. **`TAefosMCPPermissionGuard`**:
   - Guardião integrado automaticamente pelo `TAefosMCPServer` que gerencia políticas de permissão e Human-In-The-Loop (HITL).

#### Exemplo Prático de Configuração de Guardiões

```pascal
var
  LGuard: TAefosMCPGuardItem;
begin
  AefosMCPGuardSet1.Server := AefosMCPServer1;

  // 1. Exige consulta prévia de saldo antes da transferência bancária
  LGuard := AefosMCPGuardSet1.Guards.Add;
  LGuard.Name := 'guard_saldo_antes_transferir';
  LGuard.TargetTool := 'transferir_fundos';
  LGuard.GuardKind := mgkRequirePriorTool;
  LGuard.RequiredPriorTool := 'consultar_saldo';
  LGuard.Instruction := 'Consulte o saldo da conta de origem antes de transferir.';
  LGuard.RecoveryHint := 'Invoque consultar_saldo passando o id_conta e tente novamente.';

  // 2. Impede cadastro de cliente se uma tela de edição estiver aberta
  LGuard := AefosMCPGuardSet1.Guards.Add;
  LGuard.Name := 'guard_trava_edicao';
  LGuard.TargetTool := 'criar_cliente';
  LGuard.GuardKind := mgkCustom;
  LGuard.Instruction := 'Não crie novos clientes enquanto o formulário estiver em edição.';
  LGuard.OnCheck := DoChecarFormularioEmEdicao;

  AefosMCPGuardSet1.SyncGuards;
end;

procedure TFormERP.DoChecarFormularioEmEdicao(Sender: TObject;
  const AToolName: string; const AParams: TJSONObject;
  const AContext: IAefosMCPToolContext; var AResult: TAefosMCPGuardResult);
begin
  if FormCliente.EmEdicao then
    AResult := TAefosMCPGuardResult.Deny(
      'registro-em-edicao',
      'O operador humano está editando um cliente no momento.',
      'Aguarde a finalização do cadastro em tela pelo usuário.',
      '')
  else
    AResult := TAefosMCPGuardResult.Allow;
end;
```

---

### Níveis de Risco e Políticas de Permissão

#### Níveis de Risco de Ferramenta (`TAefosMCPRiskLevel`)

- `mrlReadOnly`: Consultas e leituras sem efeito colateral (ex: `consultar_preco`).
- `mrlWrite`: Operações seguras de inserção ou alteração (ex: `criar_contato`).
- `mrlDestructive`: Operações críticas com impacto financeiro ou exclusão (ex: `cancelar_pedido`, `estornar_titulo`).
- `mrlAdmin`: Operações administrativas do sistema (ex: `reiniciar_servidor`).

#### Como o Risco Vira `annotations` no `tools/list`

Quando o risco é declarado explicitamente (`.Risk(...)` ou atribuição a `TAefosMCPToolItem.RiskLevel`, ou `Server.SetToolRiskLevel` em ferramentas customizadas), o `tools/list` anuncia o objeto `annotations`:
- `readOnlyHint`: `True` para `mrlReadOnly`; `False` para os demais níveis.
- `destructiveHint`: `True` para `mrlDestructive` e `mrlAdmin`; `False` para `mrlReadOnly` e `mrlWrite`.
- `idempotentHint: true` quando `Idempotent = True`.
- `openWorldHint: false` quando `OpenWorld = False`.

Ferramentas cujo risco **não** foi declarado não recebem dicas de risco em `annotations` (evitando anunciar uma ferramenta de escrita como somente leitura por omissão).

#### Políticas de Permissão do Servidor (`TAefosMCPPermissionPolicy`)

- `mppAllowAll`: Permite todas as chamadas sem confirmação interativa.
- `mppAskOnDestructive`: Solicita permissão apenas para ferramentas de nível `mrlDestructive` e `mrlAdmin`.
- `mppAskOnWrite`: Solicita permissão para ferramentas de nível `mrlWrite`, `mrlDestructive` e `mrlAdmin`.
- `mppAskAll`: Exige confirmação humana para toda e qualquer chamada.
- `mppReadOnlyOnly`: Rejeita automaticamente qualquer operação de escrita ou destrutiva.

#### Decisão de Permissão (`TAefosMCPPermissionDecision`)

No evento `OnRequestPermission`, sua interface pode exibir um diálogo e definir:
- `mpdAllowOnce`: Autoriza somente a execução atual.
- `mpdAllowSession`: Autoriza esta ferramenta para as próximas chamadas do mesmo cliente: mesma sessão (`Mcp-Session-Id`) e mesmo usuário autenticado. Outro cliente conectado é perguntado de novo.
- `mpdDeny`: Bloqueia a execução.

---

### Auto-Documentação e Erro Estruturado -32004

#### Auto-Documentação no `tools/list`

Quando um guardião é anexado a uma ferramenta, o `TAefosMCPEngine` injeta automaticamente no final da descrição da ferramenta no retorno do `tools/list`:

```
[GUARD] Consulte o saldo da conta de origem antes de transferir.
```

Isso instrui o modelo LLM sobre os pré-requisitos antes mesmo dele planejar a chamada.

#### Erro Estruturado `-32004` (`AEFOS_MCP_ERR_GUARD_BLOCKED`)

Se o modelo ignorar a instrução e violar a regra do guardião, a chamada é abortada sem tocar no banco de dados e retorna o erro estruturado:

```json
{
  "jsonrpc": "2.0",
  "id": 4,
  "error": {
    "code": -32004,
    "message": "Tool \"transferir_fundos\" requires calling \"consultar_saldo\" first.",
    "data": {
      "reason_code": "prerequisite-missing",
      "recovery_hint": "Invoque consultar_saldo passando o id_conta e tente novamente.",
      "suggested_tool": "consultar_saldo",
      "guard": "guard_saldo_antes_transferir"
    }
  }
}
```

O agente AI recebe a dica de recuperação (`recovery_hint`) e se autocorrige na rodada seguinte.

---

## 6. Lado Cliente de IA (Estilo FireDAC)

O cliente de IA da Aefos adota a arquitetura de desacoplamento consagrada do FireDAC:

```
┌────────────────────────────────────────────────────────┐
│                   TAefosAIConnection                   │
│   - SendPrompt / SendPromptAsync                       │
│   - Histórico de Conversação (KeepHistory)             │
│   - Sincronização com MainThread (SynchronizeEvents)   │
│   - Injeção de Servidor MCP (MCPServer)                │
└───────────────────────────┬────────────────────────────┘
                            │ ProviderLink
                            ▼
               ┌────────────────────────┐
               │  TAefosAIProviderLink  │
               └────────────┬───────────┘
         ┌──────────────────┼──────────────────┐
         ▼                  ▼                  ▼
┌──────────────────┐┌──────────────────┐┌──────────────────┐
│TAefosAIOllamaLink││TAefosAIOpenAILink││ TAefosAIACPLink  │
│  (Ollama Local)  ││ (OpenAI / Cloud) ││(agy.exe / Stdio) │
└──────────────────┘└──────────────────┘└──────────────────┘
```

### TAefosAIConnection

#### Propriedades Publicadas

- `ProviderLink: TAefosAIProviderLink`: Componente DriverLink responsável pela comunicação física com o backend.
- `MCPServer: TAefosMCPServer`: Servidor MCP local cujas ferramentas e URL serão injetadas nas requisições do agente.
- `Model: string`: Nome do modelo (ex: `'llama3.2'`, `'gpt-4o'`, `'gemini-2.0-flash'`). Se vazio, utiliza o `DefaultModel` do Link.
- `SystemPrompt: string`: Instrução de sistema fixa enviada no início do diálogo.
- `Temperature: Double`: Criatividade do modelo (ex: `0.2` para respostas determinísticas, `0.7` para conversação).
- `MaxTokens: Integer`: Limite de tokens na resposta (`0` = sem limite forçado).
- `Connected: Boolean`: Conecta ou desconecta do provedor de IA.
- `KeepHistory: Boolean`: Se `True` (padrão), acumula as mensagens anteriores na sessão.
- `SynchronizeEvents: Boolean`: Se `True` (padrão), despacha `OnChunk`, `OnDone` e `OnError` na Main Thread da aplicação.

#### Métodos Principais

```pascal
procedure Connect;
procedure Disconnect;
function SendPrompt(const APrompt: string): string; // Chamada Síncrona
procedure SendPromptAsync(const APrompt: string);    // Chamada Assíncrona em Background
function SendMessage(const AMessage: TAefosAIMessage): string;
procedure SendMessageAsync(const AMessage: TAefosAIMessage);
function Ask(const APrompt: string = ''): IAefosAIAskBuilder; // Builder Fluente Multimodal
procedure Cancel;                                   // Cancela requisição em andamento
procedure ClearHistory;                             // Limpa histórico acumulado da sessão
function GetHistory: TArray<TAefosAIMessage>;       // Recupera mensagens da sessão
function SessionId: string;                         // Identificador único da sessão ativa
function ListModels(out AModels: TArray<string>; out AError: string): Boolean;
```

#### Eventos

- `OnChunk(Sender: TObject; const AChunk: TAefosAIChunk)`: Streaming em tempo real. `AChunk.Delta` contém o texto parcial gerado.
- `OnDone(Sender: TObject; const AFullText, ASessionId: string)`: Conclusão do processamento com texto integral.
- `OnError(Sender: TObject; const AError: string)`: Notificação de erro de comunicação ou recusa do modelo.

---

### Camada de Conversa Fluente (IAefosAIAskBuilder)

Para construir experiências ricas de chat dentro do ERP com suporte a anexos, imagens, arquivos e tabelas de banco de dados, o `TAefosAIConnection` fornece o método `.Ask(prompt)`, que retorna a interface `IAefosAIAskBuilder`:

```pascal
LConn.Ask('Por favor analise este pedido e a imagem do comprovante anexado:')
  .Text('Prioridade: ALTA')
  .Image('C:\ERP\comprovantes\recibo_1042.png')
  .File_('C:\ERP\pedidos\pedido_1042.pdf', 'application/pdf')
  .FromDataSet(QryItensPedido)
  .SendAsync;
```

#### Métodos do Builder Fluente (`IAefosAIAskBuilder`)

- **`.Text(const AText: string): IAefosAIAskBuilder`**: Anexa blocos de texto adicionais à mensagem.
- **`.Image(const AFilePath: string): IAefosAIAskBuilder`** / **`.Image(AStream: TStream; const AMimeType: string; const AFileName: string = ''): IAefosAIAskBuilder`**: Anexa imagens via caminho em disco ou stream em memória.
- **`.File_(const AFilePath: string; const AMimeType: string = ''): IAefosAIAskBuilder`** / **`.File_(AStream: TStream; const AFileName: string; const AMimeType: string = ''): IAefosAIAskBuilder`**: Anexa documentos ou arquivos binários arbitrários.
- **`.Attach(const AAttachment: TAefosAIAttachment): IAefosAIAskBuilder`**: Anexa uma estrutura customizada `TAefosAIAttachment` (`CreateImage`, `CreateFile`, `CreateText`).
- **`.FromDataSet(ADataSet: TObject): IAefosAIAskBuilder`**: Converte os registros de um `TDataSet` em tabela formatada em Markdown (via `Aefos.Comp.AI.DataSet.pas`) e a incorpora ao prompt.
- **`.Send: string`**: Executa o envio síncrono da mensagem, retornando o texto final da resposta.
- **`.SendAsync`**: Executa o envio assíncrono em background, disparando os eventos `OnChunk` (streaming) e `OnDone`.
- **`.BuildMessage: TAefosAIMessage`**: Constrói e retorna a estrutura `TAefosAIMessage` sem enviá-la.

#### O Que Cada Provedor Faz com o Anexo

Cada `TAefosAIProviderLink` traduz os anexos de forma nativa para o protocolo do seu backend:

- **OpenAI (`TAefosAIOpenAILink`)**: Converte a mensagem em conteúdo multipartes no padrão OpenAI (`type: "text"` e `type: "image_url"` com URI base64 no formato data-uri `data:<mime>;base64,<dados>`).
- **Ollama (`TAefosAIOllamaLink`)**: Popula o array nativo `images` do payload da API Ollama com a string base64 pura (crua, sem o prefixo data-uri).
- **ACP (`TAefosAIACPLink`)**: Estrutura as mensagens em blocos formais de protocolo `text`, `image` e `resource`, transmitidos via stdin/stdout para o subprocesso agente (`agy.exe`).

#### Garantia de Histórico no `OnDone`

> [!IMPORTANT]
> **Garantia de Persistência no ERP**: Quando o evento `OnDone` dispara, o turno de diálogo (mensagem do usuário com anexos + resposta do assistente) **JÁ está consolidado no histórico interno da conexão**.
> 
> Isso permite ler com total segurança `Conn.GetHistory` dentro do próprio evento `OnDone` para gravar o diálogo completo no banco de dados do ERP (ex: Firebird, PostgreSQL, Oracle, SQL Server), garantindo rastreabilidade e auditoria completas sem risco de perder o último turno:

```pascal
procedure TFormChatERP.DoAIConexaoDone(Sender: TObject; const AFullText, ASessionId: string);
var
  LHistorico: TArray<TAefosAIMessage>;
  LUltimaMsg: TAefosAIMessage;
begin
  // O turno já está no histórico neste momento!
  LHistorico := AIConexao.GetHistory;
  if Length(LHistorico) > 0 then
  begin
    LUltimaMsg := LHistorico[High(LHistorico)];
    GravarMensagemNoBancoERP(ASessionId, AIRoleToString(LUltimaMsg.Role), LUltimaMsg.Content);
  end;
end;
```

---

### DriverLinks Prontos (Ollama, OpenAI, ACP)

#### 1. TAefosAIOllamaLink (Modelos Locais)

Comunica-se via HTTP REST com instâncias locais ou de rede do Ollama.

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

    LResposta := LConn.SendPrompt('Liste os 3 principais princípios do Clean Code em tópicos.');
    ShowMessage(LResposta);
  finally
    LLink.Free;
    LConn.Free;
  end;
end;
```

#### 2. TAefosAIOpenAILink (APIs em Nuvem)

Comunica-se com a OpenAI ou qualquer endpoint compatível (ex: Azure OpenAI, Groq, vLLM, OpenRouter).

```pascal
var
  LConn: TAefosAIConnection;
  LLink: TAefosAIOpenAILink;
begin
  LConn := TAefosAIConnection.Create(nil);
  LLink := TAefosAIOpenAILink.Create(nil);
  try
    LLink.BaseUrl := 'https://api.openai.com/v1';
    LLink.ApiKey := 'sk-proj-...';
    LLink.DefaultModel := 'gpt-4o-mini';

    LConn.ProviderLink := LLink;
    LConn.Connect;

    // Chamada assíncrona com streaming (evento `of object`, compatível D10–D13 e FPC)
    LConn.OnChunk := DoTratarStreaming;

    LConn.SendPromptAsync('Analise o relatório de fechamento mensal.');
  finally
    // Destruição gerenciada pelo Form
  end;
end;
```

---

### Conexão com Antigravity CLI via ACP (agy.exe acp)

O `TAefosAIACPLink` conecta sua aplicação diretamente a subprocessos CLI via protocolo **ACP** (*Agent Client Protocol*) através dos canais de entrada e saída padrão (`stdin`/`stdout`).

Isso permite que seu software Delphi converse nativamente com o motor **`agy.exe acp`** do Antigravity:

```pascal
var
  LConn: TAefosAIConnection;
  LACPLink: TAefosAIACPLink;
begin
  LConn := TAefosAIConnection.Create(Self);
  LACPLink := TAefosAIACPLink.Create(Self);

  // Configura a execução do Antigravity CLI em modo ACP
  LACPLink.ExecutablePath := 'C:\Users\User\.gemini\bin\agy.exe';
  LACPLink.Arguments := 'acp';
  LACPLink.WorkingDirectory := 'D:\Ecossistema-Delphi\Aefos-AI';
  LACPLink.PassMcpEnv := True; // Repassa variáveis de ambiente MCP

  // Conecta ao ERP MCP Server existente
  LConn.MCPServer := AefosMCPServer1;
  LConn.ProviderLink := LACPLink;

  LConn.OnChunk := DoTratarStreaming;
  LConn.OnDone := DoConcluirPrompt;
  LConn.OnError := DoTratarErro;

  LConn.Connect;
  LConn.SendPromptAsync('Verifique se há pedidos pendentes no ERP e resuma os totais.');
end;
```

---

### Como Criar um Novo DriverLink (Herdando de TAefosAIProviderLink)

Para integrar um novo provedor de IA customizado (ex: Anthropic Claude nativo, Mistral ou um backend interno proprietário):

1. Crie uma classe que herde de `TAefosAIProviderLink`.
2. Implemente uma classe que satisfaça a interface `IAefosAIProvider`.
3. Sobrescreva os métodos `ProviderId` e `CreateProvider`.

```pascal
unit MinhaEmpresa.AI.Provider.Custom;

interface

uses
  SysUtils,
  Classes,
  Aefos.Comp.AI.Types,
  Aefos.Comp.AI.ProviderLink;

type
  TMeuCustomProvider = class(TInterfacedObject, IAefosAIProvider)
  private
    FBaseUrl: string;
    FApiKey: string;
    FConnected: Boolean;
  public
    constructor Create(const ABaseUrl, AApiKey: string);
    function ProviderId: string;
    function Connect(out AError: string): Boolean;
    procedure Disconnect;
    function IsConnected: Boolean;
    function SendPrompt(const ARequest: TAefosAIRequest;
      const AOnChunk: TAefosAIChunkCallback): Boolean;
    procedure Cancel;
    function ListModels(out AModels: TArray<string>; out AError: string): Boolean;
  end;

  TMeuCustomProviderLink = class(TAefosAIProviderLink)
  public
    constructor Create(AOwner: TComponent); override;
    function ProviderId: string; override;
    function CreateProvider: IAefosAIProvider; override;
  end;

implementation

{ TMeuCustomProvider }

constructor TMeuCustomProvider.Create(const ABaseUrl, AApiKey: string);
begin
  inherited Create;
  FBaseUrl := ABaseUrl;
  FApiKey := AApiKey;
end;

function TMeuCustomProvider.ProviderId: string;
begin
  Result := 'meu-custom';
end;

function TMeuCustomProvider.Connect(out AError: string): Boolean;
begin
  AError := '';
  FConnected := True;
  Result := True;
end;

procedure TMeuCustomProvider.Disconnect;
begin
  FConnected := False;
end;

function TMeuCustomProvider.IsConnected: Boolean;
begin
  Result := FConnected;
end;

function TMeuCustomProvider.SendPrompt(const ARequest: TAefosAIRequest;
  const AOnChunk: TAefosAIChunkCallback): Boolean;
var
  LChunk: TAefosAIChunk;
begin
  // Executa a chamada HTTP e devolve o texto
  LChunk.Delta := 'Resposta customizada do meu provedor';
  LChunk.FullText := LChunk.Delta;
  LChunk.Done := True;
  LChunk.SessionId := ARequest.SessionId;
  LChunk.Error := '';

  if Assigned(AOnChunk) then
    AOnChunk(LChunk);

  Result := True;
end;

procedure TMeuCustomProvider.Cancel;
begin
  // Cancela chamada se aplicável
end;

function TMeuCustomProvider.ListModels(out AModels: TArray<string>; out AError: string): Boolean;
begin
  SetLength(AModels, 1);
  AModels[0] := 'custom-v1';
  AError := '';
  Result := True;
end;

{ TMeuCustomProviderLink }

constructor TMeuCustomProviderLink.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  BaseUrl := 'https://api.minhaempresa.com.br/v1';
  DefaultModel := 'custom-v1';
end;

function TMeuCustomProviderLink.ProviderId: string;
begin
  Result := 'meu-custom';
end;

function TMeuCustomProviderLink.CreateProvider: IAefosAIProvider;
begin
  Result := TMeuCustomProvider.Create(BaseUrl, ApiKey);
end;

end.
```

### Cliente MCP (TAefosMCPClient)

O componente `TAefosMCPClient` (`Aefos.Comp.MCP.Client`, paleta **Aefos AI**) permite que aplicações Delphi e Lazarus consumam servidores MCP de terceiros seguindo o ciclo de vida da especificação `2025-06-18` (`initialize` seguido de `notifications/initialized`).

**Transportes suportados (`TransportKind`)**:
- **`mctHttp` (padrão — Streamable HTTP)**: envia `POST` para `Url` com `Accept: application/json, text/event-stream`, `Authorization: Bearer` (quando `BearerToken` está preenchido) e cabeçalhos extras em `Headers` (`Nome=Valor`). Após o `initialize`, envia `MCP-Protocol-Version` e `Mcp-Session-Id` (quando retornado pelo servidor). Respostas `application/json` e `text/event-stream` (SSE) são tratadas automaticamente; no `Disconnect`, envia `DELETE` com o `Mcp-Session-Id` (ignorando erros).
- **`mctStdio`**: inicia o processo filho (`Command`, `Arguments`, `WorkingDirectory`, `Environment`) reutilizando `TAefosACPStdioTransport` (`IAefosACPProcessTransport`), trocando mensagens JSON-RPC delimitadas por quebra de linha, ignorando logs fora do formato JSON-RPC e encerrando o processo no `Disconnect`.

**Exemplo de uso**:

```pascal
var
  LClient: TAefosMCPClient;
  LTools: TArray<TAefosMCPClientTool>;
  LRes: TAefosMCPClientToolResult;
begin
  LClient := TAefosMCPClient.Create(nil);
  try
    LClient.TransportKind := mctHttp;
    LClient.Url := 'http://127.0.0.1:8765/mcp';
    LClient.BearerToken := 'meu-token';
    LClient.Connect;

    LTools := LClient.ListTools; // pagina automaticamente via nextCursor
    LRes := LClient.CallTool('consultar_cliente', '{"id_cliente":42}');
    if not LRes.IsError then
      WriteLn(LRes.Text);
  finally
    LClient.Free;
  end;
end;
```

Também estão disponíveis `ListResources`, `ReadResource`, `ListPrompts`, `GetPrompt` e `Request(AMethod, AParamsJson)` para qualquer método JSON-RPC adicional.

**Tratamento de erros**:
- Falhas de transporte, HTTP ou JSON-RPC levantam `EAefosMCPClientError` (herda de `EAefosMCPError`), com `Code` igual ao código JSON-RPC (ex.: `-32602`) ou ao status HTTP (ex.: `401`).
- Quando uma ferramenta executa e retorna `isError: true`, `CallTool` **não** levanta exceção: retorna `LRes.IsError = True` com o texto em `LRes.Text`.

**Concorrência (threading)**:
- Todas as chamadas (`Connect`, `Disconnect`, `Request`, `ListTools`, `CallTool`, etc.) são serializadas por uma seção crítica interna (`TCriticalSection`), tornando seguro compartilhar uma mesma instância de `TAefosMCPClient` entre múltiplas threads.
- **Cliente e servidor no mesmo programa:** cada chamada do cliente espera a resposta parada na thread que chamou. Se essa thread for a principal e o `TAefosMCPServer` do mesmo programa estiver com `MarshalToMainThread = True` (o padrão), a ferramenta fica esperando a thread principal, que está esperando a ferramenta, e a chamada só termina no tempo limite. Nesse caso, ponha `MarshalToMainThread := False` no servidor ou faça a chamada do cliente numa thread de trabalho.

---

## 7. Demos e Testes Unitários

### ErpMcpDemo (Console)

Demonstração leve em modo console de um servidor ERP MCP completo:
- Localização: `components\demos\ERP-MCP\ErpMcpDemo.dpr`
- Demonstra:
  - Registro fluente de ferramentas via `GToolSet.Fluent.Add('inventory_ping'...)`, `get_customer` e `create_quote`.
  - Leitura de parâmetros fortemente tipados no contexto (`AContext.AsInteger`, `AsString`, `AsDate`, `StringOr`).
  - Registro de recurso JSON estático (`erp://system/version`) e dinâmico (`erp://catalog/summary`).
  - Auditoria em console (`OnAudit`).
  - Execução como servidor HTTP ativo com o parâmetro `--serve`.

### ErpMcpVisualDemo (VCL)

Demonstração interativa e visual rica para Delphi VCL:
- Localização: `components\demos\ERP-MCP-Visual\` (`ErpMcpVisualDemo.dpr`, `uErpVisualForm.pas`, `uErpVisualForm.dfm`)
- Demonstra:
  - Grid ao vivo de Produtos, Clientes e Pedidos com atualização automática após chamadas de agentes de IA.
  - Painel de controle de políticas de permissão interativas com confirmação humana (*Allow Once, Allow Session, Deny*).
  - Guardião `mgkRequirePriorTool` protegendo a emissão de pedidos sem verificação de estoque prévia.
  - Guardião de estado de tela `mgkCustom` bloqueando cadastro caso um registro esteja em edição.
  - Botão de provisionamento instantâneo do Google Antigravity com um clique.
  - **Nove tools registradas pela API fluente**, com leitura tipada no contexto e
    resultado montado pelo construtor fluente: `list_products`, `get_stock`,
    `update_stock`, `list_customers`, `create_customer`, `list_orders`,
    `create_order`, `cancel_order` e `list_orders_since` — esta última recebe
    `since` como `.AsDate`, que chega ao agente no esquema como
    `"type": "string", "format": "date"`.
  - **Chat do próprio ERP** (painel direito), usando a camada de conversa: combo de
    provedor (Ollama / OpenAI / ACP), caixa de pergunta, botão `Attach...` para
    imagem ou PDF, e a resposta chegando **em streaming** no memo. A conexão aponta
    `MCPServer` para o servidor do próprio demo, então o agente do outro lado
    enxerga as nove tools acima.
  - No `OnDone`, o demo lê `GetHistory` e registra no log
    `turn complete; history now holds N messages (read inside OnDone)` — a garantia
    de histórico, visível na tela.
  - Sem provedor de IA instalado o demo **continua abrindo e servindo MCP**: o chat
    avisa o que falta em uma linha, sem diálogo modal e sem exceção na tela.

### AefosComponentsTests (Suite com 42 Cenários)

Suite completa de testes automatizados com cobertura rigorosa de regressão:
- Localização: `components\tests\AefosComponentsTests.dpr`
- 37 Cenários de teste integrados:
  1. `Test 1`: Handshake, ping, unknown method, parse error...
  2. `Test 2`: TAefosMCPToolSet + validation + exceptions...
  3. `Test 3`: Component lifecycle safety (both destruction orders)...
  4. `Test 4`: TAefosMCPResourceSet (list, read, unknown URI)...
  5. `Test 6`: OnAuthorizeTool allow/deny + OnAudit...
  6. `Test 7`: End-to-end HTTP transport (AuthToken, 401/404/405/202/200, Synchronize)...
  7. `Test 8`: TAefosAIConnection FreeNotification lifecycle safety...
  8. `Test 9`: TAefosAIOllamaLink + TAefosAIConnection (NDJSON stream, KeepHistory, ListModels, error)...
  9. `Test 10`: TAefosAIOpenAILink + TAefosAIConnection (Bearer auth, SSE stream, ListModels, 401)...
  10. `Test 11`: TAefosAIACPLink + TAefosAIConnection + TAefosMCPServer...
  11. `Test 12`: OCP extensibility with custom TAefosAIProviderLink subclass...
  12. `Test 13`: MCP/AI Types, ToolSet/ResourceSet Assign/Enabled/FindByName/Image...
  13. `Test 14`: Aefos.Comp.MCP.Provision + CORS OPTIONS + Mcp-Session-Id...
  14. `Test 15`: TAefosAIHttpClient real HTTP round-trip...
  15. `Test 16`: TAefosACPStdioTransport real Windows child process...
  16. `Test 17`: Precondition, State & RateLimit Guards + TAefosMCPGuardSet...
  17. `Test 18`: Permission Levels (mppReadOnlyOnly, mppAskOnDestructive, AllowOnce/AllowSession/Deny)...
  18. `Test 20`: Server/Engine/ToolSet/Resource/Guard/HttpTransport edge cases...
  19. `Test 21`: AI Connection + Ollama + OpenAI edge cases...
  20. `Test 22`: TAefosAIACPLink / Provider error paths...
  21. `Test 23`: DateTime as first-class MCP type (fluent schema, parse, return, declarative format)...
  22. `Test 24`: IAefosMCPToolContext typed accessors (AsString, AsInteger, AsInt64, AsFloat, AsBoolean, AsDateTime, AsDate, AsObject, AsArray, XxxOr, Has, RawParams)...
  23. `Test 25`: MCP Fluent tool registration API...
  24. `Test 26`: Fluent JSON builder for tool result + DataSet adapter...
  25. `Test 27`: Conversation layer (Ask fluent builder, attachments, multimodality, FromDataSet)...
  26. `Test 28`: Origin allowlist, per-session permissions, and Principal propagation...
  27. `Test 29`: JSON string vs number, caller-scoped RequirePriorTool, and network binding guard...
  28. `Test 30`: Stdio transport (framing, UTF-8, auth, stop, real child process, provisioning)...
  29. `Test 31`: Tool results (multiple contents, audio, links, structured content, output schema, annotations)...
  30. `Test 32`: Rich schemas (enum, array items, nested objects, typed defaults)...
  31. `Test 33`: Prompts (list, get, template, arguments, errors, fluent)...
  32. `Test 34`: Resource templates, binary and file resources...
  33. `Test 35`: Protocol 2026-07-28...
  34. `Test 36`: Per-user scopes...
  35. `Test 37`: OAuth resource server...
  36. `Test 38`: HTTPS (Schannel)
  37. `Test 39`: Hosted HTTP dispatch

#### Totais Provados e Medidos em Teste

- **Delphi 13 e Delphi 12 (Win32)**: **1236/1236** asserções aprovadas.
- **FPC 3.2.2 i386 e x86_64**: **1236/1236** asserções aprovadas.

---

### Comandos de Compilação e Execução via Linha de Comando

#### 1. Compilação no Delphi (dcc32)

No terminal do Delphi (`rsvars.bat`), utilize o compilador `dcc32`.  
> [!IMPORTANT]
> O parâmetro `-NSSystem;Winapi;System.Win` é **obrigatório**: sem ele, o compilador de linha de comando não consegue resolver os namespaces padrão do Delphi (`System.SysUtils`, `System.Classes`, `Winapi.Windows`, etc.).

```powershell
# Compilar os testes unitários
dcc32 -B -Q -NSSystem;Winapi;System.Win -E"D:\Ecossistema-Delphi\Aefos-AI\components\tests" -I"D:\Ecossistema-Delphi\Aefos-AI\source\compat;D:\Ecossistema-Delphi\Aefos-AI\components\source\mcp;D:\Ecossistema-Delphi\Aefos-AI\components\source\ai" -U"D:\Ecossistema-Delphi\Aefos-AI\source\compat;D:\Ecossistema-Delphi\Aefos-AI\components\source\mcp;D:\Ecossistema-Delphi\Aefos-AI\components\source\ai" "D:\Ecossistema-Delphi\Aefos-AI\components\tests\AefosComponentsTests.dpr"

# Executar
& "D:\Ecossistema-Delphi\Aefos-AI\components\tests\AefosComponentsTests.exe"
```

```powershell
# Compilar o demo console (ERP-MCP)
dcc32 -B -Q -NSSystem;Winapi;System.Win -E"D:\Ecossistema-Delphi\Aefos-AI\components\demos\ERP-MCP" -I"D:\Ecossistema-Delphi\Aefos-AI\source\compat;D:\Ecossistema-Delphi\Aefos-AI\components\source\mcp;D:\Ecossistema-Delphi\Aefos-AI\components\source\ai" -U"D:\Ecossistema-Delphi\Aefos-AI\source\compat;D:\Ecossistema-Delphi\Aefos-AI\components\source\mcp;D:\Ecossistema-Delphi\Aefos-AI\components\source\ai" "D:\Ecossistema-Delphi\Aefos-AI\components\demos\ERP-MCP\ErpMcpDemo.dpr"

# Executar em modo servidor
& "D:\Ecossistema-Delphi\Aefos-AI\components\demos\ERP-MCP\ErpMcpDemo.exe" --serve
```

```powershell
# Compilar o demo visual VCL (ERP-MCP-Visual)
dcc32 -B -Q -NSSystem;Winapi;System.Win;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell -E"D:\Ecossistema-Delphi\Aefos-AI\components\demos\ERP-MCP-Visual" -I"D:\Ecossistema-Delphi\Aefos-AI\source\compat;D:\Ecossistema-Delphi\Aefos-AI\components\source\mcp" -U"D:\Ecossistema-Delphi\Aefos-AI\source\compat;D:\Ecossistema-Delphi\Aefos-AI\components\source\mcp" "D:\Ecossistema-Delphi\Aefos-AI\components\demos\ERP-MCP-Visual\ErpMcpVisualDemo.dpr"

# Executar
& "D:\Ecossistema-Delphi\Aefos-AI\components\demos\ERP-MCP-Visual\ErpMcpVisualDemo.exe"
```

#### 2. Compilação no Lazarus / Free Pascal (fpc)

Para compilar no Free Pascal, existem **duas instalações independentes**, cada uma com seu próprio `fpc.exe`:
- **FPC 32 bits (i386)**: `C:\lazarus\fpc\3.2.2\bin\i386-win32\fpc.exe`
- **FPC 64 bits (x86_64)**: `C:\lazarus64\fpc\3.2.2\bin\x86_64-win64\fpc.exe`

A compilação requer o modo `-Mdelphiunicode` e as unidades de busca `-Fu`.

> [!IMPORTANT]
> Mande cada compilador para uma **pasta de saída própria** (`-FE`). Os três
> binários têm o mesmo nome: se o `-FE` apontar para a pasta `tests`, a
> compilação do FPC **sobrescreve em silêncio** o executável do Delphi, e você
> passa a testar o binário errado sem perceber. O `-FE` também **não cria** a
> pasta — crie antes.


```powershell
# Compilar testes unitários no FPC 32 bits (i386)
New-Item -ItemType Directory -Force "D:\Ecossistema-Delphi\Aefos-AI\components\tests\out-fpc32" | Out-Null
C:\lazarus\fpc\3.2.2\bin\i386-win32\fpc.exe -Mdelphiunicode -Fu"D:\Ecossistema-Delphi\Aefos-AI\source\compat" -Fu"D:\Ecossistema-Delphi\Aefos-AI\components\source\mcp" -Fu"D:\Ecossistema-Delphi\Aefos-AI\components\source\ai" -FE"D:\Ecossistema-Delphi\Aefos-AI\components\tests\out-fpc32" "D:\Ecossistema-Delphi\Aefos-AI\components\tests\AefosComponentsTests.dpr"

# Compilar testes unitários no FPC 64 bits (x86_64)
New-Item -ItemType Directory -Force "D:\Ecossistema-Delphi\Aefos-AI\components\tests\out-fpc64" | Out-Null
C:\lazarus64\fpc\3.2.2\bin\x86_64-win64\fpc.exe -Mdelphiunicode -Fu"D:\Ecossistema-Delphi\Aefos-AI\source\compat" -Fu"D:\Ecossistema-Delphi\Aefos-AI\components\source\mcp" -Fu"D:\Ecossistema-Delphi\Aefos-AI\components\source\ai" -FE"D:\Ecossistema-Delphi\Aefos-AI\components\tests\out-fpc64" "D:\Ecossistema-Delphi\Aefos-AI\components\tests\AefosComponentsTests.dpr"

# Executar cada um na SUA pasta
& "D:\Ecossistema-Delphi\Aefos-AI\components\tests\out-fpc32\AefosComponentsTests.exe"
& "D:\Ecossistema-Delphi\Aefos-AI\components\tests\out-fpc64\AefosComponentsTests.exe"
```

---

## 8. Licença — Incorporação em Produtos Comerciais e Fechados

A suite é distribuída sob **GPL v3**, como todo o Aefos AI. Isoladamente, a GPL
obrigaria qualquer aplicação que incorporasse estas units a também ser GPL — o
que inviabilizaria o único trabalho para o qual a suite foi escrita. Por isso o
`components/` tem uma **exceção de incorporação** explícita, concedida sob a
**seção 7 da GPL v3** e redigida na seção 3 de
[`ADDITIONAL-PERMISSIONS.md`](../../ADDITIONAL-PERMISSIONS.md).

### 8.1 O que a exceção cobre (o "Components Runtime")

| arquivos | |
|---|---|
| `components/source/**` | servidor MCP, engine, transporte, guardiões, cliente de IA, provider links, registro da paleta |
| `components/package/**` | os `.dpk` do Delphi e os `.lpk` do Lazarus |
| `source/compat/Aefos.Compat.Json.pas` | o pacote runtime compila esta unit e não constrói sem ela |
| `source/compat/Aefos.Compat.JsonFormat.pas` | idem |

Fora dessa lista, nada: o plugin de IDE, o chat, o terminal, o instalador e o
cliente de licença seguem sob GPL pura.

### 8.2 O que você pode fazer

- **Incorporar** no seu aplicativo, em fonte ou compilado — linkagem estática ou
  dinâmica, compilando junto, ou distribuindo o fonte das units **dentro do
  fonte do seu produto**.
- **Modificar** as units para a necessidade do seu produto, **sem obrigação de
  publicar a alteração, de contribuir de volta, nem de oferecer o fonte
  correspondente dela a ninguém**.
- **Distribuir** o produto resultante **sob os termos que você escolher,
  inclusive proprietários e comerciais**.

Incorporar o Components Runtime assim **não impõe obrigação de licenciamento
nenhuma ao seu produto**. Seu código continua seu, e suas alterações também.

### 8.3 A única condição

A exceção **não vale** se o que você distribui for um **"Aefos-Class Product"** —
software oferecido a terceiros cuja função, inteira ou em parte distinguível,
seja dar ao *desenvolvedor* de software:

- assistente de IA, chat, harness de agente ou geração de código para programar;
- terminal, console ou executor de comandos de ambiente de desenvolvimento;
- servidor, cliente, ponte ou gateway MCP oferecido **como ferramenta de
  desenvolvimento** ou como tooling de IDE/editor;
- plugin, extensão ou add-in de IDE/editor que faça qualquer um dos acima.

O nome que você dá não muda nada, e o preço também não.

**Isso não proíbe você de construir um concorrente do Aefos.** Proíbe construir
um concorrente **fechado** com o código do Aefos. Quer concorrer? Pode, com
outro nome inclusive — mas sob **GPL v3 pura**: o fonte completo do seu produto
sai aberto, com os créditos da seção 4.

Um ERP, um PDV, um sistema de estoque, um prontuário de clínica ou um pacote
contábil que embarca um servidor MCP para um agente operá-lo **não é** um
Aefos-Class Product. É precisamente o caso que a exceção existe para atender.

### 8.4 Atribuição (seção 4 — a única obrigação)

**Sempre:** mantenha os avisos de copyright e os cabeçalhos de licença nos
arquivos do Aefos que você distribuir.

**Incorporando sob a exceção** (inclusive em produto proprietário): cite o Aefos
AI onde o seu produto já lista o software de terceiros que usa — tela "sobre",
tela de créditos/licenças, arquivo `NOTICE`/`THIRD-PARTY`, ou a documentação. À
sua escolha, em substância:

> Includes the Aefos AI Components Suite — Copyright © 2026 Isaque de Souza
> Pinheiro — https://github.com/ModernDelphiWorks/Aefos

Nada além disso: sem splash, sem selo na sua interface, sem menção no seu
marketing.

**Distribuindo um Aefos-Class Product** (ou qualquer derivado do Aefos sob GPL):
o crédito tem de ser **visível a quem usa** — tela "sobre", banner de abertura,
README ou documentação — e precisa dizer com clareza que o produto deriva do
Aefos AI e onde achar o fonte original. Dar nome próprio ao seu produto é seu
direito; esconder a origem não é.

### 8.5 O que a exceção não faz

- Não dá direito nenhum sobre os nomes **"Aefos AI"** / **"Aefos"** ou sobre o
  logo — ver [`TRADEMARK.md`](../../TRADEMARK.md).
- Não cobre nada fora da lista de 8.1.
- Não dispensa a atribuição de 8.4.
- Não concede direito sobre software de terceiros: bibliotecas que você combinar
  com a suite seguem as licenças delas.
