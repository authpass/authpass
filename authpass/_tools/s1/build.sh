#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out=${1:?pass an absolute scratch directory}
identity=${S1_SIGN:?set S1_SIGN to a local signing identity for team 64ZPC769JY}
[[ $out == /* ]]
bundle=design.codeux.authpass.s1
group=64ZPC769JY.authpass.s1
app="$out/S1 Test/AuthPass.app"
origin=chrome-extension://hemoldkfafeobimnghkipdlfgbkpnpcj/
registrant=(Installer.swift)
package=$PWD
entry=main.dart
helper=bridge.dart
sources=(Group.m Peer.m)
pins=
launcher=(-framework Security Bridge.m Group.m Peer.m)
case ${2:-} in
  --fresh-direct) bundle+=.direct; group+=.direct ;;
  --fresh-store) bundle+=.store; group+=.store ;;
  --chooser|--chooser-smoke)
    bundle+=.chooser
    group+=.chooser
    app="$out/AuthPass Chrome Demo.app"
    registrant=(../chrome_fill/Demo.swift ../chrome_fill/Presence.swift ../chrome_fill/Host.swift)
    if [[ $2 == --chooser-smoke ]]; then
      bundle+=.smoke
      group+=.smoke
      registrant+=(-D P24_SMOKE)
    fi
    package="$PWD/../.."
    entry=_tools/chrome_fill/main.dart
    helper=_tools/chrome_fill/bridge.dart
    sources+=(../chrome_fill/Channel.c)
    ;;
  "") ;;
  *) exit 64 ;;
esac
minimum=15.0
target="arm64-apple-macosx$minimum"
version=$(sw_vers -productVersion)
if [[ $(uname -m) != arm64 || ${version%%.*} -lt ${minimum%%.*} ]]; then
  echo "Run S1 natively on Apple Silicon with macOS $minimum or later" >&2
  exit 1
fi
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
mkdir -p "$bin" "$lib" "$contents/Resources"
mkdir -p "$host/Contents/MacOS" "$host/Contents/Frameworks"

if [[ ${2:-} == --chooser* ]]; then
  # Ship a standalone extension and pin its ID in both executables.
  origin=$(node ../../../browser_extensions/autofill/chrome/extension_key.mjs "$contents/Resources/extension.der" "$out/extension" "$2")
  mkdir -p "$out/demo-profile/NativeMessagingHosts"
  if [[ $2 == --chooser-smoke ]]; then
    swiftc -target "$target" ../chrome_fill/{Host,check_host}.swift -o "$out/check-host"
  fi
  pins=$(cd "$package" && dart _tools/chrome_fill/generate.dart "$contents/Resources")
else
  # Only the standalone ping fixture allows direct launches.
  launcher+=(-DS1_PING_ONLY)
  mkdir -p "$out/S1 Chrome/NativeMessagingHosts"
  flutter pub get --offline
fi
(cd "$package" && flutter assemble --output="$out/engine" \
  ${pins:+"-dDartDefines=$pins"} \
  -dTargetPlatform=darwin -dDarwinArchs=arm64 -dBuildMode=release \
  -dTargetFile="$entry" release_macos_bundle_flutter_assets)
for framework in App FlutterMacOS; do
  ditto "$out/engine/$framework.framework" "$lib/$framework.framework"
done
# The standalone AOT snapshot and its runtime must come from the same SDK.
sdk=$(cd "$package" && python3 -c 'import json, urllib.parse
root = json.load(open(".dart_tool/package_config.json"))["flutterRoot"]
print(urllib.parse.unquote(urllib.parse.urlparse(root).path) + "/bin/cache/dart-sdk")')
(cd "$package" && "$sdk/bin/dart" compile aot-snapshot \
  "-DDEMO_EXTENSION_ORIGIN=$origin" "$helper" -o "$snapshot")
cp "$sdk/bin/dartaotruntime" "$runtime"
mkdir -p "$host/Contents/Resources"
cp "$sdk/LICENSE" "$host/Contents/Resources/Dart-LICENSE"
flags=(-target "$target" -O2 -fobjc-arc -framework Foundation "-DS1_GROUP=\"$group\"")
clang "${flags[@]}" "-DS1_ORIGIN=\"$origin\"" "-DS1_RUNNER=\"$bundle\"" "${launcher[@]}" -o "$bridge"
clang "${flags[@]}" -dynamiclib \
  -framework Security "${sources[@]}" -o "$lib/group.dylib"
swiftc -target "$target" -O -module-name Runner -F "$lib" -framework FlutterMacOS \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  "$runner/AppDelegate.swift" "$runner/MainFlutterWindow.swift" "${registrant[@]}" -o "$bin/AuthPass"
ibtool --compile "$contents/Resources/MainMenu.nib" "$runner/Base.lproj/MainMenu.xib"
plutil -create xml1 "$contents/Info.plist"
plutil -insert CFBundleIdentifier -string "$bundle" "$contents/Info.plist"
plutil -insert CFBundleName -string AuthPassS1 "$contents/Info.plist"
plutil -insert CFBundleExecutable -string AuthPass "$contents/Info.plist"
plutil -insert CFBundlePackageType -string APPL "$contents/Info.plist"
plutil -insert CFBundleVersion -string 1 "$contents/Info.plist"
plutil -insert NSMainNibFile -string MainMenu "$contents/Info.plist"
plutil -insert NSPrincipalClass -string NSApplication "$contents/Info.plist"
plutil -create xml1 "$host/Contents/Info.plist"
plutil -insert CFBundleIdentifier -string "$bundle.bridge" "$host/Contents/Info.plist"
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
    -c "Add :com.apple.security.application-groups:0 string $group" "$plist"
done
sign() {
  codesign --force --options runtime --timestamp=none --sign "$identity" "$@"
}
sign "$lib/group.dylib"
cp "$lib/group.dylib" "$host/Contents/Frameworks/"
sign "$lib/App.framework"
sign "$lib/FlutterMacOS.framework"
sign "$snapshot"
sign -i "$bundle.runtime" --entitlements "$out/runtime.plist" "$runtime"
sign --entitlements "$out/host.plist" "$host"
sign --entitlements "$out/app.plist" "$app"
python3 check_platform.py "$app"
