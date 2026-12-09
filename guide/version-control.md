# Versions, updates and backup

The OS is a git repository, and that is a feature rather than a detail: every change to your
setup is a commit you can look up and undo, updates arrive from the public project without
touching your settings, and a private copy on GitHub backs it all up. Your notes are never
part of it. [Back to the README](../README.md)

## Three places, one repository

```
public project ──fetch only──▶ <vault>/_AI (git) ──push when you ask──▶ your private GitHub copy
  `upstream`: updates          every change is a commit                  `origin`: the backup
```

- **`upstream`** is the public project you installed from. The installer renames the clone's
  remote to `upstream` and sets its push address to one no push can reach, so your profile can
  never be pushed to a public repository by accident. It is only ever fetched from.
- **`<vault>/_AI`** is your working copy. The assistant commits its changes to the OS there,
  and you can too.
- **`origin`** is your own copy on GitHub, made in the guided setup's *Backup and version
  history* step. It **must be private**: it holds your profile. The setup checks that before
  anything is uploaded, and uploads only when you say so ("back up my setup").

You can skip GitHub entirely. The history on your computer still works; it just isn't backed
up anywhere else.

## What is in it, and what never is

| In git (and so in your private copy) | Never in git |
|---|---|
| the framework: skills, hooks, tools, guides | **your notes**: the vault outside `_AI/` is not a repository |
| your profile `me.md`, the maps, `integrations/`, `config/*.local` | secrets: tokens and keys live in the macOS Keychain |
| `history/`: the file log, session log and lessons | `tmp/`: snapshots and scratch files |
| | `databases/`: the search index, rebuilt from your notes on demand |

Back up your notes the way you already do (Time Machine, iCloud, Obsidian Sync). Changes the
assistant makes to notes are not commits; they are listed in `history/file-log.md`, which is.

Updates can't touch your settings either: your profile, maps and config files do not exist in
the public project, so there is nothing to merge into them.

## Everyday use

| Say | What happens |
|---|---|
| *check for updates* | fetches `upstream`, says what changed, and merges only on your yes. If an update would change a file you edited yourself, it stops and changes nothing. |
| *back up my setup* | commits what's pending (it shows you what first) and pushes to `origin` |
| *what changed in the OS last week?* | reads the git log and tells you |
| *undo that change* | reverts the commit, which is itself a new commit, so the undo can be undone |

Some safety checks keep the repository clean. Staging everything at once (`git add -A`) is
blocked, because several sessions may be writing at the same time; files are committed by name.
A pre-commit check keeps the OS's description of itself in step with its files.

## On a new computer

1. Install Obsidian and copy your vault over as you normally would, without its `_AI` folder.
2. Clone your private copy into it: `git clone https://github.com/<you>/<name>.git _AI`.
3. Run `bash _AI/setup/install.sh`. It recreates the vault-root entries and checks everything.
4. Say *check for updates*. Your clone has `origin` but no `upstream`; the assistant offers to
   add the public project as `upstream` (fetch-only) on your yes.

## Plain git, if you prefer

```bash
cd "<vault>/_AI"
git log --oneline -20          # recent changes
git show <commit>              # one change in full
git revert <commit>            # undo it, as a new commit
git fetch upstream && git log --oneline HEAD..upstream/main   # what an update would bring
git push origin main           # back up
```

## Troubleshooting

- **"unrelated history" when checking for updates.** Your `_AI` was installed from something
  other than the public project (a local export, say), so git sees no shared past. Reinstall
  from the public repo, or ask the assistant to compare the files instead of merging.
- **"no upstream".** See *On a new computer*, step 4.
- **A push asks for a password.** GitHub wants a sign-in the assistant can't type. In the
  Terminal app run `gh auth login`, then `gh auth setup-git`, and try again.
