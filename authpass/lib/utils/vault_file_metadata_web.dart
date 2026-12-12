// SPDX-License-Identifier: GPL-3.0-or-later

Future<int> nativeVaultPathKind(String path) => throw UnsupportedError(
  'Native filesystem unavailable', // NON-NLS
);

Future<void> nativeVaultCopyMode(String original, String staged) =>
    throw UnsupportedError('Native filesystem unavailable'); // NON-NLS

Future<bool> nativeVaultMetadataMatches(String original, String staged) =>
    throw UnsupportedError('Native filesystem unavailable'); // NON-NLS
