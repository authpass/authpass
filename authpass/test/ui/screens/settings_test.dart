import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/ui/screens/settings/appearance_settings.dart';
import 'package:authpass/ui/screens/settings/help_settings.dart';
import 'package:authpass/ui/screens/settings/search_settings.dart';
import 'package:authpass/ui/screens/settings/security_settings.dart';
import 'package:authpass/ui/screens/settings/vault_settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

class _QuickUnlock extends Fake implements QuickUnlockStorage {
  bool cleared = false;

  @override
  Future<bool> supportsBiometricKeyStore() async => true;

  @override
  bool get supportsBiometricKeystoreAlready => true;

  @override
  Future<void> updateQuickUnlockFile(
    Map<FileSource, Credentials> fileCredentials,
  ) async => cleared = fileCredentials.isEmpty;
}

void main() {
  final loc = AppLocalizationsEn();
  final settings = find.byType(PreferencesScreen);

  const phone = Size(400, 900);
  const tablet = Size(1000, 900);

  void resize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<UpgradeHarness> show(
    WidgetTester tester, {
    Size size = phone,
    AppData? appData,
    Widget? home,
    QuickUnlockStorage? quickUnlock,
    double textScale = 1,
    Locale? locale,
    TargetPlatform? platform,
  }) async {
    resize(tester, size);
    final harness = (await tester.runAsync(() async {
      final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
      final harness = await UpgradeHarness.create(
        UpgradeFileSource(await file.save()),
        quickUnlock: quickUnlock,
      );
      await harness.bloc
          .openFile(harness.source, kdbx3FixtureCredentials())
          .last;
      return harness;
    }))!;
    await pumpMainApp(
      tester,
      harness.bloc,
      home: home,
      appData: appData,
      theme: platform == null ? null : ThemeData(platform: platform),
      locale: locale,
      textScaler: TextScaler.linear(textScale),
    );
    return harness;
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  AppData saved(UpgradeHarness harness) =>
      (harness.bloc.appDataBloc as FakeAppDataBloc).appData;

  testWidgets('a phone shows the overview, then one page', (tester) async {
    await show(tester);
    await tap(tester, find.text(loc.navSettings));
    for (final (title, page) in [
      (loc.settingsSecurity, SecuritySettings),
      (loc.settingsAppearance, AppearanceSettings),
      (loc.settingsSearch, SearchSettings),
      (loc.placesVaults, VaultSettings),
      (loc.settingsHelp, HelpSettings),
    ]) {
      await tap(tester, find.text(title));
      expect(find.byType(page), findsOneWidget);
      expect(find.text(loc.preferenceTitle), findsOneWidget, reason: 'the tab');
      await tap(tester, find.byType(BackButton));
      expect(find.byType(page), findsNothing);
      expect(settings, findsOneWidget);
    }
  });

  testWidgets('Back leads to the overview, and then to the entries', (
    tester,
  ) async {
    await show(tester);
    await tap(tester, find.text(loc.navSettings));
    await tap(tester, find.text(loc.settingsAppearance));
    await back(tester);
    expect(find.byType(AppearanceSettings), findsNothing);
    expect(settings, findsOneWidget);
    await back(tester);
    expect(settings, findsNothing);
    expect(find.byType(PasswordList), findsOneWidget);
  });

  testWidgets('the tab leads back to the overview', (tester) async {
    await show(tester);
    await tap(tester, find.text(loc.navSettings));
    await tap(tester, find.text(loc.settingsAppearance));
    await tap(
      tester,
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(loc.navSettings),
      ),
    );
    expect(find.byType(AppearanceSettings), findsNothing);
    expect(find.text(loc.settingsAppearance), findsOneWidget);
  });

  testWidgets('a tablet shows both, and Back leaves them', (tester) async {
    await show(tester, size: tablet);
    await tap(tester, find.text(loc.navSettings));
    expect(find.byType(SecuritySettings), findsOneWidget);
    await tap(tester, find.text(loc.settingsAppearance));
    expect(find.byType(SecuritySettings), findsNothing);
    expect(find.byType(AppearanceSettings), findsOneWidget);
    expect(find.text(loc.settingsSecurity), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    await back(tester);
    expect(settings, findsNothing);
  });

  testWidgets('turning the device keeps the page', (tester) async {
    await show(tester);
    await tap(tester, find.text(loc.navSettings));
    await tap(tester, find.text(loc.settingsAppearance));
    for (final size in [tablet, phone]) {
      resize(tester, size);
      await tester.pumpAndSettle();
      expect(find.byType(AppearanceSettings), findsOneWidget);
    }
    await back(tester);
    expect(find.byType(AppearanceSettings), findsNothing);
    expect(settings, findsOneWidget);
  });

  testWidgets('shortcuts work after the keyboard opened a page', (
    tester,
  ) async {
    await show(tester, platform: TargetPlatform.windows);
    await tap(tester, find.text(loc.navSettings));
    Focus.of(tester.element(find.text(loc.settingsSearch))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(SearchSettings), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    expect(settings, findsNothing);
  });

  testWidgets('a link to one page goes back to where it was', (tester) async {
    await show(
      tester,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            PreferencesScreen.route(page: SettingsPage.appearance),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tap(tester, find.text('open'));
    expect(find.byType(AppearanceSettings), findsOneWidget);
    await tap(tester, find.byType(BackButton));
    expect(settings, findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('the language can be chosen', (tester) async {
    final harness = await show(tester);
    await tap(tester, find.text(loc.navSettings));
    await tap(tester, find.text(loc.settingsAppearance));
    await tap(tester, find.text(loc.preferenceLanguage));
    // The same again changes nothing, but closes the dialog.
    await tap(tester, find.text(loc.preferenceSystemDefault).last);
    expect(find.byType(AlertDialog), findsNothing);
    expect(saved(harness).localeOverride, isNull);
    await tap(tester, find.text(loc.preferenceLanguage));
    await tap(tester, find.text('Deutsch'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(saved(harness).localeOverride, 'de');
  });

  testWidgets('the language of the system can be chosen again', (tester) async {
    final appData = AppData((b) => b.localeOverride = 'de');
    final harness = await show(tester, appData: appData);
    (harness.bloc.appDataBloc as FakeAppDataBloc).appData = appData;
    await tap(tester, find.text(loc.navSettings));
    await tap(tester, find.text(loc.settingsAppearance));
    await tap(tester, find.text('Deutsch'));
    await tap(tester, find.text(loc.preferenceSystemDefault).last);
    expect(find.byType(AlertDialog), findsNothing);
    expect(saved(harness).localeOverride, isNull);
  });

  testWidgets('sizes of earlier versions stay until another is chosen', (
    tester,
  ) async {
    final harness = await show(
      tester,
      appData: AppData(
        (b) => b
          ..themeFontSizeFactor = 1.5000000000000004
          ..themeVisualDensity = -1.5,
      ),
    );
    await tap(tester, find.text(loc.navSettings));
    await tap(tester, find.text(loc.settingsAppearance));
    await tap(tester, find.text('150%'));
    expect(find.widgetWithText(RadioListTile<int>, '150%'), findsOneWidget);
    await tap(tester, find.text('125%'));
    expect(saved(harness).themeFontSizeFactor, 1.25);

    await tap(tester, find.text('-1.5'));
    final options = tester
        .widgetList<RadioListTile<int>>(find.byType(RadioListTile<int>))
        .map((tile) => (tile.title! as Text).data);
    expect(options, [
      loc.preferenceDefault,
      loc.preferenceRowsCompact,
      '-1.5',
      loc.preferenceRowsNormal,
      loc.preferenceRowsSpacious,
    ]);
    await tap(tester, find.text(loc.preferenceRowsCompact));
    expect(saved(harness).themeVisualDensity, -2);
  });

  testWidgets('removing the saved passwords asks first', (tester) async {
    final quickUnlock = _QuickUnlock();
    final harness = await show(tester, quickUnlock: quickUnlock);
    await tap(tester, find.text(loc.navSettings));
    await tap(tester, find.text(loc.settingsSecurity));
    await tap(tester, find.text(loc.clearQuickUnlock));
    expect(find.text(loc.clearQuickUnlockConfirm), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(harness.bloc.openedFiles.values, isNotEmpty);
    expect(quickUnlock.cleared, isFalse);

    await tap(tester, find.text(loc.clearQuickUnlock));
    // Without the screen which follows, as it needs more than is here.
    await tester.tap(find.text(loc.clearQuickUnlockAction));
    await tester.idle();
    expect(harness.bloc.openedFiles.values, isEmpty);
    expect(quickUnlock.cleared, isTrue);
  });

  for (final (size, textScale) in [
    (const Size(320, 640), 2.0),
    (const Size(740, 360), 1.0),
    (const Size(860, 800), 2.0),
    (const Size(1300, 800), 1.4),
  ]) {
    for (final locale in ['de', 'he']) {
      testWidgets('fits $size with text at $textScale in $locale', (
        tester,
      ) async {
        await show(
          tester,
          size: size,
          textScale: textScale,
          locale: Locale(locale),
        );
        final texts = lookupAppLocalizations(Locale(locale));
        await tap(tester, find.text(texts.navSettings));
        for (final (title, page) in [
          (texts.settingsSecurity, SecuritySettings),
          (texts.settingsAppearance, AppearanceSettings),
          (texts.settingsSearch, SearchSettings),
          (texts.placesVaults, VaultSettings),
          (texts.settingsHelp, HelpSettings),
        ]) {
          final back = find.byType(BackButton);
          if (back.evaluate().isNotEmpty) {
            await tap(tester, back);
          }
          await tap(
            tester,
            find.descendant(of: settings, matching: find.text(title)).first,
          );
          expect(find.byType(page), findsOneWidget);
        }
      });
    }
  }
}
