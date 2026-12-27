#!/usr/bin/env bash

# Installs a newer clang on Ubuntu 22.04, from the packages of LLVM. zxing-cpp
# (in flutter_zxing) needs 16 or later, and Ubuntu has 15 at most.
#
# Don't build on a newer Ubuntu instead: AuthPass would no longer start on older
# distributions. A newer compiler alone doesn't change what it needs there.

set -euo pipefail

version=18
fingerprint=6084F3CF814B57C1CF12EFD515CF4D18AF4F7421
key=/usr/share/keyrings/llvm.gpg

download="$(mktemp)"
curl -fsSL -o "${download}" https://apt.llvm.org/llvm-snapshot.gpg.key
found="$(gpg --show-keys --with-colons "${download}" | awk -F: '/^pub/ {pub = 1} /^fpr/ && pub {print $10; pub = 0}')"
if test "${found}" != "${fingerprint}" ; then
    echo "Unexpected key of apt.llvm.org: ${found}" >&2
    exit 1
fi
gpg --dearmor < "${download}" | sudo tee "${key}" > /dev/null
rm "${download}"

echo "deb [signed-by=${key}] https://apt.llvm.org/jammy/ llvm-toolchain-jammy-${version} main" |
    sudo tee /etc/apt/sources.list.d/llvm.list
sudo apt-get update
sudo apt-get install -y "clang-${version}"

# Flutter takes the first clang++ it finds.
bin="/usr/lib/llvm-${version}/bin"
"${bin}/clang++" --version
if test -n "${GITHUB_PATH:-}" ; then
    echo "${bin}" >> "${GITHUB_PATH}"
else
    echo "Put ${bin} first in your PATH before building."
fi
