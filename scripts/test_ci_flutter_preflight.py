"""Exercise the preflight used by the Web and Android PR jobs."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).with_name("ci_flutter_preflight.sh").resolve()


class FlutterPreflightTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.git("init", "-q")
        self.lock = self.root / "pubspec.lock"
        self.lock.write_text("original\n")
        self.git("add", "pubspec.lock")
        self.git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.test",
                 "commit", "-qm", "fixture")

        bin_dir = self.root / "bin"
        bin_dir.mkdir()
        dart = bin_dir / "dart"
        dart.write_text("""#!/bin/sh
[ "$*" = 'format --output=none --set-exit-if-changed lib test tool' ] || exit 99
exit "${DART_EXIT:-0}"
""")
        dart.chmod(0o755)
        self.path = f"{bin_dir}{os.pathsep}{os.environ['PATH']}"

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.root, text=True)

    def preflight(self, dart_exit=0):
        return subprocess.run(
            ["bash", str(SCRIPT)], cwd=self.root,
            env={**os.environ, "PATH": self.path, "DART_EXIT": str(dart_exit)},
            capture_output=True, text=True, check=False,
        )

    def test_clean_checkout_passes(self):
        result = self.preflight()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_formatter_failure_is_fatal(self):
        result = self.preflight(dart_exit=1)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Dart formatting check failed", result.stdout)

    def test_lockfile_drift_is_fatal_and_preserved(self):
        self.lock.write_text("changed by pub get\n")
        for staged in (False, True):
            with self.subTest(staged=staged):
                if staged:
                    self.git("add", "pubspec.lock")
                before = self.git("status", "--porcelain")
                result = self.preflight()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("pubspec.lock must be tracked", result.stdout)
                self.assertEqual("changed by pub get\n", self.lock.read_text())
                self.assertEqual(before, self.git("status", "--porcelain"))

    def test_untracked_lockfile_is_rejected(self):
        self.git("rm", "--cached", "pubspec.lock")
        self.assertNotEqual(self.preflight().returncode, 0)


if __name__ == "__main__":
    unittest.main()
