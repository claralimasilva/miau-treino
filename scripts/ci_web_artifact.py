"""Recover only a successful, same-repository, same-checkout Web artifact."""
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import subprocess
import tempfile
import zipfile

LIMIT = 512 * 1024 * 1024
REQUIRED = {"index.html", "flutter_bootstrap.js", "manifest.json",
            "miau-sw.js", "icons/Icon-192.png", "icons/Icon-maskable-512.png"}


def run_ids(runs, repo, sha, current_run):
    for run in runs:
        if (run.get("id") != current_run and isinstance(run.get("id"), int)
                and run.get("event") in {"workflow_run", "workflow_dispatch"}
                and run.get("head_branch") == "main" and run.get("head_sha") == sha
                and run.get("status") == "completed" and run.get("conclusion") == "success"
                and (run.get("head_repository") or {}).get("full_name") == repo
                and run.get("path") == ".github/workflows/web-build.yml"):
            yield run["id"]


def artifact_for(artifacts, sha):
    matching = [a for a in artifacts if a.get("name") == f"miau-treino-web-{sha}"]
    if len(matching) != 1:
        return None
    a = matching[0]
    if (a.get("expired") is not False or not isinstance(a.get("id"), int)
            or not isinstance(a.get("size_in_bytes"), int)
            or not 0 < a["size_in_bytes"] <= LIMIT
            or not re.fullmatch(r"sha256:[0-9a-f]{64}", a.get("digest") or "")):
        return None
    return a


def unpack(archive, destination, digest):
    if archive.stat().st_size > LIMIT:
        raise ValueError("archive too large")
    with archive.open("rb") as stream:
        if "sha256:" + hashlib.file_digest(stream, "sha256").hexdigest() != digest:
            raise ValueError("archive digest mismatch")
    with zipfile.ZipFile(archive) as z:
        files = set()
        seen = set()
        if sum(i.file_size for i in z.infolist()) > LIMIT:
            raise ValueError("expanded archive too large")
        for info in z.infolist():
            raw = info.filename.rstrip("/")
            path = PurePosixPath(raw)
            mode = stat.S_IFMT(info.external_attr >> 16)
            if (not raw or path.is_absolute() or path.as_posix() != raw
                    or ".." in path.parts or "\\" in raw or raw in seen
                    or mode not in (0, stat.S_IFREG, stat.S_IFDIR)
                    or info.flag_bits & 1):
                raise ValueError("unsafe archive path or type")
            seen.add(raw)
            out = destination.joinpath(*path.parts)
            if info.is_dir():
                out.mkdir(parents=True, exist_ok=True)
            else:
                files.add(raw)
                out.parent.mkdir(parents=True, exist_ok=True)
                with z.open(info) as src, out.open("xb") as dst:
                    shutil.copyfileobj(src, dst)
        if not REQUIRED <= files:
            raise ValueError("missing required Web assets")
        # Match the original offline cache digest to every cacheable file.
        # Metadata is deliberately excluded by prepare_web.py.
        worker = (destination / "miau-sw.js").read_text(encoding="utf-8")
        manifest = re.search(r"^const FILES = (.+);$", worker, re.MULTILINE)
        cache = re.search(r"^const CACHE = CACHE_PREFIX \+ '([0-9a-f]{24})';$", worker, re.MULTILINE)
        if not manifest or not cache:
            raise ValueError("missing generated offline cache manifest")
        names = [p.as_posix() for p in sorted(PurePosixPath(name) for name in files
                 if not name.endswith(".map") and PurePosixPath(name).name not in
                 {"miau-sw.js", "flutter_service_worker.js", ".nojekyll", "version.json"})]
        if json.loads(manifest.group(1)) != names:
            raise ValueError("cache asset list mismatch")
        cache_digest = hashlib.sha256()
        for name in names:
            cache_digest.update(name.encode())
            with (destination / name).open("rb") as stream:
                cache_digest.update(hashlib.file_digest(stream, "sha256").digest())
        if cache_digest.hexdigest()[:24] != cache.group(1):
            raise ValueError("cache asset digest mismatch")
        (destination / ".nojekyll").touch()


def gh_json(endpoint):
    result = subprocess.check_output(["gh", "api", endpoint], timeout=30)
    return json.loads(result)


def recover():
    repo = os.environ["GITHUB_REPOSITORY"]
    sha = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    if not re.fullmatch(r"[0-9a-f]{40}", sha):
        return False
    current_run = int(os.environ["GITHUB_RUN_ID"])
    endpoint = f"repos/{repo}/actions"
    runs = gh_json(f"{endpoint}/workflows/web-build.yml/runs?branch=main&head_sha={sha}&status=success&per_page=100")
    for run_id in run_ids(runs["workflow_runs"], repo, sha, current_run):
        artifacts = gh_json(f"{endpoint}/runs/{run_id}/artifacts?per_page=100")
        a = artifact_for(artifacts["artifacts"], sha)
        if a is None:
            continue
        # Use the Actions API's artifact ID (not a URL supplied by metadata).
        with tempfile.TemporaryDirectory(dir=os.environ["RUNNER_TEMP"]) as tmp:
            archive = Path(tmp) / "web.zip"
            with archive.open("wb") as stream:
                subprocess.run(["gh", "api", f"{endpoint}/artifacts/{a['id']}/zip"],
                               stdout=stream, check=True, timeout=120)
            staged = Path(tmp) / "web"
            staged.mkdir()
            unpack(archive, staged, a["digest"])
            destination = Path("build/web")
            if destination.exists():
                raise ValueError("unexpected existing build")
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.move(str(staged), str(destination))
            return True
    return False


if __name__ == "__main__":
    try:
        reused = recover()
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError,
            zipfile.BadZipFile, RuntimeError):
        # Missing/invalid proof or API failure means a full tested build.
        reused = False
    print("Reusing verified Web build." if reused else "No verified Web build; compiling normally.")
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
        output.write(f"reused={str(reused).lower()}\n")
