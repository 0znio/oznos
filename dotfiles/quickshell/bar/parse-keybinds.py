#!/usr/bin/env python3
#
# parse-keybinds.py — emit the Hyprland keybinds as JSON for the Quickshell
# Keybindings cheat-sheet.
#
# Source of truth is `hyprctl binds -j`, not the config file: since the move to
# the Lua config, a bind's meaning lives in its description= rather than in
# recoverable dispatcher text (hyprctl reports every Lua bind as "__lua").
# Each bind's description is authored in keybindings.lua as "<Category>|<Action>".
#
# Emits a JSON array of records: { cat, type, mods, key, action }
#   cat    — category, from the part of description before "|"
#   type   — bind / bindm / bindr / binde / bindl / bindel, rebuilt from the flags
#   mods   — modifier string (e.g. "SUPER SHIFT")
#   key    — the trigger key (e.g. "return", "1", "mouse:272")
#   action — readable description, from the part after "|"
#
import json
import subprocess
import sys

# Hyprland modmask bits, in display order.
MODS = [(64, "SUPER"), (4, "CTRL"), (8, "ALT"), (1, "SHIFT")]


def mods_for(mask):
    return " ".join(name for bit, name in MODS if mask & bit)


def type_for(b):
    # hyprctl does not mirror the legacy "mouse" flag for Lua binds, and never
    # serialises "repeating" at all, so the mouse badge comes from the key itself
    # and a held-to-repeat bind is indistinguishable from a plain one here.
    if str(b.get("key") or "").startswith("mouse:"):
        return "bindm"
    if b.get("release"):
        return "bindr"
    if b.get("locked"):
        return "bindl"
    return "bind"


def main():
    try:
        out = subprocess.run(
            ["hyprctl", "binds", "-j"],
            capture_output=True, text=True, timeout=5, check=True,
        ).stdout
        binds = json.loads(out)
    except Exception:
        print("[]")
        return

    records = []
    for b in binds:
        desc = (b.get("description") or "").strip()
        if not desc:
            continue  # undescribed binds are internal / not worth showing
        cat, sep, action = desc.partition("|")
        if not sep:
            cat, action = "General", cat

        key = b.get("key") or ""
        if not key and b.get("keycode"):
            key = "code:%s" % b["keycode"]

        records.append({
            "cat": cat.strip() or "General",
            "type": type_for(b),
            "mods": mods_for(b.get("modmask", 0)),
            "key": key,
            "action": action.strip(),
        })

    print(json.dumps(records))


if __name__ == "__main__":
    sys.exit(main())
