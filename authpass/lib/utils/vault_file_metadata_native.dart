// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:ffi';
import 'dart:isolate';

import 'package:authpass/utils/platform.dart';
import 'package:ffi/ffi.dart';
import 'package:file/file.dart';

Future<int> nativeVaultPathKind(String path) async => _checkResult(
  await Isolate.run(
    () => using((arena) {
      return _nativeVaultPathKind(_nativePath(path, arena));
    }),
  ),
  path,
);

Future<bool> nativeVaultMetadataMatches(String original, String staged) async =>
    _checkResult(
      await Isolate.run(
        () => using((arena) {
          return _nativeVaultMetadataMatches(
            _nativePath(original, arena),
            _nativePath(staged, arena),
          );
        }),
      ),
      original,
    ) ==
    1;

/// Gives [staged] the permission bits of [original]. Not available on Windows.
Future<void> nativeVaultCopyMode(String original, String staged) async =>
    _checkResult(
      await Isolate.run(
        () => using((arena) {
          return _nativeVaultCopyMode(
            _nativePath(original, arena),
            _nativePath(staged, arena),
          );
        }),
      ),
      original,
    );

int _checkResult(int result, String path) {
  if (result < 0) {
    throw FileSystemException(
      'Could not inspect local vault metadata', // NON-NLS
      path,
      OSError('Filesystem metadata query failed', -result), // NON-NLS
    );
  }
  return result;
}

Pointer<Void> _nativePath(String path, Arena arena) {
  if (!AuthPassPlatform.isWindows) {
    return path.toNativeUtf8(allocator: arena).cast();
  }
  // The caller supplies an absolute, normalized Windows path.
  const extendedPrefix = r'\\?\'; // NON-NLS
  const devicePrefix = r'\\.\'; // NON-NLS
  const uncPrefix = r'\\'; // NON-NLS
  const extendedUncPrefix = r'\\?\UNC\'; // NON-NLS
  if (path.startsWith(extendedPrefix) || path.startsWith(devicePrefix)) {
    return path.toNativeUtf16(allocator: arena).cast();
  }
  final extended = path.startsWith(uncPrefix)
      ? extendedUncPrefix + path.substring(uncPrefix.length)
      : extendedPrefix + path;
  return extended.toNativeUtf16(allocator: arena).cast();
}

@Native<Int32 Function(Pointer<Void>)>(
  symbol: 'authpass_vault_path_kind', // NON-NLS
)
external int _nativeVaultPathKind(Pointer<Void> path);

@Native<Int32 Function(Pointer<Void>, Pointer<Void>)>(
  symbol: 'authpass_vault_copy_mode', // NON-NLS
)
external int _nativeVaultCopyMode(
  Pointer<Void> original,
  Pointer<Void> staged,
);

@Native<Int32 Function(Pointer<Void>, Pointer<Void>)>(
  symbol: 'authpass_vault_metadata_matches', // NON-NLS
)
external int _nativeVaultMetadataMatches(
  Pointer<Void> original,
  Pointer<Void> staged,
);
