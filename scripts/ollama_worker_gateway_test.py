#!/usr/bin/env python3
"""Local protocol tests for the experimental Ollama worker gateway."""
import http.client
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import threading
import unittest

from ollama_worker_gateway import Handler


class Upstream(BaseHTTPRequestHandler):
    requests = []

    def log_message(self, _format, *_args):
        pass

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.requests.append((self.path, body, self.headers.get("Authorization")))
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(b'{"fixture":"ok"}')


class GatewayTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.upstream = HTTPServer(("127.0.0.1", 0), Upstream)
        handler = type("FixtureHandler", (Handler,), {"model": "local-model", "upstream_host": "127.0.0.1", "upstream_port": cls.upstream.server_port})
        cls.gateway = HTTPServer(("127.0.0.1", 0), handler)
        for server in (cls.upstream, cls.gateway):
            threading.Thread(target=server.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        for server in (cls.upstream, cls.gateway):
            server.shutdown()
            server.server_close()

    def request(self, path, body):
        connection = http.client.HTTPConnection("127.0.0.1", self.gateway.server_port, timeout=3)
        connection.request("POST", path, json.dumps(body), {"Authorization": "synthetic-credential"})
        response = connection.getresponse()
        status, data = response.status, response.read()
        connection.close()
        return status, data

    def test_forwards_only_allowed_model_without_auth_header(self):
        status, data = self.request("/v1/chat/completions", {"model": "local-model", "messages": []})
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(data), {"fixture": "ok"})
        path, payload, authorization = Upstream.requests[-1]
        self.assertEqual(path, "/v1/chat/completions")
        self.assertEqual(payload["max_tokens"], 1024)
        self.assertIsNone(authorization)
        status, _ = self.request("/v1/chat/completions", {"model": "local-model", "max_completion_tokens": 512})
        self.assertEqual(status, 200)
        self.assertEqual(Upstream.requests[-1][1]["max_tokens"], 512)
        self.assertNotIn("max_completion_tokens", Upstream.requests[-1][1])
        status, _ = self.request("/v1/responses", {"model": "local-model", "input": "synthetic"})
        self.assertEqual(status, 200)
        path, payload, authorization = Upstream.requests[-1]
        self.assertEqual(path, "/v1/responses")
        self.assertEqual(payload["max_output_tokens"], 1024)
        self.assertIsNone(authorization)

    def test_rejects_other_endpoints_models_and_unbounded_output(self):
        for path, body, expected in [
            ("/api/delete", {"model": "local-model"}, 404),
            ("/v1/chat/completions?x=1", {"model": "local-model"}, 404),
            ("/v1/chat/completions", {"model": "other"}, 400),
            ("/v1/chat/completions", {"model": "local-model", "max_tokens": 1025}, 400),
            ("/v1/chat/completions", {"model": "local-model", "max_completion_tokens": 999999}, 400),
            ("/v1/responses", {"model": "other"}, 400),
            ("/v1/responses", {"model": "local-model", "max_output_tokens": 1025}, 400),
            ("/v1/responses?x=1", {"model": "local-model"}, 404),
        ]:
            with self.subTest(path=path, body=body):
                self.assertEqual(self.request(path, body)[0], expected)


if __name__ == "__main__":
    unittest.main()
