import 'dart:async';
import 'dart:convert';

import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/browser/frame.dart';
import 'package:authpass/browser/main.dart' show DemoConnection, handle;
import 'package:authpass/browser/pairing.dart';
import 'package:authpass/browser/passkey_screen.dart';
import 'package:authpass/browser/passkeys.dart';
import 'package:authpass/browser/presence.dart';
import 'package:authpass/browser/request_screen.dart';
import 'package:authpass/browser/sample_files.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/new_passkey_request.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mockito/mockito.dart';

import '../util/test_util.mocks.dart';

/// One or two open vaults that are paired with Chrome.
class _Files extends Fake implements ChromeFiles {
  _Files(this.file);

  final KdbxFile file;
  KdbxFile? work;
  final bloc = MockKdbxBloc();
  DatabaseState state = DatabaseState.ready;
  bool isCurrent = true;

  @override
  Database resolve(String name) =>
      Database.values.singleWhere((db) => db.name == name);

  @override
  Map<Database, ({Database database, DatabaseState state})> find(
    Set<Database> scope,
  ) => {
    for (final db in scope) ...{
      db: (database: db, state: state),
    },
  };

  @override
  Map<Database, DatabaseState> others(Set<Database> scope) => const {};

  @override
  String identity(Set<Database> scope) => 'pin';

  @override
  Future<KdbxFile?> open(Database db) async =>
      db == Database.work ? work : file;

  @override
  bool current(Map<Database, KdbxFile> opened) => isCurrent;

  @override
  void release(KdbxFile file) {}

  @override
  bool canSave(KdbxFile file) => false;

  @override
  bool canAddPasskey(KdbxFile file) => bloc.canAddSavedEntry(file);

  @override
  Future<(T?, NewPasskeyProblem?)> createPasskey<T extends Object>(
    KdbxFile file,
    NewPasskeyRequest request, {
    required Iterable<KdbxFile> within,
    required String createdAt,
    required bool Function() proceed,
    required Future<T> Function(Passkey passkey) respond,
  }) {
    final passkeys = OpenPasskeys(bloc);
    return passkeys.create(
      request,
      vault: passkeys.id(file),
      within: within,
      createdAt: createdAt,
      proceed: proceed,
      respond: respond,
    );
  }
}

