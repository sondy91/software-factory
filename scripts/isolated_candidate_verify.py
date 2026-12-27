#!/usr/bin/env python3
"""Verify a Git bundle in a networkless container; does not authorize adoption."""
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import selectors
import shutil
import stat
import subprocess
import sys
import time
import uuid

from candidate_state import locked, write_receipt

IMAGE = "sha256:216792844093cdacdccaf5815aa8c0e110d0df8e674b4323c38dd132e186c26a"
UUID = re.compile(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\Z")
SHA = re.compile(r"[0-9a-f]{40}\Z")
REPO = re.compile(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+\Z")
MAX_BUNDLE = 64 * 1024 * 1024



def run_bounded(command, env, seconds, state=None):
    lock_fd = locked(state) if state is not None else None
    try:
        if state is not None and os.path.lexists(Path(state) / "cancel-requested.json"):
            raise ValueError("verification was cancelled before launch")
        process = subprocess.Popen(command, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    finally:
        if lock_fd is not None:
            os.close(lock_fd)
    selector = selectors.DefaultSelector()
    output = {process.stdout: bytearray(), process.stderr: bytearray()}
    limits = {process.stdout: 4 * 1024 * 1024, process.stderr: 64 * 1024}
    deadline = time.monotonic() + seconds
    for stream in output:
        selector.register(stream, selectors.EVENT_READ)
    try:
        while selector.get_map():
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise ValueError("verification timed out; reconcile the recorded container")
            for key, _ in selector.select(remaining):
                chunk = os.read(key.fileobj.fileno(), 65536)
                if not chunk:
                    selector.unregister(key.fileobj)
                    continue
                output[key.fileobj].extend(chunk)
                if len(output[key.fileobj]) > limits[key.fileobj]:
                    raise ValueError("verification output exceeded its limit; reconcile the recorded container")
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise ValueError("verification timed out; reconcile the recorded container")
        status = process.wait(timeout=remaining)
        return status, bytes(output[process.stdout]), bytes(output[process.stderr])
    except subprocess.TimeoutExpired:
        raise ValueError("verification timed out; reconcile the recorded container") from None
    finally:
        selector.close()
        if process.poll() is None:
            process.kill()
            process.wait()
        process.stdout.close()
        process.stderr.close()

def verify(args):
    if not UUID.fullmatch(args.project) or not UUID.fullmatch(args.issue) or not REPO.fullmatch(args.repo):
        raise ValueError("invalid project, issue, or repository")
    if not SHA.fullmatch(args.base) or not SHA.fullmatch(args.candidate) or args.base == args.candidate:
        raise ValueError("invalid base or candidate SHA")
    state = Path(args.state_dir)
    if not state.is_absolute() or not state.parent.is_dir() or state.exists() or state.is_symlink():
        raise ValueError("state directory must be a new absolute path with an existing parent")
    parent = state.parent.resolve(strict=True)
    if any(os.path.lexists(ancestor / ".git") for ancestor in (parent, *parent.parents)):
        raise ValueError("state directory must be outside a Git checkout")
    if not Path(args.bundle).is_absolute():
        raise ValueError("bundle path must be absolute")
    state.mkdir(mode=0o700)
    os.chmod(state, 0o700)
    lock_path = state / "control.lock"
    lock_path.touch(mode=0o600, exist_ok=False)
    bundle = state / "candidate.bundle"
    if not hasattr(os, "O_NOFOLLOW"):
        raise ValueError("safe no-follow file access is unavailable")
    flags = os.O_RDONLY | os.O_NOFOLLOW
    fd = os.open(args.bundle, flags)
    digest = hashlib.sha256()
    try:
        before = os.fstat(fd)
        if not stat.S_ISREG(before.st_mode) or not 0 < before.st_size <= MAX_BUNDLE:
            raise ValueError("bundle must be a bounded regular file")
        with os.fdopen(fd, "rb", closefd=False) as source, bundle.open("xb") as target:
            copied = 0
            while True:
                data = source.read(65536)
                if not data:
                    break
                copied += len(data)
                if copied > before.st_size:
                    raise ValueError("bundle grew while being copied")
                digest.update(data)
                target.write(data)
            after = os.fstat(fd)
        if (before.st_dev, before.st_ino, before.st_size, before.st_mtime_ns) != (
            after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns
        ) or bundle.stat().st_size != before.st_size:
            raise ValueError("bundle changed while being copied")
    finally:
        os.close(fd)
    os.chmod(bundle, 0o444)
    original_script = Path(__file__).resolve().with_name("verify_candidate_in_container.mjs")
    script = state / "verify.mjs"
    shutil.copyfile(original_script, script)
    os.chmod(script, 0o444)
    verifier_hash = hashlib.sha256(script.read_bytes()).hexdigest()
    cidfile = state / "container.id"
    if "," in str(bundle) or "," in str(script):
        raise ValueError("paths containing commas are unsupported")
    if shutil.which("docker") is None:
        raise ValueError("Docker is unavailable")
    docker_env = {"PATH": os.environ.get("PATH", ""), "HOME": str(Path.home())}

    def docker(*arguments):
        return subprocess.run(["docker", *arguments], env=docker_env, capture_output=True, text=True, timeout=15)

    context_result = docker("context", "show")
    context = context_result.stdout.strip()
    if context_result.returncode or not re.fullmatch(r"[A-Za-z0-9_.-]+", context):
        raise ValueError("Docker context is unavailable")
    endpoint = docker("context", "inspect", "--format", "{{.Endpoints.docker.Host}}", context)
    if endpoint.returncode or not endpoint.stdout.strip().startswith("unix:///"):
        raise ValueError("only a local Docker socket is supported")
    verification_id = uuid.uuid4().hex
    metadata = {"version": 1, "context": context, "endpoint": endpoint.stdout.strip(),
                "verificationId": verification_id, "image": IMAGE}
    metadata_path = state / "verification.json"
    with metadata_path.open("x", encoding="utf-8") as file:
        json.dump(metadata, file, separators=(",", ":"))
    os.chmod(metadata_path, 0o600)
    command = [
        "docker", "--context", context, "run", "--pull=never", "--cidfile", str(cidfile),
        "--label", f"com.softwarefactory.verification={verification_id}", "--network", "none",
        "--read-only", "--tmpfs", "/tmp:rw,noexec,nosuid,size=128m", "--cap-drop", "ALL",
        *( ["--user", "0", "--cap-add", "SETUID", "--cap-add", "SETGID"] if args.test else [] ),
        "--security-opt", "no-new-privileges", "--memory", "512m", "--pids-limit", "64", "--cpus", "1",
        "--mount", f"type=bind,src={bundle},dst=/in/candidate.bundle,readonly",
        "--mount", f"type=bind,src={script},dst=/opt/factory/verify.mjs,readonly",
        IMAGE, "node", "/opt/factory/verify.mjs", args.project, args.repo, args.issue,
        args.base, args.candidate, digest.hexdigest(), verification_id, verifier_hash, IMAGE, args.test or "verify-only",
    ]
    status, stdout, stderr = run_bounded(command, docker_env, 120, state)
    if status != 0:
        diagnostics_fd = os.open(state / "diagnostics.log", os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        with os.fdopen(diagnostics_fd, "wb") as file:
            file.write(stderr)
        raise ValueError("isolated verification failed; preserve state and container for reconciliation")
    if not cidfile.is_file() or not re.fullmatch(r"[0-9a-f]{64}", cidfile.read_text().strip()):
        raise ValueError("missing or invalid verification container ID")
    container_id = cidfile.read_text().strip()
    observed = docker("--context", context, "inspect", container_id)
    if observed.returncode:
        raise ValueError("verification container termination is uncertain")
    try:
        records = json.loads(observed.stdout)
        container = records[0] if len(records) == 1 else {}
        host = container.get("HostConfig", {})
        config = container.get("Config", {})
        state_info = container.get("State", {})
        mounts = container.get("Mounts", [])
        expected_mounts = {"/in/candidate.bundle": str(bundle.resolve()), "/opt/factory/verify.mjs": str(script.resolve())}
        valid_mounts = len(mounts) == 2 and all(
            mount.get("Type") == "bind" and mount.get("RW") is False and
            mount.get("Destination") in expected_mounts and
            os.path.realpath(mount.get("Source", "")) == expected_mounts[mount["Destination"]]
            for mount in mounts
        ) and {mount.get("Destination") for mount in mounts} == set(expected_mounts)
        valid = (container.get("Id") == container_id and container.get("Image") == IMAGE and
                 (config.get("Labels") or {}).get("com.softwarefactory.verification") == verification_id and
                 config.get("User") == ("0" if args.test else "worker") and state_info.get("Status") == "exited" and
                 state_info.get("Running") is False and state_info.get("ExitCode") == 0 and
                 host.get("NetworkMode") == "none" and host.get("ReadonlyRootfs") is True and
                 host.get("Privileged") is False and "ALL" in (host.get("CapDrop") or []) and
                 set(host.get("CapAdd") or []) == ({"CAP_SETUID", "CAP_SETGID"} if args.test else set()) and
                 host.get("Memory") == 512 * 1024 * 1024 and host.get("PidsLimit") == 64 and
                 host.get("NanoCpus") == 1000000000 and
                 "no-new-privileges" in (host.get("SecurityOpt") or []) and valid_mounts)
    except (ValueError, TypeError, KeyError, IndexError):
        valid = False
    if not valid:
        raise ValueError("verification container identity, isolation, or termination is uncertain")
    removed = docker("--context", context, "rm", container_id)
    remaining = docker("--context", context, "ps", "-aq", "--no-trunc", "--filter", f"id={container_id}")
    if removed.returncode or remaining.returncode or remaining.stdout.strip():
        raise ValueError("verification container cleanup is uncertain")
    try:
        receipt = json.loads(stdout)
    except json.JSONDecodeError:
        raise ValueError("invalid verification output") from None
    expected = {"project": args.project, "repository": args.repo, "issue": args.issue,
                "base": args.base, "candidate": args.candidate, "bundleSha256": digest.hexdigest(),
                "verificationId": verification_id, "verifierSha256": verifier_hash, "image": IMAGE}
    if any(receipt.get(key) != value for key, value in expected.items()):
        raise ValueError("verification output does not match requested binding")
    keys = ("version", "project", "repository", "issue", "base", "candidate", "bundleSha256", "verificationId", "verifierSha256", "image", "diffSha256", "files", "test")
    if any(key not in receipt for key in keys) or set(receipt) != {*keys, "bindingSha256", "diffBase64", "testOutputBase64"}:
        raise ValueError("verification output fields are invalid")
    binding = {key: receipt[key] for key in keys}
    serialized = json.dumps(binding, separators=(",", ":"), ensure_ascii=False).encode()
    if hashlib.sha256(serialized).hexdigest() != receipt["bindingSha256"]:
        raise ValueError("verification binding digest does not match")
    encoded_diff = receipt.pop("diffBase64")
    if not isinstance(encoded_diff, str):
        raise ValueError("invalid candidate diff")
    try:
        diff = base64.b64decode(encoded_diff, validate=True)
    except ValueError:
        raise ValueError("invalid candidate diff") from None
    if not 0 < len(diff) <= 1048576 or hashlib.sha256(diff).hexdigest() != receipt["diffSha256"]:
        raise ValueError("candidate diff digest does not match")
    diff_fd = os.open(state / "candidate.diff", os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    with os.fdopen(diff_fd, "wb") as file:
        file.write(diff)
    raw_output = receipt.pop("testOutputBase64")
    if args.test is None:
        if receipt["test"] is not None or raw_output is not None:
            raise ValueError("unexpected test evidence")
    else:
        result = receipt["test"]
        if not isinstance(result, dict) or result.get("command") != args.test or result.get("exitCode") != 0 or not isinstance(raw_output, str):
            raise ValueError("isolated test did not pass")
        try:
            output_data = base64.b64decode(raw_output, validate=True)
        except ValueError:
            raise ValueError("invalid isolated test output") from None
        if len(output_data) > 1048576 or len(output_data) != result.get("outputBytes") or hashlib.sha256(output_data).hexdigest() != result.get("outputSha256"):
            raise ValueError("isolated test output digest does not match")
        log_path = state / "test-output.log"
        log_fd = os.open(log_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        with os.fdopen(log_fd, "wb") as file:
            file.write(output_data)
    output = state / "candidate-verification.json"
    write_receipt(state, receipt)
    print(f"Candidate verified in isolation; inspect {output}")



def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for flag in ("bundle", "state-dir", "project", "repo", "issue", "base", "candidate"):
        parser.add_argument("--" + flag, required=True)
    parser.add_argument("--test", choices=["npm-test"], help="Run npm test offline in the isolated container")
    args = parser.parse_args()
    try:
        verify(args)
        return 0
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        print(f"Candidate verification failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
