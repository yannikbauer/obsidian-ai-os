#!/usr/bin/env -S uv run --script --quiet
# /// script
# requires-python = ">=3.11"
# dependencies = ["mcp==2.3.0", "sqlite-vec==0.1.9", "httpx"]
# [tool.uv]
# python-preference = "only-managed"
# ///
"""The vault gateway: vault search over MCP, and a consent dialog for private notes.

  server.py                     run as an MCP server (stdio)
  server.py read <path> --via <reader> [--model M] [--question Q]
                                the same reader logic from the shell (fallback route)

Tools: search, read_note, status. The policy (what may be opened, who may read it) lives
here, in the server, so every MCP client meets it, not only Claude Code with its hooks.
Ranking, labels and redaction are tools/vault-search.py's, loaded as a module.
"""
import contextlib
import io
import json
import subprocess
import sys
import time

import anyio
from pathlib import Path
from typing import Literal

sys.path.insert(0, str(Path(__file__).resolve().parent))

from pydantic import BaseModel, Field, ValidationError, create_model  # noqa: E402
from mcp.server.elicitation import render_elicitation_schema  # noqa: E402
from mcp.server.mcpserver import Context, MCPServer  # noqa: E402
from mcp_types import ElicitRequest, ElicitRequestFormParams, ElicitResult, InputRequiredResult  # noqa: E402

import policy  # noqa: E402
from policy import LABELS, Model, PolicyError  # noqa: E402
from readers import ReaderError, ask_cloud, ask_local  # noqa: E402

mcp = MCPServer("vault", instructions=(
    "Search the user's notes by meaning with `search`, then open a hit with `read_note`. "
    "Private and secret notes come back as pointers; read_note asks the user, in a dialog "
    "you cannot answer, whether and by whom such a note is read. Never claim to know a "
    "private note's content unless read_note returned it."))


class SearchError(Exception):
    pass


def _vs():
    """vault-search.py with its die() turned into an exception: it must not exit the server."""
    m = policy.vs()

    def die(msg):
        raise SearchError(msg)
    m.die = die
    return m


def audit(**fields):
    f = policy.ai_dir() / "databases" / "private-reads.jsonl"
    f.parent.mkdir(parents=True, exist_ok=True)
    with f.open("a") as fh:
        fh.write(json.dumps({"ts": time.strftime("%Y-%m-%dT%H:%M:%S"), **fields}) + "\n")


def open_for_user(path: Path):
    subprocess.run(["open", f"obsidian://open?path={path}"], check=False)


# --- tools -----------------------------------------------------------------------------------

@mcp.tool()
def search(query: str, k: int = 8) -> str:
    """Find notes by meaning (hybrid vector + keyword search). Returns JSON hits: path,
    heading, label, description, snippet. Private and secret hits have an empty snippet:
    open them with read_note."""
    try:
        hits, notes = _vs().search(query, k, include_private=policy.include_private())
    except SearchError as e:
        return f"Search failed: {e}"
    return json.dumps({"hits": hits, "notes": notes}, ensure_ascii=False)


@mcp.tool()
def status() -> str:
    """Index size, embedder, and which readers this gateway offers."""
    buf = io.StringIO()
    try:
        with contextlib.redirect_stdout(buf):
            _vs().status()
    except SearchError as e:
        buf.write(f"index: {e}\n")
    cfg = policy.load_mcp_config()
    buf.write(f"local models: {', '.join(cfg.local_models) or 'none'}\n"
              f"cloud models: {', '.join(m.label for m in cfg.cloud_models) or 'none'}\n"
              f"answer channel: {cfg.answer_channel}\n")
    return buf.getvalue()


def _schema(label, rec, question, cfg):
    readers_ = tuple(LABELS[r] for r in policy.options(label))
    models = tuple(policy.model_choices(label, rec[1], cfg))
    return create_model(
        "OpenPrivateNote",
        reader=(Literal[readers_], Field(default=LABELS[policy.dialog_default(rec[0])],
                                         description="Who reads the note")),
        model=(Literal[models], Field(default=models[0], description="Model, for local and cloud readers")),
        question=(str, Field(default=question, description="What the reader should answer (edit freely)")),
    )


