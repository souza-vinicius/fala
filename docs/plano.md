# Plano

A ordem de implementação do Fala!. O mapa é `docs/arquitetura.md`. O comportamento é o PRD. Este arquivo diz o que vem antes do quê, e o que pode correr ao mesmo tempo.

A prova nomeou a linguagem, o encaixe do Gemma e o arquivo. O registro está no ADR do Gemma e no README. O aplicativo é o que a pessoa abre. Números de prazo, teto e escuta ficam no PRD. Este plano não os copia.

## Ordem

0. A prova. O miolo é sequencial. A cópia das telas corre ao lado.
1. Os tipos do mapa, com portas falsas. Sequencial e curta. Trava a forma que a etapa 2 usa.
2. Sete trilhas ao mesmo tempo: domínio, fala, microfone, campo, permissões, disco, desenho no alto.
3. Quatro superfícies ao mesmo tempo, ainda em portas falsas. Podem começar quando os tipos públicos existem, sem esperar o fim da etapa 2.
4. A raiz liga as portas reais. Sequencial. É a primeira tomada no campo de outro aplicativo.
5. Os cenários na máquina. Independentes entre si.
6. A instalação. Sequencial, depois que a etapa 5 passa.

Uma decisão em aberto não bloqueia a etapa. O padrão reversível entra no PRD e em `docs/decisions.tsv`.

## Etapa 0. A prova

Bloqueia o app. O guia oficial do Gemma em Python não conta como prova.

Em sequência, com um paralelo no começo:

0.1 O corpus. Tomadas curtas em português do Brasil, com termo em inglês no meio, um áudio vazio, e uma no teto de escuta. O texto esperado é a fala inteira, sem marca de controle e sem corte no meio. O corpus não escolhe arquivo.

0.2 O processo nativo. No Mac Apple Silicon de 16 GB, um processo nativo carrega um Gemma 4 com áudio e devolve texto. 0.1 e 0.2 começam juntos. Nenhuma das duas espera a outra para começar. 0.3 espera as duas.

0.3 A família. Os arquivos da família rodam nesse processo, sobre o corpus. Cabe na memória. A tomada curta termina enquanto a pessoa espera. O texto sai inteiro e sem marca de controle. O dono julga o português com termo em inglês. Pontuação e vícios de fala ficam anotados. Não entra um segundo modelo para consertá-los.

0.4 O registro. Um escrito nomeia a linguagem, o binding e o arquivo. Atualiza o ADR do Gemma e o README. O que a prova mediu sobre o modelo ficar carregado fica anotado como medida. Vira política só se o dono fechar.

Paralelo com a etapa 0 inteira, e não usa o resultado dela: o texto que a pessoa lê. Permissões, download, falha do download, Ouvindo, Escrevendo, Entregue, Guardada, Descartada, campo de senha, cola. As palavras são as do glossário. O nome é Fala!. Ditado, Colar e iCloud ficam de fora. Quando a cola não entra, a frase é "O texto não entrou no campo."

Pronto quando o registro existe e um áudio do corpus virou texto dentro do processo nativo.

## Etapa 1. Os tipos

Depende de 0.4. Uma fatia só.

O primeiro código do app traduz o mapa: tipos, `open`, portas com corpo falso, `PlainText` que só a porta de fala constrói. Atalho, notch e janela não importam `State`, `Tray`, `Audio` nem `Speech`. Um teste: uma tomada falsa termina entregue, guardada ou descartada, e o áudio não aparece num recorte.

Pronto quando isso compila e o teste passa. A etapa 2 usa esses tipos e não cria outros.

## Etapa 2. Sete trilhas

Dependem da etapa 1. Correm ao mesmo tempo. Nenhuma escreve a fase. A fase é da trilha 2A.

2A Domínio. `gesture`, `cancel`, `end_listening`, `commit`, `cola`, `ranked`, `admit`. Relógio injetado. Portas falsas. Uma tomada por vez. Esc descarta. O teto da escuta encerra pelo caminho normal, não como descarte. Escrita sem leitura de volta não é seguida de empréstimo. Foco que saiu do campo capturado não empresta. Senha não cria tomada. Cola não muda `born`. Queda depois de `admit` e antes de `commit` deixa o recorte.

2B Fala e modelo. A porta real usa o binding e o arquivo do registro. `transcribe` consome o áudio e completa uma vez, pelo callback, com `PlainText`, `marks_only` ou falha. Sem segundo modelo. A única rede dessa trilha é o download que a pessoa pede.

2C Microfone. `start`, `stop`, `silent`. O áudio fica na memória. `stop` tira os bytes. Não há arquivo de áudio.

2D Campo e área de transferência. Uma trilha só, porque os dois braços são o `commit`. Escrita com leitura de volta. Empréstimo que devolve texto, arquivo ou imagem inteiros, ou não mexe na área. `replace` só quando a pessoa copia. Não rouba o foco. Não ativa a janela do Fala!.

2E Permissões e download. Microfone e acessibilidade. O atalho e o controle do notch exigem as duas. Download sem conta, com falha e nova tentativa. Arquivo incompleto não libera tomada.

2F Disco da bandeja. A lista é a do domínio. O store troca o conjunto inteiro. Fora do iCloud e do Time Machine. Sair da bandeja é sair do disco. Sem daemon: a poda roda no próximo `advance` ou `open`.

