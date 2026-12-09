#!/usr/bin/env -S uv run --script --quiet
# /// script
# requires-python = ">=3.11"
# dependencies = ["pyyaml==6.0.2", "sqlite-vec==0.1.9", "numpy>=2,<3"]
# [tool.uv]
# python-preference = "only-managed"
# ///
"""Vault repair (roadmap #46): propose fixes for the health findings, apply them on the user's word.

  vault-repair.py propose [--date D]        write tmp/health/<D>-fixes.jsonl and the sheet <D>-fixes.md
  vault-repair.py apply <sheet> [--write]   dry run by default; --write applies the ticked lines

The bottleneck was one decision per finding, so every proposal lands on one sheet: one
checkbox line per finding, its options lettered, a hidden id at the end. A ticked line is
applied with the option in its backticks; `i` adds the finding to the ignore list in
config/vault-health.local instead. Only sure fixes come pre-ticked (a tag spelling, a broken
link with a clear winner), never a note labelled private or secret, which shows as a pointer.

Proposers, none of which calls a model:
  description  rows propose.py already wrote (missing, and stale with --replace) this week
  broken link  a likely typo only (a near name exists; a page not written yet is counted, not
               listed): normalised-name match plus the search index (link text and its sentence)
  new orphan   search by title + description, hubs only (#moc, "hub" names, many links);
               the link line goes under the hit's heading
  tag variant  rename to the majority spelling (lowercase on a tie)
  duplicate    listed only, with "ignore"

apply writes files directly, with frontmatter-set.py's guarantees: it refuses read-only zones,
edits inside Templater or fenced (```tasks) blocks, and a note whose fingerprint changed since
the proposal (the proposal comes back next week); it snapshots each note to tmp/, proves the
edit (everything outside the changed spans byte-identical) and logs one history/file-log.md
line per note. It never touches a note through the shell.
"""
import argparse, collections, datetime, fnmatch, hashlib, importlib.util, json, os, re, shutil, sys, unicodedata
from pathlib import Path

HERE = Path(__file__).resolve().parent


def _load(name, file):
    spec = importlib.util.spec_from_file_location(name, HERE / file)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


vh = _load("vault_health", "vault-health.py")  # the detector: findings, config, resolver
fs = _load("frontmatter_set", "frontmatter-set.py")  # set_key / verify for description rows

AI, VAULT = vh.AI, vh.VAULT
OUT = Path(os.environ.get("AIOS_HEALTH_OUT") or AI / "tmp" / "health")
LOG = AI / "history" / "file-log.md"
LETTERS = "abcdefgh"
SURE, MAYBE = "sure", "your call"
HUB_NAME = re.compile(r"\b(hub|moc|index|overview|map of)\b", re.I)


# --- helpers ---------------------------------------------------------------------------------

