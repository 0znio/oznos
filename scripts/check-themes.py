#!/usr/bin/env python3
"""Validate themes.json: every theme carries every slot, and the colours parse.

A missing slot does not fail loudly at runtime — QML resolves it to `undefined`
and the affected element renders transparent or black, which is easy to ship
without noticing on a theme you did not happen to open.
"""
import json
import re
import sys

SLOTS = ["id", "name", "dark", "base", "mantle", "surface", "overlay",
         "text", "subtext", "muted", "accent",
         "red", "green", "yellow", "blue", "magenta", "cyan", "orange"]
HEX = re.compile(r"^#[0-9a-fA-F]{6}$")

def lum(c):
    r, g, b = [int(c[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    return 0.2126 * r + 0.7152 * g + 0.0722 * b

def main(path):
    themes = json.load(open(path))
    errs, warns, seen = [], [], set()

    for i, t in enumerate(themes):
        who = t.get("id") or "#%d" % i
        for s in SLOTS:
            if s not in t:
                errs.append("%s: missing slot %r" % (who, s))
        if t.get("id") in seen:
            errs.append("%s: duplicate id" % who)
        seen.add(t.get("id"))
        if not isinstance(t.get("dark"), bool):
            errs.append("%s: 'dark' must be a boolean" % who)

        for s in SLOTS[3:]:
            v = t.get(s)
            if isinstance(v, str) and not HEX.match(v):
                errs.append("%s: %s=%r is not #rrggbb" % (who, s, v))

        # A theme whose text does not contrast with its own background is
        # unreadable no matter what the rest of the palette does.
        if HEX.match(t.get("base", "")) and HEX.match(t.get("text", "")):
            d = abs(lum(t["base"]) - lum(t["text"]))
            if d < 0.35:
                errs.append("%s: text/base contrast far too low (%.2f)" % (who, d))
        # `dark` must agree with the actual background, or ink() inverts and
        # every derived tint lands on the wrong side.
        if HEX.match(t.get("base", "")):
            is_dark = lum(t["base"]) < 0.5
            if is_dark != bool(t.get("dark")):
                errs.append("%s: 'dark' is %s but base luminance is %.2f"
                            % (who, t.get("dark"), lum(t["base"])))

    for e in errs:
        print("  error: " + e)
    for w in warns:
        print("  warn:  " + w)
    if errs:
        sys.exit(1)
    print("  ok — %d themes, %d slots each" % (len(themes), len(SLOTS)))

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1
         else "dotfiles/quickshell/bar/themes.json")
