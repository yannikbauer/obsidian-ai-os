#!/usr/bin/env bash
#
# install.sh — set up the AI OS in an Obsidian vault.
#
# Idempotent. Run from anywhere; it locates itself. It:
#   0. Checks for git and jq first, and offers to install what is missing (asks y/N
#      in a terminal; without one it prints the commands and exits 4, untouched)
#   1. Creates the vault-root CLAUDE.md stub (imports the _AI framework)
#   2. Creates the vault-root .claudeignore
#   3. Creates (or repoints) the .claude/ symlinks into _AI/.claude/
#   4. Scaffolds missing personal files from templates/ (never overwrites):
#      me.md, maps/, history/, docs/, tmp/, and the .local config files
#      (leak-patterns, leak-allow, readonly-zones, publish), plus an empty
#      integrations/ for the setup skill to fill; on a fresh install, the
#      guided-setup progress file
#   5. Initializes the _AI/ git repo if needed; if it was cloned from the public
#      OS repo, renames that remote to `upstream` and makes it fetch-only
#   6. Verifies its own output and fails loudly if the install is broken
#
# Safe to re-run: existing files are left untouched.
#
# This script infers the vault from its own location: it must live at
# <vault>/_AI/setup/install.sh. Running it from a clone that is not named
# _AI, or not inside a vault, is refused rather than half-completed.

set -euo pipefail

# --- locate paths -----------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # _AI/setup
AI_DIR="$(dirname "$SCRIPT_DIR")"                            # _AI
VAULT_DIR="$(dirname "$AI_DIR")"                             # vault root
TPL="$AI_DIR/templates"

# --- 0. preflight: refuse to install into the wrong place --------------------
# The root stub's @-imports and the skills symlink both hardcode the name _AI.
# If this directory is called anything else, every path written below is wrong,
# so abort before touching the filesystem rather than leaving broken links.
if [ "$(basename "$AI_DIR")" != "_AI" ]; then
  cat >&2 <<MSG
! This directory is named '$(basename "$AI_DIR")', but the AI OS must live at
!   <your-obsidian-vault>/_AI
!
! The framework hardcodes that name: the vault-root CLAUDE.md stub imports
! @_AI/CLAUDE.md, and .claude/skills symlinks to ../_AI/.claude/skills. Installing from
! a differently-named directory produces a broken symlink and a stub pointing at
! files that do not exist.
!
! Fix: move (or clone) this directory into your vault under the name _AI, then
! re-run:
!     mv "$AI_DIR" "/path/to/your/vault/_AI"
!     bash "/path/to/your/vault/_AI/setup/install.sh"
MSG
  exit 1
fi

# Guard against installing into HOME or / — the usual result of running the
# script from wherever a clone happened to land.
if [ "$VAULT_DIR" = "$HOME" ] || [ "$VAULT_DIR" = "/" ]; then
  echo "! Refusing to install: the parent of _AI is '$VAULT_DIR'." >&2
  echo "! That is your home (or root), not an Obsidian vault. Move _AI into a vault first." >&2
  exit 1
fi

echo "AI OS install"
echo "  vault : $VAULT_DIR"
echo "  _AI   : $AI_DIR"
if [ ! -d "$VAULT_DIR/.obsidian" ]; then
  echo "  note  : no .obsidian/ here — proceeding, but check this is really your vault"
fi
echo

# --- 0b. prerequisites: git and jq --------------------------------------------
# Checked BEFORE anything is written, so a missing tool stops the install cleanly
# instead of leaving half a setup behind. git versions _AI/; jq is what the safety
# checks (hooks) read their input with, and they switch themselves off without it.
#
# With a terminal attached, the installer offers to install what is missing and asks
# y/N. Without one (an AI assistant running this script, a CI job), it prints the exact
# commands and stops, so the assistant asks the person first. It never runs the
# Homebrew installer itself: that one asks for the Mac password and belongs to the user.
#
# jq and brew are looked up from fixed paths, never $PATH, like every other jq lookup
# in the OS. AIOS_JQ_CANDIDATES / AIOS_BREW_CANDIDATES replace those lists for the test
# suite only; AIOS_UNATTENDED=1 forces the no-terminal path, as it does for the hooks.
# (Written as the OS's one jq lookup loop, so the suite's hard-coded-jq lint recognises it.)
JQ_CANDIDATES=; for _j in /usr/bin/jq /opt/homebrew/bin/jq /usr/local/bin/jq; do JQ_CANDIDATES="$JQ_CANDIDATES $_j"; done
JQ_CANDIDATES="${AIOS_JQ_CANDIDATES-$JQ_CANDIDATES}"
BREW_CANDIDATES="${AIOS_BREW_CANDIDATES-/opt/homebrew/bin/brew /usr/local/bin/brew}"
HOMEBREW_INSTALL='/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'

