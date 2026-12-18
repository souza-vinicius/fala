#!/usr/bin/env bash
# Baixa os dois modelos só de fala da comparação e compila o whisper-server.
# Os arquivos vão para proof/models e proof/runtime, que o git ignora.
# Cada arquivo é conferido pelo SHA-256 que o Hugging Face publica.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
models="$root/models"
runtime="$root/runtime"
whisper_tag=v1.9.6
mkdir -p "$models" "$runtime"

fetch() {
  local url=$1 file=$2 sha=$3
  local path="$models/$file"
  if [[ ! -f $path ]] || [[ $(shasum -a 256 "$path" | cut -d' ' -f1) != "$sha" ]]; then
    echo "baixando $file"
    curl -fL --retry 3 -C - -o "$path" "$url/$file"
  fi
  [[ $(shasum -a 256 "$path" | cut -d' ' -f1) == "$sha" ]] || { echo "SHA-256 não bate: $file" >&2; exit 1; }
  echo "ok $file"
}

fetch https://huggingface.co/ggml-org/Voxtral-Mini-3B-2507-GGUF/resolve/main Voxtral-Mini-3B-2507-Q4_K_M.gguf \
  4705be8ec22ca23d12632f4b4a3691faa95917d90a06d3cf3c3ec0e91958f1a8
fetch https://huggingface.co/ggml-org/Voxtral-Mini-3B-2507-GGUF/resolve/main mmproj-Voxtral-Mini-3B-2507-Q8_0.gguf \
  4f24c4ef3ce929d02ed9d1cfb050ae9a7365f057c0ddec0d489580982ebe0d02
fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/main ggml-large-v3-turbo-q8_0.bin \
  317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1

src="$runtime/whisper.cpp-$whisper_tag"
if [[ ! -x $src/build/bin/whisper-server ]]; then
  [[ -d $src ]] || git clone -q --depth 1 --branch "$whisper_tag" https://github.com/ggml-org/whisper.cpp "$src"
  cmake -S "$src" -B "$src/build" -DCMAKE_BUILD_TYPE=Release -DGGML_METAL=ON -DWHISPER_BUILD_TESTS=OFF > /dev/null
  cmake --build "$src/build" -j 10 --target whisper-server > /dev/null
fi
echo "ok whisper-server $whisper_tag"
