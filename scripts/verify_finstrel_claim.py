"""Verify a controller-owned Finstrel claim before preparing a review checkpoint."""
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess

PROJECT = "febd24ce-f329-488b-9680-172e43e28c09"
OWNER = "5d1cde63-c19f-4de7-b168-031ea547bee4"
REPO = "sondy91/finstrel"


def claim_snapshot(claim):
    info = claim.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise ValueError("claim directory is not private and controller-owned")
    if set(os.listdir(claim)) != {"launcher-pid", "work-root", "run-id", "target.json"}:
        raise ValueError("claim record is incomplete or unexpected")
    records = {}
    for name in ("launcher-pid", "work-root", "run-id", "target.json"):
        fd = os.open(claim / name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        try:
            file_info = os.fstat(fd)
            if (not stat.S_ISREG(file_info.st_mode) or file_info.st_uid != os.getuid() or
                file_info.st_mode & 0o077 or not 0 < file_info.st_size <= 4096):
                raise ValueError("claim record is not private and bounded")
            with os.fdopen(fd, "rb", closefd=False) as file:
                data = file.read(4097)
            after = os.fstat(fd)
            if ((file_info.st_dev, file_info.st_ino, file_info.st_size, file_info.st_mtime_ns) !=
                (after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns) or len(data) != file_info.st_size):
                raise ValueError("claim record changed while reading")
            records[name] = data
        finally:
            os.close(fd)
    return records


def live_target(issue_id, issue_key, base):
    key = os.environ.get("LINEAR_API_KEY", "")
    home = os.environ.get("HOME", "")
    if not key or not Path(home).is_absolute():
        raise ValueError("controller tracker credential or home is unavailable")
    env = {"PATH": os.environ.get("PATH", ""), "HOME": home, "LINEAR_API_KEY": key}
    if os.environ.get("SSH_AUTH_SOCK"):
        env["SSH_AUTH_SOCK"] = os.environ["SSH_AUTH_SOCK"]
    script = Path(__file__).resolve().with_name("factory-preflight.mjs")
    try:
        result = subprocess.run(
            ["node", str(script), "--finstrel-target", issue_id, issue_key, base],
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
            env=env, timeout=30,
        )
        if result.returncode or not 0 < len(result.stdout) <= 4096:
            raise ValueError("fresh Finstrel target verification failed")
        return json.loads(result.stdout)
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError):
        raise ValueError("fresh Finstrel target verification is unavailable") from None


def verify_claim(binding, provenance, criteria, workspace, check_target=live_target, check_worker=None):
    if not isinstance(binding, dict) or not isinstance(provenance, dict):
        raise ValueError("candidate or worker provenance is missing")
    issue, key, base, run_id = binding.get("issue"), provenance.get("issueKey"), binding.get("base"), provenance.get("runId")
    if (binding.get("project") != PROJECT or binding.get("repository") != REPO or
        not isinstance(issue, str) or not re.fullmatch(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}", issue) or
        not isinstance(key, str) or not re.fullmatch(r"AS-[0-9]+", key) or
        not isinstance(base, str) or not re.fullmatch(r"[0-9a-f]{40}", base) or
        not isinstance(run_id, str) or not re.fullmatch(r"[0-9a-f]{64}", run_id) or provenance.get("harness") != "pi"):
        raise ValueError("claim is not bound to a selected Finstrel Pi attempt")
    home = os.environ.get("HOME", "")
    if not Path(home).is_absolute():
        raise ValueError("controller home is unavailable")
    registry = Path(home) / "Library/Application Support/SoftwareFactory/claims"
    registry_info = registry.lstat()
    if not stat.S_ISDIR(registry_info.st_mode) or registry_info.st_uid != os.getuid() or registry_info.st_mode & 0o077:
        raise ValueError("claim registry is not private and controller-owned")
    claim = registry / issue
    before = claim_snapshot(claim)
    pid = str(os.getppid())
    if before["launcher-pid"] != (pid + "\n").encode() or before["run-id"] != (run_id + "\n").encode():
        raise ValueError("claim owner or run ID differs from the controller")
    workspace = Path(workspace)
    if not workspace.is_absolute() or workspace.is_symlink() or not workspace.is_dir():
        raise ValueError("worker workspace is unavailable")
    resolved = str(workspace.resolve(strict=True))
    resolved_home, resolved_workspace = Path(home).resolve(strict=True), Path(resolved)
    if (resolved_workspace == resolved_home or resolved_home in resolved_workspace.parents or
        resolved_workspace in resolved_home.parents):
        raise ValueError("Finstrel worker workspace must be outside the operator home")
    claimed_root = before["work-root"].decode("utf-8")
    if (not claimed_root.endswith("\n") or claimed_root.count("\n") != 1 or
        not Path(claimed_root[:-1]).is_absolute() or Path(claimed_root[:-1]).is_symlink() or
        str(Path(claimed_root[:-1]).resolve(strict=True)) != resolved or
        hashlib.sha256(resolved.encode()).hexdigest() != provenance.get("workspaceSha256")):
        raise ValueError("claim workspace differs from the stopped worker")
    criteria_hash = hashlib.sha256(json.dumps(criteria, separators=(",", ":"), ensure_ascii=False).encode()).hexdigest()
    expected = {"project": PROJECT, "owner": OWNER, "issueId": issue, "issue": key,
                "repo": REPO, "base": "main", "baseSha": base, "criteriaSha256": criteria_hash}
    if json.loads(before["target.json"]) != expected or check_target(issue, key, base) != expected:
        raise ValueError("claim target or acceptance criteria changed")
    if check_worker is None:
        from adopt_quarantined_candidate import local_context, require_stopped_worker
        context = local_context()
        if context != provenance.get("dockerContext"):
            raise ValueError("worker Docker context changed")
        check_worker = lambda: require_stopped_worker(context, provenance["workerContainer"], workspace, PROJECT, REPO, issue, base, run_id, "pi")
    if check_worker() != (provenance.get("startedAt"), provenance.get("finishedAt"), provenance.get("restartCount")):
        raise ValueError("worker lifecycle changed after verification")
    if str(os.getppid()) != pid or claim_snapshot(claim) != before:
        raise ValueError("controller claim changed while verifying")
    return {"runId": run_id, "ownerPid": int(pid), "targetSha256": hashlib.sha256(before["target.json"]).hexdigest()}
