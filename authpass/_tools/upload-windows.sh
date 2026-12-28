#!/usr/bin/env bash
# Hands a built .msix to the testers in the Microsoft Store. What the public can
# install does not change.
#
#   authpass/_tools/ship.sh secrets exec --only microsoft.store_api -- \
#     authpass/_tools/upload-windows.sh <file.msix> [--dry-run]
#
# The build manifest has to be beside the file. The app and the flight of the
# testers are in .cux-ship.yaml.

set -euo pipefail

msix="${1:?usage: $0 <file.msix> [--dry-run]}"
shift
# Absolute, because ship.sh changes the directory.
msix="$(cd "$(dirname "$msix")" && pwd)/$(basename "$msix")"

# Microsoft checks every build, for up to three business days, and takes no
# other one for the testers meanwhile. cux_ship says so with this exit code.
STORE_BUSY=7
exitCode=0
"${0%/*}/ship.sh" --yes microsoft upload \
  --manifest "${msix}.manifest.json" "$@" || exitCode=$?

if [ "$exitCode" -eq "$STORE_BUSY" ]; then
  case "${GITHUB_REF:-}" in
    refs/heads/beta | refs/tags/v*-*)
      echo "::warning::Not uploaded, because Microsoft is still checking the build before. The next upload brings these changes to testers."
      exit 0
      ;;
  esac
  # A release like v2.0.0 has no next one soon.
  echo "::error::Microsoft is still checking the build before. Run this job again when it is done."
fi
exit "$exitCode"
