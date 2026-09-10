"""
tools — a plug-and-play tool registry.

Adding a tool is now a one-file affair: drop a module in this package and
decorate its handler with @register(...). On startup load_all() imports every
module here, so the decorators run and populate TOOLS. Nothing else needs to
change — providers build their wire specs straight from this registry.

    from tools import register

    @register(
        name="my_tool",
        kind="read",            # "read" runs silently; "exec" is gated by manual/auto mode
        description="What it does.",
        parameters={"type": "object", "properties": {...}, "required": [...]},
    )
    def my_tool(args: dict) -> str:
        ...

A handler returns a string (plain text or a JSON string the UI card can parse).
A return value starting with "ERROR" is reported as a failed tool result.
"""

import os
import importlib

# name -> {"kind", "description", "parameters", "handler"}
TOOLS = {}


def register(name, kind, description, parameters):
    def deco(fn):
        TOOLS[name] = {
            "kind": kind,
            "description": description,
            "parameters": parameters,
            "handler": fn,
        }
        return fn
    return deco


def load_all():
    """Import every tool module in this package so its @register runs. Idempotent."""
    pkg_dir = os.path.dirname(__file__)
    for fname in sorted(os.listdir(pkg_dir)):
        if not fname.endswith(".py") or fname.startswith("_"):
            continue
        modname = fname[:-3]
        importlib.import_module("tools." + modname)


def _active_items(exclude=None):
    ex = exclude or set()
    return [(name, t) for name, t in TOOLS.items() if name not in ex]


def openai_tool_specs(exclude=None):
    return [
        {
            "type": "function",
            "function": {
                "name": name,
                "description": t["description"],
                "parameters": t["parameters"],
            },
        }
        for name, t in _active_items(exclude)
    ]


def anthropic_tool_specs(exclude=None):
    return [
        {"name": name, "description": t["description"], "input_schema": t["parameters"]}
        for name, t in _active_items(exclude)
    ]
