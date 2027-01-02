import 'dart:convert';

import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/utils/constants.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Who an account of a storage belongs to. AuthPass keeps this after signing
/// out, so that it still knows which account a vault needs.
///
/// Personal data, only for the screen. Must never be logged, and never get into
/// statistics, exceptions or reports.
class StorageAccount {
  const StorageAccount({
    required this.identity,
    required this.name,
    this.user,
    this.address,
  });

  /// Throws a [FormatException] without any of the content.
  factory StorageAccount.fromStored(String stored) {
    final Object? data;
    try {
      data = json.decode(stored);
    } on FormatException {
      // It quotes a part of its input.
      throw const FormatException('Malformed account.'); // NON-NLS
    }
    if (data case {
      _identityKey: final String identity,
      _nameKey: final String name,
    }) {
      return StorageAccount(
        identity: identity,
        name: name,
        user: switch (data[_userKey]) {
          final String user => user,
          _ => null,
        },
        address: switch (data[_addressKey]) {
          final String address => address,
          _ => null,
        },
      );
    }
    throw const FormatException('Malformed account.'); // NON-NLS
  }

  @NonNls
  static const _identityKey = 'identity';
  @NonNls
  static const _nameKey = 'name';
  @NonNls
  static const _userKey = 'user';
  @NonNls
  static const _addressKey = 'address';

  /// The same only for the same account of a storage.
  final String identity;

  /// The host of a server, or an email address.
  final String name;

  /// The user name, if [name] is that of a server.
  final String? user;

  /// The address of the server.
  final String? address;

  /// The [name], with what tells this account apart from the [others] of the
  /// storage if they have the same one.
  String nameAmong(Iterable<StorageAccount> others) {
    final same = others.where((other) => other.name == name);
    if (same.isEmpty) {
      return name;
    }
    final user = this.user ?? CharConstants.empty;
    if (user.isNotEmpty && same.every((other) => other.user != user)) {
      return [name, user].join(CharConstants.middleDot);
    }
    final place = _place;
    if (place == null) {
      return name;
    }
    if (same.every((other) => other._place != place)) {
      return place;
    }
    return [
      address!,
      if (user.isNotEmpty) ...[
        user,
      ],
    ].join(CharConstants.middleDot);
  }

  /// The [address] without `https://` and the slash at the end.
  String? get _place => address
      ?.replaceFirst(_scheme, CharConstants.empty)
      .replaceFirst(_trailingSlash, CharConstants.empty);

  static final _scheme = RegExp('^[a-zA-Z]+://'); // NON-NLS
  static final _trailingSlash = RegExp(r'/$');

  String toStored() => json.encode({
    _identityKey: identity,
    _nameKey: name,
    _userKey: ?user,
    _addressKey: ?address,
  });

  @override
  bool operator ==(Object other) =>
      other is StorageAccount &&
      other.identity == identity &&
      other.name == name &&
      other.user == user &&
      other.address == address;

  @override
  int get hashCode => Object.hash(identity, name, user, address);

  /// Without any of the content, as it could end up in a log.
  @NonNls
  @override
  String toString() => 'StorageAccount';
}

/// A storage of which somebody can use several accounts at once. Each of them is
/// its own [CloudStorageProvider] of the same [CloudStorageProvider.type].
abstract interface class CloudStorageWithAccounts {
  /// Makes the provider of the further account [id]. Ask
  /// `CloudStorageBloc.providerById` instead, which always has the same one.
  /// With a [helper], that one keeps the sign-in.
  CloudStorageProvider providerOfAccount(
    String id, {
    CloudStorageHelperBase? helper,
  });

  /// What the screens call this account, see [StorageAccountName]. Null if
  /// nobody knows whose it is. `CloudStorageBloc` sets it.
  abstract String? accountName;

  /// The account of the sign-in which is in use or stored. Null if there is
  /// none, or if it doesn't tell without a connection.
  Future<StorageAccount?> loadAccount();

  /// Uses a sign-in which another provider got for the same account, in the form
  /// in which it is stored.
  void useSignIn(String stored);
}

extension StorageAccountName on CloudStorageProvider {
  /// What the screens call this storage: the account, if somebody can have
  /// several. It is personal data and only for the screen. Everything else has
  /// to take [displayName].
  String get nameOnScreen => switch (this) {
    CloudStorageWithAccounts(:final accountName?) => accountName,
    _ => displayName,
  };
}
