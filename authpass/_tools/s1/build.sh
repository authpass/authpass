#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out=${1:?pass an absolute scratch directory}
identity=${S1_SIGN:?set S1_SIGN to a local signing identity for team 64ZPC769JY}
[[ $out == /* ]]
minimum=15.0
target="arm64-apple-macosx$minimum"
version=$(sw_vers -productVersion)
if [[ $(uname -m) != arm64 || ${version%%.*} -lt ${minimum%%.*} ]]; then
  echo "Run S1 natively on Apple Silicon with macOS $minimum or later" >&2
  exit 1
fi
app="$out/S1 Test/AuthPass.app"
if [[ -e "$app" ]]; then
  echo "Use a fresh output directory to avoid signing stale bundle contents" >&2
  exit 1
fi
contents="$app/Contents"
bin="$contents/MacOS"
lib="$contents/Frameworks"
host="$contents/Helpers/S1Bridge.app"
bridge="$host/Contents/MacOS/authpass-bridge"
runtime="$host/Contents/MacOS/dartaotruntime"
snapshot="$host/Contents/Frameworks/bridge.dylib"
runner=../../macos/Runner
mkdir -p "$bin" "$lib" "$contents/Resources" "$out/S1 Chrome/NativeMessagingHosts"
mkdir -p "$host/Contents/MacOS" "$host/Contents/Frameworks"

flutter pub get --offline
flutter assemble --output="$out/engine" -dTargetPlatform=darwin -dDarwinArchs=arm64 \
  -dBuildMode=release -dTargetFile=main.dart release_macos_bundle_flutter_assets
for framework in App FlutterMacOS; do
  ditto "$out/engine/$framework.framework" "$lib/$framework.framework"
done
# The standalone AOT snapshot and its runtime must come from the same SDK.
sdk=$(python3 -c 'import json, urllib.parse
root = json.load(open(".dart_tool/package_config.json"))["flutterRoot"]
print(urllib.parse.unquote(urllib.parse.urlparse(root).path) + "/bin/cache/dart-sdk")')
"$sdk/bin/dart" compile aot-snapshot bridge.dart -o "$snapshot"
cp "$sdk/bin/dartaotruntime" "$runtime"
mkdir -p "$host/Contents/Resources"
cp "$sdk/LICENSE" "$host/Contents/Resources/Dart-LICENSE"
clang -target "$target" -O2 -framework Foundation Bridge.m -o "$bridge"
clang -target "$target" -O2 -dynamiclib -framework Foundation Group.m -o "$lib/group.dylib"
swiftc -target "$target" -O -module-name Runner -F "$lib" -framework FlutterMacOS \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  "$runner/AppDelegate.swift" "$runner/MainFlutterWindow.swift" Installer.swift -o "$bin/AuthPass"
ibtool --compile "$contents/Resources/MainMenu.nib" "$runner/Base.lproj/MainMenu.xib"
plutil -create xml1 "$contents/Info.plist"
plutil -insert CFBundleIdentifier -string design.codeux.authpass.s1 "$contents/Info.plist"
plutil -insert CFBundleName -string AuthPassS1 "$contents/Info.plist"
plutil -insert CFBundleExecutable -string AuthPass "$contents/Info.plist"
plutil -insert CFBundlePackageType -string APPL "$contents/Info.plist"
plutil -insert CFBundleVersion -string 1 "$contents/Info.plist"
plutil -insert NSMainNibFile -string MainMenu "$contents/Info.plist"
plutil -insert NSPrincipalClass -string NSApplication "$contents/Info.plist"
plutil -create xml1 "$host/Contents/Info.plist"
plutil -insert CFBundleIdentifier -string design.codeux.authpass.s1.bridge "$host/Contents/Info.plist"
plutil -insert CFBundleExecutable -string authpass-bridge "$host/Contents/Info.plist"
plutil -insert CFBundlePackageType -string APPL "$host/Contents/Info.plist"
plutil -insert CFBundleVersion -string 1 "$host/Contents/Info.plist"
plutil -insert LSBackgroundOnly -bool YES "$host/Contents/Info.plist"
for plist in "$contents/Info.plist" "$host/Contents/Info.plist"; do
  plutil -insert LSMinimumSystemVersion -string "$minimum" "$plist"
done

# Keep the release sandbox. S1 has no provisioning profile or keychain needs.
cp "$runner/Release.entitlements" "$out/app.plist"
plutil -remove keychain-access-groups "$out/app.plist"
plutil -create xml1 "$out/host.plist"
buddy=/usr/libexec/PlistBuddy
"$buddy" -c 'Add :com.apple.security.app-sandbox bool true' "$out/host.plist"
cp "$out/host.plist" "$out/runtime.plist"
"$buddy" -c 'Add :com.apple.security.inherit bool true' "$out/runtime.plist"
for plist in "$out/app.plist" "$out/host.plist"; do
  "$buddy" -c 'Add :com.apple.security.application-groups array' \
    -c 'Add :com.apple.security.application-groups:0 string 64ZPC769JY.authpass.s1' "$plist"
done
sign() {
  codesign --force --options runtime --timestamp=none --sign "$identity" "$@"
}
sign "$lib/group.dylib"
cp "$lib/group.dylib" "$host/Contents/Frameworks/"
sign "$lib/App.framework"
sign "$lib/FlutterMacOS.framework"
sign "$snapshot"
sign -i design.codeux.authpass.s1.runtime --entitlements "$out/runtime.plist" "$runtime"
sign --entitlements "$out/host.plist" "$host"
sign --entitlements "$out/app.plist" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
python3 check_platform.py "$app"
for target in "$app" "$bridge" "$runtime"; do
  codesign -dv --entitlements - --xml "$target" | python3 -c 'import plistlib, sys
e = plistlib.loads(sys.stdin.buffer.read())
print(e)
assert e["com.apple.security.app-sandbox"] is True
if sys.argv[1].endswith("/dartaotruntime"):
    assert e == {"com.apple.security.app-sandbox": True, "com.apple.security.inherit": True}
    sys.exit(0)
assert e["com.apple.security.application-groups"] == ["64ZPC769JY.authpass.s1"]
assert not e.get("com.apple.security.network.server")
assert not e.get("com.apple.security.inherit")' "$target"
done
