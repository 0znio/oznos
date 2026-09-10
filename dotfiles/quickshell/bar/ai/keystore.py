"""
secrets — the encrypted API-key store.

API keys live in secrets.gpg (AES-256, symmetric), unlocked with a user
passphrase once per session and held in memory only. settings.json keeps
provider metadata (name/kind/endpoint/model) but NO keys. Portable: copy
secrets.gpg + know the passphrase → works on any machine with gpg.
"""

import os
import json
import subprocess
import threading

from core import SECRETS_PATH
from config import load_settings

_secrets = None          # decrypted dict when unlocked: {"providers": {name:key}, "tavily": key}
_passphrase = None       # held in memory this session, to re-encrypt on change
_secrets_lock = threading.RLock()


def secrets_exists() -> bool:
    return os.path.exists(SECRETS_PATH)


def _gpg_decrypt(passphrase: str) -> dict:
    p = subprocess.run(
        ["gpg", "--batch", "--yes", "--pinentry-mode", "loopback",
         "--passphrase-fd", "0", "-d", SECRETS_PATH],
        input=passphrase.encode(), capture_output=True,
    )
    if p.returncode != 0:
        raise ValueError("decrypt failed")
    return json.loads(p.stdout.decode() or "{}")


def _gpg_encrypt(data: dict, passphrase: str):
    payload = json.dumps(data).encode()
    r, wfd = os.pipe()
    os.write(wfd, passphrase.encode())
    os.close(wfd)
    tmp = SECRETS_PATH + ".tmp"
    try:
        p = subprocess.run(
            ["gpg", "--batch", "--yes", "--pinentry-mode", "loopback",
             "--passphrase-fd", str(r), "-c", "--cipher-algo", "AES256", "-o", tmp],
            input=payload, capture_output=True, pass_fds=(r,),
        )
    finally:
        os.close(r)
    if p.returncode != 0:
        raise RuntimeError("gpg encrypt failed: " + p.stderr.decode()[:200])
    os.replace(tmp, SECRETS_PATH)
    os.chmod(SECRETS_PATH, 0o600)


def _normalize(d: dict) -> dict:
    """Ensure the {providers, search} shape and fold a legacy top-level
    "tavily" string into search["tavily"] (stores from before multi-provider)."""
    d.setdefault("providers", {})
    d.setdefault("search", {})
    legacy = d.pop("tavily", None)
    if isinstance(legacy, str) and legacy and "tavily" not in d["search"]:
        d["search"]["tavily"] = legacy
    return d


def unlock_secrets(passphrase: str):
    global _secrets, _passphrase
    data = _gpg_decrypt(passphrase)            # raises on wrong passphrase
    with _secrets_lock:
        _secrets = _normalize(data if isinstance(data, dict) else {})
        _passphrase = passphrase


def lock_secrets():
    global _secrets, _passphrase
    with _secrets_lock:
        _secrets = None
        _passphrase = None


def reset_store():
    """Delete the encrypted store entirely (recovery for a forgotten passphrase)."""
    global _secrets, _passphrase
    try:
        if os.path.exists(SECRETS_PATH):
            os.remove(SECRETS_PATH)
    finally:
        _secrets = None
        _passphrase = None


def change_passphrase(new_passphrase: str) -> bool:
    """Re-encrypt the (already unlocked) store under a new passphrase."""
    global _passphrase
    with _secrets_lock:
        if _secrets is None:
            return False
        _passphrase = new_passphrase
        _gpg_encrypt(_secrets, _passphrase)
    return True


def create_store(passphrase: str, migrate: bool = True) -> list:
    """Create the encrypted store, importing any existing plaintext keys from
    settings.json. Returns the list of imported names (so the UI can clear them)."""
    global _secrets, _passphrase
    if secrets_exists():
        # never silently clobber an existing store
        raise RuntimeError("a secret store already exists")
    data = {"providers": {}, "search": {}}
    migrated = []
    if migrate:
        s = load_settings()
        for p in s.get("aiProviders", []) or []:
            if p.get("apiKey"):
                data["providers"][p["name"]] = p["apiKey"]
                migrated.append(p["name"])
        # plaintext per-provider search keys + the legacy single Tavily key
        for pid, k in (s.get("aiSearchKeys") or {}).items():
            if k:
                data["search"][pid] = k
                migrated.append("search:" + pid)
        if s.get("aiTavilyKey") and "tavily" not in data["search"]:
            data["search"]["tavily"] = s["aiTavilyKey"]
            migrated.append("search:tavily")
    with _secrets_lock:
        _secrets = data
        _passphrase = passphrase
        _gpg_encrypt(_secrets, _passphrase)
    return migrated


# scope "search" → keyed by search-provider id; "tavily" is a legacy alias for
# search:tavily; anything else → an LLM provider key.
def _bucket_key(scope: str, name: str):
    if scope == "search":
        return "search", name
    if scope == "tavily":
        return "search", "tavily"
    return "providers", name


def set_secret(scope: str, name: str, value: str) -> bool:
    with _secrets_lock:
        if _secrets is None:
            return False
        bucket, key = _bucket_key(scope, name)
        _secrets.setdefault(bucket, {})[key] = value
        _gpg_encrypt(_secrets, _passphrase)
    return True


def remove_secret(scope: str, name: str):
    with _secrets_lock:
        if _secrets is None:
            return
        bucket, key = _bucket_key(scope, name)
        _secrets.get(bucket, {}).pop(key, None)
        _gpg_encrypt(_secrets, _passphrase)


def get_secret(scope: str, name: str):
    with _secrets_lock:
        if _secrets is None:
            return None
        bucket, key = _bucket_key(scope, name)
        return _secrets.get(bucket, {}).get(key)


def secrets_status() -> dict:
    with _secrets_lock:
        unlocked = _secrets is not None
        provs = sorted((_secrets.get("providers") or {}).keys()) if unlocked else []
        search = sorted(k for k, v in (_secrets.get("search") or {}).items() if v) if unlocked else []
    return {"type": "secretsStatus", "exists": secrets_exists(),
            "unlocked": unlocked, "keyed": provs,
            "searchKeyed": search, "tavily": "tavily" in search}


def provider_key(provider: dict) -> str:
    # an inline key (e.g. testProvider with a freshly-typed key) wins; otherwise
    # use the unlocked store; finally fall back to a plaintext settings key (pre-migration)
    if provider.get("apiKey"):
        return provider["apiKey"]
    k = get_secret("provider", provider.get("name"))
    return k or ""


def search_key(provider_id: str) -> str:
    """Key for a web-search provider: the unlocked encrypted store first, then a
    plaintext fallback (aiSearchKeys[provider], or the legacy aiTavilyKey)."""
    k = get_secret("search", provider_id)
    if k:
        return k.strip()
    s = load_settings()
    plain = (s.get("aiSearchKeys") or {}).get(provider_id)
    if plain:
        return plain.strip()
    if provider_id == "tavily":
        return (s.get("aiTavilyKey") or "").strip()   # legacy plaintext
    return ""


def tavily_key() -> str:      # kept for any older callers
    return search_key("tavily")
