#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIGURATION="${CONFIGURATION:-debug}"
OUTPUT="${1:-$ROOT/.build/DMG Studio.app}"
CLI_OUTPUT="${CLI_OUTPUT:-$ROOT/.build/artifacts/dmgstudio}"
SIGNING_IDENTITY="${SIGNING_IDENTITY:--}"
ENTITLEMENTS="$ROOT/Resources/DMGDesigner.entitlements"

if [[ "$CONFIGURATION" == "release" && "$SIGNING_IDENTITY" == "-" ]]; then
    printf 'Release packaging requires SIGNING_IDENTITY (Apple Development or Developer ID Application).\n' >&2
    exit 1
fi

cd "$ROOT"
swift build -c "$CONFIGURATION"
BIN_DIR="$(swift build -c "$CONFIGURATION" --show-bin-path)"

rm -rf "$OUTPUT"
mkdir -p "$OUTPUT/Contents/MacOS" "$OUTPUT/Contents/Resources"
cp "$BIN_DIR/DMGDesigner" "$OUTPUT/Contents/MacOS/DMGDesigner"
cp "$ROOT/Resources/Info.plist" "$OUTPUT/Contents/Info.plist"
printf 'APPL????' > "$OUTPUT/Contents/PkgInfo"
cp -R -X "$ROOT/Resources/TemplateBackgrounds" "$OUTPUT/Contents/Resources/TemplateBackgrounds"

ICONSET="$ROOT/.build/AppIcon.iconset"
rm -rf "$ICONSET"
swift "$ROOT/scripts/render-icon.swift" "$ROOT/Resources/AppIcon.svg" "$ICONSET"
iconutil -c icns "$ICONSET" -o "$OUTPUT/Contents/Resources/AppIcon.icns"

if [[ "$SIGNING_IDENTITY" == "-" ]]; then
    APP_SIGN_ARGS=(--force --sign - --timestamp=none --entitlements "$ENTITLEMENTS")
    CLI_SIGN_ARGS=(--force --sign - --timestamp=none)
else
    APP_SIGN_ARGS=(--force --sign "$SIGNING_IDENTITY" --options runtime --timestamp --entitlements "$ENTITLEMENTS")
    CLI_SIGN_ARGS=(--force --sign "$SIGNING_IDENTITY" --options runtime --timestamp)
fi
codesign "${APP_SIGN_ARGS[@]}" "$OUTPUT" >/dev/null

mkdir -p "$(dirname "$CLI_OUTPUT")"
cp "$BIN_DIR/dmgstudio" "$CLI_OUTPUT"
chmod +x "$CLI_OUTPUT"
codesign "${CLI_SIGN_ARGS[@]}" "$CLI_OUTPUT" >/dev/null

usage_description="$(plutil -extract NSAppleEventsUsageDescription raw "$OUTPUT/Contents/Info.plist")"
[[ -n "$usage_description" ]] || { printf 'Packaged app is missing NSAppleEventsUsageDescription.\n' >&2; exit 1; }
app_entitlements="$(codesign -d --entitlements :- "$OUTPUT" 2>/dev/null)"
grep -q 'com.apple.security.automation.apple-events' <<<"$app_entitlements" || {
    printf 'Packaged app is missing the Apple Events automation entitlement.\n' >&2
    exit 1
}
codesign --verify --deep --strict --verbose=2 "$OUTPUT"

if [[ "$SIGNING_IDENTITY" != "-" ]]; then
    signature_details="$(codesign -dvvv "$OUTPUT" 2>&1)"
    grep -Eq '^TeamIdentifier=.+$' <<<"$signature_details" || {
        printf 'Release signature is missing a Team ID.\n' >&2
        exit 1
    }
    grep -q 'runtime' <<<"$signature_details" || {
        printf 'Release signature is missing hardened runtime.\n' >&2
        exit 1
    }
fi

printf '%s\n' "$OUTPUT" "$CLI_OUTPUT"
