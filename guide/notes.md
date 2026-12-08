# Notes: metadata, search and maintenance

How the OS finds, labels and looks after the notes in your vault. [Back to the README](../README.md)

## Note metadata: descriptions and sensitivity

Two frontmatter fields carry most of the routing. Both are conventions in
`maps/vault-map.md`, so the `obsidian` skill applies them whenever it creates or edits a note.

**`description`**: one plain-English sentence of 15–30 words, even for a note in another
language, saying what the note is *for* and what it holds. An agent or the search index
can decide whether to open a note from this line alone, which is the token saving. It is
not a summary. Notes whose filenames already route them (weekly notes, transcripts) go
without one. A sensitive note gets a neutral description that names its kind and never its
content: *"Private log on health."*

**`sensitivity`**: `private` or `secret`; no field means normal. **It labels; it doesn't
hide.** Hiding private notes would also make them unsearchable, and they are often exactly
what you want to find. So a labelled note stays indexed and readable, and:

- `guard-sensitive-read.sh` **asks** before a Read of it, or a `read_note` through the vault
  server; it never denies. Opt a session in with `AIOS_INCLUDE_PRIVATE=1`.
- `guard-private-shell-read.sh` **denies** reading it through the shell or the Grep tool and
  points to `read_note`, so the same prompt asks. Listing, mixed folders and a search with
  no path still pass.
- bulk jobs send it to a **local** model only, enforced in the script (see below).
- the search index returns it as a pointer (path, title, description), not text. Credential
  and ID-number lines are redacted in **every** note before indexing; `secret` (credentials,
  account numbers) also loses long tokens, and stays a pointer even for an opted-in session.

Whole folders get a label in `config/sensitivity.local` (`Periodic notes/* = private`) instead
of note by note; the stricter of folder and frontmatter label wins. **Known gap:** Grep and
shell reads bypass the gate.

