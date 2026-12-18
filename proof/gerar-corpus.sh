#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")" && pwd)
corpus="$root/corpus"
table="$corpus/falas.tsv"
voice="Luciana"

mkdir -p "$corpus"
: > "$corpus/duracoes.tsv"
printf 'id\tseconds\n' >> "$corpus/duracoes.tsv"

while IFS=$'\t' read -r id kind text; do
  [[ $id == id ]] && continue
  wav="$corpus/$id.wav"
  if [[ $kind == vazio ]]; then
    python3 - "$wav" <<'PY'
import sys
import wave
path = sys.argv[1]
with wave.open(path, "w") as handle:
    handle.setnchannels(1)
    handle.setsampwidth(2)
    handle.setframerate(16000)
    handle.writeframes(b"\x00\x00" * 16000)
PY
  else
    tmp=$(mktemp)
    printf '%s' "$text" > "$tmp"
    say -v "$voice" -o "$corpus/$id.aiff" -f "$tmp"
    afconvert -f WAVE -d LEI16@16000 "$corpus/$id.aiff" "$wav"
    rm -f "$corpus/$id.aiff" "$tmp"
  fi
  seconds=$(afinfo "$wav" | awk -F': ' '/estimated duration/ { print $2; exit }')
  printf '%s\t%s\n' "$id" "$seconds" >> "$corpus/duracoes.tsv"
done < "$table"

echo "corpus ok. voice ${voice}, 16 kHz mono."
cat "$corpus/duracoes.tsv"
