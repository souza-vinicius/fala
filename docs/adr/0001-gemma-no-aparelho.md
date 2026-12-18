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
- O caminho nativo está provado nessa mesma seção: C++ e a biblioteca mtmd do llama.cpp b12024, ligada no processo do Fala!, com o modelo residente. A prova original usou o `llama-mtmd-cli`. O guia em Python não entrou. Os erros de português ficam anotados lá. O dono ainda julga se isso presta.
- O modelo carrega quando o app abre e fica carregado enquanto o Fala! está aberto.

## Prova nativa

Medida em 31/10/2026 num Mac Apple M1 Max com 32 GB, arm64. O processo nativo é o `llama-mtmd-cli` do llama.cpp 0.8.0, build 12024, Darwin arm64, com Metal. A linguagem é C++. O binding é a biblioteca mtmd do llama.cpp. O guia em Python não entrou na prova. O download dos arquivos não pediu conta.

O arquivo nomeado é o Gemma 4 E4B em GGUF Q4_0, mais o projetor multimodal BF16. Os dois vêm de `ggml-org/gemma-4-E4B-it-GGUF`. A família rodou no mesmo processo, também em Q4_0 com projetor BF16: E2B e 12B.

A fala que o processo devolve depende da saída. Se a saída tem `<channel|>`, a fala é o texto depois da última marca. O trecho anterior é canal de pensamento do modelo e não é a fala. Se a saída não tem essa marca, a fala é a saída inteira, sem marcas de controle e sem o rodapé de tempo. Saída vazia não é fala. Saída só com marcas não é fala. Falha fica para erro de inferência: carga, decodificação ou exceção.

O corpus está em `proof/corpus`. A voz é a Luciana do macOS, 16 kHz, mono. Há duas tomadas curtas com termo em inglês no meio, um áudio em silêncio e uma no teto de escuta. O texto falado está em `proof/corpus/falas.tsv`.

No E4B, a tomada curta com deploy saiu inteira, com Aviza no lugar de Avisa e sem ponto final. A tomada curta com pull request saiu com o termo em inglês, e Mandar no lugar de Manda. A do teto chegou até a última palavra: staging saiu, sexta virou cesta, deploy saiu. O residente máximo ficou em 6,1 GB. As tomadas curtas, com o arquivo já lido do disco, terminaram em poucos segundos.

No E2B a fala também saiu, sem corte e sem marca na fala. O residente máximo ficou em 4,2 GB. pull request virou pulo recu este. staging virou tag.

No 12B o processo subiu e o residente máximo ficou em 8,7 GB. O texto não foi a fala: o modelo reescreveu, traduziu e expandiu. Por isso o arquivo nomeado não é o 12B.

No áudio em silêncio, o E4B pediu um segmento de áudio. A medida fica aqui. No app, áudio sem fala termina descartada, sem chamar o modelo.

A prova de 31/10/2026 carregava o modelo em cada execução e terminava o processo. A primeira carga fria, no E2B, levou cerca de 25 s. Em 3/11/2026 o Fala! liga a biblioteca mtmd do llama.cpp b12024 no próprio processo. O modelo carrega na abertura e permanece. No mesmo Mac, o app aberto fora do repositório registrou a carga em 4,8 s e, na repetição, em 5,8 s, com o arquivo já no cache de página, em `~/Library/Application Support/Fala/modelo`. O RSS ficou entre 4,5 GB e 4,7 GB (4672992 KB e 4892576 KB). Com o modelo já carregado, duas tomadas do corpus correram no mesmo processo e a carga contou 1. A de deploy levou de 5,0 s a 5,6 s (5031 ms, 5516 ms e 5576 ms) do fim da fala até o texto no campo. O texto foi o da prova: Aviza o time que o deploy ficou para amanhã. A de review, naquela passagem, levou de 0,6 s a 1,3 s (1307 ms, 649 ms e 555 ms) até o cartão fechar. O texto bruto era o da prova, Mandar a nota do pull request para o financeiro hoje., e não trazia a marca de canal. A regra da época descartou a tomada. A regra nova trata essa saída como fala.

Em 3/11/2026 as quatro tomadas do corpus rodaram no mesmo processo, com o modelo já carregado, com o pensamento ligado e desligado. O template gravado no GGUF do Gemma 4 E4B aceita `enable_thinking`. Ligado, ele injeta `<|think|>` e o modelo escreve o canal de pensamento antes da fala. Desligado, essa injeção não entra. A temperatura continuou 0 e o prompt continuou o mesmo. O tempo é o do fim da fala até o texto no campo. No silêncio não há texto: o tempo é o do cartão fechado, e o modelo não é chamado.

Pensamento ligado. curto-deploy: 7704 ms, entregue, Aviza o time que o deploy ficou para amanhã. curto-review: 835 ms, entregue, Mandar a nota do pull request para o financeiro hoje. teto: 16561 ms, entregue, o parágrafo até a última palavra, com a vírgula antes de e o termo staging. vazio: 1,3 ms, descartada, campo vazio.

Pensamento desligado. curto-deploy: 997 ms, entregue, Avise ao time que o deploy ficou para amanhã. curto-review: 506 ms, entregue, a mesma frase da prova. teto: 3190 ms, entregue, o mesmo parágrafo sem a vírgula antes de e o termo staging. vazio: 0,6 ms, descartada, campo vazio.

O dono comparou os dois textos com o falado em `proof/corpus/falas.tsv`. Ligado e desligado erram parecido: Aviza o time contra Avise ao time, e uma vírgula na tomada longa. O desligado é de 5 a 7 vezes mais rápido (997 ms contra 7704 ms; 3190 ms contra 16561 ms). O Fala! roda com o pensamento desligado.

Não houve segundo modelo. Pontuação e os erros acima ficam anotados. O dono julga o português.
