# Obsidian Tasks — My Setup

**Role:** task-system
**Verified:** never — run the `setup` skill (or the guided setup's *Tools* step) to fill in and check this file
**Health check:** read the task inbox note named below from disk; it exists and holds checkbox lines

Obsidian itself as the to-do app, for users who have no separate one. Tasks are checkbox
lines in vault notes. There is no extra connector and no tool-named skill: the **`obsidian`
skill** does every read and write (its routing rule applies — notes API if configured, else
the file tools, never the shell), and this file says where the tasks live and how they are
written. Delete this file to stop treating the vault as the task system.

The **Tasks** community plugin (`obsidian-tasks-plugin`) is recommended, not required. With
it: due and done dates, and live task lists inside notes. Without it: plain checkboxes, which
everything below still reads.

## Where tasks live

- **Inbox:** <path of one note that collects new tasks, e.g. `Tasks.md` in the default notes folder>
- **This week:** the *Tasks* section of the current weekly note (pattern in `maps/vault-map.md`)
- **Elsewhere:** <other notes that hold tasks worth surfacing, or "none">

New tasks go to the inbox unless the user names a note or a week. "Plan my week" moves the
week's tasks into the weekly note's *Tasks* section, with the user's yes.

## Task format

```
- [ ] Call the landlord 📅 2027-01-12
- [x] Send the invoice ✅ 2027-01-08
```

Tasks-plugin emoji: 📅 due, 🛫 start, ⏳ scheduled, ✅ done (written on completion),
priorities 🔺 ⏫ 🔼 🔽. Without the plugin, write `✅ <date>` by hand when marking a task done,
so the week's review can find it.

## How the roles map

| Task-system concept | Here |
|---|---|
| open items | `- [ ]` lines in the notes above |
| done this week | `- [x]` lines whose `✅` date falls in the week (search the whole vault, not just the inbox) |
| create | append a `- [ ]` line to the inbox (or the named note) |
| complete | `[ ]` → `[x]` and add `✅ <today>`, editing that one line |
| AI staging page | none |

Edit one line at a time; never rewrite a note to change a task. Live `tasks` query blocks are
read-only: they show tasks, they do not hold them.

## Conventions

- <anything else: tags or categories you use, recurring tasks, what never goes here>
