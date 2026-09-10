"""list_dir — list the entries of a local directory."""

import os

from core import safe_path
from tools import register


@register(
    name="list_dir",
    kind="read",
    description="List the entries of a directory on the local system.",
    parameters={
        "type": "object",
        "properties": {
            "path": {"type": "string", "description": "Directory path (default current)"},
        },
        "required": ["path"],
    },
)
def tool_list_dir(args: dict) -> str:
    path = safe_path(args.get("path", "."))
    try:
        entries = sorted(os.listdir(path))
        lines = []
        for name in entries[:400]:
            full = os.path.join(path, name)
            tag = "/" if os.path.isdir(full) else ""
            lines.append(name + tag)
        return "\n".join(lines) if lines else "(empty directory)"
    except Exception as e:
        return f"ERROR listing {path}: {e}"
