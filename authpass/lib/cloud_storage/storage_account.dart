import 'dart:convert';
import 'dart:math';

import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/utils/constants.dart';
import 'package:flutter/foundation.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// A server got another address. The vaults on it each have to find out whether
/// they are there now, and remember the [id] of the last move after which they
/// did, see [CloudStorageEntity.move].
@immutable
class StorageMove {
  const StorageMove({required this.id, required this.from});

  /// Throws a [FormatException] without any of the content.
  factory StorageMove.fromJson(Object? json) {
    if (json case {
      _idKey: final String id,
      _fromKey: final String from,
    }) {
      return StorageMove(id: id, from: from);
    }
    throw const FormatException('Malformed move.'); // NON-NLS
  }

  @NonNls
  static const _idKey = 'id';
  @NonNls
  static const _fromKey = 'from';

  /// Something random. So nobody takes the moves of an account for those which
  /// it had before its record was lost.
  final String id;

  /// The address before this move, which is personal data, too.
  final String from;

  Map<String, String> toJson() => {_idKey: id, _fromKey: from};

  @override
  bool operator ==(Object other) =>
      other is StorageMove && other.id == id && other.from == from;

  @override
  int get hashCode => Object.hash(id, from);

  /// Without any of the content, as it could end up in a log.
  @NonNls
  @override
  String toString() => 'StorageMove';
}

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
    this.moves = const [],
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
        moves: switch (data[_movesKey]) {
          final List<dynamic> moves => [
            ...moves.map(StorageMove.fromJson),
          ],
          _ => const [],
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
  @NonNls
  static const _movesKey = 'moves';

  /// The same only for the same account of a storage.
  final String identity;

  /// The host of a server, or an email address.
  final String name;

  /// The user name, if [name] is that of a server.
  final String? user;

  /// The address of the server.
  final String? address;

  /// The earlier addresses of the server, the last one at the end.
  final List<StorageMove> moves;

  /// The moves after this account got another address. Only keeps the last ones,
  /// as Windows has little space for a record. Whoever didn't open a vault for
  /// so long has to open it from its new place.
  List<StorageMove> movesWith(StorageMove next) => [
    ...moves.skip(max(0, moves.length + 1 - _maxMoves)),
    next,
  ];

  static const _maxMoves = 5;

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
    if (moves.isNotEmpty) ...{
      _movesKey: moves,
    },
  });

  @override
  bool operator ==(Object other) =>
      other is StorageAccount &&
      other.identity == identity &&
      other.name == name &&
      other.user == user &&
      other.address == address &&
      listEquals(other.moves, moves);

  @override
  int get hashCode =>
      Object.hash(identity, name, user, address, Object.hashAll(moves));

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

  /// Whether a text has to say which account of the storage it is about, as
  /// there are others or this is a further one. `CloudStorageBloc` sets it.
  abstract bool isOneOfSeveral;

  /// The account of the sign-in which is in use or stored. Null if there is
  /// none, or if it doesn't tell without a connection.
  Future<StorageAccount?> loadAccount();

  /// Like [loadAccount], but asks the storage if the sign-in is from a version
  /// which didn't store whose it is. Throws if the storage doesn't say.
  Future<StorageAccount?> learnAccount();

  /// Whether the signed in account has the file, by an id which no other file
  /// has. Always false for a storage where the same id can be another file.
  Future<bool> hasFile(Map<String, String?> fileInfo);

  /// Uses a sign-in which another provider got for the same account, in the form
  /// in which it is stored. Returns the form to store for this one, which keeps
  /// the [StorageAccount.moves] of [known].
  String useSignIn(String stored, {StorageAccount? known});
}

/// A storage on a server, whose address can change.
abstract interface class CloudStorageOnServer
    implements CloudStorageWithAccounts {
  /// Lets somebody sign in at another address of the same server. The vaults
  /// stay with this account. Use `CloudStorageBloc.changeAddress`.
  ///
  /// [check] gets the account with its new address before anything is stored, and
  /// can throw. Returns false if nothing changed.
  Future<bool> changeAddress(
    PromptUserForCode<UrlUsernamePasswordResult, UrlUsernamePasswordPromptData>
    prompt, {
    required void Function(StorageAccount account) check,
  });

  /// Where the file should be after its server got another address. Before
  /// somebody looked there, everything else throws a [FileMovedException].
  ///
  /// Returns null if the server didn't move since. Also if nobody is signed in:
  /// then that has to come first. Throws a [FileMovedException] if nobody can
  /// know the new place.
  Future<Map<String, String?>?> findMovedFile(
    Map<String, String?> fileInfo,
  );
}

/// Whether somebody who signed in is who an account belongs to.
enum AccountMatch { same, other, unknown }

/// Somebody signed in, but nothing is stored yet.
class SignedInAccount {
  const SignedInAccount({
    required this.account,
    required this.signIn,
    required this.hasFile,
  });

  final StorageAccount account;

  /// In the form in which it is stored, so it must never be logged. Null if the
  /// storage gave nothing which lasts.
  final String? signIn;

  /// See [CloudStorageWithAccounts.hasFile].
  final Future<bool> Function(Map<String, String?> fileInfo) hasFile;

  /// Compares with an account which is there. [known] is null if nobody knows
  /// whose it is, and [files] are its vaults.
  ///
  /// A storage doesn't promise that the [StorageAccount.identity] never changes.
  /// So with the same name, the files count as well. With another name they
  /// don't, as two people can share a file. For the same reason, all of them have
  /// to be there if the name isn't known.
  Future<AccountMatch> compareWith(
    StorageAccount? known, {
    required Iterable<Map<String, String?>> files,
  }) async {
    if (known?.identity == account.identity) {
      return AccountMatch.same;
    }
    if (known == null) {
      for (final file in files) {
        if (!await hasFile(file)) {
          return AccountMatch.unknown;
        }
      }
      return files.isEmpty ? AccountMatch.unknown : AccountMatch.same;
    }
    if (known.name == account.name) {
      for (final file in files) {
        if (await hasFile(file)) {
          return AccountMatch.same;
        }
      }
    }
    return AccountMatch.other;
  }
}

extension StorageAccountName on CloudStorageProvider {
  /// What the texts on the screen call this storage: a server by its name, and
  /// any other with the account if there are several. It is personal data and
  /// only for the screen. Everything else has to take [displayName].
  String get nameOnScreen => switch (this) {
    CloudStorageOnServer(:final accountName?) => accountName,
    CloudStorageWithAccounts(:final accountName?, isOneOfSeveral: true) =>
      '$displayName ($accountName)', // NON-NLS
    _ => displayName,
  };

  /// What a row in a list calls it, and what to add below. Only for the screen.
  ({String title, String? detail}) get inList => switch (this) {
    CloudStorageOnServer() => (title: nameOnScreen, detail: null),
    CloudStorageWithAccounts(:final accountName?, isOneOfSeveral: true) => (
      title: accountName,
      detail: displayName,
    ),
    CloudStorageWithAccounts(:final accountName?) => (
      title: displayName,
      detail: accountName,
    ),
    _ => (title: displayName, detail: null),
  };
}
