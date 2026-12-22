#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
case ${2:-} in
  "") mode=--chooser ;;
  --smoke) mode=--chooser-smoke ;;
  *) exit 64 ;;
esac
exec bash ../s1/build.sh "${1:?pass an absolute scratch directory}" "$mode"
