#!/usr/bin/env python3
"""Every colour slot leaving Theme.derive() must be a real QML color.

Components build tints with `Qt.rgba(c.r, c.g, c.b, 0.17)`. If `c` is the hex
STRING that themes.json stores, `.r` is `undefined` and Qt.rgba silently returns
BLACK — no warning, no crash, and the layout is unaffected, so it ships as a
panel full of black boxes that nobody notices until they look at it.

This once turned 276 tint sites across 8 files black at the same time. A slot
added without a conversion wrapper is the only way back in, so that is what is
checked here.
"""
import re
import sys

WRAPPERS = ("C(", "ink(", "on(", "lift(", "alpha(", "Qt.rgba(", "Qt.color(")

def main(path):
    s = open(path).read()
    # The slot map may be returned directly or bound to a local first (it is,
    # since module-level overrides need a second pass over it), so accept both.
    start = s.find("function derive(")
    if start < 0:
        sys.exit("  error: could not find derive()")
    m = re.search(r"(?:return|var\s+\w+\s*=)\s*\{", s[start:])
    if not m:
        sys.exit("  error: could not locate derive()'s slot map")
    body = s[start + m.end():]
    end = body.find("\n        }")
    if end < 0:
        sys.exit("  error: could not find the end of derive()'s slot map")
    body = body[:end]

    bad = []
    for key, val in re.findall(r'"(\w+)"\s*:\s*([^,\n]+)', body):
        if key in ("id", "name", "dark"):          # not colours
            continue
        val = val.strip()
        if not val.startswith(WRAPPERS):
            bad.append((key, val))

    for k, v in bad:
        print('  error: slot "%s" is not wrapped in a colour conversion: %s' % (k, v))
    if bad:
        print("  (wrap it in C(...) — a bare hex string renders as black through Qt.rgba)")
        sys.exit(1)
    n = len(re.findall(r'"(\w+)"\s*:', body))
    print("  ok — %d slots, all colour-typed" % n)

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1
         else "dotfiles/quickshell/bar/Theme.qml")
