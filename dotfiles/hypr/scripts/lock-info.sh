#!/usr/bin/env bash
#
# lock-info.sh — the small dynamic bits of the hyprlock screen.
#
# The lock screen itself only uses `time` and `batt`; cpu/ram/disk are kept
# because they are cheap and the combined `bar` output is still useful if you
# ever want a one-line status back.
#
# Glyphs are written as \u escapes, NOT pasted characters. A literal Nerd Font
# glyph is invisible in a diff and in most editors, which is how U+F85A survived
# in here despite existing in NO installed font — it drew a blank box on the lock
# screen for as long as it was there. Before using a new one, check it:
#
#     fc-list ':charset=efc5' family | grep JetBrainsMono
#
set -u

I_CPU=$'\uf2db'    # fa-microchip
I_RAM=$'\uefc5'    # md-memory   (replaces U+F85A - absent from every installed font)
I_DISK=$'\uf0a0'    # fa-hdd
I_BOLT=$'\uf0e7'    # fa-bolt, prefixed when charging

# Accent follows the bar instead of being hardcoded, so the AM/PM superscript
# cannot drift out of sync with Settings → Appearance the way #43D43B had.
accent() {
    local sf="$HOME/.config/quickshell/bar/settings.json" a=""
    [ -f "$sf" ] && a=$(python3 -c "
import json,sys
try: print(json.load(open('$sf')).get('accent','') or '')
except Exception: print('')" 2>/dev/null)
    case "$a" in \#[0-9a-fA-F]*) printf '%s' "$a" ;; *) printf '#3cd878' ;; esac
}

cpu() {
    read -r _ u n s i w x y _ < /proc/stat
    local t1=$((u+n+s+i+w+x+y)) idle1=$i
    sleep 0.25
    read -r _ u n s i w x y _ < /proc/stat
    local t2=$((u+n+s+i+w+x+y)) idle2=$i
    local dt=$((t2-t1)) di=$((idle2-idle1)) p=0
    [ "$dt" -gt 0 ] && p=$(( (100*(dt-di))/dt ))
    printf '%s %d%%' "$I_CPU" "$p"
}

ram()  { free -m | awk -v g="$I_RAM"  '/Mem:/{printf "%s %.1fG", g, $3/1024}'; }
disk() { df -h / | awk -v g="$I_DISK" 'NR==2{printf "%s %s/%s", g, $3, $2}'; }

batt() {
    local b cap st glyph
    for b in /sys/class/power_supply/BAT*; do
        [ -d "$b" ] || continue
        cap=$(cat "$b/capacity" 2>/dev/null); st=$(cat "$b/status" 2>/dev/null)
        [ -z "$cap" ] && continue
        case "$cap" in
            100|9[0-9]) glyph=$'\uf240' ;;   # full
            [6-8][0-9]) glyph=$'\uf241' ;;   # three-quarters
            [4-5][0-9]) glyph=$'\uf242' ;;   # half
            [2-3][0-9]) glyph=$'\uf243' ;;   # quarter
            *)          glyph=$'\uf244' ;;   # empty
        esac
        [ "$st" = "Charging" ] && glyph="$I_BOLT$glyph"
        printf '%s %s%%' "$glyph" "$cap"
        return
    done
}

# Clock — honours the bar's clock-format setting (Settings → Typography → Clock),
# so the lock screen matches the rest of the desktop. 24-hour by default; only an
# explicit "clock24h": false in settings.json switches it to 12-hour AM/PM.
time_now() {
    local sf="$HOME/.config/quickshell/bar/settings.json"
    if [ -f "$sf" ] && grep -Eq '"clock24h"[[:space:]]*:[[:space:]]*false' "$sf"; then
        # 12-hour: the time stays big while AM/PM rides along as a small accent
        # superscript via Pango markup (hyprlock renders label text through pango).
        printf '%s<span size="2000"> </span><span size="30000" rise="38000" fgcolor="%s">%s</span>' \
            "$(date +'%-I:%M')" "$(accent)" "$(date +'%p')"
    else
        date +'%H:%M'
    fi
}

SEP="     "
case "${1:-bar}" in
    cpu)  cpu ;;
    ram)  ram ;;
    disk) disk ;;
    batt) batt ;;
    time) time_now ;;
    *)
        out="$(cpu)${SEP}$(ram)${SEP}$(disk)"
        bb="$(batt)"; [ -n "$bb" ] && out="$out${SEP}$bb"
        printf '%s' "$out"
        ;;
esac
