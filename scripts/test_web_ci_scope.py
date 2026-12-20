"""Exercise the Web workflow's checkout/scope shell against disposable Git repos."""
import os
from pathlib import Path
import subprocess
import tempfile
import textwrap
import unittest

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / ".github/workflows/web-build.yml"


def web_scope_command():
    # Read only the run block of the named step; no YAML package is needed.
    source = WORKFLOW.read_text()
    scope = source.split("      - name: Determine web build scope\n", 1)[1]
    scope = scope.split("        run: |\n", 1)[1].split("\n      - ", 1)[0]
    return textwrap.dedent(scope)


class WebScopeTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.repo = Path(directory.name)
        self.git("init", "-q")
        self.git("config", "user.name", "Scope Test")
        self.git("config", "user.email", "scope@example.invalid")
        self.base = self.commit()
        self.git("update-ref", "refs/remotes/origin/main", self.base)

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.repo, text=True).strip()

    def commit(self, *changed):
        for path in changed:
            file = self.repo / path
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text("fixture\n")
        self.git("add", "-A")
        self.git("commit", "-qm", "fixture", "--allow-empty")
        return self.git("rev-parse", "HEAD")

    def observe(self, *, event="pull_request", base=None, refresh="", quality_runs=0):
        output = self.repo / ".git/scope-output"
        output.unlink(missing_ok=True)
        fake_gh = self.repo / ".git/gh"
        fake_gh.write_text('#!/bin/sh\nprintf "%s\\n" "$FIXTURE_QUALITY_RUNS"\n')
        fake_gh.chmod(0o755)
        env = dict(os.environ, EVENT=event, BASE=self.base if base is None else base,
                   REFRESH=refresh, GITHUB_OUTPUT=str(output),
                   PATH=str(fake_gh.parent) + os.pathsep + os.environ["PATH"],
                   GITHUB_REPOSITORY="fixture/miau",
                   FIXTURE_QUALITY_RUNS=str(quality_runs))
        subprocess.run(["bash", "-c", web_scope_command()], cwd=self.repo, env=env,
                       check=True, capture_output=True, text=True)
        return dict(line.split("=", 1) for line in output.read_text().splitlines())

    def test_backup_only_still_tests_chrome_without_building(self):
        for path in (
            "test/browser_backup_test.dart",
            "test/support/backup_pwa_host_stub.dart",
            "test/support/backup_pwa_host_web.dart",
        ):
            with self.subTest(path=path):
                self.commit(path)
                self.assertEqual(self.observe(), {"build": "false", "chrome": "true"})

    def test_gymiau_and_today_tests_run_in_chrome_without_build(self):
        paths = (
            "test/gymiau_feed_test.dart",
            "test/gymiau_feed_keyboard_test.dart",
            "test/gymiau_recent_comments_test.dart",
            "test/gymiau_reaction_list_test.dart",
            "test/gymiau_interactions_test.dart",
            "test/today_workout_preview_test.dart",
        )
        browser_invocation = next(
            line for line in WORKFLOW.read_text().splitlines()
            if "flutter test --no-pub --platform chrome" in line
        )
        for path in paths:
            with self.subTest(path=path):
                self.assertIn(path, browser_invocation)
                base = self.git("rev-parse", "HEAD")
                self.commit(path)
                self.assertEqual(self.observe(base=base), {"build": "false", "chrome": "true"})

    def test_shared_code_and_tests_keep_full_web_build(self):
        self.commit("lib/main.dart", "test/browser_backup_test.dart")
        self.assertEqual(self.observe(), {"build": "true", "chrome": "true"})

    def test_docs_only_keep_existing_skip(self):
        self.commit("docs/readme.md")
        self.assertEqual(self.observe(), {"build": "false", "chrome": "false"})

    def test_unknown_base_keeps_full_web_build(self):
        self.assertEqual(self.observe(base="bad-ref"), {"build": "true", "chrome": "true"})

    def test_current_and_stale_main_keep_existing_behavior(self):
        self.assertEqual(self.observe(event="workflow_run"), {"build": "true", "chrome": "true"})
        self.commit("README.md")
        self.assertEqual(self.observe(event="workflow_run"), {"build": "false", "chrome": "false"})

    def test_manual_validation_still_builds(self):
        self.assertEqual(self.observe(event="workflow_dispatch"),
                         {"build": "true", "chrome": "true"})


    def test_publication_refresh_requires_current_tested_main(self):
        event = "workflow_dispatch"
        self.assertEqual(self.observe(event=event, refresh="true", quality_runs=1),
                         {"build": "true", "chrome": "true"})
        self.assertEqual(self.observe(event=event, refresh="true", quality_runs=0),
                         {"build": "false", "chrome": "false"})
        self.commit("README.md")
        self.assertEqual(self.observe(event=event, refresh="true", quality_runs=1),
                         {"build": "false", "chrome": "false"})


if __name__ == "__main__":
    unittest.main()
