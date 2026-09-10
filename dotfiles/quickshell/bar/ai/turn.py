"""
turn — one user turn of the agent loop (runs on a worker thread).

Streams an assistant reply, then if the model requested tools: gates exec-kind
tools behind manual/auto confirmation, runs them, feeds results back, and loops
until the model answers without tools (or a round cap is hit). Also owns the
per-conversation cancel flags and the pending-confirmation registry.
"""

import os
import json
import threading
import urllib.error

from core import emit, SYSTEM_PROMPT
from store import (
    add_message, update_message, get_messages, touch_conversation,
    get_conversation, add_tokens,
)
from providers import stream_provider
from config import load_settings
from tools import TOOLS
import memory


def _excluded_tools():
    """Tools withheld from the model this turn, per live settings (web-search toggle)."""
    ex = set()
    if load_settings().get("aiWebSearch", True) is False:
        ex.add("web_search")
    return ex


def _maybe_attach_image(cid, result):
    """A tool may surface an image to the model via an "_attach_image" path in its
    JSON result (e.g. the screenshot tool). Inject it as an image-bearing user
    message so the next round's vision model can actually see it — this is the one
    path that works uniformly across OpenAI / Anthropic / Ollama."""
    try:
        data = json.loads(result)
    except Exception:
        return
    if not isinstance(data, dict):
        return
    path = data.get("_attach_image")
    if not path:
        return
    att = [{"kind": "image", "path": path,
            "name": os.path.basename(path), "mime": "image/png"}]
    note = data.get("note") or "(image for analysis)"
    mid = add_message(cid, "user", note, attachments=att)
    emit({"type": "userMessage", "conversationId": cid, "id": mid,
          "text": note, "attachments": att})

MAX_TOOL_ROUNDS = 8


def _extract_memory_safe(cid, user_text, assistant_text, provider_name):
    try:
        memory.extract_and_store(cid, user_text, assistant_text, provider_name)
        emit({"type": "memoryUpdated"})
    except Exception:
        pass

# ---------------------------------------------------------------------------
#  Per-conversation control: cancel flags + pending tool confirmations
# ---------------------------------------------------------------------------
_cancel = {}            # cid -> threading.Event
_pending = {}           # callId -> {"event": Event, "approved": bool}
_pending_lock = threading.Lock()


def cancel_event(cid) -> threading.Event:
    ev = _cancel.get(cid)
    if ev is None:
        ev = threading.Event()
        _cancel[cid] = ev
    return ev


def cancel_conversation(cid):
    if cid in _cancel:
        _cancel[cid].set()


def resolve_confirm(call_id, approved):
    with _pending_lock:
        rec = _pending.get(call_id)
        if rec:
            rec["approved"] = bool(approved)
            rec["event"].set()


def wait_confirm(call_id, cancel):
    ev = threading.Event()
    with _pending_lock:
        _pending[call_id] = {"event": ev, "approved": False}
    # wait, but stay responsive to cancellation
    while not ev.wait(timeout=0.25):
        if cancel.is_set():
            with _pending_lock:
                _pending.pop(call_id, None)
            return None
    with _pending_lock:
        rec = _pending.pop(call_id, None)
    return bool(rec and rec["approved"])


def _build_system(cid, provider_name):
    """Compose this turn's system prompt: persona override (or default) + any
    relevant remembered facts retrieved for the latest user message."""
    convo = get_conversation(cid) or {}
    base = (convo.get("system_prompt") or "").strip() or SYSTEM_PROMPT
    # latest user message drives memory retrieval
    last_user = ""
    for r in reversed(get_messages(cid)):
        if r["role"] == "user":
            last_user = r.get("content") or ""
            break
    try:
        block = memory.memory_block(last_user, provider_name)
    except Exception:
        block = ""
    return base + block


