"""write_file — create or overwrite a local text file."""

import os

from core import safe_path
from tools import register


@register(
    name="write_file",
    kind="exec",
    description="Write (create or overwrite) a text file on the local system.",
    parameters={
        "type": "object",
        "properties": {
            "path": {"type": "string", "description": "Absolute or ~ path to write"},
            "content": {"type": "string", "description": "Full file contents"},
        },
        "required": ["path", "content"],
    },
)
def tool_write_file(args: dict) -> str:
    path = safe_path(args.get("path", ""))
    content = args.get("content", "")
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            f.write(content)
        return f"wrote {len(content)} bytes to {path}"
    except Exception as e:
        return f"ERROR write_file: {e}"
