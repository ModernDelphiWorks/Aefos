# 6. O que o agente faz no seu projeto

No modo Agent, a IA age no projeto aberto através do **servidor MCP** interno do
Aefos, que expõe as capacidades da IDE como **ferramentas**. Você não precisa decorar
nada disso — o agente usa as ferramentas sozinho — mas é bom saber o que ele consegue
fazer.

## O que ele consegue fazer

| Área | Exemplos do que o agente faz |
|------|------------------------------|
| **Código** | Ler, inserir, substituir e editar trechos de units |
| **Build & Run** | Compilar, rodar **com o depurador**, parar a execução, ver erros de compilação |
| **Git** | Status, log, branch atual |
| **Projeto** | Árvore do projeto, units, packages, caminhos de busca |
| **Form Designer (vivo)** | Adicionar/remover componentes no formulário aberto, definir propriedades, criar event handlers |
| **Refactor** | Renomear, scaffolding |
| **Projetos novos** | Criar um projeto a partir de **template** (Console, VCL, FMX, Library, Package, DUnitX) |
| **Feedback** | Propor um bug/sugestão do Aefos (com o seu consentimento) |

> Todas as alterações passam por **consentimento + revisão antes/depois + auditoria**
> (veja [Usando o Chat](05-usando-o-chat.md)).

## A "mágica" do Design ↔ Code

O grande diferencial do Delphi é ter **Design** (Form Designer) **e** **Code**
(editor). O Aefos respeita isso de forma automática:

- Quando o agente faz uma **alteração de design** (ex.: adicionar um botão), a IDE
  **vira para o Design** e você vê o componente surgir na hora.
- Quando faz uma **alteração de código** (ex.: inserir um método), a IDE **vira para
  o Code**.
- Ações de **leitura** (ler design/código, build, git, busca) **não** mexem na sua
  visualização.

O resultado é uma sequência fluida: você pede um componente e *vê* a IDE virar Design;
pede código e *vê* virar Code.

## O designer "vivo"

As leituras e alterações de formulário operam sobre o **designer ao vivo** — não sobre
o `.dfm` velho no disco. Então o que o agente lê e altera é exatamente o que você está
vendo na tela.

### Criar um event handler em um passo

O agente pode criar um manipulador de evento de forma **atômica** com o
`AddEventHandler` — ele cria o método na seção correta do formulário **e** fia o
evento no `.dfm` num único passo, exatamente como o duplo-clique do designer faria.

## Controle total de build → run → stop

Pelo Chat, o agente pode salvar tudo, limpar, compilar, **rodar com o depurador** e
**parar** a aplicação — um ciclo completo sem você sair da conversa.

## Criar projetos a partir de templates

O agente pode criar um **projeto novo a partir de um template** — ou você mesmo, pelo
seletor **New Project** do Chat. São seis templates prontos:

| Template | O que gera |
|----------|------------|
| **Console** | App de console mínimo (sem VCL) |
| **VCL** | App VCL com formulário principal |
| **FMX** | App FireMonkey (multiplataforma) com formulário principal |
| **Library** | DLL com uma função exportada de exemplo |
| **Package** | Pacote runtime (`requires rtl`) com uma unit |
| **DUnitX** | Projeto de testes DUnitX **pronto pra rodar** — runner + um `[TestFixture]` de exemplo |

Cada template renderiza o nome que você escolher, já vem com um `.dproj` limpo e recebe
um **GUID de projeto novo** (dois projetos do mesmo template nunca colidem). Os
templates ficam em `%APPDATA%\Aefos\templates` — veja
[Configuração](09-configuracao.md) para adicionar os seus.

## Reportar um problema do Aefos

Se o agente esbarrar num defeito que pareça do próprio Aefos, ele pode **propor** um
bug/sugestão — **ele nunca abre a issue sozinho**. Abre uma **janela editável** com o
texto dele já preenchido e os dados do ambiente (versões de Aefos/IDE/SO) anexados; ao
clicar **Send**, abre a página de nova issue no GitHub **pré-preenchida** para você
revisar e enviar.

> Esse recurso vem **desligado** por padrão. Ligue em **Tools → Options → Aefos →
> AI Flow → Issue reporting** quando quiser mandar feedback (veja
> [Configuração](09-configuracao.md)).

## Completion inline (ghost text)

Deixe o cursor no **fim de uma linha** e aperte **Ctrl+Alt+Space**. O código que a
IA escreveria aparece **em cinza, ali mesmo**, como um bloco inteiro:

- **Tab** aceita — o bloco entra como **um único undo**, com a indentação dele,
  exatamente como você viu.
- **Esc** descarta. Mover o cursor também.
- **Nada é escrito no seu arquivo até você aceitar.** A sugestão é *pintada* por
  cima das linhas abaixo do cursor, nunca inserida — um arquivo que você só olhou
  jamais fica marcado como modificado. As linhas emprestadas ficam com fundo
  tingido e uma régua em volta, pra você ver que é prévia; seu código volta
  inteiro.

Ele pergunta ao **CLI de IA que você já configurou** no chat, então funciona sem
nenhuma configuração extra. Espere alguns segundos. Se você também rodar um modelo
local de fill-in-the-middle (Ollama), aponte o modelo Ollama do chat pra ele e a
resposta vem em cerca de um segundo e meio.

Quando não tem o que sugerir, ele **diz** (`nothing to suggest here`) em vez de
deixar você olhando pra uma tela indistinguível de uma tecla quebrada.

**Ele não faz nada de propósito** quando o cursor está no meio de uma linha — não
haveria onde desenhar sem cobrir o seu próprio código — nem quando há texto
selecionado, porque ali **Tab** significa *indentar bloco*, e essa tecla não é
nossa pra tomar.

> Desligue, ou troque a tecla, em **Tools → Options → Aefos → AI Flow → Inline
> code completion**. Desligado é desligado: o pintor e as teclas saem da IDE por
> completo, então não custa nada.

➡️ Próximo: [Usando o Terminal](07-usando-o-terminal.md)
