#!/usr/bin/env python3
"""Probe Pi RPC against local Ollama without enabling Factory dispatch."""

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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", default="qwen4:35b-155k")
    parser.add_argument("--timeout", type=int, default=90)
    args = parser.parse_args()
    if not args.model or len(args.model) > 200 or not 1 <= args.timeout <= 300:
        parser.error("model must be 1–200 characters and timeout must be 1–300 seconds")
    pi = shutil.which("pi")
    if pi is None:
        parser.error("pi is not installed")

    with tempfile.TemporaryDirectory(prefix="factory-pi-rpc-") as directory:
        profile = Path(directory)
        config = {
            "providers": {
                "ollama": {
                    "baseUrl": "http://127.0.0.1:11434/v1",
                    "api": "openai-completions",
                    "apiKey": "ollama",
                    "models": [{"id": args.model}],
                }
            }
        }
        (profile / "models.json").write_text(json.dumps(config), encoding="utf-8")
        env = {"PATH": os.environ.get("PATH", ""), "HOME": directory, "PI_CODING_AGENT_DIR": directory}
        command = [
            pi, "--provider", "ollama", "--model", args.model, "--mode", "rpc",
            "--no-session", "--no-tools", "--no-extensions", "--no-skills",
            "--no-prompt-templates", "--no-mcp",
        ]
        process = subprocess.Popen(
            command, cwd=directory, env=env, stdin=subprocess.PIPE,
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, start_new_session=True,
        )
        accepted = False
        answered = False
        settled = False
        buffer = b""
        try:
            process.stdin.write(b'{"id":"probe","type":"prompt","message":"Reply exactly PI_LOCAL_OK"}\n')
            process.stdin.flush()
            deadline = time.monotonic() + args.timeout
            with selectors.DefaultSelector() as selector:
                selector.register(process.stdout, selectors.EVENT_READ)
                while time.monotonic() < deadline and not settled:
                    if not selector.select(max(0, deadline - time.monotonic())):
                        break
                    chunk = os.read(process.stdout.fileno(), 65536)
                    if not chunk:
                        break
                    buffer += chunk
                    if len(buffer) > 1048576:
                        raise ValueError("Pi RPC record exceeds 1 MiB")
                    while b"\n" in buffer:
                        line, buffer = buffer.split(b"\n", 1)
                        event = json.loads(line)
                        if event.get("type") == "response" and event.get("id") == "probe":
                            accepted = event.get("success") is True
                        message = event.get("message") or {}
                        if event.get("type") == "message_end" and message.get("role") == "assistant":
                            answered = any(
                                item.get("type") == "text" and item.get("text", "").strip() == "PI_LOCAL_OK"
                                for item in message.get("content", []) if isinstance(item, dict)
                            )
                        if event.get("type") == "agent_settled":
                            settled = True
            if not (accepted and answered and settled):
                print("Pi RPC smoke failed or timed out", file=sys.stderr)
                return 1
            print("Pi RPC local Ollama smoke passed")
            return 0
        finally:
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
