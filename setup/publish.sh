#!/usr/bin/env bash
#
# publish.sh — push the shareable export to the public repo, preserving history.
#
# export.sh is a one-shot: it refuses an existing target and inits FRESH git
# history, so using it to update a published repo would orphan every previous
# commit. This script keeps the public history intact:
#
#   1. run export.sh into a temp dir  (leak check runs there — an abort stops us)
#   2. clone the public repo
#   3. rsync export -> clone, --delete so removals propagate
#   4. show the diff, confirm, commit, push
#
# The leak check is the ONLY barrier between this repo and a public one, and a
# push cannot be taken back. That is why step 4 confirms by default; --yes skips
# it and is meant for CI, where a human reviewed the change before it merged.
#
# Usage:
#   ./publish.sh                    export, diff, confirm, push to the default branch
#   ./publish.sh --dry-run          export and diff only — never pushes
#   ./publish.sh --yes              no confirmation prompt (CI)
#   ./publish.sh --branch sync/main push to a branch instead, for review via PR
#   ./publish.sh --version minor    cut a release: bump VERSION, tag, write CHANGELOG
#   ./publish.sh --notes FILE       use FILE as the changelog entry and commit body
#   ./publish.sh --readme-reviewed  the README was read against the commits it lists (no-tty runs)
#
# A RELEASE is a separate act from a publish. Publishing syncs content; releasing
# gives that content a name a fork can refer to. Interactive runs are asked once;
# --yes keeps the current version, so CI never invents one. See setup/version.sh.
#
# Environment overrides:
#   AIOS_PUBLIC_REMOTE      destination repo
#   AIOS_PUBLIC_GIT_NAME    author name on public commits
#   AIOS_PUBLIC_GIT_EMAIL   author email on public commits
#   AIOS_PUBLIC_TOPICS      space-separated GitHub topics, applied after a push
#   AIOS_PUBLIC_DESCRIPTION the repo's one-line description

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AI_DIR="$(dirname "$SCRIPT_DIR")"

# Your destination and identity are PERSONAL, so they are not baked in here --
# this script ships in the export and must be generic for whoever forks it.
# Settings resolve in order: environment, then _AI/config/publish.local (never exported,
# same convention as leak-patterns.local), then nothing.
[ -f "$AI_DIR/config/publish.local" ] && . "$AI_DIR/config/publish.local"

PUBLIC_REMOTE="${AIOS_PUBLIC_REMOTE:-}"
if [ -z "$PUBLIC_REMOTE" ]; then
  cat >&2 <<'MSG'
! No destination configured. Create _AI/config/publish.local:
!
!     AIOS_PUBLIC_REMOTE=https://github.com/<you>/<repo>.git
!     AIOS_PUBLIC_GIT_NAME="Your Name"
!     AIOS_PUBLIC_GIT_EMAIL=<you>@users.noreply.github.com
!
! or set AIOS_PUBLIC_REMOTE in the environment.
MSG
  exit 64
fi

# Commit METADATA is not file content, so the leak check cannot see it: a plain
# `git commit` would stamp the name and address from ~/.gitconfig onto every
# public commit, permanently. Pin an explicit identity instead. A GitHub noreply
# address still links commits to your account without publishing a mailbox.
PUBLIC_GIT_NAME="${AIOS_PUBLIC_GIT_NAME:-AI OS publish}"
PUBLIC_GIT_EMAIL="${AIOS_PUBLIC_GIT_EMAIL:-}"
if [ -z "$PUBLIC_GIT_EMAIL" ]; then
  echo "! AIOS_PUBLIC_GIT_EMAIL is unset — refusing to publish with your ~/.gitconfig" >&2
  echo "! identity, which would put your real address in public commit metadata." >&2
  echo "! Set it in _AI/config/publish.local (a <user>@users.noreply.github.com address works)." >&2
  exit 64
fi

