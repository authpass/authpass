#!/bin/bash
# Export locally. No notarization credentials or upload.
set -euo pipefail
archive=${1:?archive path}
output=${2:?export directory}
keychain=${3:?release signing keychain}
tools=$(cd "$(dirname "$0")" && pwd)

# Xcode's automatic selector can prefer a same-name certificate in the
# login keychain that is not covered by the release provisioning profile.
identity=$(security find-identity -v -p codesigning "$keychain" |
  awk '/"Developer ID Application: .*\(64ZPC769JY\)"/ {print $2}')
if ! [[ "$identity" =~ ^[0-9A-F]{40}$ ]]; then
  echo 'Expected one Developer ID Application identity in the release keychain' >&2
  exit 1
fi
stage=$(mktemp -d "$(dirname "$archive")/direct.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
plutil -replace signingCertificate -string "$identity" -o "$stage/options.plist" \
  "$tools/../macos/ExportOptionsDeveloperId.plist"
check=(--developer-id)
if [[ -d "$archive/Products/Applications/AuthPass.app/Contents/PlugIns/AuthPassAutofill.appex" ]]; then
  check+=(--autofill)
  /usr/libexec/PlistBuddy -c "Add :provisioningProfiles:design.codeux.authpass.autofill string 'AuthPass macOS AutoFill DeveloperID'" \
    "$stage/options.plist"
fi
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$output" \
  -exportOptionsPlist "$stage/options.plist"
python3 "$tools/chrome_fill/check_release.py" "$output/AuthPass.app" "${check[@]}"
