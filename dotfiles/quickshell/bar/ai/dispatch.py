"""
dispatch — the command router + main loop.

The main thread reads one JSON command per line on stdin and routes it; sends
run on worker threads so streaming never blocks the reader. This is the only
module that needs to know about every other one.
"""

import sys
import json
import threading

import tools
from core import emit
from store import (
    init_db, get_conversations, get_messages, create_conversation,
    delete_conversation, set_title, add_message, touch_conversation,
    set_persona, get_conversation,
    add_memory, update_memory, delete_memory, clear_memories, get_memories,
)
from config import find_provider
from providers import fetch_models
from turn import run_turn, cancel_conversation, resolve_confirm
import keystore as secretstore


def handle_send(msg):
    cid = msg.get("conversationId")
    text = msg.get("text", "")
    provider_name = msg.get("provider")
    model = msg.get("model")
    auto = bool(msg.get("auto", False))
    think = bool(msg.get("think", False))
    attachments = msg.get("attachments") or None
    persona = msg.get("persona")          # {label, prompt} or None
    provider = find_provider(provider_name)
    if provider is None:
        emit({"type": "error", "conversationId": cid, "message": "No AI provider configured. Add one in Settings → AI."})
        return
    if not model:
        model = provider.get("model")
    if not model:
        emit({"type": "error", "conversationId": cid, "message": "No model selected."})
        return

    if not cid:
        cid = create_conversation(provider.get("name"), model, title=text[:48] or "New chat")
        emit({"type": "conversationCreated", "id": cid, "title": text[:48] or "New chat"})
        emit({"type": "title", "conversationId": cid, "title": text[:48] or "New chat"})
        # a persona chosen for a brand-new chat applies to it
        if persona:
            set_persona(cid, persona.get("label", ""), persona.get("prompt", ""))
    else:
        # set a title from the first user message if still default
        msgs = get_messages(cid)
        if not msgs:
            t = text[:48] or "New chat"
            set_title(cid, t)
            emit({"type": "title", "conversationId": cid, "title": t})

    uid = add_message(cid, "user", text, attachments=attachments)
    emit({"type": "userMessage", "conversationId": cid, "id": uid, "text": text,
          "attachments": attachments or []})
    touch_conversation(cid, provider.get("name"), model)

    t = threading.Thread(target=run_turn, args=(cid, provider, model, auto, think), daemon=True)
    t.start()


def list_models(msg):
    provider = find_provider(msg.get("provider"))
    if provider is None:
        emit({"type": "models", "provider": msg.get("provider"), "items": [], "error": "no provider"})
        return
    items, err = fetch_models(provider)
    emit({"type": "models", "provider": provider.get("name"), "items": items, "error": err})


def test_provider(msg):
    """Validate a provider's endpoint+key and return its available models. The
    provider may be passed inline (providerObj) so unsaved edits can be tested."""
    p = msg.get("providerObj") or find_provider(msg.get("provider"))
    name = msg.get("provider") or (p.get("name") if p else "")
    if not p or not (p.get("endpoint") or "").strip():
        emit({"type": "providerTest", "provider": name, "ok": False,
              "models": [], "error": "Set an endpoint first."})
        return
    items, err = fetch_models(p)
    emit({"type": "providerTest", "provider": name, "ok": err is None,
          "models": items, "error": err})


def _add_memory_worker(text):
    import memory as mem
    cfg = mem.mem_config()
    vec = None
    if cfg["embedModel"]:
        try:
            vec = mem._embed_one(cfg, text)
        except Exception:
            vec = None
    add_memory(text, embedding=vec)
    emit({"type": "memories", "items": get_memories()})


def _test_memory_worker():
    """Probe the configured extraction + embedding models so the Memory tab can
    show a green/red status without spending much."""
    import memory as mem
    cfg = mem.mem_config()
    res = {"type": "memoryTest", "extractOk": None, "embedOk": None, "error": ""}
    # embedding probe
    if cfg["embedModel"]:
        try:
            v = mem._embed_one(cfg, "connectivity probe")
            res["embedOk"] = bool(v) and len(v) > 0
            res["embedDim"] = len(v) if v else 0
        except Exception as e:
            res["embedOk"] = False
            res["error"] = str(e)
    # extraction probe
    if cfg["extractModel"]:
        from providers import complete
        prov = mem._provider(cfg["extractProv"])
        try:
            out = complete(prov, cfg["extractModel"], "Reply with the single word OK.", "ping", max_tokens=10)
            res["extractOk"] = bool(out)
        except Exception as e:
            res["extractOk"] = False
            res["error"] = res["error"] or str(e)
    emit(res)


