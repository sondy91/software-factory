#!/usr/bin/env python3
"""Experimental single-model gateway for disposable isolated worker fixtures.

Only selected model inference endpoints reach the fixed host Ollama endpoint.
This is not enabled for Factory dispatch and does not provide a security
boundary by itself; network isolation must prevent direct host access.
"""
import argparse
import http.client
from http.server import BaseHTTPRequestHandler, HTTPServer
import json

MAX_BODY = 1024 * 1024
MAX_OUTPUT_TOKENS = 1024


class Handler(BaseHTTPRequestHandler):
    model = None
    upstream_host = "host.docker.internal"
    upstream_port = 11434
    protocol_version = "HTTP/1.0"

    def log_message(self, _format, *_args):
        pass

    def setup(self):
        super().setup()
        self.connection.settimeout(10)

    def do_POST(self):
        if self.path not in ("/v1/chat/completions", "/v1/responses"):
            self.send_error(404)
            return
        length = self.headers.get("Content-Length", "")
        if self.headers.get("Transfer-Encoding") or not length.isdigit() or not 0 < int(length) <= MAX_BODY:
            self.send_error(413)
            return
        try:
            payload = json.loads(self.rfile.read(int(length)))
            if not isinstance(payload, dict) or payload.get("model") != self.model:
                raise ValueError("model not allowed")
            limits = [payload[key] for key in ("max_tokens", "max_completion_tokens", "max_output_tokens") if key in payload]
            if any(type(limit) is not int or not 1 <= limit <= MAX_OUTPUT_TOKENS for limit in limits):
                raise ValueError("invalid token limit")
            for key in ("max_tokens", "max_completion_tokens", "max_output_tokens"):
                payload.pop(key, None)
            limit_key = "max_output_tokens" if self.path == "/v1/responses" else "max_tokens"
            payload[limit_key] = min(limits, default=MAX_OUTPUT_TOKENS)
            body = json.dumps(payload).encode("utf-8")
        except (ValueError, UnicodeError):
            self.send_error(400)
            return

        connection = http.client.HTTPConnection(self.upstream_host, self.upstream_port, timeout=60)
        try:
            connection.request("POST", self.path, body, {"Content-Type": "application/json"})
            response = connection.getresponse()
            self.send_response(response.status)
            self.send_header("Content-Type", response.getheader("Content-Type", "application/json"))
            self.send_header("Connection", "close")
            self.end_headers()
            while True:
                chunk = response.read(4096)
                if not chunk:
                    break
                self.wfile.write(chunk)
                self.wfile.flush()
        except (OSError, http.client.HTTPException):
            self.close_connection = True
        finally:
            connection.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", required=True)
    parser.add_argument("--port", type=int, default=8788)
    args = parser.parse_args()
    if not args.model or len(args.model) > 200 or not 1 <= args.port <= 65535:
        parser.error("invalid model or port")
    Handler.model = args.model
    HTTPServer(("0.0.0.0", args.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
