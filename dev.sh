#!/bin/bash
# Sensei dev loop: self-test, build, sign, relaunch. Run after every code change.
#   ./dev.sh        normal
#   ./dev.sh soft   switch to the soft preset first (hints only, nothing blocked)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
[[ -f Package.swift ]] || { echo "run from the sensei repo"; exit 1; }

echo "== self-test"
swift run -q SenseiCheck

echo "== build"
swift build -q -c release --product Sensei
BIN="$(swift build -c release --show-bin-path)/Sensei"

APP="$PWD/build/Sensei.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/Sensei"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# --options runtime (hardened runtime) blocks code injection (DYLD_INSERT_LIBRARIES)
# into the app that holds the Accessibility grant.
# Default: ad-hoc signing, so every build needs a fresh grant (safest on a shared Mac).
# Set SENSEI_SIGN_IDENTITY="Sensei Dev" to keep the grant across rebuilds (see README).
IDENTITY="${SENSEI_SIGN_IDENTITY:--}"
codesign --force --options runtime -s "$IDENTITY" "$APP"
if [[ "$IDENTITY" == "-" ]]; then
  # An ad-hoc build is a new identity to macOS: clear the stale grant so the
  # permission prompt shows again instead of a switch that looks on but isn't.
  tccutil reset Accessibility dev.selotape.sensei >/dev/null 2>&1 || true
  echo "== new build: allow Sensei in the Accessibility prompt that's about to appear"
fi

CONF_DIR="$HOME/Library/Application Support/Sensei"
if [[ "${1:-}" == "soft" ]]; then
  mkdir -p "$CONF_DIR" && chmod 700 "$CONF_DIR"
  [[ -f "$CONF_DIR/config.json" ]] && cp "$CONF_DIR/config.json" "$CONF_DIR/config.before-soft.json"
  cp presets/soft.json "$CONF_DIR/config.json" && chmod 600 "$CONF_DIR/config.json"
  echo "== soft preset installed (hints only)"
fi

echo "== relaunch"
pkill -f "Sensei.app/Contents/MacOS/Sensei" || true
sleep 0.3
open "$APP"
echo "Sensei running ($(git rev-parse --short HEAD 2>/dev/null || echo dev))"
