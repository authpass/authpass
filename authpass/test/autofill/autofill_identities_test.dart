import 'package:authpass/autofill/autofill_identities.dart';
import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/waiting_passkey.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import '../util/passkey_fixture.dart';

/// What the app tells iOS and macOS about its entries.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('test/autofill_identities');
  late List<MethodCall> calls;
  late AutofillIdentities identities;
  late KdbxFile vault;

  KdbxEntry add(String title) {
    final entry = KdbxEntry.create(vault, vault.body.rootGroup);
    vault.body.rootGroup.addEntry(entry);
    return entry
      ..setString(KdbxKeyCommon.TITLE, PlainValue(title))
      ..setString(KdbxKeyCommon.USER_NAME, PlainValue('entry user'));
  }

  Future<Map<Object?, Object?>> publish() async {
    await vault.save();
    await identities.publish({'one': vault});
    return calls.single.arguments as Map<Object?, Object?>;
  }

  setUp(() {
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });
    identities = AutofillIdentities(channel: channel)
      ..macAutofill = const MacAutofill(appGroup: 'group', container: '/none');
    vault = KdbxFormat().create(
      Credentials(ProtectedValue.fromString('synthetic')),
      'Private',
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('the app group comes from the build', () async {
    String? group = 'group.test.debug';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'appGroup' ? group : true,
        );
    expect(await identities.appGroup(), 'group.test.debug');
    group = null;
    expect(await identities.appGroup(), isNull);
  });

  test('removing one vault says whether that worked', () async {
    expect(await identities.removeVault('one'), isTrue);
    expect(calls.single.method, 'removeVault');
    expect(calls.single.arguments, 'one');

    // An older system, one that is busy, and a build without the method.
    for (final answer in <Future<Object?> Function()>[
      () async => false,
      () async => throw PlatformException(code: 'synthetic'),
      () async => throw MissingPluginException(),
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) => answer());
      expect(await identities.removeVault('one'), isFalse);
    }
    expect(await AutofillIdentities().removeVault('one'), isTrue);
  });

  test('macOS hears about passkeys, without their keys', () async {
    final passkey = generatePasskey();
    final entry = add('Shop');
    KdbxPasskey.write(entry, passkey);
    final unnamed = add('No name');
    KdbxPasskey.write(unnamed, generatePasskey(username: ''));
    final sent = await publish();
    final passkeys = (sent['passkeys']! as List<Object?>)
        .cast<Map<Object?, Object?>>();
    expect(passkeys.first, {
      'relyingParty': 'example.com',
      'user': 'jane',
      'credentialId': passkey.credentialId,
      'userHandle': passkey.userHandle,
      'recordIdentifier': 'one:${entry.uuid.uuid}',
    });
    expect(passkeys.map((e) => e['user']), ['jane', 'entry user']);
  });

  test('a protected username stays in the vault', () async {
    KdbxEntry secret(String title) => add(title)
      ..setString(KdbxKeyCommon.USER_NAME, ProtectedValue.fromString('hidden'))
      ..setString(KdbxKeyCommon.URL, PlainValue('https://example.com'))
      ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('made up'));
    secret('Shop');
    secret('').setString(
      KdbxKeyCommon.TITLE,
      ProtectedValue.fromString('hidden title'),
    );
    // The passkey has a name of its own.
    KdbxPasskey.write(secret('Named'), generatePasskey());
    KdbxPasskey.write(secret('Unnamed'), generatePasskey(username: ''));
    final own = add('Own');
    KdbxPasskey.write(own, generatePasskey());
    own.setString(KdbxPasskey.username, ProtectedValue.fromString('hidden'));
    final untitled = add('');
    KdbxPasskey.write(untitled, generatePasskey());
    untitled.setString(
      KdbxPasskey.legacyUsername,
      ProtectedValue.fromString('hidden'),
    );
    final sent = await publish();
    List<Object?> users(String kind) => [
      for (final row in sent[kind]! as List<Object?>) ...[
        (row! as Map<Object?, Object?>)['user'],
      ],
    ];
    expect(users('identities'), ['Shop', 'example.com', 'Named', 'Unnamed']);
    expect(users('passkeys'), ['jane', 'Unnamed', 'Own', 'example.com']);
    expect('$sent', isNot(contains('hidden')));
  });

  test('Android packages never become Apple website suggestions', () async {
    KdbxEntry login(String url) => add('Shop')
      ..setString(KdbxKeyCommon.URL, PlainValue(url))
      ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('made up'))
      ..setString(
        KdbxKey('otp'),
        ProtectedValue.fromString(
          'otpauth://totp/sample?secret=JBSWY3DPEHPK3PXP',
        ),
      );
    login('androidapp://com.example.app');
    login(' AndroidApp://com.example.shop ').setString(
      KdbxKey('KP2A_URL_1'),
      PlainValue('https://shop.example/login'),
    );
    login('https://bank.example').setString(
      KdbxKey('KP2A_URL_1'),
      PlainValue('androidapp://com.example.bank'),
    );

    final sent = await publish();
    for (final kind in ['codes', 'identities']) {
      final rows = (sent[kind]! as List<Object?>).cast<Map<Object?, Object?>>();
      expect(rows.map((row) => row['serviceIdentifier']), [
        'shop.example',
        'bank.example',
      ], reason: kind);
    }
  });

  test('entries with a one-time code are offered without the seed', () async {
    // The public test secret of RFC 6238.
    const secret = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';
    KdbxEntry token(
      String title, {
      String saved = 'otpauth://totp/sample?secret=$secret',
    }) => add(title)
      ..setString(KdbxKeyCommon.URL, PlainValue('https://example.com/login'))
      ..setString(KdbxKey('otp'), ProtectedValue.fromString(saved));
    final named = token('Shop')
      ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('made up'));
    token('Titled').setString(KdbxKeyCommon.USER_NAME, PlainValue(''));
    token('Hidden name').setString(
      KdbxKeyCommon.USER_NAME,
      ProtectedValue.fromString('secret user'),
    );
    token('').setString(KdbxKeyCommon.USER_NAME, PlainValue(''));
    // Nothing a website could take.
    token('Broken', saved: 'otpauth://totp/sample?secret=!');
    token('Counter', saved: 'otpauth://hotp/sample?secret=$secret&counter=1');
    token('No website').setString(KdbxKeyCommon.URL, PlainValue(''));
    vault.deleteEntry(token('Deleted'));
    final sent = await publish();
    final codes = (sent['codes']! as List<Object?>)
        .cast<Map<Object?, Object?>>();
    expect(codes.first, {
      'serviceIdentifier': 'example.com',
      'label': 'entry user',
      'recordIdentifier': 'one:${named.uuid.uuid}',
    });
    expect(codes.map((e) => e['label']), [
      'entry user',
      'Titled',
      'Hidden name',
      'example.com',
    ]);
    // The others have no password to fill.
    expect(sent['identities'], [
      {
        'serviceIdentifier': 'example.com',
        'user': 'entry user',
        'recordIdentifier': 'one:${named.uuid.uuid}',
      },
    ]);
    expect('$sent', isNot(contains(secret)));
    expect('$sent', isNot(contains('secret user')));
  });

  test('deleted and damaged passkeys are not offered', () async {
    final deleted = add('Deleted');
    KdbxPasskey.write(deleted, generatePasskey());
    vault.deleteEntry(deleted);
    final damaged = add('Damaged')
      ..setString(KdbxKeyCommon.URL, PlainValue('https://example.com'))
      ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('made up'));
    KdbxPasskey.write(damaged, generatePasskey());
    damaged.setString(
      KdbxPasskey.privateKey,
      ProtectedValue.fromString('broken'),
    );
    final sent = await publish();
    expect(sent['passkeys'], isEmpty);
    // Its password still is.
    expect(sent['identities'], [
      {
        'serviceIdentifier': 'example.com',
        'user': 'entry user',
        'recordIdentifier': 'one:${damaged.uuid.uuid}',
      },
    ]);
  });

  test('a passkey without a password is not offered as a password', () async {
    final entry = add('Shop')
      ..setString(KdbxKeyCommon.URL, PlainValue('https://example.com'));
    KdbxPasskey.write(entry, generatePasskey());
    final sent = await publish();
    expect(sent['passkeys'], hasLength(1));
    expect(sent['identities'], isEmpty);
  });

  test('a new passkey is offered while it waits for its vault', () async {
    await vault.save();
    final (_, waiting) = await WaitingPasskey.seal(
      generatePasskey(),
      vault: vault,
      secret: WaitingPasskey.newSecret(),
      origin: 'ios',
    );
    Future<List<Object?>> passkeys() async {
      calls.clear();
      await identities.publish(
        {'one': vault},
        waiting: {
          'one': [waiting],
          'not open': [waiting],
        },
      );
      return (calls.single.arguments as Map<Object?, Object?>)['passkeys']!
          as List<Object?>;
    }

    expect(
      (await passkeys()).single,
      containsPair('recordIdentifier', 'one:${waiting.uuid.uuid}'),
    );
    final entry = add('Shop');
    WaitingPasskey.copy(waiting, entry);
    expect(
      (await passkeys()).single,
      containsPair('recordIdentifier', 'one:${entry.uuid.uuid}'),
    );
  });

  test('nothing is published without an extension', () async {
    identities.macAutofill = null;
    KdbxPasskey.write(add('Shop'), generatePasskey());
    await vault.save();
    await identities.publish({'one': vault});
    expect(calls, isEmpty);
  }, skip: AuthPassPlatform.isIOS);
}
