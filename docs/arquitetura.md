# Arquitetura

Mapa do aplicativo que a pessoa abre e que permanece aberto, com o ícone no Dock. Ele não abre no login. A porta Speech usa o whisper.cpp no processo. A escolha e as condições de avaliação estão no ADR do Whisper. As palavras do glossário valem aqui. O nome do aplicativo é Fala!.

O shell é um controle remoto. Atalho e notch, ou a barra de menus no lugar do notch, compartilham uma porta. A janela do Dock não começa tomada e não cola.

## Uso

A raiz de composição abre o módulo uma vez, entrega as portas e guarda o gancho de desenho. Cada superfície recebe uma capacidade. A janela nunca recebe `Top`. O notch nunca recebe `TrayWindow`.

```
surfaces = open(deps, draw)

shortcut.watch(surfaces.top)
notch.watch(surfaces.top)
dock_window.watch(surfaces.window)
first_screens.watch(surfaces.gate)
```

Um método que a superfície chamou devolve `Picture`. A superfície pinta essa devolução e não pinta de novo pelo gancho. O relógio e o fim do modelo não têm quem espere: só eles chamam `draw`. Um evento, uma pintura.

### Atalho

```
on edge(key, edge, now):
    picture = top.gesture(key(key), edge, now)
    tap.subscribe(picture.listen)
    if picture.consumed: swallow the event
    paint(picture)

on escape(now):
    picture = top.cancel(now)
    paint(picture)

on other_key_down(key, now):
    if the card is listening and key is not in listen:
        paint(top.chord(now))
    let the key through
```

`gesture` decide se a tecla é o atalho. O shell não compara Option esquerda com Option direita. `listen` é o conjunto que o tap observa: a tecla do atalho e, se a tomada em curso nasceu de uma tecla, essa tecla. Trocar o atalho no meio de uma segura ainda entrega o soltar.

### Notch, ou a barra de menus

```
on control(edge, now):
    picture = top.gesture(notch, edge, now)
    paint(picture)

on pick(id, now):
    picture = top.cola(id, now)
    paint(picture)
```

Não há segundo método de começar. Não há `cola` na janela. Numa tela sem notch, o item da barra e o menu escuro chamam o mesmo `Top`. O HUD pinta os estados da tomada e some no ocioso e com o menu aberto. A troca segue `NSApplicationDidChangeScreenParametersNotification`.

O realce da frase entregue é um painel transparente, sem foco, que ignora o mouse, no retângulo que o campo devolve para o trecho inserido. Sem retângulo, não há painel e não há aviso. O ícone do Dock nasce no build, a partir do ícone do Dock da referência visual, e entra no `Info.plist`.

### Janela do Dock

```
on show(now):
    paint(window.view(now))

on copy(id):
    window.copy(id)

on delete(id, now):
    paint(window.delete(id, now))

on undo(now):
    paint(window.undo(now))

on commit_delete(now):
    window.commit_delete(now)

on change_shortcut(key, now):
    picture = window.set_shortcut(key, now)
    tap.subscribe(picture.listen)
    paint(picture)
```

A janela não tem `gesture` nem `cola`. Abrir pelo Dock tira o foco, então ela copia ou apaga.

### Primeiras telas

```
on download():
    gate.pull()

on which_screen():
    gate.first_screen()
```

`pull` é o download que a pessoa pediu, e só depois do clique. Quando faltam o modelo e as permissões, `first_screen` devolve model. Pronto vem no fim do download. As permissões são a janela seguinte, se falta alguma. As duas linhas ficam visíveis, com contagem e Continuar. A janela não avança sozinha.

## Mapa

Um estado privado, três capacidades, oito portas. As portas só têm nome na raiz de composição.

