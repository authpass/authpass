import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:logging/logging.dart';

final _logger = Logger('authpass.forget_vault');

/// Removes the vault with [uuid] from the list, and its copy for reading offline
/// from this device. [source] is where it is stored, which stays as it is. Close
/// the vault before if it is open. Returns false if the copy is still there.
Future<bool> forgetVault(
  AppDataBloc appDataBloc,
  KdbxBloc kdbxBloc, {
  required String uuid,
  required FileSource source,
}) async {
  // First, as nothing leads to its copy anymore once the record is gone.
  await kdbxBloc.hideFromAutofill(uuid);
  await appDataBloc.update((builder, data) {
    // Another tab can have changed its name.
    builder.previousFiles.removeWhere((other) => other.uuid == uuid);
  });
  if (source is FileSourceCloudStorage) {
    try {
      await source.deleteCache();
    } on Exception catch (error, stackTrace) {
      // Without details, which can have the path.
      _logger.warning(
        'Unable to remove a copy. ${error.runtimeType}',
        null,
        stackTrace,
      );
      return false;
    }
  }
  return true;
}
