"""Build unsigned Firefox and reviewer archives offline, without credentials."""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
from zipfile import ZipFile, ZipInfo

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
ICONS = ["icon16.png", "icon32.png", "icon48.png", "icon128.png"]
LOCAL = ["background.js", "content.js", "manifest.json", "pair.html", "pair.js"]
SHARED = ["button.js", "fields.js", "pair.css", "pair.js", "profile.js", "site.js", *ICONS]
RUNTIME = sorted([*LOCAL, "button.js", "fields.js", "pair.css", *ICONS])


def archive(path, base, names):
    # Fixed timestamps, file modes and no compression for byte reproducibility.
    with ZipFile(path, "x") as output:
        for name in sorted(names):
            source = base / name
            if source.is_symlink() or source.resolve() != source:
                raise ValueError(f"Unexpected symlink in {name}")
            entry = ZipInfo(name)
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            output.writestr(entry, source.read_bytes())
    print(hashlib.sha256(path.read_bytes()).hexdigest(), path.name)


def build(out):
    out.mkdir()
    extension = out / "extension"
    subprocess.run(["node", HERE / "package.mjs", extension, "--release"], check=True)
    if sorted(file.name for file in extension.iterdir()) != RUNTIME:
        raise ValueError("Unexpected extension contents")
    manifest = json.loads((extension / "manifest.json").read_bytes())
    version = manifest["version"]
    if (not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version)
            or manifest["name"] != "AuthPass for Firefox"
            or manifest["browser_specific_settings"]["gecko"]["id"] != "autofill@authpass.app"):
        raise ValueError("Unexpected Firefox release identity")
    name = f"AuthPass-Firefox-{version}"
    archive(out / f"{name}.zip", extension, RUNTIME)
    sources = [ROOT / "LICENSE", HERE / "package.mjs", HERE / "release.py", HERE / "store/BUILD.md"]
    sources.extend(HERE / file for file in LOCAL)
    sources.extend(HERE.parent / "src" / file for file in SHARED)
    archive(out / f"{name}-source.zip", ROOT,
            [file.relative_to(ROOT).as_posix() for file in sources])


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage: python3 release.py NEW_DIRECTORY")
    build(Path(sys.argv[1]).resolve())
