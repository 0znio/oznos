#!/usr/bin/env bash
#
# screenshot.sh — capture backend for the Quickshell screenshot island.
#
# Args:  $1 = window | region | screen      $2 = 1 to include the cursor, else 0
# Writes a PNG to a runtime temp file and reports the path back to the bar over
# IPC (an empty path means the user cancelled or the grab failed).
#
# Uses grim + slurp + hyprctl directly (NOT hyprshot: its `-r` getopt is broken
# and `-m output` is interactive). Launched by the bar via `hyprctl dispatch
# exec` so Hyprland owns slurp's overlay — the same seat-state requirement as
# ai-screenshot.sh.
#
# CURSOR: this machine uses a SOFTWARE cursor (cursor:no_hardware_cursors = true,
# the usual choice on hybrid-NVIDIA laptops). A software cursor is drawn into the
# frame, so grim bakes it into EVERY capture and `grim -c` is a no-op — the only
# way to keep it out of the file is to hide it for the grab. So when the toggle is
# OFF we make the cursor invisible for JUST the grab, then restore it AND warp it
# to its own position so it reappears instantly (Hyprland won't redraw a restored
# cursor until the next pointer event, which is why it used to stay hidden until
# you moved the mouse). The cursor is only hidden for the ~0.1s of the grab.
#
set -u

mode="${1:-region}"
cursor="${2:-0}"
dir="${XDG_RUNTIME_DIR:-/tmp}/quickshell-shot"
mkdir -p "$dir"
out="$dir/shot-$(date +%s%3N).png"

report() { qs -c bar ipc call screenshot done "$1" >/dev/null 2>&1; }

# ── cursor hide/restore (only when the toggle is OFF) ────────────────────────
CPOS=""
restore_cursor() {
    [ "$cursor" = 1 ] && return 0
    # `hyprctl keyword` is rejected under the Lua config ("use eval") — eval runs
    # the same hl.config() call the config file would.
    hyprctl eval 'hl.config({cursor = {invisible = false}})' >/dev/null 2>&1
    # Force an immediate redraw so the cursor doesn't stay hidden until the next
    # mouse move — warp it to exactly where it already is.
    [ -n "$CPOS" ] && hyprctl dispatch "hl.dsp.cursor.move({x = ${CPOS%% *}, y = ${CPOS##* }})" >/dev/null 2>&1
}
hide_cursor() {
    [ "$cursor" = 1 ] && return 0
    CPOS="$(hyprctl cursorpos 2>/dev/null | tr -d ' ' | tr ',' ' ')"   # "X Y"
    hyprctl eval 'hl.config({cursor = {invisible = true}})' >/dev/null 2>&1
    sleep 0.06                       # let the compositor drop the cursor from the frame
}
# trap guarantees the cursor is restored on success, slurp-cancel or error
[ "$cursor" = 1 ] || trap restore_cursor EXIT

# slurp styling: dim backdrop + accent border, transparent selection fill so no
# tint bleeds into the grab.
SLURP_STYLE=(-b 1c1c1ccc -c 4db8ffff -s 00000000 -w 2)

# After slurp exits, Hyprland needs a frame or two to composite without slurp's
# overlay; grabbing immediately can bake the selection box into the shot.
SETTLE=0.12

case "$mode" in
    screen)
        # Wait for the picker island to unmap first so it isn't in the shot.
        sleep 0.55
        hide_cursor
        mon="$(hyprctl -j monitors | jq -r '.[] | select(.focused) | .name' | head -1)"
        if [ -n "$mon" ] && [ "$mon" != "null" ]; then
            grim -o "$mon" "$out" 2>/dev/null
        else
            grim "$out" 2>/dev/null          # fallback: all outputs
        fi
        ;;

    window)
        # Build a slurp box for every visible window on the active workspace(s)
        # and let the user click one (this is how hyprshot's window mode works).
        monitors="$(hyprctl -j monitors)"
        active="$(echo "$monitors" | jq -r 'map(.activeWorkspace.id) | join(",")')"
        boxes="$(hyprctl -j clients | jq -r --argjson ws "[$active]" \
            '.[] | select(.mapped and (.hidden | not) and (.workspace.id as $i | $ws | index($i) != null))
                 | "\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"')"
        geom="$(printf '%s\n' "$boxes" | slurp "${SLURP_STYLE[@]}" 2>/dev/null)" || { report ""; exit 0; }
        [ -z "$geom" ] && { report ""; exit 0; }
        hide_cursor                      # hide only for the grab (after selection)
        sleep "$SETTLE"                  # also lets slurp's overlay clear
        grim -g "$geom" "$out" 2>/dev/null
        ;;

    region|*)
        geom="$(slurp -d "${SLURP_STYLE[@]}" 2>/dev/null)" || { report ""; exit 0; }
        [ -z "$geom" ] && { report ""; exit 0; }
        hide_cursor
        sleep "$SETTLE"                  # let slurp's overlay clear before the grab
        grim -g "$geom" "$out" 2>/dev/null
        ;;
esac

if [ -s "$out" ]; then
    report "$out"
else
    rm -f "$out"
    report ""
fi
