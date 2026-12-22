import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_tools/chrome_fill/pairing.dart';
import '../../_tools/chrome_fill/presence.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const origin = 'https://login.example.com:8443';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late MacPresence presence;
  late int now;
  late int prompts;
  late int cancellations;
  late String reason;
  late Future<bool> Function() authenticate;

  setUp(() {
    now = prompts = cancellations = 0;
    presence = MacPresence(true);
    authenticate = () async => true;
    messenger.setMockMethodCallHandler(demoChannel, (call) async {
      switch (call.method) {
        case 'authenticate':
          reason = call.arguments! as String;
          prompts++;
          return authenticate();
        case 'elapsed':
          return now;
        case 'cancelAuthentication':
          cancellations++;
          return null;
        case 'configured':
          return false;
        default:
          fail('Unexpected presence operation');
      }
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(demoChannel, null);
    presence.dispose();
  });

  test('the default window starts at the last successful check', () async {
    expect(presence.frequency, Frequency.recent);
    expect(await presence.pair(Frequency.recent, 'Personal'), isTrue);
    now = 899999;
    expect(await presence.fill(origin), isTrue);
    expect(prompts, 1);
    now++;
    authenticate = () async => false;
    expect(await presence.fill(origin), isFalse);
    authenticate = () async => true;
    expect(await presence.fill(origin), isTrue);
    expect(prompts, 3);
    now = 900001;
    expect(await presence.fill(origin), isTrue);
    expect(prompts, 3);
  });

  test('every fill prompts even immediately after pairing', () async {
    expect(await presence.pair(Frequency.every, 'Personal'), isTrue);
    expect(await presence.fill(origin), isTrue);
    expect(await presence.fill(origin), isTrue);
    expect(prompts, 3);
  });

  test('Never still requires a successful pairing check', () async {
    authenticate = () async => throw PlatformException(code: 'locked');
    expect(await presence.pair(Frequency.never, 'Work'), isFalse);
    expect(presence.frequency, Frequency.recent);
    authenticate = () async => true;
    expect(await presence.pair(Frequency.never, 'Personal and Work'), isTrue);
    expect(reason, contains('Personal and Work'));
    expect(reason, contains('Never'));
    expect(await presence.fill(origin), isTrue);
    expect(prompts, 2);
  });

  test('only loosening the setting requires a fresh check', () async {
    await presence.pair(Frequency.recent, 'Personal');
    expect(await presence.change(Frequency.every), isTrue);
    expect(prompts, 1);
    authenticate = () async => false;
    expect(await presence.change(Frequency.recent), isFalse);
    expect(await presence.change(Frequency.never), isFalse);
    expect(reason, contains(neverWarning));
    expect(presence.frequency, Frequency.every);
    authenticate = () async => true;
    expect(await presence.change(Frequency.recent), isTrue);
    expect(await presence.change(Frequency.never), isTrue);
    expect(await presence.change(Frequency.recent), isTrue);
    expect(prompts, 5);
  });

  test(
    'cancellation discards a late result and leaves no cached approval',
    () async {
      final delayed = Completer<bool>();
      authenticate = () => delayed.future;
      final fill = presence.fill(origin);
      expect(await presence.change(Frequency.never), isFalse);
      presence.cancel();
      delayed.complete(true);
      expect(await fill, isFalse);
      expect(cancellations, 1);
      authenticate = () async => false;
      expect(await presence.fill(origin), isFalse);
      expect(prompts, 2);
    },
  );

  test('revocation wins over a pending change', () async {
    final delayed = Completer<bool>();
    authenticate = () => delayed.future;
    final change = presence.change(Frequency.never);
    presence.revoke();
    delayed.complete(true);
    expect(await change, isFalse);
    expect(await presence.fill(origin), isFalse);
    expect(presence.frequency, Frequency.recent);
    expect(cancellations, 1);
  });

  testWidgets('a stalled authentication is cancelled', (tester) async {
    authenticate = () => Completer<bool>().future;
    final fill = presence.fill(origin);
    await tester.pump(const Duration(seconds: 61));
    expect(await fill, isFalse);
    expect(cancellations, 1);
  });

  test(
    'without either method each sample database needs its password',
    () async {
      final profile = Profile('run', origin, false)..comparing = true;
      final selected = Database.values.toSet();
      profile.approve(selected, Frequency.never, {
        Database.work: Database.work.samplePassword,
      });
      expect(profile.confirmed, isFalse);
      profile.approve(selected, Frequency.never, {
        for (final db in selected) ...{db: db.samplePassword},
      });
      expect(profile.confirmed, isTrue);
      expect(await profile.presence.pair(Frequency.never, 'Both'), isTrue);
      expect(await profile.presence.change(Frequency.every), isFalse);
      expect(await profile.presence.fill(origin), isTrue);
      expect(prompts, 0);
    },
  );
}
