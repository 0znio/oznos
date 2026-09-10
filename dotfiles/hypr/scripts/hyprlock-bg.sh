#!/usr/bin/env bash
#
# hyprlock-bg.sh — point the hyprlock background at the image chosen in the
# Quickshell Settings panel (or the live desktop wallpaper when set to "current")
# and apply the chosen blur. Rewrites only the `path` and `blur_passes` lines of
# the existing background block in ~/.config/hypr/hyprlock.conf.
#
set -u
SET="$HOME/.config/quickshell/bar/settings.json"
CONF="$HOME/.config/hypr/hyprlock.conf"

val() { python3 -c "import json,os;print(json.load(open(os.path.expanduser('$SET'))).get('$1','$2'))" 2>/dev/null || echo "$2"; }

BG=$(val hyprlockBg current)
BLUR=$(val hyprlockBlur 3)
case "$BLUR" in ''|*[!0-9]*) BLUR=3 ;; esac

# resolve "current" -> the live desktop wallpaper
if [ -z "$BG" ] || [ "$BG" = "current" ]; then
    if [ -f "$HOME/.cache/current_wallpaper" ]; then
        BG=$(cat "$HOME/.cache/current_wallpaper")
    fi
fi

# expand a leading ~
case "$BG" in "~"*) BG="$HOME${BG#\~}" ;; esac
[ -z "$BG" ] && exit 0
[ -f "$BG" ] || exit 0

# escape sed-special chars in the replacement
esc() { printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g'; }
BG_ESC=$(esc "$BG")

sed -i -E "s|^([[:space:]]*path[[:space:]]*=).*|\1 $BG_ESC|" "$CONF"
sed -i -E "s|^([[:space:]]*blur_passes[[:space:]]*=).*|\1 $BLUR|" "$CONF"

# if hyprlock is currently on screen, reload it so the change is visible
pkill -USR2 hyprlock 2>/dev/null || true
