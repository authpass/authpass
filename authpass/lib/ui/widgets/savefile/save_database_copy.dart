import 'dart:io' as io;
import 'dart:typed_data';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/utils/platform.dart';
import 'package:clock/clock.dart';
import 'package:file_picker_writable/file_picker_writable.dart';
import 'package:file_selector/file_selector.dart';
import 'package:intl/intl.dart';
import 'package:kdbx/kdbx.dart' show ByteUtils;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';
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

/// Saves a copy of [vault] with the date in its name, and says how that went.
Future<SaveCopyResult> saveVaultCopy(
  BuildContext context,
  KdbxOpenedFile vault,
) async {
  final loc = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final kdbxBloc = context.read<KdbxBloc>();
  SaveCopyResult result;
  try {
    result = await saveDatabaseCopy(
      source: vault.fileSource,
      bytes: await kdbxBloc.copyToBytes(vault.kdbxFile),
      confirmButtonText: loc.vaultCopy,
      suffix: DateFormat('yyyy-MM-dd').format(clock.now()), // NON-NLS
    );
  } catch (error, stackTrace) {
    // Without details, which can have the path.
    _logger.severe(
      'Unable to make a copy. ${error.runtimeType}',
      null,
      stackTrace,
    );
    result = SaveCopyResult.failed;
  }
  if (result == SaveCopyResult.saved) {
    await kdbxBloc.appDataBloc.updateSetup(
      vault.fileSource.uuid,
      (b) => b.copySavedAt = clock.now().toUtc(),
    );
  }
  final message = switch (result) {
    SaveCopyResult.saved => loc.vaultCopySaved,
    SaveCopyResult.failed => loc.vaultCopyFailed,
    SaveCopyResult.sameFile => loc.vaultCopySame,
    SaveCopyResult.canceled => null,
  };
  if (message != null) {
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }
  return result;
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
