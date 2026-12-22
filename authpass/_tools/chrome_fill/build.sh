#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
exec bash ../s1/build.sh "${1:?pass an absolute scratch directory}" --chooser