sync_metadata () {
  # Topics and description are repo METADATA -- they live in GitHub's database,
  # not in any file, so nothing in the export can carry them and they drift
  # silently. Declaring them in config/publish.local makes them versioned like the rest.
  [ -n "${AIOS_PUBLIC_TOPICS:-}${AIOS_PUBLIC_DESCRIPTION:-}" ] || return 0

  if ! command -v gh >/dev/null; then
    echo "  (skipping topics/description: gh CLI not found)"
    return 0
  fi

  # owner/repo from the remote, https or ssh form
  slug="${PUBLIC_REMOTE%.git}"
  slug="${slug##*github.com/}"
  slug="${slug##*github.com:}"

  if [ -n "${AIOS_PUBLIC_TOPICS:-}" ]; then
    # PUT replaces the whole set, which is the point: config/publish.local is the single
    # source of truth, so removing a topic there removes it on GitHub too.
    want="$(printf '%s\n' $AIOS_PUBLIC_TOPICS | sort | tr '\n' ' ')"
    have="$(gh api "repos/$slug/topics" --jq '.names[]' 2>/dev/null | sort | tr '\n' ' ')"
    if [ "$want" = "$have" ]; then
      echo "  topics already match config/publish.local"
    else
      set -- --method PUT "repos/$slug/topics"
      for t in $AIOS_PUBLIC_TOPICS; do set -- "$@" -f "names[]=$t"; done
      # A fine-grained token scoped to Contents cannot write metadata, so this
      # fails in CI by design. That must not fail the publish -- the content is
      # already pushed, and metadata is cosmetic.
      if gh api "$@" >/dev/null 2>&1; then
        echo "  topics updated: $want"
      else
        echo "  (could not set topics -- the token likely lacks Administration:"
        echo "   write. Harmless; set them once from a machine with your gh login.)"
      fi
    fi
  fi

  if [ -n "${AIOS_PUBLIC_DESCRIPTION:-}" ]; then
    have_d="$(gh api "repos/$slug" --jq '.description // ""' 2>/dev/null)"
    if [ "$have_d" = "$AIOS_PUBLIC_DESCRIPTION" ]; then
      echo "  description already matches config/publish.local"
    elif gh api --method PATCH "repos/$slug" -f "description=$AIOS_PUBLIC_DESCRIPTION" >/dev/null 2>&1; then
      echo "  description updated"
    else
      echo "  (could not set description -- same permission caveat as topics)"
    fi
  fi
}

DRY_RUN=0
ASSUME_YES=0
BRANCH=""
VERSION_ARG=""
NOTES=""
README_REVIEWED=0
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --yes|-y)  ASSUME_YES=1 ;;
    --branch)
      shift
      [ $# -gt 0 ] || { echo "! --branch needs a name" >&2; exit 64; }
      BRANCH="$1"
      ;;
    --branch=*) BRANCH="${1#--branch=}" ;;
    --version)
      shift
      [ $# -gt 0 ] || { echo "! --version needs major, minor, patch, keep or X.Y.Z" >&2; exit 64; }
      VERSION_ARG="$1"
      ;;
    --version=*) VERSION_ARG="${1#--version=}" ;;
    --notes)
      shift
      [ $# -gt 0 ] || { echo "! --notes needs a file" >&2; exit 64; }
      NOTES="$1"
      ;;
    --notes=*) NOTES="${1#--notes=}" ;;
    --readme-reviewed) README_REVIEWED=1 ;;
    *) echo "! unknown argument: $1" >&2; exit 64 ;;
  esac
  shift
done

command -v rsync >/dev/null || { echo "! rsync not found" >&2; exit 1; }

# Private commit subjects are written for the private repo: they name weeks, retros and
# the user's own data. The leak check only catches the tokens it knows, so a subject
# can be clean and still personal. --notes replaces them with text written for the
# public, in both places they would otherwise land. It is leak-checked here, before
# anything else runs, and a hit aborts: curated text has no plain fallback.
if [ -n "$NOTES" ]; then
  [ -s "$NOTES" ] || { echo "! --notes: $NOTES is missing or empty" >&2; exit 64; }
  NOTES="$(cd "$(dirname "$NOTES")" && pwd)/$(basename "$NOTES")"  # the script cds later
  if ! bash "$SCRIPT_DIR/leak-check.sh" --names "$NOTES" >/dev/null 2>&1; then
    echo "! --notes: $NOTES carries a personal token. Aborting." >&2
    exit 2
  fi
fi

# The exported paths, as a git pathspec. Named once because it is used twice --
# the public commit body and the changelog -- and the two must not drift apart.
# It already had: tools/ ships (it holds the scripts skills call by path) but was
# missing here, so a tools-only change reached the public repo with an empty
# summary. Same class of bug as ledger L008, one layer up.
EXPORTED_PATHS="CLAUDE.md README.md guide LICENSE NOTICE CONTRIBUTING.md .gitignore VERSION tools templates setup tests .claude"

