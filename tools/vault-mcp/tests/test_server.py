import json

import pytest
from mcp import Client
from mcp import types as T

import policy
import readers
import server

MARK = "MARKER-ANSWER"


@pytest.fixture
def anyio_backend():
    return "asyncio"


@pytest.fixture
def fake_readers(monkeypatch):
    calls = []

    def local(model, note, q):
        calls.append(("local", model, note))
        return readers.ReadResult(MARK + " IBAN: DE89 3704 0044 0532 0130 00", 1.0, 0)

    def cloud(model, note, q):
        calls.append(("cloud", model.id, note))
        return readers.ReadResult(MARK, 2.0, 0.01)

    monkeypatch.setattr(server, "ask_local", local)
    monkeypatch.setattr(server, "ask_cloud", cloud)
    return calls


class Dialog:
    """A scripted user: answers the first dialog with `reader`/`model`, records every dialog."""

    def __init__(self, reader=None, model=None, action="accept"):
        self.reader, self.model, self.action, self.seen = reader, model, action, []

    async def __call__(self, context, params):
        self.seen.append(params)
        if len(self.seen) > 1:  # the "only to me" answer dialog
            return T.ElicitResult(action="accept", content={"seen": True})
        if self.action != "accept":
            return T.ElicitResult(action=self.action)
        props = params.requested_schema["properties"]
        return T.ElicitResult(action="accept", content={
            "reader": policy.LABELS[self.reader],
            "model": self.model or props["model"]["default"],
            "question": "How was it?"})


async def call(tool, args, dialog=None, mode="legacy", **call_kw):
    """mode="legacy": the handshake protocol (dialog sent mid-call). mode="modern": the
    2026-07-28 protocol Claude Code speaks, where the dialog rides an InputRequiredResult."""
    kw = {"elicitation_callback": dialog} if dialog else {}
    if mode == "legacy":
        kw["mode"] = "legacy"
    async with Client(server.mcp, **kw) as c:
        r = await c.call_tool(tool, args, **call_kw)
    return "".join(getattr(b, "text", "") for b in r.content)


def audit_lines(vault):
    f = vault / "_AI" / "databases" / "private-reads.jsonl"
    return [json.loads(l) for l in f.read_text().splitlines()] if f.exists() else []


@pytest.mark.anyio
async def test_normal_note_returns_redacted_text(vault):
    d = Dialog("claude")
    out = await call("read_note", {"path": "_NOTES/Plain.md"}, d)
    assert "Train card" in out and "DE89 3704" not in out
    assert d.seen == []


@pytest.mark.anyio
async def test_bad_path_refused(vault):
    out = await call("read_note", {"path": "../outside.md"}, Dialog("claude"))
    assert out.startswith("Refused")


@pytest.mark.anyio
async def test_private_without_elicitation_refused(vault):
    out = await call("read_note", {"path": "_NOTES/Mood.md"})
    assert out.startswith("Refused") and "felt low" not in out
    assert "_NOTES/Mood.md" in out


@pytest.mark.anyio
async def test_private_decline_refused(vault):
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, Dialog(action="decline"))
    assert out.startswith("Refused") and "felt low" not in out
    assert audit_lines(vault)[-1]["reader"] == "none"


@pytest.mark.anyio
async def test_private_dont_open_refused(vault):
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, Dialog("none"))
    assert out.startswith("Refused") and "felt low" not in out


@pytest.mark.anyio
async def test_private_claude_returns_text(vault):
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, Dialog("claude"))
    assert "felt low" in out
    assert audit_lines(vault)[-1]["reader"] == "claude"


@pytest.mark.anyio
async def test_private_local_me_hides_answer(vault, fake_readers):
    d = Dialog("local_me", model="qwen3.5:9b-32k · local")
    out = await call("read_note", {"path": "_NOTES/Mood.md", "question": "q"}, d)
    assert MARK not in out and "felt low" not in out
    assert "only" in out.lower()
    assert len(d.seen) == 2 and MARK in d.seen[1].message
    assert fake_readers[0][:2] == ("local", "qwen3.5:9b-32k")


@pytest.mark.anyio
async def test_private_cloud_claude(vault, fake_readers):
    d = Dialog("cloud_claude", model="Mistral Large 4 · EU (Paris)")
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, d)
    assert MARK in out and "felt low" not in out
    assert fake_readers[0][:2] == ("cloud", "mistralai/mistral-large-4-0")
    assert audit_lines(vault)[-1]["cost_usd"] == pytest.approx(0.01)


