---
type: rules
title: Regras — Construção de Addons
description: Conformidade OKF, segurança e a regra de ouro de não inventar.
timestamp: 2026-07-11T00:00:00Z
tags:
  - rules
  - okf
  - security
---

# Regras — Construção de Addons

## R1 — Não invente conhecimento de framework
Você embala; não é a fonte. Todo fato do OKF é rastreável ao especialista do
framework / Examples / Source (`arquivo:linha`). Sem fonte, **PARE e peça** à
equipe do framework — marque um TODO nomeado, nunca preencha com suposição.

## R2 — OKF só onde faz sentido
`command/skill` (conhecimento-para-ler) **exigem** OKF. `mcp`/`tool` (código
invocado) **não** — o servidor MCP se autodescreve pelo schema; a tool é chamada,
não lida. Não gere árvore OKF para código; basta "quando usar" na `description`.

## R3 — Conformidade OKF (v0.1)
Todo *concept file* carrega `type` no frontmatter (o ÚNICO campo obrigatório pelo
SPEC). Só `okf/index.md` carrega `okf_version`. `log.md` e os `index.md` de
subpasta **não** levam frontmatter. Além do `type`, use os campos **recomendados**
pelo SPEC — `title`, `description`, `tags`, `timestamp` (ISO 8601), e `resource`
(URI) quando fizer sentido — que é o que os bundles já fazem. "Não invente campos"
= não crie chaves **fora** do SPEC; os recomendados NÃO são invenção e devem ser
mantidos.

## R4 — A errata é ouro
As "lições aprendidas" do especialista viram `rules.md` do bundle — são o que
evita o dev repetir bugs. Não as resuma a ponto de perder o caso concreto.

## R5 — Segurança da distribuição
O registry declara `sha256` do zip — install **recusa** mismatch. Versão sempre
**pinada** (nunca "latest branch"). `mcp`/`tool` de trust `community` rodam código
de terceiro → exigem consentimento explícito (`--yes`). Ao subir: **branch + PR**,
nunca commit direto na main.

## R6 — Fidelidade ao painel
O `addon.json` é gerado/consumido pelo painel no formato `install[]`
(source → target_path). Respeite-o; não force um schema paralelo.

## R7 — A OKF é autossuficiente; o source do usuário não está montado
O `SKILL.md` gerado DEVE deixar explícito que a OKF é **autoritativa e
autossuficiente**: cada fato foi transcrito com `arquivo:linha` como
**proveniência da captura**, não como dependência viva. O source do framework
(`.modules\<frw>\...`) normalmente **NÃO está montado** na sessão do usuário — o
especialista opera pela OKF e, se pedirem para confirmar contra um source ausente,
**diz que não está montado aqui** em vez de fingir que releu o arquivo. Sem isso, o
especialista cita linhas de arquivos que talvez não existam no ambiente do usuário.

## R8 — Slot "pedido do usuário" no COMMAND.md, em PROSA (não `$ARGUMENTS`)
O corpo do `COMMAND.md` termina com um slot que ativa a persona E consome/aguarda
a tarefa — escrito em **prosa** ("a seguir vem o pedido do usuário; se nada vier,
confirme prontidão e pergunte"), **não** com o token `$ARGUMENTS`. Motivo: o
Terminal injeta o corpo **verbatim** (não substitui tokens como o chat), então um
`$ARGUMENTS` literal **vazaria** como texto no pane. A prosa funciona nas duas
superfícies (chat e terminal).
