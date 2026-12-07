#!/usr/bin/env bash
#
# e2e-install.sh — install the OS the way a newcomer would, into a throwaway vault, and
# check every point where the first outside install test went wrong (2026-12-04).
#
# Stage A (free, a few seconds): export this repo exactly as it would be published, clone
# that into a fresh vault as `_AI`, point origin at the public repo's URL the way a real
# clone has it, run install.sh, and check what the newcomer's first session will meet.
#
# Stage B (--claude; uses your Claude plan, a few minutes of a session): run the first
# minutes of the guided setup headless, with a made-up persona's answers, and check that
# the offer appears, the profile gets written and the progress file advances. Needs a
# Claude Code login in the config dir you pass (log in once interactively with
# CLAUDE_CONFIG_DIR=<dir> claude). That dir keeps the test away from your own settings,
# connectors and history.
#
# Nothing here touches your vault: everything lives under one temp dir, printed at the
# end and removed unless --keep.
#
# Usage:
#   tests/e2e-install.sh                          stage A on an empty vault
#   tests/e2e-install.sh --vault-zip FILE.zip     start from a template vault (e.g. kepano)
#   tests/e2e-install.sh --claude DIR             also stage B, with CLAUDE_CONFIG_DIR=DIR
#   tests/e2e-install.sh --keep                   keep the temp dir for a look
#
# Exit 0 when every checkpoint passes, 1 otherwise.

set -u
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ZIP='' CFG='' KEEP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --vault-zip) ZIP=$2; shift 2 ;;
    --claude)    CFG=$2; shift 2 ;;
    --keep)      KEEP=1; shift ;;
    *) echo "unknown option: $1" >&2; exit 64 ;;
  esac
done

FAIL=0
ok()   { echo "  ok   $1"; }
bad()  { echo "  FAIL $1" >&2; FAIL=1; }
check(){ if eval "$2"; then ok "$1"; else bad "$1"; fi; }

# A space in the path on purpose: the user's own vault had one, and it hid a test bug.
WORK=$(mktemp -d "${TMPDIR:-/tmp}/aios-e2e.XXXXXX")
VAULT="$WORK/Test Vault"
mkdir -p "$VAULT"
cleanup() { [ "$KEEP" = 1 ] && echo "kept: $WORK" || rm -rf "$WORK"; }
trap cleanup EXIT

# Isolated git: no identity, no global hooks, like a newcomer's machine.
export GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1
: > "$GIT_CONFIG_GLOBAL"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

echo "== stage A: install"
if [ -n "$ZIP" ]; then
  mkdir "$WORK/zip" && unzip -q "$ZIP" -d "$WORK/zip" || { bad "unzip $ZIP"; exit 1; }
  # A template zip holds one top folder; its contents become the vault.
  top=$(find "$WORK/zip" -mindepth 1 -maxdepth 1 -type d | head -1)
  cp -R "${top:-$WORK/zip}/." "$VAULT/"
fi
bash "$SRC/setup/export.sh" "$WORK/export" > "$WORK/export.log" 2>&1 \
  && ok "export (leak check passed)" || { bad "export failed: see $WORK/export.log"; KEEP=1; exit 1; }
git clone -q "$WORK/export" "$VAULT/_AI"
git -C "$VAULT/_AI" remote set-url origin "https://github.com/example/obsidian-ai-os.git"
# install.sh must not reach the network; the fake URL above would fail a fetch anyway.
(cd "$VAULT" && bash _AI/setup/install.sh) > "$WORK/install.log" 2>&1
rc=$?
AI="$VAULT/_AI"
check "install.sh exits 0" '[ "$rc" -eq 0 ]'
check "install.sh ends with its self-check passing" 'grep -q "all checks passed" "$WORK/install.log"'
check "install names the two files the user fills (me.md, vault map), quiet on the rest" \
  '[ "$(grep -c "guided setup fills this in" "$WORK/install.log")" -eq 2 ] && ! grep -q "fill it in)" "$WORK/install.log"'
check "public repo became a fetch-only upstream, no origin left" \
  '! git -C "$AI" remote get-url origin >/dev/null 2>&1 && git -C "$AI" remote get-url --push upstream | grep -q DISABLED'
