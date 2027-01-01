import 'dart:io';

import 'package:authpass_autofill_module/main.dart';
import 'package:authpass_totp/fillable_code.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
// The package has no other way to turn off compression.
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_header.dart';

/// The lookup the credential provider actually performs.
///
/// Two vaults are opened at once and queried together, because the ordering
/// bug worth guarding against only shows up across files: a weak match in the
/// first vault must not outrank an exact one in the second.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late AutofillVaultService service;
  late List<Map<String, Object?>> vaultArgs;

  /// A vault written to disk, plus the arguments the native side would pass to
  /// open it — including the transformed key, exactly as the app caches it.
  Future<Map<String, Object?>> writeVault(
    String fileUuid,
    String name,
    Map<String, String> entries, {
    bool compressed = true,
  }) async {
    final format = KdbxFormat();
    final file = format.create(
      Credentials.composite(ProtectedValue.fromString('pass-$fileUuid'), null),
      name,
    );
    if (!compressed) {
      file.header.fields[HeaderFields.CompressionFlags] = HeaderField(
        HeaderFields.CompressionFlags,
        Uint8List(4),
      );
    }
    for (final entry in entries.entries) {
      final kdbxEntry = KdbxEntry.create(file, file.body.rootGroup);
      file.body.rootGroup.addEntry(kdbxEntry);
      kdbxEntry.setString(KdbxKeyCommon.TITLE, PlainValue(entry.key));
      kdbxEntry.setString(KdbxKeyCommon.URL, PlainValue(entry.value));
      kdbxEntry.setString(
        KdbxKeyCommon.USER_NAME,
        PlainValue('user@${entry.key}'),
      );
      kdbxEntry.setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromString('secret-${entry.key}'),
      );
    }
    final bytes = await file.save();
    final path = '${tmp.path}/$fileUuid.kdbx';
    File(path).writeAsBytesSync(bytes);

    final credentials = file.transformedKeyCredentials!;
    return {
      'fileUuid': fileUuid,
      'name': name,
      'path': path,
      'transformedKey': Uint8List.fromList(credentials.transformedKey),
      'kdfFingerprint': credentials.kdfFingerprint,
    };
  }

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('autofill-match');
    service = AutofillVaultService();
    vaultArgs = [
      await writeVault('personal', 'Personal', {
        // a sibling host: matches accounts.google.com only by registrable domain
        'Google mail': 'https://mail.google.com/',
        'Unrelated': 'https://example.org/',
      }),
      await writeVault('work', 'Work', {
        // the exact host — must outrank the sibling above, despite coming second
        'Google account': 'https://accounts.google.com/signin',
        'Other': 'https://contoso.example/',
      }),
    ];
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  Future<Object?> call(String method, [Map<String, Object?>? args]) {
    final handler = _handlerOf(service);
    return handler(MethodCall(method, args ?? const <String, Object?>{}));
  }

  test('opens several vaults and reports each one', () async {
    final result = await call('openVaults', {'vaults': vaultArgs});
    expect(result, isA<List<Object?>>());
    final statuses = (result! as List<Object?>)
        .cast<Map<Object?, Object?>>()
        .map((e) => '${e['fileUuid']}:${e['status']}')
        .toList();
    expect(statuses, ['personal:open', 'work:open']);
  });

  test('opens a vault without compression', () async {
    final vault = await writeVault('plain', 'Plain', {
      'Shop': 'https://shop.example/',
    }, compressed: false);
    final result = await call('openVaults', {
      'vaults': [vault],
    });
    expect(result, [
      {'fileUuid': 'plain', 'status': 'open', 'entryCount': 1, 'waiting': 0},
    ]);
  });

  test('a broken vault does not sink the others', () async {
    final broken = Map<String, Object?>.from(vaultArgs.first)
      ..['path'] = '${tmp.path}/missing.kdbx';
    final result =
        (await call('openVaults', {
                  'vaults': [broken, vaultArgs.last],
                })
                as List<Object?>)
            .cast<Map<Object?, Object?>>();
    expect(result.first['status'], AutofillErrors.noVault);
    expect(result.last['status'], 'open');

    // A damaged copy is reported the same way, whatever the parser throws.
    final bytes = File(vaultArgs.first['path']! as String).readAsBytesSync();
    final damaged = Map<String, Object?>.from(vaultArgs.first)
      ..['path'] = '${tmp.path}/damaged.kdbx';
    for (final content in [
      bytes.sublist(0, bytes.length ~/ 2),
      Uint8List.fromList(bytes)..[bytes.length - 20] ^= 0xff,
    ]) {
      File('${tmp.path}/damaged.kdbx').writeAsBytesSync(content);
      final answer =
          (await call('openVaults', {
                    'vaults': [damaged, vaultArgs.last],
                  })
                  as List<Object?>)
              .cast<Map<Object?, Object?>>();
      expect(answer.first['status'], AutofillErrors.failed);
      expect(answer.last['status'], 'open');
    }

    // and the surviving vault is still searchable
    final matches = await call('matchEntries', {
      'identifiers': ['https://accounts.google.com/'],
    });
    expect((matches! as List<Object?>), hasLength(1));
  });

  test('returns only what matches, best first, across vaults', () async {
    await call('openVaults', {'vaults': vaultArgs});
    final matches =
        (await call('matchEntries', {
                  'identifiers': ['https://accounts.google.com/signin'],
                })
                as List<Object?>)
            .cast<Map<Object?, Object?>>();

    // Neither `example.org` nor `contoso.example` may appear: filtering here
    // rather than natively is what keeps the channel cheap.
    expect(matches, hasLength(2));
    expect(matches.first['label'], 'Google account');
    expect(matches.first['fileUuid'], 'work');
    expect(matches.first['quality'], 'host');
    expect(matches.last['label'], 'Google mail');
    expect(matches.last['quality'], 'registrableDomain');
  });

  test('no password crosses the channel until one is chosen', () async {
    await call('openVaults', {'vaults': vaultArgs});
    final matches =
        (await call('matchEntries', {
                  'identifiers': ['https://accounts.google.com/'],
                })
                as List<Object?>)
            .cast<Map<Object?, Object?>>();
    for (final match in matches) {
      expect(match.keys, isNot(contains('password')));
    }

    final credential =
        (await call('credentialFor', {
              'fileUuid': 'work',
              'uuid': matches.first['uuid'],
            })
            as Map<Object?, Object?>);
    expect(credential['password'], 'secret-Google account');
    expect(credential['username'], 'user@Google account');
  });

  Future<List<Map<Object?, Object?>>> search(
    String query, [
    List<String> identifiers = const [],
  ]) async =>
      (await call('searchEntries', {'query': query, 'identifiers': identifiers})
              as List<Object?>)
          .cast<Map<Object?, Object?>>();

  test('search finds words in any order and puts this site first', () async {
    await call('openVaults', {'vaults': vaultArgs});
    final found = await search('google user@', ['https://accounts.google.com']);
    expect(found.map((e) => e['label']), ['Google account', 'Google mail']);
    expect(found.map((e) => e['quality']), ['host', 'registrableDomain']);

    final all = await search('', ['contoso.example']);
    expect(all, hasLength(4));
    expect(all.first['label'], 'Other');
    expect(all.skip(1).map((e) => e['quality']), everyElement(isNull));
    expect(await search('google nothing'), isEmpty);
    for (final entry in all) {
      expect(entry.keys, isNot(contains('password')));
    }
  });

  Matcher throwsCode(String code) =>
      throwsA(isA<PlatformException>().having((e) => e.code, 'code', code));

  test('fills a suggestion only while the entry matches the site', () async {
    await call('openVaults', {'vaults': vaultArgs});
    final entry = (await search('google account')).single;
    Future<Object?> fill(List<String>? identifiers) => call('fillEntry', {
      'fileUuid': 'work',
      'uuid': entry['uuid'],
      if (identifiers != null) ...{'identifiers': identifiers},
    });

    const expected = {
      'username': 'user@Google account',
      'password': 'secret-Google account',
    };
    expect(await fill(['accounts.google.com']), expected);
    await expectLater(
      fill(['https://example.org']),
      throwsCode(AutofillErrors.noMatch),
    );
    // No site at all is not the same as leaving the check out.
    await expectLater(fill([]), throwsCode(AutofillErrors.noMatch));
    expect(await fill(null), expected);
    await expectLater(
      call('fillEntry', {'fileUuid': 'work', 'uuid': 'missing'}),
      throwsCode(AutofillErrors.noMatch),
    );
    await call('close');
    await expectLater(fill(null), throwsCode(AutofillErrors.notOpen));
  });

  test('missing fields are null, never empty', () async {
    final format = KdbxFormat();
    final file = format.create(
      Credentials(ProtectedValue.fromString('synthetic')),
      'Empty',
    );
    final entry = KdbxEntry.create(file, file.body.rootGroup);
    file.body.rootGroup.addEntry(entry);
    entry.setString(KdbxKeyCommon.USER_NAME, PlainValue(''));
    final path = '${tmp.path}/empty.kdbx';
    File(path).writeAsBytesSync(await file.save());
    final credentials = file.transformedKeyCredentials!;
    await call('openVaults', {
      'vaults': [
        {
          'fileUuid': 'empty',
          'path': path,
          'transformedKey': Uint8List.fromList(credentials.transformedKey),
          'kdfFingerprint': credentials.kdfFingerprint,
        },
      ],
    });
    expect(
      await call('fillEntry', {'fileUuid': 'empty', 'uuid': entry.uuid.uuid}),
      {'username': null, 'password': null},
    );
  });

  test('a field for a code gets only the code of a matching entry', () async {
    // The public test secret of RFC 6238.
    const secret = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';
    // The same code for a whole day, so that the clock doesn't matter.
    const saved = 'otpauth://totp/sample?secret=$secret&period=86400&digits=8';
    final file = KdbxFormat().create(
      Credentials(ProtectedValue.fromString('synthetic')),
      'Codes',
    );
    KdbxEntry add(String title, String url, {String? otp}) {
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      file.body.rootGroup.addEntry(entry);
      entry
        ..setString(KdbxKeyCommon.TITLE, PlainValue(title))
        ..setString(KdbxKeyCommon.URL, PlainValue(url));
      if (otp != null) {
        entry.setString(KdbxKey('otp'), ProtectedValue.fromString(otp));
      }
      return entry;
    }

    final shop = add('Shop', 'https://shop.example', otp: saved);
    final plain = add('Shop without', 'https://shop.example')
      ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('made up'));
    final broken = add('Shop broken', 'https://shop.example', otp: 'secret=!')
      // Never the token of another field.
      ..setString(KdbxKey('TOTP Seed'), ProtectedValue.fromString(secret));
    add('Bank', 'https://bank.example', otp: saved);
    final path = '${tmp.path}/codes.kdbx';
    File(path).writeAsBytesSync(await file.save());
    final credentials = file.transformedKeyCredentials!;
    await call('openVaults', {
      'vaults': [
        {
          'fileUuid': 'codes',
          'path': path,
          'transformedKey': Uint8List.fromList(credentials.transformedKey),
          'kdfFingerprint': credentials.kdfFingerprint,
        },
      ],
    });
    Future<List<Object?>> labels(
      String method,
      Map<String, Object?> args,
    ) async => [
      for (final row in (await call(method, args))! as List<Object?>) ...[
        (row! as Map<Object?, Object?>)['label'],
      ],
    ];
    const site = ['https://shop.example/code'];
    expect(await labels('matchEntries', {'identifiers': site, 'codes': true}), [
      'Shop',
    ]);
    // The others have no password to fill.
    expect(await labels('matchEntries', {'identifiers': site}), [
      'Shop without',
    ]);
    expect(await labels('searchEntries', {'query': ''}), ['Shop without']);
    expect(
      await labels('searchEntries', {
        'query': 'shop',
        'identifiers': site,
        'codes': false,
        'limit': 1,
      }),
      ['Shop without'],
    );
    expect(
      await labels('searchEntries', {
        'query': '',
        'identifiers': site,
        'codes': true,
      }),
      ['Shop', 'Bank'],
    );

    Future<Object?> fill(KdbxEntry entry, List<String> identifiers) =>
        call('fillCode', {
          'fileUuid': 'codes',
          'uuid': entry.uuid.uuid,
          'identifiers': identifiers,
        });
    final before = codeForFill(shop, DateTime.now());
    final filled = await fill(shop, site);
    final after = codeForFill(shop, DateTime.now());
    expect(filled, anyOf({'code': before}, {'code': after}));
    for (final entry in [plain, broken]) {
      await expectLater(fill(entry, site), throwsCode(AutofillErrors.noMatch));
    }
    await expectLater(
      fill(shop, ['https://bank.example']),
      throwsCode(AutofillErrors.noMatch),
    );
    await expectLater(fill(shop, []), throwsCode(AutofillErrors.noMatch));
  });

  test('inserts only the chosen field of an entry', () async {
    // The public test secret of RFC 6238, and the same code for a whole day.
    const saved =
        'otpauth://totp/sample?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ'
        '&period=86400&digits=8';
    final file = KdbxFormat().create(
      Credentials(ProtectedValue.fromString('synthetic')),
      'Insert',
    );
    KdbxEntry add(String title, Map<KdbxKey, StringValue> fields) {
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      file.body.rootGroup.addEntry(entry);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue(title));
      fields.forEach(entry.setString);
      return entry;
    }

    final shop = add('Shop', {
      KdbxKeyCommon.USER_NAME: PlainValue('shop@example.com'),
      KdbxKeyCommon.PASSWORD: ProtectedValue.fromString('made up'),
      KdbxKey('otp'): ProtectedValue.fromString(saved),
    });
    final codeOnly = add('Only a code', {
      KdbxKeyCommon.PASSWORD: PlainValue(''),
      KdbxKey('otp'): ProtectedValue.fromString(saved),
    });
    final hidden = add('Protected name', {
      KdbxKeyCommon.USER_NAME: ProtectedValue.fromString('hidden name'),
    });
    add(
      '',
      {KdbxKeyCommon.PASSWORD: ProtectedValue.fromString('made up')},
    ).setString(KdbxKeyCommon.TITLE, ProtectedValue.fromString('hidden title'));
    add('Nothing to insert', {
      KdbxKeyCommon.URL: PlainValue('https://shop.example'),
      KdbxKey('otp'): ProtectedValue.fromString('secret=!'),
    });
    final deleted = add('Deleted', {
      KdbxKeyCommon.PASSWORD: ProtectedValue.fromString('made up'),
    });
    file.deleteEntry(deleted);
    final path = '${tmp.path}/insert.kdbx';
    File(path).writeAsBytesSync(await file.save());
    final credentials = file.transformedKeyCredentials!;
    await call('openVaults', {
      'vaults': [
        {
          'fileUuid': 'insert',
          'path': path,
          'transformedKey': Uint8List.fromList(credentials.transformedKey),
          'kdfFingerprint': credentials.kdfFingerprint,
        },
      ],
    });
    Map<String, Object?> args(KdbxEntry entry, [String? field]) => {
      'fileUuid': 'insert',
      'uuid': entry.uuid.uuid,
      'field': ?field,
    };
    Future<Object?> insert(KdbxEntry entry, String field) =>
        call('textToInsert', args(entry, field));

    final rows =
        (await call('searchEntries', {'query': '', 'insertable': true}))!
            as List<Object?>;
    expect(
      [
        for (final row in rows) ...[(row! as Map<Object?, Object?>)['label']],
      ],
      // The first one has a protected title.
      [null, 'Only a code', 'Protected name', 'Shop'],
    );
    expect('$rows', isNot(contains('made up')));
    expect('$rows', isNot(contains('hidden name')));
    expect('$rows', isNot(contains('hidden title')));

    Future<List<Object?>> uuids(String query) async => [
      for (final row
          in (await call('searchEntries', {
                'query': query,
                'insertable': true,
              }))!
              as List<Object?>) ...[(row! as Map<Object?, Object?>)['uuid']],
    ];
    expect(await uuids('example shop'), [shop.uuid.uuid]);
    // Its address fits, but it has nothing to insert.
    expect(await uuids('shop.example'), isEmpty);
    expect(await uuids('hidden title'), isEmpty);

    expect(await call('insertableFields', args(shop)), {
      'fields': ['username', 'password', 'code'],
      'username': 'shop@example.com',
    });
    expect(await call('insertableFields', args(codeOnly)), {
      'fields': ['code'],
      'username': null,
    });
    expect(await call('insertableFields', args(hidden)), {
      'fields': ['username'],
      'username': null,
    });

    expect(await insert(shop, 'username'), {'text': 'shop@example.com'});
    expect(await insert(shop, 'password'), {'text': 'made up'});
    expect(await insert(hidden, 'username'), {'text': 'hidden name'});
    final before = codeForFill(shop, DateTime.now());
    final code = await insert(shop, 'code');
    final after = codeForFill(shop, DateTime.now());
    expect(code, anyOf({'text': before}, {'text': after}));
    for (final (entry, field) in [
      (codeOnly, 'password'),
      (hidden, 'code'),
      (shop, 'otp'),
      (deleted, 'password'),
    ]) {
      await expectLater(
        insert(entry, field),
        throwsCode(AutofillErrors.noMatch),
      );
    }
  });

  test('an unmatched request returns nothing rather than everything', () async {
    await call('openVaults', {'vaults': vaultArgs});
    final matches = await call('matchEntries', {
      'identifiers': ['https://nothing-stored-here.example/'],
    });
    expect(matches, isEmpty);
  });
}

/// Reaches the handler [AutofillVaultService.attach] installed, so the tests
/// exercise the same dispatch the native side reaches.
Future<Object?> Function(MethodCall) _handlerOf(AutofillVaultService service) {
  late Future<Object?> Function(MethodCall) captured;
  service.attach(_CapturingChannel((handler) => captured = handler));
  return captured;
}

class _CapturingChannel extends MethodChannel {
  _CapturingChannel(this.onHandler) : super('test');

  final void Function(Future<Object?> Function(MethodCall)) onHandler;

  @override
  void setMethodCallHandler(Future<Object?> Function(MethodCall)? handler) {
    onHandler(handler!);
  }
}
