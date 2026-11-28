#!/bin/bash
# Removes Sensei: stops it, deletes the app build and its config/log folder.
# Then remove "Sensei" from System Settings → Privacy & Security → Accessibility (select it, press −).
cd "$(dirname "$0")"
pkill -x Sensei || true
rm -rf build .build "$HOME/Library/Application Support/Sensei"
tccutil reset Accessibility dev.selotape.sensei 2>/dev/null || true
echo "Sensei removed. You can delete this folder too: rm -rf $(pwd)"