find_first () { for _c in $1; do [ -x "$_c" ] && { echo "$_c"; return 0; }; done; return 1; }

# On a Mac, /usr/bin/git always exists, but until Apple's Command Line Tools are
# installed it is only a placeholder that pops up an install window when run. So it
# counts as missing unless xcode-select knows where the tools are; a git from somewhere
# else (Homebrew) is tried directly.
git_works () {
  local g; g=$(command -v git 2>/dev/null) || return 1
  if [ "$OS" = Darwin ] && [ "$g" -ef /usr/bin/git ]; then
    xcode-select -p >/dev/null 2>&1 || return 1
  fi
  "$g" --version >/dev/null 2>&1
}

has_tty () {
  [ "${AIOS_UNATTENDED:-}" = 1 ] && return 1
  # Open /dev/tty to test it (as publish.sh does): `-t 0` passes in places where the
  # read below would then fail.
  ( : </dev/tty ) 2>/dev/null
}

ask_yn () {  # $1 = question; true only on an explicit y/yes
  local reply
  printf '%s [y/N] ' "$1"
  read -r reply </dev/tty || return 1
  case "$reply" in y|Y|yes|Yes|YES) return 0 ;; esac
  return 1
}

OS=$(uname -s 2>/dev/null || echo unknown)
MISSING_GIT=0; MISSING_JQ=0
git_works || MISSING_GIT=1
find_first "$JQ_CANDIDATES" >/dev/null || MISSING_JQ=1
BREW=$(find_first "$BREW_CANDIDATES" || true)
# Where Homebrew lands once installed: Apple silicon and Intel Macs differ, and a fresh
# Homebrew is not on PATH yet, so the follow-up command names it by its full path.
if [ "$(uname -m 2>/dev/null)" = arm64 ]; then NEW_BREW=/opt/homebrew/bin/brew; else NEW_BREW=/usr/local/bin/brew; fi

if [ "$MISSING_GIT" -eq 1 ] || [ "$MISSING_JQ" -eq 1 ]; then
  echo "Before installing, this needs some tools your computer doesn't have yet:"
  [ "$MISSING_GIT" -eq 0 ] || echo "  - git: keeps a history of every change to the AI OS, so nothing is lost"
  [ "$MISSING_JQ"  -eq 0 ] || echo "  - jq: lets the safety checks read what Claude is about to do"
  echo

  if has_tty; then
    # --- interactive: offer, ask, run on y -----------------------------------
    if [ "$MISSING_GIT" -eq 1 ]; then
      if [ "$OS" = Darwin ]; then
        echo "git comes with Apple's free Command Line Tools. Installing them opens a window"
        echo "from Apple: click Install there, wait until it finishes (a few minutes), then"
        echo "run this installer again."
        if ask_yn "Open Apple's installer now?"; then
          xcode-select --install || true
          echo
          echo "When Apple's installer has finished, run this installer again:"
        else
          echo
          echo "Nothing was installed. To do it yourself, run:"
          echo "    xcode-select --install"
          echo "then run this installer again:"
        fi
        echo "    bash \"$SCRIPT_DIR/install.sh\""
      else
        echo "Install git with your system's package manager (for example: sudo apt install git),"
        echo "then run this installer again."
      fi
      # jq comes after git: Homebrew itself needs Apple's tools, so it waits for the re-run.
      exit 4
    fi
    if [ "$MISSING_JQ" -eq 1 ]; then
      if [ -n "$BREW" ]; then
        if ask_yn "Install jq now with Homebrew ($BREW install jq)?"; then
          "$BREW" install jq || { echo "! Installing jq did not work — see the messages above." >&2; exit 4; }
          if ! find_first "$JQ_CANDIDATES" >/dev/null; then
            echo "! jq still isn't where the safety checks look for it ($JQ_CANDIDATES)." >&2
            exit 4
          fi
          echo "• jq installed"
          echo
        else
          echo
          echo "Nothing was installed. To do it yourself, run:"
          echo "    $BREW install jq"
          echo "then run this installer again."
          exit 4
        fi
      elif [ "$OS" != Darwin ]; then
        echo "Install jq with your system's package manager (for example: sudo apt install jq),"
        echo "then run this installer again:"
        echo "    bash \"$SCRIPT_DIR/install.sh\""
        exit 4
      else
        echo "jq is easiest to get with Homebrew, the usual tool for installing programs on a Mac."
        echo "This installer won't install Homebrew for you: its installer asks for your Mac"
        echo "password (the one you log in with; nothing shows while you type it), so run it"
        echo "yourself. Paste these into Terminal, one at a time:"
        echo
        echo "    $HOMEBREW_INSTALL"
        echo "    $NEW_BREW install jq"
        echo
        echo "Then run this installer again:"
        echo "    bash \"$SCRIPT_DIR/install.sh\""
        exit 4
      fi
    fi
  else
    # --- no terminal: print the commands and stop ----------------------------
    echo "To install them, run these in Terminal:"
    if [ "$MISSING_GIT" -eq 1 ]; then
      if [ "$OS" = Darwin ]; then
        echo "    xcode-select --install"
        echo "      (opens Apple's installer window: click Install, wait until it finishes)"
      else
        echo "    sudo apt install git      (or your system's package manager)"
      fi
    fi
    if [ "$MISSING_JQ" -eq 1 ]; then
      if [ -n "$BREW" ]; then
        echo "    $BREW install jq"
      elif [ "$OS" != Darwin ]; then
        echo "    sudo apt install jq       (or your system's package manager)"
      else
        echo "    $HOMEBREW_INSTALL"
        echo "      (installs Homebrew; asks for the Mac password — nothing shows while typing)"
        echo "    $NEW_BREW install jq"
      fi
    fi
    echo "Then run this installer again:"
    echo "    bash \"$SCRIPT_DIR/install.sh\""
    echo
    echo "AI ASSISTANT: nothing was installed. Do not run these commands on your own."
    echo "Show them to the user and ask first. Commands that open an installer window or ask"
    echo "for a password (the Mac password, or sudo) must be run by the user in their own Terminal."
    exit 4
  fi
