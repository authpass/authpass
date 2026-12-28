import 'dart:typed_data';

import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:authpass_passkey/waiting_passkey.dart';
import 'package:kdbx/kdbx.dart';
import 'package:test/test.dart';

void main() {
  final passkey = Passkey.generate(
    relyingParty: 'example.com',
    username: 'ann',
    userHandle: Uint8List.fromList([1, 2, 3]),
    algorithms: const [-7],
  );
  final secret = WaitingPasskey.newSecret();
  final vault = KdbxFormat().create(
    Credentials(ProtectedValue.fromString('synthetic')),
    'Private',
  );

  Future<(Uint8List, KdbxEntry)> seal() => WaitingPasskey.seal(
    passkey,
    vault: vault,
    secret: secret,
    origin: 'ios',
  );

  test('reads back the same passkey, only with its key', () async {
    final (bytes, sealed) = await seal();
    final entry = await WaitingPasskey.open(bytes, secret: secret);
    expect(entry.uuid, sealed.uuid);
    final read = KdbxPasskey.read(entry)!;
    expect(read.credentialId, passkey.credentialId);
    expect(read.userHandle, passkey.userHandle);
    expect(read.key.toPem(), passkey.key.toPem());
    final changed = Uint8List.fromList(bytes);
    changed[bytes.length ~/ 2] ^= 1;
    for (final (content, key) in [
      (bytes, WaitingPasskey.newSecret()),
      (changed, secret),
      (bytes.sublist(0, bytes.length ~/ 2), secret),
      (Uint8List(0), secret),
    ]) {
      await expectLater(
        WaitingPasskey.open(content, secret: key),
        throwsA(
          isA<FormatException>().having((e) => e.source, 'source', isNull),
        ),
      );
    }
  });

  test('refuses a short key', () async {
    await expectLater(
      WaitingPasskey.seal(
        passkey,
        vault: vault,
        secret: Uint8List(16),
        origin: 'ios',
      ),
      throwsFormatException,
    );
  });

  test('every file has another key and does not need Argon2', () async {
    expect(WaitingPasskey.newSecret(), isNot(secret));
    final (_, entry) = await seal();
    expect(
      KeyEncrypterKdf.kdfTypeFor(entry.file.header.readKdfParameters),
      KdfType.Aes,
    );
  });

  test('knows its vault, also in a copy', () async {
    final (bytes, _) = await seal();
    final waiting = await WaitingPasskey.open(bytes, secret: secret);
    final copy = await KdbxFormat().read(
      await vault.save(),
      Credentials(ProtectedValue.fromString('synthetic')),
    );
    expect(WaitingPasskey.isFor(copy, waiting), isTrue);
    final other = KdbxFormat().create(
      Credentials(ProtectedValue.fromString('synthetic')),
      'Private',
    );
    expect(WaitingPasskey.isFor(other, waiting), isFalse);
  });

  test('copies everything into the vault and finds it there', () async {
    final (bytes, _) = await seal();
    final waiting = await WaitingPasskey.open(bytes, secret: secret);
    final other = KdbxEntry.create(vault, vault.body.rootGroup);
    vault.body.rootGroup.addEntry(other);
    expect(WaitingPasskey.isIn(vault, waiting), isFalse);

    final entry = KdbxEntry.create(vault, vault.body.rootGroup);
    vault.body.rootGroup.addEntry(entry);
    WaitingPasskey.copy(waiting, entry);
    expect(KdbxPasskey.read(entry)!.key.toPem(), passkey.key.toPem());
    expect(entry.getString(KdbxPasskey.origin)?.getText(), 'ios');
    expect(entry.getString(KdbxKeyCommon.TITLE)?.getText(), 'example.com');
    expect(
      entry.getString(KdbxPasskey.privateKey),
      isA<ProtectedValue>(),
    );
    expect(WaitingPasskey.isIn(vault, waiting), isTrue);
    vault.deleteEntry(entry);
    expect(WaitingPasskey.isIn(vault, waiting), isTrue);
  });
}
