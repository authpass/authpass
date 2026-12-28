"""Verify that distribution signing preserved the app's components and sandboxes.

    check_release.py AuthPass.app [--developer-id] [--autofill]

With --autofill the app must contain the AutoFill extension. Without it, the app
must contain nothing of it.
"""

import argparse
import base64
import json
from pathlib import Path
import plistlib
import subprocess
import sys

CHROME_GROUP = "64ZPC769JY.authpass.chrome"
# Not the Chrome group: the Chrome helper must not reach the mirrored vaults.
AUTOFILL_GROUP = "group.design.codeux.authpass"
AUTOFILL = "com.apple.developer.authentication-services.autofill-credential-provider"
GROUPS = "com.apple.security.application-groups"
SANDBOX = "com.apple.security.app-sandbox"
# Distribution signing adds these to every app that has a profile.
IDENTITY = {"com.apple.application-identifier", "com.apple.developer.team-identifier"}

# A thin arm64 or x86_64 file, and one with both.
MACH_O = {b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"}
# Apple rejected 1.10.0 for this one. Dart's own runtime uses it, Flutter doesn't.
PRIVATE_FUNCTIONS = {"__dyld_find_unwind_sections"}

parser = argparse.ArgumentParser()
parser.add_argument("app", type=Path)
parser.add_argument("--developer-id", action="store_true")
parser.add_argument("--autofill", action="store_true")
options = parser.parse_args()


def verify(path, identifier, *, group=False):
    """Checks the signature and returns the entitlements."""
    rule = ('anchor apple generic and certificate leaf[subject.OU] = "64ZPC769JY" '
            f'and identifier "{identifier}"')
    subprocess.run(["codesign", "--verify", "--strict", "-R=" + rule, path], check=True)
    result = subprocess.run(
        ["codesign", "-dvvv", "--entitlements", "-", "--xml", path],
        capture_output=True, check=True,
    )
    if b"(runtime)" not in result.stderr:
        sys.exit(f"Missing hardened runtime on {identifier}")
    if options.developer_id:
        if b"Authority=Developer ID Application:" not in result.stderr or b"Timestamp=" not in result.stderr:
            sys.exit(f"Missing timestamped Developer ID signature on {identifier}")
    elif b"Authority=Apple Distribution:" not in result.stderr:
        sys.exit(f"Missing Apple Distribution signature on {identifier}")
    entitlements = plistlib.loads(result.stdout) if result.stdout.strip() else {}
    if group and not entitlements.get(SANDBOX):
        sys.exit(f"Missing sandbox on {identifier}")
    if group and CHROME_GROUP not in entitlements.get(GROUPS, []):
        sys.exit(f"Missing Chrome app group on {identifier}")
    return entitlements


def verify_profile(path, identifier):
    """macOS 15 refuses an extension whose profile does not list its group."""
    profile = plistlib.loads(subprocess.run(
        ["security", "cms", "-D", "-i", path / "Contents/embedded.provisionprofile"],
        capture_output=True, check=True,
    ).stdout)
    allowed = profile["Entitlements"]
    if allowed.get("com.apple.application-identifier") != f"64ZPC769JY.{identifier}":
        sys.exit(f"The profile of {identifier} is for another app")
    if AUTOFILL_GROUP not in allowed.get(GROUPS, []) or not allowed.get(AUTOFILL):
        sys.exit(f"The profile of {identifier} does not allow AutoFill and its app group")


def verify_autofill(extension, identifier):
    entitlements = verify(extension, identifier)
    expected = {SANDBOX: True, AUTOFILL: True, GROUPS: [AUTOFILL_GROUP]}
    actual = {key: value for key, value in entitlements.items() if key not in IDENTITY}
    if actual != expected:
        sys.exit(f"Unexpected entitlements on {identifier}: {sorted(actual)}")
    verify_profile(extension, identifier)

    root = extension / "Contents"
    info = plistlib.loads((root / "Info.plist").read_bytes())
    outer = plistlib.loads((contents / "Info.plist").read_bytes())
    for key in ("CFBundleVersion", "CFBundleShortVersionString"):
        if not info.get(key) or info[key] != outer[key]:
            sys.exit(f"The extension and the app differ in {key}")
    if info.get("AuthPassAppGroup") != AUTOFILL_GROUP:
        sys.exit("The extension is built for another app group")
    if info["LSMinimumSystemVersion"] != "14.0":
        sys.exit("Unexpected minimum macOS version of the extension")

    # Without them, the window and its warning would show the names of the texts.
    arb = json.loads((Path(__file__).resolve().parents[2] / "lib/l10n/app_en.arb").read_text())
    texts = root / "Resources/en.lproj/Localizable.strings"
    if not texts.exists() or plistlib.loads(texts.read_bytes()) != {
            key: text for key, text in arb.items() if key.startswith("macAutofillWindow")}:
        sys.exit("The extension does not have the English texts of app_en.arb")

    frameworks = sorted(path.name for path in (root / "Frameworks").iterdir())
    if frameworks != ["App.framework"]:
        sys.exit(f"The extension must contain its Dart code only, not {frameworks}")
    verify(root / "Frameworks/App.framework", identifier + "app")
    for binary in (root / "MacOS/AuthPassAutofill", root / "Frameworks/App.framework/App"):
        for arch in ("arm64", "x86_64"):
            subprocess.run(["lipo", binary, "-verify_arch", arch], check=True)


def verify_public_functions(root):
    """Apple rejects an app if any program or library in it uses one of these."""
    count = 0
    for path in sorted(root.rglob("*")):
        if path.is_symlink() or not path.is_file():
            continue
        with path.open("rb") as file:
            if file.read(4) not in MACH_O:
                continue
        count += 1
        symbols = subprocess.run(
            ["nm", "-u", "-arch", "all", path], capture_output=True, check=True, text=True,
        ).stdout.split()
        used = PRIVATE_FUNCTIONS.intersection(symbols)
        if used:
            sys.exit(f"{path} uses {sorted(used)}, which Apple rejects")
    if not count:
        sys.exit(f"No programs found in {root}")


app = options.app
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
runner = verify(app, bundle, group=True)
bridge = verify(helper, bundle + ".bridge", group=True)
verify(contents / "Frameworks/group.dylib", "group")
print("Verified Chrome host identity, sandbox and signatures")
verify_public_functions(app)
print("Verified that no private function is used")

if AUTOFILL_GROUP in bridge[GROUPS]:
    sys.exit("The Chrome helper can reach the mirrored vaults")
extensions = sorted(path.name for path in (contents / "PlugIns").glob("*"))
if options.autofill:
    if extensions != ["AuthPassAutofill.appex"]:
        sys.exit(f"Expected the AutoFill extension, found {extensions}")
    if not runner.get(AUTOFILL) or AUTOFILL_GROUP not in runner[GROUPS]:
        sys.exit("The app lacks the AutoFill entitlement or its app group")
    verify_profile(app, bundle)
    verify_autofill(contents / "PlugIns/AuthPassAutofill.appex", bundle + ".autofill")
    print("Verified AutoFill extension, sandbox, app group and signatures")
elif extensions or AUTOFILL in runner or AUTOFILL_GROUP in runner[GROUPS]:
    sys.exit("This release must not contain the AutoFill extension")
