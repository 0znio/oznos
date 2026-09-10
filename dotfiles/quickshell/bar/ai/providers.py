"""
providers — talking to the LLM backends.

Converts internal message rows into each provider's wire format, streams the
response over SSE (token-by-token, with tool-call accumulation), and exposes a
single stream_provider() entry point plus model listing. Supports
OpenAI-compatible, Anthropic-native, and Ollama-native APIs.

Each stream_* returns (text, tool_calls), where tool_calls is a list of
OpenAI-shaped {id, type:"function", function:{name, arguments(jsonstr)}}.
"""

import json
import uuid
import urllib.request
import urllib.error

from core import SYSTEM_PROMPT, read_attachment
from keystore import provider_key
from tools import openai_tool_specs, anthropic_tool_specs


# ---------------------------------------------------------------------------
#  Attachment helpers — turn a user row's attachments into provider content
# ---------------------------------------------------------------------------
def _loaded_attachments(row):
    """Return [(type, a, b), …] loaded from a row's attachments (skipping failures)."""
    out = []
    for att in (row.get("attachments") or []):
        loaded = read_attachment(att)
        if loaded:
            out.append(loaded)
    return out


def _text_with_files(text, loaded):
    """Inline any text attachments into the user text (works for every provider)."""
    extra = ""
    for kind, a, b in loaded:
        if kind == "text":
            extra += f"\n\n--- attached file: {a} ---\n{b}\n--- end of {a} ---"
    return (text or "") + extra


# ---------------------------------------------------------------------------
#  History conversion: internal rows -> provider wire formats
#  `system` overrides the default prompt (personas + injected memories).
# ---------------------------------------------------------------------------
def to_openai_messages(rows: list, system: str = SYSTEM_PROMPT) -> list:
    msgs = [{"role": "system", "content": system or SYSTEM_PROMPT}]
    for r in rows:
        role = r["role"]
        if role == "user":
            loaded = _loaded_attachments(r)
            text = _text_with_files(r["content"], loaded)
            images = [(mt, data) for (k, mt, data) in loaded if k == "image"]
            if images:
                content = [{"type": "text", "text": text}]
                for mt, data in images:
                    content.append({
                        "type": "image_url",
                        "image_url": {"url": f"data:{mt};base64,{data}"},
                    })
                msgs.append({"role": "user", "content": content})
            else:
                msgs.append({"role": "user", "content": text})
        elif role == "assistant":
            m = {"role": "assistant", "content": r.get("content") or ""}
            if r.get("tool_calls"):
                m["tool_calls"] = r["tool_calls"]
                if not m["content"]:
                    m["content"] = None
            msgs.append(m)
        elif role == "tool":
            msgs.append(
                {
                    "role": "tool",
                    "tool_call_id": r.get("tool_call_id"),
                    "content": r.get("content") or "",
                }
            )
    return msgs


def to_anthropic_messages(rows: list, system: str = SYSTEM_PROMPT):
    msgs = []
    for r in rows:
        role = r["role"]
        if role == "user":
            loaded = _loaded_attachments(r)
            text = _text_with_files(r["content"], loaded)
            content = [{"type": "text", "text": text}]
            for kind, mt, data in loaded:
                if kind == "image":
                    content.append({
                        "type": "image",
                        "source": {"type": "base64", "media_type": mt, "data": data},
                    })
            msgs.append({"role": "user", "content": content})
        elif role == "assistant":
            blocks = []
            if r.get("content"):
                blocks.append({"type": "text", "text": r["content"]})
            for tc in (r.get("tool_calls") or []):
                fn = tc.get("function", {})
                try:
                    inp = json.loads(fn.get("arguments") or "{}")
                except Exception:
                    inp = {}
                blocks.append(
                    {"type": "tool_use", "id": tc.get("id"), "name": fn.get("name"), "input": inp}
                )
            if blocks:
                msgs.append({"role": "assistant", "content": blocks})
        elif role == "tool":
            msgs.append(
                {
                    "role": "user",
                    "content": [
                        {
                            "type": "tool_result",
                            "tool_use_id": r.get("tool_call_id"),
                            "content": r.get("content") or "",
                        }
                    ],
                }
            )
    return msgs