# export.sh copies the WORKING TREE, not HEAD. With several sessions on one tree, another
# session's half-finished skill would ship, and Source-commit would name a commit that
# does not hold what went out. So: publish only what is committed (ledger L007).
if git -C "$AI_DIR" rev-parse --verify -q HEAD >/dev/null 2>&1; then
  DIRTY="$(cd "$AI_DIR" && git status --porcelain -- $EXPORTED_PATHS)"
  if [ -n "$DIRTY" ]; then
    echo "! Uncommitted changes in files that ship:" >&2
    printf '%s\n' "$DIRTY" >&2
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "  (dry run: a real publish stops here)" >&2
    else
      echo "! Commit them if they are yours. If they are another session's, publish from a" >&2
      echo "! clean checkout: see \"Publishing beside other sessions\" in guide/publishing.md." >&2
      exit 65
    fi
  fi
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "Publishing AI OS"
echo "  from   : $AI_DIR"
echo "  to     : $PUBLIC_REMOTE"
[ "$DRY_RUN" -eq 1 ] && echo "  mode   : DRY RUN (nothing will be pushed)"
echo

# --- 0. the OS must still describe itself truthfully -------------------------
# a) The full test suite, which includes check-coverage.sh. Until 2026-11-11 only CI ran it,
#    after a push to the private repo, so a local publish could ship a README tree that
#    the very next CI run would call wrong. publish.yml sets AIOS_TESTS_PASSED=1 because it
#    has just run the suite itself; nothing else should.
if [ "${AIOS_TESTS_PASSED:-0}" != "1" ]; then
  echo "Running tests/run.sh (about a minute)..."
  if ! bash "$AI_DIR/tests/run.sh" >"$WORK/tests.log" 2>&1; then
    grep -E 'FAIL|^  [^ ]' "$WORK/tests.log" | grep -v '^  ok ' >&2 || cat "$WORK/tests.log" >&2
    echo "! tests/run.sh failed — nothing was published." >&2
    exit 1
  fi
  echo "  tests passed"
  echo
fi

# b) Prose drift. check-coverage proves the README NAMES everything; it cannot tell
#    whether a sentence is still true. What a script can do is say where to look: every
#    commit since the README last changed that touched the machinery it describes. An
#    empty list passes silently. A non-empty one needs a human (or a session reading on
#    the human's behalf) to say the README was read against it. Roadmap #32.
#    Known limit: any README edit resets the baseline, so a one-word fix "covers" every
#    earlier commit. The list is a pointer, not proof.
README_BASE="$(cd "$AI_DIR" && git log -1 --format=%h -- README.md guide 2>/dev/null || true)"
README_DRIFT=""
if [ -n "$README_BASE" ]; then
  README_DRIFT="$(cd "$AI_DIR" && git log --reverse --format='  %h %s' "${README_BASE}..HEAD" -- \
                  CLAUDE.md .claude/skills .claude/hooks .claude/agents .claude/output-styles .claude/settings.json \
                  tools setup templates 2>/dev/null || true)"
fi
if [ -n "$README_DRIFT" ]; then
  echo "Commits since the README last changed ($README_BASE) that touch what it describes:"
  printf '%s\n' "$README_DRIFT"
  echo
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "  (dry run: a real publish will ask whether the README was read against these)"
  elif [ "$README_REVIEWED" -eq 1 ]; then
    echo "  --readme-reviewed given: README read against the list above."
  elif [ "$ASSUME_YES" -eq 1 ]; then
    # CI: the person who dispatched the workflow cannot answer a prompt. Say it loudly
    # in the log and the run summary rather than block every CI publish.
    echo "  ! README NOT confirmed against these commits (--yes). Review it before the next publish."
    [ -n "${GITHUB_STEP_SUMMARY:-}" ] && {
      echo "### README not reviewed against these commits"; echo '```'; printf '%s\n' "$README_DRIFT"; echo '```'
    } >> "$GITHUB_STEP_SUMMARY"
  elif ( : </dev/tty ) 2>/dev/null; then
    printf 'Has the README been read against these and updated where needed? [y/N] '
    read -r rr </dev/tty
    case "$rr" in
      [yY]|[yY][eE][sS]) ;;
      *) echo "Aborted. Update README.md (or confirm it is still true), then publish again."; exit 0 ;;
    esac
  else
    echo "! The README has not been confirmed against the commits above, and there is no" >&2
    echo "! terminal to ask. Read it against them, then re-run with --readme-reviewed." >&2
    exit 65
  fi
  echo