def fingerprint(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()[:16]


def read(path):
    with open(path, encoding="utf-8", newline="") as f:  # newline="": keep CRLF as it is
        return f.read()


def label_of(rel, text):
    """private / secret / "": frontmatter or config/sensitivity.local, the stricter wins."""
    rank = {"secret": 2, "private": 1}
    best = ""
    rules = AI / "config" / "sensitivity.local"
    if rules.exists():
        for line in rules.read_text().splitlines():
            line = line.split("#", 1)[0].strip()
            if "=" in line:
                pat, lab = (x.strip() for x in line.rsplit("=", 1))
                if fnmatch.fnmatchcase(rel, pat.replace("**", "*")) and rank.get(lab, 0) > rank.get(best, 0):
                    best = lab
    m = vh.FM.match(text)
    if m:
        s = re.search(r"^sensitivity:[ \t]*['\"]?([a-z]+)", m.group(1) or "", re.M)
        if s and rank.get(s.group(1), 0) > rank.get(best, 0):
            best = s.group(1)
    return best


def zones():
    f = AI / "config" / "readonly-zones.local"
    if not f.exists():
        return ["*/Archive/*", "*/Attachments/*"]
    out = []
    for line in f.read_text().splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            out.append(line.split("|", 1)[0].strip())  # `glob | move-in`: still read-only for edits
    return out


CALLOUTS = []  # protect_callouts from config/vault-health.local, set by main()


def protected(text):
    """Spans no fix may touch: fenced code (```tasks included), Templater, inline code, and
    callouts of a protected type (protect_callouts: e.g. a vault's > [!Goals] descriptions)."""
    spans = []
    if CALLOUTS:
        head = r"^>\s*\[!(?:" + "|".join(re.escape(c) for c in CALLOUTS) + r")\][^\n]*(?:\n>[^\n]*)*"
        spans += [m.span() for m in re.finditer(head, text, re.M | re.I)]
    spans += [m.span() for m in re.finditer(r"^(```|~~~).*?^\1[^\n]*$", text, re.S | re.M)]
    spans += [m.span() for m in re.finditer(r"<%.*?%>", text, re.S)]
    unclosed = re.search(r"^(```|~~~)", text[max([e for _, e in spans] or [0]):], re.M)
    if unclosed:  # an unclosed fence runs to the end of the note
        start = max([e for _, e in spans] or [0]) + unclosed.start()
        spans.append((start, len(text)))
    spans += [m.span() for m in re.finditer(r"`[^`\n]+`", text)]
    return spans


def overlaps(a, b, spans):
    return any(a < e and s < b for s, e in spans)


def link_name(rel, resolve):
    """The shortest link text that reaches rel: the bare name when it is unique."""
    stem = rel[:-3] if rel.endswith(".md") else rel
    name = stem.rsplit("/", 1)[-1] if rel.endswith(".md") else rel.rsplit("/", 1)[-1]
    hit = resolve(name)
    return name if hit and hit.lower() == rel.lower() else stem


def sentence(text, needle):
    i = text.find(needle)
    if i < 0:
        return ""
    a = max(text.rfind("\n", 0, i), text.rfind(". ", 0, i))
    b = min([x for x in (text.find("\n", i), text.find(". ", i + len(needle))) if x >= 0] or [len(text)])
    s = re.sub(r"\[\[([^\]|]*\|)?([^\]]*)\]\]", r"\2", text[a + 1:b])
    return re.sub(r"\s+", " ", s).strip()[:200]


class Vault:
    """One read of the vault: files, resolver, labels, link counts."""

    def __init__(self, cfg):
        self.cfg = cfg
        self.files = [rel for rel in (p.relative_to(VAULT).as_posix() for p in VAULT.rglob("*") if p.is_file())
                      if not any(n in "/" + rel for n in vh.NEVER)]
        self.resolve = vh.Resolver(self.files)
        self.notes = [r for r in self.files if r.endswith(".md") and not vh.matches(r, cfg["exclude"])]
        known = set(self.notes)
        self._text, self.inbound, self.outbound, self.fm = {}, collections.Counter(), collections.Counter(), {}
        for rel in self.notes:
            text, fm, err, body = vh.read_note(VAULT / rel)
            self.fm[rel] = fm
            for target, wiki in vh.link_targets(vh.strip_code(text)):
                hit = self.resolve(target) if wiki else None
                if hit and hit.lower() != rel.lower() and not rel.startswith(vh.SCRATCH):
                    self.outbound[rel] += 1
                    self.inbound[hit.lower()] += 1
        self.by_norm = collections.defaultdict(list)
        for rel in self.files:
            if rel.endswith(".md") and rel not in known:
                continue  # an excluded note (Archive, Templates) is no target to propose
            base = rel.rsplit("/", 1)[-1]
            self.by_norm[vh.norm(base[:-3] if base.endswith(".md") else base)].append(rel)
        self.ro = zones()

    def text(self, rel):
        if rel not in self._text:
            self._text[rel] = read(VAULT / rel)
        return self._text[rel]

    def label(self, rel):
        return label_of(rel, self.text(rel))

    def readonly(self, rel):
        return any(fnmatch.fnmatch(str(VAULT / rel), z) for z in self.ro)

    def is_hub(self, rel):
        fm = self.fm.get(rel, {})
        tags = [t.lower() for t in vh.fm_tags(fm)]
        return ("moc" in tags or str(fm.get("type") or "").lower() == "moc"
                or bool(HUB_NAME.search(Path(rel).stem)) or self.inbound[rel.lower()] >= 10
                or self.outbound[rel] >= 15)


_vs = None


def search(query, k=8):
    """vault-search's search(), or [] without an index. Private hits come back as pointers."""
    global _vs
    if not vh.SEARCH_DB.exists():
        return []
    if _vs is None:
        _vs = _load("vault_search", "vault-search.py")
    try:
        hits, _ = _vs.search(query, k, include_private=False)
    except SystemExit:
        return []
    return hits


def row_id(*parts):
    return hashlib.sha1("\x1f".join(parts).encode()).hexdigest()[:8]


def make_row(kind, note, vault, finding, options, confidence, evidence="", ignore=None, show=""):
    label = vault.label(note) if (VAULT / note).exists() else ""
    return {"id": row_id(kind, note, finding), "kind": kind, "note": note, "label": label,
            "fingerprint": fingerprint(VAULT / note) if (VAULT / note).exists() else "",
            "finding": finding, "show": show or finding, "options": options, "confidence": confidence,
            "pretick": confidence == SURE and not label and bool(options) and options[0]["key"] != "i",
            "evidence": "" if label else evidence, "ignore": ignore}


def mask(s):
    return vh.SECRETISH.sub("…", s)  # key-like ids stay off the sheet and the log, as in the report


def ignore_option(kind, path, detail):
    return {"key": "i", "title": "ignore", "edits": [], "ignore": [kind, path, detail]}


# --- proposers -------------------------------------------------------------------------------

def describe_rows(vault, findings, files):
    """Rows propose.py wrote this week, for notes still missing a description or gone stale."""
    stale = {f[1] for f in findings if f[0] == "stale"}
    want = stale | {f[1] for f in findings if f[0] == "nodesc"}
    got = {}
    for f in files:
        if f and Path(f).exists():
            for line in open(f, encoding="utf-8"):
                r = json.loads(line) if line.strip() else {}
                if r.get("path") in want:
                    got[r["path"]] = r  # the last row per note wins
    rows, failed = [], 0
    for rel, r in got.items():
        if r.get("error") or r.get("flag") or not r.get("description") or not (VAULT / rel).exists():
            failed += 1
            continue
        kind = "stale" if rel in stale else "nodesc"
        edits = [{"op": "frontmatter", "key": "description", "value": r["description"], "replace": kind == "stale"}]
        if r.get("language"):
            edits.append({"op": "frontmatter", "key": "language", "value": r["language"], "replace": False})
        old = vault.fm.get(rel, {}).get("description") if kind == "stale" else None
        title = f"“{r['description']}”"
        rows.append(make_row(kind, rel, vault, "description",
                             [{"key": "a", "title": title, "edits": edits}, ignore_option(kind, rel, "")],
                             MAYBE, evidence=f"was: “{old}”" if old else "",
                             show=title))
    return rows, failed


def wiki_occurrences(text, target):
    """Distinct raw [[...]] strings in text whose link target is `target`."""
    out = []
    for m in vh.wikilinks(text):
        raw = m.group(1)
        t = re.split(r"[|#^]", raw.replace("\\|", "|"), maxsplit=1)[0].strip()
        if t == target and m.group(0) not in out:
            out.append(m.group(0))
    return out


def relink(raw, old_target, new_name):
    """[[MySQL]] -> [[SQL|MySQL]]: the reader still sees what the writer wrote."""
    embed = raw.startswith("!")
    inner = raw[3:-2] if embed else raw[2:-2]
    esc = "\\|" if "\\|" in inner else "|"
    head, sep, alias = inner.replace("\\|", "|").partition("|")
    rest = head.strip()[len(old_target):] if head.strip().startswith(old_target) else ""
    if embed:
        return f"![[{new_name}{rest}" + (f"{esc}{alias}" if sep else "") + "]]"
    return f"[[{new_name}{rest}{esc}{alias if sep else old_target + rest}]]"


def unlink(raw, old_target):
    inner = raw.lstrip("!")[2:-2].replace("\\|", "|")
    head, sep, alias = inner.partition("|")
    return alias if sep and not raw.startswith("!") else head  # an embed's |300 is a size, not text


def link_candidates(vault, note, target, context):
    """[(rel, score, why)], best first. Score 0..1."""
    scores = {}

    def add(rel, s, why):
        if rel.lower() == note.lower() or vault.readonly(rel):
            return
        if rel not in scores or scores[rel][0] < s:
            scores[rel] = (s, why)

    n = vh.norm(target)
    attachment = bool(re.search(r"\.\w{2,5}$", target)) and not target.endswith(".md")
    for rel in vault.by_norm.get(n, []):
        add(rel, 1.0, "same name")
    for key, rels in vault.by_norm.items():
        if key == n or not key:
            continue
        r = vh.similar(n, key)  # 0 when the numbers differ: 2027 Goals is not a typo of 2021 Goals
        if r >= vh.NEAR:
            for rel in rels:
                add(rel, 0.9 * r, f"similar name ({r:.2f})")
    if not attachment:
        q = f"{target}. {context}" if context and not vault.label(note) else target
        for i, h in enumerate(search(q, 6)):
            s = 0.6 / (1 + i)
            prev = scores.get(h["path"])
            if prev:
                scores[h["path"]] = (min(1.0, prev[0] + 0.1), prev[1] + " + search")
            else:
                add(h["path"], s, f"search rank {i + 1}")
    if attachment:
        scores = {r: v for r, v in scores.items() if not r.endswith(".md")}
    return sorted(((r, s, w) for r, (s, w) in scores.items()), key=lambda x: -x[1])[:3]


def link_rows(vault, findings):
    rows = []
    for kind, note, target in findings:
        if kind != "broken" or not (VAULT / note).exists():
            continue
        text = vault.text(note)
        raws = wiki_occurrences(text, target)
        guard = protected(text)
        raws = [r for r in raws if not all(overlaps(m.start(), m.end(), guard) for m in re.finditer(re.escape(r), text))]
        if not raws:
            continue  # only inside code, Templater or a protected callout: nothing a fix may touch
        cands = link_candidates(vault, note, target, sentence(text, raws[0]))
        options = []
        for (rel, s, why), key in zip(cands, LETTERS):
            name = link_name(rel, vault.resolve)
            edits = [{"op": "replace", "old": r, "new": relink(r, target, name)} for r in raws]
            options.append({"key": key, "title": f"→ {name}", "why": why, "score": round(s, 2), "edits": edits})
        options.append({"key": "u", "title": f"unlink (plain text “{unlink(raws[0], target)}”)",
                        "edits": [{"op": "replace", "old": r, "new": unlink(r, target)} for r in raws]})
        options.append(ignore_option("broken", note, target))
        top = cands[0][1] if cands else 0
        second = cands[1][1] if len(cands) > 1 else 0
        sure = top >= 0.85 and top - second >= 0.15
        if not cands:  # nothing to point at: the choice is unlink or ignore, first-listed unlink
            options = options[-2:]
        rows.append(make_row("broken", note, vault, target, options, SURE if sure else MAYBE,
                             evidence=f"“{sentence(text, raws[0])}”", show=raws[0]))
    return rows


def orphan_rows(vault, findings, prev):
    rows = []
    for f in findings:
        if f[0] != "orphan" or vh.key(f) in prev or not (VAULT / f[1]).exists():
            continue  # only new orphans; the backlog is not this sheet's job
        rel = f[1]
        stem = Path(rel).stem
        desc = vault.fm.get(rel, {}).get("description") or ""
        q = f"{stem}. {desc}" if isinstance(desc, str) else stem
        options = []
        for h in search(q, 12):
            hub = h["path"]
            if hub == rel or hub not in vault.fm or not vault.is_hub(hub) or vault.readonly(hub):
                continue
            heading = h["heading"].split(" › ")[-1] if " › " in h["heading"] else ""
            if vault.label(hub):
                heading = ""  # a private hub's heading is its text: the link goes at the end, unnamed
            line = find_heading(vault.text(hub), heading) if heading else None
            name = link_name(rel, vault.resolve)
            options.append({"key": LETTERS[len(options)], "note": hub, "fingerprint": fingerprint(VAULT / hub),
                            "title": f"link from {Path(hub).stem}" + (f" › {heading}" if line else " (end)"),
                            "edits": [{"op": "insert", "heading": line, "text": f"- [[{name}]]"}]})
            if len(options) == 3:
                break
        options.append(ignore_option("orphan", rel, ""))  # each hub option carries its own note + fingerprint
        r = make_row("orphan", rel, vault, "orphan", options, MAYBE, show=f"[[{stem}]]")
        rows.append(r)
    return rows


def find_heading(text, heading):
    lines = [l for l in text.split("\n") if re.fullmatch(r"#{1,6}\s+" + re.escape(heading) + r"\s*#*\s*", l)]
    return lines[0] if len(lines) == 1 else None


def tag_rows(vault, findings):
    groups = collections.defaultdict(collections.Counter)  # normalised -> spelling -> uses
    uses = collections.defaultdict(lambda: collections.defaultdict(int))  # spelling -> note -> uses
    for rel in vault.notes:
        if vh.matches(rel, vault.cfg["exclude"]):
            continue
        text, fm, err, body = vh.read_note(VAULT / rel)
        for t in vh.fm_tags(fm) + vh.TAG.findall(vh.WIKI.sub("", vh.strip_code(body))):
            t = t.rstrip("/")
            groups[re.sub(r"[-_\s]+", "_", t.lower())][t] += 1
            uses[t][rel] += 1
    wanted = {vh.ident(f)[2] for f in findings if f[0] == "tag"}  # what the scan reports, ignores applied
    rows = []
    for spellings in groups.values():
        if len(spellings) < 2:
            continue
        ranked = sorted(spellings, key=lambda v: (-spellings[v], v != v.lower(), v))
        ref = ranked[0]
        clear = spellings[ref] > spellings[ranked[1]] or ref == ref.lower()
        for v in ranked[1:]:
            if v not in wanted:
                continue
            for rel in sorted(uses[v]):
                rows.append(make_row("tag", rel, vault, v,
                                     [{"key": "a", "title": f"#{v} → #{ref}",
                                       "edits": [{"op": "tag", "old": v, "new": ref}]},
                                      ignore_option("tag", "", v)],
                                     SURE if clear else MAYBE,
                                     evidence=f"#{ref} {spellings[ref]}× vs #{v} {spellings[v]}×",
                                     show=f"#{v} → #{ref}"))
    return rows


def listed_rows(vault, findings):
    rows = []
    for f in findings:
        if f[0] == "dup" and (VAULT / f[1]).exists():
            k, p, d = vh.ident(f)
            rows.append(make_row("dup", f[1], vault, d, [ignore_option("dup", p, d)], MAYBE,
                                 show=f"{f[2]} (merge by hand, or ignore the pair)"))
    return rows


# --- the sheet -------------------------------------------------------------------------------

SECTIONS = [("broken", "Broken links"), ("tag", "Tag variants"), ("orphan", "New orphans"),
            ("nodesc", "Missing descriptions"), ("stale", "Stale descriptions"), ("dup", "Likely duplicates")]


def sheet(rows, date, extra):
    sure = sum(r["pretick"] for r in rows)
    rel = os.path.relpath(OUT / f"{date}-fixes.md", AI)
    out = ["---", "status: open", f"fixes: {len(rows)}", f"sure: {sure}", "---", "",
           f"# Vault fixes {date}", "",
           f"{len(rows)} fixes proposed: {sure} sure (ticked), {len(rows) - sure} your call.",
           "Tick a line to apply it, untick to skip it. The letter in backticks is the option that is",
           "applied: change it to pick another; `i` ignores the finding for good (config/vault-health.local).",
           "🔒 = a private note: shown as a pointer, never pre-ticked.", "",
           f"Dry run: `tools/vault-repair.py apply {rel}` · apply: add `--write`", ""]
    for kind, title in SECTIONS:
        items = [r for r in rows if r["kind"] == kind]
        if not items:
            continue
        out += [f"## {title} ({len(items)})", ""]
        for r in items:
            lock = "🔒 " if r["label"] else ""
            first = r["options"][0]
            why = f" — {r['confidence']}" + (f": {first['why']}" if first.get("why") and not r["label"] else "")
            out.append(f"- [{'x' if r['pretick'] else ' '}] `{first['key']}` {lock}`{r['note']}`: "
                       f"{mask(r['show'])}{why} <!-- fix:{r['id']} -->")
            opts = " · ".join(f"`{o['key']}` {mask(o['title'])}" for o in r["options"])
            out.append(f"    - {opts}")
            if r["evidence"]:
                out.append(f"    - {mask(r['evidence'])}")
        out.append("")
    if extra:
        out += ["## Not proposed", ""] + [f"- {e}" for e in extra] + [""]
    return "\n".join(out).rstrip() + "\n"


def propose(date, desc_files):
    cfg = vh.load_config()
    state = vh.load_state()
    findings, _, _ = vh.scan(cfg, state.get("baseline", {}))
    prev = set(state.get("findings", []))
    vault = Vault(cfg)
    rows, extra = [], []
    drows, failed = describe_rows(vault, findings, desc_files)
    rows += link_rows(vault, findings) + tag_rows(vault, findings) + orphan_rows(vault, findings, prev)
    rows += drows + listed_rows(vault, findings)
    nd = sum(1 for f in findings if f[0] in ("nodesc", "stale"))
    if nd - len(drows):
        extra.append(f"{nd - len(drows)} description(s) without a usable proposal this week"
                     + (f" ({failed} failed or flagged)" if failed else "") + ": the weekly run retries them")
    old = sum(1 for f in findings if f[0] == "orphan" and vh.key(f) in prev)
    if old:
        extra.append(f"{old} older orphan(s): the backlog, not this sheet's job (roadmap #46)")
    yaml_ = [f[1] for f in findings if f[0] == "yaml"]
    if yaml_:
        extra.append(f"{len(yaml_)} note(s) with invalid YAML: fix by hand ({', '.join(yaml_[:3])})")
    OUT.mkdir(parents=True, exist_ok=True)
    seen, uniq = set(), []
    for r in rows:
        if r["id"] not in seen:
            seen.add(r["id"])
            uniq.append(r)
    with open(OUT / f"{date}-fixes.jsonl", "w", encoding="utf-8") as o:
        o.writelines(json.dumps(r, ensure_ascii=False) + "\n" for r in uniq)
    (OUT / f"{date}-fixes.md").write_text(sheet(uniq, date, extra), encoding="utf-8")
    sure = sum(r["pretick"] for r in uniq)
    print(f"vault-repair: {len(uniq)} fixes proposed: {sure} sure, {len(uniq) - sure} your call "
          f"-> {OUT / f'{date}-fixes.md'}")


# --- apply -----------------------------------------------------------------------------------

# Anything may follow the id: ticking in Obsidian makes the Tasks plugin append "✅ <date>".
LINE = re.compile(r"^- \[([ xX])\] `(\w)`.*<!-- fix:([0-9a-f]+) -->")


def picks(sheet_path):
    out = []
    for line in Path(sheet_path).read_text(encoding="utf-8").splitlines():
        m = LINE.match(line)
        if m and m.group(1) in "xX":
            out.append((m.group(3), m.group(2)))
    return out


class Refused(Exception):
    pass


def apply_edit(text, edit):
    """Return (new_text, spans): spans are (start, end, replacement) in the old text."""
    guard = protected(text)
    op = edit["op"]
    if op == "replace":
        found = [(m.start(), m.end(), edit["new"]) for m in re.finditer(re.escape(edit["old"]), text)]
        if not found:
            raise Refused("old text not found")
        spans = [x for x in found if not overlaps(x[0], x[1], guard)]  # a copy inside a block stays as it is
        if not spans:
            raise Refused("only inside a code, tasks or Templater block, or a protected callout")
    elif op == "tag":
        m = vh.FM.match(text)
        fm_end = m.end() if m else 0
        links = [x.span() for x in vh.WIKI.finditer(text)]
        pat = re.compile(r"(?<![\w&/\\])#" + re.escape(edit["old"]) + r"(?![\w/-])")
        spans = [(x.start() + 1, x.end(), edit["new"]) for x in pat.finditer(text, fm_end)
                 if not overlaps(x.start(), x.end(), guard + links)]
        if m:
            t = re.search(r"^tags:.*(?:\n[ \t]+.*|\n-.*)*", m.group(1) or "", re.M)
            if t:
                base = m.start(1) + t.start()
                tok = re.compile(r"(?<=[\s\[,'\"#])" + re.escape(edit["old"]) + r"(?=[\s\],'\"]|$)", re.M)
                spans += [(base + x.start(), base + x.end(), edit["new"]) for x in tok.finditer(t.group(0))]
        if not spans:
            raise Refused("tag not found")
        spans.sort()
    elif op == "insert":
        lines = text.split("\n")
        if edit.get("heading"):
            idx = [i for i, l in enumerate(lines) if l == edit["heading"]]
            if len(idx) != 1:
                raise Refused("heading not found or not unique")
            level = len(edit["heading"]) - len(edit["heading"].lstrip("#"))
            end = len(lines)
            for j in range(idx[0] + 1, len(lines)):
                h = re.match(r"^(#{1,6})\s", lines[j])
                if h and len(h.group(1)) <= level:
                    end = j
                    break
        else:
            end = len(lines)
        while end > 0 and not lines[end - 1].strip():
            end -= 1
        pos = sum(len(l) + 1 for l in lines[:end])
        pos = min(pos, len(text))
        ins = edit["text"] + "\n"
        if pos == len(text) and text and not text.endswith("\n"):
            ins = "\n" + edit["text"] + "\n"
        if any(s < pos < e for s, e in guard):
            raise Refused("insertion point inside a code, tasks or Templater block")
        spans = [(pos, pos, ins)]
    elif op == "frontmatter":
        new, status = fs.set_key(text, edit["key"], edit["value"], edit.get("replace", False))
        if status == "refused":
            raise Refused("frontmatter refused (Templater, or unparseable)")
        if status in ("same", "kept"):
            return text, []
        if not fs.verify(text, new, [edit["key"]]):
            raise Refused("frontmatter edit not confined to its key")
        return new, None  # proven by fs.verify
    else:
        raise Refused(f"unknown op {op}")
    out, last = [], 0
    for s, e, rep in spans:
        if s < last:
            raise Refused("overlapping edits")
        out += [text[last:s], rep]
        last = e
    return "".join(out) + text[last:], spans


def confined(old, new, spans):
    """Everything outside the spans is byte-identical, in order."""
    j, i = 0, 0
    for s, e, rep in spans:
        if old[i:s] != new[j:j + s - i]:
            return False
        j += s - i
        if new[j:j + len(rep)] != rep:
            return False
        j += len(rep)
        i = e
    return old[i:] == new[j:] and len(new) - j == len(old) - i


def apply(sheet_path, write):
    sheet_path = Path(sheet_path)
    data = sheet_path.with_suffix(".jsonl")
    if not data.exists():
        sys.exit(f"vault-repair: no {data.name} beside the sheet")
    rows = {r["id"]: r for r in (json.loads(l) for l in open(data, encoding="utf-8") if l.strip())}
    chosen = picks(sheet_path)
    stamp = datetime.datetime.now()
    snap = AI / "tmp" / f"repair-snapshot-{stamp:%Y-%m-%d-%H%M%S}"
    ro = zones()
    per_note, ignores, counts = collections.OrderedDict(), [], collections.Counter()

    for rid, key in chosen:
        r = rows.get(rid)
        opt = next((o for o in (r or {}).get("options", []) if o["key"] == key), None)
        if not r or not opt:
            print(f"unknown\t{rid} `{key}`")
            counts["unknown"] += 1
            continue
        if opt.get("ignore"):
            ignores.append((r, opt["ignore"]))
            continue
        note = opt.get("note") or r["note"]
        per_note.setdefault(note, []).append((r, opt))

    log = []
    for note, items in per_note.items():
        p = (VAULT / note).resolve()
        what = []
        try:
            if not str(p).startswith(str(VAULT.resolve()) + os.sep) or not p.is_file() or p.suffix != ".md":
                raise Refused("missing")
            if any(fnmatch.fnmatch(str(VAULT / note), z) for z in ro):
                raise Refused("read-only zone")
            old = read(p)
            text = old
            for r, opt in items:
                expect = opt.get("fingerprint") or r["fingerprint"]  # an orphan's edit lives in the hub
                if fingerprint(p) != expect:
                    raise Refused("changed since the proposal (it comes back next week)")
                step = text
                for edit in opt["edits"]:
                    new, spans = apply_edit(step, edit)
                    if spans is not None and not confined(step, new, spans):
                        raise Refused("edit not confined to its spans")
                    step = new
                text = step
                what.append(r["kind"] + ("" if r["label"] else " " + mask(r["show"])))
        except Refused as e:
            for r, _ in items:
                print(f"refused\t{note}\t{r['kind']} {r['id']}: {e}")
            counts["refused"] += len(items)
            continue
        if text == old:
            counts["same"] += len(items)
            continue
        counts["applied" if write else "would apply"] += len(items)
        print(f"{'applied' if write else 'would apply'}\t{note}\t" + "; ".join(what))
        if write:
            dst = snap / note
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(p, dst)
            tmp = p.with_name(p.name + ".repair-tmp")
            with open(tmp, "w", encoding="utf-8", newline="") as o:
                o.write(text)
            os.replace(tmp, p)
            log.append(f"- {stamp:%Y-%m-%d %H:%M}  [edit]  {note}  — vault repair: {'; '.join(what)} "
                       f"({sheet_path.name})\n")

    for r, (k, p_, d) in ignores:
        line = f"ignore = {k} | {p_} | {d}"
        print(f"{'ignored' if write else 'would ignore'}\t{r['note']}\t{k} {d}".rstrip())
        counts["ignored" if write else "would ignore"] += 1
        if write:
            cfg = AI / "config" / "vault-health.local"
            have = cfg.read_text() if cfg.exists() else ""
            if line not in have.splitlines():
                with open(cfg, "a", encoding="utf-8") as o:
                    o.write(("" if not have or have.endswith("\n") else "\n") + line + "\n")

    if log:
        with open(LOG, "a", encoding="utf-8") as o:
            o.writelines(log)
        print(f"snapshot: {snap}")
    if write and (log or ignores):
        s = sheet_path.read_text(encoding="utf-8")
        s = s.replace("---\nstatus: open\n", f"---\nstatus: applied\napplied: {stamp:%Y-%m-%d %H:%M}\n", 1)
        sheet_path.write_text(s, encoding="utf-8")
    print(("" if write else "dry run (add --write to apply): ")
          + (", ".join(f"{k} {v}" for k, v in sorted(counts.items())) or "nothing ticked"))


def main():
    CALLOUTS[:] = vh.load_config()["protect_callouts"]
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("propose", help="write this week's fix sheet into tmp/health/")
    p.add_argument("--date", default=datetime.date.today().isoformat())
    p.add_argument("--descriptions", nargs="*", default=None,
                   help="propose.py output files (default: <date>-proposals.jsonl, <date>-stale-proposals.jsonl)")
    a_ = sub.add_parser("apply", help="apply the ticked lines of a sheet (dry run unless --write)")
    a_.add_argument("sheet")
    a_.add_argument("--write", action="store_true")
    a = ap.parse_args()
    if a.cmd == "propose":
        files = a.descriptions if a.descriptions is not None else [
            str(OUT / f"{a.date}-proposals.jsonl"), str(OUT / f"{a.date}-stale-proposals.jsonl")]
        propose(a.date, files)
    else:
        apply(a.sheet, a.write)


if __name__ == "__main__":
    main()