def to_ollama_messages(rows: list, system: str = SYSTEM_PROMPT) -> list:
    msgs = [{"role": "system", "content": system or SYSTEM_PROMPT}]
    for r in rows:
        role = r["role"]
        if role == "user":
            loaded = _loaded_attachments(r)
            text = _text_with_files(r["content"], loaded)
            um = {"role": "user", "content": text}
            images = [data for (k, mt, data) in loaded if k == "image"]
            if images:
                um["images"] = images   # Ollama native: base64 strings on the message
            msgs.append(um)
        elif role == "assistant":
            m = {"role": "assistant", "content": r.get("content") or ""}
            tcs = r.get("tool_calls")
            if tcs:
                otc = []
                for tc in tcs:
                    fn = tc.get("function", {})
                    try:
                        args = json.loads(fn.get("arguments") or "{}")
                    except Exception:
                        args = {}
                    otc.append({"function": {"name": fn.get("name"), "arguments": args}})
                m["tool_calls"] = otc
            msgs.append(m)
        elif role == "tool":
            msgs.append({"role": "tool", "content": r.get("content") or "", "tool_name": r.get("name") or ""})
    return msgs


# ---------------------------------------------------------------------------
#  Endpoint + SSE helpers
# ---------------------------------------------------------------------------
def _norm_base(endpoint: str) -> str:
    e = (endpoint or "").rstrip("/")
    # OpenAI-compatible (and Anthropic) APIs live under a /v1 base. If only a host
    # was given (e.g. http://127.0.0.1:11434 for Ollama, or https://api.openai.com),
    # append /v1 so /chat/completions and /models resolve instead of 404ing.
    after = e.split("://", 1)[-1]
    if "/" not in after:
        e += "/v1"
    return e


def _iter_sse_lines(resp, cancel):
    """Yield SSE lines incrementally as they arrive. We read with read1() instead of
    iterating the response (`for line in resp`), because http.client's line iteration
    over a chunked streaming body can block/buffer instead of delivering each event as
    it's flushed — which stalls token streaming until the whole response is done."""
    buf = ""
    while True:
        if cancel.is_set():
            return
        try:
            chunk = resp.read1(4096)
        except Exception:
            break
        if not chunk:
            break
        buf += chunk.decode("utf-8", "replace")
        while "\n" in buf:
            line, buf = buf.split("\n", 1)
            yield line
    if buf:
        yield buf


class ThinkSplitter:
    """Routes a streamed content into answer vs. reasoning when a model embeds its
    reasoning inline as <think>...</think> (some OpenAI-compatible models do). Buffers
    across chunks so a tag split between two deltas is handled correctly."""
    OPEN = "<think>"
    CLOSE = "</think>"

    def __init__(self):
        self.in_think = False
        self.buf = ""

    def feed(self, chunk, on_content, on_reason):
        self.buf += chunk
        while self.buf:
            tag = self.CLOSE if self.in_think else self.OPEN
            i = self.buf.find(tag)
            if i != -1:
                seg = self.buf[:i]
                if seg:
                    (on_reason if self.in_think else on_content)(seg)
                self.buf = self.buf[i + len(tag):]
                self.in_think = not self.in_think
                continue
            # no full tag yet — emit everything except a possible partial-tag suffix
            keep = 0
            for k in range(min(len(tag) - 1, len(self.buf)), 0, -1):
                if self.buf[-k:] == tag[:k]:
                    keep = k
                    break
            emit_text = self.buf[: len(self.buf) - keep] if keep else self.buf
            if emit_text:
                (on_reason if self.in_think else on_content)(emit_text)
            self.buf = self.buf[len(self.buf) - keep:] if keep else ""
            break

    def flush(self, on_content, on_reason):
        if self.buf:
            (on_reason if self.in_think else on_content)(self.buf)
            self.buf = ""


