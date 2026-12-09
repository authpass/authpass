import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/vault_file_metadata_web.dart'
    if (dart.library.ffi) 'package:authpass/utils/vault_file_metadata_native.dart';
import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:logging/logging.dart';

final _logger = Logger('safe_file_write'); // NON-NLS

/// Stages and flushes [bytes] on the destination volume before replacing [file].
///
/// Follows symbolic links. A dangling link is written through to create its
/// target. Hard-linked files and files whose permissions cannot be preserved
/// keep their identity through an in-place write. An in-place write also
/// preserves compatibility when filesystem restrictions prevent replacement.
/// These writes can still be interrupted. Staged data write failures propagate.
Future<void> writeFileSafely(File file, List<int> bytes) async {
  var destination = file;
  if (await file.fileSystem.isLink(file.path)) {
    try {
      destination = file.fileSystem.file(await file.resolveSymbolicLinks());
    } on FileSystemException catch (error) {
      final code = error.osError?.errorCode;
      // ENOENT on POSIX, ERROR_FILE_NOT_FOUND or ERROR_PATH_NOT_FOUND on Windows.
      if (code != 2 && !(AuthPassPlatform.isWindows && code == 3)) {
        rethrow;
      }
      await file.writeAsBytes(bytes, flush: true);
      return;
    }
  }

  final original = await _pathKind(destination);
  if (original == _PathKind.unsupported) {
    throw FileSystemException(
      'Vault destination must be a regular file', // NON-NLS
      destination.path,
    );
  }
  if (original == _PathKind.regular) {
    // A writable parent alone must not make a read-only vault writable.
    // Opening in append mode checks access without truncating the vault.
    final handle = await destination.open(mode: FileMode.append);
    await handle.close();
  }

  if (original != _PathKind.keepIdentity &&
      await _stageAndReplace(destination, original, bytes)) {
    return;
  }

  final current = await _pathKind(destination);
  if (current == _PathKind.unsupported ||
      (original == _PathKind.missing) != (current == _PathKind.missing)) {
    throw _destinationChanged(destination);
  }
  _logger.warning(
    'Could not replace the vault atomically. Writing in place.', // NON-NLS
  );
  await destination.writeAsBytes(bytes, flush: true);
}

Future<bool> _stageAndReplace(
  File destination,
  _PathKind original,
  List<int> bytes,
) async {
  Directory? stagingDirectory;
  try {
    late final File staged;
    try {
      // A unique directory keeps concurrent saves isolated. Its short name
      // also works when the vault's own name is near the component limit.
      stagingDirectory = await destination.parent.createTemp(
        '.authpass-save-', // NON-NLS
      );
      staged = stagingDirectory.childFile('vault.tmp'); // NON-NLS
      if (original == _PathKind.regular) {
        await destination.copy(staged.path);
        if (!await _metadataMatches(destination, staged)) {
          return false;
        }
      }
    } on FileSystemException catch (error) {
      if (_replacementRefused(error)) {
        return false;
      }
      rethrow;
    }

    await staged.writeAsBytes(bytes, flush: true);
    try {
      if (original == _PathKind.regular) {
        // Writing may clear permission bits or security attributes on the copy.
        if (!await _metadataMatches(destination, staged)) {
          return false;
        }
      } else if (await _pathKind(destination) != _PathKind.missing) {
        throw _destinationChanged(destination);
      }
      await staged.rename(destination.path);
      return true;
    } on FileSystemException catch (error) {
      if (_replacementRefused(error)) {
        return false;
      }
      rethrow;
    }
  } finally {
    if (stagingDirectory != null) {
      try {
        await stagingDirectory.delete(recursive: true);
      } on FileSystemException catch (error, stackTrace) {
        _logger.warning(
          'Could not remove the vault staging directory.', // NON-NLS
          error,
          stackTrace,
        );
      }
    }
  }
}

enum _PathKind { missing, regular, keepIdentity, unsupported }

Future<_PathKind> _pathKind(File file) async {
  if (file.fileSystem is LocalFileSystem) {
    return _PathKind.values[await nativeVaultPathKind(_metadataPath(file))];
  }
  // Virtual file systems expose all their modeled metadata through FileStat.
  // ignore: avoid_slow_async_io
  final stat = await file.stat();
  return switch (stat.type) {
    FileSystemEntityType.file => _PathKind.regular,
    FileSystemEntityType.notFound => _PathKind.missing,
    _ => _PathKind.unsupported,
  };
}

Future<bool> _metadataMatches(File original, File staged) async {
  if (original.fileSystem is LocalFileSystem) {
    return nativeVaultMetadataMatches(
      _metadataPath(original),
      _metadataPath(staged),
    );
  }
  // ignore: avoid_slow_async_io
  final copyStat = await staged.stat();
  if (copyStat.type != FileSystemEntityType.file) {
    throw _destinationChanged(staged);
  }
  // ignore: avoid_slow_async_io
  final originalStat = await original.stat();
  return originalStat.type == FileSystemEntityType.file &&
      originalStat.mode == copyStat.mode;
}

String _metadataPath(File file) => AuthPassPlatform.isWindows
    ? file.fileSystem.path.normalize(file.absolute.path)
    : file.absolute.path;

FileSystemException _destinationChanged(File file) => FileSystemException(
  'Vault destination changed during the save', // NON-NLS
  file.path,
);

bool _replacementRefused(FileSystemException error) {
  final code = error.osError?.errorCode;
  if (AuthPassPlatform.isWindows) {
    // Access denied, sharing/lock violation, unsupported, or path too long.
    return const {5, 32, 33, 50, 206}.contains(code);
  }

  // EPERM, EACCES, EBUSY, EXDEV, EROFS.
  if (const {1, 13, 16, 18, 30}.contains(code)) {
    return true;
  }
  // ENOTSUP and ENAMETOOLONG differ between Darwin and Linux.
  return AuthPassPlatform.isMacOS || AuthPassPlatform.isIOS
      ? const {45, 63}.contains(code)
      : const {95, 36}.contains(code);
}
