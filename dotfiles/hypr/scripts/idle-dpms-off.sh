#!/usr/bin/env bash
#
# idle-dpms-off.sh — the screen-off action for hypridle, but media-aware.
#
# Browsers advertise "keep the screen awake while a video plays" over the DBus
# ScreenSaver inhibit, but some (zen/Chromium) *flap* that inhibit on and off
# every few seconds instead of holding it, so hypridle still counts you as idle
# and blanks the screen at the timeout — mid-video. MPRIS (playerctl) reports the
# real playback state reliably, so we consult it here: if anything is actually
# Playing, we skip the blank and leave the screen on; otherwise we blank as usual.
#
# hypridle fires on-timeout once per idle period, so a skip keeps the screen on
# for the rest of that idle stretch — exactly what you want while watching.
set -u

if command -v playerctl >/dev/null 2>&1 \
   && playerctl -a status 2>/dev/null | grep -qi '^Playing$'; then
    exit 0   # media is playing → keep the screen on
fi

exec hyprctl dispatch 'hl.dsp.dpms("off")'
