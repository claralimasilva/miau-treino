import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

from ci_scope import CHECKS, observe


class ScopeTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.repo = Path(directory.name)
        self.git("init", "-q")
        self.git("config", "user.name", "CI Test")
        self.git("config", "user.email", "ci@example.invalid")
        self.base = self.commit()

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.repo, text=True).strip()

    def write(self, name):
        path = self.repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("fixture\n", encoding="utf-8")

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-qm", "fixture", "--allow-empty")
        return self.git("rev-parse", "HEAD")

    def scope(self, *paths):
        self.base = self.commit()
        for path in paths:
            self.write(path)
        return observe(self.base, self.commit(), cwd=self.repo)

    def assert_checks(self, outcome, *expected):
        self.assertEqual(set(outcome["checks"]), set(CHECKS))
        self.assertEqual({k for k, v in outcome["checks"].items() if v}, set(expected))

    def test_docs_and_release_exceptions(self):
        doc = self.scope("README.md", "docs/help.md")
        self.assertEqual(doc["scope"], "docs")
        self.assert_checks(doc)
        self.assert_checks(self.scope("docs/roadmap/treino-oauth-candidate.sql"), "sql")
        self.assert_checks(self.scope("docs/release-notes.md"), *CHECKS)

    def test_browser_backup_and_shared_runtime(self):
        self.assert_checks(
            self.scope("test/browser_backup_test.dart", "test/support/backup_pwa_host_web.dart"),
            "flutter", "web",
        )
        self.assert_checks(self.scope("lib/main.dart"), "flutter", "android", "web")

    def test_android_resources_and_certificate(self):
        self.assert_checks(
            self.scope("android/app/src/main/res/raw/sound.wav"),
            "flutter", "android", "web", "signature",
        )
        self.assert_checks(
            self.scope(".github/workflows/verify-release-certificate.yml"), "signature",
        )

    def test_rename_tracks_both_sides(self):
        self.write("android/legacy.txt")
        self.base = self.commit()
        (self.repo / "docs").mkdir()
        self.git("mv", "android/legacy.txt", "docs/new.md")
        outcome = observe(self.base, self.commit(), cwd=self.repo)
        self.assertEqual(outcome["changed_count"], 2)
        self.assert_checks(outcome, "flutter", "android", "signature")

    def test_deletion(self):
        self.write("web/index.html")
        self.base = self.commit()
        self.git("rm", "web/index.html")
        self.assert_checks(observe(self.base, self.commit(), cwd=self.repo), "web")

    def test_git_failure_and_invalid_sha(self):
        actual = subprocess.run

        def mock_run(args, **kwargs):
            if args[1] == "diff":
                raise subprocess.CalledProcessError(128, args)
            return actual(args, **kwargs)

        with patch("ci_scope.subprocess.run", side_effect=mock_run):
            failed = observe(self.base, self.base, cwd=self.repo)
        self.assertEqual(failed["reason"], "diff_failed")
        self.assert_checks(failed, *CHECKS)
        invalid = observe(self.base, "HEAD", cwd=self.repo)
        self.assertEqual(invalid["reason"], "invalid_sha")
        self.assert_checks(invalid, *CHECKS)

    def test_unrelated_ancestry_and_unknown_path(self):
        outcome = observe(self.commit(), self.base, cwd=self.repo)
        self.assertEqual(outcome["reason"], "base_not_ancestor")
        self.assert_checks(outcome, *CHECKS)
        unknown = self.scope("unfamiliar-file.sql")
        self.assertEqual(unknown["reason"], "unknown_path")
        self.assert_checks(unknown, *CHECKS)
        self.assertNotIn("unfamiliar-file", json.dumps(unknown))

    def test_deterministic_cli(self):
        script = Path(__file__).with_name("ci_scope.py").resolve()
        argv = [sys.executable, str(script), "--base", self.base, "--head", self.base, "--mode", "pr"]
        a = subprocess.check_output(argv, cwd=self.repo, text=True)
        self.assertEqual(a, subprocess.check_output(argv, cwd=self.repo, text=True))
        self.assertEqual(len(a.splitlines()), 1)
        self.assertEqual(json.loads(a)["reason"], "no_changes")


if __name__ == "__main__":
    unittest.main()
