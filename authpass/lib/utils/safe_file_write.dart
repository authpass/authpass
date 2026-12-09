import 'package:authpass/utils/platform.dart';
import 'package:file/file.dart';
import 'package:logging/logging.dart';

final _logger = Logger('safe_file_write'); // NON-NLS

/// Stages and flushes [bytes] on the destination volume before replacing [file].
///
/// Follows symbolic links. A dangling link is written through to create its
/// target. An in-place write also preserves compatibility when permissions or
/// filesystem restrictions prevent staging or replacement. These writes can
/// still be interrupted. Staged data write failures propagate to the caller.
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

  // A local path may be on a network mount. Keep the metadata I/O async.
  // ignore: avoid_slow_async_io
  final original = await destination.stat();
  if (original.type == FileSystemEntityType.file) {
    // A writable parent alone must not make a read-only vault writable.
    // Opening in append mode checks access without truncating the vault.
    final handle = await destination.open(mode: FileMode.append);
    await handle.close();
  }

  if (await _stageAndReplace(destination, original, bytes)) {
    return;
  }

  _logger.warning(
    'Could not replace the vault atomically. Writing in place.', // NON-NLS
  );
  await destination.writeAsBytes(bytes, flush: true);
}

Future<bool> _stageAndReplace(
  File destination,
  FileStat original,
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
      if (original.type == FileSystemEntityType.file) {
        await destination.copy(staged.path);
        // The staging directory is on the same volume as the vault.
        // ignore: avoid_slow_async_io
        final copied = await staged.stat();
        if (copied.type != FileSystemEntityType.file) {
          throw FileSystemException(
            'Cannot read staged vault mode', // NON-NLS
            staged.path,
          );
        }
        // A filesystem or the process umask can change the copied mode.
        if (copied.mode != original.mode) {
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
