import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:authpass_passkey/passkey_key.dart';
import 'package:authpass_passkey/src/der.dart';
import 'package:authpass_passkey/src/encoding.dart';
import 'package:pointycastle/export.dart';
import 'package:test/test.dart';

import 'vectors.dart';

String _pem(List<int> der) =>
    '-----BEGIN PRIVATE KEY-----\n${base64.encode(der)}\n'
    '-----END PRIVATE KEY-----';

String _compact(String pem) => pem.replaceAll(RegExp(r'\s'), '');

Future<bool> _verifyP256(
  PasskeyKey key,
  Uint8List message,
  Uint8List der,
) async {
  final spki = await key.spkiPublicKey();
  final domain = ECCurve_prime256v1();
  final point = domain.curve.decodePoint(spki.sublist(spki.length - 65));
  final signature = DerReader(der).readSequence();
  final verifier = ECDSASigner(SHA256Digest())
    ..init(false, PublicKeyParameter(ECPublicKey(point, domain)));
  return verifier.verifySignature(
    message,
    ECSignature(signature.readInteger(), signature.readInteger()),
  );
}

void main() {
  test('reads the EC key KeePassXC writes and writes it back unchanged', () {
    final key = PasskeyKey.fromPem(ecPem);
    expect(key.algorithm, PasskeyAlgorithm.es256);
    expect(_compact(key.toPem()), _compact(ecPem));
  });

  test('signs verifiable ES256', () async {
    final key = PasskeyKey.fromPem(ecPem);
    final message = Uint8List.fromList(utf8.encode('message'));
    final signature = await key.sign(message);
    expect(await _verifyP256(key, message, signature), isTrue);
    final other = Uint8List.fromList(utf8.encode('other'));
    expect(await _verifyP256(key, other, signature), isFalse);
  });

  test('generated keys differ and survive a round trip', () async {
    final key = PasskeyKey.generate();
    final copy = PasskeyKey.fromPem(key.toPem());
    expect(key.toPem(), isNot(PasskeyKey.generate().toPem()));
    expect(await copy.cosePublicKey(), await key.cosePublicKey());
    final message = Uint8List.fromList([1, 2, 3]);
    expect(await _verifyP256(key, message, await copy.sign(message)), isTrue);
  });

  test('never generates a key outside the curve order', () {
    final key = PasskeyKey.generate(random: _HighThenOne());
    expect(key.toPem(), PasskeyKey.fromPem(key.toPem()).toPem());
  });

  test('keeps leading zeros of small EC keys', () {
    final secret = Uint8List(32)..[31] = 5;
    final template = base64.decode(
      _compact(ecPem)
          .replaceAll('-----BEGINPRIVATEKEY-----', '')
          .replaceAll('-----ENDPRIVATEKEY-----', ''),
    )..setRange(36, 68, secret);
    final der = DerReader(
      base64.decode(
        _compact(PasskeyKey.fromPem(_pem(template)).toPem())
            .replaceAll('-----BEGINPRIVATEKEY-----', '')
            .replaceAll('-----ENDPRIVATEKEY-----', ''),
      ),
    ).readSequence();
    expect(der.readInteger(), BigInt.zero);
    der.readSequence();
    final inner = DerReader(der.read(DerTag.octetString)).readSequence();
    expect(inner.readInteger(), BigInt.one);
    expect(inner.read(DerTag.octetString), secret);
  });

  test('matches the RS256 signature of KeePassXC', () async {
    final key = PasskeyKey.fromPem(rsaPem);
    expect(key.algorithm, PasskeyAlgorithm.rs256);
    expect(_compact(key.toPem()), _compact(rsaPem));
    final signature = await key.sign(
      concatBytes([
        decodeBase64Url(authenticatorData),
        SHA256Digest().process(decodeBase64Url(getClientData)),
      ]),
    );
    expect(encodeBase64Url(signature), rsaSignature);
  });

  test('matches RFC 8032 test 2 for Ed25519', () async {
    // The key is wrapped as described in RFC 8410.
    final key = PasskeyKey.fromPem(
      _pem(
        _hex(
          '302e020100300506032b6570042204204ccd089b28ff96da9db6c346ec114e0f'
          '5b8a319f35aba624da8cf6ed4fb8a6fb',
        ),
      ),
    );
    expect(key.algorithm, PasskeyAlgorithm.ed25519);
    expect(
      await key.sign(_hex('72')),
      _hex(
        '92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da'
        '085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00',
      ),
    );
    expect(
      await key.cosePublicKey(),
      _hex(
        'a401010327200621'
        '58203d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c',
      ),
    );
    expect(PasskeyKey.fromPem(key.toPem()).toPem(), key.toPem());
  });

  test('an RSA key whose numbers do not fit is damaged', () {
    final der = base64.decode(
      _compact(rsaPem)
          .replaceAll('-----BEGINPRIVATEKEY-----', '')
          .replaceAll('-----ENDPRIVATEKEY-----', ''),
    );
    final info = DerReader(der).readSequence()
      ..readInteger()
      ..readSequence();
    final numbers = DerReader(info.read(DerTag.octetString)).readSequence()
      ..readInteger()
      ..readInteger()
      ..readInteger();
    final exponent = bigIntToBytes(numbers.readInteger());
    final start = [
      for (var i = 0; i <= der.length - exponent.length; i++) ...[
        if (equalBytes(der.sublist(i, i + exponent.length), exponent)) ...[i],
      ],
    ].single;
    // An even one has no inverse.
    der[start + exponent.length - 1] &= 0xfe;
    expect(() => PasskeyKey.fromPem(_pem(der)), throwsFormatException);
  });

  test('damaged keys fail without revealing their content', () {
    final sanitized = throwsA(
      isA<FormatException>().having((e) => e.source, 'source', isNull),
    );
    final der = base64.decode(
      _compact(ecPem)
          .replaceAll('-----BEGINPRIVATEKEY-----', '')
          .replaceAll('-----ENDPRIVATEKEY-----', ''),
    );
    for (final pem in [
      '',
      'secret',
      '-----BEGIN PRIVATE KEY-----END PRIVATE KEY-----',
      '-----BEGIN PRIVATE KEY----------END PRIVATE KEY-----',
      ecPem.replaceFirst('MIGH', 'M!GH'),
      ecPem.replaceAll('PRIVATE KEY', 'EC PRIVATE KEY'),
      for (var length = 0; length < 68; length++) ...[
        _pem(der.sublist(0, length)),
      ],
      // A zero key, and a different curve.
      _pem([...der]..fillRange(36, 68, 0)),
      _pem([...der]..[25] = 8),
    ]) {
      expect(() => PasskeyKey.fromPem(pem), sanitized);
    }
  });

  test('describes keys without their content', () {
    expect('${PasskeyKey.fromPem(ecPem)}', 'PasskeyKey(es256)');
  });
}

Uint8List _hex(String text) => Uint8List.fromList([
  for (var i = 0; i < text.length; i += 2) ...[
    int.parse(text.substring(i, i + 2), radix: 16),
  ],
]);

/// Yields 32 bytes of 0xff, which is above the curve order, and then ones.
final class _HighThenOne implements Random {
  var _count = 0;

  @override
  int nextInt(int max) => _count++ < 32 ? max - 1 : 1;

  @override
  bool nextBool() => throw UnimplementedError();

  @override
  double nextDouble() => throw UnimplementedError();
}
