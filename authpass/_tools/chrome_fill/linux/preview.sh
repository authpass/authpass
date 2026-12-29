#!/usr/bin/env bash
# Builds AuthPass with the Chrome integration and synthetic vaults.
# preview.sh WORK [--smoke] [--firefox-preview]
# With --smoke, approvals are simulated. Only for automated tests.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$(cd "$here/../../.." && pwd)
test ! -e "$1" || { echo 'Choose a new preview folder' >&2; exit 1; }
mkdir -p "$1"
work=$(cd "$1" && pwd)
smoke=false mode=--chooser
firefox=false
if [[ ${!#} == --firefox-preview ]]; then
  firefox=true
fi
if [ "${2:-}" = --smoke ]; then
  smoke=true mode=--chooser-smoke
fi
cd "$app"
mkdir "$work/Resources"
define=$(dart _tools/chrome_fill/generate.dart "$work/Resources" | base64 -d)
[[ $define =~ ^DEMO_FILES=[A-Za-z0-9+/]{43}=:[A-Za-z0-9+/]{43}=$ ]] || { echo 'Invalid sample digests' >&2; exit 1; }
flutter build linux --profile --no-pub -t lib/env/development.dart \
  --dart-define=AUTHPASS_FIREFOX_PREVIEW=$firefox \
  --dart-define=AUTHPASS_CHROME_BETA=true --dart-define=AUTHPASS_CHROME_TEST=$smoke --dart-define="$define"
cp -r build/linux/*/profile/bundle "$work/authpass"
mv "$work/Resources" "$work/authpass/"
origin=$(node ../browser_extensions/autofill/chrome/extension_key.mjs \
  "$work/authpass/Resources/extension.der" "$work/authpass/extension" "$mode")
"$here/build_host.sh" "$work/authpass" "$origin" "${!#}"
echo "Built $work/authpass"
