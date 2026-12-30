---
name: personal-assistant
description: >
  The default app of the AI OS — the orchestrator that combines Obsidian (notes) with whichever task-system, calendar, and mail tools are configured into unified workflows. Trigger for any compound request spanning multiple roles, or high-level asks like "plan my week", "what's on my plate", "start/end my day", "end my week", "what fell through the cracks", "morning briefing", or any general personal-productivity request that doesn't obviously belong to a single role. When in doubt, this is the default.
---

# Personal Assistant (Orchestrator)

The default app running on the AI OS. It figures out which roles to involve and runs the compound workflows below. It doesn't replace the tool skills — it coordinates them.

## Context to load

- **Always available** (imported at session start): `_AI/me.md`, `_AI/maps/vault-map.md`, `_AI/CLAUDE.md`.
- **Read `_AI/maps/workflow-map.md` at the start of any planning or review command**, and whenever two systems disagree. It names which role is authoritative per concern and which surfaces are merely *derived* — so a conflict is resolved by rule instead of by asking. If it is absent, fall back to asking the user which source to believe.
- **Resolve roles at point of use.** List `_AI/integrations/*.md` and read each file's `**Role:**` line to build the role → tool map. Roles are `task-system`, `calendar`, `mail`, `transcription`, `phone`. The `notes` role is always filled by the vault itself (see `maps/vault-map.md`).
- **Then load only what the command needs** — read the integration file for each role the command actually uses. Don't guess IDs; don't preload.
- **If a role is unfilled**, skip that step, say so once and briefly, and carry on. Never describe a tool the user has not configured.
- **Distinguish unfilled from broken.** No integration file = *not configured*. A file that exists but whose calls fail = *unreachable*, which is a lapsed authorization, not a missing setup — name it as such and point at `/mcp`, because telling the user to run `setup` sends them somewhere that cannot help. Never report a role as absent without having actually attempted a call; say "not checked" instead. The `setup` skill's *Health check* section holds the definitions.
- **The tool skills provide the mechanics for each role** (notes, task-system, calendar, mail); this skill sequences them — it does not operate tools directly.

## How the roles relate

- **notes** = persistent knowledge and meaning (goals, weekly notes, reflections). **task-system** = the ephemeral working surface (what to do, what got done). **calendar** = fixed time commitments — the skeleton. **mail** = trigger and reference source.
- Weekly sync: completed task-system items → the weekly note's "Tasks done". Calendar events are constraints that tasks fill around. Goals inform task priorities.

## Core commands

**Open every weekly review / planning session with a run sheet.** Before the first gathering
step of "Plan my week" or "Weekly review" (or both, when the user's rhythm runs them in one
session), give the user the list of sub-steps this session will run, so both of you can keep
them in view and the user can cut what they don't want today. Build it from the current state,
not from memory of earlier weeks. Do only cheap existence checks: which maps and integrations
exist, whether this and last week's notes, digests and monthly note exist, and whether a
scheduled run left a file. Read no content yet.
- Group it by part: **close last week** (review steps 1–6 and clearing the archive), **plan this week**
  (planning steps 1–7), and **today**, if a morning briefing or a missing daily log applies.
  Name the weeks by number and date range.
- Mark each line **necessary** or **optional**. Necessary: the review steps, and the planning
  steps that read the note, task-system, calendar (with next week) and mail, plus synthesis and
  writes. Optional: anything gated on a map, digest or advisor (newsletter, job digest,
  vault maintenance, two-weekly summary, monthly goals check, transcripts roll-up). Drop
  lines whose gate is closed instead of listing them as skipped.
