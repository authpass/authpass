import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_helper.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/dropbox/dropbox_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_android_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_browser_provider.dart';
import 'package:authpass/cloud_storage/google_drive/google_drive_provider.dart';
import 'package:authpass/cloud_storage/onedrive/onedrive_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/unknown_storage_provider.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:authpass/utils/platform.dart';
import 'package:collection/collection.dart'
    show IterableExtension, ListEquality;
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:logging/logging.dart';
import 'package:synchronized/synchronized.dart';

final _logger = Logger('authpass.cloud_storage_bloc');

/// Manages the storages and their accounts.
///
/// [availableCloudStorage] is what somebody can add, and [accountsOf] what is
/// already there.
///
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

  /// The kinds of storage which AuthPass offers, each with the provider of its
  /// first account.
  final Set<CloudStorageProvider> availableCloudStorage;

  /// Can't be used on this platform. The list of recent vaults can still
  /// contain some of their files, for example from an earlier version.
  final Set<CloudStorageProvider> _notOffered = {};

  /// The providers of further accounts, by their id. Also of those which are only
  /// known from a vault.
  final _further = <String, CloudStorageProvider>{};

  /// The ids of the further accounts which [loadAccounts] found.
  List<String> _furtherIds = [];

  /// Who the accounts belong to, as far as that is known, by their id.
  Map<String, StorageAccount> _accounts = {};

  final _accountsChanged = StreamController<void>.broadcast();

  /// After something changed in [accountsOf] or [accountById].
  Stream<void> get accountsChanged => _accountsChanged.stream;

  final _loading = Lock();
  bool _areLeftoversRemoved = false;

  /// Always the same provider for the same [id]. Doesn't need [loadAccounts], so
  /// that a vault can open before.
  CloudStorageProvider? providerById(String? id) {
    final kinds = availableCloudStorage.followedBy(_notOffered);
    final known = kinds.firstWhereOrNull((p) => p.id == id) ?? _further[id];
    if (known != null || id == null || !_furtherId.hasMatch(id)) {
      return known;
    }
    final type = CloudStorageProvider.typeOf(id);
    return switch (kinds.firstWhereOrNull((p) => p.id == type)) {
      final CloudStorageWithAccounts kind =>
        _further[id] = kind.providerOfAccount(id),
      _ => null,
    };
  }

  /// The random part also gets into the name of a record.
  static final _furtherId = RegExp(r'^\w+:[0-9a-f-]+$');

  /// The accounts which are there for a [kind] out of [availableCloudStorage],
  /// the first one first. It can be empty for a [CloudStorageWithAccounts], once
  /// [loadAccounts] is done. Any other storage only has its one account.
  List<CloudStorageProvider> accountsOf(CloudStorageProvider kind) => [
    if (kind is! CloudStorageWithAccounts ||
        _accounts.containsKey(kind.id)) ...[
      kind,
    ],
    for (final id in _furtherIds) ...[
      if (CloudStorageProvider.typeOf(id) == kind.type) ...[
        ?providerById(id),
      ],
    ],
  ];

  /// Who the account belongs to. Null if that isn't known.
  StorageAccount? accountById(String id) => _accounts[id];

  /// Looks which accounts there are. Never throws: whatever can't be read stays
  /// as it was, as the keyring can be locked.
  Future<void> loadAccounts() async {
    // There is no encrypted storage on the web, and no storage with several
    // accounts.
    if (!AuthPassPlatform.isWeb) {
      await _loading.synchronized(_loadAccounts);
    }
  }

  Future<void> _loadAccounts() async {
    await _removeLeftovers();
    var ids = _furtherIds;
    try {
      ids = await _helper.accounts.loadIds();
    } catch (e) {
      // Without the message, which could have a part of the content.
      _logger.warning('Unable to load the accounts (${e.runtimeType}).');
    }
    final accounts = <String, StorageAccount>{};
    for (final kind in availableCloudStorage) {
      if (kind is CloudStorageWithAccounts) {
        if (await _loadFirstAccount(kind) case final account?) {
          accounts[kind.id] = account;
        }
      }
    }
    for (final id in ids) {
      if (await _loadAccount(id) case final account?) {
        accounts[id] = account;
      }
    }
    if (const ListEquality<String>().equals(ids, _furtherIds) &&
        mapEquals(accounts, _accounts)) {
      return;
    }
    _furtherIds = ids;
    _accounts = accounts;
    _accountsChanged.add(null);
  }

  Future<StorageAccount?> _loadAccount(String id) async {
    try {
      return await _helper.accounts.loadAccount(id);
    } catch (e) {
      _logger.warning('Unable to load an account (${e.runtimeType}).');
      return _accounts[id];
    }
  }

  /// Versions which only knew one account stored its sign-in, but not who it is.
  /// Somebody can also go back to one of them, and sign in to another account
  /// there. So the sign-in counts, if there is one.
  Future<StorageAccount?> _loadFirstAccount(CloudStorageProvider kind) async {
    final remembered = await _loadAccount(kind.id);
    StorageAccount? signedIn;
    try {
      signedIn = await (kind as CloudStorageWithAccounts).loadAccount();
      if (signedIn != null &&
          signedIn != remembered &&
          !AndroidPopupSession.isAutofill) {
        await _helper.accounts.saveAccount(kind.id, signedIn);
      }
    } catch (e) {
      _logger.warning('Unable to remember an account (${e.runtimeType}).');
    }
    return signedIn ?? remembered;
  }

  Future<void> _removeLeftovers() async {
    // AutoFill on Android runs next to the app, which can be adding one.
    if (_areLeftoversRemoved || AndroidPopupSession.isAutofill) {
      return;
    }
    try {
      await _helper.accounts.removeLeftovers();
      _areLeftoversRemoved = true;
    } catch (e) {
      _logger.warning('Unable to clean up the accounts (${e.runtimeType}).');
    }
  }

  /// The storage a vault remembers as [id]. If only a newer version knows it,
  /// this is an [UnknownStorageProvider].
  CloudStorageProvider storageOfVault(String id) =>
      providerById(id) ??
      UnknownStorageProvider(
        id: id,
        helper: _helper,
        similar: providerById(CloudStorageProvider.typeOf(id)),
      );
}
