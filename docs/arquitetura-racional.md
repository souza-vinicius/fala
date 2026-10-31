# Racional

## Problema

O Fala! tem documentos e não tem app. A prova de que o Gemma 4 com áudio roda num app nativo, e acerta português do Brasil, ainda não escolheu a linguagem nem o encaixe do modelo. O shell já está fixo: atalho, notch ou barra de menus, e a janela do Dock. O domínio também. Uma tomada passa de Ouvindo a Escrevendo e termina em Entregue, Guardada ou Descartada. O recorte vive na bandeja. A área de transferência é empréstimo, salvo quando a pessoa copia pela janela. O áudio não vai para o disco. Campo de senha não gera tomada. Janela do Fala! não é alvo. Fechar uma costura aqui fingiria que a prova já aconteceu.

## Uso

A raiz chama `open` uma vez. Atalho e notch compartilham `Top`: `gesture`, `cancel` e `cola`. A barra de menus é o mesmo `Top`. A janela recebe só `TrayWindow`: `view`, `copy`, `delete` e `set_shortcut`. As primeiras telas recebem `Gate`: `pull` e `first_screen`. Quem chamou pinta o `Picture` que voltou. O relógio e o fim do modelo pintam pelo gancho, porque não há chamador. A janela não começa tomada e não cola.

## Forma

Um `State` privado é dono da fase, do campo capturado, do gesto, do atalho e do último aviso. `Tray` é dono da única lista de recortes e dos arquivos. O shell não guarda nenhum dos dois. `Mic` é dono das amostras enquanto Ouvindo. O buffer de Escrevendo é `here(Audio)` ou `handed` para `Speech`, nunca os dois. `Clip` e `Picture` não guardam áudio.

`commit` é a única colocação. Os braços são disjuntos. Leitura de volta possível chama `write_and_read_back` e nunca `borrow`. Leitura impossível olha `Field.still` no token capturado: se o foco mudou, termina guardada sem tocar a área de transferência; se o campo continua, chama `borrow` e nunca a escrita direta. Sem alvo, não chama nenhum dos dois. `replace` só existe em `TrayWindow.copy`. Entrega e cola não alcançam. Guardada não chama a área de transferência. Acessibilidade, item de pasteboard e token de modelo param nas portas. `PlainText` é o único texto de um recorte, e só `Speech` o constrói.

A ordem é `newer(born, id)`. Nada na API move um recorte. A cola lê um `Clip` e não admite. `ranked` poda e ordena. O prefixo do cartão e as linhas da janela são projeções dessa lista. Prazo, teto, teto da escuta e o prefixo do notch têm um leitor, `Limits`, e os valores ficam no PRD. Este arquivo não os copia. Uma segunda Esc em repouso não empilha descarte. Um `ClipId` repetido não move. Uma transcrição tardia depois do cancelamento não admite. Chamadas, relógio e o callback entram um de cada vez.

A superfície pública tem dez métodos. Atrás deles ficam a fase, toque e segura, o teto, a escolha entre escrever e emprestar, o prazo e a regra de uma tomada. O shell não aprende essa implementação. Cada pergunta aberta é uma função sem corpo, ao lado do único chamador que se bifurcava. Não são opções de `gesture`.

`Speech.transcribe` recebe o callback na assinatura. Não há leitura paralela do resultado. `listen` no `Picture` diz ao tap quais teclas observar, derivadas do atalho e da tecla da tomada viva.

A profundidade está nisso. O shell pede um gesto ou uma cola e recebe um cartão. Não coordena microfone, modelo, escrita e bandeja. A prova nativa preenche corpos de porta. Não reescreve `commit`.

## Decisão da síntese

A base é o esboço em que a política de entrega fica num `commit` privado, e as portas são peças: escrever e ler de volta, emprestar, substituir, transcrever. O outro esboço empurra essa política para uma porta `Writer` injetável. Quem preenchesse a prova poderia quebrar a regra por dentro da porta. Nesse esboço, o empréstimo que não entra no campo devolve guardada depois de ter mexido na área de transferência. A base não tem esse braço.

