import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_tools/chrome_fill/pairing.dart';
import '../../_tools/chrome_fill/presence.dart';
import '../../_tools/chrome_fill/windows/smoke_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Windows smoke pairing uses the v1 envelope and forgets keys', () async {
    final original = demoChannel;
    addTearDown(() => demoChannel = original);
    demoChannel = WindowsSmokeChannel();
    const origin = 'https://login.example.com:8443';
    final profile = Profile('run', origin, true);
    final signing = await Ed25519().newKeyPair();
    final box = await X25519().newKeyPair();
    final hello = {
      'run': 'run',
      'signing': base64Encode((await signing.extractPublicKey()).bytes),
      'box': base64Encode((await box.extractPublicKey()).bytes),
    };
    final app = (await profile.offer(hello))!;
    final shared = await X25519().sharedSecretKey(
      keyPair: box,
      remotePublicKey: SimplePublicKey(
        base64Decode(app),
        type: KeyPairType.x25519,
      ),
    );
    final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: shared,
      nonce: utf8.encode(
        [
          'AuthPass demo 1',
          'run',
          app,
          hello['signing'],
          hello['box'],
        ].join('\n'),
      ),
      info: utf8.encode('replies'),
    );
    final body = jsonEncode({
      'run': 'run',
      'app': app,
      'origin': origin,
      'step': 'pair',
      'nonce': '11111111-2222-4333-8444-555555555555',
    });
    final signature = base64Encode(
      (await Ed25519().sign(utf8.encode(body), keyPair: signing)).bytes,
    );
    expect(await profile.authorize('$body ', signature), isNull);
    expect(await profile.authorize(body, signature), 'pair');
    expect(await profile.authorize(body, signature), isNull);
    final sealed = await profile.seal(body, {'paired': true});
    final reply = SecretBox.fromConcatenation(
      base64Decode(sealed!),
      nonceLength: 12,
      macLength: 16,
    );
    final bytes = await AesGcm.with256bits().decrypt(
      reply,
      secretKey: key,
      aad: utf8.encode(body),
    );
    expect(jsonDecode(utf8.decode(bytes)), {'paired': true});
    await demoChannel.invokeMethod<bool>('forget');
    await expectLater(profile.seal(body, {}), throwsFormatException);
    expect(
      await demoChannel.invokeMapMethod<String, String>('restore'),
      isEmpty,
    );
  });
}
