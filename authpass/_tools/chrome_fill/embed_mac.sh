#!/bin/bash
# Xcode runs this on the Runner before sealing the outer application.
set -euo pipefail
[[ $CONFIGURATION == Release && $PRODUCT_BUNDLE_IDENTIFIER == design.codeux.authpass ]]
[[ $AUTHPASS_CHROME_FLAGS == AUTHPASS_CHROME_RELEASE ]]
src="${AUTHPASS_CHROME_PAYLOAD:?}/AuthPass.app/Contents"
dest="${TARGET_BUILD_DIR:?}/${CONTENTS_FOLDER_PATH:?}"
[[ -x "$src/Helpers/S1Bridge.app/Contents/MacOS/authpass-bridge" ]]
mkdir -p "$dest/Helpers" "$dest/Frameworks" "$dest/Resources"
ditto "$src/Helpers/S1Bridge.app" "$dest/Helpers/S1Bridge.app"
cp "$src/Frameworks/group.dylib" "$dest/Frameworks/"
cp "$src/Resources/extension.der" "$dest/Resources/"
codesign --verify --deep --strict "$dest/Helpers/S1Bridge.app"
