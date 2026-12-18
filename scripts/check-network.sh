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

check_binary() {
  local bin="$1"
  [[ -f "$bin" ]] || return 0
  local bad
  bad=$(nm -u "$bin" | awk '
    $1 == "_socket" || $1 == "_connect" || $1 == "_getaddrinfo" || $1 == "_gethostbyname" ||
    $1 == "_bind" || $1 == "_listen" || $1 == "_accept" { print }
    $1 ~ /^_curl_/ || $1 ~ /^_SSL_/ { print }
  ')
  if [[ -n "$bad" ]]; then
    echo "$bin" >&2
    echo "$bad" >&2
    exit 1
  fi
  echo "binário sem socket: $bin"
}

check_binary "Fala.app/Contents/MacOS/Fala"
check_binary "build/dist/Fala.app/Contents/MacOS/Fala"

echo "rede só na porta Models"
