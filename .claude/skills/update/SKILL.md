---
name: update
description: Update the AI OS itself from the public repo it was installed from - check whether a new version exists, say in plain words what changed, and on a yes merge it in without touching personal files (profile, maps, integrations, config, history). Stops cleanly and changes nothing when an update would collide with the user's own edits. Trigger on "/update", "update the OS", "update the AI OS", "check for updates", "is there a new version?", "pull the latest version", "what's new in the OS?".
---

# Update

The user's `_AI/` is a clone of the public OS repo. `install.sh` made that repo the remote
`upstream` (fetch-only). Personal files never exist upstream, so an update cannot reach them.
The one thing that can collide is a **shipped** file the user edited themselves, a skill they
tuned, say. The script below finds those before anything moves.

The mechanics live in `_AI/tools/os-update.sh` (tested); this skill is the conversation around
it. Run it from `_AI/`. An update is a **merge**, never a rebase or reset: the user's own
commits stay as they are and one merge commit records the update.

## 1. Check

Run `_AI/tools/os-update.sh check`. It fetches and prints `key=value` lines. Then by `state`:

- **`up-to-date`**: one line ("You're on the latest version, <current>."). Done.
- **`no-upstream`**: this install doesn't track the public repo. Either it *is* the source the
  public repo is exported from (the author's install: nothing to update from), or the remote
  was removed. Say which looks likely. Offer to add it only on a yes, with the URL from the
  README's install section: `git remote add upstream <url>` then
  `git remote set-url --push upstream DISABLED-upstream-is-the-public-OS-repo-fetch-only`.
- **`unrelated`**: the public repo's history no longer matches this install (it was recreated).
  Stop. Don't force anything; explain, and suggest a fresh install next to this one with the
  personal files copied over, as a session of its own.
- **`available`**: go on to step 2.

A fetch error means no network or no access to the repo: say so in one line and stop.

## 2. Explain, then ask

- **What changed.** Read `CHANGELOG.md` from upstream (`git show upstream/main:CHANGELOG.md`)
  and summarise the entries newer than `current`, in plain words, at most five lines. Without a
  changelog, summarise `git log --oneline HEAD..upstream/main` instead.
- **`major=yes`**: this update needs something done by hand. Name exactly what the changelog
  says, before asking.
- **`both_changed`** (files the user and the update both changed): name them and say what
  that means: "You've edited these yourself, and the update changes them too. I'll try; if
  the two collide, I stop and nothing changes."
- **`dirty`** (unsaved edits in files the update touches): the update can't run over them.
  Offer to commit them first, staging those paths by name (never `git add -A`), or stop.

Then ask once: "Update from <current> to <latest>?"

## 3. Apply

On a yes, run `_AI/tools/os-update.sh apply`.

- **`state=updated`**:
  1. Run `bash _AI/setup/install.sh`. It is safe to re-run: it adds what the new version
     needs (new settings files, links) and never overwrites anything. It ends with
     `all checks passed`; a failing check is worth reading out.
  2. If a private `origin` exists (`git remote get-url origin`), offer to back up the update
     there: `git push origin` on a yes.
  3. Tell the user to **restart Claude Code** (type `/exit`, then `claude`): new skills and
     safety checks load only at the start of a session.
  4. Undo, if they ask right away: `git reset --hard ORIG_HEAD` puts it back. It is
     destructive to anything done since, so confirm first.
- **`state=conflict`** (exit 5): nothing changed; the merge was aborted. List the
  `conflicts` files. Offer two ways: keep the user's version for now and update later, or
  go through it together: re-run the merge (`git merge upstream/main`), and for each file
  show both versions side by side, let the user choose or combine, then commit. Never pick a
  side for them.
- **Exit 6** (uncommitted edits): back to step 2's `dirty` handling.

## Never

- Push to `upstream` (its push URL is disabled on purpose), rebase, or `reset --hard`
  unasked.
- Edit personal files (`me.md`, `maps/`, `integrations/`, `config/*.local`, `history/`) as
  part of an update. A new setting the update needs is added by `install.sh` from its
  template, or named to the user.
