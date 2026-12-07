import pytest

import policy
from policy import PolicyError


@pytest.mark.parametrize("bad", ["../x.md", "/etc/passwd", "_AI/me.md", "_NOTES/a.txt",
                                 "Archive/Old.md", "_NOTES/Missing.md"])
def test_resolve_rejects_bad_paths(vault, bad):
    with pytest.raises(PolicyError):
        policy.resolve(bad)


def test_resolve_rejects_symlink_escape(vault):
    with pytest.raises(PolicyError):
        policy.resolve("_NOTES/Escape.md")


def test_resolve_accepts_note(vault):
    assert policy.resolve("_NOTES/Plain.md") == (vault / "_NOTES/Plain.md").resolve()


def test_label_from_frontmatter_and_folder(vault):
    assert policy.label_of("_NOTES/Plain.md") == "normal"
    assert policy.label_of("_NOTES/Mood.md") == "private"           # frontmatter only
    assert policy.label_of("Periodic notes/2026/10/Weekly.md") == "private"  # folder rule only
    assert policy.label_of("Periodic notes/2026/10/Locked.md") == "secret"   # stricter wins


def test_options(vault):
    assert policy.options("secret") == ["none", "local_claude", "local_me"]
    assert policy.options("private") == ["none", "claude", "local_claude", "local_me",
                                         "cloud_claude", "cloud_me"]


def test_config_models(vault):
    cfg = policy.load_mcp_config()
    assert cfg.local_models == ["qwen3.5:9b-32k", "gemma3:4b-32k"]
    assert cfg.cloud_models[0] == policy.Model("mistralai/mistral-large-4-0", "eu", "Mistral Large 4 · EU (Paris)")
    assert cfg.cloud_models[1].region == "zdr"
    assert cfg.answer_channel == "dialog"


def test_recommend(vault):
    cfg = policy.load_mcp_config()
    assert policy.recommend("Periodic notes/2026/10/Locked.md", "secret", cfg) == ("local_me", "qwen3.5:9b-32k")
    assert policy.recommend("Transcripts/Session.md", "private", cfg) == ("local_me", "qwen3.5:9b-32k")
    assert policy.recommend("_NOTES/Diary.md", "private", cfg) == ("local_me", "qwen3.5:9b-32k")
    assert policy.recommend("_NOTES/Mood.md", "private", cfg) == ("cloud_claude", "mistralai/mistral-large-4-0")


def test_default_never_outgoing(vault):
    assert policy.dialog_default("cloud_claude") == "none"
    assert policy.dialog_default("claude") == "none"
    assert policy.dialog_default("cloud_me") == "none"
    assert policy.dialog_default("local_me") == "local_me"
    assert policy.dialog_default("local_claude") == "local_claude"


def test_message_marks_recommendation(vault):
    cfg = policy.load_mcp_config()
    rec = policy.recommend("_NOTES/Mood.md", "private", cfg)
    msg = policy.dialog_message("_NOTES/Mood.md", "private", "A private note.", rec, cfg, suggested="claude")
    assert "_NOTES/Mood.md" in msg
    assert "Recommended: " + policy.LABELS["cloud_claude"] in msg
    for r in policy.options("private"):
        assert policy.LABELS[r] in msg
    assert "Claude suggests: " + policy.LABELS["claude"] in msg


def test_message_secret_lists_only_offered(vault):
    cfg = policy.load_mcp_config()
    rec = policy.recommend("Periodic notes/2026/10/Locked.md", "secret", cfg)
    msg = policy.dialog_message("Periodic notes/2026/10/Locked.md", "secret", "", rec, cfg, suggested=None)
    assert policy.LABELS["claude"] not in msg
    assert policy.LABELS["cloud_claude"] not in msg


def test_model_choices_recommended_first(vault):
    cfg = policy.load_mcp_config()
    assert policy.model_choices("private", "mistralai/mistral-large-4-0", cfg)[0] == "Mistral Large 4 · EU (Paris)"
    secret = policy.model_choices("secret", "qwen3.5:9b-32k", cfg)
    assert secret[0] == "qwen3.5:9b-32k · local"
    assert not any("EU" in m or "ZDR" in m for m in secret)


def test_include_private_env(vault, monkeypatch):
    assert policy.include_private() is False
    monkeypatch.setenv("AIOS_INCLUDE_PRIVATE", "1")
    assert policy.include_private() is True


def test_resolve_uses_on_disk_case(vault):
    # APFS ignores case: "transcripts/…" opens Transcripts/…, so the rules must see the real name.
    p = policy.resolve("transcripts/session.md")
    rel = p.relative_to(policy.vault_dir()).as_posix()
    assert rel == "Transcripts/Session.md"
    assert policy.label_of(rel) == "private"


def test_resolve_case_cannot_dodge_exclusions(vault):
    with pytest.raises(policy.PolicyError):
        policy.resolve("archive/Old.md")
