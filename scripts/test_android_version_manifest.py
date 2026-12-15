import unittest
from android_version_manifest import create, published


def release(tag, draft=False, prerelease=False, checksum=True):
    meta = create(tag, "Notas")
    assets = [{"name": "miau-treino.apk", "browser_download_url": meta["apkUrl"], "state": "uploaded", "size": 10}]
    if checksum:
        assets.append({"name": "miau-treino.apk.sha256", "browser_download_url": meta["checksumUrl"], "state": "uploaded", "size": 80})
    return dict(tag_name=tag, body="Notas", draft=draft, prerelease=prerelease, published_at="2026-12-15", assets=assets)


class ManifestTest(unittest.TestCase):
    def test_stable_complete_release_only_and_numeric_order(self):
        self.assertEqual(published([[release("v1.0.9"), release("v1.0.10")],
                                    [release("v2.0.0", draft=True), release("v3.0.0", checksum=False),
                                     release("v4.0.0", prerelease=True)]])["tag"], "v1.0.10")

    def test_missing_assets_never_advertised(self):
        self.assertFalse(published([[release("v1.0.1", checksum=False)]])["available"])

    def test_rejects_unexpected_tag(self):
        with self.assertRaises(ValueError):
            create("v1.0.0-beta", "")


if __name__ == "__main__":
    unittest.main()
