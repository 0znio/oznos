#!/usr/bin/env bash
#
# ai-screenshot.sh — region screenshot for the Quickshell bar's AI chat.
#
# Launched by the bar via `hyprctl dispatch exec` (so Hyprland spawns it like a
# keybind — slurp only maps its layer-shell overlay when spawned that way, NOT
# from Quickshell's own process session). It is started WHILE the AI sidebar is
# still open: slurp maps its overlay on top, then the bar closes the sidebar and
# slurp keeps its grab on a now-clear screen. (Mapping slurp *after* the sidebar's
# exclusive-keyboard surface unmaps fails — a Hyprland seat-state quirk.)
#
# Reports the result back to the bar over IPC:
#   done("<path>")  on success   ·   done("")  on cancel / failure
# The bar then reopens the sidebar and (on success) attaches the image.
#
set -u

inbox="${XDG_RUNTIME_DIR:-/tmp}/quickshell-ai"
mkdir -p "$inbox"
out="$inbox/shot-$(date +%s%3N).png"

report() { qs -c bar ipc call aishot done "$1" >/dev/null 2>&1; }

# Region select with a clearly-visible overlay (slurp's default is near-transparent).
geometry="$(slurp -b 1c1c1ccc -c 4db8ffff -s 4db8ff22 -w 3 2>/dev/null)" || { report ""; exit 0; }
[ -z "$geometry" ] && { report ""; exit 0; }

if grim -g "$geometry" "$out" && [ -s "$out" ]; then
    report "$out"
else
    report ""
fi
