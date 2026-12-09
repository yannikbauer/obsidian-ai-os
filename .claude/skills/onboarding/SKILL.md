---
name: onboarding
description: >
  Guided first-time setup of the AI OS for a new user: a fixed sequence of short steps
  (welcome, about you, your vault, weekly rhythm, tools, backup, extras, a "Start here"
  note), each skippable, resumable across sessions, progress saved in
  `config/onboarding.local`. Trigger on "continue setup", "guided setup", "start the
  setup", "onboarding", "set me up", "where was I in the setup?", "redo the setup",
  "/onboarding", or when the SessionStart hook says the guided setup is pending and the
  user accepts. For configuring or checking a single tool, use `setup` instead.
---

# Onboarding

A newcomer's guided path through the OS. The `setup` skill stays what it is (tool
configuration and health checks); this skill is the **sequence** around it, and hands
it the tool work of step 4 and the search index of step 6.

Who this is for: someone who may never have used a terminal, git or Obsidian plugins.
Write every message in plain words. No jargon without a one-line explanation, no file
paths unless they help, no hook or skill names. Short messages; one question at a time.

## The spine

Eight steps, always in this order. Each step is **skippable**, **conversational inside**
(follow the user's lead, then come back to the spine), and **ends with a checkpoint**:

> "Done: <one line>. Next is <step name> (about <n> minutes). Continue, or stop here?
> You can pick up any time by saying *continue setup*."

| # | key | Step | What it produces |
|---|-----|------|------------------|
| 0 | `welcome` | Welcome | nothing written |
| 1 | `about-you` | About you | `me.md` |
| 2 | `vault` | Your vault | `maps/vault-map.md`, `config/readonly-zones.local` |
| 3 | `weekly-rhythm` | Weekly rhythm | plugins (optional), a weekly template, its entry in `maps/vault-map.md` |
| 4 | `tools` | Tools | `integrations/*.md`, via the `setup` skill, one tool at a time |
| 5 | `backup` | Backup and version history | a first commit; optionally a private GitHub repo as `origin` |
| 6 | `extras` | Extras | optional: vault search (`config/search-index.local`, an index); pointers to the rest |
| 7 | `tour` | Start here | a "Start here" note in the vault |

## Progress file

`config/onboarding.local` (template: `templates/onboarding.template.local`), one
`<key>=pending|done|skipped` line per step. It is the only state; never keep progress in
your head across steps.

- **Start / resume.** Read it. Missing → copy the template there (all pending). Go to the
  first `pending` step. If none is pending, say setup is complete and offer the "Start
  here" note's phrases, or to redo a step (they say it plainly: *redo the backup*).
- **After each step**, set its line to `done` (something was set up) or `skipped` (the user
  passed), before the checkpoint question. Edit only that line.
- **"Redo <step>" / "start over"**: set the step(s) back to `pending`, then run them.
- **"Not now"** to the session-start offer: change nothing; it is offered again next
  session. **"Don't ask again"**: set every pending step to `skipped` and say how to come
  back (*continue setup*, after setting a step to pending).

**Keep sessions short.** Long sessions are expensive on smaller plans: the whole setup in
one go can use most of a Pro plan's five-hour window. After step 2 and after step 4,
suggest stopping and continuing in a fresh session. Say how, for where they are: in the
terminal, ctrl+c twice, then `claude` at the shell prompt, then *continue setup*; in the
desktop app, a new session. Never push on through all steps in one go.

**A background session cannot write.** If a write fails with an error about a background
session, isolation or a worktree, this session was started from Claude Code's session
list (its "describe a task" box), not from the shell prompt. Say so in one line, set the
current step back to `pending` if it had been marked, and ask them to quit (ctrl+c twice)
and start `claude` from the shell prompt. Never work around it by entering a worktree:
files written there do not land in their vault.

## Steps

### 0 · Welcome

In about five lines: this is an assistant that lives in their notes vault. It knows who
they are (from a profile it will help write), finds its way around their notes, plans and
reviews their week with them, and can connect to their calendar, mail and to-do app if they
want. It asks before it changes anything.

Then say what is coming: the seven steps by name, about 30–60 minutes in total, every step
skippable. On a Pro plan, suggest two or three sittings: the setup reads a lot, and one
long session can use most of the plan's five-hour window.

**Privacy, plainly, before any personal question:** whatever a session reads (notes, mail,
calendar) is sent to Anthropic to be processed, as with any Claude conversation. So keep
**other people's confidential data** out of what it reads: client, patient or employer
records, anything they are bound to keep secret. The safest place for such records is
outside the vault. If some must stay in it, note the folders now: step 2 marks them
"never read", so the assistant does not open, search or change them. Say what that is: a
strong safeguard set up on this computer, not a guarantee; it cannot stop a note being
pasted into the chat.

Checkpoint, then mark `welcome=done`.

### 1 · About you

Goal: a filled `me.md`, the profile every session reads. Read `me.md` first: if it is
still the template, interview; if it is filled, show a three-line summary and ask whether
anything changed.

Interview in small groups of questions, conversational, not a form. Cover the template's
sections:

- name, where they live, languages (and which to use with the assistant), time zone
- what is going on in their life right now; what they want help with; anything to be
  careful or gentle about
- how they like to work: their style, what they value
- how the assistant should talk to them (short or detailed, casual or formal), whether to
  ask before acting, how blunt to be
- which tools they use (calendar, mail, to-do app, Obsidian) and what each is for

Use their words. If they mention work with confidential third-party data, add an explicit
rule to the draft (e.g. "never read or summarise client records; they are not in this
vault").

Show the full draft. **Write `me.md` only on a yes**; offer changes until then. Skip →
`about-you=skipped` (the file stays the template; that is fine).

### 2 · Your vault

Goal: the assistant knows how their notes are organised, and what it must never touch.

1. **Map by scan.** Follow the `setup` skill's *Vault map* section: scan the folder
   structure (skipping `.claudeignore`), sample filenames, find any weekly or daily note
   pattern, list tags in use. Read-only: no question needed for the scan. For an empty or
   new vault, say so; the map will be short and that is fine.
2. **Default folder for new notes.** Propose one (the folder Obsidian's own setting uses,
   if set in `.obsidian/app.json`, else the biggest notes folder, else the vault root) and
   ask.
3. **Folders never to read** (only if step 0 named confidential material, or the scan
   finds a folder that looks like it: clients, patients, pupils, case files). First
   recommend moving it out of the vault. If it stays, explain in one line: "I won't open,
   search or change anything in this folder." Then, on a yes, run
   `tools/never-read.py add <folder>` (vault-relative; several at once is fine) and read
   its output back in plain words. It sets every protection in one go: Claude Code's own
   deny rules, the `secret` label (shell reads refused), the search-index and health-check
   excludes (the vault search tool's `read_note` refuses excluded folders, so never block
   that tool as a whole), a read-only zone, and `.claudeignore`. Never set these by hand;
   the tool keeps them in step. Two limits to say plainly: it takes effect in the **next**
   session, and a notes API (step 4d), if they ever set one up, reads by a path no rule
   can see. `tools/never-read.py check <folder>` confirms it later.
4. **Folders to protect from changes.** Propose read-only folders **only from what
   exists**: archives, attachments, templates, plugin data. Explain in one line: "I won't
   change anything in these folders, ever, even if asked by accident. I can still read
   them." Ask before each unusual one. Note that the list *replaces* the built-in
   defaults, so a folder in the current file that does not exist in this vault can be
   dropped. (Never-read folders are already in it.)
5. Show the proposed vault map and the read-only list together. **Write
   `maps/vault-map.md` and `config/readonly-zones.local` only on a yes** (each separately
   if they want). Keep the map's read-only section and the config file in step; list
   never-read folders there too, marked as such.

Mark `vault=done` (or `skipped`), then suggest a fresh session.

### 3 · Weekly rhythm

Goal: one note per week that "plan my week" fills on Monday and "end my week" reviews,
made the same way every week. Explain that in two lines first. Then work through the
parts below, one question at a time; every part can be skipped.

**a. Look first (read-only, no question).** From the vault map of step 2 and the app's
own settings: existing weekly notes and their filename pattern; a templates folder
(`.obsidian/templates.json` → `folder`, or Templater's `templates_folder`); which
community plugins are on (`.obsidian/community-plugins.json`) and how Periodic Notes is
set (`.obsidian/plugins/periodic-notes/data.json` → `weekly`). **If they already have a
weekly setup that works, keep it:** record it in the vault map (part f) and skip the
rest. Never replace a template or a setting they already have.

**b. Plugins (optional).** Recommend three, one plain line each:

| Plugin (id) | What it adds | Without it |
|---|---|---|
| Tasks (`obsidian-tasks-plugin`) | due dates on tasks, and a live list of open tasks inside the weekly note | tasks stay plain checkboxes; the list shows as a grey box of text |
| Periodic Notes (`periodic-notes`) | one command makes this week's note, with the right name, in the right folder, from the template | I make the note by hand, following the template, and say so |
| Templater (`templater-obsidian`) | fills in the week number, the dates and the links to last and next week | I fill those in when I make the note |

Periodic Notes and Templater go together: with Periodic Notes alone, the note shows raw
Templater codes (its percent-sign tags). **"Install nothing for now" is a fine answer**; say so. Everything still
works, by hand, and plugins can be added later by saying *continue setup* after setting
this step back to pending.

**c. Install what they chose.** First, the user's own toggle: Settings → Community plugins
→ **Turn on community plugins** (Obsidian asks them to confirm; this switch stays theirs,
never flip it with a command). Then, in this order:

1. **The Obsidian command line** (official, Obsidian 1.12 or newer, documented at
   obsidian.md/help/cli). Find it with `command -v obsidian`, else on macOS at
   `/Applications/Obsidian.app/Contents/MacOS/obsidian`: switching it on adds that folder
   to PATH in `~/.zprofile`, which a session started before the switch doesn't see, so use
   the full path then. If neither exists, the user switches it on once: Settings → General →
   **Command line interface**. Then run `obsidian version`: if it says the **installer is
   out of date**, app commands fail (an old installer updates the app but not its command
   line; seen with installer 1.10.6). They need the new installer from obsidian.md, which
   keeps vaults and settings; offer the manual route meanwhile. Obsidian must be running
   with this vault open.
   - Pick the vault explicitly: `vault="<vault name>"` must be the **first** parameter
     (name as Obsidian shows it in its vault switcher, usually the folder name). Check it
     first: `obsidian vault="<name>" vault info=path` must print this vault's path. If it
     does not, stop and use the manual route.
   - Ask once for the set, then per plugin: `obsidian vault="<name>" plugin:install
     id=<id> enable`.
   - Check: `obsidian vault="<name>" plugins:enabled filter=community` lists each id.
   - If a command errors, show the error in one line and use the manual route for the rest.
2. **Manual, in Obsidian:** Settings → Community plugins → Browse → search the name →
   Install → Enable. Guide one plugin at a time and wait for "done".

**Never** download plugin files, write into `.obsidian/plugins/`, or edit any plugin's
`data.json`. Afterwards, `.obsidian/community-plugins.json` lists what is on: read it.

**d. Settings to click** (only for the plugins installed). Ask where weekly notes should
live (propose a `Weekly` folder, or the one they already use) and where templates live
(the existing templates folder, else propose `Templates`). Creating a folder is a
change: ask. Create it by writing its first note there (the template, or this week's
note), never with a shell command (`mkdir`), which no write check can see. Then give the settings to click, one plugin at a time:

- **Templater** → *Template folder location*: the templates folder. *Trigger Templater on
  new file creation*: on. *Excluded folders*: add `_AI` (the assistant's own folder, so its
  documentation is never run as a template).
- **Periodic Notes** (after part e, so the template exists) → *Weekly Notes*: on.
  *Format*: `GGGG-[W]WW` (ISO weeks, Monday to Sunday: `2027-W03`). *Weekly Note
  Template*: the copied template. *Note Folder*: the weekly folder.

Verify by reading, never by writing: `.obsidian/plugins/templater-obsidian/data.json`
(`templates_folder`, `ignore_folders_on_creation`) and
`.obsidian/plugins/periodic-notes/data.json` (`weekly.enabled`, `format`, `folder`,
`template`). Templater keeps the *trigger on new file creation* switch on this device
only, not in that file: the test note in part g shows whether it is on.

**e. The weekly template.** Show the shipped template (`templates/vault/weekly-note.md.template`)
as it would look for the current week: heading with the week number and dates, links to
last and next week, Focus, Week plan, Tasks, a live list of open tasks, Looking back. Offer
changes (a section more or less, their own words). On a yes, write it as `Weekly note
template.md` in their templates folder, with two adjustments: the `path does not include
Templates` line names their templates folder, and any filename format other than
`GGGG-[W]WW` replaces that string in every Templater expression. Write it **after**
Templater's template folder is set (part d), or Templater, if its creation trigger is
already on, runs the template the moment it lands. Log the write in `history/file-log.md`.
Without Templater, write it all the same: it is the pattern the assistant follows when it
makes a week's note by hand, filling the heading and links itself. Tell the user not to
insert it with Obsidian's own *Templates* command, which would show the codes.

**f. Record it.** Propose the lines for `maps/vault-map.md` (*Key note types*: weekly
notes, folder, filename pattern, template; *Conventions*: the section order; *Read-only*:
the templates folder's Templater blocks and the live `tasks` block). Write on a yes.

**g. Test week.** Offer to make this week's note now. With Periodic Notes: through the
command line if it works (`obsidian vault="<name>" command id=periodic-notes:open-weekly-note`),
else ask the user to run *Periodic Notes: Open weekly note* from the command palette. Then
read the note from disk and check two things:

- **No Templater tag left in it** (`grep -c '<''%'` on the note prints 0; the quotes keep
  this file free of the tag itself). If there is one, Templater's creation trigger is off (part d).
- **The name is this ISO week** (`date +%G-W%V`). If it is last week's, the app's week
  starts on Sunday (English Obsidian does by default), and Periodic Notes names a new note
  after the Sunday before. Fix: install the **Calendar** plugin (`calendar`) and set
  *Start week on:* Monday; it sets the week start for the whole app. Then rename the
  wrong note with the user's yes, and test again.

Without Periodic Notes, make the note by hand from the template (the `obsidian` skill's
rule: say it is a hand-built copy). Mark `weekly-rhythm=done` if a template or a weekly
setup is recorded, else `skipped` (planning still works without a weekly note; it just has
nowhere to keep the plan).

### 4 · Tools

Goal: each tool the user wants is connected and recorded, one at a time; none is required.

Explain in three lines: the assistant can read their calendar, mail and to-do app if those
are connected to their Claude account. Each is optional and can be added later. It never
sends mail, and it asks before it changes the calendar or tasks.

**a. Look first (no question).** Run the `setup` skill's *First run* step 1: one cheap read
per connector, and report in plain words what answered ("your Google Calendar answers;
I don't see a mail connection"). Never report something as missing that was not tried.

**b. One tool at a time,** in this order: calendar, mail, to-do app. For each, one
question: set it up now, or skip? Then:

- **It answered in a:** hand that one tool to the `setup` skill (*First run* steps 3–4:
  copy its template from `templates/integrations/`, fill it from the live API, ask only
  what the API cannot tell, show it, write on a yes). Back here: one line on what was
  recorded, then the next tool.
- **It did not answer:** say how to connect it, in plain steps: in the Claude app or on
  claude.ai, Settings → Connectors → the tool → Connect, and sign in there (details:
  `guide/tools.md` → *Connectors*). The sign-in is the user's, never yours. A new
  connection usually shows up only in a fresh session: offer to skip this tool now and do
  it after the restart (*continue setup*, after setting `tools` back to pending), rather
  than wait.
- **Skip** is a fine answer for every tool. Planning works with whatever is connected.

**c. No to-do app? Obsidian can be one.** If the user has no to-do app connected (or
wants none), offer: "Your tasks can live right here in your notes, as checkboxes: one
inbox note for new tasks, and this week's tasks in the weekly note." On a yes, the `setup`
skill sets it up from `templates/integrations/obsidian-tasks.template.md`: ask for the
inbox note (propose `Tasks.md` in the default notes folder from step 2), create it on a yes
(log it in `history/file-log.md`), and write `integrations/obsidian-tasks.md`. The Tasks
plugin from step 3 makes this nicer (due dates, live lists); it is not needed. Only one
tool fills the to-do role: if they connect another one later, offer to remove this file.

**d. Notes API (skip it unless they ask).** A newcomer does not need it: notes are read
and written as files, and the Obsidian command line from step 3 runs app commands. Bring it
up only if the Local REST API plugin is already enabled in this vault
(`.obsidian/community-plugins.json` lists `obsidian-local-rest-api`), or the user asks.
Then, **before configuring or using it**, check that it serves *this* vault:
`tools/check-notes-api.sh`. Several open vaults share one port, and whichever opened first
answers for all of them. Exit 0 → hand to the `setup` skill to configure
`integrations/obsidian.md`. Any other exit → do not configure it; say in one line "an API
answers, but it belongs to another vault, so I'll work with your files directly", and note
the fix if they want the API: give each vault's plugin its own port (plugin settings), then
check again.

Back here: one line on what is configured and what was skipped, then `tools=done` (at
least one tool recorded) or `skipped`. Suggest a fresh session.

### 5 · Backup and version history

Goal: the assistant's own folder has a safe copy outside this computer, which only the
user can see. Optional; skipping is fine.

**a. Explain plainly (four short lines):**

- The `_AI` folder (the assistant's settings, their profile, its notes on how their vault
  works, its log of changes) keeps its own history, so any change can be looked up and
  undone. That history lives only on this computer.
- A copy on GitHub (a free code-hosting site) protects it if the computer is lost, and
  carries it to a new one.
- That copy must be **private**. The folder holds their profile and personal settings; a
  public copy can be read, searched and copied by anyone, and deleting it later does not
  undo that.
- Their notes themselves are not part of it; their usual backup (Time Machine, iCloud,
  Obsidian Sync) covers those.

If they said in *About you* that they code (or they ask what's underneath), add one line:
"Under the hood this is git: `_AI` is a repository, `upstream` is the public project
(fetch-only, for updates), and `origin` will be your private copy." Point to
`_AI/guide/version-control.md` for the detail.

Then ask: set up the private copy now, or skip? Either way, do part b.

**b. A first save point (local, always offered).** Run `git status --short` in `_AI` and
say in one line what would be saved ("your profile, your vault map, two tool settings").
Check that `git config user.name` and `user.email` are set for this folder; if not, ask
which name and email to record (a GitHub "noreply" address is fine) and set them for
`_AI` only (`git config` without `--global`). On a yes, stage those files by name and
commit ("My setup"). Never stage with `-A` or `.`.

**c. The private copy (only if they want it).** Check `git remote -v` first:

- `upstream` is the public project, fetch-only (the installer set it; leave it). If
  `origin` already exists and is not the public project, it is theirs: check it is
  private (part d) and go to part e.
- **Account.** They need a GitHub account (github.com → Sign up). Creating it, and every
  sign-in, is theirs.
- **Route 1, with the GitHub command line** (`command -v gh`). If it is missing and
  Homebrew is there (`command -v brew`), offer `brew install gh` and run it on a yes;
  without Homebrew, use route 2. The user signs in themselves, in the Terminal app, not
  here: `gh auth login` (GitHub.com → HTTPS → log in with a web browser), then
  `gh auth setup-git`. Then, on a yes: `gh repo create <name> --private --source=.
  --remote=origin` from `_AI` (propose the name `my-ai-os`; no `--push`).
- **Route 2, in the browser.** The user opens github.com/new, types a name, picks
  **Private**, leaves every "add a file" box empty, and clicks *Create repository*. They
  paste the address it shows (`https://github.com/<them>/<name>.git`); add it with
  `git remote add origin <address>`. Pushing over this route asks for a GitHub sign-in that
  a session cannot type; if the push fails for that reason, switch to route 1.

**d. Check it is private before anything leaves this computer.** With `gh`:
`gh repo view <owner>/<name> --json visibility -q .visibility` must print `PRIVATE`.
Without it: `curl -s -o /dev/null -w '%{http_code}' https://api.github.com/repos/<owner>/<name>`
must print `404` (a stranger cannot see it); `200` means it is public. Anything else:
stop, say what you saw, and push nothing. If it is public, tell them how to switch it
(the repository's Settings → General → *Danger Zone* → *Change visibility* → Private)
and check again.

**e. Push, only on their yes:** "Upload the save point to your private copy now?" Then
`git push -u origin main` (or the current branch name). Read the result back in one line.
From then on, say, a push happens only when they ask ("back up my setup").

**Updates (say it, don't invent it):** there is no automatic update. When they want to
know what is new in the public project, they say *check for updates* (the `update`
skill): it says what changed and merges only on their yes. Promise nothing beyond that.

Mark `backup=done` if a private `origin` is set and checked (pushed or not), else
`skipped` (a local save point alone is still worth it; say so).

### 6 · Extras

A short menu, one line each, all opt-in. Offer only what this install has (the skill or
tool exists); ask which, if any; set up one, then come back to the menu or move on.

| Extra | One line for the user | How |
|---|---|---|
| **Vault search** | "Find notes by meaning, not just by exact words, also across languages." | guided, below |
| Advisors | "A coach or other advisor who reads your notes, also usable from your phone." | say *add an advisor* (`advisors` skill) |
| Daily check-in | "A one-minute check-in each morning on how yesterday went." | say *daily check-in* (`daily-log` skill) |
| Scheduled tasks | "Things that run on their own, e.g. a weekly health check of your notes." | say *set up the scheduled tasks* (`setup` skill) |
| Vault health in weekly planning | "Each week, a short list of notes missing a description, broken links and the like, worth it once you follow the vault conventions." | needs `uv`, like vault search (install it as below); on a yes, set `weekly_review = on` in `config/vault-health.local` (only when `vault-maintenance` is installed). Run the tool directly (`tools/vault-health.py report`), never as `python3 …`. |
| Transcripts | "Turn recordings of meetings or voice memos into notes." | say *transcripts* (`transcripts` skill) |

For every item but vault search, give the phrase and move on; it is a session of its own.
Scheduled tasks need a word on cost: each run uses the Claude plan like a short session,
and only while the Claude app is open.

**Vault search, guided.** Say the costs up front, then follow the `setup` skill's
*Search index* section; the parts it leaves to a newcomer are below.

- **What it costs.** About 1.2 GB of disk for the language model, plus the index. Building
  the index runs on this computer, in the background, for 30–90 minutes per thousand notes,
  and makes the computer warm; it uses no Claude plan. Until it is done, and whenever the
  model is not running, search falls back to keywords, which works. On a Pro plan the setup
  conversation is a few minutes of usage; afterwards, search tends to save usage, because
  fewer notes are opened to find the right one. A small or new vault gains little: say so,
  and offer to do it later.
- **Two programs.** `uv` (runs the search tool) and Ollama (runs the language model on this
  computer). Check both (`command -v uv`, `command -v ollama`). Install what is missing:
  - With Homebrew (`command -v brew`): offer `brew install uv`, run on a yes.
  - Without Homebrew, uv's own installer from docs.astral.sh/uv: show the one-line command
    and run it only on a yes, saying it downloads and runs uv's install script.
  - Ollama: the user downloads the app from ollama.com, moves it to Applications and opens
    it once (it then runs in the menu bar). That download is theirs.
  - Without Ollama, offer keyword-only search (`embedder = none` in the config): no model,
    no download, no paraphrase or cross-language matching.
- **Then** `setup` → *Search index* steps 2–5: agree the config (and sensitive folders)
  first, pull `bge-m3`, start the build detached, say when to expect it. Do not wait for
  it: continue with the next step; it finishes on its own and resumes if interrupted.

Mark `extras=done` if anything was set up here, else `skipped`.

### 7 · Start here

Offer to write a short **"Start here"** note into the default notes folder from step 2
(the vault root if none). Show it first; **write only on a yes**; then log it in
`history/file-log.md` like any vault note.

Content, adapted to what was set up (drop lines for tools they did not connect):

```markdown
# Start here

Open Claude in this vault and talk to it in plain words. Useful phrases:

- **"plan my week"** — on Monday: looks at your calendar, tasks and last week, and drafts the week with you.
- **"end my week"** — at the end of the week: what got done, what carries over, a short reflection.
- **"where were we?"** — picks up where the last session left off.
- **"set up my tools"** — connect or check your calendar, mail or to-do app.
- **"back up my setup"** — save the assistant's settings to your private GitHub copy.
- **"check for updates"** — see what is new in the assistant, and install it if you want.
  (Both work because the assistant's folder keeps a version history; your notes stay out of it.)
- **"continue setup"** — resume the guided setup; **"redo the backup"** (or any step) runs one again.

It asks before it changes your notes, calendar or tasks, and never sends mail on its own.
```

Mark `tour=done` (or `skipped`), then close: setup is complete, one line on what was set
up, one on what was skipped and how to come back to it.

## Rules

- **Confirm before every write**; reading the vault needs no permission. Writes to files
  under `_AI/` need no file-log entry (git tracks them); a note in the vault does.
- **Generic always**: this file ships to other people. Never write the user's details
  into it or into `templates/`.
- **One step per turn.** Never run two steps without the checkpoint between them.
- **macOS shell.** There is no `timeout` command on macOS; don't use it. Prefer a tool's own
  time limit, or none.
- **Nothing leaves this computer unasked.** No push, no repository created, no program
  installed without the user's yes for that action; sign-ins and downloads from a website
  are the user's own.
