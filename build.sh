#!/usr/bin/env bash
# Builds ClickNMove for arm64, bundles it as an .app, signs it and launches it.
#
#   ./build.sh                 release build, signed with "ClickNMove Dev" if present
#                              (see make-cert.sh), ad-hoc otherwise
#   SIGN_IDENTITY="Mi Cert" ./build.sh
#                              sign with another identity from the keychain
#   NO_LAUNCH=1 ./build.sh     build only
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="ClickNMove"
CONFIG="${CONFIG:-release}"
DEFAULT_IDENTITY="ClickNMove Dev"
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    if security find-certificate -c "$DEFAULT_IDENTITY" >/dev/null 2>&1; then
        SIGN_IDENTITY="$DEFAULT_IDENTITY"
    else
        SIGN_IDENTITY="-"
    fi
fi
APP="build/$APP_NAME.app"

swift build -c "$CONFIG" --arch arm64
BIN_DIR="$(swift build -c "$CONFIG" --arch arm64 --show-bin-path)"

pkill -x "$APP_NAME" 2>/dev/null || true

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp -R Resources/*.lproj "$APP/Contents/Resources/"

codesign --force --deep --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP (signed with: $SIGN_IDENTITY)"

if [[ "$SIGN_IDENTITY" == "-" ]]; then
    echo "Nota: firma ad-hoc; cada build invalida el permiso de Accesibilidad."
    echo "Corré ./make-cert.sh una vez para firmar siempre con la misma identidad."
fi

if [[ -z "${NO_LAUNCH:-}" ]]; then
    open "$APP"
fi
