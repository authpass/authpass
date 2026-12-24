#!/bin/bash
# Tests the unlock code of the macOS AutoFill extension. Needs no signing, no
# Touch ID and no vault.
set -euo pipefail
cd "$(dirname "$0")/.."

# What must never happen in the extension, whatever the tests say.
sources=(
  macos/AuthPassAutofill/*.swift ios/AuthPassAutofill/AutofillEngine.swift
  ../autofill_module/lib/main.dart
)
if grep -nE 'print\(|NSLog|debugPrint|dump\(|privacy: \.public' "${sources[@]}" |
  grep -vF 'keychain read failed: \(status, privacy: .public)'; then
  echo "The extension may only log fixed texts and error numbers." >&2
  exit 1
fi
grep -qF 'context.localizedFallbackTitle = ""' macos/AuthPassAutofill/TouchIDPresence.swift || {
  echo "The Touch ID prompt must not offer a password." >&2
  exit 1
}
if grep -nE 'deviceOwnerAuthentication($|[^W])' macos/AuthPassAutofill/*.swift; then
  echo "This policy would accept a password instead of Touch ID." >&2
  exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
  macos/AuthPassAutofill/{AutofillUnlock,AutofillFiles,AutofillSheetModel,Requester,TouchIDPresence}.swift \
  test/autofill/AutofillUnlockTests.swift -o "$work/test"
"$work/test" "$work"