| Estado | Dono | O resto |
| --- | --- | --- |
| A tomada viva: fase, campo capturado, gesto, atalho, último aviso | `State`, privado | As superfícies pedem mudança. Ninguém mais escreve. |
| A bandeja: a única lista de recortes, e os arquivos | `Tray`, privado | `State` pede admitir, apagar ou podar. O shell não guarda outra lista. |
| Amostras enquanto Ouvindo | `Mic` | `stop` tira o áudio. A fase não guarda outro buffer. |
| Os bytes depois de `stop`, até o modelo ou o descarte | `writing.buffer` | Ou `here(Audio)`, ou já `handed` ao `Speech`. Nunca os dois. |
| Campo e leitura de volta | `Field` | Capturado no começo. A entrega usa essa captura. A cola captura de novo. |
| Conteúdo da área de transferência | `Pasteboard` | `borrow` na entrega e na cola. `replace` na cópia da janela. Guardada não chama. |
| Fala que entra, texto que sai, arquivo e residência | `Speech` | A tomada chama `transcribe`. A porta real carrega o modelo uma vez, no processo, na abertura ou assim que o download termina. |
| O arquivo do modelo e o download | `Models` | `Gate.pull` começa fora da thread principal. Sem arquivo conferido, não há tomada. |
| Fatos das permissões | `Permissions` | O domínio só lê `missing`. O shell pede pela porta quando a pessoa clica na linha. |
| Os números | `Limits`, privado | Constantes de prazo, teto, cartão, contagem, teto da escuta e limiar de segura. O PRD é onde a pessoa lê. A conferência falha se divergirem. Não é porta. |
| Despertar do relógio | `Clock` | Chama o mesmo `advance` de todo método público. |

Atalho, notch, barra de menus e janela do Dock importam `Top`, `TrayWindow` ou `Gate`. Importar `State`, `Tray`, `Audio`, `Pasteboard`, `Field` ou `Speech` a partir dessas superfícies quebra o build. A raiz é o único código que nomeia `Deps`.

O desenho mora em `src/shell/`. `main.mm` é a raiz: atalho, relógio, cola e o lugar das janelas. As linhas do app vão para o log do sistema no subsistema `com.fala.Fala`, categoria `app`. O comando é `log stream --predicate 'subsystem == "com.fala.Fala"'`. A cada troca de cartão o log diz só o estado, ouvindo, escrevendo ou repouso, nunca o texto. Ao encerrar, solta a porta de fala antes do processo sair. Enquanto a janela de permissões está aberta, o relógio confere as permissões. Voltar a ser o app ativo também confere. A Option direita é instalada quando a acessibilidade chega. `card_view.mm` pinta o cartão, o HUD e a janela do modelo e das permissões a partir de um `Picture`. `tray_window.mm` pinta a bandeja a partir de um `TrayView`. `menu_bar.mm` pinta o item da barra e o menu escuro quando a tela não tem notch. `tokens.h` guarda cor, tamanho, raio, sombra e tempo da referência visual. `draw.mm` é o texto, o ícone e a moldura comum. O realce da frase entregue e o ícone do Dock saem do mesmo desenho. Nenhuma dessas vistas guarda fase.

Ouvindo e Escrevendo são fases de um estado. Não são pacotes em sequência.

## Tipos

Os nomes públicos são os do uso.

```
fn open(deps: Deps, draw: (Picture) -> ()) -> Surfaces
    = not implemented

Surfaces = { top: Top, window: TrayWindow, gate: Gate }

fn Top.gesture(source: Source, edge: Edge, now: Instant) -> Picture
    = not implemented

fn Top.cancel(now: Instant) -> Picture
    = not implemented

fn Top.cola(id: ClipId, now: Instant) -> Picture
    = not implemented

fn Top.chord(now: Instant) -> Picture
    = not implemented

fn TrayWindow.view(now: Instant) -> TrayView
    = not implemented

fn TrayWindow.copy(id: ClipId) -> CopyResult
    = not implemented

fn TrayWindow.delete(id: ClipId, now: Instant) -> TrayView
    = not implemented

fn TrayWindow.undo(now: Instant) -> TrayView
    = not implemented

fn TrayWindow.commit_delete(now: Instant) -> TrayView
    = not implemented

fn TrayWindow.set_shortcut(key: Key, now: Instant) -> TrayView
    = not implemented

fn Gate.recheck() -> Picture
    reavalia o gate bloqueado sem mudar a regra
    as duas linhas continuam, e o interruptor acompanha o sistema
    a janela não avança sozinha

fn Gate.pull() -> Picture
    = not implemented

fn Gate.first_screen() -> FirstScreen
    modelo faltando devolve model, mesmo com permissão faltando
    só permissão faltando devolve permissions
```

