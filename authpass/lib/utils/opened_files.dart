import 'dart:async';
import 'dart:typed_data';

import 'package:authpass/utils/mail_content.dart';
import 'package:clock/clock.dart';
import 'package:file/file.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as path;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('opened_files');

/// Makes a [name] from a vault or a mail safe to use for a new file. Whoever
/// made that vault or sent that mail could have put a folder there, or
/// characters which make one kind of file look like another.
@NonNls
String safeFileName(String name) {
  final safe = path.windows
      .basename(path.posix.basename(withoutDirections(name)))
      .replaceAll(_notInFileNames, '_');
  return _noFileName.hasMatch(safe) ? 'attachment' : safe;
}

/// Windows allows none of these. A colon would even lead to another file.
final _notInFileNames = RegExp(r'[\x00-\x1f<>:"/\\|?*]'); // NON-NLS
final _noFileName = RegExp(r'^[.\s]*$'); // NON-NLS

/// Files AuthPass hands to another program, for example an attachment. They
/// are not encrypted. Nobody says when the other program is done with a file,
/// so each one is deleted [keepFor] after its last change, or when AuthPass
/// starts after that.
class OpenedFiles {
  OpenedFiles({required this.directory, this.alsoClean});

  static const keepFor = Duration(hours: 1);

  /// Only AuthPass may use this one, and no other user of the computer.
  final Future<Directory> Function() directory;

  /// Another folder with such files, which AuthPass doesn't write itself.
  final Future<Directory?> Function()? alsoClean;

  Timer? _timer;

  /// Each file gets a folder of its own, so that it can keep its name.
  Future<File> write(
    Uint8List bytes, {
    required String dirPrefix,
    required String fileName,
  }) async {
    final parent = await (await directory()).create(recursive: true);
    final folder = await parent.createTemp(dirPrefix);
    final file = folder.childFile(safeFileName(fileName));
    // A timer which is already running comes back for this file too. Starting
    // over would keep the older ones for longer.
    if (_timer?.isActive != true) {
      _cleanAfter(keepFor);
    }
    await file.writeAsBytes(bytes);
    return file;
  }

  /// Deletes what nobody changed for [keepFor], and comes back for the rest.
  Future<void> deleteOld() async {
    Duration? next;
    try {
      for (final parent in [await directory(), await alsoClean?.call()]) {
        if (parent == null || !parent.existsSync()) {
          continue;
        }
        await for (final entity in parent.list(followLinks: false)) {
          final wait = await _deleteIfOld(entity);
          if (wait != null && (next == null || wait < next)) {
            next = wait;
          }
        }
      }
    } catch (error) {
      // Without details, which can have the name of a file.
      _logger.severe('Unable to look for opened files. ${error.runtimeType}');
      next ??= keepFor;
    }
    if (next != null) {
      _cleanAfter(next);
    }
  }

  /// Returns how long to wait if [entity] is still there.
  Future<Duration?> _deleteIfOld(FileSystemEntity entity) async {
    try {
      final age = await _unchangedFor(entity);
      if (age < keepFor) {
        return keepFor - age;
      }
      await entity.delete(recursive: true);
      return null;
    } catch (error) {
      // On Windows, the other program can still have it open.
      _logger.warning('Unable to delete a file. ${error.runtimeType}');
      return keepFor;
    }
  }

  /// How long ago [entity] or something in it was last changed. Somebody can
  /// still be editing a file, and saving it doesn't always change its folder.
  Future<Duration> _unchangedFor(FileSystemEntity entity) async {
    final now = clock.now();
    // The clock may have been changed since then.
    var age = now.difference(entity.statSync().modified).abs();
    if (entity is Directory) {
      await for (final child in entity.list(
        recursive: true,
        followLinks: false,
      )) {
        final childAge = now.difference(child.statSync().modified).abs();
        if (childAge < age) {
          age = childAge;
        }
      }
    }
    return age;
  }

  void _cleanAfter(Duration wait) {
    _timer?.cancel();
    _timer = Timer(wait, deleteOld);
  }
}
