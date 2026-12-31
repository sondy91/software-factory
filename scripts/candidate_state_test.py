#!/usr/bin/env python3
"""Tests for cancellation fencing of isolated candidate receipts."""
import json
import os
import subprocess
import sys
from pathlib import Path
import tempfile
import unittest

from candidate_state import locked, request_cancel, write_receipt
from isolated_candidate_verify import run_bounded


class CandidateStateTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="candidate-state-test-")
        self.addCleanup(self.temp.cleanup)
        self.state = Path(self.temp.name)
        (self.state / "control.lock").touch(mode=0o600)
        self.ident = "1" * 32

    def test_cancel_fences_receipt_and_is_idempotent(self):
        request_cancel(self.state, self.ident)
        request_cancel(self.state, self.ident)
        with self.assertRaisesRegex(ValueError, "cancelled"):
            write_receipt(self.state, {"candidate": "fixture"})
        self.assertFalse((self.state / "candidate-verification.json").exists())
        with self.assertRaisesRegex(ValueError, "differs"):
            request_cancel(self.state, "2" * 32)

    def test_contended_lock_never_writes_cancellation(self):
        fd = locked(self.state)
        try:
            script = "from candidate_state import request_cancel; import sys; request_cancel(sys.argv[1], '1' * 32)"
            result = subprocess.run([sys.executable, "-c", script, str(self.state)], cwd=Path(__file__).parent, capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse((self.state / "cancel-requested.json").exists())
        finally:
            os.close(fd)
        request_cancel(self.state, self.ident)
        self.assertTrue((self.state / "cancel-requested.json").exists())

    def test_completed_receipt_fences_later_cancel(self):
        write_receipt(self.state, {"candidate": "fixture"})
        with self.assertRaisesRegex(ValueError, "already completed"):
            request_cancel(self.state, self.ident)
        self.assertEqual(json.loads((self.state / "candidate-verification.json").read_text()), {"candidate": "fixture"})
        self.assertFalse((self.state / "cancel-requested.json").exists())


class BoundedOutputTest(unittest.TestCase):
    def test_output_limit_fails_closed(self):
        command = [sys.executable, "-c", "import sys; sys.stdout.write('x' * 5000000)"]
        with self.assertRaisesRegex(ValueError, "output exceeded"):
            run_bounded(command, {"PATH": os.environ.get("PATH", "")}, 5)

    def test_cancellation_before_launch_runs_no_process(self):
        with tempfile.TemporaryDirectory(prefix="candidate-launch-test-") as directory:
            state = Path(directory)
            (state / "control.lock").touch(mode=0o600)
            request_cancel(state, "1" * 32)
            marker = state / "process-ran"
            command = [sys.executable, "-c", f"from pathlib import Path; Path({str(marker)!r}).touch()"]
            with self.assertRaisesRegex(ValueError, "cancelled before launch"):
                run_bounded(command, {"PATH": os.environ.get("PATH", "")}, 5, state)
            self.assertFalse(marker.exists())

    def test_timeout_fails_closed(self):
        command = [sys.executable, "-c", "import time; time.sleep(3)"]
        with self.assertRaisesRegex(ValueError, "timed out"):
            run_bounded(command, {"PATH": os.environ.get("PATH", "")}, 0.1)


if __name__ == "__main__":
    unittest.main()
