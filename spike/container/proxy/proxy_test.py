#!/usr/bin/env python3
"""Raw-socket tests for proxy.py: port pinning, non-global IP rejection,
split headers, pipelined CONNECT payloads, and malformed targets."""
import socket
import socketserver
import threading
import types
import unittest
from unittest import mock

import proxy


def stubbed_socket(getaddrinfo_result, echo_port):
    """Proxy-only view of the socket module. Patching the real module would
    also hijack client-side resolution, so copy its namespace and stub the
    two calls the handler makes."""
    ns = types.SimpleNamespace(**vars(socket))
    ns.getaddrinfo = lambda *args, **kwargs: getaddrinfo_result
    ns.create_connection = lambda addr, timeout=None: socket.create_connection(
        ("127.0.0.1", echo_port), timeout=5
    )
    return ns


class EchoServer(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(self):
        super().__init__(("127.0.0.1", 0), EchoHandler)
        self.received = bytearray()
        self.lock = threading.Lock()

    def record(self, data: bytes) -> None:
        with self.lock:
            self.received += data


class EchoHandler(socketserver.BaseRequestHandler):
    def handle(self):
        while True:
            data = self.request.recv(65536)
            if not data:
                return
            self.server.record(data)
            self.request.sendall(data)


def recv_response(sock: socket.socket) -> bytes:
    data = b""
    while b"\r\n\r\n" not in data:
        chunk = sock.recv(4096)
        if not chunk:
            break
        data += chunk
    return data


class ProxyTest(unittest.TestCase):
    def setUp(self):
        proxy.ALLOWLIST = ["api.openai.com", "example.test", "127.0.0.1", "169.254.169.254"]
        self.server = proxy.ThreadingProxy(("127.0.0.1", 0), proxy.ProxyHandler)
        self.port = self.server.server_address[1]
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.echo = EchoServer()
        threading.Thread(target=self.echo.serve_forever, daemon=True).start()

    def tearDown(self):
        self.server.shutdown()
        self.echo.shutdown()

    def connect(self) -> socket.socket:
        sock = socket.create_connection(("127.0.0.1", self.port), timeout=5)
        sock.settimeout(5)
        return sock

    def test_connect_non_443_port_denied(self):
        with self.connect() as sock:
            sock.sendall(b"CONNECT api.openai.com:22 HTTP/1.1\r\nHost: api.openai.com:22\r\n\r\n")
            self.assertIn(b"403", recv_response(sock))

    def test_loopback_resolved_ip_denied(self):
        with self.connect() as sock:
            sock.sendall(b"CONNECT 127.0.0.1:443 HTTP/1.1\r\n\r\n")
            self.assertIn(b"403", recv_response(sock))

    def test_link_local_resolved_ip_denied(self):
        with self.connect() as sock:
            sock.sendall(b"CONNECT 169.254.169.254:443 HTTP/1.1\r\n\r\n")
            self.assertIn(b"403", recv_response(sock))

    def test_split_header_is_reassembled(self):
        # Header split across two TCP segments must not produce a 400.
        with self.connect() as sock:
            sock.sendall(b"CONNECT 127.0.0.1:443 HTTP/1.1\r\n")
            sock.sendall(b"Host: 127.0.0.1:443\r\n\r\n")
            self.assertIn(b"403", recv_response(sock))

    def test_bad_port_returns_400(self):
        with self.connect() as sock:
            sock.sendall(b"CONNECT example.test:abc HTTP/1.1\r\n\r\n")
            self.assertIn(b"400", recv_response(sock))

    def test_falls_through_to_second_resolved_address(self):
        first = ("93.184.216.34", 443)
        second = ("8.8.8.8", 443)
        echo_port = self.echo.server_address[1]

        def create_connection(addr, timeout=None):
            if addr == first:
                raise OSError("first address unreachable")
            return socket.create_connection(("127.0.0.1", echo_port), timeout=5)

        ns = types.SimpleNamespace(**vars(socket))
        ns.getaddrinfo = lambda *args, **kwargs: [
            (socket.AF_INET, socket.SOCK_STREAM, 6, "", first),
            (socket.AF_INET, socket.SOCK_STREAM, 6, "", second),
        ]
        ns.create_connection = create_connection

        sock = self.connect()
        try:
            with mock.patch.object(proxy, "socket", ns):
                sock.sendall(
                    b"CONNECT example.test:443 HTTP/1.1\r\nHost: example.test:443\r\n\r\n"
                )
                self.assertIn(b"200", recv_response(sock))
        finally:
            sock.close()

    def test_oversized_header_returns_431(self):
        with self.connect() as sock:
            sock.sendall(b"CONNECT example.test:443 HTTP/1.1\r\nX-Pad: " + b"a" * 70000)
            self.assertIn(b"431", recv_response(sock))

    def test_pipelined_bytes_forwarded_after_connect_200(self):
        public = ("93.184.216.34", 443)  # public IP: passes is_global check
        sock = self.connect()
        try:
            with mock.patch.object(
                proxy,
                "socket",
                stubbed_socket(
                    [(socket.AF_INET, socket.SOCK_STREAM, 6, "", public)],
                    self.echo.server_address[1],
                ),
            ):
                sock.sendall(
                    b"CONNECT example.test:443 HTTP/1.1\r\nHost: example.test:443\r\n\r\n"
                    b"TLS-RECORD-BYTES"
                )
                self.assertIn(b"200", recv_response(sock))
                sock.sendall(b"SECOND")
                echoed = b""
                while b"SECOND" not in echoed:
                    echoed += sock.recv(4096)
                self.assertIn(b"TLS-RECORD-BYTES", bytes(self.echo.received))
                self.assertIn(b"SECOND", bytes(self.echo.received))
        finally:
            sock.close()


if __name__ == "__main__":
    unittest.main()
