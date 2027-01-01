import 'dart:convert';
import 'dart:io';

import 'package:authpass_autofill_module/main.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:authpass_passkey/passkey_key.dart';
import 'package:authpass_passkey/waiting_passkey.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

/// Signing in with passkeys, over the channel the credential provider uses.
/// Every key here is made up.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final hash = Uint8List.fromList(List.generate(32, (i) => i));

  /// Ed25519, because its signatures are the same every time.
  PasskeyKey key(int seed) => PasskeyKey.fromPem(
    '-----BEGIN PRIVATE KEY-----\n'
    '${base64.encode([
      ...[0x30, 0x2e, 2, 1, 0, 0x30, 5, 6, 3, 0x2b, 0x65, 0x70, 4, 0x22, 4, 0x20],
      ...List.filled(32, seed),
    ])}\n'
    '-----END PRIVATE KEY-----',
  );

  Passkey passkey(int id, {String site = 'example.com', String name = 'ann'}) =>
      Passkey(
        relyingParty: site,
        username: name,
        credentialId: Uint8List.fromList(List.filled(16, id)),
        userHandle: Uint8List.fromList([id]),
        key: key(id),
      );

  late Future<Object?> Function(MethodCall) handler;
  late KdbxFile vault;
  late Directory tmp;

  Future<Object?> call(String method, Map<String, Object?> args) =>
      handler(MethodCall(method, args));

  KdbxEntry add(String title, [Passkey? passkey]) {
    final entry = KdbxEntry.create(vault, vault.body.rootGroup);
    vault.body.rootGroup.addEntry(entry);
    entry
      ..setString(KdbxKeyCommon.TITLE, PlainValue(title))
      ..setString(KdbxKeyCommon.USER_NAME, PlainValue('entry user'));
    if (passkey != null) {
      KdbxPasskey.write(entry, passkey);
    }
    return entry;
  }

  final waiting = <Map<String, Object?>>[];

  /// With [second], an empty vault is open too.
  Future<void> open({bool second = false}) async {
    final path = '${tmp.path}/vault.kdbx';
    File(path).writeAsBytesSync(await vault.save());
    final credentials = vault.transformedKeyCredentials!;
    await call('openVaults', {
      'vaults': [
        {
          'fileUuid': 'one',
          'name': 'Private',
          'path': path,
          'transformedKey': Uint8List.fromList(credentials.transformedKey),
          'kdfFingerprint': credentials.kdfFingerprint,
          'waiting': waiting,
        },
        if (second) ...[
          {
            'fileUuid': 'two',
            'name': 'Shared',
            'path': path,
            'transformedKey': Uint8List.fromList(credentials.transformedKey),
            'kdfFingerprint': credentials.kdfFingerprint,
          },
        ],
      ],
    });
  }

  Future<List<Map<Object?, Object?>>> match(
    String rpId, [
    List<Uint8List> allowed = const [],
  ]) async =>
      (await call('matchPasskeys', {'rpId': rpId, 'allowed': allowed})
              as List<Object?>)
          .cast<Map<Object?, Object?>>();

  Future<Object?> sign(
    KdbxEntry entry, {
    String rpId = 'example.com',
    List<Uint8List> allowed = const [],
    Uint8List? clientDataHash,
  }) => call('signPasskey', {
    'fileUuid': 'one',
    'uuid': entry.uuid.uuid,
    'rpId': rpId,
    'allowed': allowed,
    'clientDataHash': clientDataHash ?? hash,
  });

  Matcher throwsOnlyCode(String code) => throwsA(
    isA<PlatformException>()
        .having((e) => e.code, 'code', code)
        .having((e) => e.message, 'message', isNull)
        .having((e) => e.details, 'details', isNull),
  );

  final secret = WaitingPasskey.newSecret();

  Future<Map<Object?, Object?>> create({
    List<int> userHandle = const [7, 7],
    List<Uint8List> excluded = const [],
    int algorithm = -7,
    String vault = 'one',
  }) async =>
      (await call('createPasskey', {
            'fileUuid': vault,
            'rpId': 'example.com',
            'userHandle': Uint8List.fromList(userHandle),
            'username': 'an\u202en',
            'algorithms': <Object?>[algorithm],
            'excluded': <Object?>[...excluded],
            'secret': secret,
          }))!
          as Map<Object?, Object?>;

  /// What the native side does with a new passkey.
  void store(Map<Object?, Object?> created) {
    final path = '${tmp.path}/new-${waiting.length}.kdbx';
    File(path).writeAsBytesSync(created['sealed']! as Uint8List);
    waiting.add({'path': path, 'secret': secret});
  }

  setUp(() {
    waiting.clear();
    tmp = Directory.systemTemp.createTempSync('autofill-passkeys');
    handler = _handlerOf(AutofillVaultService());
    vault = KdbxFormat().create(
      Credentials(ProtectedValue.fromString('synthetic')),
      'Private',
    );
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  test('an entry is a password only if it has one', () async {
    add(
      'Passkey only',
      passkey(1),
    ).setString(KdbxKeyCommon.URL, PlainValue('https://example.com'));
    add('Both', passkey(2))
      ..setString(KdbxKeyCommon.URL, PlainValue('https://example.com'))
      ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('made up'));
    await open();
    final passwords =
        (await call('matchEntries', {
              'identifiers': ['example.com'],
            }))!
            as List<Object?>;
    expect(passwords.cast<Map<Object?, Object?>>().map((e) => e['label']), [
      'Both',
    ]);
    expect(await call('searchEntries', {'query': 'Passkey only'}), isEmpty);
    expect(await match('example.com'), hasLength(2));
  });

  test('lists the passkeys of exactly this site, without secrets', () async {
    final entry = add('Shop', passkey(1));
    add('No name', passkey(2, name: ''));
    add('Other site', passkey(3, site: 'login.example.com'));
    add('Password only');
    await open();

    final found = await match('example.com');
    expect(found.first, {
      'fileUuid': 'one',
      'fileName': 'Private',
      'uuid': entry.uuid.uuid,
      'label': 'Shop',
      'username': 'ann',
      'credentialId': passkey(1).credentialId,
    });
    expect(found.map((e) => e['username']), ['ann', 'entry user']);
    expect((await match('login.example.com')).single['label'], 'Other site');
    for (final rpId in ['', 'com', 'EXAMPLE.com', 'www.example.com']) {
      expect(await match(rpId), isEmpty, reason: rpId);
    }
  });

  test('a protected username is filled, but never listed', () async {
    final hidden = ProtectedValue.fromString('hidden');
    final entry = add('Shop', passkey(1))
      ..setString(KdbxPasskey.username, hidden)
      ..setString(KdbxKeyCommon.USER_NAME, hidden)
      ..setString(KdbxKeyCommon.URL, PlainValue('https://example.com'))
      ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('made up'));
    await open();
    final requests = {
      'identifiers': ['example.com'],
    };
    for (final rows in [
      await match('example.com'),
      await call('matchEntries', requests),
      await call('searchEntries', {...requests, 'query': 'shop'}),
      await call('searchEntries', {...requests, 'query': 'hidden'}),
      await call('searchEntries', {'query': ''}),
    ]) {
      final row = (rows! as List<Object?>).single! as Map<Object?, Object?>;
      expect(row['label'], 'Shop');
      expect(row['username'], isNull);
      expect(row['usernameHidden'], isTrue);
    }
    final filled = await call('fillEntry', {
      ...requests,
      'fileUuid': 'one',
      'uuid': entry.uuid.uuid,
    });
    expect(filled, {'username': 'hidden', 'password': 'made up'});
  });

  test(
    'a protected title falls back to a public label in the picker',
    () async {
      const url = 'https://example.com';
      add('Shop', passkey(1))
        ..setString(KdbxKeyCommon.TITLE, ProtectedValue.fromString('Private'))
        ..setString(KdbxKeyCommon.URL, PlainValue(url))
        ..setString(
          KdbxKeyCommon.PASSWORD,
          ProtectedValue.fromString('made up'),
        );
      await open();

      for (final rows in [
        await match('example.com'),
        await call('matchEntries', {
          'identifiers': ['example.com'],
        }),
        await call('searchEntries', {'query': 'example'}),
        await call('matchPasskeys', {
          'rpId': 'example.com',
          'allowed': <Object?>[],
          'query': 'example',
        }),
      ]) {
        final row = (rows! as List<Object?>).single! as Map<Object?, Object?>;
        expect(row['label'], url);
      }
      expect(await call('searchEntries', {'query': 'ProtectedValue'}), isEmpty);
    },
  );

  test('a protected URL cannot replace a protected title', () async {
    add('Shop', passkey(1))
      ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('made up'))
      ..setString(KdbxKeyCommon.TITLE, ProtectedValue.fromString('Private'))
      ..setString(
        KdbxKeyCommon.URL,
        ProtectedValue.fromString('https://example.com'),
      );
    await open();
    expect((await match('example.com')).single['label'], 'example.com');
    final rows = await call('searchEntries', {'query': ''}) as List<Object?>;
    expect(rows.single, containsPair('label', isNull));

    final credentials = vault.transformedKeyCredentials!;
    await call('openVault', {
      'path': '${tmp.path}/vault.kdbx',
      'transformedKey': Uint8List.fromList(credentials.transformedKey),
      'kdfFingerprint': credentials.kdfFingerprint,
    });
    final list = await call('listEntries', {}) as List<Object?>;
    expect(list.single, containsPair('label', isNull));
    expect(list.single, containsPair('url', isNull));
  });

  test(
    'passkey search matches equivalent Unicode in both directions',
    () async {
      add('Café', passkey(1)).setString(
        KdbxPasskey.username,
        ProtectedValue.fromString('Jose\u0301'),
      );
      await open();
      final rows =
          await call('matchPasskeys', {
                'rpId': 'example.com',
                'allowed': <Object?>[],
                'query': 'JOSÉ Cafe\u0301',
              })
              as List<Object?>;
      final row = rows.single! as Map<Object?, Object?>;
      expect(row['label'], 'Café');
      expect(row['username'], isNull);
      expect(row['usernameHidden'], isTrue);
    },
  );

  test('search finds protected passkey names without returning them', () async {
    add('Shop', passkey(1))
      ..setString(KdbxPasskey.username, ProtectedValue.fromString('private'))
      ..setString(KdbxPasskey.legacyUsername, ProtectedValue.fromString('old'));
    add(
      'Shop',
      passkey(2, name: ''),
    ).setString(KdbxKeyCommon.USER_NAME, ProtectedValue.fromString('fallback'));
    add('Shop', passkey(3, site: 'other.example', name: 'old'));
    await open();

    Future<Object?> search(String query) => call('matchPasskeys', {
      'rpId': 'example.com',
      'allowed': <Object?>[],
      'query': query,
    });

    for (final (query, id) in [('OLD shop', 1), ('fallback', 2)]) {
      final rows = await search(query) as List<Object?>;
      final row = rows.single! as Map<Object?, Object?>;
      expect(row['credentialId'], passkey(id).credentialId);
      expect(row['username'], isNull);
      expect(row['usernameHidden'], isTrue);
    }
    expect(await search('private'), isEmpty);
    expect(await search('old missing'), isEmpty);
  });

  test('a list of the site limits what is offered and signed', () async {
    add('One', passkey(1));
    final two = add('Two', passkey(2));
    await open();
    final allowed = [passkey(9).credentialId, passkey(1).credentialId];
    expect((await match('example.com', allowed)).single['label'], 'One');
    await expectLater(
      sign(two, allowed: allowed),
      throwsOnlyCode(AutofillErrors.noMatch),
    );
    expect(
      await sign(two, allowed: [passkey(2).credentialId]),
      containsPair('credentialId', passkey(2).credentialId),
    );
    // Something else than an id must not turn into "any passkey".
    for (final broken in [
      [null],
      ['id'],
    ]) {
      await expectLater(
        call('matchPasskeys', {'rpId': 'example.com', 'allowed': broken}),
        throwsA(isA<TypeError>()),
      );
    }
  });

  test('signs for the site with the user verified', () async {
    final entry = add('Shop', passkey(1));
    await open();
    final answer = await sign(entry) as Map<Object?, Object?>;
    expect(answer.keys, {
      'credentialId',
      'userHandle',
      'authenticatorData',
      'signature',
    });
    expect(answer['credentialId'], passkey(1).credentialId);
    expect(answer['userHandle'], passkey(1).userHandle);
    final data = answer['authenticatorData']! as Uint8List;
    expect(data, hasLength(37));
    expect(data[32], 0x1d, reason: 'present, verified and backed up');
    expect(
      answer['signature'],
      await key(1).sign(Uint8List.fromList([...data, ...hash])),
    );
  });

  test('refuses another site, a deleted entry and a closed vault', () async {
    final entry = add('Shop', passkey(1));
    final deleted = add('Deleted', passkey(2));
    vault.deleteEntry(deleted);
    await open();
    await expectLater(
      sign(entry, rpId: 'evil.example'),
      throwsOnlyCode(AutofillErrors.noMatch),
    );
    expect((await match('example.com')).single['label'], 'Shop');
    await expectLater(sign(deleted), throwsOnlyCode(AutofillErrors.noMatch));
    await expectLater(
      sign(entry, clientDataHash: Uint8List(31)),
      throwsOnlyCode(AutofillErrors.failed),
    );
    await call('close', const {});
    await expectLater(sign(entry), throwsOnlyCode(AutofillErrors.notOpen));
  });

  test('a new passkey signs in before the app has added it', () async {
    await open();
    final created = await create();
    expect(created.keys, {
      'fileUuid',
      'uuid',
      'username',
      'credentialId',
      'attestationObject',
      'sealed',
    });
    expect(created['username'], 'ann');
    // Not before the native side has stored it.
    expect(await match('example.com'), isEmpty);
    store(created);
    waiting.add({'path': '${tmp.path}/gone.kdbx', 'secret': secret});
    await open();
    final found = (await match('example.com')).single;
    expect(found['uuid'], created['uuid']);
    expect(found['credentialId'], created['credentialId']);
    final signed = await call('signPasskey', {
      'fileUuid': 'one',
      'uuid': created['uuid'],
      'rpId': 'example.com',
      'allowed': const <Object?>[],
      'clientDataHash': hash,
    });
    expect(signed, containsPair('credentialId', created['credentialId']));
    // It is no password, and nothing to fill.
    expect(
      await call('matchEntries', {
        'identifiers': ['example.com'],
      }),
      isEmpty,
    );
  });

  test('a passkey which the vault has by now is listed once', () async {
    await open();
    store(await create());
    final sealed = await WaitingPasskey.open(
      File(waiting.single['path']! as String).readAsBytesSync(),
      secret: secret,
    );
    final entry = add('Shop');
    WaitingPasskey.copy(sealed, entry);
    await open();
    expect(await match('example.com'), hasLength(1));
    vault.deleteEntry(entry);
    await open();
    expect(await match('example.com'), isEmpty);
  });

  test('trying again returns the same passkey only for a while', () async {
    await open();
    final first = await create();
    store(first);
    await open();
    final again = await create();
    expect(again['credentialId'], first['credentialId']);
    expect(again['sealed'], isNull);
    // Another account gets its own.
    expect((await create(userHandle: [8]))['sealed'], isNotNull);
  });

  test('a retry keeps a protected name out of iOS suggestions', () async {
    await open();
    final first = await create();
    final sealed = await WaitingPasskey.open(
      first['sealed']! as Uint8List,
      secret: secret,
    );
    final entry = add('Shop');
    WaitingPasskey.copy(sealed, entry);
    final hidden = ProtectedValue.fromString('hidden');
    entry
      ..setString(KdbxPasskey.username, hidden)
      ..setString(KdbxKeyCommon.USER_NAME, hidden)
      ..setString(KdbxKeyCommon.TITLE, PlainValue('Shop'));
    await open();
    final retry = await create();
    expect(retry['sealed'], isNull);
    expect(retry['credentialId'], first['credentialId']);
    expect(retry['username'], 'Shop');

    entry.setString(KdbxKeyCommon.TITLE, hidden);
    await open();
    expect((await create())['username'], 'example.com');
  });

  test('trying again in another vault says that it exists', () async {
    await open(second: true);
    final first = await create();
    store(first);
    await open(second: true);
    await expectLater(
      create(vault: 'two'),
      throwsOnlyCode(AutofillErrors.exists),
    );
    expect((await create())['credentialId'], first['credentialId']);
  });

  test('refuses what is known, not supported or not open', () async {
    add('Shop', passkey(1));
    await open();
    await expectLater(
      create(excluded: [passkey(1).credentialId]),
      throwsOnlyCode(AutofillErrors.registered),
    );
    await expectLater(
      create(userHandle: passkey(1).userHandle),
      throwsOnlyCode(AutofillErrors.exists),
    );
    await expectLater(
      create(algorithm: -257),
      throwsOnlyCode(AutofillErrors.notSupported),
    );
    await expectLater(
      create(userHandle: const []),
      throwsOnlyCode(AutofillErrors.failed),
    );
    await expectLater(
      create(vault: 'two'),
      throwsOnlyCode(AutofillErrors.notOpen),
    );
  });

  test('a damaged passkey is left out and does not hide others', () async {
    final damaged = add('Damaged', passkey(1));
    damaged.setString(
      KdbxPasskey.privateKey,
      ProtectedValue.fromString('broken'),
    );
    add('Shop', passkey(2));
    await open();
    expect((await match('example.com')).single['label'], 'Shop');
    await expectLater(sign(damaged), throwsOnlyCode(AutofillErrors.noMatch));
  });
}

Future<Object?> Function(MethodCall) _handlerOf(AutofillVaultService service) {
  late Future<Object?> Function(MethodCall) captured;
  service.attach(_CapturingChannel((handler) => captured = handler));
  return captured;
}

class _CapturingChannel extends MethodChannel {
  _CapturingChannel(this.onHandler) : super('test');

  final void Function(Future<Object?> Function(MethodCall)) onHandler;

  @override
  void setMethodCallHandler(
    Future<Object?> Function(MethodCall call)? handler,
  ) => onHandler(handler!);
}
