#!/usr/bin/env python3
"""Prepare a private review checkpoint; never approves or publishes a candidate."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys

from candidate_state import locked
from isolated_candidate_verify import IMAGE, REPO, SHA, UUID


def read_regular(path, limit, allow_empty=False):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    try:
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_size > limit or (not allow_empty and info.st_size == 0):
            raise ValueError("unsafe or oversized input file")
        with os.fdopen(fd, "rb", closefd=False) as file:
            data = file.read(limit + 1)
        if len(data) != info.st_size:
            raise ValueError("input changed while reading")
        return data
    finally:
        os.close(fd)


def text_list(value, name, required):
    if not isinstance(value, list) or len(value) > 20 or (required and not value):
        raise ValueError(f"invalid {name}")
    if any(not isinstance(item, str) or not item.strip() or len(item.encode()) > 2000 for item in value):
        raise ValueError(f"invalid {name}")
    return value


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--state-dir", required=True)
    parser.add_argument("--handoff", required=True, help="JSON file with acceptanceCriteria, unresolvedFindings and nextAction")
    parser.add_argument("--verify-finstrel-claim", action="store_true")
    parser.add_argument("--workspace", help="Controller-claimed worker workspace")
    args = parser.parse_args()
    try:
        state = Path(args.state_dir)
        info = state.lstat()
        if not state.is_absolute() or not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
            raise ValueError("state directory must be private and operator-owned")
        handoff = json.loads(read_regular(Path(args.handoff), 16384))
        if not isinstance(handoff, dict) or set(handoff) != {"acceptanceCriteria", "unresolvedFindings", "nextAction"}:
            raise ValueError("handoff fields are invalid")
        criteria = text_list(handoff["acceptanceCriteria"], "acceptance criteria", True)
        findings = text_list(handoff["unresolvedFindings"], "unresolved findings", False)
        action = handoff["nextAction"]
        if not isinstance(action, str) or not action.strip() or len(action.encode()) > 1000:
            raise ValueError("invalid next action")
        fd = locked(state)
        try:
            if os.path.lexists(state / "cancel-requested.json"):
                raise ValueError("cancelled attempts cannot produce a checkpoint")
            receipt = json.loads(read_regular(state / "candidate-verification.json", 1048576))
            keys = ("version", "project", "repository", "issue", "base", "candidate", "bundleSha256", "verificationId", "verifierSha256", "image", "diffSha256", "files", "test")
            if not isinstance(receipt, dict) or set(receipt) != {*keys, "bindingSha256"}:
                raise ValueError("invalid candidate receipt")
            metadata = json.loads(read_regular(state / "verification.json", 4096))
            if not isinstance(metadata, dict) or metadata.get("version") != 1 or metadata.get("image") != IMAGE or metadata.get("verificationId") != receipt["verificationId"] or not isinstance(receipt["verificationId"], str) or not re.fullmatch(r"[0-9a-f]{32}", receipt["verificationId"]):
                raise ValueError("verification identity changed")
            binding = {key: receipt[key] for key in keys}
            serialized = json.dumps(binding, separators=(",", ":"), ensure_ascii=False).encode()
            if hashlib.sha256(serialized).hexdigest() != receipt["bindingSha256"]:
                raise ValueError("candidate binding changed")
            if receipt["version"] != 1 or receipt["image"] != IMAGE or not UUID.fullmatch(receipt["project"]) or not UUID.fullmatch(receipt["issue"]) or not REPO.fullmatch(receipt["repository"]) or not SHA.fullmatch(receipt["base"]) or not SHA.fullmatch(receipt["candidate"]):
                raise ValueError("invalid candidate identity")
            files = receipt["files"]
            if not isinstance(files, list) or not 1 <= len(files) <= 500 or any(not isinstance(path, str) or not path or len(path) > 1024 or path.startswith("/") or "\\" in path or any(ord(char) < 32 or ord(char) == 127 for char in path) or any(part in ("..", ".git") for part in path.lower().split("/")) for path in files):
                raise ValueError("invalid changed file list")
            if len(set(files)) != len(files) or files != sorted(files):
                raise ValueError("invalid changed file list")
            test = receipt["test"]
            if not isinstance(test, dict) or set(test) != {"command", "exitCode", "outputSha256", "outputBytes", "workspaceSha256"} or test["command"] != "npm-test" or type(test["exitCode"]) is not int or test["exitCode"] != 0 or type(test["outputBytes"]) is not int or not 0 <= test["outputBytes"] <= 1048576 or not isinstance(test["workspaceSha256"], str) or not re.fullmatch(r"[0-9a-f]{64}", test["workspaceSha256"]):
                raise ValueError("a passing isolated npm test is required")
            for filename, digest_key, limit, empty in [
                ("candidate.bundle", "bundleSha256", 64 * 1024 * 1024, False),
                ("verify.mjs", "verifierSha256", 1024 * 1024, False),
                ("candidate.diff", "diffSha256", 1024 * 1024, False),
            ]:
                data = read_regular(state / filename, limit, empty)
                if hashlib.sha256(data).hexdigest() != receipt[digest_key]:
                    raise ValueError(f"{filename} changed")
            output = read_regular(state / "test-output.log", 1024 * 1024, True)
            if len(output) != test["outputBytes"] or hashlib.sha256(output).hexdigest() != test["outputSha256"]:
                raise ValueError("test evidence changed")
            provenance = None
            provenance_path = state / "worker-provenance.json"
            if os.path.lexists(provenance_path):
                provenance = json.loads(read_regular(provenance_path, 8192))
                provenance_keys = ("version", "status", "workerContainer", "runId", "project", "repository", "issue", "base", "candidate", "workspaceSha256", "startedAt", "finishedAt", "restartCount")
                if isinstance(provenance, dict) and provenance.get("harness") == "pi":
                    provenance_keys += ("harness", "issueKey", "reportSha256", "dockerContext")
                if not isinstance(provenance, dict) or set(provenance) != {*provenance_keys, "provenanceSha256"}:
                    raise ValueError("invalid worker provenance")
                provenance_body = {key: provenance[key] for key in provenance_keys}
                encoded = json.dumps(provenance_body, separators=(",", ":"), ensure_ascii=False).encode()
                if hashlib.sha256(encoded).hexdigest() != provenance["provenanceSha256"]:
                    raise ValueError("worker provenance changed")
                expected_version = 2 if provenance.get("harness") == "pi" else 1
                if (provenance["version"] != expected_version or provenance["status"] != "observed_stopped" or
                    any(provenance[key] != receipt[key] for key in ("project", "repository", "issue", "base", "candidate")) or
                    any(not isinstance(provenance[key], str) or not re.fullmatch(r"[0-9a-f]{64}", provenance[key]) for key in ("workerContainer", "runId", "workspaceSha256")) or
                    any(not isinstance(provenance[key], str) or not provenance[key] for key in ("startedAt", "finishedAt")) or
                    type(provenance["restartCount"]) is not int or provenance["restartCount"] < 0):
                    raise ValueError("worker provenance does not match the candidate")
                if provenance.get("harness") == "pi":
                    report = read_regular(state / "worker-report.json", 16384)
                    if (not isinstance(provenance["dockerContext"], str) or not re.fullmatch(r"[A-Za-z0-9_.-]+", provenance["dockerContext"]) or
                        not isinstance(provenance["issueKey"], str) or not re.fullmatch(r"AS-[0-9]+", provenance["issueKey"]) or
                        not isinstance(provenance["reportSha256"], str) or hashlib.sha256(report).hexdigest() != provenance["reportSha256"]):
                        raise ValueError("worker report does not match provenance")
                    parsed_report = json.loads(report)
                    if not isinstance(parsed_report, dict) or parsed_report.get("issue") != provenance["issueKey"] or parsed_report.get("status") != "ready":
                        raise ValueError("worker report does not match the selected issue or is blocked")
            claim = None
            if args.verify_finstrel_claim:
                if provenance is None or provenance.get("harness") != "pi" or not args.workspace:
                    raise ValueError("a Pi worker and claimed workspace are required")
                resolved_state = state.resolve(strict=True)
                resolved_workspace = Path(args.workspace).resolve(strict=True)
                if (resolved_state == resolved_workspace or resolved_state in resolved_workspace.parents or
                    resolved_workspace in resolved_state.parents):
                    raise ValueError("controller state and worker workspace must be separate")
                from verify_finstrel_claim import verify_claim
                claim = verify_claim(receipt, provenance, criteria, args.workspace)
            elif args.workspace is not None:
                raise ValueError("workspace is only valid with claim verification")
            checkpoint = {
                "version": 1, "status": "awaiting_independent_review" if claim else ("awaiting_controller_claim" if provenance else "awaiting_worker_provenance"),
                "candidateBinding": receipt, "workerProvenance": provenance,
                "acceptanceCriteria": criteria, "unresolvedFindings": findings, "nextAction": action,
            }
            if claim is not None:
                checkpoint["controllerClaim"] = claim
            digest = hashlib.sha256(json.dumps(checkpoint, separators=(",", ":"), ensure_ascii=False).encode()).hexdigest()
            checkpoint["checkpointSha256"] = digest
            target = state / "review-checkpoint.json"
            out = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
            with os.fdopen(out, "w", encoding="utf-8") as file:
                json.dump(checkpoint, file, separators=(",", ":"), ensure_ascii=False)
                file.write("\n")
        finally:
            os.close(fd)
        print(f"Review checkpoint prepared: {target}")
        return 0
    except (ValueError, OSError, TypeError, KeyError, json.JSONDecodeError, subprocess.SubprocessError) as error:
        print(f"Checkpoint failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