class Done(BaseModel):
    seen: bool = Field(default=True, description="Close")


# Protocol 2026-07-28 (what Claude Code speaks) forbids server-initiated requests: a dialog
# rides an InputRequiredResult instead, and the client calls the tool again with the answer.
# Older (handshake) clients still get ctx.elicit mid-call.
INPUT_REQUIRED_VERSION = "2026-07-28"
CONSENT = "consent"


def _modern(ctx: Context) -> bool:
    v = ctx.protocol_version
    return v is not None and v >= INPUT_REQUIRED_VERSION  # ISO dates compare as strings


def _state(rel: str) -> str:
    # The SDK seals request_state (authenticated encryption), so a client cannot forge it;
    # binding it to the note means an answer only counts for the dialog shown for this note.
    return f"consent:{rel}"


NO_ANSWER = "no-answer"


def _native_choose(title, prompt, items, default, wait_s):
    """A macOS list dialog the server shows itself: the chosen item, None on Cancel, or
    NO_ANSWER when nobody answered within wait_s. No client can answer it in the user's place."""
    script = ('on run argv\nactivate\nset r to choose from list (items 3 thru -1 of argv) '
              'with title (item 1 of argv) with prompt (item 2 of argv) '
              'default items {item 3 of argv} OK button name "Open" cancel button name "Cancel"\n'
              'if r is false then return ""\nreturn item 1 of r\nend run')
    ordered = [default] + [i for i in items if i != default]
    try:
        r = subprocess.run(["osascript", "-e", script, title, prompt, *ordered],
                           check=False, capture_output=True, text=True, timeout=wait_s)
    except subprocess.TimeoutExpired:
        return NO_ANSWER
    picked = r.stdout.strip()
    return picked if r.returncode == 0 and picked in items else None


async def _ask_native(message: str, schema, wait_s: int):
    """Reader first, then the model when the reader needs one."""
    props = schema.model_json_schema()["properties"]
    readers_, models = props["reader"]["enum"], props["model"]["enum"]
    choose = lambda title, items, default: anyio.to_thread.run_sync(
        lambda: _native_choose(title, message, items, default, wait_s))
    reader = await choose("Open private note?", readers_, props["reader"]["default"])
    if reader in (None, NO_ANSWER):
        return ("native-cancel" if reader is None else NO_ANSWER), None
    model = models[0]
    if policy.reader_from_label(reader) not in ("none", "claude") and len(models) > 1:
        model = await choose("Which model?", models, models[0])
        if model in (None, NO_ANSWER):
            return ("native-cancel" if model is None else NO_ANSWER), None
    return "accept", schema.model_validate({"reader": reader, "model": model,
                                            "question": props["question"]["default"]})


async def _ask(ctx: Context, rel: str, message: str, schema, cfg=None):
    """(action, data) from the user, or an InputRequiredResult to return as-is."""
    if cfg is not None and cfg.consent == "native":
        return await _ask_native(message, schema, cfg.consent_wait_s)
    if not _modern(ctx):
        r = await ctx.elicit(message, schema)
        return r.action, getattr(r, "data", None)
    resp = (ctx.input_responses or {}).get(CONSENT)
    if isinstance(resp, ElicitResult) and ctx.request_state == _state(rel):
        if resp.action != "accept":
            return resp.action, None
        try:
            return "accept", schema.model_validate(resp.content or {})
        except ValidationError:
            return "cancel", None
    return InputRequiredResult(
        input_requests={CONSENT: ElicitRequest(params=ElicitRequestFormParams(
            message=message, requested_schema=render_elicitation_schema(schema)))},
        request_state=_state(rel))


