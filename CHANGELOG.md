# Changelog

## v1.5.2 — 2026-12-30

- `publish.sh` stops when a file that ships has uncommitted changes, so another session's unfinished work can't slip into a release.
- Publishing guide: how to publish from a clean checkout while other sessions are working in the same folder.

## v1.5.1 — 2026-12-30

- README: a new section on why this OS is built on Obsidian, why that works well with AI, and where it stops fitting (teams and company wikis).
- README: rewritten introduction, which now says plainly that the safety checks work in Claude Code and have gaps; "Recommended companions" removed, since the tools guide covers it.
- New `remote-control` skill: switch Remote Control on for a scheduled run from a session you have open.
- Weekly review and planning open with a run sheet of the steps, so you can cut what you don't need.

## v1.5.0 — 2026-12-10

**Two-way Telegram.** The AIOS bot now answers back. `tools/telegram-inbox.py` is a small background service (launchd) that long-polls the bot, so nothing on your Mac is exposed: only your own chat is answered, `ping` checks it is alive, and anything else goes to a narrow Claude run that answers a quick question about notes, tasks or the calendar, or captures a todo. Nothing private is sent back over Telegram. Setup, including Full Disk Access for vaults under Documents: guide/tools.md, "Two-way".

**Waking a scheduled task from the phone.** The desktop app serves the vault folder over Remote Control, so the phone can always start a new session there and ask it to wake a scheduled run and switch Remote Control on for it. Documented in guide/always-on.md; the check-in reminder and `rc` point at it.

**README.** "A week with it" and "What's inside" now come first, before requirements and install.

Also: the installer's launchd template takes the real python3 path, and uninstall names any agent that runs a script in `_AI/`.

## v1.4.2 — 2026-12-09

Installer on Linux: when jq is missing, the installer now names the package manager (`sudo apt install jq`) instead of telling you to install Homebrew with a Mac password. The post-install check gives the Linux command too. A test covers the Linux case.

## v1.4.1 — 2026-12-09

README: vault search is now described where it lives. Search by meaning runs as a local MCP server, so Claude Desktop or any other MCP client gets the same search and the same private-note rules, not only Claude Code.

## v1.4.0 — 2026-12-09

- **Vault repair.** New `tools/vault-repair.py`: the weekly run now ends with one fix sheet instead of a bare report. It proposes retargets for broken links (name matching plus the search index), a hub note and heading for each new orphan, tag renames to the majority spelling, and refreshed descriptions for stale ones. You tick lines (in Obsidian or in the session) and `apply` writes only those, after a dry run, refusing read-only zones, Templater and tasks blocks, and any note that changed since the proposal. Every change is snapshotted and logged. Private-labelled notes are never pre-ticked.
- Vault health check: table links with an escaped pipe resolve; a link counts as broken only when a near name exists (pages not written yet are counted, not listed); footnote markers like `[[7]](url)` are skipped; an ignore list in `config/vault-health.local`.
- `frontmatter-set.py` now honours move-in-only read-only zones (such as an archive folder).
- Wording: "vault health report" throughout, never a bare "health report".

## v1.3.0 — 2026-12-09

- New guide, *Versions, updates and backup*: the OS is a git repo with the public project as a fetch-only `upstream` for updates and your own private GitHub copy as `origin` for backup. What is tracked, what never is (your notes, secrets, snapshots, the search index), everyday phrases, moving to a new computer, and plain-git commands.
- README: a short "Updates and backup: it's a git repo" section with a diagram.
- Guided setup: step 5 is now "Backup and version history", with an optional under-the-hood line for people who code.
- Installer: on a restore from your private copy, it says how to get updates back.

## v1.2.2 — 2026-12-08

- Installer: the closing text says how to start a new session in each app (desktop app or VS Code: start a new session; Terminal: ctrl+c twice, then `claude`), not only the Terminal command.
- Uninstall: when it keeps a `.claudeignore`, it names the extra lines, so you can tell your own folders from the ones the guided setup excluded.
- The guided setup offer no longer comes with a second greeting when you open with "hi".

