#!/usr/bin/env python3
"""Every script path a QML Process spawns must exist in the repo.

A Quickshell `Process` whose command points at a missing file fails silently —
no error, no warning, the feature just does nothing. That is how the theme
exporter shipped wired to `theme-export.sh` while the script on disk was
`theme-export.py`: every theme and border change ran a command that wasn't
there, and the UI gave no hint.
"""
import os
import re
import sys

# "$HOME" + "/.config/<path>" as it appears in the QML, mapped to the repo.
PAT = re.compile(r'"(/\.config/[^"]+\.(?:sh|py))"')
ROOT_MAP = {"/.config/hypr/": "dotfiles/hypr/",
            "/.config/quickshell/": "dotfiles/quickshell/"}

def main(repo):
    qml_dir = os.path.join(repo, "dotfiles", "quickshell", "bar")
    missing, checked = [], 0

    for name in sorted(os.listdir(qml_dir)):
        if not name.endswith(".qml"):
            continue
        text = open(os.path.join(qml_dir, name)).read()
        for ref in PAT.findall(text):
            local = None
            for prefix, repl in ROOT_MAP.items():
                if ref.startswith(prefix):
                    local = os.path.join(repo, repl + ref[len(prefix):])
                    break
            if local is None:
                continue
            checked += 1
            if not os.path.exists(local):
                missing.append((name, ref))

    for qml, ref in missing:
        print("  error: %s spawns %s — not in the repo" % (qml, ref))
    if missing:
        sys.exit(1)
    print("  ok — %d script references, all resolve" % checked)

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else ".")
