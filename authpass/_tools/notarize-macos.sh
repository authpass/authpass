#!/bin/bash
# Exports the macOS archive for direct download: Developer ID signed,
# notarized, stapled, zipped.
#
#   _tools/build-macos.sh -t lib/env/production.dart -b 1234   # makes the archive
#   _tools/notarize-macos.sh                                   # then this
#
# Re-signs the archive build-macos.sh already produced rather than building
# again, so the .pkg on the App Store and the .zip on the website are the same
# build. The result is what _tools/upload-artifact.sh and the GitHub release
# expect, and what Gatekeeper will open without a right-click.
#
# DELIBERATELY NOT PART OF CI, unlike every other release step.
#
# Notarization will not accept the app-scoped individual key the uploaders use
# — it answers 401 — and the team key it does accept cannot be scoped to one
# app. Putting one in secrets/release.yaml would hand anything with CI access
# the ability to publish every app on the account, which is the whole reason
# this pipeline avoids team keys. So this step runs from a laptop, against a
# key in ~/.appstoreconnect that never enters the repository.

set -euo pipefail

cd "${0%/*}/.."

ARCHIVE="build/macos/authpass.xcarchive"
OUTPUT="build/macos/direct"
# A team key, from outside the repository. Admin is not required — any team key
# notarytool accepts will do — but it must not be an individual key.
NOTARY_KEY_ID="${AUTHPASS_NOTARY_KEY_ID:-ZHGL57YJVC}"
NOTARY_ISSUER="${AUTHPASS_NOTARY_ISSUER:-0f1ac0c6-ea92-4609-a2f0-c9b239198a75}"
NOTARY_KEY="${AUTHPASS_NOTARY_KEY:-$HOME/.appstoreconnect/private_keys/AuthKey_${NOTARY_KEY_ID}.p8}"

while [ $# -gt 0 ]; do
  case "$1" in
    -a) shift; ARCHIVE="$1" ;;
    -o) shift; OUTPUT="$1" ;;
    *) echo "usage: $0 [-a archive] [-o outdir]" >&2; exit 64 ;;
  esac
  shift
done

# The Developer ID certificate and its profile come from the environment, which
# is where `cux_ship secrets exec` puts them:
#
#   cux_ship secrets exec --keystore upload --api-key upload -- _tools/notarize-macos.sh
#
# The notary key does not, and that is the point — see NOTARY_KEY above. It is a
# team key with Admin access, so it reaches every app in the team, and it stays
# outside this repository rather than being encrypted into it.
: "${APPLE_DEVELOPER_ID_P12_PATH:?run this under 'cux_ship secrets exec'}"
: "${APPLE_DEVELOPER_ID_P12_PASSWORD:?not set by secrets exec}"

P12="$APPLE_DEVELOPER_ID_P12_PATH"
PROFILES=("${APPLE_PROFILE_MACOS_DEVELOPERID_PATH:?}")

if [ ! -d "$ARCHIVE" ]; then
  echo "missing $ARCHIVE — run _tools/build-macos.sh first" >&2
  exit 1
fi
# An extension is signed against a profile of its own.
if [ -d "$ARCHIVE/Products/Applications/AuthPass.app/Contents/PlugIns/AuthPassAutofill.appex" ]; then
  PROFILES+=("${APPLE_PROFILE_MACOS_DEVELOPERID_AUTOFILL_PATH:?the archive contains the AutoFill extension}")
fi
if [ ! -f "$NOTARY_KEY" ]; then
  echo "missing $NOTARY_KEY" >&2
  echo "  Notarization needs a *team* key, and deliberately reads it from" >&2
  echo "  outside the repository. Override with AUTHPASS_NOTARY_KEY." >&2
  exit 1
fi
# The commit the archive was built from, written by build-macos.sh before the
# build could move the tree. It cannot be derived here — this runs long after
# the build, from a laptop, and `git rev-parse HEAD` now would certify whatever
# the tree happens to hold. Checked before notarization rather than beside the
# manifest write at the end, so a missing record costs nothing instead of
# surfacing after several minutes of waiting on Apple.
BUILD_FACTS="${ARCHIVE}.build-facts"
if [ ! -f "$BUILD_FACTS" ]; then
  echo "missing $BUILD_FACTS — rebuild with _tools/build-macos.sh, which records" >&2
  echo "  the commit the archive was built from. Guessing it here would put a" >&2
  echo "  commit in the build manifest that nothing actually built." >&2
  exit 1
fi
# Fails on a key that is not there rather than yielding an empty value: a
# missing `dirty` read as empty would certify a dirty build as clean.
fact() {
  local line
  line=$(grep -m1 "^$1=" "$BUILD_FACTS") || {
    echo "$BUILD_FACTS records no $1 — rebuild with _tools/build-macos.sh" >&2
    exit 1
  }
  echo "${line#*=}"
}

KEYCHAIN="$HOME/Library/Keychains/authpass-notarize-$$.keychain-db"
KEYCHAIN_PASSWORD="$(openssl rand -hex 24)"
INSTALLED_PROFILES=()

