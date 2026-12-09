# Tools, connectors and interfaces

Which tools the OS can use, how they connect, and which Obsidian plugins it assumes. [Back to the README](../README.md)

## Choosing your tools

The OS assumes nothing about which tools you use. Start a session and run the **`setup`** skill: it probes which connectors are actually reachable, shows you the available tool packs, and writes your `integrations/` files by querying each API — so your IDs are right by construction rather than hand-copied.

A tool is configured if and only if `_AI/integrations/<tool>.md` exists. Delete the file and the tool is gone; the skills notice and say so.

**No to-do app?** The vault can be the task system: `obsidian-tasks` (template in `templates/integrations/`) declares the `task-system` role for checkbox lines in your notes, an inbox note plus the weekly note's *Tasks* section. No connector and no extra skill: the `obsidian` skill does the reading and writing, and the Tasks plugin, if installed, adds due dates and live lists. The guided setup offers it in its *Tools* step.

## Connectors

Claude Code reaches external tools over MCP, and there are **two independent
registries**. Knowing which one you are in saves a lot of confusion:

| | Account connectors | Self-registered servers |
|---|---|---|
| Added at | `claude.ai/customize/connectors` | `claude mcp add` |
| Stored | server-side, on your Claude account | `~/.claude.json` or `.mcp.json` |
| Follows you across machines | yes | no |
| Shown by `claude mcp list` | **no — never** | yes |
| Shown by `/mcp` | yes | yes |

**`/mcp` inside a session is the authoritative inventory.** `claude mcp list`
only ever shows the second column, so an empty-looking list is *not* evidence
that a connector is missing. Neither is a single `claude auth status` reporting
`loggedIn: false` — token expiry is transient and any client sharing the
keychain credential can refresh it.

Most people will use **account connectors** for mail, calendar and a task
system: add them once at claude.ai, authorize in the browser, and they work in
the terminal, the desktop app and the IDE extension alike. Nothing about them
lives in this repo, which is why the OS records *which tool fills which role* in
`integrations/` and stays silent about how the connection was registered.

If you do register your own servers, pick the scope deliberately:

| Scope | Stored in | Visible where | Shared via git |
|---|---|---|---|
| `local` *(default)* | `~/.claude.json`, under the project path | that one directory | no |
| `project` | `.mcp.json` at the project root | that one directory | yes |
| `user` | `~/.claude.json`, top level | **all your projects** | no |

**Prefer `--scope user`.** Note that `--scope project` writes `.mcp.json` to the
directory you launch `claude` from — the **vault root**, which is deliberately
not a git repo (only `_AI/` is). So the one scope meant for sharing lands
outside version control and outside `export.sh`.

Once your connectors are in place, run the **`setup`** skill from a session — it
probes which are actually reachable, shows the available tool packs, and writes
your `integrations/` files from live API data.

> **Caveat worth knowing:** account connectors are the *lowest* precedence
> (local → project → user → plugins → claude.ai), and they can be switched off
> wholesale with `ENABLE_CLAUDEAI_MCP_SERVERS=false` or
> `"disableClaudeAiConnectors": true` in settings. If every role suddenly reports
> unconfigured, check that before debugging anything else.

## What the author connects (all optional)

One working setup, as a starting point rather than a requirement. Every role degrades when its
tool is missing, and the `setup` skill writes the integration files for whatever you choose.

**Connectors and servers, by role**

