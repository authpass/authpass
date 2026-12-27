import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/browser/settings.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/screens/autofill_setup_screen.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/first_login_screen.dart';
import 'package:authpass/ui/widgets/setup_card.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:autofill_service/autofill_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

const _launcher = MethodChannel('plugins.flutter.io/url_launcher');

void main() {
  final loc = AppLocalizationsEn();
  const passwordText = 'synthetic-secret';

  late UpgradeHarness harness;
  late FakeAnalytics analytics;

  late bool opensSites;
  late List<String> openedSites;

  /// Whether Chrome is connected, or null where it can't be. The same pages
  /// ask the settings of a phone, but tests always run on a computer.
  final chrome = ValueNotifier<bool?>(null);
  late int openedPage;

  setUp(() {
    openedPage = 0;
    opensSites = true;
    openedSites = [];
    chrome.value = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_launcher, (call) async {
          if (call.method == 'launch') {
            openedSites.add((call.arguments as Map)['url'] as String);
            return opensSites;
          }
          return true;
        });
  });

  FakeAppDataBloc appData() => harness.bloc.appDataBloc as FakeAppDataBloc;
  VaultSetup setup() =>
      appData().appData.recentFileByUuid(harness.source.uuid)!.setup!;
  List<KdbxEntry> entries() => harness.opened.kdbxFile.body.rootGroup.entries;

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(400, 900),
    bool isFirst = true,
    String? entryUrl,
    double textScale = 1,
    Locale? locale,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      if (entryUrl != null) {
        file.body.rootGroup.addEntry(
          KdbxEntry.create(file, file.body.rootGroup)
            ..setString(KdbxKeyCommon.TITLE, PlainValue('Library'))
            ..setString(KdbxKeyCommon.URL, PlainValue(entryUrl)),
        );
      }
      final harness = await UpgradeHarness.create(
        UpgradeFileSource(await file.save()),
      );
      await harness.bloc
          .openFile(harness.source, kdbx3FixtureCredentials())
          .last;
      return harness;
    }))!;
    appData().appData = AppData(
      (b) => b
        ..fetchWebsiteIcons = false
        ..previousFiles.add(
          OpenedFile(
            (b) => b
              ..uuid = harness.source.uuid
              ..sourceType = OpenedFilesSourceType.Local
              ..sourcePath = '/vault.kdbx'
              ..name = 'Vault'
              ..setup.createdAt = DateTime.now().toUtc()
              ..setup.isFirst = isFirst,
          ),
        ),
    );
    analytics = FakeAnalytics(enabled: true);
    await pumpMainApp(
      tester,
      harness.bloc,
      analytics: analytics,
      liveAppData: true,
      theme: theme,
      locale: locale,
      textScaler: TextScaler.linear(textScale),
      wrapApp: (app) => ValueListenableBuilder(
        valueListenable: chrome,
        builder: (context, connected, _) => BrowserSettings(
          open: connected == null ? null : () => openedPage++,
          connected: connected ?? false,
          child: app,
        ),
      ),
    );
  }

  Future<void> move(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await move(tester);
  }

  Future<void> tapText(WidgetTester tester, String text) =>
      tap(tester, find.text(text));

  /// Saving encrypts, which takes real time.
  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 200 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(finder, findsOneWidget);
    await move(tester);
  }

  Finder field(String label) => find.ancestor(
    of: find.text(label),
    matching: find.byType(TextFormField),
  );

  Future<void> fillIn(
    WidgetTester tester, {
    String? site,
  }) async {
    await tap(tester, find.byType(SetupButton));
    expect(find.byType(FirstLoginScreen), findsOneWidget);
    if (site == null) {
      await tapText(tester, 'Netflix');
    } else {
      await tester.enterText(find.byType(TextFormField).at(0), site);
    }
    await tester.enterText(find.byType(TextFormField).at(1), 'alex ');
    await tester.enterText(find.byType(TextFormField).at(2), passwordText);
    await tester.pump();
  }

  Future<void> comeBack(WidgetTester tester) async {
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await move(tester);
  }

  testWidgets('leads from the form to a site which can be tried', (
    tester,
  ) async {
    chrome.value = false;
    await show(tester);
    await fillIn(tester);
    await tapText(tester, loc.firstLoginSave);
    await waitFor(tester, find.text(loc.autofillSetupTitle));

    final entry = entries().single;
    String? text(KdbxKey key) => entry.getString(key)?.getText();
    expect(text(KdbxKeyCommon.TITLE), 'Netflix');
    expect(text(KdbxKeyCommon.USER_NAME), 'alex');
    expect(text(KdbxKeyCommon.PASSWORD), passwordText);
    expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
    expect(text(KdbxKeyCommon.URL), 'https://www.netflix.com/login');
    expect(entry.isDirty, isFalse);
    expect(harness.source.written, hasLength(1));
    expect(
      tester.widget<KeyLogo>(find.byType(KeyLogo).last).parts,
      {KeyPart.top, KeyPart.middle, KeyPart.bottom},
    );

    await tap(tester, find.byType(SetupButton).last);
    expect(openedPage, 1);
    // Somebody came back without turning it on.
    await comeBack(tester);
    expect(find.text(loc.autofillSetupTitle), findsOneWidget);
    chrome.value = true;
    await move(tester);
    expect(find.text(loc.autofillTryTitle), findsOneWidget);
    expect(find.text(loc.autofillTrySite('other', 'Netflix')), findsOneWidget);

    await tapText(tester, loc.autofillTryOpen('Netflix'));
    expect(openedSites, ['https://www.netflix.com/login']);
    expect(find.text(loc.autofillTryAgain('Netflix')), findsOneWidget);
    await tapText(tester, loc.placeDone);
    expect(find.byType(AutofillSetupScreen), findsNothing);
    expect(setup().done, containsAll(<String>['login', 'autofill']));
    expect(
      analytics.onboarding,
      containsAllInOrder(<Object>[
        (OnboardingStep.loginForm, OnboardingOutcome.seen),
        (OnboardingStep.loginForm, OnboardingOutcome.done),
        (OnboardingStep.autofillSetup, OnboardingOutcome.seen),
        (OnboardingStep.autofillSetup, OnboardingOutcome.done),
        (OnboardingStep.tryFilling, OnboardingOutcome.seen),
        (OnboardingStep.tryFilling, OnboardingOutcome.done),
      ]),
    );
  });

  testWidgets('trying again after saving failed adds one login', (
    tester,
  ) async {
    chrome.value = true;
    await show(tester);
    harness.source.failWrite = true;
    await fillIn(tester, site: 'library.org');
    await tapText(tester, loc.firstLoginSave);
    await waitFor(tester, find.text(loc.firstLoginFailed));
    // It is there already, so the other form would add another one.
    expect(find.text(loc.firstLoginAllFields), findsNothing);

    harness.source.failWrite = false;
    await tester.enterText(field(loc.firstLoginUser), 'kim');
    await tapText(tester, loc.firstLoginSave);
    // It was on before.
    await waitFor(tester, find.text(loc.autofillTryTitle));
    final entry = entries().single;
    expect(entry.getString(KdbxKeyCommon.USER_NAME)!.getText(), 'kim');
    expect(
      entry.getString(KdbxKeyCommon.URL)!.getText(),
      'https://library.org',
    );
    expect(
      analytics.onboarding,
      containsAllInOrder(<Object>[
        (OnboardingStep.loginForm, OnboardingOutcome.failed),
        (OnboardingStep.loginForm, OnboardingOutcome.done),
      ]),
    );
  });

  testWidgets('needs a site and a password', (tester) async {
    await show(tester);
    await tap(tester, find.byType(SetupButton));
    await tapText(tester, loc.firstLoginSave);
    expect(find.text(loc.firstLoginSiteMissing), findsOneWidget);
    expect(find.text(loc.firstLoginPasswordMissing), findsOneWidget);
    expect(entries(), isEmpty);
    // Leaving adds nothing.
    await tester.binding.handlePopRoute();
    await move(tester);
    expect(entries(), isEmpty);
    expect(find.byType(SetupCard), findsOneWidget);
  });

  testWidgets('the form with all fields is one tap away', (tester) async {
    await show(tester);
    await tap(tester, find.byType(SetupButton));
    // It takes over what is there already.
    await tester.enterText(find.byType(TextFormField).at(0), 'library.org');
    await tester.enterText(find.byType(TextFormField).at(1), 'alex');
    await tester.enterText(find.byType(TextFormField).at(2), passwordText);
    await tapText(tester, loc.firstLoginAllFields);
    expect(find.byType(EntryDetailsScreen), findsOneWidget);
    expect(find.text('library.org'), findsWidgets);
    expect(find.text('alex'), findsOneWidget);
    final entry = entries().single;
    expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
    expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), passwordText);
  });

  testWidgets('leaving after saving failed keeps what was typed', (
    tester,
  ) async {
    chrome.value = true;
    await show(tester);
    harness.source.failWrite = true;
    await fillIn(tester);
    await tapText(tester, loc.firstLoginSave);
    await waitFor(tester, find.text(loc.firstLoginFailed));
    await tester.binding.handlePopRoute();
    await move(tester);

    harness.source.failWrite = false;
    await tap(tester, find.byType(SetupButton));
    expect(field('Netflix'), findsOneWidget);
    expect(find.text('alex'), findsOneWidget);
    await tapText(tester, loc.firstLoginSave);
    await waitFor(tester, find.text(loc.autofillTryTitle));
    final entry = entries().single;
    expect(
      entry.getString(KdbxKeyCommon.URL)!.getText(),
      'https://www.netflix.com/login',
    );
    expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), passwordText);
  });

  testWidgets('ends after the login where nothing can fill it in', (
    tester,
  ) async {
    await show(tester);
    await fillIn(tester);
    await tapText(tester, loc.firstLoginSave);
    await waitFor(tester, find.text(loc.firstLoginSaved));
    expect(find.byType(FirstLoginScreen), findsNothing);
    expect(find.byType(AutofillSetupScreen), findsNothing);
  });

  testWidgets('later is not asked again, but waits in the settings', (
    tester,
  ) async {
    chrome.value = false;
    await show(tester, entryUrl: 'library.org');
    expect(find.text(loc.setupAutofillTitle), findsOneWidget);
    await tapText(tester, loc.setupAutofillAction);
    await tapText(tester, loc.placeLater);
    expect(find.byType(AutofillSetupScreen), findsNothing);
    expect(find.text(loc.setupAutofillTitle), findsNothing);
    // The next step comes without waiting for a day.
    expect(find.byType(SetupCard), findsOneWidget);
    expect(setup().putOffAt, isNull);
    // The main screen has several scaffolds, and the message is on each.
    // Flutter doesn't let another page come while that is so.
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 5));
    }
    await move(tester);
    await tapText(tester, loc.navSettings);
    await tapText(tester, loc.setupPageTitle);
    await tapText(tester, loc.setupPartAutofill);
    expect(find.byType(AutofillSetupScreen), findsOneWidget);
  });

  testWidgets('tries a login of the vault if it was turned on later', (
    tester,
  ) async {
    chrome.value = false;
    await show(tester, entryUrl: 'library.org');
    await tapText(tester, loc.setupAutofillAction);
    chrome.value = true;
    await move(tester);
    opensSites = false;
    await tapText(tester, loc.autofillTryOpen('Library'));
    expect(openedSites, ['https://library.org']);
    expect(find.text(loc.unableToLaunchUrlNoHandler), findsOneWidget);
    expect(find.text(loc.autofillTryOpen('Library')), findsOneWidget);
  });

  testWidgets('says how to try it without an address', (tester) async {
    chrome.value = true;
    await show(tester);
    await fillIn(tester, site: 'City library');
    await tapText(tester, loc.firstLoginSave);
    await waitFor(tester, find.text(loc.autofillTryAnywhere('other')));
    expect(entries().single.getString(KdbxKeyCommon.URL)?.getText(), isNull);
    await tapText(tester, loc.placeDone);
    expect(find.byType(AutofillSetupScreen), findsNothing);
  });

  testWidgets('Chrome on Android has a switch of its own', (tester) async {
    await show(tester, entryUrl: 'library.org');
    final progress = tester.widget<SetupCard>(find.byType(SetupCard)).progress;
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(
            MaterialPageRoute<void>(
              settings: const RouteSettings(name: '/autofillSetup'),
              builder: (_) => AutofillSetupScreen(
                progress: progress,
                isOn: true,
                askBrowsers: () async => [
                  BrowserAutofillStatus(
                    packageName: 'com.android.chrome',
                    label: 'Chrome',
                    thirdPartyModeEnabled: false,
                  ),
                  BrowserAutofillStatus(
                    packageName: 'com.brave.browser',
                    label: 'Brave',
                    thirdPartyModeEnabled: true,
                  ),
                ],
              ),
            ),
          ),
    );
    await move(tester);
    expect(find.text(loc.autofillTryTitle), findsOneWidget);
    expect(
      find.text(loc.browserAutofillThirdPartyModeTitle('Chrome')),
      findsOneWidget,
    );
    expect(
      find.text(loc.browserAutofillThirdPartyModeTitle('Brave')),
      findsNothing,
    );
  });

  testWidgets('only the first vault is counted', (tester) async {
    chrome.value = false;
    await show(tester, isFirst: false);
    await fillIn(tester);
    await tapText(tester, loc.firstLoginSave);
    await waitFor(tester, find.text(loc.autofillSetupTitle));
    await tapText(tester, loc.placeLater);
    expect(analytics.onboarding, isEmpty);
  });

  for (final (kind, size, scale, locale) in [
    ('on a small phone', const Size(320, 568), 1.0, null),
    ('with large text', const Size(320, 568), 3.0, null),
    ('from right to left', const Size(400, 900), 1.0, const Locale('ar')),
    ('on a tablet', const Size(860, 500), 2.0, null),
    ('on a computer', const Size(1400, 900), 1.0, null),
  ]) {
    testWidgets('all pages fit $kind', (tester) async {
      chrome.value = false;
      await show(
        tester,
        size: size,
        textScale: scale,
        locale: locale,
        theme: authPassDarkTheme,
      );
      await fillIn(tester);
      await tap(tester, find.byType(SetupButton).last);
      await waitFor(tester, find.byType(AutofillSetupScreen));
      chrome.value = true;
      await comeBack(tester);
      await tap(tester, find.byType(SetupButton).last);
      expect(openedSites, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }
}
