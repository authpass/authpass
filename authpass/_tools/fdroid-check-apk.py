#!/usr/bin/env python3
"""Fails if an apk has something F-Droid or our users would object to.

Looks for closed libraries of Google, by the names of all classes. R8 renames
most of them, so this also needs its mapping, which has the original names:

    fdroid-check-apk.py app-fdroid-release.apk mapping.txt
"""
import re
import struct
import sys
import zipfile

CLOSED = re.compile(
    r"^com[./]("
    r"google[./]("
    r"android[./](gms|play|datatransport|libraries|odml|finsky|vending)|"
    r"mlkit|firebase|ads|analytics|tagmanager)|"
    r"android[./](billingclient|installreferrer|vending)|"
    r"huawei[./](hms|agconnect))[./]"
)
# AuthPass records no sound. A plugin could still ask for it.
FORBIDDEN_PERMISSIONS = ["android.permission.RECORD_AUDIO"]


def dex_types(data):
    """The names of all types a dex file mentions."""
    assert data[:4] == b"dex\n", "not a dex file"
    string_ids = struct.unpack_from("<I", data, 0x3C)[0]
    count, type_ids = struct.unpack_from("<II", data, 0x40)
    for index in struct.unpack_from(f"<{count}I", data, type_ids):
        start = struct.unpack_from("<I", data, string_ids + 4 * index)[0]
        # The length comes first, with 7 bits in each byte.
        while data[start] & 0x80:
            start += 1
        start += 1
        name = data[start:data.index(b"\0", start)].decode("utf-8", "replace")
        yield name.lstrip("[").removeprefix("L").removesuffix(";")


def mapped_classes(lines):
    """The original names of all classes in the mapping of R8."""
    for line in lines:
        if not line.startswith((" ", "#")) and " -> " in line:
            yield line.split(" -> ")[0]


def main(apk, mapping):
    with zipfile.ZipFile(apk) as archive:
        dex = [name for name in archive.namelist() if re.fullmatch(r"classes\d*\.dex", name)]
        types = {name for file in dex for name in dex_types(archive.read(file))}
        manifest = archive.read("AndroidManifest.xml")
    with open(mapping, encoding="utf-8") as lines:
        originals = set(mapped_classes(lines))
    # Without these, the check would have looked at nothing.
    assert "design/codeux/authpass/MainActivity" in types, "the apk has no AuthPass"
    assert "design.codeux.authpass.MainActivity" in originals, "not the mapping of AuthPass"

    problems = sorted(name for name in types | originals if CLOSED.match(name))
    problems += [
        permission for permission in FORBIDDEN_PERMISSIONS
        # The strings of a binary manifest are in UTF-8 or UTF-16.
        if permission.encode() in manifest or permission.encode("utf-16-le") in manifest
    ]
    print(f"Checked {len(types)} types and {len(originals)} original names.")
    for problem in problems:
        print("Not allowed:", problem)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
