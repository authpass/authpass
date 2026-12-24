import 'dart:typed_data';

import 'package:authpass_passkey/client_data.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:authpass_passkey/passkey_key.dart';
import 'package:authpass_passkey/src/encoding.dart';
import 'package:test/test.dart';

import 'vectors.dart';

Passkey _passkey({
  String pem = ecPem,
  bool backupEligible = true,
  bool backedUp = true,
}) => Passkey(
  relyingParty: 'webauthn.io',
  username: 'Test User',
  credentialId: decodeBase64Url(credentialId),
  userHandle: Uint8List.fromList([1, 2, 3]),
  key: PasskeyKey.fromPem(pem),
  backupEligible: backupEligible,
  backedUp: backedUp,
);

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  test(
    'creates the attestation KeePassXC creates, except the AAGUID',
    () async {
      final result = await _passkey().register(userVerified: true);
      expect(
        _hex(result.attestationObject),
        ecAttestation.replaceFirst(keepassXcAaguid, '0' * 32),
      );
      expect(
        _hex(result.attestationObject),
        endsWith(_hex(result.authenticatorData)),
      );
    },
  );

  test('signs authenticator data and client data hash', () async {
    final clientData = ClientData(
      type: ClientDataType.get,
      challenge: decodeBase64Url(getChallenge),
      origin: 'https://webauthn.io',
    );
    final result = await _passkey(pem: rsaPem, backupEligible: false)
        .authenticate(
          rpId: 'webauthn.io',
          clientDataHash: clientData.hash,
          userVerified: true,
        );
    expect(encodeBase64Url(result.authenticatorData), authenticatorData);
    expect(encodeBase64Url(result.signature), rsaSignature);
  });

  group('flags', () {
    Future<int> flags(Passkey passkey, {required bool verified}) async {
      final result = await passkey.authenticate(
        rpId: 'webauthn.io',
        clientDataHash: Uint8List(32),
        userVerified: verified,
      );
      expect(result.authenticatorData.sublist(33), [0, 0, 0, 0]);
      return result.authenticatorData[32];
    }

    test('report verification only when it happened', () async {
      expect(await flags(_passkey(), verified: true), 0x1d);
      expect(await flags(_passkey(), verified: false), 0x19);
      final created = await _passkey().register(userVerified: false);
      expect(created.authenticatorData[32], 0x59);
    });

    test('keep the stored backup state, but never an invalid pair', () async {
      expect(await flags(_passkey(backedUp: false), verified: true), 0x0d);
      expect(
        await flags(_passkey(backupEligible: false), verified: true),
        0x05,
      );
    });
  });

  test('refuses another site and a malformed hash', () {
    final passkey = _passkey();
    for (final rpId in ['io', 'www.webauthn.io', 'WebAuthn.io', '']) {
      expect(
        () => passkey.authenticate(
          rpId: rpId,
          clientDataHash: Uint8List(32),
          userVerified: true,
        ),
        throwsArgumentError,
      );
      expect(passkey.matches(rpId), isFalse);
    }
    expect(
      () => passkey.authenticate(
        rpId: 'webauthn.io',
        clientDataHash: Uint8List(31),
        userVerified: true,
      ),
      throwsArgumentError,
    );
  });

  test('matches allowed credentials and existing accounts', () {
    final passkey = _passkey();
    expect(passkey.matches('webauthn.io'), isTrue);
    expect(
      passkey.matches(
        'webauthn.io',
        allowed: [
          [1],
          decodeBase64Url(credentialId),
        ],
      ),
      isTrue,
    );
    expect(
      passkey.matches(
        'webauthn.io',
        allowed: [
          [1],
        ],
      ),
      isFalse,
    );
    expect(passkey.isSameAccount('webauthn.io', [1, 2, 3]), isTrue);
    expect(passkey.isSameAccount('webauthn.io', [1, 2]), isFalse);
    expect(passkey.isSameAccount('example.com', [1, 2, 3]), isFalse);
  });

  test('generates only for sites that accept ES256', () {
    Passkey generate(List<int> algorithms) => Passkey.generate(
      relyingParty: 'example.com',
      username: 'user',
      userHandle: Uint8List.fromList([1]),
      algorithms: algorithms,
    );
    final passkey = generate([-257, -7]);
    expect(passkey.key.algorithm, PasskeyAlgorithm.es256);
    expect(passkey.credentialId, hasLength(32));
    expect(passkey.credentialId, isNot(generate([-7]).credentialId));
    for (final algorithms in [
      <int>[],
      [-257, -8],
    ]) {
      expect(
        () => generate(algorithms),
        throwsA(isA<PasskeyNotSupportedException>()),
      );
    }
  });

  test('rejects ids outside the WebAuthn limits', () {
    Passkey create({int id = 32, int handle = 1, String rpId = 'a.example'}) =>
        Passkey(
          relyingParty: rpId,
          username: '',
          credentialId: Uint8List(id),
          userHandle: Uint8List(handle),
          key: PasskeyKey.fromPem(ecPem),
        );
    create(id: 1023, handle: 64);
    expect(() => create(id: 0), throwsFormatException);
    expect(() => create(id: 1024), throwsFormatException);
    expect(() => create(handle: 0), throwsFormatException);
    expect(() => create(handle: 65), throwsFormatException);
    expect(() => create(rpId: ''), throwsFormatException);
  });

  group('client data', () {
    test('is byte for byte what KeePassXC sends', () {
      ClientData build(ClientDataType type, String challenge) => ClientData(
        type: type,
        challenge: decodeBase64Url(challenge),
        origin: 'https://webauthn.io',
      );
      expect(
        encodeBase64Url(build(ClientDataType.get, getChallenge).json),
        getClientData,
      );
      expect(
        encodeBase64Url(build(ClientDataType.create, createChallenge).json),
        createClientData,
      );
    });

    test('escapes as the specification requires', () {
      final data = ClientData(
        type: ClientDataType.get,
        challenge: const [],
        origin: 'a"b\\c\nü',
      );
      expect(
        String.fromCharCodes(data.json),
        contains(
          r'"origin":"a\"b\\c\u000a'
          '\u00c3\u00bc"',
        ),
      );
    });
  });
}
