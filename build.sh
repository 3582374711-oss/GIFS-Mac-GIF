#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:-$HOME/Desktop/GIFS.app}"

rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"

swiftc -O -swift-version 5 -target arm64-apple-macos14.0 \
  -framework AppKit \
  -framework ScreenCaptureKit \
  -framework CoreMedia \
  -framework CoreImage \
  -framework CoreVideo \
  -framework ImageIO \
  -framework UniformTypeIdentifiers \
  "$ROOT/Sources/"*.swift \
  -o "$OUT/Contents/MacOS/GIFS"

cp "$ROOT/Info.plist" "$OUT/Contents/Info.plist"
cp "$ROOT/AppIcon.icns" "$OUT/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$OUT/Contents/PkgInfo"

codesign --force --sign - "$OUT"
echo "built $OUT"
