import 'dart:async';
import 'dart:convert';

import 'package:authpass/autofill/android_passkeys.dart';
import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mockito/mockito.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';

import '../util/test_util.dart';
import '../util/test_util.mocks.dart';
import 'recording_analytics.dart';

class _AppDataBloc extends Fake implements AppDataBloc {
  List<OpenedFile> files = [];

  @override
  Future<AppData> load() async =>
      AppData((b) => b..previousFiles.replace(files));
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const site = 'example.com';
  late KdbxFile file;
  late MockKdbxBloc bloc;
  late AndroidPasskeys passkeys;
  late OpenedKdbxFiles files;
  late BehaviorSubject<OpenedKdbxFiles> changes;

  String request({String rpId = site, List<Passkey> allowed = const []}) =>
      jsonEncode({
        'rpId': rpId,
        'challenge': 'AQID',
        'allowCredentials': [
          for (final passkey in allowed) ...[
            {
              'type': 'public-key',
              'id': base64Url.encode(passkey.credentialId).replaceAll('=', ''),
            },
          ],
        ],
      });

  Passkey create({String rpId = site, String username = 'anna'}) =>
      Passkey.generate(
        relyingParty: rpId,
        username: username,
        userHandle: Uint8List.fromList([1, 2, 3]),
        algorithms: const [-7],
      );

  KdbxEntry add(Passkey passkey, {String title = 'Example'}) {
    final root = file.body.rootGroup;
    final entry = KdbxEntry.create(file, root)
      ..setString(KdbxKeyCommon.TITLE, PlainValue(title));
    KdbxPasskey.write(entry, passkey);
    root.addEntry(entry);
    return entry;
  }

  void open({bool enabled = true, String host = 'vault.example'}) {
    final source = FileSourceUrl(
      Uri.parse('https://$host/'),
      uuid: AppDataBloc.createUuid(),
    );
    files = OpenedKdbxFiles({
      source: KdbxOpenedFile(
        fileSource: source,
        openedFile: OpenedFile(
          (b) => b
            ..lastOpenedAt = DateTime.utc(2025)
            ..autofillEnabled = enabled
            ..uuid = AppDataBloc.createUuid()
            ..sourceType = OpenedFilesSourceType.Url
            ..sourcePath = 'fixture'
            ..name = 'fixture',
        ),
        kdbxFile: file,
        kdbxFileContent: FileContent(Uint8List(0)),
      ),
    });
  }

  setUp(() {
    file = TestUtil().createFile();
    open();
    bloc = MockKdbxBloc();
    changes = BehaviorSubject.seeded(files);
    when(bloc.openedFiles).thenAnswer((_) => files);
    when(
      bloc.openedFilesChanged,
    ).thenAnswer((_) => changes);
    passkeys = AndroidPasskeys(bloc);
  });

  List<Object?> names(String json) => [
    for (final row in passkeys.matches(json)) ...[row['username']],
  ];

  test('offers only the passkeys the site accepts', () {
    final anna = create();
    final ben = create(username: 'ben');
    add(anna);
    add(ben);
    add(create(rpId: 'example.org', username: 'other'));
    expect(names(request()), ['anna', 'ben']);
    expect(names(request(allowed: [ben])), ['ben']);
    expect(names(request(rpId: 'login.example.com')), isEmpty);
  });

  test('skips excluded vaults and the recycle bin', () {
    final entry = add(create());
    open(enabled: false);
    expect(names(request()), isEmpty);
    open();
    expect(names(request()), ['anna']);
    file.deleteEntry(entry);
    expect(names(request()), isEmpty);
  });

  test('one damaged passkey does not hide the others', () {
    add(create(username: 'damaged')).setString(
      KdbxPasskey.privateKey,
      ProtectedValue.fromString('broken'),
    );
    add(create());
    expect(names(request()), ['anna']);
  });

  test('a row always has a clean, readable name', () {
    add(create(username: ''), title: 'My\u202e title');
    add(create(username: ''), title: '');
    expect(names(request()), ['My title', site]);
  });

  test('protected account names and titles stay out of Android rows', () {
    final entry = add(create())
      ..setString(KdbxKeyCommon.TITLE, ProtectedValue.fromString('Private'))
      ..setString(KdbxPasskey.username, ProtectedValue.fromString('Secret'));
    expect(names(request()), [site]);
    expect(passkeys.matches(request()).single['title'], isEmpty);
    entry
      ..setString(KdbxPasskey.username, PlainValue('ignored'))
      ..setString(KdbxPasskey.legacyUsername, ProtectedValue.fromString('Old'));
    expect(names(request()), [site]);
  });

