import 'dart:convert';

import 'package:authpass_totp/otpauth.dart';
import 'package:authpass_totp/totp.dart';
import 'package:test/test.dart';

DateTime _at(int milliseconds) =>
    DateTime.fromMillisecondsSinceEpoch(milliseconds, isUtc: true);

void main() {
  const key = '12345678901234567890';

  group('RFC 6238 Appendix B at 59 seconds', () {
    for (final (algorithm, length, expected) in [
      (Algorithm.SHA1, 20, '94287082'),
      (Algorithm.SHA256, 32, '46119246'),
      (Algorithm.SHA512, 64, '90693936'),
    ]) {
      test(algorithm.name, () {
        final auth = OtpAuth(
          secret: ascii.encode((key * 4).substring(0, length)),
          algorithm: algorithm,
          digits: 8,
        );
        final otp = Totp.at(auth, _at(59000));
        expect(otp.code, expected);
        expect(otp.elapsed, 29);
        expect(otp.period, 30);
        expect(otp.toString(), isNot(contains(expected)));
      });
    }
  });

  test('SHA256 uses the original 20-byte key without extending it', () {
    final auth = OtpAuth.parse(
      'otpauth://totp/test?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ'
      '&algorithm=SHA256&digits=8',
    );
    // HMAC-SHA256 of counter 1 using the RFC 4226 key.
    expect(Totp.at(auth, _at(59000)).code, '32247374');
  });

  test('preserves leading zeroes', () {
    final auth = OtpAuth(secret: ascii.encode(key), digits: 8);
    expect(Totp.at(auth, _at(1111111109000)).code, '07081804');
  });

  test('uses the same custom step for the code and elapsed seconds', () {
    final auth = OtpAuth(secret: ascii.encode(key), period: 45);
    final before = Totp.at(auth, _at(44999));
    final after = Totp.at(auth, _at(45000));
    // RFC 4226 counters zero and one.
    expect(before.code, '755224');
    expect(before.elapsed, 44);
    expect(before.period, 45);
    expect(after.code, '287082');
    expect(after.elapsed, 0);
    expect(after.period, 45);
  });
}