fi

# --- 1. export (this is where the leak check runs) ---------------------------
# export.sh exits 2 on a leak; set -e turns that into an abort here, before the
# public repo is touched at all.
bash "$SCRIPT_DIR/export.sh" "$WORK/export"
echo

# --- 2. clone the public repo ------------------------------------------------
echo "Cloning public repo..."
if ! git clone --quiet "$PUBLIC_REMOTE" "$WORK/public" 2>"$WORK/clone.err"; then
  cat "$WORK/clone.err" >&2
  echo "! Could not clone $PUBLIC_REMOTE" >&2
  echo "! If the repo does not exist yet, create it first (--add-readme gives it a" >&2
  echo "! default branch, which a review PR needs as its base):" >&2
  echo "!     gh repo create <repo> --public --add-readme" >&2
  exit 1
fi

# A brand-new empty repo clones with no commits; make sure we are on a branch.
cd "$WORK/public"
if ! git rev-parse --verify -q HEAD >/dev/null; then
  git checkout -q -b main 2>/dev/null || true
  echo "  (public repo is empty — this will be its first commit)"
fi

# --- 3. sync ------------------------------------------------------------------
# --delete makes the public repo mirror the export exactly: a file removed from
# the allowlist disappears publicly instead of lingering. --exclude .git keeps
# the public history (that is the whole point of this script).
#
# CHANGELOG.md is excluded because it is GENERATED INTO the public repo and lives
# only there: it accretes one entry per release, so it is a property of the
# published history rather than of any single export. Without the exclusion
# --delete would remove it on every run and the file could never accumulate.
rsync -a --delete --exclude '.git' --exclude 'CHANGELOG.md' "$WORK/export/" "$WORK/public/"

# Tell a GitHub Actions caller whether anything actually changed, so it can skip
# opening an empty PR. Harmless and invisible outside CI ($GITHUB_OUTPUT is unset).
signal_changed () { [ -n "${GITHUB_OUTPUT:-}" ] && echo "changed=$1" >> "$GITHUB_OUTPUT"; return 0; }

git add -A
if git diff --cached --quiet; then
  signal_changed false
  echo
  echo "No changes — public repo is already up to date."
  # Metadata still gets a pass: topics and description live in GitHub's database,
  # not in the tree, so they can drift from config/publish.local while every file matches.
  # Exiting here would make a topics-only edit impossible to apply.
  if [ "$DRY_RUN" -ne 1 ] && [ -z "$BRANCH" ]; then sync_metadata; fi
  exit 0
fi
signal_changed true

# --- 3b. release: version + changelog ----------------------------------------
# A release is a deliberate act, exactly like the publish it rides on. So:
#
#   --yes (CI)  keeps the current version. A machine syncs content; it does not
#               decide that content is a release.
#   --branch    carries no release either. The branch is a proposal that may never
#               merge, and a tag pointing into an abandoned branch is worse than no
#               tag: it is a permanent claim about a version that never shipped.
#
# The changelog gains an entry ONLY when a version is cut. That is what keeps it a
# list of releases rather than a second, staler copy of the git log.
RELEASE=""
LEVEL="${VERSION_ARG:-}"

if [ -n "$BRANCH" ] && [ -n "$LEVEL" ]; then
  echo "  (--version ignored: --branch publishes a proposal, not a release)"
  LEVEL=""
elif [ -z "$LEVEL" ] && [ -z "$BRANCH" ] && [ "$ASSUME_YES" -ne 1 ] \
     && ( : </dev/tty ) 2>/dev/null; then
  # Open /dev/tty to test it: `-r` passes in a shell with no controlling terminal (an
  # agent, a cron job) and the read below then fails. Without a terminal, keep the version.
  CURRENT_V="$(bash "$SCRIPT_DIR/version.sh" current)"
  echo
  echo "Current version: $CURRENT_V"
  echo "  patch  fixes and wording       minor  new behaviour, absorbed by a pull"
  echo "  major  forks must act          keep   publish without cutting a release"
  printf 'Release as? [patch/minor/major/keep] '
  read -r LEVEL </dev/tty
fi

