import 'package:base32/base32.dart';
import 'package:otp/otp.dart';

import 'otpauth.dart';

/// A code and its progress through the current time step, in whole seconds.
final class Totp {
  const Totp._(this.code, this.elapsed, this.period);

  factory Totp.at(OtpAuth auth, DateTime time) {
    final milliseconds = time.millisecondsSinceEpoch;
    final code = OTP.generateTOTPCodeString(
      base32.encode(auth.secret),
      milliseconds,
      algorithm: auth.algorithm,
      length: auth.digits,
      interval: auth.period,
      // Decode the Base32 secret as-is, without extending short keys.
      isGoogle: true,
    );
    return Totp._(code, (milliseconds ~/ 1000) % auth.period, auth.period);
  }

  final String code;
  final int elapsed;
  final int period;
}
