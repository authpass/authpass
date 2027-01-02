import 'dart:io' as io;
import 'dart:typed_data';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/file_source_ui.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui.dart';
import 'package:authpass/cloud_storage/storage_place.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/widgets/savefile/download_vault.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/platform.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:logging/logging.dart';
import 'package:macos_secure_bookmarks/macos_secure_bookmarks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

final _logger = Logger('manage_file');

typedef FileSourceChanged = void Function(FileSource newFileSource);
typedef OnSave = void Function(Future<KdbxOpenedFile> saveFuture);

class SaveFileAs extends StatefulWidget {
  const SaveFileAs({
    super.key,
    required this.title,
    required this.file,
    this.icon,
    this.place,
    required this.onSave,
    this.subtitle,
  }) : assert((icon != null && subtitle != null) || place != null);

  final OnSave onSave;
  final KdbxOpenedFile file;
  final String title;
  final String? subtitle;
  final Icon? icon;
  final StoragePlace? place;
  bool get local => place == null;

  @visibleForTesting
  static bool usesFilePicker =
      AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid;

  @override
  _SaveFileAsState createState() => _SaveFileAsState();
}

class _SaveFileAsState extends State<SaveFileAs> with FutureTaskStateMixin {
  /// The file picker only opens once the database is encrypted. Another tap
  /// until then would open a second one after the first.
  bool _savingWithFilePicker = false;

  Future<void> _saveWithFilePicker(KdbxBloc kdbxBloc) async {
    setState(() => _savingWithFilePicker = true);
    final saving = kdbxBloc.saveAsPickedFile(
      widget.file,
      _createWithFilePicker,
    );
    // [onSave] shows errors, but it must not be called after a cancel.
    final canceled = await saving.then(
      (saved) => saved == null,
      onError: (Object _) => false,
    );
    if (mounted) {
      setState(() => _savingWithFilePicker = false);
    }
    if (!canceled) {
      widget.onSave(saving.then((saved) => saved!));
    }
  }

  @override
  Widget build(BuildContext context) {
    final kdbxBloc = context.watch<KdbxBloc>();
    final loc = AppLocalizations.of(context);
    return ListTile(
      enabled: !_savingWithFilePicker,
      leading:
          widget.icon ?? widget.place!.provider.displayIcon.iconData.widget(),
      title: Text(widget.title),
      subtitle: Text(widget.subtitle ?? widget.place!.name(loc)),
      onTap: () async {
        _logger.fine('saving. ${widget.local}');
        if (widget.local && SaveFileAs.usesFilePicker) {
          await _saveWithFilePicker(kdbxBloc);
        } else if (widget.local && AuthPassPlatform.isWeb) {
          widget.onSave(_download(kdbxBloc));
        } else if (widget.local) {
          final fs = await _selectLocalFileSource();
          if (fs != null) {
            widget.onSave(kdbxBloc.saveAs(widget.file, fs));
          }
        } else {
          final result = await chooseCloudPlace(
            context,
            widget.file,
            widget.place!,
          );
          if (result != null) {
            widget.onSave(
              kdbxBloc.saveAsNewFile(
                widget.file,
                result,
                result.provider ?? widget.place!.provider,
              ),
            );
          }
        }
      },
    );
  }

  /// A web page cannot write to a file on the device again after the browser
  /// downloaded it. So the database stays where it is.
  Future<KdbxOpenedFile> _download(KdbxBloc kdbxBloc) async {
    final file = widget.file;
    final bytes = await kdbxBloc.copyToBytes(file.kdbxFile);
    await downloadVault(file.fileSource, bytes);
    return file;
  }

  Future<FileSource?> _createWithFilePicker(Uint8List bytes) =>
      FileSourceLocal.createWithFilePicker(
        fileName:
            path.basenameWithoutExtension(widget.file.fileSource.displayPath) +
            AppConstants.kdbxExtension,
        bytes: bytes,
        uuid: AppDataBloc.createUuid(),
        databaseName: widget.file.fileSource.displayName,
      );

  Future<FileSource?> _selectLocalFileSource() async {
    final loc = AppLocalizations.of(context);
    final pathFile = await getSaveLocation(
      suggestedName: path.basename(widget.file.fileSource.displayPath),
      confirmButtonText: loc.saveButtonLabel,
    );
    if (pathFile == null) {
      // Operation was canceled by the user.
      return null;
    }

    final outputFile = io.File(pathFile.path);
    String? macOsBookmark;
    if (AuthPassPlatform.isMacOS) {
      // The bookmark needs a file. File.create keeps any existing contents.
      await outputFile.create();
      macOsBookmark = await SecureBookmarks().bookmark(outputFile);
    }
    return FileSourceLocal(
      FileSourceLocal.localFile(pathFile.path),
      uuid: AppDataBloc.createUuid(),
      macOsSecureBookmark: macOsBookmark,
    );
  }
}

/// Lets somebody sign in to [place], and choose a folder and a name for [file].
/// The result has the account, which can be a new one.
Future<CloudStorageSelectorSaveResult?> chooseCloudPlace(
  BuildContext context,
  KdbxOpenedFile file,
  StoragePlace place,
) async {
  _logger.fine('pushing cloud storage selector.');
  final createFileInfo = await place.choose(
    context,
    CloudStorageBrowserConfig(
      defaultFileName: path.basename(file.fileSource.displayPath),
      isSave: true,
    ),
  );
  _logger.fine('done. $createFileInfo');
  return createFileInfo;
}
