#!/usr/bin/env bash
set -euo pipefail

# Bundles compiled financial_calc_cli + native FFI libs + factor_data.json
# into the built macOS (.app/Contents/Resources/cli) or Linux (bundle/cli) app.
#
# Usage (run from multiplatform/ or anywhere):
#   ./tool/bundle_cli_unix.sh <macos|linux> [debug|release]

PLATFORM="${1:-}"
CONFIG="${2:-release}"

if [[ "$PLATFORM" != "macos" && "$PLATFORM" != "linux" ]]; then
  echo "Usage: $0 <macos|linux> [debug|release]" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

echo "==> Building native CLI via dart build cli..."
dart build cli -t bin/financial_calc_cli.dart

CLI_BUNDLE="$(find "$ROOT_DIR/build/cli" -maxdepth 3 -type d -name bundle | head -n 1)"
if [[ -z "$CLI_BUNDLE" || ! -f "$CLI_BUNDLE/bin/financial_calc_cli" ]]; then
  echo "ERROR: Could not find built CLI bundle under $ROOT_DIR/build/cli" >&2
  exit 1
fi

if [[ "$PLATFORM" == "macos" ]]; then
  if [[ "$CONFIG" == "debug" ]]; then
    APP_DIR="$ROOT_DIR/build/macos/Build/Products/Debug/financial_calculator.app"
  else
    APP_DIR="$ROOT_DIR/build/macos/Build/Products/Release/financial_calculator.app"
  fi
  DEST="$APP_DIR/Contents/Resources/cli"
else
  if [[ "$CONFIG" == "debug" ]]; then
    APP_DIR="$ROOT_DIR/build/linux/x64/debug/bundle"
  else
    APP_DIR="$ROOT_DIR/build/linux/x64/release/bundle"
  fi
  DEST="$APP_DIR/cli"
fi

if [[ ! -d "$APP_DIR" ]]; then
  echo "ERROR: App bundle not found at $APP_DIR (run flutter build $PLATFORM --$CONFIG first)" >&2
  exit 1
fi

echo "==> Copying CLI bundle to $DEST"
rm -rf "$DEST"
mkdir -p "$DEST/bin" "$DEST/lib" "$DEST/assets/data"
cp -R "$CLI_BUNDLE/bin/." "$DEST/bin/"
if [[ -d "$CLI_BUNDLE/lib" ]]; then
  cp -R "$CLI_BUNDLE/lib/." "$DEST/lib/"
fi
cp "$ROOT_DIR/assets/data/factor_data.json" "$DEST/assets/data/factor_data.json"
chmod +x "$DEST/bin/financial_calc_cli"

echo "==> Smoke-testing bundled CLI from /tmp with no repo context..."
(
  cd /tmp
  "$DEST/bin/financial_calc_cli" list >/dev/null
  "$DEST/bin/financial_calc_cli" run monte_carlo >/dev/null
)
echo "OK: Bundled CLI verified at $DEST/bin/financial_calc_cli"
