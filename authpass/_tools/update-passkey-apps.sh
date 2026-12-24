#!/usr/bin/env bash

# Updates the apps that may ask for passkeys on behalf of websites. Google
# maintains the list. Review the diff: each app is trusted to name any website.

set -euo pipefail

cd "${0%/*}/.."
target=android/app/src/autofillPopup/res/raw/passkey_apps.json

json=$(curl -sSf https://www.gstatic.com/gpm-passkeys-privileged-apps/apps.json)
# Only signers of releases. Some are listed as a debug signer in another place.
apps=$(jq '[.apps[].info.signatures[] | select(.build != "release") | .cert_fingerprint_sha256] as $debug
  | {apps: [.apps[]
    | .info.signatures |= map(select(.build == "release"
        and (.cert_fingerprint_sha256 | IN($debug[]) | not)))
    | select(.type == "android" and (.info.signatures | length) > 0)]}' <<<"$json")
# A changed format must not empty the list, which would refuse every browser.
# Compare whole names, because jq's contains() also accepts parts of them.
if ! jq -e '[.apps[].info.package_name]
  | index("com.android.chrome") != null and index("com.google.android.gms") != null' \
  <<<"$apps" >/dev/null; then
  echo "Chrome or Google Play services is missing. Did the format change?" >&2
  exit 1
fi
# Android only reads the first entry of an app.
if ! jq -e '[.apps[].info.package_name] | length == (unique | length)' <<<"$apps" >/dev/null; then
  echo "An app is listed twice." >&2
  exit 1
fi
# An interrupted write must not leave half a list.
trap 'rm -f "$target.new"' EXIT
printf '%s\n' "$apps" >"$target.new"
mv "$target.new" "$target"