void main() {
  const site = 'https://login.example.com';
  final loc = lookupAppLocalizations(const Locale('en'));
  late KdbxFile file;
  late _Files files;
  late Demo demo;
  late PreviewVisibility visible;
  late List<String> checks;
  late Future<bool> Function() authenticate;
  late List<String> calls;
  var count = 0;

  Passkey add(
    String rpId, {
    String username = 'sam',
    String? createdAt,
    List<int> user = const [1, 2, 3],
  }) {
    final passkey = Passkey.generate(
      relyingParty: rpId,
      username: username,
      userHandle: Uint8List.fromList(user),
      algorithms: const [-7],
    );
    final root = file.body.rootGroup;
    final entry = KdbxEntry.create(file, root)
      ..setString(KdbxKeyCommon.TITLE, PlainValue('Example'));
    KdbxPasskey.write(entry, passkey, origin: createdAt);
    root.addEntry(entry);
    return passkey;
  }

  String id(Passkey passkey) =>
      base64Url.encode(passkey.credentialId).replaceAll('=', '');

  final challenge = base64Url
      .encode(List.generate(32, (i) => i))
      .replaceAll('=', '');

  Map<String, Object> options({
    String? rpId = 'login.example.com',
    List<Passkey> allowed = const [],
    Map<String, Object> more = const {},
  }) => {
    'publicKey': {
      'challenge': challenge,
      'rpId': ?rpId,
      'allowCredentials': [
        for (final passkey in allowed) ...[
          {'type': 'public-key', 'id': id(passkey)},
        ],
      ],
      ...more,
    },
  };

  Future<void> start(
    WidgetTester tester, {
    bool passkeys = true,
    Future<bool> Function()? extensionPasskeys,
    bool unlocked = true,
  }) async {
    checks = [];
    calls = [];
    authenticate = () async => true;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      demoChannel,
      (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'restore':
            return {
              'scope': files.work == null ? 'personal' : 'personal,work',
              'app': 'paired',
              // The setting for passwords must not matter.
              'frequency': 'never',
              'files': 'pin',
              'configured': 'true',
            };
          case 'authenticate':
            checks.add(call.arguments as String);
            return authenticate();
          case 'elapsed':
            return 0;
          case 'verify':
            return true;
          case 'seal':
            return (call.arguments as Map<Object?, Object?>)['reply'];
        }
        return null;
      },
    );
    demo = Demo(
      'run',
      'https://pairing.example.com',
      files,
      configured: true,
      extensionPasskeys:
          extensionPasskeys ?? (passkeys ? () async => true : null),
    );
    await demo.restore();
    if (unlocked) {
      expect(await demo.unlock(), isTrue);
      checks.clear();
    }
    final navigator = GlobalKey<NavigatorState>();
    visible = PreviewVisibility(false);
    addTearDown(visible.dispose);
    showRequests(demo, navigator, visible);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Text('Vault'),
      ),
    );
    addTearDown(() {
      demo.dispose();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        demoChannel,
        null,
      );
    });
  }

  setUp(() {
    file = KdbxFormat().create(Database.personal.credentials, 'Test');
    files = _Files(file);
  });

  /// Sends one message as the helper does. Null without a sealed answer.
  Future<Map<String, dynamic>?> ask(
    Object? options, {
    String origin = site,
    String step = PasskeyPrompt.signIn,
    StreamController<List<int>>? connection,
  }) async {
    final input = connection ?? StreamController<List<int>>();
    Map<String, dynamic>? answer;
    final body = jsonEncode({
      'run': 'run',
      'app': 'paired',
      'origin': origin,
      'step': step,
      'nonce': '${count++}'.padLeft(36, '0'),
      'options': ?options,
    });
    input.add(Frame.encode({'body': body, 'signature': 'valid'}));
    await handle(
      DemoConnection(
        input.stream,
        () async => true,
        () => true,
        (bytes) async {
          final reply = jsonDecode(utf8.decode(bytes.sublist(4)));
          answer =
              jsonDecode((reply as Map<String, dynamic>)['sealed'] as String)
                  as Map<String, dynamic>;
        },
        () {},
      ),
      demo,
      visible,
    );
    await input.close();
    return answer;
  }

  /// Lets signing, which takes real time, and the widgets take turns.
  Future<void> turns(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await tester.pump(const Duration(milliseconds: 1));
    }
  }

  Future<T> finish<T>(WidgetTester tester, Future<T> future) async {
    final results = <T>[];
    unawaited(future.then(results.add));
    for (var i = 0; i < 20 && results.isEmpty; i++) {
      await turns(tester);
    }
    return results.single;
  }

  /// Asks and waits until the window can be answered.
  Future<({Future<Map<String, dynamic>?> answer, T prompt})>
  open<T extends PasskeyPrompt>(
    WidgetTester tester,
    Map<String, Object> options, {
    String origin = site,
    StreamController<List<int>>? connection,
  }) async {
    final answer = ask(
      jsonEncode(options),
      origin: origin,
      connection: connection,
    );
    await turns(tester);
    await tester.pump(const Duration(seconds: 1));
    return (answer: answer, prompt: demo.pending! as T);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await turns(tester);
    await tester.pump(const Duration(seconds: 1));
  }

  /// Checks what a website would check, except for the signature, which the
  /// tests of authpass_passkey cover.
  void expectSigned(
    Map<String, dynamic>? answer,
    Passkey passkey, {
    String origin = site,
  }) {
    final response =
        jsonDecode(answer!['response'] as String) as Map<String, dynamic>;
    expect(response['id'], id(passkey));
    final inner = response['response'] as Map<String, dynamic>;
    List<int> bytes(String key) =>
        base64Url.decode(base64Url.normalize(inner[key] as String));
    expect(jsonDecode(utf8.decode(bytes('clientDataJSON'))), {
      'type': 'webauthn.get',
      'challenge': challenge,
      'origin': origin,
      'crossOrigin': false,
    });
    // Present, verified, and allowed to be synchronized.
    expect(bytes('authenticatorData')[32] & 0x05, 0x05);
    expect(inner['signature'], isNotEmpty);
  }

  group('without a window, Chrome answers', () {
    for (final (name, origin, value) in [
      ('another site id', site, options(rpId: 'example.org')),
      ('a public suffix', 'https://a.github.io', options(rpId: 'github.io')),
      (
        'a suggestion in a field',
        site,
        {
          ...options(),
          'mediation': 'conditional',
        },
      ),
      ('a silent request', site, {...options(), 'mediation': 'silent'}),
      ('an unknown option beside it', site, {...options(), 'password': true}),
      (
        'a payment',
        site,
        options(
          more: {
            'extensions': {'payment': {}},
          },
        ),
      ),
      (
        'a security key',
        site,
        options(
          more: {
            'hints': ['security-key'],
          },
        ),
      ),
      ('a short challenge', site, options(more: {'challenge': 'AQID'})),
      ('a long challenge', site, options(more: {'challenge': 'A' * 1400})),
      (
        'an unknown kind of credential',
        site,
        options(
          more: {
            'allowCredentials': [
              {'type': 'other', 'id': 'AQID'},
            ],
          },
        ),
      ),
      (
        'an unreadable credential',
        site,
        options(
          more: {
            'allowCredentials': [
              {'type': 'public-key', 'id': '%%%'},
            ],
          },
        ),
      ),
    ]) {
      testWidgets(name, (tester) async {
        add('login.example.com');
        await start(tester);
        expect(await finish(tester, ask(jsonEncode(value), origin: origin)), {
          'use': 'browser',
        });
        expect(demo.pending, isNull);
        expect(calls, isNot(contains('activate')));
        expect(checks, isEmpty);
      });
    }

    testWidgets('a website that AuthPass may not fill', (tester) async {
      add('login.example.com');
      await start(tester);
      demo.setOtherSites(false);
      expect(await finish(tester, ask(jsonEncode(options()))), {
        'use': 'browser',
      });
      expect(demo.pending, isNull);
    });

    testWidgets('everything on a computer without this', (tester) async {
      add('login.example.com');
      await start(tester, passkeys: false);
      expect(await finish(tester, ask(jsonEncode(options()))), {
        'use': 'browser',
      });
      expect(
        await finish(tester, ask(null, step: 'status', origin: demo.origin)),
        isNot(contains('passkeys')),
      );
    });
  });

  testWidgets('a page opened before enabling Windows defers to the browser', (
    tester,
  ) async {
    var enabled = false;
    await start(tester, extensionPasskeys: () async => !enabled);
    Future<Map<String, dynamic>?> status() =>
        finish(tester, ask(null, step: 'status', origin: demo.origin));
    expect((await status())!['passkeys'], ['get', 'create']);
    enabled = true;
    expect(await finish(tester, ask(jsonEncode(options()))), {
      'use': 'browser',
    });
    expect(demo.pending, isNull);
    expect(await status(), isNot(contains('passkeys')));
    enabled = false;
    expect((await status())!['passkeys'], ['get', 'create']);
  });

  testWidgets('the status says that passkeys work', (tester) async {
    await start(tester);
    final status = await finish(
      tester,
      ask(null, step: 'status', origin: demo.origin),
    );
    expect(status!['passkeys'], ['get', 'create']);
  });

  testWidgets('refuses options without a passkey, and the other way around', (
    tester,
  ) async {
    await start(tester);
    expect(await finish(tester, ask(null)), isNull);
    expect(await finish(tester, ask({'publicKey': 1})), isNull);
    expect(
      await finish(tester, ask(jsonEncode(options()), step: 'both')),
      isNull,
    );
    expect(demo.pending, isNull);
  });

  testWidgets('signs in with the only passkey after one check', (tester) async {
    final passkey = add('login.example.com', createdAt: site);
    await start(tester);
    final (:answer, prompt: _) = await open(tester, options());
    expect(find.text(site), findsOneWidget);
    // Nothing tells yet whether there is one.
    expect(find.text('sam'), findsNothing);
    await tap(tester, loc.chromePasskeyUse);
    expectSigned(await finish(tester, answer), passkey);
    expect(checks, [loc.chromePasskeyReason('login.example.com')]);
    await tester.pumpAndSettle();
    expect(find.byType(PasskeyScreen), findsNothing);
  });

  testWidgets('uses the host if the website names no site id', (tester) async {
    final passkey = add('login.example.com');
    await start(tester);
    final (:answer, prompt: _) = await open(tester, options(rpId: null));
    await tap(tester, loc.chromePasskeyUse);
    expectSigned(await finish(tester, answer), passkey);
  });

  testWidgets('a locked vault looks the same and needs one check', (
    tester,
  ) async {
    final passkey = add('login.example.com');
    await start(tester, unlocked: false);
    final (:answer, prompt: _) = await open(tester, options());
    expect(find.byType(PasskeyScreen), findsOneWidget);
    expect(visible.value, isFalse);
    await tap(tester, loc.chromePasskeyUse);
    expectSigned(await finish(tester, answer), passkey);
    // The text names the website, so this check counts for it.
    expect(checks, [loc.chromePasskeyReason('login.example.com')]);
  });

  testWidgets('a check never counts for the next request', (tester) async {
    add('login.example.com');
    await start(tester, unlocked: false);
    for (var i = 0; i < 2; i++) {
      final (:answer, prompt: _) = await open(tester, options());
      await tap(tester, loc.chromePasskeyUse);
      expect(await finish(tester, answer), contains('response'));
      await tester.pumpAndSettle();
    }
    expect(checks, hasLength(2));
  });

  testWidgets('waits for a closed vault in the settings', (tester) async {
    final passkey = add('login.example.com');
    files.state = DatabaseState.closed;
    await start(tester, unlocked: false);
    final (:answer, prompt: _) = await open(tester, options());
    await tap(tester, loc.chromePasskeyUse);
    expect(demo.requestedUnlock, isTrue);
    expect(visible.value, isTrue);
    // Nothing covers the vaults, where one has to be opened first.
    visible.value = false;
    await tester.pumpAndSettle();
    expect(find.byType(PasskeyScreen), findsNothing);
    expect(find.text('Vault'), findsOneWidget);
    expect(demo.pending!.cancelled, isFalse);
    files.state = DatabaseState.ready;
    // It asks by itself then.
    demo.filesChanged();
    expectSigned(await finish(tester, answer), passkey);
    expect(checks, [loc.chromePasskeyReason('login.example.com')]);
  });

  testWidgets('a refused check can be repeated', (tester) async {
    final passkey = add('login.example.com');
    await start(tester);
    authenticate = () async => false;
    final (:answer, prompt: _) = await open(tester, options());
    await tap(tester, loc.chromePasskeyUse);
    expect(find.text(loc.chromeFailed), findsOneWidget);
    authenticate = () async => true;
    await tap(tester, 'sam');
    expectSigned(await finish(tester, answer), passkey);
    expect(checks, hasLength(2));
  });

  testWidgets('blames the check only if there was one', (tester) async {
    add('login.example.com');
    await start(tester, unlocked: false);
    final (:answer, :prompt) = await open(tester, options());
    // Something else is opening the vaults already. The last check failed.
    demo.opening = true;
    demo.profile!.presence.failed = true;
    await tap(tester, loc.chromePasskeyUse);
    expect(prompt.stage.value, PasskeyStage.offer);
    expect(checks, isEmpty);
    expect(find.text(loc.chromeFailed), findsNothing);
    demo.opening = false;
    await tap(tester, loc.cancel);
    expect(await finish(tester, answer), {'error': 'NotAllowedError'});
  });

  testWidgets('a refused check also leaves a locked vault locked', (
    tester,
  ) async {
    add('login.example.com');
    await start(tester, unlocked: false);
    authenticate = () async => false;
    final (:answer, prompt: _) = await open(tester, options());
    await tap(tester, loc.chromePasskeyUse);
    expect(find.text(loc.chromeFailed), findsOneWidget);
    expect(find.text('sam'), findsNothing);
    expect(demo.locked, isTrue);
    await tap(tester, loc.cancel);
    expect(await finish(tester, answer), {'error': 'NotAllowedError'});
  });

  for (final (label, reply) in [
    (loc.chromePasskeyOther, {'use': 'browser'}),
    (loc.chromePasskeyAlways, {'use': 'browser', 'always': true}),
    (loc.cancel, {'error': 'NotAllowedError'}),
  ]) {
    testWidgets('"$label" unlocks nothing', (tester) async {
      add('login.example.com');
      await start(tester, unlocked: false);
      final (:answer, prompt: _) = await open(tester, options());
      await tap(tester, label);
      expect(await finish(tester, answer), reply);
      expect(demo.locked, isTrue);
      expect(checks, isEmpty);
      await tester.pumpAndSettle();
      expect(find.text('Vault'), findsOneWidget);
    });
  }

  testWidgets('without a passkey the person still has the choice', (
    tester,
  ) async {
    add('other.example.com');
    await start(tester);
    final (:answer, prompt: _) = await open(tester, options());
    await tap(tester, loc.chromePasskeyUse);
    expect(find.text(loc.chromePasskeyNone), findsOneWidget);
    expect(checks, isEmpty);
    await tap(tester, loc.chromePasskeyOther);
    expect(await finish(tester, answer), {'use': 'browser'});
  });

  testWidgets('offers only the passkeys the website allows', (tester) async {
    final first = add('login.example.com', username: 'first');
    add('login.example.com', username: 'second', user: const [4]);
    await start(tester);
    var open1 = await open(tester, options());
    await tap(tester, loc.chromePasskeyUse);
    expect(find.text('first'), findsOneWidget);
    expect(find.text('second'), findsOneWidget);
    await tap(tester, 'first');
    expectSigned(await finish(tester, open1.answer), first);
    await tester.pumpAndSettle();
    open1 = await open(tester, options(allowed: [first]));
    await tap(tester, loc.chromePasskeyUse);
    expectSigned(await finish(tester, open1.answer), first);
  });

  testWidgets('a passkey of the parent domain needs a second look', (
    tester,
  ) async {
    final passkey = add('example.com', createdAt: 'https://www.example.com');
    await start(tester);
    final (:answer, :prompt) = await open<PasskeySignIn>(
      tester,
      options(rpId: 'example.com'),
    );
    expect(find.text(loc.chromePasskeyFor('example.com')), findsOneWidget);
    await tap(tester, loc.chromePasskeyUse);
    prompt.pick(prompt.matches.single);
    await tester.pump();
    expect(prompt.stage.value, PasskeyStage.choose);
    await tap(tester, 'sam');
    expect(find.text('www.example.com'), findsOneWidget);
    expect(find.text('login.example.com'), findsOneWidget);
    expect(checks, isEmpty);
    await tap(tester, loc.chromePasskeySignIn);
    expectSigned(await finish(tester, answer), passkey);
  });

  testWidgets('says that a subdomain created the passkey', (tester) async {
    add('example.com', createdAt: 'https://evil.example.com');
    await start(tester);
    final (:answer, prompt: _) = await open(
      tester,
      options(rpId: 'example.com'),
      origin: 'https://example.com',
    );
    await tap(tester, loc.chromePasskeyUse);
    expect(
      find.textContaining(loc.chromePasskeyCreatedOn('evil.example.com')),
      findsOneWidget,
    );
    await tap(tester, loc.cancel);
    expect(await finish(tester, answer), {'error': 'NotAllowedError'});
  });

  testWidgets('a second look works again after a refused check', (
    tester,
  ) async {
    final passkey = add('example.com', createdAt: 'https://www.example.com');
    await start(tester);
    authenticate = () async => false;
    final (:answer, prompt: _) = await open(
      tester,
      options(rpId: 'example.com'),
    );
    await tap(tester, loc.chromePasskeyUse);
    await tap(tester, 'sam');
    await tap(tester, loc.chromePasskeySignIn);
    expect(find.text(loc.chromeFailed), findsOneWidget);
    authenticate = () async => true;
    await tap(tester, 'sam');
    await tap(tester, loc.chromePasskeySignIn);
    expectSigned(await finish(tester, answer), passkey);
  });

  testWidgets('Cancel also works while a vault is closed', (tester) async {
    files.state = DatabaseState.closed;
    await start(tester, unlocked: false);
    final (:answer, :prompt) = await open(tester, options());
    await tap(tester, loc.chromePasskeyUse);
    demo.cancel(prompt);
    expect(await finish(tester, answer), {'error': 'NotAllowedError'});
    expect(demo.requestedUnlock, isFalse);
    expect(demo.busy, isFalse);
  });

  testWidgets('buttons ignore a click that comes too early', (tester) async {
    add('login.example.com');
    await start(tester);
    final answer = ask(jsonEncode(options()));
    await turns(tester);
    await tester.pump(const Duration(milliseconds: 100));
    final prompt = demo.pending! as PasskeyPrompt;
    await tester.tap(find.text(loc.chromePasskeyUse));
    await tester.pump();
    expect(prompt.stage.value, PasskeyStage.offer);
    await tester.pump(const Duration(seconds: 1));
    await tap(tester, loc.cancel);
    expect(await finish(tester, answer), {'error': 'NotAllowedError'});
  });

  testWidgets('leaving the page while the system asks signs nothing', (
    tester,
  ) async {
    add('login.example.com');
    await start(tester);
    final check = Completer<bool>();
    authenticate = () => check.future;
    final connection = StreamController<List<int>>();
    final (:answer, prompt: _) = await open(
      tester,
      options(),
      connection: connection,
    );
    await tap(tester, loc.chromePasskeyUse);
    expect(checks, hasLength(1));
    unawaited(connection.close());
    await tester.pump();
    check.complete(true);
    expect(await finish(tester, answer), isNull);
    expect(calls, contains('cancelAuthentication'));
    await tester.pumpAndSettle();
    expect(find.byType(PasskeyScreen), findsNothing);
  });

  testWidgets('a vault that changed while the system asks signs nothing', (
    tester,
  ) async {
    add('login.example.com');
    await start(tester);
    final check = Completer<bool>();
    authenticate = () => check.future;
    final (:answer, prompt: _) = await open(tester, options());
    await tap(tester, loc.chromePasskeyUse);
    files.isCurrent = false;
    check.complete(true);
    await tester.pump();
    expect(await finish(tester, answer), isNot(contains('response')));
  });

  testWidgets('a forgotten request ends after five minutes', (tester) async {
    add('login.example.com');
    await start(tester);
    final (:answer, prompt: _) = await open(tester, options());
    await tester.pump(const Duration(minutes: 5));
    expect(await finish(tester, answer), {'error': 'NotAllowedError'});
    await tester.pumpAndSettle();
    expect(find.text('Vault'), findsOneWidget);
  });

  group('a new passkey', () {
    /// Where the vaults are saved. The write waits for this if it is set.
    Completer<bool>? write;
    late List<KdbxFile> loaded;
    const refused = {'error': 'NotAllowedError'};

    Map<String, Object> creation({
      String? rpId = 'login.example.com',
      List<int> user = const [9, 9],
      List<Passkey> excluded = const [],
      Map<String, Object> more = const {},
    }) => {
      'publicKey': {
        'challenge': challenge,
        'rp': {'id': ?rpId},
        'user': {
          'id': base64Url.encode(user).replaceAll('=', ''),
          'name': 'new@example.com',
        },
        'pubKeyCredParams': [
          {'type': 'public-key', 'alg': -7},
        ],
        'excludeCredentials': [
          for (final passkey in excluded) ...[
            {'type': 'public-key', 'id': id(passkey)},
          ],
        ],
        ...more,
      },
    };

    Future<({Future<Map<String, dynamic>?> answer, NewPasskeyPrompt prompt})>
    openNew(
      WidgetTester tester, [
      Map<String, Object>? options,
      StreamController<List<int>>? connection,
    ]) async {
      final answer = ask(
        jsonEncode(options ?? creation()),
        step: PasskeyPrompt.create,
        connection: connection,
      );
      await turns(tester);
      await tester.pump(const Duration(seconds: 1));
      return (answer: answer, prompt: demo.pending! as NewPasskeyPrompt);
    }

    List<KdbxEntry> entries([KdbxFile? vault]) =>
        (vault ?? file).body.rootGroup.getAllEntries().toList();

    /// What a website would check.
    void expectCreated(
      Map<String, dynamic>? answer,
      KdbxEntry entry, {
      String rpId = 'login.example.com',
    }) {
      final response =
          jsonDecode(answer!['response'] as String) as Map<String, dynamic>;
      final passkey = KdbxPasskey.read(entry)!;
      expect(response['id'], id(passkey));
      expect(passkey.relyingParty, rpId);
      expect(passkey.userHandle, [9, 9]);
      final inner = response['response'] as Map<String, dynamic>;
      expect(
        jsonDecode(
          utf8.decode(
            base64Url.decode(
              base64Url.normalize(inner['clientDataJSON'] as String),
            ),
          ),
        ),
        {
          'type': 'webauthn.create',
          'challenge': challenge,
          'origin': site,
          'crossOrigin': false,
        },
      );
      expect(inner, contains('attestationObject'));
      expect(OpenPasskeys.plain(entry, KdbxPasskey.origin), site);
      expect(
        OpenPasskeys.plain(entry, KdbxKeyCommon.USER_NAME),
        'new@example.com',
      );
    }

    void openVaults() {
      final opened = {
        for (final (index, vault) in [file, ?files.work].indexed) ...{
          vault: KdbxOpenedFile(
            fileSource: FileSourceUrl(
              Uri.parse('https://vault.example/$index'),
              uuid: '$index',
            ),
            openedFile: OpenedFile(
              (b) => b
                ..lastOpenedAt = DateTime.utc(2025)
                ..autofillEnabled = true
                ..uuid = '$index'
                ..sourceType = OpenedFilesSourceType.Url
                ..sourcePath = 'fixture'
                ..name = 'Vault $index',
            ),
            kdbxFile: vault,
            kdbxFileContent: FileContent(Uint8List(0)),
          ),
        },
      };
      when(files.bloc.openedFiles).thenReturn(
        OpenedKdbxFiles({
          for (final file in opened.values) ...{file.fileSource: file},
        }),
      );
      when(files.bloc.fileForKdbxFile(any)).thenAnswer(
        (call) => opened[call.positionalArguments.single]!,
      );
    }

    setUp(() {
      write = null;
      loaded = [];
      final bloc = files.bloc;
      when(bloc.canAddSavedEntry(any)).thenReturn(true);
      when(bloc.refreshForSavedEntry(any)).thenAnswer((call) async {
        loaded.add(call.positionalArguments.single as KdbxFile);
        return true;
      });
      when(bloc.addSavedEntry(any, any)).thenAnswer((call) async {
        final target = call.positionalArguments.first as KdbxFile;
        final root = target.body.rootGroup;
        final entry = KdbxEntry.create(target, root);
        (call.positionalArguments[1] as void Function(KdbxEntry))(entry);
        if (await write?.future == false) {
          return false;
        }
        root.addEntry(entry);
        return true;
      });
      openVaults();
    });

    testWidgets('goes into the only vault after one check', (tester) async {
      await start(tester);
      final (:answer, prompt: _) = await openNew(tester);
      expect(find.text(loc.chromePasskeyCreate), findsOneWidget);
      expect(
        find.text(loc.chromePasskeyCreateOffer('new@example.com')),
        findsOneWidget,
      );
      await tap(tester, loc.chromePasskeyUse);
      expectCreated(await finish(tester, answer), entries().single);
      expect(checks, [loc.chromePasskeyCreateReason('login.example.com')]);
      expect(loaded, [file]);
      expect(demo.locked, isFalse);
      expect(demo.passkeyNotice, isNull);
      await tester.pumpAndSettle();
      expect(find.byType(PasskeyScreen), findsNothing);
    });

    testWidgets('unlocks a vault with the same check', (tester) async {
      await start(tester, unlocked: false);
      final (:answer, prompt: _) = await openNew(tester);
      await tap(tester, loc.chromePasskeyUse);
      expectCreated(await finish(tester, answer), entries().single);
      expect(checks, [loc.chromePasskeyCreateReason('login.example.com')]);
    });

    testWidgets('goes into the vault that somebody chose', (tester) async {
      final work = files.work = KdbxFormat().create(
        Database.work.credentials,
        'Work',
      );
      openVaults();
      await start(tester);
      final (:answer, prompt: _) = await openNew(tester);
      await tap(tester, loc.chromePasskeyUse);
      expect(checks, isEmpty);
      expect(find.text('Personal'), findsOneWidget);
      await tap(tester, 'Work');
      expectCreated(await finish(tester, answer), entries(work).single);
      expect(entries(), isEmpty);
    });

    testWidgets('for the whole domain needs a look at both addresses', (
      tester,
    ) async {
      await start(tester);
      final (:answer, prompt: _) = await openNew(
        tester,
        creation(rpId: 'example.com'),
      );
      await tap(tester, loc.chromePasskeyUse);
      expect(
        find.text(loc.chromePasskeyCreateLook('example.com')),
        findsOneWidget,
      );
      expect(find.text('login.example.com'), findsOneWidget);
      expect(checks, isEmpty);
      await tester.tap(
        find.widgetWithText(FilledButton, loc.chromePasskeyCreate),
      );
      expectCreated(
        await finish(tester, answer),
        entries().single,
        rpId: 'example.com',
      );
    });

    testWidgets('is refused for an account that has one', (tester) async {
      final known = add('login.example.com', user: [9, 9]);
      await start(tester);
      final (:answer, prompt: _) = await openNew(tester);
      await tap(tester, loc.chromePasskeyUse);
      expect(find.text(loc.chromePasskeyCreateExists), findsOneWidget);
      await tap(tester, loc.close);
      expect(await finish(tester, answer), refused);
      await tester.pumpAndSettle();

      // Only a website that names it gets to know.
      final again = await openNew(tester, creation(excluded: [known]));
      await tap(tester, loc.chromePasskeyUse);
      expect(find.text(loc.chromePasskeyCreateExists), findsOneWidget);
      await tap(tester, loc.close);
      expect(await finish(tester, again.answer), {
        'error': 'InvalidStateError',
      });
      expect(entries(), hasLength(1));
      verifyNever(files.bloc.addSavedEntry(any, any));
    });

    testWidgets('can be tried again or go to Chrome after a failure', (
      tester,
    ) async {
      await start(tester);
      write = Completer()..complete(false);
      final (:answer, prompt: _) = await openNew(tester);
      await tap(tester, loc.chromePasskeyUse);
      expect(find.text(loc.chromePasskeyCreateFailed), findsOneWidget);
      write = null;
      await tap(tester, loc.placeTryAgain);
      expectCreated(await finish(tester, answer), entries().single);
      await tester.pumpAndSettle();

      write = Completer()..complete(false);
      final other = await openNew(tester, creation(user: [8]));
      await tap(tester, loc.chromePasskeyUse);
      await tap(tester, loc.chromePasskeyCreateOther);
      expect(await finish(tester, other.answer), {'use': 'browser'});
    });

    testWidgets('has nowhere to go without a vault that can be saved', (
      tester,
    ) async {
      when(files.bloc.canAddSavedEntry(any)).thenReturn(false);
      await start(tester);
      final (:answer, prompt: _) = await openNew(tester);
      await tap(tester, loc.chromePasskeyUse);
      expect(find.text(loc.chromePasskeyCreateNoVault), findsOneWidget);
      await tap(tester, loc.cancel);
      expect(await finish(tester, answer), refused);
      expect(checks, isEmpty);
    });

    testWidgets('is not saved if the page is gone right before', (
      tester,
    ) async {
      await start(tester);
      final refresh = Completer<bool>();
      when(files.bloc.refreshForSavedEntry(any)).thenAnswer(
        (_) => refresh.future,
      );
      final connection = StreamController<List<int>>();
      final (:answer, prompt: _) = await openNew(tester, null, connection);
      await tap(tester, loc.chromePasskeyUse);
      unawaited(connection.close());
      await tester.pump();
      refresh.complete(true);
      expect(await finish(tester, answer), isNull);
      verifyNever(files.bloc.addSavedEntry(any, any));
      expect(demo.passkeyNotice, isNull);
    });

    testWidgets('is the same one if the website did not get it', (
      tester,
    ) async {
      await start(tester);
      write = Completer();
      final connection = StreamController<List<int>>();
      final (:answer, :prompt) = await openNew(tester, null, connection);
      await tap(tester, loc.chromePasskeyUse);
      expect(prompt.stage.value, PasskeyStage.saving);
      expect(find.text(loc.cancel), findsNothing);
      unawaited(connection.close());
      // AuthPass doesn't stay busy with a website that is gone.
      expect(await finish(tester, answer), isNull);
      expect(demo.busy, isFalse);
      expect(demo.passkeyNotice, isNull);
      write!.complete(true);
      await turns(tester);
      expect(demo.passkeyNotice, PasskeyNotice.savedOnly);
      expect(visible.value, isTrue);
      final entry = entries().single;
      await tester.pumpAndSettle();

      final again = await openNew(tester);
      expect(demo.passkeyNotice, isNull);
      await tap(tester, loc.chromePasskeyUse);
      expectCreated(await finish(tester, again.answer), entry);
      expect(entries(), [entry]);
      expect(checks, hasLength(2));
    });

    testWidgets('reaches the website however long saving takes', (
      tester,
    ) async {
      await start(tester);
      write = Completer();
      final (:answer, :prompt) = await openNew(tester);
      await tap(tester, loc.chromePasskeyUse);
      // Back to the vault, while it goes on.
      await tap(tester, loc.chromePasskeyCreateHide);
      expect(find.byType(PasskeyScreen), findsNothing);
      expect(find.text('Vault'), findsOneWidget);
      await tester.pump(const Duration(minutes: 8));
      expect(prompt.cancelled, isFalse);
      write!.complete(true);
      expectCreated(await finish(tester, answer), entries().single);
      expect(calls, isNot(contains('dismiss')));
    });

    testWidgets('is not told to a website after Cancel, also not again', (
      tester,
    ) async {
      final known = add('login.example.com', user: [9, 9], createdAt: site);
      await start(tester);
      final refresh = Completer<bool>();
      when(files.bloc.refreshForSavedEntry(any)).thenAnswer(
        (_) => refresh.future,
      );
      final (:answer, prompt: _) = await openNew(tester);
      await tap(tester, loc.chromePasskeyUse);
      await tap(tester, loc.cancel);
      // Doesn't wait for a slow storage.
      expect(await finish(tester, answer), refused);
      expect(demo.busy, isFalse);
      refresh.complete(true);
      await turns(tester);
      expect(OpenPasskeys.findIn([file], known.relyingParty), hasLength(1));
      expect(demo.passkeyNotice, isNull);
    });

    testWidgets('that is still being saved does not block the next request', (
      tester,
    ) async {
      await start(tester);
      write = Completer();
      Future<void> leave({required bool use}) async {
        final connection = StreamController<List<int>>();
        final (:answer, prompt: _) = await openNew(tester, null, connection);
        if (use) {
          await tap(tester, loc.chromePasskeyUse);
        }
        unawaited(connection.close());
        expect(await finish(tester, answer), isNull);
        expect(demo.busy, isFalse);
      }

      await leave(use: true);
      expect(demo.writing, isTrue);
      // Reloading again and again must not leave AuthPass without an answer,
      // or Chrome would create a second passkey.
      await leave(use: true);
      await leave(use: false);
      final status = await finish(
        tester,
        ask(null, step: 'status', origin: demo.origin),
      );
      expect(status!['passkeys'], ['get', 'create']);

      final again = await openNew(tester);
      await tap(tester, loc.chromePasskeyUse);
      expect(again.prompt.stage.value, PasskeyStage.busy);
      expect(find.text(loc.cancel), findsOneWidget);
      write!.complete(true);
      expectCreated(await finish(tester, again.answer), entries().single);
      // The website knows it now.
      expect(demo.passkeyNotice, isNull);
      expect(visible.value, isFalse);
    });

    testWidgets('that is still being saved can be cancelled again', (
      tester,
    ) async {
      await start(tester);
      write = Completer();
      final connection = StreamController<List<int>>();
      final first = await openNew(tester, null, connection);
      await tap(tester, loc.chromePasskeyUse);
      unawaited(connection.close());
      expect(await finish(tester, first.answer), isNull);
      final again = await openNew(tester);
      await tap(tester, loc.chromePasskeyUse);
      await tap(tester, loc.cancel);
      expect(await finish(tester, again.answer), refused);
      expect(checks, hasLength(1));
      write!.complete(true);
      await turns(tester);
      expect(entries(), hasLength(1));
      expect(demo.passkeyNotice, PasskeyNotice.savedOnly);
    });

    testWidgets('that is still being saved releases a login that gave up', (
      tester,
    ) async {
      await start(tester);
      write = Completer();
      final connection = StreamController<List<int>>();
      final first = await openNew(tester, null, connection);
      await tap(tester, loc.chromePasskeyUse);
      unawaited(connection.close());
      expect(await finish(tester, first.answer), isNull);
      final login = StreamController<List<int>>();
      final answer = ask(null, step: 'both', connection: login);
      await turns(tester);
      expect(demo.busy, isTrue);
      unawaited(login.close());
      expect(await finish(tester, answer), isNull);
      expect(demo.busy, isFalse);
      write!.complete(true);
      await turns(tester);
    });

    testWidgets('that changed the vault leaves the next request a new check', (
      tester,
    ) async {
      final known = add('login.example.com');
      await start(tester);
      final newer = await tester.runAsync(file.save);
      final refresh = Completer<void>();
      when(files.bloc.refreshForSavedEntry(any)).thenAnswer((_) async {
        await refresh.future;
        (await file.prepareRefresh(newer!)).apply();
        return true;
      });
      final connection = StreamController<List<int>>();
      final first = await openNew(tester, null, connection);
      await tap(tester, loc.chromePasskeyUse);
      unawaited(connection.close());
      expect(await finish(tester, first.answer), isNull);
      final (:answer, :prompt) = await open<PasskeySignIn>(tester, options());
      await tap(tester, loc.chromePasskeyUse);
      checks.clear();
      refresh.complete();
      expectSigned(await finish(tester, answer), known);
      expect(prompt.cancelled, isFalse);
      expect(checks, hasLength(1));
    });

    testWidgets('that its website did not get is told after other requests', (
      tester,
    ) async {
      add('login.example.com');
      await start(tester);
      write = Completer();
      final connection = StreamController<List<int>>();
      final first = await openNew(tester, null, connection);
      await tap(tester, loc.chromePasskeyUse);
      unawaited(connection.close());
      expect(await finish(tester, first.answer), isNull);
      final (:answer, prompt: _) = await open<PasskeySignIn>(tester, options());
      write!.complete(true);
      await turns(tester);
      expect(visible.value, isFalse);
      await tap(tester, loc.cancel);
      expect(await finish(tester, answer), refused);
      expect(demo.passkeyNotice, PasskeyNotice.savedOnly);
      expect(visible.value, isTrue);
      await tester.pumpAndSettle();

      // Only once.
      final next = await open<PasskeySignIn>(tester, options());
      expect(demo.passkeyNotice, isNull);
      await tap(tester, loc.cancel);
      expect(await finish(tester, next.answer), refused);
      expect(visible.value, isFalse);
    });

    testWidgets('that its website did not get is told until it can be read', (
      tester,
    ) async {
      add('login.example.com');
      await start(tester);
      write = Completer();
      final connection = StreamController<List<int>>();
      final first = await openNew(tester, null, connection);
      await tap(tester, loc.chromePasskeyUse);
      unawaited(connection.close());
      expect(await finish(tester, first.answer), isNull);
      // Chrome is in front when saving ends.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      write!.complete(true);
      await turns(tester);
      expect(visible.value, isTrue);

      final next = await open<PasskeySignIn>(tester, options());
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(demo.passkeyNotice, PasskeyNotice.savedOnly);
      await tap(tester, loc.cancel);
      expect(await finish(tester, next.answer), refused);
      expect(visible.value, isTrue);
      await tester.pumpAndSettle();

      final last = await open<PasskeySignIn>(tester, options());
      expect(demo.passkeyNotice, isNull);
      await tap(tester, loc.cancel);
      expect(await finish(tester, last.answer), refused);
    });

    testWidgets('that its website did not get is told after a login', (
      tester,
    ) async {
      await start(tester);
      write = Completer();
      final connection = StreamController<List<int>>();
      final first = await openNew(tester, null, connection);
      await tap(tester, loc.chromePasskeyUse);
      unawaited(connection.close());
      expect(await finish(tester, first.answer), isNull);
      final answer = ask(null, step: 'both');
      await turns(tester);
      expect(demo.pending, isNull);
      write!.complete(true);
      // Without a frame, as the list of logins would need the whole app.
      for (var i = 0; i < 20 && demo.pending == null; i++) {
        await tester.binding.delayed(const Duration(milliseconds: 1));
      }
      expect(demo.passkeyNotice, PasskeyNotice.savedOnly);
      demo.cancel(demo.pending!);
      await finish(tester, answer);
      expect(demo.passkeyNotice, PasskeyNotice.savedOnly);
      expect(visible.value, isTrue);
    });

    testWidgets('tells about a failure after somebody went on', (
      tester,
    ) async {
      await start(tester);
      write = Completer();
      final (:answer, prompt: _) = await openNew(tester);
      await tap(tester, loc.chromePasskeyUse);
      await tap(tester, loc.chromePasskeyCreateHide);
      write!.complete(false);
      expect(await finish(tester, answer), refused);
      expect(demo.passkeyNotice, PasskeyNotice.failed);
      expect(visible.value, isTrue);
    });

    testWidgets('ends the session if a vault changes after the website left', (
      tester,
    ) async {
      await start(tester);
      final newer = await tester.runAsync(file.save);
      final refresh = Completer<void>();
      when(files.bloc.refreshForSavedEntry(any)).thenAnswer((_) async {
        await refresh.future;
        (await file.prepareRefresh(newer!)).apply();
        return true;
      });
      final connection = StreamController<List<int>>();
      final (:answer, prompt: _) = await openNew(tester, null, connection);
      await tap(tester, loc.chromePasskeyUse);
      unawaited(connection.close());
      expect(await finish(tester, answer), isNull);
      expect(demo.locked, isFalse);
      refresh.complete();
      await turns(tester);
      expect(demo.locked, isTrue);
      verifyNever(files.bloc.addSavedEntry(any, any));
    });

    testWidgets('ends the session if the website leaves during a second try', (
      tester,
    ) async {
      await start(tester);
      final newer = await tester.runAsync(file.save);
      Completer<void>? refresh;
      when(files.bloc.refreshForSavedEntry(any)).thenAnswer((_) async {
        if (refresh != null) {
          await refresh.future;
        } else {
          (await file.prepareRefresh(newer!)).apply();
        }
        return true;
      });
      write = Completer()..complete(false);
      final connection = StreamController<List<int>>();
      final (:answer, :prompt) = await openNew(tester, null, connection);
      await tap(tester, loc.chromePasskeyUse);
      expect(prompt.stage.value, PasskeyStage.problem);
      refresh = Completer();
      await tap(tester, loc.placeTryAgain);
      expect(demo.writing, isTrue);
      unawaited(connection.close());
      expect(await finish(tester, answer), isNull);
      refresh.complete();
      await turns(tester);
      // Nobody agreed to use the newer version for logins.
      expect(demo.locked, isTrue);
      expect(entries(), isEmpty);
    });

    testWidgets('survives a newer version of the vault, unlike the session', (
      tester,
    ) async {
      await start(tester);
      final newer = await tester.runAsync(file.save);
      when(files.bloc.refreshForSavedEntry(any)).thenAnswer((_) async {
        (await file.prepareRefresh(newer!)).apply();
        return true;
      });
      final (:answer, prompt: _) = await openNew(tester);
      await tap(tester, loc.chromePasskeyUse);
      expectCreated(await finish(tester, answer), entries().single);
      expect(demo.locked, isTrue);
      expect(demo.passkeyNotice, isNull);
    });

    for (final (name, value) in [
      ('another site id', creation(rpId: 'example.org')),
      ('a suggestion', {...creation(), 'mediation': 'conditional'}),
      (
        'only other algorithms',
        creation(
          more: {
            'pubKeyCredParams': [
              {'type': 'public-key', 'alg': -257},
            ],
          },
        ),
      ),
      (
        'a security key',
        creation(
          more: {
            'authenticatorSelection': {
              'authenticatorAttachment': 'cross-platform',
            },
          },
        ),
      ),
      ('a company', creation(more: {'attestation': 'enterprise'})),
      (
        'required storage',
        creation(
          more: {
            'extensions': {'largeBlob': 'required'},
          },
        ),
      ),
      ('a long user id', creation(user: List.filled(65, 1))),
      (
        'an unknown kind of credential',
        creation(
          more: {
            'excludeCredentials': [
              {'type': 'other', 'id': 'AQID'},
            ],
          },
        ),
      ),
    ]) {
      testWidgets('is left to Chrome for $name', (tester) async {
        await start(tester);
        expect(
          await finish(
            tester,
            ask(jsonEncode(value), step: PasskeyPrompt.create),
          ),
          {'use': 'browser'},
        );
        expect(demo.pending, isNull);
        expect(calls, isNot(contains('activate')));
      });
    }

    testWidgets('may use the usual algorithms and the host', (tester) async {
      await start(tester);
      final (:answer, prompt: _) = await openNew(
        tester,
        creation(rpId: null, more: {'pubKeyCredParams': const <Object>[]}),
      );
      await tap(tester, loc.chromePasskeyUse);
      expectCreated(await finish(tester, answer), entries().single);
    });
  });
}