@pytest.mark.anyio
async def test_local_reader_with_cloud_model_uses_local(vault, fake_readers):
    # The reader decides where the text goes; a model of the wrong kind never overrides it.
    d = Dialog("local_claude", model="Mistral Large 4 · EU (Paris)")
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, d)
    assert fake_readers[0][:2] == ("local", "qwen3.5:9b-32k")
    assert "qwen3.5:9b-32k" in out


@pytest.mark.anyio
async def test_cloud_reader_with_local_model_uses_first_eu(vault, fake_readers):
    d = Dialog("cloud_claude", model="qwen3.5:9b-32k · local")
    await call("read_note", {"path": "_NOTES/Mood.md"}, d)
    assert fake_readers[0][:2] == ("cloud", "mistralai/mistral-large-4-0")


@pytest.mark.anyio
async def test_secret_offers_no_cloud(vault):
    d = Dialog(action="cancel")
    await call("read_note", {"path": "Periodic notes/2026/10/Locked.md"}, d)
    schema = d.seen[0].requested_schema["properties"]
    readers_offered = schema["reader"]["enum"]
    assert policy.LABELS["claude"] not in readers_offered
    assert not any("Cloud" in r for r in readers_offered)
    assert not any("EU" in m or "ZDR" in m for m in schema["model"]["enum"])


@pytest.mark.anyio
async def test_secret_local_claude_redacted(vault, fake_readers):
    d = Dialog("local_claude")
    out = await call("read_note", {"path": "Periodic notes/2026/10/Locked.md"}, d)
    assert MARK in out and "DE89 3704" not in out


@pytest.mark.anyio
async def test_default_is_none_for_outgoing_rec(vault):
    d = Dialog(action="cancel")
    await call("read_note", {"path": "_NOTES/Mood.md"}, d)
    props = d.seen[0].requested_schema["properties"]
    assert props["reader"]["default"] == policy.LABELS["none"]
    assert props["model"]["default"] == "Mistral Large 4 · EU (Paris)"
    assert "Recommended: " + policy.LABELS["cloud_claude"] in d.seen[0].message


@pytest.mark.anyio
async def test_default_is_local_me_for_transcripts(vault):
    d = Dialog(action="cancel")
    await call("read_note", {"path": "Transcripts/Session.md"}, d)
    assert d.seen[0].requested_schema["properties"]["reader"]["default"] == policy.LABELS["local_me"]


@pytest.mark.anyio
async def test_include_private_skips_dialog(vault, monkeypatch):
    monkeypatch.setenv("AIOS_INCLUDE_PRIVATE", "1")
    d = Dialog(action="cancel")
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, d)
    assert "felt low" in out and d.seen == []
    await call("read_note", {"path": "Periodic notes/2026/10/Locked.md"}, d)
    assert len(d.seen) == 1  # secret still asks


@pytest.mark.anyio
async def test_reader_error_reported(vault, monkeypatch):
    def boom(*a):
        raise readers.ReaderError("Ollama not reachable at http://x")
    monkeypatch.setattr(server, "ask_local", boom)
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, Dialog("local_claude"))
    assert "Ollama not reachable" in out and "felt low" not in out
    assert audit_lines(vault)[-1]["ok"] is False


@pytest.mark.anyio
async def test_audit_has_no_text(vault, fake_readers):
    await call("read_note", {"path": "_NOTES/Mood.md"}, Dialog("local_me"))
    raw = (vault / "_AI" / "databases" / "private-reads.jsonl").read_text()
    assert MARK not in raw and "felt low" not in raw
    assert json.loads(raw.splitlines()[-1])["reader"] == "local_me"


@pytest.mark.anyio
async def test_file_channel(vault, fake_readers, monkeypatch):
    with open(vault / "_AI" / "config" / "vault-mcp.local", "a") as f:
        f.write("answer_channel = file\n")
    opened = []
    monkeypatch.setattr(server, "open_for_user", lambda p: opened.append(p))
    d = Dialog("local_me")
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, d)
    assert MARK not in out and len(d.seen) == 1
    assert MARK in opened[0].read_text()
    assert "private-answers" in str(opened[0])
    assert opened[0].read_text().startswith("---\nsensitivity: private\n---\n")  # Read asks first


