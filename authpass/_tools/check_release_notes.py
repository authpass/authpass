#!/usr/bin/env python3
"""Fails if the release notes of the current version are too long for a store.

The upload to Google Play refuses such notes, but the build stays green. This
reads CHANGELOG.md the way cux_ship does, see release_notes.dart in its package
cux_ship_verify.
"""
import re
import sys
from pathlib import Path

LIMITS = {"android": 500, "ios": 4000, "macos": 4000, "windows": 1500}


def notes(changelog, version, platform):
    """The notes for a platform, or None if the version has no section."""
    entries = None
    for line in changelog.splitlines():
        if re.match(r"##\s", line):
            if entries is not None:
                break
            heading = re.match(r"##\s+\[?(\d[^\]\s]*)\]?\s*(?:[-–—]\s*\S.*)?$", line)
            if heading and heading[1] == version:
                entries = []
        elif entries is not None and line.strip():
            if re.match(r"\s*[-*]\s", line) or not entries:
                entries.append(line.rstrip())
            else:
                entries[-1] += "\n" + line.rstrip()
    if entries is None:
        return None
    kept = []
    for entry in entries:
        scope = re.match(r"(\s*[-*]\s*)\[([a-z, ]+)\]\s*", entry)
        if not scope:
            kept.append(entry)
        elif platform in [name.strip() for name in scope[2].split(",")]:
            kept.append(scope[1] + entry[scope.end():])
    return "\n".join(kept)


def length(text):
    # Dart counts an emoji as two.
    return len(text.encode("utf-16-le")) // 2


def main():
    app = Path(__file__).resolve().parent.parent
    version = re.search(r"^version: *([^+\s]+)", (app / "pubspec.yaml").read_text("utf-8"), re.M)[1]
    changelog = (app / "CHANGELOG.md").read_text("utf-8")
    failed = False
    for platform, limit in LIMITS.items():
        text = notes(changelog, version, platform)
        if text is None:
            sys.exit(f"CHANGELOG.md has no section for {version}.")
        print(f"{version} for {platform}: {length(text)} of {limit} characters")
        if length(text) > limit:
            failed = True
            print(f"::error file=authpass/CHANGELOG.md::The notes of {version} for {platform} have "
                  f"{length(text)} characters, but the store allows {limit}. Shorten them, or "
                  "leave out the platform with a tag such as [ios, linux, macos, web, windows].")
    sys.exit(failed)


if __name__ == "__main__":
    main()
