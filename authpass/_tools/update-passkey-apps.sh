#!/usr/bin/env bash

# Updates the apps that may ask for passkeys on behalf of websites. Google
# maintains the list. Review the diff: each app is trusted to name any website.

set -euo pipefail

cd "${0%/*}/.."
target=android/app/src/autofillPopup/res/raw/passkey_apps.json

json=$(curl -sSf https://www.gstatic.com/gpm-passkeys-privileged-apps/apps.json)
# Only signers of releases. Some are listed as a debug signer in another place.
jq '[.apps[].info.signatures[] | select(.build != "release") | .cert_fingerprint_sha256] as $debug
  | {apps: [.apps[]
    | .info.signatures |= map(select(.build == "release"
        and (.cert_fingerprint_sha256 | IN($debug[]) | not)))
    | select(.type == "android" and (.info.signatures | length) > 0)]}' <<<"$json" >"$target.new"
mv "$target.new" "$target"
