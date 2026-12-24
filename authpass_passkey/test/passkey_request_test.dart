import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass_passkey/passkey.dart';
import 'package:authpass_passkey/passkey_key.dart';
import 'package:authpass_passkey/passkey_request.dart';
import 'package:authpass_passkey/src/encoding.dart';
import 'package:pointycastle/export.dart' show SHA256Digest;
import 'package:test/test.dart';

import 'vectors.dart';

void main() {
  final passkey = Passkey(
    relyingParty: 'webauthn.io',
    username: 'Test User',
    credentialId: decodeBase64Url(credentialId),
    userHandle: Uint8List.fromList([1, 2, 3]),
    key: PasskeyKey.fromPem(rsaPem),
    backupEligible: false,
  );

  String request({Object? allowed = const <Object>[], Object? rpId}) =>
      jsonEncode({
        'rpId': rpId ?? 'webauthn.io',
        'challenge': getChallenge,
        'allowCredentials': allowed,
        'userVerification': 'required',
      });

  Map<String, Object?> response(String json) =>
      (jsonDecode(json) as Map<String, Object?>)['response']!
          as Map<String, Object?>;

  test('an app receives client data for its verified origin', () async {
    final json = await PasskeyRequest.parse(request()).sign(
      passkey,
      origin: 'https://webauthn.io',
    );
    final fields = response(json);
    expect(fields['clientDataJSON'], getClientData);
    expect(fields['authenticatorData'], authenticatorData);
    expect(fields['signature'], rsaSignature);
    expect(fields['userHandle'], 'AQID');
    expect((jsonDecode(json) as Map<String, Object?>)['id'], credentialId);
  });

  test('a browser hash is signed as given, without client data', () async {
    final hash = SHA256Digest().process(decodeBase64Url(getClientData));
    final fields = response(
      await PasskeyRequest.parse(request()).sign(passkey, clientDataHash: hash),
    );
    expect(fields['signature'], rsaSignature);
    expect(fields['clientDataJSON'], encodeBase64Url(utf8.encode('{}')));
  });

  test('needs exactly one of hash and origin', () {
    final parsed = PasskeyRequest.parse(request());
    expect(() => parsed.sign(passkey), throwsArgumentError);
    expect(
      () => parsed.sign(
        passkey,
        clientDataHash: Uint8List(32),
        origin: 'https://webauthn.io',
      ),
      throwsArgumentError,
    );
  });

  test('respects the site and its list of credentials', () {
    bool accepts(String json) => PasskeyRequest.parse(json).accepts(passkey);
    expect(accepts(request(allowed: null)), isTrue);
    expect(accepts(request(rpId: 'example.com')), isFalse);
    expect(
      accepts(
        request(
          allowed: [
            {'type': 'public-key', 'id': credentialId},
          ],
        ),
      ),
      isTrue,
    );
    final other = request(
      allowed: [
        {'type': 'public-key', 'id': 'AQID'},
      ],
    );
    expect(accepts(other), isFalse);
    expect(
      () => PasskeyRequest.parse(other).sign(passkey, origin: 'https://a'),
      throwsArgumentError,
    );
  });

  test('malformed requests fail without revealing their content', () {
    for (final json in [
      '',
      '[]',
      '{"rpId":"webauthn.io"}',
      '{"rpId":"","challenge":"AQID"}',
      '{"rpId":"webauthn.io","challenge":"not!base64"}',
      request(allowed: 'secret'),
      request(allowed: ['secret']),
      request(
        allowed: [
          {'id': 'not!base64'},
        ],
      ),
    ]) {
      expect(
        () => PasskeyRequest.parse(json),
        throwsA(
          isA<FormatException>().having((e) => e.source, 'source', isNull),
        ),
        reason: json,
      );
    }
  });
}