# ---------------------------------------------------------------------------
#  Streaming implementations
# ---------------------------------------------------------------------------
def stream_openai(provider, model, messages, on_delta, on_reason, cancel, think, exclude=None):
    base = _norm_base(provider.get("endpoint", "https://api.openai.com/v1"))
    url = base + "/chat/completions"
    body = {
        "model": model,
        "messages": messages,
        "stream": True,
        "stream_options": {"include_usage": True},
        "tools": openai_tool_specs(exclude),
        "tool_choice": "auto",
    }
    headers = {"Content-Type": "application/json"}
    _k = provider_key(provider)
    if _k:
        headers["Authorization"] = "Bearer " + _k
    req = urllib.request.Request(url, data=json.dumps(body).encode(), headers=headers, method="POST")

    text_parts = []
    splitter = ThinkSplitter()
    usage = {"in": 0, "out": 0}

    def keep_content(t):
        text_parts.append(t)
        on_delta(t)

    tool_acc = {}  # index -> {id, name, args}

    with urllib.request.urlopen(req, timeout=120) as resp:
        for line in _iter_sse_lines(resp, cancel):
            if cancel.is_set():
                break
            line = line.strip()
            if not line or not line.startswith("data:"):
                continue
            data = line[5:].strip()
            if data == "[DONE]":
                break
            try:
                chunk = json.loads(data)
            except Exception:
                continue
            u = chunk.get("usage")
            if u:
                usage["in"] = u.get("prompt_tokens", usage["in"])
                usage["out"] = u.get("completion_tokens", usage["out"])
            choices = chunk.get("choices") or []
            if not choices:
                continue
            delta = choices[0].get("delta") or {}
            # explicit reasoning field (Ollama openai-compat, DeepSeek, OpenRouter…)
            rc = delta.get("reasoning") or delta.get("reasoning_content")
            if rc:
                on_reason(rc)
            if delta.get("content"):
                # route any inline <think>…</think> to reasoning, the rest to the answer
                splitter.feed(delta["content"], keep_content, on_reason)
            for tc in delta.get("tool_calls") or []:
                idx = tc.get("index", 0)
                acc = tool_acc.setdefault(idx, {"id": None, "name": "", "args": ""})
                if tc.get("id"):
                    acc["id"] = tc["id"]
                fn = tc.get("function") or {}
                if fn.get("name"):
                    acc["name"] = fn["name"]
                if fn.get("arguments"):
                    acc["args"] += fn["arguments"]
    splitter.flush(keep_content, on_reason)

    tool_calls = []
    for idx in sorted(tool_acc):
        acc = tool_acc[idx]
        if not acc["name"]:
            continue
        tool_calls.append(
            {
                "id": acc["id"] or ("call_" + uuid.uuid4().hex[:8]),
                "type": "function",
                "function": {"name": acc["name"], "arguments": acc["args"] or "{}"},
            }
        )
    return "".join(text_parts), tool_calls, usage


