# Fala!

Ditado no Mac, com o modelo no aparelho. A pessoa fala e o texto entra no campo ativo. O mesmo texto fica um tempo na bandeja, no notch e no Dock.

A prova nativa nomeou a stack. A linguagem é C++. O binding é a biblioteca mtmd do llama.cpp 0.8.0, build 12024. O arquivo é o Gemma 4 E4B em GGUF Q4_0, com o projetor multimodal BF16, de `ggml-org/gemma-4-E4B-it-GGUF`. O registro e as medidas da família estão em [docs/adr/0001-gemma-no-aparelho.md](docs/adr/0001-gemma-no-aparelho.md). O corpus e o comando estão em `proof/`. Manter o modelo carregado, além dessa medida, continua em aberto.

## Onde ler

- [Glossário](GLOSSARY.md) fixa as palavras. Recorte, bandeja e tomada não são a área de transferência.
- [PRD](docs/prd.md) diz o que a primeira versão faz, o que fica de fora, e o que ainda está em aberto.
- [Diretrizes](docs/diretrizes.md) desempatam quando o PRD não cobre o caso.
- [ADRs](docs/adr/) registram o Gemma no aparelho, a bandeja separada da área de transferência, o código aberto fora da loja, e a Option direita com toque e segura.
- [AGENTS.md](AGENTS.md) é a leitura de quem for implementar.
- [Decisões](docs/decisions.tsv) é o registro desta base.

## Conferir

Rode `scripts/check-foundation.sh`. Código 0 significa que os arquivos, os termos e as seções estão no lugar. O comando não prova que uma tomada funciona.

## Código

`make` compila o código neste Mac e roda os testes. `make app` gera o Fala.app. A pessoa abre esse aplicativo e ele permanece aberto, com o ícone no Dock. Ele não abre no login. A licença é Apache 2.0, no arquivo `LICENSE`. A única rede é o download do modelo, quando a pessoa pede.
