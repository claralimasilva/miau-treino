"""Generate public metadata from a successfully published stable APK."""
import argparse
import json
import re
import subprocess
from pathlib import Path

REPO = "https://github.com/claralimasilva/miau-treino/releases/download/"
TAG = re.compile(r"v\d+\.\d+\.\d+")
APK = "miau-treino.apk"
START = "<!-- MIAU:START -->"
END = "<!-- MIAU:END -->"
MAINTENANCE = "Melhorias de estabilidade e manutenção do Miau Treino."


def marked_notes(markdown):
    start = markdown.find(START)
    end = markdown.find(END, start + len(START))
    if start < 0 or end < 0:
        return None
    return markdown[start + len(START):end]


def bullets(markdown):
    result = []
    seen = set()
    for line in markdown.splitlines():
        match = re.match(r"^\s*[-*]\s+(.+)$", line)
        if not match:
            continue
        note = match.group(1).strip()
        key = " ".join(note.split()).casefold().rstrip(".")
        if key and key not in seen:
            result.append(note)
            seen.add(key)
    return result


def sections(markdown):
    return [
        section.strip() for section in re.split(r"(?m)(?=^# )", markdown)
        if section.strip()
    ]


def release_notes(changelog, old_changelog, curated, old_curated):
    explicit = marked_notes(curated)
    if curated != old_curated and explicit is not None:
        notes = bullets(explicit)
        if notes:
            return format_notes(notes)

    # Entries are prepended. Only trust the prefix if an unchanged section
    # from the last published APK anchors the history.
    previous = sections(old_changelog)
    current = sections(changelog)
    new_sections = []
    if previous and previous[0] in current:
        new_sections = current[:current.index(previous[0])]
    public = "\n".join(
        section for section in new_sections
        if "em desenvolvimento" not in section.splitlines()[0].casefold()
    )
    notes = bullets(public)
    return format_notes(notes or [MAINTENANCE])


def format_notes(notes):
    return "\n".join([START, "## O que mudou",
                      *("- " + note for note in notes[:6]), END]) + "\n"


def read_at(tag, path):
    if not tag:
        return ""
    result = subprocess.run(["git", "show", f"{tag}:{path}"],
                            capture_output=True, check=False, encoding="utf-8")
    return result.stdout if result.returncode == 0 else ""


def create(tag, notes):
    if not TAG.fullmatch(tag):
        raise ValueError("Invalid stable tag")
    # Pages reads the release body, while the APK asset uses curated notes.
    # Keep the marked public block identical at both endpoints.
    public = marked_notes(notes)
    if public is not None:
        notes = START + public + END + "\n"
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
    parser.add_argument("mode", choices=["create", "published", "notes"])
    parser.add_argument("--tag")
    parser.add_argument("--last-tag", default="")
    parser.add_argument("--notes", type=Path)
    parser.add_argument("--releases", type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    if args.mode == "notes":
        if args.last_tag and not TAG.fullmatch(args.last_tag):
            raise ValueError("Invalid previous stable tag")
        changelog = "CHANGELOG.md"
        curated = "docs/release-notes.md"
        notes = release_notes(
            Path(changelog).read_text(encoding="utf-8"),
            read_at(args.last_tag, changelog),
            Path(curated).read_text(encoding="utf-8"),
            read_at(args.last_tag, curated),
        )
        args.output.write_text(notes, encoding="utf-8")
        return
    data = (create(args.tag, args.notes.read_text(encoding="utf-8"))
            if args.mode == "create" else published(json.loads(args.releases.read_text(encoding="utf-8"))))
    args.output.write_text(json.dumps(data, ensure_ascii=False) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
