#!/bin/bash
# Fails unless all packages of this repository lock the same version of kdbx.
#
# The AutoFill extension is built from autofill_module, with a lockfile of its
# own. With an older kdbx it may not be able to read what the app has written.

set -euo pipefail

cd "${0%/*}/../.."

versions=""
for lock in $(git ls-files '*pubspec.lock'); do
  version="$(awk '
    /^  [^ ]/ { found = ($1 == "kdbx:") }
    found && $1 == "source:" { source = $2 }
    found && $1 == "version:" { gsub(/"/, "", $2); print $2, source }
  ' "$lock")"
  if [ -n "$version" ]; then
    versions+="$version $lock"$'\n'
  fi
done

if [ -z "$versions" ]; then
  echo "No lockfile with kdbx found." >&2
  exit 1
fi

printf '%s' "$versions" | sort
if [ "$(printf '%s' "$versions" | cut -d' ' -f1,2 | sort -u | wc -l)" -ne 1 ]; then
  echo "The versions of kdbx differ. In each package with another version," >&2
  echo "change it in pubspec.yaml and run: dart pub upgrade kdbx" >&2
  echo "(flutter pub upgrade kdbx in authpass and autofill_module)" >&2
  exit 1
fi
