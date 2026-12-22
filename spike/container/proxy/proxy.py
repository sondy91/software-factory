#!/usr/bin/env python3
"""Allowlist forward proxy for the container worker spike.

CONNECT-only tunneling plus absolute-form HTTP. Hosts not on the
allowlist are refused before any upstream connection is made.
Allowlist via EGRESS_ALLOWLIST: comma-separated exact hosts or
*.suffix entries (e.g. *.openai.com).
"""
import os
import socket
import socketserver
import sys
import threading

PORT = int(os.environ.get("EGRESS_PORT", "3128"))
# Entries are exact hosts, *.suffix hosts, or host:port (port pins the
# entry to one port, e.g. host.docker.internal:8000).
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


def allowed(host: str, port: int = 443) -> bool:
    host = host.lower()
    for entry in ALLOWLIST:
        entry_host, sep, entry_port = entry.rpartition(":")
        if sep and entry_port.isdigit():
            if port != int(entry_port):
                continue
            pattern = entry_host
        else:
            pattern = entry
        if pattern.startswith("*."):
            if host.endswith(pattern[1:]):
                return True
        elif host == pattern:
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
            request = self.request.recv(65536)
        except OSError:
            return
        if not request:
            return
        head, _, rest = request.partition(b"\r\n\r\n")
        lines = head.split(b"\r\n")
        try:
            method, target, _version = lines[0].decode("latin-1").split(" ", 2)
        except (ValueError, IndexError):
            self.request.sendall(b"HTTP/1.1 400 Bad Request\r\n\r\n")
            return

        if method.upper() == "CONNECT":
            host, _, port = target.rpartition(":")
            port = int(port or 443)
        elif "://" in target:
            authority = target.split("/")[2]
            host, sep, port_str = authority.rpartition(":")
            port = int(port_str) if sep and port_str.isdigit() else 80
        else:
            self.request.sendall(b"HTTP/1.1 400 Bad Request\r\n\r\n")
            return

        if not allowed(host, port):
            log(f"DENY {method} {host}")
            self.request.sendall(b"HTTP/1.1 403 Forbidden\r\n\r\n")
            return

        log(f"ALLOW {method} {host}:{port}")
        try:
            upstream = socket.create_connection((host, port), timeout=10)
        except OSError as exc:
            log(f"UPSTREAM-FAIL {host}: {exc}")
            self.request.sendall(b"HTTP/1.1 502 Bad Gateway\r\n\r\n")
            return

        if method.upper() == "CONNECT":
            self.request.sendall(b"HTTP/1.1 200 Connection Established\r\n\r\n")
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