  test('the same passkey in two entries is offered once', () {
    final passkey = create();
    add(passkey);
    add(passkey);
    expect(names(request()), ['anna']);
  });

  test('signs with the chosen passkey only while it is there', () async {
    final entry = add(create());
    add(create(username: 'ben'));
    final id = passkeys.matches(request()).first['id']! as String;
    final hash = Uint8List(32);
    final json = await passkeys.sign(
      request(),
      id,
      site: site,
      clientDataHash: hash,
    );
    final response = jsonDecode(json!) as Map<String, dynamic>;
    expect(
      response['id'],
      base64Url
          .encode(KdbxPasskey.read(entry)!.credentialId)
          .replaceAll('=', ''),
    );
    expect(
      await passkeys.sign(
        request(rpId: 'example.org'),
        id,
        site: 'example.org',
        clientDataHash: hash,
      ),
      isNull,
    );
    // The caller was verified for another site than the request names.
    expect(
      await passkeys.sign(
        request(),
        id,
        site: 'example.org',
        clientDataHash: hash,
      ),
      isNull,
    );
    file.deleteEntry(entry);
    expect(
      await passkeys.sign(request(), id, site: site, clientDataHash: hash),
      isNull,
    );
  });

  test('knows whether another vault could still be opened', () async {
    final appData = _AppDataBloc();
    when(bloc.appDataBloc).thenReturn(appData);
    final opened = files.values.single.openedFile;
    appData.files = [opened];
    expect(await passkeys.hasClosedVault(), isFalse);
    final other = opened.rebuild((b) => b..uuid = AppDataBloc.createUuid());
    appData.files = [opened, other];
    expect(await passkeys.hasClosedVault(), isTrue);
    appData.files = [opened, other.rebuild((b) => b..autofillEnabled = false)];
    expect(await passkeys.hasClosedVault(), isFalse);
  });

  test('a key file or an empty password does not prove who is there', () {
    final keyFile = Uint8List.fromList(List.filled(32, 7));
    bool proves(Credentials value) => AndroidPasskeys.provesUser(value);
    expect(proves(Credentials(ProtectedValue.fromString('secret'))), isTrue);
    expect(
      proves(Credentials.composite(ProtectedValue.fromString('a'), keyFile)),
      isTrue,
    );
    expect(proves(Credentials.fromHash(Uint8List(32))), isTrue);
    expect(proves(Credentials.composite(null, keyFile)), isFalse);
    expect(
      proves(Credentials.composite(ProtectedValue.fromString(''), keyFile)),
      isFalse,
    );
    expect(proves(Credentials(ProtectedValue.fromString(''))), isFalse);
  });

