"""Safe outgoing calls for server-side tools (protection against SSRF).

SSRF = tricking the server into calling its own private network (the router, the database,
cloud secrets, other phones on the Wi-Fi). Defences used here, from the OWASP cheat sheet:

1. only http(s), and https unless the owner switched private networks on,
2. the host name is resolved by us and EVERY address must be a public one,
3. we connect to the address we checked (so a DNS trick cannot swap it afterwards);
   the original host name is still used for the Host header and the TLS certificate check,
4. redirects are never followed,
5. a short timeout and a size cap on the answer.
"""
import ipaddress
import socket
from collections.abc import Callable
from urllib.parse import urlparse

import httpx


class UnsafeUrl(Exception):
    """The address is not allowed. The message is safe to show to the owner."""


Resolver = Callable[[str, int], list[str]]


def _default_resolver(host: str, port: int) -> list[str]:
    try:
        infos = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
    except socket.gaierror:
        raise UnsafeUrl("The host name could not be found.")
    return list({info[4][0] for info in infos})


def _is_allowed_ip(text: str, allow_private: bool) -> bool:
    ip = ipaddress.ip_address(text.split("%", 1)[0])
    if isinstance(ip, ipaddress.IPv6Address) and ip.ipv4_mapped is not None:
        ip = ip.ipv4_mapped  # ::ffff:127.0.0.1 is really 127.0.0.1
    if ip.is_multicast or ip.is_unspecified or ip.is_link_local:
        return False  # link-local includes the cloud metadata address 169.254.169.254
    if allow_private:
        return True  # owner opted in (e.g. a robot on the home Wi-Fi)
    return ip.is_global


def check_url(
    url: str, *, allow_private: bool = False, resolver: Resolver | None = None
) -> tuple[str, str, int, list[str]]:
    """Returns (scheme, host, port, safe addresses) or raises UnsafeUrl."""
    parsed = urlparse(url)
    scheme = parsed.scheme.lower()
    if scheme not in ("http", "https"):
        raise UnsafeUrl("Only http and https addresses are allowed.")
    if scheme == "http" and not allow_private:
        raise UnsafeUrl("Only https addresses are allowed.")
    if parsed.username or parsed.password or not parsed.hostname:
        raise UnsafeUrl("The address is not valid.")
    host = parsed.hostname
    try:
        port = parsed.port or (443 if scheme == "https" else 80)
    except ValueError:
        raise UnsafeUrl("The address is not valid.")

    try:
        addresses = [str(ipaddress.ip_address(host))]  # the host is already an IP
    except ValueError:
        addresses = (resolver or _default_resolver)(host, port)
    if not addresses:
        raise UnsafeUrl("The host name could not be found.")
    for address in addresses:
        try:
            allowed = _is_allowed_ip(address, allow_private)
        except ValueError:
            raise UnsafeUrl("The host resolved to an invalid address.")
        if not allowed:
            raise UnsafeUrl("This address points to a private or internal network.")
    return scheme, host, port, addresses


def fetch(
    method: str,
    url: str,
    *,
    params: dict[str, str] | None = None,
    json_body: dict | None = None,
    headers: dict[str, str] | None = None,
    timeout: float = 10.0,
    max_bytes: int = 20_000,
    allow_private: bool = False,
    resolver: Resolver | None = None,
    transport: httpx.BaseTransport | None = None,
) -> tuple[int, str]:
    """Calls the address safely. Returns (status code, first max_bytes of the body as text).

    Raises UnsafeUrl (blocked) or httpx.HTTPError (network problem).
    """
    scheme, host, port, addresses = check_url(url, allow_private=allow_private, resolver=resolver)
    parsed = urlparse(url)
    ip = addresses[0]
    shown_ip = f"[{ip}]" if ":" in ip else ip
    default_port = 443 if scheme == "https" else 80
    netloc = shown_ip if port == default_port else f"{shown_ip}:{port}"
    target = parsed._replace(netloc=netloc).geturl()

    host_header = host if port == default_port else f"{host}:{port}"
    send_headers = {"Host": host_header, "Accept": "application/json, text/plain;q=0.9, */*;q=0.1"}
    send_headers.update(headers or {})

    with httpx.Client(timeout=timeout, follow_redirects=False, transport=transport) as client:
        request = client.build_request(
            method,
            target,
            params=params,
            json=json_body,
            headers=send_headers,
            # TLS certificate is checked against the real host name, not the IP.
            extensions={"sni_hostname": host},
        )
        response = client.send(request, stream=True)
        try:
            chunks: list[bytes] = []
            size = 0
            for chunk in response.iter_bytes():
                chunks.append(chunk)
                size += len(chunk)
                if size >= max_bytes:
                    break
            body = b"".join(chunks)[:max_bytes].decode("utf-8", errors="replace")
            return response.status_code, body
        finally:
            response.close()
