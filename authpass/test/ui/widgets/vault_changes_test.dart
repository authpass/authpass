import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/widgets/vault_changes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/main_app_util.dart';
import '../../util/offline_storage_util.dart';

void main() {
  final loc = AppLocalizationsEn();
  late OfflineHarness harness;

  Future<void> show(
    WidgetTester tester, {
    List<String> ids = const ['Vault'],
    Widget? home,
  }) async {
    harness = (await tester.runAsync(() async {
      final harness = await OfflineHarness.create(ids);
      await harness.open();
      return harness;
    }))!;
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpMainApp(
      tester,
      harness.bloc,
      home: home,
      storages: {harness.storage},
    );
    await tester.pump();
    harness.storage
      ..versionChecks = 0
      ..loads = 0;
  }

  int checks() => harness.storage.versionChecks;

  Future<void> elapse(WidgetTester tester, Duration time) async {
    await tester.pump(time);
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
  }

  /// Opening and merging decrypt, which takes real time.
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 500 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue);
  }

  void hide(WidgetTester tester) => [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);

  void comeBack(WidgetTester tester) => [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);

  /// On a computer, that is another window for a moment.
  void focusAgain(WidgetTester tester) => [
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);

  void expectNoMessage() {
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  }

  testWidgets('looks now and then while visible', (tester) async {
    await show(tester, ids: ['One', 'Two']);
    await elapse(
      tester,
      VaultChangesWatcher.interval - const Duration(seconds: 1),
    );
    expect(checks(), 0);
    await elapse(tester, const Duration(seconds: 1));
    expect(checks(), 2);
    await elapse(tester, VaultChangesWatcher.interval);
    expect(checks(), 4);
    expect(harness.storage.loads, 0);
    expectNoMessage();
  });

  testWidgets('looks when somebody comes back, once a minute', (tester) async {
    await show(tester);
    await elapse(tester, VaultChangesWatcher.shortestPause);
    expect(checks(), 0);
    focusAgain(tester);
    await elapse(tester, Duration.zero);
    expect(checks(), 1);
    for (var i = 0; i < 5; i++) {
      focusAgain(tester);
      await elapse(tester, const Duration(seconds: 10));
    }
    expect(checks(), 1);
    await elapse(tester, const Duration(seconds: 10));
    focusAgain(tester);
    await elapse(tester, Duration.zero);
    expect(checks(), 2);
  });

  testWidgets('never looks while hidden', (tester) async {
    await show(tester);
    hide(tester);
    await elapse(tester, VaultChangesWatcher.interval * 10);
    expect(checks(), 0);
    comeBack(tester);
    await elapse(tester, Duration.zero);
    expect(checks(), 1);
  });

  testWidgets('nor if AuthPass was hidden from the start', (tester) async {
    hide(tester);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    await show(tester);
    await elapse(tester, VaultChangesWatcher.interval * 2);
    expect(checks(), 0);
    comeBack(tester);
    await elapse(tester, Duration.zero);
    expect(checks(), 1);
  });

  testWidgets('waits longer after each failure, and says nothing', (
    tester,
  ) async {
    await show(tester);
    harness.storage.offline = true;
    await elapse(tester, VaultChangesWatcher.interval);
    expect(checks(), 1);
    await elapse(tester, VaultChangesWatcher.interval);
    expect(checks(), 1);
    await elapse(tester, VaultChangesWatcher.interval);
    expect(checks(), 2);
    await elapse(tester, VaultChangesWatcher.interval * 4);
    expect(checks(), 3);
    for (var i = 0; i < 3; i++) {
      await elapse(tester, VaultChangesWatcher.longestWait);
      expect(checks(), 4 + i);
    }
    expectNoMessage();

    harness.storage.offline = false;
    await elapse(tester, VaultChangesWatcher.longestWait);
    expect(checks(), 7);
    await elapse(tester, VaultChangesWatcher.interval);
    expect(checks(), 8);
  });

  testWidgets('never opens a sign-in page', (tester) async {
    await show(tester);
    harness.storage.refusal = StorageSignInRequiredException('synthetic');
    await elapse(tester, VaultChangesWatcher.interval);
    await elapse(tester, VaultChangesWatcher.longestWait);
    hide(tester);
    comeBack(tester);
    await elapse(tester, Duration.zero);
    expect(checks(), 1);
    expect(harness.storage.signIns, 0);
    expectNoMessage();
  });

  testWidgets('shows the new version and says so', (tester) async {
    await show(tester);
    await tester.runAsync(() => harness.addElsewhere('Elsewhere'));
    await elapse(tester, VaultChangesWatcher.interval);
    await waitFor(
      tester,
      () => find.text(loc.vaultChangedElsewhere('Vault')).evaluate().isNotEmpty,
    );
    expect(find.text('Elsewhere'), findsOneWidget);
    expect(find.text('Entry Vault'), findsOneWidget);
  });

  testWidgets('says that own changes are still not saved', (tester) async {
    await show(tester);
    harness.entry().setString(KdbxKeyCommon.USER_NAME, PlainValue('changed'));
    await tester.runAsync(() => harness.addElsewhere('Elsewhere'));
    await elapse(tester, VaultChangesWatcher.interval);
    await waitFor(
      tester,
      () => find
          .text(loc.vaultChangedElsewhereUnsaved('Vault'))
          .evaluate()
          .isNotEmpty,
    );
    expect(harness.file().hasChangesToSave, isTrue);
  });

  testWidgets('waits for an open form, and loads soon after it', (
    tester,
  ) async {
    await show(tester);
    await tester.runAsync(() => harness.addElsewhere('Elsewhere'));
    final release = harness.bloc.holdBackgroundRefresh(harness.file());
    await elapse(tester, VaultChangesWatcher.interval * 2);
    expect(checks(), 0);
    expectNoMessage();
    release();
    await elapse(tester, VaultChangesWatcher.whileWaiting);
    expect(checks(), 1);
    await waitFor(
      tester,
      () => titlesOf(harness.file()).contains('Elsewhere'),
    );
    // The copy for reading offline is still written.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
  });

  testWidgets('forgets a vault which was closed', (tester) async {
    await show(
      tester,
      ids: ['One', 'Two'],
      home: const VaultChangesWatcher(child: Scaffold()),
    );
    await tester.runAsync(() => harness.bloc.close(harness.file()));
    await elapse(tester, Duration.zero);
    await elapse(tester, VaultChangesWatcher.interval);
    expect(checks(), 1);
  });
}
