#!/bin/sh
# PreToolUse (Bash): the vault gateway's shell route, `tools/vault-mcp/server.py read
# <path> --via <reader>`, asks before a private or secret note goes to a reader that
# shares it. Over MCP the server's own dialog asks; this is the same question for the
# fallback route, where no dialog exists (design: tools/vault-mcp/DESIGN.md, option C).
#
#   passes  --via none | local_me  (nothing reaches the model or a cloud provider)
#   asks    --via claude | local_claude | cloud_claude | cloud_me
#
# The label logic is lib.sh's note_label, shared with guard-sensitive-read.sh.
# AIOS_INCLUDE_PRIVATE=1 skips the question for private notes, never for secret ones,
# matching the server. Fails open on anything it cannot parse.
. "$(dirname "$0")/lib.sh"

cmd=$(field '.tool_input.command')
case "$cmd" in *server.py*read*) ;; *) exit 0 ;; esac

# Tokenise like a shell would, without running anything: shlex, not eval.
parsed=$(printf '%s' "$cmd" | /usr/bin/python3 -c '
import shlex, sys
try:
    t = shlex.split(sys.stdin.read())
except ValueError:
    sys.exit(0)
# The command may run it as ./server.py after a cd into vault-mcp, and options may come
# before the path. The path is the first word after `read` that is not an option or the
# value of one. This is a backstop: server.py asks the human itself on this route.
for i, w in enumerate(t):
    if (w == "server.py" or w.endswith("/server.py")) and i + 1 < len(t) and t[i + 1] == "read":
        via, path, skip = "", "", False
        for j, x in enumerate(t[i + 2:], i + 2):
            if skip:
                skip = False
            elif x in ("--via", "--model", "--question"):
                skip = True
                if x == "--via" and j + 1 < len(t):
                    via = t[j + 1]
            elif x.startswith("--via="):
                via = x.split("=", 1)[1]
            elif x.startswith("-"):
                continue
            elif x in ("&&", ";", "|", "||"):
                break
            elif not path:
                path = x
        if path:
            print(via + "\t" + path)
        break
' 2>/dev/null)
[ -n "$parsed" ] || exit 0
via=${parsed%%	*}
rel=${parsed#*	}

case "$via" in claude|local_claude|cloud_claude|cloud_me) ;; *) exit 0 ;; esac
label=$(note_label "$rel")
[ "$label" = private ] && [ "${AIOS_INCLUDE_PRIVATE:-}" = 1 ] && exit 0

case "$via" in
  claude)       where="the full note goes to the model" ;;
  local_claude) where="a local model reads it and its answer goes to the model" ;;
  cloud_claude) where="a zero-retention cloud model reads it and its answer goes to the model" ;;
  cloud_me)     where="a zero-retention cloud model reads it; the answer is shown only to you" ;;
esac
case "$label" in
  private|secret) ask "Sensitive note ($label): $rel. Reader '$via': $where. Approve only if you chose this reader yourself." ;;
esac
exit 0
