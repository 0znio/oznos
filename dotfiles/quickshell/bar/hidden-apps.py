#!/usr/bin/env python3
#
# hidden-apps.py — list desktop-entry ids that should NOT appear in the launcher
# on the current desktop. Quickshell's DesktopEntries honours NoDisplay/Hidden
# but NOT OnlyShowIn / NotShowIn, so XFCE/GNOME-only entries (e.g. "About Xfce")
# leak in on Hyprland. This emits the ids to filter out, one per line.
#
# An id is the desktop file path relative to its applications/ dir, with "/"
# replaced by "-" and the ".desktop" suffix removed (the XDG desktop file id),
# which matches Quickshell's DesktopEntry.id.
#
import os, glob

current = set(c.strip().lower()
              for c in os.environ.get("XDG_CURRENT_DESKTOP", "").split(":")
              if c.strip())

data_home = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
data_dirs = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
search = [data_home] + data_dirs.split(":")

hidden = []
seen = set()

for base in search:
    appdir = os.path.join(base, "applications")
    if not os.path.isdir(appdir):
        continue
    for path in glob.glob(os.path.join(appdir, "**", "*.desktop"), recursive=True):
        rel = os.path.relpath(path, appdir)
        entry_id = rel[:-len(".desktop")].replace(os.sep, "-")
        if entry_id in seen:
            continue
        seen.add(entry_id)

        only = notin = None
        nodisplay = hidden_flag = False
        try:
            with open(path, encoding="utf-8", errors="ignore") as f:
                in_main = False
                for line in f:
                    line = line.strip()
                    if line.startswith("["):
                        in_main = (line == "[Desktop Entry]")
                        continue
                    if not in_main:
                        continue
                    if line.startswith("OnlyShowIn="):
                        only = line.split("=", 1)[1]
                    elif line.startswith("NotShowIn="):
                        notin = line.split("=", 1)[1]
                    elif line.startswith("NoDisplay="):
                        nodisplay = line.split("=", 1)[1].strip().lower() == "true"
                    elif line.startswith("Hidden="):
                        hidden_flag = line.split("=", 1)[1].strip().lower() == "true"
        except Exception:
            continue

        hide = nodisplay or hidden_flag
        if only is not None:
            envs = set(e.strip().lower() for e in only.split(";") if e.strip())
            if not (envs & current):
                hide = True
        if notin is not None:
            envs = set(e.strip().lower() for e in notin.split(";") if e.strip())
            if envs & current:
                hide = True

        if hide:
            hidden.append(entry_id)

print("\n".join(hidden))
