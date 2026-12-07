"""Policy for the vault MCP server: which paths may be opened, what label a note carries,
which readers the consent dialog offers, and what it recommends. Pure functions, no I/O
beyond reading the note's own file and the config.

Search, labels and redaction come from tools/vault-search.py, loaded as a module, so the
gateway and the CLI cannot drift apart.
"""
import importlib.util
import os
import re
from dataclasses import dataclass, field
from pathlib import Path
from typing import Literal

Label = Literal["normal", "private", "secret"]
RANK = {"normal": 0, "private": 1, "secret": 2}

LABELS = {
    "none": "Don't open",
    "claude": "Claude reads it",
    "local_claude": "Local model → answer to Claude",
    "local_me": "Local model → answer only to me",
    "cloud_claude": "Cloud, zero retention → answer to Claude",
    "cloud_me": "Cloud, zero retention → answer only to me",
}
ORDER = list(LABELS)
LOCAL = {"none", "local_claude", "local_me"}  # readers whose text never leaves the machine

EXPLAIN = {
    "none": "Claude keeps the path and description only.",
    "claude": "the full note goes to the current Claude model (Anthropic, US). Instant.",
    "local_claude": "the note stays on this Mac; Claude sees only the local model's answer. "
                    "About 2–5 min on a 16 GB laptop; search is slower for a few minutes afterwards.",
    "local_me": "the note stays on this Mac and the answer is shown only to you; nothing reaches Claude. "
                "Same time as above.",
    "cloud_claude": "the note goes to OpenRouter and the model's provider, zero data retention by contract "
                    "(EU models: processed in the EU). Claude sees only the answer. About 10–40 s, $0.001–0.03.",
    "cloud_me": "as above, but the answer is shown only to you; nothing reaches Claude.",
}


class PolicyError(Exception):
    """A path or request the gateway refuses. The message is safe to show to the model."""


@dataclass(frozen=True)
class Model:
    id: str
    region: Literal["eu", "zdr"]
    label: str


@dataclass
class Config:
    local_models: list = field(default_factory=list)
    cloud_models: list = field(default_factory=list)
    local_only: list = field(default_factory=list)
    answer_channel: Literal["dialog", "file"] = "dialog"
    consent: Literal["form", "native", "host"] = "form"
    consent_wait_s: int = 1080  # under the 20-min tool timeout, so "no answer" gets back


# --- environment -----------------------------------------------------------------------------

_VS = None


def _reset():
    global _VS
    _VS = None


def ai_dir() -> Path:
    return Path(os.environ.get("AIOS_DIR") or Path(__file__).resolve().parent.parent.parent)


def vault_dir() -> Path:
    return Path(os.environ.get("AIOS_VAULT_DIR") or ai_dir().parent).resolve()


def vs():
    """tools/vault-search.py as a module. Loaded lazily, so tests can point the env first."""
    global _VS
    if _VS is None:
        path = os.environ.get("VAULT_MCP_SEARCH_SCRIPT") or str(ai_dir() / "tools" / "vault-search.py")
        spec = importlib.util.spec_from_file_location("vault_search", path)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        _VS = mod
    return _VS


def include_private() -> bool:
    return os.environ.get("AIOS_INCLUDE_PRIVATE") == "1"


# --- paths and labels ------------------------------------------------------------------------

def resolve(path: str) -> Path:
    """The note's real path, or PolicyError. Vault-relative input only."""
    if not path or path.startswith("/") or "\x00" in path:
        raise PolicyError("path must be vault-relative")
    root = vault_dir()
    p = (root / path).resolve()
    if root not in p.parents:
        raise PolicyError("path is outside the vault")
    p = _on_disk_case(root, p)
    rel = p.relative_to(root).as_posix()
    if p.suffix != ".md":
        raise PolicyError("only markdown notes can be opened")
    if vs().matches(rel, vs().load_config()["exclude"]):
        raise PolicyError(f"{rel} is in a folder this server does not open")
    if not p.is_file():
        raise PolicyError(f"{rel} does not exist")
    return p


def _on_disk_case(root: Path, p: Path) -> Path:
    """The path with each part spelt as it is on disk. APFS ignores case, so
    "transcripts/x.md" opens Transcripts/x.md; folder rules and exclusions match the real
    spelling, and must be handed it. A part that is not there is left as given."""
    out = root
    for part in p.relative_to(root).parts:
        try:
            names = os.listdir(out)
        except OSError:
            names = []
        if part not in names:
            folded = [n for n in names if n.casefold() == part.casefold()]
            if len(folded) == 1:
                part = folded[0]
        out = out / part
    return out


