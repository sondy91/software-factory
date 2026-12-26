#!/usr/bin/env python3
"""Cancel one recorded verifier container; never deletes a worker or its data."""
import argparse
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys

from candidate_state import request_cancel
from isolated_candidate_verify import IMAGE


def read_regular(path, limit):
    if not hasattr(os, "O_NOFOLLOW"):
        raise ValueError("safe no-follow file access is unavailable")
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    try:
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or not 0 < info.st_size <= limit:
            raise ValueError("unsafe or missing state file")
        with os.fdopen(fd, "r", encoding="utf-8", closefd=False) as file:
            return file.read(limit + 1)
    finally:
        os.close(fd)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--state-dir", required=True)
    args = parser.parse_args()
    try:
        state = Path(args.state_dir)
        if not state.is_absolute():
            raise ValueError("state path must be absolute")
        info = state.lstat()
        if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
            raise ValueError("state directory must be private and operator-owned")
        metadata = json.loads(read_regular(state / "verification.json", 4096))
        context = metadata.get("context")
        endpoint = metadata.get("endpoint")
        verification_id = metadata.get("verificationId")
        if metadata.get("version") != 1 or metadata.get("image") != IMAGE or not isinstance(context, str) or not re.fullmatch(r"[A-Za-z0-9_.-]+", context) or not isinstance(endpoint, str) or not endpoint.startswith("unix:///") or not isinstance(verification_id, str) or not re.fullmatch(r"[0-9a-f]{32}", verification_id):
            raise ValueError("invalid verifier identity")
        request_cancel(state, verification_id)
        container_id = read_regular(state / "container.id", 128).strip()
        if not re.fullmatch(r"[0-9a-f]{64}", container_id):
            raise ValueError("invalid container ID; reconcile manually")
        env = {"PATH": os.environ.get("PATH", ""), "HOME": str(Path.home())}

        def docker(*arguments):
            return subprocess.run(["docker", *arguments], env=env, capture_output=True, text=True, timeout=15)

        current_endpoint = docker("context", "inspect", "--format", "{{.Endpoints.docker.Host}}", context)
        if current_endpoint.returncode or current_endpoint.stdout.strip() != endpoint:
            raise ValueError("Docker context changed; reconcile manually")
        inspect = docker("--context", context, "inspect", container_id)
        if inspect.returncode:
            raise ValueError("container state is unavailable; reconcile manually")
        objects = json.loads(inspect.stdout)
        if len(objects) != 1 or objects[0].get("Id") != container_id or objects[0].get("Image") != IMAGE or (objects[0].get("Config", {}).get("Labels") or {}).get("com.softwarefactory.verification") != verification_id:
            raise ValueError("container identity does not match; no stop was sent")
        status = objects[0].get("State", {})
        if status.get("Running"):
            stopped = docker("--context", context, "stop", "--time", "2", container_id)
            if stopped.returncode:
                raise ValueError("container stop failed; reconcile manually")
        observed = docker("--context", context, "inspect", "--format", "{{.State.Status}} {{.State.Running}}", container_id)
        if observed.returncode or observed.stdout.strip() != "exited false":
            raise ValueError("container termination is uncertain")
        record = state / "cancelled.json"
        if not os.path.lexists(record):
            fd = os.open(record, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8") as file:
                json.dump({"verificationId": verification_id, "containerId": container_id, "status": "exited"}, file)
        print("Verifier stopped and confirmed; state retained for reconciliation")
        return 0
    except (ValueError, OSError, subprocess.SubprocessError, json.JSONDecodeError) as error:
        print(f"Verifier cancellation uncertain: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
