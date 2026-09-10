"""read_file — return the contents of a local text file."""

from core import safe_path
from tools import register


@register(
    name="read_file",
    kind="read",
    description="Read the contents of a text file on the local system.",
    parameters={
        "type": "object",
        "properties": {
            "path": {"type": "string", "description": "Absolute or ~ path to the file"},
        },
        "required": ["path"],
    },
)
def tool_read_file(args: dict) -> str:
    path = safe_path(args.get("path", ""))
    max_bytes = int(args.get("max_bytes", 60000))
    try:
        with open(path, "r", errors="replace") as f:
            data = f.read(max_bytes + 1)
        if len(data) > max_bytes:
            data = data[:max_bytes] + "\n…[truncated]"
        return data if data else "(empty file)"
    except Exception as e:
        return f"ERROR reading {path}: {e}"
