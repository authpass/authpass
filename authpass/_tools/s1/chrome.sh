#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out=${1:?pass the same absolute scratch directory as build.sh}
expect=${2:?expected reply, e.g. pong or unavailable}
directory=${3:-Default}
[[ $directory == Default || $directory == "Profile 1" ]]
profile="$out/S1 Chrome"
chrome="$out/chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing"
[[ $out == /* && -f "$profile/NativeMessagingHosts/app.authpass.s1.json" ]]
log=$(mktemp "$out/chrome-run.XXXXXX")
echo "$log"
"$chrome" --headless --no-first-run --no-default-browser-check --use-mock-keychain \
  --disable-background-networking --disable-sync --disable-component-update \
  --user-data-dir="$profile" --profile-directory="$directory" --enable-logging=stderr \
  --disable-extensions-except="$PWD/extension" --load-extension="$PWD/extension" \
  about:blank >"$log" 2>&1 &
browser=$!
trap 'kill -TERM "$browser" 2>/dev/null || true; wait "$browser" || true' EXIT
for ((i=0; i<120; i++)); do
  if grep -Fq 'AuthPass S1 ' "$log" || ! kill -0 "$browser" 2>/dev/null; then
    break
  fi
  sleep 0.1
done
grep -E 'AuthPass S1|S1 bridge|native.messaging|extension.*error' "$log" || true
grep -F "\"AuthPass S1 $expect\"" "$log" | grep -q 'hemoldkfafeobimnghkipdlfgbkpnpcj'
