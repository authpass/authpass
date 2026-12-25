import 'dart:math';

import 'package:authpass_totp/kdbx_totp.dart';
import 'package:authpass_totp/otpauth.dart';
import 'package:authpass_totp/totp.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Time to return to Chrome and sign in with a code after it is filled.
const _margin = Duration(seconds: 5);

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
@NonNls
bool _isDoubtful(String? saved) {
  if (saved == null || !saved.startsWith('otpauth:')) {
    return false;
  }
  final uri = Uri.parse(saved);
  return uri.host != 'totp' ||
      uri.queryParameters.keys.any((it) => it.toLowerCase() == 'encoder');
}

/// How long to wait before filling a code, so that it doesn't expire before
/// anybody can use it. Zero if the code at [now] is still good.
Duration codeDelay(OtpAuth token, DateTime now) {
  final period = Duration(seconds: token.period);
  final left =
      period -
      Duration(
        milliseconds: now.millisecondsSinceEpoch % period.inMilliseconds,
      );
  // A very short period would otherwise never leave enough time.
  final margin = min(_margin.inMilliseconds, period.inMilliseconds ~/ 2);
  return left.inMilliseconds < margin ? left : Duration.zero;
}

/// The code of [entry] at [now]. Nothing else about the token leaves AuthPass.
String? codeForFill(KdbxEntry entry, DateTime now) {
  final token = fillableToken(entry);
  return token == null ? null : Totp.at(token, now).code;
}
