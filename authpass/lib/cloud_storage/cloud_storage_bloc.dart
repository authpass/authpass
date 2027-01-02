import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_helper.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/dropbox/dropbox_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_android_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_browser_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_provider.dart';
import 'package:authpass/cloud_storage/onedrive/onedrive_provider.dart';
import 'package:authpass/cloud_storage/unknown_storage_provider.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:authpass/utils/platform.dart';
import 'package:collection/collection.dart' show IterableExtension;

/// manages available cloud storages.
/// BloC is definitely the wrong name here...
class CloudStorageBloc {
  CloudStorageBloc(this.env, PathUtil pathUtil, Analytics analytics)
    : _helper = CloudStorageHelper(env, pathUtil, analytics),
      availableCloudStorage = {} {
    availableCloudStorage.add(AuthPassCloudProvider(helper: _helper));
    if (env.featureCloudStorageProprietary) {
      final providers = <CloudStorageProvider>[
        DropboxProvider(env: env, helper: _helper),
        _googleDrive(),
        OneDriveProvider(env: env, helper: _helper),
      ];
      for (final provider in providers) {
        (provider.isSupported() ? availableCloudStorage : _notOffered).add(
          provider,
        );
      }
    }
    if (env.featureCloudStorageWebDav) {
      availableCloudStorage.add(WebDavProvider(helper: _helper));
    }
  }

  /// The plugin doesn't support Windows and Linux at all. The web can't receive
  /// the answer of the other one.
  CloudStorageProvider _googleDrive() {
    if (AuthPassPlatform.isAndroid && !AuthPassPlatform.isWeb) {
      return GoogleDriveAndroidProvider(helper: _helper);
    }
    final browser = GoogleDriveBrowserProvider(env: env, helper: _helper);
    final hasPlugin = !AuthPassPlatform.isWindows && !AuthPassPlatform.isLinux;
    if (AuthPassPlatform.isWeb || (hasPlugin && !browser.isSupported())) {
      return GoogleDriveProvider(env: env, helper: _helper);
    }
    return browser;
  }

  final Env env;
  final CloudStorageHelper _helper;
  final Set<CloudStorageProvider> availableCloudStorage;

  /// Can't be used on this platform. The list of recent vaults can still
  /// contain some of their files, for example from an earlier version.
  final Set<CloudStorageProvider> _notOffered = {};

  CloudStorageProvider? providerById(String? id) => availableCloudStorage
      .followedBy(_notOffered)
      .firstWhereOrNull(
        (p) => p.id == id,
      );

  /// The storage a vault remembers as [id]. If only a newer version knows it,
  /// this is an [UnknownStorageProvider].
  CloudStorageProvider storageOfVault(String id) =>
      providerById(id) ??
      UnknownStorageProvider(
        id: id,
        helper: _helper,
        similar: providerById(UnknownStorageProvider.typeOf(id)),
      );
}
