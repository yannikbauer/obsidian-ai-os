#!/bin/sh
# The session pass for private notes (roadmap #48, 16 Nov 2026). One yes opens private
# notes for the rest of a session, so read_note stops asking note by note.
#
# The pass is a file, tmp/private-pass/<session_id>, and it is written ONLY from what
# Claude Code records of the user, never from anything Claude supplies:
#   PostToolUse AskUserQuestion — the answer in .tool_response, to the FIXED question
#     below, word for word. A spike on 16 Nov showed Claude Code ignores answers Claude
#     pre-fills and records the user's click instead; another wording grants nothing, so
#     Claude cannot dress a "yes" button up as a different question.
#   UserPromptSubmit — a message that is exactly "open private notes" ("close private
#     notes" removes the pass). Claude cannot send a user message.
# And it guards the pass:
#   PreToolUse AskUserQuestion — the fixed question with pre-filled answers is denied.
#   PreToolUse Bash / Write / Edit / MCP — any call that names the pass folder is denied,
#     so Claude cannot write one itself.
# guard-sensitive-read.sh reads the pass (read_note only, this session only, under 24 h);
# prune-session-state.sh clears old ones. Secret notes stay refused by the server.
#
# Limit: every process of this user can write the folder. The name check stops the
# routine and the accidental route, not a command that builds the path on purpose. Same
# posture as the other hooks: a floor, not a wall.
. "$(dirname "$0")/lib.sh"

Q=$PRIVATE_PASS_Q
YES='Yes, for this session'
PASSDIR=$PRIVATE_PASS_DIR

# asked-<sid>: the session has had its answer (any answer, or a typed open/close), so
# guard-sensitive-read.sh stops sending Claude back to ask and uses the approve card.
asked() {
  case "$sid" in ''|*[!A-Za-z0-9_-]*) return 0 ;; esac
  mkdir -p "$PASSDIR" 2>/dev/null && : > "$PASSDIR/asked-$sid"
}

sid=$(field '.session_id')
event=$(field '.hook_event_name')
tool=$(field '.tool_name')

grant() { # grant <route>
  case "$sid" in ''|*[!A-Za-z0-9_-]*) exit 0 ;; esac
  mkdir -p "$PASSDIR" "$AIOS_DIR/databases" 2>/dev/null || exit 0
  date -u +%Y-%m-%dT%H:%M:%SZ > "$PASSDIR/$sid"
  printf '{"ts": "%s", "event": "grant", "via": "session-pass", "route": "%s", "session": "%s"}\n' \
    "$(date +%Y-%m-%dT%H:%M:%S)" "$1" "$sid" >> "$AIOS_DIR/databases/private-reads.jsonl"
}
revoke() {
  case "$sid" in ''|*[!A-Za-z0-9_-]*) exit 0 ;; esac
  [ -f "$PASSDIR/$sid" ] || exit 0
  rm -f "$PASSDIR/$sid"   # our own marker, not user data
  printf '{"ts": "%s", "event": "revoke", "via": "session-pass", "session": "%s"}\n' \
    "$(date +%Y-%m-%dT%H:%M:%S)" "$sid" >> "$AIOS_DIR/databases/private-reads.jsonl"
}

case "$event" in
  PostToolUse)
    [ "$tool" = AskUserQuestion ] || exit 0
    ans=$(printf '%s' "$INPUT" | "$JQ" -r --arg q "$Q" '.tool_response.answers[$q] // empty' 2>/dev/null)
    [ -n "$ans" ] || exit 0
    asked
    [ "$ans" = "$YES" ] || exit 0
    grant question
    printf '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"Session pass written: read_note opens private notes without the approve card for the rest of this session (24 h at most). Secret notes stay closed."}}\n'
    ;;
  UserPromptSubmit)
    p=$(field '.prompt' | tr '[:upper:]' '[:lower:]' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:].!]*$//')
    case "$p" in
      "open private notes")  asked; grant typed; echo "Session pass written: private notes open through read_note for this session (24 h at most)." ;;
      "close private notes") asked; revoke; echo "Session pass removed: read_note asks again for private notes." ;;
    esac
    ;;
  PreToolUse)
    if [ "$tool" = AskUserQuestion ]; then
      pre=$(printf '%s' "$INPUT" | "$JQ" -r --arg q "$Q" '.tool_input.answers[$q] // empty' 2>/dev/null)
      [ -n "$pre" ] && deny "The private-notes question must be answered by the user: ask it without pre-filled answers."
      exit 0
    fi
    # Where a call could write: the command, or any path-like field. Content fields are
    # left out, so editing a file that merely mentions the folder still works.
    hit=$(printf '%s' "$INPUT" | "$JQ" -r '
      .tool_input | del(.content, .new_string, .old_string, .edits, .text, .message)
      | [.. | strings] | map(select(test("private-pass"))) | length' 2>/dev/null)
    [ "${hit:-0}" -gt 0 ] && deny "tmp/private-pass/ holds the session passes for private notes and is written only by its hook. To open private notes for the session, ask the user the fixed question in the obsidian skill."
    ;;
esac
exit 0
