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
NEW="$PWD/build/Sensei.app.new"   # built and signed aside: a failed step never breaks the installed app
rm -rf "$NEW"
mkdir -p "$NEW/Contents/MacOS"
cp "$BIN" "$NEW/Contents/MacOS/Sensei"
cp Resources/Info.plist "$NEW/Contents/Info.plist"

# Signing: one stable identity ("Sensei Signing", in its own keychain, made once by
# scripts/make-signing-cert.sh) so the Accessibility grant survives rebuilds, and
# background auto-updates can sign with no dialog.
# --options runtime (hardened runtime) blocks code injection into the app
# that holds the grant. SENSEI_SIGN_IDENTITY=- forces ad-hoc (asks every build).
IDENTITY="${SENSEI_SIGN_IDENTITY:-Sensei Signing}"
KC="${SENSEI_KEYCHAIN:-$HOME/Library/Keychains/sensei-signing.keychain-db}"
FRESH=""
if [[ "$IDENTITY" == "Sensei Signing" ]]; then
  FRESH="$(./scripts/make-signing-cert.sh)"
  codesign --force --options runtime -s "$IDENTITY" --keychain "$KC" "$NEW"
else
  codesign --force --options runtime -s "$IDENTITY" "$NEW"
fi
codesign --verify --strict "$NEW"
rm -rf "$APP" && mv "$NEW" "$APP"
if [[ "$IDENTITY" == "-" || "$FRESH" == *CREATED* ]] && [[ -z "${GITHUB_ACTIONS:-}" ]]; then
  # New signature: clear the stale permission so macOS asks cleanly, once.
  tccutil reset Accessibility dev.selotape.sensei >/dev/null 2>&1 || true
  echo "== new signature: allow Sensei in the Accessibility prompt (one time)"
fi

CONF_DIR="$HOME/Library/Application Support/Sensei"
if [[ "${1:-}" == "soft" ]]; then
  mkdir -p "$CONF_DIR" && chmod 700 "$CONF_DIR"
  [[ -f "$CONF_DIR/config.json" ]] && cp "$CONF_DIR/config.json" "$CONF_DIR/config.before-soft.json"
  cp presets/soft.json "$CONF_DIR/config.json" && chmod 600 "$CONF_DIR/config.json"
  echo "== soft preset installed (hints only)"
fi

[[ "${SENSEI_NO_LAUNCH:-}" == 1 ]] && exit 0
echo "== relaunch"
pkill -f "Sensei.app/Contents/MacOS/Sensei" || true
sleep 0.3
open "$APP"
echo "Sensei running ($(git rev-parse --short HEAD 2>/dev/null || echo dev))"
