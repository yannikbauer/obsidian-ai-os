---
name: remote-control
description: Switch Remote Control on for another Claude Code session — usually today's run of a scheduled task (daily check-in, job digest, newsletter digest, …) — so the user can follow and answer it from the phone. Scheduled runs start with it off and cannot switch it on themselves. Trigger on "switch on remote control for X", "wake up the X session", "wake-up call to X", "I want X on my phone", "make the check-in reachable from my phone", or any ask to turn Remote Control on for a session other than this one.
---

# Remote Control for another session

**The request is the approval.** "Switch it on for X" means: do it from here, now. Don't
ask again, and don't ask the target session to try first.

**Why it works this way:** a scheduled run's own `set_remote_control("self")` is refused
(it needs a person, and nobody opened that run). From an attended session it works, but
only while the target is **live**: on a finished one it fails with "requires an active
session". A message makes it live.

## Steps

1. **Find the target.** `list_sessions` (limit ~40); match the user's words against titles
   (scheduled runs are titled after their task, e.g. "Daily check-in (09:00)"). Take the
   newest match, normally today's run. "All of them" = today's run of each scheduled
   task. Two plausible targets → ask which one.
2. **Already on** (`remoteControlActive: true`) → say so in one line, stop.
3. **Not live** → wake it with `send_message`:
   > Remote Control for this session is being switched on from another session, at the
   > user's request. Don't call set_remote_control yourself. Stand by and write nothing
   > until the user writes here; reply with one line on where this run stands.
4. **Switch it on** right away (don't wait for the reply): `set_remote_control(id, true)`.
   If auto mode bounces it ("a hook changed this call's input"), call it once more with
   exactly the input the error quotes. One retry, no more.
5. **Verify** with `get_session(id)`: `on` → done; `connecting` → check once more.
   Report one line with a link to the session, plus the target's status line if it came.

## If it fails

Say why in one line, with the error text. Don't loop. If the session can't be reached at
all, the fallback is to do the task here (e.g. the check-in) while the scheduled run stands
by. Never switch Remote Control **off** unless asked.
