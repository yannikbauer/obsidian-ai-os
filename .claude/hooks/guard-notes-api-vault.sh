#!/bin/sh
# PreToolUse on notes-API writes: is the API on the port really THIS vault's?
#
# Every open Obsidian vault running the Local REST API plugin wants the same port, and the
# first one opened answers for all of them. In the install test of 2026-12-04 a fresh vault
# found another vault's API there: every note write would have landed in the wrong vault.
# The obsidian skill already says to run tools/check-notes-api.sh before the first API
# write; this makes it mechanical, because a skipped instruction fails silently and in
# someone else's notes.
#
# Once per session on success: the answer is cached in tmp/ under the session id. A
# failure is NOT cached, so opening the right vault later in the session just works (the
# check costs one local round trip, at most 3 s).
#
# Denies with deny_known: a wrong vault on the port is the machine's state, not a lesson,
# so it must not ask for a retro. Fails open when the check script is missing.
. "$(dirname "$0")/lib.sh"

sid=$(field '.session_id')
check="$AIOS_DIR/tools/check-notes-api.sh"
[ -x "$check" ] || exit 0

marker="$AIOS_DIR/tmp/.notes-api-ok-${sid:-nosession}"
[ -n "$sid" ] && [ -f "$marker" ] && exit 0

out=$(AIOS_VAULT_DIR="$VAULT_DIR" "$check" 2>/dev/null)
rc=$?
if [ "$rc" -eq 0 ]; then
  [ -n "$sid" ] && mkdir -p "$AIOS_DIR/tmp" 2>/dev/null && : > "$marker"
  exit 0
fi

deny_known "The notes API is not usable for this vault right now (${out:-check failed}). Write vault notes with the Write/Edit tools for the rest of this session, and tell the user in one line. Never use the shell for note writes."