def label_of(rel: str) -> Label:
    """The stricter of the note's frontmatter and the folder rules. Read from the file, never
    from the index, so a stale index cannot downgrade a note."""
    label = "normal"
    for glob, lab in vs().load_rules():
        if vs().matches(rel, [glob]) and RANK[lab] > RANK[label]:
            label = lab
    text = (vault_dir() / rel).read_text(errors="replace")
    fm = vs().parse(text)[2]
    if fm in RANK and RANK[fm] > RANK[label]:
        label = fm
    return label


def description_of(rel: str) -> str:
    return vs().parse((vault_dir() / rel).read_text(errors="replace"))[1]


# --- config ----------------------------------------------------------------------------------

def load_mcp_config() -> Config:
    cfg = Config()
    f = ai_dir() / "config" / "vault-mcp.local"
    raw = {}
    if f.exists():
        for line in f.read_text().splitlines():
            line = line.split("#", 1)[0].strip()
            if "=" in line:
                k, v = (s.strip() for s in line.split("=", 1))
                raw[k] = v
    split = lambda s: [x.strip() for x in s.split(",") if x.strip()]
    cfg.local_models = split(raw.get("local_models", ""))
    cfg.local_only = split(raw.get("local_only", ""))
    for item in split(raw.get("cloud_models", "")):
        spec, _, label = item.partition("|")
        mid, _, region = spec.strip().rpartition("@")
        if region in ("eu", "zdr") and mid:
            cfg.cloud_models.append(Model(mid, region, label.strip() or mid))
    if raw.get("answer_channel") in ("dialog", "file"):
        cfg.answer_channel = raw["answer_channel"]
    if raw.get("consent") in ("form", "native", "host"):
        cfg.consent = raw["consent"]
    if raw.get("consent_wait_min", "").isdigit():
        cfg.consent_wait_s = int(raw["consent_wait_min"]) * 60
    return cfg


# --- the dialog ------------------------------------------------------------------------------

def options(label: Label) -> list:
    if label == "secret":
        return ["none", "local_claude", "local_me"]
    return list(ORDER)


def recommend(rel: str, label: Label, cfg: Config) -> tuple:
    local = cfg.local_models[0] if cfg.local_models else ""
    if label == "secret" or vs().matches(rel, cfg.local_only):
        return ("local_me", local)
    eu = [m for m in cfg.cloud_models if m.region == "eu"]
    if eu:
        return ("cloud_claude", eu[0].id)
    return ("local_claude", local)


def dialog_default(rec_reader: str) -> str:
    """The preselected reader: the recommendation only if nothing leaves the machine."""
    return rec_reader if rec_reader in LOCAL else "none"


def model_label(mid: str, cfg: Config) -> str:
    for m in cfg.cloud_models:
        if m.id == mid:
            return m.label
    return f"{mid} · local"


def model_choices(label: Label, rec_model: str, cfg: Config) -> list:
    """Dropdown entries, recommended first. Secret notes get local models only."""
    ids = list(cfg.local_models) + ([] if label == "secret" else [m.id for m in cfg.cloud_models])
    if rec_model in ids:
        ids.remove(rec_model)
        ids.insert(0, rec_model)
    return [model_label(i, cfg) for i in ids]


def model_from_label(text: str, cfg: Config):
    """Dropdown label back to a local model id (str) or a cloud Model."""
    for m in cfg.cloud_models:
        if m.label == text:
            return m
    for mid in cfg.local_models:
        if model_label(mid, cfg) == text:
            return mid
    raise PolicyError(f"unknown model {text!r}")


def reader_from_label(text: str) -> str:
    for k, v in LABELS.items():
        if v == text:
            return k
    raise PolicyError(f"unknown reader {text!r}")


def dialog_message(rel: str, label: Label, description: str, rec: tuple, cfg: Config,
                   suggested: str | None) -> str:
    reader, model = rec
    why = ("secret notes and the notes set as local-only stay on this machine"
           if reader == "local_me" else
           "an EU zero-retention model answers well in seconds; nothing is stored")
    lines = [f"{rel} is marked {label.upper()}." + (f" ({description})" if description else ""),
             "Open it anyway? You choose who reads it:", ""]
    lines += [f"• {LABELS[r]}: {EXPLAIN[r]}" for r in options(label)]
    lines += ["", f"Recommended: {LABELS[reader]} with {model_label(model, cfg)}, because {why}."]
    if reader not in LOCAL:
        lines.append("(Not preselected: anything that leaves this Mac needs your own pick.)")
    if suggested in LABELS and suggested in options(label):
        lines.append(f"Claude suggests: {LABELS[suggested]}")
    return "\n".join(lines)
