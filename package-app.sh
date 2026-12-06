#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

case "${1:-}" in
  "") "$ROOT/build-app.sh" ;;
  --no-build) ;;
  *) echo "Usage: $0 [--no-build]" >&2; exit 2 ;;
esac

APP="$ROOT/outputs/RadialSwitcher.app"
ARCHIVE="$ROOT/outputs/RadialSwitcher-macos-universal.zip"
if [[ ! -d "$APP" ]]; then
  echo "App bundle not found. Run ./build-app.sh first." >&2
  exit 1
fi

mkdir -p "$ROOT/outputs"
rm -f "$ARCHIVE"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ARCHIVE"
echo "Created $ARCHIVE"