```
Source = notch | key(Key)
Edge   = down | up
Key    = opaque

Picture = {
    card:     Card,
    front:    [Clip],
    accent:   Accent,
    chime:    bool,
    gate:     GateView,
    consumed: bool,
    listen:   Set<Key>,
    tray_count: Int
}

Card =
    listening { remaining: Remaining }
  | writing
  | idle { notice: Notice }

Remaining = hidden | left(Duration)
Accent    = quiet | state | phrase(ClipId)

Notice =
    none
  | delivered { clip: ClipId }
  | held { clip: ClipId }
  | discarded { why: DiscardWhy }
  | password
  | cola_did_not_enter { clip: ClipId }

DiscardWhy = cancelled | empty_audio | model_failed

GateView =
    clear
  | blocked { missing: Set<Blocker> }
  | fetching { fraction: Fraction }
  | fetch_failed

Blocker = model | microphone | accessibility

Clip = { id: ClipId, text: PlainText, born: Instant }
ClipId = TakeId

TrayView = { rows: [Row], shortcut: Key, listen: Set<Key> }
Row      = { clip: Clip, remaining: Duration }
CopyResult = replaced | missing

FirstScreen = model | permissions | none
```

`PlainText` não é vazio e não tem marca de controle. Só `Speech` constrói. O shell desenha e não fabrica.

`front` é o prefixo da única lista ordenada. O shell não fatia. `tray_count` é o tamanho da bandeja antes desse prefixo. O rodapé dos recortes no cartão lê esse número. `listen` sai do atalho e, quando a tomada nasceu de uma tecla, dessa tecla. `chime` só na passagem para Ouvindo. `Card.writing` não tem duração.

### Estado privado

O shell não nomeia estes tipos.

```
State = { phase: Phase, shortcut: Key, tray: Tray }

Phase =
    idle { notice: Notice }
  | listening { id: TakeId, since: Instant, aim: Aim, origin: Source, press: Press }
  | writing   { id: TakeId, since: Instant, aim: Aim, buffer: Buffer }

Press  = holding { down_at: Instant } | armed
Buffer = here(Audio) | handed(Cancel)
Aim    = field { token: FieldToken, read_back: ReadBack } | no_target
ReadBack = possible | impossible

Audio = opaque bytes in memory
```

`listening` não tem campo de áudio. O microfone aberto é o único buffer. `Clip` e `Picture` não guardam áudio. Não há tipo `Mode`. Não há lista de tomadas. `phase` é um valor.

```
fn newer(a: Clip, b: Clip) -> bool
    = not implemented

fn ranked(now: Instant) -> [Clip]
    = not implemented
```

Nada na API move um recorte. A cola não escreve `born`.

### Portas

Nada de objeto de acessibilidade, item de pasteboard ou token de modelo atravessa estas assinaturas.

```
Deps = {
    mic: Mic, field: Field, pasteboard: Pasteboard, speech: Speech,
    models: Models, permissions: Permissions, clips: ClipStore,
    clock: Clock, default_shortcut: Key
}

fn Mic.start()
    = not implemented
fn Mic.stop() -> Audio
    = not implemented
fn Mic.silent(audio: Audio) -> bool
    = not implemented

fn Field.capture() -> password | aim(Aim)
    = not implemented

fn Field.still(token: FieldToken) -> here | moved
    = not implemented

fn Field.write_and_read_back(token: FieldToken, text: PlainText) -> WriteOutcome
    insere `text` no `location` do intervalo selecionado e lê o valor de volta.
    Comprimento zero é o cursor. Comprimento maior é a seleção, que permanece.

WriteOutcome = confirmed | failed | focus_moved | uncertain

fn Pasteboard.borrow(text: PlainText) -> restored | person_copied | unrestorable
    = not implemented

fn Pasteboard.replace(text: PlainText)
    = not implemented

fn Speech.transcribe(audio: Audio, cancel: Cancel, done: (TakeId, Transcript) -> ())
    = not implemented
fn Speech.abandon(cancel: Cancel)
    = not implemented

Transcript =
    words(PlainText)
  | nothing
  | failed
  | marks_only

fn Models.ready() -> bool
fn Models.fetch() -> started | already | failed
fn Models.progress() -> fetching(Fraction) | failed | ready
fn Models.watch(changed: () -> ())

fn Permissions.missing(source: Source, shortcut: Key) -> Set<Blocker>
    qualquer tecla do atalho usa a mesma acessibilidade

fn ClipStore.load() -> [Clip]
    = not implemented
fn ClipStore.replace_all(clips: [Clip])
    = not implemented

fn Clock.every(interval: Duration, fire: (Instant) -> ())
    = not implemented
```

