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
import 'package:authpass/cloud_storage/storage_account_records.dart';
import 'package:authpass/cloud_storage/unknown_storage_provider.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/uuid_util.dart';
import 'package:collection/collection.dart'
    show IterableExtension, ListEquality;
import 'package:flutter/foundation.dart' show mapEquals, setEquals;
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

  /// The ids of accounts with a sign-in from a version which didn't store whose
  /// it is. Only first accounts, as there were no others then. They can be in
  /// [_accounts] as well, if somebody went back to such a version. That one can
  /// have signed in to another account.
  Set<String> _unnamed = {};

  final _accountsChanged = StreamController<void>.broadcast();

  /// After something changed in [accountsOf] or [accountById], and after
  /// somebody signed in or out.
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
  /// the first one first. It can be empty for a [CloudStorageWithAccounts], and
  /// needs [loadAccounts]. Any other storage only has its one account.
  ///
  /// [used] has the accounts which vaults need, see [AppData.cloudStorageIds].
  /// Somebody can have signed out of the first one before AuthPass remembered
  /// whose it is.
  List<CloudStorageProvider> accountsOf(
    CloudStorageProvider kind, {
    required Set<String> used,
  }) => [
    if (kind is! CloudStorageWithAccounts || !_isFirstFree(kind, used)) ...[
      kind,
    ],
    for (final id in _furtherIds) ...[
      if (CloudStorageProvider.typeOf(id) == kind.type) ...[
        ?providerById(id),
      ],
    ],
  ];

  /// Whether somebody can add the account with the id of the [kind] itself. Its
  /// vaults must never lead to another account.
  bool _isFirstFree(CloudStorageProvider kind, Set<String> used) =>
      !_accounts.containsKey(kind.id) &&
      !_unnamed.contains(kind.id) &&
      !used.contains(kind.id);

  /// Who the account belongs to. Null if that isn't known.
  StorageAccount? accountById(String id) => _accounts[id];

  /// Whether somebody can add another account of this [kind] here.
  bool canAdd(CloudStorageProvider kind, {required Set<String> used}) =>
      kind is CloudStorageWithAccounts &&
      // AutoFill on Android runs next to the app, so it must not change the list
      // of accounts. The first one doesn't need it.
      (!AndroidPopupSession.isAutofill || _isFirstFree(kind, used));

  /// Lets somebody sign in to another account of this [kind]. Nothing is stored
  /// before [NewStorageAccount.finish].
  ///
  /// Throws [TooManyAccountsException] if there is no place for another one, or
  /// any other exception if the encrypted storage doesn't work.
  Future<NewStorageAccount> startAdding(
    CloudStorageProvider kind, {
    required Set<String> used,
  }) async {
    await loadAccounts();
    if (!_isFirstFree(kind, used)) {
      await _helper.accounts.checkSpace();
    }
    // Before somebody chooses another account, as Google Play services may take
    // that one from then on.
    unawaited(_learnFirst(kind));
    final adding = NewStorageAccount._(this, kind, used);
    _isNew[adding.provider] = true;
    // So that the storage asks which account it is.
    (adding.provider as CloudStorageWithAccounts).isOneOfSeveral =
        !_isFirstFree(kind, used);
    return adding;
  }

  /// Finds out whose sign-in an earlier version stored. Never throws.
  Future<void> _learnFirst(CloudStorageProvider kind) async {
    if (!_unnamed.contains(kind.id)) {
      return;
    }
    try {
      await (kind as CloudStorageWithAccounts).learnAccount();
    } catch (e) {
      _logger.info('Unable to find out an account (${e.runtimeType}).');
    }
  }

  /// The providers of [NewStorageAccount].
  final _isNew = Expando<bool>();

  /// Whose sign-in somebody made who had to sign in to the account of
  /// [provider]. [files] are the vaults of that account. Throws if the storage
  /// doesn't say whether it has them.
  Future<AccountMatch> matchSignIn(
    CloudStorageProvider provider,
    AccountPromptData data, {
    required List<Map<String, String?>> files,
  }) async {
    if (_isNew[provider] ?? false) {
      return AccountMatch.same;
    }
    final AccountPromptData(:signedIn, :known) = data;
    if (known == null) {
      await loadAccounts();
      // Before the files, as both can have them.
      if (isThere(signedIn.account, besides: provider)) {
        return AccountMatch.other;
      }
    }
    final match = await signedIn.compareWith(known, files: files);
    if (match == AccountMatch.same ||
        (known != null && known.name != signedIn.account.name)) {
      return match;
    }
    await loadAccounts();
    return isThere(signedIn.account, besides: provider)
        ? AccountMatch.other
        // There is nothing which could get to the wrong account.
        : files.isEmpty
        ? AccountMatch.same
        : match;
  }

  /// Whether the [account] is there, [besides] the one of that provider.
  bool isThere(
    StorageAccount account, {
    required CloudStorageProvider besides,
  }) => _accounts.entries.any(
    (other) =>
        other.key != besides.id &&
        CloudStorageProvider.typeOf(other.key) == besides.type &&
        other.value.identity == account.identity,
  );

  /// Adds the account which somebody [signedIn] to by accident, instead of the
  /// one of [instead]. See [NewStorageAccount.finish].
  Future<({CloudStorageProvider provider, bool isStored})> addSignedIn(
    SignedInAccount signedIn, {
    required CloudStorageProvider instead,
    required Set<String> used,
    required StoredFiles files,
  }) => _add(
    availableCloudStorage.firstWhere((kind) => kind.id == instead.type),
    signedIn,
    id: CloudStorageProvider.idOfAccount(instead.type, UuidUtil.createUuid()),
    used: used,
    files: files,
  );

  Future<({CloudStorageProvider provider, bool isStored})> _finishAdding(
    NewStorageAccount adding,
    StoredFiles files,
  ) async {
    final provider = adding.provider as CloudStorageWithAccounts;
    final account = await provider.loadAccount();
    if (account == null) {
      throw StateError('Nobody signed in.');
    }
    return await _add(
      adding._kind,
      SignedInAccount(
        account: account,
        signIn: adding._helper.signIn,
        hasFile: provider.hasFile,
      ),
      id: adding.provider.id,
      used: adding._used,
      files: files,
    );
  }

  /// The account which [signedIn] is, if it is already there.
  Future<CloudStorageProvider?> _find(
    CloudStorageProvider kind,
    SignedInAccount signedIn, {
    required Set<String> used,
    required StoredFiles files,
  }) async {
    await _learnFirst(kind);
    await loadAccounts();
    final accounts = accountsOf(kind, used: used);
    final same = accounts.firstWhereOrNull(
      (other) => _accounts[other.id]?.identity == signedIn.account.identity,
    );
    if (same != null) {
      return same;
    }
    for (final other in accounts) {
      final match = await signedIn.compareWith(
        _accounts[other.id],
        files: files(other.id),
      );
      if (match == AccountMatch.same) {
        return other;
      }
    }
    return null;
  }

  Future<({CloudStorageProvider provider, bool isStored})> _add(
    CloudStorageProvider kind,
    SignedInAccount signedIn, {
    required String id,
    required Set<String> used,
    required StoredFiles files,
  }) async {
    final SignedInAccount(:account, :signIn) = signedIn;
    if (signIn == null) {
      throw StateError('The sign-in does not last.');
    }
    // Before the lock, as it can ask the storage.
    final found = await _find(kind, signedIn, used: used, files: files);
    return await _loading.synchronized(
      () => _store(
        kind,
        found: found,
        account: account,
        signIn: signIn,
        newId: id,
        used: used,
      ),
    );
  }

  Future<({CloudStorageProvider provider, bool isStored})> _store(
    CloudStorageProvider kind, {
    required CloudStorageProvider? found,
    required StorageAccount account,
    required String signIn,
    required String newId,
    required Set<String> used,
  }) async {
    await _loadAccounts();
    final same = accountsOf(kind, used: used).firstWhereOrNull(
      (other) =>
          identical(other, found) ||
          _accounts[other.id]?.identity == account.identity,
    );
    if (same != null) {
      // First, so that the sign-in from before can no longer replace this one.
      final own = (same as CloudStorageWithAccounts).useSignIn(
        signIn,
        known: _accounts[same.id],
      );
      var isStored = true;
      try {
        await _helper.saveCredentials(same.id, own);
      } catch (e) {
        _logger.severe('Unable to store the sign-in (${e.runtimeType}).');
        isStored = false;
      }
      // Nobody may have known whose it was.
      await _loadAccounts();
      return (provider: same, isStored: isStored);
    }
    final String id;
    if (_isFirstFree(kind, used)) {
      id = kind.id;
      await _helper.saveSignIn(id, signIn, account: account);
    } else {
      id = newId;
      await _helper.accounts.add(id, account: account, signIn: signIn);
    }
    final provider = providerById(id)!;
    (provider as CloudStorageWithAccounts).useSignIn(signIn);
    _setAccounts(
      [
        ..._furtherIds,
        if (id != kind.id) ...[
          id,
        ],
      ],
      {..._accounts, id: account},
      _unnamed,
    );
    return (provider: provider, isStored: true);
  }

  /// Whether somebody can tell AuthPass another address for the server of this
  /// account.
  bool canChangeAddress(CloudStorageProvider provider) =>
      provider is CloudStorageOnServer &&
      _accounts[provider.id]?.address != null &&
      // It runs next to the app, which wouldn't notice.
      !AndroidPopupSession.isAutofill;

  /// Lets somebody sign in at another address of the server of this account. Its
  /// vaults stay with it, and each has to look for its new place: call
  /// `KdbxBloc.followMovedVaults` for those which are open.
  ///
  /// Throws an [AccountAlreadyThereException] if that is another account which is
  /// already there. Returns false if nothing changed.
  Future<bool> changeAddress(
    CloudStorageOnServer provider,
    PromptUserForCode<UrlUsernamePasswordResult, UrlUsernamePasswordPromptData>
    prompt,
  ) async {
    final id = (provider as CloudStorageProvider).id;
    await loadAccounts();
    final isChanged = await provider.changeAddress(
      prompt,
      check: (account) {
        for (final MapEntry(key: other, :value) in _accounts.entries) {
          if (other != id &&
              CloudStorageProvider.typeOf(other) ==
                  CloudStorageProvider.typeOf(id) &&
              value.identity == account.identity) {
            throw AccountAlreadyThereException(providerById(other)!);
          }
        }
      },
    );
    if (isChanged) {
      await loadAccounts();
    }
    return isChanged;
  }

  /// Tells the screens that somebody signed in or out.
  void signInChanged() => _accountsChanged.add(null);

  /// Forgets the sign-in on this device. The vaults stay in the list and ask for
  /// a sign-in. Throws if it is still stored, and then it stays in use, as it
  /// would be back at the next start. The Google Sign-In plugin also gives back
  /// the access to the files.
  Future<void> signOut(CloudStorageProvider provider) async {
    // The vaults still need to know whose account it was.
    await loadAccounts();
    try {
      await provider.logout();
      provider.forgetRefusedSignIn();
    } catch (e) {
      // Without the message, which could have a part of the credentials.
      _logger.severe('Unable to delete the sign-in (${e.runtimeType}).');
      try {
        await provider.loadSavedAuth();
      } catch (e) {
        _logger.warning('Unable to load the sign-in (${e.runtimeType}).');
      }
      rethrow;
    } finally {
      signInChanged();
    }
  }

  /// How many pages about an account are open, like its list of files, by the id
  /// of their account.
  final _visits = <String, int>{};

  /// Call it once a page about an account opens, and [leftAccount] when that
  /// closes.
  void enteredAccount(String id) =>
      _visits.update(id, (count) => count + 1, ifAbsent: () => 1);

  /// Whoever signed out on such a page and has no vault in the account doesn't
  /// need it any more, once [enteredAccount] is over.
  Future<void> leftAccount(
    String id, {
    required Future<Set<String>> Function() used,
  }) async {
    _visits.update(id, (count) => count - 1, ifAbsent: () => 0);
    await loadAccounts();
    await _loading.synchronized(() async {
      final provider = providerById(id);
      if (provider is! CloudStorageWithAccounts ||
          !_isThere(id) ||
          AndroidPopupSession.isAutofill) {
        return;
      }
      try {
        if (await provider!.loadSavedAuth() || (await used()).contains(id)) {
          return;
        }
        if (_visits[id]! > 0) {
          // Somebody came back, and can be signing in again.
          return;
        }
        // What is still signing in must not bring it back.
        await provider.logout();
        if (CloudStorageProvider.isFurtherAccount(id)) {
          await _helper.accounts.remove(id);
        } else {
          await _helper.accounts.deleteAccount(id);
        }
      } catch (e) {
        _logger.warning('Unable to remove an account (${e.runtimeType}).');
        return;
      }
      _setAccounts(
        [
          for (final other in _furtherIds) ...[
            if (other != id) ...[
              other,
            ],
          ],
        ],
        {..._accounts}..remove(id),
        {..._unnamed}..remove(id),
      );
    });
  }

  bool _isThere(String id) =>
      _accounts.containsKey(id) || _furtherIds.contains(id);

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
    final unnamed = <String>{};
    for (final kind in availableCloudStorage) {
      if (kind is CloudStorageWithAccounts) {
        if (await _loadAccountOf(kind) case final account?) {
          accounts[kind.id] = account;
        }
        if (await _isUnnamed(kind)) {
          unnamed.add(kind.id);
        }
      }
    }
    for (final id in ids) {
      if (providerById(id) case final provider?) {
        if (await _loadAccountOf(provider) case final account?) {
          accounts[id] = account;
        }
      }
    }
    _setAccounts(ids, accounts, unnamed);
  }

  Future<bool> _isUnnamed(CloudStorageProvider provider) async {
    try {
      return await provider.loadSavedAuth() &&
          await (provider as CloudStorageWithAccounts).loadAccount() == null;
    } catch (e) {
      _logger.warning('Unable to load a sign-in (${e.runtimeType}).');
      return _unnamed.contains(provider.id);
    }
  }

  void _setAccounts(
    List<String> ids,
    Map<String, StorageAccount> accounts,
    Set<String> unnamed,
  ) {
    if (const ListEquality<String>().equals(ids, _furtherIds) &&
        mapEquals(accounts, _accounts) &&
        setEquals(unnamed, _unnamed)) {
      return;
    }
    final before = _accounts.keys;
    _furtherIds = ids;
    _accounts = accounts;
    _unnamed = unnamed;
    final all = {...ids, ...accounts.keys, ...unnamed};
    for (final id in {...before, ...all}) {
      if (providerById(id) case final CloudStorageWithAccounts provider) {
        provider.isOneOfSeveral =
            // Nobody may know the first one any more, and it still has vaults.
            CloudStorageProvider.isFurtherAccount(id) ||
            all.any(
              (other) =>
                  other != id &&
                  CloudStorageProvider.typeOf(other) ==
                      CloudStorageProvider.typeOf(id),
            );
        provider.accountName = switch (accounts[id]) {
          null => null,
          final account => account.nameAmong([
            for (final MapEntry(key: other, :value) in accounts.entries) ...[
              if (other != id &&
                  CloudStorageProvider.typeOf(other) ==
                      CloudStorageProvider.typeOf(id)) ...[
                value,
              ],
            ],
          ]),
        };
      }
    }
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
  /// there. And AuthPass can be closed after it stored a sign-in at another
  /// address, but before it remembered that. So the sign-in counts, if there is
  /// one.
  Future<StorageAccount?> _loadAccountOf(CloudStorageProvider provider) async {
    final remembered = await _loadAccount(provider.id);
    StorageAccount? signedIn;
    try {
      signedIn = await (provider as CloudStorageWithAccounts).loadAccount();
      if (signedIn != null &&
          signedIn != remembered &&
          !AndroidPopupSession.isAutofill) {
        await _helper.accounts.saveAccount(provider.id, signedIn);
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

/// Where the vaults of the account with an id are in their storage, see
/// [CloudStorageProvider.loadFile].
typedef StoredFiles = List<Map<String, String?>> Function(String id);

/// Somebody gave a server the address of another one which they already added.
class AccountAlreadyThereException extends ExceptionWithMessage {
  AccountAlreadyThereException(this.provider)
    : super('The account is already there.'); // NON-NLS

  final CloudStorageProvider provider;
}

/// An account which somebody is adding. AuthPass doesn't know who it is until
/// they signed in, and it can turn out to be one which is already there.
class NewStorageAccount {
  NewStorageAccount._(this._bloc, this._kind, this._used);

  final CloudStorageBloc _bloc;
  final CloudStorageProvider _kind;
  final Set<String> _used;
  late final _helper = _UnstoredSignIn(_bloc._helper);

  /// Only for signing in, never for a vault.
  late final CloudStorageProvider provider = (_kind as CloudStorageWithAccounts)
      .providerOfAccount(
        CloudStorageProvider.idOfAccount(_kind.type, UuidUtil.createUuid()),
        helper: _helper,
      );

  /// Stores the sign-in of [provider]. Adding an account which is already there
  /// only updates its sign-in. If that can't be stored, it works until AuthPass
  /// is closed. A new account which can't be stored throws, and all accounts are
  /// as before.
  ///
  /// [files] are the vaults of the accounts which are there. Nobody may know any
  /// more whose one of them is, and then they can tell.
  Future<({CloudStorageProvider provider, bool isStored})> finish({
    required StoredFiles files,
  }) => _bloc._finishAdding(this, files);
}

/// Keeps a sign-in in memory until it is clear whose it is.
class _UnstoredSignIn implements CloudStorageHelperBase {
  _UnstoredSignIn(this._helper);

  final CloudStorageHelperBase _helper;
  String? signIn;

  @override
  PathUtil get pathUtil => _helper.pathUtil;

  @override
  Analytics get analytics => _helper.analytics;

  @override
  Future<String?> loadCredentials(String cloudStorageId) async => signIn;

  @override
  Future<void> saveCredentials(String cloudStorageId, String data) async =>
      signIn = data;

  @override
  Future<void> saveSignIn(
    String cloudStorageId,
    String data, {
    required StorageAccount account,
  }) async => signIn = data;

  @override
  Future<void> deleteCredentials(String cloudStorageId) async => signIn = null;

  @override
  Future<StorageAccount?> loadAccount(String cloudStorageId) async => null;
}
