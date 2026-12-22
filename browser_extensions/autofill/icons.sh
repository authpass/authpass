#!/bin/bash
# Render the AuthPass artwork at native toolbar and store sizes.
set -euo pipefail
cd "$(dirname "$0")"
for size in 16 32 48 128; do
  width=$size
  if [[ $size == 128 ]]; then
    # The key occupies 7/8 of its SVG canvas. Leave 16px each side.
    width=110
  fi
  pad=$(((size-width)/2))
  rsvg-convert -w "$width" -h "$width" --page-width "$size" --page-height "$size" \
    --left "$pad" --top "$pad" -o "src/icon$size.png" ../../_docs/authpass-logo.svg
done