case "$LEVEL" in
  ""|keep|k|n|N) RELEASE="" ;;
  major|minor|patch)
    RELEASE="$(bash "$SCRIPT_DIR/version.sh" bump \
                 "$(bash "$SCRIPT_DIR/version.sh" current)" "$LEVEL")"
    ;;
  *)
    if bash "$SCRIPT_DIR/version.sh" validate "$LEVEL"; then
      RELEASE="$LEVEL"
    else
      echo "! not a level or a version: '$LEVEL' (want major, minor, patch, keep or X.Y.Z)" >&2
      exit 64
    fi
    ;;
esac

if [ -n "$RELEASE" ]; then
  # Refuse to reuse a tag. The public repo is the record of what was released, and
  # unlike a commit a MOVED tag rewrites what an existing clone already resolves to
  # -- the record would not merely gain an error, it would lose the truth.
  if git rev-parse -q --verify "refs/tags/v$RELEASE" >/dev/null 2>&1; then
    echo "! v$RELEASE is already tagged on the public repo. Pick a higher version." >&2
    exit 1
  fi
  printf '%s\n' "$RELEASE" > "$WORK/public/VERSION"

  # Entries cover everything since the LAST RELEASE, not since the last publish:
  # several publishes can sit between two tags, and a since-last-publish range
  # would silently drop every change but the most recent.
  PREV_TAG="$(git tag -l 'v*' --sort=-v:refname | head -1)"
  REL_FROM=""
  if [ -n "$PREV_TAG" ]; then
    REL_FROM="$(git log -1 --format=%B "$PREV_TAG" 2>/dev/null \
                | sed -n 's/^Source-commit: \([0-9a-f]\{7,\}\).*/\1/p' | head -1)"
  fi
  ENTRIES=""
  if [ -n "$REL_FROM" ] && (cd "$AI_DIR" && git cat-file -e "${REL_FROM}^{commit}" 2>/dev/null); then
    ENTRIES="$(cd "$AI_DIR" && git log --reverse --format='%s' "${REL_FROM}..HEAD" -- \
                 $EXPORTED_PATHS 2>/dev/null \
               | sed -E 's/#([0-9]+)/item \1/g' | sed 's/^/- /')"
  fi
  [ -n "$ENTRIES" ] || ENTRIES="- Initial tagged release."
  [ -z "$NOTES" ] || ENTRIES="$(cat "$NOTES")"

  # Commit subjects are metadata, so the export's leak check never saw them. The
  # commit-body path below may degrade to a plain message when one is dirty; this
  # one MUST NOT -- a changelog is a permanent file in the tree, so a hit aborts.
  printf '%s\n' "$ENTRIES" > "$WORK/changelog-entry.txt"
  if ! bash "$SCRIPT_DIR/leak-check.sh" --names "$WORK/changelog-entry.txt" >/dev/null 2>&1; then
    echo "! A commit subject in this release carries a personal token, and a changelog" >&2
    echo "! entry is a permanent public FILE rather than a message. Aborting." >&2
    echo "! Reword the private commit, or publish with --version keep." >&2
    exit 2
  fi

  printf '%s\n' "$ENTRIES" \
    | bash "$SCRIPT_DIR/version.sh" changelog \
        "$WORK/public/CHANGELOG.md" "$RELEASE" "$(date +%Y-%m-%d)"

  git add -A
  echo
  echo "Releasing v$RELEASE"
fi

echo
echo "Changes to publish:"
git diff --cached --stat
echo

# --- 3c. fingerprint report -----------------------------------------------------
# The leak check stops identifiers; it cannot judge what the FEATURES say about the author,
# whose name is in LICENSE. So list what this release ADDS (the staged diff, CHANGELOG.md included)
# that matches a `term` in config/fingerprint.local, right before the question below.
# Report only: the words are often legitimate, and the reader decides (checklist item 9).
git diff --cached -U0 --no-color | awk '
  /^\+\+\+ b\// { f = substr($0, 7); next }
  /^\+/ && !/^\+\+\+/ { print f ": " substr($0, 2) }' > "$WORK/added-lines.txt"
echo
echo "Fingerprint report (lines this release adds):"
FP_OUT="$(bash "$SCRIPT_DIR/leak-check.sh" --fingerprint "$WORK/added-lines.txt")"
printf '%s\n' "$FP_OUT"
if [ "$ASSUME_YES" -eq 1 ] && printf '%s' "$FP_OUT" | grep -q 'FINGERPRINT:'; then
  echo "  ! --yes: these lines were not read by a person. Read them before the next publish."
