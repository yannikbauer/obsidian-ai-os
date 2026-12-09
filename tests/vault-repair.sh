#!/bin/sh
# vault-repair (roadmap #46): propose -> one sheet -> apply on the user's word.
# A fixture vault with a keyword-only search index (no Ollama). What is pinned: the detector
# fix, each proposer, and every guard apply promises (fingerprint, read-only zone, Templater,
# confinement, file-log, ignore). Needs uv, like vault-health and vault-search.
TOOLS="$(cd "$(dirname "$0")/../tools" && pwd)"
FAIL=0
if ! command -v uv >/dev/null 2>&1; then echo "  skip vault-repair (needs uv)"; exit 0; fi

T=$(mktemp -d)
V="$T/v"; A="$T/_AI"; O="$A/tmp/health"
mkdir -p "$A/config" "$A/history" "$A/tmp/health" "$V/_NOTES" "$V/Locked" "$V/Attachments"
: > "$V/Attachments/Screenshot_20250704.png"; : > "$V/Attachments/api-key-ABCDEFGH12345678WXYZ.pdf"
: > "$A/history/file-log.md"
printf 'embedder = none\n' > "$A/config/search-index.local"
printf 'skip = Periodic notes/*\nprotect_callouts = Goals\n' > "$A/config/vault-health.local"
printf '*/Archive/* | move-in\n' > "$A/config/readonly-zones.local"
D=2026-12-14
LT='<'  # the Templater opener, spelled apart: the write guard rightly refuses it in a file

note() { printf -- "$2" > "$V/_NOTES/$1.md"; }
note "Road bike" '---\ndescription: Road bike options I compared.\ntags: [ai]\n---\n# Road bike\nCanyon Endurace, frame 58. #ai\n'
note "SQL" '---\ndescription: Notes on SQL.\n---\n# SQL\nSelect from where. #ai\n'
note "Rides" '---\ndescription: Rides log.\n---\nToday on the [[Road bikes]] again. Then [[Nowhere at all]].\n#AI\n| bike | link |\n|---|---|\n| mine | [[Road bike\\|my bike]] |\n'
note "Templ" "---\ndescription: Has Templater.\n---\nSee [[Road bikez]].\n${LT}%%* tR += \"[[Road bikez]]\" %%>\n"
note "Gallery" '---\ndescription: Photos.\n---\n![[Screenshot_20250704.jpg|300]] [[2027 Goal]] ![[api-key-ABCDEFGH12345678WXYZ.txt]]\n'
note "2021 Goal" '---\ndescription: Goals for 2021.\n---\ngoals\n'
note "Goalsy" '---\ndescription: Goals with a callout.\n---\n> [!Goals]-\n> - [ ] [[Road bikess]]\n'
note "Diary" '---\nsensitivity: private\ndescription: Running personal diary.\n---\nFelt fine; rode the [[Road bikes]].\n'
note "Changes" '---\ndescription: Will change.\n---\nUses [[SQl db]] and [[Road bikes]].\n'
printf -- '---\ndescription: Locked.\n---\nlink [[Road bikes]]\n' > "$V/Locked/L.md"
# A hub long enough to be indexed per section, so a hit names its heading
{ printf -- '---\ndescription: Hub for cycling.\ntags: [moc]\n---\n# Cycling hub\n## Intro\n'
  i=0; while [ $i -lt 120 ]; do printf 'Saddle comfort cadence climbing descents weather layers. '; i=$((i+1)); done
  printf '\n\n## Bikes\n- [[Road bike]]\n- [[Rides]]\n- [[SQL]]\n- [[Templ]] [[Diary]] [[Changes]] [[L]]\nGravel frames and wide tyres for forest roads.\n\n## Other\n'
  i=0; while [ $i -lt 120 ]; do printf 'Tools pumps chain lube spare tubes. '; i=$((i+1)); done
  printf '\n'; } > "$V/_NOTES/Cycling hub.md"
note "Linker" '---\ndescription: Links the hub.\n---\n[[Cycling hub]] [[Linker2]]\n'
note "Linker2" '---\ndescription: Links back.\n---\n[[Linker]]\n'
note "Lonely" '---\ndescription: An old orphan.\n---\nnobody links here\n'

