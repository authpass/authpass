#!/bin/bash
# Builds the headless module as the App.framework the macOS AutoFill extension
# carries.
#
#   ./build_macos_framework.sh release "arm64 x86_64" <output directory>
#
# macos/AuthPassAutofill/embed_dart.sh runs this as part of the Xcode build.
#
# Unlike on iOS, only the Dart code is needed. The extension uses the
# FlutterMacOS.framework of the app, so the mode has to match the app's: a
# release engine cannot run debug code or the other way around.

set -euo pipefail

mode=${1:?pass debug, profile or release}
archs=${2:?pass the architectures, for example "arm64 x86_64"}
output=${3:?pass an absolute output directory}
[[ $mode =~ ^(debug|profile|release)$ && $output == /* ]] || {
  echo "usage: $0 debug|profile|release \"arm64 x86_64\" /absolute/output" >&2
  exit 64
}

root=$(cd "$(dirname "$0")/.." && pwd)
flutter=${FLUTTER_ROOT:+$FLUTTER_ROOT/bin/}flutter

# A copy, because `pub get` with a newer Flutter than the pinned one rewrites
# tracked files of the module.
mkdir -p "$output/src"
rsync -a --delete --exclude .dart_tool --exclude build --exclude .ios \
  --exclude .android "$root/autofill_module" "$root/autofill_shared" \
  "$root/authpass_passkey" "$root/authpass_totp" "$output/src/"
cd "$output/src/autofill_module"

"$flutter" pub get --enforce-lockfile || {
  echo "the pinned packages of autofill_module do not fit this Flutter version" >&2
  # This code opens databases, so a release takes only reviewed packages.
  [[ $mode != release ]] || exit 1
  "$flutter" pub get
}
"$flutter" assemble --output="$output/flutter" \
  -dTargetPlatform=darwin -dDarwinArchs="$archs" -dBuildMode="$mode" \
  -dTargetFile=lib/main.dart "${mode}_macos_bundle_flutter_assets"

# The app has an App.framework with the same identifier. Two bundles in one app
# must not share one, and the extension loads this one by its path.
framework="$output/App.framework"
rm -rf "$framework"
ditto "$output/flutter/App.framework" "$framework"
plutil -replace CFBundleIdentifier -string design.codeux.authpass.autofillapp \
  "$framework/Versions/A/Resources/Info.plist"
# One by one: lipo of Xcode 27 fails when it is asked for several.
for arch in $archs; do
  lipo "$framework/Versions/A/App" -verify_arch "$arch"
done
