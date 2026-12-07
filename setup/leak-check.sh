#!/usr/bin/env bash
#
# leak-check.sh — scan a file or directory for personal identifiers.
#
#   leak-check.sh <path>        exit 0 = clean, exit 2 = leak found (details on stderr)
#
# Extracted from export.sh so that publish.sh can scan things that are not files
# in the export. That distinction is the whole point: the export check sees file
# CONTENTS, and metadata -- commit identities, commit messages, repo topics --
# is a class of leak it structurally cannot reach. Generated commit messages are
# built from private commit subjects, so they need the same scan the tree gets.
#
# Patterns come from _AI/config/leak-patterns.local. It is NOT copied into the export
# (that copy list is an allowlist), but it IS tracked in this repo, on purpose:
# a fresh clone then gets a working leak check instead of silently degrading to
# the generic patterns below. That is safe only because this remote is private
# and already holds me.md and integrations/ -- the file adds no exposure those
# do not. If this repo is ever made public, that stops being true for every one
# of those files, not just this one.

set -euo pipefail

# --names: also scan for the NAMES of people in your life, read from your own maps. For
# commit subjects, changelog entries and release notes, the text that goes public as
# METADATA: private subjects are written for you and name people freely ("people map:
# <name> corrected"), and on 2026-11-11 two such names reached a public commit message,
# where a force-push cannot remove them (L042). Not used on the file export: a short first
# name as a whole word is fine-grained enough for a commit line, too noisy for a whole repo.
NAMES=0
if [ "${1:-}" = "--names" ]; then NAMES=1; shift; fi
# --fingerprint: REPORT, never fail. Lists the lines that match a `term` in
# config/fingerprint.local: words that describe a life rather than the software (a city,
# a job search, a substance). They are legitimate in generic text, so a hit is a question
# for the reader, not a leak. publish.sh runs it on the lines a release adds.
FINGERPRINT=0
if [ "${1:-}" = "--fingerprint" ]; then FINGERPRINT=1; shift; fi
TARGET="${1:-}"
[ -n "$TARGET" ] || { echo "usage: leak-check.sh [--names | --fingerprint] <file-or-directory>" >&2; exit 64; }
[ -e "$TARGET" ] || { echo "! leak-check: no such path: $TARGET" >&2; exit 64; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AI_DIR="$(dirname "$SCRIPT_DIR")"

# --- prove the path resolution before trusting anything it resolves ----------
# This gate stands between the vault and a public repository, and its historical
# failure mode is not a false pass on a pattern -- it is not finding its patterns
# at all. On 2026-09-04 an incomplete list passed deny messages naming the owner
# straight into the shareable tree, and the run still LOOKED clean.
#
# The distinction that matters, because only one of these is a bug:
#   * pattern file absent, root found  -> a fork. Legitimate: fall back to the
#     generic patterns, warn on stderr, keep going.
#   * root NOT found                   -> this script cannot locate the tree it
#     is supposed to be protecting. Everything downstream is meaningless, so it
#     fails loudly instead of degrading into a check that always passes.
#
# CLAUDE.md is the marker because it is the one file that must exist in every
# install, generic and personal alike, and is never renamed.
if [ ! -f "$AI_DIR/CLAUDE.md" ]; then
  echo "! leak-check: cannot locate the _AI root — resolved to '$AI_DIR', which has no CLAUDE.md." >&2
  echo "! Refusing to scan: a wrong path here disables the leak check while still exiting 0." >&2
  exit 3
fi

FPFILE="$AI_DIR/config/fingerprint.local"
if [ "$FINGERPRINT" -eq 1 ]; then
  terms="$( [ -f "$FPFILE" ] && awk '$1 == "term" { sub(/^[ \t]*term[ \t]+/, ""); print }' "$FPFILE" || true )"
  if [ -z "$terms" ]; then
    echo "  (--fingerprint: no term lines in config/fingerprint.local — nothing to report)"
    exit 0
  fi
  pat="$(printf '%s\n' "$terms" | paste -sd'|' -)"
  if [ -d "$TARGET" ]; then
    hits="$( cd "$TARGET" && grep -rEIni --binary-files=without-match -- "$pat" . 2>/dev/null || true )"
  else
    hits="$( grep -EIni --binary-files=without-match -- "$pat" "$TARGET" 2>/dev/null || true )"
  fi
  if [ -n "$hits" ]; then
    echo "  FINGERPRINT: $(printf '%s\n' "$hits" | wc -l | tr -d ' ') line(s) match a term in config/fingerprint.local."
    echo "  Not a leak by itself. Read each as a stranger who knows your name would:"
    printf '%s\n' "$hits" | cut -c1-200 | sed 's/^/    /'
  else
    echo "  fingerprint: no term matched."
  fi
  exit 0
fi

PATTERNS=()
PATFILE="$AI_DIR/config/leak-patterns.local"
if [ -f "$PATFILE" ]; then
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    case "$line" in \#*) continue ;; esac
    PATTERNS+=("$line")
  done < "$PATFILE"
else
  # stderr, not stdout: this is a degradation notice, and on stdout it reads as
  # part of a successful run's output.
  echo "  (no config/leak-patterns.local found — using built-in generic checks only)" >&2
fi
# Built-in generic patterns (safe against template placeholders like <your email>)
PATTERNS+=("[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}")   # any real email
PATTERNS+=("@group\.calendar\.google\.com")                    # google calendar ids

# Names, case-sensitive and as whole words. Sources, both personal and never exported:
#   maps/people-map.md   — the bold names on its "- **Name** (alias) — ..." lines, plus
#                          the aliases in parentheses before the dash
#   maps/advisors-map.md — persona names written as  persona "Name"
# A missing map contributes nothing; with neither, --names adds no pattern and says so.
if [ "$NAMES" -eq 1 ]; then
  names="$(
    { [ -f "$AI_DIR/maps/people-map.md" ] && awk '
        /^- / {
          line = $0; sub(/ — .*/, "", line)
          while (match(line, /\*\*[^*]+\*\*/)) {
            seg = substr(line, RSTART + 2, RLENGTH - 4)
            if (seg !~ /:/) print seg
            line = substr(line, RSTART + RLENGTH)
          }
          l2 = $0; sub(/ — .*/, "", l2)
          while (match(l2, /\([^)]*\)/)) { print substr(l2, RSTART + 1, RLENGTH - 2); l2 = substr(l2, RSTART + RLENGTH) }
        }' "$AI_DIR/maps/people-map.md"
      [ -f "$AI_DIR/maps/advisors-map.md" ] && grep -o 'persona "[^"]*"' "$AI_DIR/maps/advisors-map.md" | sed 's/persona "//; s/"$//'
    } 2>/dev/null | tr -c '[:alpha:]\n' '\n' | grep -E '^[A-Z][a-z]{2,}$' | sort -u | paste -sd'|' -
  )"
  if [ -n "$names" ]; then
    NAMES_PAT="(^|[^[:alnum:]])($names)([^[:alnum:]]|$)"
    PATTERNS+=("$NAMES_PAT")
  else
    echo "  (--names: no maps/people-map.md or advisors-map.md names found — names not checked)" >&2
  fi
