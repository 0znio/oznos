#!/bin/bash
#
# help.sh — show the current Hyprland keybinds in rofi.
#
# Reads `hyprctl binds -j` rather than a config file: since the move to the Lua
# config, each bind's meaning lives in its description= ("<Category>|<Action>",
# authored in keybindings.lua), which is what makes a readable list possible.

keybindings=$(hyprctl binds -j | python3 -c '
import json, sys

MODS = [(64, "SUPER"), (4, "CTRL"), (8, "ALT"), (1, "SHIFT")]

try:
    binds = json.load(sys.stdin)
except Exception:
    sys.exit(1)

for b in binds:
    desc = (b.get("description") or "").strip()
    if not desc:
        continue
    cat, sep, action = desc.partition("|")
    if not sep:
        cat, action = "General", cat
    mods = "+".join(name for bit, name in MODS if b.get("modmask", 0) & bit)
    key = b.get("key") or ("code:%s" % b.get("keycode", ""))
    combo = f"{mods}+{key}" if mods else key
    print(f"{combo}: {action.strip()}  [{cat.strip()}]")
')

if [ -z "$keybindings" ]; then
    echo "No keybindings found."
    exit 0
fi

selected=$(echo "$keybindings" | rofi -dmenu -theme "~/.config/rofi/launchers/type-1/style-6.rasi")

if [ -n "$selected" ]; then
    echo "$selected"
fi