| Role or job | Tool | How it connects | Used by |
|---|---|---|---|
| mail | Gmail | account connector | `mail`, the digests |
| calendar | Google Calendar | account connector | `calendar`, weekly planning, meals |
| task system | ClickUp | account connector | `clickup`, weekly planning |
| notes API | Obsidian Local REST API | self-registered MCP server | every vault write, while Obsidian is open |
| transcription | MacWhisper | writes files into the vault (no server) | `transcripts` |
| activity data | a sports-watch data aggregator | account connector | `daily-log` suggestions |
| spreadsheets | Google Sheets and Drive | account connector | budgeting and report sheets |
| scheduled runs | the desktop app's scheduled tasks | built in | digests, vault health report and repair proposals, check-in |
| browser | Claude in Chrome | browser extension | job-board passes, web reading |
| phone apps | computer use + a mirror window | built in | `phone` ([Phone mirror](phone-mirror.md)) |
| phone notifications | Telegram bot, via n8n or a script | self-registered MCP server | `daily-log` ([Phone notifications](#phone-notifications-telegram-optional)) |

**Claude Code plugins.** Install them as plugins rather than copying them in: plugin skills are
namespaced (`superpowers:brainstorming`), so they never collide with this repo's skills.

| Plugin | Why it fits here |
|---|---|
| **superpowers** | brainstorming, writing plans, systematic debugging, TDD: the working style for changing the OS itself |
| **humanizer** | rewrites prose that reads machine-written; useful for the README, guides and drafted mail |
| **context7** | current library and API docs, for the Python and shell tools |
| **code-review** | a review pass over a diff before committing changes to hooks or tools |
| **github** | releases and the public repo, when you publish ([Sharing and publishing](publishing.md)) |

## Interfaces

The same files and config are read by all of them, so the OS behaves consistently whether you use:

- **Claude Code in the terminal** — most control; best for building and debugging skills.
- **Claude Code in the desktop app** — same engine, GUI.
- **Claude Code in an IDE extension** — nice for editing skills and running the assistant side by side.

Pick per task; there is nothing to reconfigure between them — **provided your
tools are account connectors**, which follow your account onto every surface.
A server registered with the default `local` scope is bound to the one directory
it was added in and will not follow you; use `--scope user` if you want it
everywhere.

## Phone notifications (Telegram, optional)

A send-only Telegram bot lets a scheduled run tap you on the shoulder, for example "your check-in
is ready". It never reads your chats and only ever writes to one chat id. Telegram is not
end-to-end encrypted, so messages say *that* something is ready, never what is in your notes.

There are two routes to the same bot. Use either, or both:

- **n8n as an MCP tool (primary).** [n8n](https://n8n.io) runs in Docker and exposes a workflow
  to Claude Code as an MCP tool, `telegram_push`. One tool is a small start, but the pattern
  scales: anything n8n can reach becomes a tool a session can call, and n8n's own triggers
  (a webhook, a new mail) run even while no session is open.
- **`tools/telegram-push.sh` (fallback).** Plain `curl` to the Bot API, for when Docker is off.

**Set up the bot (both routes).** In Telegram, ask @BotFather for a new bot and copy its token.
Store it in the Keychain, so it never sits in a file:

```bash
security add-generic-password -s telegram-aios-bot -a "$USER" -w
```

Send your bot `/start`, then run `bash _AI/tools/telegram-push.sh --chat-id` and store the number
it prints the same way, under `telegram-aios-chat-id`. `telegram-push.sh --check` confirms both
without sending anything. The script route is now ready.

**Add the n8n route.**

1. Start n8n, reachable from this Mac only:
   ```bash
   docker run -d --name n8n --restart unless-stopped -p 127.0.0.1:5678:5678 -e N8N_DIAGNOSTICS_ENABLED=false -v n8n_data:/home/node/.n8n docker.n8n.io/n8nio/n8n
   ```
2. Open `http://localhost:5678`, create the owner account, and import
   `_AI/templates/n8n/telegram_push.json` (Workflows → Import from file).
3. In the workflow, give the Telegram node a *Telegram API* credential with your bot token and
   replace `YOUR_CHAT_ID`. Give the MCP Server Trigger a *Bearer Auth* credential with a long
   random token, store the same token in the Keychain as `n8n-mcp-aios`, and activate the workflow.
4. Register it with Claude Code. `tools/n8n-mcp-headers.sh` hands over the token from the
   Keychain on each connection, so it is never written into Claude's config:
   ```bash
   claude mcp add-json --scope user n8n "{\"type\":\"http\",\"url\":\"http://localhost:5678/mcp/aios\",\"headersHelper\":\"'$PWD/_AI/tools/n8n-mcp-headers.sh'\"}"
   ```
   Run it from the vault folder. A new session then has `mcp__n8n__telegram_push`.

Docker Desktop does not start on its own after a reboot unless you turn that on in its settings;
the `daily-log` skill falls back to the script when n8n is unreachable.

## Troubleshooting

**The guided setup isn't offered after install.** Skills and safety checks load only when a
session starts, so the install session never has them. Start a genuinely new one: in the
Terminal, quit (ctrl+c twice) and run `claude` again; in the desktop app or VS Code, start a
new session. Then say *continue setup*. Two traps in recent Claude Code versions:

- **Don't type into the session list that `/exit` may leave on screen.** That starts a
  background session, which can't write your files.
- **Don't use `/restart`.** It resumes the old session, which still lacks the skills.

## Obsidian plugins — none required, several assumed

**The OS itself needs no plugin.** It reads and writes markdown files, which is why disk
access stays the default route for note content: faster than any API, no token, and it works
while Obsidian is closed.

What the plugins buy is the *conventions* the bundled workflows assume. Each degrades in a
specific, named way, so pick the ones whose loss you would actually notice.

| Plugin | What it unlocks here | Without it |
|---|---|---|
| **Templater** | Periodic and yearly notes whose dates, navigation links and tags are *computed*, not typed. | The OS would have to re-implement each template in prose, which drifts from the template silently. Its code blocks (the percent-sign tags) are also a read-only zone the OS never edits. |
| **Periodic Notes** | One command creates the correctly named, correctly foldered, template-rendered daily / weekly / monthly note. | The OS hand-builds an imitation — and is instructed to *say* it is an imitation rather than pass it off as the template's output. |
| **Tasks** | The task vocabulary the weekly loop reads and writes: statuses, priorities, start and completion dates, and the live query blocks that make a goals note self-updating. | Tasks stay plain checkboxes. The loop still runs, more crudely; goals notes stop answering questions on their own. |
| **Local REST API** *(optional)* | The four things the filesystem structurally cannot do — run a template, execute an app command, `PATCH` one section without rewriting a file, and ask the app what it knows (search, tags, metadata). | Disk-only. Nothing is lost except those four. |
| **Advanced URI** *(optional)* | Fire-and-forget command triggering with no token and no open port. | Nothing, if the REST API is installed — that does the same and returns results. |

**Both API plugins need Obsidian to be running**, so nothing scheduled, pushed or headless may
depend on them. And the REST API is an authenticated localhost listener with full vault
read/write *and* command execution, whose key sits in plaintext in its own config — see the
security notes in `templates/integrations/obsidian.template.md` before enabling it.

**One port, several vaults.** Every open vault running the REST API plugin wants the same
port (27124), and the vault opened first answers for all of them. An answer on the port
therefore says nothing about *which* vault answered; in the install test a fresh vault's
setup found another vault there and offered to write into it. `tools/check-notes-api.sh`
settles it: it reads this vault's plugin config, writes a random file under `_AI/tmp/`, and
asks the API for it with this vault's key. Exit 0 means this vault; anything else means the
file tools are the route. Setup runs it before configuring the API, and the `obsidian` skill
before its first API write in a session. To run the plugin in two vaults at once, give each
its own port in the plugin's settings.

**Templater and the `_AI` folder.** With *Trigger Templater on new file creation* on,
Templater runs every *new* markdown file in an open vault as a template, including files that
arrive in `_AI/` through a clone or an update. The shipped `.md` files therefore never contain
Templater's tags (they name them in words; a test enforces it), and vault templates ship as
`.md.template`. Your own files in `_AI/` (maps, integrations) may quote them, so if you use
Templater, add `_AI` under Templater → *Excluded folders*; the guided setup suggests it.

Mentioned in passing but **not** required: Dataview, Calendar, and an unlinked-files finder.
Calendar has one use beyond its own view: its *Start week on* setting changes the week start
for the whole app. English Obsidian starts weeks on Sunday, and Periodic Notes then names a
new ISO-week note (`GGGG-[W]WW`) after the week before; setting Monday there fixes it.

**Installing them.** The guided setup (`onboarding`, step 3) recommends Tasks, Periodic Notes
and Templater, ships a generic weekly template (`templates/vault/weekly-note.md.template`) and
installs the plugins you choose through **Obsidian's own command line** (Obsidian ≥ 1.12;
you switch it on once under Settings → General → *Command line interface*; reference:
obsidian.md/help/cli):

```
obsidian vault="<vault name>" plugin:install id=<plugin-id> enable
obsidian vault="<vault name>" plugins:enabled filter=community
```

`vault=` must be the first parameter; without it the CLI uses the vault in the current folder,
else the active one. The app must be running. *Turn on community plugins* stays your own
click, and the plugin settings are suggested for you to click, never written by the OS. Without
the command line, the same step walks you through Settings → Community plugins → Browse.
