#!/bin/bash
# Empacota o Fala! para download. Não toca no Fala.app da raiz: o app aberto fica lá.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

if [[ "${SIGN_ID:-}" == "" || "$SIGN_ID" == "-" ]]; then
  echo "sem Developer ID" >&2
  exit 1
fi

app="build/dist/Fala.app"
version="0.1.1"
build=$(git rev-list --count HEAD)
embarcado="${MODELO_EMBARCADO:-}"
zip="build/dist/Fala-${version}.zip"
if [[ -n "$embarcado" ]]; then
  zip="build/dist/Fala-${version}-com-modelo.zip"
fi

rm -rf "$app"
mkdir -p "$app/Contents/MacOS"

# shellcheck disable=SC2086
$CXX $CXXFLAGS $WHISPER_INC -fobjc-arc -o "$app/Contents/MacOS/Fala" \
  $SHELL_MM \
  src/fala/engine.cpp src/fala/open.cpp src/fala/plain.cpp \
  src/surfaces/notch.cpp src/surfaces/shortcut.cpp src/surfaces/window.cpp src/surfaces/gate.cpp \
  $PORT_CXX $PORT_MM \
  $FRAMEWORKS $WHISPER_LINK

mkdir -p "$app/Contents/Resources"
cp build/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp third_party/whisper.cpp/LICENSE "$app/Contents/Resources/Whisper-LICENSE.txt"
cp LICENSE.whisper-weights "$app/Contents/Resources/Whisper-Weights-LICENSE.txt"
cp src/shell/Info.plist "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${version}" "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${build}" "$app/Contents/Info.plist"
if [[ -n "$embarcado" ]]; then
  scripts/embarcar-modelo.sh "$app" "${MODELO_ORIGEM:-$HOME/Library/Application Support/Fala/modelo}"
fi

codesign --force --sign "$SIGN_ID" --timestamp --options runtime \
  --entitlements src/shell/Fala.entitlements "$app"
codesign --verify --deep --strict "$app"
scripts/check-network.sh

ditto -c -k --norsrc --keepParent "$app" "$zip"
# O pacote comum não leva o modelo, que a pessoa baixa no primeiro uso. O pacote com modelo tem de levar só o Whisper.
modelos=$(unzip -l "$zip" | grep -Ec '/modelo/[^/]+\.(gguf|bin)$' || true)
if [[ -z "$embarcado" && "$modelos" != "0" ]]; then
  echo "modelo no zip" >&2
  exit 1
fi
if [[ -n "$embarcado" && "$modelos" != "1" ]]; then
  echo "o zip com modelo tem $modelos arquivos de pesos; o esperado é 1" >&2
  exit 1
fi

verificar_tamanho() {
  bytes=$(stat -f %z "$zip")
  if (( bytes >= 2147483648 )); then
    echo "O ZIP tem $bytes bytes; o GitHub Releases exige menos de 2 GiB por arquivo." >&2
    exit 1
  fi
  echo "ZIP: $bytes bytes (abaixo de 2 GiB)"
}
verificar_tamanho

if [[ -n "${NOTARY_PROFILE:-}" ]] && xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
  xcrun notarytool submit "$zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$app"
  ditto -c -k --norsrc --keepParent "$app" "$zip"
  verificar_tamanho
  if ! spctl -a -vv -t exec "$app" 2>&1 | grep -q "Notarized Developer ID"; then
    echo "notarização não confirmada" >&2
    exit 1
  fi
  echo "pacote notarizado"
else
  echo "pacote assinado, sem notarização. xcrun notarytool store-credentials fala-notario --apple-id <apple id> --team-id SEZF9LV7JT"
fi
