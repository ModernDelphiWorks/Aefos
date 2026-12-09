# 10. Licença

**O Aefos AI é software livre sob a [GNU GPL v3](../../LICENSE)** — todo ele.
Não há edições, chave de licença, ativação nem período de teste: todo recurso
está no build que você baixa, incluindo o Terminal, o servidor MCP e as
ferramentas do agente, para uso pessoal, educacional e comercial igualmente.

## As três permissões adicionais

Concedidas pela seção 7 da GPL (veja
[ADDITIONAL-PERMISSIONS.md](../../ADDITIONAL-PERMISSIONS.md)):

- **O código que o Aefos escreve para você é seu.** Ele não é coberto pela GPL
  nem é obra derivada do Aefos. Construa produtos comerciais e fechados com ele e
  licencie como quiser — usar uma ferramenta não contamina o que você faz com ela.
- **A linkagem com as bibliotecas do RAD Studio é permitida.** Um pacote
  design-time não pode existir sem o `designide`, que não é compatível com a GPL;
  sem essa permissão nenhum build funcional poderia ser distribuído.
- **A suite de componentes pode ser incorporada em software fechado.** O
  `components/` é uma *biblioteca* feita para morar dentro da aplicação de outra
  pessoa — um ERP, um PDV, um sistema de estoque. Você pode incorporar as units,
  ajustá-las sem publicar o ajuste, e distribuir o seu produto sob termos
  proprietários e comerciais, sem obrigação nenhuma de abrir o seu código. O
  único caso que a permissão não cobre é usar essas units para construir uma
  **ferramenta de desenvolvimento concorrente do próprio Aefos** de fonte
  fechado — chat, terminal, assistente de IA, servidor MCP vendido como tooling,
  plugin de IDE. Construir isso continua permitido, com outro nome inclusive,
  mas sob **GPL pura**: o fonte do seu produto sai aberto, com os créditos.

E, em troca, uma obrigação só — pela seção 7(b) da GPL: **atribuição**. Mantenha
os avisos de copyright nos arquivos e cite o Aefos AI onde o seu produto já lista
o software de terceiros que usa. Sem splash, sem selo na interface, sem menção no
marketing.

## O que você pode fazer com o próprio Aefos

Usar, estudar, modificar e repassar — sob a GPL, que pede que quem receber sua
versão modificada tenha a mesma liberdade, e o código junto. A licença que
governava o Aefos antes de 5 de agosto de 2026, quando ele era proprietário, fica
como registro em [EULA-historical.md](../../EULA-historical.md).

→ Próximo: [Solução de problemas](11-solucao-de-problemas.md)
