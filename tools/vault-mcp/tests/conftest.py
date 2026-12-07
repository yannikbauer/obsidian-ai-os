"""A throwaway vault per test: notes of every label, rules, configs. Nothing real is read."""
import os
import sys
from pathlib import Path

import pytest

HERE = Path(__file__).resolve().parent.parent
REAL_AI = HERE.parent.parent  # _AI/
sys.path.insert(0, str(HERE))

NOTES = {
    "_NOTES/Plain.md": "---\ndescription: A normal note.\n---\n# Plain\nTrain card. IBAN: DE89 3704 0044 0532 0130 00\n",
    "_NOTES/Mood.md": "---\ndescription: A private note.\nsensitivity: private\n---\n# Mood\nI felt low on Tuesday.\n",
    "Periodic notes/2026/10/Weekly.md": "---\ndescription: Week.\n---\n# Week\nSlept badly.\n",
    "Periodic notes/2026/10/Locked.md": "---\nsensitivity: secret\n---\n# Locked\nPIN: 1234\n",
    "Transcripts/Session.md": "---\ndescription: A session.\n---\nTherapy talk.\n",
    "_NOTES/Diary.md": "---\nsensitivity: private\n---\nDear diary.\n",
    "Archive/Old.md": "# Old\n",
    "_NOTES/a.txt": "not markdown",
}

MCP_CONFIG = """# test config
local_models = qwen3.5:9b-32k, gemma3:4b-32k
cloud_models = mistralai/mistral-large-4-0@eu|Mistral Large 4 · EU (Paris), qwen/qwen3.8-27b@zdr|Qwen 3.8-27B · non-EU, ZDR
local_only = Transcripts/*, _NOTES/Diary.md
answer_channel = dialog
"""


@pytest.fixture
def vault(tmp_path, monkeypatch):
    v = tmp_path / "vault"
    ai = v / "_AI"
    for rel, text in NOTES.items():
        p = v / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text)
    (ai / "config").mkdir(parents=True)
    (ai / "databases").mkdir()
    (ai / "me.md").write_text("me")
    (ai / "config" / "sensitivity.local").write_text("Periodic notes/* = private\nTranscripts/* = private\n")
    (ai / "config" / "search-index.local").write_text("exclude = _AI/*, .obsidian/*, Archive/*, Templates/*\nembedder = none\n")
    (ai / "config" / "vault-mcp.local").write_text(MCP_CONFIG)
    (tmp_path / "outside.md").write_text("# outside\n")
    (v / "_NOTES" / "Escape.md").symlink_to(tmp_path / "outside.md")
    monkeypatch.setenv("AIOS_VAULT_DIR", str(v))
    monkeypatch.setenv("AIOS_DIR", str(ai))
    monkeypatch.setenv("AIOS_SEARCH_DB", str(ai / "databases" / "vault-search.db"))
    monkeypatch.setenv("VAULT_MCP_SEARCH_SCRIPT", str(REAL_AI / "tools" / "vault-search.py"))
    monkeypatch.delenv("AIOS_INCLUDE_PRIVATE", raising=False)
    import policy
    policy._reset()
    yield v
    policy._reset()
