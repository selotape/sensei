#!/bin/bash
# Removes Sensei: stops it, deletes its build and its config/log folder, resets its permission.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
[[ -f Package.swift && -f dev.sh ]] || { echo "run from the sensei repo folder"; exit 1; }
./autoupdate.sh off >/dev/null 2>&1 || true
pkill -f "Sensei.app/Contents/MacOS/Sensei" || true
rm -rf ./build ./.build "$HOME/Library/Application Support/Sensei"
tccutil reset Accessibility dev.selotape.sensei 2>/dev/null || true
if security find-identity -p codesigning | grep -q '"Sensei Dev"'; then
  echo "A 'Sensei Dev' signing certificate exists. Remove it with: security delete-identity -c 'Sensei Dev'"
fi
echo "Sensei removed. Also check System Settings → Privacy & Security → Accessibility, and delete this folder: rm -rf \"$PWD\""
