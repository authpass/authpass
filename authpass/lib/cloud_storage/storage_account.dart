import 'dart:convert';

import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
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
  CloudStorageProvider providerOfAccount(String id);

  /// The account of the sign-in which is in use or stored. Null if there is
  /// none, or if it doesn't tell without a connection.
  Future<StorageAccount?> loadAccount();
}
