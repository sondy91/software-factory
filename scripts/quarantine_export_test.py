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
import adopt_quarantined_candidate
from adopt_quarantined_candidate import bounded_export, read_worker_report, require_stopped_worker, validate_pi_report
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

    def test_pi_report_requires_safe_file_ready_issue_and_factory_contract(self):
        root = Path(self.temp.name)
        report_path = root / ".factory-worker-report.json"
        valid = {"issue": "AS-999", "status": "ready", "summary": "Synthetic fixture",
                 "tests": "Not run", "improvement": "Check fixture"}
        report_path.write_text(json.dumps(valid), encoding="utf-8")
        validate_pi_report(read_worker_report(root), "AS-999")
        for changed in [
            {"status": "blocked"}, {"issue": "AS-998"}, {"summary": "email person@example.com"},
            {"improvement": ""},
        ]:
            report_path.write_text(json.dumps({**valid, **changed}), encoding="utf-8")
            with self.assertRaises(ValueError):
                validate_pi_report(read_worker_report(root), "AS-999")
        report_path.write_text("x" * 16385, encoding="utf-8")
        with self.assertRaises(ValueError):
            read_worker_report(root)
        report_path.unlink()
        report_path.symlink_to(root / "missing")
        with self.assertRaises(OSError):
            read_worker_report(root)

    def test_pi_worker_mounts_must_match_exact_read_only_runtime(self):
        root = Path(self.temp.name)
        workspace, package, adapter = root / "work", root / "pi", root / "adapter.mjs"
        workspace.mkdir()
        package.mkdir()
        adapter.write_text("fixture", encoding="utf-8")
        container_id = "a" * 64
        labels = {
            "com.softwarefactory.run": "r",
            "com.softwarefactory.project": "p",
            "com.softwarefactory.repository": "repo",
            "com.softwarefactory.issue": "i",
            "com.softwarefactory.base": "base",
        }
        mounts = [
            {"Type": "bind", "Destination": "/work", "Source": str(workspace), "RW": True},
            {"Type": "bind", "Destination": "/opt/pi", "Source": str(package), "RW": False},
            {"Type": "bind", "Destination": "/opt/pi_rpc_adapter.mjs", "Source": str(adapter), "RW": False},
        ]
        container = {
            "Id": container_id, "Image": isolated_candidate_verify.IMAGE, "RestartCount": 0,
            "Config": {"Labels": labels, "User": "worker", "Env": ["HOME=/tmp", "PI_CODING_AGENT_DIR=/tmp/pi"]},
            "HostConfig": {"ReadonlyRootfs": True, "Privileged": False, "CapDrop": ["ALL"],
                           "CapAdd": None, "SecurityOpt": ["no-new-privileges"],
                           "PortBindings": {}, "PublishAllPorts": False, "Devices": [],
                           "DeviceRequests": None, "PidMode": "", "IpcMode": "private",
                           "Memory": 3 * 1024 * 1024 * 1024, "PidsLimit": 256,
                           "NanoCpus": 2000000000, "NetworkMode": "fixture-internal"},
            "NetworkSettings": {"Networks": {"fixture-internal": {}}},
            "Mounts": mounts, "State": {"Running": False, "Status": "exited", "ExitCode": 0,
                                        "OOMKilled": False, "Error": "", "StartedAt": "start", "FinishedAt": "end"},
        }
        network = {"Name": "fixture-internal", "Internal": True}
        response = lambda *args: mock.Mock(returncode=0, stdout=json.dumps([network if "network" in args else container]))
        with mock.patch.object(adopt_quarantined_candidate, "PI_PACKAGE", package), \
             mock.patch.object(adopt_quarantined_candidate, "PI_ADAPTER", adapter), \
             mock.patch.object(adopt_quarantined_candidate, "docker", side_effect=response):
            call = lambda harness: require_stopped_worker("ctx", container_id, workspace, "p", "repo", "i", "base", "r", harness)
            self.assertEqual(call("pi"), ("start", "end", 0))
            with self.assertRaises(ValueError):
                call("fixture")
            mounts[1]["RW"] = True
            with self.assertRaises(ValueError):
                call("pi")
            mounts[1]["RW"] = False
            mounts[2]["Source"] = str(root / "other.mjs")
            with self.assertRaises(ValueError):
                call("pi")
            mounts[2]["Source"] = str(adapter)
            mounts.append({"Type": "bind", "Destination": "/extra", "Source": str(root), "RW": False})
            with self.assertRaises(ValueError):
                call("pi")
            mounts.pop()
            container["Config"]["Env"].append("LINEAR_API_KEY=synthetic")
            with self.assertRaises(ValueError):
                call("pi")
            container["Config"]["Env"].pop()
            network["Internal"] = False
            with self.assertRaises(ValueError):
                call("pi")
            network["Internal"] = True
            container["Image"] = "sha256:" + "f" * 64
            with self.assertRaises(ValueError):
                call("pi")
            container["Image"] = isolated_candidate_verify.IMAGE
            container["HostConfig"]["ReadonlyRootfs"] = False
            with self.assertRaises(ValueError):
                call("pi")
            container["HostConfig"]["ReadonlyRootfs"] = True
            container["HostConfig"]["SecurityOpt"].append("seccomp=unconfined")
            with self.assertRaises(ValueError):
                call("pi")
            container["HostConfig"]["SecurityOpt"].pop()
            container["HostConfig"]["IpcMode"] = "container:other"
            with self.assertRaises(ValueError):
                call("pi")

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
