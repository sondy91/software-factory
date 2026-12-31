"""Private receipt/cancellation coordination for isolated candidate attempts."""
import fcntl
import json
import os
from pathlib import Path
import stat


def locked(state):
    if not hasattr(os, "O_NOFOLLOW"):
        raise ValueError("safe no-follow file access is unavailable")
    fd = os.open(Path(state) / "control.lock", os.O_RDWR | os.O_NOFOLLOW)
    if not stat.S_ISREG(os.fstat(fd).st_mode):
        os.close(fd)
        raise ValueError("unsafe control lock")
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        os.close(fd)
        raise
    return fd


def write_receipt(state, receipt):
    state = Path(state)
    fd = locked(state)
    try:
        if os.path.lexists(state / "cancel-requested.json"):
            raise ValueError("verification was cancelled; preserve state for reconciliation")
        target = state / "candidate-verification.json"
        out = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        with os.fdopen(out, "w", encoding="utf-8") as file:
            json.dump(receipt, file, separators=(",", ":"))
            file.write("\n")
    finally:
        os.close(fd)


def request_cancel(state, verification_id):
    state = Path(state)
    fd = locked(state)
    try:
        if os.path.lexists(state / "candidate-verification.json"):
            raise ValueError("verification already completed; do not cancel it")
        marker = state / "cancel-requested.json"
        try:
            out = os.open(marker, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        except FileExistsError:
            input_fd = os.open(marker, os.O_RDONLY | os.O_NOFOLLOW)
            try:
                info = os.fstat(input_fd)
                if not stat.S_ISREG(info.st_mode) or not 0 < info.st_size <= 4096:
                    raise ValueError("unsafe cancellation marker")
                with os.fdopen(input_fd, "r", encoding="utf-8", closefd=False) as file:
                    existing = json.load(file)
            finally:
                os.close(input_fd)
            if existing != {"verificationId": verification_id}:
                raise ValueError("cancellation marker differs") from None
        else:
            with os.fdopen(out, "w", encoding="utf-8") as file:
                json.dump({"verificationId": verification_id}, file)
    finally:
        os.close(fd)
