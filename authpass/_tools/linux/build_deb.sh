#!/usr/bin/env bash
# Builds the .deb from the tarball of a Linux release, in the current folder.
# Prints only its name, everything else goes to stderr.
# build_deb.sh TARBALL
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp -a "$root/debian" "$work/package"
app=$work/package/opt/authpass
tar -xzf "$1" -C "$app" --strip-components=1 authpass

# polkit reads its rules only from there. Older tarballs have no such file.
if [ -f "$app/app.authpass.policy" ]; then
  install -D -m 644 "$app/app.authpass.policy" \
    "$work/package/usr/share/polkit-1/actions/app.authpass.policy"
fi

version=$(cat "$app/version.txt")
sed -i "s/^Version=1.0/Version=${version}/g" "$work/package/usr/share/applications/authpass.desktop"
sed -i "s/^Version: 1.0/Version: ${version}/g" "$work/package/DEBIAN/control"
filename="authpass-linux-${version/+/_}.deb"
dpkg-deb --build --root-owner-group "$work/package" "$filename" >&2
echo "$filename"
