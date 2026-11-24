#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIGURATION="${CONFIGURATION:-debug}"
OUTPUT="${1:-$ROOT/.build/DMG Studio.app}"

cd "$ROOT"
swift build -c "$CONFIGURATION"
BIN_DIR="$(swift build -c "$CONFIGURATION" --show-bin-path)"

rm -rf "$OUTPUT"
mkdir -p "$OUTPUT/Contents/MacOS" "$OUTPUT/Contents/Resources"
cp "$BIN_DIR/DMGDesigner" "$OUTPUT/Contents/MacOS/DMGDesigner"
cp "$ROOT/Resources/Info.plist" "$OUTPUT/Contents/Info.plist"
printf 'APPL????' > "$OUTPUT/Contents/PkgInfo"

ICONSET="$ROOT/.build/AppIcon.iconset"
rm -rf "$ICONSET"
swift "$ROOT/scripts/render-icon.swift" "$ROOT/Resources/AppIcon.svg" "$ICONSET"
iconutil -c icns "$ICONSET" -o "$OUTPUT/Contents/Resources/AppIcon.icns"

codesign --force --sign - --timestamp=none "$OUTPUT" >/dev/null
printf '%s\n' "$OUTPUT"
