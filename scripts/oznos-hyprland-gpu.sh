#!/bin/sh
#
# oznos-hyprland-gpu — start Hyprland with the display-driving GPU pinned first.
#
# On a multi-GPU machine aquamarine has to pick which card is primary. Left to
# chance it can pick the one that is NOT driving the panel — and on hybrid
# laptops that is usually the dGPU, whose suspend/resume path is where the
# breakage lives (hyprlock dying on resume, black screens).
#
# IMPORTANT: every card stays in the list; only the ORDER is fixed. Dropping a
# card would silently disable whatever outputs are wired to it — on many laptops
# HDMI hangs off the dGPU while the internal panel is on the iGPU, so an
# iGPU-only list costs you external displays.
#
# The order is computed at login rather than baked in at install time, so
# docking, undocking or swapping monitors stays correct.
#
# Vendor agnostic: amdgpu, i915/xe, nvidia, nouveau, virtio-gpu all look the same
# through DRM sysfs.

with_display=""
without_display=""

for card in /sys/class/drm/card[0-9]*; do
    base=${card##*/}
    case "$base" in *-*) continue ;; esac        # skip connector entries (cardN-eDP-1)
    [ -e "$card/device" ] || continue

    pci=$(basename "$(readlink -f "$card/device")")
    path="/dev/dri/by-path/pci-${pci}-card"       # by-path: cardN is not boot-stable
    [ -e "$path" ] || continue

    connected=0
    for conn in "$card"-*; do
        [ -e "$conn/status" ] || continue
        if [ "$(cat "$conn/status" 2>/dev/null)" = "connected" ]; then
            connected=1
            break
        fi
    done

    if [ "$connected" = 1 ]; then
        with_display="${with_display}${with_display:+:}${path}"
    else
        without_display="${without_display}${without_display:+:}${path}"
    fi
done

devices="${with_display}${with_display:+${without_display:+:}}${without_display}"

# Never hand aquamarine an empty or single-card list it would have found anyway;
# if detection turned up nothing, fall through and let Hyprland choose as before.
if [ -n "$devices" ]; then
    AQ_DRM_DEVICES="$devices"
    export AQ_DRM_DEVICES
fi

exec /usr/bin/start-hyprland "$@"
