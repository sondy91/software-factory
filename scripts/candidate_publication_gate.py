#!/usr/bin/env python3
"""Check that a verified candidate may be presented for publication approval.

Cancellation must be reconciled first. Independent review must pass.
This command never publishes. An explicit --approve hash records a plan only.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys

from candidate_checkpoint import read_regular
from isolated_candidate_verify import IMAGE, SHA


def docker(*arguments):
    env = {"PATH": os.environ.get("PATH", ""), "HOME": str(Path.home())}
    return subprocess.run(["docker", *arguments], env=env, capture_output=True, text=True, timeout=15)


def require_reconciled_cancellation(state):
    cancel_requested = os.path.lexists(state / "cancel-requested.json")
    cancelled = os.path.lexists(state / "cancelled.json")
    if cancel_requested and not cancelled:
        raise ValueError("cancellation is unreconciled; stop the recorded verifier first")
    if cancelled:
        raise ValueError("cancelled attempts cannot be approved for publication")
    cidfile = state / "container.id"
    if not cidfile.exists():
        return
    container_id = read_regular(cidfile, 128).decode("utf-8").strip()
    if not re.fullmatch(r"[0-9a-f]{64}", container_id):
        raise ValueError("invalid verification container ID; reconcile manually")
    metadata = json.loads(read_regular(state / "verification.json", 4096))
    context = metadata.get("context")
    if not isinstance(context, str) or not re.fullmatch(r"[A-Za-z0-9_.-]+", context):
        raise ValueError("invalid verifier identity")
    remaining = docker("--context", context, "ps", "-aq", "--no-trunc", "--filter", f"id={container_id}")
    if remaining.returncode:
        raise ValueError("verification container state is unavailable; reconcile manually")
    if remaining.stdout.strip():
        observed = docker("--context", context, "inspect", "--format", "{{.State.Status}} {{.State.Running}}", container_id)
        if observed.returncode or observed.stdout.strip() != "exited false":
            raise ValueError("verification container is not confirmed stopped")
        raise ValueError("verification container remains; reconcile before publication approval")


def require_review_pass(state, candidate, checkpoint_sha256):
    raise ValueError("Independent review provenance is not verified; publication remains fenced")
    review = json.loads(read_regular(state / "independent-review.json", 8192))
    if not isinstance(review, dict):
        raise ValueError("independent review is missing")
    recorded = review.get("reviewSha256")
    body = {key: value for key, value in review.items() if key != "reviewSha256"}
    digest = hashlib.sha256(json.dumps(body, separators=(",", ":"), ensure_ascii=False).encode()).hexdigest()
    if recorded != digest:
        raise ValueError("independent review digest does not match")
    if (
        review.get("version") != 1
        or review.get("checkpointSha256") != checkpoint_sha256
        or review.get("candidate") != candidate
        or review.get("verdict") != "pass"
        or not isinstance(review.get("reviewer"), str)
        or not review["reviewer"].strip()
    ):
        raise ValueError("independent review has not passed for this candidate")
    return review


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--state-dir", required=True)
    parser.add_argument("--candidate", required=True)
    parser.add_argument("--checkpoint-sha256", required=True)
    parser.add_argument("--approve", help="Operator approval of the exact checkpoint SHA-256")
    args = parser.parse_args()
    try:
        if not SHA.fullmatch(args.candidate) or not re.fullmatch(r"[0-9a-f]{64}", args.checkpoint_sha256):
            raise ValueError("invalid candidate SHA or checkpoint digest")
        state = Path(args.state_dir)
        info = state.lstat()
        if not state.is_absolute() or not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
            raise ValueError("state directory must be private and operator-owned")
        require_reconciled_cancellation(state)
        checkpoint = json.loads(read_regular(state / "review-checkpoint.json", 1048576))
        if not isinstance(checkpoint, dict) or checkpoint.get("status") != "awaiting_independent_review":
            raise ValueError("review checkpoint is missing or not awaiting review")
        recorded = checkpoint.get("checkpointSha256")
        body = {key: value for key, value in checkpoint.items() if key != "checkpointSha256"}
        digest = hashlib.sha256(json.dumps(body, separators=(",", ":"), ensure_ascii=False).encode()).hexdigest()
        if recorded != digest or recorded != args.checkpoint_sha256:
            raise ValueError("checkpoint digest does not match")
        binding = checkpoint.get("candidateBinding")
        if not isinstance(binding, dict) or binding.get("candidate") != args.candidate or binding.get("image") != IMAGE:
            raise ValueError("checkpoint is not bound to the requested candidate")
        review = require_review_pass(state, args.candidate, recorded)
        if args.approve is None:
            print("Candidate is bound, cancellation is reconciled, and independent review passed")
            print("Publication remains fenced pending operator approval")
            return 0
        if args.approve != recorded:
            raise ValueError("operator approval does not match the reviewed checkpoint")
        plan = {
            "version": 1,
            "status": "approved_for_publication_plan",
            "candidate": args.candidate,
            "checkpointSha256": recorded,
            "reviewSha256": review["reviewSha256"],
        }
        plan["planSha256"] = hashlib.sha256(
            json.dumps(plan, separators=(",", ":"), ensure_ascii=False).encode()
        ).hexdigest()
        target = state / "publication-plan.json"
        fd = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as file:
            json.dump(plan, file, separators=(",", ":"), ensure_ascii=False)
            file.write("\n")
        print(f"Publication plan recorded: {target}")
        print("Publication remains fenced; this command does not push or open a pull request")
        return 0
    except (ValueError, OSError, TypeError, KeyError, json.JSONDecodeError, subprocess.SubprocessError) as error:
        print(f"Publication gate failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