env_() { env AIOS_DIR="$A" AIOS_VAULT_DIR="$V" AIOS_SEARCH_DB="$T/s.db" AIOS_HEALTH_STATE="$T/h.json" AIOS_HEALTH_OUT="$O" "$@"; }
vh() { env_ "$TOOLS/vault-health.py" "$@" 2>&1; }
vr() { env_ "$TOOLS/vault-repair.py" "$@" 2>&1; }
ck() { # ck <label> <must-contain> <must-not-contain|-> <text>
  case "$4" in *"$2"*) ;; *) echo "  FAIL vault-repair: $1 — wanted '$2'" >&2; printf '%s\n' "$4" | head -40 >&2; FAIL=1; return ;; esac
  if [ "$3" != "-" ]; then case "$4" in *"$3"*) echo "  FAIL vault-repair: $1 — unwanted '$3'" >&2; printf '%s\n' "$4" | head -40 >&2; FAIL=1; return ;; esac; fi
  echo "  ok   vault-repair: $1"
}
tick() { # tick <text on the sheet line> <option letter>
  python3 - "$O/$D-fixes.md" "$1" "$2" <<'PY'
import re, sys
p, pat, key = sys.argv[1:]
s = open(p).read().split("\n")
for i, l in enumerate(s):
    if l.startswith("- [") and pat in l and "<!-- fix:" in l:
        s[i] = re.sub(r"^- \[.\] `\w`", f"- [x] `{key}`", l)
open(p, "w").write("\n".join(s))
PY
}
untick_all() { sed -i.bak 's/^- \[x\]/- [ ]/' "$O/$D-fixes.md" && rm -f "$O/$D-fixes.md.bak"; }

env_ "$TOOLS/vault-search.py" index >/dev/null 2>&1
vh ack >/dev/null  # everything so far is "seen": an orphan created now is new
note "Gravel bike" '---\ndescription: A gravel bike for forest roads, with wide tyres.\n---\n# Gravel bike\nGravel frames compared.\n'
{ printf '\n'; i=0; while [ $i -lt 70 ]; do printf 'more words '; i=$((i+1)); done; } >> "$V/_NOTES/Linker2.md"  # stale now
note "Bare" '# Bare\n[[Linker]] has no description here.\n'
env_ "$TOOLS/vault-search.py" index >/dev/null 2>&1

# --- P1: the detector -------------------------------------------------------------------
rep=$(vh report --all)
ck "a table link with an escaped pipe is not broken" "Road bikes" "Road bike\\" "$rep"

# --- propose: the sheet --------------------------------------------------------------------
printf '{"path": "_NOTES/Linker2.md", "label": "", "description": "Links back to the linker note, a fixture for the repair tests and nothing else.", "language": "en"}\n' > "$O/$D-stale-proposals.jsonl"
printf '{"path": "_NOTES/Bare.md", "label": "", "description": "A bare fixture note without frontmatter, kept to test that a missing description is added.", "language": "en"}\n' > "$O/$D-proposals.jsonl"
out=$(vr propose --date "$D"); sheet=$(cat "$O/$D-fixes.md" 2>&1)
ck "propose writes the sheet and the jsonl" "fixes proposed" - "$out$(ls "$O")"
ck "a typo link is proposed, pre-ticked" '- [x] `a` `_NOTES/Rides.md`: [[Road bikes]]' - "$sheet"
ck "a link to a page not written yet is not on the sheet" "fixes proposed" "Nowhere at all" "$sheet"
ck "a link only inside a protected callout is not proposed" "fixes proposed" "Goalsy" "$sheet"
ck "a private note is a pointer, never pre-ticked" '- [ ] `a` 🔒 `_NOTES/Diary.md`' "Felt fine" "$sheet"
ck "an embed unlinks to its file name, not its size" 'unlink (plain text “Screenshot_20250704.jpg”)' - "$sheet"
ck "a name differing in a number is a page to come, not a typo" "fixes proposed" "[[2027 Goal]]" "$sheet"
ck "key-like ids are masked on the sheet" "api-key-…" "ABCDEFGH12345678" "$sheet"
ck "a tag variant is renamed to the majority, pre-ticked" '- [x] `a` `_NOTES/Rides.md`: #AI → #ai' - "$sheet"
ck "a new orphan gets a hub and its heading" "link from Cycling hub › Bikes" - "$sheet"
ck "a stale description is proposed with the old one as evidence" 'was: “Links back.”' - "$sheet"
ck "a missing description is proposed, not pre-ticked" '- [ ] `a` `_NOTES/Bare.md`' - "$sheet"
ck "old orphans are a count, not rows" "older orphan(s)" "\`_NOTES/Linker.md\`: [[Linker]]" "$sheet"

