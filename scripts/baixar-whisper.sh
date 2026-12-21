#!/bin/bash
# Artefato fixado no fonte; não inicia downloads ao compilar nem ao empacotar.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
destino="${1:-$root/proof/models}"
fonte="$root/src/ports/models.mm"
nome=$(sed -nE 's/.* kWeightsName = "([^"]+)";/\1/p' "$fonte")
sha=$(sed -nE 's/.* kWeightsSha = "([^"]+)";/\1/p' "$fonte")
base=$(sed -nE 's|^[[:space:]]*"(https://huggingface\.co/ggerganov/whisper\.cpp/resolve/[a-f0-9]+/)"$|\1|p' "$fonte")
[[ -n "$nome" && -n "$sha" && -n "$base" ]]
mkdir -p "$destino"
peso="$destino/$nome"
confere() { [[ -f "$1" && $(shasum -a 256 "$1" | cut -d' ' -f1) == "$sha" ]]; }
if ! confere "$peso"; then
  curl -fL --retry 3 -o "$peso.parcial" "$base$nome"
  if ! confere "$peso.parcial"; then
    rm -f "$peso.parcial"
    echo "SHA-256 do Whisper não confere" >&2
    exit 1
  fi
  mv "$peso.parcial" "$peso"
fi
printf '%s\n' "$peso"
