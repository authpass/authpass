#!/bin/bash
# Archives and exports the macOS app, signed against the stored profile.
#
#   _tools/build-macos.sh [-t lib/env/production.dart] [-o build/macos/pkg] [-b buildnumber]
#
# The macOS counterpart of build-ios.sh, and deliberately the same shape:
# keychain exec supplies the signing material, so this holds no App Store
# Connect credential and cannot create or revoke anything. Uploading is a
# separate step — see _tools/upload-macos.sh.
#
# Replaces `fastlane match` + `build_mac_app`.

set -euo pipefail

cd "${0%/*}/.."

TARGET="lib/env/production.dart"
OUTPUT="build/macos/pkg"
BUILD_NUMBER=""
while [ $# -gt 0 ]; do
  case "$1" in
    -t) shift; TARGET="$1" ;;
    -o) shift; OUTPUT="$1" ;;
    -b) shift; BUILD_NUMBER="$1" ;;
    *) echo "usage: $0 [-t target.dart] [-o outdir] [-b buildnumber]" >&2; exit 64 ;;
  esac
  shift
done

# The keychain and the profiles arrive from `cux_ship keychain exec`, which
# makes a keychain that lives for one command, imports every certificate it
# finds — the app store one signs the .app, the installer one signs the .pkg —
# installs the profiles where macOS reads them, and destroys all of it however
# this exits:
#
#   _tools/ship.sh keychain exec \
#     --profile macos_appstore --profile macos_appstore_autofill \
#     -- authpass/_tools/build-macos.sh
#
# Deliberately *not* `secrets exec --api-key`: this script holds no App Store
# Connect credential, and under keychain exec none is placed in the environment
# for it to hold. See _tools/upload-macos.sh for the step that does.
: "${APPLE_KEYCHAIN:?run this under 'cux_ship keychain exec'}"

ARCHIVE="build/macos/authpass.xcarchive"

# YES puts the AutoFill extension into the app. That needs the profile
# macos_appstore_autofill, and an app profile which allows AutoFill and the app
# group. NO is for a release that has to go out without it.
export AUTHPASS_MAC_AUTOFILL="${AUTHPASS_MAC_AUTOFILL:-YES}"
case "$AUTHPASS_MAC_AUTOFILL" in
  YES) check=(--autofill) ;;
  NO) check=() ;;
  *) echo "AUTHPASS_MAC_AUTOFILL is '$AUTHPASS_MAC_AUTOFILL' — expected YES or NO" >&2; exit 64 ;;
esac

# The build facts a manifest cannot recover afterwards, captured before the
# build can move the tree — `flutter build` alone is enough to dirty it.
#
# notarize-macos.sh writes the manifest for the direct-download zip, from a
# laptop and possibly a good while later, and by then a tree that moved in
# between is invisible to it. release.sh captures the same three at the top of
# a release rather than at write time, for exactly that reason. Version and build
# number are deliberately *not* recorded here: notarize-macos.sh reads those
# back out of the exported app, where they cannot disagree with the bytes being
# shipped. Named after the archive, so `-a` keeps both scripts on one build.
BUILD_FACTS="${ARCHIVE}.build-facts"
mkdir -p "$(dirname "$BUILD_FACTS")"
{
  echo "gitSha=$(git rev-parse HEAD)"
  if [ -z "$(git status --porcelain)" ]; then
    echo "dirty=false"
  else
    echo "dirty=true"
  fi
  # The line starting "Flutter", not the first line: a wrapper prints its own
  # banner first, which is how a manifest once recorded a path as a version.
  # Empty when nothing matches, and the manifest then omits the toolchain.
  echo "flutter=$(flutter --version 2>/dev/null | grep -m1 '^Flutter' | awk '{print $2}')"
} > "$BUILD_FACTS"

echo "==> flutter build macos --config-only"
source _tools/analytics-flags.sh macos
flutter build macos --release --config-only -t "$TARGET" \
  "${analytics_flags[@]}" \
  --dart-define=AUTHPASS_CHROME_BETA=true --dart-define=AUTHPASS_CHROME_TEST=false \
  --dart-define=AUTHPASS_FIREFOX_RELEASE=true \
  ${BUILD_NUMBER:+--build-number "$BUILD_NUMBER"}

rm -rf "$ARCHIVE" "$OUTPUT"

payload=$(mktemp -d "$PWD/build/macos/chrome.XXXXXXXX")
trap 'rm -rf "$payload"' EXIT
S1_SIGN="Apple Distribution" bash _tools/s1/build.sh "$payload" --release-host

echo "==> xcodebuild archive"
xcodebuild -workspace macos/Runner.xcworkspace -scheme Runner \
  -configuration Release -destination 'generic/platform=macOS' \
  -archivePath "$ARCHIVE" \
  AUTHPASS_CHROME_PAYLOAD="$payload" AUTHPASS_CHROME_FLAGS=AUTHPASS_CHROME_RELEASE \
  AUTHPASS_RUNNER_ENTITLEMENTS="$payload/app.plist" \
  AUTHPASS_MAC_AUTOFILL="$AUTHPASS_MAC_AUTOFILL" \
  OTHER_CODE_SIGN_FLAGS="--keychain $APPLE_KEYCHAIN" \
  archive

python3 _tools/chrome_fill/check_release.py "$ARCHIVE/Products/Applications/AuthPass.app" \
  ${check+"${check[@]}"}

echo "==> xcodebuild -exportArchive"
cp macos/ExportOptions.plist "$payload/export.plist"
if [ "$AUTHPASS_MAC_AUTOFILL" = YES ]; then
  /usr/libexec/PlistBuddy -c "Add :provisioningProfiles:design.codeux.authpass.autofill string 'AuthPass macOS AutoFill AppStore'" \
    "$payload/export.plist"
fi
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUTPUT" \
  -exportOptionsPlist "$payload/export.plist"

pkgutil --expand-full "$OUTPUT/AuthPass.pkg" "$payload/expanded"
python3 _tools/chrome_fill/check_release.py \
  "$payload/expanded/design.codeux.authpass.pkg/Payload/AuthPass.app" ${check+"${check[@]}"}

echo
echo "built $(ls "$OUTPUT"/*.pkg)"
