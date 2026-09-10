#!/usr/bin/env bash
#
# resume-guard.sh — run on resume from suspend (hypridle `after_sleep_cmd`).
#
# Two things go wrong coming back from suspend on this machine:
#
#   1. The display stays blanked. With misc:mouse_move_enables_dpms = false,
#      only a keypress can wake it (misc:key_press_enables_dpms), so force DPMS
#      on rather than relying on input.
#
#   2. hyprlock frequently dies on NVIDIA resume — it loses its Wayland
#      connection and aborts:
#           ASSERTION FAILED! [core] Disconnected from pollfd id 0
#           at: line 414 in hyprlock.cpp
#      That leaves Hyprland locked with no lock client — the "lockdead" screen,
#      which needs misc:allow_session_lock_restore = true to be fixable at all.
#      Respawning hyprlock here means the session heals itself instead of
#      needing a TTY (or, as it used to, a hard restart).
#
# Safe to run when nothing is wrong: it only relocks if logind still reports the
# session as locked, so it can't lock a session the user already unlocked.

set -u

LOG_TAG="resume-guard"

# 1) Wake the display.
hyprctl dispatch 'hl.dsp.dpms("on")' >/dev/null 2>&1

# 2) Heal a dead lock screen. The compositor and logind both need a moment to
#    settle after resume, so poll briefly rather than checking once.
session="${XDG_SESSION_ID:-}"
[ -n "$session" ] || session=$(loginctl list-sessions --no-legend 2>/dev/null | awk -v u="$USER" '$3==u{print $1; exit}')

for _ in 1 2 3 4 5 6 7 8 9 10; do
    sleep 1

    # Still locked according to logind?
    locked=$(loginctl show-session "$session" -p LockedHint --value 2>/dev/null)
    [ "$locked" = "yes" ] || exit 0        # unlocked normally — nothing to do

    # Lock client alive? Then all is well.
    pidof hyprlock >/dev/null 2>&1 && exit 0

    logger -t "$LOG_TAG" "session locked but hyprlock is gone — respawning"
    hyprctl dispatch 'hl.dsp.exec_cmd("hyprlock")' >/dev/null 2>&1
    sleep 2
    pidof hyprlock >/dev/null 2>&1 && { logger -t "$LOG_TAG" "hyprlock restored"; exit 0; }
done

logger -t "$LOG_TAG" "gave up restoring hyprlock"
exit 0