fi
echo

if [ "$DRY_RUN" -eq 1 ]; then
  echo "Dry run — stopping here. Nothing was pushed."
  exit 0
fi

# --- 4. confirm, commit, push -------------------------------------------------
if [ "$ASSUME_YES" -ne 1 ]; then
  printf 'Push these changes to %s? [y/N] ' "$PUBLIC_REMOTE"
  read -r reply </dev/tty
  case "$reply" in
    [yY]|[yY][eE][sS]) ;;
    *) echo "Aborted. Nothing was pushed."; exit 0 ;;
  esac
fi

# Record which private commit this public state came from. The SHA is
# meaningless without access to the private repo, so it leaks nothing, but it
# answers "which version is this?" when the two drift.
SRC_SHA="$(cd "$AI_DIR" && git rev-parse --short HEAD 2>/dev/null || echo unknown)"

# Build the public commit message from the private commit subjects since the last
# publish, so the public history says what changed instead of repeating one line.
#
# Three constraints make this less trivial than it looks:
#   1. Only commits touching EXPORTED paths belong here. A roadmap or session-log
#      commit changed nothing publicly, and its subject is private.
#   2. A commit subject is metadata, so the export's leak check never saw it.
#      Scan the generated text before it becomes a permanent public commit --
#      this is exactly the class of leak that has bitten this pipeline before.
#   3. Subjects reference private roadmap items by number. On a public repo "#29"
#      auto-links to an issue that does not exist, so the marker is neutralised
#      to plain words rather than left to render as a broken link.
BODY=""
SUBJECT="Sync AI OS framework"

# Where the next publish learns what it last published from. Read the whole
# message, not just the subject: the marker moved into a trailer when the subject
# became the change itself. The second pattern reads the older in-subject form,
# so the chain survives commits made before this change.
LAST_SRC="$(git log -1 --format=%B 2>/dev/null \
            | sed -n 's/^Source-commit: \([0-9a-f]\{7,\}\).*/\1/p' | head -1)"
[ -n "$LAST_SRC" ] || LAST_SRC="$(git log -1 --format=%s 2>/dev/null \
            | sed -n 's/.*(source \([0-9a-f]\{7,\}\))$/\1/p')"

if [ -n "$LAST_SRC" ] && (cd "$AI_DIR" && git cat-file -e "${LAST_SRC}^{commit}" 2>/dev/null); then
  CAND="$(cd "$AI_DIR" && git log --reverse --format='%s' "${LAST_SRC}..HEAD" -- \
            $EXPORTED_PATHS 2>/dev/null \
          | sed -E 's/#([0-9]+)/item \1/g')"
  if [ -n "$CAND" ]; then
    printf '%s\n' "$CAND" > "$WORK/msg.txt"
    # Subjects are written for you, so they also carry how you use the OS ("import the
    # wearable history"). A subject that matches a fingerprint term degrades the message
    # like a name does: the files are reviewed above, a message is not.
    if bash "$SCRIPT_DIR/leak-check.sh" --names "$WORK/msg.txt" >/dev/null 2>&1 \
       && ! bash "$SCRIPT_DIR/leak-check.sh" --fingerprint "$WORK/msg.txt" | grep -q 'FINGERPRINT:'; then
      N="$(printf '%s\n' "$CAND" | grep -c . || true)"
      if [ "$N" -eq 1 ]; then
        # One change: let it BE the subject, so `git log --oneline` is readable.
        SUBJECT="$CAND"
      else
        SUBJECT="Sync AI OS framework ($N changes)"
        BODY="$(printf '%s\n' "$CAND" | sed 's/^/- /')"
      fi
    else
      echo "  (commit subjects held a personal token or fingerprint term — using the plain message;"
      echo "   the published FILES are unaffected, only this message)"
    fi
  fi
fi

if [ -n "$NOTES" ]; then
  SUBJECT="Sync AI OS framework"
  [ -n "$RELEASE" ] && SUBJECT="Release v$RELEASE"
  BODY="$(cat "$NOTES")"
fi

# Source-commit is a trailer, not part of the subject, so the subject is free to
# carry the change. publish.sh reads it back on the next run -- and a release reads
# it off the PREVIOUS TAG's commit to find what range the changelog entry covers,
# which is why the trailer matters more than it looks.
TRAILERS="Source-commit: $SRC_SHA"
[ -n "$RELEASE" ] && TRAILERS="$TRAILERS
Version: $RELEASE"

