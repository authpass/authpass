import 'dart:convert';

import 'package:authpass_totp/otpauth.dart';
import 'package:test/test.dart';

void main() {
  test('import and export an escaped label and a padded secret', () {
    final auth = OtpAuth.fromInput(
      'otpauth://totp/A%2FB%20C?secret=mzxw6%3D%3D%3D'
      '&algorithm=SHA512&digits=8&period=45',
    );
    expect(auth.label, 'A/B C');
    expect(auth.secret, ascii.encode('foo'));
    expect(auth.algorithm, Algorithm.SHA512);
    expect(auth.digits, 8);
    expect(auth.period, 45);
    final uri = auth.toUri();
    expect(uri.pathSegments, ['A/B C']);
    expect(uri.queryParameters, {
      'secret': 'MZXW6===',
      'algorithm': 'SHA512',
      'digits': '8',
      'period': '45',
    });
    expect(OtpAuth.parse(uri.toString()).toUri(), uri);
    expect(auth.toString(), isNot(contains('MZXW6')));
  });

  test('names are read in any case, and algorithms in any usual form', () {
    for (final MapEntry(key: name, value: algorithm) in {
      '': Algorithm.SHA1,
      'sha1': Algorithm.SHA1,
      'HmacSHA1': Algorithm.SHA1,
      'sha256': Algorithm.SHA256,
      'Sha256': Algorithm.SHA256,
      'HMAC-SHA-256': Algorithm.SHA256,
      'sha-512': Algorithm.SHA512,
    }.entries) {
      for (final token in [
        'otpauth://totp/a?secret=MZXW6&algorithm=$name',
        'otpauth://totp/a?Secret=MZXW6&Algorithm=$name',
        'key=MZXW6&otpHashMode=$name',
        // Naming it twice changes nothing.
        'otpauth://totp/a?secret=MZXW6&algorithm=$name&Algorithm=$name',
        'key=MZXW6&otpHashMode=$name&otpHashMode=${algorithm.name}',
      ]) {
        expect(OtpAuth.parse(token).algorithm, algorithm, reason: token);
      }
    }
    final auth = OtpAuth.parse(
      'otpauth://TOTP/a?SECRET=MZXW6&Digits=8&Period=60',
    );
    expect(auth.digits, 8);
    expect(auth.period, 60);
  });

  test('a token that needs other codes is unsupported, not invalid', () {
    for (final token in [
      'otpauth://hotp/PRIVATE?secret=MZXW6&counter=1',
      'otpauth://HOTP/PRIVATE?secret=MZXW6',
      'otpauth:hotp/PRIVATE?secret=MZXW6',
      'otpauth:///hotp/PRIVATE?secret=MZXW6',
      'otpauth://steam/PRIVATE?secret=MZXW6',
      'otpauth://totp/PRIVATE?secret=MZXW6&encoder=steam',
      'otpauth://totp/PRIVATE?secret=MZXW6&Encoder=Steam&encoder=',
      'otpauth://totp/PRIVATE?secret=MZXW6&algorithm=MD5',
      'otpauth://totp/PRIVATE?secret=MZXW6&algorithm=PRIVATE',
      'otpauth://totp/PRIVATE?secret=MZXW6&algorithm=SHA1&algorithm=SHA256',
      'otpauth://totp/PRIVATE?secret=MZXW6&algorithm=SHA1&Algorithm=sha512',
      'key=MZXW6&otpHashMode=Sha1&otpHashMode=Sha256',
      'key=MZXW6&type=Hotp&counter=1',
      'type=hotp&key=MZXW6',
      'key=MZXW6&type=hotp&type=totp',
      'key=MZXW6&type=Steam',
      'key=MZXW6&encoder=Steam',
      'key=MZXW6&encoding=Hex',
      'key=MZXW6&otpHashMode=PRIVATE',
    ]) {
      final unsupported = throwsA(
        isA<UnsupportedTokenException>()
            .having((e) => e.source, 'source', isNull)
            .having((e) => e.toString(), 'message', isNot(contains('PRIVATE'))),
      );
      expect(() => OtpAuth.parse(token), unsupported, reason: token);
    }
    expect(
      () => OtpAuth.fromInput('otpauth://hotp/a?secret=MZXW6'),
      throwsA(isA<UnsupportedTokenException>()),
    );
    expect(
      () => OtpAuth.parse('MZXW6', readSettings: () => '30;S'),
      throwsA(isA<UnsupportedTokenException>()),
    );
  });

  test('odd tokens whose codes were right keep working', () {
    for (final token in [
      'otpauth:totp/a?secret=MZXW6',
      'otpauth:///a?secret=MZXW6',
      'otpauth://example/a?secret=MZXW6',
      'otpauth://totp/hotp?secret=MZXW6',
      'otpauth://totp/a?secret=MZXW6&encoder=&counter=1&issuer=Steam',
      'key=MZXW6&type=&encoding=Base32&encoder=Totp',
      'otpauth://totp/a?secret=MZXW6&Secret=&digits=6&Digits=&period=',
      'key=MZXW6&KEY=&size=6&Size=&step=',
    ]) {
      expect(OtpAuth.parse(token).secret, ascii.encode('foo'), reason: token);
    }
  });

  test('URI defaults ignore Tray settings', () {
    final auth = OtpAuth.parse(
      'otpauth://totp?secret=MZXW6',
      readSettings: () => fail('Unexpected settings read'),
    );
    expect(auth.label, isEmpty);
    expect(auth.algorithm, Algorithm.SHA1);
    expect(auth.digits, 6);
    expect(auth.period, 30);
  });

  test('KeeOTP accepts unpadded keys and optional step and size', () {
    final auth = OtpAuth.parse(
      'key=mzxw6&size=12&step=33&type=Totp&counter=3',
      readSettings: () => fail('Unexpected settings read'),
    );
    expect(auth.secret, ascii.encode('foo'));
    expect(auth.digits, 12);
    expect(auth.period, 33);
    expect(
      OtpAuth.parse('key=MZXW6===').toUri(),
      OtpAuth.fromInput('MZXW6').toUri(),
    );
  });

  test('TrayTOTP tolerates whitespace, missing and partial settings', () {
    const seed = 'mZ x\tw6\n';
    expect(OtpAuth.fromInput(seed).secret, ascii.encode('foo'));
    expect(OtpAuth.parse(seed, readSettings: () => '').period, 30);
    expect(OtpAuth.parse(seed, readSettings: () => '60').digits, 6);
    final auth = OtpAuth.parse(seed, readSettings: () => '60;7;ignored');
    expect(auth.period, 60);
    expect(auth.digits, 7);
  });

  test('only a whole key parameter selects KeeOTP', () {
    final bare = OtpAuth.parse('aaaakey=', readSettings: () => '45;8');
    expect(bare.secret, OtpAuth.fromInput('AAAAKEY=').secret);
    expect(bare.period, 45);
    expect(OtpAuth.parse('step=60&key=aaaakey=').period, 60);
  });

  test('rejects malformed seeds before decoding any prefix', () {
    for (final seed in [
      'MZXW6=AB',
      'MZXW6YTBZ',
      'MZX',
      'MZXW6Y',
      'MZXW6==',
      'MZXW6YTB========',
      'MZXW6YTß',
    ]) {
      expect(() => OtpAuth.fromInput(seed), throwsFormatException);
      expect(() => OtpAuth.parse(seed), throwsFormatException);
      expect(() => OtpAuth.parse('key=$seed'), throwsFormatException);
      expect(
        () => OtpAuth.parse('otpauth://totp/test?secret=$seed'),
        throwsFormatException,
      );
    }
  });

  test('malformed data never appears in parse errors', () {
    final sanitized = throwsA(
      isA<FormatException>()
          .having((e) => e.source, 'source', isNull)
          .having((e) => e.toString(), 'message', isNot(contains('PRIVATE'))),
    );
    for (final input in [
      '',
      '   ',
      'PRIVATE!',
      'otpauth://totp/PRIVATE',
      'otpauth://totp/PRIVATE?secret=',
      'otpauth://[PRIVATE?secret=MZXW6',
      'otpauth://totp/PRIVATE?secret=MZXW6&digits=PRIVATE',
      'otpauth://totp/PRIVATE?secret=MZXW6&period=0',
      'key=PRIVATE%',
      'key=MZXW6&size=-1',
      'key=MZXW6&size=999999999',
      'key=MZXW6&step=PRIVATE',
      'otherkey=PRIVATE',
    ]) {
      expect(() => OtpAuth.parse(input), sanitized);
    }
    expect(
      () => OtpAuth.parse('MZXW6', readSettings: () => '30;PRIVATE'),
      sanitized,
    );
  });
}
