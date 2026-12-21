# Fala!

## Resumo

O Fala! é um ditado para macOS que roda no próprio Mac. A pessoa fala e o texto entra no campo em que ela já está. O mesmo texto vira um recorte na bandeja, visível no notch e no Dock, para colar de novo. O modelo é Whisper Turbo Q8 e o áudio não sai da máquina.

## Contexto

O Wispr Flow já faz o gesto de falar e ter texto no campo ativo, em qualquer aplicativo. A [página de recursos do Wispr Flow](https://wisprflow.ai/features) descreve pontuação, retirada de vícios de fala e atalhos de voz que colam um texto salvo antes. O [artigo sobre começar a ditar](https://docs.wisprflow.ai/articles/6409258247-starting-your-first-dictation) descreve o uso breve da área de transferência no Mac para inserir o texto, com tentativa de devolver a cópia anterior.

O Fala! cobre esse gesto do dia a dia, com duas diferenças pedidas. O modelo fica no aparelho. Os trechos falados ficam numa bandeja temporária, e continuam lá quando a área de transferência volta ao que era.

## Problema e quem usa

A pessoa escreve o dia inteiro no Mac e não quer mandar a voz para um servidor. O uso é mensagem, e-mail curto, busca e comentário. A dor é trocar o teclado pela voz sem entregar o áudio, e sem perder o trecho quando o campo ativo não aceita a cola.

A primeira versão é para uma pessoa, no próprio Mac. Sem equipe e sem conta. O código é público. A pessoa instala por um download ou compilando o código. Não há instalação pela Mac App Store.

## Objetivos

- Uma tomada de 20 segundos em português do Brasil vira texto no campo ativo sem a pessoa tocar no mouse.
- Esse texto pode ser colado de novo pelo notch enquanto o recorte existir.
- Depois de uma tomada, a área de transferência tem o que a pessoa deixou nela.
- Com o modelo já no disco, a tomada funciona sem rede.

As medições com o Gemma ficam no ADR histórico. O tempo do fim da fala até o texto no campo e a qualidade do Whisper com fala real ainda precisam ser medidos no app.

## O que o Fala! faz

A pessoa coloca o cursor num campo. Começa a tomada pelo atalho ou pelo controle do notch. Fala. Encerra a tomada. O notch mostra Ouvindo e depois Escrevendo. O texto entra no campo, a tomada termina entregue, e o recorte sobe ao topo da bandeja.

O destino é o campo que estava ativo quando a tomada começou. Se o foco mudar antes do texto chegar, o texto não entra em lugar nenhum. A tomada termina guardada. O mesmo vale quando não há campo ativo, ou quando o texto não consegue entrar no campo. Alguns aplicativos, como o Codex, não dizem ao macOS qual é o campo ativo. Neles o Fala! faz a cola às cegas, como o Wispr Flow: cola com Cmd+V se o mesmo aplicativo continua na frente e o Secure Input do macOS está desligado. A tomada termina entregue sem confirmar que o texto entrou, e o recorte fica na bandeja como em toda tomada. Com o Secure Input ligado, a tomada nesse aplicativo termina guardada. O recorte fica no topo da bandeja. O notch diz que o texto não entrou no campo e oferece a cópia: copia põe o recorte na área de transferência, e o botão fica Copiado por 2,2 segundos. Quando a cola pelo notch não entra, o aviso é o mesmo: o texto não entrou no campo.

Esc cancela a tomada enquanto ela está Ouvindo ou Escrevendo. Nada é escrito e nenhum recorte nasce. A tomada termina descartada. Áudio sem fala termina descartada com o aviso O áudio veio vazio., sem chamar o modelo, e o áudio é solto. Sem fala quer dizer menos de 300 ms com voz. Um trecho de 30 ms tem voz quando passa de -35 dBFS, ou quando passa de -50 dBFS e fica 15 dB acima do ruído da sala. Silêncio, ruído de fundo, ventoinha e estalo curto não chamam o modelo, que inventaria uma frase. Resposta do modelo só com marcas de controle, e falha do modelo, terminam descartada com o aviso O modelo falhou, sem recorte. Na falha do modelo, Tentar de novo começa uma tomada nova pelo mesmo caminho do toque no notch, com as mesmas regras de permissão e de campo de senha.

Existe uma tomada por vez. Enquanto uma tomada está Escrevendo, o atalho não começa outra e o notch não cola recorte. A cópia pela janela da bandeja funciona durante Escrevendo.

Em campo de senha o atalho não começa a tomada. O cartão diz Campo de senha e O Fala! não abre tomada em campos de senha. A cola nesse campo também não acontece: nada é escrito e a área de transferência não muda. A regra vale para o campo que o macOS reconhece como senha. Um campo de senha de página web que não se declara assim fica fora dessa garantia.

O atalho padrão é a Option direita. A mesma tecla aceita toque e segura. Menos de 300 ms é toque. 300 ms ou mais é segura. No toque, um aperto começa e o próximo termina. Na segura, a pessoa mantém a tecla apertada enquanto fala e solta para encerrar. Soltar antes do limiar deixa a tomada Ouvindo. A janela da bandeja deixa escolher outra tecla. A tecla nova usa a mesma permissão de acessibilidade e começa a tomada como a Option direita, em toque e em segura. Durante Ouvindo, a tecla ou o notch encerram a tomada em curso, qualquer que tenha sido a origem. Enquanto a pessoa segura a tecla da tomada, outra tecla que não é Esc, como uma seta ou um acento, encerra a tomada sem texto e sem aviso, e a tecla chega ao campo como se o Fala! não estivesse aberto. No toque, depois de a tecla subir, digitar não encerra a tomada.

O controle do notch só faz toque. Não há como segurar aquele controle.

Em Ouvindo, o cartão mostra a voz como barras, a partir do nível do microfone, uma linha com o tempo já falado contra o teto e a dica da tecla que encerra. Em Escrevendo, a dica é Esc, que cancela. O nível vive só na memória, como o áudio.

A partir de 25 segundos em Ouvindo, o notch mostra quanto falta. Aos 30 segundos a tomada encerra sozinha e segue para Escrevendo, que é o teto da tomada nesta versão. Uma fala maior que esse teto não é juntada. O texto desses 30 segundos segue o mesmo caminho de uma tomada encerrada pela pessoa.

O Fala! tem um item na barra de menus, com ou sem notch. Qualquer clique no item, com o botão esquerdo, com o direito ou com Control, abre o mesmo painel escuro ancorado nele. Não há outro menu. O painel tem quatro grupos. A tomada: Ouvir, com a tecla, e Colar último recorte, com o começo do recorte mais novo. O que aparece na tela: Descer o notch, só com o notch recolhido, Abrir bandeja e Ocultar notch/HUD. O modelo: Modelo, com o atual, abre a lista ao lado. Sair: Encerrar Fala!, com ⌘Q. O rodapé diz quantos recortes há contra o teto, o prazo e sem conta. Ouvir é o controle do notch e só faz toque. Durante Ouvindo, a linha é Ouvindo e encerra a tomada. Durante Escrevendo, fica esmaecida, e Colar último recorte também. As linhas que ligam e desligam mudam o próprio nome. Com a janela da bandeja aberta, a linha é Fechar bandeja. Ocultar notch/HUD esconde o cartão e o HUD até a pessoa escolher Mostrar notch/HUD, também depois de reabrir o Fala!. Enquanto isso, a tomada aparece só no item. A lista de modelos mostra o Whisper Turbo Q8 marcado e, esmaecidos, Gemma 4 E4B, Gemma 4 E2B e Voxtral Mini 3B. Por ora é só o desenho: trocar o modelo segue o ADR do Whisper. Numa tela sem notch, não há cartão no topo e não há notch falso. O HUD mostra os estados da tomada, 10 pt abaixo da barra e 16 pt da borda direita. Ele some no ocioso sem aviso e com o painel aberto. Um aviso fica no HUD até a próxima tomada ou até a seta de subir. A troca entre notch e barra acontece sem reabrir o app, quando os parâmetros da tela mudam.

Todo cartão aberto tem a seta dupla de subir no fim do cabeçalho, depois da meta, como o HUD. Subir recolhe o cartão ao ocioso, ou esconde o HUD, sem mexer na tomada. No ocioso recolhido, a faixa esquerda mostra o estado, e o ponto pulsa durante a tomada. A faixa direita mostra a seta de descer, que traz o cartão de volta como estava. Uma tomada nova desce sozinha. Sem cartão para trazer de volta, a seta de descer some. O ponto Pronto do ocioso fica na faixa esquerda, ao lado da câmera, porque sob o notch a tela não acende.

O notch mostra os três recortes mais recentes. Escolher um deles cola o recorte no campo ativo, sem tirar o foco desse campo. O botão daquele recorte fica Colado, no fundo do sinal suave e desabilitado, por 2,2 segundos. A lista continua aberta. Na tomada entregue, o trecho que entrou no campo ganha um realce no sinal que vai de 22% a zero em 1,9 segundos. Se o campo não informar o retângulo, o Fala! não desenha o realce e não avisa.

A pessoa abre o Fala! e ele permanece aberto. Ele não abre no login. O modelo carrega nessa abertura e fica carregado enquanto o Fala! estiver aberto. Encerrar libera o modelo antes do processo sair, também no meio de uma tomada ou da carga. O ícone no Dock abre a janela da bandeja, com todos os recortes. Como essa janela toma o foco, ali a pessoa copia um recorte para a área de transferência ou apaga um recorte. Copiar é um pedido da pessoa e substitui o que estava copiado, como qualquer cópia, também durante Escrevendo. O aviso Recorte copiado. fica 2,6 segundos. Apagar tira o recorte da lista e oferece Desfazer por 5 segundos. Desfazer devolve o recorte na mesma posição. O recorte sai do disco quando o aviso some ou quando a janela fecha. A mesma janela troca o atalho, no keycap, e mostra o que está perto de expirar: quantos recortes há contra o teto e, em cada recorte, quanto falta do prazo. O seletor Toque/Segura não escolhe o gesto: a mesma tecla faz toque e segura. A barra mostra a tecla e a dica toque e segura.

## Experiência

Tomada.

1. O cursor está no campo.
2. A pessoa aperta a Option direita, ou o controle do notch.
3. Um som curto marca Ouvindo.
4. A pessoa fala. No toque, aperta de novo para encerrar. Na segura, solta a tecla.
5. O texto aparece no campo, com o realce no sinal do trecho que entrou. O recorte aparece no notch.

Colar de novo.

1. O cursor está no campo.
2. A pessoa abre os recortes recentes no notch.
3. Escolhe um recorte e o texto entra no campo.

Achar um recorte mais antigo.

1. A pessoa clica no ícone do Fala! no Dock.
2. Escolhe um recorte na janela da bandeja e copia.
3. Volta ao campo e cola com Cmd+V.

Antes da primeira tomada, a ordem é a da referência visual. Se falta o modelo, a primeira janela é o download. A rede só começa no clique em Baixar. Enquanto baixa, a janela mostra a barra, a porcentagem e o tempo restante: o que falta dividido pela taxa média dos últimos 10 segundos, arredondado para cima em minutos. Nos primeiros 3 segundos o tempo fica em branco. No fim, a janela Pronto oferece Começar. Começar abre as permissões se falta alguma. Se não falta, fecha. A janela de permissões lista as duas linhas, Microfone e Acessibilidade, sempre visíveis, com ícone, nome, ajuda e interruptor no estado real. A ajuda da Acessibilidade cobre a cola e a Option direita. O rodapé mostra quantas foram concedidas, de 2, e o botão Continuar, habilitado só com 2 de 2. Continuar fecha a janela e deixa o cartão ocioso. Clicar num interruptor desligado faz o pedido ao sistema de hoje. Um interruptor ligado abre o painel daquela permissão nos Ajustes do Sistema. A janela confere as permissões a cada 1 segundo e quando o Fala! volta a ser o app ativo. Os interruptores mudam. A janela não avança sozinha. A Option direita passa a valer assim que a acessibilidade está concedida. Sem microfone ou sem acessibilidade, o atalho não começa a tomada, seja a Option direita ou a tecla que a pessoa escolheu. O controle do notch pede as mesmas duas.

Se a transferência cair, o parcial fica e Tentar de novo continua de onde parou. No fim de cada arquivo o Fala! confere o SHA-256 da revisão fixada. Se não bate, apaga o parcial. Se o download parar, ou se o volume não tem o que falta mais 10%, a tela diz que falhou e oferece tentar de novo. Sem o arquivo completo e conferido, não há tomada. Quando o download termina, o modelo começa a carregar. Permissões e download são janelas separadas, nessa ordem: download, Pronto, permissões.

## Requisitos

- A pessoa abre o Fala! e ele permanece aberto, com o ícone no Dock. Ele não abre no login. O modelo carrega nessa abertura e fica carregado enquanto o Fala! estiver aberto. Encerrar libera o modelo antes do processo sair, também no meio de uma tomada ou da carga. Com ou sem notch, qualquer clique no item da barra de menus abre o painel, que termina em Encerrar Fala!.
- Subir recolhe o cartão ou esconde o HUD, sem mexer na tomada. Descer traz o cartão de volta como estava. Uma tomada nova desce sozinha. Ocultar notch/HUD vale até Mostrar notch/HUD, também depois de reabrir o Fala!.
- A tomada começa e termina pela Option direita, ou pelo controle do notch. Sem notch, o controle fica no item da barra de menus, e o HUD mostra o estado da tomada. A tecla aceita toque e segura. Menos de 300 ms é toque. 300 ms ou mais é segura. No toque, o próximo aperto encerra. Na segura, soltar encerra. O controle do notch só faz toque. A janela da bandeja deixa escolher outra tecla. A tecla nova usa a mesma permissão de acessibilidade e começa a tomada como a Option direita, em toque e em segura. Durante Ouvindo, a tecla ou o notch encerram a tomada em curso, qualquer que tenha sido a origem. Com a tecla da tomada apertada, outra tecla que não é Esc encerra a tomada sem texto e sem aviso, e segue para o campo. Esc cancela durante Ouvindo e Escrevendo. A partir de 25 segundos em Ouvindo o notch mostra o tempo restante, e aos 30 segundos a tomada termina sozinha e segue para Escrevendo. Uma fala maior que esse teto não é juntada. Os estados visíveis são Ouvindo e Escrevendo. Existe uma tomada por vez. Durante Escrevendo, outra tomada não começa e o notch não cola. A cópia pela janela da bandeja funciona durante Escrevendo.
- Toda tomada termina entregue, guardada ou descartada. Entregue põe o texto no campo que estava ativo no começo, no ponto do cursor, e cria o recorte. O texto que já estava selecionado permanece. Num aplicativo que não diz ao macOS qual é o campo ativo, a cola é às cegas: o mesmo aplicativo precisa continuar na frente e o Secure Input precisa estar desligado, e entregue não confirma que o texto entrou. Guardada cria o recorte sem escrever em campo nenhum, e o aviso diz que o texto não entrou no campo. Quando a cola pelo notch não entra, o aviso é o mesmo. Descartada não cria recorte e não escreve nada. Áudio sem fala termina descartada com o aviso O áudio veio vazio., sem chamar o modelo, e o áudio é solto. Resposta do modelo só com marcas de controle termina descartada com o aviso O modelo falhou, sem recorte. Na falha do modelo, Tentar de novo começa uma tomada nova. Entregue realça o trecho que entrou no campo. Em campo que o macOS reconhece como senha não há tomada. A cola nesse campo não acontece: o aviso é Campo de senha, O Fala! não abre tomada em campos de senha., nada é escrito e a área de transferência não muda.
- O texto que entra no campo e no recorte é a fala inteira da tomada, sem marcas de controle do modelo e sem corte no meio.
- Depois de uma tomada, ou de uma cola pelo notch, a área de transferência tem o mesmo conteúdo de antes, seja texto, arquivo ou imagem. Se a pessoa copiar outra coisa nesse intervalo, a cópia nova permanece. Só a cópia pedida pela pessoa substitui o conteúdo: o botão de copiar da janela da bandeja e o copia de Guardada. Essa cópia vale também durante Escrevendo. No empréstimo, o campo recebe o texto da tomada, nunca a cópia anterior: a área só volta ao conteúdo de antes depois que o Cmd+V do Fala! chegou ao campo e o campo teve 300 ms para ler.
- O notch mostra os três recortes mais recentes e cola qualquer um deles no campo ativo. A cola deixa esse botão em Colado por 2,2 segundos. A janela da bandeja, aberta pelo Dock, lista todos os recortes, copia e apaga. Um recorte some 24 horas depois de nascer, mesmo com o Fala! fechado, ou quando a bandeja passa de 30 recortes. Sai o mais antigo. Quando o prazo e o teto vencem no mesmo passe, saem primeiro os recortes que passaram do prazo e depois o teto. Colar de novo não muda o prazo nem a ordem. A pessoa pode apagar um antes. Desfazer, por 5 segundos, devolve o recorte na mesma posição. O recorte sai do disco quando o aviso de apagado some ou quando a janela fecha. Se o prazo vence enquanto o aviso está aberto, o recorte não volta.
- O áudio fica só na memória e é descartado quando a tomada termina, em qualquer dos três finais. Os recortes ficam no disco local deste usuário, fora do iCloud e do backup do Time Machine. O texto do empréstimo da área de transferência fica só neste Mac, fora da Área de Transferência Universal, e leva as marcas de transitório e oculto, que os gerenciadores de histórico que seguem essa convenção não guardam. Mesmo assim, durante o empréstimo, outro aplicativo que observa a área pode ver o texto. A cópia pedida pela pessoa é uma cópia comum.
- O modelo é o Whisper large-v3-turbo Q8_0, no aparelho. Ele carrega quando o app abre e fica carregado enquanto o Fala! estiver aberto. O alvo mínimo é um Mac Apple Silicon com 16 GB de memória unificada. A interface está em português do Brasil. As janelas da bandeja e dos primeiros passos seguem o modo claro ou escuro do macOS. O cartão do notch, o HUD e o painel da barra de menus são sempre pretos.
- A única conexão de rede do Fala! é o download do modelo, quando a pessoa pede. Sem telemetria, sem relatório de falha enviado e sem busca de atualização. O código é público. A instalação é por download ou pelo código. Não há pacote na Mac App Store. O build tem uma opção com o modelo embarcado: `make app-com-modelo` e `make dist-com-modelo` copiam o arquivo do modelo para dentro do app e conferem o SHA-256 da revisão fixada. Com o modelo embarcado, o Fala! não abre a janela de download e não usa a rede. Sem a opção, o app e o pacote saem sem o modelo, e a pessoa baixa no primeiro uso. O atalho pede microfone e acessibilidade. As duas linhas ficam sempre visíveis, com interruptor, contagem e Continuar. Continuar só fecha a janela com 2 de 2. A conferência de 1 segundo e a volta ao app ativo atualizam os interruptores. A janela não avança sozinha. Se faltam o modelo e as permissões, a primeira janela é o download. Pronto vem depois. As permissões vêm em seguida, se falta alguma.
- O download mostra o andamento do arquivo do modelo, a porcentagem e o tempo restante, e não bloqueia a interface. O tempo restante fica em branco nos primeiros 3 segundos. A rede só começa no clique em Baixar. Uma queda guarda o parcial e a tentativa seguinte continua desse ponto. O arquivo é conferido pelo SHA-256 da revisão fixada. Hash que não bate apaga o parcial e termina em falha. Sem espaço para o que falta mais 10%, a mesma tela de falha aparece e a rede não abre. Ao terminar, a janela diz Pronto para ouvir e o modelo começa a carregar. Começar segue para as permissões, ou fecha se elas já estão concedidas.

## Fora de escopo

- iPhone, Windows e Android.
- Conta, login, sincronização e recortes compartilhados.
- Tom de voz diferente por aplicativo.
- Atalho de voz que expande um texto salvo antes.
- Editor de texto dentro do Fala!, texto com negrito ou link, e dicionário de nomes.
- Modelo na nuvem, Mac Intel, e arquivo permanente do que foi falado.
- Atualização automática do aplicativo.
- Instalação pela Mac App Store.

## Perguntas abertas

- Como uma versão seguinte juntaria uma fala maior que o teto da escuta num único texto, e se esse texto presta para um e-mail. Nesta versão a tomada termina nesse teto e segue para Escrevendo. O teto da tomada continua sendo uma decisão do produto. A junção não foi medida.
- Quão bem o Whisper acerta português do Brasil, com termos em inglês no meio, se pontua o texto, e se tira vícios de fala sem apagar uma palavra que a pessoa quis dizer. A prova nativa anotou erros e pontuação no ADR do Gemma. O dono ainda julga se isso presta. A amostra de transcrição da página de áudio do Gemma sai sem pontuação.
- O quanto o Whisper Q5 pode reduzir o pacote sem piorar o ditado real. O Q8 é o candidato embarcado. A medida do ADR anterior foi em um M1 Max, não num Mac de 16 GB.
- O macOS não oferece uma API pública para desenhar dentro do notch. Se esse desenho for frágil, a barra de menus cumpre o mesmo papel. O requisito é o controle no alto da tela, mais a janela no Dock.
- Se 300 ms bastam para os apps do dia a dia lerem a área no empréstimo. O teste cobre um campo que lê na hora e um que lê 120 ms depois. Chrome, Slack, VS Code e Notas não foram medidos. Um app que lê depois desse prazo recebe a cópia anterior, e a tomada ainda termina entregue, porque o empréstimo não lê o campo de volta.
- Se o som e o cartão Ouvindo devem esperar para aparecer. Num acorde com a Option direita a tomada some em silêncio, mas o som já tocou e o cartão piscou, porque a tomada começa na descida da tecla.
- O que o Fala! diz quando o Secure Input do macOS está ligado. Nesse estado o atalho não chega ao Fala!, e o aviso de campo de senha pode não aparecer.

## Premissas

- Confiança alta. A primeira versão é uma pessoa, em português do Brasil, num Mac Apple Silicon.
- Confiança alta. Trecho falado temporário quer dizer recorte na bandeja. Não quer dizer atalho de voz com texto salvo antes.
- Confiança alta. A cola no campo ativo faz parte do produto, como no Wispr Flow. A bandeja se soma a isso.
- Confiança alta. Campo de senha não recebe ditado.
- Confiança alta. Na dúvida sobre o destino, guardar é melhor que escrever no campo errado.
- Confiança média. 24 horas e 30 recortes são prazo e teto adequados. Dá para mudar os números sem redesenhar a bandeja.
- Confiança média. Três recortes no notch bastam para colar de novo sem abrir a janela.
- Confiança média. O recorte fica no disco local para durar as 24 horas entre um reinício e outro.
- Confiança alta. O código é público e a instalação não passa pela Mac App Store.
- Confiança alta. A Option direita é o atalho padrão, e a mesma tecla aceita toque e segura.
- Padrão reversível. O seletor Toque/Segura não escolhe o gesto. A interface mostra a tecla, como no keycap, e a dica toque e segura.
- Padrão reversível. Antes do clique em Baixar, a janela mostra o título Preparando o Fala!, a linha O Fala! precisa do modelo neste Mac., o tamanho do arquivo do modelo e o botão Baixar. A rede só começa nesse clique.
- Padrão reversível. O acento é o sinal, `#CDEF5A`, no lugar da brasa. O macOS já mostra um ponto laranja com o microfone aberto, e a brasa repetia essa cor ao lado.
- Confiança baixa. Dá para tratar a transcrição e a limpeza de vícios de fala como resolvidas. Hoje as duas são meta, não medida.
