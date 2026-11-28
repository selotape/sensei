#!/bin/bash
# Sensei dev loop: self-test, build, sign, relaunch. Run after every code change.
set -euo pipefail
cd "$(dirname "$0")"

echo "== self-test"
swift run -q SenseiCheck

echo "== build"
swift build -q -c release --product Sensei
BIN="$(swift build -c release --show-bin-path)/Sensei"

APP=build/Sensei.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/Sensei"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# One stable identity keeps the Accessibility grant across rebuilds (see README).
IDENTITY="${SENSEI_SIGN_IDENTITY:-Sensei Dev}"
if security find-identity -p codesigning | grep -q "\"$IDENTITY\""; then
  codesign --force -s "$IDENTITY" "$APP"
else
  echo "WARN: no '$IDENTITY' certificate. Ad-hoc signing: you'll re-grant Accessibility after each build."
  codesign --force -s - "$APP"
fi

echo "== relaunch"
pkill -x Sensei || true
sleep 0.3
open "$APP"
echo "Sensei running ($(git rev-parse --short HEAD 2>/dev/null || echo dev))"
