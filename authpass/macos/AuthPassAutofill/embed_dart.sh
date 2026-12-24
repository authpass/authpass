#!/bin/bash
# Xcode runs this for the AuthPassAutofill target: builds the Dart code of the
# extension and puts it into the extension.
set -euo pipefail

if [[ $AUTHPASS_MAC_AUTOFILL != YES ]]; then
  echo 'This build has no AutoFill extension.'
  exit 0
fi

mode=$(tr '[:upper:]' '[:lower:]' <<<"$CONFIGURATION")
work="$TARGET_TEMP_DIR/dart-$mode"
# Not $ARCHS of the shell that started Xcode: these are the ones being built.
bash "$PROJECT_DIR/../../autofill_module/build_macos_framework.sh" \
  "$mode" "$ARCHS" "$work"

destination="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH"
mkdir -p "$destination"
rm -rf "$destination/App.framework"
ditto "$work/App.framework" "$destination/App.framework"
if [[ -n ${EXPANDED_CODE_SIGN_IDENTITY:-} && ${CODE_SIGNING_ALLOWED:-YES} == YES ]]; then
  # OTHER_CODE_SIGN_FLAGS names the release keychain, and is meant to be split.
  # shellcheck disable=SC2086
  codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" --options runtime \
    --timestamp=none ${OTHER_CODE_SIGN_FLAGS:-} "$destination/App.framework"
fi

# Named after the extension, because the app has an App.framework.dSYM.
if [[ -d $work/flutter/App.framework.dSYM && -n ${DWARF_DSYM_FOLDER_PATH:-} ]]; then
  rm -rf "$DWARF_DSYM_FOLDER_PATH/AutofillApp.framework.dSYM"
  ditto "$work/flutter/App.framework.dSYM" \
    "$DWARF_DSYM_FOLDER_PATH/AutofillApp.framework.dSYM"
fi
