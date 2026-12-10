#!/usr/bin/env bash
#
# uninstall.sh — take the AI OS out of an Obsidian vault.
#
# The reverse of install.sh, and nothing more. It:
#   1. Removes what install.sh wrote at the vault root, each entry only while it is
#      still the installer's version:
#        CLAUDE.md, AGENTS.md, .claudeignore  — only if identical to a version of the
#                                              template install.sh copied
#        .claude/skills, settings.json, agents, output-styles
#                                            — only if a symlink pointing into _AI/
#      and .claude/ itself, only if nothing else is left in it.
#   2. Moves _AI/ (the OS, with your me.md, maps, history and config) to the Trash.
#   3. Lists what it cannot remove: your private git remote, account connectors,
#      scheduled tasks, launchd agents, MCP servers registered for the vault, Obsidian
#      plugins.
#
# It never touches a note, and it never deletes: everything it removes goes to the
# Trash, from which it can be put back. A file you edited (a root CLAUDE.md with your
# own lines, a .claudeignore with your own folders) is kept, and the plan says why.
#
# Usage:
#   bash _AI/setup/uninstall.sh             show the plan; on a terminal, ask y/N
#   bash _AI/setup/uninstall.sh --dry-run   show the plan, change nothing, never ask
#   bash _AI/setup/uninstall.sh --yes       act without asking
#
# Without --yes it acts only after a "y" typed on the terminal (read from /dev/tty, as
# publish.sh does). With no terminal to ask, it prints the plan and stops.
#
# Environment:
#   AIOS_TRASH   a command that moves the paths it is given to a trash (default: the
#                system's; tests stub it). Same convention as vault-health.py tmp --trash.

set -uo pipefail

ASSUME_YES=0; DRY_RUN=0
for a in "$@"; do
  case "$a" in
    --yes|-y) ASSUME_YES=1 ;;
    --dry-run|-n) DRY_RUN=1 ;;
    -h|--help) sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "uninstall.sh: unknown option '$a' (try --help)" >&2; exit 2 ;;
  esac
done
[ "$DRY_RUN" -eq 1 ] && ASSUME_YES=0

# --- locate paths (as install.sh does) ---------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # _AI/setup
AI_DIR="$(dirname "$SCRIPT_DIR")"                            # _AI
VAULT_DIR="$(dirname "$AI_DIR")"                             # vault root
TPL="$AI_DIR/templates"

if [ "$(basename "$AI_DIR")" != "_AI" ]; then
  echo "! This directory is named '$(basename "$AI_DIR")', not _AI: it is not an installed" >&2
  echo "! AI OS, so there is nothing here for uninstall.sh to remove. Nothing changed." >&2
  exit 1
fi
if [ "$VAULT_DIR" = "$HOME" ] || [ "$VAULT_DIR" = "/" ]; then
  echo "! Refusing: the parent of _AI is '$VAULT_DIR', not a vault. Nothing changed." >&2
  exit 1
fi

# --- how to trash ------------------------------------------------------------
# Never rm: a vault-adjacent rm is the one mistake nothing recovers. If there is no
# Trash to move things to, the script says what to delete by hand and changes nothing.
TRASH_HOW=
if [ -n "${AIOS_TRASH:-}" ]; then TRASH_HOW=env
elif [ "$(uname -s)" = Darwin ]; then
  if [ -x /usr/bin/trash ]; then TRASH_HOW=trash
  elif command -v osascript >/dev/null 2>&1; then TRASH_HOW=finder
  elif [ -d "$HOME/.Trash" ]; then TRASH_HOW=mv
  fi
fi

trash_one () {  # $1 = path; moves it (a symlink: the link itself) to the Trash
  local p=$1
  case "$TRASH_HOW" in
    env)   "$AIOS_TRASH" "$p" ;;
    trash) /usr/bin/trash "$p" ;;   # moves a symlink itself, not its target
    finder)
      if [ -L "$p" ]; then trash_mv "$p"   # Finder's alias resolves links: never hand it one
      else osascript -e 'on run argv' \
             -e 'tell application "Finder" to delete (POSIX file (item 1 of argv) as alias)' \
             -e 'end run' "$p" >/dev/null
      fi ;;
    mv)    trash_mv "$p" ;;
    *)     return 1 ;;
  esac
}
trash_mv () {  # into ~/.Trash under a name that clashes with nothing there
  local base dest n=1
  base=$(basename "$1"); dest="$HOME/.Trash/$base"
  while [ -e "$dest" ] || [ -L "$dest" ]; do dest="$HOME/.Trash/$base $(date +%Y-%m-%d_%H.%M.%S) $n"; n=$((n + 1)); done
  mv "$1" "$dest"
}