fi

# --- deliberate attribution --------------------------------------------------
# Some personal tokens BELONG in a public repo: the copyright holder's name in
# LICENSE, the public repo URL in README. Both match leak-patterns.local, so
# without an exemption the export could never carry a licence or an install URL.
#
# config/leak-allow.local lists those exact literals. They are deleted from a matched
# line before the line is re-tested, so the author's full name in LICENSE passes
# while any OTHER occurrence of their first name in the same file still fails.
# Widening a pattern would have disabled the check globally; this does not.
#
# Fixed-string via awk index(), not regex -- no escaping, and an allow entry can
# never accidentally match more than itself.
ALLOWFILE="$AI_DIR/config/leak-allow.local"
strip_allowed () {
  awk -v allowfile="$ALLOWFILE" '
    BEGIN {
      n = 0
      while ((getline line < allowfile) > 0) {
        if (line ~ /^[ \t]*$/ || line ~ /^#/) continue
        L[++n] = line
      }
      close(allowfile)
    }
    {
      for (i = 1; i <= n; i++)
        while ((p = index($0, L[i])) > 0)
          $0 = substr($0, 1, p - 1) substr($0, p + length(L[i]))
      print
    }
  '
}

if [ -f "$ALLOWFILE" ]; then
  echo "  (attribution allowlist: $(grep -cvE '^[[:space:]]*(#|$)' "$ALLOWFILE") literal(s))"
fi

# Directories are scanned from the inside so grep prints RELATIVE paths: an
# absolute path can itself contain a personal token (/Users/<name>/...) and would
# otherwise trip the re-test on every single line.
if [ -d "$TARGET" ]; then
  scan () { ( cd "$TARGET" && grep -rEIn --binary-files=without-match -- "$1" . 2>/dev/null ) || true; }
else
  scan () { grep -EIn --binary-files=without-match -- "$1" "$TARGET" 2>/dev/null || true; }
fi

LEAKED=0

# --- symlinks -----------------------------------------------------------------
# A symlink's TARGET is metadata, not content: grep -r skips links, so a link whose
# target is /Users/<name>/... passed the scan above while carrying the owner's
# document tree into the tree (L003). And a link can never be correct in a
# self-contained copy anyway: absolute, it points into one machine; relative, it
# points outside the repo or duplicates a file. Obsidian Copilot started linking
# its skills into .claude/skills on 2026-10-02, so this is a live route, not a
# hypothetical. Relative paths only in the report, for the reason given above.
if [ -d "$TARGET" ]; then
  links="$( cd "$TARGET" && find . -type l -not -path './.git/*' 2>/dev/null || true )"
  if [ -n "$links" ]; then
    echo "  LEAK: symlinks (their targets are invisible to the content scan):" >&2
    printf '%s\n' "$links" >&2
    LEAKED=1
  fi
fi

# --- held-back features --------------------------------------------------------
# export.sh drops the `path` entries of config/fingerprint.local and cuts the marked
# regions. A shipped file that still NAMES a dropped file is a half-removed feature: it
# points at nothing, and it says the feature exists. A marker that survived means the tree
# did not go through export.sh. Both fail.
if [ -d "$TARGET" ]; then
  if [ -f "$FPFILE" ]; then
    while read -r kind val _; do
      [ "$kind" = path ] || continue
      b="$(basename "$val")"
      refs="$( cd "$TARGET" && grep -rFIn --binary-files=without-match -- "$b" . 2>/dev/null || true )"
      if [ -n "$refs" ]; then
        echo "  LEAK: '$b' is held back in config/fingerprint.local, but shipped files name it:" >&2
        printf '%s\n' "$refs" >&2
        LEAKED=1
      fi
    done < <(grep -vE '^[[:space:]]*(#|$)' "$FPFILE")
  fi
  markers="$( cd "$TARGET" && grep -rEIn --binary-files=without-match -- 'PRIVATE:[A-Za-z0-9_-]+ (BEGIN|END)' . 2>/dev/null || true )"
  if [ -n "$markers" ]; then
    echo "  LEAK: PRIVATE: region markers left in the tree (it did not go through export.sh):" >&2
    printf '%s\n' "$markers" >&2
    LEAKED=1
  fi
fi

for p in "${PATTERNS[@]}"; do
  hits="$(scan "$p" | strip_allowed | grep -E -- "$p" || true)"
  if [ -n "$hits" ]; then
    # The names pattern is a list of the people in your life: name the source, not the list.
    if [ "$p" = "${NAMES_PAT:-}" ]; then
      echo "  LEAK: a name from maps/people-map.md or maps/advisors-map.md matched:" >&2
    else
      echo "  LEAK: pattern '$p' matched:" >&2
    fi
    printf '%s\n' "$hits" >&2
    LEAKED=1
  fi
done

if [ "$LEAKED" -ne 0 ]; then
  exit 2
fi
echo "  clean — no personal tokens found."
