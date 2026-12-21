import 'package:kdbx/kdbx.dart';

import 'otpauth.dart';

/// KeePass field conventions shared by entry display and code selection.
abstract final class KdbxTotp {
  static final otp = KdbxKey('otp');
  static const legacy = KdbxKeyCommon.OTP;
  static final seed = KdbxKey('TOTP Seed');
  static final settings = KdbxKey('TOTP Settings');

  /// Copy priority. An invalid preferred field must not silently select a
  /// different account's token.
  static final fields = List<KdbxKey>.unmodifiable([otp, legacy, seed]);

  /// Select by presence, independently of which widgets are mounted.
  static KdbxKey? preferredField(KdbxEntry entry) =>
      fields.where((key) => entry.getString(key) != null).firstOrNull;

  /// Returns null if the entry has no TOTP field.
  static OtpAuth? read(KdbxEntry entry) {
    final key = preferredField(entry);
    return key == null ? null : readField(entry, key);
  }

  /// Reads exactly the field being displayed, even if a higher priority
  /// field is present on the same entry.
  static OtpAuth readField(KdbxEntry entry, KdbxKey key) {
    if (!fields.contains(key)) {
      throw const FormatException('Unknown TOTP field');
    }
    return OtpAuth.parse(
      _text(entry, key) ?? '',
      readSettings: () => _text(entry, settings),
    );
  }

  static String? _text(KdbxEntry entry, KdbxKey key) {
    try {
      return entry.getString(key)?.getText();
    } on FormatException {
      // ProtectedValue may include the original bytes in a UTF-8 error.
      throw const FormatException('Invalid TOTP field encoding');
    }
  }
}