**Never read** is the level above labels, for a folder that must not reach the model at all
(other people's confidential records). `tools/never-read.py add <folder>` sets, in one go:
Claude Code `permissions.deny` on Read/Edit/Write (`.claude/settings.local.json`), the
`secret` label, the search-index exclude (which `read_note` also refuses), the health-check
exclude, a read-only zone and `.claudeignore`. `check <folder>` reports what is in place.
It is a safeguard, not a guarantee: a notes API reads by a path no permission rule sees, and
nothing stops a note being pasted into the chat. Keeping such records outside the vault is
safer. The guided setup offers it in step *Your vault*.

### Backfilling existing notes

Three scripts, run from `_AI/`, with paths relative to the vault. Proposing never writes a
note, and applying never runs without a dry run first.

```bash
# 1. notes without a description
mkdir -p tmp/polish && (cd .. && grep -L '^description:' _NOTES/*.md) > tmp/polish/todo.txt
# 2. propose: Haiku for normal notes; labelled notes switch to the local model by themselves
python3 tools/frontmatter-polish/propose.py --backend claude --model haiku \
  --out tmp/polish/run.jsonl < tmp/polish/todo.txt
# 3. review side by side (several runs become columns)
python3 tools/frontmatter-polish/review.py tmp/polish/run.jsonl > tmp/polish/review.md
# 4. apply only these keys: dry run, then for real
python3 tools/frontmatter-set.py --from-jsonl tmp/polish/run.jsonl \
  --keys description,language --reason "frontmatter polish" --dry-run
```

- **`propose.py`** has two backends: `ollama` (default, needs a local model such as
  `qwen3.5:9b`) and `claude` (the `claude` CLI in print mode, on your subscription login).
  A note labelled private or secret always goes to the local model (`POLISH_LOCAL_MODEL`),
  and it gets a template description built from fixed word lists. In the pilot, a
  free-text prompt leaked diary content even though the prompt forbade it. Output is
  resumable JSONL; descriptions that break the length or one-sentence rule are retried
  twice, then flagged. Filename prefixes listed in `vault-map.md` (`XY_` = an employer)
  go into the prompt, because a model will otherwise guess.
- **`frontmatter-set.py`** is the only writer. It quotes YAML-unsafe values, refuses
  read-only zones and Templater frontmatter, checks the body is byte-identical afterwards,
  snapshots every note to `tmp/`, and logs each change to `history/file-log.md`. Re-running
  is a no-op. It also sets one key on many notes:
  `frontmatter-set.py --key sensitivity --value private --reason "…" < paths`.

**Cost and speed, from one real run** (843 notes on an M2 MacBook Air): Haiku took about
4 s per note, so 742 notes in about 12 minutes on four parallel shards. The local 9B model
took about 46 s per note for the 101 private ones. Two things to know: a plain `claude -p`
started inside the vault loads the whole OS, about 45k tokens per call, so the script runs it
with no tools, settings or MCP from your home directory, at under 1k tokens. And a stale
`ANTHROPIC_API_KEY` in your environment overrides the subscription login, so the script
drops it.

**Which notes are done?** The frontmatter is its own index: a note without `description`
is still to do, which is a grep or an Obsidian Bases filter away. No separate tracking file.

## Vault search

`tools/vault-search.py` answers "which note was about…" by meaning, not by string: a local
RAG (retrieval-augmented generation) over your notes, where the retrieval runs on your
computer and the session answers from the notes it finds. A question in English finds a
German note, and a paraphrase finds a note that never uses the words. It is one Python file with three commands:

```bash
tools/vault-search.py index            # incremental: only notes whose content changed
tools/vault-search.py search "train discount card" [-k 8] [--json]
tools/vault-search.py status           # notes, chunks, model, last update
```

**How it works.** Notes up to about 550 tokens become one chunk. Longer ones are split at
their H1–H3 headings, then at paragraphs, to about 450 tokens with a small overlap. Every
chunk is prefixed with `title — description · tags › heading path`, so a fragment like
"decided against it" still carries its context. A local model (`bge-m3` via Ollama,
multilingual, 1024 dimensions) embeds the chunks. Vectors (`sqlite-vec`, exact cosine) and
a keyword index (SQLite FTS5, BM25) live in one file. A query runs both, fuses the rankings
with weighted Reciprocal Rank Fusion, and returns notes, each with its best section.
Vectors catch meaning, and keywords catch names and IDs that vectors blur.

**Did it earn its place?** It was built only after an eval against the grep baseline: 24
known-item questions, with each target note picked *before* its question was written.
The right note landed in the top five for 18 questions, against 14 for grep plus filename
matching. The gain is in paraphrase, cross-language and flooded queries ("money I lent"
matches 176 files). Note that the set is small, one person wrote both the questions and
the grep terms, and grep got a single try where an agent would retry.

**Privacy.** Embedding is local by default, so no note leaves the machine. Sensitivity
labels travel with every chunk: private and secret hits come back as pointers, and text
that looks like credentials or ID numbers is redacted before storage and again on output.
Third-party folders (`external` in the config) are flagged so their snippets are read as
data, never instructions.

**How the OS uses it.** One rule in `CLAUDE.md` and a section in the `obsidian` skill send
meaning-questions to the search first. Grep stays the tool for exact strings. A hook adds
a one-line reminder the first time a session greps the notes, and a session-start hook
refreshes the index in the background, which usually takes seconds.

**Setting it up.** Needs [`uv`](https://docs.astral.sh/uv/) (it runs the script and
fetches `sqlite-vec`; a Python built without SQLite extension support cannot load it) and
[Ollama](https://ollama.com):

```bash
ollama pull bge-m3
tools/vault-search.py index            # first build: 30–90 min in the background on a laptop
tools/vault-search.py search "something you wrote about once"
```

Folders to skip, folders to flag as external, and the model live in
`config/search-index.local` (`install.sh` creates it, all comments; defaults skip `_AI/`,
archives, attachments and templates, and flag nothing as external). With `embedder = none` the index is keywords only: no model needed, but no
paraphrase either. Run the script directly, never as `python3 vault-search.py`.

### The gateway (MCP)

`tools/vault-mcp/server.py` serves the same search as an MCP server, so any MCP client
(Claude Code, Claude Desktop, other agent harnesses) searches the vault the same way. It
is the first piece of the vault gateway on the roadmap: the policy lives in the server,
where every client meets it, and not in Claude Code hooks, which other clients never run.

```
client ──search──► gateway ──► vault-search.py (ranking, labels, redaction)
                      │            └─► hits: text for normal notes, pointers for private
client ──read_note──► gateway
                      ├─ normal note ─────────────────────────► redacted text
                      └─ private / secret ──► consent dialog (shown by the client,
                                              answered by the human, never the model)
                             ├─ Don't open ──────────────────► pointer only
                             ├─ Claude reads it ─────────────► redacted text
                             ├─ Local model ──► Ollama ──────► answer to Claude, or only to you
                             └─ Cloud, zero retention ──► OpenRouter (zdr) ► answer to Claude, or only to you
```

**Three tools.** `search` returns ranked hits, with private and secret ones as pointers.
`read_note` opens a note by its path. `status` reports the index and the readers on offer.

**The consent dialog.** When `read_note` reaches a private or secret note, the server
sends an MCP *elicitation*: a form the client shows to the human, whose answer never
passes through the model, so the model cannot consent for the user. The form lists every
reader with where the text goes, how long it takes and what it costs, and marks one as
recommended:
- local only, for secret notes and the globs in `local_only`
- otherwise the first EU cloud model

Anything that leaves the machine is never preselected: the user picks it by hand. Secret
notes are offered local readers only. A client that cannot show the dialog gets a
refusal, never the text. Every decision goes to `databases/private-reads.jsonl`, with
the path, the reader, the model, the time and the cost, but no note or answer text.

**The readers, roughly** (fanless 16 GB laptop; a weekly note):

| Reader | Where the text goes | Time | Cost |
|---|---|---|---|
| Claude | the current Claude model | instant | in the subscription |
| Local model | nowhere: Ollama on this machine | 2–5 min, and search is slower afterwards while its model reloads | none |
| Cloud, EU | OpenRouter's EU endpoint and an EU-hosted provider, zero retention requested per call | 10–40 s | $0.001–0.03 |
| Cloud, non-EU | as above, in any region | similar | similar |

"Answer only to me" shows the answer in a second dialog, or in a file under
`tmp/private-answers/` (`answer_channel`). The model is told only that an answer was shown.
On a machine with 48 GB or more, the local reader takes seconds rather than minutes, and
the search model stays loaded beside it.

**Setting it up.** In `config/vault-mcp.local` (created by `install.sh`): local models,
cloud models as `id@eu|Label` or `id@zdr|Label`, `local_only` globs, and the answer
channel. Cloud models need OpenRouter keys in the macOS Keychain as `openrouter-vault-eu`
and `openrouter-vault-zdr`. Every request carries `provider: {zdr: true, data_collection:
"deny"}`, whatever the key's workspace allows. Register the server **with the full path to
`uv`**: the desktop app starts MCP servers without your shell's PATH, and a bare `uv`
times out. Give it a long tool timeout for local reads:

```bash
claude mcp add-json --scope user vault '{"type":"stdio","command":"/opt/homebrew/bin/uv",
  "args":["run","--script","--quiet","<vault>/_AI/tools/vault-mcp/server.py"],"timeout":1200000}'
```

That `timeout` covers tool calls, not startup. The server needs 6–8 s to start (most of it
importing the MCP SDK), and when a session opens a dozen servers at once on a loaded machine
that can pass Claude Code's 30-second connect limit; the server then never appears in that
session. The connect limit is global: set `MCP_TIMEOUT` (milliseconds) in the `env` block of
`~/.claude/settings.json`, e.g. `90000`.

Claude Code speaks MCP's 2026-07-28 protocol, where a server may not send requests mid-call.
The consent form therefore comes back as an *input required* result: the client shows it,
then calls `read_note` again with the answer, which the server accepts only for the note it
asked about. On this protocol "answer only to me" always uses the file channel. Older clients
that connect with the handshake get the same form mid-call.

In Claude Code the simplest consent is the one it already has. With `consent = host`, the
`guard-sensitive-read.sh` hook raises Claude Code's own approve prompt before `read_note`
runs on a private note; approve, and the server returns the note to Claude and logs the read.
The prompt appears in the chat, also over Remote Control, and the model cannot answer it.
Secret notes stay closed to Claude whatever you approve. The setting trusts the harness: in
a runtime without that hook, use `form` or `native`, where the server asks by itself.

One prompt per note gets tedious in a session that reads several, so a single yes can open
private notes for the session. The first time one is worth opening, Claude asks with a
question card, word for word "Open private notes for this session?", and the
`private-session-pass.sh` hook writes a pass from your recorded click (or from a message that
is exactly "open private notes"; "close private notes" ends it). The hook makes sure the
question comes first: until it is answered, a private `read_note` is sent back to ask it. While
the pass lasts, `read_note` opens private notes without the prompt, still logged. It is tied to the session
and lasts 24 hours at most. Claude cannot write the pass itself: the hook reads only what
Claude Code recorded of you, denies a pre-filled answer, and denies any tool call that names
the pass folder.

A client can answer that form itself: the Claude desktop app returns "decline" within
seconds when no one is there to fill it in. With `consent = native` the server skips the
form and asks with a macOS list dialog of its own, which no client can answer for you: pick
the reader, then the model if the reader needs one. It waits `consent_wait_min` (default 18,
under the 20-minute tool timeout); an unanswered dialog shares nothing and tells Claude to
ask again later, which is not the same as a refusal. "Answer only to me" then always uses the
file channel, since a second form would be declined the same way. The dialog appears on the
Mac only, so it does not reach you over Remote Control.

Without the server, the CLI is the fallback: `server.py read <path> --via <reader>`. For a
reader that shares the note (every reader except `none` and `local_me`), `server.py` itself
asks in a native macOS dialog the model cannot answer, and the `guard-vault-read-cli.sh`
hook asks as well. The hook parses a command string and can be dodged; the dialog cannot.
`AIOS_INCLUDE_PRIVATE=1` opens private notes, never secret ones, without the dialog, as it
does for `Read`.

Folder rules match without regard to case, on both routes: macOS opens `transcripts/x.md`
as `Transcripts/x.md`, so a lowercased path must not slip past a rule. The 20-minute tool
timeout covers the consent dialog, the read and the answer dialog together; a slow local
read plus a dialog left open can run past it.

## Vault maintenance

A notes vault drifts. Links break when notes are renamed, copies pile up, tags split into
spellings, and a note's one-line description stops matching what the note became. Vault
maintenance keeps that in check in three layers, and only the last one needs you.

| Layer | What it does | When |
|---|---|---|
| **Prevent** | The `obsidian` skill gives every note it writes a `description`, a sensitivity label where one applies, and quoted YAML values | on every write, automatically |
| **Detect** | A read-only report of what has drifted | every Monday, unattended |
| **Repair** | Fixes, proposed first and applied on your word | when you say so |

It is the `vault-maintenance` skill. Ask for it as "vault maintenance", "maintenance",
"health check" or "check the vault".

### What the report checks

Seven checks, and no model is involved in any of them:

- frontmatter that doesn't parse as YAML
- notes missing a `description`
- stale descriptions: the description hasn't changed, but the body has moved a lot
- broken wikilinks
- orphan notes, which nothing links to
- tags that differ only in case or separator
- likely duplicates, found two ways: Obsidian's "Note 1" copies, and note vectors from the
  search index that sit above a cosine threshold

Each section of the report names its fixer. The report carries paths and link targets only,
never note text, so it is safe to show for private notes. Links to date notes that were never
created (weekly navigation) are counted, not listed.

### How it runs, week to week

1. **Monday 07:30, without you.** A scheduled task runs `tools/vault-health-weekly.sh`. It
   writes the report to `tmp/health/YYYY-MM-DD.md` and proposes descriptions for notes still
   missing one. Normal notes go to Haiku. Notes labelled private or secret go to the local
   model, enforced in `propose.py`. It never writes a note. It needs the machine awake and the
   app running; if they aren't, the task runs the next time the app opens.
2. **In the Monday review.** "Plan my week" runs the report fresh, shows you one line ("nothing
   new", or the counts), and marks those findings as seen (`ack`). If descriptions were
   proposed, it offers the review sheet; on "apply", `frontmatter-set.py --from-jsonl` writes
   them, with a snapshot and a log line per note.
3. **Anything else is your call, one at a time:** a broken link, a duplicate to merge, a tag
   spelling.

**You don't need to remember any of this, only to do the Monday review.** A finding stays
"new" until a report has actually been shown to you. Only `ack` moves that line, and the
unattended run never acks, so skipped weeks pile up instead of disappearing.

### Recommended rhythm

- **Weekly:** a one-minute glance in the Monday review, and "apply" if descriptions are waiting.
- **Monthly, optional, about 20 minutes:** `report --all`, then clear a handful of broken links
  or duplicates.
- **Leave the orphan backlog alone.** Search finds unlinked notes anyway. An orphan is worth a
  look when it's *new*, because that is a note you just forgot to link.

### Commands

```bash
tools/vault-health.py report          # what's new since you last looked
tools/vault-health.py report --all    # every finding
tools/vault-health.py ack             # mark the current findings as seen (after showing a report)
tools/vault-health.py missing         # notes without a description, one path per line
```

**How "new" and "stale" work.** `databases/vault-health.json` holds the findings at the last
`ack` and, per note, a hash of its description plus the body's word count and headings. A
description is stale when it hasn't changed but the body has moved: at least 30% more or fewer
words (minimum 50), or two headings added or removed. The search index can't do this, because
it hashes the whole file and can't tell a body edit from a frontmatter edit. Links are resolved
from disk the way Obsidian resolves them, so the check works with Obsidian closed. It takes
about 15 s on 1,100 notes. Proposals accumulate in `tmp/health/proposals.jsonl`, so a note is
proposed once, and a proposal that failed (Ollama down) is retried the next week. Settings live
in `config/vault-health.local`.
