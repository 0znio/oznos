#!/usr/bin/env bash
#
# default-apps.sh — dynamic default-app detection + apply for the Quickshell
# Settings panel's "Default Apps" tab.
#
#   detect  → scan the system's installed .desktop files RIGHT NOW and print, as a
#             single JSON line, the apps available for each role plus the values
#             currently set in keybindings.lua. Nothing is hardcoded: install a new
#             browser/terminal/file-manager and it appears the next time the tab opens.
#   apply   → read the user's choices from settings.json and rewrite the
#             local terminal / fileManager / browser variables at the top of
#             keybindings.lua, then `hyprctl reload` so binds use them immediately.
#
# Roles map to freedesktop menu categories:
#   terminal    → TerminalEmulator
#   browser     → WebBrowser
#   fileManager → FileManager
#
set -u

KB="$HOME/.config/hypr/keybindings.lua"
SETTINGS="$HOME/.config/quickshell/bar/settings.json"
cmd="${1:-detect}"

detect() {
  python3 - "$KB" <<'PY'
import sys, os, glob, json, re

kb = sys.argv[1]
# later dirs override earlier ones on the same basename (user overrides system)
dirs = ["/usr/share/applications",
        "/usr/local/share/applications",
        os.path.expanduser("~/.local/share/applications")]

def entry_fields(path):
    """Parse only the [Desktop Entry] group of a .desktop file."""
    fields, in_entry = {}, False
    try:
        txt = open(path, encoding="utf-8", errors="ignore").read()
    except Exception:
        return fields
    for line in txt.splitlines():
        s = line.strip()
        if s.startswith("["):
            if in_entry:          # left [Desktop Entry] → stop (ignore [Desktop Action …])
                break
            in_entry = (s == "[Desktop Entry]")
            continue
        if in_entry and "=" in s:
            k, _, v = s.partition("=")
            fields.setdefault(k.strip(), v.strip())
    return fields

def scan(category):
    """Every installed app whose Categories contains `category`, de-duped by binary."""
    found = {}   # basename -> {name, cmd}  (dict preserves first-seen order in py3.7+)
    for d in dirs:
        for f in sorted(glob.glob(os.path.join(d, "*.desktop"))):
            fields = entry_fields(f)
            if category not in fields.get("Categories", "").split(";"):
                continue
            if fields.get("NoDisplay", "").lower() == "true":  continue
            if fields.get("Hidden", "").lower() == "true":     continue
            name = fields.get("Name", "").strip()
            exe  = re.sub(r"%[a-zA-Z]", "", fields.get("Exec", "")).strip()
            if not name or not exe:
                continue
            base = os.path.basename(exe.split()[0])
            found[base] = {"name": name, "cmd": exe}
    return list(found.values())

def current():
    vals = {"terminal": "", "fileManager": "", "browser": ""}
    try:
        for line in open(kb, encoding="utf-8", errors="ignore"):
            m = re.match(r'\s*local\s+(terminal|fileManager|browser)\s*=\s*"(.*)"\s*$', line)
            if m:
                vals[m.group(1)] = m.group(2)
    except Exception:
        pass
    return vals

print(json.dumps({
    "current":     current(),
    "terminal":    scan("TerminalEmulator"),
    "browser":     scan("WebBrowser"),
    "fileManager": scan("FileManager"),
}))
PY
}

apply() {
  python3 - "$KB" "$SETTINGS" <<'PY'
import sys, os, json, re

kb, settings = sys.argv[1], sys.argv[2]
try:
    cfg = json.load(open(settings, encoding="utf-8"))
except Exception:
    cfg = {}

# only variables with a non-empty chosen value are rewritten; blank = leave as-is
mapping = {"terminal": "defaultTerminal",
           "fileManager": "defaultFileManager",
           "browser": "defaultBrowser"}
vals = {var: cfg[key].strip() for var, key in mapping.items()
        if isinstance(cfg.get(key), str) and cfg.get(key, "").strip()}
if not vals:
    sys.exit(0)

lines = open(kb, encoding="utf-8", errors="ignore").readlines()
def repl(line):
    m = re.match(r'\s*local\s+(terminal|fileManager|browser)\s*=\s*".*"\s*$', line)
    if not m:
        return line
    var = m.group(1)
    if var not in vals:
        return line
    nl = "\n" if line.endswith("\n") else ""
    # json.dumps gives a correctly escaped double-quoted literal, valid as Lua too
    return f"local {var:<11} = {json.dumps(vals[var])}{nl}"

open(kb, "w", encoding="utf-8").writelines(repl(l) for l in lines)
PY
  hyprctl reload >/dev/null 2>&1
}

case "$cmd" in
  detect) detect ;;
  apply)  apply ;;
  *) echo "usage: default-apps.sh detect|apply" >&2; exit 2 ;;
esac
