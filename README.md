# Fala!

Ditado no Mac, com o modelo no aparelho. A pessoa fala e o texto entra no campo ativo. O mesmo texto fica um tempo na bandeja, no notch e no Dock.

O ditado usa Whisper large-v3-turbo Q8_0 em português, com whisper.cpp v1.9.6 ligado ao próprio processo. O arquivo pesa 874.188.075 bytes e não precisa de um projetor. O modelo carrega uma vez e não usa rede para transcrever. Veja [a proposta e como avaliar](docs/adr/0005-whisper-embarcado.md) e [o comparativo anterior](docs/adr/0001-gemma-no-aparelho.md#comparação-com-modelos-só-de-fala).

## Onde ler

- [Glossário](GLOSSARY.md) fixa as palavras. Recorte, bandeja e tomada não são a área de transferência.
- [PRD](docs/prd.md) diz o que a primeira versão faz, o que fica de fora, e o que ainda está em aberto.
- [Diretrizes](docs/diretrizes.md) desempatam quando o PRD não cobre o caso.
- [ADRs](docs/adr/) registram o Gemma no aparelho, a bandeja separada da área de transferência, o código aberto fora da loja, e a Option direita com toque e segura.
- [AGENTS.md](AGENTS.md) é a leitura de quem for implementar.
- [Decisões](docs/decisions.tsv) é o registro desta base.

## Conferir

Rode `scripts/check-foundation.sh`. Código 0 significa que os arquivos, os termos e as seções estão no lugar. O comando não prova que uma tomada funciona.

## Instalar pelo download

Baixe o zip `Fala-0.1.0.zip`. Mova o `Fala.app` para a pasta Aplicativos e abra. Conceda o microfone e a acessibilidade. Na primeira tela, clique em Baixar. Os dois arquivos do modelo somam cerca de 5,6 GB e não vêm dentro do zip. O Fala! só começa o download se o volume tem o que ainda falta, mais 10%.

Se o Gatekeeper disser que o Fala! não pode ser aberto porque é de um desenvolvedor não identificado, o zip foi assinado sem notarização. Abra o Fala! uma vez e feche o aviso. Em Ajustes do Sistema, Privacidade e Segurança, clique em "Abrir Mesmo Assim" na linha do Fala! e confirme com a senha. Um pacote notarizado não pede esse passo.

## Instalar pelo código

```sh
git submodule update --init
make
make modelo-local
make app
open Fala.app
```

`git submodule update --init` traz a revisão fixada do whisper.cpp. `make` compila as bibliotecas estáticas e roda os testes. `make modelo-local` baixa e confere o Whisper em `proof/models` e liga o arquivo em `~/Library/Application Support/Fala/modelo`. `make app-com-modelo` embute o peso para uso sem rede. `make dist-com-modelo` gera o ZIP assinado e recusa arquivos de 2 GiB ou mais. `make app` gera o Fala.app. Esse pacote acha o modelo nessa pasta mesmo fora do repositório. A pessoa abre o aplicativo e ele permanece aberto, com o ícone no Dock. Ele não abre no login. A licença é Apache 2.0, no arquivo `LICENSE`. A única rede do app em execução é o download do modelo, quando a pessoa pede.

Se o Fala! aparece ligado na lista de Acessibilidade e a janela ACESSO continua pedindo, a permissão foi dada a um build com outra assinatura. Remova o Fala! com − e clique na linha de novo.

### Rodar os testes

`make test` precisa de um terminal com Acessibilidade em Ajustes do Sistema, porque os testes de campo leem e escrevem num campo de texto de verdade. Num terminal sem essa permissão, os testes de campo falham, e a falha não é do Fala!. O teste de máquina traz a própria janela para a frente e digita nela por cerca de dois minutos. Enquanto ele roda, deixe o Mac parado. Um clique ou uma tecla em outra janela tira o foco e reprova a tomada.

Cada tomada registra no log só números: o ruído da sala, o pico e quanto tempo teve voz. Áudio e texto não entram no log.

O log do app sai no subsistema `com.fala.Fala`. Para ver ao vivo: `log stream --predicate 'subsystem == "com.fala.Fala"'`.
