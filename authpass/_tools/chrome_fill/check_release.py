"""Verify that distribution signing preserved the Chrome host and its sandbox."""

import base64
import json
from pathlib import Path
import plistlib
import subprocess
import sys


def verify(path, identifier, *, group=False, inherit=False):
    rule = ('anchor apple generic and certificate leaf[subject.OU] = "64ZPC769JY" '
            f'and identifier "{identifier}"')
    subprocess.run(["codesign", "--verify", "--strict", "-R=" + rule, path], check=True)
    result = subprocess.run(
        ["codesign", "-dvvv", "--entitlements", "-", "--xml", path],
        capture_output=True, check=True,
    )
    if b"(runtime)" not in result.stderr:
        sys.exit(f"Missing hardened runtime on {identifier}")
    if developer_id:
        if b"Authority=Developer ID Application:" not in result.stderr or b"Timestamp=" not in result.stderr:
            sys.exit(f"Missing timestamped Developer ID signature on {identifier}")
    elif b"Authority=Apple Distribution:" not in result.stderr:
        sys.exit(f"Missing Apple Distribution signature on {identifier}")
    if not (group or inherit):
        return
    entitlements = plistlib.loads(result.stdout)
    if not entitlements.get("com.apple.security.app-sandbox"):
        sys.exit(f"Missing sandbox on {identifier}")
    if group and "64ZPC769JY.authpass.chrome" not in entitlements.get("com.apple.security.application-groups", []):
        sys.exit(f"Missing Chrome app group on {identifier}")
    if inherit and not entitlements.get("com.apple.security.inherit"):
        sys.exit("Missing inherited runtime sandbox")


app = Path(sys.argv[1])
developer_id = sys.argv[2:] == ["--developer-id"]
contents = app / "Contents"
helper = contents / "Helpers/S1Bridge.app"
host = helper / "Contents"
bundle = "design.codeux.authpass"
manifest = Path(__file__).resolve().parents[3] / "browser_extensions/autofill/chrome/manifest.json"
key = base64.b64decode(json.loads(manifest.read_text())["key"], validate=True)
if (contents / "Resources/extension.der").read_bytes() != key:
    sys.exit("Unexpected extension identity")
for name in ("personal.kdbx", "work.kdbx"):
    if (contents / "Resources" / name).exists():
        sys.exit("Chrome sample database in release")
subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
verify(app, bundle, group=True)
verify(helper, bundle + ".bridge", group=True)
verify(host / "MacOS/dartaotruntime", bundle + ".runtime", inherit=True)
verify(host / "Frameworks/bridge.dylib", "bridge")
for root in (contents, host):
    verify(root / "Frameworks/group.dylib", "group")
print("Verified Chrome host identity, sandbox and signatures")
