"""Observe candidate CI impact; never decide which checks run."""

import argparse
import json
import re
import subprocess

CHECKS = ("flutter", "android", "web", "sql", "signature")
SHA = re.compile(r"[0-9a-fA-F]{40}")


def path_checks(path):
    if path == ".github/workflows/verify-release-certificate.yml":
        return {"signature"}
    if path in {
        "docs/release-notes.md",
        "pubspec.yaml",
        "pubspec.lock",
        "analysis_options.yaml",
    } or path.startswith((".github/", "scripts/", "assets/")):
        return set(CHECKS)
    if re.fullmatch(r"(README|CHANGELOG|CONTRIBUTING|SECURITY)\.md", path) or (
        path.startswith("docs/") and path.endswith((".md", ".txt"))
    ):
        return set()
    if path == "test/browser_backup_test.dart" or re.fullmatch(
        r"test/support/backup_pwa_host_[a-z0-9_]+\.dart", path
    ):
        return {"flutter", "web"}
    if path.startswith("lib/") or (
        path.startswith("test/") and path.endswith(".dart")
    ):
        return {"flutter", "android", "web"}
    if path.startswith("android/"):
        checks = {"flutter", "android", "signature"}
        if path.startswith("android/app/src/main/res/"):
            checks.add("web")
        return checks
    if path.startswith("web/") or path == "vercel.json":
        return {"web"}
    if path == "docs/roadmap/treino-oauth-candidate.sql" or (
        path.startswith("supabase/sql/") and path.endswith(".sql")
    ):
        return {"sql"}
    return None


def result(scope, reason, checks, changed_count):
    return {
        "schema": 1,
        "scope": scope,
        "reason": reason,
        "checks": {name: name in checks for name in CHECKS},
        "changed_count": changed_count,
    }


def observe(base, head, *, cwd=None):
    def fallback(reason, count=None):
        return result("full", reason, CHECKS, count)

    if not SHA.fullmatch(base) or not SHA.fullmatch(head):
        return fallback("invalid_sha")

    def git(*args, check=True):
        return subprocess.run(
            ["git", *args], cwd=cwd, stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL, check=check, timeout=30,
        )

    try:
        for sha in (base, head):
            if git("cat-file", "-t", sha).stdout != b"commit\n":
                return fallback("invalid_object")
        ancestry = git("merge-base", "--is-ancestor", base, head, check=False)
        if ancestry.returncode:
            return fallback(
                "base_not_ancestor" if ancestry.returncode == 1 else "diff_failed"
            )
        raw = git(
            "diff", "--no-ext-diff", "--no-textconv", "--name-only", "-z",
            "--no-renames", base, head, "--",
        ).stdout
        if raw and not raw.endswith(b"\0"):
            return fallback("invalid_diff")
        paths = raw[:-1].decode("utf-8").split("\0") if raw else []
        if "" in paths:
            return fallback("invalid_diff")
    except (OSError, subprocess.SubprocessError, UnicodeError):
        return fallback("diff_failed")

    selected = set()
    for path in paths:
        checks = path_checks(path)
        if checks is None:
            return fallback("unknown_path", len(paths))
        selected.update(checks)
    if not paths:
        return result("none", "no_changes", selected, 0)
    if not selected:
        return result("docs", "documentation_only", selected, len(paths))
    if selected == set(CHECKS):
        return fallback("complete_impact", len(paths))
    return result("targeted", "known_paths", selected, len(paths))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", required=True)
    parser.add_argument("--head", required=True)
    parser.add_argument("--mode", default="pr", choices=("pr",))
    args = parser.parse_args()
    print(json.dumps(observe(args.base, args.head), sort_keys=True, separators=(",", ":")))


if __name__ == "__main__":
    main()