fi

# --- 1. root CLAUDE.md stub --------------------------------------------------
if [ -e "$VAULT_DIR/CLAUDE.md" ]; then
  echo "• CLAUDE.md exists — leaving as is"
else
  cp "$TPL/CLAUDE.root.template.md" "$VAULT_DIR/CLAUDE.md"
  echo "• created CLAUDE.md (root stub)"
fi

# --- 1b. root AGENTS.md stub -------------------------------------------------
# The same pointer, in the runtime-neutral file Codex, Cursor, Gemini CLI and others
# look for. A POINTER, never a copy: two files describing one framework is two
# frameworks, and only one of them gets edited.
if [ -e "$VAULT_DIR/AGENTS.md" ]; then
  echo "• AGENTS.md exists — leaving as is"
else
  cp "$TPL/AGENTS.root.template.md" "$VAULT_DIR/AGENTS.md"
  echo "• created AGENTS.md (root stub, runtime-neutral)"
fi

# --- 2. root .claudeignore ---------------------------------------------------
if [ -e "$VAULT_DIR/.claudeignore" ]; then
  echo "• .claudeignore exists — leaving as is"
else
  cp "$TPL/claudeignore.template" "$VAULT_DIR/.claudeignore"
  echo "• created .claudeignore"
fi

# --- 3. the symlinks into the repo -------------------------------------------
# All point at _AI/.claude/, so the skills Claude discovers, the settings it runs on
# and the subagents it delegates to are the ones under version control.
#
# RETARGETING IS THE POINT, not an afterthought. Until 2026-09-09 these lived at
# _AI/skills and _AI/harness/settings.json. An upgrade that found an existing symlink
# and said "leaving as is" would leave a fork pointing at directories that no longer
# exist -- a dangling link resolves to nothing, and hooks that cannot be found fail
# OPEN, so the gates would simply stop enforcing without a word. So a symlink whose
# target has moved is repointed; only a real file or directory is left for a human.
mkdir -p "$VAULT_DIR/.claude"

