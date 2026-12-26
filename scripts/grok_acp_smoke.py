#!/usr/bin/env python3
"""Run a synthetic Grok ACP smoke, not a Factory worker dispatch."""

import argparse
import json
import os
from pathlib import Path
import selectors
import shutil
import signal
import subprocess
import sys
import tempfile
import time


class AcpProbe:
    def __init__(self, process, deadline):
        self.process = process
        self.deadline = deadline
        self.buffer = b""
        self.text = ""
        self.selector = selectors.DefaultSelector()
        self.selector.register(process.stdout, selectors.EVENT_READ)

    def send(self, message):
        self.process.stdin.write((json.dumps(message) + "\n").encode())
        self.process.stdin.flush()

    def request(self, number, method, params):
        self.send({"jsonrpc": "2.0", "id": number, "method": method, "params": params})
        while time.monotonic() < self.deadline:
            while b"\n" in self.buffer:
                line, self.buffer = self.buffer.split(b"\n", 1)
                event = json.loads(line)
                if event.get("method") == "session/update":
                    update = event.get("params", {}).get("update", {})
                    if update.get("sessionUpdate") == "agent_message_chunk":
                        self.text += update.get("content", {}).get("text", "")
                        if len(self.text) > 65536:
                            raise ValueError("ACP response exceeds limit")
                if "method" in event and "id" in event:
                    self.send({"jsonrpc": "2.0", "id": event["id"], "error": {"code": -32601, "message": "Client operations are disabled"}})
                if event.get("id") == number and "method" not in event:
                    if "error" in event or not isinstance(event.get("result"), dict):
                        raise ValueError("Grok rejected an ACP request")
                    return event["result"]
            if not self.selector.select(max(0, self.deadline - time.monotonic())):
                break
            chunk = os.read(self.process.stdout.fileno(), 65536)
            if not chunk:
                break
            self.buffer += chunk
            if len(self.buffer) > 1048576:
                raise ValueError("ACP record exceeds 1 MiB")
        raise TimeoutError("Grok ACP request timed out or exited")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--confirm-included-only", action="store_true", help="Confirm auto top-up is off and included allowance remains")
    parser.add_argument("--timeout", type=int, default=90)
    args = parser.parse_args()
    if not args.confirm_included_only:
        parser.error("confirm auto top-up is off and included allowance remains before this model request")
    if not 1 <= args.timeout <= 300:
        parser.error("timeout must be 1–300 seconds")
    executable = shutil.which("grok")
    profile = Path.home() / ".software-factory" / "grok"
    if not executable or not profile.is_dir() or not (profile / "auth.json").is_file():
        parser.error("installed Grok and an authenticated dedicated Factory profile are required")

    with tempfile.TemporaryDirectory(prefix="factory-grok-acp-") as directory:
        env = {"PATH": os.environ.get("PATH", ""), "HOME": directory, "GROK_HOME": str(profile)}
        command = [executable, "--tools", "", "--no-subagents", "--disable-web-search", "--no-memory", "--sandbox", "enabled", "agent", "--no-leader", "-m", "grok-4.7", "stdio"]
        process = subprocess.Popen(command, cwd=directory, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, start_new_session=True)
        probe = AcpProbe(process, time.monotonic() + args.timeout)
        try:
            init = probe.request(1, "initialize", {"protocolVersion": 1, "clientCapabilities": {}, "clientInfo": {"name": "factory-acp-smoke", "version": "1"}})
            if not any(method.get("id") == "cached_token" for method in init.get("authMethods", [])):
                raise ValueError("cached subscription authentication unavailable")
            probe.request(2, "authenticate", {"methodId": "cached_token", "_meta": {"headless": True}})
            session = probe.request(3, "session/new", {"cwd": directory, "mcpServers": []})
            session_id = session.get("sessionId")
            if not isinstance(session_id, str) or not session_id:
                raise ValueError("Grok did not return a native session ID")
            result = probe.request(4, "session/prompt", {"sessionId": session_id, "prompt": [{"type": "text", "text": "Reply exactly GROK_ACP_OK"}]})
            if result.get("stopReason") != "end_turn" or probe.text.strip() != "GROK_ACP_OK":
                raise ValueError("Grok did not complete the expected response")
            print("Grok ACP synthetic smoke passed (first-party grok-4.7)")
            return 0
        except (ValueError, TimeoutError, OSError, json.JSONDecodeError):
            print("Grok ACP smoke failed; inspect authentication, allowance, and sandbox before retrying", file=sys.stderr)
            return 1
        finally:
            probe.selector.close()
            try:
                os.killpg(process.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            try:
                process.wait(timeout=3)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()


if __name__ == "__main__":
    sys.exit(main())
