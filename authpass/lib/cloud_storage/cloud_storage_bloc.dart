import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_helper.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/dropbox/dropbox_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_browser_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_provider.dart';
import 'package:authpass/cloud_storage/onedrive/onedrive_provider.dart';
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
        if (AuthPassPlatform.isWindows || AuthPassPlatform.isLinux) ...[
          GoogleDriveBrowserProvider(env: env, helper: _helper),
        ] else ...[
          GoogleDriveProvider(env: env, helper: _helper),
        ],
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
}
