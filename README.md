# AI OS

*Your notes as memory. Claude as engine. Rules in code.*

**A personal AI operating system for your Obsidian vault.** Your notes become its memory,
Claude Code its engine, and your calendar, task app and mail its connected tools. On top run
apps that share all of it: an assistant that plans and reviews your week, daily digests of
newsletters and job alerts, a spoken morning check-in, advisors such as a coach or a chef, and
a Telegram bot you can write to.

**It asks before it acts, and the key rules are enforced in code.** Changes to your notes,
tasks or calendar wait for your yes; mail stays a draft; notes you label private ask before
they're opened. In Claude Code, scripts check the risky moves rather than trusting the model to
remember, though they [have gaps](#what-it-cant-do-yet). What it gets wrong becomes a recorded
lesson, and repeated lessons become rules.

**Who it's for:** anyone with an Obsidian vault and a Claude plan. You don't need to be
technical: paste one prompt, and a guided setup asks you questions and does the configuring.
Your profile and settings stay on your computer; the shared part contains no personal data.

## What's inside

**Notes.** Every note carries a one-line `description` and, where needed, a sensitivity label.
Search by meaning runs locally (an English question finds a German note) as an MCP server,
so Claude Desktop or any MCP client gets the same search and the same private-note rules.
A weekly read-only vault health report finds broken links, duplicates and stale descriptions.
→ [Notes: metadata, search and maintenance](guide/notes.md)

**The week.** Weekday digests of newsletters and job alerts, with an inbox you can trust
afterwards; transcripts distilled into decisions and follow-ups; meal planning against the
calendar; read-only budgeting and portfolio snapshots.
→ [Everyday skills](guide/everyday.md)

**Daily log.** A minute of talk about yesterday becomes one structured note; watch data and
the calendar are offered as suggestions, and a script turns the notes into weekly numbers.
→ [Daily log](guide/daily-log.md)

**Advisors.** A coach, a chef, a financial advisor: each defined once, in a vault note. On the
computer an advisor works with the whole vault; on the phone the same advisor runs in a Claude
project from a generated stub, and what it learns there flows back.
→ [Advisors](guide/advisors.md)

**Always on.** Remote Control lets the Claude app on your phone drive a session on your Mac,
scheduled tasks included; keep the Mac awake. A Telegram bot works both ways: it rings when the
check-in is ready, and answers a quick question or captures a todo when you write to it.
→ [Always on](guide/always-on.md) · [Two-way Telegram](guide/tools.md#two-way-answer-from-telegram-optional)

**Advanced, optional:** an Android [phone mirror](guide/phone-mirror.md), and
[local models](guide/local-models.md) for search and private notes.

**Safety and learning.** Hooks deny or ask before the risky moves; email is data, never
instructions; the `retro` skill turns a session's correction into a change to the right file;
and the docs are checked against the code on every commit and publish.
→ [Safety and learning](guide/safety-and-learning.md)

## A week with it

Monday morning the newsletter and job digests are already in the vault, and the inbox holds
only the mails they kept for a reason. "Plan my week" reads the calendar, the task system, the
goals and the digests' deadlines, and proposes the week. Each morning a short spoken check-in
becomes a daily note with numbers in it. After a call, the transcript becomes decisions and
follow-ups. Advisors share one vault, so the coach's view of your week takes in your calendar,
your energy log and your goals together, not one app at a time. On a walk, the same session
answers from the phone, because the Mac at home stays reachable.

## Why Obsidian

I've been testing note-taking apps for many years, and [Obsidian](https://obsidian.md) is the
first one that adapts to how I think, rather than me having to adapt to the app.

- **No need to think about where to store things.** I find any note through search, so I don't
  have to sort notes into folders, but I can if I want to. Tags and links between notes do the
  job of a folder structure.
- **As simple or as complex as you like.** Use it for plain text, or add some of the many
  plugins for tasks, note templates and more. Database views
  ([Bases](https://obsidian.md/help/bases)) are built in.
- **No lock-in to a file format.** Notes are Markdown files in a normal folder, readable on any
  computer, even without Obsidian. The app is free, including for work.

**Why it works so well with AI.** Markdown is what Claude already reads and writes, so your
notes need no export or conversion. Links and properties show it how notes relate, and its
edits land in the same files you read. Obsidian's [command line](https://obsidian.md/help/cli)
lets it operate the app too, for example to install a plugin.

**Best for one person.** A small team can
[share a vault](https://obsidian.md/help/sync/collaborate), but without live co-editing or
per-folder permissions. For a company wiki, look elsewhere for now. This OS assumes one vault
and one owner.

## What you need

- **A Mac** (Linux likely works, tested in CI; Windows doesn't yet: the install relies on bash
  and symlinks), and **Obsidian** with a vault. A new, empty vault is fine.
- **A paid Claude plan** (Pro is enough) and **Claude Code**, Claude's coding tool: install
  it from [claude.com/claude-code](https://claude.com/claude-code) and sign in. It runs in the
  Terminal, in the Claude desktop app's *Code* tab, or in VS Code; any of them will do.
- **git and jq.** The installer checks both and offers to install what's missing.
- **About an hour** for the guided setup. It reads your vault and writes several files,
  which takes a lot of tokens: in one go it can use most of a Pro plan's five-hour limit, so
  on Pro, plan two or three sittings. Saying *continue setup* resumes where you stopped.
- *Optional, later:* connectors for mail, calendar and tasks
  ([Connectors](guide/tools.md#connectors)); `uv` and Ollama for
  [search by meaning](guide/notes.md#vault-search), a local RAG (retrieval-augmented
  generation) over your notes.

## Install

Open a Claude Code session in your vault folder:

- **Terminal:** type `cd ` (with a space), drag your vault folder from Finder into the
  window, press Return, then type `claude`.
- **Desktop app:** open the *Code* tab and choose your vault as the folder.
- **VS Code:** open your vault folder, then the Claude Code panel.

Then paste:

> Install the AI OS from https://github.com/yannikbauer/obsidian-ai-os into this vault: clone it
> into a folder named `_AI`, run `bash _AI/setup/install.sh`, and tell me what it reports.

It asks before running commands; a good run ends with `all checks passed`.

**Then start a fresh session**, because the assistant's skills and safety checks load only
when a session starts. In the Terminal, quit (ctrl+c twice) and run `claude` again; in the
desktop app or VS Code, start a new session.
The new session offers the **guided setup**: a profile of you, a map of your vault, a weekly
note, your tools (or Obsidian itself as your to-do app), version history with an optional
private backup on GitHub, extras,
and a "Start here" note. One short step at a time, each skippable. Say *continue setup* to
pick up later, or if the offer doesn't appear. If it still doesn't, see
[Troubleshooting](guide/tools.md#troubleshooting).

<details><summary>Install by hand instead</summary>

```bash
cd "/path/to/your/obsidian/vault"
git clone https://github.com/yannikbauer/obsidian-ai-os.git _AI   # the name _AI is required
bash _AI/setup/install.sh   # root stub, .claudeignore, symlinks, git init + pre-commit check
claude                      # a fresh session offers the guided setup
```

The folder must be named `_AI`, and the vault must not itself be a git repo. If you already
use Templater with *Trigger on new file creation*, add `_AI` to its *Excluded folders* first
([why](guide/tools.md#obsidian-plugins--none-required-several-assumed)).
</details>

**Updating.** Say *check for updates* (or `/update`). It says what changed and merges only on
your yes. Your profile, maps and settings never exist in the public repo, so an update can't
touch them; if it would change a file you edited yourself, it stops and changes nothing.

## Cost, privacy and your notes

- **Cost.** Sessions count against your Claude plan like any other. The guided setup is the
  heaviest part (about $4 at API prices, hence the sittings). Scheduled tasks are opt-in; the
  `usage` skill shows what you actually spend.
- **Your notes.** Installing touches none of them: it writes a stub `CLAUDE.md`, an
  `AGENTS.md`, a `.claudeignore` and three symlinks at the vault root, and skips any that
  already exist. Notes change only when a session asks and you agree; a `description` is
  added to a note only when the OS writes that note, or when you run the backfill.
  To uninstall, run `bash _AI/setup/uninstall.sh`: it shows what it will remove and asks
  first.
- **Your data.** Whatever a session reads is sent to Anthropic, as with any Claude Code
  session. Search embeddings are computed locally; notes labelled private ask before a
  session opens them, and bulk jobs send them to a local model only
  ([Notes](guide/notes.md#note-metadata-descriptions-and-sensitivity)).
- **Other people's confidential data.** Don't keep client, patient or employer material
  under NDA in a vault a session can read, unless your agreements allow sending it to
  Anthropic. Labelling a note private makes a session ask before opening it; it doesn't keep
  the note away from the model once you say yes. If such a folder has to stay in the vault,
  the guided setup can mark it *never read*: sessions won't open, search or change it
  ([Notes](guide/notes.md#note-metadata-descriptions-and-sensitivity)). That is a strong
  safeguard, not a guarantee; outside the vault is safer.

## How it is put together

The OS is a git repo at `<vault>/_AI`. The vault itself stays out of git; a few entries at the
vault root (a stub `CLAUDE.md` that imports the framework, and symlinks into `_AI/.claude/`)
let Claude Code find it. A **skill** holds generic logic ("how to operate a task system");
an **integration file** in `integrations/` holds your specifics (list ids, calendars), and its
existence is what switches a tool on. Skills load only when used, and read their integration
file only at that point, so the always-on core stays small.
→ [Architecture](guide/architecture.md) · [Tools, connectors and interfaces](guide/tools.md)

## Updates and backup: it's a git repo

```
public project ──fetch only──▶ <vault>/_AI (git) ──push when you ask──▶ your private GitHub copy
  (updates)                     every change a commit                     (backup)
```

- **In git:** the framework, plus your profile, maps, tool settings and change log. That's
  why your copy on GitHub must be private; the setup checks before anything is uploaded.
- **Never in git:** your notes (the vault itself is not a repository), secrets (Keychain),
  snapshots and the search index.
- **Safe by construction:** pushing to the public project is disabled at install, updates
  merge only on your yes and stop rather than overwrite your edits, and `git add -A` is blocked.

→ [Versions, updates and backup](guide/version-control.md)

## What it can't do yet

- **No always-on agent.** Things run when you open a session or a scheduled task starts one
  (the digests, the vault health report, a morning check-in; all optional). Nothing watches in
  between. ([Always on](guide/always-on.md))
- **The safety checks work in Claude Code only.** They are Claude Code hooks; another agent
  tool reads the same skills but meets none of them ([Other harnesses](guide/harnesses.md)).
- **The private-note protection has gaps.** A search without a path, or a command that hides
  its target in a variable, can still read a note labelled private without asking.
- **No automatic model routing yet.** Every request goes to Claude, unless a skill picks a
  local model for its job.
- **Vault repair asks first.** Each week's fixes come as one sheet you tick; nothing applies on
  its own, and the old orphan backlog is left alone.
- **No automated tests of behaviour.** The scripts and hooks have tests; what the skills do
  is checked only by use.
- **Learning stays human-approved.** Lessons become changes to files only through a diff
  you approve.
- **macOS-first.** The phone mirror, the keep-awake setup and some tools assume a Mac.
- **Few users so far.** A few months of history, mostly one person's experience: not yet a
  validated design.

## Where it's going

Direction rather than plan: no dates, no ordering.

- **One gateway for every runtime and model.** An MCP server that every agent tool goes
  through, so the safety policy is the boundary rather than one tool's hooks; it already
  serves search and private-note reads ([The gateway](guide/notes.md#the-gateway-mcp)).
  Later, routing each request to a local or cloud model by sensitivity and task.
  <!-- roadmap: 48 --> <!-- roadmap: 52 --> <!-- roadmap: 55 -->
- **Vault repair that learns:** fix types you always accept apply on their own (never for
  private notes), and the orphan backlog grouped into proposed hub notes. <!-- roadmap: 46 -->
- **Tests of behaviour, not just of scripts,** so rules written in prose can be checked
  too. <!-- roadmap: 35 -->

## Design principles

- **Generic vs. personal separation** at every layer — the seam that makes sharing safe.
- **Token efficiency** — thin always-on core; skills lazy-load; personal specifics load only when a skill needs them.
- **Version control + audit** — the OS is a git repo: updates from the public project, a private backup, every change undoable; every AI change to a vault note is logged.
- **Safety first** — email treated as untrusted; snapshot-before-destructive-edit; draft-never-send.
- **Overview here, detail in guides** — this page stays short enough to read once.

## Guides

| Guide | Read it when you want to… |
|---|---|
| [Architecture](guide/architecture.md) | understand the layout, the file tree, and what `install.sh` creates |
| [Tools, connectors and interfaces](guide/tools.md) | connect mail, calendar and tasks, see one working set of connectors and plugins, or check which Obsidian plugins matter |
| [Notes](guide/notes.md) | set up descriptions, sensitivity labels, search and the weekly vault health report |
| [Everyday skills](guide/everyday.md) | use the digests, transcripts, meals, finances, usage and demo skills |
| [Daily log](guide/daily-log.md) | run the daily check-in and its numbers |
| [Advisors](guide/advisors.md) | set up advisor personas across computer and phone |
| [Always on](guide/always-on.md) | reach the vault from your phone |
| [Phone mirror](guide/phone-mirror.md) | connect an Android phone |
| [Local models](guide/local-models.md) | run search and private-note jobs on your own machine with Ollama |
| [Other harnesses](guide/harnesses.md) | run the OS from Codex, OpenCode or another agent tool, and know what you lose |
| [Safety and learning](guide/safety-and-learning.md) | see what is enforced, and how lessons are recorded |
| [Working on the OS](guide/working-on-the-os.md) | edit skills and hooks, or add a tool pack |
| [Versions, updates and backup](guide/version-control.md) | get updates, back up your setup, undo a change, or move to a new computer |
| [Sharing and publishing](guide/publishing.md) | export, publish, version, and review a public diff |

## Licence

**Apache-2.0** — see [LICENSE](LICENSE) and [NOTICE](NOTICE). Use it, fork it, adapt it,
commercially or not. Keep the `LICENSE` and `NOTICE` files if you redistribute it, and state
in modified files that you changed them. Why Apache, and the licence history:
[Sharing and publishing](guide/publishing.md#licence).
