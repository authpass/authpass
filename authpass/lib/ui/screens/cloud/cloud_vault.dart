import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/day_and_time.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/uuid_util.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart' show FileInfo;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;

/// A vault which AuthPass Cloud has for whoever is signed in.
class CloudVault {
  CloudVault(AuthPassCloudProvider provider, FileInfo file, AppData appData)
    : source = _sourceOf(provider, file, appData),
      changedAt = file.updatedAt,
      _version = file.versionToken;

  final FileSourceCloudStorage source;
  final DateTime changedAt;
  final String _version;

  /// Whether the copy on this device has all changes. Null if there is none.
  Future<bool?> isCopyCurrent() async => await source.copySavedAt() == null
      ? null
      : await source.loadCopyVersion() == _version;

  /// With the id from the last time, so that the copy on this device is
  /// replaced and not joined by another one.
  static FileSourceCloudStorage _sourceOf(
    AuthPassCloudProvider provider,
    FileInfo file,
    AppData appData,
  ) {
    FileSourceCloudStorage withId(String uuid) => FileSourceCloudStorage(
      provider: provider,
      fileInfo: file.toCloudStorageEntity().toSimpleFileInfo(),
      databaseName: nameOf(file.name),
      uuid: uuid,
    );
    final source = withId(
      UuidUtil.uuidFor('${provider.id}/${file.fileToken}'), // NON-NLS
    );
    return switch (appData.recentFileLike(source)) {
      final recent? => withId(recent.uuid),
      null => source,
    };
  }

  /// Without the ending, which is in the name of the file.
  static String nameOf(String fileName) =>
      path.extension(fileName).toLowerCase() == AppConstants.kdbxExtension
      ? path.basenameWithoutExtension(fileName)
      : fileName;

  /// When it was changed.
  String changed(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return switch (daysAgo(changedAt)) {
      // The clocks of the server and this device can differ.
      <= 0 => loc.cloudVaultChangedToday(formatTime(context, changedAt)),
      1 => loc.cloudVaultChangedYesterday,
      _ => loc.cloudVaultChangedOn(
        MaterialLocalizations.of(context).formatShortDate(changedAt.toLocal()),
      ),
    };
  }
}
