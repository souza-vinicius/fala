# Arquitetura

Mapa do aplicativo que a pessoa abre e que permanece aberto, com o ícone no Dock. Ele não abre no login. A prova nativa escolheu a stack. O registro está no ADR do Gemma. As palavras do glossário valem aqui. O nome do aplicativo é Fala!.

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

Não há segundo método de começar. Não há `cola` na janela. Se desenhar dentro do notch não se sustentar, a barra de menus chama o mesmo `Top`.

### Janela do Dock

```
on show(now):
    paint(window.view(now))

on copy(id):
    window.copy(id)

on delete(id, now):
    paint(window.delete(id, now))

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

`pull` é o download que a pessoa pediu. Quando faltam o modelo e as permissões ao mesmo tempo, `first_screen` não está implementado.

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
| Fala que entra, texto que sai, arquivo e residência | `Speech` | A tomada chama `transcribe`. Não escolhe o arquivo. |
| O arquivo do modelo e o download | `Models` | `Gate.pull` começa. Sem arquivo completo, não há tomada. |
| Fatos das permissões | `Permissions` | Só `blockers` lê. |
| Os números do PRD | `Limits`, privado | Único leitor de prazo, teto, teto da escuta e do prefixo do notch. Não é porta. |
| Despertar do relógio | `Clock` | Chama o mesmo `advance` de todo método público. |

Atalho, notch, barra de menus e janela do Dock importam `Top`, `TrayWindow` ou `Gate`. Importar `State`, `Tray`, `Audio`, `Pasteboard`, `Field` ou `Speech` a partir dessas superfícies quebra o build. A raiz é o único código que nomeia `Deps`.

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

fn TrayWindow.view(now: Instant) -> TrayView
    = not implemented

fn TrayWindow.copy(id: ClipId) -> CopyResult
    = not implemented

fn TrayWindow.delete(id: ClipId, now: Instant) -> TrayView
    = not implemented

fn TrayWindow.set_shortcut(key: Key, now: Instant) -> TrayView
    = not implemented

fn Gate.pull() -> Picture
    = not implemented

fn Gate.first_screen() -> FirstScreen
    = not implemented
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
    listen:   Set<Key>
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

Blocker = model | microphone | accessibility | input_monitoring

Clip = { id: ClipId, text: PlainText, born: Instant }
ClipId = TakeId

TrayView = { rows: [Row], shortcut: Key, listen: Set<Key> }
Row      = { clip: Clip, remaining: Duration }
CopyResult = replaced | missing

FirstScreen = model | permissions | none
```

`PlainText` não é vazio e não tem marca de controle. Só `Speech` constrói. O shell desenha e não fabrica.

`front` é o prefixo da única lista ordenada. O shell não fatia. `listen` sai do atalho e, quando a tomada nasceu de uma tecla, dessa tecla. `chime` só na passagem para Ouvindo. `Card.writing` não tem duração.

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
    = not implemented
fn Models.fetch() -> started | already | failed
    = not implemented
fn Models.progress() -> fetching(Fraction) | failed | ready
    = not implemented

fn Permissions.missing(source: Source, shortcut: Key) -> Set<Blocker>
    = not implemented

fn ClipStore.load() -> [Clip]
    = not implemented
fn ClipStore.replace_all(clips: [Clip])
    = not implemented

fn Clock.every(interval: Duration, fire: (Instant) -> ())
    = not implemented
