#!/usr/bin/env python3
"""Record an independent review verdict bound to a quarantined checkpoint.

This command never publishes a candidate.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import stat
import sys

from candidate_checkpoint import read_regular
from isolated_candidate_verify import IMAGE, SHA


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--state-dir", required=True)
    parser.add_argument("--candidate", required=True)
    parser.add_argument("--checkpoint-sha256", required=True)
    parser.add_argument("--verdict", required=True, choices=["pass", "fail"])
    parser.add_argument("--reviewer", required=True)
    args = parser.parse_args()
    try:
        if not SHA.fullmatch(args.candidate) or len(args.checkpoint_sha256) != 64:
            raise ValueError("invalid candidate SHA or checkpoint digest")
        if not args.reviewer.strip() or len(args.reviewer.encode()) > 200:
            raise ValueError("invalid reviewer identity")
        state = Path(args.state_dir)
        info = state.lstat()
        if not state.is_absolute() or not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
            raise ValueError("state directory must be private and operator-owned")
        if os.path.lexists(state / "cancel-requested.json") or os.path.lexists(state / "cancelled.json"):
            raise ValueError("cancelled attempts cannot be reviewed")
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
        review = {
            "version": 1,
            "status": "unverified_attestation",
            "checkpointSha256": recorded,
            "candidate": args.candidate,
            "verdict": args.verdict,
            "reviewer": args.reviewer.strip(),
        }
        review["reviewSha256"] = hashlib.sha256(
            json.dumps(review, separators=(",", ":"), ensure_ascii=False).encode()
        ).hexdigest()
        target = state / "independent-review.json"
        fd = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as file:
            json.dump(review, file, separators=(",", ":"), ensure_ascii=False)
            file.write("\n")
        print(f"Unverified reviewer attestation recorded: {target}")
        return 0
    except (ValueError, OSError, TypeError, KeyError, json.JSONDecodeError) as error:
        print(f"Independent review failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
