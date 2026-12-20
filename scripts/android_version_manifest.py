"""Generate public metadata from a successfully published stable APK."""
import argparse
import json
import re
from pathlib import Path

REPO = "https://github.com/claralimasilva/miau-treino/releases/download/"
TAG = re.compile(r"v\d+\.\d+\.\d+")
APK = "miau-treino.apk"


def create(tag, notes):
    if not TAG.fullmatch(tag):
        raise ValueError("Invalid stable tag")
    url = f"{REPO}{tag}/{APK}"
    return {"schema": 1, "app": "miau-treino", "tag": tag,
            "apkUrl": url, "checksumUrl": url + ".sha256",
            "notes": notes[:16000]}


def published(pages):
    candidates = []
    for page in pages:
        for release in page:
            tag = release.get("tag_name", "")
            if release.get("draft") or release.get("prerelease") or not TAG.fullmatch(tag):
                continue
            if not release.get("published_at"):
                continue
            expected = create(tag, release.get("body") or "")
            assets = {a["name"]: a for a in release.get("assets", [])}
            def present(name, url):
                asset = assets.get(name, {})
                return (asset.get("browser_download_url") == url
                        and asset.get("state") == "uploaded"
                        and asset.get("size", 0) > 0)
            if present(APK, expected["apkUrl"]) and present(APK + ".sha256", expected["checksumUrl"]):
                candidates.append((tuple(map(int, tag[1:].split("."))), expected))
    if not candidates:
        return {"schema": 1, "app": "miau-treino", "available": False}
    return max(candidates, key=lambda item: item[0])[1]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=["create", "published"])
    parser.add_argument("--tag")
    parser.add_argument("--notes", type=Path)
    parser.add_argument("--releases", type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    data = (create(args.tag, args.notes.read_text(encoding="utf-8"))
            if args.mode == "create" else published(json.loads(args.releases.read_text(encoding="utf-8"))))
    args.output.write_text(json.dumps(data, ensure_ascii=False) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
