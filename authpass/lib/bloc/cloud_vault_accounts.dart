import 'dart:convert';

import 'package:authpass/utils/platform.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:clock/clock.dart';
import 'package:logging/logging.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:synchronized/synchronized.dart';

final _logger = Logger('cloud_vault_accounts');

/// An account at AuthPass Cloud. Personal data, must never be logged.
class CloudAccount {
  const CloudAccount({
    required this.id,
    required this.addresses,
    this.addressChange,
    AccountDeletion? deletion,
  }) : _deletion = deletion;

  /// Stays the same if the address changes. Null if the server doesn't tell.
  final String? id;

  /// Usually only one, and never empty.
  final List<String> addresses;

  /// The address which it gets after some days, unless somebody stops that.
  final EmailChange? addressChange;

  final AccountDeletion? _deletion;

  /// It is closed after some days, unless somebody stops that. Null once these
  /// are over, as the server doesn't tell anything about a closed account.
  AccountDeletion? get deletion => switch (_deletion) {
    final deletion? when clock.now().isBefore(deletion.closesAt) => deletion,
    _ => null,
  };

  /// All [addresses], for showing them.
  String get email => addresses.join(', '); // NON-NLS
}

/// Whose vault it is.
class CloudVaultOwner {
  const CloudVaultOwner({required this.accountId, required this.email});

  /// Null for a vault which was opened by a share code.
  final String? accountId;

  /// The last known address of the account, if there is one.
  final String? email;

  bool get isShared => accountId == null;
}

/// Remembers to which account at AuthPass Cloud the vaults on this device
/// belong. The server doesn't tell somebody else.
///
/// Personal data, so it is only kept in the encrypted storage of the system.
class CloudVaultAccounts {
  CloudVaultAccounts(this._openFile);

  final Future<BiometricStorageFile> Function() _openFile;
  final _lock = Lock();

  /// From the id of a vault to the one of its account. Null for a vault which
  /// was opened by a share code. Only complete once [_isLoaded].
  final _accountIds = <String, String?>{};

  /// From the id of an account to its address.
  final _emails = <String, String>{};
  bool _isLoaded = false;

  @NonNls
  static const _vaultsKey = 'vaults';
  @NonNls
  static const _emailsKey = 'emails';

  /// Null if it isn't known.
  Future<CloudVaultOwner?> find(String vaultId) => _lock.synchronized(() async {
    await _load();
    if (!_accountIds.containsKey(vaultId)) {
      return null;
    }
    final accountId = _accountIds[vaultId];
    return CloudVaultOwner(accountId: accountId, email: _emails[accountId]);
  });

  /// The vault is in the account with this id.
  Future<void> remember(String vaultId, String accountId, String email) =>
      _change(() {
        _accountIds[vaultId] = accountId;
        _emails[accountId] = email;
      });

  /// The vault was opened by a share code, so it doesn't depend on the account.
  Future<void> rememberShared(String vaultId) =>
      _change(() => _accountIds[vaultId] = null);

  /// The address can have changed since. Does nothing without a vault of it.
  Future<void> updateEmail(String accountId, String email) => _change(() {
    if (_accountIds.containsValue(accountId)) {
      _emails[accountId] = email;
    }
  });

  /// Nobody wants the vault here any more.
  Future<void> forget(String vaultId) => _change(() {
    _accountIds.remove(vaultId);
    _emails.removeWhere((id, _) => !_accountIds.containsValue(id));
  });

  /// For an account which was probably deleted.
  Future<void> forgetEmail(String email) =>
      _change(() => _emails.removeWhere((_, other) => other == email));

  /// Only with [_lock].
  Future<void> _load() async {
    if (_isLoaded || AuthPassPlatform.isWeb) {
      return;
    }
    try {
      final stored = await (await _openFile()).read();
      if (stored != null) {
        final data = json.decode(stored);
        if (data case {
          _vaultsKey: final Map<String, dynamic> vaults,
          _emailsKey: final Map<String, dynamic> emails,
        }) {
          for (final MapEntry(:key, :value) in vaults.entries) {
            if (value is String?) {
              _accountIds[key] = value;
            }
          }
          for (final MapEntry(:key, :value) in emails.entries) {
            if (value is String) {
              _emails[key] = value;
            }
          }
        } else {
          throw const FormatException();
        }
      }
      _isLoaded = true;
    } on FormatException {
      // Nobody can read it any more, so the next change replaces it.
      _logger.warning('The accounts of the vaults are malformed.');
      _isLoaded = true;
    } catch (error) {
      // Only the type, as the message can have the content.
      _logger.warning(
        'Unable to load the accounts of the vaults. ${error.runtimeType}',
      );
    }
  }

  String _encode() => json.encode({
    _vaultsKey: _accountIds,
    _emailsKey: _emails,
  });

  Future<void> _change(void Function() change) => _lock.synchronized(() async {
    await _load();
    final before = _encode();
    change();
    final after = _encode();
    // Others can use the same browser, and its storage isn't encrypted. And
    // never replace what couldn't be read.
    if (after == before || !_isLoaded) {
      return;
    }
    try {
      final file = await _openFile();
      if (_accountIds.isEmpty) {
        await file.delete();
      } else {
        await file.write(after);
      }
    } catch (error) {
      _logger.warning(
        'Unable to store the accounts of the vaults. ${error.runtimeType}',
      );
    }
  });
}
