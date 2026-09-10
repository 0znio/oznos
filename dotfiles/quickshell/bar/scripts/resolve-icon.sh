#!/usr/bin/env bash
#
# resolve-icon.sh <appId> — print an ABSOLUTE icon file path for a window's appId.
#
# Quickshell's DesktopEntries scans installed apps only once at startup
# (applications is a constant property), and Qt's icon-theme cache is likewise
# fixed for the process lifetime. So an app INSTALLED after the bar started is
# invisible to the normal icon lookup until a restart. This reads .desktop files
# and icon-theme directories fresh from disk and returns an absolute path, which
# the taskbar can load directly — no restart needed. Prints nothing if unresolved.
#
set -u
app="${1:-}"
[ -z "$app" ] && exit 0

IFS=: read -ra datadirs <<< "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
appdirs=("$HOME/.local/share/applications")
for d in "${datadirs[@]}"; do appdirs+=("$d/applications"); done

lc() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
applc="$(lc "$app")"

# ---- 1) locate the .desktop file, read its Icon= name --------------------------
find_desktop() {
    local d f wm
    for d in "${appdirs[@]}"; do
        [ -d "$d" ] || continue
        for f in "$d/$app.desktop" "$d/$applc.desktop"; do
            [ -f "$f" ] && { echo "$f"; return 0; }
        done
    done
    # match by StartupWMClass (appId often equals the WM class, not the filename)
    for d in "${appdirs[@]}"; do
        [ -d "$d" ] || continue
        for f in "$d"/*.desktop; do
            [ -f "$f" ] || continue
            wm="$(grep -m1 '^StartupWMClass=' "$f" | cut -d= -f2-)"
            [ -n "$wm" ] && [ "$(lc "$wm")" = "$applc" ] && { echo "$f"; return 0; }
        done
    done
    return 1
}

icon=""
df="$(find_desktop)"
[ -n "$df" ] && icon="$(grep -m1 '^Icon=' "$df" | cut -d= -f2-)"
# no .desktop found → try the appId itself as an icon name (common)
[ -z "$icon" ] && icon="$app"

# already an absolute file?
if [ "${icon:0:1}" = "/" ] && [ -f "$icon" ]; then
    echo "$icon"; exit 0
fi

# ---- 2) resolve an icon NAME to a file, preferring scalable / largest -----------
search_dirs=("/usr/share/pixmaps")
for d in "${datadirs[@]}" "$HOME/.local/share"; do search_dirs+=("$d/icons"); done

resolve_name() {
    local name="$1" base ext hit
    for base in "${search_dirs[@]}"; do
        [ -d "$base" ] || continue
        for ext in svg svgz png xpm; do
            hit="$(find -L "$base" -maxdepth 7 -type f -iname "$name.$ext" 2>/dev/null \
                   | awk '{ p=$0; s=0;
                            if (p ~ /scalable/) s=100000;
                            else if (match(p, /([0-9]+)x[0-9]+/, a)) s=a[1];
                            print s"\t"p }' \
                   | sort -rn | head -1 | cut -f2-)"
            [ -n "$hit" ] && { echo "$hit"; return 0; }
        done
    done
    return 1
}

resolve_name "$icon" && exit 0
# icon name differed from appId → also try the raw appId as a name
[ "$icon" != "$app" ] && { resolve_name "$app" && exit 0; }
exit 0
