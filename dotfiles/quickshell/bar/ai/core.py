"""
core — shared primitives for the AI backend.

Holds the things every other module needs: filesystem paths, the JSON-event
emitter (stdout) + diagnostic logger (stderr), small helpers, and the system
prompt. Importing this module also applies the IPv4-first DNS patch and ensures
the data directory exists, so it should be imported before anything that opens a
socket or touches the store.
"""

import os
import sys
import json
import socket
import threading

# ---------------------------------------------------------------------------
#  IPv4-first DNS. Some networks advertise an IPv6 address for api hosts (e.g.
#  api.anthropic.com) but have no working IPv6 route — Python then tries IPv6
#  first and blocks on connect() for the FULL socket timeout (~120s) before
#  falling back to IPv4. Reordering getaddrinfo so IPv4 comes first makes the
#  connection use the reachable address immediately, while still falling back to
#  IPv6 if IPv4 ever fails. (This was the cause of multi-minute "hangs".)
# ---------------------------------------------------------------------------
_orig_getaddrinfo = socket.getaddrinfo


def _ipv4_first_getaddrinfo(*args, **kwargs):
    res = _orig_getaddrinfo(*args, **kwargs)
    return sorted(res, key=lambda r: 0 if r[0] == socket.AF_INET else 1)


socket.getaddrinfo = _ipv4_first_getaddrinfo

# ---------------------------------------------------------------------------
#  Paths
# ---------------------------------------------------------------------------
HOME = os.path.expanduser("~")
SETTINGS_PATH = os.path.join(HOME, ".config/quickshell/bar/settings.json")
DATA_DIR = os.path.join(HOME, ".local/share/quickshell-ai")
DB_PATH = os.path.join(DATA_DIR, "chat.db")
SECRETS_PATH = os.path.join(DATA_DIR, "secrets.gpg")

os.makedirs(DATA_DIR, exist_ok=True)

# Ephemeral scratch — screenshots, python_eval temp files, etc. Lives under
# XDG_RUNTIME_DIR (tmpfs), so the OS clears it on logout/reboot: "gone when the
# computer closes" unless the user explicitly saves something elsewhere.
SCRATCH_DIR = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "quickshell-ai")
os.makedirs(SCRATCH_DIR, exist_ok=True)

# ---------------------------------------------------------------------------
#  stdout — every event is one JSON line, writes serialized across threads
# ---------------------------------------------------------------------------
_out_lock = threading.Lock()


def emit(event: dict):
    line = json.dumps(event, ensure_ascii=False)
    with _out_lock:
        sys.stdout.write(line + "\n")
        sys.stdout.flush()


def log(*a):
    # diagnostics go to stderr so they never corrupt the JSON event stream
    print("[agent]", *a, file=sys.stderr, flush=True)


def safe_path(p: str) -> str:
    return os.path.abspath(os.path.expanduser(p))


# Largest image we'll base64-inline into a request (vision APIs reject very large
# payloads; ~6 MB of raw bytes is comfortably under the common ~20 MB encoded caps).
MAX_IMAGE_BYTES = 6 * 1024 * 1024


def read_attachment(att: dict):
    """Load a message attachment off disk for sending.

    Returns one of:
      ("image", media_type, base64_data)  for kind="image"
      ("text",  name,       text)         for kind="text"
      None                                if it can't be read / too big.
    """
    import base64
    import mimetypes

    path = safe_path(att.get("path", ""))
    kind = att.get("kind", "image")
    try:
        if kind == "image":
            if os.path.getsize(path) > MAX_IMAGE_BYTES:
                return None
            with open(path, "rb") as f:
                raw = f.read()
            mime = att.get("mime") or mimetypes.guess_type(path)[0] or "image/png"
            return ("image", mime, base64.b64encode(raw).decode())
        else:
            with open(path, "r", errors="replace") as f:
                return ("text", att.get("name") or os.path.basename(path), f.read(60000))
    except Exception:
        return None


# ---------------------------------------------------------------------------
#  System prompt
# ---------------------------------------------------------------------------
SYSTEM_PROMPT = (
    "You are a helpful AI assistant embedded in a Hyprland/Linux desktop (a Quickshell "
    "bar). You can use tools to read files, list directories, search the web, run shell "
    "commands, write files, and take a screenshot to see what's on the user's screen. "
    "Users can also attach images or files to their messages. "
    "Answer from your own knowledge by default — do NOT use the web_search tool for things "
    "you already know, for general explanations, coding help, or reasoning. Only search the "
    "web when the question genuinely needs current/real-time information (recent events, "
    "prices, today's data, fast-moving facts), when you are unsure and your knowledge may be "
    "outdated or insufficient, or when the user explicitly asks you to search. "
    "Prefer reading/inspecting before changing anything. When you run a command or write a "
    "file, briefly explain what and why. Format answers in GitHub-flavored Markdown."
)
