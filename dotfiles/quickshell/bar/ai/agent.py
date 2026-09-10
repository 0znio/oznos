#!/usr/bin/env python3
"""
agent.py — entry point for the Quickshell bar's AI chat backend.

Runs as a long-lived child process spawned by the QML frontend (Sidebar AI tab)
and speaks line-delimited JSON over stdin/stdout (one command/event per line).

The implementation is split into small modules so tools stay plug-and-play:

  core.py       paths, the JSON emitter + logger, shared helpers, system prompt
  config.py     live reads of the bar's settings.json (providers, keys, mode)
  keystore.py   the encrypted API-key store (secrets.gpg, gpg AES-256)
  store.py      the SQLite conversation database
  tools/        one file per tool; @register auto-discovered at startup
  providers.py  message conversion + SSE streaming (OpenAI / Anthropic / Ollama)
  turn.py       the per-turn agent loop (tool gating, confirmation, round cap)
  dispatch.py   command router + main stdin loop

Dependencies: Python standard library only.
"""

import os
import sys

# Make sibling modules importable no matter the cwd we were spawned in.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import core  # noqa: F401  (importing applies the IPv4-first DNS patch + ensures dirs)
from dispatch import main

if __name__ == "__main__":
    main()
