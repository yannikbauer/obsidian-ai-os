#!/usr/bin/env python3
"""Mark vault folders as "never read": the assistant does not open, search, scan or change
them. For folders holding other people's confidential records (clients, patients, pupils)
that cannot move out of the vault.

    never-read.py add <folder>...     apply every protection below (idempotent)
    never-read.py check <folder>...   report which protections are in place; exit 1 if any is missing
    never-read.py list                the folders currently marked

What it sets, per folder F (vault-relative):

    .claude/settings.local.json   permissions.deny: Read, Edit and Write on F/**
                                  (Claude Code refuses its own file tools there)
    config/sensitivity.local      F/* = secret   (shell and Grep reads are denied by
                                  guard-private-shell-read.sh; secret notes are never
                                  offered to Claude)
    config/search-index.local     F/* in exclude (not indexed; read_note refuses it)
    config/vault-health.local     F/* in exclude (the weekly health scan skips it)
    config/readonly-zones.local   */F/*          (no writes, also through the notes API)
    .claudeignore (vault root)    F/             (not scanned for context)

What it does not cover, and the onboarding step says so: a notes API (Obsidian Local REST
API), if one is set up, reads by a path no permission rule can see; and nothing stops the
user pasting such a note into the chat. The safest place for such records is outside the
vault. Python 3.9 compatible (macOS system python).
"""
import json
import os
import re
import sys
from pathlib import Path

AI = Path(os.environ.get("AIOS_DIR") or Path(__file__).resolve().parent.parent)
VAULT = Path(os.environ.get("AIOS_VAULT_DIR") or AI.parent).resolve()
SETTINGS = VAULT / ".claude" / "settings.local.json"
CONFIG = AI / "config"
TOOLS = Path(__file__).resolve().parent


def defaults(script):
    """The exclude default of a tool, read from its own DEFAULTS so the two cannot drift.
    Parsed from the text: vault-search.py refuses to be imported outside uv."""
    m = re.search(r'^\s*"exclude":\s*"([^"]*)"', script.read_text(), re.M)
    if not m:
        sys.exit(f"never-read: no exclude default found in {script.name}")
    return m.group(1)


def norm(folder):
    f = folder.strip().strip("/")
    if not f or f.startswith(".") or "\x00" in f or ".." in Path(f).parts:
        sys.exit(f"never-read: '{folder}' is not a vault-relative folder")
    if f == "_AI" or f.startswith("_AI/"):
        sys.exit("never-read: the assistant's own folder cannot be marked")
    if (VAULT / f).exists() and not (VAULT / f).is_dir():
        sys.exit(f"never-read: '{f}' is a file, not a folder")
    if not (VAULT / f).is_dir():  # protecting a folder before it is made is fine; a typo is not
        print(f"note: no folder '{f}' yet; check the spelling. Protections apply once it exists.")
    return f


def deny_rules(f):
    absolute = "/" + str(VAULT / f)  # "//abs/path": Claude Code's absolute form
    return [f"{tool}({p}/**)" for p in (absolute, "/" + f) for tool in ("Read", "Edit", "Write")]


def read_lines(path):
    return path.read_text().splitlines() if path.exists() else []


def write_lines(path, lines):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines).rstrip("\n") + "\n")


def exclude_line(path, default):
    """(index of the active exclude line or None, its globs)."""
    for i, line in enumerate(read_lines(path)):
        body = line.split("#", 1)[0].strip()
        if "=" in body and body.split("=", 1)[0].strip() == "exclude":
            return i, [g.strip() for g in body.split("=", 1)[1].split(",") if g.strip()]
    return None, [g.strip() for g in default.split(",") if g.strip()]


# --- each protection: (name, is_set(f), apply(f)) --------------------------------------------

def settings():
    if not SETTINGS.exists():
        return {}
    try:
        return json.loads(SETTINGS.read_text() or "{}")
    except ValueError:
        sys.exit(f"never-read: {SETTINGS} is not valid JSON; fix it first, nothing was changed")


