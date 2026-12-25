#!/bin/bash

set -xeu

root="${0%/*}/.."

pushd $root

pushd ..
reporoot="$(pwd)"
popd

#_tools/flutter_run.sh pub global activate string_literal_finder
_tools/flutter_run.sh pub run \
  string_literal_finder \
  --path lib \
  --exclude-path l10n/ \
  --annotations-output-file "${reporoot}/annotations.json" --annotations-path-root "${reporoot}" \
  --metrics-output-file metrics.json || true

cat "${reporoot}/annotations.json" | jq -c '.[:50]' >"${reporoot}/annotations_first_50.json"
cat "${reporoot}/annotations.json" | jq -c '[.[] | {message, annotation_level: .level, start_line: .line.start, end_line: .line.end, start_column: .column.start, end_column: .column.end, path} | if .start_line == .end_line then . else del(.start_column) | del(.end_column) end]' >"${reporoot}/annotations_github.json"

total_annotations=$(cat "${reporoot}/annotations.json" | jq -c '. | length')

echo "::set-output name=total_annotations::${total_annotations}"

# From the environment, via `cux_ship secrets exec`. Absent on a fork's pull
# request, where there is no key to decrypt it — so this stays optional rather
# than failing a build that has nothing to push with.
# `:+set` rather than `:-`, and xtrace off before the value is used: this runs
# under `set -x`, which prints commands after expansion.
if test -n "${ARTIFACT_TOKEN:+set}"; then
  set +x
  curl --request POST \
    --url https://data.authpass.app/data/artifact.push \
    --fail \
    --form token="${ARTIFACT_TOKEN}" \
    --form metrics="$(cat metrics.json)"
fi

fail=()

_tools/flutter_run.sh pub get

# `--no-fatal-infos` keeps this gating on errors and warnings, as it did
# before Flutter 3.50 made infos fatal by default. About fifteen infos are left,
# most of them string literals which are not marked yet.
_tools/flutter_run.sh analyze --no-fatal-infos || fail+=('analyze')

# Flutter's own Material and Cupertino libraries are only deprecated, which is
# an info. But their widgets don't find the theme and the texts of the app.
if grep -rnE --include='*.dart' "^(import|export) .package:flutter/(material|cupertino)\.dart" lib test integration_test test_driver; then
  echo 'Import package:material_ui/material_ui.dart or package:cupertino_ui/cupertino_ui.dart instead.'
  fail+=('old Material import')
fi

_tools/flutter_run.sh dart format --set-exit-if-changed $(find . -name "*.dart"  \! -name "secrets.dart" \! -name "generated_plugin_registrant.dart" \! -path "./.dart_tool*" \! -path "./lib/l10n-generated/*" | xargs) || fail+=('format')

if [ ${#fail[@]} -ne 0 ]; then
  echo "Errors: ${fail[*]}"
  exit 1
fi