```

`Models.fetch` é o único método de porta que usa a rede. `Speech.transcribe` completa por `done`, uma vez. Não há segunda leitura do resultado.

`Limits` não é porta. É o único leitor de prazo, teto, teto da escuta, do instante em que o tempo restante aparece, e de quantos recortes o cartão mostra. Os valores estão no PRD. Este arquivo não os repete.

## Invariantes

- Uma tomada. `phase` é uma soma, não uma coleção.
- Campo de senha não produz fase, microfone nem `Clip`. O aviso é `password`, que não é `discarded`.
- A entrega usa o `Aim` guardado no começo. `commit` não chama `capture`. A cola chama `capture` uma vez. `focus_moved` termina guardada. O texto não segue o foco novo.
- Janela do Fala! é `no_target`. Esse braço não escreve e não toca a área de transferência.
- Escrita direta e empréstimo são braços diferentes de `commit`. O braço que lê de volta não chama `borrow`. O braço que não lê de volta não chama `write_and_read_back`. Não existe o valor "tenta os dois".
- Antes do empréstimo, `Field.still` no token capturado. Se o campo já não é o focado, o final é guardada e `borrow` não roda.
- `unrestorable` não modifica a área de transferência. Guardada é esse braço, o `no_target`, o foco que mudou, ou a escrita que não confirmou. Esses braços não chamam `Pasteboard`.
- `restored` e `person_copied` são entregues. A cópia nova da pessoa fica só em `person_copied`.
- `replace` só existe em `TrayWindow.copy`. Entrega e cola não chamam.
- `Clip.text` é `PlainText`. Marca de controle e resultado vazio não são recorte. O braço `marks_only` não está implementado.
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
        match foreign_source(origin, source):
            ignore -> return
            accept -> fall through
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
            short -> press = armed; return
            long  -> end_listening(now)

cancel(now):
    if idle: return the same picture
    if listening: drop(Mic.stop())
    if writing: match buffer:
        here(audio)    -> drop(audio)
        handed(token)  -> Speech.abandon(token)
    phase = idle { discarded cancelled }

end_listening(now):
    audio = Mic.stop()
    if Mic.silent(audio):
        phase = writing { buffer: here(audio) }
        silence_path()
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
        marks_only -> marks_path()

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
        password -> cola_into_password()
        aim -> match commit(clip.text, aim):
            delivered -> accent = phrase(id)
            held      -> notice = cola_did_not_enter { id }

copy(id):
    if phase is writing:
        copy_while_writing(id)
        return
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
    if some recorte is past prazo and the list is also over teto in this same pass:
        same_instant_tie()
        return
    drop every recorte past prazo
    while count > teto: drop the oldest by newer
    ClipStore.replace_all of what remains
```

`admit` de um id que já está guardado mantém o primeiro recorte e não o move. Uma queda depois de `admit` e antes de `commit` deixa o recorte na bandeja. O campo pode não ter o texto. A próxima abertura mostra o recorte, que é o desfecho guardada. Uma queda dentro de `borrow` pode deixar a área de transferência sem devolução, porque o item anterior só existe nessa chamada.

```
first_screen():
    missing = blockers(key(shortcut))
    if model is in missing and any permission is in missing:
        not implemented
    if model is in missing: return model
    if any permission is in missing: return permissions
    return none
```

Métodos de superfície, relógio e o callback da fala entram um de cada vez. A fase tem um escritor.

## Costuras

Cada pergunta aberta é uma função. Preencher o corpo não reescreve a fase.

| Pergunta | Função |
| --- | --- |
| Milissegundos entre toque e segura | `classify(down_at, up_at) -> short \| long` |
| Notch e tecla encerram a tomada um do outro | `foreign_source(origin, incoming) -> ignore \| accept` |
| Áudio vazio passa por Escrevendo | `silence_path(audio)` |
| Texto que é só marca de controle | `marks_path()` |
| Frase quando a cola posterior falha | `cola_did_not_enter` não carrega frase |
| Cola com o campo em senha | `cola_into_password()` |
| Cópia da janela durante Escrevendo | `copy_while_writing(id)` |
| O recorte acima do teto e o prazo no mesmo instante | `same_instant_tie()` |
| Monitoramento de entrada depois que o atalho muda | o braço de `Permissions.missing` |
| Qual tela vem primeiro | o braço dos dois faltando em `Gate.first_screen` |
| Qual arquivo Gemma, se fica carregado, como roda | dentro de `Speech` e `Models` |
| Quanto dura Escrevendo | `Card.writing` não tem duração |
| Desenhar dentro do notch | o shell; a barra de menus chama o mesmo `Top` |
| Como o processo sobe | aplicativo que a pessoa abre, com ícone no Dock, e que permanece aberto. Não entra no login |
| Juntar áudio além do teto | não há função |
