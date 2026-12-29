import unittest
from unittest.mock import patch, Mock
import subprocess

from ci_android_startup_scope import requires_startup

BASE = "a" * 40


class StartupScopeTest(unittest.TestCase):
    def check(self, diff, event="pull_request"):
        with patch("ci_android_startup_scope.subprocess.check_output",
                   side_effect=[b"", diff]):
            return requires_startup(BASE, event)

    def test_web_only(self):
        self.assertFalse(self.check(b"M\0lib/pwa_update_web.dart\0M\0lib/browser_download_web.dart\0"))

    def test_shared_native_unknown_and_deletions(self):
        for diff in (b"M\0lib/main.dart\0", b"M\0android/a\0", b"M\0unknown\0",
                     b"D\0lib/pwa_update_web.dart\0", b"A\0lib/pwa_update_web.dart\0",
                     b"M\0lib/pwa_update_web.dart\0M\0lib/pwa_update.dart\0",
                     b"", b"M\0", b"M\0lib/pwa_update_web.dart"):
            self.assertTrue(self.check(diff))

    def test_manual_and_missing_base(self):
        self.assertTrue(self.check(b"M\0lib/pwa_update_web.dart\0", "workflow_dispatch"))
        self.assertTrue(requires_startup("bad", "pull_request"))
        with patch("ci_android_startup_scope.subprocess.check_output",
                   side_effect=subprocess.CalledProcessError(128, "git")):
            self.assertTrue(requires_startup(BASE, "pull_request"))


if __name__ == "__main__":
    unittest.main()