def run_turn(cid, provider, model, auto, think=False):
    cancel = cancel_event(cid)
    cancel.clear()

    system = _build_system(cid, provider.get("name"))
    exclude = _excluded_tools()
    # remember the user message that opened this turn (for post-turn memory extraction)
    opening_user = ""
    for r in reversed(get_messages(cid)):
        if r["role"] == "user":
            opening_user = r.get("content") or ""
            break

    for _round in range(MAX_TOOL_ROUNDS):
        if cancel.is_set():
            emit({"type": "assistantEnd", "conversationId": cid, "canceled": True})
            return

        rows = get_messages(cid)
        msg_id = add_message(cid, "assistant", "")
        emit({"type": "assistantStart", "conversationId": cid, "id": msg_id})

        acc = {"text": "", "reason": ""}

        def on_delta(chunk):
            acc["text"] += chunk
            emit({"type": "delta", "conversationId": cid, "id": msg_id, "text": chunk})

        def on_reason(chunk):
            acc["reason"] += chunk
            emit({"type": "reasoning", "conversationId": cid, "id": msg_id, "text": chunk})

        try:
            text, tool_calls, usage = stream_provider(
                provider, model, rows, on_delta, on_reason, cancel, think, system, exclude)
        except urllib.error.HTTPError as e:
            detail = ""
            try:
                detail = e.read().decode()[:500]
            except Exception:
                pass
            update_message(msg_id, content=acc["text"], reasoning=acc["reason"] or None)
            emit(
                {
                    "type": "error",
                    "conversationId": cid,
                    "id": msg_id,
                    "message": f"HTTP {e.code}: {detail or e.reason}",
                }
            )
            return
        except Exception as e:
            update_message(msg_id, content=acc["text"], reasoning=acc["reason"] or None)
            emit({"type": "error", "conversationId": cid, "id": msg_id, "message": str(e)})
            return

        if cancel.is_set():
            update_message(msg_id, content=text, reasoning=acc["reason"] or None)
            emit({"type": "assistantEnd", "conversationId": cid, "id": msg_id, "canceled": True})
            return

        update_message(msg_id, content=text, tool_calls=tool_calls or None, reasoning=acc["reason"] or None)

        # accumulate + report token usage for this round (cost meter)
        if usage and (usage.get("in") or usage.get("out")):
            add_tokens(cid, usage.get("in", 0), usage.get("out", 0))
            convo = get_conversation(cid) or {}
            emit({"type": "usage", "conversationId": cid,
                  "in": usage.get("in", 0), "out": usage.get("out", 0),
                  "totalIn": convo.get("tokens_in", 0), "totalOut": convo.get("tokens_out", 0)})

        if not tool_calls:
            emit({"type": "assistantEnd", "conversationId": cid, "id": msg_id, "text": text})
            touch_conversation(cid, provider.get("name"), model)
            # learn durable facts from this exchange (best-effort, off the chat path)
            if opening_user:
                threading.Thread(
                    target=_extract_memory_safe,
                    args=(cid, opening_user, text, provider.get("name")),
                    daemon=True,
                ).start()
            return

        # Execute each requested tool, gating exec-kind tools in manual mode.
        for tc in tool_calls:
            fn = tc["function"]
            name = fn["name"]
            try:
                targs = json.loads(fn.get("arguments") or "{}")
            except Exception:
                targs = {}
            spec = TOOLS.get(name)
            if spec is None:
                result = f"ERROR: unknown tool {name}"
                add_message(cid, "tool", result, tool_call_id=tc["id"], name=name, args=json.dumps(targs))
                emit(
                    {
                        "type": "toolResult",
                        "conversationId": cid,
                        "callId": tc["id"],
                        "name": name,
                        "ok": False,
                        "result": result,
                    }
                )
                continue

            needs_confirm = (spec["kind"] == "exec") and not auto
            emit(
                {
                    "type": "toolCall",
                    "conversationId": cid,
                    "callId": tc["id"],
                    "name": name,
                    "args": targs,
                    "kind": spec["kind"],
                    "needsConfirm": needs_confirm,
                }
            )

            if needs_confirm:
                approved = wait_confirm(tc["id"], cancel)
                if approved is None:  # canceled
                    result = "ERROR: canceled by user"
                    add_message(cid, "tool", result, tool_call_id=tc["id"], name=name, args=json.dumps(targs))
                    emit({"type": "assistantEnd", "conversationId": cid, "canceled": True})
                    return
                if not approved:
                    result = "The user denied permission to run this tool."
                    add_message(cid, "tool", result, tool_call_id=tc["id"], name=name, args=json.dumps(targs))
                    emit(
                        {
                            "type": "toolResult",
                            "conversationId": cid,
                            "callId": tc["id"],
                            "name": name,
                            "ok": False,
                            "result": result,
                            "denied": True,
                        }
                    )
                    continue

            try:
                result = spec["handler"](targs)
                ok = not str(result).startswith("ERROR")
            except Exception as e:
                result = f"ERROR: {e}"
                ok = False
            add_message(cid, "tool", result, tool_call_id=tc["id"], name=name, args=json.dumps(targs))
            emit(
                {
                    "type": "toolResult",
                    "conversationId": cid,
                    "callId": tc["id"],
                    "name": name,
                    "ok": ok,
                    "result": result[:20000],
                }
            )
            if ok:
                _maybe_attach_image(cid, result)
        # loop back: model now sees the tool results

    emit(
        {
            "type": "error",
            "conversationId": cid,
            "message": f"Stopped after {MAX_TOOL_ROUNDS} tool rounds.",
        }
    )
