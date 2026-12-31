import 'package:kdbx/kdbx.dart';

import 'kdbx_totp.dart';
import 'otpauth.dart';
import 'totp.dart';

/// The token of [entry], or null if there is none that a website would take.
///
/// An unreadable token never falls back to another field of the entry, which
/// could belong to a different account. Fewer than six digits means a Steam
/// token, whose codes are not made of digits.
OtpAuth? fillableToken(KdbxEntry entry) {
  try {
    final key = KdbxTotp.preferredField(entry.getString);
    if (key == null) {
      return null;
    }
    // This refuses counter and Steam tokens.
    final token = KdbxTotp.readField(entry.getString, key);
    // Nobody uses a period of more than a day. Times overflow with huge ones.
    return !_isDoubtful(entry.getString(key)?.getText()) &&
            token.digits >= 6 &&
            token.digits <= 10 &&
            token.period <= Duration.secondsPerDay
        ? token
        : null;
  } on FormatException {
    return null;
  }
}

/// Whether a link doesn't say that its token is time-based, or asks for a
/// special way to write the codes. The app can show a code for it anyway, but
/// that is no reason to give it to a website.
bool _isDoubtful(String? saved) {
  if (saved == null || !saved.startsWith('otpauth:')) {
    return false;
  }
  final uri = Uri.parse(saved);
  return uri.host != 'totp' ||
      uri.queryParameters.keys.any((it) => it.toLowerCase() == 'encoder');
}

/// Whether the entry has a token, readable or not, but no password. AutoFill
/// must not offer such an entry as a password.
bool isTokenWithoutPassword(KdbxEntry entry) {
  if (KdbxTotp.preferredField(entry.getString) == null) {
    return false;
  }
  try {
    return (entry.getString(KdbxKeyCommon.PASSWORD)?.getText() ?? '').isEmpty;
  } on FormatException {
    // There is one, even if it can't be read.
    return false;
  }
}

/// The code of [entry] at [now]. Nothing else about the token leaves AuthPass.
String? codeForFill(KdbxEntry entry, DateTime now) {
  final token = fillableToken(entry);
  return token == null ? null : Totp.at(token, now).code;
}
