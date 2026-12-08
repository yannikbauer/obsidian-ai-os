#!/bin/sh
# PreToolUse (Bash): send web reads to WebFetch instead of curl/wget.
#
# WHY. On 2026-12-08 a research subagent checked a dozen job boards with `curl`, one
# distinct URL per call. Each was a new Bash command, so each raised a permission
# prompt (accept-edits mode covers edits only), and "always allow" saved the exact
# command line — dead rules that never match again. The user approved prompts ten
# times a minute. WebFetch is already allowed and never prompts, so the cheap fix is
# to steer the call there before the prompt appears.
#
# WHY DENY, NOT ALLOW. A blanket `Bash(curl:*)` allow would end the prompts too, but
# curl can POST anything to anywhere: with web pages as untrusted input, that is an
# exfiltration channel. Keeping it gated and redirecting the read is the safer trade.
#
# SCOPE. Only curl/wget in command position (start of a segment, as in
# guard-blanket-add.sh) with an http(s) URL that is not localhost — local services
# (n8n on 127.0.0.1) and scripts that call curl internally are untouched. The user's
# own terminal is never gated, so there is an escape hatch.
. "$(dirname "$0")/lib.sh"

cmd=$(field '.tool_input.command')
[ -n "$cmd" ] || exit 0

printf '%s' "$cmd" | grep -qE '(^|[;&|(]|&&|\|\|)[[:space:]]*(curl|wget)[[:space:]]' || exit 0
printf '%s' "$cmd" | grep -qE 'https?://' || exit 0
# Every URL local? Then let it through.
printf '%s' "$cmd" | grep -oE 'https?://[^/[:space:]"'"'"']+' \
  | grep -vqE '^https?://(localhost|127\.0\.0\.1|\[::1\])(:[0-9]+)?$' || exit 0

deny "Web reads go through WebFetch, not curl/wget (guard-web-curl.sh). WebFetch is pre-allowed and raises no permission prompt; a curl call with a new URL prompts the user every time. Use WebFetch (or WebSearch) for the page or JSON endpoint. If WebFetch cannot do it (a POST API, a page it cannot render), report the item as unverifiable instead of retrying with curl, or ask the user."