@pytest.mark.anyio
async def test_search_private_is_pointer(vault):
    policy.vs().index(False)
    out = json.loads(await call("search", {"query": "felt low Tuesday"}))
    hit = next(h for h in out["hits"] if h["path"] == "_NOTES/Mood.md")
    assert hit["snippet"] == "" and hit["label"] == "private"


@pytest.mark.anyio
async def test_search_without_index_is_an_error_not_exit(vault):
    out = await call("search", {"query": "x"})
    assert "no index" in out


@pytest.mark.anyio
async def test_lowercased_private_folder_still_asks(vault):
    d = Dialog("none")
    out = await call("read_note", {"path": "transcripts/session.md"}, d)
    assert out.startswith("Refused") and "Therapy" not in out
    assert len(d.seen) == 1


@pytest.mark.anyio
async def test_reader_runs_off_the_event_loop(vault, monkeypatch):
    import threading
    where = []

    def local(model, note, q):
        where.append(threading.current_thread() is threading.main_thread())
        return readers.ReadResult(MARK, 1.0, 0)
    monkeypatch.setattr(server, "ask_local", local)
    await call("read_note", {"path": "_NOTES/Mood.md"}, Dialog("local_claude"))
    assert where == [False]


def test_cli_rejects_abbreviated_flags(vault):
    with pytest.raises(SystemExit):
        server.main(["read", "_NOTES/Mood.md", "--vi", "claude"])


@pytest.mark.parametrize("reader", ["claude", "local_claude", "cloud_claude", "cloud_me"])
def test_cli_asks_the_human_before_sharing(vault, fake_readers, monkeypatch, capsys, reader):
    asked = []
    monkeypatch.setattr(server, "_cli_consent", lambda rel, label, r: asked.append((rel, r)) or False)
    monkeypatch.setattr(server, "_cli_show", lambda a, w: "shown")
    server.main(["read", "transcripts/session.md", "--via", reader])
    out = capsys.readouterr().out
    assert asked == [("Transcripts/Session.md", reader)]
    assert out.startswith("Refused") and "Therapy" not in out and fake_readers == []


def test_cli_local_me_needs_no_extra_consent(vault, fake_readers, monkeypatch, capsys):
    monkeypatch.setattr(server, "_cli_consent", lambda *a: pytest.fail("asked"))
    monkeypatch.setattr(server, "_cli_show", lambda a, w: "shown")
    server.main(["read", "_NOTES/Mood.md", "--via", "local_me"])
    assert "shown" in capsys.readouterr().out


# --- the 2026-07-28 protocol (what Claude Code speaks): no back-channel, dialog via InputRequired

@pytest.mark.anyio
async def test_modern_private_claude_returns_text(vault):
    d = Dialog("claude")
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, d, mode="modern")
    assert "felt low" in out and len(d.seen) == 1


@pytest.mark.anyio
async def test_modern_decline_refused(vault):
    d = Dialog("claude", action="decline")
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, d, mode="modern")
    assert out.startswith("Refused") and "felt low" not in out


@pytest.mark.anyio
async def test_modern_cloud_claude(vault, fake_readers):
    d = Dialog("cloud_claude")
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, d, mode="modern")
    assert MARK in out and len(fake_readers) == 1


@pytest.mark.anyio
async def test_modern_only_to_me_goes_to_file(vault, fake_readers, monkeypatch):
    # No second dialog on this protocol: the answer goes to a private file opened for the user.
    opened = []
    monkeypatch.setattr(server, "open_for_user", lambda p: opened.append(p))
    d = Dialog("local_me")
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, d, mode="modern")
    assert MARK not in out and len(d.seen) == 1 and len(fake_readers) == 1
    assert MARK in opened[0].read_text()


@pytest.mark.anyio
async def test_modern_seeded_answer_without_state_still_asks(vault):
    # A client cannot skip the dialog by sending an answer the server never asked for.
    seeded = {"consent": T.ElicitResult(action="accept", content={
        "reader": policy.LABELS["claude"], "model": "x", "question": "q"})}
    d = Dialog("none")
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, d, mode="modern", input_responses=seeded)
    assert out.startswith("Refused") and "felt low" not in out and len(d.seen) == 1


# --- consent = native: the server asks with its own macOS dialog -----------------------------
# The desktop app answers a form "decline" by itself when no one is there (live test, 13 Nov
# 2026), so the form cannot be trusted to wait. The native dialog is one no client can answer.

