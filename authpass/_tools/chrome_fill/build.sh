#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out=${1:?pass an absolute scratch directory}
[[ $out == /* && $(uname -m) == arm64 ]]
app="$out/AuthPass Chrome Demo.app"
[[ ! -e "$app" ]] || { echo "Use a fresh build directory"; exit 1; }
contents="$app/Contents"
lib="$contents/Frameworks"
runner=macos/Runner
mkdir -p "$contents/MacOS" "$lib" "$contents/Resources"

flutter assemble --output="$out/engine" -dTargetPlatform=darwin -dDarwinArchs=arm64 \
  -dBuildMode=release -dTargetFile=_tools/chrome_fill/main.dart release_macos_bundle_flutter_assets
for framework in App FlutterMacOS; do
  ditto "$out/engine/$framework.framework" "$lib/$framework.framework"
  codesign --force --sign - "$lib/$framework.framework"
done
swiftc -target arm64-apple-macosx15.0 -O -module-name Runner -F "$lib" -framework FlutterMacOS \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  "$runner/AppDelegate.swift" "$runner/MainFlutterWindow.swift" _tools/chrome_fill/Demo.swift \
  -o "$contents/MacOS/AuthPass"
ibtool --compile "$contents/Resources/MainMenu.nib" "$runner/Base.lproj/MainMenu.xib"
plist="$contents/Info.plist"
plutil -create xml1 "$plist"
plutil -insert CFBundleIdentifier -string design.codeux.authpass.chrome-demo "$plist"
plutil -insert CFBundleName -string 'AuthPass Chrome Demo' "$plist"
plutil -insert CFBundleExecutable -string AuthPass "$plist"
plutil -insert CFBundlePackageType -string APPL "$plist"
plutil -insert CFBundleVersion -string 1 "$plist"
plutil -insert NSMainNibFile -string MainMenu "$plist"
plutil -insert NSPrincipalClass -string NSApplication "$plist"
codesign --force --sign - "$app"