def deny_set(f):
    have = set(settings().get("permissions", {}).get("deny", []))
    return all(r in have for r in deny_rules(f))


def deny_apply(f):
    s = settings()
    deny = s.setdefault("permissions", {}).setdefault("deny", [])
    deny.extend(r for r in deny_rules(f) if r not in deny)
    SETTINGS.parent.mkdir(parents=True, exist_ok=True)
    SETTINGS.write_text(json.dumps(s, indent=2) + "\n")


def secret_set(f):
    want = f"{f}/*"
    for line in read_lines(CONFIG / "sensitivity.local"):
        body = line.split("#", 1)[0]
        if "=" in body:
            g, lab = (x.strip() for x in body.split("=", 1))
            if g in (want, f"{f}/**") and lab == "secret":
                return True
    return False


def secret_apply(f):
    path = CONFIG / "sensitivity.local"
    lines = read_lines(path)
    want = f"{f}/*"
    kept = []
    for line in lines:  # a weaker rule for the same glob would read as the intent: replace it
        body = line.split("#", 1)[0]
        if "=" in body and body.split("=", 1)[0].strip() in (want, f"{f}/**"):
            continue
        kept.append(line)
    write_lines(path, kept + [f"{want} = secret"])


def excl(name, script):
    path = CONFIG / name

    def is_set(f):
        return f"{f}/*" in exclude_line(path, defaults(script))[1]

    def apply(f):
        i, globs = exclude_line(path, defaults(script))
        globs.append(f"{f}/*")
        line = "exclude = " + ", ".join(globs)
        lines = read_lines(path)
        if i is None:
            lines.append(line)
        else:
            lines[i] = line
        write_lines(path, lines)
    return is_set, apply


def zone_set(f):
    return any(l.split("|", 1)[0].strip() == f"*/{f}/*" for l in read_lines(CONFIG / "readonly-zones.local"))


def zone_apply(f):
    path = CONFIG / "readonly-zones.local"
    write_lines(path, read_lines(path) + [f"*/{f}/*"])


def ignore_set(f):
    return any(l.strip() in (f"{f}/", f) for l in read_lines(VAULT / ".claudeignore"))


def ignore_apply(f):
    path = VAULT / ".claudeignore"
    write_lines(path, read_lines(path) + [f"{f}/"])


si_set, si_apply = excl("search-index.local", TOOLS / "vault-search.py")
vh_set, vh_apply = excl("vault-health.local", TOOLS / "vault-health.py")

PROTECTIONS = [
    ("Claude Code file tools refuse it", deny_set, deny_apply),
    ("labelled secret (shell reads denied)", secret_set, secret_apply),
    ("left out of vault search; read_note refuses it", si_set, si_apply),
    ("skipped by the vault health check", vh_set, vh_apply),
    ("read-only (no writes)", zone_set, zone_apply),
    ("not scanned for context (.claudeignore)", ignore_set, ignore_apply),
]


def main(argv):
    if not argv or argv[0] not in ("add", "check", "list"):
        sys.exit(__doc__.split("\n\n")[1])
    if argv[0] == "list":
        i, globs = exclude_line(CONFIG / "search-index.local", "")
        for g in globs:
            f = g[:-2] if g.endswith("/*") else g
            if all(s(f) for _, s, _ in PROTECTIONS):
                print(f)
        return 0
    if len(argv) < 2:
        sys.exit(f"never-read: {argv[0]} needs at least one folder")
    folders = [norm(a) for a in argv[1:]]
    missing = 0
    for f in folders:
        for name, is_set, apply in PROTECTIONS:
            if is_set(f):
                print(f"ok    {f}: {name}")
            elif argv[0] == "add":
                apply(f)
                print(f"set   {f}: {name}")
            else:
                print(f"MISS  {f}: {name}")
                missing += 1
    if argv[0] == "add":
        print("Takes effect in the next session (Claude Code reads its settings at start).")
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
