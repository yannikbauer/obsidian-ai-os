#!/bin/sh
# Telegram inbox (tools/telegram-inbox.py) against a stubbed Bot API: no network, no
# Keychain, no real claude. The cases live in telegram_inbox_test.py.
exec /usr/bin/python3 "$(dirname "$0")/telegram_inbox_test.py"