link_into_repo () {  # $1 = path under .claude/, $2 = relative target, $3 = label
  _l="$VAULT_DIR/.claude/$1"
  if [ -L "$_l" ]; then
    _cur=$(readlink "$_l")
    if [ "$_cur" = "$2" ]; then
      echo "• .claude/$1 symlink is current — leaving as is"
    else
      ln -sfn "$2" "$_l"
      echo "• repointed .claude/$1: $_cur -> $2"
    fi
  elif [ -e "$_l" ]; then
    echo "! .claude/$1 exists and is NOT a symlink — skipping (resolve manually)"
  else
    # relative link keeps it portable if the vault moves
    ln -s "$2" "$_l"
    echo "• linked .claude/$1 -> $2  ($3)"
  fi
}

link_into_repo skills        "../_AI/.claude/skills"        "native skill discovery"
link_into_repo settings.json "../_AI/.claude/settings.json" "model pin + hooks"
link_into_repo agents        "../_AI/.claude/agents"        "native subagent discovery"
link_into_repo output-styles "../_AI/.claude/output-styles" "output styles (e.g. Advisor)"

# --- 4. scaffold missing personal files from templates -----------------------
scaffold () {  # $1 = template path (relative to _AI), $2 = target (relative to _AI)
               # $3 = optional note: set only for files the user has to fill in
  local src="$AI_DIR/$1" dst="$AI_DIR/$2"
  if [ -e "$dst" ]; then
    echo "• $2 exists — leaving as is"
  else
    mkdir -p "$(dirname "$dst")"
    cp "$src" "$dst"
    # Most scaffolds work as shipped; naming only the ones that need the user keeps a
    # newcomer from thinking twenty files wait for them (Phase 1 install test).
    if [ -n "${3:-}" ]; then echo "• created $2 — $3"; else SCAFFOLDED=$((SCAFFOLDED + 1)); fi
  fi
}
SCAFFOLDED=0
# The guided setup's progress file, decided BEFORE me.md is scaffolded: only a fresh
# install gets it (no me.md yet, or still the blank template). An existing install with a
# filled me.md is left alone, or every re-run would offer its owner the newcomer's tour.
# The SessionStart hook offer-onboarding.sh reads it; the onboarding skill fills it in.
if [ -e "$AI_DIR/config/onboarding.local" ]; then
  echo "• config/onboarding.local exists — leaving as is"
elif [ ! -e "$AI_DIR/me.md" ] || grep -Fq '<YOUR NAME>' "$AI_DIR/me.md"; then
  scaffold "templates/onboarding.template.local"          "config/onboarding.local"
else
  echo "• me.md already filled in — no guided setup scheduled (say \"continue setup\" to run it anyway)"
fi
scaffold "templates/me.template.md"                      "me.md" "the guided setup fills this in"
scaffold "templates/vault-map.template.md"               "maps/vault-map.md" "the guided setup fills this in"
scaffold "templates/workflow-map.template.md"           "maps/workflow-map.md"
scaffold "templates/advisors-map.template.md"           "maps/advisors-map.md"
# history/ must exist before the first logged change, or rule 5 fails on first use
scaffold "templates/file-log.template.md"                "history/file-log.md"
scaffold "templates/session-log.template.md"             "history/session-log.md"
# the learning ledger (framework rule 7) — the retro skill has nowhere to write without it
scaffold "templates/lessons-log.template.md"             "history/lessons.md"
# tmp/ is gitignored, so a fresh clone has no folder — scaffold its README to create it
scaffold "templates/tmp-readme.template.md"              "tmp/README.md"
# docs/ is never exported, so a fresh clone has no folder and no hint that it is a
# place to write. The README is the hint.
scaffold "templates/docs-readme.template.md"             "docs/README.md"
scaffold "templates/working-notes-readme.template.md"     "docs/working-notes/README.md"

# The .local files. None of these ship, so without scaffolding a fresh install has
# no sign they exist — and the leak-patterns one is a safety gap, not a convenience:
# absent, export.sh silently falls back to two generic checks and publishes anyway.
scaffold "templates/leak-patterns.template.local"        "config/leak-patterns.local"
scaffold "templates/readonly-zones.template.local"       "config/readonly-zones.local"
scaffold "templates/leak-allow.template.local"           "config/leak-allow.local"
scaffold "templates/fingerprint.template.local"          "config/fingerprint.local"
scaffold "templates/publish.template.local"              "config/publish.local"
# all-comments by default, so the built-in English vocabulary stays in force until
# someone actually edits it — but the file exists, which is the only way anyone learns
# the knob is there
scaffold "templates/correction-words.template.local"      "config/correction-words.local"
scaffold "templates/clickup-replace-allow.template.local" "config/clickup-replace-allow.local"
# all-comments by default: no folder is private until the user says so
scaffold "templates/sensitivity.template.local"           "config/sensitivity.local"
# all-comments by default: the search index runs on its built-in defaults
scaffold "templates/search-index.template.local"          "config/search-index.local"
# built-in defaults, except weekly_review = off: findings stay out of weekly planning until opted in
scaffold "templates/vault-health.template.local"          "config/vault-health.local"
# one local model, no cloud models: private notes can only be read locally until you add some
scaffold "templates/vault-mcp.template.local"             "config/vault-mcp.local"

