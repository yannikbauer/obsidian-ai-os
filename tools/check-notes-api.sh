#!/bin/sh
# check-notes-api.sh — does the notes API on this machine serve THIS vault?
#
# Obsidian's Local REST API plugin listens on a fixed port (27124 by default), and every
# open vault that runs the plugin wants the same one. Whichever vault got there first
# answers, and an answer looks the same from any vault. In the install test of 2026-12-04 a
# fresh vault's setup found another open vault on that port and offered to configure
# it: every note write would have landed in the wrong vault. "Something answers" is not
# "this vault answers", so this script asks the question that tells them apart.
#
# Three checks, cheapest first; it stops at the first that decides:
#   1. Is the plugin installed and enabled in THIS vault? If not, whatever answers on the
#      port belongs to another vault.
#   2. Does the port answer at all? (Obsidian closed, plugin off, or another port.)
#   3. Nonce: write a random file under _AI/tmp/ on disk, read it back through the API with
#      this vault's key. Only the API of this vault can return it. A 401 means another vault
#      answered (its key differs); a 404 means it answered and does not have the file.
#
# Exit codes, one plain line on stdout either way:
#   0  the API serves this vault — the notes API may be used
#   1  another vault answers on the port — do NOT use it; write through the file tools
#   2  no notes API here (no plugin, or nothing listening) — the file tools are the route
#   3  could not decide (no key, no curl) — treat as 1
#
# Never prints the key. Reads the vault's own plugin config; writes one file to _AI/tmp/
# and removes it. Env: AIOS_VAULT_DIR (default: the folder above _AI), NOTES_API_URL
# (default: https://127.0.0.1:<port from the plugin config>; the tests point it at a stub).
set -u
AI_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VAULT="${AIOS_VAULT_DIR:-$(dirname "$AI_DIR")}"
AI_NAME=$(basename "$AI_DIR")
PLUGIN_ID=obsidian-local-rest-api
CONF="$VAULT/.obsidian/plugins/$PLUGIN_ID/data.json"
ENABLED="$VAULT/.obsidian/community-plugins.json"

command -v curl >/dev/null 2>&1 || { echo "undecided: curl is missing"; exit 3; }

# One value out of the plugin's flat JSON config, without needing jq.
conf_val() {
  sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\{0,1\}\([^\",}]*\)\"\{0,1\}.*/\1/p" "$CONF" 2>/dev/null | head -1
}

port=""
[ -f "$CONF" ] && port=$(conf_val port)
[ -n "$port" ] || port=27124
URL="${NOTES_API_URL:-https://127.0.0.1:$port}"

answers() { curl -sk -o /dev/null --max-time 3 -w '%{http_code}' "$URL/" 2>/dev/null | grep -qv '^000$'; }

# 1. Plugin installed and enabled here?
if [ ! -f "$CONF" ] || ! grep -q "\"$PLUGIN_ID\"" "$ENABLED" 2>/dev/null; then
  if answers; then
    echo "another vault: the notes API plugin is not enabled in this vault, yet something answers at $URL — do not use it; use the file tools"
    exit 1
  fi
  echo "no notes API: the plugin is not enabled in this vault — use the file tools"
  exit 2
fi

# 2. Anything listening?
if ! answers; then
  echo "no notes API: nothing answers at $URL (Obsidian closed, or the plugin is off) — use the file tools"
  exit 2
fi

# 3. Nonce round trip.
key=$(conf_val apiKey)
[ -n "$key" ] || { echo "undecided: the plugin config in this vault has no key — treat as not this vault"; exit 3; }
mkdir -p "$AI_DIR/tmp"
nonce="notes-api-check-$$-$(date +%s)"
printf '%s\n' "$nonce" > "$AI_DIR/tmp/$nonce.txt" || { echo "undecided: could not write the check file"; exit 3; }
trap 'rm -f "$AI_DIR/tmp/$nonce.txt"' EXIT INT TERM
code=000; body=""
for try in 1 2; do
  # The key goes to curl on stdin (a config line), never on the command line, where ps would show it.
  resp=$(printf 'header = "Authorization: Bearer %s"\n' "$key" \
    | curl -sk --max-time 5 -K - -w '\n%{http_code}' "$URL/vault/$AI_NAME/tmp/$nonce.txt" 2>/dev/null)
  code=$(printf '%s' "$resp" | tail -n 1)
  body=$(printf '%s' "$resp" | sed '$d')
  [ "$code" = 404 ] && [ "$try" = 1 ] && { sleep 1; continue; }   # give the app a moment to see the new file
  break
done
case "$code" in
  200)
    if [ "$body" = "$nonce" ]; then
      echo "this vault: the notes API at $URL serves $VAULT"
      exit 0
    fi
    echo "another vault: the API at $URL answered, but not with this vault's check file — use the file tools"
    exit 1 ;;
  401|403)
    echo "another vault: the API at $URL rejects this vault's key, so another vault answers there — use the file tools"
    exit 1 ;;
  404)
    echo "another vault: the API at $URL does not have this vault's check file — use the file tools"
    exit 1 ;;
  *)
    echo "undecided: the API at $URL answered $code to the check — treat as not this vault"
    exit 3 ;;
esac
