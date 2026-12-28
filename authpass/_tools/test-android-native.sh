#!/usr/bin/env bash

# Runs the Kotlin tests on this computer, without a phone or an emulator. Some
# open the real windows with Robolectric, which downloads Android once (150 MB).
#
# Arguments go to Gradle, for example --tests '*OldRowWindowTest'.

set -euo pipefail

cd "$(dirname "$0")/.."

# Creates gradlew and local.properties, and fetches the packages.
"${FLUTTER:-flutter}" build apk --config-only --debug \
  --flavor playstoredev --target lib/env/development.dart

cd android
# The windows need the resources of the app, and Gradle would compile all Dart
# code for its assets. No test reads those.
./gradlew :app:testPlaystoredevDebugUnitTest \
  -x compileFlutterBuildPlaystoredevDebug \
  -x copyFlutterAssetsPlaystoredevDebug "$@"