2G Desenho no alto. Cartão preto, campo claro, um acento no estado e na frase que acabou de entrar. Ouvindo cabe na linha da câmera. Se desenhar dentro do notch for frágil, o mesmo cartão vai para a barra de menus. O spike não cria outra porta.

2A é a mais longa. As outras não esperam o fim dela.

## Etapa 3. Superfícies

Podem começar quando `Picture`, `Top`, `TrayWindow` e `Gate` existem, em paralelo com o miolo da etapa 2. Usam portas falsas até a etapa 4. As quatro correm juntas.

- Tap. Observa `listen`. Engole o evento quando `consumed`. Esc chama `cancel`. Não classifica toque e segura.
- Cartão. Pinta o `Picture`. O som curto só quando `chime`. A cola recebe `ClipId`.
- Janela. Lista, copia, apaga, troca a tecla. Mostra o tempo que falta em cada recorte, sem inventar um limiar de "perto". Sem gesto e sem cola.
- Primeiras telas. Download e permissões. Quando faltam os dois, `first_screen` devolve permissions e o download pode ser pedido ao lado.

Um evento pinta uma vez. Quem chamou pinta a devolução. O relógio e o fim do modelo pintam pelo gancho. Os dois não disparam no mesmo evento.

## Etapa 4. A raiz

Depende de 2A a 2F e das superfícies. Sequencial.

`open` liga as portas reais. Uma tomada de um áudio do corpus, num campo de outro aplicativo, termina entregue, com o recorte no topo da bandeja. Essa é a primeira tomada que o build prova.

## Etapa 5. Na máquina

Depende da etapa 4. O modelo já está no disco. Os cenários são independentes e podem correr juntos.

- Entregue no campo que estava ativo no começo.
- Sem campo, foco mudou, ou a escrita não entrou: guardada, campo como estava, área de transferência como estava.
- Esc, áudio vazio, ou falha do modelo: descartada, sem recorte, sem escrita.
- Cola pelo notch sem tirar o foco. Colar de novo não muda prazo nem ordem.
- A cópia pela janela substitui a área de transferência. Apagar some do disco.
- Com o Fala! fechado, passado o prazo, o recorte não aparece na abertura.
- Campo de senha que o Mac reconhece não começa. A Option esquerda não começa.
- Não começa uma segunda tomada. O notch não cola durante Escrevendo.
- No teto da escuta, a tomada segue para Escrevendo e um dos três finais.
- Download interrompido oferece tentar de novo. Sem o arquivo completo, não há tomada.

## Etapa 6. Instalação

Depende da etapa 5. Feita nesta base.

Instalação por download ou pelo código. Licença Apache 2.0 até o dono nomear outra. Sem telemetria, sem relatório de falha enviado, sem busca de atualização, sem pacote na Mac App Store.

O download corre fora da thread principal, com andamento, retomada do parcial e conferência do arquivo. `make dist` gera o zip assinado e notarizado em `build/dist`, sem o modelo. Sem perfil de notarização, o comando para antes de compilar e mostra como guardar a credencial. `SO_ASSINADO=1` gera um zip só assinado, com `-nao-notarizado` no nome, só para conferência. A conferência do build falha se uma API de rede aparecer fora da porta Models.

Pronto quando `make test` passa, com o download local e a linha dos sockets, e `make dist` deixa o zip.

## Decisões fechadas

O dono fechou o corpo. O requisito está no PRD. Uma decisão em aberto não para a implementação: o padrão reversível entra no PRD e em `docs/decisions.tsv`, e o relatório final o lista.

- Toque é abaixo do limiar de segura. No limiar ou acima, é segura. No toque, o próximo aperto encerra. Na segura, soltar encerra.
- Durante Ouvindo, a tecla ou o notch encerram a tomada em curso.
- Áudio sem fala termina descartada, sem chamar o modelo. O aviso é Não havia fala. O áudio é solto.
- Resposta só com marcas de controle termina descartada, com o aviso O modelo falhou, sem recorte.
- Quando a cola pelo notch não entra, o aviso é O texto não entrou no campo.
- A cola em campo de senha não acontece. O aviso é O Fala! não dita ali. Nada é escrito e a área de transferência não muda.
- A cópia pela janela funciona durante Escrevendo e devolve replaced.
- No mesmo passe, o prazo poda antes do teto.
- A tecla nova usa a mesma permissão de acessibilidade e começa a tomada, em toque e em segura.
- Quando faltam o modelo e as permissões, a primeira tela mostra as permissões. O download pode ser pedido ao lado.
- O modelo carrega na abertura e fica enquanto o Fala! está aberto. O corpo está na porta `Speech`.
- No teto da escuta a tomada termina e segue para Escrevendo. Fala maior que o teto não é juntada.
- Padrão reversível: com a tecla da tomada apertada, outra tecla encerra a tomada sem texto e sem aviso, e segue para o campo.

## Costuras abertas

Cada uma está em `docs/arquitetura.md`, com o lugar no código. Não são etapa. O corpo espera o dono.

- Se a espera de 300 ms do empréstimo basta nos apps do dia a dia. O campo já não recebe a cópia anterior quando lê na hora ou até 120 ms depois.
- O que o Fala! mostra quando o Secure Input do macOS esconde as teclas do tap.

## Fora deste plano

Conta, login, sincronização, editor, formatação, atalho de voz, dicionário de nomes, tom por aplicativo, modelo na nuvem, Mac Intel, iPhone, Windows, Android, e a Mac App Store.
