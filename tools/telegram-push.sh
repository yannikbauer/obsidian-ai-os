#!/usr/bin/env bash
# telegram-push.sh — send one message to the user through the AIOS Telegram bot.
#
#   telegram-push.sh "text"            send (exit 0 on success, 1 on failure)
#   telegram-push.sh --silent "text"   send without a notification sound
#   telegram-push.sh --chat-id         print the chat id(s) of recent /start messages
#   telegram-push.sh --check           verify token and chat id, send nothing
#
# The direct route (S2). The n8n tool `telegram_push` is the primary route; this script is
# the fallback when n8n is not running. Both send only, never read chats, and only to one
# chat id.
#
# Secrets live in the macOS Keychain, never in the vault or in git:
#   telegram-aios-bot      the bot token from BotFather
#   telegram-aios-chat-id  the user's chat id (not secret, kept beside the token)
# The token never appears on a command line (curl reads the URL from stdin), so it does
# not show up in `ps` or in a transcript.
set -euo pipefail

kc() { security find-generic-password -s "$1" -w 2>/dev/null; }

TOKEN="$(kc telegram-aios-bot || true)"
if [[ -z "$TOKEN" ]]; then
  echo "telegram-push: no token in Keychain item 'telegram-aios-bot'" >&2
  exit 1
fi

api() {  # api <method> [curl args...]: POST to the Bot API without exposing the token
  local method="$1"; shift
  printf 'url = "https://api.telegram.org/bot%s/%s"\n' "$TOKEN" "$method" |
    curl -sS --max-time 15 -K - "$@"
}

case "${1:-}" in
  --chat-id)
    api getUpdates | /usr/bin/python3 -c '
import json, sys
d = json.load(sys.stdin)
if not d.get("ok"):
    sys.exit("telegram-push: getUpdates failed: " + d.get("description", "?"))
seen = {}
for u in d.get("result", []):
    m = u.get("message") or {}
    c = m.get("chat") or {}
    if c.get("type") == "private":
        seen[c["id"]] = c.get("first_name", "")
if not seen:
    sys.exit("telegram-push: no private chat found. Send /start to the bot, then retry.")
for cid, name in seen.items():
    print(cid, name)
'
    exit 0 ;;
esac

CHAT="$(kc telegram-aios-chat-id || true)"
if [[ -z "$CHAT" ]]; then
  echo "telegram-push: no chat id in Keychain item 'telegram-aios-chat-id' (see --chat-id)" >&2
  exit 1
fi

if [[ "${1:-}" == "--check" ]]; then
  api getMe | /usr/bin/python3 -c '
import json, sys
d = json.load(sys.stdin)
if not d.get("ok"):
    sys.exit("telegram-push: token rejected")
print("bot ok: @" + d["result"]["username"])
' && echo "chat id set"
  exit $?
fi

SILENT=false
if [[ "${1:-}" == "--silent" ]]; then SILENT=true; shift; fi
TEXT="${1:-}"
if [[ -z "$TEXT" ]]; then
  echo "usage: telegram-push.sh [--silent] \"text\"" >&2
  exit 2
fi

RESP="$(api sendMessage --data-urlencode "chat_id=$CHAT" \
                        --data-urlencode "text=$TEXT" \
                        --data-urlencode "disable_notification=$SILENT")" || {
  echo "telegram-push: Telegram not reachable" >&2; exit 1; }

if [[ "$RESP" == *'"ok":true'* ]]; then
  echo "sent"
else
  echo "telegram-push: send failed: $(printf '%s' "$RESP" | head -c 200)" >&2
  exit 1
fi
