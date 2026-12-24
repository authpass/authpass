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
sources=("$out/Peer.o")
pins=
launcher=(-c)
case ${2:-} in
  --fresh-direct) bundle+=.direct; group+=.direct ;;
  --fresh-store) bundle+=.store; group+=.store ;;
  --chooser|--chooser-smoke|--release-host)
    if [[ $2 == --release-host ]]; then
      bundle=design.codeux.authpass
      group=64ZPC769JY.authpass.chrome
    else
      bundle+=.chooser
      group+=.chooser
    fi
    app="$out/AuthPass.app"
    if [[ $2 == --chooser-smoke ]]; then
      bundle+=.smoke
      group+=.smoke
    fi
    package="$PWD/../.."
    helper=_tools/chrome_fill/bridge.dart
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

if [[ ${2:-} == --release-host ]]; then
  # Stage only the signed components. Xcode embeds these before sealing
  # the real Runner with its production identifier and keychain groups.
  origin=$(node ../../../browser_extensions/autofill/chrome/extension_key.mjs --host "$contents/Resources/extension.der")
elif [[ ${2:-} == --chooser* ]]; then
  # Ship a standalone extension and pin its ID in both executables.
  origin=$(node ../../../browser_extensions/autofill/chrome/extension_key.mjs "$contents/Resources/extension.der" "$out/extension" "$2")
  mkdir -p "$out/demo-profile/NativeMessagingHosts"
  if [[ $2 == --chooser-smoke ]]; then
    swiftc -target "$target" ../chrome_fill/{Host,check_host}.swift -o "$out/check-host"
  fi
  pins=$(cd "$package" && dart _tools/chrome_fill/generate.dart "$contents/Resources")
  bash ../chrome_fill/mac_runner.sh "$out" "$bundle" "$2" "$pins"
else
  # Only the standalone ping fixture allows direct launches.
  launcher+=(-DS1_PING_ONLY)
  mkdir -p "$out/S1 Chrome/NativeMessagingHosts"
  flutter pub get --offline
  flutter assemble --output="$out/engine" \
    -dTargetPlatform=darwin -dDarwinArchs=arm64 -dBuildMode=release \
    -dTargetFile="$entry" release_macos_bundle_flutter_assets
  for framework in App FlutterMacOS; do
    ditto "$out/engine/$framework.framework" "$lib/$framework.framework"
  done
fi
# The standalone AOT snapshot and its runtime must come from the same SDK.
sdk=$(cd "$package" && python3 -c 'import json, urllib.parse
root = json.load(open(".dart_tool/package_config.json"))["flutterRoot"]
print(urllib.parse.unquote(urllib.parse.urlparse(root).path) + "/bin/cache/dart-sdk")')
(cd "$package" && "$sdk/bin/dart" compile aot-snapshot \
  "-DDEMO_EXTENSION_ORIGIN=$origin" "$helper" -o "$snapshot")
cp "$sdk/bin/dartaotruntime" "$runtime"
mkdir -p "$host/Contents/Resources"
cp "$sdk/LICENSE" "$host/Contents/Resources/Dart-LICENSE"
flags=(-target "$target" -O2 -fobjc-arc "-DS1_GROUP=\"$group\"")
clang "${flags[@]}" -c Group.m -o "$out/Group.o"
clang "${flags[@]}" -c Peer.m -o "$out/Peer.o"
clang "${flags[@]}" "-DS1_RUNNER=\"$bundle\"" "${launcher[@]}" Peer.m -o "$out/LauncherPeer.o"
clang "${flags[@]}" "-DS1_ORIGIN=\"$origin\"" "${launcher[@]}" Bridge.m -o "$out/Bridge.o"
if [[ ${2:-} == --chooser* || ${2:-} == --release-host ]]; then
  clang -target "$target" -O2 -c ../chrome_fill/Channel.c -o "$out/Channel.o"
  sources+=("$out/Channel.o")
fi
link=(-target "$target" -O -framework Foundation -framework Security -parse-as-library
      PeerIdentity.swift "$out/Group.o")
swiftc "${link[@]}" -emit-executable "$out/LauncherPeer.o" "$out/Bridge.o" -o "$bridge"
swiftc "${link[@]}" -emit-library "${sources[@]}" -o "$lib/group.dylib"
if [[ ${2:-} != --chooser* && ${2:-} != --release-host ]]; then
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
  plutil -insert LSMinimumSystemVersion -string "$minimum" "$contents/Info.plist"
fi
plutil -create xml1 "$host/Contents/Info.plist"
plutil -insert CFBundleIdentifier -string "$bundle.bridge" "$host/Contents/Info.plist"
plutil -insert CFBundleExecutable -string authpass-bridge "$host/Contents/Info.plist"
plutil -insert CFBundlePackageType -string APPL "$host/Contents/Info.plist"
plutil -insert CFBundleVersion -string 1 "$host/Contents/Info.plist"
plutil -insert LSBackgroundOnly -bool YES "$host/Contents/Info.plist"
plutil -insert LSMinimumSystemVersion -string "$minimum" "$host/Contents/Info.plist"

# The fixture has no provisioning profile. Keep the release app's original
# keychain groups for Xcode to expand using its provisioning profile.
cp "$runner/Release.entitlements" "$out/app.plist"
if [[ ${2:-} != --release-host ]]; then
  plutil -remove keychain-access-groups "$out/app.plist"
fi
plutil -create xml1 "$out/host.plist"
buddy=/usr/libexec/PlistBuddy
# Appends, because the app may already belong to a group.
add_group() {
  local key=:com.apple.security.application-groups
  "$buddy" -c "Print $key" "$1" >/dev/null 2>&1 || "$buddy" -c "Add $key array" "$1"
  "$buddy" -c "Add $key: string $2" "$1"
}
if [[ ${2:-} == --release-host && ${AUTHPASS_MAC_AUTOFILL:?set by build-macos.sh} == YES ]]; then
  # Only a release with the AutoFill extension: the profile has to allow both.
  # Xcode fills in the group, see macos/Runner/Configs/Autofill.xcconfig.
  "$buddy" -c 'Add :com.apple.developer.authentication-services.autofill-credential-provider bool true' \
    "$out/app.plist"
  add_group "$out/app.plist" '$(AUTHPASS_APP_GROUP)'
fi
"$buddy" -c 'Add :com.apple.security.app-sandbox bool true' "$out/host.plist"
cp "$out/host.plist" "$out/runtime.plist"
"$buddy" -c 'Add :com.apple.security.inherit bool true' "$out/runtime.plist"
for plist in "$out/app.plist" "$out/host.plist"; do
  add_group "$plist" "$group"
done
sign() {
  if [[ -n ${APPLE_KEYCHAIN:-} ]]; then
    set -- --keychain "$APPLE_KEYCHAIN" "$@"
  fi
  codesign --force --options runtime --timestamp=none --sign "$identity" "$@"
}
sign "$lib/group.dylib"
cp "$lib/group.dylib" "$host/Contents/Frameworks/"
sign "$snapshot"
sign -i "$bundle.runtime" --entitlements "$out/runtime.plist" "$runtime"
sign --entitlements "$out/host.plist" "$host"
if [[ ${2:-} == --release-host ]]; then
  codesign --verify --deep --strict "$host"
  exit 0
fi
for framework in "$lib"/*.framework; do
  sign "$framework"
done
sign --entitlements "$out/app.plist" "$app"
python3 check_platform.py "$app"
