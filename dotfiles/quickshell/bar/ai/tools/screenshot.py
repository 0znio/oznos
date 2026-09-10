"""
screenshot — capture the screen and hand the image to the (vision) model.

Saves a PNG into the ephemeral scratch dir and surfaces it via the generic
"_attach_image" result key, which the turn loop turns into an image the model
actually sees (works across OpenAI / Anthropic / Ollama vision models).

Requires a vision-capable model to be useful. `grim` does the capture; `hyprctl`
provides the active-window geometry for mode="window".
"""

import os
import json
import time
import subprocess

from core import SCRATCH_DIR
from tools import register


def _grim(geometry=None):
    out = os.path.join(SCRATCH_DIR, f"shot-{int(time.time()*1000)}.png")
    cmd = ["grim"]
    if geometry:
        cmd += ["-g", geometry]
    cmd.append(out)
    p = subprocess.run(cmd, capture_output=True, text=True, timeout=15)
    if p.returncode != 0:
        raise RuntimeError((p.stderr or "grim failed").strip()[:200])
    return out


def _active_window_geometry():
    p = subprocess.run(["hyprctl", "activewindow", "-j"], capture_output=True, text=True, timeout=5)
    data = json.loads(p.stdout or "{}")
    at = data.get("at") or [0, 0]
    size = data.get("size") or [0, 0]
    if size[0] <= 0 or size[1] <= 0:
        return None
    return f"{at[0]},{at[1]} {size[0]}x{size[1]}"


@register(
    name="screenshot",
    kind="read",
    description="Capture the current screen (or the active window) and view it. Use when "
    "the user asks about what's on their screen, an error shown in a window, a UI, etc. "
    "Returns the image to you for analysis.",
    parameters={
        "type": "object",
        "properties": {
            "mode": {
                "type": "string",
                "enum": ["full", "window"],
                "description": "full = entire screen (default); window = the active window only",
            },
        },
    },
)
def tool_screenshot(args: dict) -> str:
    mode = (args.get("mode") or "full").lower()
    try:
        geometry = None
        if mode == "window":
            geometry = _active_window_geometry()
            if not geometry:
                mode = "full"   # no usable window geometry → fall back to full screen
        path = _grim(geometry)
    except Exception as e:
        return f"ERROR screenshot: {e}"
    return json.dumps({
        "mode": mode,
        "saved": path,
        "note": f"Screenshot captured ({mode}).",
        # generic hook: the turn loop attaches this image to the conversation so a
        # vision model can actually see it.
        "_attach_image": path,
    })
