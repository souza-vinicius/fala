#!/bin/bash
# A única rede do app é a porta Models. O resto do src/ não chama API de rede.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

hits=$(grep -RInE '(^|[^A-Za-z0-9_])(NSURLSession|NSURLConnection|CFNetwork|CFSocket|socket\(|connect\(|getaddrinfo|libcurl)' \
  src \
  --include='*.cpp' --include='*.hpp' --include='*.mm' --include='*.h' --include='*.m' \
  | grep -v '^src/ports/models\.mm:' \
  | grep -v '^src/ports/models\.hpp:' \
  | grep -v '^src/ports/models\.cpp:' || true)

if [[ -n "$hits" ]]; then
  echo "$hits" >&2
  exit 1
fi

echo "rede só na porta Models"
