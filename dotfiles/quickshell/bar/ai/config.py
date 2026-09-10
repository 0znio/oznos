"""
config — live access to the bar's settings.json.

Provider list, Tavily key, auto-mode etc. are read fresh on each call so the
backend always reflects what the Settings app last wrote, without a restart.
"""

import json

from core import SETTINGS_PATH


def load_settings() -> dict:
    try:
        with open(SETTINGS_PATH, "r") as f:
            return json.load(f)
    except Exception:
        return {}


def get_providers() -> list:
    s = load_settings()
    return s.get("aiProviders", []) or []


def find_provider(name: str):
    for p in get_providers():
        if p.get("name") == name:
            return p
    # fall back to the first configured provider
    ps = get_providers()
    return ps[0] if ps else None
