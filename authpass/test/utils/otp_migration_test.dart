import 'dart:convert';

import 'package:authpass/utils/otp_migration.dart';
import 'package:authpass_totp/otpauth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otpauth_migration/generated/GoogleAuthenticatorImport.pb.dart';

void main() {
  test('keeps the type of each exported token', () {
    final import = GoogleAuthenticatorImport();
    for (final type in [
      GoogleAuthenticatorImport_OtpType.OTP_TYPE_TOTP,
      GoogleAuthenticatorImport_OtpType.OTP_TYPE_HOTP,
      GoogleAuthenticatorImport_OtpType.OTP_TYPE_UNSPECIFIED,
    ]) {
      import.otpParameters.add(
        GoogleAuthenticatorImport_OtpParameters()
          ..name = 'sample'
          ..secret = ascii.encode('foo')
          ..type = type
          ..algorithm = GoogleAuthenticatorImport_Algorithm.ALGORITHM_SHA256,
      );
    }
    final data = Uri.encodeQueryComponent(
      base64.encode(import.writeToBuffer()),
    );
    final [time, counter, unknown] = decodeOtpMigration(
      'otpauth-migration://offline?data=$data',
    );
    for (final uri in [time, unknown]) {
      final OtpAuth token = OtpAuth.parse(uri);
      expect(token.label, 'sample');
      expect(token.secret, ascii.encode('foo'));
      expect(token.algorithm, Algorithm.SHA256);
    }
    expect(
      () => OtpAuth.parse(counter),
      throwsA(isA<UnsupportedTokenException>()),
    );
  });

  test('an export without tokens stays empty', () {
    expect(decodeOtpMigration('otpauth-migration://offline?data='), isEmpty);
  });
}