`Models.fetch` é o único método de porta que usa a rede, e só depois de Baixar ou Tentar de novo. A porta real vive em `src/ports/models.mm`. O download usa `NSURLSession` numa fila própria. A fração é os bytes recebidos dos dois arquivos sobre o total, e a view desenha o que o domínio entrega. O arquivo `.parcial` continua com um pedido `Range`. A revisão do repositório do modelo é um commit fixo. No fim de cada arquivo o SHA-256 tem de ser o dessa revisão. Se não bate, o parcial é apagado. `WhisperSpeech` confere o mesmo SHA-256 antes de cada carga, no descritor que a biblioteca lê em seguida, e recusa o arquivo que não bate sem entregá-lo ao parser. Antes de abrir a rede, o volume precisa ter o que falta mais 10%. Encerrar cancela a transferência e guarda o parcial. Quando os dois arquivos ficam prontos, `Speech.preload` começa a carga e a janela Pronto abre. Começar segue para as permissões, se falta alguma, ou para o cartão ocioso. `Speech.transcribe` completa por `done`, uma vez. Não há segunda leitura do resultado.

`Limits` não é porta. É o único leitor de prazo, teto, teto da escuta, do instante em que o tempo restante aparece, do limiar de segura, e de quantos recortes o cartão mostra. As constantes moram no cabeçalho. Os valores que a pessoa lê estão no PRD. Este arquivo não os repete.

## Invariantes

- Uma tomada. `phase` é uma soma, não uma coleção.
- Campo de senha não produz fase, microfone nem `Clip`. O aviso é `password`, que não é `discarded`.
- A entrega usa o `Aim` guardado no começo. `commit` não chama `capture`. A cola chama `capture` uma vez. `focus_moved` termina guardada. O texto não segue o foco novo.
- Janela do Fala! é `no_target`. Esse braço não escreve e não toca a área de transferência.
- Escrita direta e empréstimo são braços diferentes de `commit`. O braço que lê de volta não chama `borrow`. O braço que não lê de volta não chama `write_and_read_back`. Não existe o valor "tenta os dois".
- Antes do empréstimo, `Field.still` no token capturado. Se o campo já não é o focado, o final é guardada e `borrow` não roda.
- Quando o aplicativo da frente não diz qual elemento está focado, `capture` devolve um `Aim` que não lê de volta e cujo token aponta para o aplicativo. É a cola às cegas. `Field.still` confere que o mesmo aplicativo continua na frente, que o Secure Input continua desligado e que o elemento focado, se aparecer, não é senha. Com o Secure Input ligado no começo, `capture` devolve o alvo vazio. O domínio não muda: é o braço do empréstimo.
- `unrestorable` não modifica a área de transferência. Guardada é esse braço, o `no_target`, o foco que mudou, ou a escrita que não confirmou. Esses braços não chamam `Pasteboard`.
- `restored` e `person_copied` são entregues. A cópia nova da pessoa fica só em `person_copied`.
- `replace` só existe em `TrayWindow.copy`. Entrega e cola não chamam.
- `Clip.text` é `PlainText`. Marca de controle e resultado vazio não são recorte. `marks_only` termina descartada, com falha do modelo, e não admite.
- Áudio não cabe em `idle`, em `Clip` nem em `Picture`. O fim da tomada o solta.
- Colar de novo é `commit` de um `Clip` que já existe. Não é `admit`. `born` fica.
- Os recortes do notch e as linhas da janela são projeções de `ranked`. Prazo e teto rodam dentro de `ranked`. Não há daemon e não há segundo índice.
- O tipo da janela não tem começo nem cola. O tipo do topo não tem cópia.

