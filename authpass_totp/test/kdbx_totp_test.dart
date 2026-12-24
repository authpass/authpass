import 'dart:typed_data';

import 'package:authpass_totp/kdbx_totp.dart';
import 'package:kdbx/kdbx.dart';
import 'package:test/test.dart';

void main() {
  late KdbxEntry entry;

  setUp(() {
    final file = KdbxFormat().create(
      Credentials(ProtectedValue.fromString('test')),
      'test',
    );
    entry = KdbxEntry.create(file, file.body.rootGroup);
  });

  test('settings and unrelated fields alone do not define a token', () {
    entry.setString(KdbxKey('TOTP Settings'), PlainValue('45;8'));
    entry.setString(KdbxKeyCommon.PASSWORD, PlainValue('MZXW6'));
    expect(KdbxTotp.read(entry), isNull);
    expect(
      () => KdbxTotp.readField(entry.getString, KdbxTotp.otp),
      throwsFormatException,
    );
    expect(
      () => KdbxTotp.readField(entry.getString, KdbxKeyCommon.PASSWORD),
      throwsFormatException,
    );
  });

  test('selects otp before OTPAuth before Tray, or an explicit field', () {
    entry.setString(KdbxKey('TOTP Seed'), ProtectedValue.fromString('MZXW6'));
    entry.setString(KdbxKey('TOTP Settings'), PlainValue('45;8'));
    expect(KdbxTotp.read(entry)!.period, 45);
    entry.setString(KdbxKey('OTPAuth'), PlainValue('key=MZXW6&step=33'));
    expect(KdbxTotp.read(entry)!.period, 33);
    entry.setString(
      KdbxKey('OTP'),
      ProtectedValue.fromString('otpauth://totp/test?secret=MZXW6'),
    );
    expect(KdbxTotp.read(entry)!.period, 30);
    expect(KdbxTotp.readField(entry.getString, KdbxTotp.legacy).period, 33);
    expect(KdbxTotp.readField(entry.getString, KdbxTotp.seed).digits, 8);
  });

  test('unreadable protected fields never expose source bytes', () {
    final invalid = ProtectedValue.fromBinary(Uint8List.fromList([0xff]));
    final sanitized = throwsA(
      isA<FormatException>().having((e) => e.source, 'source', isNull),
    );
    entry.setString(KdbxTotp.settings, invalid);
    entry.setString(KdbxTotp.seed, PlainValue('MZXW6'));
    expect(() => KdbxTotp.read(entry), sanitized);
    entry.setString(KdbxTotp.legacy, PlainValue('key=MZXW6&step=33'));
    expect(KdbxTotp.read(entry)!.period, 33);
    entry.setString(
      KdbxTotp.otp,
      PlainValue('otpauth://totp/test?secret=MZXW6'),
    );
    expect(KdbxTotp.read(entry)!.period, 30);
    entry.setString(KdbxTotp.otp, invalid);
    expect(() => KdbxTotp.read(entry), sanitized);
  });

  test('a broken preferred token never falls through to a stale one', () {
    entry.setString(KdbxTotp.legacy, PlainValue('MZXW6'));
    for (final broken in [' ', 'otpauth://totp/test', '!']) {
      entry.setString(KdbxTotp.otp, ProtectedValue.fromString(broken));
      expect(() => KdbxTotp.read(entry), throwsFormatException);
    }
    expect(KdbxTotp.readField(entry.getString, KdbxTotp.legacy).digits, 6);
  });

  test('an empty field is like a missing one', () {
    for (final empty in [PlainValue(''), ProtectedValue.fromString('')]) {
      entry.setString(KdbxTotp.seed, null);
      entry.setString(KdbxTotp.otp, empty);
      entry.setString(KdbxTotp.legacy, empty);
      expect(KdbxTotp.read(entry), isNull);
      entry.setString(KdbxTotp.seed, ProtectedValue.fromString('MZXW6'));
      expect(KdbxTotp.preferredField(entry.getString), KdbxTotp.seed);
      expect(KdbxTotp.read(entry)!.digits, 6);
    }
  });
}
