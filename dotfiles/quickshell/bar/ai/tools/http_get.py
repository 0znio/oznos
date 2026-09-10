"""
http_get — fetch a URL and return its readable text.

For HTML, strips scripts/styles/tags down to visible text (stdlib html.parser, no
deps) and grabs the <title>. For JSON/plain responses, returns the body as-is.
Returns structured JSON so the UI can render a link card.
"""

import re
import json
import urllib.request
from html.parser import HTMLParser

from tools import register


class _Readable(HTMLParser):
    """Collect visible text + the document title, dropping non-content tags."""
    _DROP = {"script", "style", "noscript", "head", "svg"}

    def __init__(self):
        super().__init__()
        self.parts = []
        self.title = ""
        self._skip = 0
        self._in_title = False

    def handle_starttag(self, tag, attrs):
        if tag in self._DROP:
            self._skip += 1
        if tag == "title":
            self._in_title = True

    def handle_endtag(self, tag):
        if tag in self._DROP and self._skip > 0:
            self._skip -= 1
        if tag == "title":
            self._in_title = False

    def handle_data(self, data):
        if self._in_title:
            self.title += data
            return
        if self._skip:
            return
        t = data.strip()
        if t:
            self.parts.append(t)


@register(
    name="http_get",
    kind="read",
    description="Fetch a web page or HTTP(S) API URL and return its text. For HTML pages "
    "the readable text is extracted (tags stripped). Use to read the contents of a specific "
    "URL the user names or pastes; for general questions use web_search instead.",
    parameters={
        "type": "object",
        "properties": {
            "url": {"type": "string", "description": "The URL to fetch (http or https)"},
        },
        "required": ["url"],
    },
)
def tool_http_get(args: dict) -> str:
    url = (args.get("url") or "").strip()
    if not url:
        return "ERROR: no url"
    if not re.match(r"^https?://", url, re.I):
        url = "https://" + url
    try:
        req = urllib.request.Request(url, headers={
            "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) quickshell-ai/1.0",
            "Accept": "text/html,application/json,*/*",
        })
        with urllib.request.urlopen(req, timeout=25) as resp:
            ctype = (resp.headers.get("Content-Type") or "").lower()
            raw = resp.read(3_000_000)   # cap at ~3 MB
        body = raw.decode("utf-8", "replace")
        is_html = "html" in ctype or body.lstrip()[:1] == "<"
        if is_html:
            p = _Readable()
            p.feed(body)
            text = "\n".join(p.parts)
            return json.dumps({"url": url, "title": p.title.strip(), "text": text[:20000]})
        return json.dumps({"url": url, "title": "", "text": body[:20000]})
    except Exception as e:
        return f"ERROR http_get: {e}"
