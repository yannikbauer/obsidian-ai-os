#!/bin/sh
# os-update.sh — bring a user's install up to date with the public OS repo.
#
# A user's _AI/ is a clone of the public repo. install.sh renamed that remote to
# `upstream` (fetch-only) and the guided setup's backup step may have added a private
# `origin`. Personal files (me.md, maps/, integrations/, config/*.local, history/) never
# exist upstream, so merging upstream cannot touch them. What CAN collide is a shipped
# file the user edited themselves (a skill they tuned); that is the one case this script
# exists to surface before anything moves.
#
# It is a merge, never a rebase or reset: the user's own commits (personal files, their
# edits) stay as they are, and one merge commit records the update, so it can be undone
# with a single `git reset --hard ORIG_HEAD` right after, or `git revert -m 1` later.
#
#   os-update.sh check   fetch upstream and report, as key=value lines:
#                          state=no-upstream|unrelated|up-to-date|available
#                          current=<VERSION here>  latest=<VERSION upstream>
#                          incoming=<commits>      major=yes|no  (a major bump needs manual steps)
#                          both_changed=<files the user AND upstream changed: may conflict>
#                          dirty=<uncommitted tracked files the update would touch>
#   os-update.sh apply   merge upstream; on a conflict abort, restore, list the files, exit 5
#
# Exit: 0 ok · 3 no upstream remote · 4 unrelated history · 5 conflict (nothing changed)
#       6 uncommitted changes in files the update touches (nothing changed)
# The skill `update` drives this; it shows the CHANGELOG and asks before `apply`.
set -u

AI_DIR="${AIOS_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"
cd "$AI_DIR" || exit 1

git remote get-url upstream >/dev/null 2>&1 || { echo "state=no-upstream"; exit 3; }
git fetch -q upstream 2>/dev/null || { echo "! could not fetch upstream (offline?)" >&2; exit 1; }

# The branch upstream calls its default; main when the remote HEAD is not recorded.
U=$(git symbolic-ref -q --short refs/remotes/upstream/HEAD 2>/dev/null)
[ -n "$U" ] || U=upstream/main
git rev-parse -q --verify "$U" >/dev/null || { echo "! no branch $U upstream" >&2; exit 1; }

BASE=$(git merge-base HEAD "$U" 2>/dev/null) || { echo "state=unrelated"; exit 4; }

current=$(cat VERSION 2>/dev/null || echo 0.0.0)
latest=$(git show "$U:VERSION" 2>/dev/null || echo 0.0.0)
incoming=$(git rev-list --count "HEAD..$U")

# Files the update changes, and of those, the ones the user changed too (committed) or
# has open edits in (uncommitted). Joined with commas: filenames carry spaces, not commas.
THEIRS=$(mktemp) || exit 1
trap 'rm -f "$THEIRS"' EXIT
git diff --name-only "$BASE" "$U" > "$THEIRS"
in_theirs() { [ -s "$THEIRS" ] && grep -Fx -f "$THEIRS" | paste -sd, - ; }
both=$(git diff --name-only "$BASE" HEAD | in_theirs)
dirty=$(git diff --name-only HEAD | in_theirs)

case "$1" in
  check|'')
    if [ "$incoming" -eq 0 ]; then echo "state=up-to-date"; else echo "state=available"; fi
    echo "current=$current"
    echo "latest=$latest"
    echo "incoming=$incoming"
    if [ "${latest%%.*}" -gt "${current%%.*}" ] 2>/dev/null; then echo "major=yes"; else echo "major=no"; fi
    echo "both_changed=$both"
    echo "dirty=$dirty"
    ;;
  apply)
    [ "$incoming" -eq 0 ] && { echo "state=up-to-date"; exit 0; }
    if [ -n "$dirty" ]; then
      echo "! uncommitted changes in files this update touches: $dirty" >&2
      echo "! commit or set them aside first; nothing was changed" >&2
      exit 6
    fi
    if git merge -q --no-ff --no-edit -m "Update the OS from upstream ($current -> $latest)" "$U" >/dev/null 2>&1; then
      echo "state=updated"
      echo "from=$current"
      echo "to=$latest"
    else
      conflicts=$(git diff --name-only --diff-filter=U | paste -sd, -)
      git merge --abort 2>/dev/null
      echo "state=conflict"
      echo "conflicts=$conflicts"
      exit 5
    fi
    ;;
  *) echo "usage: os-update.sh check|apply" >&2; exit 64 ;;
esac
