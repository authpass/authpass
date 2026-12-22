#!/usr/bin/env bash
set -euo pipefail
umask 077
exec python3 -Bu "$(dirname "$0")/vm/machine.py" run "$@"
