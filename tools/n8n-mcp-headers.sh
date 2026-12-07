#!/usr/bin/env bash
# n8n-mcp-headers.sh — Claude Code `headersHelper` for the local n8n MCP server.
#
# Prints {"Authorization": "Bearer <token>"} with the token read from the macOS Keychain
# item `n8n-mcp-aios`, so the token never sits in plain text in ~/.claude.json.
# Claude Code runs this on every connection (session start, reconnect); 10 s timeout.
set -euo pipefail
TOKEN="$(security find-generic-password -s n8n-mcp-aios -w 2>/dev/null)" || {
  echo "n8n-mcp-headers: no Keychain item 'n8n-mcp-aios'" >&2; exit 1; }
printf '{"Authorization": "Bearer %s"}\n' "$TOKEN"
