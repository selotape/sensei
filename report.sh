#!/bin/bash
# Collects everything needed to debug Sensei and copies it to the clipboard.
# No typed text or titles: Sensei never stores them. Paste the result to your agent.
cd "$(dirname "${BASH_SOURCE[0]}")"
D="$HOME/Library/Application Support/Sensei"
{
  echo "== sensei report $(date)"
  echo "commit: $(git rev-parse --short HEAD 2>/dev/null)  macOS: $(sw_vers -productVersion)"
  echo "running: $(pgrep -f Sensei.app/Contents/MacOS/Sensei >/dev/null && echo yes || echo NO)"
  echo; echo "== status.txt"; cat "$D/status.txt" 2>/dev/null || echo "(none: build older than status.txt, or Sensei not running)"
  echo; echo "== config.json"; cat "$D/config.json" 2>/dev/null
  echo; echo "== log.jsonl (last 15)"; tail -15 "$D/log.jsonl" 2>/dev/null || echo "(empty)"
  echo; echo "== feedback.jsonl (last 3)"; tail -3 "$D/feedback.jsonl" 2>/dev/null || echo "(empty)"
  echo; echo "== autoupdate.log (last 8)"; tail -8 "$D/autoupdate.log" 2>/dev/null || echo "(off)"
  echo; echo "== signature"; codesign -dv build/Sensei.app 2>&1 | grep -E "Identifier|Signature|flags"
  echo; echo "== tccd (last 10 min)"
  log show --last 10m --style compact --predicate 'process == "tccd" AND eventMessage CONTAINS[c] "sensei"' 2>/dev/null | tail -12
} > /tmp/sensei-report.txt 2>&1
pbcopy < /tmp/sensei-report.txt
cat /tmp/sensei-report.txt
echo; echo "== copied to clipboard"
