#!/bin/bash
# Empacota o Fala! para download. Não toca no Fala.app da raiz: o app aberto fica lá.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

if [[ "${SIGN_ID:-}" == "" || "$SIGN_ID" == "-" ]]; then
  echo "sem Developer ID" >&2
  exit 1
fi

# Todo ZIP de publicação sai notarizado. SO_ASSINADO=1 gera um ZIP só assinado, para conferência,
# com -nao-notarizado no nome. Esse ZIP não é candidato a publicação.
so_assinado="${SO_ASSINADO:-}"
if [[ -z "$so_assinado" ]]; then
  if [[ -z "${NOTARY_PROFILE:-}" ]]; then
    echo "sem NOTARY_PROFILE. Crie o perfil com xcrun notarytool store-credentials fala-notario --apple-id <apple id> --team-id SEZF9LV7JT e rode com NOTARY_PROFILE=fala-notario. Para um ZIP só de conferência, use SO_ASSINADO=1." >&2
    exit 1
  fi
  if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
    echo "o perfil de notarização $NOTARY_PROFILE não responde. Confira com xcrun notarytool history --keychain-profile $NOTARY_PROFILE." >&2
    exit 1
  fi
fi

app="build/dist/Fala.app"
version="0.1.1"
build=$(git rev-list --count HEAD)
embarcado="${MODELO_EMBARCADO:-}"
zip="build/dist/Fala-${version}.zip"
if [[ -n "$embarcado" ]]; then
  zip="build/dist/Fala-${version}-com-modelo.zip"
fi
final="$zip"
if [[ -n "$so_assinado" ]]; then
  final="${zip%.zip}-nao-notarizado.zip"
  zip="$final"
else
  # Até a notarização ser confirmada, o ZIP fica com outro nome e não passa por um ZIP de publicação.
  zip="${zip%.zip}-pendente.zip"
fi
rm -f "$final" "$zip"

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

if [[ -n "$so_assinado" ]]; then
  echo "pacote só assinado, para conferência: $zip. Não publique este ZIP."
  exit 0
fi

xcrun notarytool submit "$zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$app"
xcrun stapler validate "$app"
ditto -c -k --norsrc --keepParent "$app" "$zip"
verificar_tamanho
if ! spctl -a -vv -t exec "$app" 2>&1 | grep -q "Notarized Developer ID"; then
  echo "notarização não confirmada; $zip não é candidato a publicação" >&2
  exit 1
fi
mv "$zip" "$final"
echo "pacote notarizado: $final"
