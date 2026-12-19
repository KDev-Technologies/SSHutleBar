#!/bin/bash
# Build SshuttleBar.app.   ./build.sh          -> build/SshuttleBar.app
#                          ./build.sh install  -> also copies to /Applications and launches it
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME=SshuttleBar
BUILD=build
APP="${BUILD}/${APP_NAME}.app"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Нужни са Xcode Command Line Tools. Пусни: xcode-select --install"
  exit 1
fi

SDK=$(xcrun --sdk macosx --show-sdk-path)
rm -rf "${BUILD}"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

BINS=()
for ARCH in arm64 x86_64; do
  echo "→ Компилиране за ${ARCH}…"
  xcrun swiftc -O -swift-version 5 -parse-as-library \
    -sdk "$SDK" -target "${ARCH}-apple-macos13.0" \
    Sources/*.swift -o "${BUILD}/${APP_NAME}-${ARCH}"
  BINS+=("${BUILD}/${APP_NAME}-${ARCH}")
done

lipo -create "${BINS[@]}" -output "$APP/Contents/MacOS/${APP_NAME}"
rm -f "${BINS[@]}"
cp Info.plist "$APP/Contents/Info.plist"

if [ -f AppIcon.png ]; then
  echo "→ Икона…"
  ICONSET="${BUILD}/AppIcon.iconset"
  mkdir -p "${ICONSET}"
  for SZ in 16 32 128 256 512; do
    sips -z ${SZ} ${SZ} AppIcon.png --out "${ICONSET}/icon_${SZ}x${SZ}.png" >/dev/null
    D=$((SZ*2))
    sips -z ${D} ${D} AppIcon.png --out "${ICONSET}/icon_${SZ}x${SZ}@2x.png" >/dev/null
  done
  iconutil -c icns "${ICONSET}" -o "$APP/Contents/Resources/AppIcon.icns"
  rm -rf "${ICONSET}"
fi
codesign --force --sign - "${APP}" >/dev/null
echo "✓ Готово: ${APP}"

if [ "${1:-}" = "install" ]; then
  pkill -x "${APP_NAME}" 2>/dev/null || true
  sleep 1
  rm -rf "/Applications/${APP_NAME}.app"
  cp -R "${APP}" /Applications/
  echo "✓ Инсталирано в /Applications/${APP_NAME}.app"
  touch "/Applications/${APP_NAME}.app"
  open "/Applications/${APP_NAME}.app"
fi
