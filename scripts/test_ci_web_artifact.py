import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
import zipfile

from ci_web_artifact import REQUIRED, artifact_for, run_ids, unpack

SHA = "a" * 40
REPO = "fixture/repo"
RUN = dict(id=1, event="workflow_run", head_branch="main", head_sha=SHA,
           status="completed", conclusion="success",
           head_repository={"full_name": REPO}, path=".github/workflows/web-build.yml")
ARTIFACT = dict(id=2, expired=False, size_in_bytes=1024,
                name=f"miau-treino-web-{SHA}", digest="sha256:" + "b" * 64)


class ReuseTests(unittest.TestCase):
    def test_run_provenance(self):
        self.assertEqual(list(run_ids([RUN], REPO, SHA, 9)), [1])
        for field, val in (("event", "pull_request"), ("head_branch", "feature"),
                           ("head_sha", "c"*40), ("status", "in_progress"),
                           ("conclusion", "failure"), ("head_repository", {"full_name": "fork/repo"}),
                           ("path", ".github/workflows/other.yml")):
            with self.subTest(field=field):
                self.assertEqual(list(run_ids([dict(RUN, **{field: val})], REPO, SHA, 9)), [])
        self.assertEqual(list(run_ids([RUN], REPO, SHA, 1)), [])

    def test_artifact_proof(self):
        self.assertEqual(artifact_for([ARTIFACT], SHA), ARTIFACT)
        for field, val in (("expired", True), ("digest", None), ("name", "miau-treino-web"),
                           ("size_in_bytes", 0)):
            self.assertIsNone(artifact_for([dict(ARTIFACT, **{field: val})], SHA))
        self.assertIsNone(artifact_for([ARTIFACT, ARTIFACT], SHA))

    def test_archive_and_manifest(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            z = root / "web.zip"
            names = sorted(REQUIRED - {"miau-sw.js"})
            cache_digest = hashlib.sha256()
            with zipfile.ZipFile(z, "w") as out:
                for name in names:
                    out.writestr(name, b"checked")
                    cache_digest.update(name.encode())
                    cache_digest.update(hashlib.sha256(b"checked").digest())
                worker = f"const CACHE = CACHE_PREFIX + '{cache_digest.hexdigest()[:24]}';\nconst FILES = {json.dumps(names)};\n"
                out.writestr("miau-sw.js", worker)
            target = root / "web"
            target.mkdir()
            digest = "sha256:" + hashlib.sha256(z.read_bytes()).hexdigest()
            unpack(z, target, digest)
            self.assertEqual((target/"miau-sw.js").read_text(), worker)
            self.assertTrue((target/".nojekyll").is_file())

    def test_reject_tampering_and_zip_traversal(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            z = root / "web.zip"
            with zipfile.ZipFile(z, "w") as out:
                out.writestr("../outside", b"bad")
            dest = root / "web"
            dest.mkdir()
            with self.assertRaises(ValueError):
                unpack(z, dest, "sha256:" + "a"*64)
            with self.assertRaises(ValueError):
                unpack(z, dest, "sha256:" + hashlib.sha256(z.read_bytes()).hexdigest())
            self.assertFalse((root/"outside").exists())


if __name__ == "__main__":
    unittest.main()
