import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('save_changed_files');

/// Saves all open files which have changes, and tells which were saved. A file
/// which cannot be saved does not keep the others from being saved.
Future<void> saveChangedFiles(BuildContext context) async {
  final loc = AppLocalizations.of(context);
  final scaffold = ScaffoldMessenger.of(context);
  final kdbxBloc = context.read<KdbxBloc>();
  final navigator = Navigator.of(context, rootNavigator: true);
  final savedFiles = <String>[];
  final notices = <String>{};
  final errors = <(Object, StackTrace)>[];
  final unreachable = <KdbxFile, String>{};
  for (final entry in kdbxBloc.openedFiles.entries.toList()) {
    if (entry.key.supportsWrite && entry.value.kdbxFile.hasChangesToSave) {
      try {
        await kdbxBloc.saveFile(entry.value.kdbxFile);
        savedFiles.add(entry.key.displayName);
        if (entry.key.saveNotice(loc) case final notice?) {
          notices.add(notice);
        }
      } on StorageUnreachableException catch (e) {
        _logger.info('Unable to save database. ${e.details}');
        unreachable[entry.value.kdbxFile] = e.nameOnScreen;
      } catch (e, stackTrace) {
        _logger.warning('Error while saving database.', e, stackTrace);
        errors.add((e, stackTrace));
      }
    }
  }
  if (savedFiles.isNotEmpty || (errors.isEmpty && unreachable.isEmpty)) {
    scaffold.showSnackBar(
      SnackBar(
        content: Text(
          [
            loc.savedFiles(
              savedFiles.length,
              savedFiles.join(Nls.COMMA_SPACE),
            ),
            ...notices,
          ].join(CharConstants.newLine),
        ),
      ),
    );
  }
  var declinedSignIn = false;
  final declinedStorages = <CloudStorageProvider>{};
  for (final (error, stackTrace) in errors) {
    // Depends on whether the vault had to be loaded before it could be saved.
    final needsCloudSignIn =
        error is CloudSignInRequiredException ||
        error is StorageAccessRequiredException &&
            error is! StorageOtherAccountException &&
            error.source.provider is AuthPassCloudProvider;
    if (declinedSignIn && needsCloudSignIn) {
      // The same answer applies to all vaults in AuthPass Cloud.
      continue;
    }
    if (error is StorageAccessRequiredException &&
        error is! StorageOtherAccountException &&
        declinedStorages.contains(error.source.provider)) {
      continue;
    }
    if (!context.mounted) {
      // The handler for all other errors does not need this screen.
      Error.throwWithStackTrace(error, stackTrace);
    }
    final solved = await DialogUtils.showSaveError(context, error);
    if (solved && context.mounted) {
      // Whatever still fails is shown again.
      return await saveChangedFiles(context);
    }
    declinedSignIn |= needsCloudSignIn;
    if (error is StorageAccessRequiredException &&
        error is! StorageOtherAccountException &&
        error.source.provider is! CloudStorageFileChooser) {
      // One sign-in is enough for all vaults there.
      declinedStorages.add(error.source.provider);
    }
  }
  if (unreachable.isNotEmpty && navigator.mounted) {
    // One message, however many vaults it is about. The list can be gone.
    final storages = unreachable.values.toSet().join(Nls.COMMA_SPACE);
    await DialogUtils.showNoConnection(
      navigator.context,
      unreachable.keys.any(kdbxBloc.openedFilesKdbx.contains)
          ? loc.noConnectionChangesKept(storages)
          : loc.noConnectionNotSaved(storages),
    );
  }
}
