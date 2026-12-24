#!/bin/bash
# Builds the macOS AutoFill prototype into build/.
#
#   ./build.sh [extra xcodebuild arguments]
#
# Pass -allowProvisioningUpdates the first time, so Xcode can create the
# development profiles for the two .debug ids. Nothing here uses the live ids.
set -euo pipefail
cd "$(dirname "$0")"

ROOT="$(cd ../../.. && pwd)"
OUT="$PWD/build"
mkdir -p "$OUT/vaults"

# A copy, because `pub get` with a newer Flutter rewrites the module's lockfile.
rm -rf "$OUT/src"
mkdir -p "$OUT/src"
cp -R "$ROOT/autofill_module" "$ROOT/autofill_shared" "$OUT/src/"
(
  cd "$OUT/src/autofill_module"
  flutter pub get
  flutter assemble --output="$OUT/flutter" \
    -dTargetPlatform=darwin -dDarwinArchs="arm64 x86_64" -dBuildMode=release \
    -dTargetFile=lib/main.dart release_macos_bundle_flutter_assets
)

if [ ! -f "$OUT/vaults/vault_5000.json" ]; then
  dart --packages="$OUT/src/autofill_module/.dart_tool/package_config.json" \
    generate_vaults.dart "$OUT/vaults"
fi

ruby generate_project.rb
xcodebuild -project AutofillPrototype.xcodeproj -scheme Prototype \
  -configuration Release -derivedDataPath "$OUT/derived" \
  -destination 'generic/platform=macOS' "$@" build
echo "$OUT/derived/Build/Products/Release/AuthPassAutofillPrototype.app"
