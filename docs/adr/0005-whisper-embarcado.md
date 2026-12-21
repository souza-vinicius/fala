# Whisper embarcado

Status: proposto, pendente de avaliação no Mac.

O candidato troca o Gemma 4 E4B e seu projetor pelo Whisper large-v3-turbo Q8_0, um modelo dedicado à transcrição. Isso mantém um único motor no processo, com Metal, português selecionado, áudio PCM de 16 kHz na memória e sem tradução. Uma tomada não recebe contexto da anterior. Atalho, teto da tomada, descarte de silêncio antes do motor e entrega ao campo não mudam.

- Motor: whisper.cpp v1.9.6, commit `96ec4d9823e9d0211944172da35f9f29134af990`.
- Pesos: `ggml-large-v3-turbo-q8_0.bin`, 874.188.075 bytes, revisão e SHA-256 fixados em `src/ports/models.mm`.
- Motor e pesos em MIT, com os avisos no app. O código próprio do Fala! permanece Apache 2.0.
- Na versão com modelo, o pacote leva só o Whisper. A alternativa leve continua exigindo um clique para baixar o modelo. A troca não apaga o Gemma da pasta de quem já o baixou, nem mexe na bandeja.
- Os testes do ADR anterior são sintéticos. O experimento não pressupõe equivalência de qualidade em fala real nem limpeza de vícios de linguagem.

## Antes de integrar

1. Em checkout separado no Mac: `git submodule update --init`, `make modelo-local`, `make test` e `make app-com-modelo`.
2. Abra o pacote embarcado num usuário sem cache e com rede desligada. Conceda permissões e dite num editor descartável. Não deve aparecer a etapa de download. Confira o atalho, o cancelamento, o silêncio, uma tomada longa e duas tomadas seguidas sem recarga ou mistura de texto.
3. Use as mesmas falas reais para comparar Gemma e Whisper: nomes, valores, ruído leve, pausas, deploy e pull request. Anote erros, pontuação, tempo do fim da fala até o texto e memória. Faça a comparação de qualidade sem depender dos logs sintéticos.
4. Rode `make dist-com-modelo` com Developer ID e `NOTARY_PROFILE` válido. Sem `NOTARY_PROFILE`, o comando para. Um ZIP só assinado sai com `SO_ASSINADO=1` e `-nao-notarizado` no nome, para conferência, e não é candidato a publicação. Meça o ZIP final `build/dist/Fala-0.1.0-com-modelo.zip` em bytes, abaixo de 2 GiB. Extraia o app desse ZIP e rode `codesign --verify --deep --strict Fala.app` e `xcrun stapler validate Fala.app`. Repita o teste do passo 2 com o app extraído num Mac Apple Silicon sem cache, já desconectado e sem contornar o Gatekeeper.
5. Se a qualidade não servir, não integre este PR. Compare Q5 separadamente, sem incluir dois modelos no pacote.