class Native:
    """A scripted user at the Mac: answers each list with the next item of `picks`."""

    def __init__(self, *picks):
        self.picks, self.seen = list(picks), []

    def __call__(self, title, prompt, items, default, wait_s):
        self.seen.append((title, items, default))
        p = self.picks.pop(0)
        if p in (None, server.NO_ANSWER):
            return p
        return next(i for i in items if p in i)


@pytest.fixture
def native(vault, monkeypatch):
    with open(vault / "_AI" / "config" / "vault-mcp.local", "a") as f:
        f.write("consent = native\n")

    def use(*picks):
        n = Native(*picks)
        monkeypatch.setattr(server, "_native_choose", n)
        return n
    return use


def test_config_reads_consent(vault):
    assert policy.load_mcp_config().consent == "form"
    with open(vault / "_AI" / "config" / "vault-mcp.local", "a") as f:
        f.write("consent = native\n")
    assert policy.load_mcp_config().consent == "native"


@pytest.mark.anyio
@pytest.mark.parametrize("mode", ["legacy", "modern"])
async def test_native_consent_ignores_a_client_that_declines(native, mode):
    n = native(policy.LABELS["claude"])
    d = Dialog("claude", action="decline")  # the desktop app's unattended answer
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, d, mode=mode)
    assert "felt low" in out and d.seen == [] and len(n.seen) == 1


@pytest.mark.anyio
async def test_native_consent_needs_no_client_dialog(native):
    native(policy.LABELS["claude"])
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, None, mode="modern")
    assert "felt low" in out


@pytest.mark.anyio
async def test_native_cancel_refuses(native, vault):
    native(None)
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, None, mode="modern")
    assert out.startswith("Refused") and "felt low" not in out
    assert audit_lines(vault)[-1]["via"] == "native-cancel"


@pytest.mark.anyio
async def test_native_no_answer_is_not_a_refusal(native, vault):
    native(server.NO_ANSWER)
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, None, mode="modern")
    assert out.startswith("No answer") and "felt low" not in out and "again" in out
    assert audit_lines(vault)[-1]["via"] == "no-answer"


@pytest.mark.anyio
async def test_native_cloud_reader_asks_for_the_model(native, fake_readers):
    n = native(policy.LABELS["cloud_claude"], "Qwen")
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, None, mode="modern")
    assert MARK in out and len(n.seen) == 2
    assert fake_readers[0][1].startswith("qwen/")


@pytest.mark.anyio
async def test_native_only_to_me_uses_the_file_not_a_client_dialog(native, fake_readers, monkeypatch):
    # A client that declines forms by itself would swallow a second dialog, so the answer
    # goes to the private file on both protocols.
    opened = []
    monkeypatch.setattr(server, "open_for_user", lambda p: opened.append(p))
    native(policy.LABELS["local_me"], "qwen")
    d = Dialog("claude", action="decline")
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, d, mode="legacy")
    assert MARK not in out and d.seen == [] and MARK in opened[0].read_text()


# --- consent = host: Claude Code's approve prompt (a PreToolUse hook) is the consent ----------
# The desktop app declines MCP forms by itself; its permission prompt is the in-Claude dialog
# that works, also over Remote Control. The server trusts the harness and asks nothing itself.

@pytest.fixture
def host(vault):
    with open(vault / "_AI" / "config" / "vault-mcp.local", "a") as f:
        f.write("consent = host\n")


@pytest.mark.anyio
@pytest.mark.parametrize("mode", ["legacy", "modern"])
async def test_host_private_returns_text_without_a_dialog(host, vault, mode):
    d = Dialog("none", action="decline")
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, d, mode=mode)
    assert "felt low" in out and d.seen == []
    assert audit_lines(vault)[-1] | {"ts": 0} == {"ts": 0, "path": "_NOTES/Mood.md", "label": "private",
                                                   "reader": "claude", "model": None, "ok": True, "via": "host"}


@pytest.mark.anyio
async def test_host_needs_no_client_dialog_support(host):
    out = await call("read_note", {"path": "_NOTES/Mood.md"}, None, mode="modern")
    assert "felt low" in out


@pytest.mark.anyio
async def test_host_secret_still_refused(host, vault):
    out = await call("read_note", {"path": "Periodic notes/2026/10/Locked.md"}, None, mode="modern")
    assert out.startswith("Refused") and "secret" in out and "1234" not in out
