#!/usr/bin/env bash

# Prints the version of the package for the Microsoft Store: 2.0.1 with build
# 3050 is 2.0.3050.0.
#
# Every build needs its own, and the Store keeps the fourth number for itself.
# So the build number takes the place of the third, which only the app shows.
# Never go back: Windows offers nobody a lower version than the one they have.

set -eu

version="$1"
buildnumber="$2"

if ! [[ "${version}" =~ ^[1-9][0-9]*\.[0-9]+\.[0-9]+$ ]] ; then
    echo "Expected a version like 2.0.1, not '${version}'" >&2
    exit 1
fi
if ! [[ "${buildnumber}" =~ ^[1-9][0-9]{0,4}$ ]] || test "${buildnumber}" -gt 65535 ; then
    echo "Windows only allows build numbers from 1 to 65535, not '${buildnumber}'" >&2
    exit 1
fi

echo "${version%.*}.${buildnumber}.0"
