#!/bin/bash
# Export only the S1 fixture archive. Do not request provisioning or upload.
set -euo pipefail
cd "$(dirname "$0")"
work=${1:?pass the archive.sh scratch directory}
channel=${2:?use developer-id or app-store-connect}
archive="$work/S1.xcarchive"
[[ $work == /* && ! -e "$work/$channel" ]]
bundle=$(plutil -extract ApplicationProperties.CFBundleIdentifier raw "$archive/Info.plist")
case "$bundle" in
  design.codeux.authpass.s1|design.codeux.authpass.s1.direct|design.codeux.authpass.s1.store) ;;
  *) exit 64 ;;
esac
case "$channel" in
  developer-id) source=../../macos/ExportOptionsDeveloperId.plist ;;
  app-store-connect) source=../../macos/ExportOptions.plist ;;
  *) exit 64 ;;
esac
options="$work/$channel.plist"
cp "$source" "$options"
# The fixture has no production keychain groups or production app ID.
plutil -remove provisioningProfiles "$options"
plutil -replace uploadSymbols -bool NO "$options"
plutil -insert destination -string export "$options"
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$work/$channel" \
  -exportOptionsPlist "$options"
app="$work/$channel/AuthPass.app"
if [[ $channel == app-store-connect ]]; then
  pkg="$work/$channel/AuthPass.pkg"
  expanded="$work/$channel/expanded"
  pkgutil --check-signature "$pkg"
  pkgutil --expand-full "$pkg" "$expanded"
  app="$expanded/$bundle.pkg/Payload/AuthPass.app"
fi
python3 check_platform.py --channel "$channel" "$app"
