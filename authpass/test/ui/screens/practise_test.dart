import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/master_password_rating.dart';
import 'package:authpass/bloc/kdbx/recovery_copy.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/bloc/kdbx/unfinished_save.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass/ui/screens/master_password_change.dart';
import 'package:authpass/ui/screens/practise_screen.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

/// Opens [vaults] with nothing but a hash, like the real one.
class _QuickUnlock extends Fake implements QuickUnlockStorage {
  final vaults = <FileSource, Credentials>{};

  /// Something which happens while the vaults open.
  VoidCallback? onLoad;

  @override
  Future<bool> supportsBiometricKeyStore() async => true;

  @override
  Future<Map<FileSource, Credentials>> loadQuickUnlockFile(
    AppDataBloc appDataBloc,
  ) async {
    onLoad?.call();
    return vaults;
  }

  @override
  Future<void> updateQuickUnlockFile(
    Map<FileSource, Credentials> fileCredentials,
  ) async {}
}

void main() {
  final loc = AppLocalizationsEn();
  final created = DateTime.utc(2026, 12, 1, 12);
  const words = 'grape lamp river tiger cloud';
  final field = find.byType(TextFormField);

  late UpgradeHarness harness;
  late FakeAnalytics analytics;
  late DateTime now;

  setUp(() {
    now = created.add(const Duration(days: 1));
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

  FakeAppDataBloc appData() => harness.bloc.appDataBloc as FakeAppDataBloc;
  VaultSetup setup() =>
      appData().appData.recentFileByUuid(harness.source.uuid)!.setup!;

  /// What happened on the page.
  List<OnboardingOutcome> counted() => [
    for (final (step, outcome) in analytics.onboarding) ...[
      if (step == OnboardingStep.practise) ...[
        outcome,
      ],
    ],
  ];

  Future<void> atTime(Future<void> Function() body) =>
      withClock(Clock(() => now), body);

  /// A page can have progress which never settles.
  Future<void> move(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pump();
    await tester.tap(find.text(text));
    await move(tester);
  }

  /// A vault which was created here, unless [updates] is null.
  Future<void> createVault(
    void Function(VaultSetupBuilder b)? updates, {
    int others = 0,
    VoidCallback? whileUnlocking,
  }) async {
    final quickUnlock = _QuickUnlock()..onLoad = whileUnlocking;
    final credentials = Credentials(ProtectedValue.fromString(words));
    final file = KdbxFormat().create(credentials, 'Vault');
    harness = await UpgradeHarness.create(
      UpgradeFileSource(await file.save()),
      quickUnlock: quickUnlock,
    );
    quickUnlock.vaults[harness.source] = HashCredentials(
      credentials.getHash(),
    );
    for (var i = 0; i < others; i++) {
      final other = KdbxFormat().create(credentials, 'Other');
      quickUnlock.vaults[UpgradeFileSource(
        await other.save(),
        uuid: 'other-$i',
      )] = HashCredentials(
        credentials.getHash(),
      );
    }
    appData().appData = AppData(
      (b) => b
        ..fetchWebsiteIcons = false
        ..previousFiles.add(
          OpenedFile((b) {
            b
              ..uuid = harness.source.uuid
              ..sourceType = OpenedFilesSourceType.Local
              ..sourcePath = '/vault.kdbx'
              ..name = 'Vault';
            if (updates != null) {
              b.setup.createdAt = created;
              updates(b.setup);
            }
          }),
        ),
    );
  }

  /// Opens the vault without its password, as after a fingerprint.
  Future<void> unlock(
    WidgetTester tester, {
    Size size = const Size(400, 900),
    bool isFirst = true,
    bool isCreatedHere = true,
    void Function(VaultSetupBuilder b)? updates,
    int others = 0,
    VoidCallback? whileUnlocking,
    double textScale = 1,
    Locale? locale,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(
      () => createVault(
        !isCreatedHere
            ? null
            : (b) {
                b.isFirst = isFirst;
                updates?.call(b);
              },
        others: others,
        whileUnlocking: whileUnlocking,
      ),
    );
    analytics = FakeAnalytics(enabled: true);
    await pumpMainApp(
      tester,
      harness.bloc,
      home: const SelectFileScreen(),
      analytics: analytics,
      liveAppData: true,
      theme: theme,
      locale: locale,
      textScaler: TextScaler.linear(textScale),
    );
    for (
      var i = 0;
      i < 300 && find.byType(SelectFileScreen).evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    await move(tester);
    expect(harness.bloc.openedFiles.values, hasLength(1 + others));
  }

  testWidgets('asks after unlocking, and then only after a pause', (
    tester,
  ) async {
    await atTime(() async {
      await unlock(tester);
      expect(find.text(loc.practiseTitle), findsOneWidget);

      await tester.enterText(field, 'grape lamp');
      await tapText(tester, loc.practiseCheck);
      expect(find.text(loc.practiseWrong), findsOneWidget);
      // The words are right, but this doesn't open the vault.
      await tester.enterText(field, ' Grape lamp  river tiger cloud');
      await tester.pump();
      expect(find.text(loc.practiseWrong), findsNothing);
      await tapText(tester, loc.practiseCheck);
      expect(find.text(loc.passphraseInexact), findsOneWidget);

      await tester.enterText(field, words);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await move(tester);
      expect(find.byType(PractiseScreen), findsNothing);
      expect(find.byType(MainAppScaffold), findsOneWidget);
      expect(find.text(loc.practiseRight(2)), findsWidgets);
      expect(setup().practised, 1);
      expect(setup().practiseAt, now.add(const Duration(hours: 44)));
      expect(counted(), [
        OnboardingOutcome.seen,
        OnboardingOutcome.failed,
        OnboardingOutcome.doneWithHelp,
      ]);

      // The page about the vault knows it now, too.
      for (
        var i = 0;
        i < 300 && MasterPasswordRating.of(harness.file) == null;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(MasterPasswordRating.of(harness.file), isNotNull);
    });
  });

  testWidgets('says when it asks again', (tester) async {
    await atTime(() async {
      await unlock(tester, updates: (b) => b.practised = 2);
      await tester.enterText(field, words);
      await tapText(tester, loc.practiseCheck);
      expect(find.text(loc.practiseRightWeek), findsWidgets);
      expect(counted(), [OnboardingOutcome.seen, OnboardingOutcome.done]);
    });
  });

  for (final (name, leave) in [
    (
      '"Not today"',
      (WidgetTester tester) => tapText(tester, loc.practiseLater),
    ),
    (
      'Back',
      (WidgetTester tester) async {
        await tester.binding.handlePopRoute();
        await move(tester);
      },
    ),
  ]) {
    testWidgets('$name puts it off until tomorrow', (tester) async {
      await atTime(() async {
        await unlock(tester);
        await leave(tester);
        expect(find.byType(MainAppScaffold), findsOneWidget);
        expect(find.byType(PractiseScreen), findsNothing);
        expect(setup().practised, isNull);
        expect(setup().practiseAt, now.add(const Duration(hours: 20)));
        expect(counted(), [OnboardingOutcome.seen, OnboardingOutcome.later]);
      });
    });
  }

  testWidgets('who forgot it can choose another one', (tester) async {
    await atTime(() async {
      await unlock(tester);
      await tapText(tester, loc.practiseForgot);
      expect(find.byType(MasterPasswordChangeScreen), findsOneWidget);
      expect(find.byType(PractiseScreen), findsNothing);
      expect(counted(), [OnboardingOutcome.seen, OnboardingOutcome.other]);
      // Leaving without a new one doesn't end it.
      expect(setup().practiseAt, now.add(const Duration(hours: 20)));
      await tester.binding.handlePopRoute();
      await move(tester);
      expect(find.byType(MainAppScaffold), findsOneWidget);
    });
  });

  testWidgets('reminds of the paper', (tester) async {
    await atTime(() async {
      await unlock(tester, updates: (b) => b.paperAt = created);
      await tester.enterText(field, 'grape');
      await tapText(tester, loc.practiseCheck);
      expect(find.text(loc.practiseWrongPaper), findsOneWidget);
    });
  });

  testWidgets('can be turned on again once everything else is done', (
    tester,
  ) async {
    await atTime(() async {
      await unlock(
        tester,
        updates: (b) => b
          ..paperAt = created
          ..copySavedAt = created
          ..done.add('login'),
      );
      await tapText(tester, loc.practiseStop);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 5));
      }
      await tapText(tester, loc.navSettings);
      expect(find.text(loc.setupPageSummary(0)), findsOneWidget);
      await tapText(tester, loc.setupPageTitle);
      await tapText(tester, loc.practisePart);
      expect(setup().practiseOff, isFalse);
    });
  });

  testWidgets('says which vault it is about if several are open', (
    tester,
  ) async {
    await atTime(() async {
      await unlock(tester, others: 1);
      expect(find.byType(PractiseScreen), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(PractiseScreen),
          matching: find.text(harness.source.displayName),
        ),
        findsOneWidget,
      );
    });
  });

  testWidgets('can be turned off, and on again in the settings', (
    tester,
  ) async {
    await atTime(() async {
      await unlock(tester);
      await tapText(tester, loc.practiseStop);
      expect(setup().practiseOff, isTrue);
      // Until the message is gone.
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 5));
      }
      await tapText(tester, loc.navSettings);
      await tapText(tester, loc.setupPageTitle);
      expect(find.text(loc.practiseNever), findsOneWidget);
      await tapText(tester, loc.practisePart);
      expect(setup().practiseOff, isFalse);
      expect(find.text(loc.practiseSoon), findsOneWidget);

      now = now.subtract(const Duration(days: 1));
      await tapText(tester, loc.practisePart);
      await tapText(tester, loc.practisePart);
      expect(find.text(loc.practiseNext('Dec 2, 2026')), findsOneWidget);
    });
  });

  testWidgets('asks again after locking, but not once it is put off', (
    tester,
  ) async {
    Future<void> lockAndUnlock() async {
      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      await tester.runAsync(
        () => harness.bloc.closeAllFiles(clearQuickUnlock: false),
      );
      unawaited(
        navigator.pushAndRemoveUntil(SelectFileScreen.route(), (_) => false),
      );
      await tester.pump();
      for (
        var i = 0;
        i < 300 && find.byType(SelectFileScreen).evaluate().isNotEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      await move(tester);
      expect(harness.bloc.openedFiles.values, hasLength(1));
    }

    await atTime(() async {
      await unlock(tester);
      await lockAndUnlock();
      expect(find.byType(PractiseScreen), findsOneWidget);
      expect(setup().practiseAt, isNull);

      await tapText(tester, loc.practiseLater);
      await lockAndUnlock();
      expect(find.byType(PractiseScreen), findsNothing);
      expect(find.byType(MainAppScaffold), findsOneWidget);

      now = now.add(const Duration(days: 1));
      await lockAndUnlock();
      expect(find.byType(PractiseScreen), findsOneWidget);
    });
  });

  testWidgets('lets the question about an interrupted save come first', (
    tester,
  ) async {
    await atTime(() async {
      await unlock(tester);
      expect(find.byType(PractiseScreen), findsOneWidget);
      SetupProgress? due() =>
          PractiseScreen.due(harness.bloc, appData().appData);
      expect(due(), isNotNull);

      // For example found in the cloud, after this page opened.
      harness.bloc.returnUnfinishedSave(
        harness.source,
        UnfinishedSave(
          RecoveryCopy(Uint8List(1), previous: Uint8List(0), savedAt: created),
        ),
      );
      expect(due(), isNull);
      await move(tester);
      expect(find.text(loc.interruptedSaveTitle), findsOneWidget);
      expect(due(), isNotNull);
    });
  });

  group('does not ask', () {
    testWidgets('on the first day', (tester) async {
      now = created.add(const Duration(hours: 6));
      await atTime(() async {
        await unlock(tester);
        expect(find.byType(MainAppScaffold), findsOneWidget);
        expect(find.byType(PractiseScreen), findsNothing);
      });
    });

    testWidgets('for a vault from elsewhere', (tester) async {
      await atTime(() async {
        await unlock(tester, isCreatedHere: false);
        expect(find.byType(MainAppScaffold), findsOneWidget);
        expect(find.byType(PractiseScreen), findsNothing);
      });
    });

    testWidgets('if something else came first', (tester) async {
      await atTime(() async {
        await unlock(
          tester,
          whileUnlocking: () => unawaited(
            tester
                .state<NavigatorState>(find.byType(Navigator).first)
                .push(
                  MaterialPageRoute<void>(
                    settings: const RouteSettings(name: '/other'),
                    builder: (_) => const Scaffold(),
                  ),
                ),
          ),
        );
        expect(find.byType(MainAppScaffold), findsOneWidget);
        expect(
          find.byType(PractiseScreen, skipOffstage: false),
          findsNothing,
        );
      });
    });

    testWidgets('while filling in another app', (tester) async {
      const channel = MethodChannel('app.authpass/popup/v1');
      final messenger = tester.binding.defaultBinaryMessenger;
      String? session = 'legacy';
      messenger.setMockMethodCallHandler(channel, (call) async => session);
      await AndroidPopupSession.initialize();
      addTearDown(() async {
        session = null;
        await AndroidPopupSession.initialize();
        messenger.setMockMethodCallHandler(channel, null);
      });
      await atTime(() async {
        await unlock(tester);
        expect(find.byType(SelectFileScreen), findsNothing);
        expect(find.byType(PractiseScreen), findsNothing);
      });
    });
  });

  test('typing it to unlock counts, too', () async {
    await atTime(() async {
      await createVault((b) => b.practiseAt = now);
      await harness.bloc
          .openFileWithPassword(harness.source, password: words)
          .last;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(setup().practised, 1);
      expect(setup().practiseAt, now.add(const Duration(hours: 44)));
    });
  });

  testWidgets('only the first vault is counted', (tester) async {
    await atTime(() async {
      await unlock(tester, isFirst: false);
      await tester.enterText(field, words);
      await tapText(tester, loc.practiseCheck);
      expect(setup().practised, 1);
      expect(analytics.onboarding, isEmpty);
    });
  });

  for (final (kind, size, scale, locale) in [
    ('on a small phone', const Size(320, 568), 1.0, null),
    ('with large text', const Size(320, 568), 3.0, null),
    ('from right to left', const Size(400, 900), 1.0, const Locale('ar')),
    ('on a tablet', const Size(860, 500), 2.0, null),
    ('on a computer', const Size(1400, 900), 1.0, null),
  ]) {
    testWidgets('the page fits $kind', (tester) async {
      await atTime(() async {
        await unlock(
          tester,
          size: size,
          textScale: scale,
          locale: locale,
          theme: authPassDarkTheme,
        );
        expect(find.byType(PractiseScreen), findsOneWidget);
        await tester.enterText(field, 'grape');
        await tester.ensureVisible(find.byType(SetupButton));
        await tester.pump();
        await tester.tap(find.byType(SetupButton));
        await move(tester);
        await tester.ensureVisible(find.byType(SetupTextButton).last);
        expect(tester.takeException(), isNull);
      });
    });
  }
}