# --- apply: dry run, then the guards ---------------------------------------------------------
cp "$V/_NOTES/Rides.md" "$T/rides.before"
dry=$(vr apply "$O/$D-fixes.md")
ck "apply is a dry run by default" "would apply" - "$dry"
ck "a dry run changes nothing" "same" - "$(cmp -s "$V/_NOTES/Rides.md" "$T/rides.before" && echo same)"
printf '\nAn edit after the proposal.\n' >> "$V/_NOTES/Changes.md"
tick "_NOTES/Changes.md" a
tick "_NOTES/Templ.md" a
tick "Locked/L.md" a
tick "Gravel bike" a
sed -i.bak '/Gravel bike/s/-->$/--> ✅ 2026-12-14/' "$O/$D-fixes.md" && rm -f "$O/$D-fixes.md.bak"  # Obsidian's Tasks plugin, on a tick
printf '*/Archive/* | move-in\n*/Locked/*\n' > "$A/config/readonly-zones.local"
w=$(vr apply "$O/$D-fixes.md" --write)
ck "apply refuses a note changed since the proposal" "refused	_NOTES/Changes.md" - "$w"
ck "apply refuses a read-only zone" "refused	Locked/L.md	broken" - "$w"
ck "the prose link is fixed next to a Templater block" "See [[Road bike|Road bikez]]." - "$(cat "$V/_NOTES/Templ.md")"
ck "the copy inside the Templater block is untouched" 'tR += "[[Road bikez]]"' - "$(cat "$V/_NOTES/Templ.md")"
ck "a refused note is untouched" "Uses [[SQl db]]" - "$(cat "$V/_NOTES/Changes.md")"
ck "the typo link is retargeted, its text kept" "[[Road bike|Road bikes]] again" - "$(cat "$V/_NOTES/Rides.md")"
ck "the table link is left exactly as it was" "[[Road bike\\|my bike]]" - "$(cat "$V/_NOTES/Rides.md")"
ck "the tag is renamed in the body" "#ai" "#AI" "$(cat "$V/_NOTES/Rides.md")"
ck "the orphan is linked under the hub's heading" "Gravel frames and wide tyres for forest roads.
- [[Gravel bike]]

## Other" - "$(cat "$V/_NOTES/Cycling hub.md")"
log=$(cat "$A/history/file-log.md")
ck "one file-log line per changed note" "[edit]  _NOTES/Rides.md  — vault repair:" - "$log"
ck "the file-log has no line for a refused note" "Rides.md" "Changes.md" "$log"
ck "a snapshot is taken first" "Rides.md" - "$(ls "$A"/tmp/repair-snapshot-*/_NOTES/ 2>&1)"
ck "the sheet is marked applied" "status: applied" - "$(head -3 "$O/$D-fixes.md")"
ck "the private note was not touched (never ticked)" "[[Road bikes]]" - "$(cat "$V/_NOTES/Diary.md")"

# --- descriptions, and ignore ------------------------------------------------------------
untick_all
tick "_NOTES/Linker2.md" a
tick "_NOTES/Bare.md" a
tick "Screenshot_20250704.jpg" i
vr apply "$O/$D-fixes.md" --write >/dev/null
ck "a stale description is replaced" "description: Links back to the linker note" "Links back.
" "$(cat "$V/_NOTES/Linker2.md")"
ck "a missing description is added, the body untouched" "language: en
---
# Bare" - "$(cat "$V/_NOTES/Bare.md")"
ck "ignore writes the finding to the config" "ignore = broken | _NOTES/Gallery.md | Screenshot_20250704.jpg" - "$(cat "$A/config/vault-health.local")"
ck "an ignored finding is no longer reported" "Vault health" "Screenshot_20250704.jpg" "$(vh report --all)"
ck "an ignored finding is no longer proposed" "fixes proposed" "Screenshot_20250704.jpg" "$(vr propose --date 2026-12-15 --descriptions; cat "$O/2026-12-15-fixes.md")"

rm -rf "$T"
exit $FAIL
