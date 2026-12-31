#!/usr/bin/env python3
"""Export a worker bundle in quarantine, verify it offline, and prepare review.

This command never approves or publishes a candidate.
"""
import argparse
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
import tempfile
import time
import uuid

from isolated_candidate_verify import IMAGE, REPO, SHA, UUID
import candidate_checkpoint
from candidate_state import locked
import isolated_candidate_verify


CONTAINER = re.compile(r"[0-9a-f]{64}\Z")
PI_PACKAGE = Path("/opt/homebrew/lib/node_modules/@earendil-works/pi-coding-agent")
PI_ADAPTER = Path(__file__).resolve().with_name("pi_rpc_adapter.mjs")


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


def read_worker_report(workspace):
    fd = os.open(workspace / ".factory-worker-report.json", os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    try:
        before = os.fstat(fd)
        if not stat.S_ISREG(before.st_mode) or not 0 < before.st_size <= 16384:
            raise ValueError("worker report must be a bounded regular file")
        with os.fdopen(fd, "rb", closefd=False) as report:
            data = report.read(16385)
        after = os.fstat(fd)
        if (before.st_dev, before.st_ino, before.st_size, before.st_mtime_ns) != (
            after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns
        ) or len(data) != before.st_size:
            raise ValueError("worker report changed while reading")
        return data
    finally:
        os.close(fd)


def validate_pi_report(data, issue_key):
    if not re.fullmatch(r"AS-[0-9]+", issue_key or ""):
        raise ValueError("Pi worker issue key is required")
    try:
        report = json.loads(data)
    except (UnicodeError, json.JSONDecodeError):
        raise ValueError("Pi worker report is invalid") from None
    if not isinstance(report, dict) or report.get("issue") != issue_key or report.get("status") != "ready":
        raise ValueError("Pi worker must report ready for the selected issue")
    factory_run = Path(__file__).resolve().with_name("factory_run.exs")
    expression = 'r = IO.read(:stdio, :eof) |> JSON.decode!(); FactoryRun.validate_worker_report!(r, hd(System.argv()))'
    try:
        with tempfile.TemporaryDirectory(prefix="factory-report-validator-") as home:
            env = {"PATH": os.environ.get("PATH", ""), "HOME": home, "FACTORY_RUN_TEST": "1"}
            result = subprocess.run(["elixir", "-r", str(factory_run), "-e", expression, "--", issue_key],
                                    input=data, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env, timeout=30)
    except (OSError, subprocess.SubprocessError):
        raise ValueError("Pi worker report validation is unavailable") from None
    if result.returncode:
        raise ValueError("Pi worker report failed the Factory report contract")


def require_stopped_worker(context, container_id, workspace, project, repo, issue, base, run_id, harness="fixture"):
    if not CONTAINER.fullmatch(container_id):
        raise ValueError("worker container ID must be a full SHA-256")
    observed = docker("--context", context, "inspect", container_id)
    if observed.returncode:
        raise ValueError("worker container state is unavailable; reconcile before adoption")
    try:
        records = json.loads(observed.stdout)
        container = records[0] if len(records) == 1 else {}
        state = container.get("State", {})
        expected = {
            "com.softwarefactory.run": run_id,
            "com.softwarefactory.project": project,
            "com.softwarefactory.repository": repo,
            "com.softwarefactory.issue": issue,
            "com.softwarefactory.base": base,
        }
        config = container.get("Config", {})
        labels = config.get("Labels") or {}
        mounts = container.get("Mounts", [])
        expected_mounts = {"/work": (str(workspace.resolve()), True)}
        if harness == "pi":
            if PI_PACKAGE.is_symlink() or not PI_PACKAGE.is_dir() or PI_ADAPTER.is_symlink() or not PI_ADAPTER.is_file():
                raise ValueError("worker container Pi runtime is unavailable or unsafe")
            expected_mounts.update({
                "/opt/pi": (str(PI_PACKAGE.resolve()), False),
                "/opt/pi_rpc_adapter.mjs": (str(PI_ADAPTER.resolve()), False),
            })
            host = container.get("HostConfig", {})
            env_items = config.get("Env") or []
            env_keys = [item.split("=", 1)[0] for item in env_items if isinstance(item, str) and "=" in item]
            allowed_env = {"PATH", "NODE_VERSION", "YARN_VERSION", "HOME", "PI_CODING_AGENT_DIR", "GATEWAY", "MODEL", "HOST_IP"}
            network = host.get("NetworkMode")
            networks = (container.get("NetworkSettings") or {}).get("Networks") or {}
            if (container.get("Image") != IMAGE or config.get("User") != "worker" or
                host.get("ReadonlyRootfs") is not True or host.get("Privileged") is not False or
                "ALL" not in (host.get("CapDrop") or []) or host.get("CapAdd") or
                set(host.get("SecurityOpt") or []) != {"no-new-privileges"} or
                host.get("PortBindings") not in (None, {}) or host.get("PublishAllPorts") is not False or
                host.get("Devices") not in (None, []) or host.get("DeviceRequests") not in (None, []) or
                host.get("PidMode") not in (None, "") or host.get("IpcMode") not in (None, "", "private") or
                host.get("Memory") != 3 * 1024 * 1024 * 1024 or host.get("PidsLimit") != 256 or
                host.get("NanoCpus") != 2000000000 or
                len(env_keys) != len(env_items) or len(env_keys) != len(set(env_keys)) or
                not set(env_keys) <= allowed_env or "HOME=/tmp" not in env_items or
                "PI_CODING_AGENT_DIR=/tmp/pi" not in env_items or
                not isinstance(network, str) or not network or set(networks) != {network}):
                raise ValueError("worker container Pi isolation configuration is uncertain")
            observed_network = docker("--context", context, "network", "inspect", network)
            if observed_network.returncode:
                raise ValueError("worker container Pi network is unavailable")
            network_records = json.loads(observed_network.stdout)
            if (len(network_records) != 1 or network_records[0].get("Name") != network or
                network_records[0].get("Internal") is not True):
                raise ValueError("worker container Pi network is not internal")
        elif harness != "fixture":
            raise ValueError("worker container harness is unsupported")
        valid_mount = len(mounts) == len(expected_mounts) and all(
            mount.get("Type") == "bind"
            and mount.get("Destination") in expected_mounts
            and mount.get("RW") is expected_mounts[mount["Destination"]][1]
            and os.path.realpath(mount.get("Source", "")) == expected_mounts[mount["Destination"]][0]
            for mount in mounts
        ) and {mount.get("Destination") for mount in mounts} == set(expected_mounts)
        if (
            container.get("Id") != container_id
            or state.get("Running") is not False
            or state.get("Status") != "exited"
            or state.get("ExitCode") != 0
            or state.get("OOMKilled") is not False
            or state.get("Error") not in ("", None)
            or any(labels.get(key) != value for key, value in expected.items())
            or not valid_mount
        ):
            raise ValueError("worker container is running or its run, issue, repository, base, or workspace binding is uncertain")
        started = state.get("StartedAt")
        finished = state.get("FinishedAt")
        if not isinstance(started, str) or not isinstance(finished, str) or not started or not finished or type(container.get("RestartCount")) is not int:
            raise ValueError("worker container lifecycle evidence is unavailable")
        return (started, finished, container.get("RestartCount"))
    except (ValueError, TypeError, KeyError, IndexError, AttributeError) as error:
        if isinstance(error, ValueError) and "worker container" in str(error):
            raise
        raise ValueError("worker container state is uncertain") from None


def bounded_export(command, environment, destination, seconds=60, control_root=None):
    fd = os.open(destination, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    process = None
    selector = selectors.DefaultSelector()
    try:
        control_fd = locked(control_root) if control_root is not None else None
        try:
            if control_root is not None and os.path.lexists(Path(control_root) / "export-stop-requested.json"):
                raise ValueError("quarantine export was stopped before launch")
            process = subprocess.Popen(command, env=environment, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        finally:
            if control_fd is not None:
                os.close(control_fd)
        selector.register(process.stdout, selectors.EVENT_READ, "bundle")
        selector.register(process.stderr, selectors.EVENT_READ, "stderr")
        deadline = time.monotonic() + seconds
        count = 0
        errors = 0
        with os.fdopen(fd, "wb", closefd=False) as output:
            while selector.get_map():
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise ValueError("quarantine export timed out; reconcile the recorded container")
                for key, _ in selector.select(remaining):
                    chunk = os.read(key.fileobj.fileno(), 65536)
                    if not chunk:
                        selector.unregister(key.fileobj)
                    elif key.data == "bundle":
                        count += len(chunk)
                        if count > isolated_candidate_verify.MAX_BUNDLE:
                            raise ValueError("quarantine export exceeds its size limit")
                        output.write(chunk)
                    else:
                        errors += len(chunk)
                        if errors > 65536:
                            raise ValueError("quarantine diagnostics exceed their size limit")
            remaining = deadline - time.monotonic()
            if remaining <= 0 or process.wait(timeout=remaining) != 0:
                raise ValueError("quarantine export failed; reconcile the recorded container")
        if count == 0:
            raise ValueError("quarantine export is empty")
    except subprocess.TimeoutExpired:
        raise ValueError("quarantine export timed out; reconcile the recorded container") from None
    finally:
        selector.close()
        if process is not None:
            if process.poll() is None:
                process.kill()
                process.wait()
            process.stdout.close()
            process.stderr.close()
        os.close(fd)


def export_bundle(workspace, output_dir, context):
    if "," in str(workspace):
        raise ValueError("paths containing commas are unsupported")
    bundle = Path(output_dir) / "candidate.bundle"
    cidfile = Path(output_dir).parent / "export-container.id"
    export_id = uuid.uuid4().hex
    endpoint = docker("context", "inspect", "--format", "{{.Endpoints.docker.Host}}", context)
    if endpoint.returncode or not endpoint.stdout.strip().startswith("unix:///"):
        raise ValueError("quarantine export Docker context is unavailable")
    record_path = Path(output_dir).parent / "export-record.json"
    record_fd = os.open(record_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    with os.fdopen(record_fd, "w", encoding="utf-8") as record:
        json.dump({"version": 1, "context": context, "endpoint": endpoint.stdout.strip(), "exportId": export_id, "image": IMAGE}, record)
    command = [
        "docker", "--context", context, "run", "--cidfile", str(cidfile),
        "--label", f"com.softwarefactory.quarantine-export={export_id}", "--pull=never",
        "--network", "none", "--read-only", "--tmpfs", "/tmp:rw,noexec,nosuid,size=64m",
        "--cap-drop", "ALL", "--security-opt", "no-new-privileges",
        "--memory", "512m", "--pids-limit", "64", "--cpus", "1",
        "--mount", f"type=bind,src={workspace},dst=/work,readonly",
        "-e", "HOME=/tmp", "-e", "GIT_CONFIG_NOSYSTEM=1", "-e", "GIT_CONFIG_GLOBAL=/dev/null",
        IMAGE, "git", "-c", "safe.directory=/work", "-C", "/work", "bundle", "create", "-", "HEAD",
    ]
    bounded_export(command, docker_env(), bundle, control_root=Path(output_dir).parent)
    lock_fd = locked(Path(output_dir).parent)
    try:
        if os.path.lexists(Path(output_dir).parent / "export-stop-requested.json"):
            raise ValueError("quarantine export was stopped; reconcile before continuing")
    finally:
        os.close(lock_fd)
    if not cidfile.is_file() or cidfile.is_symlink():
        raise ValueError("quarantine export container ID is unavailable")
    container_id = cidfile.read_text(encoding="utf-8").strip()
    if not CONTAINER.fullmatch(container_id):
        raise ValueError("invalid quarantine export container ID")
    observed = docker("--context", context, "inspect", container_id)
    if observed.returncode:
        raise ValueError("quarantine export container state is unavailable")
    try:
        records = json.loads(observed.stdout)
        container = records[0] if len(records) == 1 else {}
        host = container.get("HostConfig", {})
        state = container.get("State", {})
        config = container.get("Config", {})
        labels = config.get("Labels") or {}
        mounts = container.get("Mounts", [])
        valid_mounts = (len(mounts) == 1 and mounts[0].get("Type") == "bind" and
                        mounts[0].get("Destination") == "/work" and mounts[0].get("RW") is False and
                        os.path.realpath(mounts[0].get("Source", "")) == os.path.realpath(workspace))
        env_items = config.get("Env") or []
        env_keys = [item.split("=", 1)[0] for item in env_items if isinstance(item, str) and "=" in item]
        allowed_env = {"PATH", "NODE_VERSION", "YARN_VERSION", "HOME", "GIT_CONFIG_NOSYSTEM", "GIT_CONFIG_GLOBAL"}
        valid_env = (len(env_keys) == len(env_items) == len(set(env_keys)) and set(env_keys) <= allowed_env and
                     "HOME=/tmp" in env_items and "GIT_CONFIG_NOSYSTEM=1" in env_items and
                     "GIT_CONFIG_GLOBAL=/dev/null" in env_items)
        valid = (container.get("Id") == container_id and container.get("Image") == IMAGE and
                 config.get("User") == "worker" and valid_env and
                 labels.get("com.softwarefactory.quarantine-export") == export_id and
                 state.get("Status") == "exited" and state.get("Running") is False and
                 state.get("ExitCode") == 0 and host.get("NetworkMode") == "none" and
                 host.get("ReadonlyRootfs") is True and host.get("Privileged") is False and
                 host.get("Memory") == 512 * 1024 * 1024 and host.get("PidsLimit") == 64 and
                 host.get("NanoCpus") == 1000000000 and
                 "ALL" in (host.get("CapDrop") or []) and not host.get("CapAdd") and
                 "no-new-privileges" in (host.get("SecurityOpt") or []) and valid_mounts)
    except (ValueError, TypeError, KeyError, IndexError):
        valid = False
    if not valid:
        raise ValueError("quarantine export container identity or termination is uncertain")
    removed = docker("--context", context, "rm", container_id)
    remaining = docker("--context", context, "ps", "-aq", "--no-trunc", "--filter", f"id={container_id}")
    if removed.returncode or remaining.returncode or remaining.stdout.strip():
        raise ValueError("quarantine export cleanup is uncertain")
    os.chmod(bundle, 0o444)
    return bundle


def adopt(args):
    if args.verify_finstrel_claim and args.harness != "pi":
        raise ValueError("Finstrel claim verification requires a Pi worker")
    if not UUID.fullmatch(args.project) or not UUID.fullmatch(args.issue) or not REPO.fullmatch(args.repo):
        raise ValueError("invalid project, issue, or repository")
    if not re.fullmatch(r"[0-9a-f]{64}", args.run_id):
        raise ValueError("run ID must be a full SHA-256")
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
    stopped = require_stopped_worker(context, args.worker_container, workspace, args.project, args.repo, args.issue, args.base, args.run_id, args.harness)
    report = None
    if args.harness == "pi":
        report = read_worker_report(workspace)
        validate_pi_report(report, args.issue_key)
    export_root = Path(tempfile.mkdtemp(prefix="factory-quarantine-export-", dir=str(Path(args.state_dir).parent)))
    os.chmod(export_root, 0o700)
    (export_root / "control.lock").touch(mode=0o600, exist_ok=False)
    out = export_root / "out"
    out.mkdir(mode=0o700)
    preserve_export = True
    try:
        bundle = export_bundle(str(workspace.resolve()), str(out), context)
        if require_stopped_worker(context, args.worker_container, workspace, args.project, args.repo, args.issue, args.base, args.run_id, args.harness) != stopped:
            raise ValueError("worker lifecycle changed during export; reconcile before continuing")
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
        if require_stopped_worker(context, args.worker_container, workspace, args.project, args.repo, args.issue, args.base, args.run_id, args.harness) != stopped:
            raise ValueError("worker lifecycle changed during verification; reconcile before continuing")
        if report is not None:
            if read_worker_report(workspace) != report:
                raise ValueError("worker report changed during verification")
            receipt_path = Path(args.state_dir) / "candidate-verification.json"
            with receipt_path.open(encoding="utf-8") as receipt_file:
                receipt = json.load(receipt_file)
            if ".factory-worker-report.json" in receipt.get("files", []):
                raise ValueError("worker report must remain outside the candidate commit")
            report_fd = os.open(Path(args.state_dir) / "worker-report.json", os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
            with os.fdopen(report_fd, "wb") as report_file:
                report_file.write(report)
        provenance = {
            "version": 1,
            "status": "observed_stopped",
            "workerContainer": args.worker_container,
            "runId": args.run_id,
            "project": args.project,
            "repository": args.repo,
            "issue": args.issue,
            "base": args.base,
            "candidate": args.candidate,
            "workspaceSha256": hashlib.sha256(str(workspace.resolve()).encode()).hexdigest(),
            "startedAt": stopped[0],
            "finishedAt": stopped[1],
            "restartCount": stopped[2],
        }
        if report is not None:
            provenance["version"] = 2
            provenance.update({"harness": "pi", "issueKey": args.issue_key, "reportSha256": hashlib.sha256(report).hexdigest(), "dockerContext": context})
        provenance["provenanceSha256"] = hashlib.sha256(
            json.dumps(provenance, separators=(",", ":"), ensure_ascii=False).encode()
        ).hexdigest()
        path = Path(args.state_dir) / "worker-provenance.json"
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as record:
            json.dump(provenance, record, separators=(",", ":"), ensure_ascii=False)
            record.write("\n")
        lock_fd = locked(export_root)
        try:
            if os.path.lexists(export_root / "export-stop-requested.json"):
                raise ValueError("quarantine export stop requested; reconcile before continuing")
            saved_argv = sys.argv
            try:
                sys.argv = ["candidate_checkpoint.py", "--state-dir", args.state_dir, "--handoff", args.handoff]
                if args.verify_finstrel_claim:
                    sys.argv += ["--verify-finstrel-claim", "--workspace", str(workspace.resolve())]
                if candidate_checkpoint.main() != 0:
                    raise ValueError("review checkpoint was not prepared")
            finally:
                sys.argv = saved_argv
            completed_fd = os.open(export_root / "export-completed.json", os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
            with os.fdopen(completed_fd, "w", encoding="utf-8") as completed:
                json.dump({"status": "checkpoint_created"}, completed)
            print(f"Quarantined candidate awaits an authoritative controller claim: {Path(args.state_dir) / 'review-checkpoint.json'}")
            print("Publication remains fenced")
            preserve_export = False
        finally:
            os.close(lock_fd)
    finally:
        if preserve_export:
            print(f"Quarantine export retained for reconciliation: {export_root}", file=sys.stderr)
        else:
            shutil.rmtree(export_root, ignore_errors=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for flag in ("workspace", "state-dir", "project", "repo", "issue", "base", "candidate", "handoff"):
        parser.add_argument("--" + flag, required=True)
    parser.add_argument("--worker-container", required=True, help="Stopped worker container ID")
    parser.add_argument("--run-id", required=True, help="Controller-recorded run ID")
    parser.add_argument("--harness", choices=["fixture", "pi"], default="fixture")
    parser.add_argument("--issue-key", help="Issue identifier required for a Pi worker report")
    parser.add_argument("--verify-finstrel-claim", action="store_true", help="Require the calling controller's live Finstrel claim")
    args = parser.parse_args()
    try:
        adopt(args)
        return 0
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        print(f"Quarantined adoption failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
