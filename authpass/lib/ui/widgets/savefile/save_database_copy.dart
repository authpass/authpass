import 'dart:io' as io;
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/utils/platform.dart';
import 'package:file_picker_writable/file_picker_writable.dart';
import 'package:file_selector/file_selector.dart';
import 'package:kdbx/kdbx.dart' show ByteUtils;
import 'package:logging/logging.dart';
import 'package:path/path.dart' as path;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('save_database_copy');

enum SaveCopyResult {
  saved,
  canceled,
  failed,

  /// The user chose the file the copy was made of.
  sameFile,
}

/// Lets the user choose where to save [bytes], a copy of the file at [source].
///
/// Unlike "Save In", AuthPass goes on using [source] and does not remember the
/// copy.
Future<SaveCopyResult> saveDatabaseCopy({
  required FileSource source,
  required Uint8List bytes,
  required String confirmButtonText,
  @NonNls String suffix = 'KDBX 3',
}) async {
  final name = path.basenameWithoutExtension(source.displayPath);
  // Not the name of the original, so nobody replaces it by accident.
  final fileName = nonNls('$name ($suffix).kdbx');
  try {
    if (AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid) {
      final info = await FilePickerWritable().openFileForCreate(
        fileName: fileName,
        writer: (file) async {
          await file.writeAsBytes(bytes, flush: true);
        },
      );
      if (info == null) {
        return SaveCopyResult.canceled;
      }
      return source is FileSourceLocal && source.filePickerInfo?.uri == info.uri
          ? SaveCopyResult.sameFile
          : SaveCopyResult.saved;
    }
    final location = await getSaveLocation(
      suggestedName: fileName,
      confirmButtonText: confirmButtonText,
    );
    if (location == null) {
      return SaveCopyResult.canceled;
    }
    if (AuthPassPlatform.isWeb) {
      // The browser downloads it, and does not tell us the result.
      await XFile.fromData(bytes, name: fileName).saveTo(location.path);
      return SaveCopyResult.saved;
    }
    return await writeDatabaseCopy(io.File(location.path), source, bytes);
  } catch (error, stackTrace) {
    _logger.severe('Unable to save a copy.', error, stackTrace);
    return SaveCopyResult.failed;
  }
}

/// Writes [bytes] and reads them again, because the original is about to be
/// replaced.
Future<SaveCopyResult> writeDatabaseCopy(
  io.File target,
  FileSource source,
  Uint8List bytes,
) async {
  if (source is FileSourceLocal &&
      target.existsSync() &&
      source.file.existsSync() &&
      io.FileSystemEntity.identicalSync(
        target.resolveSymbolicLinksSync(),
        source.file.resolveSymbolicLinksSync(),
      )) {
    return SaveCopyResult.sameFile;
  }
  await target.writeAsBytes(bytes, flush: true);
  return ByteUtils.eq(await target.readAsBytes(), bytes)
      ? SaveCopyResult.saved
      : SaveCopyResult.failed;
}
