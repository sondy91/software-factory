#!/usr/bin/env python3
"""Tests for bounded export streaming; no Docker or real repository."""
import os
from pathlib import Path
import sys
import tempfile
import unittest

import isolated_candidate_verify
from adopt_quarantined_candidate import bounded_export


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

    def test_timeout_is_not_a_success(self):
        with self.assertRaisesRegex(ValueError, "timed out"):
            bounded_export([sys.executable, "-c", "import time; time.sleep(3)"], self.env, self.output, 0.1)


if __name__ == "__main__":
    unittest.main()
