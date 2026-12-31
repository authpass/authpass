import 'package:authpass_totp/fillable_code.dart';
import 'package:kdbx/kdbx.dart';
import 'package:test/test.dart';

/// The public test secret of RFC 6238.
const _secret = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';
const _uri = 'otpauth://totp/sample?secret=$_secret';

DateTime _at(int milliseconds) =>
    DateTime.fromMillisecondsSinceEpoch(milliseconds, isUtc: true);

void main() {
  late KdbxFile file;

  setUp(() {
    file = KdbxFormat().create(
      Credentials(ProtectedValue.fromString('synthetic')),
      'Test',
    );
  });
  tearDown(() => file.dispose());

  KdbxEntry entry(Map<String, String> fields) {
    final entry = KdbxEntry.create(file, file.body.rootGroup);
    for (final MapEntry(:key, :value) in fields.entries) {
      entry.setString(KdbxKey(key), ProtectedValue.fromString(value));
    }
    return entry;
  }

  test('fills the current code of each supported field', () {
    for (final fields in [
      {'otp': _uri},
      {'OTPAuth': _uri},
      {'otp': 'key=$_secret'},
      {'otp': 'key=$_secret&type=Totp&step=30&size=6'},
      {'TOTP Seed': _secret, 'TOTP Settings': '30;6'},
    ]) {
      expect(codeForFill(entry(fields), _at(59000)), '287082');
      expect(codeForFill(entry(fields), _at(60000)), '359152');
    }
    expect(
      codeForFill(entry({'otp': '$_uri&digits=8'}), _at(59000)),
      '94287082',
    );
  });

  test('an unreadable token never falls back to another field', () {
    final broken = entry({
      'otp': 'otpauth://totp/sample?secret=!',
      'OTPAuth': _uri,
      'TOTP Seed': _secret,
    });
    expect(fillableToken(broken), isNull);
    expect(codeForFill(broken, _at(0)), isNull);
  });

  test('offers no Steam token, counter token or missing token', () {
    for (final fields in [
      <String, String>{},
      {'otp': ''},
      {'otp': '$_uri&digits=5'},
      {'otp': '$_uri&digits=5&encoder=steam'},
      {'TOTP Seed': _secret, 'TOTP Settings': '30;S'},
      {'otp': '$_uri&encoder=steam'},
      {'otp': 'otpauth://steam/sample?secret=$_secret'},
      {'otp': 'otpauth://hotp/sample?secret=$_secret&counter=1'},
      {'otp': 'otpauth:hotp/sample?secret=$_secret&counter=1'},
      {'otp': 'key=$_secret&type=Hotp&counter=1'},
      {'otp': 'type=hotp&key=$_secret&counter=1'},
      {'otp': 'key=$_secret&Type=Hotp&counter=1'},
      {'otp': 'key=$_secret&type=hotp&type=totp&counter=1'},
      {'otp': '$_uri&Encoder=steam'},
      {'otp': 'otpauth://example/sample?secret=$_secret'},
      {'otp': 'otpauth:totp/sample?secret=$_secret'},
      {'otp': '$_uri&encoder=unknown'},
      {'otp': '$_uri&algorithm=SHA1&algorithm=SHA256'},
      {'otp': '$_uri&algorithm=MD5'},
      {'otp': 'key=$_secret&encoding=Hex'},
    ]) {
      expect(fillableToken(entry(fields)), isNull, reason: '${fields.keys}');
    }
  });

  test('knows an entry which only has a token', () {
    for (final (fields, expected) in [
      ({'otp': _uri}, true),
      ({'otp': 'broken', 'Password': ''}, true),
      ({'otp': _uri, 'Password': 'made up'}, false),
      ({'Password': ''}, false),
      ({'otp': ''}, false),
    ]) {
      expect(isTokenWithoutPassword(entry(fields)), expected);
    }
  });

  test('offers no token with a period that nobody uses', () {
    expect(fillableToken(entry({'otp': '$_uri&period=86400'})), isNotNull);
    for (final period in ['86401', '288230376151711744']) {
      for (final fields in [
        {'otp': '$_uri&period=$period'},
        {'otp': 'key=$_secret&step=$period'},
        {'TOTP Seed': _secret, 'TOTP Settings': '$period;6'},
      ]) {
        expect(fillableToken(entry(fields)), isNull, reason: period);
      }
    }
  });
}
