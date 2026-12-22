"""Verify the S1 fixture before and after Xcode distribution signing."""

import argparse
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


def check_signature(path, identifier, expected):
    requirement = ('anchor apple generic and certificate leaf[subject.OU] = "64ZPC769JY" '
                   f'and identifier "{identifier}"')
    subprocess.run(["codesign", "--verify", "--strict", "-R=" + requirement, path], check=True)
    result = subprocess.run(
        ["codesign", "-dvvv", "--entitlements", "-", "--xml", path],
        capture_output=True, check=True,
    )
    signature = result.stderr.decode()
    if "(runtime)" not in signature:
        sys.exit(f"{path} missing hardened runtime")
    if args.channel == "developer-id" and (
        "Authority=Developer ID Application:" not in signature or "Timestamp=" not in signature
    ):
        sys.exit(f"{path} missing timestamped Developer ID signature")
    if args.channel == "app-store-connect" and "Authority=Apple Distribution:" not in signature:
        sys.exit(f"{path} missing Apple Distribution signature")
    entitlements = plistlib.loads(result.stdout) if result.stdout else {}
    if entitlements != expected:
        sys.exit(f"{path} unexpected S1 entitlements")
    print(f"{identifier} signature and entitlements verified")


parser = argparse.ArgumentParser()
parser.add_argument("bundle", type=Path)
parser.add_argument("--channel", choices=["developer-id", "app-store-connect"])
args = parser.parse_args()
app = args.bundle / "Contents"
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

subprocess.run(["codesign", "--verify", "--deep", "--strict", args.bundle], check=True)
bundle = plistlib.loads((app / "Info.plist").read_bytes())["CFBundleIdentifier"]
base = "design.codeux.authpass.s1"
if bundle not in (base, base + ".direct", base + ".store", base + ".chooser", base + ".chooser.smoke"):
    sys.exit("Expected an S1 test bundle")
suffix = bundle[len(base):]
group = {
    "com.apple.security.app-sandbox": True,
    "com.apple.security.application-groups": ["64ZPC769JY.authpass.s1" + suffix],
}
app_permissions = plistlib.loads(
    (Path(__file__).resolve().parents[2] / "macos/Runner/Release.entitlements").read_bytes()
)
del app_permissions["keychain-access-groups"]
if app_permissions.get("com.apple.security.network.server"):
    sys.exit("S1 must run without a network server entitlement")
check_signature(args.bundle, bundle, {**app_permissions, **group})
check_signature(host.parent, bundle + ".bridge", group)
check_signature(host / "MacOS/dartaotruntime", bundle + ".runtime", {
    "com.apple.security.app-sandbox": True,
    "com.apple.security.inherit": True,
})
check_signature(host / "Frameworks/bridge.dylib", "bridge", {})
for contents in (app, host):
    check_signature(contents / "Frameworks/group.dylib", "group", {})