## Caminhos fechados

`advance(now)` é o relógio. `Clock` e todo método público o chamam. Ele poda, mostra o tempo restante só a partir do instante que `Limits` lê, e, se a fase ainda é listening, no teto chama `end_listening`. Esse teto não é descarte. Um segundo despertar depois que a fase saiu de listening não encerra de novo.

```
gesture(source, edge, now):
    if source is key(k) and k is not in listen:
        return picture with consumed = false
    consumed = true
    if phase is writing:
        return the writing picture
    if phase is listening and source != origin:
        foreign_source accepts
        end_listening(now)
        return
    if phase is idle and edge is up:
        return
    if phase is idle and edge is down:
        missing = blockers(source)
        if missing is not empty:
            gate = blocked { missing }; return
        match Field.capture():
            password -> notice = password; return
            aim      -> Mic.start(); phase = listening holding; chime = true; return
    if phase is listening and edge is down:
        if press is holding: return
        if press is armed: end_listening(now)
    if phase is listening and edge is up:
        if source is notch:
            press = armed; return
        if press is armed: return
        match classify(holding.down_at, now):
            short, abaixo do limiar de Limits -> press = armed; return
            long, no limiar ou acima          -> end_listening(now)

cancel(now):
    if idle: return the same picture
    if listening: drop(Mic.stop())
    if writing: match buffer:
        here(audio)    -> drop(audio)
        handed(token)  -> Speech.abandon(token)
    phase = idle { discarded cancelled }

chord(now):
    consumed = false
    if phase is listening and origin is key and press is holding:
        drop(Mic.stop())
        phase = idle { none }

end_listening(now):
    audio = Mic.stop()
    if Mic.silent(audio):
        drop(audio)
        phase = idle { discarded empty_audio }
        return
    phase = writing { buffer: here(audio) }
    Speech.transcribe(move audio to handed, token, done)

on transcript(id, transcript):
    if phase is not writing this id: drop the transcript
    match transcript:
        words(text) ->
            Tray.admit { id, text, born: now } before commit
            notice = delivered or held from commit(text, aim)
            phase = idle
        failed  -> idle { discarded model_failed }
        nothing -> idle { discarded empty_audio }
        marks_only -> idle { discarded model_failed }

commit(text, aim):
    match aim:
        no_target -> held
        field { read_back: impossible } ->
            match Field.still(token):
                moved -> held
                here  -> match Pasteboard.borrow(text):
                    restored | person_copied -> delivered
                    unrestorable             -> held
        field { read_back: possible } ->
            match Field.write_and_read_back(token, text):
                confirmed                 -> delivered
                failed | focus_moved | uncertain -> held

cola(id, now):
    if phase is writing: return the writing picture
    clip = Tray.find(id)
    if missing: return
    match Field.capture():
        password -> notice = password; return
        aim -> match commit(clip.text, aim):
            delivered -> accent = phrase(id)
            held      -> notice = cola_did_not_enter { id }
                       o cartão é o de Guardada: "O texto ficou na bandeja."

copy(id):
    text = Tray.find(id)
    if missing: return missing
    Pasteboard.replace(text)
    return replaced

ranked(now):
    prune(now)
    sort by newer
    Picture.front is the prefix Limits reads for the card
    TrayView.rows are the whole list

prune(now):
    drop every recorte past prazo
    while count > teto: drop the oldest by newer
    ClipStore.replace_all of what remains
```

`admit` de um id que já está guardado mantém o primeiro recorte e não o move. Uma queda depois de `admit` e antes de `commit` deixa o recorte na bandeja. O campo pode não ter o texto. A próxima abertura mostra o recorte, que é o desfecho guardada. Uma queda dentro de `borrow` pode deixar a área de transferência sem devolução, porque o item anterior só existe nessa chamada.

```
first_screen():
    missing = blockers(key(shortcut))
    if model is in missing:
        gate = blocked { model }
        return model
    if any permission is in missing:
        gate = blocked { the three permissions, each granted or not }
        return permissions
    return none
```

