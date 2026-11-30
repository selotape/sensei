#!/bin/bash
# Auto-update: every 5 minutes, pull main and reinstall, but only commits whose CI passed.
#   ./autoupdate.sh on      start (a per-user LaunchAgent; survives reboots)
#   ./autoupdate.sh off     stop
#   ./autoupdate.sh now     check once, right now
# Log: ~/Library/Application Support/Sensei/autoupdate.log
# Your config.json is kept (a plain ./dev.sh never touches it).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
[[ -f Package.swift && -f dev.sh ]] || { echo "run from the sensei repo folder"; exit 1; }
REPO="$PWD"
LABEL="dev.selotape.sensei.autoupdate"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Application Support/Sensei/autoupdate.log"

ci_passed() {   # public repo: unauthenticated API, ~12 calls/hour
  curl -fsS --max-time 15 \
    "https://api.github.com/repos/selotape/sensei/actions/runs?head_sha=$1&status=success" \
    | grep -Eq '"total_count": *[1-9]'
}

check() {
  echo "-- $(date '+%F %T')"
  git fetch -q origin main
  local here there
  here="$(git rev-parse HEAD)"; there="$(git rev-parse FETCH_HEAD)"
  [[ "$here" == "$there" ]] && { echo "up to date (${here:0:7})"; return; }
  [[ -z "$(git status --porcelain --untracked-files=no)" ]] || { echo "local edits: skipping"; return; }
  ci_passed "$there" || { echo "${there:0:7}: CI not green yet, waiting"; return; }
  git merge -q --ff-only FETCH_HEAD || { echo "can't fast-forward: skipping"; return; }
  echo "updating ${here:0:7} -> ${there:0:7}"
  if ! ./dev.sh; then
    git reset -q --keep "$here"   # go back, so the next check retries
    echo "INSTALL FAILED: back on ${here:0:7}, will retry"
    return 1
  fi
}

case "${1:-}" in
  on)
    mkdir -p "$HOME/Library/LaunchAgents" "$(dirname "$LOG")"
    cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$REPO/autoupdate.sh</string><string>now</string></array>
  <key>StartInterval</key><integer>300</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
  <key>EnvironmentVariables</key><dict><key>PATH</key><string>/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin</string></dict>
</dict></plist>
PL
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$PLIST"
    echo "auto-update on: checks every 5 min. Log: $LOG";;
  off)
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
    rm -f "$PLIST"
    echo "auto-update off";;
  now)
    # Trim the log so it never grows past ~200 KB.
    if [[ -f "$LOG" && $(wc -c < "$LOG") -gt 200000 ]]; then tail -n 500 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"; fi
    check;;
  *) sed -n '2,7p' "$0"; exit 1;;
esac
