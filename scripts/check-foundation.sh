#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

need() {
  [[ -f $1 ]] || fail "missing $1"
}

need GLOSSARY.md
need README.md
need AGENTS.md
need docs/prd.md
need docs/diretrizes.md
need docs/adr/0001-gemma-no-aparelho.md
need docs/adr/0002-bandeja-e-area-de-transferencia.md
need docs/adr/0003-codigo-aberto-fora-da-loja.md
need docs/adr/0004-option-direita-toque-e-segura.md
need docs/decisions.tsv
need LICENSE

terms=(
  Recorte
  Bandeja
  Tomada
  Texto
  "Área de transferência"
  Notch
  Dock
  "Option direita"
  Toque
  Segura
  "Campo ativo"
  "Campo de senha"
  Cola
  Ouvindo
  Escrevendo
  Entregue
  Guardada
  Descartada
)

for term in "${terms[@]}"; do
  grep -q "^\*\*${term}\*\*:" GLOSSARY.md || fail "glossary missing ${term}"
done

headings=(
  "## Resumo"
  "## Contexto"
  "## Problema e quem usa"
  "## Objetivos"
  "## O que o Fala! faz"
  "## Experiência"
  "## Requisitos"
  "## Fora de escopo"
  "## Perguntas abertas"
  "## Premissas"
)

for heading in "${headings[@]}"; do
  grep -q "^${heading}$" docs/prd.md || fail "prd missing ${heading}"
done

grep -q "bandeja" docs/diretrizes.md || fail "diretrizes missing bandeja"
grep -q "área de transferência" docs/diretrizes.md || fail "diretrizes missing área de transferência"

for token in Take Clip Tray listening writing delivered held discarded; do
  grep -q "\`${token}\`" AGENTS.md || fail "AGENTS.md missing ${token}"
done

grep -q '`user_id: "fala"`' AGENTS.md || fail "AGENTS.md missing Mem0 scope"
for kind in decisao armadilha ambiente; do
  grep -q "\`\[${kind}\]\`" AGENTS.md || fail "AGENTS.md missing Mem0 kind ${kind}"
done

header=$(head -n 1 docs/decisions.tsv)
[[ $header == $'ts\tphase\tdecision\twhy\tevidence\tresult' ]] || fail "decision log header"

for phase in frame glossary adr prd diretrizes; do
  grep -q $'\t'"${phase}"$'\t' docs/decisions.tsv || fail "decision log missing phase ${phase}"
done

python3 - "$root" <<'PY'
import pathlib, sys
root = pathlib.Path(sys.argv[1])
files = list(root.glob("*.md")) + list((root / "docs").rglob("*.md"))
bad = []
for path in files:
    text = path.read_text()
    for lineno, line in enumerate(text.splitlines(), 1):
        if "\u2014" in line or "\u2013" in line or "\u201c" in line or "\u201d" in line:
            bad.append(f"{path.relative_to(root)}:{lineno}")
if bad:
    print("\n".join(bad), file=sys.stderr)
    sys.exit(1)
PY

if git rev-parse --is-inside-work-tree >/dev/null 2>&1 && git rev-parse --verify HEAD >/dev/null 2>&1; then
  expected='Vinicius Pereira de Souza <vinnyx14@gmail.com>'
  # O squash-merge pelo site do GitHub grava o nome do perfil no autor e o GitHub como committer.
  merged='Vinícius Souza <vinnyx14@gmail.com>|GitHub <noreply@github.com>'
  while IFS= read -r identity; do
    [[ $identity == "${expected}|${expected}" || $identity == "$merged" ]] ||
      fail "commit author and committer must be ${expected}, found ${identity}"
  done < <(git log --format='%an <%ae>|%cn <%ce>')
fi

grep -q "Apache License" LICENSE || fail "LICENSE missing Apache License"
grep -q "Version 2.0" LICENSE || fail "LICENSE missing Version 2.0"

python3 - "$root" <<'PY'
import pathlib, re, sys
root = pathlib.Path(sys.argv[1])
header = (root / "src/fala/limits.hpp").read_text()
prd = (root / "docs/prd.md").read_text()

def constant(name):
    match = re.search(rf"inline constexpr auto {name} = (\d+);", header)
    if not match:
        print(f"constante ausente: {name}", file=sys.stderr)
        sys.exit(1)
    return int(match.group(1))

def require(pattern, value, label):
    found = [int(item) for item in re.findall(pattern, prd)]
    if not found or any(item != value for item in found):
        print(f"{label} diverge: prd={found or 'ausente'} constante={value}", file=sys.stderr)
        sys.exit(1)

require(r"some (\d+) horas depois de nascer", constant("kPrazoHours"), "prazo")
require(r"passa de (\d+) recortes", constant("kTetoClips"), "teto")
require(r"A partir de (\d+) segundos", constant("kShowRemainingSeconds"), "contagem")
require(r"aos (\d+) segundos a tomada termina", constant("kCeilingSeconds"), "teto da escuta")
require(r"[Mm]enos de (\d+) ms", constant("kHoldMilliseconds"), "limiar de segura")
require(r"por (\d+) segundos", constant("kUndoSeconds"), "desfazer")

card = constant("kCardClips")
words = {"um": 1, "uma": 1, "dois": 2, "duas": 2, "três": 3, "tres": 3, "quatro": 4, "cinco": 5}
shown = re.findall(r"mostra os (\S+) recortes mais recentes", prd)
if not shown:
    print("cartão ausente no PRD", file=sys.stderr)
    sys.exit(1)
for word in shown:
    number = words.get(word)
    if number is None and word.isdigit():
        number = int(word)
    if number != card:
        print(f"cartão diverge: prd={word} constante={card}", file=sys.stderr)
        sys.exit(1)
PY

if grep -RInE 'https?://' src | grep -v 'huggingface.co/ggerganov/whisper.cpp/'; then
  fail "rede fora do download do modelo"
fi
if grep -RInE -i 'sentry|sparkle|crashpad|telemetry|telemetria' src; then
  fail "telemetria ou relatório de falha"
fi

echo "foundation ok. files, terms, and headings are in place. a take is not proven."
