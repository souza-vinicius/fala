#!/usr/bin/env bash
# Mede cada modelo, um de cada vez, já carregado. O TinyASR é um programa; os outros, um servidor local.
# Uso: proof/comparar/rodar.sh [--voz] [e4b] [voxtral] [whisper] [tinyasr]. Sem modelo, roda os quatro.
# Com --voz, o corpus é a sua fala, em proof/comparar/voz, que o git ignora:
#   falas.tsv, com a linha de título "id<TAB>text" e uma frase por linha, como em proof/comparar/falas.tsv;
#   um áudio por frase, <id>.wav (PCM de 16 bits, 16 kHz, mono) ou <id>.m4a, que o afconvert do macOS converte.
# Antes: proof/comparar/baixar.sh e, para o E4B, o modelo baixado pelo Fala!.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
proof=$(cd "$here/.." && pwd)
llama="$proof/runtime/llama-b12024/llama-server"
whisper="$proof/runtime/whisper.cpp-v1.9.6/build/bin/whisper-server"
fala="$HOME/Library/Application Support/Fala/modelo"
logs=$(mktemp -d)
trap 'rm -rf "$logs"' EXIT

voz=()
resultado="$here/resultado"
if [[ ${1:-} == --voz ]]; then
  shift
  voz=(voz)
  resultado="$here/voz/resultado"
  [[ -f $here/voz/falas.tsv ]] || { echo "falta $here/voz/falas.tsv" >&2; exit 1; }
  for audio in "$here"/voz/*.m4a; do
    [[ -f $audio ]] || continue
    [[ ${audio%.m4a}.wav -nt $audio ]] || afconvert -f WAVE -d LEI16@16000 -c 1 "$audio" "${audio%.m4a}.wav"
  done
fi

medir() {
  local label=$1 kind=$2 port=$3
  shift 3
  /usr/bin/time -l "$@" > "$logs/$label.server.log" 2> "$logs/$label.time.log" &
  local pid=$!
  # O llama-server responde 503 em /health enquanto carrega. O whisper-server só abre a porta depois de carregar.
  local check=(curl -sf -o /dev/null "http://127.0.0.1:$port/health")
  [[ $kind == whisper ]] && check=(curl -s -o /dev/null "http://127.0.0.1:$port/")
  for _ in $(seq 1 240); do
    "${check[@]}" && break
    sleep 0.5
  done
  python3 -I "$here/medir.py" "$kind" "$port" "$label" ${voz[@]+"${voz[@]}"} || { pkill -INT -P "$pid"; kill -INT "$pid"; exit 1; }
  pkill -INT -P "$pid" 2> /dev/null || true
  kill -INT "$pid" 2> /dev/null || true
  wait "$pid" 2> /dev/null || true
  local rss
  rss=$(awk '/maximum resident set size/ { print $1 }' "$logs/$label.time.log")
  python3 -I - "$resultado/$label.json" "$rss" <<'PY'
import json, sys
path, rss = sys.argv[1], int(sys.argv[2])
data = json.load(open(path))
data["rss_max_bytes"] = rss
open(path, "w").write(json.dumps(data, ensure_ascii=False, indent=1) + "\n")
PY
}

alvos=("$@")
[[ ${#alvos[@]} -eq 0 ]] && alvos=(e4b voxtral whisper tinyasr)
for alvo in "${alvos[@]}"; do
  case $alvo in
    e4b)
      medir e4b gemma 8091 "$llama" -m "$fala/gemma-4-E4B-it-Q4_0.gguf" --mmproj "$fala/mmproj-gemma-4-E4B-it-BF16.gguf" \
        --jinja --temp 0 -c 8192 -ngl 99 --reasoning off --host 127.0.0.1 --port 8091 ;;
    voxtral)
      LLAMA_MEDIA_MARKER="<__media__>" medir voxtral voxtral 8092 "$llama" \
        -m "$proof/models/Voxtral-Mini-3B-2507-Q4_K_M.gguf" --mmproj "$proof/models/mmproj-Voxtral-Mini-3B-2507-Q8_0.gguf" \
        --temp 0 -c 8192 -ngl 99 --host 127.0.0.1 --port 8092 ;;
    whisper)
      medir whisper whisper 8093 "$whisper" -m "$proof/models/ggml-large-v3-turbo-q8_0.bin" -l pt \
        --host 127.0.0.1 --port 8093 ;;
    tinyasr)
      python3 -I "$here/medir.py" tinyasr "$proof/runtime/tinyasr" tinyasr ${voz[@]+"${voz[@]}"} ;;
    *) echo "alvo desconhecido: $alvo" >&2; exit 1 ;;
  esac
done
python3 -I "$here/resumo.py" ${voz[@]+"${voz[@]}"}
