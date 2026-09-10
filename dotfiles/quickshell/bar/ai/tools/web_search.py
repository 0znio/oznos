"""web_search — web search via the user's selected provider (Tavily / Serper /
SerpAPI / Firecrawl / Brave). Returns a synthesized answer (when the provider
offers one) plus source snippets, normalized across providers."""

import json

from keystore import search_key
from search import run_search, label_for
from tools import register


@register(
    name="web_search",
    kind="read",
    description="Search the web for CURRENT or real-time information. Use this "
    "ONLY when the answer needs up-to-date data (recent events, prices, today's facts) or "
    "when the user explicitly asks you to search — NOT for general knowledge, explanations, "
    "or coding help you can already answer yourself. Returns a synthesized answer plus "
    "source snippets.",
    parameters={
        "type": "object",
        "properties": {
            "query": {"type": "string", "description": "The search query"},
            "max_results": {"type": "integer", "description": "How many results (default 5)"},
        },
        "required": ["query"],
    },
)
def tool_web_search(args: dict) -> str:
    from config import load_settings
    settings = load_settings()
    # honor the in-chat web-search toggle (default on); off → refuse, model uses own knowledge
    if settings.get("aiWebSearch", True) is False:
        return "Web search is currently disabled by the user. Answer from your own knowledge instead."

    provider = settings.get("aiSearchProvider", "tavily") or "tavily"
    key = search_key(provider)
    if not key:
        return ("ERROR: no %s API key set (Settings → AI → Web search)."
                % label_for(provider))

    out = run_search(provider, key, args.get("query", ""), args.get("max_results", 5))
    if out.get("error"):
        return "ERROR web_search: " + out["error"]
    # Structured JSON so the UI can render a rich card; the model reads it fine too.
    return json.dumps({
        "provider": provider,
        "query": out.get("query", args.get("query", "")),
        "answer": out.get("answer", ""),
        "results": out.get("results", []),
    })
