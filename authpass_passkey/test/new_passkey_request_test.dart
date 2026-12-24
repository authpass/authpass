import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass_passkey/new_passkey_request.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:authpass_passkey/src/encoding.dart';
import 'package:test/test.dart';

void main() {
  Map<String, Object?> options() => {
    'rp': {'id': 'example.com', 'name': 'Example'},
    'user': {'id': 'AQID', 'name': 'anna', 'displayName': 'Anna'},
    'challenge': 'BAUG',
    'pubKeyCredParams': [
      {'type': 'future', 'alg': 1},
      {'type': 'public-key', 'alg': -257},
      {'type': 'public-key', 'alg': -7},
    ],
  };

  NewPasskeyRequest parse([Map<String, Object?> changes = const {}]) =>
      NewPasskeyRequest.parse(jsonEncode({...options(), ...changes}));

  Map<String, Object?> decode(String json) =>
      jsonDecode(json) as Map<String, Object?>;

  test('takes a request the platform has taken apart', () async {
    NewPasskeyRequest create({
      String rpId = 'example.com',
      List<int> userHandle = const [1, 2, 3],
      List<Uint8List> excluded = const [],
    }) => NewPasskeyRequest(
      rpId: rpId,
      userHandle: Uint8List.fromList(userHandle),
      username: 'anna',
      algorithms: const [-7],
      excluded: excluded,
    );

    final passkey = create().generate(username: 'anna');
    expect(passkey.relyingParty, 'example.com');
    expect(create().isSameAccount(passkey), isTrue);
    expect(create(userHandle: [4]).isSameAccount(passkey), isFalse);
    expect(create().excludes(passkey), isFalse);
    expect(
      create(excluded: [passkey.credentialId]).excludes(passkey),
      isTrue,
    );
    // Without a challenge there is no client data to answer with.
    await expectLater(create().respond(passkey), throwsStateError);
    expect(() => create(rpId: ''), throwsFormatException);
    expect(() => create(userHandle: []), throwsFormatException);
    expect(() => create(userHandle: List.filled(65, 1)), throwsFormatException);
  });

  test('answers with the new passkey', () async {
    final request = parse();
    final passkey = request.generate(username: 'anna');
    expect(passkey.relyingParty, 'example.com');
    expect(passkey.username, 'anna');
    expect(passkey.userHandle, [1, 2, 3]);

    final json = decode(await request.respond(passkey));
    expect(json['id'], encodeBase64Url(passkey.credentialId));
    expect(json['rawId'], json['id']);
    expect(json['clientExtensionResults'], isEmpty);
    final fields = json['response']! as Map<String, Object?>;
    expect(fields['clientDataJSON'], encodeBase64Url(utf8.encode('{}')));
    expect(fields['publicKeyAlgorithm'], -7);
    expect(
      fields['publicKey'],
      encodeBase64Url(await passkey.key.spkiPublicKey()),
    );
    final expected = await passkey.register(userVerified: true);
    expect(
      fields['authenticatorData'],
      encodeBase64Url(expected.authenticatorData),
    );
    expect(
      fields['attestationObject'],
      encodeBase64Url(expected.attestationObject),
    );
  });

  test('an app receives client data for its verified origin', () async {
    final request = parse();
    final json = decode(
      await request.respond(
        request.generate(username: 'anna'),
        origin: 'android:apk-key-hash:abc',
      ),
    );
    final fields = json['response']! as Map<String, Object?>;
    expect(
      utf8.decode(decodeBase64Url(fields['clientDataJSON']! as String)),
      '{"type":"webauthn.create","challenge":"BAUG",'
      '"origin":"android:apk-key-hash:abc","crossOrigin":false}',
    );
  });

  test('says that the passkey is discoverable if asked', () async {
    final request = parse({
      'extensions': {'credProps': true},
    });
    final json = decode(
      await request.respond(request.generate(username: 'anna')),
    );
    expect(json['clientExtensionResults'], {
      'credProps': {'rk': true},
    });
  });

  test('refuses sites that do not accept ES256', () {
    for (final parameters in [
      const <Object>[],
      [
        {'type': 'public-key', 'alg': -257},
      ],
    ]) {
      expect(
        () => parse({
          'pubKeyCredParams': parameters,
        }).generate(username: 'anna'),
        throwsA(isA<PasskeyNotSupportedException>()),
      );
    }
  });

  test('recognizes registered passkeys and accounts', () {
    final passkey = parse().generate(username: 'anna');
    NewPasskeyRequest listing(List<int> id) => parse({
      'excludeCredentials': [
        {'type': 'public-key', 'id': encodeBase64Url(id)},
      ],
    });
    expect(parse().excludes(passkey), isFalse);
    expect(parse({'excludeCredentials': null}).excludes(passkey), isFalse);
    expect(listing([9]).excludes(passkey), isFalse);
    expect(listing(passkey.credentialId).excludes(passkey), isTrue);

    expect(parse().isSameAccount(passkey), isTrue);
    final other = parse({
      'user': {'id': 'AQIE', 'name': 'anna'},
    });
    expect(other.isSameAccount(passkey), isFalse);
    expect(() => other.respond(passkey), throwsArgumentError);
  });

  test('errors never contain the request', () {
    final long = encodeBase64Url(Uint8List(65));
    for (final text in [
      'secret',
      '[]',
      jsonEncode({...options(), 'rp': <String, Object>{}}),
      jsonEncode({
        ...options(),
        'user': {'id': '', 'name': 'secret'},
      }),
      jsonEncode({
        ...options(),
        'user': {'id': long, 'name': 'secret'},
      }),
      jsonEncode({
        ...options(),
        'excludeCredentials': ['secret'],
      }),
      jsonEncode({...options(), 'challenge': '!secret'}),
    ]) {
      expect(
        () => NewPasskeyRequest.parse(text),
        throwsA(
          isA<FormatException>().having(
            (error) => '$error',
            'text',
            isNot(contains('secret')),
          ),
        ),
      );
    }
  });
}
