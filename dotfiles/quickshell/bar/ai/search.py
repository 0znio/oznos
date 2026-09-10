"""
search — pluggable web-search backends.

Every backend takes (key, query, max_results) and returns a normalized dict:
    {"answer": str, "results": [{"title","url","content"}]}
so the web_search tool and the chat card render the same shape regardless of
which provider the user picked. Add a provider by writing a `_fetch` function
and adding an entry to PROVIDERS + _BACKENDS.

Keep PROVIDERS in sync with the picker list in SettingsApp.qml (the QML side
can't import this module, so the two lists are maintained together).
"""

import json
import urllib.parse
import urllib.request

# Ordered registry — id, display label, key-field placeholder, signup URL.
PROVIDERS = [
    {"id": "tavily",    "label": "Tavily",    "prefix": "tvly-…",       "url": "tavily.com"},
    {"id": "serper",    "label": "Serper",    "prefix": "API key",      "url": "serper.dev"},
    {"id": "serpapi",   "label": "SerpAPI",   "prefix": "API key",      "url": "serpapi.com"},
    {"id": "firecrawl", "label": "Firecrawl", "prefix": "fc-…",         "url": "firecrawl.dev"},
    {"id": "brave",     "label": "Brave",     "prefix": "subscription token", "url": "api.search.brave.com"},
]
PROVIDER_IDS = [p["id"] for p in PROVIDERS]


def _http(url, method="GET", headers=None, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, headers=headers or {}, method=method)
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode())


def _clip(s, n=600):
    return (s or "")[:n]


# ── backends ──────────────────────────────────────────────────────────────────
def _tavily(key, query, n):
    d = _http(
        "https://api.tavily.com/search", "POST",
        {"Content-Type": "application/json"},
        {"api_key": key, "query": query, "max_results": n,
         "search_depth": "basic", "include_answer": True},
    )
    return {
        "answer": _clip(d.get("answer"), 1200),
        "results": [{"title": r.get("title", ""), "url": r.get("url", ""),
                     "content": _clip(r.get("content", ""))}
                    for r in d.get("results", [])],
    }


def _serper(key, query, n):
    d = _http(
        "https://google.serper.dev/search", "POST",
        {"X-API-KEY": key, "Content-Type": "application/json"},
        {"q": query, "num": n},
    )
    ab = d.get("answerBox") or {}
    return {
        "answer": _clip(ab.get("answer") or ab.get("snippet") or ""),
        "results": [{"title": r.get("title", ""), "url": r.get("link", ""),
                     "content": _clip(r.get("snippet", ""))}
                    for r in (d.get("organic") or [])[:n]],
    }


def _serpapi(key, query, n):
    q = urllib.parse.urlencode({"engine": "google", "q": query, "api_key": key, "num": n})
    d = _http("https://serpapi.com/search.json?" + q)
    ab = d.get("answer_box") or {}
    return {
        "answer": _clip(ab.get("answer") or ab.get("snippet") or ab.get("result") or ""),
        "results": [{"title": r.get("title", ""), "url": r.get("link", ""),
                     "content": _clip(r.get("snippet", ""))}
                    for r in (d.get("organic_results") or [])[:n]],
    }


def _firecrawl(key, query, n):
    d = _http(
        "https://api.firecrawl.dev/v1/search", "POST",
        {"Authorization": "Bearer " + key, "Content-Type": "application/json"},
        {"query": query, "limit": n},
    )
    return {
        "answer": "",
        "results": [{"title": r.get("title", ""), "url": r.get("url", ""),
                     "content": _clip(r.get("description") or r.get("markdown") or "")}
                    for r in (d.get("data") or [])[:n]],
    }


def _brave(key, query, n):
    q = urllib.parse.urlencode({"q": query, "count": n})
    d = _http(
        "https://api.search.brave.com/res/v1/web/search?" + q, "GET",
        {"X-Subscription-Token": key, "Accept": "application/json"},
    )
    web = (d.get("web") or {}).get("results") or []
    return {
        "answer": "",
        "results": [{"title": r.get("title", ""), "url": r.get("url", ""),
                     "content": _clip(r.get("description", ""))}
                    for r in web[:n]],
    }


_BACKENDS = {
    "tavily": _tavily, "serper": _serper, "serpapi": _serpapi,
    "firecrawl": _firecrawl, "brave": _brave,
}


def label_for(provider_id):
    for p in PROVIDERS:
        if p["id"] == provider_id:
            return p["label"]
    return provider_id


def run_search(provider_id, key, query, max_results=5):
    fn = _BACKENDS.get(provider_id)
    if not fn:
        return {"error": "unknown search provider '%s'" % provider_id}
    try:
        out = fn(key, query, int(max_results or 5))
        out["query"] = query
        return out
    except Exception as e:  # network / auth / shape errors → surfaced to the model
        return {"error": "%s search failed: %s" % (label_for(provider_id), e)}
