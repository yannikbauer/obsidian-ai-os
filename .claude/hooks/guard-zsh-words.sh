#!/bin/sh
# PreToolUse (Bash): quote (or, failing that, deny) two zsh traps that abort a chained command silently (ledger L032).
#
# The Bash tool runs zsh. In zsh an unquoted word starting with `=` is expanded as a
# command lookup (`=cmd` → its path), and an unquoted glob with no match is an error
# (`nomatch`). Either one aborts the whole command line, so the reads chained after it
# never happen and the output looks like a short result, not a failure. Seen 2026-10-21
# (`echo =====`) and 2026-11-14 (`echo =====`, `grep --include=*.sh`).
#
# Deliberately narrow (L006, L013): only `echo`/`printf` followed by an unquoted `=word`,
# and an unquoted `--include=` / `--exclude=` value holding a glob. `==` inside a heredoc,
# a Python one-liner or a `[ ]` test is left alone.
. "$(dirname "$0")/lib.sh"

[ "$(field '.tool_name')" = "Bash" ] || exit 0
cmd=$(field '.tool_input.command')
[ -n "$cmd" ] || exit 0

# Both traps are quoted in place rather than denied. The `echo =====` separator since the
# third sighting (2026-11-16), the `--include=*.md` glob since the fourth (2026-11-18): the
# deny stopped the damage but not the habit, cost a round trip each time, and asked the
# user for a retro about a lesson already on file. The rewrite carries NO
# permissionDecision, so the normal permission flow still decides: "allow" would skip the
# user's prompt, "ask" would add one (hooks docs, PreToolUse updatedInput). If a rewrite
# fails or leaves a trap in place, deny as before — via deny_known, since the lesson is
# recorded and the block is the fix working (session-digest does not score it).
# Known limit: the match runs on the raw command text, so the pattern inside a heredoc or
# a quoted string is matched too. Usually harmless, but it changes the text itself: a
# script whose string literal holds the pattern gets it quoted (L032, 2026-11-18).
EQ_RE='(^|[;&|(][[:space:]]*|[[:space:]])(echo|printf)[[:space:]]+='
GLOB_RE='--(include|exclude)=[^'"'"'"[:space:]]*[*?[]'
has_eq() { printf '%s' "$1" | grep -Eq "$EQ_RE"; }
has_glob() { printf '%s' "$1" | grep -Eq -- "$GLOB_RE"; }

has_eq "$cmd" || has_glob "$cmd" || exit 0

fixed=$cmd
if has_eq "$fixed"; then
  fixed=$(printf '%s' "$fixed" | sed -E "s/(^|[;&|(][[:space:]]*|[[:space:]])(echo|printf)([[:space:]]+)(=[^[:space:];&|)'\"]*)/\1\2\3'\4'/g")
fi
if has_glob "$fixed"; then
  fixed=$(printf '%s' "$fixed" | sed -E "s/(--(include|exclude)=)([^'\"[:space:];&|)]*[*?[][^'\"[:space:];&|)]*)/\1'\3'/g")
fi
if [ -n "$fixed" ] && [ "$fixed" != "$cmd" ] && ! has_eq "$fixed" && ! has_glob "$fixed"; then
  printf '%s' "$INPUT" | "$JQ" -c --arg c "$fixed" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",updatedInput:(.tool_input + {command:$c})}}'
  exit 0
fi
if has_eq "$cmd"; then
  deny_known "zsh expands an unquoted word starting with '=' as a command lookup and aborts the whole command line (L032). Quote it: echo '=====' or use echo '---'."
fi
deny_known "zsh treats an unquoted glob with no match as an error and aborts the whole command line (L032). Quote the pattern: --include='*.md'."
