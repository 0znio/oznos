"""
store — the SQLite conversation database.

One connection per call (sqlite3 is happiest that way), guarded by a process-wide
lock since several worker threads touch it. Schema changes are additive via
best-effort ALTER TABLE migrations so old databases keep working.
"""

import json
import time
import sqlite3
import threading

from core import DB_PATH

_db_lock = threading.Lock()


def db():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn


def init_db():
    with _db_lock, db() as conn:
        conn.executescript(
            """
            CREATE TABLE IF NOT EXISTS conversations (
                id          INTEGER PRIMARY KEY AUTOINCREMENT,
                title       TEXT    NOT NULL DEFAULT 'New chat',
                provider    TEXT,
                model       TEXT,
                created_at  REAL    NOT NULL,
                updated_at  REAL    NOT NULL
            );
            CREATE TABLE IF NOT EXISTS messages (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                conversation_id INTEGER NOT NULL,
                role            TEXT    NOT NULL,   -- user | assistant | tool | system
                content         TEXT    NOT NULL DEFAULT '',
                tool_calls      TEXT,               -- JSON array (assistant requesting tools)
                tool_call_id    TEXT,               -- for role=tool: which call it answers
                name            TEXT,               -- for role=tool: tool name
                created_at      REAL    NOT NULL,
                FOREIGN KEY(conversation_id) REFERENCES conversations(id)
            );
            """
        )
        # messages migrations: reasoning text, stored tool args (header detail on
        # reopen), attachments (JSON array of {kind,path,name,mime} on user messages)
        for col in ("reasoning TEXT", "args TEXT", "attachments TEXT"):
            try:
                conn.execute("ALTER TABLE messages ADD COLUMN " + col)
            except Exception:
                pass
        # conversations migrations: a per-chat persona (label) + system-prompt override,
        # and cumulative token counters for the cost meter.
        for col in ("persona TEXT", "system_prompt TEXT",
                    "tokens_in INTEGER NOT NULL DEFAULT 0",
                    "tokens_out INTEGER NOT NULL DEFAULT 0"):
            try:
                conn.execute("ALTER TABLE conversations ADD COLUMN " + col)
            except Exception:
                pass
        # long-term memory (memstate): extracted facts with optional embedding vectors.
        conn.executescript(
            """
            CREATE TABLE IF NOT EXISTS memories (
                id          INTEGER PRIMARY KEY AUTOINCREMENT,
                text        TEXT    NOT NULL,
                embedding   TEXT,              -- JSON array of floats, or NULL (lexical only)
                source_cid  INTEGER,           -- conversation it was learned from
                created_at  REAL    NOT NULL,
                updated_at  REAL    NOT NULL
            );
            """
        )


def create_conversation(provider=None, model=None, title="New chat") -> int:
    now = time.time()
    with _db_lock, db() as conn:
        cur = conn.execute(
            "INSERT INTO conversations(title, provider, model, created_at, updated_at) "
            "VALUES(?,?,?,?,?)",
            (title, provider, model, now, now),
        )
        return cur.lastrowid


def touch_conversation(cid: int, provider=None, model=None):
    with _db_lock, db() as conn:
        conn.execute(
            "UPDATE conversations SET updated_at=?, "
            "provider=COALESCE(?,provider), model=COALESCE(?,model) WHERE id=?",
            (time.time(), provider, model, cid),
        )


def set_title(cid: int, title: str):
    with _db_lock, db() as conn:
        conn.execute("UPDATE conversations SET title=? WHERE id=?", (title, cid))


def delete_conversation(cid: int):
    with _db_lock, db() as conn:
        conn.execute("DELETE FROM messages WHERE conversation_id=?", (cid,))
        conn.execute("DELETE FROM conversations WHERE id=?", (cid,))


def add_message(cid, role, content="", tool_calls=None, tool_call_id=None, name=None,
                args=None, attachments=None) -> int:
    with _db_lock, db() as conn:
        cur = conn.execute(
            "INSERT INTO messages(conversation_id, role, content, tool_calls, "
            "tool_call_id, name, args, attachments, created_at) VALUES(?,?,?,?,?,?,?,?,?)",
            (
                cid,
                role,
                content,
                json.dumps(tool_calls) if tool_calls is not None else None,
                tool_call_id,
                name,
                args,
                json.dumps(attachments) if attachments else None,
                time.time(),
            ),
        )
        return cur.lastrowid


