#!/usr/bin/env python3
"""Controller claim binding tests using synthetic files and no network."""
import hashlib
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest import mock

import verify_finstrel_claim as claims


class ClaimBindingTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="factory-claim-binding-")
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name)
        self.env = mock.patch.dict(os.environ, {"HOME": str(self.home)})
        self.env.start()
        self.addCleanup(self.env.stop)
        self.issue, self.base, self.run_id = "11111111-1111-1111-1111-111111111111", "a" * 40, "b" * 64
        self.work_temp = tempfile.TemporaryDirectory(prefix="factory-claim-work-")
        self.addCleanup(self.work_temp.cleanup)
        self.workspace = Path(self.work_temp.name)
        self.registry = self.home / "Library/Application Support/SoftwareFactory/claims"
        self.registry.mkdir(parents=True, mode=0o700)
        self.claim = self.registry / self.issue
        self.claim.mkdir(mode=0o700)
        self.criteria = ["Synthetic criterion", "Another criterion"]
        criteria_hash = hashlib.sha256(json.dumps(self.criteria, separators=(",", ":"), ensure_ascii=False).encode()).hexdigest()
        self.target = {"project": claims.PROJECT, "owner": claims.OWNER, "issueId": self.issue,
                       "issue": "AS-999", "repo": claims.REPO, "base": "main", "baseSha": self.base,
                       "criteriaSha256": criteria_hash}
        self.binding = {"project": claims.PROJECT, "repository": claims.REPO, "issue": self.issue, "base": self.base}
        self.provenance = {"harness": "pi", "issueKey": "AS-999", "runId": self.run_id,
                           "workspaceSha256": hashlib.sha256(str(self.workspace.resolve()).encode()).hexdigest(),
                           "startedAt": "start", "finishedAt": "end", "restartCount": 0}
        for name, value in {
            "launcher-pid": str(os.getppid()), "work-root": str(self.workspace), "run-id": self.run_id,
            "target.json": json.dumps(self.target, separators=(",", ":")),
        }.items():
            path = self.claim / name
            path.write_text(value + "\n", encoding="utf-8")
            path.chmod(0o600)

    def verify(self, target=None, worker=("start", "end", 0), criteria=None):
        return claims.verify_claim(self.binding, self.provenance, self.criteria if criteria is None else criteria,
                                   self.workspace, check_target=lambda *_: self.target if target is None else target,
                                   check_worker=lambda: worker)

    def test_matching_controller_claim_binds_exact_target(self):
        result = self.verify()
        self.assertEqual(result["runId"], self.run_id)
        self.assertEqual(result["ownerPid"], os.getppid())
        self.assertEqual(result["targetSha256"], hashlib.sha256((self.claim / "target.json").read_bytes()).hexdigest())

    def test_stale_target_criteria_or_worker_are_rejected(self):
        for target, criteria, worker in [
            ({**self.target, "baseSha": "f" * 40}, None, ("start", "end", 0)),
            (None, ["Changed criterion"], ("start", "end", 0)),
            (None, None, ("start", "end", 1)),
        ]:
            with self.assertRaises(ValueError):
                self.verify(target, worker, criteria)

    def test_wrong_owner_run_workspace_and_unsafe_files_are_rejected(self):
        for name, value in [("launcher-pid", "1\n"), ("run-id", "c" * 64 + "\n"), ("work-root", "/tmp\n")]:
            path = self.claim / name
            original = path.read_bytes()
            path.write_text(value, encoding="utf-8")
            with self.assertRaises(ValueError):
                self.verify()
            path.write_bytes(original)
        run_path = self.claim / "run-id"
        run_path.unlink()
        run_path.symlink_to(self.claim / "launcher-pid")
        with self.assertRaises(OSError):
            self.verify()

    def test_claim_change_during_preflight_is_rejected(self):
        def change(*_):
            (self.claim / "run-id").write_text("c" * 64 + "\n", encoding="utf-8")
            return self.target
        with self.assertRaisesRegex(ValueError, "claim changed"):
            claims.verify_claim(self.binding, self.provenance, self.criteria, self.workspace,
                                check_target=change, check_worker=lambda: ("start", "end", 0))

    def test_missing_controller_auth_is_rejected_without_lookup(self):
        with mock.patch.dict(os.environ, {"HOME": str(self.home)}, clear=True), \
             mock.patch.object(claims.subprocess, "run") as run:
            with self.assertRaisesRegex(ValueError, "credential"):
                claims.live_target(self.issue, "AS-999", self.base)
            run.assert_not_called()

    def test_worker_workspace_inside_operator_home_is_rejected(self):
        inside = self.home / "personal-workspace"
        inside.mkdir()
        (self.claim / "work-root").write_text(str(inside) + "\n", encoding="utf-8")
        self.provenance["workspaceSha256"] = hashlib.sha256(str(inside.resolve()).encode()).hexdigest()
        with self.assertRaisesRegex(ValueError, "outside the operator home"):
            claims.verify_claim(self.binding, self.provenance, self.criteria, inside,
                                check_target=lambda *_: self.target, check_worker=lambda: ("start", "end", 0))


if __name__ == "__main__":
    unittest.main()
