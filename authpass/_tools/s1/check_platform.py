"""Verify the assembled S1 fixture, including binaries supplied by the SDK."""

import plistlib
from pathlib import Path
import subprocess
import sys


def check_binary(path, *, built_here=False):
    archs = subprocess.check_output(["lipo", "-archs", path], text=True).strip()
    if archs != "arm64":
        sys.exit(f"{path} expected arm64 only, got {archs}")
    info = subprocess.check_output(["xcrun", "vtool", "-show-build", path], text=True)
    fields = [line.split() for line in info.splitlines()]
    versions = [row[1] for row in fields if len(row) == 2 and row[0] == "minos"]
    if ["platform", "MACOS"] not in fields or len(versions) != 1:
        sys.exit(f"{path} missing macOS build version")
    version = tuple(map(int, versions[0].split(".")))
    print(f"{path.name} {archs} macOS {versions[0]}")
    if version > (15, 0, 0) or (built_here and version[:2] != (15, 0)):
        sys.exit(f"{path} incompatible deployment target {versions[0]}")


app = Path(sys.argv[1]) / "Contents"
host = app / "Helpers/S1Bridge.app/Contents"
for contents in (app, host):
    plist = plistlib.loads((contents / "Info.plist").read_bytes())
    if plist.get("LSMinimumSystemVersion") != "15.0":
        sys.exit(f"{contents} must declare macOS 15.0")
    check_binary(contents / "MacOS" / plist["CFBundleExecutable"], built_here=True)
    check_binary(contents / "Frameworks/group.dylib", built_here=True)

check_binary(app / "Frameworks/FlutterMacOS.framework/FlutterMacOS")
check_binary(app / "Frameworks/App.framework/App")
check_binary(host / "MacOS/dartaotruntime")
check_binary(host / "Frameworks/bridge.dylib")
