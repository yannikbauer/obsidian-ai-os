# AI OS

A personal AI assistant that lives in your Obsidian vault, driven by Claude Code. It learns
who you are, finds its way around your notes, and helps across your notes and whichever
to-do app, calendar and mail you connect: plan the week, review it, digest the inbox, keep
the vault tidy. Every change to your notes, tasks or calendar asks you first.

**Who it's for:** anyone with an Obsidian vault and a Claude plan who wants an assistant
that knows their notes. You don't need to be technical: you paste one prompt, and a guided
setup asks you questions and does the configuring. Your profile and settings stay private
on your computer; the shared part contains no personal data.

This page is the overview. Each feature links to a guide in [`guide/`](guide/).

## What you need

- **A Mac** (Linux likely works; Windows doesn't yet), and **Obsidian** with a vault. A new,
  empty vault is fine.
- **A paid Claude plan** (Pro is enough) and **Claude Code**, Claude's coding tool, which
  runs in the Terminal app: install it from
  [claude.com/claude-code](https://claude.com/claude-code) and sign in. The guided setup is
  tested in the Terminal; the Claude desktop app's *Code* tab works for everyday use.
- **git and jq.** Type `git --version` in the Terminal; if macOS offers to install its
  developer tools, click *Install*. macOS 15 and later include `jq`; on older versions,
  install [Homebrew](https://brew.sh) and run `brew install jq`. The installer checks both.
- **About an hour** for the guided setup. On Pro, spread it over two or three sittings.
- *Optional, later:* connectors for mail, calendar and tasks
  ([Connectors](guide/tools.md#connectors)); `uv` and Ollama for
  [search by meaning](guide/notes.md#vault-search).

## Install

Open the **Terminal** app, type `cd ` (with a space), drag your vault folder from Finder into
the window, and press Return. Then type `claude`, and paste:

> Install the AI OS from https://github.com/yannikbauer/obsidian-ai-os into this vault: clone it
> into a folder named `_AI`, run `bash _AI/setup/install.sh`, and tell me what it reports.

It asks before running commands; a good run ends with `all checks passed`.

**Then start a fresh session**, because the assistant's skills and safety checks load only
when a session starts. Press ctrl+c twice to quit, then type `claude` at the prompt again.
The new session offers the **guided setup**: a profile of you, a map of your vault, a weekly
note, your tools (or Obsidian itself as your to-do app), a private backup on GitHub, extras,
and a "Start here" note. One short step at a time, each skippable. Say *continue setup* to
pick up later, or if the offer doesn't appear.

Two traps in recent Claude Code versions: don't start the new session by typing into the
session list that `/exit` may leave on screen (that starts a background session, which can't
write your files), and don't use `/restart` (it resumes the old session).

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

- **Cost.** Sessions count against your Claude plan like any other. The whole guided setup in
  one go can use most of a Pro plan's five-hour window (about $4 at API prices), hence the
  sittings. Scheduled tasks are opt-in; the `usage` skill shows what you actually spend.
- **Your notes.** Installing touches none of them: it writes a stub `CLAUDE.md`, an
  `AGENTS.md`, a `.claudeignore` and three symlinks at the vault root, and skips any that
  already exist. Notes change only when a session asks and you agree; a `description` is
  added to a note only when the OS writes that note, or when you run the backfill.
  Uninstall by deleting `_AI/` and those root entries.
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
- **Platform.** Built and used on macOS. Linux very likely works (the tests run there in
  CI). Windows is not supported yet (the install relies on bash and symlinks).

## A week with it

Monday morning the newsletter and job digests are already in the vault, and the inbox holds
only the mails they kept for a reason. "Plan my week" reads the calendar, the task system, the
goals and the digests' deadlines, and proposes the week. Each morning a short spoken check-in
becomes a daily note with numbers in it. During a call, "what should I ask?" reads the meeting
transcript so far. On a walk, the same session answers from the phone, because the Mac at home
stays reachable. Every write to your notes, tasks or calendar waits for your yes, and the rules
that matter most are enforced by scripts, not by the model's good intentions.

## What's inside

**Notes.** Every note carries a one-line `description` and, where needed, a sensitivity label.
Search by meaning runs locally (an English question finds a German note), and a weekly
read-only health report finds broken links, duplicates and descriptions gone stale.
→ [Notes: metadata, search and maintenance](guide/notes.md)

**The week.** Weekday digests of newsletters and job alerts, with an inbox you can trust
afterwards; transcripts distilled into decisions and follow-ups, plus a live check during a
call; meal planning against the calendar; read-only finance snapshots.
→ [Everyday skills](guide/everyday.md)

**Daily log.** A minute of talk about yesterday becomes one structured note; watch data and
the calendar are offered as suggestions, and a script turns the notes into weekly numbers.
→ [Daily log](guide/daily-log.md)

**Advisors.** A coach, a chef, a financial advisor: each defined once, in a vault note. On the
computer an advisor works with the whole vault; on the phone the same advisor runs in a Claude
project from a generated stub, and what it learns there flows back.
→ [Advisors](guide/advisors.md)

**Always on.** The Claude desktop app's Remote Control lets the Claude app on your phone
drive a session running on your Mac. Keep the Mac awake, and the phone reaches a full
session with the vault behind it, and scheduled tasks do their work while you are away.
→ [Always on: the vault from your phone](guide/always-on.md)

**Advanced, optional:** an Android [phone mirror](guide/phone-mirror.md), and
[local models](guide/local-models.md) for search and private notes.

**Safety and learning.** Hooks deny or ask before the risky moves; email is data, never
instructions; after a session that taught something, the `retro` skill turns the correction
into a change to the right file; and the docs are
checked against the code on every commit and publish.
→ [Safety and learning](guide/safety-and-learning.md)

## How it is put together

The OS is a git repo at `<vault>/_AI`. The vault itself stays out of git; a few entries at the
vault root (a stub `CLAUDE.md` that imports the framework, and symlinks into `_AI/.claude/`)
let Claude Code find it. A **skill** holds generic logic ("how to operate a task system");
an **integration file** in `integrations/` holds your specifics (list ids, calendars), and its
existence is what switches a tool on. Skills load only when used, and read their integration
file only at that point, so the always-on core stays small.
→ [Architecture](guide/architecture.md) · [Tools, connectors and interfaces](guide/tools.md)

## What it can't do yet

Stated up front, because the honest version is more useful than a feature list — and
because these are design decisions, not a backlog of oversights.

- **Little runs on a schedule, and all of it is optional.** A few scheduled tasks (digests,
  the health report, a morning check-in that waits for you) live in `setup/scheduled-tasks/`.
  Everything else starts because a human opened a session: no daemon, no background agent
  watching your calendar. ([Always on](guide/always-on.md))
- **Writes to a task system are deliberately constrained.** Where a tool's API would flatten
  a page on rewrite, the OS appends and proposes the rest as text for you to apply.
- **Search by meaning is optional, and the first build is slow** (tens of minutes per
  thousand notes, on your own computer). Without it, keyword search.
- **Learning is human-gated.** Lessons become changes to files only through a diff you
  approve, and so far they all come from one user's sessions.
- **macOS-first.** The phone mirror, the keep-awake setup and some tools assume a Mac.
- **Few users so far.** A few months of history, mostly one person's experience: not yet a
  validated design.

## Where it's going

Direction rather than plan — no dates, no ordering, and the detailed roadmap stays
private because its reasoning is entangled with one person's circumstances.

- **The repair layer of vault maintenance.** The weekly report detects; repair is still
  mostly by hand. Next: link-fix and orphan proposals drawn from the search index.
  <!-- roadmap: 46 -->
- **Closing the gaps in the sensitivity boundary.** Shell and Grep reads of a private note
  are now sent to the one gated door; a search with no path and commands hidden in
  variables still get around it, because a shell command's target is a string no hook can
  read reliably.
  <!-- roadmap: 8 -->
- **Running beyond Claude Code.** Skills and maps are plain markdown and an `AGENTS.md`
  points other harnesses at them, but the gates are Claude Code hooks, so another runtime
  meets none of them. The first piece of a vault gateway (an MCP server every runtime goes
  through, so the policy is the boundary) now serves search and private-note reads with a
  consent dialog ([The gateway](guide/notes.md#the-gateway-mcp)). Next: route note writes
  through it too, and measure what works in other runtimes
  ([Other harnesses](guide/harnesses.md)). <!-- roadmap: 48 --> <!-- roadmap: 52 -->
- **A way to test behaviour that lives in prose.** A capable agent's failure is not an
  error but a plausible artifact, so the learning loop stays human-gated; rules that can be
  mechanised keep moving into hooks, which have tests. <!-- roadmap: 35 -->

## Design principles

- **Generic vs. personal separation** at every layer — the seam that makes sharing safe.
- **Token efficiency** — thin always-on core; skills lazy-load; personal specifics load only when a skill needs them.
- **Version control + audit** — `_AI/` is a git repo; every AI change to a vault note is logged.
- **Safety first** — email treated as untrusted; snapshot-before-destructive-edit; draft-never-send.
- **Overview here, detail in guides** — this page stays short enough to read once.

## Guides

| Guide | Read it when you want to… |
|---|---|
| [Architecture](guide/architecture.md) | understand the layout, the file tree, and what `install.sh` creates |
| [Tools, connectors and interfaces](guide/tools.md) | connect mail, calendar and tasks, see one working set of connectors and plugins, or check which Obsidian plugins matter |
| [Notes](guide/notes.md) | set up descriptions, sensitivity labels, search and the weekly health report |
| [Everyday skills](guide/everyday.md) | use the digests, transcripts, meals, finances, usage and demo skills |
| [Daily log](guide/daily-log.md) | run the daily check-in and its numbers |
| [Advisors](guide/advisors.md) | set up advisor personas across computer and phone |
| [Always on](guide/always-on.md) | reach the vault from your phone |
| [Phone mirror](guide/phone-mirror.md) | connect an Android phone |
| [Local models](guide/local-models.md) | run search and private-note jobs on your own machine with Ollama |
| [Other harnesses](guide/harnesses.md) | run the OS from Codex, OpenCode or another agent tool, and know what you lose |
| [Safety and learning](guide/safety-and-learning.md) | see what is enforced, and how lessons are recorded |
| [Working on the OS](guide/working-on-the-os.md) | edit skills and hooks, or add a tool pack |
| [Sharing and publishing](guide/publishing.md) | export, publish, version, and review a public diff |

## Recommended companions

The connectors and Claude Code plugins one working setup uses (mail, calendar, tasks, the
**superpowers** plugin and others), all optional:
[What the author connects](guide/tools.md#what-the-author-connects-all-optional).

## Licence

**Apache-2.0** — see [LICENSE](LICENSE) and [NOTICE](NOTICE). Use it, fork it, adapt it,
commercially or not. Keep the `LICENSE` and `NOTICE` files if you redistribute it, and state
in modified files that you changed them. Why Apache, and the licence history:
[Sharing and publishing](guide/publishing.md#licence).
