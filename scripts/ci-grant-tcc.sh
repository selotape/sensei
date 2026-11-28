#!/bin/bash
# CI ONLY (GitHub macOS runners have SIP off): grant Accessibility + event posting/listening
# to the given executables, plus every ancestor of this shell (TCC may attribute the
# request to the "responsible" parent process). Never run this on a real Mac.
set -uo pipefail
[[ "${GITHUB_ACTIONS:-}" == "true" ]] || { echo "refusing: CI only"; exit 1; }

clients=("$@")
pid=$$
while [[ "$pid" -gt 1 ]]; do
  exe=$(ps -o comm= -p "$pid" | sed 's/^-//')
  [[ "$exe" == /* ]] && clients+=("$exe")
  pid=$(ps -o ppid= -p "$pid" | tr -d ' ')
done

now=$(date +%s)
for DB in "/Library/Application Support/com.apple.TCC/TCC.db" "$HOME/Library/Application Support/com.apple.TCC/TCC.db"; do
  SQL="sqlite3"; [[ "$DB" == /Library/* ]] && SQL="sudo sqlite3"
  cols=$($SQL "$DB" "PRAGMA table_info(access);" | cut -d'|' -f2 | paste -sd, -)
  [[ -n "$cols" ]] || { echo "no access table in $DB"; continue; }
  for client in "${clients[@]}"; do
    for svc in kTCCServiceAccessibility kTCCServicePostEvent kTCCServiceListenEvent; do
      vals=""
      IFS=, read -ra cs <<< "$cols"
      for c in "${cs[@]}"; do
        case $c in
          service) v="'$svc'";; client) v="'$client'";; client_type) v=1;; auth_value) v=2;;
          auth_reason) v=4;; auth_version) v=1;; flags) v=0;; last_modified) v=$now;;
          indirect_object_identifier_type) v=0;; indirect_object_identifier|boot_uuid) v="'UNUSED'";;
          last_reminded) v=0;; *) v=NULL;;
        esac
        vals="$vals${vals:+,}$v"
      done
      $SQL "$DB" "INSERT OR REPLACE INTO access ($cols) VALUES ($vals);" 2>&1 | head -1
    done
  done
  echo "granted in $DB to: ${clients[*]}"
done
