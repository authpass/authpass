#!/usr/bin/env bash
# Builds the helper which Chrome starts, next to the app in BUILD. Also puts the
# polkit policy there, which the .deb installs, see build_deb.sh.
# build_host.sh BUILD [PREVIEW_ORIGIN]
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
build=$(cd "$1" && pwd)
test -x "$build/authpass" || { echo 'Missing AuthPass executable' >&2; exit 1; }
origin=${2:-$(node "$here/../../../../browser_extensions/autofill/chrome/extension_key.mjs" --host)}
[[ $origin =~ ^chrome-extension://[a-p]{32}/$ ]] || { echo 'Invalid extension origin' >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/identity.h" <<H
constexpr char kOrigin[] = "$origin";
constexpr char kChrome[] = "/opt/google/chrome/chrome";
H
${CXX:-clang++} -std=c++17 -O2 -Wall -Wextra -Werror -static -s -I"$work" "$here/host.cpp" -o "$build/authpass-bridge"
# AuthPass writes a copy with the absolute path to the folder of Chrome.
if [[ ${3:-} == --firefox-preview ]]; then
  test -n "${2:-}" || exit 1
  ${CXX:-clang++} -std=c++17 -O2 -Wall -Wextra -Werror -static -s -I"$work" \
    -DAUTHPASS_FIREFOX "$here/host.cpp" -o "$build/authpass-firefox"
fi
cat > "$build/app.authpass.demo.json" <<J
{
  "name": "app.authpass.demo",
  "description": "AuthPass for Chrome",
  "path": "authpass-bridge",
  "type": "stdio",
  "allowed_origins": ["$origin"]
}
J
install -m 644 "$here/app.authpass.policy" "$build/"
