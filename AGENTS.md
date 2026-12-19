# Fala!

Leia isto antes de mudar comportamento, cópia de interface ou documento de produto.

## Ordem de leitura

1. `GLOSSARY.md`, quando o texto for nomear algo que a pessoa vê ou guarda.
2. `docs/prd.md`, quando for decidir se a primeira versão inclui um comportamento.
3. `docs/diretrizes.md`, quando o PRD não desempatar.
4. `docs/adr/`, quando a mudança mexer em onde a fala vira texto, em como a bandeja se relaciona com a área de transferência, na distribuição, ou no atalho da tomada.
5. `docs/arquitetura.md`, quando for colocar um módulo no app. O racional está em `docs/arquitetura-racional.md`. A prova do Gemma nativo escolhe a stack. Este mapa não escolhe.
6. `docs/plano.md`, quando for implementar. A ordem e o que pode correr junto estão lá.

## Forma dos dados

Os nomes em código seguem o glossário.

- `Take` é uma tomada. Os estados são `listening`, `writing`, `delivered`, `held` e `discarded`.
- `Clip` é um recorte. Nasce de uma tomada `delivered` ou `held` e guarda o texto.
- `Tray` é a bandeja. Uma lista de recortes, do mais novo ao mais antigo.
- O pasteboard do sistema é o plano B da cola. A escrita direta no campo vem primeiro. O pasteboard não guarda recorte.
- Campo de senha não gera `Take`.
- A tomada começa por toque ou por segura. O padrão é a tecla Option direita.

Um `Take` passa de `listening` para `writing`. Termina em `delivered` quando o texto entra no campo que estava ativo no começo. Termina em `held` quando o recorte fica só na bandeja. Termina em `discarded` quando não há texto: cancelamento durante `listening` ou `writing`, áudio vazio ou falha do modelo. Existe um `Take` por vez. O áudio de um `Take` nunca vai para o disco.

O prazo, o teto e os outros números que a pessoa lê estão nos requisitos do PRD. O app usa as constantes de `src/fala/limits.hpp`. A conferência falha se os dois discordarem.

## O que fazer

Use as palavras do glossário na interface e nos documentos. Mantenha áudio e texto no Mac. A única rede é o download do modelo que a pessoa inicia. Escreva no campo primeiro. Use o pasteboard só quando essa escrita falhar. A bandeja é o lugar do recorte.

Ao mudar uma regra que a pessoa percebe, atualize o requisito no PRD na mesma mudança. Ao criar uma palavra nova do produto, acrescente o termo no glossário na mesma mudança.

## Direção da interface

A interface segue a direção Sinal. A referência visual é `docs/referencia/sinal.html`, e ela vale mais do que o texto escrito. Quando a cópia, o PRD ou outro documento cortam ou trocam um elemento, um texto, um estado ou um controle da referência, vale a referência. O canvas de design da direção Sinal mostra os mesmos estados em contexto, mas o teste compara com a referência.

O Fala! é um cartão preto que cresce do notch e se funde a ele, com uma curva de 12 pt em cada ombro. A voz aparece como barras no cartão Ouvindo. Um acento só, o sinal `#CDEF5A`, marca a voz, Entregue, Colado e o realce da frase que acabou de entrar. O texto sobre o sinal é preto. O resto é branco ou cinza sobre preto. As janelas da bandeja e dos primeiros passos seguem o modo claro ou escuro do macOS. O cartão do notch, o HUD e o painel da barra de menus são sempre pretos. As fontes são as do sistema: SF Pro no texto e SF Mono em contagens, prazos e teclas. As janelas desenham o próprio semáforo, como na referência, e não usam os botões do sistema.

Cada elemento com `data-estado` na referência é um estado de `tests/visual_estados.h`. `scripts/capturar-referencia.mjs` recorta cada um em 2x e lê o inventário de texto. As janelas saem também no modo escuro, com o sufixo ` escuro` no nome. Cada texto da referência cabe numa linha, porque o app desenha e registra linha por linha. Onde uma frase quebra, cada linha é um elemento. Os níveis fixos da onda no teste visual estão no comentário do topo da referência. A captura carrega o SF Mono do macOS, porque o Chrome não conhece `ui-monospace` e cairia no Menlo. No Mac, sem SF Mono, a captura falha. Cada elemento com `data-icone` entra no inventário com nome, caixa e cor: os ícones em svg, que o app registra em `strokeIcon`, e as peças da marca na barra de menus, que o app registra em `FalaMark`. O teste confere o ícone pelo inventário e tira a caixa dele da comparação de pixels, porque o Chrome e o CoreGraphics suavizam a borda da curva de jeitos diferentes. Pelo mesmo motivo, um estado só falha nos pixels quando mais de 2% do desenho fora das caixas difere e mais de 12 pixels diferem. As variantes claras desenham com a aparência clara explícita, qualquer que seja o modo do Mac que roda o teste.

## Memória entre sessões

O Mem0 guarda o que uma sessão nova não descobre lendo o repositório. O escopo é sempre `user_id: "fala"`. Quando o Mem0 e o repositório discordam, vale o repositório. Corrija a memória com `update_memory`.

Ao começar uma tarefa, rode `search_memories` com `user_id: "fala"` e os termos da tarefa. Use o que voltar antes de decidir.

Ao terminar uma tarefa, grave com `add_memory` cada item novo de um destes tipos.

- `[decisao]` é uma escolha do dono, ou uma alternativa rejeitada, com o motivo.
- `[armadilha]` é algo que já quebrou ou vai quebrar quem fizer o caminho óbvio.
- `[ambiente]` é um fato de máquina, ferramenta ou conta que nenhum arquivo do repositório mostra.

Cada memória é uma frase em português que começa pelo tipo e termina com `Fonte:`, apontando para o arquivo, o commit, o PR ou a página. Use `infer: false` e `metadata` com `categoria`, `fontes` e `verificado_em`. Antes de gravar, busque um item parecido. Se ele existir, atualize esse item.

O Mem0 fica fora da máquina. Ele nunca recebe texto ditado, recorte, áudio, segredo ou dado de quem usa o Fala!. Prazo, teto e outros números do PRD também ficam fora, porque o PRD é a fonte deles. A memória aponta para o arquivo.

Se o Mem0 não responder, siga a tarefa e diga no relatório final o que não foi gravado.

## Autor dos commits

Os commits deste repositório usam o autor Vinicius Pereira de Souza e o e-mail vinnyx14@gmail.com. Passe esses valores no próprio comando de commit. Não altere o git config.

## Pronto quando

`make test` termina com código 0. `scripts/check-foundation.sh` termina com código 0 e a última linha diz o que foi conferido. Para mudança de comportamento, o app gerado por `make app` é exercitado. O requisito ou o termo novo está no arquivo que a ordem de leitura indica. A decisão, a armadilha ou o fato de ambiente novo está no Mem0.

Uma decisão em aberto não bloqueia a implementação. Aplique um padrão reversível, registre no PRD e no docs/decisions.tsv, e liste no relatório final.
