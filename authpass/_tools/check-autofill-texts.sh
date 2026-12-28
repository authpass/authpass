#!/bin/bash
# Checks that the AutoFill extensions for macOS and iOS and app_en.arb have the
# same texts. Needs no Mac, so that CI can run it for every change of the texts.
set -euo pipefail
cd "$(dirname "$0")/.."

python3 _tools/mac_autofill_texts_test.py
for system in macos:mac ios:ios; do
  if ! diff <(grep -ohE 'autofillText\("\w+"' ${system%:*}/AuthPassAutofill/*.swift | cut -d'"' -f2 | sort -u) \
    <(grep -oE "\"${system#*:}AutofillWindow\w+\"" lib/l10n/app_en.arb |
      sed "s/\"${system#*:}AutofillWindow//; s/\"//" | sort -u); then
    echo "The extension for ${system%:*} (<) and app_en.arb (>) have different texts." >&2
    exit 1
  fi
done