cleanup() {
  security delete-keychain "$KEYCHAIN" 2>/dev/null || true
  rm -f ${INSTALLED_PROFILES+"${INSTALLED_PROFILES[@]}"}
}
trap cleanup EXIT INT TERM

echo "==> importing the Developer ID certificate into a temporary keychain"
security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security set-keychain-settings -lut 3600 "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security import "$P12" -k "$KEYCHAIN" -P "$APPLE_DEVELOPER_ID_P12_PASSWORD" \
  -T /usr/bin/codesign -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null
security list-keychains -d user -s "$KEYCHAIN" $(security list-keychains -d user | tr -d '"')

echo "==> installing the Developer ID provisioning profiles"
PROFILE_DIR="$HOME/Library/MobileDevice/Provisioning Profiles"
mkdir -p "$PROFILE_DIR"
for profile in "${PROFILES[@]}"; do
  uuid=$(security cms -D -i "$profile" | plutil -extract UUID raw -)
  INSTALLED_PROFILES+=("$PROFILE_DIR/$uuid.provisionprofile")
  cp "$profile" "$PROFILE_DIR/$uuid.provisionprofile"
  echo "    $(basename "$profile") -> $uuid"
done

rm -rf "$OUTPUT"
echo "==> xcodebuild -exportArchive (developer-id)"
bash _tools/export-macos-direct.sh "$ARCHIVE" "$OUTPUT" "$KEYCHAIN"
APP="$OUTPUT/AuthPass.app"

# What this is a build of, read back out of the app that goes inside the zip:
# FLUTTER_BUILD_NAME and FLUTTER_BUILD_NUMBER are what macos/Runner/Info.plist
# resolves these two from, so a number read here cannot disagree with the bytes
# being shipped the way a retyped one can.
VERSION_NAME=$(plutil -extract CFBundleShortVersionString raw -o - "$APP/Contents/Info.plist")
BUILD_NUMBER=$(plutil -extract CFBundleVersion raw -o - "$APP/Contents/Info.plist")

# Notarization takes an archive, not a bundle. ditto rather than zip: zip does
# not preserve the symlinks inside a macOS framework, and the result fails to
# notarize in a way that is tedious to diagnose.
#
# Named the way it is published rather than after the bundle. artifact-push.php
# admits `AuthPass.app-<version>.zip` and refuses everything else, so a zip
# called `AuthPass.zip` could only be uploaded by repeating the real name as
# upload-artifact.sh's second argument — and the manifest written beside it has
# to carry the published name as well, since a reader refuses a sidecar whose
# stem disagrees with the artifact it names.
ZIP="$OUTPUT/$(basename "$APP")-${VERSION_NAME}_${BUILD_NUMBER}.zip"
echo "==> zipping for submission"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "==> notarytool submit (this waits for Apple, usually a few minutes)"
xcrun notarytool submit "$ZIP" \
  --key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER" \
  --wait

# Staple the ticket into the bundle so Gatekeeper does not need the network,
# then re-zip: the submitted zip predates the ticket.
echo "==> stapling"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "==> verifying the way Gatekeeper will"
spctl --assess --type execute --verbose=2 "$APP"

# The build manifest, beside the artifact and digested from the bytes as they
# stand — so after stapling and the final re-zip, never before. The same writer
# and the same shape as every other release artifact; release.sh's
# `write_manifest` is a shell function inside a script that allocates a build
# number and runs a whole release, so it can be matched from here but not
# reused.
#
# It is worth more here than anywhere else: this is the one artifact built on a
# laptop, so there is no CI run behind it to fall back on as weaker evidence
# that the build number on the download page was ever produced.
#
# Each fact is read into a variable first. A failing `fact` inside an `if`
# condition or a command argument would not stop the script — set -e does not
# apply there — and would hand the writer an empty value, which is the silent
# wrongness this whole file exists to avoid.
git_sha=$(fact gitSha)
dirty_fact=$(fact dirty)
flutter_version=$(fact flutter)
if [ "$dirty_fact" = true ]; then
  dirty=--dirty
else
  dirty=--no-dirty
fi
# Absolute, because ship.sh runs cux_ship from _tools/cux_ship: a relative path
# resolves against the wrong directory there.
case "$ZIP" in
  /*) zip_path="$ZIP" ;;
  *) zip_path="$PWD/$ZIP" ;;
esac

echo "==> writing the build manifest"
./_tools/ship.sh manifest write \
  --artifact "${zip_path}" \
  --platform macos \
  --format zip \
  --version-name "${VERSION_NAME}" \
  --build-number "${BUILD_NUMBER}" \
  --git-sha "${git_sha}" \
  "${dirty}" \
  ${flutter_version:+--toolchain "flutter=${flutter_version}"}

echo
echo "notarized $ZIP"
# No second argument: the zip already carries the name it is published under,
# and upload-artifact.sh ships the manifest beside it.
echo "upload it with: _tools/upload-artifact.sh $ZIP"