# integrations/ stays EMPTY on purpose: in this framework a file's existence is the
# on-switch, so a placeholder .md here would read as a half-configured tool. The
# `setup` skill writes the real files. Create the directory so it is discoverable.
[ "$SCAFFOLDED" -eq 0 ] || echo "• created $SCAFFOLDED default config/history files (they work as shipped)"
mkdir -p "$AI_DIR/integrations"
echo "• integrations/ ready (empty — the setup skill fills it)"

# --- 5. git init for _AI ------------------------------------------------------
if [ -d "$AI_DIR/.git" ]; then
  echo "• _AI git repo already initialized"
else
  ( cd "$AI_DIR" && git init -q && echo "• git init in _AI/" )
fi

# A clone of the public OS repo arrives with that repo as `origin`. Left there, a later
# `git push` would aim the user's private files (me.md, maps, history) at a public
# project. So the public repo becomes `upstream`, used for fetching updates only, and its
# push URL is set to a value no push can reach. `origin` is left free for the user's own
# private backup. Matched by repo name on github.com, never by owner: a fork keeps the
# name. An `origin` that points anywhere else is the user's own and is not touched.
PUBLIC_REPO_NAME="obsidian-ai-os"
NO_PUSH="DISABLED-upstream-is-the-public-OS-repo-fetch-only"
is_public_url() {
  case "$1" in
    *github.com[:/]*/"$PUBLIC_REPO_NAME"|*github.com[:/]*/"$PUBLIC_REPO_NAME".git|*github.com[:/]*/"$PUBLIC_REPO_NAME"/) return 0 ;;
  esac
  return 1
}
_origin=$(cd "$AI_DIR" && git remote get-url origin 2>/dev/null || true)
_upstream=$(cd "$AI_DIR" && git remote get-url upstream 2>/dev/null || true)
if [ -n "$_origin" ] && is_public_url "$_origin"; then
  if [ -n "$_upstream" ]; then
    echo "! origin points at the public OS repo, and an 'upstream' remote already exists."
    echo "!   Not changed. Check with: git -C \"$AI_DIR\" remote -v"
  else
    ( cd "$AI_DIR" && git remote rename origin upstream \
        && git remote set-url --push upstream "$NO_PUSH" ) \
      && echo "• renamed remote origin -> upstream (the public OS repo; fetch-only, pushing is disabled)"
  fi
elif [ -n "$_upstream" ] && is_public_url "$_upstream"; then
  _push=$(cd "$AI_DIR" && git remote get-url --push upstream 2>/dev/null || true)
  if [ "$_push" = "$NO_PUSH" ]; then
    echo "• upstream is the public OS repo, fetch-only — leaving as is"
  else
    ( cd "$AI_DIR" && git remote set-url --push upstream "$NO_PUSH" ) \
      && echo "• disabled pushing to upstream (the public OS repo)"
  fi
fi
# No upstream at all and an origin that is not the public repo: most likely a restore from the
# user's own private copy (a new computer). Say how updates come back, change nothing.
if [ -z "$(cd "$AI_DIR" && git remote get-url upstream 2>/dev/null || true)" ] \
   && [ -n "$_origin" ] && ! is_public_url "$_origin"; then
  echo "• no 'upstream' remote: to get updates from the public project, say \"check for updates\""
  echo "  in a session; it offers to add it (fetch-only). See guide/version-control.md."
fi

# The pre-commit check lives in setup/git-hooks/ so it is versioned; .git/hooks/ is not.
# Only set hooksPath when nothing else claims it: someone who already points it elsewhere
# keeps their own hooks and is told how to add this one.
_hp=$(cd "$AI_DIR" && git config --get core.hooksPath || true)
if [ -z "$_hp" ]; then
  ( cd "$AI_DIR" && git config core.hooksPath setup/git-hooks ) \
    && echo "• pre-commit check enabled (core.hooksPath = setup/git-hooks)"
