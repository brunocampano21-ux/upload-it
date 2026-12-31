#!/bin/bash
# Compila Upload-it.app (universal: Apple Silicon e Intel) y la empaqueta junto al dispositivo de Ableton.
# Se ejecuta en un Mac (lo hace GitHub Actions en cada cambio).
set -euo pipefail
cd "$(dirname "$0")"

rm -rf dist
APP=dist/Upload-it.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
SDK=$(xcrun --sdk macosx --show-sdk-path)

for ARCH in arm64 x86_64; do
  xcrun swiftc -O -swift-version 5 -sdk "$SDK" -target "$ARCH-apple-macos14.0" \
    -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement -framework WebKit -framework ScreenCaptureKit -framework AVFoundation -framework CoreMedia \
    -o "dist/Upload-it-$ARCH" app/*.swift
done
lipo -create -output "$APP/Contents/MacOS/Upload-it" dist/Upload-it-arm64 dist/Upload-it-x86_64
cp app/Info.plist "$APP/Contents/Info.plist"
if [ -n "${BUILD_NUMBER:-}" ]; then
  plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$APP/Contents/Info.plist"
  plutil -replace CFBundleShortVersionString -string "1.0.$BUILD_NUMBER" "$APP/Contents/Info.plist"
fi

# Icono
ICONSET=dist/AppIcon.iconset
mkdir -p "$ICONSET"
for S in 16 32 128 256 512; do
  sips -z $S $S app/icon-1024.png --out "$ICONSET/icon_${S}x${S}.png" >/dev/null
  D=$((S * 2))
  sips -z $D $D app/icon-1024.png --out "$ICONSET/icon_${S}x${S}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
cp app/firmar.sh "$APP/Contents/Resources/firmar.sh"

codesign --force --deep --sign - "$APP"
codesign --verify --verbose=2 "$APP"

# Paquete para instalar: la app y el dispositivo de Ableton
mkdir -p dist/pkg
cp -R "$APP" dist/pkg/
cp -R device/BeatUploader dist/pkg/BeatUploader
(cd dist/pkg && ditto -c -k --sequesterRsrc . ../Upload-it.zip)
ls -la dist
