import unittest
from android_version_manifest import create, published, release_notes, format_notes, MAINTENANCE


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

    def test_public_block_is_identical_for_apk_and_pages(self):
        notes = format_notes(["O treino continua."])
        item = release("v1.0.2")
        item["body"] = notes + "\n## What's Changed\n* fix: internal\n"
        self.assertEqual(create("v1.0.2", notes), published([[item]]))

    def test_changed_curated_notes_take_priority_and_dedupe(self):
        curated = format_notes(["Uma novidade.", "Uma novidade.", "Outra."])
        self.assertEqual(release_notes("", "", curated, "old"),
                         format_notes(["Uma novidade.", "Outra."]))

    def test_stale_curated_notes_use_only_new_changelog_sections(self):
        old = "# Correções\n\n- Mudança antiga.\n"
        new = "# Novidades\n\n- Novidade real.\n- Novidade real.\n\n" + old
        curated = format_notes(["Nota antiga."])
        self.assertEqual(release_notes(new, old, curated, curated),
                         format_notes(["Novidade real."]))

    def test_skips_unpublished_development_notes_and_limits_list(self):
        old = "# Histórico\n\n- Antigo.\n"
        public = ["Mudança " + str(i) for i in range(8)]
        new = ("# Novidades (em desenvolvimento)\n- Não lançar.\n"
               + "# Correções\n" + "\n".join("- " + n for n in public) + "\n" + old)
        self.assertEqual(release_notes(new, old, "", ""), format_notes(public[:6]))

    def test_no_safe_delta_has_honest_fallback(self):
        for current, previous in [("# A\n- Nova.\n", "# B\n- Antiga.\n"),
                                  ("# A\n- Antiga.\n", "# A\n- Antiga.\n")]:
            self.assertEqual(release_notes(current, previous, "", ""),
                             format_notes([MAINTENANCE]))

    def test_rejects_unexpected_tag(self):
        with self.assertRaises(ValueError):
            create("v1.0.0-beta", "")


if __name__ == "__main__":
    unittest.main()
