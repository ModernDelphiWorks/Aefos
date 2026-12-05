---
type: playbook
title: Quickstart — especialista de framework → bundle
description: Converter um especialista Claude existente num addon command/skill instalável.
timestamp: 2026-07-11T00:00:00Z
tags:
  - quickstart
  - playbook
---

# Quickstart — especialista de framework → bundle

Objetivo: pegar um especialista (ex.:
`~/.claude/agents/delphi-<frw>-specialist.md`) e produzir
`addons/<slug>/` pronto pra instalar.

1. **Leia o especialista** e o contrato (`meta/aefos-addons-contract.md`).
2. **Escreva `addon.json`** (type `command`, `install[]` mapeando `command/` e
   `skill/` para `~/.aefos`). Defina `slug`, `version`, `command` (/gatilho),
   `requirements.aefos_version`.
3. **`command/COMMAND.md`** — frontmatter `name`+`description`; corpo curto:
   "leia `~/.aefos/skills/<skill>/SKILL.md` e siga o okf/, depois ajude com <domínio>".
4. **`skill/SKILL.md`** — ativação apontando pro `okf/index.md`.
5. **Mapeie o especialista → OKF:**
   - "Fontes da verdade" + "Conhecimento essencial" → `okf/overview.md` +
     `okf/api.md`.
   - "Errata / lições" → `okf/rules.md` (cada lição = 1 regra NUNCA/SEMPRE + caso real).
   - "Formato de retorno" / uso → `okf/playbooks/quickstart.md`; bugs → `troubleshooting.md`.
6. **`okf/index.md`** (`okf_version`) + **`okf/log.md`** (sem frontmatter).
7. **Marque TODOs** onde faltou fonte (ex.: "pedir à equipe do <frw>: snippet
   `arquivo:linha` de Examples\X").
8. **Suba:** branch + PR no repo de addons; o CI empacota o zip + sha + registry.

Padrão-ouro de referência: o bundle `janus-orm` (derivado de
`delphi-janus-specialist`).