async def deliver_private(ctx: Context, answer: str, who: str, cfg) -> str:
    # A second dialog needs a back-channel; on the modern protocol the answer goes to the file.
    # So it does with native consent: a client that declines forms by itself would swallow it.
    if cfg.answer_channel == "dialog" and cfg.consent != "native" and not _modern(ctx):
        await ctx.elicit(f"Answer from {who}, shown only to you:\n\n{answer}", Done)
    else:
        d = policy.ai_dir() / "tmp" / "private-answers"
        d.mkdir(parents=True, exist_ok=True)
        f = d / f"{time.strftime('%Y-%m-%d_%H%M%S')}.md"
        # Labelled in its own frontmatter, so the Read gate asks before Claude opens it.
        f.write_text(f"---\nsensitivity: private\n---\n# Private answer\n\n{who}\n\n{answer}\n")
        open_for_user(f)
    return "Answer shown to the user only; it is not available to you. Don't guess its content."


def _pick_model(reader, model_text, cfg):
    """The reader decides where the text goes. A model of the wrong kind (a cloud model
    picked for a local reader, say) never overrides it: the first model of the right kind
    is used instead, EU before non-EU."""
    try:
        picked = policy.model_from_label(model_text, cfg) if model_text else None
    except PolicyError:
        picked = None
    if reader.startswith("local"):
        if isinstance(picked, str):
            return picked
        return cfg.local_models[0] if cfg.local_models else None
    if isinstance(picked, Model):
        return picked
    ordered = sorted(cfg.cloud_models, key=lambda m: m.region != "eu")
    return ordered[0] if ordered else None


def _pointer(rel, label, desc):
    return f"{rel} [{label}]" + (f": {desc}" if desc else "")


async def _read(path, question, suggested_reader, ctx: Context | None, cli_reader=None, cli_model=None):
    try:
        p = policy.resolve(path)
    except PolicyError as e:
        return f"Refused: {e}"
    rel = p.relative_to(policy.vault_dir()).as_posix()
    label, desc = policy.label_of(rel), policy.description_of(rel)
    text = p.read_text(errors="replace")
    redact = _vs().redact
    if label == "normal":
        return redact(text)
    if label == "private" and policy.include_private():
        audit(path=rel, label=label, reader="claude", model=None, ok=True, via="AIOS_INCLUDE_PRIVATE")
        return redact(text)

    cfg = policy.load_mcp_config()
    rec = policy.recommend(rel, label, cfg)
    pointer = _pointer(rel, label, desc)
    if cfg.consent == "host" and ctx is not None:
        # The harness asked: Claude Code's approve prompt, raised by guard-sensitive-read.sh
        # before this call ran. Only valid where that hook is installed (guide/notes.md).
        if "claude" not in policy.options(label):
            return f"Refused: {pointer}. {label.capitalize()} notes are never shared with Claude."
        audit(path=rel, label=label, reader="claude", model=None, ok=True, via="host")
        return redact(text)
    if ctx is not None:
        caps = ctx.client_capabilities
        if cfg.consent != "native" and not getattr(caps, "elicitation", None):
            audit(path=rel, label=label, reader="none", model=None, ok=False, via="no-elicitation")
            return (f"Refused: {pointer}. This client cannot show the consent dialog, so private "
                    "notes stay closed here.")
        asked = await _ask(ctx, rel, policy.dialog_message(rel, label, desc, rec, cfg, suggested_reader),
                           _schema(label, rec, question, cfg), cfg)
        if isinstance(asked, InputRequiredResult):
            return asked
        action, data = asked
        if action == NO_ANSWER:
            audit(path=rel, label=label, reader="none", model=None, ok=True, via=NO_ANSWER)
            return (f"No answer yet for {pointer}: the dialog on the Mac went unanswered, so "
                    "nothing was shared. Tell the user, and call read_note again when they are back.")
        if action != "accept":
            audit(path=rel, label=label, reader="none", model=None, ok=True, via=action)
            return f"Refused: the user chose not to open {pointer}."
        reader, model_text, question = policy.reader_from_label(data.reader), data.model, data.question
    else:
        reader, model_text = cli_reader, cli_model
    if reader not in policy.options(label):
        return f"Refused: {LABELS.get(reader, reader)} is not offered for {label} notes."
    if reader == "none":
        audit(path=rel, label=label, reader="none", model=None, ok=True)
        return f"Refused: the user chose not to open {pointer}."
    if reader == "claude":
        if ctx is None and not _cli_consent(rel, label, reader):
            audit(path=rel, label=label, reader="none", model=None, ok=True, via="cli-declined")
            return f"Refused: the user chose not to open {pointer}."
        audit(path=rel, label=label, reader="claude", model=None, ok=True)
        return redact(text)

    model = _pick_model(reader, model_text, cfg)
    if model is None:
        return f"Refused: no {'local' if reader.startswith('local') else 'cloud'} model is configured."
    who = policy.model_label(model.id if isinstance(model, Model) else model, cfg)
    if ctx is None and reader != "local_me" and not _cli_consent(rel, label, reader):
        audit(path=rel, label=label, reader="none", model=None, ok=True, via="cli-declined")
        return f"Refused: the user chose not to open {pointer}."
    ask = (lambda: ask_local(model, text, question)) if isinstance(model, str) else (lambda: ask_cloud(model, text, question))
    try:
        # Off the event loop: a local read takes minutes, and the server must keep answering.
        res = await anyio.to_thread.run_sync(ask)
    except ReaderError as e:
        audit(path=rel, label=label, reader=reader, model=who, ok=False)
        return f"Reader failed: {e}"
    audit(path=rel, label=label, reader=reader, model=who, ok=True,
          latency_s=res.latency_s, cost_usd=res.cost_usd)
    if reader.endswith("_me"):
        if ctx is None:
            return _cli_show(res.answer, who)
        return await deliver_private(ctx, res.answer, who, cfg)
    return f"Answer from {who} (the note itself was not shared with you):\n\n{redact(res.answer)}"


