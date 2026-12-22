import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../../_tools/chrome_fill/main.dart' show fixtures;
import '../../_tools/chrome_fill/pairing.dart';
import '../../_tools/chrome_fill/presence.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const origin = 'https://login.example.com:8443';
  const hello = {'run': 'run', 'signing': 'profile', 'box': 'recipient'};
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
  Map<Object?, Object?>? stored;
  late Future<bool> Function() authenticate;
  var writable = true;
  var resetRequired = false;

  setUp(() {
    stored = null;
    writable = true;
    resetRequired = false;
    authenticate = () async => true;
    // Test the Runner policy here. The signed Chrome smoke tests exercise
    // the actual Web Crypto and CryptoKit operations together.
    messenger.setMockMethodCallHandler(demoChannel, (call) async {
      switch (call.method) {
        case 'offer':
          return {'app': 'session', 'code': 'DEMO'};
        case 'verify':
          return (call.arguments as Map<Object?, Object?>)['signature'] ==
              'valid';
        case 'authenticate':
          return authenticate();
        case 'cancelAuthentication':
          return null;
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
    demo = Demo('run', origin, () => fixtures(8443), configured: true);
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
    expect(await profile.offer(hello), 'session');
    return profile;
  }

  Future<Profile> pair(Database database) async {
    final profile = await start();
    final approval = demo.confirm(profile);
    profile.approve({database}, Frequency.recent, {});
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

  testWidgets('approval expires if key storage is not confirmed', (
    tester,
  ) async {
    final profile = await start();
    final approval = demo.confirm(profile);
    profile.approve({Database.personal}, Frequency.recent, {});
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
    'no fill before approval and no replacement of a pending offer',
    () async {
      final profile = await start();
      expect(await profile.offer(hello), isNull);
      expect(await profile.authorize(jsonEncode(request), 'valid'), isNull);
      final proof = jsonEncode({...request, 'step': 'pair'});
      expect(await profile.authorize(proof, 'valid'), 'pair');
      final approval = demo.confirm(profile);
      profile.approve({}, Frequency.recent, {});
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
      final work = demo.databases[Database.work]!.body.rootGroup.entries;
      final personal =
          demo.databases[Database.personal]!.body.rootGroup.entries;
      expect(profile.candidates(demo.databases), orderedEquals(work));
      expect(demo.allows(profile, work.first), isTrue);
      expect(demo.allows(profile, personal.first), isFalse);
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

  test(
    'restore only the acknowledged grant and require a fresh unlock',
    () async {
      await pair(Database.work);
      await demo.changeFrequency(Frequency.every);
      demo.dispose();
      demo = Demo('again', origin, () => fixtures(8443), configured: true);
      await demo.restore();
      final restored = demo.profile!;
      expect(demo.locked, isTrue);
      expect(restored.scope, {Database.work});
      expect(restored.presence.frequency, Frequency.every);
      expect(restored.candidates(demo.databases), isEmpty);
      expect(await restored.authorize(jsonEncode(request), 'valid'), isNull);
      authenticate = () async => false;
      expect(await demo.unlock({}), isFalse);
      expect(demo.locked, isTrue);
      authenticate = () async => true;
      expect(await demo.unlock({}), isTrue);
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
      final opening = demo.unlock({});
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
    'Never still requires all selected sample passwords on unlock',
    () async {
      demo.dispose();
      demo = Demo('again', origin, () => fixtures(8443), configured: false);
      stored = {
        'app': 'session',
        'scope': 'personal,work',
        'configured': 'false',
        'frequency': 'never',
      };
      await demo.restore();
      expect(
        await demo.unlock({
          Database.personal: Database.personal.samplePassword,
        }),
        isFalse,
      );
      expect(
        await demo.unlock({
          for (final db in Database.values) ...{db: db.samplePassword},
        }),
        isTrue,
      );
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
      demo = Demo('again', origin, () => fixtures(8443), configured: true);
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
    demo = Demo('again', origin, () => fixtures(8443), configured: true);
    stored!['scope'] = 'personal,unknown';
    await demo.restore();
    expect(demo.storageError, isTrue);
    expect(demo.profile, isNull);
    stored!['scope'] = 'personal';
    stored!['configured'] = 'false';
    await demo.restore();
    expect(demo.profile, isNull);
  });

  test('accepts only signed, scoped requests once per nonce', () async {
    final profile = await pair(Database.personal);
    final body = jsonEncode(request);
    expect(await profile.authorize(body, 'invalid'), isNull);
    for (final change in [
      {'run': 'stale'},
      {'app': 'stale'},
      {'origin': 'https://other.example.com'},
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
