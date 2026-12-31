#!/usr/bin/env bash
# Baixa os modelos só de fala da comparação e compila o whisper-server e o programa do TinyASR.
# Uso: proof/comparar/baixar.sh [voxtral] [whisper] [tinyasr]. Sem argumento, baixa os três.
# O TinyASR pede o cargo, do Rust 1.85 ou mais novo.
# Os arquivos vão para proof/models e proof/runtime, que o git ignora.
# Os do Hugging Face são conferidos pelo SHA-256 publicado lá. O TinyASR vem de um commit fixado, com os pesos.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
models="$root/models"
runtime="$root/runtime"
whisper_tag=v1.9.6
# Posterior à troca da licença de GPL para Apache 2.0.
tinyasr_commit=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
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

baixar_voxtral() {
  fetch https://huggingface.co/ggml-org/Voxtral-Mini-3B-2507-GGUF/resolve/main Voxtral-Mini-3B-2507-Q4_K_M.gguf \
    4705be8ec22ca23d12632f4b4a3691faa95917d90a06d3cf3c3ec0e91958f1a8
  fetch https://huggingface.co/ggml-org/Voxtral-Mini-3B-2507-GGUF/resolve/main mmproj-Voxtral-Mini-3B-2507-Q8_0.gguf \
    4f24c4ef3ce929d02ed9d1cfb050ae9a7365f057c0ddec0d489580982ebe0d02
}

baixar_whisper() {
  fetch https://huggingface.co/ggerganov/whisper.cpp/resolve/main ggml-large-v3-turbo-q8_0.bin \
    317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1

  local src="$runtime/whisper.cpp-$whisper_tag"
  if [[ ! -x $src/build/bin/whisper-server ]]; then
    [[ -d $src ]] || git clone -q --depth 1 --branch "$whisper_tag" https://github.com/ggml-org/whisper.cpp "$src"
    cmake -S "$src" -B "$src/build" -DCMAKE_BUILD_TYPE=Release -DGGML_METAL=ON -DWHISPER_BUILD_TESTS=OFF > /dev/null
    cmake --build "$src/build" -j 10 --target whisper-server > /dev/null
  fi
  echo "ok whisper-server $whisper_tag"
}

# O repositório tem pesos de 75 línguas. Só vêm o código e os dois arquivos do português.
baixar_tinyasr() {
  local src="$runtime/tinyasr-src" out="$runtime/tinyasr" pack=en-es-it-pt.tzf vad=silero_vad.onnx
  command -v cargo > /dev/null || { echo "falta o cargo: https://rustup.rs" >&2; exit 1; }
  [[ -d $src/.git ]] || git init -q "$src"
  git -C "$src" config remote.origin.url https://github.com/dkaraush/tinyasr
  git -C "$src" config remote.origin.promisor true
  git -C "$src" config remote.origin.partialclonefilter blob:none
  git -C "$src" sparse-checkout set --no-cone /src/ /include/ /Cargo.toml /LICENSE "/models/$pack.gz" "/models/$vad.gz"
  git -C "$src" cat-file -e "$tinyasr_commit" 2> /dev/null ||
    git -C "$src" fetch -q --depth 1 --filter=blob:none origin "$tinyasr_commit"
  git -C "$src" checkout -q --detach "$tinyasr_commit"
  (cd "$src" && cargo build -q --release --features c-api)
  mkdir -p "$out"
  gzip -dc "$src/models/$pack.gz" > "$out/$pack"
  gzip -dc "$src/models/$vad.gz" > "$out/$vad"
  c++ -std=c++17 -O2 -I"$src/include" "$here/tinyasr.cpp" "$src/target/release/libtinyasr.a" -lpthread -ldl -lm -o "$out/tinyasr"
  echo "ok tinyasr ${tinyasr_commit:0:7}"
}

alvos=("$@")
[[ ${#alvos[@]} -eq 0 ]] && alvos=(voxtral whisper tinyasr)
for alvo in "${alvos[@]}"; do
  case $alvo in
    voxtral | whisper | tinyasr) "baixar_$alvo" ;;
    *) echo "alvo desconhecido: $alvo" >&2; exit 1 ;;
  esac
done
