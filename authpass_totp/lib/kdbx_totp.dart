import 'package:kdbx/kdbx.dart';

import 'otpauth.dart';

/// Reads a stored entry or the editor's draft without copying its secrets.
typedef KdbxFieldReader = StringValue? Function(KdbxKey key);

/// KeePass field conventions shared by entry display and code selection.
abstract final class KdbxTotp {
  static final otp = KdbxKey('otp');
  static const legacy = KdbxKeyCommon.OTP;
  static final seed = KdbxKey('TOTP Seed');
  static final settings = KdbxKey('TOTP Settings');

  /// Copy priority. An invalid preferred field must not silently select a
  /// different account's token.
  static final fields = List<KdbxKey>.unmodifiable([otp, legacy, seed]);

  /// Whether [value] is anything but missing or empty. It can be invalid.
  static bool hasValue(StringValue? value) => switch (value) {
    ProtectedValue() => value.valueLength > 0,
    PlainValue() => value.text?.isNotEmpty ?? false,
    _ => false,
  };

  /// Select by presence, independently of which widgets are mounted. Like a
  /// removed field, an empty one holds no token.
  static KdbxKey? preferredField(KdbxFieldReader getString) =>
      fields.where((key) => hasValue(getString(key))).firstOrNull;

  /// Returns null if the entry has no TOTP field, or only empty ones.
  static OtpAuth? read(KdbxEntry entry) {
    final key = preferredField(entry.getString);
    return key == null ? null : readField(entry.getString, key);
  }

  /// Reads exactly the field being displayed, even if a higher priority
  /// field is present on the same entry.
  static OtpAuth readField(KdbxFieldReader getString, KdbxKey key) {
    if (!fields.contains(key)) {
      throw const FormatException('Unknown TOTP field');
    }
    return OtpAuth.parse(
      _text(getString(key)) ?? '',
      readSettings: () => _text(getString(settings)),
    );
  }

  static String? _text(StringValue? value) {
    try {
      return value?.getText();
    } on FormatException {
      // ProtectedValue may include the original bytes in a UTF-8 error.
      throw const FormatException('Invalid TOTP field encoding');
    }
  }
}
