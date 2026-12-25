#!/usr/bin/env python3
"""Allowlist forward proxy for the container worker spike.

CONNECT-only tunneling plus absolute-form HTTP. Hosts not on the
allowlist are refused before any upstream connection is made.
Allowlist via EGRESS_ALLOWLIST: comma-separated exact hosts or
*.suffix entries (e.g. *.openai.com).
"""
import ipaddress
import os
import socket
import socketserver
import sys
import threading

PORT = int(os.environ.get("EGRESS_PORT", "3128"))
ALLOWLIST = [
    entry.strip().lower()
    for entry in os.environ.get(
        "EGRESS_ALLOWLIST",
        "chatgpt.com,api.openai.com,auth.openai.com,*.openai.com,"
        "github.com,api.github.com,objects.githubusercontent.com,registry.npmjs.org,"
        "host.docker.internal:8000,host.docker.internal:11434",
    ).split(",")
    if entry.strip()
]


def allowed(host: str, port: int, method: str) -> bool:
    """Allow only pinned ports, or 443 for CONNECT / 80 for absolute-form
    on unpinned entries. An allowlisted host must not become a tunnel to
    arbitrary ports (e.g. CONNECT api.openai.com:22). Entries may be
    exact hosts, *.suffix hosts, or host:port (port pins the entry)."""
    host = host.lower()
    for entry in ALLOWLIST:
        entry_host, sep, entry_port = entry.rpartition(":")
        if sep and entry_port.isdigit():
            if host != entry_host or port != int(entry_port):
                continue
            return True
        if method.upper() == "CONNECT" and port != 443:
            continue
        if method.upper() != "CONNECT" and port != 80:
            continue
        if entry.startswith("*."):
            if host.endswith(entry[1:]):
                return True
        elif host == entry:
            return True
    return False


def log(message: str) -> None:
    print(f"egress-proxy: {message}", flush=True)


def pipe(src, dst):
    try:
        while True:
            data = src.recv(65536)
            if not data:
                break
            dst.sendall(data)
    except OSError:
        pass
    finally:
        try:
            dst.shutdown(socket.SHUT_WR)
        except OSError:
            pass


class ProxyHandler(socketserver.BaseRequestHandler):
    def handle(self):
        try:
            self.request.settimeout(10)
            request = b""
            while b"\r\n\r\n" not in request:
                if len(request) > 65536:
                    self.request.sendall(b"HTTP/1.1 431 Request Header Fields Too Large\r\n\r\n")
                    return
                chunk = self.request.recv(65536)
                if not chunk:
                    return
                request += chunk
        except OSError:
            return
        head, _, rest = request.partition(b"\r\n\r\n")
        lines = head.split(b"\r\n")
        try:
            method, target, _version = lines[0].decode("latin-1").split(" ", 2)
        except (ValueError, IndexError):
            self.request.sendall(b"HTTP/1.1 400 Bad Request\r\n\r\n")
            return

        try:
            if method.upper() == "CONNECT":
                host, sep, port_str = target.rpartition(":")
                if not sep or not port_str.isdigit():
                    raise ValueError("CONNECT target needs host:port")
                port = int(port_str)
            elif "://" in target:
                authority = target.split("/")[2]
                host, sep, port_str = authority.rpartition(":")
                port = int(port_str) if sep and port_str.isdigit() else 80
            else:
                self.request.sendall(b"HTTP/1.1 400 Bad Request\r\n\r\n")
                return
        except (ValueError, IndexError):
            self.request.sendall(b"HTTP/1.1 400 Bad Request\r\n\r\n")
            return

        if not allowed(host, port, method):
            log(f"DENY {method} {host}:{port}")
            self.request.sendall(b"HTTP/1.1 403 Forbidden\r\n\r\n")
            return

        log(f"ALLOW {method} {host}:{port}")
        try:
            resolved = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
        except OSError as exc:
            log(f"UPSTREAM-FAIL {host}: {exc}")
            self.request.sendall(b"HTTP/1.1 502 Bad Gateway\r\n\r\n")
            return
        # Reject private/loopback/link-local/reserved destinations so an
        # allowlisted name cannot be rebound to internal services.
        addresses = []
        for _family, _type, _proto, _canon, sockaddr in resolved:
            try:
                addr = ipaddress.ip_address(sockaddr[0])
            except ValueError:
                continue
            if not addr.is_global:
                log(f"DENY {method} {host}:{port} (non-global {addr})")
                self.request.sendall(b"HTTP/1.1 403 Forbidden\r\n\r\n")
                return
            addresses.append((sockaddr[0], sockaddr[1]))
        if not addresses:
            self.request.sendall(b"HTTP/1.1 502 Bad Gateway\r\n\r\n")
            return
        upstream = None
        last_error = None
        for address in addresses:
            try:
                upstream = socket.create_connection(address, timeout=10)
                break
            except OSError as exc:
                last_error = exc
        if upstream is None:
            log(f"UPSTREAM-FAIL {host}: {last_error}")
            self.request.sendall(b"HTTP/1.1 502 Bad Gateway\r\n\r\n")
            return

        if method.upper() == "CONNECT":
            self.request.sendall(b"HTTP/1.1 200 Connection Established\r\n\r\n")
            # Forward any bytes the client already pipelined past the
            # header terminator (e.g. the first TLS record).
            if rest:
                upstream.sendall(rest)
        else:
            upstream.sendall(request)

        threads = [
            threading.Thread(target=pipe, args=(self.request, upstream), daemon=True),
            threading.Thread(target=pipe, args=(upstream, self.request), daemon=True),
        ]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join()


class ThreadingProxy(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True


if __name__ == "__main__":
    log(f"listening on {PORT} allowlist={ALLOWLIST}")
    ThreadingProxy(("0.0.0.0", PORT), ProxyHandler).serve_forever()
