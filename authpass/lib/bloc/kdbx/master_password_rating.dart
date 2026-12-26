import 'dart:async';

import 'package:authpass/utils/password_strength.dart';
import 'package:flutter/foundation.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';

final _logger = Logger('master_password_rating');

/// How good the master password of an open vault is, once somebody typed it.
///
/// Only in memory: nothing is kept once the vault is closed.
abstract final class MasterPasswordRating {
  static final _ratings = Expando<(Uint8List, PasswordRating)>();

  /// Null if AuthPass doesn't know the password, for example after Quick
  /// Unlock.
  static PasswordRating? of(KdbxFile file) => switch (_ratings[file]) {
    // Another device can have changed the password since.
    (final hash, final rating) when _isCurrent(file, hash) => rating,
    _ => null,
  };

  /// Remembers what there is to say about [password], which opened [file].
  static Future<void> rate(KdbxFile file, String password) async {
    if (password.isEmpty) {
      return;
    }
    try {
      final hash = file.credentials.getHash();
      final rating = await compute(PasswordRating.of, password);
      if (rating != null) {
        _ratings[file] = (hash, rating);
      }
    } catch (error) {
      // Without details, which can have the password.
      _logger.warning('Unable to rate the password. ${error.runtimeType}');
    }
  }

  /// Whether [password] opens [file]. Without the key file, this is also false
  /// for a vault which needs one and was opened with Quick Unlock.
  static bool matches(KdbxFile file, String password) {
    final attempt = KeyFileComposite(
      password: PasswordCredentials(ProtectedValue.fromString(password)),
      keyFile: switch (file.credentials) {
        KeyFileComposite(:final keyFile) => keyFile,
        _ => null,
      },
    );
    return _isCurrent(file, attempt.getHash());
  }

  /// Whether only a key file opens [file].
  static bool isWithoutPassword(KdbxFile file) => switch (file.credentials) {
    KeyFileComposite(:final password) => password == null,
    _ => false,
  };

  static bool _isCurrent(KdbxFile file, Uint8List hash) =>
      ByteUtils.eq(file.credentials.getHash(), hash);
}
