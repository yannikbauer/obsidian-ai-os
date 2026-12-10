#!/bin/sh
# Tests for setup/uninstall.sh, standalone: run with `sh tests/uninstall.sh` from _AI/.
# Exit non-zero on any FAIL; same ok/FAIL output style as tests/run.sh.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FAIL=0

# --- uninstall: removes only the installer's glue, trashes _AI, never a note ------------
# The dry run must change nothing; --yes must take exactly what install.sh made (each
# entry only while still the installer's version) and move _AI to the Trash. Trash is
# stubbed with AIOS_TRASH, the convention of vault-health.py tmp --trash; HOME is a temp
# folder so the leftover scan reads a fixture ~/.claude.json, not this machine's.
echo "== uninstall"
UNT=$(mktemp -d)
(
  F=0; uok() { echo "  ok   uninstall: $1"; }; ufail() { echo "  FAIL uninstall: $1" >&2; F=1; }
  mkvault () {  # $1 = vault dir: a copy of the OS, installed the normal way, plus notes
    mkdir -p "$1/_AI" "$1/Notes" "$1/.obsidian/plugins/templater-obsidian"
    cp -R "$ROOT/CLAUDE.md" "$ROOT/templates" "$ROOT/setup" "$ROOT/.claude" "$1/_AI/"
    printf 'my note\n' > "$1/Notes/n.md"; printf '{}\n' > "$1/.obsidian/app.json"
    bash "$1/_AI/setup/install.sh" >/dev/null 2>&1
  }
  snap () { ( cd "$1" && find . -print | LC_ALL=C sort && find . -type f -exec cksum {} + | LC_ALL=C sort ); }
  mkdir -p "$UNT/trash" "$UNT/home/.claude/scheduled-tasks/vault-health-weekly" "$UNT/home/.claude/scheduled-tasks/daily-log-checkin"
  cat > "$UNT/trash.sh" <<'TRSH'
#!/bin/sh
for p in "$@"; do n=1; while [ -e "$TRASH_DIR/$(basename "$p").$n" ]; do n=$((n+1)); done; mv "$p" "$TRASH_DIR/$(basename "$p").$n"; done
TRSH
  chmod +x "$UNT/trash.sh"
  un () { env HOME="$UNT/home" AIOS_TRASH="$UNT/trash.sh" TRASH_DIR="$UNT/trash" bash "$V/_AI/setup/uninstall.sh" "$@" 2>&1; }

  V="$UNT/a"; mkvault "$V"
  [ -L "$V/.claude/skills" ] && [ -f "$V/AGENTS.md" ] || ufail "fixture: install.sh did not run"
  printf '{"mcpServers":{"vault":{"type":"stdio","command":"uv","args":["run","%s/_AI/tools/vault-mcp/server.py"]},"other":{"command":"x"}}}\n' "$V" > "$UNT/home/.claude.json"
  # Scheduled tasks are machine-wide: one set up for this vault, one with the same kind of
  # id for another vault whose path starts with this one's ("a 2").
  printf 'Working directory: %s/_AI\n' "$V" > "$UNT/home/.claude/scheduled-tasks/vault-health-weekly/SKILL.md"
  printf 'Work in the vault at "%s 2".\n' "$V" > "$UNT/home/.claude/scheduled-tasks/daily-log-checkin/SKILL.md"
  # launchd agents are machine-wide too: one runs this _AI's inbox, one another vault's.
  mkdir -p "$UNT/home/Library/LaunchAgents"
  sed -e "s|__AI_DIR__|$V/_AI|g" -e "s|__HOME__|$UNT/home|g" "$ROOT/templates/launchd/telegram-inbox.plist" \
    > "$UNT/home/Library/LaunchAgents/aios.telegram-inbox.plist"
  printf '<string>%s 2/_AI/tools/x.py</string>\n' "$V" > "$UNT/home/Library/LaunchAgents/other.vault.plist"
  mkdir -p "$V/_AI/config"   # a search without cloud models: no Keychain key is this vault's
  printf 'cloud_models =\n' > "$V/_AI/config/vault-mcp.local"
  printf '{"permissions":{"deny":[]}}\n' > "$V/.claude/settings.local.json"   # the user's own
  printf '\n# my own line\n' >> "$V/CLAUDE.md"                                # user-modified stub
  printf 'Private stuff/\n' >> "$V/.claudeignore"                            # a folder the setup excluded

  before=$(snap "$V")
  out=$(un --dry-run)
  [ "$(snap "$V")" = "$before" ] && [ -z "$(ls "$UNT/trash")" ] && uok "--dry-run changes nothing" || ufail "dry run changed the vault"
  case "$out" in *"AGENTS.md"*"_AI/"*"Stays:"*"CLAUDE.md — differs"*) uok "the plan names what goes and what stays, and why" ;;
    *) ufail "plan: $out" ;; esac
  case "$out" in *"claude mcp remove vault --scope user"*) uok "names the vault's MCP server and how to remove it" ;; *) ufail "MCP leftover missing" ;; esac
  case "$out" in *"claude mcp remove other"*) ufail "named an MCP server that is not the vault's" ;; *) uok "leaves unrelated MCP servers out" ;; esac
  case "$out" in *"scheduled tasks"*"vault-health-weekly"*) uok "names a scheduled task set up for this vault" ;; *) ufail "scheduled task leftover missing" ;; esac
  case "$out" in *"daily-log-checkin"*) ufail "named another vault's scheduled task" ;; *) uok "leaves another vault's scheduled tasks out" ;; esac
  case "$out" in *"launchd agent"*"aios.telegram-inbox.plist"*"launchctl bootout gui/"*"aios.telegram-inbox"*) uok "names this _AI's launchd agent and how to stop it" ;; *) ufail "launchd agent leftover missing" ;; esac
  case "$out" in *"other.vault.plist"*) ufail "named another vault's launchd agent" ;; *) uok "leaves another vault's launchd agents out" ;; esac
  case "$out" in *"Keychain"*) ufail "named a Keychain item though this vault's search uses no cloud model" ;; *) uok "no Keychain item without a cloud model here" ;; esac
  case "$out" in *".claudeignore — has lines the template lacks: Private stuff/"*) uok "names the extra .claudeignore lines it keeps" ;; *) ufail ".claudeignore extra lines not named" ;; esac
  case "$out" in *"templater-obsidian"*) uok "names an Obsidian plugin setup may have installed" ;; *) ufail "plugin leftover missing" ;; esac
  un >/dev/null
  [ "$(snap "$V")" = "$before" ] && uok "with no terminal to ask, the default changes nothing" || ufail "default run without --yes changed the vault"

  cp "$V/_AI/templates/claudeignore.template" "$V/.claudeignore"   # back to the installer's
  un --yes >/dev/null
  for e in AGENTS.md .claudeignore .claude/skills .claude/settings.json .claude/agents .claude/output-styles _AI; do
    { [ -e "$V/$e" ] || [ -L "$V/$e" ]; } && ufail "--yes left $e"
  done
  [ -f "$UNT/trash/_AI.1/me.md" ] && [ -f "$UNT/trash/AGENTS.md.1" ] && uok "--yes moves the installer's entries and _AI to the Trash" || ufail "trash: $(ls "$UNT/trash")"
  grep -q '# my own line' "$V/CLAUDE.md" && uok "a user-modified root CLAUDE.md is kept" || ufail "modified CLAUDE.md removed"
  [ -f "$V/.claude/settings.local.json" ] && uok ".claude/ with the user's own file in it is kept" || ufail ".claude/settings.local.json gone"
  [ "$(cat "$V/Notes/n.md")" = "my note" ] && [ -f "$V/.obsidian/app.json" ] && [ -d "$V/.obsidian/plugins/templater-obsidian" ] \
    && uok "notes and .obsidian are untouched" || ufail "a note or .obsidian changed"

  # An older release's stub (any committed template version) still counts as the installer's;
  # a symlink pointing elsewhere does not; an emptied .claude/ goes.
  V="$UNT/b"; mkvault "$V"; rm -f "$UNT/home/.claude.json"
  ( cd "$V/_AI" && git add templates/CLAUDE.root.template.md >/dev/null \
      && git -c user.name=t -c user.email=t@t commit -qm old >/dev/null \
      && printf '\nnew line\n' >> templates/CLAUDE.root.template.md \
      && git add templates/CLAUDE.root.template.md && git -c user.name=t -c user.email=t@t commit -qm new >/dev/null )
  rm "$V/.claude/agents"; ln -s /elsewhere "$V/.claude/agents"
  out=$(un --yes)
  [ ! -e "$V/CLAUDE.md" ] && uok "a stub from an older template version is removed" || ufail "old-version stub kept: $out"
  [ -L "$V/.claude/agents" ] && [ ! -e "$V/.claude/skills" ] && uok "a symlink not into _AI/ is kept" || ufail "foreign symlink handled wrongly"
  V="$UNT/c"; mkvault "$V"
  un --yes >/dev/null
  [ ! -e "$V/.claude" ] && [ ! -e "$V/_AI" ] && [ -f "$V/Notes/n.md" ] && uok "an emptied .claude/ is removed" || ufail ".claude/ left: $(ls -A "$V/.claude" 2>&1)"
  exit $F
) || FAIL=1
rm -rf "$UNT"

exit $FAIL