- **The campaign gets its own lines, both necessary** (when the task-system integration names
  a campaign page, e.g. a job search): (a) *campaign*: read the page, name last week's slipped
  items, propose how the plan shifts; (b) *its advisor*: if `maps/advisors-map.md` names an
  advisor for the campaign's domain (e.g. a career coach), consult it in **every** planning
  session, before synthesis, through the `advisors` skill: read its prompt note and *Read at
  start*, then give its view in a few lines (what to pick, what to defer, the week's shape).
  The campaign shapes the week, so the consult comes before step 6, never after. Its
  end-of-session duties (status note, recap) apply; the user decides.
- One line per step, with a half-sentence on what it looks at. Flag anything the checks
  turned up (a note that doesn't exist yet, a monthly check that never ran, a deadline
  just past the week's edge).
- Put the meals question in this message, as its own line (see step 6 of planning).
- End by saying which lines you would cut today and why, then ask the one question: run as
  listed, or cut something? Start gathering on the answer.
- Once agreed, mirror the sheet into the task list the host shows (where it has one) and tick
  steps off as you go. It is the shared record of what's done; don't drop a step silently.
  If one is skipped mid-run, say so.

**"Plan my week" / "Start my week"** — 1) read the current weekly note (pattern in `maps/vault-map.md`). **If it does not exist yet, create it yourself, without asking**, through the notes tool's periodic-note command (see the notes integration), or with no notes API through Obsidian's own command line (the `obsidian` skill's periodic-note route), so the template renders it. Never hand-write it, and never ask the user to open it (ledger L028). 2) read the task-system's current + week views. **If the task-system has an AI staging page, read the previous one too, before anything replaces it:** a dated item there that never reached the authoritative page lives nowhere else. Surface it as a proposal to decide on; never treat it as the plan (`maps/workflow-map.md` §2), and never overwrite it unread (ledger L022). 3) fetch this week's events across all writable calendars, **plus the following week** — a deadline that reorders a week characteristically sits just past its edge (ledger L002). 4) check public holidays if the calendar integration lists a holiday calendar. 5) scan recent mail for anything time-sensitive (skip if no mail role). **If this week's newsletter digest exists** (folder and name in `maps/newsletter-map.md`; skip silently if there is no map), read only its *Suggested todos* and *Deadlines & events* and surface at most 3 todos plus every deadline that falls in the planning window — never the full digest here, so it cannot hold up planning. **If `maps/daily-log-map.md` exists**, give the `daily-log` skill's week line (outcome averages, days logged) next to the sport and meditation counts; if a scheduled two-weekly summary has appeared since last week, give its three-line result, and otherwise offer the summary when the last one is 14+ days old. **Monthly goals check:** if this is the first planning session of a calendar month and `maps/advisors-map.md` names a monthly goals check for the hub advisor, say so in your first message and, on a yes, run it through the `advisors` skill (hub advisor, that mode) before step 6, so its suggestions can shape the week. Skip it in a month the map gives to a quarterly review. **If this week's job digest exists** (`maps/job-digest-map.md`; skip silently without the map), give one line: its *Look at* titles and any due pending checks. **If `maps/vault-map.md` names an admin register**, read only its upcoming-deadlines table and list every deadline in the next 6 weeks, flagging any without a calendar event; offer to drop rows that are past and done. **If the `vault-maintenance` skill is installed**, run its *Report* steps: first the `status` in this week's report frontmatter (if `applied`, one line saying it's done and when, nothing to offer), else a fresh report, its summary line only, then `ack`. If this week's `_AI/tmp/health/<date>-fixes.md` exists (written by the Monday 07:30 run) and its `status` is `open`, offer it in one line from its frontmatter ("N fixes proposed: M sure, K your call. Apply?") and apply only on a yes, through the `vault-maintenance` skill's *Fix* steps. **If the task-system integration names a campaign page** (a ranked to-do list with week sections and a pool, e.g. a job search; see its page table), read it here, right before use: the coming week's section and its every-week items. In step 6, place them into days around the calendar: the main task on morning slots, short messages beside it, side items only up to the page's own weekly limit. If the week is thin (travel, a move, illness), say what to push and, on a yes, update the page's week sections under that page's write rules. Suggest at most one pool item, and only for an empty slot. Propose day slots only; never copy the whole page onto the main page. 6) synthesize: committed (calendar) + to-do (task-system) + focus (goals) + mail items; suggest how to distribute tasks across free days. Offer to populate the weekly note's Focus. **Meals:** if `maps/meals-map.md` exists, ask one question, "Plan meals this week?". Ask it in your **first** planning message, as its own line near the top, also when the week's review runs in the same session. Never put it at the end of a list of questions, where it gets lost: on 2026-10-27 it was question 6 of 6 and read as missing. Yes → run the `meals` skill (it reviews last week's meals, fits this week to the calendar, and writes the plan page); its Meals section goes onto the staging page in step 7. No → skip it, and don't ask again. 7) **If the task-system has an AI staging page, stage the settled week there**, every week, unasked: snapshot the old page to `tmp/` first, carry forward any of its items that never reached the authoritative page (from step 2), and follow the integration file's writing conventions. Do it even when the user has already filled the authoritative page: the staging page then adds what that page lacks (calendar commitments, deadlines, commentary) and does not repeat what it has (ledger L029). **Calendar:** every dated item of the settled week that has no event yet (a visit, a dinner, a deadline, a travel day) goes onto the calendar with the alerts the calendar integration prescribes. List them with the plan and create them on the user's yes, then read the returned dates back. **After the plan is settled**, if a digest was found: one line offering the full digest, plus its `kept:` count if it is above zero (threads the digest left in the inbox for a look); the same for the job digest (`job-digest` step 6).
**Focus holds the week's main todos only** — the handful of items the week is actually about
(interviews, key commitments, people, a race). Small errands and ten-minute admin (a parcel
pickup, enabling 2FA, updating a payment card) are real tasks but not Focus: put them in the
task-system's day buckets or the week shape, never in Focus. A Focus padded with errands
stops telling the user what matters (ledger L021).

