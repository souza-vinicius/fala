#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
bin="$root/proof/runtime/llama-b12024/llama-mtmd-cli"
model="$root/proof/models/gemma-4-E2B-it-Q4_0.gguf"
mmproj="$root/proof/models/mmproj-gemma-4-E2B-it-BF16.gguf"
corpus="$root/proof/corpus"
out="$root/proof/saida"
prompt="Transcribe the following speech segment in Brazilian Portuguese into Brazilian Portuguese text."

[[ -x $bin ]] || { echo "missing native process: $bin" >&2; exit 1; }
[[ $(stat -f %z "$model") == 2841481184 ]] || { echo "model file size is not the E2B Q4_0 download" >&2; exit 1; }
[[ $(stat -f %z "$mmproj") == 986833664 ]] || { echo "mmproj file size is not the E2B BF16 projector" >&2; exit 1; }

mkdir -p "$out"
ids=("$@")
if [[ ${#ids[@]} -eq 0 ]]; then
  ids=(curto-deploy curto-review vazio teto)
fi

for id in "${ids[@]}"; do
  wav="$corpus/$id.wav"
  [[ -f $wav ]] || { echo "missing corpus audio: $wav" >&2; exit 1; }
  echo "proof $id"
  /usr/bin/time -l "$bin" \
    -m "$model" \
    --mmproj "$mmproj" \
    --audio "$wav" \
    -p "$prompt" \
    --jinja \
    --temp 0 \
    -c 8192 \
    -n 2048 \
    > "$out/$id.log" 2>&1 || {
      echo "native process failed on $id" >&2
      exit 1
    }
done

echo "proof logs are in proof/saida."
