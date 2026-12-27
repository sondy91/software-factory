#!/usr/bin/env python3
"""Stop a recorded quarantine exporter; never stops a worker or publishes."""
import argparse
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys

from candidate_checkpoint import read_regular
from candidate_state import locked
from isolated_candidate_verify import IMAGE


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--export-root", required=True)
    args = parser.parse_args()
    try:
        root = Path(args.export_root)
        info = root.lstat()
        if not root.is_absolute() or not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
            raise ValueError("export root must be private and operator-owned")
        record = json.loads(read_regular(root / "export-record.json", 4096))
        context, endpoint, export_id = record.get("context"), record.get("endpoint"), record.get("exportId")
        if (record.get("version") != 1 or record.get("image") != IMAGE or
            not isinstance(context, str) or not re.fullmatch(r"[A-Za-z0-9_.-]+", context) or
            not isinstance(endpoint, str) or not endpoint.startswith("unix:///") or
            not isinstance(export_id, str) or not re.fullmatch(r"[0-9a-f]{32}", export_id)):
            raise ValueError("invalid exporter identity")
        control = locked(root)
        try:
            if os.path.lexists(root / "export-completed.json"):
                raise ValueError("export already completed; reconcile the later verification instead")
            marker = root / "export-stop-requested.json"
            try:
                marker_fd = os.open(marker, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
            except FileExistsError:
                if json.loads(read_regular(marker, 4096)) != {"exportId": export_id}:
                    raise ValueError("export stop marker differs") from None
            else:
                with os.fdopen(marker_fd, "w", encoding="utf-8") as file:
                    json.dump({"exportId": export_id}, file)
        finally:
            os.close(control)
        cid = read_regular(root / "export-container.id", 128).decode("utf-8").strip()
        if not re.fullmatch(r"[0-9a-f]{64}", cid):
            raise ValueError("exporter ID is invalid")
        env = {"PATH": os.environ.get("PATH", ""), "HOME": str(Path.home())}

        def docker(*arguments):
            return subprocess.run(["docker", *arguments], env=env, capture_output=True, text=True, timeout=15)

        observed_endpoint = docker("context", "inspect", "--format", "{{.Endpoints.docker.Host}}", context)
        if observed_endpoint.returncode or observed_endpoint.stdout.strip() != endpoint:
            raise ValueError("Docker context changed; reconcile manually")
        observed = docker("--context", context, "inspect", cid)
        if observed.returncode:
            raise ValueError("exporter state is unavailable; reconcile manually")
        records = json.loads(observed.stdout)
        container = records[0] if len(records) == 1 else {}
        labels = container.get("Config", {}).get("Labels") or {}
        host = container.get("HostConfig", {})
        state = container.get("State", {})
        if (container.get("Id") != cid or container.get("Image") != IMAGE or
            labels.get("com.softwarefactory.quarantine-export") != export_id or
            host.get("NetworkMode") != "none"):
            raise ValueError("exporter identity does not match; no stop was sent")
        if state.get("Status") == "running" and state.get("Running") is True:
            result = docker("--context", context, "stop", "--time", "2", cid)
            if result.returncode:
                raise ValueError("exporter stop failed; reconcile manually")
        elif state.get("Status") != "exited" or state.get("Running") is not False:
            raise ValueError("exporter state is uncertain; reconcile manually")
        stopped = docker("--context", context, "inspect", "--format", "{{.State.Status}} {{.State.Running}}", cid)
        if stopped.returncode or stopped.stdout.strip() != "exited false":
            raise ValueError("exporter termination is uncertain")
        target = root / "export-stopped.json"
        expected = {"exportId": export_id, "containerId": cid, "status": "exited"}
        try:
            out = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        except FileExistsError:
            if json.loads(read_regular(target, 4096)) != expected:
                raise ValueError("export stop record differs") from None
        else:
            with os.fdopen(out, "w", encoding="utf-8") as file:
                json.dump(expected, file)
        print("Exporter stopped and confirmed; worker and later verification require separate reconciliation")
        return 0
    except (ValueError, OSError, TypeError, KeyError, json.JSONDecodeError, subprocess.SubprocessError) as error:
        print(f"Export reconciliation uncertain: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
