# Gemma no aparelho

Status: accepted

O Fala! transforma fala em texto com um modelo Gemma 4 que aceita áudio, rodando no Mac. A [documentação de áudio do Gemma](https://ai.google.dev/gemma/docs/capabilities/audio) descreve reconhecimento de fala nos modelos E2B, E4B e 12B, e limita cada áudio a 30 segundos. Não há outro caminho de fala nesta versão.

## Opções consideradas

- Serviço de ditado na nuvem. Fica de fora porque o Fala! existe para o áudio não sair da máquina.
- Um modelo só de fala, mais um Gemma para reescrever o texto. Fica de fora nesta versão porque o pedido é usar Gemma para a fala virar texto, e porque dois modelos disputam a mesma memória. A opção volta se uma tomada curta não ficar pronta a tempo, ou se a limpeza em português falhar de um jeito que um segundo passo resolveria.

## Consequências

- A primeira versão é Apple Silicon. Mac Intel fica de fora.
- Aos 30 segundos a tomada precisa acabar. Juntar vários trechos num texto só ainda não tem medida.
- Sem o modelo no disco, não há tomada. A pessoa baixa o arquivo uma vez. O Gemma 4 sai sob a [licença Apache 2.0](https://opensource.googleblog.com/2026/03/gemma-4-expanding-the-gemmaverse-with-apache-20.html). Uma [leitura independente da licença](https://vorplabs.com/models/gemma-license) diz que o repositório oficial não exige aceite de termos, então o download não deve pedir conta. O build confirma.
- O arquivo nomeado está na Prova nativa: Gemma 4 E4B em GGUF Q4_0, mais o projetor multimodal BF16. O 12B não é esse arquivo.
- O caminho nativo está provado nessa mesma seção: C++ e o `llama-mtmd-cli` com a biblioteca mtmd. O guia em Python não entrou. Os erros de português ficam anotados lá. O dono ainda julga se isso presta.
- O modelo carrega quando o app abre e fica carregado enquanto o Fala! está aberto. O corpo dessa residência é a tarefa seguinte. A prova mediu um processo que carrega, devolve o texto e termina.

## Prova nativa

Medida em 31/10/2026 num Mac Apple M1 Max com 32 GB, arm64. O processo nativo é o `llama-mtmd-cli` do llama.cpp 0.8.0, build 12024, Darwin arm64, com Metal. A linguagem é C++. O binding é a biblioteca mtmd do llama.cpp. O guia em Python não entrou na prova. O download dos arquivos não pediu conta.

O arquivo nomeado é o Gemma 4 E4B em GGUF Q4_0, mais o projetor multimodal BF16. Os dois vêm de `ggml-org/gemma-4-E4B-it-GGUF`. A família rodou no mesmo processo, também em Q4_0 com projetor BF16: E2B e 12B.

A fala que o processo devolve é o texto depois da última marca `<channel|>`. O trecho anterior é canal de pensamento do modelo e não é a fala. Na fala devolvida não havia marca de controle.

O corpus está em `proof/corpus`. A voz é a Luciana do macOS, 16 kHz, mono. Há duas tomadas curtas com termo em inglês no meio, um áudio em silêncio e uma no teto de escuta. O texto falado está em `proof/corpus/falas.tsv`.

No E4B, a tomada curta com deploy saiu inteira, com Aviza no lugar de Avisa e sem ponto final. A tomada curta com pull request saiu com o termo em inglês, e Mandar no lugar de Manda. A do teto chegou até a última palavra: staging saiu, sexta virou cesta, deploy saiu. O residente máximo ficou em 6,1 GB. As tomadas curtas, com o arquivo já lido do disco, terminaram em poucos segundos.

No E2B a fala também saiu, sem corte e sem marca na fala. O residente máximo ficou em 4,2 GB. pull request virou pulo recu este. staging virou tag.

No 12B o processo subiu e o residente máximo ficou em 8,7 GB. O texto não foi a fala: o modelo reescreveu, traduziu e expandiu. Por isso o arquivo nomeado não é o 12B.

No áudio em silêncio, o E4B pediu um segmento de áudio. A medida fica aqui. No app, áudio sem fala termina descartada, sem chamar o modelo.

Cada execução da prova carrega o modelo, devolve o texto e termina. O modelo não ficou residente depois que o processo saiu. A primeira carga fria, no E2B, levou cerca de 25 s. Isso é medida. A política fechada é carregar na abertura e manter enquanto o app está aberto. O corpo espera a tarefa seguinte.

Não houve segundo modelo. Pontuação e os erros acima ficam anotados. O dono julga o português.