def stream_anthropic(provider, model, messages, on_delta, on_reason, cancel, think, system=SYSTEM_PROMPT, exclude=None):
    base = _norm_base(provider.get("endpoint", "https://api.anthropic.com/v1"))
    url = base + "/messages"
    # Anthropic REQUIRES max_tokens (can't be omitted). Use a high ceiling so it's never
    # the limiting factor — the model stops naturally when done. 32000 is within the
    # output cap of current Claude 4.x models (Opus/Sonnet/Haiku).
    max_tokens = int(provider.get("maxTokens", 32000))
    body = {
        "model": model,
        "max_tokens": max_tokens,
        "system": system or SYSTEM_PROMPT,
        "messages": messages,
        "stream": True,
        "tools": anthropic_tool_specs(exclude),
    }
    # Extended thinking — only on a turn with no prior tool result, because continuing
    # after a tool_result requires replaying the signed thinking block (which we don't
    # persist). So the first response thinks; tool-continuation rounds don't.
    has_tool_result = any(
        isinstance(m.get("content"), list)
        and any(isinstance(b, dict) and b.get("type") == "tool_result" for b in m["content"])
        for m in messages
    )
    if think and not has_tool_result:
        budget = 2048
        if body["max_tokens"] <= budget:
            body["max_tokens"] = budget + 1024
        body["thinking"] = {"type": "enabled", "budget_tokens": budget}
    headers = {
        "Content-Type": "application/json",
        "anthropic-version": "2023-06-01",
    }
    _k = provider_key(provider)
    if _k:
        headers["x-api-key"] = _k
    req = urllib.request.Request(url, data=json.dumps(body).encode(), headers=headers, method="POST")

    text_parts = []
    blocks = {}  # index -> {type, name, id, json}
    usage = {"in": 0, "out": 0}

    with urllib.request.urlopen(req, timeout=120) as resp:
        for line in _iter_sse_lines(resp, cancel):
            if cancel.is_set():
                break
            line = line.strip()
            if not line or not line.startswith("data:"):
                continue
            try:
                ev = json.loads(line[5:].strip())
            except Exception:
                continue
            etype = ev.get("type")
            if etype == "message_start":
                u = (ev.get("message") or {}).get("usage") or {}
                usage["in"] = u.get("input_tokens", usage["in"])
                usage["out"] = u.get("output_tokens", usage["out"])
            elif etype == "message_delta":
                u = ev.get("usage") or {}
                if u.get("output_tokens") is not None:
                    usage["out"] = u["output_tokens"]
            if etype == "content_block_start":
                cb = ev.get("content_block", {})
                blocks[ev.get("index")] = {
                    "type": cb.get("type"),
                    "name": cb.get("name"),
                    "id": cb.get("id"),
                    "json": "",
                }
            elif etype == "content_block_delta":
                d = ev.get("delta", {})
                dt = d.get("type")
                if dt == "text_delta":
                    text_parts.append(d["text"])
                    on_delta(d["text"])
                elif dt == "thinking_delta":
                    on_reason(d.get("thinking", ""))
                elif dt == "input_json_delta":
                    b = blocks.get(ev.get("index"))
                    if b is not None:
                        b["json"] += d.get("partial_json", "")
            elif etype == "message_stop":
                break

    tool_calls = []
    for idx in sorted(blocks):
        b = blocks[idx]
        if b["type"] == "tool_use":
            tool_calls.append(
                {
                    "id": b["id"] or ("call_" + uuid.uuid4().hex[:8]),
                    "type": "function",
                    "function": {"name": b["name"], "arguments": b["json"] or "{}"},
                }
            )
    return "".join(text_parts), tool_calls, usage


