#!/bin/sh
# install-deps.sh — tests for install.sh's prerequisite check (git, jq).
# Standalone: runs on its own and exits non-zero on any FAIL; tests/run.sh may call it.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FAIL=0

# --- install.sh prerequisites: missing git / jq are offered, never half-installed ----
# 1.1.0: a newcomer's Mac may lack git (Apple's Command Line Tools) or jq (macOS 14 and
# older). The installer checks both before writing anything. Every case runs on a stubbed
# PATH (a mirror of /bin and /usr/bin without git and xcode-select, with a fake uname
# that says Darwin/arm64) and stubbed jq/brew lookups, so nothing real is installed.
echo "== install prerequisites"
PRT=$(mktemp -d)
(
  F=0
  pok()   { echo "  ok   prereqs: $1"; }
  pfail() { echo "  FAIL prereqs: $1" >&2; F=1; }
  mkdir -p "$PRT/stub" "$PRT/v/_AI/setup" "$PRT/tools"
  cp "$ROOT/setup/install.sh" "$PRT/v/_AI/setup/"
  for d in /bin /usr/bin; do
    for f in "$d"/*; do
      b=${f##*/}
      case "$b" in git|xcode-select|uname|curl|brew) continue ;; esac
      [ -e "$PRT/stub/$b" ] || ln -s "$f" "$PRT/stub/$b"
    done
  done
  LOG="$PRT/calls.log"; : > "$LOG"
  printf '#!/bin/sh\ncase "$1" in -m) echo arm64 ;; *) echo Darwin ;; esac\n' > "$PRT/stub/uname"
  printf '#!/bin/sh\necho "curl $*" >> "%s"\nexit 1\n' "$LOG" > "$PRT/stub/curl"
  printf '#!/bin/sh\necho "xcode-select $*" >> "%s"\nexit 1\n' "$LOG" > "$PRT/tools/xcode-select"
  printf '#!/bin/sh\necho "git version 2.0 (stub)"\n' > "$PRT/tools/git"
  printf '#!/bin/sh\necho "brew $*" >> "%s"\n' "$LOG" > "$PRT/tools/brew"
  printf '#!/bin/sh\n' > "$PRT/tools/jq"
  chmod +x "$PRT/stub/uname" "$PRT/stub/curl" "$PRT/tools/"*
  # run <PATH-extra> <jq candidates> <brew candidates>: no terminal (AIOS_UNATTENDED=1)
  run() { env PATH="$1$PRT/stub" AIOS_UNATTENDED=1 AIOS_JQ_CANDIDATES="$2" AIOS_BREW_CANDIDATES="$3" \
            /bin/bash "$PRT/v/_AI/setup/install.sh" 2>&1; }
  untouched() { [ ! -e "$PRT/v/CLAUDE.md" ] && [ ! -e "$PRT/v/.claude" ] && [ ! -e "$PRT/v/_AI/me.md" ] && [ ! -s "$LOG" ]; }

  # git missing (only the Mac's placeholder), jq present
  out=$(run "" "$PRT/tools/jq" "$PRT/tools/brew"); rc=$?
  case "$out" in *"xcode-select --install"*"AI ASSISTANT"*) [ "$rc" -ne 0 ] && untouched \
      && pok "missing git: xcode-select offered, exits $rc, nothing run or written" || pfail "missing git: rc=$rc log=$(cat "$LOG")" ;;
    *) pfail "missing git: no xcode-select offer: $out" ;; esac
  # the placeholder /usr/bin/git counts as missing without the Command Line Tools
  ln -s /usr/bin/git "$PRT/stub/git"
  out=$(run "" "$PRT/tools/jq" ""); rc=$?
  case "$out" in *"xcode-select --install"*) [ "$rc" -ne 0 ] && untouched \
      && pok "the /usr/bin/git placeholder without Command Line Tools counts as missing" || pfail "placeholder: rc=$rc" ;;
    *) pfail "placeholder /usr/bin/git taken as present: $out" ;; esac
  rm "$PRT/stub/git"

  # jq missing, Homebrew present: brew install jq offered, not run
  out=$(run "$PRT/tools:" "$PRT/nope/jq" "$PRT/tools/brew"); rc=$?
  case "$out" in *"$PRT/tools/brew install jq"*"AI ASSISTANT"*)
      case "$out" in *Homebrew/install*) pfail "brew present, yet the Homebrew installer was shown" ;;
        *) [ "$rc" -ne 0 ] && untouched && pok "missing jq with brew: brew install jq offered, nothing run" || pfail "jq+brew: rc=$rc log=$(cat "$LOG")" ;; esac ;;
    *) pfail "missing jq with brew: no brew offer: $out" ;; esac
  case "$out" in *xcode-select*) pfail "git present, yet xcode-select was offered" ;; esac

  # jq missing, no Homebrew: the brew.sh one-liner and the full-path brew install shown, nothing run
  out=$(run "$PRT/tools:" "$PRT/nope/jq" "$PRT/nope/brew"); rc=$?
  case "$out" in *'/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'*"/opt/homebrew/bin/brew install jq"*"password"*)
      [ "$rc" -ne 0 ] && untouched && pok "missing jq without brew: Homebrew command shown, nothing run" || pfail "jq no brew: rc=$rc log=$(cat "$LOG")" ;;
    *) pfail "missing jq without brew: $out" ;; esac

  # Linux, jq missing, no Homebrew: the package manager is named, never Homebrew or a Mac password
  printf '#!/bin/sh\ncase "$1" in -m) echo x86_64 ;; *) echo Linux ;; esac\n' > "$PRT/stub/uname"
  out=$(run "$PRT/tools:" "$PRT/nope/jq" "$PRT/nope/brew"); rc=$?
  case "$out" in *"sudo apt install jq"*"AI ASSISTANT"*)
      case "$out" in *Homebrew*|*"brew install"*|*xcode-select*) pfail "Linux without jq: Mac instructions shown: $out" ;;
        *) [ "$rc" -ne 0 ] && untouched && pok "Linux without jq: apt named, nothing run" || pfail "Linux jq: rc=$rc log=$(cat "$LOG")" ;; esac ;;
    *) pfail "Linux without jq: no package-manager line: $out" ;; esac
  printf '#!/bin/sh\ncase "$1" in -m) echo arm64 ;; *) echo Darwin ;; esac\n' > "$PRT/stub/uname"

  # With a terminal (a pty from script(1)): N runs nothing; y runs brew install jq.
  if [ -x /usr/bin/script ] && [ "$(uname -s)" = Darwin ]; then
    # script(1) sends EOF as soon as its input ends; the pause lets the question be asked first.
    tty_run() { { sleep 1; printf '%s\n' "$1"; sleep 1; } | env PATH="$PRT/tools:$PRT/stub" AIOS_JQ_CANDIDATES="$PRT/nope/jq" \
                  AIOS_BREW_CANDIDATES="$PRT/tools/brew" /usr/bin/script -q /dev/null /bin/bash "$PRT/v/_AI/setup/install.sh" 2>&1; }
    out=$(tty_run n)
    case "$out" in *"[y/N]"*) untouched && pok "terminal, answer N: asked, nothing run" || pfail "tty N: log=$(cat "$LOG")" ;;
      *) pfail "terminal: no y/N question: $out" ;; esac
    out=$(tty_run y)
    grep -qx 'brew install jq' "$LOG" && [ ! -e "$PRT/v/CLAUDE.md" ] \
      && pok "terminal, answer y: brew install jq runs; stops when jq is still missing" || pfail "tty y: log=$(cat "$LOG") out=$out"
    : > "$LOG"; mkdir -p "$PRT/xs"; cp "$PRT/tools/xcode-select" "$PRT/xs/"
    out=$({ sleep 1; echo y; sleep 1; } | env PATH="$PRT/xs:$PRT/stub" AIOS_JQ_CANDIDATES="$PRT/tools/jq" \
          /usr/bin/script -q /dev/null /bin/bash "$PRT/v/_AI/setup/install.sh" 2>&1)
    grep -qx 'xcode-select --install' "$LOG" && [ ! -e "$PRT/v/CLAUDE.md" ] \
      && pok "terminal, missing git, answer y: Apple's installer opened, then stops for a re-run" || pfail "tty git y: log=$(cat "$LOG") out=$out"
  else
    echo "  info prereqs: no script(1) on this system — terminal path not tested"
  fi
  exit $F
) || FAIL=1
rm -rf "$PRT"

exit $FAIL
