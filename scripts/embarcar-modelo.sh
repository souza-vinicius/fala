#!/bin/bash
# Copia os pesos do Gemma para dentro do app, em Contents/Resources/modelo. O Fala! procura ali antes de
# Application Support. Com os dois arquivos completos no pacote, ele não abre a janela de download e não
# usa a rede. Os nomes, os tamanhos e os SHA-256 vêm de src/ports/models.mm, a mesma fonte do download.
# Uso: scripts/embarcar-modelo.sh <Fala.app> [pasta com os dois .gguf]
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
app="${1:?uso: scripts/embarcar-modelo.sh <Fala.app> [pasta com os dois .gguf]}"
origem="${2:-$HOME/Library/Application Support/Fala/modelo}"
destino="$app/Contents/Resources/modelo"
fonte="$root/src/ports/models.mm"

texto() { sed -nE "s/.* $1 = \"([^\"]+)\";.*/\1/p" "$fonte" | head -1; }
numero() { sed -nE "s/.* $1 = ([0-9]+)ULL;.*/\1/p" "$fonte" | head -1; }

mkdir -p "$destino"
for par in "kWeightsName kWeightsBytes kWeightsSha" "kProjectorName kProjectorBytes kProjectorSha"; do
  read -r chave_nome chave_bytes chave_sha <<<"$par"
  nome=$(texto "$chave_nome")
  bytes=$(numero "$chave_bytes")
  sha=$(texto "$chave_sha")
  if [[ -z "$nome" || -z "$bytes" || -z "$sha" ]]; then
    echo "não achei $chave_nome, $chave_bytes ou $chave_sha em $fonte" >&2
    exit 1
  fi
  arquivo="$origem/$nome"
  if [[ ! -e "$arquivo" ]]; then
    echo "falta $nome em $origem. Baixe o modelo pelo Fala!, rode make modelo-local, ou passe MODELO_ORIGEM=<pasta>." >&2
    exit 1
  fi
  tamanho=$(stat -L -f %z "$arquivo")
  if [[ "$tamanho" != "$bytes" ]]; then
    echo "$nome tem $tamanho bytes; o esperado é $bytes" >&2
    exit 1
  fi
  # cp -c clona o arquivo no APFS, sem ocupar espaço de novo. Em outro volume, a cópia é inteira.
  cp -c "$arquivo" "$destino/$nome" 2>/dev/null || cp "$arquivo" "$destino/$nome"
  chmod 0644 "$destino/$nome"
  conferido=$(shasum -a 256 "$destino/$nome" | cut -d' ' -f1)
  if [[ "$conferido" != "$sha" ]]; then
    rm -f "$destino/$nome"
    echo "o SHA-256 de $nome não bate com a revisão fixada" >&2
    exit 1
  fi
  echo "$nome embarcado e conferido"
done

cat >"$destino/LEIA-ME.txt" <<'TXT'
Gemma 4 E4B, nos arquivos GGUF da ggml-org, revisão a69f018d7678a2b9f5e705f8903d6fb29b9b25dc.
O Gemma 4 sai sob a licença Apache 2.0, como diz docs/adr/0001-gemma-no-aparelho.md.
TXT
