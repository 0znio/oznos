#!/usr/bin/env bash
#
# oznos-wifi-region — detect the machine's country and set the Wi-Fi regulatory
# domain accordingly. Without a region set (the kernel's default is the "world"
# domain `00`, which forbids beaconing on 5 GHz), a 5 GHz Wi-Fi hotspot can't
# start. This makes 5 GHz work out of the box instead of needing a manual
# `iw reg set <CC>`.
#
# Usage:
#   oznos-wifi-region --detect     # print the detected 2-letter country, no root
#   oznos-wifi-region [CC]         # apply: given or detected region (needs root)
#
# Applying writes a persistent /etc/modprobe.d/cfg80211.conf AND sets it live via
# `iw reg set` so it takes effect without a reboot. The installer runs this once
# and a scoped sudoers rule lets the desktop re-run it (see the Control Center
# hotspot) so already-running systems self-heal when you start a 5 GHz hotspot.
#
set -u

# Detect the ISO-3166 country code from system config (env-independent, so it
# still works when invoked through sudo): the locale first, then the timezone.
detect_cc() {
    local cc="" tz

    # 1) system locale, e.g. LANG=en_IN.UTF-8 → IN
    if [ -r /etc/locale.conf ]; then
        cc="$(grep -hE '^(LANG|LC_ALL)=' /etc/locale.conf 2>/dev/null \
              | head -1 | grep -oE '_[A-Z][A-Z]' | head -1 | tr -d _)"
    fi

    # 2) fall back to the timezone, mapped via zone1970.tab
    if [ -z "$cc" ]; then
        tz="$(readlink -f /etc/localtime 2>/dev/null | sed 's#.*/zoneinfo/##')"
        [ -z "$tz" ] && command -v timedatectl >/dev/null 2>&1 \
            && tz="$(timedatectl show -p Timezone --value 2>/dev/null)"
        if [ -n "$tz" ] && [ -r /usr/share/zoneinfo/zone1970.tab ]; then
            # columns: codes<TAB>coords<TAB>TZ<TAB>… ; codes may be "CC,CC" → take first
            cc="$(awk -v tz="$tz" -F'\t' '!/^#/ && $3==tz {print $1; exit}' \
                  /usr/share/zoneinfo/zone1970.tab | cut -d, -f1)"
        fi
    fi

    [[ "$cc" =~ ^[A-Z][A-Z]$ ]] || cc=""
    printf '%s' "$cc"
}

apply() {
    local cc="${1:-}"
    [ -n "$cc" ] || cc="$(detect_cc)"
    if ! [[ "$cc" =~ ^[A-Z][A-Z]$ ]]; then
        echo "oznos-wifi-region: could not determine a country code" >&2
        return 1
    fi
    if [ "$(id -u)" -ne 0 ]; then
        echo "oznos-wifi-region: must run as root to set the region" >&2
        return 1
    fi
    # persistent across reboots (read when cfg80211 loads)
    printf 'options cfg80211 ieee80211_regdom=%s\n' "$cc" > /etc/modprobe.d/cfg80211.conf
    # live, no reboot needed (best effort — needs iw + a loaded driver)
    if command -v iw >/dev/null 2>&1; then iw reg set "$cc" 2>/dev/null || true; fi
    echo "$cc"
}

case "${1:-}" in
    --detect) detect_cc; echo ;;
    -h|--help) awk 'NR>1 && /^#/{sub(/^# ?/,"");print;next} NR>1{exit}' "$0" ;;
    *) apply "${1:-}" ;;
esac
