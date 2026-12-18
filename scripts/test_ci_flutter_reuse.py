import io
import json
import subprocess
import unittest
import zipfile
from unittest.mock import Mock

from ci_flutter_reuse import NoProof, PROOF, REQUIRED, WORKFLOW, verify


class ReuseTests(unittest.TestCase):
    def setUp(self):
        self.repo = "owner/repo"
        self.base, self.head, self.main, self.tested, self.tree = [c * 40 for c in "abcde"]
        self.objects = {
            s: {"tree": {"sha": self.tree}, "parents": [{"sha": p} for p in (self.base, self.head)]}
            for s in (self.main, self.tested)
        }
        self.receipt = {"schema": 1, "repo": self.repo, "run": 43, "attempt": 1, "pr": 7,
                        "base": self.base, "head": self.head, "tested": self.tested, "tree": self.tree}
        parent_repo = {"id": 5}
        self.pull = {"number": 7, "merge_commit_sha": self.main, "merged_at": "today",
                     "base": {"ref": "main", "repo": parent_repo},
                     "head": {"sha": self.head, "repo": {"id": 5}}}
        self.run = {"id": 43, "event": "pull_request", "path": WORKFLOW, "status": "completed",
                    "conclusion": "success", "head_sha": self.head, "run_attempt": 1,
                    "repository": parent_repo, "head_repository": {"id": 5}}
        self.jobs = [{"name": name, "conclusion": "success",
                      "steps": [{"name": s, "conclusion": "success"} for s in sorted(steps)]}
                     for name, steps in (("quality", REQUIRED),
                                         ("quality-proof", {"Sign Flutter tree proof", "Verify Flutter tree proof"}))]
        self.artifacts = [{"name": "flutter-quality-proof", "id": 91, "expired": False,
                           "size_in_bytes": 300}]
        self.attest = Mock()
        self.unchanged = Mock(return_value=True)

    def check(self):
        def api(path, *, raw=False):
            if path.startswith("commits/"):
                return [self.pull]
            if path.startswith("actions/workflows/"):
                return {"workflow_runs": [self.run]}
            if path.endswith("/jobs?per_page=100"):
                return {"jobs": self.jobs}
            if path.endswith("?name=flutter-quality-proof"):
                return {"artifacts": self.artifacts}
            self.assertEqual(path, "actions/artifacts/91/zip")
            self.assertTrue(raw)
            buffer = io.BytesIO()
            with zipfile.ZipFile(buffer, "w") as z:
                z.writestr(PROOF, json.dumps(self.receipt))
            return buffer.getvalue()
        return verify(self.repo, 5, self.base, self.main, api=api, obj=self.objects.__getitem__,
                      workflow_unchanged=self.unchanged, attest=self.attest)

    def test_git_tree_identity_can_survive_different_commit_sha(self):
        self.assertEqual(self.check(), 43)
        self.attest.assert_called_once_with(json.dumps(self.receipt).encode(), self.tested, 7)

    def test_changed_tree_never_reused(self):
        self.objects[self.tested]["tree"]["sha"] = "f" * 40
        with self.assertRaises(NoProof):
            self.check()
        self.attest.assert_not_called()

    def test_no_single_merge_parent_pair_falls_back(self):
        self.objects[self.main]["parents"].pop()
        with self.assertRaises(NoProof):
            self.check()

    def test_synthetic_merge_of_stale_base_is_rejected(self):
        self.objects[self.tested]["parents"][0]["sha"] = "f" * 40
        with self.assertRaises(NoProof):
            self.check()

    def test_workflow_or_verifier_change_uses_full_ci(self):
        self.unchanged.return_value = False
        with self.assertRaises(NoProof):
            self.check()

    def test_rejects_fork_and_nonmatching_merged_pr(self):
        for detail, value in (("repo", {"id": 6}), ("sha", "f" * 40)):
            with self.subTest(detail=detail):
                self.pull["head"][detail] = value
                with self.assertRaises(NoProof):
                    self.check()
                self.pull["head"].update(repo={"id": 5}, sha=self.head)

    def test_skipped_flutter_step_and_missing_proof_are_rejected(self):
        self.jobs[0]["steps"][0]["conclusion"] = "skipped"
        with self.assertRaises(NoProof):
            self.check()
        self.jobs[0]["steps"][0]["conclusion"] = "success"
        self.artifacts.clear()
        with self.assertRaises(NoProof):
            self.check()

    def test_rejects_rerun_non_success_or_other_workflow(self):
        for key, bad in (("run_attempt", 2), ("conclusion", "cancelled"), ("path", "wrong.yml")):
            with self.subTest(key=key):
                old = self.run[key]
                self.run[key] = bad
                with self.assertRaises(NoProof):
                    self.check()
                self.run[key] = old

    def test_receipt_must_match_run_and_pr(self):
        for key, bad in (("run", 44), ("attempt", 2), ("pr", 8), ("base", "f" * 40)):
            with self.subTest(key=key):
                old = self.receipt[key]
                self.receipt[key] = bad
                with self.assertRaises(NoProof):
                    self.check()
                self.receipt[key] = old

    def test_invalid_attestation_cannot_return_verified_run(self):
        self.attest.side_effect = subprocess.CalledProcessError(1, "gh")
        with self.assertRaises(subprocess.CalledProcessError):
            self.check()


if __name__ == "__main__":
    unittest.main()