  group('creating', () {
    String creation({
      String rpId = site,
      String userId = 'AQID',
      String username = 'anna',
      List<Passkey> excluded = const [],
      int algorithm = -7,
    }) => jsonEncode({
      'rp': {'id': rpId, 'name': 'Example'},
      'user': {'id': userId, 'name': username, 'displayName': 'Anna'},
      'challenge': 'AQID',
      'pubKeyCredParams': [
        {'type': 'public-key', 'alg': algorithm},
      ],
      'excludeCredentials': [
        for (final passkey in excluded) ...[
          {
            'type': 'public-key',
            'id': base64Url.encode(passkey.credentialId).replaceAll('=', ''),
          },
        ],
      ],
    });

    late bool saves;

    setUp(() {
      saves = true;
      when(bloc.canAddSavedEntry(any)).thenReturn(true);
      when(bloc.refreshForSavedEntry(any)).thenAnswer((_) async => true);
      when(bloc.fileForKdbxFile(any)).thenAnswer((_) => files.values.single);
      when(bloc.addSavedEntry(any, any)).thenAnswer((call) async {
        if (saves) {
          final root = file.body.rootGroup;
          final entry = KdbxEntry.create(file, root);
          (call.positionalArguments[1] as void Function(KdbxEntry))(entry);
          root.addEntry(entry);
        }
        return saves;
      });
    });

    Future<Map<String, String>> run(String json, {String? origin}) =>
        passkeys.create(
          json,
          site: site,
          vault: files.values.single.openedFile.uuid,
          createdAt: origin ?? 'https://login.example.com',
          origin: origin,
        );

    test('lists only vaults that can take a passkey', () {
      expect(passkeys.vaults().single, {
        'id': files.values.single.openedFile.uuid,
        'name': files.values.single.fileSource.displayName,
        'verified': isA<bool>(),
        'choose': false,
      });
      when(bloc.canAddSavedEntry(any)).thenReturn(false);
      expect(passkeys.vaults(), isEmpty);
      when(bloc.canAddSavedEntry(any)).thenReturn(true);
      open(enabled: false);
      expect(passkeys.vaults(), isEmpty);
    });

    test('does not silently choose or retry in another vault', () async {
      expect(await run(creation()), contains('response'));
      final personal = files.values.single;
      file = TestUtil().createFile();
      open(host: 'shared.example');
      final shared = files.values.single;
      files = OpenedKdbxFiles({
        personal.fileSource: personal,
        shared.fileSource: shared,
      });
      when(bloc.fileForKdbxFile(any)).thenAnswer(
        (call) => files.values.singleWhere(
          (open) => identical(open.kdbxFile, call.positionalArguments.first),
        ),
      );
      when(bloc.canAddSavedEntry(personal.kdbxFile)).thenReturn(false);
      expect(passkeys.vaults().single['choose'], isTrue);
      when(bloc.canAddSavedEntry(personal.kdbxFile)).thenReturn(true);
      final result = await passkeys.create(
        creation(),
        site: site,
        vault: shared.openedFile.uuid,
        createdAt: 'https://login.example.com',
      );
      expect(result, {'error': 'exists'});
      expect(file.body.rootGroup.getAllEntries(), isEmpty);
    });

    test('stores a passkey that can sign in at once', () async {
      final result = await run(creation(username: 'an\u202ena'));
      final response = jsonDecode(result['response']!) as Map<String, Object?>;
      final entry = file.body.rootGroup.getAllEntries().single;
      String? text(KdbxKey key) => entry.getString(key)?.getText();
      expect(text(KdbxKeyCommon.TITLE), site);
      expect(text(KdbxKeyCommon.USER_NAME), 'anna');
      expect(text(KdbxKeyCommon.URL), 'https://$site');
      expect(text(KdbxPasskey.origin), 'https://login.example.com');
      expect(text(KdbxPasskey.credentialId), response['id']);
      final row = passkeys.matches(request()).single;
      expect(row['username'], 'anna');
      expect(
        await passkeys.sign(
          request(),
          row['id']! as String,
          site: site,
          clientDataHash: Uint8List(32),
        ),
        isNotNull,
      );
    });

    test('keeps one passkey per account', () async {
      final existing = create();
      add(existing);
      expect(await run(creation(excluded: [existing])), {
        'error': 'registered',
      });
      expect(await run(creation()), {'error': 'exists'});
      verifyNever(bloc.addSavedEntry(any, any));
      expect(
        await run(creation(userId: 'AQIE')),
        contains('response'),
      );
    });

    test('returns the same passkey if the answer was lost', () async {
      Object? id(Map<String, String> result) =>
          (jsonDecode(result['response']!) as Map<String, Object?>)['id'];
      final first = await run(creation());
      expect(id(await run(creation())), id(first));
      verify(bloc.addSavedEntry(any, any)).called(1);
      // Not for another origin, during a save, or much later.
      expect(await run(creation(), origin: 'android:a'), {'error': 'exists'});
      when(bloc.canAddSavedEntry(any)).thenReturn(false);
      expect(await run(creation()), {'error': 'exists'});
      when(bloc.canAddSavedEntry(any)).thenReturn(true);
      final later = DateTime.now().add(const Duration(minutes: 11));
      expect(await withClock(Clock.fixed(later), () => run(creation())), {
        'error': 'exists',
      });
    });

    test('decides on the current state of the vault', () async {
      when(bloc.refreshForSavedEntry(any)).thenAnswer((_) async {
        add(create());
        return true;
      });
      expect(await run(creation()), {'error': 'exists'});
      when(bloc.refreshForSavedEntry(any)).thenAnswer((_) async => false);
      expect(await run(creation(userId: 'AQIE')), {'error': 'failed'});
      verifyNever(bloc.addSavedEntry(any, any));
    });

    testWidgets('gives up on a slow download but never on a slow save', (
      tester,
    ) async {
      Map<String, String>? result;
      final download = Completer<bool>();
      when(
        bloc.refreshForSavedEntry(any),
      ).thenAnswer((_) => download.future);
      unawaited(run(creation()).then((value) => result = value));
      await tester.pump(const Duration(seconds: 49));
      expect(result, isNull);
      await tester.pump(const Duration(seconds: 2));
      expect(result, {'error': 'failed'});
      download.complete(true);
      await tester.pump();
      verifyNever(bloc.addSavedEntry(any, any));

      result = null;
      final saved = Completer<bool>();
      when(bloc.refreshForSavedEntry(any)).thenAnswer((_) async => true);
      when(bloc.addSavedEntry(any, any)).thenAnswer((_) => saved.future);
      unawaited(run(creation()).then((value) => result = value));
      await tester.pump(const Duration(minutes: 4));
      verify(bloc.addSavedEntry(any, any)).called(1);
      expect(result, isNull);
      saved.complete(true);
      await tester.pump();
      expect(result, contains('response'));
    });

    test('answers only after the vault was saved', () async {
      saves = false;
      expect(await run(creation()), {'error': 'failed'});
      saves = true;
      open(enabled: false);
      expect(await run(creation()), {'error': 'failed'});
    });

    test('refuses another site than the verified one', () async {
      expect(await run(creation(rpId: 'example.org')), {'error': 'failed'});
      await expectLater(
        run(creation(algorithm: -257)),
        throwsA(isA<PasskeyNotSupportedException>()),
      );
      verifyNever(bloc.addSavedEntry(any, any));
    });
  });

