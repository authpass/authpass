#!/usr/bin/env bash

# Leaves the closed libraries of Google out of this checkout, as F-Droid
# doesn't allow them. Run this before building the flavor fdroid.
#
# It changes pubspec.yaml and pubspec.lock. Don't commit that: Google Sign-In
# stops working in all other builds.

set -euo pipefail

cd "${0%/*}/.."

# Changes no other package, as pub keeps the versions in pubspec.lock.
"${FLUTTER:-flutter}" pub add \
  'override:google_sign_in_android:{"path":"empty_plugins/google_sign_in_android"}'

# Fails if the lock file still has the real plugin.
grep -q 'path: "empty_plugins/google_sign_in_android"' pubspec.lock
