import 'dart:io';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/autofill/android_saves.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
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

    test('a stale open copy cannot confirm a deleted login', () async {
      final before = harness.source.stored;
      await ask('loginSave', {'vault': await onlyVault()});
      harness.source.changeElsewhere(before);
      expect((await ask('loginCheck'))!['outcome'], 'new');
      expect(await stored(), isEmpty);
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
      expect(await stored(), hasLength(1));
    });

    group('an account with another password', () {
      late String vault;

      setUp(() async {
        vault = await onlyVault();
        await ask('loginSave', {'vault': vault, 'password': 'old'});
      });

      Map<Object?, Object?> account(Map<Object?, Object?>? answer) {
        expect(answer!['outcome'], 'known');
        return (answer['accounts']! as List<Object?>).single!
            as Map<Object?, Object?>;
      }

      Future<Object?> check([String save = '1']) async =>
          account(await ask('loginCheck', {'save': save}))['handle'];

      Future<Map<Object?, Object?>?> update(
        Object? handle, [
        String save = '1',
      ]) => ask('loginUpdate', {'save': save, 'handle': handle});

      Future<String?> password() async =>
          (await stored()).single.getString(KdbxKeyCommon.PASSWORD)?.getText();

      test('is shown and then updated', () async {
        final answer = await ask('loginCheck', {'save': '1'});
        final known = account(answer);
        expect(known..remove('handle'), {
          'title': 'Fixture',
          'username': 'anna',
          'vault': {'id': vault, 'name': harness.source.displayName},
        });
        // The old password stays here.
        expect('$answer', isNot(contains('old')));
        expect(await password(), 'old');
        expect((await update(await check()))!['outcome'], 'saved');
        expect(await password(), 'synthetic');
        expect((await ask('loginCheck'))!['outcome'], 'same');
      });

      test('can be found right before a save', () async {
        final known = await ask('loginSave', {'save': '1', 'vault': vault});
        final saved = await update(account(known)['handle']);
        expect(saved!['outcome'], 'saved');
        expect(await password(), 'synthetic');
      });

      test('asks again for anything but the entry that was shown', () async {
        final handle = await check();
        account(await update('unknown'));
        // Another login has another question.
        final other = await check('2');
        account(await update(other));
        account(await update(handle, '3'));
        expect(await password(), 'old');
      });

      test('asks again if it changed, and once more does it', () async {
        final handle = await check();
        final entry = harness.file.body.rootGroup.getAllEntries().singleWhere(
          (entry) =>
              entry.getString(KdbxKeyCommon.TITLE)?.getText() == 'Fixture',
        );
        entry.setString(KdbxKeyCommon.TITLE, PlainValue('Renamed'));
        await harness.bloc.saveFile(harness.file);
        final again = account(await update(handle));
        expect(again['title'], 'Renamed');
        expect(await password(), 'old');
        expect((await update(again['handle']))!['outcome'], 'saved');
        expect(await password(), 'synthetic');
      });

      test('is new once somebody deleted it', () async {
        final handle = await check();
        harness.file.deleteEntry(
          harness.file.body.rootGroup.getAllEntries().singleWhere(
            (entry) =>
                entry.getString(KdbxKeyCommon.TITLE)?.getText() == 'Fixture',
          ),
        );
        await harness.bloc.saveFile(harness.file);
        expect((await update(handle))!['outcome'], 'new');
        expect((await ask('loginCheck'))!['outcome'], 'new');
      });

      test('keeps the file if the update fails', () async {
        final handle = await check();
        final before = harness.source.stored;
        harness.source.failWrite = true;
        final answer = await update(handle);
        expect(answer!['outcome'], 'failed');
        expect(answer['message'], AppLocalizationsEn().saveLoginError);
        expect(harness.source.stored, before);
        harness.source.failWrite = false;
        expect((await update(await check()))!['outcome'], 'saved');
        expect(await password(), 'synthetic');
      });

      test('says why instead of asking if nobody can change it', () async {
        harness.source.readOnly = true;
        final answer = await ask('loginCheck', {'save': '1'});
        expect(answer!['outcome'], 'known');
        final loc = AppLocalizationsEn();
        expect(
          answer['message'],
          '${loc.saveLoginKnown} ${loc.saveLoginReadOnly}',
        );
        expect(answer['accounts'], isNull);
      });

      test('offers only the entries which can be changed', () async {
        final other = UpgradeFileSource(
          await createKdbx3Fixture(),
          uuid: 'other-source',
        );
        await harness.bloc.openFile(other, kdbx3FixtureCredentials()).last;
        final file = harness.bloc.fileForFileSource(other)!.kdbxFile;
        file.body.rootGroup.addEntry(
          KdbxEntry.create(file, file.body.rootGroup)
            ..setString(
              KdbxKeyCommon.URL,
              PlainValue('androidapp://app.fixture.login'),
            )
            ..setString(KdbxKeyCommon.TITLE, PlainValue('Elsewhere'))
            ..setString(KdbxKeyCommon.USER_NAME, PlainValue('anna'))
            ..setString(
              KdbxKeyCommon.PASSWORD,
              ProtectedValue.fromString('older'),
            ),
        );
        await harness.bloc.saveFile(file);
        final both = await ask('loginCheck', {'save': '1'});
        expect(both!['accounts'], hasLength(2));
        other.readOnly = true;
        final one = account(await ask('loginCheck', {'save': '1'}));
        expect(one['title'], 'Fixture');
      });

      test('looks at the current version when asked to', () async {
        final old = harness.source.stored;
        await update(await check());
        final updated = harness.source.stored;
        // AuthPass opened the vault right before the other window wrote it.
        harness.source.stored = old;
        await harness.bloc.closeAllFiles(clearQuickUnlock: false);
        await harness.bloc
            .openFile(harness.source, kdbx3FixtureCredentials())
            .last;
        harness.source.changeElsewhere(updated);
        await check();
        final answer = await ask('loginCheck', {'save': '1', 'load': true});
        expect(answer!['outcome'], 'same');
      });

      test('is updated in the window that unlocks a vault', () async {
        session.dispose();
        session = AndroidPopupSession(
          harness.bloc,
          readOnly: true,
          request: UnlockRequest.login,
        )..localizations = AppLocalizationsEn();
        expect((await update(await check()))!['outcome'], 'saved');
        expect(await password(), 'synthetic');
      });

      test('is never updated by a window that only fills', () async {
        final handle = await check();
        session.dispose();
        session = AndroidPopupSession(harness.bloc, readOnly: true)
          ..localizations = AppLocalizationsEn();
        expect(await update(handle), isNull);
        expect(await password(), 'old');
      });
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

    test('the statistics only hear whether saving worked', () async {
      final results = <bool>[];
      session.dispose();
      session = AndroidPopupSession(
        harness.bloc,
        onSave: ({required success}) => results.add(success),
      )..localizations = AppLocalizationsEn();
      final vault = await onlyVault();
      harness.source.failWrite = true;
      await ask('loginSave', {'save': '1', 'vault': vault});
      expect(results, [false]);
      harness.source.failWrite = false;
      await ask('loginSave', {'save': '1', 'vault': vault});
      expect(results, [false, true]);
      // This is a question.
      final known = await ask('loginSave', {
        'save': '2',
        'vault': vault,
        'password': 'other',
      });
      final account =
          (known!['accounts']! as List<Object?>).single!
              as Map<Object?, Object?>;
      expect(results, hasLength(2));
      await ask('loginUpdate', {
        'save': '2',
        'password': 'other',
        'handle': account['handle'],
      });
      expect(results, [false, true, true]);
      for (final fails in [true, false]) {
        harness.source.failWrite = fails;
        final answer = await ask('loginUndo', {'save': '2'});
        expect(answer!['outcome'], fails ? 'failed' : 'undone');
        expect(results, hasLength(3));
      }
      // Without a password, as an example of an exception.
      await ask('loginSave', {'vault': vault, 'password': null});
      expect(results, [false, true, true, false]);
    });

    group('a login which was just saved', () {
      final edited = <KdbxEntry>[];
      late String writtenTo;

      setUp(() async {
        edited.clear();
        session.dispose();
        session = AndroidPopupSession(harness.bloc, onEdit: edited.add)
          ..localizations = AppLocalizationsEn();
        writtenTo = await onlyVault();
        final saved = await ask('loginSave', {
          'save': '1',
          'vault': writtenTo,
        });
        final account = saved!['account']! as Map<Object?, Object?>;
        expect(account['title'], 'Fixture');
        expect(account['username'], 'anna');
      });

      Future<Map<Object?, Object?>?> undo([String save = '1']) =>
          ask('loginUndo', {'save': save});

      test('can be undone', () async {
        expect((await undo())!['outcome'], 'undone');
        expect(await stored(), isEmpty);
      });

      test('can be undone at the second try', () async {
        harness.source.failWrite = true;
        final failed = await undo();
        expect(failed!['outcome'], 'failed');
        // The text for saving would be wrong here.
        expect(failed['message'], isNull);
        harness.source.failWrite = false;
        expect((await undo())!['outcome'], 'undone');
      });

      test('stays if somebody changed it', () async {
        harness.file.body.rootGroup
            .getAllEntries()
            .singleWhere(
              (e) => e.getString(KdbxKeyCommon.TITLE)?.getText() == 'Fixture',
            )
            .setString(KdbxKeyCommon.TITLE, PlainValue('Renamed'));
        await harness.bloc.saveFile(harness.file);
        final answer = await undo();
        expect(answer!['outcome'], 'changed');
        expect(answer['message'], AppLocalizationsEn().saveLoginUndoChanged);
        expect(await stored(), hasLength(1));
      });

      test('gets its old password back', () async {
        final known = await ask('loginCheck', {'save': '2', 'password': 'b'});
        final account =
            (known!['accounts']! as List<Object?>).single!
                as Map<Object?, Object?>;
        await ask('loginUpdate', {
          'save': '2',
          'password': 'b',
          'handle': account['handle'],
        });
        final answer = await undo('2');
        expect(answer!['outcome'], 'undone');
        expect('$answer', isNot(contains('synthetic')));
        expect(
          (await stored()).single.getString(KdbxKeyCommon.PASSWORD)?.getText(),
          'synthetic',
        );
      });

      test('a failed Undo says so before it says why', () async {
        // Somebody edits another entry and hasn't saved it.
        harness.file.body.rootGroup
            .getAllEntries()
            .firstWhere(
              (e) => e.getString(KdbxKeyCommon.TITLE)?.getText() != 'Fixture',
            )
            .setString(KdbxKeyCommon.TITLE, PlainValue('edited'));
        final answer = await undo();
        final loc = AppLocalizationsEn();
        expect(answer!['outcome'], 'failed');
        expect(
          answer['message'],
          '${loc.saveLoginUndoFailed}\n\n${loc.saveLoginUnsavedEdits}',
        );
      });

      Map<String, Object?> ben() => {
        'requester': 'app.fixture.login',
        'webDomains': <Object>[],
        'trustedBrowser': false,
        'webTargetsCovered': false,
        'username': 'ben',
        'password': 'synthetic',
        'save': '3',
        'vault': writtenTo,
      };

      test('stays forgotten if AuthPass locks during a write', () async {
        final saves = AndroidLoginSaves(harness.bloc);
        final loc = AppLocalizationsEn();
        final save = saves.handle('loginSave', ben(), loc);
        saves.forget();
        expect((await save)['outcome'], 'saved');
        expect(saves.savedEntry('3'), isNull);
      });

      test('says if only its vault was closed', () async {
        // Nobody tells this one that a vault was closed, as if another one is
        // still open.
        final saves = AndroidLoginSaves(harness.bloc);
        final loc = AppLocalizationsEn();
        await saves.handle('loginSave', ben(), loc);
        expect(saves.savedEntry('3'), isNotNull);
        await harness.bloc.closeAllFiles(clearQuickUnlock: false);
        final answer = await saves.handle('loginUndo', ben(), loc);
        expect(answer['outcome'], 'closed');
      });

      test('opens its form', () async {
        await ask('editLogin', {'save': 'other'});
        expect(edited, isEmpty);
        await ask('editLogin', {'save': '1'});
        expect(
          edited.single.getString(KdbxKeyCommon.TITLE)?.getText(),
          'Fixture',
        );
      });

      test('is forgotten once its window or the vault closes', () async {
        await ask('forgetLogin', {'save': 'other'});
        await ask('forgetLogin', {'save': '1'});
        expect((await undo())!['outcome'], 'closed');
        await ask('loginSave', {
          'save': '1',
          'vault': writtenTo,
          'username': 'ben',
        });
        await harness.bloc.closeAllFiles(clearQuickUnlock: false);
        await harness.bloc
            .openFile(harness.source, kdbx3FixtureCredentials())
            .last;
        expect((await undo())!['outcome'], 'closed');
        await ask('editLogin', {'save': '1'});
        expect(edited, isEmpty);
        expect(await stored(), hasLength(2));
      });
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
        // Only what the window shows about the entry has the username.
        final rest = {...answer!}..remove('account');
        expect('$rest', isNot(contains('anna')));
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

    group('in the window that unlocks a vault', () {
      void unlockFor(UnlockRequest request) {
        session.dispose();
        session = AndroidPopupSession(
          harness.bloc,
          readOnly: true,
          request: request,
        )..localizations = AppLocalizationsEn();
      }

      test('a login is saved', () async {
        unlockFor(UnlockRequest.login);
        final saved = await ask('loginSave', {'vault': await onlyVault()});
        expect(saved!['outcome'], 'saved');
        expect(await stored(), hasLength(1));
      });

      test('the current version is loaded first', () async {
        final before = harness.source.stored;
        await ask('loginSave', {'vault': await onlyVault()});
        final after = harness.source.stored;
        // Somebody unlocks an older copy.
        harness.source.changeElsewhere(before);
        await harness.bloc.closeAllFiles(clearQuickUnlock: false);
        await harness.bloc
            .openFile(harness.source, kdbx3FixtureCredentials())
            .last;
        harness.source.changeElsewhere(after);
        expect((await ask('loginCheck'))!['outcome'], 'new');
        unlockFor(UnlockRequest.login);
        expect((await ask('loginCheck'))!['outcome'], 'same');
      });

      test('nothing is saved for a passkey', () async {
        final vault = await onlyVault();
        unlockFor(UnlockRequest.passkey);
        expect(await ask('loginCheck'), isNull);
        expect(await ask('loginSave', {'vault': vault}), isNull);
        expect(await stored(), isEmpty);
      });
    });

    test('tells whether the vault of an earlier try is open', () async {
      final vault = await onlyVault();
      expect((await ask('loginCheck', {'vault': vault}))!['open'], isTrue);
      expect((await ask('loginCheck', {'vault': 'else'}))!['open'], isFalse);
      expect((await ask('loginCheck'))!['open'], isFalse);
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

  testWidgets('unlocking for a login tells the native side', (tester) async {
    const unlock = MethodChannel('app.authpass/passkey');
    final calls = <String>[];
    addTearDown(() async {
      messenger
        ..setMockMethodCallHandler(channel, null)
        ..setMockMethodCallHandler(unlock, null);
      await AndroidPopupSession.initialize();
    });
    // The name which the window has.
    final window = File(
      'android/app/src/autofillPopup/java/design/codeux/authpass/'
      'SaveUnlockActivity.kt',
    ).readAsStringSync();
    final name = RegExp('session = "(.*)"').firstMatch(window)!.group(1);
    String? answer;
    messenger
      ..setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return call.method == 'session' ? name : null;
      })
      ..setMockMethodCallHandler(unlock, (call) async {
        calls.add(call.method);
        return answer;
      });
    await AndroidPopupSession.initialize();
    expect(AndroidPopupSession.unlockRequest, UnlockRequest.login);
    // It has the rules of the picker, but typing keeps it open.
    expect(AndroidPopupSession.isPicker, isTrue);
    AndroidPopupSession.userEdit();
    expect(calls, contains('userEdit'));

    Future<void> open() async {
      calls.clear();
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          onGenerateInitialRoutes: (_) => [MainAppScaffold.route()],
          onGenerateRoute: (_) => null,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(calls, ['unlocked']);
      expect(find.text('Save login'), findsOneWidget);
      expect(find.byType(MainAppScaffold), findsNothing);
    }

    // The question is on top of it, so there is nothing to do here.
    await open();
    expect(find.byType(FilledButton), findsNothing);
    // The user wants another vault.
    answer = '';
    await open();
    expect(
      find.text(AppLocalizationsEn().saveLoginNoVault),
      findsOneWidget,
    );
    expect(find.text('Open Vault'), findsOneWidget);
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
