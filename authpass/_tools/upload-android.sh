#!/bin/bash
# Uploads a signed .aab to Google Play.
#
#   _tools/upload-android.sh -f playstore|playstoredev [-t internal|beta] [-b buildnumber] [--dry-run]
#
# Replaces the three fastlane lanes in android/fastlane/Fastfile, which all did
# the same `upload_to_play_store` with the listing switched off. Metadata is
# opt-in here (`--metadata`), so the pile of skip_upload_* flags is gone.
#
# The credential is the Play service account in secrets/release.yaml, which
# cux_ship writes to a file and names in GOOGLE_PLAY_SERVICE_ACCOUNT_JSON_PATH.

set -euo pipefail

cd "${0%/*}/.."

FLAVOR=""
TRACK="internal"
BUILD_NUMBER=""
EXTRA=()
while [ $# -gt 0 ]; do
  case "$1" in
    -f) shift; FLAVOR="$1" ;;
    -t) shift; TRACK="$1" ;;
    -b) shift; BUILD_NUMBER="$1" ;;
    *) EXTRA+=("$1") ;;
  esac
  shift
done

case "$FLAVOR" in
  playstore)
    PACKAGE="design.codeux.authpass"
    AAB="build/app/outputs/bundle/playstoreRelease/app-playstore-release.aab"
    ;;
  playstoredev)
    # A separate listing, not a track of the main one.
    PACKAGE="design.codeux.authpass.dev"
    AAB="build/app/outputs/bundle/playstoredevRelease/app-playstoredev-release.aab"
    ;;
  *)
    echo "usage: $0 -f playstore|playstoredev [-t internal|beta] [-b buildnumber]" >&2
    exit 64
    ;;
esac

# The service account comes from the environment, which is where
# `cux_ship secrets exec` puts it:
#
#   cux_ship secrets exec --keystore upload -- _tools/upload-android.sh
#
# A path, like every other credential. It used to be the JSON itself, which is
# how this key reached four public CI logs — anything that echoes its
# environment prints what a variable holds, and an xcode script build phase
# does exactly that. Needs cux_ship 2.0.0.
: "${GOOGLE_PLAY_SERVICE_ACCOUNT_JSON_PATH:?run this under 'cux_ship secrets exec'}"

VERSION=$(grep '^version:' pubspec.yaml | head -1 | sed 's/version: *//' | cut -d+ -f1)

# Refuse a versionCode Play already has, before spending the upload on it. Play
# rejects a duplicate anyway, but only after the whole bundle has gone up. Only
# checked when a build number was given; without -b there is nothing to compare
# yet.
#
# This has an exit code of its own, because release.sh tolerates it on the
# playstoredev lane. cux_ship uses the codes up to 6.
#
# This checks the number passed in, not the one inside the bundle — reading a
# versionCode out of an .aab needs bundletool. cux_ship checks the bundle
# itself, so a disagreement between the two still fails, just later. The iOS
# and macOS uploaders read theirs out of the built artifact directly.
#
# Set AUTHPASS_ALLOW_REUSED_BUILD_NUMBER=1 to skip.
ALREADY_ON_PLAY=10
if [ -n "$BUILD_NUMBER" ]; then
  echo "==> checking versionCode $BUILD_NUMBER is newer than what Play holds"
  NEWEST=$(cd _tools/cux_ship && dart run cux_ship play version-code \
    --package "$PACKAGE" --track "$TRACK" | tail -1 | tr -dc '0-9')
  if [ -n "$NEWEST" ] && [ "$BUILD_NUMBER" -le "$NEWEST" ] \
     && [ "${AUTHPASS_ALLOW_REUSED_BUILD_NUMBER:-}" != "1" ]; then
    echo "    newest on \"$TRACK\" is $NEWEST" >&2
    echo "versionCode $BUILD_NUMBER is not newer than $NEWEST — Play would reject it" >&2
    echo "  Rebuild with a higher -b, or set AUTHPASS_ALLOW_REUSED_BUILD_NUMBER=1" >&2
    exit "$ALREADY_ON_PLAY"
  fi
  echo "    newest is ${NEWEST:-unknown}, ours is $BUILD_NUMBER"
fi

# Notes come from CHANGELOG.md at the repository root — cux_ship's own
# default, which this script used to suppress with an empty --release-notes
# file back when the changelog's h1 headings made it unreadable to the
# parser and no release had ever published from it. The file is h2-sectioned
# now and 1.9.12 is written, so the suppression is retired: a release must
# have a section for the version being shipped (cux_ship refuses before any
# bytes go up if it is missing — deliberate, that is the discipline), and
# `[ios]`-tagged entries stay out of Play's notes. Pass --changelog or
# --release-notes to override.

echo "==> uploading $AAB"
echo "    package      $PACKAGE"
echo "    track        $TRACK"
echo "    version      $VERSION${BUILD_NUMBER:+ ($BUILD_NUMBER)}"

# --yes because there is no terminal on CI, and cux_ship treats "no terminal and
# no --yes" as a refusal rather than an assumed yes. --build-number is checked
# against the versionCode inside the bundle, so a mismatch fails here rather
# than publishing something mislabelled.
cd _tools/cux_ship
# The manifest supplies the built commit for the `uploaded/` tag — recording
# is manifest-fed, and with tag.upload.enabled an upload with neither manifest
# nor --commit is *refused* by cux_ship, with a message naming the fix. So the
# conditional only decides who explains the absence, not whether it is fatal:
# a local build without a manifest passes --commit by hand or does not upload.
MANIFEST=()
# ../../ in the test too: this runs after the cd above.
if [ -f "../../$AAB.manifest.json" ]; then
  MANIFEST=(--manifest "../../$AAB.manifest.json")
fi

# Play saves only so many changes a day, which a busy day on main uses up. It
# has an exit code of its own for release.sh too. cux_ship only says it in the
# message.
DAILY_LIMIT=11
LOG=$(mktemp)
trap 'rm -f "$LOG"' EXIT
exitCode=0
dart run cux_ship --yes play upload \
  --aab "../../$AAB" \
  ${MANIFEST+"${MANIFEST[@]}"} \
  --package "$PACKAGE" \
  --track "$TRACK" \
  --version-name "$VERSION" \
  ${BUILD_NUMBER:+--build-number "$BUILD_NUMBER"} \
  ${EXTRA+"${EXTRA[@]}"} 2>&1 | tee "$LOG" || exitCode=$?

if [ "$exitCode" -ne 0 ] && grep -q 'Daily save quota exceeded' "$LOG"; then
  exit "$DAILY_LIMIT"
fi
exit "$exitCode"
