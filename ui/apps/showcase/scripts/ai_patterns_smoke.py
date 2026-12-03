"""HTTP-only checks. Start mix phx.server first; this does not verify browser behavior."""
from pathlib import Path
import os
import urllib.request

base = os.environ.get("BASE_URL", "http://127.0.0.1:4000").rstrip("/")
checks = [
    ("/workbench", "ai-workbench"),
    ("/gallery/test_results?variant=failed", "Expected 2 attempts"),
    ("/gallery/test_results?variant=empty", "No test results supplied"),
    ("/gallery/stack_trace", "ArgumentError: invalid request"),
    ("/gallery/stack_trace?variant=empty", "No stack frames supplied"),
    ("/gallery/sources", "Source details are supplied"),
    ("/gallery/inline_citation?variant=missing", "Source unavailable"),
    ("/gallery/checkpoint?variant=restored", "Restored to Proposal reviewed"),
    ("/gallery/suggestions?variant=disabled", "Summarize the changes"),
    ("/gallery/prompt_input?variant=filled", "Submit prompt preview"),
    ("/gallery/attachments?variant=attachments", "Remove Review report"),
    ("/gallery/ai_workbench", "workbench-prompt"),
    ("/storybook/examples/ai_workbench", "workbench-checkpoint"),
    ("/gallery?stage=planned", "No matching entries"),
    ("/assets/app.css", ".ai-workbench"),
]
for name in ["test_results", "stack_trace", "sources", "inline_citation"]:
    checks.append(("/storybook/developer_tools/" + name, "liveforge-story"))
for name in ["checkpoint", "suggestions", "prompt_input", "attachments"]:
    checks.append(("/storybook/interaction/" + name, "liveforge-story"))

lines = []
for path, expected in checks:
    with urllib.request.urlopen(base + path, timeout=20) as response:
        body = response.read().decode()
        assert response.status == 200, path
        assert expected in body, (path, expected)
    lines.append("HTTP 200: " + path + ": PASS")
Path("evidence/ai-pattern-http-smoke.txt").write_text("\n".join(lines) + "\n")
print("\n".join(lines))
