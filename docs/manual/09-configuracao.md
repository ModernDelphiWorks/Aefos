# 9. Configuração

A maior parte da configuração fica em **Tools → Options → Aefos**. Esta página resume
as opções e os arquivos envolvidos.

## Tools → Options → Aefos

| Opção | O que faz |
|-------|-----------|
| **Provedor / executor** | Escolhe o CLI de IA (Claude / Codex / Copilot / Gemini) |
| **Modelo** | Escolhe o modelo do provedor (lembrado por provedor) |
| **Sessão do Terminal** | Nome da sessão de MCP usada pelo Terminal (padrão: `plugin`) |
| **Test MCP** | Verifica se o CLI selecionado enxerga o servidor `aefos` |

### Test MCP

A ação **Test MCP** é **ciente do executor**: para o Claude, ela espera a palavra
"connected"; para os demais, considera "configurado" quando o servidor `aefos`
aparece na listagem do CLI. Use-a sempre que trocar de provedor ou suspeitar que o MCP
não está conectado.

## Tools → Options → Aefos → AI Flow

A página **AI Flow** controla como o agente trabalha dentro da IDE — vale para o
**Chat e o Terminal**. As explicações que antes ficavam na própria tela moram aqui,
para a janela de Options ficar enxuta.

### Tool permissions (permissões das ferramentas)

Controla os pop-ups de permissão das ferramentas que **alteram o projeto**
(criar / editar / apagar). **Leituras nunca pedem permissão.**

| Modo | O que faz |
|------|-----------|
| **Ask every time** (padrão) | Confirma cada ferramenta que altera algo. O mais seguro. |
| **Auto-approve edits, ask before destructive** | Edições de arquivo/código passam sem perguntar, mas ações **destrutivas** (apagar, sobrescrever, renomear, limpar) ainda confirmam. |
| **Auto-approve everything** | Nenhuma janela de permissão. |

> Mesmo no modo automático, **toda** auto-aprovação fica registrada no **log de
> auditoria** — você não perde a rastreabilidade. Voltar para *Ask every time* faz
> as janelas voltarem na hora.

### Agent edits (edições do agente)

- **Inline edit review** — como o diff inline do agente (`EditUnit`) é apresentado:
  *Wait for my approval* (mostra o diff vermelho/verde e espera Tab/Esc ou os botões
  na tela), *Preview then apply* (mostra rápido e aplica) ou *Apply silently* (sem
  diff). `Ctrl+Alt+R` alterna os modos ao vivo.
- **Agent auto-save edits** — quando ligado, o agente aplica uma sequência de edições
  sem parar (um diff ainda não resolvido é aceito para a próxima passar). Desligue
  para aprovar cada diff você mesmo na calha antes de o agente continuar.

### IDE behavior (comportamento da IDE)

- **Reload externally modified files without asking (silent reload)** — a IDE
  recarrega sozinha os arquivos alterados em disco (pelo agente, pelo CLI ou pelo git)
  sem a caixa *"o arquivo foi alterado, recarregar?"*. Um conflito real (mudança não
  salva no buffer + arquivo alterado em disco) ainda pergunta, por segurança. Pode
  exigir reiniciar o RAD Studio.

### Diagnostics (diagnóstico)

- **Enable WebView2 diagnostic trace** — ligue só se o painel do Chat aparecer em
  branco/preto, para capturar um log (`%TEMP%\aefos_comp.log`) e enviar ao suporte.
  Vale a partir da próxima abertura do Chat; deixe desligado caso contrário.

### Issue reporting (reportar problemas)

- **Let the agent report issues** — controla se o agente pode abrir a janela de
  **propor um bug/sugestão** do Aefos. Vem **desligado**: ligue quando quiser enviar
  feedback. Com ele off, o agente nunca consegue abrir o diálogo (nada de spam). Ao
  enviar, abre uma issue **pré-preenchida** no GitHub para você revisar — o agente
  nunca publica nada sozinho.

## Configuração de MCP (avançado)

O Aefos se auto-provisiona; em geral você **não precisa** editar nada à mão. Para
referência:

| Arquivo | Para quê |
|---------|----------|
| `%APPDATA%\Aefos\aefos-mcp.json` | **Configuração global de MCP** — o servidor `aefos` embutido + os seus servidores extras. Todos os CLIs apontam para este arquivo |
| `%APPDATA%\Aefos\mcp-bridge.ps1` | **Bridge** (ponte stdio ↔ named pipe) para CLIs que conectam pelo pipe |
| `.mcp.json` (na raiz do projeto) | Config de MCP **por-projeto**, gerada pela instalação para o Terminal |

> **Importante:** o `.mcp.json` é **por-máquina** — **não faça commit** dele no seu
> repositório.

### Servidores MCP extras

Se você usa outros servidores MCP, pode adicioná-los pelo modal **"MCP Servers"** —
eles são mesclados na configuração global e passam a valer para todos os CLIs.

## WebView2 (Markdown rico no Chat)

Para o Chat exibir Markdown formatado (com destaque de sintaxe), instale o **WebView2
Runtime**: <https://aka.ms/webview2>. Sem ele, o Chat usa um modo de texto simples.

## Templates de projeto

Os templates que o agente usa para criar projetos (Console, VCL, FMX, Library,
Package, DUnitX) ficam em `%APPDATA%\Aefos\templates` — **uma pasta por template**,
com um `template.json` e os arquivos do projeto (use `{{Name}}` onde o nome do projeto
entra; `{{Guid}}` recebe um GUID novo a cada criação). Solte a **sua própria pasta**
ali e ela aparece no seletor de templates, do mesmo jeito que as PyTools.

## PyTools (ferramentas Python)

As **PyTools** deixam você estender o agente com ferramentas escritas em Python:

1. Crie uma pasta para sua ferramenta dentro de `%APPDATA%\Aefos\pytools`.
2. Coloque um `tool.json` (descrição) e um `main.py` (a lógica).
3. A ferramenta passa a aparecer como uma **ferramenta MCP viva** para o agente.

> As PyTools precisam de um interpretador **Python** instalado para **rodar** (o Aefos
> não inclui Python). Veja [Requisitos](02-requisitos.md).

➡️ Próximo: [Licenciamento e edições](10-licenciamento.md)
