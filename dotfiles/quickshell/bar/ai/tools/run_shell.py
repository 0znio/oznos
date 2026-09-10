"""run_shell — run a bash command and return structured stdout/stderr/exit."""

import json
import subprocess

from core import HOME, safe_path
from tools import register


@register(
    name="run_shell",
    kind="exec",
    description="Run a shell command on the user's Linux system and return its "
    "stdout/stderr. Use for inspecting or changing the system when asked.",
    parameters={
        "type": "object",
        "properties": {
            "command": {"type": "string", "description": "The bash command to run"},
            "cwd": {"type": "string", "description": "Working directory (optional)"},
        },
        "required": ["command"],
    },
)
def tool_run_shell(args: dict) -> str:
    cmd = args.get("command", "")
    if not cmd.strip():
        return "ERROR: empty command"
    cwd = args.get("cwd")
    cwd = safe_path(cwd) if cwd else HOME
    try:
        proc = subprocess.run(
            ["bash", "-lc", cmd],
            cwd=cwd,
            capture_output=True,
            text=True,
            timeout=int(args.get("timeout", 120)),
        )
        # structured so the UI can render a terminal-style card; the model reads it fine
        return json.dumps({
            "command": cmd,
            "exit": proc.returncode,
            "stdout": (proc.stdout or "")[:30000],
            "stderr": (proc.stderr or "")[:6000],
        })
    except subprocess.TimeoutExpired:
        return json.dumps({"command": cmd, "exit": 124, "stdout": "", "stderr": "command timed out"})
    except Exception as e:
        return f"ERROR run_shell: {e}"
