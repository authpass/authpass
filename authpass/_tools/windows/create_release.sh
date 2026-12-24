#!/bin/bash

set -xeu

TARGET=build/_authpass/windows/release/authpass
SOURCE=build/windows/x64/runner/Release


dir="${0%/*}"
basedir="${dir}/../.."

VCLIBS="${basedir}/_tools/windows/assets/VCLibs/x64"

cd "$basedir"

pwd

echo "$VCLIBS"
ls "$VCLIBS"


rm -rf $TARGET
mkdir -p $TARGET

cp -ra $SOURCE/* $TARGET/

cp -v "${VCLIBS}"/* "${TARGET}/"

# Register only on the user's explicit request in AuthPass. Building the
# installer must not depend on Chrome being installed on the build machine.
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File _tools/chrome_fill/windows/build_host.ps1 -Build "$TARGET"

echo "Done."

