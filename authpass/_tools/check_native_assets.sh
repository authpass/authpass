#!/usr/bin/env bash

# Fails when a native library built by a build hook (hook/build.dart, here
# and in dependencies) is not in the folder a desktop release packages.
#
# Flutter puts what the hooks build into build/native_assets/<os>/, and only
# the install block of linux/ or windows/CMakeLists.txt copies it next to the
# executable. Those files are from the project template and do not update with
# Flutter: until #503 they predated the block, and Linux build 2291 shipped
# without libauthpass_vault_metadata.so, libcnativeapi.so and libfpw_fd.so —
# unable to save a local vault, and no step of the release noticed.
#
# Usage: _tools/check_native_assets.sh linux|windows
# Run from authpass/, after `flutter build <os> --release`.

set -eu

os="${1:-}"

case "${os}" in
    linux)
        package_dir=build/linux/x64/release/bundle/lib
        own_library=libauthpass_vault_metadata.so
        ;;
    windows)
        package_dir=build/windows/x64/runner/Release
        own_library=authpass_vault_metadata.dll
        ;;
    *)
        echo "usage: $0 linux|windows" >&2
        exit 2
        ;;
esac

native_assets_dir="build/native_assets/${os}"

# Named explicitly, so that an empty or moved native_assets folder cannot pass
# by leaving nothing to compare.
expected=("${own_library}")
if test -d "${native_assets_dir}" ; then
    for f in "${native_assets_dir}"/* ; do
        test -e "${f}" || continue # an empty folder leaves the glob unexpanded
        name="${f##*/}"
        test "${name}" = "${own_library}" || expected+=("${name}")
    done
else
    echo "warning: ${native_assets_dir} does not exist" >&2
fi

missing=()
for name in "${expected[@]}" ; do
    if test -e "${package_dir}/${name}" ; then
        echo "native asset packaged: ${package_dir}/${name}"
    else
        missing+=("${name}")
    fi
done

if test ${#missing[@]} -gt 0 ; then
    for name in "${missing[@]}" ; do
        echo "ERROR: native library ${name} is missing from ${package_dir}" >&2
    done
    echo "The ${os} release would ship without it. Check that the install block" \
        "in ${os}/CMakeLists.txt still copies ${native_assets_dir}/" \
        "(see Flutter's app template)." >&2
    exit 1
fi
