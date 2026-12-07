#!/bin/sh
# PreToolUse (Read, vault_read, the vault server's read_note): asks before a note marked
# private or secret is opened. Asks, never denies: the label exists so private text
# does not reach a cloud model *unwatched* (batch jobs, digests, a search for something
# else), not to keep the owner out of their own notes (roadmap #8, #11).
#
# A note's label comes from two places, and the stricter wins:
#   1. its frontmatter: `sensitivity: private|secret`
#   2. config/sensitivity.local: `<glob> = private|secret`, vault-relative globs
# The frontmatter is read by this hook, never by the model: the whole point is that
# nothing of the note reaches the context before the human says yes.
#
# AIOS_INCLUDE_PRIVATE=1 in the session's environment skips the question. It is an
# env var on purpose: the model cannot set it for itself from inside the session.
#
# Known gap: Grep, and Bash cat/sed, read file content without passing through here.
# This closes the routine route, not every route.
. "$(dirname "$0")/lib.sh"

[ "${AIOS_INCLUDE_PRIVATE:-}" = 1 ] && exit 0

p=$(field '.tool_input.file_path')
[ -n "$p" ] || p=$(field '.tool_input.path')
[ -n "$p" ] || exit 0
# A frontmatter-only vault_read returns properties, not the note: let it through.
[ "$(field '.tool_input.targetType')" = frontmatter ] && exit 0

VAULT="${VAULT_DIR%/}"
case "$p" in
  "$VAULT"/*) rel=${p#"$VAULT"/} ;;
  /*) exit 0 ;;                       # outside the vault: not a note
  *) rel=$p ;;                        # MCP route: already vault-relative
esac
case "$rel" in *.md) ;; *) exit 0 ;; esac

label=$(note_label "$rel")

# The vault server's read_note (consent = host): this prompt is the consent. Secret notes
# pass, because the server refuses them to Claude whatever is approved here.
# A session pass (private-session-pass.sh) answers for the whole session: under 24 h old,
# for this session id only, and for read_note only.
# Until the session has answered the pass question, a private read_note is sent back to
# ask it: the skill that says so loads on demand, and a live test on 16 Nov showed a
# session going straight to read_note. Not traced as a deny: it is a step, not a violation.
if [ "$(field '.tool_name')" = mcp__vault__read_note ]; then
  [ "$label" = private ] || exit 0
  sid=$(field '.session_id')
  case "$sid" in ''|*[!A-Za-z0-9_-]*) ;; *)
    [ -n "$(find "$PRIVATE_PASS_DIR/$sid" -mmin -1440 2>/dev/null)" ] && exit 0
    if [ -z "$(find "$PRIVATE_PASS_DIR/asked-$sid" -mmin -1440 2>/dev/null)" ]; then
      printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":%s}}\n' \
        "$(printf 'Private note: %s. Before the first private read of a session, ask the user with AskUserQuestion, one question, exactly this text and no pre-filled answers: "%s" Options: "Yes, for this session" / "Just this note" / "No". Then retry read_note (on "No", answer from the search pointers instead). If you cannot ask (no AskUserQuestion here), do not read the note; say a private note matched.' "$rel" "$PRIVATE_PASS_Q" | "$JQ" -Rs .)"
      exit 0
    fi ;;
  esac
  ask "Private note: $rel. Approve to let Claude read it through the vault server (the read is logged). Deny to keep it closed. To stop asking for this session, answer yes when Claude asks to open private notes, or type: open private notes"
fi

case "$label" in
  secret)  ask "Sensitive note ($label): $rel holds credentials or account numbers. Opening it sends its content to the model. Approve only if you mean to read it now; set AIOS_INCLUDE_PRIVATE=1 for a session that should read private notes without asking." ;;
  private) ask "Sensitive note ($label): $rel is marked private. Opening it sends its content to the model. Approve to read it; set AIOS_INCLUDE_PRIVATE=1 for a session that should read private notes without asking. To have a local or zero-retention model read it instead, deny and use mcp__vault__read_note." ;;
esac
exit 0
