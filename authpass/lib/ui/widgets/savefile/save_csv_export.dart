import 'dart:io' as io;

import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/ui/widgets/savefile/save_database_copy.dart';
import 'package:authpass/utils/path_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:clock/clock.dart';
import 'package:file_picker_writable/file_picker_writable.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as path;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('save_csv_export');

/// Asks where to save a file which is not encrypted, and writes it there. The
/// name is the one the user chose, as far as AuthPass knows it.
abstract final class CsvExportFile {
  /// Whether the system wants to have a file before it asks for the place.
  @visibleForTesting
  static bool usesFilePicker =
      AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid;

  static Future<({SaveCopyResult result, String name})> save({
    required KdbxBloc kdbxBloc,
    required FileSource source,
    required Uint8List bytes,
    required String confirmButtonText,
  }) async {
    final vault = path.basenameWithoutExtension(source.displayPath);
    final date = DateFormat('yyyy-MM-dd').format(clock.now()); // NON-NLS
    final name = nonNls('$vault ($date).csv');
    try {
      if (usesFilePicker) {
        final info = await _createWithFilePicker(name, bytes);
        if (info == null) {
          return (result: SaveCopyResult.canceled, name: name);
        }
        if (AuthPassPlatform.isAndroid) {
          await kdbxBloc.forgetAndroidDocument(info.identifier);
        }
        return (result: SaveCopyResult.saved, name: info.fileName ?? name);
      }
      final location = await getSaveLocation(
        suggestedName: name,
        confirmButtonText: confirmButtonText,
      );
      if (location == null) {
        return (result: SaveCopyResult.canceled, name: name);
      }
      if (AuthPassPlatform.isWeb) {
        // The browser downloads it, and does not tell us the result.
        await XFile.fromData(bytes, name: name).saveTo(location.path);
        return (result: SaveCopyResult.saved, name: name);
      }
      return (
        result: await writeDatabaseCopy(
          io.File(location.path),
          source,
          bytes,
        ),
        name: path.basename(location.path),
      );
    } catch (error) {
      // Without details, which can have the place and the name of the file.
      _logger.severe('Unable to save an export. ${error.runtimeType}');
      return (result: SaveCopyResult.failed, name: name);
    }
  }

  static Future<FileInfo?> _createWithFilePicker(
    String name,
    Uint8List bytes,
  ) async {
    await deleteTemporaryFiles();
    try {
      final directory = await _temporaryDirectory();
      await directory.create(recursive: true);
      final file = io.File(path.join(directory.path, name));
      await file.writeAsBytes(bytes, flush: true);
      // The other method makes a temporary file of its own. If AuthPass is
      // ended while the file picker is open, nobody would find that again.
      // ignore: deprecated_member_use
      return await FilePickerWritable().openFilePickerForCreate(file);
    } finally {
      await deleteTemporaryFiles();
    }
  }

  static Future<io.Directory> _temporaryDirectory() async {
    final parent = await PathUtils().getTemporaryDirectory();
    return io.Directory(path.join(parent.path, nonNls('csv_export')));
  }

  /// Also called when AuthPass starts, because it can have been ended while the
  /// file picker was open.
  static Future<void> deleteTemporaryFiles() async {
    if (!usesFilePicker) {
      return;
    }
    try {
      final directory = await _temporaryDirectory();
      if (directory.existsSync()) {
        await directory.delete(recursive: true);
      }
    } catch (error) {
      _logger.severe('Unable to delete an export. ${error.runtimeType}');
    }
  }
}
