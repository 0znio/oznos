"""
python_eval — run Python 3 code in an ephemeral working directory.

The cwd lives under the scratch dir (XDG_RUNTIME_DIR/quickshell-ai/pyeval), which is
tmpfs and cleared by the OS on logout/reboot — so anything the code writes there is
temporary "unless specified otherwise" (the user can ask the code to write elsewhere,
e.g. into ~/). Returns structured JSON so the UI can render a terminal-style card.
"""

import os
import json
import subprocess

from core import SCRATCH_DIR
from tools import register

PYEVAL_DIR = os.path.join(SCRATCH_DIR, "pyeval")


@register(
    name="python_eval",
    kind="exec",
    description="Execute Python 3 code and return its stdout/stderr. Runs in an ephemeral "
    "working directory that is wiped when the user logs out or reboots, so files it writes "
    "there are temporary unless the user explicitly saves elsewhere (e.g. under ~/). Use for "
    "calculations, data wrangling, quick scripts. print() to produce output.",
    parameters={
        "type": "object",
        "properties": {
            "code": {"type": "string", "description": "Python 3 source to execute"},
            "timeout": {"type": "integer", "description": "Max seconds to run (default 30)"},
        },
        "required": ["code"],
    },
)
def tool_python_eval(args: dict) -> str:
    code = args.get("code", "")
    if not code.strip():
        return "ERROR: empty code"
    os.makedirs(PYEVAL_DIR, exist_ok=True)
    try:
        proc = subprocess.run(
            ["python3", "-c", code],
            cwd=PYEVAL_DIR,
            capture_output=True,
            text=True,
            timeout=int(args.get("timeout", 30)),
        )
        return json.dumps({
            "code": code,
            "exit": proc.returncode,
            "stdout": (proc.stdout or "")[:30000],
            "stderr": (proc.stderr or "")[:6000],
        })
    except subprocess.TimeoutExpired:
        return json.dumps({"code": code, "exit": 124, "stdout": "", "stderr": "code timed out"})
    except Exception as e:
        return f"ERROR python_eval: {e}"
