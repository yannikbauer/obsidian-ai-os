#!/bin/sh
# Shared helpers for AIOS hooks. Sourced by each hook, never executed directly.
#
# FAIL-OPEN POSTURE: every early exit here is `exit 0` — allow the call. A hook that
# cannot parse its input must never block work. A missed gate leaves a prose rule doing
# what it already does; a false deny makes the OS unusable and teaches its owner to turn
# hooks off.
#
# `exit` from a sourced file exits the hook that sourced it. That is deliberate.

# jq from a FIXED list of places, never from $PATH: a hook decides what may run, so it
# must not run whatever `jq` comes first on a PATH. /usr/bin/jq ships with macOS 15+;
# older macOS gets it from Homebrew (Apple silicon, then Intel prefix), Linux from /usr/bin.
JQ=; for _j in /usr/bin/jq /opt/homebrew/bin/jq /usr/local/bin/jq; do [ -x "$_j" ] && { JQ=$_j; break; }; done
[ -n "$JQ" ] || exit 0

# --- where things are --------------------------------------------------------
# Two paths every hook needs, resolved ONCE, here. Until 2026-09-09 each hook worked
# them out for itself, with three different fallbacks ('.', '', and the script's own
# location), and every one of them ASSUMED the vault root is the directory the session
# started in. That assumption holds only by convention — it is true because sessions
# start at the vault, not because anything makes it true. One seam is easier to move
# than four assumptions, which is what a second vault, or a session started from inside
# the OS, would have to move.
#
# AIOS_DIR is derived from this file's own location, always <AI>/.claude/hooks/. That
# removes the last place the directory name `_AI` was written into a hook.
AIOS_DIR="$(cd "$(dirname "$0")/../.." 2>/dev/null && pwd)"
[ -n "$AIOS_DIR" ] || exit 0

# VAULT_DIR is the vault this install serves, in order of authority:
#   1. $AIOS_VAULT_DIR       explicit override — the seam a second vault would use
#   2. $CLAUDE_PROJECT_DIR   the harness's own signal; correct for as long as sessions
#                            start at the vault root
#   3. the parent of AIOS_DIR — the layout itself, and a far better guess than the '.'
#                            the hooks used to fall back to
# The location is deliberately LAST: deriving from it first pins a hook to whatever tree
# it was copied into, and ignores the one signal the harness actually provides.
VAULT_DIR="${AIOS_VAULT_DIR:-${CLAUDE_PROJECT_DIR:-$(dirname "$AIOS_DIR")}}"
export AIOS_DIR VAULT_DIR

INPUT=$(cat)
[ -n "$INPUT" ] || exit 0
printf '%s' "$INPUT" | "$JQ" -e . >/dev/null 2>&1 || exit 0

field() { # field <jq-path> — prints the value, or nothing
  printf '%s' "$INPUT" | "$JQ" -r "$1 // empty" 2>/dev/null
}

deny() { # deny <reason> — emits the PreToolUse denial and stops the tool call
  # Leave a trace first. A denial is the strongest evidence that a session had something
  # to teach, and it appears NOWHERE in Claude Code's transcript — verified 2026-09-05.
  # Best-effort by design: nothing here may prevent or delay the denial itself.
  _sid=$(field '.session_id')
  if [ -n "$_sid" ] && mkdir -p "$AIOS_DIR/tmp" 2>/dev/null; then
    printf '%s\t%s\t%s%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(field '.tool_name')" \
      "$(printf '%s' "$1" | tr '\n' ' ' | cut -c1-200)" "${_DENY_TAG:+	$_DENY_TAG}" \
      >> "$AIOS_DIR/tmp/denies-$_sid.log" 2>/dev/null
  fi
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":%s}}\n' \
    "$(printf '%s' "$1" | "$JQ" -Rs .)"
  exit 2
}

deny_known() { # deny_known <reason> — deny, but log it as an already-recorded lesson
  # For a guard whose lesson is in the ledger and applied: the block is the fix working,
  # not news. session-digest does not score these, so a known habit tripping its guard
  # does not ask for a retro every session (2026-11-18, L032's fourth sighting).
  _DENY_TAG=known deny "$1"
}

ask() { # ask <reason> — surfaces the call for a human decision instead of blocking it
  # Deliberately NOT deny. Used where the hook cannot tell a real violation from a
  # false positive (see guard-bash-vault.sh), and where a wrong deny would be worse
  # than a prompt. Not traced: an ask is not evidence of a violation, and logging
  # every one would drown the deny log that suggest-retro.sh reads.
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":%s}}\n' \
    "$(printf '%s' "$1" | "$JQ" -Rs .)"
  exit 0
}

# --- sensitivity labels ------------------------------------------------------
# note_label <vault-relative path> — prints normal|private|secret: the stricter of
# config/sensitivity.local (globs) and the note's own frontmatter `sensitivity:`.
# Shared by guard-sensitive-read.sh and guard-vault-read-cli.sh so the two routes into a
# private note can never disagree about what is private. The frontmatter is read here,
# never by the model.
#
# The session pass for private notes (private-session-pass.sh writes it,
# guard-sensitive-read.sh reads it). One wording of the question, here; the obsidian
# skill quotes it, and tests/run.sh checks the two agree.
PRIVATE_PASS_Q='Open private notes for this session? (Claude reads them through the vault server; each read is logged. Secret notes stay closed.)'
PRIVATE_PASS_DIR="$AIOS_DIR/tmp/private-pass"
_rank() { case "$1" in secret) echo 2 ;; private) echo 1 ;; *) echo 0 ;; esac; }
note_label() {
  _rel=$1; _label=normal
  # Folder rules match without case: APFS opens "journal/x.md" as Journal/x.md, so a
  # case-sensitive match would let a lowercased path skip the rule. Stricter is the safe side.
  _lrel=$(printf '%s' "$_rel" | tr '[:upper:]' '[:lower:]')
  _rules="$AIOS_DIR/config/sensitivity.local"
  if [ -f "$_rules" ]; then
    while IFS= read -r _line || [ -n "$_line" ]; do
      case "$_line" in ''|\#*) continue ;; esac
      _pat=$(printf '%s' "${_line%%=*}" | sed 's/[[:space:]]*$//; s/\*\*/*/g' | tr '[:upper:]' '[:lower:]')
      _lab=$(printf '%s' "${_line#*=}" | tr -d '[:space:]')
      # $_pat is deliberately unquoted: in `case`, that makes it a glob.
      case "$_lrel" in $_pat) [ "$(_rank "$_lab")" -gt "$(_rank "$_label")" ] && _label=$_lab ;; esac
    done < "$_rules"
  fi
  _abs="${VAULT_DIR%/}/$_rel"
  if [ -f "$_abs" ]; then
    # Frontmatter only: the first block between --- lines, at most 80 lines in.
    _fm=$(awk 'NR==1 && $0!="---" {exit} NR>1 && $0=="---" {exit} NR>1 {print} NR>80 {exit}' "$_abs" 2>/dev/null \
      | sed -n 's/^sensitivity:[[:space:]]*["'\'']*\([a-z]*\).*/\1/p' | head -1)
    [ "$(_rank "$_fm")" -gt "$(_rank "$_label")" ] && _label=$_fm
  fi
  echo "$_label"
}