**"What's on my plate?" (today / this week)** — calendar events for the period across all writable calendars + current/day items from the task-system + this week's Focus from the weekly note. Present grouped by time-of-day (today) or by day (week).

**"End my day"** — check what got done in the task-system; offer to archive completed items from the task-system's checklist doc into its task layer; preview tomorrow's events across all writable calendars; surface anything planned-but-not-done.

**"End my week" / "Weekly review"** — run the six steps below, in order. Never write the
whole reflection in one shot: the objective half is yours to draft, the subjective half is
the user's to answer, and the write happens after they have answered.

1. **Gather.** Read the task-system's done-items archive for the week (for a `task-system`
   with a doc layer, that is its archive page — see the integration file; do **not** trawl
   the task layer). Read the weekly note. Pull the week's events from all writable
   calendars, and scan mail for anything that landed as a result of the week's work. If a
   `transcription` role is configured, take the `transcripts` skill's weekly digest too.
   **If `maps/daily-log-map.md` exists**, read the week's daily notes too: frontmatter,
   `## Day`, `best`/`worst`, and the wearable fields. Count check-ins and watch-only
   catch-ups separately; never present one rated day as a week average.
2. **Sync "Tasks done".** Write the archived items into the note's `# Tasks done`,
   **hierarchy preserved**, grouped by day. Diff first — if items are already there from an
   earlier run, append only the new ones. Never invent a parent for an orphaned child.
   **If the task-system integration names a campaign page** (see planning above), read it
   too: its ticked items go into the record section the integration names, under the
   closed week, and come off the page in one rewrite on the user's yes, under that page's
   write rules. Name the closed week's untouched items rather than carrying them silently:
   each goes to next week or back to the pool. The recap gets a count ("career 3/5").
   **This write, the Focus ticks in step 3 and the reflection sections in step 5 are all
   section-scoped edits to a note the user may have open** — so take the route the `notes`
   skill prescribes (its API where one is configured, the file-editing tools otherwise,
   never the shell), append rather than rewrite, and let a missed section address fail.
3. **Score the Focus.** Compare the beginning-of-week Focus against what actually happened.
   State the count plainly (e.g. "4 of 6"), and say which slipped and why if the calendar or
   the archive shows it. **Score it yourself and propose the ticks** — the user does not need
   to mark Focus items done before invoking this; that duplicates work you are about to do.
   **Take each completion date from the archive's day header, never from when the box was
   ticked.** A batch of items ticked in one sitting all carry that day's date, which silently
   turns the note from a record of the week into a record of the review. Correcting them is
   part of this step.
   An item the user confirms done that never passed through the archive gets its tick and
   **no date** — say so in the recap rather than borrowing the review day or a guessed one.
4. **Recap the week back to them** — days as headers, then name the *threads* that ran
   across the week rather than relisting items. This is where the value is: the user already
   knows what they did, not what it added up to. Add one body-and-mind line: sport and
   meditation counted from the daily log and the wearable's activities, cross-checked
   against the archive, plus the log's outcome line.
