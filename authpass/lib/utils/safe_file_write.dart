import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/uuid_util.dart';
import 'package:clock/clock.dart';
import 'package:file/file.dart';
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';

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
/// So the bytes go to a dot-prefixed temporary file next to [target], are
/// flushed, and that file is renamed over [target], which swaps the contents
/// in one step. A symbolic link is followed, so the link itself survives; one
/// that cannot be resolved (it points at nothing) is written through, in
/// place. On Linux and macOS the existing file is copied to the temporary
/// file first, which carries its permission bits over: a `0600` database must
/// not come back `0644`. That costs a second write of the old contents per
/// save.
///
/// Only two failures fall back to writing [target] in place, as before: the
/// directory refusing the temporary file ([isTempFileRefused] — a sandboxed
/// macOS app holds a security-scoped bookmark for the file, not its directory),
/// and the rename failing for a reason other than space or the device — a
/// Windows target held open by another process, or a temporary file removed
/// underneath the save. Those in-place writes truncate first and are not
/// protected. Anything else — above all a full disk or an I/O error, whether
/// it shows while copying, while writing or while renaming
/// ([isOutOfSpaceOrIoError]) — is rethrown with [target] untouched, because
/// writing in place would truncate it and could then fail the same way.
///
/// A process killed mid-save leaves its temporary file behind; after a
/// successful save, the ones older than [staleTempAge] are removed, so they
/// cannot pile up in what Android backs up.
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
    '${_tempPrefix(destination)}${UuidUtil.createUuid()}$_tempSuffix', // NON-NLS
  );

  try {
    await _createTemp(destination, temp);
  } on FileSystemException catch (e, stackTrace) {
    await _deleteQuietly(temp);
    if (!isTempFileRefused(e)) {
      rethrow;
    }
    _logger.warning(
      'Cannot create a temporary file next to ${destination.path}, '
      'writing it in place.',
      e,
      stackTrace,
    );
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
    if (isOutOfSpaceOrIoError(e)) {
      // A copy-on-write file system can run out of space even for a rename.
      // The volume has just said it cannot take a change, so this is no
      // moment to truncate the target: nothing says the write that follows
      // would go through.
      await _deleteQuietly(temp);
      rethrow;
    }
    _logger.warning(
      'Cannot rename the temporary file over ${destination.path}, '
      'writing it in place.',
      e,
      stackTrace,
    );
    await _deleteQuietly(temp);
    await destination.writeAsBytes(bytes, flush: true);
    return;
  }

  await _removeStaleTemps(destination);
}

/// How old a leftover temporary file must be before a later save removes it;
/// long enough that it cannot belong to a save still in progress.
@visibleForTesting
const staleTempAge = Duration(minutes: 10);

/// Whether [e] says the directory refuses the temporary file — as opposed to
/// the disk being full or the write failing, where writing in place would
/// destroy the target.
///
/// That is a denied permission, or the temporary name being too long: it is
/// 42 bytes longer than the target's, so a target close to the file system's
/// limit (255 bytes, 143 on eCryptfs) has no room for it and can only be
/// written in place.
@visibleForTesting
bool isTempFileRefused(FileSystemException e) {
  final code = e.osError?.errorCode;
  if (code == null) {
    return false;
  }
  if (AuthPassPlatform.isWindows) {
    // ERROR_ACCESS_DENIED, ERROR_WRITE_PROTECT, ERROR_FILENAME_EXCED_RANGE
    return code == 5 || code == 19 || code == 206;
  }
  // EPERM (what the macOS sandbox reports), EACCES, EROFS — the same numbers
  // on Linux, Android, macOS and iOS.
  if (code == 1 || code == 13 || code == 30) {
    return true;
  }
  // ENAMETOOLONG is the one that differs.
  return code == (AuthPassPlatform.isMacOS || AuthPassPlatform.isIOS ? 63 : 36);
}

/// Whether [e] says the disk is full, the quota is used up or the device
/// failed: the failures after which writing [writeFileSafely]'s target in
/// place would truncate it with no reason to expect the write to succeed.
///
/// On Windows only the space and quota codes are listed; a device error there
/// (`ERROR_IO_DEVICE`) still falls back in place.
@visibleForTesting
bool isOutOfSpaceOrIoError(FileSystemException e) {
  final code = e.osError?.errorCode;
  if (code == null) {
    return false;
  }
  if (AuthPassPlatform.isWindows) {
    // ERROR_HANDLE_DISK_FULL, ERROR_DISK_FULL, ERROR_DISK_QUOTA_EXCEEDED
    return code == 39 || code == 112 || code == 1295;
  }
  // ENOSPC and EIO are the same numbers on Linux, Android, macOS and iOS.
  if (code == 28 || code == 5) {
    return true;
  }
  // EDQUOT differs.
  return code ==
      (AuthPassPlatform.isMacOS || AuthPassPlatform.isIOS ? 69 : 122);
}

const _tempSuffix = '.tmp'; // NON-NLS

String _tempPrefix(File destination) => '.${destination.basename}.'; // NON-NLS

final _uuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', // NON-NLS
);

bool get _copyPreservesPermissions =>
    AuthPassPlatform.isLinux || AuthPassPlatform.isMacOS;

Future<void> _createTemp(File destination, File temp) async {
  if (_copyPreservesPermissions && destination.existsSync()) {
    await destination.copy(temp.path);
  } else {
    // package:file ignores `exclusive`; the uuid in the name is what keeps it
    // from colliding with another save.
    await temp.create();
  }
}

Future<void> _removeStaleTemps(File destination) async {
  final prefix = _tempPrefix(destination);
  final cutoff = clock.now().subtract(staleTempAge);
  try {
    await for (final entity in destination.parent.list(followLinks: false)) {
      final name = entity.basename;
      if (entity is! File ||
          !name.startsWith(prefix) ||
          !name.endsWith(_tempSuffix)) {
        continue;
      }
      final id = name.substring(
        prefix.length,
        name.length - _tempSuffix.length,
      );
      if (!_uuidPattern.hasMatch(id)) {
        continue;
      }
      // Both times: the copy that creates a temporary file on macOS gives it
      // the modification time of the old database, so a save that has only
      // just started would look stale by that alone.
      final stat = entity.statSync();
      if (stat.modified.isAfter(cutoff) || stat.changed.isAfter(cutoff)) {
        continue;
      }
      _logger.fine('Removing stale temporary file ${entity.path}');
      await _deleteQuietly(entity);
    }
  } on FileSystemException catch (e, stackTrace) {
    _logger.warning(
      'Unable to look for stale temporary files next to ${destination.path}',
      e,
      stackTrace,
    );
  }
}

/// The file [target] really is, or `null` if it is a link that cannot be
/// resolved, which is what one that points at nothing looks like.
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
