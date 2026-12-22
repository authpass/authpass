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

  setUp(() {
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
          return true;
        case 'elapsed':
          return 0;
        case 'forget':
          return null;
        default:
          fail('Unexpected operation');
      }
    });
    demo = Demo('run', origin, fixtures(8443), configured: true);
  });

  tearDown(() {
    if (demo.profile != null) {
      demo.forget();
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
    expect(demo.activate(profile), isTrue);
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
    expect(demo.activate(profile), isFalse);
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
      demo.forget();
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
      demo.forget();
      expect(await pending.choice.future, isNull);
      expect(profile.candidates(demo.databases), isEmpty);
      final next = await pair(Database.work);
      expect(demo.allows(profile, work.first), isFalse);
      expect(demo.allows(next, work.first), isTrue);
    },
  );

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