def update_message(mid, content=None, tool_calls=None, reasoning=None):
    sets, vals = [], []
    if content is not None:
        sets.append("content=?")
        vals.append(content)
    if tool_calls is not None:
        sets.append("tool_calls=?")
        vals.append(json.dumps(tool_calls))
    if reasoning is not None:
        sets.append("reasoning=?")
        vals.append(reasoning)
    if not sets:
        return
    vals.append(mid)
    with _db_lock, db() as conn:
        conn.execute(f"UPDATE messages SET {', '.join(sets)} WHERE id=?", vals)


def get_conversations() -> list:
    with _db_lock, db() as conn:
        rows = conn.execute(
            "SELECT id, title, provider, model, persona, system_prompt, "
            "tokens_in, tokens_out, created_at, updated_at "
            "FROM conversations ORDER BY updated_at DESC"
        ).fetchall()
        return [dict(r) for r in rows]


def get_conversation(cid: int):
    with _db_lock, db() as conn:
        r = conn.execute(
            "SELECT id, title, provider, model, persona, system_prompt, "
            "tokens_in, tokens_out, created_at, updated_at "
            "FROM conversations WHERE id=?", (cid,)
        ).fetchone()
        return dict(r) if r else None


def set_persona(cid: int, persona: str, system_prompt: str):
    with _db_lock, db() as conn:
        conn.execute("UPDATE conversations SET persona=?, system_prompt=? WHERE id=?",
                     (persona, system_prompt, cid))


def add_tokens(cid: int, tin: int, tout: int):
    with _db_lock, db() as conn:
        conn.execute("UPDATE conversations SET tokens_in=tokens_in+?, tokens_out=tokens_out+? WHERE id=?",
                     (int(tin or 0), int(tout or 0), cid))


def get_messages(cid: int) -> list:
    with _db_lock, db() as conn:
        rows = conn.execute(
            "SELECT id, role, content, tool_calls, tool_call_id, name, reasoning, args, "
            "attachments, created_at "
            "FROM messages WHERE conversation_id=? ORDER BY id ASC",
            (cid,),
        ).fetchall()
        out = []
        for r in rows:
            d = dict(r)
            if d.get("tool_calls"):
                try:
                    d["tool_calls"] = json.loads(d["tool_calls"])
                except Exception:
                    d["tool_calls"] = None
            if d.get("attachments"):
                try:
                    d["attachments"] = json.loads(d["attachments"])
                except Exception:
                    d["attachments"] = None
            out.append(d)
        return out


# ---------------------------------------------------------------------------
#  Long-term memory store (memstate)
# ---------------------------------------------------------------------------
def add_memory(text: str, embedding=None, source_cid=None) -> int:
    now = time.time()
    with _db_lock, db() as conn:
        cur = conn.execute(
            "INSERT INTO memories(text, embedding, source_cid, created_at, updated_at) "
            "VALUES(?,?,?,?,?)",
            (text, json.dumps(embedding) if embedding is not None else None, source_cid, now, now),
        )
        return cur.lastrowid


def update_memory(mid: int, text=None, embedding=None):
    sets, vals = [], []
    if text is not None:
        sets.append("text=?"); vals.append(text)
    if embedding is not None:
        sets.append("embedding=?"); vals.append(json.dumps(embedding))
    if not sets:
        return
    sets.append("updated_at=?"); vals.append(time.time())
    vals.append(mid)
    with _db_lock, db() as conn:
        conn.execute(f"UPDATE memories SET {', '.join(sets)} WHERE id=?", vals)


def delete_memory(mid: int):
    with _db_lock, db() as conn:
        conn.execute("DELETE FROM memories WHERE id=?", (mid,))


def clear_memories():
    with _db_lock, db() as conn:
        conn.execute("DELETE FROM memories")


def get_memories(with_embeddings=False) -> list:
    cols = "id, text, source_cid, created_at, updated_at"
    if with_embeddings:
        cols += ", embedding"
    with _db_lock, db() as conn:
        rows = conn.execute(f"SELECT {cols} FROM memories ORDER BY updated_at DESC").fetchall()
        out = []
        for r in rows:
            d = dict(r)
            if "embedding" in d and d["embedding"]:
                try:
                    d["embedding"] = json.loads(d["embedding"])
                except Exception:
                    d["embedding"] = None
            out.append(d)
        return out
