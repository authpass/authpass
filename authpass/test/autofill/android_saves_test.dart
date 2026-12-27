import 'dart:io';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/widgets/lost_logins.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../util/kdbx3_fixture.dart';
import '../util/kdbx4_upgrade_util.dart';

void main() {
  const channel = MethodChannel('app.authpass/popup/v1');
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  group('answers of the open vault', () {
    late Uint8List original;
    late UpgradeHarness harness;
    late AndroidPopupSession session;

    setUpAll(() async {
      original = await createKdbx3Fixture();
    });

    setUp(() async {
      messenger.setMockMethodCallHandler(channel, (call) async => null);
      harness = await UpgradeHarness.open(original);
      session = AndroidPopupSession(harness.bloc)
        ..localizations = AppLocalizationsEn();
    });

    tearDown(() async {
      session.dispose();
      harness.bloc.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });

    Future<Map<Object?, Object?>?> ask(
      String method, [
      Map<String, Object?> more = const {},
    ]) async {
      final response = await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall(method, {
            'requester': 'app.fixture.login',
            'webDomains': <Object>[],
            'trustedBrowser': false,
            'webTargetsCovered': false,
            'appName': 'Fixture',
            'username': 'anna',
            'password': 'synthetic',
            'vault': null,
            ...more,
          }),
        ),
        null,
      );
      return channel.codec.decodeEnvelope(response!) as Map<Object?, Object?>?;
    }

    Future<String> onlyVault() async {
      final answer = await ask('loginCheck');
      final vaults = answer!['vaults']! as List<Object?>;
      return (vaults.single! as Map<Object?, Object?>)['id']! as String;
    }

    Future<Iterable<KdbxEntry>> stored() async =>
        (await harness.readStored()).body.rootGroup.getAllEntries().where(
          (entry) =>
              entry.getString(KdbxKeyCommon.URL)?.getText() ==
              'androidapp://app.fixture.login',
        );

    test('a new login is saved in the chosen vault', () async {
      final check = await ask('loginCheck');
      expect(check!['outcome'], 'new');
      expect(await stored(), isEmpty);
      final saved = await ask('loginSave', {'vault': await onlyVault()});
      expect(saved!['outcome'], 'saved');
      final entry = (await stored()).single;
      expect(entry.getString(KdbxKeyCommon.TITLE)?.getText(), 'Fixture');
      expect(entry.getString(KdbxKeyCommon.USER_NAME)?.getText(), 'anna');
      expect(entry.getString(KdbxKeyCommon.PASSWORD)?.getText(), 'synthetic');
    });

    test('a login without a username is saved too', () async {
      final saved = await ask('loginSave', {
        'vault': await onlyVault(),
        'username': null,
      });
      expect(saved!['outcome'], 'saved');
      expect(await stored(), hasLength(1));
    });

    test('a saved login is recognized, also with another password', () async {
      final vault = await onlyVault();
      await ask('loginSave', {'vault': vault});
      expect((await ask('loginCheck'))!['outcome'], 'same');
      final known = await ask('loginSave', {
        'vault': vault,
        'password': 'other',
      });
      expect(known!['outcome'], 'known');
      expect(known['message'], AppLocalizationsEn().saveLoginKnown);
      expect(await stored(), hasLength(1));
    });

    test('a login for a website is saved', () async {
      final site = {
        'requester': 'com.android.chrome',
        'webDomains': [
          {'scheme': 'https', 'domain': 'shop.example.net'},
        ],
        'trustedBrowser': true,
        'webTargetsCovered': true,
        'appName': null,
      };
      final check = await ask('loginCheck', site);
      expect(check!['outcome'], 'new');
      expect(check['others'], isFalse);
      final saved = await ask('loginSave', {
        ...site,
        'vault': await onlyVault(),
      });
      expect(saved!['outcome'], 'saved');
      final entry = (await harness.readStored()).body.rootGroup
          .getAllEntries()
          .singleWhere(
            (entry) =>
                entry.getString(KdbxKeyCommon.URL)?.getText() ==
                'https://shop.example.net',
          );
      expect(
        entry.getString(KdbxKeyCommon.TITLE)?.getText(),
        'shop.example.net',
      );
      expect((await ask('loginCheck', site))!['outcome'], 'same');
    });

    test('a website which nobody can vouch for is refused', () async {
      final answer = await ask('loginCheck', {
        'webDomains': [
          {'scheme': 'https', 'domain': 'shop.example.net'},
        ],
      });
      expect(answer!['outcome'], 'refused');
    });

    test('every problem has its own text', () async {
      final vault = await onlyVault();
      // Somebody edits an entry and hasn't saved it.
      harness.file.body.rootGroup.getAllEntries().first.setString(
        KdbxKeyCommon.TITLE,
        PlainValue('edited'),
      );
      final answer = await ask('loginSave', {'vault': vault});
      expect(answer!['outcome'], 'failed');
      expect(answer['message'], AppLocalizationsEn().saveLoginUnsavedEdits);
      expect(await stored(), isEmpty);
      final other = await ask('loginSave', {'vault': 'unknown'});
      expect(other!['message'], AppLocalizationsEn().saveLoginError);
    });

    test('an answer never contains the login, even after an error', () async {
      final answers = [
        await ask('loginCheck'),
        await ask('loginSave', {'vault': null}),
        await ask('loginSave', {'vault': await onlyVault()}),
        await ask('loginCheck', {'webDomains': 'broken'}),
      ];
      expect(answers.map((answer) => answer!['outcome']), [
        'new',
        'failed',
        'saved',
        'failed',
      ]);
      for (final answer in answers) {
        expect('$answer', isNot(contains('synthetic')));
        expect('$answer', isNot(contains('anna')));
      }
    });

    test('a window which only fills passwords never saves', () async {
      final vault = await onlyVault();
      session.dispose();
      session = AndroidPopupSession(harness.bloc, readOnly: true)
        ..localizations = AppLocalizationsEn();
      expect(await ask('loginCheck'), isNull);
      expect(await ask('loginSave', {'vault': vault}), isNull);
      expect(await stored(), isEmpty);
    });

    test('the texts come with every answer', () async {
      final texts = (await ask('loginTexts'))!['texts']! as Map;
      expect(texts['saved'], 'Saved to {vault}');
      expect(texts['lost'], contains('{time}'));
      expect((await ask('loginCheck'))!['texts'], texts);
      // The native side has the same names for its own copies.
      final gradle = File('android/app/build.gradle').readAsStringSync();
      final window = File(
        'android/app/src/autofillPopup/java/design/codeux/authpass/'
        'SaveActivity.kt',
      ).readAsStringSync();
      for (final key in texts.keys) {
        expect(gradle, contains(RegExp('\\b$key: strings\\.')), reason: '$key');
        expect(window, contains('"$key" to R.string.save_$key,'));
      }
    });
  });

  group('lost logins', () {
    late List<MethodCall> calls;
    late List<Map<String, Object>> lost;

    Future<void> start(
      WidgetTester tester, {
      String session = 'launcher',
    }) async {
      calls = [];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'session' => session,
          'lostLogins' => lost,
          'forgetLostLogins' => lost = [],
          _ => null,
        };
      });
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await AndroidPopupSession.initialize();
      });
      await AndroidPopupSession.initialize();
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: LostLoginsWatcher(child: Scaffold()),
        ),
      );
      await tester.pumpAndSettle();
    }

    List<Object?> forgotten() => [
      for (final call in calls) ...[
        if (call.method == 'forgetLostLogins') ...[call.arguments],
      ],
    ];

    setUp(() {
      lost = [
        {'id': 'a', 'time': 1700000000000, 'saved': false},
        {'id': 'b', 'time': 1700000000000, 'saved': true},
      ];
    });

    testWidgets('are reported once, and forgotten after that', (tester) async {
      await start(tester);
      expect(find.textContaining('wasn’t saved.'), findsOneWidget);
      expect(find.textContaining('was saved.'), findsOneWidget);
      expect(find.text('Login not saved'), findsOneWidget);
      expect(forgotten(), isEmpty);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(forgotten(), [
        ['a', 'b'],
      ]);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('stay if the lock closes the message', (tester) async {
      await start(tester);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump();
      expect(forgotten(), isEmpty);
    });

    testWidgets('are found when somebody comes back', (tester) async {
      final later = lost;
      lost = [];
      await start(tester);
      expect(find.byType(AlertDialog), findsNothing);
      lost = later;
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('are only for the app itself', (tester) async {
      await start(tester, session: 'picker');
      expect(find.byType(AlertDialog), findsNothing);
      expect(calls.map((call) => call.method), isNot(contains('lostLogins')));
    });
  });
}