## v1.2.1 — 2026-12-08

- `setup/uninstall.sh`: the list of leftovers now names only this vault's scheduled tasks and Keychain keys. Both are shared across the Mac, so with two vaults it used to point at the other vault's live tasks and search key. Found in a real uninstall and reinstall test.

## v1.2.0 — 2026-12-08

- Optional phone notifications through a send-only Telegram bot, by two routes: an n8n workflow that Claude Code calls as an MCP tool (shipped as `templates/n8n/telegram_push.json`), or `tools/telegram-push.sh` when n8n is not running. Tokens stay in the macOS Keychain.
- New "Phone notifications (Telegram, optional)" section in the tools guide: bot setup, n8n in Docker bound to localhost, importing the workflow, and registering it with Claude Code.
- New hook `guard-web-curl.sh`: web reads go through WebFetch instead of `curl`/`wget`, which ends a flood of permission prompts without allowing curl (which could send data anywhere). Local addresses such as n8n on localhost are untouched.

## v1.1.0 — 2026-12-08

- Install from the Terminal, the Claude desktop app or VS Code; the README explains why a Pro plan should spread the guided setup over two or three sittings, and edge cases moved to a Troubleshooting section in the tools guide.
- The installer checks for git and jq before writing anything and offers to install what is missing (Apple's installer for git, `brew install jq`); it never runs the Homebrew installer itself.
- New `setup/uninstall.sh`: shows what it will remove and asks first, removes only the installer's own files at the vault root, moves `_AI` to the Trash, never touches notes, and lists what it cannot remove.
- README: search by meaning described as a local RAG over your notes; "What it can't do yet" rebuilt from the real gaps; "Where it's going" trimmed to direction.
- Neutral labels in the guides for activity data and budgeting.

## v1.0.1 — 2026-12-07

- Fix: the export ran a BSD-only `stat` call, which failed on Linux and turned the release check red. Cut files are now written back in place, keeping their mode on any platform.

## v1.0.0 — 2026-12-07

First release meant for people other than its author: install it into your own vault and a guided setup takes you from there.

- Guided setup (onboarding skill): welcome, about you, your vault, a weekly rhythm with its plugins, your tools, a private backup, extras, and a "Start here" note. One short step at a time, each skippable, resumable with "continue setup". The first session after install offers it.
- Install: a paste-ready prompt to let Claude do it, restart guidance for current Claude Code versions, the public repo set as a fetch-only `upstream` so nothing private can be pushed to it, no read-only zones or weekly vault-health findings until you choose them.
- Updates: "check for updates" (or /update) says what changed upstream and merges only on your yes; a conflict with your own edits stops it and changes nothing (tools/os-update.sh).
- Privacy: "never read" folders for other people's confidential records (tools/never-read.py, offered in setup); notes labelled private or secret are read only through the vault server's consent dialog, and shell or Grep reads of them are denied.
- Obsidian as your to-do app if you have no other; plugins installed through Obsidian's own command line where available; the notes API is used only after it proves it serves this vault.
- jq is found on macOS versions without /usr/bin/jq, so the safety hooks no longer switch off there.
- Tests: an end-to-end install test (tests/e2e-install.sh) and many new hook and tool tests.

## v0.10.0 — 2026-11-12

- Release v0.9.0
- advisors: Book Companion migrated onto the advisors pattern; Goodreads read via Chrome

## v0.9.0 — 2026-11-11

- New guide: Local models. What runs on Ollama today (search embeddings, descriptions for private notes), setup including the context-window variant, why local is the privacy lane rather than the default, and other uses.
- New guide: Other harnesses. What carries over to Codex, OpenCode and similar tools, what does not (the safety hooks are Claude Code only), and how to use one safely today.
- Tools guide: one working set of connectors by role, and recommended Claude Code plugins (superpowers, humanizer, context7, code-review, github). The README's companions section now points there.
- README: links to both new guides; "Where it's going" now covers running beyond Claude Code; two wording fixes from the newcomer review.

## v0.8.0 — 2026-11-11

- The README is now a short overview; the detail lives in guide/: architecture, tools and connectors, notes, everyday skills, daily log, advisors, always on, phone mirror, safety and learning, working on the OS, sharing and publishing.
- New guide content: connecting an Android phone step by step, advisors across computer and phone, keeping a session reachable from the phone (Remote Control and a keep-awake app), and a "Before you install" section on cost, your notes, your data and platforms.
- check-coverage.sh: a README length budget (page and per section), every guide linked from the README, and every relative link and anchor resolving; the file tree is read from guide/architecture.md.
- A first-reader subagent reviews the README as a newcomer during the publish review (checklist item 8).
- leak-check.sh --names scans commit subjects, changelog entries and release notes for the names in your people and advisors maps; publish.sh uses it.
- session-digest.sh no longer counts a subagent's report as a human correction.

## v0.7.0 — 2026-11-11

- Drift checks: a pre-commit hook (setup/git-hooks/pre-commit, wired in by install.sh) runs check-coverage.sh on every commit; publish.sh runs the full test suite first and asks whether the README was read against the commits that changed what it describes (--readme-reviewed for non-interactive runs).
- check-coverage.sh now covers every tools/ entry, setup/ folders, scaffolded maps, the vault-root symlinks, and README "Where it's going" bullets against the roadmap.
- README brought up to date: the agents symlink, the Python tools, scheduled tasks, search in the setup flow, a Daily log section, review-checklist item 7.
- newsletter-digest and job-digest: weekday runs; archive digested mail under a standing permission recorded in the mail integration file, keeping threads worth a look in the inbox with a reason.
- daily-log: offers a missed check-in at session start, a diary link per check-in, schema 2; monthly and quarterly reviews through the advisors skill.
- garmin-export.py: a Garmin Connect export as a daily CSV for a health baseline.
- Answers drawn from vault notes end with a Sources line.
- inject-time.sh hook: the local time on every prompt.
- Weekly review: daily-log line, alerts on created events; archive zones accept moves in.
- Version-controlled scheduled tasks in setup/scheduled-tasks/.

## v0.6.0 — 2026-11-05

- **Advisors: Claude projects as front-ends to the vault.** A new `advisors` skill runs long-lived advisor personas (a coach, a chef, a financial advisor, …) whose prompt lives in one vault note. The Claude Desktop project keeps only a generated stub, a fallback copy and phone copies, and project memory becomes a phone inbox the next linked session empties into the vault. New: `tools/advisor-stub.py`, `templates/advisor-prompt.template.md`, `maps/advisors-map.md` (scaffolded), a README section, and an authority row in the workflow-map template.
- **Daily log.** A new `daily-log` skill turns a spoken daily check-in into one structured daily note whose frontmatter is the data, with optional wearable fields. `tools/daily-log-stats.py` computes weekly lines and group comparisons the same way every time; which fields are sensitive or pre-registered is configured in your own map, not in the script, and `--no-sensitive` fails closed without that list.
- **Vault maintenance.** A new `vault-maintenance` skill and `tools/vault-health.py`: a read-only weekly report on frontmatter that does not parse, missing descriptions, broken links, orphans, tag variants and likely duplicates, plus housekeeping of `_AI/tmp/`. Fixes are proposed and applied only on your word. A SessionStart hook moves stale hook markers to the Trash instead of deleting them.
- **Smaller changes.** The newsletter digest drops its Scout subagent (it found nothing in three real runs); `usage.sh` counts API responses once and includes subagents; the obsidian skill mentions private search hits it left unopened; snapshot paths are spelled out as `_AI/tmp/`.

## v0.5.0 — 2026-11-04

- Record the v0.4.0 release
- description: frontmatter convention (roadmap item 11 phase 1)
- Sensitivity labels: label, don't block (roadmap item 8, item 11)
- frontmatter-polish: propose and review scripts, pilot run (roadmap item 11)
- vault-search: hybrid semantic search over the vault (roadmap item 10)
- vault-search: nudge on Bash grep too, hint when run via python3
- frontmatter polish: JSONL apply mode, subscription auth, prefix glossary
- job-digest: quote frontmatter values that contain ': '
- README: note metadata section (description, sensitivity, frontmatter-polish); refresh Where it's going
- vault-search: redact every note, not only secret ones; README search section
- propose.py: generic wording in the prefix-glossary docstring
- vault-search: external folders move to config; setup step for the index
- vault-search: a killed run's lock no longer blocks indexing for two hours
- guard-mail: exempt Claude Desktop's session-to-session send_message by exact name

## v0.4.0 — 2026-11-03

> **Upgrading from v0.3.0: re-run `bash _AI/setup/install.sh` once after pulling.** This
> release adds `.claude/agents/` (read-only subagents), and the link that makes Claude Code
> discover them is created by the installer. Without it the digest skills stop at their
> reader step rather than read mail in the main session.

**New skills**
- `newsletter-digest`: weekly cross-source digest of email newsletters, with a mid-week update mode, a read-aloud version, an optional web-research Scout section, and an archive question.
- `job-digest`: weekly digest of job-alert mail scored against the user's job search, a cumulative market log, a read-only job-board browser pass on request, and a scheduled Monday run.
- `transcripts`: triage, tidy and distill meeting and voice-memo transcripts, plus a live check of a meeting still running; adds the `transcription` role.
- `meals`: meal-planning logistics around a separate cooking assistant: cooked-meal review, calendar slots, suggestions from recipe notes.
- `finances`: read-only finance snapshots into a sheet, advisor-brief upkeep, and a monthly budgeting-app check.
- `phone`: operate Android apps through a scrcpy mirror (USB or Wi-Fi), read-only by default.

**Subagents**
- `newsletter-reader`, `job-mail-reader`, `scout-researcher`: read-only by construction, so untrusted mail and web text never reach the main session.

**Hooks**
- `guard-collision.sh`: asks before a write or a commit touches a file another session wrote recently.
- `guard-agent-read.sh`: confines a reader subagent's Read to its own saved tool output.
- Every hook is now parse-checked by the test suite (a hook that fails to parse blocks everything it matches).

**Tools**
- `phonemirror.sh` and launcher: start and stop the phone mirror.
- `macwhisper-live.sh`: read a running recording from the transcription app's database.

**Existing skills**
- `personal-assistant`: creates a missing weekly note through the notes app's own command; the Monday plan asks about meals first and mentions the week's job digest.
- `clickup`: clearer rules for resetting the done page and staging the week.

**Pipeline**
- `export.sh` keeps plugin symlinks out of the export and replaces connector ids in agent tool lists with a placeholder.
- `publish.sh` works without a terminal (no prompt, push fails closed) and takes `--notes FILE` for curated release notes.
- The test suite passes on the Linux CI runner again.

## v0.3.0 — 2026-09-10

- Record the v0.2.1 release
- README: name the two .claude/ folders instead of the choice between links
- publish.sh: a release now also becomes a GitHub Release

## v0.2.1 — 2026-09-09

- Record the v0.2.0 release
- Fix the gates on a published clone, and ship CI to the public repo (item 38)

## v0.2.0 — 2026-09-09

> **Upgrading from v0.1.0 takes one command, not just a pull.** `harness/` and `skills/`
> moved into `.claude/`, so the two symlinks a v0.1.0 install created now point at
> directories that no longer exist. A dangling link is silent, and hooks **fail open**, so
> the result is an install that looks fine and enforces none of the safety gates. After
> pulling, run `bash _AI/setup/install.sh`. It repoints stale links and verifies its own
> output; nothing else is needed.

- Record the v0.1.0 release
- README: lead with the architecture; add AGENTS.md as a second entry point
- Resolve the vault root once, and lint what the checks could not see
- Migration phase 0: the ignore rule for .claude/, before anything moves there
- Migration phases 1-2: harness/ and skills/ move into .claude/
- Migration phase 3: keep two symlinks, and say why in the README
- Retro: L019 mechanised, L020 recorded, stale harness/ paths retired
- Lift the item 38 publish hold; drop a product name from a shipped file

## v0.1.0 — 2026-09-08

- Initial tagged release.
