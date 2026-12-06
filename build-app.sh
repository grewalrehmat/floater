#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

SIGNING_IDENTITY="${RADIAL_SWITCHER_SIGNING_IDENTITY:-}"
if [[ -z "$SIGNING_IDENTITY" ]]; then
  SIGNING_IDENTITY="$(security find-identity -v -p codesigning | awk -F '\"' '/Developer ID Application:|Apple Development:/ { print $2; exit }')"
fi

mkdir -p "$ROOT/work/SwiftModuleCache-arm64" "$ROOT/work/SwiftModuleCache-x86_64"
SWIFT_SOURCES=("$ROOT"/RadialSwitcher/*.swift)
SWIFT_FRAMEWORKS=(
  -framework AppKit
  -framework SwiftUI
  -framework Carbon
  -framework ApplicationServices
  -framework ScreenCaptureKit
)

swiftc \
  -target arm64-apple-macosx14.0 \
  -module-cache-path "$ROOT/work/SwiftModuleCache-arm64" \
  -O -o "$ROOT/work/RadialSwitcher-arm64" \
  "${SWIFT_SOURCES[@]}" "${SWIFT_FRAMEWORKS[@]}"

swiftc \
  -target x86_64-apple-macosx14.0 \
  -module-cache-path "$ROOT/work/SwiftModuleCache-x86_64" \
  -O -o "$ROOT/work/RadialSwitcher-x86_64" \
  "${SWIFT_SOURCES[@]}" "${SWIFT_FRAMEWORKS[@]}"

lipo -create \
  "$ROOT/work/RadialSwitcher-arm64" \
  "$ROOT/work/RadialSwitcher-x86_64" \
  -output "$ROOT/work/RadialSwitcher"

APP="$ROOT/outputs/RadialSwitcher.app"
killall RadialSwitcher 2>/dev/null || true
sleep 1
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp work/RadialSwitcher "$APP/Contents/MacOS/RadialSwitcher"
cp RadialSwitcher/Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"
if [[ -n "$SIGNING_IDENTITY" ]]; then
  if [[ "$SIGNING_IDENTITY" == Developer\ ID\ Application:* ]]; then
    codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" \
      --identifier "com.codex.RadialSwitcher" "$APP"
  else
    codesign --force --timestamp=none --sign "$SIGNING_IDENTITY" \
      --identifier "com.codex.RadialSwitcher" "$APP"
  fi
else
  codesign --force --sign - --identifier "com.codex.RadialSwitcher" "$APP"
fi
codesign --verify --deep --strict --verbose=2 "$APP"
if [[ -n "$SIGNING_IDENTITY" ]]; then
  echo "Signed using the selected local identity."
else
  echo "Ad-hoc signed for local use. For distribution, use a Developer ID Application identity and notarize."
fi
echo "Built $APP"
