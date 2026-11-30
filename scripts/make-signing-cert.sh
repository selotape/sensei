#!/bin/bash
# Makes sure Sensei's signing identity exists and is usable without any prompt, then unlocks it.
# It lives in its own keychain (not your login keychain) whose random password is kept in an
# owner-only file, so auto-update can sign in the background with no dialog.
# Every build signed with it looks like the same app to macOS, so the Accessibility
# permission is granted once and survives rebuilds. Prints CREATED the first time.
set -euo pipefail
NAME="Sensei Signing"
KC="${SENSEI_KEYCHAIN:-$HOME/Library/Keychains/sensei-signing.keychain-db}"
PASSFILE="${SENSEI_KEYCHAIN_PASSFILE:-$HOME/Library/Application Support/Sensei-Signing/pass}"

ensure_search_list() {   # codesign finds identities through the user's keychain search list
  local list
  list="$(security list-keychains -d user | tr -d '"' | xargs)"
  [[ " $list " == *" $KC "* ]] || security list-keychains -d user -s "$KC" $list
}

if [[ -f "$KC" && -f "$PASSFILE" ]] && security find-identity -p codesigning "$KC" 2>/dev/null | grep -q "\"$NAME\""; then
  security unlock-keychain -p "$(cat "$PASSFILE")" "$KC"
  ensure_search_list
  exit 0
fi

# First run (or a broken half-made one): start clean.
security delete-keychain "$KC" 2>/dev/null || true
mkdir -p "$(dirname "$PASSFILE")" && chmod 700 "$(dirname "$PASSFILE")"
( umask 077; openssl rand -hex 24 > "$PASSFILE" )
PASS="$(cat "$PASSFILE")"
security create-keychain -p "$PASS" "$KC"
security set-keychain-settings "$KC"            # no auto-lock
security unlock-keychain -p "$PASS" "$KC"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cfg" <<CFG
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CFG
P12PASS="$(openssl rand -hex 16)"
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cfg" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
  -out "$TMP/id.p12" -passout "pass:$P12PASS" 2>/dev/null
security import "$TMP/id.p12" -k "$KC" -P "$P12PASS" -T /usr/bin/codesign >/dev/null
# Lets codesign use the key with no dialog (this is what makes background signing work).
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PASS" "$KC" >/dev/null
ensure_search_list
echo "CREATED"
