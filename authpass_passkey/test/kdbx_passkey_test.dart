import 'dart:typed_data';

import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:authpass_passkey/src/encoding.dart';
import 'package:kdbx/kdbx.dart';
import 'package:test/test.dart';

import 'vectors.dart';

void main() {
  late KdbxFile file;
  late KdbxEntry entry;

  setUp(() {
    file = KdbxFormat().create(
      Credentials(ProtectedValue.fromString('test')),
      'test',
    );
    entry = KdbxEntry.create(file, file.body.rootGroup);
    file.body.rootGroup.addEntry(entry);
  });

  void set(String key, String? value) => entry.setString(
    KdbxKey(key),
    value == null ? null : PlainValue(value),
  );

  void setKeePassXcFields() {
    set('KPEX_PASSKEY_CREDENTIAL_ID', credentialId);
    set('KPEX_PASSKEY_PRIVATE_KEY_PEM', ecPem);
    set('KPEX_PASSKEY_USER_HANDLE', 'VkdWemRDQlZjMlZ5');
    set('KPEX_PASSKEY_RELYING_PARTY', 'webauthn.io');
    set('KPEX_PASSKEY_USERNAME', 'Test User');
  }

  Passkey generate() => Passkey.generate(
    relyingParty: 'example.com',
    username: 'user',
    userHandle: Uint8List.fromList([1, 2, 3]),
    algorithms: const [-7],
  );

  test('an ordinary entry has no passkey', () {
    set('Password', 'secret');
    expect(KdbxPasskey.isPresent(entry), isFalse);
    expect(KdbxPasskey.read(entry), isNull);
  });

  test('knows every field it writes and the older names', () {
    KdbxPasskey.write(entry, generate(), origin: 'https://login.example.com');
    for (final field in entry.stringEntries) {
      expect(KdbxPasskey.isField(field.key), isTrue, reason: field.key.key);
    }
    for (final name in [
      'KPEX_PASSKEY_GENERATED_USER_ID',
      'KPXC_PASSKEY_USERNAME',
      'kpex_passkey_private_key_pem',
    ]) {
      expect(KdbxPasskey.isField(KdbxKey(name)), isTrue, reason: name);
    }
    expect(KdbxPasskey.isField(KdbxKeyCommon.PASSWORD), isFalse);
    expect(KdbxPasskey.isField(KdbxKey('KPEX_PASSKEY_OTHER')), isFalse);
  });

  test('remembers a verified origin beside the shared fields', () {
    KdbxPasskey.write(entry, generate(), origin: 'https://login.example.com');
    expect(
      entry.getString(KdbxPasskey.origin)?.getText(),
      'https://login.example.com',
    );
    expect(KdbxPasskey.read(entry)?.relyingParty, 'example.com');
  });

  test('reads the fields of KeePassXC', () {
    setKeePassXcFields();
    final passkey = KdbxPasskey.read(entry)!;
    expect(encodeBase64Url(passkey.credentialId), credentialId);
    expect(encodeBase64Url(passkey.userHandle), 'VkdWemRDQlZjMlZ5');
    expect(passkey.relyingParty, 'webauthn.io');
    expect(passkey.username, 'Test User');
    // KeePassXC treats missing flags as set.
    expect(passkey.backupEligible, isTrue);
    expect(passkey.backedUp, isTrue);
  });

  test('reads the account without the private key', () {
    expect(KdbxPasskey.readAccount(entry), isNull);
    final passkey = generate();
    KdbxPasskey.write(entry, passkey);
    entry.setString(KdbxPasskey.privateKey, PlainValue('not a key'));
    final account = KdbxPasskey.readAccount(entry)!;
    expect(account.relyingParty, passkey.relyingParty);
    expect(account.username, passkey.username);
    expect(account.credentialId, passkey.credentialId);
    expect(account.userHandle, passkey.userHandle);
    expect(() => KdbxPasskey.read(entry), throwsFormatException);
  });

  test('reads flags as KeePassXC does', () {
    setKeePassXcFields();
    for (final (text, value) in [
      ('1', true),
      ('true', true),
      ('True', true),
      ('0', false),
      ('false', false),
      ('', false),
    ]) {
      set('KPEX_PASSKEY_FLAG_BE', text);
      set('KPEX_PASSKEY_FLAG_BS', text);
      final passkey = KdbxPasskey.read(entry)!;
      expect(passkey.backupEligible, value, reason: text);
      expect(passkey.backedUp, value, reason: text);
    }
  });

  test('older names win over the current ones', () {
    setKeePassXcFields();
    set('KPEX_PASSKEY_GENERATED_USER_ID', 'AQID');
    set('KPXC_PASSKEY_USERNAME', 'old name');
    final passkey = KdbxPasskey.read(entry)!;
    expect(passkey.credentialId, [1, 2, 3]);
    expect(passkey.username, 'old name');
    set('KPEX_PASSKEY_CREDENTIAL_ID', null);
    expect(KdbxPasskey.read(entry)!.credentialId, [1, 2, 3]);
  });

  test(
    'a stored passkey survives saving, with its secrets protected',
    () async {
      final passkey = generate();
      KdbxPasskey.write(entry, passkey);
      for (final key in [
        KdbxPasskey.credentialId,
        KdbxPasskey.privateKey,
        KdbxPasskey.userHandle,
      ]) {
        expect(entry.getString(key), isA<ProtectedValue>());
      }
      expect(entry.getString(KdbxPasskey.relyingParty), isA<PlainValue>());
      final saved = await file.save();
      final opened = await KdbxFormat().read(
        saved,
        Credentials(ProtectedValue.fromString('test')),
      );
      final read = KdbxPasskey.read(opened.body.rootGroup.entries.single)!;
      expect(read.credentialId, passkey.credentialId);
      expect(read.userHandle, passkey.userHandle);
      expect(read.username, passkey.username);
      expect(read.relyingParty, passkey.relyingParty);
      expect(read.key.toPem(), passkey.key.toPem());
    },
  );

  test(
    'a passkey in its own entry survives a merge with edits on both sides',
    () async {
      // The reason passkeys are never added to an existing entry: of an entry
      // edited on both sides, a merge keeps one whole version.
      Future<KdbxFile> open(Uint8List bytes) => KdbxFormat().read(
        bytes,
        Credentials(ProtectedValue.fromString('test')),
      );
      final base = await file.save();
      final phone = await open(base);
      final laptop = await open(base);
      final group = phone.body.rootGroup;
      final created = KdbxEntry.create(phone, group);
      group.addEntry(created);
      final passkey = generate();
      KdbxPasskey.write(created, passkey);
      group.entries.first.setString(KdbxKeyCommon.TITLE, PlainValue('phone'));
      laptop.body.rootGroup.entries.first.setString(
        KdbxKeyCommon.TITLE,
        PlainValue('laptop'),
      );
      final fromPhone = await phone.save();
      final fromLaptop = await laptop.save();
      for (final (ours, theirs) in [
        (fromPhone, fromLaptop),
        (fromLaptop, fromPhone),
      ]) {
        final merged = await open(ours);
        merged.merge(await open(theirs));
        final entries = (await open(await merged.save()))
            .body
            .rootGroup
            .entries;
        expect(entries, hasLength(2));
        final read = entries.map(KdbxPasskey.read).nonNulls.single;
        expect(read.credentialId, passkey.credentialId);
        expect(read.key.toPem(), passkey.key.toPem());
      }
    },
  );

  test('never overwrites a passkey, not even a damaged one', () {
    set('KPEX_PASSKEY_RELYING_PARTY', 'example.com');
    expect(() => KdbxPasskey.write(entry, generate()), throwsStateError);
    expect(entry.getString(KdbxPasskey.privateKey), isNull);
  });

  test('damaged fields never expose their content', () {
    final sanitized = throwsA(
      isA<FormatException>().having((e) => e.source, 'source', isNull),
    );
    for (final (key, value) in [
      ('KPEX_PASSKEY_PRIVATE_KEY_PEM', null),
      ('KPEX_PASSKEY_PRIVATE_KEY_PEM', 'secret'),
      ('KPEX_PASSKEY_CREDENTIAL_ID', 'not!base64'),
      ('KPEX_PASSKEY_USER_HANDLE', ''),
      ('KPEX_PASSKEY_RELYING_PARTY', null),
    ]) {
      setKeePassXcFields();
      set(key, value);
      expect(() => KdbxPasskey.read(entry), sanitized, reason: key);
    }
    setKeePassXcFields();
    entry.setString(
      KdbxPasskey.userHandle,
      ProtectedValue.fromBinary(Uint8List.fromList([0xff])),
    );
    expect(() => KdbxPasskey.read(entry), sanitized);
  });
}