def stream_ollama(provider, model, messages, on_delta, on_reason, cancel, think, exclude=None):
    # Ollama's native chat API — the only path that can actually toggle thinking
    # (the OpenAI-compat /v1 path ignores `think`). Streams newline-delimited JSON.
    base = (provider.get("endpoint") or "http://127.0.0.1:11434").rstrip("/")
    if base.endswith("/v1"):
        base = base[:-3]
    url = base + "/api/chat"
    body = {
        "model": model,
        "messages": messages,
        "stream": True,
        "think": bool(think),
        "tools": openai_tool_specs(exclude),
    }
    headers = {"Content-Type": "application/json"}
    _k = provider_key(provider)
    if _k:
        headers["Authorization"] = "Bearer " + _k
    req = urllib.request.Request(url, data=json.dumps(body).encode(), headers=headers, method="POST")

    text_parts = []
    tool_calls = []
    usage = {"in": 0, "out": 0}

    with urllib.request.urlopen(req, timeout=120) as resp:
        for line in _iter_sse_lines(resp, cancel):
            if cancel.is_set():
                break
            line = line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
            except Exception:
                continue
            if obj.get("prompt_eval_count") is not None:
                usage["in"] = obj["prompt_eval_count"]
            if obj.get("eval_count") is not None:
                usage["out"] = obj["eval_count"]
            msg = obj.get("message") or {}
            if msg.get("thinking"):
                on_reason(msg["thinking"])
            if msg.get("content"):
                text_parts.append(msg["content"])
                on_delta(msg["content"])
            for tc in msg.get("tool_calls") or []:
                fn = tc.get("function") or {}
                args = fn.get("arguments")
                if isinstance(args, (dict, list)):
                    args = json.dumps(args)
                tool_calls.append(
                    {
                        "id": tc.get("id") or ("call_" + uuid.uuid4().hex[:8]),
                        "type": "function",
                        "function": {"name": fn.get("name", ""), "arguments": args or "{}"},
                    }
                )
            if obj.get("done"):
                break
    return "".join(text_parts), tool_calls, usage


def stream_provider(provider, model, rows, on_delta, on_reason, cancel, think,
                    system=SYSTEM_PROMPT, exclude=None):
    """Returns (text, tool_calls, usage) where usage = {"in": prompt_tokens, "out": completion_tokens}.
    `exclude` is a set of tool names to withhold from the model this turn."""
    kind = provider.get("kind", "openai")
    if kind == "anthropic":
        return stream_anthropic(provider, model, to_anthropic_messages(rows, system),
                                on_delta, on_reason, cancel, think, system, exclude)
    if kind == "ollama":
        return stream_ollama(provider, model, to_ollama_messages(rows, system),
                             on_delta, on_reason, cancel, think, exclude)
    return stream_openai(provider, model, to_openai_messages(rows, system),
                         on_delta, on_reason, cancel, think, exclude)


# ---------------------------------------------------------------------------
#  Embeddings — used by the memory layer for semantic retrieval. Works against
#  an OpenAI-compatible /embeddings endpoint or Ollama's native /api/embed.
#  Returns a list of float vectors (one per input), or None on failure.
# ---------------------------------------------------------------------------
def embed(provider, model, texts):
    if not texts:
        return []
    kind = provider.get("kind", "openai")
    key = provider_key(provider)
    try:
        if kind == "ollama":
            base = (provider.get("endpoint") or "http://127.0.0.1:11434").rstrip("/")
            if base.endswith("/v1"):
                base = base[:-3]
            body = {"model": model, "input": texts}
            headers = {"Content-Type": "application/json"}
            if key:
                headers["Authorization"] = "Bearer " + key
            req = urllib.request.Request(base + "/api/embed", data=json.dumps(body).encode(),
                                         headers=headers, method="POST")
            with urllib.request.urlopen(req, timeout=60) as resp:
                data = json.loads(resp.read().decode())
            return data.get("embeddings")
        # OpenAI-compatible /embeddings
        base = _norm_base(provider.get("endpoint", "https://api.openai.com/v1"))
        body = {"model": model, "input": texts}
        headers = {"Content-Type": "application/json"}
        if key:
            headers["Authorization"] = "Bearer " + key
        req = urllib.request.Request(base + "/embeddings", data=json.dumps(body).encode(),
                                     headers=headers, method="POST")
        with urllib.request.urlopen(req, timeout=60) as resp:
            data = json.loads(resp.read().decode())
        return [d["embedding"] for d in data.get("data", [])]
    except Exception:
        return None