def dispatch(msg):
    cmd = msg.get("cmd")
    if cmd == "ping":
        emit({"type": "pong"})
    elif cmd == "listConversations":
        emit({"type": "conversations", "items": get_conversations()})
    elif cmd == "openConversation":
        cid = msg.get("id")
        emit({"type": "messages", "conversationId": cid, "items": get_messages(cid)})
    elif cmd == "newConversation":
        cid = create_conversation()
        emit({"type": "conversationCreated", "id": cid, "title": "New chat"})
    elif cmd == "deleteConversation":
        delete_conversation(msg.get("id"))
        emit({"type": "conversationDeleted", "id": msg.get("id")})
        emit({"type": "conversations", "items": get_conversations()})
    elif cmd == "renameConversation":
        set_title(msg.get("id"), msg.get("title", "New chat"))
        emit({"type": "title", "conversationId": msg.get("id"), "title": msg.get("title", "")})
    elif cmd == "send":
        handle_send(msg)
    elif cmd == "setPersona":
        p = msg.get("persona") or {}
        set_persona(msg.get("id"), p.get("label", ""), p.get("prompt", ""))
    elif cmd == "listMemories":
        emit({"type": "memories", "items": get_memories()})
    elif cmd == "addMemory":
        threading.Thread(target=_add_memory_worker, args=(msg.get("text", ""),), daemon=True).start()
    elif cmd == "deleteMemory":
        delete_memory(msg.get("id"))
        emit({"type": "memories", "items": get_memories()})
    elif cmd == "clearMemories":
        clear_memories()
        emit({"type": "memories", "items": get_memories()})
    elif cmd == "testMemory":
        threading.Thread(target=_test_memory_worker, daemon=True).start()
    elif cmd == "confirmTool":
        resolve_confirm(msg.get("callId"), msg.get("approved"))
    elif cmd == "cancel":
        cancel_conversation(msg.get("conversationId"))
    elif cmd == "listModels":
        threading.Thread(target=list_models, args=(msg,), daemon=True).start()
    elif cmd == "testProvider":
        threading.Thread(target=test_provider, args=(msg,), daemon=True).start()
    elif cmd == "secretsStatus":
        emit(secretstore.secrets_status())
    elif cmd == "unlock":
        try:
            secretstore.unlock_secrets(msg.get("passphrase", ""))
            emit(secretstore.secrets_status())
        except Exception:
            emit({"type": "secretsStatus", "exists": True, "unlocked": False,
                  "keyed": [], "tavily": False, "error": "Incorrect passphrase"})
    elif cmd == "createStore":
        try:
            migrated = secretstore.create_store(msg.get("passphrase", ""), migrate=msg.get("migrate", True))
            emit({"type": "secretsCreated", "migrated": migrated})
            emit(secretstore.secrets_status())
        except Exception as e:
            emit({"type": "error", "message": "Could not encrypt keys: " + str(e)})
    elif cmd == "setSecret":
        ok = secretstore.set_secret(msg.get("scope", "provider"), msg.get("name", ""), msg.get("value", ""))
        emit(secretstore.secrets_status() if ok else {"type": "error", "message": "Unlock first to save keys."})
    elif cmd == "getSecret":
        # reveal a stored key (only returns a value while the store is unlocked)
        scope, name = msg.get("scope", "provider"), msg.get("name", "")
        emit({"type": "secretValue", "scope": scope, "name": name,
              "value": secretstore.get_secret(scope, name) or ""})
    elif cmd == "removeSecret":
        secretstore.remove_secret(msg.get("scope", "provider"), msg.get("name", ""))
        emit(secretstore.secrets_status())
    elif cmd == "lock":
        secretstore.lock_secrets()
        emit(secretstore.secrets_status())
    elif cmd == "resetStore":
        secretstore.reset_store()
        emit(secretstore.secrets_status())
    elif cmd == "changePassphrase":
        ok = secretstore.change_passphrase(msg.get("passphrase", ""))
        emit(secretstore.secrets_status() if ok else {"type": "error", "message": "Unlock first to change the passphrase."})
    else:
        emit({"type": "error", "message": f"unknown command {cmd}"})


def main():
    init_db()
    tools.load_all()          # discover + register every tool module
    emit({"type": "ready"})
    emit(secretstore.secrets_status())
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except Exception as e:
            emit({"type": "error", "message": f"bad json: {e}"})
            continue
        try:
            dispatch(msg)
        except Exception as e:
            emit({"type": "error", "message": f"dispatch error: {e}"})
