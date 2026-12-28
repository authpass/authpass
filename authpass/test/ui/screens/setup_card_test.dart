import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/first_login_screen.dart';
import 'package:authpass/ui/screens/settings/setup_settings.dart';
import 'package:authpass/ui/widgets/no_entry_selected.dart';
import 'package:authpass/ui/widgets/setup_card.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_json_persistence/simple_json_persistence.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';
import '../../util/test_util.dart';

class _LocalSource extends UpgradeFileSource implements FileSourceLocal {
  _LocalSource(super.stored);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Store extends Fake implements SimpleJsonPersistenceWithDefault<AppData> {
  AppData value = AppData();

  @override
  Future<AppData> load() async => value;

  @override
  Future<void> save(AppData value) async => this.value = value;
}

class _Env extends TestEnv {
  _Env() : super(EnvSecretsFake(null));

  @override
  Future<AppInfo> getAppInfo() => Completer<AppInfo>().future;
}

class _AppDataBloc extends AppDataBloc {
  _AppDataBloc() : super(_Env());

  @override
  // The real one needs a phone or a computer.
  // ignore: overridden_fields
  final _Store store = _Store();
}

void main() {
  final loc = AppLocalizationsEn();
  final created = DateTime.utc(2026, 12, 1, 12);
  late UpgradeHarness harness;
  late FakeAnalytics analytics;

  VaultSetup? setup() => (harness.bloc.appDataBloc as FakeAppDataBloc).appData
      .recentFileByUuid(harness.source.uuid)
      ?.setup;

  /// A vault which was created here, unless [setup] is false.
  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(400, 900),
    int entries = 0,
    bool local = true,
    bool isFirst = true,
    bool withSetup = true,
    void Function(VaultSetupBuilder b)? updates,
    DateTime? now,
    double textScale = 1,
    ThemeData? theme,
    Locale? locale,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      for (var i = 0; i < entries; i++) {
        final entry = KdbxEntry.create(file, file.body.rootGroup)
          ..setString(KdbxKeyCommon.TITLE, PlainValue('Login $i'));
        file.body.rootGroup.addEntry(entry);
      }
      final bytes = await file.save();
      final harness = await UpgradeHarness.create(
        local ? _LocalSource(bytes) : UpgradeFileSource(bytes),
      );
      await harness.bloc
          .openFile(harness.source, kdbx3FixtureCredentials())
          .last;
      return harness;
    }))!;
    (harness.bloc.appDataBloc as FakeAppDataBloc).appData = AppData(
      (b) => b
        ..fetchWebsiteIcons = false
        ..previousFiles.add(
          OpenedFile((b) {
            b
              ..uuid = harness.source.uuid
              ..sourceType = OpenedFilesSourceType.Local
              ..sourcePath = '/vault.kdbx'
              ..name = 'Vault';
            if (withSetup) {
              b.setup
                ..createdAt = created
                ..isFirst = isFirst;
              updates?.call(b.setup);
            }
          }),
        ),
    );
    analytics = FakeAnalytics(enabled: true);
    await withClock(
      Clock.fixed(now ?? created),
      () => pumpMainApp(
        tester,
        harness.bloc,
        analytics: analytics,
        liveAppData: true,
        theme: theme,
        locale: locale,
        textScaler: TextScaler.linear(textScale),
      ),
    );
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Set<KeyPart> parts(WidgetTester tester) => tester
      .widget<KeyLogo>(
        find.descendant(
          of: find.byType(SetupCard),
          matching: find.byType(KeyLogo),
        ),
      )
      .parts;

  testWidgets('an empty vault suggests the first login', (tester) async {
    await show(tester);
    expect(find.text(loc.setupLoginTitle), findsOneWidget);
    expect(find.text(loc.emptyPasswordVaultButtonLabel), findsNothing);
    expect(find.byTooltip(loc.setupNotNow), findsNothing);
    expect(parts(tester), {KeyPart.top});
    expect(analytics.onboarding, [
      (OnboardingStep.firstLogin, OnboardingOutcome.seen),
    ]);

    await tap(tester, find.text(loc.setupLoginAction));
    expect(find.byType(FirstLoginScreen), findsOneWidget);
  });

  testWidgets('a login counts when it is saved, not before', (tester) async {
    await show(tester);
    await tap(tester, find.text(loc.setupLoginAction));
    await tap(tester, find.text(loc.firstLoginAllFields));
    expect(find.byType(EntryDetailsScreen), findsOneWidget);
    expect(setup()!.done, isEmpty);

    await tap(tester, find.byTooltip(loc.cancel));
    expect(harness.opened.kdbxFile.body.rootGroup.entries, isEmpty);
    expect(find.text(loc.setupLoginTitle), findsOneWidget);
    expect(parts(tester), {KeyPart.top});
    expect(setup()!.done, isEmpty);
    expect(analytics.onboarding, [
      (OnboardingStep.firstLogin, OnboardingOutcome.seen),
      (OnboardingStep.loginForm, OnboardingOutcome.seen),
      (OnboardingStep.loginForm, OnboardingOutcome.other),
    ]);

    final file = harness.opened.kdbxFile;
    harness.bloc
        .createEntry(file: file)
        .setString(
          KdbxKeyCommon.TITLE,
          PlainValue('Bakery'),
        );
    await tester.runAsync(() => harness.bloc.saveFile(file));
    await tester.pumpAndSettle();
    expect(setup()!.done, ['login']);
    expect(find.text(loc.setupPlaceComputer), findsOneWidget);
  });

  for (final size in const [Size(400, 900), Size(800, 400), Size(1400, 900)]) {
    testWidgets('the AutoFill selector has none at $size', (tester) async {
      tester.platformDispatcher.defaultRouteNameTestValue = '/autofill';
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
      await show(tester, size: size, entries: 1);
      // The app has this route, but not the one around the screen here.
      expect(tester.takeException(), contains('/autofill'));
      expect(find.byType(SetupCard), findsNothing);
      expect(setup()!.seen, isEmpty);
      expect(setup()!.done, isEmpty);
      expect(analytics.onboarding, isEmpty);
    });
  }

  test('updates at the same time keep both changes', () async {
    final appData = _AppDataBloc();
    await appData.openedFile(
      FileSourceLocal(fs.file('/a.kdbx'), uuid: 'a', databaseName: 'Vault'),
      name: 'Vault',
    );
    await appData.startSetup('a', isFirst: true);
    await Future.wait([
      appData.updateSetup('a', (b) => b.done.add('login')),
      appData.updateSetup('a', (b) => b.seen.add('place')),
    ]);
    final setup = (await appData.load()).previousFiles.single.setup!;
    expect(setup.done, ['login']);
    expect(setup.seen, ['place']);
  });

  testWidgets('a suggestion is counted once', (tester) async {
    await show(tester);
    expect(setup()!.seen, ['login']);
    await tester.pumpWidget(const SizedBox());
    await pumpMainApp(
      tester,
      harness.bloc,
      analytics: analytics,
      liveAppData: true,
    );
    expect(find.byType(SetupCard), findsOneWidget);
    expect(analytics.onboarding, hasLength(1));
  });

  testWidgets('then a second place, which can wait', (tester) async {
    await show(tester, entries: 1);
    expect(find.text(loc.setupPlaceComputer), findsOneWidget);
    expect(parts(tester), {KeyPart.top, KeyPart.middle});
    expect(setup()!.done, ['login']);

    await withClock(
      Clock.fixed(created),
      () => tap(tester, find.byTooltip(loc.setupNotNow)),
    );
    expect(find.byType(SetupCard), findsNothing);
    expect(find.text(loc.setupPutOff), findsOneWidget);
    expect(setup()!.putOff, ['place']);
    expect(analytics.onboarding, [
      (OnboardingStep.secondPlace, OnboardingOutcome.seen),
      (OnboardingStep.firstLogin, OnboardingOutcome.done),
      (OnboardingStep.secondPlace, OnboardingOutcome.later),
    ]);

    await tap(tester, find.text(loc.navSettings));
    expect(find.text(loc.setupPageSummary(2)), findsOneWidget);
    await tap(tester, find.text(loc.setupPageTitle));
    expect(find.byType(SetupSettings), findsOneWidget);
    expect(find.text(loc.setupDone), findsOneWidget);
    expect(find.text(loc.setupPlaceComputer), findsOneWidget);
  });

  testWidgets('the settings lead to the first login, too', (tester) async {
    await show(tester);
    await tap(tester, find.text(loc.navSettings));
    expect(find.text(loc.setupPageSummary(3)), findsOneWidget);
    await tap(tester, find.text(loc.setupPageTitle));
    await tap(tester, find.text(loc.setupPartLogin));
    await tap(tester, find.text(loc.firstLoginAllFields));
    expect(find.byType(EntryDetailsScreen), findsOneWidget);
  });

  testWidgets('a vault in the cloud and on paper is complete', (tester) async {
    await show(
      tester,
      entries: 1,
      local: false,
      updates: (b) => b.paperAt = created,
    );
    expect(find.byType(SetupCard), findsNothing);
    expect(setup()!.done, ['paper', 'login', 'place']);
    await tap(tester, find.text(loc.navSettings));
    expect(find.text(loc.setupPageTitle), findsNothing);
  });

  testWidgets('a computer shows it beside the list', (tester) async {
    await show(tester, size: const Size(1400, 900));
    expect(find.text(loc.emptyVaultLogins), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(NoEntrySelected),
        matching: find.byType(SetupCard),
      ),
      findsOneWidget,
    );
    await tap(tester, find.text(loc.setupLoginAction));
    expect(find.byType(FirstLoginScreen), findsOneWidget);
    await tap(tester, find.text(loc.firstLoginAllFields));
    expect(find.byType(EntryDetailsScreen), findsOneWidget);
  });

  testWidgets('a vault from somewhere else has the old notice', (tester) async {
    await show(tester, entries: 3, withSetup: false);
    expect(find.byType(SetupCard), findsNothing);
    expect(
      find.text(loc.backupWarningMessage(harness.source.displayName)),
      findsOneWidget,
    );
    expect(setup(), isNull);
    await tap(tester, find.text(loc.navSettings));
    expect(find.text(loc.setupPageTitle), findsNothing);
  });

  testWidgets('only the first vault is counted', (tester) async {
    await show(tester, entries: 1, isFirst: false);
    expect(find.byType(SetupCard), findsOneWidget);
    expect(setup()!.done, ['login']);
    expect(analytics.onboarding, isEmpty);
  });

  for (final (days, check) in [
    (6, null),
    (7, OnboardingCheck.after7days),
    (30, OnboardingCheck.after28days),
  ]) {
    testWidgets('after $days days it counts what is done', (tester) async {
      await show(
        tester,
        entries: 1,
        now: created.add(Duration(days: days)),
      );
      expect(analytics.checks, [
        if (check != null) ...[
          (check, 'firstLogin'),
        ],
      ]);
      expect(setup()!.checkedDays, check?.days);
    });
  }

  group('what is next', () {
    SetupProgress progress(
      Set<SetupTask> done, [
      void Function(VaultSetupBuilder b)? updates,
    ]) => SetupProgress(
      vault: harness.opened,
      setup: VaultSetup((b) {
        b.createdAt = created;
        updates?.call(b);
      }),
      tasks: SetupTask.values,
      done: done,
    );

    testWidgets('goes in order, and waits after something is put off', (
      tester,
    ) async {
      await show(tester);
      expect(progress({}).next(created), SetupTask.login);
      expect(progress({SetupTask.login}).next(created), SetupTask.autofill);
      expect(
        progress({SetupTask.login, SetupTask.autofill}).next(created),
        SetupTask.place,
      );
      // The sheet names the place, so it comes after that.
      expect(
        progress(
          {...SetupTask.values}..remove(SetupTask.paper),
        ).next(created),
        SetupTask.paper,
      );
      expect(
        progress({}, (b) => b.paperFirst = true).next(created),
        SetupTask.paper,
      );
      expect(progress({...SetupTask.values}).next(created), isNull);
      expect(progress({...SetupTask.values}).isComplete, isTrue);

      final putOff = progress(
        {SetupTask.login},
        (b) => b
          ..putOff.add('autofill')
          ..putOffAt = created,
      );
      expect(putOff.next(created), isNull);
      expect(putOff.next(created.add(const Duration(hours: 19))), isNull);
      expect(
        putOff.next(created.add(const Duration(hours: 21))),
        SetupTask.place,
      );
      expect(putOff.isComplete, isFalse);
    });

    testWidgets('is the second place while a link to it is on its way', (
      tester,
    ) async {
      await show(tester);
      final waiting = progress({}, (b) => b.cloudLinkSentAt = created);
      expect(
        waiting.next(created.add(const Duration(minutes: 59))),
        SetupTask.place,
      );
      expect(
        waiting.next(created.add(const Duration(hours: 1))),
        SetupTask.login,
      );
      // The clock was set back.
      expect(
        waiting.next(created.subtract(const Duration(days: 1))),
        SetupTask.login,
      );
    });
  });

  test('a vault keeps its setup when it moves or opens again', () async {
    final appData = _AppDataBloc();
    Future<OpenedFile> open(FileSourceLocal source, [OpenedFile? old]) =>
        appData.openedFile(source, name: 'Vault', oldFile: old);
    FileSourceLocal local(String path, String uuid) => FileSourceLocal(
      fs.file(path),
      uuid: uuid,
      databaseName: 'Vault',
    );

    final opened = await open(local('/a.kdbx', 'a'));
    expect(opened.setup, isNull);
    await appData.updateSetup('a', (b) => b.done.add('login'));
    expect((await appData.load()).previousFiles.single.setup, isNull);

    await appData.startSetup('a', isFirst: true);
    await appData.updateSetup('a', (b) => b.done.add('login'));
    expect((await open(local('/a.kdbx', 'a'))).setup!.done, ['login']);

    // Saved somewhere else. [opened] is from before there was a setup.
    final moved = await open(local('/b.kdbx', 'b'), opened);
    expect(moved.setup!.isFirst, isTrue);
    expect(moved.setup!.done, ['login']);
    expect((await appData.load()).recentFileByUuid('a')!.setup, isNull);

    // Chosen again, which gives the same file another id.
    final again = await open(local('/b.kdbx', 'c'));
    expect(again.setup!.done, ['login']);

    final json = serializers.serializeWith(
      AppData.serializer,
      await appData.load(),
    );
    expect(
      serializers.deserializeWith(AppData.serializer, json),
      await appData.load(),
    );
  });

  for (final (kind, size, scale, locale) in [
    ('on a small phone', const Size(320, 568), 1.0, null),
    ('with large text', const Size(320, 568), 3.0, null),
    ('from right to left', const Size(400, 900), 1.0, const Locale('ar')),
    ('on a tablet', const Size(860, 500), 2.0, null),
  ]) {
    for (final entries in [0, 1]) {
      testWidgets('$entries fits $kind', (tester) async {
        await show(
          tester,
          size: size,
          textScale: scale,
          locale: locale,
          entries: entries,
          theme: authPassDarkTheme,
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(SetupCard), findsOneWidget);
      });
    }
  }
}