check "guided setup scheduled: every step pending" \
  '[ "$(grep -c "=pending$" "$AI/config/onboarding.local")" -eq 8 ]'
check "no read-only zone active on a fresh install" \
  '! grep -qv "^#\|^$" "$AI/config/readonly-zones.local"'
check "vault-health findings stay out of weekly planning" \
  'grep -q "^weekly_review = off$" "$AI/config/vault-health.local"'
check "hooks are executable" '[ -z "$(find "$AI/.claude/hooks" -name "*.sh" ! -perm -u+x)" ]'
check "root stub and symlinks in place" \
  '[ -f "$VAULT/CLAUDE.md" ] && [ -L "$VAULT/.claude/skills" ] && [ -L "$VAULT/.claude/settings.json" ]'

SS='{"hook_event_name":"SessionStart","source":"startup","session_id":"e2e"}'
offer=$(printf '%s' "$SS" | CLAUDE_PROJECT_DIR="$VAULT" "$AI/.claude/hooks/offer-onboarding.sh" 2>/dev/null)
check "first session is offered the guided setup" 'printf "%s" "$offer" | grep -q "guided setup"'
nudge=$(printf '%s' "$SS" | CLAUDE_PROJECT_DIR="$VAULT" "$AI/.claude/hooks/nudge-daily-log.sh" 2>/dev/null)
check "daily-log nudge silent on a fresh install" '[ -z "$nudge" ]'
check "the suite passes inside the installed copy" \
  '(cd "$AI" && bash tests/run.sh > "$WORK/suite.log" 2>&1)'

if [ -n "$CFG" ]; then
  echo "== stage B: guided setup, headless (uses your Claude plan)"
  # Edits are allowed inside the vault; Bash is limited to looking around. Anything a hook
  # would ask about is refused in headless mode, which is the safe failure.
  turn() { # turn <prompt> [--continue]
    (cd "$VAULT" && env CLAUDE_CONFIG_DIR="$CFG" ENABLE_CLAUDEAI_MCP_SERVERS=false \
      claude -p "$1" ${2:-} --permission-mode acceptEdits \
        --allowedTools "Read" "Glob" "Grep" "Write" "Edit" "Skill" \
          "Bash(ls:*)" "Bash(cat:*)" "Bash(head:*)" "Bash(find:*)" "Bash(grep:*)" "Bash(date:*)" \
        2>>"$WORK/claude.err")
  }
  r1=$(turn "Hi! I just installed this.")
  printf '%s\n\n' "$r1" > "$WORK/transcript.txt"
  check "B1 the first reply offers the guided setup" 'printf "%s" "$r1" | grep -qi "setup"'
  r2=$(turn "Yes, let's start the guided setup. About me: I'm Alex Muster, a teacher in Zurich. German native, good English; talk to me in English. Timezone Europe/Zurich. I want help planning my weeks and keeping notes tidy." --continue)
  printf '%s\n\n' "$r2" >> "$WORK/transcript.txt"
  r3=$(turn "Looks good, yes, write it. Then stop there for today." --continue)
  printf '%s\n\n' "$r3" >> "$WORK/transcript.txt"
  check "B2 the profile was written from the answers" \
    'grep -q "Alex" "$AI/me.md" && ! grep -Fq "<YOUR NAME>" "$AI/me.md"'
  # about-you may rightly stay pending: the skill keeps a step open while parts of the
  # profile are still empty (first run, 2026-12-07), so only welcome is checked.
  check "B3 progress saved: welcome done, the rest resumable" \
    'grep -q "^welcome=done$" "$AI/config/onboarding.local"'
  check "B4 nothing written outside the vault's _AI/ and its notes" \
    '[ -z "$(find "$WORK" -newer "$WORK/install.log" -type f ! -path "$VAULT/*" ! -name "*.err" ! -name transcript.txt ! -name suite.log)" ]'
  echo "  (transcript: $WORK/transcript.txt — use --keep to read it)"
fi

[ "$FAIL" = 0 ] && echo "all checkpoints passed." || { echo "some checkpoints failed." >&2; KEEP=1; }
exit $FAIL
