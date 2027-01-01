import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:authpass/browser/desktop_browser.dart';
import 'package:authpass/browser/frame.dart';
import 'package:authpass/browser/main.dart' show DemoConnection, handle;
import 'package:authpass/browser/pairing.dart';
import 'package:authpass/browser/presence.dart';
import 'package:authpass/browser/request_screen.dart';
import 'package:authpass/browser/sample_files.dart';
import 'package:autofill_shared/human_autofill_matcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:path/path.dart' as p;

import '../../_tools/chrome_fill/generate.dart' show generateSamples;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const origin = 'https://login.example.com:8443';
  const hello = {
    'run': 'run',
    'commitment': 'promise',
    'signing': 'profile',
    'box': 'recipient',
  };
  const request = {
    'run': 'run',
    'app': 'session',
    'origin': origin,
    'step': 'both',
    'nonce': '11111111-2222-4333-8444-555555555555',
  };
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Demo demo;
  late SampleFiles files;
  late Directory directory;
  File resource(Database db) => File(p.join(directory.path, db.filename));
  Map<Object?, Object?>? stored;
  final windows = <String>[];
  late Future<bool> Function() authenticate;
  var commits = 0;
  var writable = true;
  var resetRequired = false;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('chrome-kdbx');
    files = SampleFiles(directory, await generateSamples(directory));
  });

  tearDownAll(() async {
    await directory.delete(recursive: true);
  });

  setUp(() {
    stored = null;
    commits = 0;
    writable = true;
    resetRequired = false;
    authenticate = () async => true;
    // Test the Runner policy here. The signed Chrome smoke tests exercise
    // the actual Web Crypto and CryptoKit operations together.
    messenger.setMockMethodCallHandler(demoChannel, (call) async {
      switch (call.method) {
        case 'commit':
          expect(call.arguments, {'run': 'run'});
          commits++;
          return 'promise';
        case 'offer':
          return {'app': 'session', 'code': 'DEMO'};
        case 'verify':
          return (call.arguments as Map<Object?, Object?>)['signature'] ==
              'valid';
        case 'authenticate':
          return authenticate();
        case 'cancelAuthentication':
          return null;
        case 'requested' || 'activate' || 'dismiss':
          windows.add(call.method);
          return null;
        case 'seal':
          return (call.arguments as Map<Object?, Object?>)['reply'];
        case 'configured':
          return false;
        case 'elapsed':
          return 0;
        case 'remember':
        case 'update':
          if (!writable) {
            resetRequired = true;
            return false;
          }
          stored = call.arguments! as Map<Object?, Object?>;
          return true;
        case 'restore':
          return resetRequired ? null : stored ?? {};
        case 'forget':
          if (!writable) {
            resetRequired = true;
            return false;
          }
          resetRequired = false;
          stored = null;
          return true;
        default:
          fail('Unexpected operation');
      }
    });
    demo = Demo('run', origin, files, configured: true);
  });

  tearDown(() async {
    if (demo.profile != null) {
      await demo.forget();
    }
    messenger.setMockMethodCallHandler(demoChannel, null);
    demo.dispose();
  });

  Future<Profile> start() async {
    demo.start();
    final profile = demo.profile!;
    expect(await profile.commit(), 'promise');
    expect(await profile.offer(hello), 'session');
    return profile;
  }

  Future<Profile> pair(Database database) async {
    final profile = await start();
    final approval = demo.confirm(profile);
    profile.approve({database}, Frequency.recent);
    final receipt = jsonEncode({
      ...request,
      'step': 'stored',
      'nonce': await approval,
    });
    expect(await profile.authorize(receipt, 'valid'), 'stored');
    expect(await demo.activate(profile), isTrue);
    expect(await profile.authorize(receipt, 'valid'), isNull);
    return profile;
  }

  testWidgets('a comparison expires without granting access', (tester) async {
    final profile = await start();
    final approval = demo.confirm(profile);
    await tester.pump(const Duration(seconds: 91));
    expect(await approval, isNull);
    expect(demo.profile, isNull);
    expect(profile.candidates(demo.databases), isEmpty);
  });

  // Sends one message like the helper does and returns the answer, if any.
  // The connection opens at once, even if the message waits for [after].
  Future<Object?> send(
    Map<String, Object> message, {
    Future<void>? after,
  }) async {
    final visible = PreviewVisibility(true);
    addTearDown(visible.dispose);
    final input = StreamController<List<int>>();
    final body = utf8.encode(jsonEncode(message));
    final frame = [
      ...Uint8List.sublistView(Uint32List.fromList([body.length])),
      ...body,
    ];
    if (after == null) {
      input.add(frame);
    } else {
      unawaited(after.then((_) => input.add(frame)));
    }
    Object? answer;
    await handle(
      DemoConnection(
        input.stream,
        () async => true,
        () => true,
        (bytes) async => answer = jsonDecode(utf8.decode(bytes.sublist(4))),
        () {},
      ),
      demo,
      visible,
    );
    await input.close();
    return answer;
  }

  test('fixes its key before Chrome sends one, once per pairing', () async {
    const ask = {'discover': true, 'pairing': 2};
    // Not waiting is an answer, so that Chrome can tell it from an old app.
    expect(await send(ask), {'run': 'run'});
    expect(await send({'discover': true, 'pairing': 1}), isNull);
    expect(commits, 0);
    demo.start();
    final profile = demo.profile!;
    // Nobody asked for the commitment yet.
    expect(await send(hello), isNull);
    expect(await send(ask), {'run': 'run', 'commitment': 'promise'});
    expect(await send(ask), {'run': 'run', 'commitment': 'promise'});
    expect(commits, 1);
    expect(await send({...hello, 'commitment': 'other'}), isNull);
    expect(await send({...hello, 'extra': 'value'}), isNull);
    expect(profile.app, isNull);
    expect(await send(hello), {'app': 'session'});
    expect(await send(ask), {'run': 'run'});
    // The usual question gets the same answer as before.
    expect(await send({'discover': true}), {'run': 'run'});
    await demo.forget();
    demo.start();
    expect(await send(ask), {'run': 'run', 'commitment': 'promise'});
    expect(commits, 2);
  });

  test('Chrome can open the page for pairing, but not start it', () async {
    const ask = {'open': 'pairing'};
    expect(demo.pairingAsked, isFalse);
    expect(await send({...ask, 'more': 1}), isNull);
    expect(await send({'open': 'vault'}), isNull);
    expect(demo.pairingAsked, isFalse);
    expect(await send(ask), {'run': 'run'});
    expect(demo.pairingAsked, isTrue);
    expect(demo.profile, isNull);
    expect(await send({'discover': true, 'pairing': 2}), {'run': 'run'});
    demo.pairingPageClosed();

    // Nothing may cover what AuthPass asks right now.
    demo.busy = true;
    expect(await send(ask), isNull);
    demo
      ..busy = false
      ..saving = true;
    expect(await send(ask), isNull);
    demo.saving = false;
    unawaited(demo.requestUnlock());
    expect(await send(ask), isNull);
    expect(demo.pairingAsked, isFalse);
  });

  test('an old connection cannot replace the key of a new attempt', () async {
    const ask = {'discover': true, 'pairing': 2};
    demo.start();
    final later = Completer<void>();
    final old = send(ask, after: later.future);
    await demo.forget();
    demo.start();
    expect(await send(ask), {'run': 'run', 'commitment': 'promise'});
    later.complete();
    expect(await old, {'run': 'run'});
    expect(commits, 1);
    expect(await send(hello), {'app': 'session'});
  });

  test('never pairs with an extension that skips the commitment', () async {
    final old = {...hello}..remove('commitment');
    demo.start();
    final profile = demo.profile!;
    for (final asked in [false, true]) {
      if (asked) {
        await profile.commit();
      }
      expect(await send(old), isNull);
      expect(profile.app, isNull);
      expect(profile.code, isNull);
      expect(profile.tooOld, isTrue);
    }
    // An updated extension can still use the same attempt.
    expect(await send(hello), {'app': 'session'});
    expect(profile.tooOld, isFalse);
  });

  testWidgets('the time limit starts again with the comparison', (
    tester,
  ) async {
    final profile = await start();
    await tester.pump(const Duration(seconds: 80));
    unawaited(demo.confirm(profile));
    await tester.pump(const Duration(seconds: 80));
    expect(demo.profile, same(profile));
    expect(demo.expired, isFalse);
    await tester.pump(const Duration(seconds: 11));
    expect(demo.profile, isNull);
    expect(demo.expired, isTrue);
    demo.start();
    expect(demo.expired, isFalse);
    await demo.forget();
    expect(demo.expired, isFalse);
  });

  for (final open in [true, false]) {
    test('pairing returns to Chrome ${open ? 'if' : 'unless'} its screen '
        'is still open', () async {
      windows.clear();
      final visible = PreviewVisibility(true);
      addTearDown(visible.dispose);
      Future<Map<String, dynamic>> ask(String step, String nonce) async {
        final input = StreamController<List<int>>();
        final answer = Completer<Map<String, dynamic>>();
        input.add(
          Frame.encode({
            'body': jsonEncode({...request, 'step': step, 'nonce': nonce}),
            'signature': 'valid',
          }),
        );
        await handle(
          DemoConnection(
            input.stream,
            () async => true,
            () => true,
            (bytes) async {
              final reply = jsonDecode(utf8.decode(bytes.sublist(4)));
              final sealed = (reply as Map<String, dynamic>)['sealed'];
              answer.complete(
                jsonDecode(sealed as String) as Map<String, dynamic>,
              );
            },
            () {},
          ),
          demo,
          visible,
        );
        await input.close();
        return answer.future;
      }

      final profile = await start();
      final offer = ask('pair', request['nonce']!);
      while (!profile.comparing) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      profile.approve({Database.personal}, Frequency.recent);
      final challenge = (await offer)['challenge'] as String;
      // Chrome has nothing to show yet.
      expect(windows, ['requested']);
      visible.value = open;
      expect(await ask('stored', challenge), {'paired': true});
      expect(windows, [
        'requested',
        if (open) ...['dismiss'],
      ]);
    });
  }

  testWidgets('approval expires if key storage is not confirmed', (
    tester,
  ) async {
    final profile = await start();
    final approval = demo.confirm(profile);
    profile.approve({Database.personal}, Frequency.recent);
    expect(await approval, isNotNull);
    final wrong = jsonEncode({...request, 'step': 'stored'});
    expect(await profile.authorize(wrong, 'valid'), isNull);
    expect(await profile.authorize(jsonEncode(request), 'valid'), isNull);
    expect(await demo.activate(profile), isFalse);
    expect(profile.candidates(demo.databases), isEmpty);
    await tester.pump(const Duration(seconds: 91));
    expect(demo.profile, isNull);
  });

  test(
    'knows an extension that was installed by hand and is outdated',
    () async {
      final manifest =
          jsonDecode(
                File(
                  '../browser_extensions/autofill/chrome/manifest.json',
                ).readAsStringSync(),
              )
              as Map<String, dynamic>;
      expect(extensionVersion, manifest['version']);
      final profile = await start();
      var nonce = 0;
      Future<String?> pair([Map<String, Object?> manual = const {}]) =>
          profile.authorize(
            jsonEncode({
              ...request,
              'step': 'pair',
              'nonce': '${nonce++}'.padLeft(36, '0'),
              ...manual,
            }),
            'valid',
          );

      expect(await pair({'manual': '0.4.10'}), 'pair');
      expect(profile.outdated, isTrue);
      for (final invalid in [null, 1, '', '0.4', '0.4.0-beta', '0.4.0\n']) {
        expect(await pair({'manual': invalid}), isNull, reason: '$invalid');
      }
      expect(await pair({'other': '0.4.0'}), isNull);
      expect(await pair({'manual': extensionVersion}), 'pair');
      expect(profile.outdated, isFalse);
      expect(await pair({'manual': '0.10.0'}), 'pair');
      expect(profile.outdated, isTrue);
      expect(await pair({'manual': '1.2.0'}), 'pair');
      expect(profile.outdated, isFalse);
      // Older store clients don't send a version.
      expect(await pair({'manual': '0.4.0'}), 'pair');
      expect(await pair(), 'pair');
      expect(profile.outdated, isFalse);
    },
  );

  test('only authorized browser actions supply a store version', () async {
    final profile = await pair(Database.work);
    var nonce = 0;
    Future<String?> ask(
      Map<String, Object?> fields, [
      String signature = 'valid',
    ]) => profile.authorize(
      jsonEncode({
        ...request,
        'nonce': '${nonce++}'.padLeft(36, '0'),
        ...fields,
      }),
      signature,
    );

    expect(await ask({'manual': '0.6.0'}), 'both');
    expect(profile.clientVersion, '0.6.0');
    expect(profile.outdated, isTrue);
    expect(await ask({'version': '0.8.1'}, 'invalid'), isNull);
    expect(await ask({'version': '0.8.1', 'manual': '0.7.0'}), isNull);
    expect(await ask({'version': '0.8.1', 'step': 'status'}), isNull);
    for (final invalid in [null, 8, '', '0.8', '0.8.1\n', '0.8.1-private']) {
      expect(await ask({'version': invalid}), isNull);
    }
    expect(profile.clientVersion, '0.6.0');
    expect(await ask({'version': '0.7.0'}), 'both');
    expect(profile.outdated, isFalse);
    expect(profile.clientVersion, '0.7.0');
    expect(await ask({}), 'both');
    expect(profile.clientVersion, isNull);
  });

  test(
    'no fill before approval and no replacement of a pending offer',
    () async {
      final profile = await start();
      expect(await profile.offer(hello), isNull);
      expect(await profile.authorize(jsonEncode(request), 'valid'), isNull);
      final proof = jsonEncode({...request, 'step': 'pair'});
      expect(await profile.authorize(proof, 'valid'), 'pair');
      final approval = demo.confirm(profile);
      profile.approve({}, Frequency.recent);
      expect(profile.confirmed, isFalse);
      await demo.forget();
      expect(await approval, isNull);
      expect(profile.scope, isEmpty);
    },
  );

  test(
    'scope limits candidates and release, including after re-pairing',
    () async {
      final profile = await pair(Database.work);
      expect(demo.databases.keys, [Database.work]);
      final work = profile.candidates(demo.databases);
      expect(work, hasLength(2));
      final personal = (await files.open(Database.personal))!;
      addTearDown(personal.dispose);
      expect(
        profile.candidates({...demo.databases, Database.personal: personal}),
        orderedEquals(work),
      );
      expect(demo.allows(profile, work.first), isTrue);
      expect(
        demo.allows(profile, personal.body.rootGroup.entries.first),
        isFalse,
      );
      final pending = Request(
        origin,
        'both',
        profile.candidates(demo.databases),
      );
      demo.pending = pending;
      await demo.forget();
      expect(await pending.choice.future, isNull);
      expect(profile.candidates(demo.databases), isEmpty);
      final next = await pair(Database.work);
      expect(demo.allows(profile, work.first), isFalse);
      expect(demo.allows(next, work.first), isFalse);
      expect(demo.allows(next, next.candidates(demo.databases).first), isTrue);
    },
  );

  test('Firefox allows sealed saves but refuses frames and passkeys', () async {
    demo.browser = DesktopBrowser.firefox;
    final profile = await pair(Database.personal);
    for (final fields in [
      {
        'above': [origin],
      },
      {'step': 'passkey-get', 'options': '{}'},
      {'step': 'passkey-create', 'options': '{}'},
      {'step': 'save-login'},
    ]) {
      expect(
        await profile.authorize(jsonEncode({...request, ...fields}), 'valid'),
        isNull,
      );
    }
    final save = {...request, 'step': 'save-login', 'options': 'sealed'};
    expect(await profile.authorize(jsonEncode(save), 'valid'), 'save-login');
  });

  for (final browser in DesktopBrowser.values) {
    test('restores the selected ${browser.name} profile locked', () async {
      demo.browser = browser;
      await pair(Database.work);
      expect(
        stored!['browser'],
        browser == DesktopBrowser.chrome ? null : browser.name,
      );
      demo.dispose();
      demo = Demo('again', origin, files, configured: true);
      await demo.restore();
      if (!browser.available) {
        expect(demo.storageError, isTrue);
        expect(demo.profile, isNull);
        return;
      }
      expect(demo.browser, browser);
      expect(demo.profile!.browser, browser);
      expect(demo.locked, isTrue);
    });
  }

  test(
    'restore only the acknowledged grant and require a fresh unlock',
    () async {
      await pair(Database.work);
      await demo.changeFrequency(Frequency.every);
      demo.dispose();
      demo = Demo('again', origin, files, configured: true);
      await demo.restore();
      final restored = demo.profile!;
      expect(demo.locked, isTrue);
      expect(restored.scope, {Database.work});
      expect(restored.presence.frequency, Frequency.every);
      expect(restored.candidates(demo.databases), isEmpty);
      expect(await restored.authorize(jsonEncode(request), 'valid'), isNull);
      authenticate = () async => false;
      expect(await demo.unlock(), isFalse);
      expect(demo.locked, isTrue);
      authenticate = () async => true;
      expect(await demo.unlock(), isTrue);
      final entry = restored.candidates(demo.databases).first;
      expect(demo.allows(restored, entry), isTrue);
      demo.lock();
      expect(demo.allows(restored, entry), isFalse);
      await demo.forget();
      await demo.restore();
      expect(demo.profile, isNull);
    },
  );

  test(
    'lock cancels the choice, drops approval and rejects a late unlock',
    () async {
      final current = await pair(Database.personal);
      final pending = Request(
        origin,
        'both',
        current.candidates(demo.databases),
      );
      demo.pending = pending;
      demo.lock();
      expect(await pending.choice.future, isNull);
      expect(pending.cancelled, isTrue);
      final delayed = Completer<bool>();
      authenticate = () => delayed.future;
      final request = demo.requestUnlock();
      final opening = demo.unlock();
      demo.lock();
      delayed.complete(true);
      expect(await opening, isFalse);
      expect(await request, isFalse);
      expect(demo.databases, isEmpty);
      authenticate = () async => false;
      expect(await current.presence.fill(origin), isFalse);
    },
  );

  test(
    'Never still requires device authentication for one unlock at a time',
    () async {
      stored = {
        'app': 'session',
        'scope': 'personal,work',
        'files': files.identity(Database.values.toSet()),
        'configured': 'true',
        'frequency': 'never',
      };
      await demo.restore();
      authenticate = () async => false;
      expect(await demo.unlock(), isFalse);
      authenticate = () async => true;
      final results = await Future.wait([demo.unlock(), demo.unlock()]);
      expect(results, unorderedEquals([true, false]));
      expect(demo.databases, hasLength(2));
    },
  );

  test(
    'unavailable storage blocks access and replacement until reset',
    () async {
      await pair(Database.personal);
      writable = false;
      await demo.changeFrequency(Frequency.every);
      expect(demo.storageError, isTrue);
      expect(demo.locked, isTrue);
      await demo.forget();
      demo.start();
      expect(demo.profile, isNull);
      writable = true;
      expect(stored, isNotNull);
      demo.dispose();
      demo = Demo('again', origin, files, configured: true);
      await demo.restore();
      expect(demo.storageError, isTrue);
      expect(demo.profile, isNull);
      await demo.forget();
      expect(demo.storageError, isFalse);
      expect(stored, isNull);
    },
  );

  test('invalid scope and changed presence setup fail closed', () async {
    await pair(Database.personal);
    demo.dispose();
    demo = Demo('again', origin, files, configured: true);
    stored!['scope'] = 'personal,unknown';
    await demo.restore();
    expect(demo.storageError, isTrue);
    expect(demo.profile, isNull);
    stored!['scope'] = 'personal';
    stored!['configured'] = 'false';
    await demo.restore();
    expect(demo.profile, isNull);
  });

  test(
    'encrypted resources require the right key and retain nested groups',
    () async {
      final personal = await resource(Database.personal).readAsBytes();
      await expectLater(
        KdbxFormat().read(personal, Database.work.credentials),
        throwsA(isA<KdbxInvalidKeyException>()),
      );
      stored = {
        'app': 'session',
        'scope': 'personal,work',
        'files': files.identity(Database.values.toSet()),
        'configured': 'true',
        'frequency': 'every',
      };
      await demo.restore();
      expect(await demo.unlock(), isTrue);
      final profile = demo.profile!;
      final entries = profile.candidates(demo.databases);
      final all = demo.databases.values.expand(
        (f) => f.body.rootGroup.getAllEntries(),
      );
      expect(all, hasLength(6));
      expect(entries, hasLength(4));
      expect(all.where((entry) => entry.isInRecycleBin()), hasLength(1));
      for (final entry in all.where((entry) => !entries.contains(entry))) {
        expect(demo.allows(profile, entry), isFalse);
      }
      final matches = HumanAutofillMatcher(frameOrigin: origin).rank(entries);
      expect(matches.exactHost, hasLength(2));
      expect(matches.otherLogins, hasLength(1));
      for (final entry in matches.exactHost) {
        expect(entry.parent?.parent, isNotNull);
        expect(
          entry.getString(KdbxKeyCommon.PASSWORD) is ProtectedValue,
          isTrue,
        );
      }
      final original = demo.databases[Database.personal]!;
      demo.lock();
      expect(await demo.unlock(), isTrue);
      final reopened = demo.databases[Database.personal]!;
      expect(identical(original, reopened), isFalse);
      expect(original.body.rootGroup.uuid, reopened.body.rootGroup.uuid);
      expect(demo.allows(profile, matches.exactHost.first), isFalse);
    },
  );

  test(
    'a substituted file cancels selection and blocks partial reopen',
    () async {
      stored = {
        'app': 'session',
        'scope': 'personal,work',
        'files': files.identity(Database.values.toSet()),
        'configured': 'true',
        'frequency': 'every',
      };
      await demo.restore();
      expect(await demo.unlock(), isTrue);
      final profile = demo.profile!;
      final pending = Request(
        origin,
        'both',
        profile.candidates(demo.databases),
      );
      demo.pending = pending;
      final target = resource(Database.work);
      final original = await target.readAsBytes();
      addTearDown(() => target.writeAsBytes(original));
      await resource(Database.personal).copy(target.path);
      expect(demo.allows(profile, pending.entries.first), isFalse);
      expect(await pending.choice.future, isNull);
      expect(demo.locked, isTrue);
      expect(await demo.unlock(), isFalse);
      expect(demo.databases, isEmpty);
      expect(demo.fileError, isTrue);
      await target.delete();
      final waiting = demo.requestUnlock();
      expect(await demo.unlock(), isFalse);
      expect(demo.requestedUnlock, isFalse);
      expect(await waiting, isFalse);
      expect(demo.databases, isEmpty);
    },
  );

  test('a rebuilt app cannot inherit a grant for different samples', () async {
    await pair(Database.work);
    demo.dispose();
    final changed = SampleFiles(directory, {
      ...files.pins,
      Database.work: 'new',
    });
    demo = Demo('again', origin, changed, configured: true);
    await demo.restore();
    expect(demo.storageError, isTrue);
    expect(demo.profile, isNull);
    expect(demo.databases, isEmpty);
  });

  test('a lock during decryption invalidates the opening session', () async {
    final profile = await pair(Database.personal);
    demo.lock();
    final started = Completer<void>();
    demo.addListener(() {
      if (demo.opening && !started.isCompleted) {
        started.complete();
      }
    });
    final unlock = demo.unlock();
    await started.future;
    demo.lock();
    expect(await unlock, isFalse);
    expect(profile.candidates(demo.databases), isEmpty);
  });

  test('a closed file cancels an outstanding request', () async {
    final profile = await pair(Database.personal);
    final pending = Request(origin, 'both', profile.candidates(demo.databases));
    demo.pending = pending;
    demo.databases.values.single.dispose();
    expect(await pending.choice.future, isNull);
    expect(demo.locked, isTrue);
  });

  test(
    'refuse literal field references and invalidate edits after selection',
    () async {
      final profile = await pair(Database.personal);
      final entry = profile.candidates(demo.databases).first;
      final pending = Request(origin, 'both', [entry])..choose(entry);
      demo.pending = pending;
      entry.setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromString('prefix{ref:P@I:abc}'),
      );
      expect(samplePasswordForFill(entry) == null, isTrue);
      entry.setString(KdbxKeyCommon.USER_NAME, PlainValue('{REF:U@I:abc}'));
      expect(profile.candidates(demo.databases).contains(entry), isFalse);
      expect(demo.allows(profile, entry), isFalse);
      expect(pending.cancelled, isTrue);
    },
  );

  test('an embedded page belongs to the site of every page above it', () async {
    final profile = await pair(Database.personal);
    var serial = 0;
    Future<String?> authorize(
      String site,
      Object? above, {
      String step = 'both',
    }) => profile.authorize(
      jsonEncode({
        ...request,
        'origin': site,
        'step': step,
        'nonce': '${++serial}'.padLeft(36, '0'),
        'above': above,
      }),
      'valid',
      allowSite: demo.allowsSite,
    );
    const site = 'https://login.example.com';
    const top = 'https://www.example.com';
    for (final above in [
      [top],
      [site],
      ['https://example.com:8443'],
      ['https://a.b.example.com', top],
    ]) {
      expect(await authorize(site, above), 'both', reason: '$above');
    }
    expect(await authorize(site, [top], step: 'code'), 'code');
    expect(await authorize('https://a.example.co.uk', [top]), isNull);
    expect(
      await authorize('https://a.example.co.uk', ['https://example.co.uk']),
      'both',
    );
    // Different customers, although the last two labels are the same.
    for (final (site, top) in [
      ('https://a.github.io', 'https://b.github.io'),
      ('https://a.github.io', 'https://github.io'),
      ('https://a.co.uk', 'https://b.co.uk'),
    ]) {
      expect(await authorize(site, [top]), isNull, reason: '$site in $top');
    }
    for (final above in [
      null,
      top,
      <String>[],
      [null],
      ['https://www.example.org'],
      ['https://www.example.org', top],
      [top, 'https://www.example.org'],
      ['http://www.example.com'],
      ['null'],
      ['about:srcdoc'],
      ['$top/'],
      ['$top/path'],
      ['$top:443'],
      ['https://WWW.example.com'],
      List.filled(5, top),
    ]) {
      expect(await authorize(site, above), isNull, reason: '$above');
    }
    // Only a fill can come from an embedded page.
    expect(await authorize(origin, [origin], step: 'status'), isNull);
    expect(await authorize(origin, [origin]), 'both');
  });

  test(
    'other HTTPS sites are on by default, can be turned off, exact ports',
    () async {
      final profile = await pair(Database.personal);
      var serial = 0;
      Future<String?> authorize(String site, {String step = 'both', int? id}) =>
          profile.authorize(
            jsonEncode({
              ...request,
              'origin': site,
              'step': step,
              'nonce': (id ?? ++serial).toString().padLeft(36, '0'),
            }),
            'valid',
            allowSite: demo.allowsSite,
          );
      const site = 'https://accounts.example.com:8443';
      expect(demo.otherSites, isTrue);
      demo.setOtherSites(false);
      expect(await authorize(site, id: 0), isNull);
      demo.setOtherSites(true);
      expect(await authorize(site, id: 0), isNull);
      expect(await authorize(site, step: 'status'), isNull);
      for (final invalid in [
        'http://example.com',
        'https://localhost',
        'https://127.0.0.1',
        'https://example.com/',
        'https://example.com:443',
        'https://example.com@other.example.com',
        'https://xn--bad.com',
        'https://example.com/path',
        'https://example.com:99999',
      ]) {
        expect(await authorize(invalid), isNull, reason: invalid);
      }
      expect(await authorize(site), 'both');
      expect(await authorize(site, step: 'code'), 'code');
      expect(await authorize(site, step: 'seed'), isNull);
      final entries = profile.candidates(demo.databases);
      final entry = entries.singleWhere(
        (e) =>
            e.getString(KdbxKeyCommon.USER_NAME)?.getText() ==
            'personal@example.com',
      );
      demo.pending = Request(site, 'both', entries);
      expect(demo.allows(profile, entry), isTrue);
      demo.pending = Request('https://accounts.example.com', 'both', entries);
      expect(demo.allows(profile, entry), isFalse);
      demo.pending = null;
      await demo.forget();
      // Disconnecting removes the saved choice, so the default returns.
      expect(demo.otherSites, isTrue);
      expect(demo.allowsSite(site), isTrue);
    },
  );

  test(
    'turning other sites off survives a restart, old grants default on',
    () async {
      await pair(Database.personal);
      await demo.changeOtherSites(false);
      expect(demo.otherSites, isFalse);
      expect(stored?['otherSites'], 'false');
      demo.dispose();
      demo = Demo('again', origin, files, configured: true);
      await demo.restore();
      expect(demo.profile, isNotNull);
      expect(demo.otherSites, isFalse);
      expect(demo.allowsSite('https://accounts.example.com'), isFalse);
      await demo.forget();
      stored = {
        'app': 'session',
        'scope': 'personal',
        'files': files.identity({Database.personal}),
        'configured': 'true',
        'frequency': 'recent',
      };
      await demo.restore();
      expect(demo.profile, isNotNull);
      expect(demo.otherSites, isTrue);
    },
  );

  test('a failed save for other sites blocks access until reset', () async {
    await pair(Database.personal);
    writable = false;
    await demo.changeOtherSites(false);
    expect(demo.storageError, isTrue);
    expect(demo.locked, isTrue);
  });

  test('only a new password and passkeys come with a description', () async {
    final profile = await pair(Database.personal);
    var serial = 0;
    Future<String?> authorize(String step, Map<String, Object?> more) =>
        profile.authorize(
          jsonEncode({
            ...request,
            'step': step,
            'nonce': '${++serial}'.padLeft(36, '0'),
            ...more,
          }),
          'valid',
          allowSite: demo.allowsSite,
        );
    const step = 'new-login';
    const previous = '11111111-2222-4333-8444-555555555555';
    expect(await authorize('password', {'options': previous}), 'password');
    expect(
      await authorize('password', {
        'options': previous,
        'above': [origin],
      }),
      isNull,
    );
    expect(await authorize('username', {'options': previous}), isNull);
    expect(await authorize(step, {'options': '{}'}), step);
    expect(
      await authorize(step, {
        'options': '{}',
        'above': [origin],
      }),
      step,
    );
    for (final more in [
      <String, Object?>{},
      {'options': null},
      {'options': <String, Object?>{}},
    ]) {
      expect(await authorize(step, more), isNull, reason: '$more');
    }
    for (final step in ['both', 'username', 'password', 'code', 'status']) {
      expect(await authorize(step, {'options': '{}'}), isNull, reason: step);
    }
  });

  test('accepts only signed, scoped requests once per nonce', () async {
    final profile = await pair(Database.personal);
    final body = jsonEncode(request);
    expect(await profile.authorize(body, 'invalid'), isNull);
    for (final change in [
      {'run': 'stale'},
      {'app': 'stale'},
      {
        'origin': 'https://other.example.com',
        'nonce': '11111111-2222-4333-8444-666666666666',
      },
      {'step': 'pair'},
      {'database': 'work'},
      {'nonce': ''},
    ]) {
      final changed = jsonEncode({...request, ...change});
      expect(await profile.authorize(changed, 'valid'), isNull);
    }
    expect(await profile.authorize(body, 'valid'), 'both');
    expect(await profile.authorize(body, 'valid'), isNull);
  });
}
