# Fala!

Ditado no Mac, com o modelo no aparelho. A pessoa fala e o texto entra no campo ativo. O mesmo texto fica um tempo na bandeja, no notch e no Dock.

O ditado usa Whisper large-v3-turbo Q8_0 em português, com whisper.cpp v1.9.6 ligado ao próprio processo. O arquivo pesa 874.188.075 bytes e não precisa de um projetor. O modelo carrega uma vez e não usa rede para transcrever. Veja [a proposta e como avaliar](docs/adr/0005-whisper-embarcado.md) e [o comparativo anterior](docs/adr/0001-gemma-no-aparelho.md#comparação-com-modelos-só-de-fala).

## Como usar

Na primeira abertura, o Fala! pede Microfone e Acessibilidade.

<img src="docs/imagens/permissoes.png" alt="Janela de primeiros passos com as permissões de Microfone e Acessibilidade" width="400">

Ponha o cursor num campo e use a Option direita. Um toque começa a tomada e o próximo encerra. Se preferir, segure a tecla enquanto fala e solte no fim. Esc cancela. Cada tomada vai até 30 segundos.

| Ouvindo | Escrevendo |
| --- | --- |
| <img src="docs/imagens/ouvindo.png" alt="Notch ouvindo, com as barras da voz" width="384"> | <img src="docs/imagens/escrevendo.png" alt="Notch escrevendo, com a dica de Esc" width="384"> |

Quando o texto entra no campo, a tomada termina entregue. Se não entrar, termina guardada, e o botão copia deixa o texto na área de transferência.

| Entregue | Guardada |
| --- | --- |
| <img src="docs/imagens/entregue.png" alt="Notch com o texto entregue no campo ativo" width="384"> | <img src="docs/imagens/guardada.png" alt="Notch com o texto guardado e o botão copia" width="384"> |

Toda tomada com texto vira um recorte. O notch mostra os três mais recentes e cola qualquer um deles no campo ativo.

<img src="docs/imagens/recortes-no-cartao.png" alt="Notch com os três recortes mais recentes" width="384">

A janela da bandeja, aberta pelo Dock, lista todos os recortes, copia, apaga e troca o atalho. Cada recorte dura 24 horas, e a bandeja guarda até 30.

<img src="docs/imagens/bandeja-com-recortes.png" alt="Janela da bandeja com cinco recortes" width="520">

O item da barra de menus abre um painel para ouvir, colar o último recorte, abrir a bandeja, ocultar o notch e encerrar o app. Numa tela sem notch, um HUD abaixo da barra mostra o estado da tomada.

| Painel da barra de menus | HUD sem notch |
| --- | --- |
| <img src="docs/imagens/menu-da-barra.png" alt="Painel do item da barra de menus" width="290"> | <img src="docs/imagens/hud-ouvindo.png" alt="HUD ouvindo numa tela sem notch" width="300"> |

As imagens vêm da [referência visual](docs/referencia/sinal.html), com textos de exemplo.

## Onde ler

- [Glossário](GLOSSARY.md) fixa as palavras. Recorte, bandeja e tomada não são a área de transferência.
- [PRD](docs/prd.md) diz o que a primeira versão faz, o que fica de fora, e o que ainda está em aberto.
- [Diretrizes](docs/diretrizes.md) desempatam quando o PRD não cobre o caso.
- [ADRs](docs/adr/) registram a escolha do modelo local, a bandeja separada da área de transferência, o código aberto fora da loja, e a Option direita com toque e segura.
- [AGENTS.md](AGENTS.md) é a leitura de quem for implementar.
- [Decisões](docs/decisions.tsv) é o registro desta base.

## Conferir

Rode `scripts/check-foundation.sh`. Código 0 significa que os arquivos, os termos e as seções estão no lugar. O comando não prova que uma tomada funciona.

## Instalar pelo download

Quando a Release publicar um ZIP desta versão, escolha `Fala-0.1.1-com-modelo.zip` para a primeira abertura sem internet. Descompacte, mova `Fala.app` para Aplicativos e conceda Microfone e Acessibilidade. O Whisper já está no app: não há etapa de download.

A variante leve `Fala-0.1.1.zip`, se publicada para esta versão, não inclui o Whisper. Nela, clique em Baixar para obter o único arquivo do modelo, de cerca de 874 MB. O Fala! só inicia essa transferência se o volume tiver o espaço que falta, mais 10%.

Não desative nem contorne o Gatekeeper. Se o Mac bloquear o app, confira se o ZIP é o oficial e aguarde um pacote notarizado. Este texto não afirma que os pacotes Whisper já estão publicados.

## Instalar pelo código

Antes, instale no Mac, com macOS 12 ou mais novo:

- As Command Line Tools do Xcode, com `xcode-select --install`. Elas trazem o compilador, o `swiftc` e o `codesign`.
- O CMake, que compila o whisper.cpp. O Makefile procura o `cmake` no PATH e depois em `/opt/homebrew/bin`. Pelo Homebrew: `brew install cmake`.
- Para `make test`, também o Node 22 ou mais novo e o Google Chrome em `/Applications`. O teste visual usa os dois.

```sh
git clone https://github.com/souza-vinicius/fala.git
cd fala
git submodule update --init
make modelo-local
make app
open Fala.app
```

`git submodule update --init` traz a revisão fixada do whisper.cpp. `make modelo-local` baixa e confere o Whisper em `proof/models` e liga o arquivo em `~/Library/Application Support/Fala/modelo`. `make app-com-modelo` embute o peso para uso sem rede. `make dist-com-modelo` gera o ZIP assinado e notarizado e recusa arquivos de 2 GiB ou mais. Sem `NOTARY_PROFILE` válido, `make dist` e `make dist-com-modelo` param antes de compilar. `SO_ASSINADO=1` gera um ZIP só assinado, com `-nao-notarizado` no nome, para conferência, e esse ZIP não vai para a Release. `make app` compila o whisper.cpp e o app e gera o Fala.app, assinado neste Mac com o Developer ID, se houver um, ou com assinatura local. Esse pacote acha o modelo nessa pasta mesmo fora do repositório. A pessoa abre o aplicativo e ele permanece aberto, com o ícone no Dock. Ele não abre no login. A licença é Apache 2.0, no arquivo `LICENSE`. A única rede do app em execução é o download do modelo, quando a pessoa pede.

Se o Fala! aparece ligado na lista de Acessibilidade e a janela ACESSO continua pedindo, a permissão foi dada a um build com outra assinatura. Remova o Fala! com − e clique na linha de novo.

### Rodar os testes

`make test` compila e roda os testes. O `make` sem alvo não roda os testes: ele faz o mesmo que `make modelo-local`. `make test` precisa de um terminal com Acessibilidade em Ajustes do Sistema, porque os testes de campo leem e escrevem num campo de texto de verdade. Num terminal sem essa permissão, os testes de campo falham, e a falha não é do Fala!. O teste de máquina traz a própria janela para a frente e digita nela por cerca de dois minutos. Enquanto ele roda, deixe o Mac parado. Um clique ou uma tecla em outra janela tira o foco e reprova a tomada.

Cada tomada registra no log só números: o ruído da sala, o pico e quanto tempo teve voz. Áudio e texto não entram no log.

O log do app sai no subsistema `com.fala.Fala`. Para ver ao vivo: `log stream --predicate 'subsystem == "com.fala.Fala"'`.
