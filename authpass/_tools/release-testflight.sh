#!/usr/bin/env bash
# Releases a build which TestFlight already has to the external testers. Apple
# may review it before they get it. Safe to run again.
#
#   authpass/_tools/ship.sh secrets exec --api-key upload -- \
#     authpass/_tools/release-testflight.sh ios|macos <build number> [--dry-run]

set -euo pipefail

usage="usage: $0 ios|macos <build number> [--dry-run]"
platform="${1:?$usage}"
build="${2:?$usage}"
shift 2

root="$(cd "${0%/*}/../.." && pwd)"
case "$platform" in
  ios)
    app=design.codeux.authpass.ios
    group="AuthPass Testers"
    description="$root/store/appstore/listings/en-US/beta_description.txt"
    ;;
  macos)
    app=design.codeux.authpass
    group="External Testers"
    description="$root/store/macos/beta_description.txt"
    ;;
  *)
    echo "$usage" >&2
    exit 64
    ;;
esac

ship() {
  "$root/authpass/_tools/ship.sh" --yes appstore "$@" \
    --bundle-id "$app" --platform "$platform" --build-number "$build"
}

# What to test, from CHANGELOG.md.
ship what-to-test "$@"
ship beta-release --beta-group "$group" --beta-description "$description" "$@"
