import 'dart:async';
import 'dart:convert';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/cloud/cloud_other_account.dart';
import 'package:authpass/ui/screens/cloud/cloud_sign_in.dart';
import 'package:authpass/ui/screens/manage_file.dart';
import 'package:authpass/ui/screens/master_password_change.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/offline_copy.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../util/main_app_util.dart';
import '../util/offline_storage_util.dart';

void main() {
  final loc = AppLocalizationsEn();
  final notice = find.byType(OfflineCopyNotice);
  final dialog = find.byType(AlertDialog);
  late OfflineHarness harness;

  Future<void> open(
    WidgetTester tester, {
    List<String> ids = const ['Vault'],
    bool offline = true,
  }) async {
    harness = (await tester.runAsync(() async {
      final harness = await OfflineHarness.create(ids);
      harness.storage.offline = offline;
      await harness.open();
      return harness;
    }))!;
  }

  Future<void> show(WidgetTester tester, {Widget? home, AppData? appData}) {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return pumpMainApp(
      tester,
      harness.bloc,
      home: home,
      appData: appData,
      storages: {harness.storage},
    );
  }

  /// Opening and saving encrypt, which takes real time.
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 500 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue);
    // The dialogs and pages move for a moment.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  bool asks() => dialog.evaluate().isNotEmpty;

  void expectPlainMessage(String text) {
    expect(dialog, findsOneWidget);
    expect(find.text(loc.noConnectionTitle), findsOneWidget);
    expect(find.text(text), findsOneWidget);
    expect(find.textContaining('Exception'), findsNothing);
    expect(find.textContaining(offlineDetails), findsNothing);
    expect(find.textContaining('secret'), findsNothing);
    // Only OK, and no error report.
    expect(
      find.descendant(
        of: dialog,
        matching: find.byWidgetPredicate(
          (widget) => widget is ButtonStyleButton,
        ),
      ),
      findsOneWidget,
    );
  }

  Future<void> closeMessage(WidgetTester tester) async {
    await tester.tap(find.text('OK'));
    // Whatever comes second would come now.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(dialog, findsNothing);
    expect(tester.takeException(), isNull);
  }

  void change(int index) => harness
      .entry(index)
      .setString(KdbxKeyCommon.USER_NAME, PlainValue('changed'));

  testWidgets('unlocking without a connection shows a notice, but no '
      'dialog', (tester) async {
    harness = (await tester.runAsync(OfflineHarness.create))!;
    harness.storage.offline = true;
    await show(
      tester,
      home: CredentialsScreen(kdbxFilePath: harness.sources.single),
    );
    await tester.enterText(find.byType(EditableText), 'synthetic');
    await tester.tap(find.byKey(const ValueKey('continue')));
    await waitFor(tester, () => notice.evaluate().isNotEmpty);
    expect(dialog, findsNothing);
    expect(find.text('Entry Vault'), findsOneWidget);
    expect(find.textContaining(loc.offlineCopyHint), findsOneWidget);
    expect(find.byIcon(AppIcons.save), findsNothing);
  });

  testWidgets('tells how old the copy is', (tester) async {
    await open(tester);
    await show(tester);
    expect(find.textContaining('“Vault” from today, '), findsOneWidget);
    for (final (days, text) in [
      (1, '“Vault” from yesterday, '),
      (400, RegExp(r'“Vault” from \w+ \d+, 20\d\d, \d+:\d\d')),
    ]) {
      await withClock(
        Clock.fixed(DateTime.now().add(Duration(days: days))),
        () async {
          await tester.pumpWidget(const SizedBox());
          await show(tester);
          expect(find.textContaining(text), findsOneWidget);
        },
      );
    }
  });

  testWidgets('one notice for several vaults', (tester) async {
    await open(tester, ids: ['Home', 'Work']);
    await show(tester);
    expect(notice, findsOneWidget);
    expect(find.textContaining('Home, Work'), findsOneWidget);
  });

  testWidgets('trying again loads the current version', (tester) async {
    await open(tester);
    await tester.runAsync(() => harness.addElsewhere('Elsewhere'));
    await show(tester);
    await tester.tap(find.text(loc.offlineRetry));
    await waitFor(
      tester,
      () => find.text(loc.offlineStill).evaluate().isNotEmpty,
    );
    expect(notice, findsOneWidget);
    expect(find.text('Elsewhere'), findsNothing);

    harness.storage.offline = false;
    await tester.tap(find.text(loc.offlineRetry));
    await waitFor(tester, () => notice.evaluate().isEmpty);
    expect(find.text('Elsewhere'), findsOneWidget);
    expect(dialog, findsNothing);
  });

  testWidgets('somebody who is signed out can sign in there', (tester) async {
    harness = (await tester.runAsync(OfflineHarness.create))!;
    harness.storage.isAuthenticated = false;
    await tester.runAsync(harness.open);
    await tester.runAsync(() => harness.addElsewhere('Elsewhere'));
    await show(tester);
    expect(dialog, findsNothing);
    expect(find.text('Entry Vault'), findsOneWidget);
    expect(
      find.textContaining(loc.offlineSignedOut('Test Drive')),
      findsOneWidget,
    );
    expect(find.textContaining(loc.offlineSignInToSave), findsOneWidget);
    expect(find.text(loc.offlineRetry), findsNothing);

    harness.storage.acceptsSignIn = false;
    await tester.tap(find.text(loc.saveSignInButton));
    await tester.pump();
    expect(harness.storage.signIns, 1);
    expect(notice, findsOneWidget);
    expect(find.textContaining('alex@example.com'), findsNothing);

    // Twice is still one sign-in.
    harness.storage.acceptsSignIn = true;
    await tester.tap(find.text(loc.saveSignInButton));
    await tester.tap(find.text(loc.saveSignInButton), warnIfMissed: false);
    await waitFor(tester, () => notice.evaluate().isEmpty);
    expect(harness.storage.signIns, 2);
    expect(find.text('Elsewhere'), findsOneWidget);
    expect(dialog, findsNothing);
  });

  testWidgets('a refused sign-in is not used again after cancelling', (
    tester,
  ) async {
    harness = (await tester.runAsync(OfflineHarness.create))!;
    harness.storage
      ..refusal = StorageSignInRequiredException('synthetic')
      ..acceptsSignIn = false;
    await tester.runAsync(harness.open);
    await show(tester);
    final loads = harness.storage.loads;
    await tester.tap(find.text(loc.saveSignInButton));
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    expect(harness.storage.signIns, 1);
    expect(harness.storage.loads, loads);
    expect(notice, findsOneWidget);
  });

  group('a vault of another account', () {
    const owner = 'sam@example.org';
    final page = find.byType(CloudOtherAccountScreen);

    Future<void> openCopy(WidgetTester tester) async {
      harness = (await tester.runAsync(OfflineHarness.create))!;
      harness.storage
        ..refusal = FileNotInAccountException()
        ..fileAccount = const FileAccount(
          owner: owner,
          current: 'alex@example.com',
        );
      await tester.runAsync(harness.open);
      await tester.runAsync(() => harness.addElsewhere('Elsewhere'));
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    /// The link in the email was opened.
    Future<void> signIn(WidgetTester tester) async {
      await tester.tap(find.text(loc.cloudOtherAccountSignInAs(owner)));
      await settle(tester);
      expect(find.byType(CloudSignIn), findsOneWidget);
      expect(find.widgetWithText(TextFormField, owner), findsOneWidget);
      harness.storage
        ..refusal = null
        ..isAuthenticated = true;
      Navigator.of(tester.element(find.byType(CloudSignIn))).pop(true);
    }

    testWidgets('has a notice, which leads to signing in', (tester) async {
      await openCopy(tester);
      await show(tester);
      expect(dialog, findsNothing);
      expect(find.text('Entry Vault'), findsOneWidget);
      expect(
        find.textContaining(loc.offlineOtherAccount('Test Drive')),
        findsOneWidget,
      );
      expect(find.textContaining(owner), findsNothing);

      await tester.tap(find.text(loc.offlineOtherAccountButton));
      await settle(tester);
      expect(page, findsOneWidget);
      await tester.tap(find.text(loc.cloudOtherAccountKeepCopy));
      await settle(tester);
      expect(page, findsNothing);
      expect(notice, findsOneWidget);

      await tester.tap(find.text(loc.offlineOtherAccountButton));
      await settle(tester);
      await signIn(tester);
      await waitFor(tester, () => notice.evaluate().isEmpty);
      expect(page, findsNothing);
      expect(find.text('Elsewhere'), findsOneWidget);
    });

    testWidgets('is not asked for again without a new sign-in', (tester) async {
      await openCopy(tester);
      final loads = harness.storage.loads;
      await tester.runAsync(harness.bloc.loadOfflineCopies);
      expect(harness.storage.loads, loads);
      harness.storage
        ..refusal = null
        ..isAuthenticated = true;
      await tester.runAsync(harness.bloc.loadOfflineCopies);
      expect(harness.bloc.offlineCopies.value, isEmpty);
    });

    testWidgets('can be saved after signing in there', (tester) async {
      await open(tester, offline: false);
      await show(tester);
      harness.storage
        ..refusal = FileNotInAccountException()
        ..fileAccount = const FileAccount(owner: owner);
      change(0);
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byIcon(AppIcons.save));
      await waitFor(tester, () => page.evaluate().isNotEmpty);
      expect(
        find.textContaining(loc.cloudOtherAccountNotSaved),
        findsOneWidget,
      );
      expect(dialog, findsNothing);
      await signIn(tester);
      await waitFor(tester, () => harness.storage.saved.isNotEmpty);
      expect(page, findsNothing);
      expect(dialog, findsNothing);
    });
  });

  testWidgets('the notice says who was signed in', (tester) async {
    harness = (await tester.runAsync(OfflineHarness.create))!;
    harness.storage
      ..isAuthenticated = false
      ..lastAccount = 'alex@example.com';
    await tester.runAsync(harness.open);
    await show(tester);
    await tester.pump();
    expect(
      find.textContaining(loc.offlineSignInAs('alex@example.com')),
      findsOneWidget,
    );
    expect(find.textContaining(loc.offlineSignInToSave), findsNothing);
  });

  testWidgets('signing in while editing says what to do', (tester) async {
    harness = (await tester.runAsync(OfflineHarness.create))!;
    harness.storage.isAuthenticated = false;
    await tester.runAsync(harness.open);
    await show(tester);
    final stopEditing = harness.bloc.holdBackgroundRefresh(harness.file());
    await tester.tap(find.text(loc.saveSignInButton));
    await waitFor(
      tester,
      () => find.text(loc.offlineEditing).evaluate().isNotEmpty,
    );
    expect(
      find.textContaining(loc.offlineSignedOut('Test Drive')),
      findsNothing,
    );
    expect(find.textContaining(loc.offlineNotLoaded), findsOneWidget);

    stopEditing();
    await tester.tap(find.text(loc.offlineRetry));
    await waitFor(tester, () => notice.evaluate().isEmpty);
    expect(harness.storage.signIns, 1);
  });

  testWidgets('a vault can be chosen again there', (tester) async {
    final storage = ChoosingStorage();
    harness = (await tester.runAsync(
      () => OfflineHarness.create(['Home', 'Work'], storage),
    ))!;
    storage.missing.add('Home');
    await tester.runAsync(harness.open);
    await show(tester);
    // It still asks by itself.
    await waitFor(tester, asks);
    await tester.tap(
      find.text(const DefaultMaterialLocalizations().cancelButtonLabel),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining(loc.offlineChooseToSave('Test Drive')),
      findsOneWidget,
    );
    await tester.tap(find.text(loc.cloudStorageChooseVault));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.text(loc.cloudStorageChooseVault),
      ),
    );
    await waitFor(tester, () => notice.evaluate().isEmpty);
    expect(dialog, findsNothing);
  });

  testWidgets('tells if the storage has a problem', (tester) async {
    harness = (await tester.runAsync(OfflineHarness.create))!;
    harness.storage.refusal = StorageServerException(500);
    await tester.runAsync(harness.open);
    await show(tester);
    expect(dialog, findsNothing);
    expect(
      find.textContaining(loc.offlineServerTrouble('Test Drive')),
      findsOneWidget,
    );
    expect(find.textContaining(loc.offlineTriesAgain), findsOneWidget);
    await tester.tap(find.text(loc.offlineRetry));
    await waitFor(
      tester,
      () => find.text(loc.offlineServerStill).evaluate().isNotEmpty,
    );
    expect(dialog, findsNothing);

    harness.storage.refusal = null;
    await tester.tap(find.text(loc.offlineRetry));
    await waitFor(tester, () => notice.evaluate().isEmpty);
  });

  testWidgets('tells if a vault is not at the new address', (tester) async {
    final storage = MovingStorage();
    harness = (await tester.runAsync(
      () => OfflineHarness.create(const ['Vault'], storage),
    ))!;
    storage.movedTo = 'there';
    await tester.runAsync(harness.open);
    await show(tester);
    expect(dialog, findsNothing);
    expect(find.text('Entry Vault'), findsOneWidget);
    expect(
      find.textContaining(loc.offlineMoved('Test Drive')),
      findsOneWidget,
    );
    expect(find.textContaining(loc.offlineMovedSaving), findsOneWidget);

    // Nothing else happens before somebody asks.
    final loads = storage.loads;
    await tester.pump(const Duration(hours: 1));
    expect(storage.loads, loads);

    change(0);
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byIcon(AppIcons.save).first);
    await waitFor(tester, asks);
    expect(
      find.text(loc.storageMovedNotSaved('Test Drive', loc.saveAs)),
      findsOneWidget,
    );
    await closeMessage(tester);
    expect(storage.saved, isEmpty);

    storage.changeElsewhere('there', storage.files['Vault']!);
    await tester.tap(find.text(loc.offlineRetry));
    await waitFor(tester, () => notice.evaluate().isEmpty);
    await tester.tap(find.byIcon(AppIcons.save).first);
    await waitFor(tester, () => storage.saved.isNotEmpty);
    expect(storage.saved, ['there']);
    await waitFor(tester, () => !harness.file().hasChangesToSave);
    expect(dialog, findsNothing);
  });

  testWidgets('a missing sign-in comes before other problems', (tester) async {
    await open(tester, ids: ['Home', 'Work']);
    await show(tester);
    final other = OfflineStorage(displayName: 'Other Drive');
    harness.bloc.offlineCopies.value = {
      ...harness.bloc.offlineCopies.value,
      other.source('Third'): const OfflineCopy(
        savedAt: null,
        reason: OfflineReason.noAccess,
      ),
    };
    await tester.pump();
    expect(notice, findsOneWidget);
    expect(
      find.textContaining(loc.offlineSignedOut('Other Drive')),
      findsOneWidget,
    );
    expect(find.textContaining('“Third”'), findsOneWidget);
    expect(
      find.textContaining(loc.offlineCopies('Home, Work')),
      findsNothing,
    );
  });

  testWidgets('tries less and less often, and not while hidden', (
    tester,
  ) async {
    await open(tester);
    await show(tester);
    final failed = harness.storage.failed;
    int tries() => harness.storage.failed - failed;
    Future<void> elapse(Duration time) async {
      await tester.pump(time);
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
    }

    await elapse(OfflineCopyWatcher.firstWait);
    expect(tries(), 1);
    await elapse(OfflineCopyWatcher.firstWait);
    expect(tries(), 1);
    await elapse(OfflineCopyWatcher.firstWait);
    expect(tries(), 2);

    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await elapse(OfflineCopyWatcher.longestWait * 3);
    expect(tries(), 2);

    harness.storage.offline = false;
    [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await waitFor(tester, () => notice.evaluate().isEmpty);
    expect(dialog, findsNothing);
  });

  testWidgets('saving an entry explains it once, and works later', (
    tester,
  ) async {
    await open(tester);
    await show(tester);
    await tester.tap(find.text('Entry Vault'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(AppIcons.edit));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Entry Vault'),
      'Renamed',
    );
    await tester.pump();
    await tester.tap(find.byIcon(AppIcons.save).first);
    await waitFor(tester, asks);
    expectPlainMessage(loc.noConnectionChangesKept('Test Drive'));
    await closeMessage(tester);
    expect(harness.storage.saved, isEmpty);
    expect(harness.entry().label, 'Renamed');
    expect(harness.file().hasChangesToSave, isTrue);

    harness.storage.offline = false;
    await tester.tap(find.byIcon(AppIcons.save).first);
    await waitFor(tester, () => harness.storage.saved.isNotEmpty);
    await waitFor(tester, () => !harness.file().hasChangesToSave);
    final stored = (await tester.runAsync(harness.readStored))!;
    expect(titlesOf(stored), ['Renamed']);
    expect(harness.bloc.offlineCopies.value, isEmpty);
    expect(dialog, findsNothing);
  });

  testWidgets('saving all vaults explains it once, and works later', (
    tester,
  ) async {
    // The connection can also be lost after opening.
    await open(tester, ids: ['Home', 'Work'], offline: false);
    await show(tester);
    expect(notice, findsNothing);
    harness.storage.offline = true;
    change(0);
    change(1);
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byIcon(AppIcons.save));
    await waitFor(tester, asks);
    expectPlainMessage(loc.noConnectionChangesKept('Test Drive'));
    expect(find.byType(SnackBar), findsNothing);
    await closeMessage(tester);

    harness.storage.offline = false;
    await tester.tap(find.byIcon(AppIcons.save));
    await waitFor(tester, () => harness.storage.saved.length == 2);
    await waitFor(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
    expect(find.byIcon(AppIcons.save), findsNothing);
    expect(dialog, findsNothing);
  });

  testWidgets('a failed save is not kept secret after locking', (tester) async {
    await open(tester, offline: false);
    await show(tester);
    change(0);
    await tester.pump();
    await tester.pump();
    final gate = harness.storage.saveGate = Completer<void>();
    await tester.tap(find.byIcon(AppIcons.save));
    await tester.pump();
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    unawaited(
      navigator.pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const Text('locked')),
        (_) => false,
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(
      () => harness.bloc.closeAllFiles(clearQuickUnlock: false),
    );
    harness.storage.offline = true;
    gate.complete();
    await waitFor(tester, asks);
    // Nothing is left to save again.
    expectPlainMessage(loc.noConnectionNotSaved('Test Drive'));
    await closeMessage(tester);
  });

  testWidgets('an error nobody caught is shown once', (tester) async {
    await open(tester);
    await show(tester);
    final context = tester.element(notice);
    unawaited(DialogUtils.showNoConnection(context, 'first'));
    unawaited(DialogUtils.showNoConnection(context, 'second'));
    await tester.pump();
    expectPlainMessage('first');

    // Locking removes it, which is no reason to stay silent later.
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    unawaited(
      navigator.pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const Text('locked')),
        (_) => false,
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(dialog, findsNothing);
    unawaited(DialogUtils.showNoConnection(navigator.context, 'third'));
    await tester.pump();
    expectPlainMessage('third');
    await closeMessage(tester);
  });

  testWidgets('does not load over what somebody is typing', (tester) async {
    await open(tester);
    await show(tester);
    harness.storage.offline = false;
    harness.bloc.holdBackgroundRefresh(harness.file());
    await tester.tap(find.text(loc.offlineRetry));
    await waitFor(
      tester,
      () => find.text(loc.offlineEditing).evaluate().isNotEmpty,
    );
    expect(notice, findsOneWidget);
  });

  testWidgets('tells about another error only if somebody asked', (
    tester,
  ) async {
    await open(tester);
    await show(tester);
    harness.storage
      ..offline = false
      ..refusal = LoadFileException('synthetic');
    Future<void> elapse(Duration time) async {
      await tester.pump(time);
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
    }

    await elapse(OfflineCopyWatcher.firstWait);
    await elapse(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(dialog, findsNothing);
    expect(notice, findsOneWidget);

    // The app shows what nobody caught, see main.dart.
    final errors = <Object>[];
    await runZonedGuarded(
      () => tester.tap(find.text(loc.offlineRetry)),
      (error, _) => errors.add(error),
    );
    await elapse(const Duration(seconds: 1));
    expect(errors.single, isA<LoadFileException>());
    expect(notice, findsOneWidget);

    // It can pass, for example after signing in to a wireless network.
    harness.storage.refusal = null;
    await elapse(OfflineCopyWatcher.longestWait);
    await waitFor(tester, () => notice.evaluate().isEmpty);
  });

  testWidgets('does not try again and again with another master password', (
    tester,
  ) async {
    await open(tester);
    await show(tester);
    await tester.runAsync(() async {
      final elsewhere = await harness.readStored()
        ..credentials = Credentials(ProtectedValue.fromString('other'));
      harness.storage.changeElsewhere('Vault', await elsewhere.save());
    });
    harness.storage
      ..offline = false
      ..loads = 0;
    await tester.pump(OfflineCopyWatcher.firstWait);
    expect(harness.storage.loads, 1);
    // The same attempt, or another one if it is over.
    Object? error;
    await tester.runAsync(
      () => harness.bloc.loadOfflineCopies().then<void>(
        (_) {},
        onError: (Object e) {
          error = e;
        },
      ),
    );
    expect(error, isA<KdbxInvalidKeyException>());
    await tester.pump();
    final loads = harness.storage.loads;

    // Neither waiting nor looking at another window helps.
    await tester.pump(OfflineCopyWatcher.longestWait * 3);
    [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pump();
    expect(harness.storage.loads, loads);
    expect(notice, findsOneWidget);
    expect(dialog, findsNothing);

    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pump();
    expect(harness.storage.loads, loads + 1);
    await tester.runAsync(
      () => harness.bloc.loadOfflineCopies().then<void>(
        (_) {},
        onError: (Object _) {},
      ),
    );
    // The copy is written in the background.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a vault with another master password stops no other', (
    tester,
  ) async {
    harness = (await tester.runAsync(
      () => OfflineHarness.create(['Home', 'Work']),
    ))!;
    harness.storage.offline = true;
    await tester.runAsync(harness.open);
    await show(tester);
    await tester.runAsync(() async {
      final elsewhere = await harness.readStored('Home')
        ..credentials = Credentials(ProtectedValue.fromString('other'));
      harness.storage.changeElsewhere('Home', await elsewhere.save());
    });
    final [home, work] = harness.sources;
    OfflineCopy? copyOf(FileSourceCloudStorage source) =>
        harness.bloc.offlineCopies.value[source];

    // The answer for the other one makes no sense for now.
    final bytes = harness.storage.files.remove('Work')!;
    harness.storage.offline = false;
    await tester.pump(OfflineCopyWatcher.firstWait);
    await waitFor(tester, () => copyOf(home)!.needsUser);
    expect(copyOf(work)!.needsUser, isFalse);
    await tester.runAsync(pumpEventQueue);
    await tester.pump();

    harness.storage
      ..files['Work'] = bytes
      ..loads = 0;
    await tester.pump(OfflineCopyWatcher.longestWait);
    await waitFor(tester, () => copyOf(work) == null);
    expect(harness.storage.loads, 1);

    await tester.pump(OfflineCopyWatcher.longestWait * 3);
    expect(harness.storage.loads, 1);
    expect(copyOf(home), isNotNull);
  });

  testWidgets('reloading explains it once, and shows the notice', (
    tester,
  ) async {
    await open(tester, offline: false);
    harness.storage.offline = true;
    await show(
      tester,
      home: ManageFileScreen(fileSource: harness.sources.single),
    );
    await tester.scrollUntilVisible(find.text(loc.databaseReload), 200);
    await tester.tap(find.text(loc.databaseReload));
    await waitFor(tester, asks);
    expectPlainMessage(loc.noConnectionText('Test Drive'));
    await closeMessage(tester);
    expect(harness.bloc.offlineCopies.value.keys, harness.sources);
  });

  testWidgets('reloading asks to sign in, and then goes on', (tester) async {
    await open(tester, offline: false);
    await tester.runAsync(() => harness.addElsewhere('Elsewhere'));
    harness.storage.isAuthenticated = false;
    await show(
      tester,
      home: ManageFileScreen(fileSource: harness.sources.single),
    );
    await tester.scrollUntilVisible(find.text(loc.databaseReload), 200);
    await tester.tap(find.text(loc.databaseReload));
    await waitFor(tester, () => titlesOf(harness.file()).length == 2);
    expect(harness.storage.signIns, 1);
    expect(harness.bloc.offlineCopies.value, isEmpty);
    expect(dialog, findsNothing);
  });

  testWidgets('reloading tells if the storage has a problem', (tester) async {
    await open(tester, offline: false);
    harness.storage.refusal = StorageServerException(500);
    await show(
      tester,
      home: ManageFileScreen(fileSource: harness.sources.single),
    );
    await tester.scrollUntilVisible(find.text(loc.databaseReload), 200);
    await tester.tap(find.text(loc.databaseReload));
    await waitFor(tester, asks);
    expect(
      find.textContaining(loc.offlineServerTrouble('Test Drive')),
      findsOneWidget,
    );
    await closeMessage(tester);
    expect(
      harness.bloc.offlineCopies.value.values.single.reason,
      OfflineReason.serverTrouble,
    );
  });

  testWidgets('a new name of the vault is kept', (tester) async {
    await open(tester);
    await show(
      tester,
      home: ManageFileScreen(fileSource: harness.sources.single),
    );
    await tester.ensureVisible(find.text(loc.vaultNameAndColor));
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.vaultNameAndColor));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).last, 'Family');
    await tester.pump();
    await tester.tap(
      find.text(const DefaultMaterialLocalizations().saveButtonLabel),
    );
    await waitFor(tester, asks);
    expectPlainMessage(loc.noConnectionChangesKept('Test Drive'));
    await closeMessage(tester);
    expect(harness.file().body.meta.databaseName.get(), 'Family');
    expect(harness.file().hasChangesToSave, isTrue);
  });

  testWidgets('nobody knows which master password a vault has if the answer '
      'is missing', (tester) async {
    await open(tester, offline: false);
    await show(
      tester,
      home: Scaffold(
        body: MasterPasswordChangeForm(
          fileSource: harness.sources.single,
          file: harness.file(),
        ),
      ),
    );
    harness.storage.loseResponse = true;
    await tester.enterText(find.byType(TextFormField).last, 'new synthetic');
    await tester.tap(find.text(loc.changeMasterPasswordFormSubmit));
    await waitFor(tester, asks);
    expect(harness.storage.saved, ['Vault']);
    expectPlainMessage(loc.noConnectionPassword('Test Drive'));
    await closeMessage(tester);
  });

  testWidgets('a new master password is not used', (tester) async {
    await open(tester);
    await show(
      tester,
      home: Scaffold(
        body: MasterPasswordChangeForm(
          fileSource: harness.sources.single,
          file: harness.file(),
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField).last, 'new synthetic');
    await tester.tap(find.text(loc.changeMasterPasswordFormSubmit));
    await waitFor(tester, asks);
    expectPlainMessage(loc.noConnectionPassword('Test Drive'));
    await closeMessage(tester);
    expect(
      harness.file().credentials.getHash(),
      offlineCredentials().getHash(),
    );
  });

  testWidgets('another error while saving still has its text', (tester) async {
    await open(tester, offline: false);
    await show(tester);
    harness.storage.refusal = LoadFileException('synthetic refusal');
    change(0);
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byIcon(AppIcons.save));
    await waitFor(tester, asks);
    expect(find.textContaining('synthetic refusal'), findsOneWidget);
    expect(find.text(loc.noConnectionTitle), findsNothing);
  });

  group('a vault in the list of recent ones', () {
    setUp(() {
      // On Linux, the page to choose a vault tries to use the key store.
      const channel = MethodChannel('biometric_storage');
      final messenger =
          TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
            ..setMockMethodCallHandler(
              channel,
              (call) async => call.method == 'init' ? true : null,
            );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    });

    Future<void> tapRecent(WidgetTester tester) async {
      final source = harness.sources.single;
      await show(
        tester,
        home: const SelectFileScreen(skipQuickUnlock: true),
        appData: AppData(
          (b) => b.previousFiles.add(
            OpenedFile(
              (b) => b
                ..lastOpenedAt = DateTime.utc(2026)
                ..uuid = source.uuid
                ..sourceType = OpenedFilesSourceType.CloudStorage
                ..sourcePath = json.encode({
                  OpenedFile.SOURCE_CLOUD_STORAGE_ID: harness.storage.id,
                  OpenedFile.SOURCE_CLOUD_STORAGE_DATA: source.fileInfo,
                })
                ..name = 'Vault',
            ),
          ),
        ),
      );
      await tester.tap(find.text('Vault'));
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    for (final (problem, lose) in <(String, void Function())>[
      ('offline', () => harness.storage.offline = true),
      ('signed out', () => harness.storage.isAuthenticated = false),
      (
        'while the storage has a problem',
        () => harness.storage.refusal = StorageServerException(500),
      ),
    ]) {
      testWidgets('opens its copy $problem', (tester) async {
        harness = (await tester.runAsync(OfflineHarness.create))!;
        lose();
        await tapRecent(tester);
        expect(find.byType(CredentialsScreen), findsOneWidget);
        expect(dialog, findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    group('which is in another account', () {
      Future<void> tapOther(WidgetTester tester, FileAccount account) async {
        harness = (await tester.runAsync(OfflineHarness.create))!;
        harness.storage
          ..refusal = FileNotInAccountException()
          ..fileAccount = account;
        await tapRecent(tester);
        expect(find.byType(CloudOtherAccountScreen), findsOneWidget);
        expect(dialog, findsNothing);
      }

      testWidgets('opens its copy', (tester) async {
        await tapOther(tester, const FileAccount(owner: 'sam@example.org'));
        expect(find.text(loc.cloudOtherAccountTitle), findsOneWidget);
        await tester.tap(find.text(loc.cloudOtherAccountOpenCopy));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(CredentialsScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('stays closed after going back', (tester) async {
        await tapOther(tester, const FileAccount());
        await tester.pageBack();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(CloudOtherAccountScreen), findsNothing);
        expect(find.byType(CredentialsScreen), findsNothing);
      });
    });

    testWidgets('has the new master password after signing in', (tester) async {
      harness = (await tester.runAsync(OfflineHarness.create))!;
      await tester.runAsync(() async {
        final stored = await harness.readStored();
        stored.credentials = Credentials(ProtectedValue.fromString('new'));
        harness.storage.changeElsewhere('Vault', await stored.save());
      });
      harness.storage.isAuthenticated = false;
      await tapRecent(tester);

      Future<void> unlock() async {
        await tester.enterText(find.byType(EditableText), 'new');
        await tester.tap(find.byKey(const ValueKey('continue')));
      }

      final signIn = find.text(loc.unlockCopySignIn('Test Drive'));
      expect(signIn, findsNothing);
      await unlock();
      await waitFor(
        tester,
        () => find.text(loc.unlockCopyPassword).evaluate().isNotEmpty,
      );
      await tester.tap(signIn);
      await waitFor(tester, () => signIn.evaluate().isEmpty);
      expect(harness.storage.signIns, 1);
      expect(find.byType(CredentialsScreen), findsOneWidget);

      await unlock();
      await waitFor(
        tester,
        () => find.text('Entry Vault').evaluate().isNotEmpty,
      );
      expect(notice, findsNothing);
      expect(dialog, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('asks a storage once which refuses', (tester) async {
      harness = (await tester.runAsync(OfflineHarness.create))!;
      harness.storage.refusal = StorageSignInRequiredException('synthetic');
      final loads = harness.storage.loads;
      await tapRecent(tester);
      expect(find.byType(CredentialsScreen), findsOneWidget);
      expect(harness.storage.loads, loads + 1);
    });

    testWidgets('only talks about the copy until the storage answers', (
      tester,
    ) async {
      harness = (await tester.runAsync(OfflineHarness.create))!;
      final gate = harness.storage.loadGate = Completer<void>();
      await show(
        tester,
        home: CredentialsScreen(
          kdbxFilePath: harness.sources.single,
          copyReason: OfflineReason.noConnection,
        ),
      );
      await tester.enterText(find.byType(EditableText), 'wrong');
      await tester.tap(find.byKey(const ValueKey('continue')));
      await waitFor(
        tester,
        () => find.text(loc.unlockCopyPassword).evaluate().isNotEmpty,
      );
      expect(find.text(loc.unlockCopySignIn('Test Drive')), findsNothing);

      // The password can be right for the current version.
      gate.complete();
      await waitFor(
        tester,
        () => find.text(loc.unlockWrongPassword).evaluate().isEmpty,
      );
      await tester.tap(find.byKey(const ValueKey('continue')));
      await waitFor(
        tester,
        () => find.text(loc.unlockWrongPassword).evaluate().isNotEmpty,
      );
      expect(find.text(loc.unlockCopyPassword), findsNothing);
    });

    testWidgets('tells if there is no copy and the storage has a problem', (
      tester,
    ) async {
      harness = (await tester.runAsync(OfflineHarness.create))!;
      harness.storage.refusal = StorageServerException(500);
      await tester.runAsync(harness.sources.single.deleteCache);
      await tapRecent(tester);
      expect(
        find.textContaining(loc.offlineServerTrouble('Test Drive')),
        findsOneWidget,
      );
      expect(
        find.textContaining(loc.serverTroubleNoCopy('Vault')),
        findsOneWidget,
      );
      expect(find.textContaining('Exception'), findsNothing);
      await closeMessage(tester);
      expect(find.byType(CredentialsScreen), findsNothing);
    });

    testWidgets('asks to sign in if there is no copy', (tester) async {
      harness = (await tester.runAsync(OfflineHarness.create))!;
      harness.storage.isAuthenticated = false;
      await tester.runAsync(harness.sources.single.deleteCache);
      await tapRecent(tester);
      expect(dialog, findsOneWidget);
      expect(
        find.text(loc.cloudStorageLogInActionLabel('Test Drive')),
        findsOneWidget,
      );
      expect(find.byType(CredentialsScreen), findsNothing);
    });

    testWidgets('opens its copy after the server moved', (tester) async {
      final storage = MovingStorage();
      harness = (await tester.runAsync(
        () => OfflineHarness.create(const ['Vault'], storage),
      ))!;
      storage.movedTo = 'there';
      await tapRecent(tester);
      expect(find.byType(CredentialsScreen), findsOneWidget);
      expect(dialog, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('says what to do after the server moved without a copy', (
      tester,
    ) async {
      final storage = MovingStorage();
      harness = (await tester.runAsync(
        () => OfflineHarness.create(const ['Vault'], storage),
      ))!;
      storage.movedTo = 'there';
      await tester.runAsync(harness.sources.single.deleteCache);
      await tapRecent(tester);
      expect(
        find.text(loc.storageMovedNoCopy('Test Drive', 'Vault')),
        findsOneWidget,
      );
      await closeMessage(tester);
      expect(find.byType(CredentialsScreen), findsNothing);
    });

    testWidgets('tells if there is no copy', (tester) async {
      harness = (await tester.runAsync(OfflineHarness.create))!;
      harness.storage.offline = true;
      await tester.runAsync(harness.sources.single.deleteCache);
      await tapRecent(tester);
      expectPlainMessage(loc.noConnectionNoCopy('Test Drive', 'Vault'));
      await closeMessage(tester);
      expect(find.byType(CredentialsScreen), findsNothing);
    });
  });
}
