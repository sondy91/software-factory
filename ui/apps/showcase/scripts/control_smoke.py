"""HTTP-only checks for the factory controls. Start mix phx.server first."""
from pathlib import Path
import os
import urllib.request

base = os.environ.get("BASE_URL", "http://127.0.0.1:4000").rstrip("/")
checks = [
    ("/factory", "factory-sidebar-mobile"),
    ("/factory", "factory-operations-table"),
    ("/workbench", "workbench-questionnaire"),
    ("/workbench", "workbench-response"),
    ("/gallery/questionnaire", "What should the agent do next?"),
    ("/gallery/questionnaire?variant=invalid", "This field is required"),
    ("/gallery/questionnaire?variant=completed", "Answers saved locally"),
    ("/gallery/questionnaire?variant=readonly", "cannot be changed"),
    ("/gallery/data_table", "pc-pagination"),
    ("/gallery/data_table?variant=empty", "No sessions to show"),
    ("/gallery/data_table?variant=loading", "pc-skeleton"),
    ("/gallery/data_table?variant=filtered", "review"),
    ("/gallery/navigation_sidebar", "Primary navigation"),
    ("/gallery/navigation_sidebar?variant=empty", "No navigation items"),
    ("/gallery/streaming_response", "Sequence 0"),
    ("/gallery/streaming_response?variant=complete", "Complete"),
    ("/gallery/streaming_response?variant=failed", "Partial text is retained"),
    ("/storybook/examples/ai_workbench", "workbench-response"),
    ("/storybook/examples/factory_workspace", "factory-operations-table"),
    ("/storybook/interaction/questionnaire", "A few questions"),
    ("/storybook/interaction/streaming_response", "Streaming response"),
    ("/storybook/foundations/data_table", "pc-data-table"),
    ("/storybook/foundations/navigation_sidebar", "Navigation"),
    ("/gallery?stage=planned", "No matching entries"),
    ("/assets/app.css", ".pc-data-table"),
]
lines = []
for path, expected in checks:
    with urllib.request.urlopen(base + path, timeout=20) as response:
        body = response.read().decode()
        assert response.status == 200, path
        assert expected in body, (path, expected)
    lines.append("HTTP 200: " + path + ": PASS")
Path("evidence/factory-control-http-smoke.txt").write_text("\n".join(lines) + "\n")
print("\n".join(lines))