# --- is a root file still the installer's? -----------------------------------
# Identical to the template as it is now, or to any committed version of it: an
# install from an older release wrote the template of that release.
matches_template () {  # $1 = file, $2 = template path relative to _AI
  local f=$1 t=$2 h path line
  [ -f "$AI_DIR/$t" ] && cmp -s "$f" "$AI_DIR/$t" && return 0
  [ -d "$AI_DIR/.git" ] || return 1
  h=
  while IFS= read -r line; do
    case "$line" in
      "commit "*) h=${line#commit } ;;
      "") ;;
      *) path=$line
         [ -n "$h" ] && git -C "$AI_DIR" show "$h:$path" 2>/dev/null | cmp -s - "$f" && return 0 ;;
    esac
  done < <(git -C "$AI_DIR" log --follow --name-only --format='commit %H' -- "$t" 2>/dev/null)
  return 1
}

# --- does a file name this vault? --------------------------------------------
# True if $1 contains this vault's path as a whole path: followed by '/', a quote, a
# space-paren, ')', ',' or the line's end. So ".../AIOS Test" is not found in
# ".../AIOS Test 2/...". A missing file names nothing.
names_this_vault () {
  local line rest
  [ -f "$1" ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do
    while [[ "$line" == *"$VAULT_DIR"* ]]; do
      rest=${line#*"$VAULT_DIR"}
      case "$rest" in ""|/*|\"*|\'*|\`*|" ("*|")"*|","*) return 0 ;; esac
      line=$rest
    done
  done < "$1"
  return 1
}

# --- build the plan ----------------------------------------------------------
REMOVE=()       # paths to trash, in order
REMOVE_WHY=()
KEEP=()         # "path — reason"

for pair in "CLAUDE.md:CLAUDE.root.template.md" "AGENTS.md:AGENTS.root.template.md" \
            ".claudeignore:claudeignore.template"; do
  name=${pair%%:*}; tpl="templates/${pair#*:}"; f="$VAULT_DIR/$name"
  if [ -L "$f" ]; then KEEP+=("$name — a symlink, not the file install.sh writes")
  elif [ ! -e "$f" ]; then :
  elif [ ! -f "$f" ]; then KEEP+=("$name — not a regular file")
  elif matches_template "$f" "$tpl"; then REMOVE+=("$f"); REMOVE_WHY+=("unchanged from the installer's template")
  else
    why="differs from the template install.sh wrote (your edits?)"
    if [ "$name" = .claudeignore ] && [ -f "$AI_DIR/$tpl" ]; then
      # The guided setup adds folders here itself ("folders never to read"), so name the
      # extra lines: the user can tell their own from the setup's.
      extra=$(grep -vxF -f "$AI_DIR/$tpl" "$f" | grep -v '^[[:space:]]*$' | head -5 | paste -sd ',' - | sed 's/,/, /g')
      [ -n "$extra" ] && why="has lines the template lacks: $extra (your edits, or folders the guided setup excluded)"
    fi
    KEEP+=("$name — $why; delete it by hand if you want it gone")
  fi
done

CLAUDE_DIR="$VAULT_DIR/.claude"
LINKS_REMOVED=()
for l in skills settings.json agents output-styles; do
  p="$CLAUDE_DIR/$l"
  if [ -L "$p" ]; then
    tgt=$(readlink "$p")
    case "$tgt" in
      ../_AI/*|"$AI_DIR"/*) REMOVE+=("$p"); REMOVE_WHY+=("symlink -> $tgt"); LINKS_REMOVED+=("$l") ;;
      *) KEEP+=(".claude/$l — a symlink to '$tgt', not into _AI/") ;;
    esac
  elif [ -e "$p" ]; then
    KEEP+=(".claude/$l — a real file or folder, not the installer's symlink")
  fi
done

# .claude/ goes only if it would be empty: it may hold your own settings.local.json,
# commands or session data, which are not the installer's to take.
RMDIR_CLAUDE=0
if [ -d "$CLAUDE_DIR" ] && [ ! -L "$CLAUDE_DIR" ]; then
  others=()
  while IFS= read -r e; do
    skip=0; for l in "${LINKS_REMOVED[@]+"${LINKS_REMOVED[@]}"}"; do [ "$e" = "$l" ] && skip=1; done
    [ "$skip" -eq 0 ] && others+=("$e")
  done < <(ls -A "$CLAUDE_DIR")
  if [ "${#others[@]}" -eq 0 ]; then RMDIR_CLAUDE=1
  else KEEP+=(".claude/ — also holds things install.sh did not put there: ${others[*]}")
  fi
fi

# --- leftovers it cannot remove ----------------------------------------------
leftovers () {
  echo "Not removed by this script (outside the vault, or not the installer's):"
  local origin

  origin=$(git -C "$AI_DIR" remote get-url origin 2>/dev/null || true)
  if [ -n "$origin" ]; then
    echo "  • your private copy of _AI on the remote 'origin': $origin"
    echo "      It keeps me.md, maps and history. Delete the repository there if you want it gone."
  fi

  echo "  • connectors on your Claude account (Gmail, Calendar and the like) stay connected."
  if ls "$AI_DIR"/integrations/*.md >/dev/null 2>&1; then
    printf '      Configured here: '
    for i in "$AI_DIR"/integrations/*.md; do printf '%s ' "$(basename "$i" .md)"; done; echo
  fi
  echo "      Remove the ones you no longer want at claude.ai → Settings → Connectors."

  # A task's live copy is machine-wide (~/.claude/scheduled-tasks/<id>/SKILL.md) and
  # carries the vault path it was set up for ({{VAULT}} filled in). List only the ones
  # that name this vault: another vault on the same Mac has tasks with the same ids.
  local tasks=()
  for t in "$AI_DIR"/setup/scheduled-tasks/*.md; do
    [ -f "$t" ] || continue
    id=$(sed -n 's/^id:[[:space:]]*//p' "$t" | head -1)
    [ -n "$id" ] && names_this_vault "$HOME/.claude/scheduled-tasks/$id/SKILL.md" && tasks+=("$id")
  done
  if [ "${#tasks[@]}" -gt 0 ]; then
    echo "  • scheduled tasks in the Claude desktop app: ${tasks[*]}"
    echo "      They would run against a vault without the OS. Delete each in the app's"
    echo "      Scheduled list (the live copies sit in ~/.claude/scheduled-tasks/)."
  fi

  # launchd agents (the Telegram inbox, templates/launchd/) are machine-wide and run a
  # script inside this _AI. With KeepAlive, an agent whose script went to the Trash
  # restarts every 30 s and fails. install.sh never loads one, so this only names them.
  local agents=() a
  for a in "$HOME"/Library/LaunchAgents/*.plist; do
    [ -f "$a" ] && grep -Fq "$AI_DIR/" "$a" && agents+=("$a")
  done
  for a in "${agents[@]+"${agents[@]}"}"; do
    echo "  • launchd agent running a script in this _AI: ${a#"$HOME"/}"
    echo "      Stop it first: launchctl bootout gui/\$(id -u)/$(basename "$a" .plist)"
    echo "      then move the file to the Trash."
  done

  local cj="$HOME/.claude.json" jq_bin=
  for _j in /usr/bin/jq /opt/homebrew/bin/jq /usr/local/bin/jq; do [ -x "$_j" ] && { jq_bin=$_j; break; }; done
  if [ -f "$cj" ] && [ -n "$jq_bin" ]; then
    # User-scope servers (top level) and local-scope ones (per project) whose command
    # line names this _AI, e.g. the vault search server (tools/vault-mcp/server.py).
    local found
    found=$("$jq_bin" -r --arg ai "$AI_DIR/" --arg v "$VAULT_DIR" '
      ( .mcpServers // {} | to_entries[] | select(.value | tostring | contains($ai))
        | "user\t\(.key)" ),
      ( .projects // {} | to_entries[] | .key as $p | (.value.mcpServers // {}) | to_entries[]
        | select((.value | tostring | contains($ai)) or $p == $v) | "local\t\(.key)\t\($p)" )
    ' "$cj" 2>/dev/null || true)
    if [ -n "$found" ]; then
      echo "  • MCP servers registered for this vault (in ~/.claude.json):"
      while IFS=$'\t' read -r scope name proj; do
        if [ "$scope" = user ]; then
          echo "      $name — remove with: claude mcp remove $name --scope user"
        else
          echo "      $name (for $proj) — remove from that folder with: claude mcp remove $name --scope local"
        fi
      done <<< "$found"
    else
      echo "  • MCP servers: none in ~/.claude.json run anything from this _AI/."
    fi
  else
    echo "  • MCP servers: check 'claude mcp list' for any that point into _AI/ (the vault"
    echo "      search server runs _AI/tools/vault-mcp/server.py) and remove them with"
    echo "      'claude mcp remove <name> --scope user'."
  fi
  [ -e "$VAULT_DIR/.mcp.json" ] && echo "  • .mcp.json at the vault root (project-scope MCP servers) is yours: kept."

  # The Keychain is machine-wide too: name a key only if this vault's search is set up to
  # use it (a cloud model with @eu / @zdr in config/vault-mcp.local), and say it may be shared.
  local cloud
  cloud=$(sed -n 's/^[[:space:]]*cloud_models[[:space:]]*=//p' "$AI_DIR/config/vault-mcp.local" 2>/dev/null | head -1)
  if [ -n "$cloud" ] && [ "$(uname -s)" = Darwin ] && command -v security >/dev/null 2>&1; then
    for h in eu zdr; do
      k="openrouter-vault-$h"
      case "$cloud" in *"@$h"*) ;; *) continue ;; esac
      security find-generic-password -s "$k" >/dev/null 2>&1 || continue
      echo "  • Keychain item '$k' (the vault search's cloud key). Any other vault on this Mac"
      echo "      with cloud search uses it too: delete it in Keychain Access only if none does."
    done
  fi

  local plugs=()
  for p in obsidian-tasks-plugin periodic-notes templater-obsidian obsidian-local-rest-api; do
    [ -d "$VAULT_DIR/.obsidian/plugins/$p" ] && plugs+=("$p")
  done
  if [ "${#plugs[@]}" -gt 0 ]; then
    echo "  • Obsidian plugins the guided setup may have installed: ${plugs[*]}"
    echo "      They may be yours from before. Remove any you don't want in Obsidian →"
    echo "      Settings → Community plugins."
  fi
  echo "  • notes the OS wrote for you (weekly notes, digests, a Start here note) are notes: kept."
}

# --- print the plan ----------------------------------------------------------
echo "AI OS uninstall"
echo "  vault : $VAULT_DIR"
echo "  _AI   : $AI_DIR"
echo
echo "Will move to the Trash:"
for i in "${!REMOVE[@]}"; do
  echo "  - ${REMOVE[$i]#"$VAULT_DIR"/}  (${REMOVE_WHY[$i]})"
done
[ "$RMDIR_CLAUDE" -eq 1 ] && echo "  - .claude/  (empty once the links are gone)"
echo "  - _AI/  (the OS, with your me.md, maps/, history/, integrations/ and config/)"
if [ -d "$AI_DIR/.git" ]; then
  dirty=$(git -C "$AI_DIR" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
  [ "${dirty:-0}" -gt 0 ] && echo "      it has $dirty uncommitted change(s): they go to the Trash with it."
fi
echo
echo "Stays:"
for k in "${KEEP[@]+"${KEEP[@]}"}"; do echo "  - $k"; done
echo "  - every note and folder in the vault besides the above (nothing else is touched)"
echo
leftovers
echo

# --- confirm -----------------------------------------------------------------
if [ "$DRY_RUN" -eq 1 ]; then
  echo "Dry run: nothing changed. Run with --yes to do the above."; exit 0
fi
if [ "$ASSUME_YES" -ne 1 ]; then
  # Ask only when a person is watching: stdout on a terminal and /dev/tty openable.
  if [ -t 1 ] && ( : </dev/tty ) 2>/dev/null; then
    printf 'Move the above to the Trash? [y/N] '
    read -r reply </dev/tty
    case "$reply" in
      [yY]|[yY][eE][sS]) ;;
      *) echo "Nothing changed."; exit 0 ;;
    esac
  else
    echo "Dry run: nothing changed. Run with --yes to do the above."; exit 0
  fi
fi

if [ -z "$TRASH_HOW" ]; then
  echo "! No Trash on this system that this script can use, and it never deletes outright." >&2
  echo "! Nothing changed. To uninstall, delete these by hand:" >&2
  for p in "${REMOVE[@]+"${REMOVE[@]}"}"; do echo "!   $p" >&2; done
  [ "$RMDIR_CLAUDE" -eq 1 ] && echo "!   $CLAUDE_DIR  (empty)" >&2
  echo "!   $AI_DIR" >&2
  exit 1
fi

# --- act ---------------------------------------------------------------------
# Root glue first, _AI last: if anything fails, the OS is still in place to retry from.
for p in "${REMOVE[@]+"${REMOVE[@]}"}"; do
  if trash_one "$p"; then echo "• moved to the Trash: ${p#"$VAULT_DIR"/}"
  else echo "! could not move $p to the Trash; stopped, _AI/ left in place. Nothing was deleted." >&2; exit 1
  fi
done
if [ "$RMDIR_CLAUDE" -eq 1 ]; then
  rmdir "$CLAUDE_DIR" 2>/dev/null && echo "• removed the empty .claude/" \
    || echo "• .claude/ not empty any more — left in place"
fi
if trash_one "$AI_DIR"; then
  echo "• moved to the Trash: _AI/"
else
  echo "! could not move _AI/ to the Trash. Nothing was deleted; move it by hand: $AI_DIR" >&2
  exit 1
fi
echo
echo "Done. The AI OS is out of this vault; your notes are as they were."
echo "Put anything back from the Trash until you empty it. Restart Claude if it is open here."
