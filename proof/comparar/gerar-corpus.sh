#!/usr/bin/env bash
# Gera as frases de ditado de falas.tsv em duas vozes pt-BR do macOS, 16 kHz mono.
# Luciana é a voz da prova. Reed é mais robótica e serve para ver como cada modelo erra com áudio ruim.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
corpus="$here/corpus"
mkdir -p "$corpus"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

while IFS=$'\t' read -r id text; do
  [[ $id == id ]] && continue
  for voice in Luciana Reed; do
    name="$id-$(echo "$voice" | tr '[:upper:]' '[:lower:]')"
    printf '%s' "$text" > "$tmp/texto"
    say -v "$voice" -o "$tmp/$name.aiff" -f "$tmp/texto"
    afconvert -f WAVE -d LEI16@16000 "$tmp/$name.aiff" "$corpus/$name.wav"
  done
done < "$here/falas.tsv"

echo "corpus ok. $(ls "$corpus" | wc -l | tr -d ' ') clipes em $corpus."