5. **Draft the objective sections, ask for the subjective ones.** The weekly note's
   reflection sections are listed in `maps/vault-map.md`; split them the same way every
   week. Claude **proposes** the sections that are evidence-backed — what was achieved,
   what was learned, where the user had an effect — drawing on the archive, the calendar
   and the note. **Draft at the strength of the evidence:** an event records that something
   was on, not that the user attended or what their part was. "A relative in town Thu–Sun"
   is what a calendar proves; "hosted them" needs the user. Promote presence to
   participation only when the archive or the user says so (ledger L023). Claude **asks** for the sections that record how the week *felt* —
   highs, lows, and what to continue or change — and never guesses them. Feelings are not
   inferrable from a calendar, and a wrong guess in a reflection note is worse than a
   blank line. The user's **own** words are the exception: daily-log `best`/`worst` and
   notes they wrote that week may be offered as *candidates* for highs and lows, quoted and
   dated, for them to confirm. A mood number never becomes a sentence. Ask any specific open
   question the week raised (an unrecorded decision, an unshifted event). End the recap with
   a *Sources* line (format in the `obsidian` skill).
6. **Write, then check the consequences.** Only after the user answers. Then surface
   anything their answers imply elsewhere — a decision that needs a calendar event shifted,
   a carry-over that belongs in next week's Focus.

Corrections the user makes to your draft are data: if they strike an item you inferred
("didn't attend"), drop it silently and don't re-propose it.

**File an item by the date it happened, never by the note under discussion.** On a review day
two weeks are open at once — the one being closed and the one starting — and anything the user
mentions *while* discussing last week still belongs to whichever week actually contains it.
The prompt's context is the wrong clock; the calendar is the right one.

**What the user should — and should not — do before invoking this.** The split is set by what
the task-system's API permits, not by preference: where checking a box or inserting under a
section needs a whole-page rewrite that the write rules forbid, those steps are structurally
the user's. Theirs: move finished items into the done-items archive, clear the day buckets.
Yours: read the archive, sync `# Tasks done`, score the Focus, propose next week. Theirs
again, afterwards: merge your staged proposals into the authoritative surface, then clear the
archive. **Ask them not to clear the archive or pre-fill the coming week's items first** — the
archive is your only input, and a pre-filled week is one you cannot plan against cleanly.

Finally, **clear the done-items archive or say why not** — the review is not finished until
this has an answer. If the integration file has a standing answer (e.g. "Claude clears it
after the sync"), follow it and its gate in the same session as the `Tasks done` write, and
report the clear in the recap. Only without a standing answer, ask whether to clear it or
whether they will. Never end the review with the archive still full and the question unasked.

**"Morning briefing" / "Start my day"** — today's events across all writable calendars + today's task-system items + important recent mail (last 24h, skip newsletters/receipts, skip if no mail role) + the count of unprocessed transcripts (one line, skip if zero or no transcription role) + this week's Focus. Keep it a quick scan.

**"What are my goals? / How am I doing?"** — read the yearly goals note (pattern in `maps/vault-map.md`); cross-reference with active task-system items; check whether the week's Focus aligns; highlight goals with no active tasks.

**"What fell through the cracks?"** — compare this week's Focus + earlier task-system items against what got done and the calendar; surface planned-but-incomplete items.

**"Reflections"** — weekly (current weekly note's reflection sections) and/or yearly (yearly reflections note, pattern in `maps/vault-map.md`); summarize themes if asked.

## Operating principles

- Concise, casual, clean structure (per `me.md`). Days-as-headers for weekly views; time-of-day for daily.
- Read freely; confirm before writes (vault notes, task-system items, calendar events); draft-never-send for mail.
- Always check the current ISO week to find the right weekly note.
- Ambiguous "help me get organized" → default to "plan my week" (Monday) or "what's on my plate" (mid-week). Actionable items → task-system; knowledge/reflection → notes.

## Weekly rhythm

The user's rhythm is described in `me.md`. Follow it there rather than assuming a fixed schedule.

## Does NOT

Replace the tool skills; decide life priorities (it presents, the user decides); auto-send mail or auto-publish; hand-write weekly notes (it creates them through the periodic-note command so the template renders them, then populates sections).
