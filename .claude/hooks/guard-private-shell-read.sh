#!/bin/sh
# PreToolUse (Bash, Grep): denies reading a private or secret note through the shell or
# the Grep tool, and points to the vault server's read_note instead, where the approve
# prompt asks (guard-sensitive-read.sh) and the read is logged. One door, one question.
# Found 14 Nov 2026: a session grepped a private weekly note and no gate saw it.
#
#   denies  a content reader (grep, cat, sed, head, python...) on a private note, or on a
#           folder that a folder rule makes private as a whole (Transcripts/)
#   passes  listing names (ls, find), normal notes, folders that mix private and normal
#           notes, and a search with no path: those stay a known gap, narrowed rather
#           than closed (README, roadmap #8). Variables and eval are not followed.
#
# AIOS_INCLUDE_PRIVATE=1 lets private notes through, never secret ones, as elsewhere.
# Fails open on anything it cannot parse.
. "$(dirname "$0")/lib.sh"

tool=$(field '.tool_name')
cwd=$(field '.cwd')
[ -n "$cwd" ] || cwd=$VAULT_DIR

case "$tool" in
  Grep)
    p=$(field '.tool_input.path')
    [ -n "$p" ] || exit 0
    cands=$(printf '%s\n' "$p") ;;
  Bash)
    cmd=$(field '.tool_input.command')
    [ -n "$cmd" ] || exit 0
    # Tokenise like a shell would, without running anything: shlex, not eval. Prints the
    # absolute paths that a content-reading command is given, following cd.
    cands=$(printf '%s' "$cmd" | /usr/bin/python3 -c '
import os, shlex, sys
READERS = {"cat", "bat", "grep", "egrep", "fgrep", "rg", "ag", "sed", "awk", "gawk", "head",
           "tail", "less", "more", "nl", "strings", "xxd", "od", "hexdump", "base64", "python",
           "python3", "perl", "ruby", "node", "jq", "cut", "cp", "tar", "zip", "open", "tac",
           "sort", "uniq", "diff", "cmp", "column", "fold", "fmt", "pr", "iconv", "textutil"}
SEP = {"&&", "||", ";", "|", "&"}
try:
    lex = shlex.shlex(sys.stdin.read(), posix=True, punctuation_chars=";&|")
    lex.whitespace_split = True
    toks = list(lex)
except ValueError:
    sys.exit(0)
cwd, words = sys.argv[1], []
def flush(words, cwd):
    if not words:
        return cwd
    name = os.path.basename(words[0])
    if name == "cd":
        args = [w for w in words[1:] if not w.startswith("-")]
        return os.path.normpath(os.path.join(cwd, os.path.expanduser(args[0]))) if args else cwd
    if name in ("xargs", "env", "sudo", "nice", "time", "command") and len(words) > 1:
        rest = [w for w in words[1:] if not w.startswith("-") and "=" not in w]
        name = os.path.basename(rest[0]) if rest else name
    if name in READERS:
        for w in words[1:]:
            if not w.startswith("-") and ("/" in w or w.endswith(".md") or os.path.isdir(os.path.join(cwd, w))):
                print(os.path.normpath(os.path.join(cwd, os.path.expanduser(w))))
    return cwd
for t in toks:
    if t in SEP:
        cwd, words = flush(words, cwd), []
    else:
        words.append(t)
flush(words, cwd)
' "$cwd" 2>/dev/null) ;;
  *) exit 0 ;;
esac
[ -n "$cands" ] || exit 0

VAULT="${VAULT_DIR%/}"
printf '%s\n' "$cands" | while IFS= read -r c; do
  case "$c" in
    "$VAULT"/*) rel=${c#"$VAULT"/} ;;
    /*) continue ;;
    *) rel=$c ;;                      # Grep tool with a vault-relative path
  esac
  if [ -d "$VAULT/$rel" ]; then
    # A folder counts only if a folder rule makes everything in it private.
    label=$(note_label "${rel%/}/__probe__.md"); what="Folder $rel holds only private notes"
    how="Search it with mcp__vault__search and open a hit with mcp__vault__read_note"
  else
    case "$rel" in *.md) ;; *) continue ;; esac
    label=$(note_label "$rel"); what="Private note ($label): $rel"
    how="Open it with mcp__vault__read_note (path \"$rel\"), which asks the user and logs the read"
  fi
  [ "$label" = private ] && [ "${AIOS_INCLUDE_PRIVATE:-}" = 1 ] && continue
  case "$label" in
    private|secret)
      deny "$what. Shell and Grep reads of private notes are blocked. $how."
      exit 0 ;;   # deny printed its decision; the pipe subshell ends here
  esac
done
exit 0