Métodos de superfície, relógio e o callback da fala entram um de cada vez. A fase tem um escritor.

## Decisões

O dono fechou o corpo. O requisito está no PRD. Este mapa descreve a função.

| Decisão | Corpo |
| --- | --- |
| Toque e segura | `classify(down_at, up_at)` devolve short abaixo do limiar de `Limits`, e long no limiar ou acima. Short arma: o próximo aperto chama `end_listening`. Long chama `end_listening` ao soltar. O notch só faz toque. |
| Origem cruzada | `foreign_source` aceita. Durante Ouvindo, tecla ou notch diferentes da origem chamam `end_listening`. O mesmo gesto não começa outra tomada. |
| Áudio sem fala | `silence_path` solta o áudio e deixa idle discarded empty_audio. Não passa por Escrevendo e não chama `Speech`. |
| Só marcas de controle | `marks_path` deixa idle discarded model_failed. Não há `admit`. |
| Cola que não entra | `cola_did_not_enter` pinta o cartão Guardada, com "O texto ficou na bandeja." |
| Cola em senha | `cola_into_password` deixa o aviso password. Não escreve e não chama `Pasteboard`. |
| Cópia durante Escrevendo | `copy_while_writing` é o `copy` normal: `Pasteboard.replace` e `replaced`. |
| Prazo e teto no mesmo passe | `same_instant_tie` remove primeiro quem passou do prazo e depois aplica o teto. |
| Tecla trocada | `Permissions.missing` usa a mesma acessibilidade para qualquer tecla do atalho. Concedida, a tecla começa a tomada. |
| Primeira tela | Se falta o modelo, `first_screen` devolve model, mesmo com permissão faltando. Pronto abre as permissões em seguida, se falta alguma. As duas linhas ficam visíveis. Continuar só fecha com as duas concedidas. |
| Modelo residente | Desde 3/11/2026 a porta `Speech` roda no processo do Fala!. O modelo carrega na abertura e fica enquanto o app está aberto, para a tomada não pagar a carga fria. |
| Fala maior que o teto | No teto da escuta, `advance` chama `end_listening` e a tomada segue para Escrevendo. Não há junção. |
| Outra tecla na segura | `chord`, padrão reversível de 11/12/2026. Com a tecla da tomada ainda apertada, outra tecla que não é Esc encerra a tomada sem texto e sem aviso: o microfone fecha, o áudio é solto, o cartão volta ao repouso. A tecla nunca é engolida, e Option mais seta chega ao campo. No toque já armado e na tomada do notch, digitar não encerra. O som de Ouvindo já tocou na descida da tecla. |
| Escrita no cursor | `write_and_read_back` insere no cursor. A seleção permanece. |
| Como o processo sobe | Aplicativo que a pessoa abre, com ícone no Dock, e que permanece aberto. Não entra no login. |
| Duração de Escrevendo | `Card.writing` não carrega duração. |
| Desenho no notch | O shell desenha o cartão. Sem notch, o item da barra, o menu e o HUD chamam o mesmo `Top`. O realce da frase fica sobre o campo. O ícone do Dock entra no build. |

## Costuras abertas

Achadas na leitura de `src/ports/pasteboard.mm` e `src/shell/main.mm` em 11/12/2026. O corpo espera o dono. Nenhuma tem teste que a feche.

| Pergunta | Onde mora |
| --- | --- |
| Quanto o empréstimo espera | `post_field_paste`. O tap do shell roda na thread principal e segura o Cmd+V até ser atendido, então a espera gira o run loop no modo `fala.emprestimo`, que só tem o tap, até o Cmd+V passar, e depois mais 300 ms, padrão reversível. Sem esse giro o campo colava sempre a cópia anterior; `tests/paste_wait` prova as duas coisas. Aberto: se 300 ms bastam em apps reais, e `restored` ainda vira entregue sem ler o campo. |
| Secure Input ligado | O tap de `main.mm`. Com Secure Input ligado, o tap não recebe as teclas. O aperto da Option direita num campo de senha pode não chegar a `gesture`, e o aviso password não aparece. O código não consulta `IsSecureEventInputEnabled`. |
