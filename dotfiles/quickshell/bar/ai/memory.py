"""
memory — memstate: a Mem0-style long-term memory layer.

Pipeline (see Settings → Memory):
  • EXTRACT  after each exchange a small "utility" model pulls durable facts
             ("the user prefers X", "project Y uses Z") — NOT the raw transcript.
  • STORE    each fact is embedded (if an embedding model is configured) and
             deduped against existing memories before being written to SQLite.
  • RETRIEVE on each new message the top-K relevant facts are scored (semantic
             cosine if embeddings exist, else a lexical fallback) and …
  • INJECT   …prepended to the system prompt. This is where the token savings
             come from: we send a few relevant facts, not the whole history.

All settings are read live from settings.json so the Memory tab tunes it without
a restart. Everything is best-effort: any failure degrades gracefully (a chat
never breaks because memory had a hiccup).
"""

import re
import math
import json

from config import load_settings, get_providers, find_provider
from providers import embed, complete
from store import (
    add_memory, update_memory, get_memories, get_messages,
)


# ---------------------------------------------------------------------------
#  Config
# ---------------------------------------------------------------------------
def mem_config() -> dict:
    s = load_settings()
    return {
        "enabled":      bool(s.get("memEnabled", False)),
        "extractProv":  s.get("memProvider", "") or "",
        "extractModel": s.get("memModel", "") or "",
        "embedProv":    s.get("memEmbedProvider", "") or "",
        "embedModel":   s.get("memEmbedModel", "") or "",
        "topK":         int(s.get("memTopK", 5)),
        "maxStore":     int(s.get("memMaxStore", 500)),
    }


def _provider(name, fallback_name=None):
    """Resolve a provider by name; fall back to the chat provider, then the first."""
    if name:
        for p in get_providers():
            if p.get("name") == name:
                return p
    return find_provider(fallback_name)


# ---------------------------------------------------------------------------
#  Embedding helpers
# ---------------------------------------------------------------------------
def _embed_one(cfg, text, chat_provider_name=None):
    if not cfg["embedModel"]:
        return None
    prov = _provider(cfg["embedProv"], chat_provider_name)
    if not prov:
        return None
    vecs = embed(prov, cfg["embedModel"], [text])
    return vecs[0] if vecs else None


def _cosine(a, b):
    if not a or not b or len(a) != len(b):
        return 0.0
    dot = sum(x * y for x, y in zip(a, b))
    na = math.sqrt(sum(x * x for x in a))
    nb = math.sqrt(sum(y * y for y in b))
    return dot / (na * nb) if na and nb else 0.0


# crude lexical fallback (token overlap, Jaccard-ish) when no embeddings
_word = re.compile(r"[a-z0-9]+")


def _lex_score(query, text):
    q = set(_word.findall((query or "").lower()))
    t = set(_word.findall((text or "").lower()))
    if not q or not t:
        return 0.0
    return len(q & t) / len(q | t)


# ---------------------------------------------------------------------------
#  Retrieval + injection
# ---------------------------------------------------------------------------
def retrieve(query, chat_provider_name=None):
    """Return up to topK relevant memory texts for `query`, best first."""
    cfg = mem_config()
    if not cfg["enabled"]:
        return []
    mems = get_memories(with_embeddings=True)
    if not mems:
        return []
    qvec = _embed_one(cfg, query, chat_provider_name) if cfg["embedModel"] else None
    scored = []
    for m in mems:
        if qvec and m.get("embedding"):
            score = _cosine(qvec, m["embedding"])
        else:
            score = _lex_score(query, m["text"])
        if score > 0:
            scored.append((score, m["text"]))
    scored.sort(key=lambda s: s[0], reverse=True)
    return [t for _, t in scored[: cfg["topK"]]]


def memory_block(query, chat_provider_name=None):
    """A system-prompt addition listing relevant remembered facts, or ''."""
    facts = retrieve(query, chat_provider_name)
    if not facts:
        return ""
    lines = "\n".join("- " + f for f in facts)
    return ("\n\nRelevant things you remember about this user (from earlier "
            "conversations). Use them when helpful; don't mention this list "
            "explicitly:\n" + lines)


# ---------------------------------------------------------------------------
#  Extraction + storage
# ---------------------------------------------------------------------------
_EXTRACT_SYS = (
    "You extract durable, reusable facts about the user from a conversation turn. "
    "Output ONLY a JSON array of short factual strings (no prose). Include stable "
    "preferences, identity, projects, tools, decisions, and constraints worth "
    "remembering long-term. Exclude pleasantries, one-off task details, and anything "
    "transient. If there is nothing worth remembering, output []. "
    'Example: ["The user prefers Python over Go", "The user is building a Quickshell bar"].'
)


def _parse_facts(raw):
    if not raw:
        return []
    # tolerate fenced code blocks / stray text around the JSON array
    m = re.search(r"\[.*\]", raw, re.S)
    if not m:
        return []
    try:
        arr = json.loads(m.group(0))
    except Exception:
        return []
    out = []
    for x in arr:
        if isinstance(x, str) and x.strip():
            out.append(x.strip()[:300])
    return out


def _dedup_store(cfg, fact, chat_provider_name, source_cid):
    """Add a fact unless a near-duplicate already exists (update its text instead)."""
    fvec = _embed_one(cfg, fact, chat_provider_name) if cfg["embedModel"] else None
    existing = get_memories(with_embeddings=True)
    for m in existing:
        if fvec and m.get("embedding"):
            sim = _cosine(fvec, m["embedding"])
            if sim >= 0.92:
                return  # essentially the same fact already stored
        else:
            if _lex_score(fact, m["text"]) >= 0.8:
                return
    if len(existing) >= cfg["maxStore"]:
        return
    add_memory(fact, embedding=fvec, source_cid=source_cid)


def extract_and_store(cid, user_text, assistant_text, chat_provider_name=None):
    """Run after a completed turn (best-effort, called on a worker thread)."""
    cfg = mem_config()
    if not cfg["enabled"] or not cfg["extractModel"]:
        return
    prov = _provider(cfg["extractProv"], chat_provider_name)
    if not prov:
        return
    convo = f"User: {user_text}\n\nAssistant: {assistant_text}"
    raw = complete(prov, cfg["extractModel"], _EXTRACT_SYS, convo, max_tokens=400)
    facts = _parse_facts(raw)
    for f in facts:
        try:
            _dedup_store(cfg, f, chat_provider_name, cid)
        except Exception:
            pass
