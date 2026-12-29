"""Skip Android emulator only for proven browser-only implementation edits."""
import os
import re
import subprocess

# These files are selected only by dart.library.js_interop conditional imports.
# Shared interfaces, native stubs, unknown paths, addition/deletion/rename and
# manual runs retain real startup validation.
WEB_ONLY = {
    "lib/browser_download_web.dart",
    "lib/pwa_install_web.dart",
    "lib/pwa_update_web.dart",
    "lib/training_browser_theme_web.dart",
}


def requires_startup(base, event, cwd=None):
    if event != "pull_request" or not re.fullmatch(r"[0-9a-f]{40}", base):
        return True
    def git(*args):
        return subprocess.check_output(["git", *args], cwd=cwd, timeout=30)
    try:
        git("merge-base", "--is-ancestor", base, "HEAD")
        raw = git("diff", "--name-status", "-z", "--no-renames", base, "HEAD", "--")
        if not raw.endswith(b"\0"):
            return True
        parts = raw[:-1].decode("utf-8").split("\0")
        if len(parts) % 2:
            return True
        return not all(status == "M" and path in WEB_ONLY
                       for status, path in zip(parts[::2], parts[1::2]))
    except (OSError, subprocess.SubprocessError, UnicodeError):
        return True


if __name__ == "__main__":
    run = requires_startup(os.environ.get("BASE", ""), os.environ["GITHUB_EVENT_NAME"])
    print("Run Android startup." if run else "Only browser-specific implementations changed.")
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
        output.write(f"run={str(run).lower()}\n")
