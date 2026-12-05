---
type: reference
title: Referência Técnica — Bundle, Manifesto e CLI
description: Layout do bundle, addon.json (com install[]), registry.json e os comandos do aefos.exe.
timestamp: 2026-07-11T00:00:00Z
tags:
  - api
  - manifest
  - cli
---

# Referência Técnica — Addons do Aefos

> A lei completa está em `meta/aefos-addons-contract.md`. Esta é a versão de
> bolso.

## Layout do bundle (command/skill)
```
addons/<slug>/
├── addon.json
├── command/COMMAND.md
└── skill/
    ├── SKILL.md
    └── okf/
        ├── index.md          (okf_version; índice)
        ├── log.md            (SEM frontmatter)
        ├── overview.md       (type: overview)
        ├── api.md            (type: reference)
        ├── rules.md          (type: rules)
        └── playbooks/
            ├── index.md      (SEM frontmatter)
            ├── quickstart.md (type: playbook)
            └── troubleshooting.md
```
Para **mcp**: `addons/<slug>/mcp/server.json` (1 entrada `mcpServers` keyada pelo
slug). Para **tool**: `addons/<slug>/tools/…`. Sem OKF nesses.

## addon.json (mapeamentos install[])
```json
{
  "slug": "janus-orm", "version": "1.0.0", "name": "...", "description": "...",
  "trust": "official", "type": "command",
  "requirements": { "aefos_version": ">=0.30.0" },
  "command": "/janus",
  "install": [
    { "source": "command/", "target_path": "commands/janus-orm/" },
    { "source": "skill/",   "target_path": "skills/delphi-janus-specialist/" }
  ]
}
```
`install[]` = **pasta-origem (no bundle) → destino em `~/.aefos`**. É o que o CLI
copia. O `target_path` dá controle explícito do nome (ex.: skill nomeada pelo
especialista).

## registry.json (índice do repo; CI regenera)
Uma linha por addon: `slug`, `version`, `url` (o .zip), `sha256`, `type`,
`trust`, `requirements`. O `aefos.exe` baixa **só** o registry + o zip.

## Distribuição
No repo, cada addon é uma **pasta**; o CI empacota `<slug>-<version>.zip` (com
sha256) — a pasta é a fonte, o zip é o artefato. O CLI baixa 1 zip, **verifica o
hash**, extrai e aplica os `install[]`.

## CLI (aefos.exe)
```
aefos install <slug> [--yes]   baixa + instala (verifica sha256)
aefos uninstall <slug>         remove (via ledger)
aefos update <slug>            reinstala na versão do registry
aefos list                     lista instalados
```
Ledger em `~/.aefos/addons/installed.json`. `--yes` consente código de terceiro
(mcp/tool) de trust community.