# ---------------------------------------------------------------------------
#  One-shot non-streaming completion — used by the memory layer's fact
#  extractor (a small utility call, not the user-visible chat stream).
#  Returns the assistant text, or None on failure.
# ---------------------------------------------------------------------------
def complete(provider, model, system, user, max_tokens=512):
    kind = provider.get("kind", "openai")
    key = provider_key(provider)
    try:
        if kind == "anthropic":
            base = _norm_base(provider.get("endpoint", "https://api.anthropic.com/v1"))
            body = {"model": model, "max_tokens": max_tokens, "system": system,
                    "messages": [{"role": "user", "content": user}]}
            headers = {"Content-Type": "application/json", "anthropic-version": "2023-06-01"}
            if key:
                headers["x-api-key"] = key
            req = urllib.request.Request(base + "/messages", data=json.dumps(body).encode(),
                                         headers=headers, method="POST")
            with urllib.request.urlopen(req, timeout=60) as resp:
                data = json.loads(resp.read().decode())
            parts = [b.get("text", "") for b in data.get("content", []) if b.get("type") == "text"]
            return "".join(parts)
        if kind == "ollama":
            base = (provider.get("endpoint") or "http://127.0.0.1:11434").rstrip("/")
            if base.endswith("/v1"):
                base = base[:-3]
            body = {"model": model, "stream": False,
                    "messages": [{"role": "system", "content": system},
                                 {"role": "user", "content": user}]}
            headers = {"Content-Type": "application/json"}
            if key:
                headers["Authorization"] = "Bearer " + key
            req = urllib.request.Request(base + "/api/chat", data=json.dumps(body).encode(),
                                         headers=headers, method="POST")
            with urllib.request.urlopen(req, timeout=60) as resp:
                data = json.loads(resp.read().decode())
            return (data.get("message") or {}).get("content", "")
        # OpenAI-compatible
        base = _norm_base(provider.get("endpoint", "https://api.openai.com/v1"))
        body = {"model": model, "messages": [{"role": "system", "content": system},
                                             {"role": "user", "content": user}]}
        headers = {"Content-Type": "application/json"}
        if key:
            headers["Authorization"] = "Bearer " + key
        req = urllib.request.Request(base + "/chat/completions", data=json.dumps(body).encode(),
                                     headers=headers, method="POST")
        with urllib.request.urlopen(req, timeout=60) as resp:
            data = json.loads(resp.read().decode())
        return data["choices"][0]["message"].get("content", "")
    except Exception:
        return None


# ---------------------------------------------------------------------------
#  Model listing / connectivity check
# ---------------------------------------------------------------------------
def fetch_models(provider):
    """Hit the provider's /models endpoint. Returns (sorted_ids, error_or_None).
    Doubles as a connectivity/auth check for testProvider."""
    kind = provider.get("kind", "openai")
    base = _norm_base(provider.get("endpoint", ""))
    items = []
    err = None
    key = provider_key(provider)
    try:
        if kind == "ollama":
            # native Ollama: list local models via /api/tags
            obase = (provider.get("endpoint") or "http://127.0.0.1:11434").rstrip("/")
            if obase.endswith("/v1"):
                obase = obase[:-3]
            req = urllib.request.Request(obase + "/api/tags")
            with urllib.request.urlopen(req, timeout=20) as resp:
                data = json.loads(resp.read().decode())
            items = [m.get("name") for m in data.get("models", []) if m.get("name")]
            return sorted(set(items)), None
        if kind == "anthropic":
            headers = {"anthropic-version": "2023-06-01"}
            if key:
                headers["x-api-key"] = key
            req = urllib.request.Request(base + "/models", headers=headers)
        else:
            headers = {}
            if key:
                headers["Authorization"] = "Bearer " + key
            req = urllib.request.Request(base + "/models", headers=headers)
        with urllib.request.urlopen(req, timeout=20) as resp:
            data = json.loads(resp.read().decode())
        items = [m.get("id") for m in data.get("data", []) if m.get("id")]
    except urllib.error.HTTPError as e:
        detail = ""
        try:
            detail = e.read().decode()[:200]
        except Exception:
            pass
        err = f"HTTP {e.code}: {detail or e.reason}"
    except Exception as e:
        err = str(e)
    return sorted(set(items)), err