if [ -n "$BODY" ]; then
  git -c "user.name=$PUBLIC_GIT_NAME" -c "user.email=$PUBLIC_GIT_EMAIL" \
      commit -q -m "$SUBJECT" -m "$BODY" -m "$TRAILERS"
else
  git -c "user.name=$PUBLIC_GIT_NAME" -c "user.email=$PUBLIC_GIT_EMAIL" \
      commit -q -m "$SUBJECT" -m "$TRAILERS"
fi

# An annotated tag carries a TAGGER, which is commit metadata by another name and
# is invisible to every file-level check -- so it is pinned exactly like the commit
# identity above, and for the same reason.
if [ -n "$RELEASE" ]; then
  git -c "user.name=$PUBLIC_GIT_NAME" -c "user.email=$PUBLIC_GIT_EMAIL" \
      tag -a "v$RELEASE" -m "AI OS v$RELEASE"
fi

if [ -n "$BRANCH" ]; then
  # Force is correct here and only here: the sync branch is a machine-owned
  # mirror of the current export, rebuilt from scratch each run. It is never the
  # default branch, so no human work can be sitting on it to lose.
  git push -q --force origin "HEAD:refs/heads/$BRANCH"
  echo
  echo "Pushed to branch '$BRANCH' on $PUBLIC_REMOTE."
  echo "Open a PR from it to review the public diff before it lands."
  # Deliberately no metadata sync here: the branch is a proposal, and topics
  # would take effect on the live repo before anyone approved it.
else
  # One push for both refs: a tag that lands without its commit, or a commit whose
  # tag failed separately, leaves the public record in a state nothing here fixes.
  if [ -n "$RELEASE" ]; then
    git push -q origin HEAD "refs/tags/v$RELEASE"
  else
    git push -q origin HEAD
  fi
  echo
  echo "Published. $PUBLIC_REMOTE is now at $(git rev-parse --short HEAD)."

  # Bump the private VERSION only now. The write is the LAST thing that happens,
  # so an aborted or failed push leaves this repo claiming the older version --
  # which is the true one, because nothing was released.
  if [ -n "$RELEASE" ]; then
    printf '%s\n' "$RELEASE" > "$AI_DIR/VERSION"
    echo "Tagged v$RELEASE. _AI/VERSION is now $RELEASE -- commit it."

    # A PUSHED TAG IS NOT A GITHUB RELEASE. A Release is a separate object, created
    # through the API, carrying a title and notes; the repo page lists those under
    # "Releases". With tags alone the page reads "N tags", which is the presentation of
    # somewhere nobody ships from, not of a project with versions a fork can rely on.
    #
    # The notes are the changelog section this run just wrote, read back from the file
    # rather than rebuilt -- one statement, one place, so the two cannot drift.
    #
    # Best-effort, and deliberately so: the commit and the tag are already public, so a
    # missing `gh` or a token without release scope must not be reported as a failed
    # publish. It prints how to finish by hand instead.
    if command -v gh >/dev/null 2>&1; then
      # index()==1 rather than a regex: a version is full of dots, and `.` in a pattern
      # would match a character that is not there.
      awk -v h="## v$RELEASE " '
        index($0, h) == 1 { inside = 1; next }
        inside && /^## /  { exit }
        inside            { print }
      ' "$WORK/public/CHANGELOG.md" > "$WORK/release-notes.md"
      RELEASE_REPO="$(printf '%s' "$PUBLIC_REMOTE" | sed -e 's|.*github.com[:/]||' -e 's|\.git$||')"
      if gh release create "v$RELEASE" --repo "$RELEASE_REPO" \
           --title "v$RELEASE" --notes-file "$WORK/release-notes.md" >/dev/null 2>&1; then
        echo "Created the GitHub Release for v$RELEASE."
      else
        echo "! The tag is pushed, but creating the GitHub Release failed." >&2
        echo "! Finish it by hand: gh release create v$RELEASE --repo $RELEASE_REPO \\" >&2
        echo "!   --notes-file <the CHANGELOG.md section for v$RELEASE>" >&2
      fi
    else
      echo "! gh CLI not found: v$RELEASE is tagged but has no GitHub Release." >&2
    fi
  fi
  sync_metadata
fi
