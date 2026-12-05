---
type: overview
title: Visão Geral — Addons do Aefos
description: O que é um addon, as duas raízes de instalação e os três tipos.
timestamp: 2026-07-11T00:00:00Z
tags:
  - aefos
  - addons
  - okf
---

# Visão Geral — Addons do Aefos

Um **addon** empacota conhecimento e/ou código que o `aefos install <slug>` baixa
e instala em `~/.aefos`, e que o Aefos passa a reconhecer automaticamente. O
gatilho de um addon de conhecimento é um **/command** global cujo prompt manda o
agente **ler em cadeia**: `/command → SKILL.md → okf/`. Não há "motor de skill" —
o instalador posiciona os arquivos e o /command orquestra a leitura.

## As duas raízes (não confundir)
- **`~/.aefos/`** (`%USERPROFILE%\.aefos`) — **conteúdo** do usuário:
  `commands/`, `skills/`, `addons/`. Portável, versionável. É AQUI que os addons
  instalam.
- **`%APPDATA%\Aefos\`** — **runtime** da máquina: `bin\`, `aefos-mcp.json`,
  `mcp-bridge.ps1`. O CLI nunca escreve `aefos-mcp.json` (o plugin é o writer).

## Os três tipos
| Tipo | Precisa OKF? | O que traz | Como o Aefos usa |
|---|---|---|---|
| **command / skill** | **SIM** | /command + skill + okf/ | especialista de domínio (ex.: `/janus`) |
| **mcp** | não | fragmento `mcpServers` | servidor MCP (schema autodescreve as tools) |
| **tool** | não | arquivos Python | ferramenta invocada (ideal: exposta via MCP) |

Regra de tipo: **OKF é conhecimento-para-o-LLM-ler.** Código (mcp/tool) é
invocado, não lido — não precisa de OKF; basta uma frase de "quando usar" na
`description` do manifesto.
