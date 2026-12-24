import 'dart:convert';

import 'package:authpass/browser/pairing.dart';
import 'package:authpass/browser/presence.dart';
import 'package:authpass/browser/windows/channel.dart';
import 'package:authpass/browser/windows/security.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStore implements PairingStore {
  String? record;

  @override
  String? read() => record;

  @override
  bool write(String value) {
    record = value;
    return true;
  }

  @override
  bool clear({required bool failDelete}) {
    record = failDelete ? 'revoked' : null;
    return !failDelete;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Windows smoke pairing uses the v2 envelope and forgets keys', () async {
    final original = demoChannel;
    addTearDown(() => demoChannel = original);
    final store = _MemoryStore();
    demoChannel = WindowsChannel(store, simulated: true);
    const origin = 'https://login.example.com:8443';
    final profile = Profile('run', origin, true);
    final signing = await Ed25519().newKeyPair();
    final box = await X25519().newKeyPair();
    final commitment = (await profile.commit())!;
    final hello = {
      'run': 'run',
      'commitment': commitment,
      'signing': base64Encode((await signing.extractPublicKey()).bytes),
      'box': base64Encode((await box.extractPublicKey()).bytes),
    };
    // A failed offer must not reveal the key.
    for (final wrong in [
      {'commitment': base64Encode(List.filled(32, 0))},
      {'run': 'other'},
      {'box': base64Encode(List.filled(31, 9))},
    ]) {
      await expectLater(
        demoChannel.invokeMethod<Object>('offer', {...hello, ...wrong}),
        throwsFormatException,
      );
    }
    final app = (await profile.offer(hello))!;
    final promise = await Sha256().hash(
      utf8.encode(['AuthPass pairing 2', 'run', app].join('\n')),
    );
    expect(commitment, base64Encode(promise.bytes));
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
          'AuthPass demo 2',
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
    expect(store.record, isNull);
    final grant = {
      'app': app,
      'configured': 'true',
      'frequency': 'every',
      'scope': 'personal',
      'files': 'pin',
    };
    expect(await demoChannel.invokeMethod<bool>('remember', grant), isTrue);
    final real = WindowsChannel(store, simulated: false);
    await expectLater(
      real.invokeMethod<void>('simulate', 'deny'),
      throwsFormatException,
    );
    await expectLater(
      real.invokeMethod<Object>('restore'),
      throwsFormatException,
    );
    demoChannel = WindowsChannel(store, simulated: true);
    expect(await demoChannel.invokeMapMethod<String, String>('restore'), grant);
    expect(
      await demoChannel.invokeMethod<bool>('verify', {
        'app': app,
        'body': body,
        'signature': signature,
      }),
      isTrue,
    );
    final restored = await profile.seal(body, {'locked': true});
    expect(
      await AesGcm.with256bits().decrypt(
        SecretBox.fromConcatenation(
          base64Decode(restored!),
          nonceLength: 12,
          macLength: 16,
        ),
        secretKey: key,
        aad: utf8.encode(body),
      ),
      utf8.encode('{"locked":true}'),
    );
    await demoChannel.invokeMethod<void>('simulate', 'fail-delete');
    expect(await demoChannel.invokeMethod<bool>('forget'), isFalse);
    demoChannel = WindowsChannel(store, simulated: true);
    await expectLater(
      demoChannel.invokeMethod<Object>('restore'),
      throwsFormatException,
    );
    await demoChannel.invokeMethod<bool>('forget');
    await expectLater(profile.seal(body, {}), throwsFormatException);
    expect(
      await demoChannel.invokeMapMethod<String, String>('restore'),
      isEmpty,
    );
  });

  test('Windows forgets a key that nobody used', () async {
    final channel = WindowsChannel(_MemoryStore(), simulated: true);
    Future<String?> commit() =>
        channel.invokeMethod<String>('commit', {'run': 'run'});
    final first = await commit();
    final offer = {
      'run': 'run',
      'commitment': first!,
      'signing': base64Encode(List.filled(32, 9)),
      'box': base64Encode(List.filled(32, 9)),
    };
    await channel.invokeMethod<bool>('forget');
    await expectLater(
      channel.invokeMethod<Object>('offer', offer),
      throwsFormatException,
    );
    // Cancelling while the key is made must not leave it behind.
    final late = expectLater(commit(), throwsFormatException);
    await channel.invokeMethod<bool>('forget');
    await late;
    expect(await commit(), isNot(first));
  });
}