Os dois esboços concordam na forma grande: um dono, uma lista, o shell como controle remoto, costuras como funções sem corpo. A divergência que importou foi onde a regra mora.

Do outro esboço entraram duas coisas. Antes do empréstimo, o campo capturado tem de continuar focado. Se não continua, o final é guardada e a área de transferência não é chamada. E o conjunto de teclas do tap sai do atalho mais a tecla da tomada viva, para o soltar chegar mesmo se o atalho mudar no meio da segura.

Ficou de fora a porta que devolve o texto e também o consulta. Ficou de fora repetir no mapa os números do PRD. Ficou de fora o shell sequenciar microfone, modelo, escrita e bandeja. Ficou de fora uma máquina por superfície. O juiz concordou com a base. O modelo configurado para o juiz não estava disponível; correu o Claude Opus 5.5 mais próximo, fora da família que desenhou os esboços.

## Trocas aceitas

- Aceitamos o gancho de desenho para o relógio e para o fim do modelo, em troca de o chamador pintar só a devolução. Os dois canais não disparam no mesmo evento.
- Aceitamos admitir o recorte antes de `commit`, em troca de uma queda depois da transcrição ainda deixar o texto na bandeja. O campo pode não tê-lo. A próxima abertura mostra o recorte, que é o desfecho guardada.
- Aceitamos que uma queda dentro de `borrow` pode não devolver o item anterior. Esse item só existe nessa chamada. Guardada continua sem usar a área de transferência como plano de reserva.
- Aceitamos cola durante Ouvindo. O congelamento escrito é só em Escrevendo.
- Aceitamos podar na abertura e um relógio no processo, em troca de não ter daemon. Um arquivo pode passar do prazo até o próximo `advance` ou `open`.
- Aceitamos varrer uma lista limitada pelo teto, em troca de não ter um segundo índice que descole de `newer`.
- Aceitamos `classify` sem corpo, em troca de não inventar a linha em milissegundos. Enquanto essa função não existe, soltar a tecla não tem comportamento fechado.

## Alternativas

Máquina de fases exportada, portas chamadas pelo shell. A transição pura é funda, e o shell ainda teria de chamar microfone, modelo, campo e bandeja na ordem certa, inclusive o braço que não pode emprestar. Perdeu porque o chamador continua aprendendo o caminho fechado.

Um ator por superfície, com os eventos fundidos numa tomada compartilhada. A fusão reescreve a fase num quarto lugar. Dois escritores podem aceitar um segundo começo. Perdeu por dono partido.

A área de transferência como bandeja. O chamador falaria itens de pasteboard, uma tomada guardada teria de deixar o texto lá, e um arquivo ou uma imagem que a pessoa copiou não voltaria inteiro. Perdeu porque é a regra que o ADR já recusou.

Uma caixa de saída durável, que tenta a escrita de novo ao abrir. A nova tentativa cairia no campo focado depois da queda, não no campo capturado. Perdeu porque o texto seguiria o foco.

## Perguntas abertas e riscos

As costuras do mapa continuam perguntas: a linha em milissegundos, o encerramento cruzado, áudio vazio e Escrevendo, transcrição só de marca de controle, inserir ou substituir a seleção, a frase quando a cola falha, cola em campo de senha, cópia da janela durante Escrevendo, o prazo e o teto no mesmo instante, monitoramento de entrada depois que o atalho muda, e qual tela vem primeiro quando faltam o modelo e as permissões.

Qual arquivo Gemma 4, se ele fica carregado, e como um app nativo o roda, moram em `Speech` e `Models`. Uma prova que devolver uma string crua consegue pular `PlainText` e colocar a marca de fim de turno no campo?

## Próximo passo

A prova nativa, atrás de `Speech` e `Models`, com `gesture`, `commit` e `ranked` exercitados em portas falsas. Os corpos das costuras continuam sem implementação. Um alvo de app antes dessa prova escolheria a stack que o README deixou em aberto.
