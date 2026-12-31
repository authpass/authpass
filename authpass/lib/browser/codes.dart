import 'dart:math';

import 'package:authpass_totp/otpauth.dart';

/// Time to return to Chrome and sign in with a code after it is filled.
const _margin = Duration(seconds: 5);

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