elif [ "$_hp" = "setup/git-hooks" ]; then
  echo "• pre-commit check already enabled"
else
  echo "! core.hooksPath is already '$_hp' — not changed. To add the check, call"
  echo "!   setup/git-hooks/pre-commit from your own pre-commit hook."
fi

# --- 6. verify the install actually works ------------------------------------
# Case A of the 2026-08-28 install test produced a fully broken tree while
# printing a success line for every step. An install with no success criterion
# is not an install, so check the two things that silently go wrong.
echo
echo "Verifying..."
FAILED=0

if [ -e "$VAULT_DIR/.claude/skills" ]; then
  echo "  ok   skills symlink resolves"
else
  echo "  FAIL skills symlink does not resolve: $VAULT_DIR/.claude/skills" >&2
  FAILED=1
fi

if [ -e "$VAULT_DIR/.claude/settings.json" ]; then
  echo "  ok   settings symlink resolves"
else
  echo "  FAIL settings symlink does not resolve: $VAULT_DIR/.claude/settings.json" >&2
  FAILED=1
fi

# Hooks fail open by design, so a missing jq is silent: the gates simply stop
# enforcing. Say so at install time rather than letting it be discovered later.
# A missing AGENTS.md is silent in exactly the situation it exists for: another runtime
# opens the vault, finds no entry point, and improvises against a system it cannot see.
if [ -f "$VAULT_DIR/AGENTS.md" ]; then
  echo "  ok   AGENTS.md present (entry point for non-Claude runtimes)"
else
  echo "  FAIL AGENTS.md missing: $VAULT_DIR/AGENTS.md" >&2
  FAILED=1
fi

JQ=; for _j in /usr/bin/jq /opt/homebrew/bin/jq /usr/local/bin/jq; do [ -x "$_j" ] && { JQ=$_j; break; }; done
if [ -n "$JQ" ]; then
  echo "  ok   jq present at $JQ"
else
  echo "  FAIL jq missing — the safety checks need it and switch themselves off without it." >&2
  echo "       On macOS 14 or older: install Homebrew (brew.sh), then run: brew install jq" >&2
  echo "       On Linux: sudo apt install jq (or your system's package manager)" >&2
  FAILED=1
fi

# Vault search is optional, so its tools are reported, never a failure. Without uv the
# search tool cannot run; without Ollama it can only build a keyword index.
if command -v uv >/dev/null 2>&1; then
  echo "  ok   uv present (vault search can run)"
else
  echo "  info uv not found — optional; vault search needs it (https://docs.astral.sh/uv/)"
fi
if command -v ollama >/dev/null 2>&1; then
  echo "  ok   ollama present (local embeddings for vault search)"
else
  echo "  info ollama not found — optional; without it vault search is keywords only"
fi

while IFS= read -r imp; do
  target="${imp#@}"
  if [ -e "$VAULT_DIR/$target" ]; then
    echo "  ok   root stub import: $target"
  else
    echo "  FAIL root stub imports a missing file: $target" >&2
    FAILED=1
  fi
done < <(grep '^@' "$VAULT_DIR/CLAUDE.md" || true)

if [ "$FAILED" -ne 0 ]; then
  echo >&2
  echo "! Install is INCOMPLETE — see the FAIL lines above." >&2
  echo "! Nothing was deleted; fix the cause and re-run this script." >&2
  exit 3
fi
echo "  all checks passed."

echo
echo "Done. Next:"
if [ -f "$AI_DIR/config/onboarding.local" ] && grep -q '=pending' "$AI_DIR/config/onboarding.local"; then
  echo "  Start a new Claude session in your vault, so it loads what was just installed:"
  echo "  - desktop app or VS Code: start a new session on this vault folder."
  echo "  - Terminal: quit Claude (ctrl+c twice), then run:  cd \"$VAULT_DIR\" && claude"
  echo "  (/restart is not enough: it resumes the old session.) The new session offers a short"
  echo "  guided setup: about you, your notes, your tools. Say yes, or later \"continue setup\"."
  echo "  On a Pro plan, spread the setup over two or three sittings."
else
  echo "  - start a session (restart Claude if it is open, so it loads this install):"
  echo "      cd \"$VAULT_DIR\" && claude"
  echo "  - say \"set up my tools\" to configure your tools, or \"continue setup\" for the guided setup"
  echo "  - optional: advisors (Claude projects backed by the vault) start from"
  echo "    templates/advisor-prompt.template.md; ask the 'advisors' skill to add one"
fi
