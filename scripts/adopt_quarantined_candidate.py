#!/usr/bin/env python3
"""Export a worker bundle in quarantine, verify it offline, and prepare review.

This command never approves or publishes a candidate.
"""
import argparse
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile

from isolated_candidate_verify import IMAGE, REPO, SHA, UUID
import candidate_checkpoint
import isolated_candidate_verify


CONTAINER = re.compile(r"[0-9a-f]{64}\Z")


def docker_env():
    return {"PATH": os.environ.get("PATH", ""), "HOME": str(Path.home())}


def docker(*arguments):
    return subprocess.run(
        ["docker", *arguments], env=docker_env(), capture_output=True, text=True, timeout=30
    )


def local_context():
    context_result = docker("context", "show")
    context = context_result.stdout.strip()
    if context_result.returncode or not re.fullmatch(r"[A-Za-z0-9_.-]+", context):
        raise ValueError("Docker context is unavailable")
    endpoint = docker("context", "inspect", "--format", "{{.Endpoints.docker.Host}}", context)
    if endpoint.returncode or not endpoint.stdout.strip().startswith("unix:///"):
        raise ValueError("only a local Docker socket is supported")
    return context


def require_stopped_worker(context, container_id):
    if not CONTAINER.fullmatch(container_id):
        raise ValueError("worker container ID must be a full SHA-256")
    observed = docker("--context", context, "inspect", container_id)
    if observed.returncode:
        raise ValueError("worker container state is unavailable; reconcile before adoption")
    try:
        import json

        records = json.loads(observed.stdout)
        container = records[0] if len(records) == 1 else {}
        state = container.get("State", {})
        if container.get("Id") != container_id or state.get("Running") is not False:
            raise ValueError("worker container is still running or identity is uncertain")
    except (ValueError, TypeError, KeyError, IndexError) as error:
        if isinstance(error, ValueError) and "worker container" in str(error):
            raise
        raise ValueError("worker container state is uncertain") from None


def export_bundle(workspace, output_dir, context):
    if "," in str(workspace) or "," in str(output_dir):
        raise ValueError("paths containing commas are unsupported")
    bundle = Path(output_dir) / "candidate.bundle"
    head_file = Path(output_dir) / "candidate.sha"
    command = [
        "docker",
        "--context",
        context,
        "run",
        "--rm",
        "--pull=never",
        "--network",
        "none",
        "--read-only",
        "--tmpfs",
        "/tmp:rw,noexec,nosuid,size=64m",
        "--cap-drop",
        "ALL",
        "--security-opt",
        "no-new-privileges",
        "--mount",
        f"type=bind,src={workspace},dst=/work,readonly",
        "--mount",
        f"type=bind,src={output_dir},dst=/out",
        "-e",
        "HOME=/tmp",
        "-e",
        "GIT_CONFIG_NOSYSTEM=1",
        "-e",
        "GIT_CONFIG_GLOBAL=/dev/null",
        IMAGE,
        "sh",
        "-c",
        "set -eu; "
        "test ! -e /var/run/docker.sock; "
        "git -c safe.directory=/work -C /work bundle create /out/candidate.bundle HEAD; "
        "git -c safe.directory=/work -C /work rev-parse HEAD > /out/candidate.sha",
    ]
    result = subprocess.run(command, env=docker_env(), capture_output=True, text=True, timeout=60)
    if result.returncode:
        raise ValueError("quarantine export failed; preserve the worker workspace")
    if not bundle.is_file() or bundle.is_symlink() or not head_file.is_file() or head_file.is_symlink():
        raise ValueError("quarantine export did not produce a regular bundle")
    head = head_file.read_text(encoding="utf-8").strip()
    if not SHA.fullmatch(head):
        raise ValueError("quarantine export produced an invalid candidate SHA")
    os.chmod(bundle, 0o444)
    return bundle, head


def adopt(args):
    if not UUID.fullmatch(args.project) or not UUID.fullmatch(args.issue) or not REPO.fullmatch(args.repo):
        raise ValueError("invalid project, issue, or repository")
    if not SHA.fullmatch(args.base) or not SHA.fullmatch(args.candidate) or args.base == args.candidate:
        raise ValueError("invalid base or candidate SHA")
    workspace = Path(args.workspace)
    if not workspace.is_absolute() or workspace.is_symlink() or not workspace.is_dir():
        raise ValueError("workspace must be an absolute directory")
    info = workspace.lstat()
    if not stat.S_ISDIR(info.st_mode):
        raise ValueError("workspace must be an absolute directory")
    handoff = Path(args.handoff)
    if not handoff.is_absolute() or handoff.is_symlink() or not handoff.is_file():
        raise ValueError("handoff must be an absolute regular file")
    context = local_context()
    require_stopped_worker(context, args.worker_container)
    export_root = Path(tempfile.mkdtemp(prefix="factory-quarantine-export-", dir=str(Path(args.state_dir).parent)))
    os.chmod(export_root, 0o700)
    out = export_root / "out"
    out.mkdir(mode=0o777)
    os.chmod(out, 0o777)
    try:
        bundle, exported = export_bundle(str(workspace.resolve()), str(out), context)
        if exported != args.candidate:
            raise ValueError("exported candidate SHA does not match the requested candidate")
        verify_args = argparse.Namespace(
            bundle=str(bundle),
            state_dir=args.state_dir,
            project=args.project,
            repo=args.repo,
            issue=args.issue,
            base=args.base,
            candidate=args.candidate,
            test="npm-test",
        )
        isolated_candidate_verify.verify(verify_args)
        saved_argv = sys.argv
        try:
            sys.argv = ["candidate_checkpoint.py", "--state-dir", args.state_dir, "--handoff", args.handoff]
            if candidate_checkpoint.main() != 0:
                raise ValueError("review checkpoint was not prepared")
        finally:
            sys.argv = saved_argv
        print(f"Quarantined candidate ready for independent review: {Path(args.state_dir) / 'review-checkpoint.json'}")
        print("Publication remains fenced")
    finally:
        shutil.rmtree(export_root, ignore_errors=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for flag in ("workspace", "state-dir", "project", "repo", "issue", "base", "candidate", "handoff"):
        parser.add_argument("--" + flag, required=True)
    parser.add_argument("--worker-container", required=True, help="Stopped worker container ID")
    args = parser.parse_args()
    try:
        adopt(args)
        return 0
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        print(f"Quarantined adoption failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
