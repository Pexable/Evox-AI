from typing import Any, Dict
import httpx


async def execute_dynamic_tool(tool: Dict[str, Any], arguments: Dict[str, Any]) -> Dict[str, Any]:
    """Executes either an internal/device handler or an external HTTP webhook tool registered by Admin."""
    if not tool.get("enabled", True):
        return {"ok": False, "error": f"Tool '{tool['name']}' is currently disabled by Admin."}

    url: str = tool["endpoint_url"]
    method: str = tool.get("method", "POST").upper()

    if url.startswith("device://") or url.startswith("internal://"):
        return {
            "ok": True,
            "execution_type": "client_or_internal_dispatch",
            "tool": tool["name"],
            "target": url,
            "required_permission": tool.get("required_permission"),
            "arguments": arguments,
        }

    if not (url.startswith("http://") or url.startswith("https://")):
        return {"ok": False, "error": f"Unsupported endpoint scheme in '{url}'."}

    headers = {"Content-Type": "application/json", **(tool.get("headers_json") or {})}
    try:
        async with httpx.AsyncClient(timeout=15.0) as client:
            if method == "GET":
                resp = await client.get(url, params=arguments, headers=headers)
            else:
                resp = await client.request(method, url, json=arguments, headers=headers)
            try:
                body = resp.json()
            except Exception:
                body = resp.text[:1000]
            return {
                "ok": 200 <= resp.status_code < 300,
                "status_code": resp.status_code,
                "tool": tool["name"],
                "response": body,
            }
    except Exception as exc:
        return {"ok": False, "tool": tool["name"], "error": str(exc)}
