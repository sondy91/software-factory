#!/usr/bin/env python3
"""Import an approved candidate bundle into a new clean local repository.

This command never pushes or opens a pull request.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import stat
import subprocess
import sys

from candidate_checkpoint import read_regular
from candidate_publication_gate import require_reconciled_cancellation, require_review_pass
from isolated_candidate_verify import IMAGE, SHA


def git_env(home):
    return {
        "PATH": os.environ.get("PATH", ""),
        "HOME": str(home),
        "GIT_CONFIG_NOSYSTEM": "1",
        "GIT_CONFIG_GLOBAL": "/dev/null",
        "GIT_ALLOW_PROTOCOL": "file",
        "GIT_TERMINAL_PROMPT": "0",
        "GIT_NO_REPLACE_OBJECTS": "1",
    }


def git(home, repo, *arguments):
    result = subprocess.run(
        ["git", "-C", str(repo), "-c", "core.hooksPath=/dev/null", *arguments],
        env=git_env(home),
        capture_output=True,
        text=True,
        timeout=30,
    )
    if result.returncode:
        raise ValueError("clean repository Git operation failed")
    return result.stdout.strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--state-dir", required=True)
    parser.add_argument("--destination", required=True)
    parser.add_argument("--candidate", required=True)
    parser.add_argument("--plan-sha256", required=True)
    args = parser.parse_args()
    try:
        raise ValueError("Host Git import is disabled until untrusted bundle parsing is isolated")
        if not SHA.fullmatch(args.candidate) or len(args.plan_sha256) != 64:
            raise ValueError("invalid candidate SHA or plan digest")
        state = Path(args.state_dir)
        info = state.lstat()
        if not state.is_absolute() or not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
            raise ValueError("state directory must be private and operator-owned")
        destination = Path(args.destination)
        if not destination.is_absolute() or destination.exists() or destination.is_symlink():
            raise ValueError("destination must be a new absolute path")
        parent = destination.parent.resolve(strict=True)
        if any(os.path.lexists(ancestor / ".git") for ancestor in (parent, *parent.parents)):
            raise ValueError("destination must be outside a Git checkout")
        require_reconciled_cancellation(state)
        plan = json.loads(read_regular(state / "publication-plan.json", 8192))
        if not isinstance(plan, dict):
            raise ValueError("publication plan is missing")
        recorded = plan.get("planSha256")
        body = {key: value for key, value in plan.items() if key != "planSha256"}
        digest = hashlib.sha256(json.dumps(body, separators=(",", ":"), ensure_ascii=False).encode()).hexdigest()
        if (
            recorded != digest
            or recorded != args.plan_sha256
            or plan.get("status") != "approved_for_publication_plan"
            or plan.get("candidate") != args.candidate
        ):
            raise ValueError("publication plan does not match the approved candidate")
        checkpoint = json.loads(read_regular(state / "review-checkpoint.json", 1048576))
        if checkpoint.get("checkpointSha256") != plan.get("checkpointSha256"):
            raise ValueError("publication plan is not bound to the review checkpoint")
        binding = checkpoint.get("candidateBinding")
        if not isinstance(binding, dict) or binding.get("candidate") != args.candidate or binding.get("image") != IMAGE:
            raise ValueError("checkpoint is not bound to the requested candidate")
        require_review_pass(state, args.candidate, plan["checkpointSha256"])
        bundle = state / "candidate.bundle"
        bundle_bytes = read_regular(bundle, 64 * 1024 * 1024)
        if hashlib.sha256(bundle_bytes).hexdigest() != binding.get("bundleSha256"):
            raise ValueError("candidate bundle changed")
        destination.mkdir(mode=0o700)
        home = destination / ".factory-home"
        home.mkdir(mode=0o700)
        subprocess.run(
            ["git", "init", "-q", str(destination)],
            env=git_env(home),
            check=True,
            capture_output=True,
            timeout=15,
        )
        git(home, destination, "fetch", "-q", "--no-tags", str(bundle), "HEAD")
        fetched = git(home, destination, "rev-parse", "FETCH_HEAD^{commit}")
        if fetched != args.candidate:
            raise ValueError("imported candidate SHA does not match the approved candidate")
        git(home, destination, "checkout", "-q", "--detach", args.candidate)
        if git(home, destination, "rev-parse", "HEAD") != args.candidate:
            raise ValueError("clean repository HEAD does not match the approved candidate")
        git(home, destination, "merge-base", "--is-ancestor", binding["base"], args.candidate)
        receipt = {
            "version": 1,
            "candidate": args.candidate,
            "base": binding["base"],
            "planSha256": recorded,
            "destination": str(destination),
        }
        receipt["importSha256"] = hashlib.sha256(
            json.dumps(receipt, separators=(",", ":"), ensure_ascii=False).encode()
        ).hexdigest()
        target = state / "import-receipt.json"
        fd = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as file:
            json.dump(receipt, file, separators=(",", ":"), ensure_ascii=False)
            file.write("\n")
        print(f"Approved candidate imported: {destination}")
        print("Publication remains fenced; this command does not push or open a pull request")
        return 0
    except (ValueError, OSError, TypeError, KeyError, json.JSONDecodeError, subprocess.SubprocessError) as error:
        print(f"Candidate import failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
