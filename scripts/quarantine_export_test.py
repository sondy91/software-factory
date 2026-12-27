#!/usr/bin/env python3
"""Tests for bounded export streaming; no Docker or real repository."""
import contextlib
import io
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

import isolated_candidate_verify
from adopt_quarantined_candidate import bounded_export
from reconcile_quarantine_export import main as reconcile_export


class ExportTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="quarantine-export-test-")
        self.addCleanup(self.temp.cleanup)
        self.output = Path(self.temp.name) / "fixture.bundle"
        self.env = {"PATH": os.environ.get("PATH", "")}

    def test_copies_bounded_stdout(self):
        bounded_export([sys.executable, "-c", "import sys; sys.stdout.buffer.write(b'fixture')"], self.env, self.output)
        self.assertEqual(self.output.read_bytes(), b"fixture")
        self.assertEqual(self.output.stat().st_mode & 0o777, 0o600)

    def test_oversized_output_is_rejected(self):
        original = isolated_candidate_verify.MAX_BUNDLE
        isolated_candidate_verify.MAX_BUNDLE = 128
        self.addCleanup(setattr, isolated_candidate_verify, "MAX_BUNDLE", original)
        with self.assertRaisesRegex(ValueError, "size limit"):
            bounded_export([sys.executable, "-c", "print('x' * 1024)"], self.env, self.output)

    def test_stop_marker_blocks_launch(self):
        state = Path(self.temp.name)
        (state / "control.lock").touch(mode=0o600)
        (state / "export-stop-requested.json").write_text("{}", encoding="utf-8")
        marker = state / "process-ran"
        command = [sys.executable, "-c", f"from pathlib import Path; Path({str(marker)!r}).touch()"]
        with self.assertRaisesRegex(ValueError, "stopped before launch"):
            bounded_export(command, self.env, self.output, control_root=state)
        self.assertFalse(marker.exists())

    def prepare_export_state(self):
        state = Path(self.temp.name)
        (state / "control.lock").touch(mode=0o600)
        (state / "export-record.json").write_text(json.dumps({
            "version": 1, "context": "fixture", "endpoint": "unix:///tmp/docker.sock",
            "exportId": "1" * 32, "image": isolated_candidate_verify.IMAGE,
        }), encoding="utf-8")
        return state

    def test_missing_container_id_is_uncertain_and_fenced(self):
        state = self.prepare_export_state()
        with mock.patch.object(sys, "argv", ["reconcile_quarantine_export.py", "--export-root", str(state)]), contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(reconcile_export(), 1)
        self.assertTrue((state / "export-stop-requested.json").is_file())
        self.assertFalse((state / "export-stopped.json").exists())

    def test_completed_export_cannot_be_cancelled(self):
        state = self.prepare_export_state()
        (state / "export-completed.json").write_text("{}", encoding="utf-8")
        with mock.patch.object(sys, "argv", ["reconcile_quarantine_export.py", "--export-root", str(state)]), contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(reconcile_export(), 1)
        self.assertFalse((state / "export-stop-requested.json").exists())

    def test_timeout_is_not_a_success(self):
        with self.assertRaisesRegex(ValueError, "timed out"):
            bounded_export([sys.executable, "-c", "import time; time.sleep(3)"], self.env, self.output, 0.1)


if __name__ == "__main__":
    unittest.main()