  group('channel', () {
    const channel = MethodChannel('app.authpass/popup/v1');

    Future<Object?> invoke(String method, Object? args) async {
      final response = await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, args)),
        null,
      );
      return channel.codec.decodeEnvelope(response!);
    }

    test('answers without telling why something failed', () async {
      final analytics = RecordingAnalytics();
      when(bloc.analytics).thenReturn(analytics);
      final session = AndroidPopupSession(bloc);
      addTearDown(session.dispose);
      add(create());
      final rows =
          await invoke('passkeyMatches', {'request': request()})
              as List<Object?>;
      final row = rows.single! as Map<Object?, Object?>;
      expect(row['verified'], isA<bool>());
      final args = {'request': request(), 'site': site, 'id': row['id']};
      expect(
        await invoke('passkeySign', {...args, 'hash': Uint8List(32)}),
        isA<String>(),
      );
      expect(
        await invoke('passkeySign', {...args, 'origin': 'android:a'}),
        isA<String>(),
      );
      // Neither, both, or no request at all.
      expect(await invoke('passkeySign', args), isNull);
      expect(
        await invoke('passkeySign', {
          ...args,
          'hash': Uint8List(32),
          'origin': 'android:a',
        }),
        isNull,
      );
      expect(await invoke('passkeyMatches', {'request': 'broken'}), isNull);
      expect(
        await invoke('passkeyCreate', {
          'request': 'broken',
          'site': site,
          'vault': 'a',
          'createdAt': 'https://example.com',
        }),
        isNull,
      );
      expect(await invoke('passkeyMatches', null), isNull);
      expect(analytics.answers.take(2), [
        (IntegrationAction.passkeySign, IntegrationResult.submitted),
        (IntegrationAction.passkeySign, IntegrationResult.submitted),
      ]);
      expect(analytics.answers, hasLength(5));
      expect(analytics.answers.last, (
        IntegrationAction.passkeyCreate,
        IntegrationResult.failed,
      ));
    });

    testWidgets('unlocking for a passkey never opens the password list', (
      tester,
    ) async {
      const unlock = MethodChannel('app.authpass/passkey');
      addTearDown(() async {
        messenger
          ..setMockMethodCallHandler(channel, null)
          ..setMockMethodCallHandler(unlock, null);
        await AndroidPopupSession.initialize();
      });
      messenger
        ..setMockMethodCallHandler(channel, (call) async => 'passkey')
        ..setMockMethodCallHandler(unlock, (call) async => site);
      await AndroidPopupSession.initialize();
      expect(AndroidPopupSession.isPicker, isTrue);
      await tester.pumpWidget(
        Provider<KdbxBloc>.value(
          value: bloc,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            onGenerateInitialRoutes: (_) => [MainAppScaffold.route()],
            onGenerateRoute: (_) => null,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(site), findsOneWidget);
      expect(find.byType(MainAppScaffold), findsNothing);
      // Creating one needs another explanation.
      messenger.setMockMethodCallHandler(unlock, (call) async => '');
      changes.add(files);
      await tester.pumpAndSettle();
      expect(find.textContaining('read-only'), findsOneWidget);
      // A download that adds the passkey is noticed.
      var asked = 0;
      messenger.setMockMethodCallHandler(unlock, (call) async {
        asked++;
        return null;
      });
      changes.add(files);
      await tester.pump();
      await tester.pump();
      expect(asked, 1);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });
  });
}