@mcp.tool()
async def read_note(path: str, question: str = "", suggested_reader: str | None = None,
                    ctx: Context = None) -> str | InputRequiredResult:
    """Open a note by its vault-relative path. Normal notes return their text. For a private
    or secret note the user picks, in a dialog, whether it is opened and who reads it
    (Claude, a local model, or a zero-retention cloud model; the answer can go to Claude or
    only to the user). Pass the question you want answered; suggested_reader
    (claude|local_claude|local_me|cloud_claude|cloud_me) is shown as your suggestion only."""
    return await _read(path, question, suggested_reader, ctx)


# --- CLI fallback ------------------------------------------------------------------------------

def _cli_consent(rel, label, reader):
    """The shell route's own consent: a native dialog the model cannot answer. The Bash hook
    asks too, but it parses a command string and can be dodged; this cannot."""
    script = ('on run argv\ndisplay dialog (item 1 of argv) with title "Open private note?" '
              'buttons {"Cancel", "Open"} default button "Cancel" cancel button "Cancel"\nend run')
    msg = f"{rel} is {label}.\n\nReader: {LABELS.get(reader, reader)}.\n\nOpen it this way?"
    r = subprocess.run(["osascript", "-e", script, msg], check=False, capture_output=True, text=True)
    return r.returncode == 0 and "Open" in r.stdout


def _cli_show(answer, who):
    script = 'on run argv\ndisplay dialog (item 1 of argv) with title "Private answer" buttons {"Done"} default button 1\nend run'
    subprocess.run(["osascript", "-e", script, f"{who}:\n\n{answer}"], check=False, capture_output=True)
    return "Answer shown to the user only; it is not available to you."


def main(argv):
    import argparse
    ap = argparse.ArgumentParser(prog="server.py", allow_abbrev=False)
    sub = ap.add_subparsers(dest="cmd")
    r = sub.add_parser("read", allow_abbrev=False)
    r.add_argument("path")
    r.add_argument("--via", required=True, choices=list(LABELS))
    r.add_argument("--model")
    r.add_argument("--question", default="")
    a = ap.parse_args(argv)
    if a.cmd != "read":
        mcp.run()
        return
    print(anyio.run(lambda: _read(a.path, a.question, None, None, cli_reader=a.via, cli_model=a.model)))


if __name__ == "__main__":
    main(sys.argv[1:])
