import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/uuid_util.dart';
import 'package:file/file.dart';
import 'package:logging/logging.dart';

final _logger = Logger('safe_file_write');

/// Replaces the contents of [target] with [bytes] without ever leaving it
/// empty or half written.
///
/// `File.writeAsBytes` truncates the file before it writes. A process killed
/// in between — Android routinely kills an app in the background — or a write
/// that runs out of space leaves the target empty. A user lost a 9 MB internal
/// database that way; it then failed to open with
/// `RangeError: Value not in range: 4`, because not even the 4-byte kdbx
/// signature was left.
///
/// So the bytes go to a hidden temporary file next to [target], are flushed,
/// and that file is renamed over [target], which swaps the contents in one
/// step. A symbolic link is followed, so the link itself survives. On Linux
/// and macOS the existing file is copied to the temporary file first, which
/// carries its permission bits over: a `0600` database must not come back
/// `0644`.
///
/// If no temporary file can be created next to [target] — a sandboxed macOS
/// app holds a security-scoped bookmark for the file, not its directory — or
/// the rename fails, this falls back to writing [target] in place, as before.
/// A failure while writing the temporary file is not one of those: it most
/// likely means the disk is full, and writing in place would destroy the
/// target, so it is rethrown with [target] untouched.
Future<void> writeFileSafely(File target, List<int> bytes) async {
  final destination = await _followLinks(target);
  if (destination == null) {
    // A dangling link. Renaming over it would replace the link with a regular
    // file; writing through it creates the file it points at, and there are
    // no old contents to lose.
    await target.writeAsBytes(bytes, flush: true);
    return;
  }
  final temp = destination.parent.childFile(
    '.${destination.basename}.${UuidUtil.createUuid()}.tmp', // NON-NLS
  );

  try {
    await _createTemp(destination, temp);
  } on FileSystemException catch (e, stackTrace) {
    _logger.warning(
      'Cannot create a temporary file next to ${destination.path}, '
      'writing it in place.',
      e,
      stackTrace,
    );
    await _deleteQuietly(temp);
    await destination.writeAsBytes(bytes, flush: true);
    return;
  }

  try {
    await temp.writeAsBytes(bytes, flush: true);
  } catch (_) {
    await _deleteQuietly(temp);
    rethrow;
  }

  try {
    await temp.rename(destination.path);
  } on FileSystemException catch (e, stackTrace) {
    _logger.warning(
      'Cannot rename the temporary file over ${destination.path}, '
      'writing it in place.',
      e,
      stackTrace,
    );
    await _deleteQuietly(temp);
    await destination.writeAsBytes(bytes, flush: true);
  }
}

bool get _copyPreservesPermissions =>
    AuthPassPlatform.isLinux || AuthPassPlatform.isMacOS;

Future<void> _createTemp(File destination, File temp) async {
  if (_copyPreservesPermissions && destination.existsSync()) {
    await destination.copy(temp.path);
  } else {
    await temp.create(exclusive: true);
  }
}

/// The file [target] really is, or `null` if it is a link that points at
/// nothing.
Future<File?> _followLinks(File target) async {
  final fs = target.fileSystem;
  if (!await fs.isLink(target.path)) {
    return target;
  }
  try {
    return fs.file(await target.resolveSymbolicLinks());
  } on FileSystemException catch (e, stackTrace) {
    _logger.fine('Unable to resolve link ${target.path}', e, stackTrace);
    return null;
  }
}

Future<void> _deleteQuietly(File file) async {
  try {
    if (file.existsSync()) {
      await file.delete();
    }
  } on FileSystemException catch (e, stackTrace) {
    _logger.warning('Unable to delete ${file.path}', e, stackTrace);
  }
}
