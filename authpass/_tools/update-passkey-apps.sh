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
if ! jq -e '[.apps[].info.package_name]
  | contains(["com.android.chrome", "com.google.android.gms"])' <<<"$apps" >/dev/null; then
  echo "Chrome or Google Play services is missing. Did the format change?" >&2
  exit 1
fi
printf '%s\n' "$apps" >"$target"
