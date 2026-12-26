import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass/ui/screens/onboarding/onboarding.dart';
import 'package:authpass/ui/screens/open_vault_screen.dart';
import 'package:authpass/ui/screens/quick_unlock_offer.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';
import '../../util/setup_util.dart';

const phone = Size(400, 900);
const desktop = Size(1200, 900);

void main() {
  final loc = AppLocalizationsEn();
  late SetupBloc bloc;

  Future<void> show(
    WidgetTester tester,
    Widget home, {
    AppData? appData,
    Size size = phone,
    ThemeData? theme,
    Locale? locale,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    bloc = (await tester.runAsync(SetupBloc.create))!;
    await pumpMainApp(
      tester,
      bloc,
      home: home,
      appData: appData,
      theme: theme,
      locale: locale,
    );
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  group('without a vault', () {
    testWidgets('creating one comes first', (tester) async {
      await show(tester, const OnboardingScreen());
      expect(find.text(loc.setupHeadline), findsOneWidget);
      expect(
        tester.getTopLeft(find.text(loc.setupCreate)).dy,
        lessThan(tester.getTopLeft(find.text(loc.setupOpen)).dy),
      );
      await tapText(tester, loc.setupCreate);
      expect(find.byType(CreateFile), findsOneWidget);
    });

    Future<void> openWebAddress(WidgetTester tester) async {
      await tapText(tester, loc.setupOpen);
      expect(find.byType(OpenVaultScreen), findsOneWidget);
      expect(find.text(loc.databaseStorageDevice), findsOneWidget);
      await tapText(tester, loc.databaseStorageUrl);
      await tester.enterText(
        find.byType(EditableText),
        'https://example.com/private/vault.kdbx',
      );
      await runWithClient(
        () => tapText(tester, 'OK'),
        () => MockClient((request) async => Response('synthetic', 200)),
      );
      expect(find.byType(CredentialsScreen), findsOneWidget);
      expect(find.text('Web address, example.com'), findsOneWidget);
      await tester.tap(find.byIcon(AppIcons.expandMore));
      await tester.pumpAndSettle();
    }

    testWidgets('a vault can be opened from a web address', (tester) async {
      await show(tester, const SizedBox());
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .pushAndRemoveUntil(OnboardingScreen.route(), (route) => false)
          .ignore();
      await tester.pumpAndSettle();
      await openWebAddress(tester);
      expect(find.byType(OnboardingScreen), findsOneWidget);
    });

    testWidgets('the tour leads back to the list of vaults', (tester) async {
      await show(tester, const SizedBox());
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator
          .pushAndRemoveUntil(SelectFileScreen.route(), (route) => false)
          .ignore();
      navigator.push(OnboardingScreen.route()).ignore();
      await tester.pumpAndSettle();
      await openWebAddress(tester);
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.byType(SelectFileScreen), findsOneWidget);
    });
  });

  testWidgets('the places to open from are in plain words', (tester) async {
    final clouds = {FakeAuthPassCloud(), FakeCloud('Dropbox'), FakeWebDav()};
    await show(
      tester,
      Provider<CloudStorageBloc>.value(
        value: FakeCloudStorage(clouds),
        child: const OpenVaultScreen(),
      ),
      size: const Size(400, 1200),
    );
    final places = [
      loc.databaseStorageDevice,
      'Dropbox',
      loc.openVaultWebDav,
      'AuthPass Cloud',
      loc.databaseStorageUrl,
    ].map((name) => tester.getTopLeft(find.text(name)).dy).toList();
    expect(places, [...places]..sort());
  });

  group('creating', () {
    const strong = 'correct horse battery staple';

    Future<void> enter(
      WidgetTester tester,
      String password, [
      String? repeat,
    ]) async {
      final fields = find.byType(EditableText);
      await tester.enterText(fields.at(1), password);
      await tester.enterText(fields.at(2), repeat ?? password);
      await tester.pump();
    }

    Future<void> showCreate(WidgetTester tester) async {
      await show(tester, const CreateFile());
      await tester.runAsync(bloc.openVault);
    }

    testWidgets('tells that nobody can reset the password', (tester) async {
      await showCreate(tester);
      expect(find.text(loc.createVaultWarning), findsOneWidget);
      expect(find.text(loc.passwordStrengthHint), findsOneWidget);
    });

    testWidgets('does nothing while the passwords differ', (tester) async {
      await showCreate(tester);
      await enter(tester, strong, 'correct horse');
      expect(find.text(loc.createVaultMismatch), findsNothing);
      await tapText(tester, loc.createVaultAction);
      expect(find.text(loc.createVaultMismatch), findsOneWidget);
      expect(bloc.created, isEmpty);

      await enter(tester, strong);
      await tester.pump();
      expect(find.text(loc.createVaultMismatch), findsNothing);
    });

    for (final (password, word) in [
      ('password', loc.passwordStrengthWeak),
      (strong, loc.passwordStrengthStrong),
    ]) {
      testWidgets('calls a password $word', (tester) async {
        await showCreate(tester);
        await enter(tester, password);
        expect(find.text(word), findsOneWidget);
      });
    }

    testWidgets('asks before using a weak password', (tester) async {
      await showCreate(tester);
      await enter(tester, 'password');
      await tapText(tester, loc.createVaultAction);
      expect(find.text(loc.weakPasswordTitle), findsOneWidget);
      await tapText(tester, loc.weakPasswordChange);
      expect(bloc.created, isEmpty);
      expect(find.byType(CreateFile), findsOneWidget);

      await tapText(tester, loc.createVaultAction);
      await tapText(tester, loc.weakPasswordUse);
      expect(bloc.created, [('Personal', 'password')]);
    });

    testWidgets('offers quick unlock on top of the vault', (tester) async {
      await showCreate(tester);
      await enter(tester, strong);
      await tapText(tester, loc.createVaultAction);
      expect(bloc.created, [('Personal', strong)]);
      expect(find.byType(QuickUnlockOffer), findsOneWidget);
      expect(bloc.quickUnlock.stored, isNull);

      // The icon and the text depend on the computer which runs the test.
      await tester.tap(find.text(quickUnlockTexts(loc).title));
      await tester.pumpAndSettle();
      expect(bloc.quickUnlock.stored!.keys, [bloc.source]);
      expect(find.byType(QuickUnlockOffer), findsNothing);
      expect(find.byType(MainAppScaffold), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('stays on the offer if it does not work', (tester) async {
      await showCreate(tester);
      bloc.quickUnlock.fails = true;
      await enter(tester, strong);
      await tapText(tester, loc.createVaultAction);
      await tester.tap(find.text(quickUnlockTexts(loc).title));
      await tester.pumpAndSettle();
      expect(find.byType(QuickUnlockOffer), findsOneWidget);

      await tapText(tester, loc.quickUnlockNotNow);
      expect(find.byType(QuickUnlockOffer), findsNothing);
      expect(bloc.quickUnlock.stored, isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('the keyboard reaches the offer', (tester) async {
      await showCreate(tester);
      await enter(tester, strong);
      await tapText(tester, loc.createVaultAction);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(
        primaryFocus!.context!
            .findAncestorWidgetOfExactType<QuickUnlockOffer>(),
        isNotNull,
      );

      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
      expect(find.byType(QuickUnlockOffer), findsOneWidget);
      expect(
        bloc.openedFilesKdbx.single.body.rootGroup.getAllEntries(),
        isEmpty,
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('offers nothing without a key store', (tester) async {
      await showCreate(tester);
      bloc.quickUnlock.supported = false;
      await enter(tester, strong);
      await tapText(tester, loc.createVaultAction);
      expect(bloc.created, hasLength(1));
      expect(find.byType(QuickUnlockOffer), findsNothing);
      expect(find.byType(MainAppScaffold), findsOneWidget);
    });
  });

  group('recent vaults', () {
    const file = '/home/jane/Downloads/family-2019.kdbx';
    final family = recentVault('Family', file, colorCode: 0xFF00695C);
    final work = recentVault('Work', '/home/jane/Documents/work.kdbx');

    testWidgets('have a name and a readable place', (tester) async {
      await show(
        tester,
        const SelectFileScreen(skipQuickUnlock: true),
        appData: recentVaults([family, work]),
      );
      expect(find.text(loc.recentVaultsTitle), findsOneWidget);
      expect(find.text('Family'), findsOneWidget);
      expect(find.text('This device, Downloads folder'), findsOneWidget);
      expect(find.textContaining('jane'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Family')).dy,
        lessThan(tester.getTopLeft(find.text('Work')).dy),
      );
      expect(find.text(loc.setupCreate), findsOneWidget);
      expect(find.text(loc.setupOpen), findsOneWidget);
    });

    testWidgets('show their path in the details, and can be hidden', (
      tester,
    ) async {
      final appData = recentVaults([family, work]);
      await show(
        tester,
        const SelectFileScreen(skipQuickUnlock: true),
        appData: appData,
      );
      final appDataBloc = bloc.appDataBloc as FakeAppDataBloc
        ..appData = appData;
      await tester.tap(find.byTooltip(loc.recentVaultDetails('Family')));
      await tester.pumpAndSettle();
      expect(find.text(file), findsOneWidget);

      await tapText(tester, loc.removerecentfile);
      expect(find.byType(AlertDialog), findsNothing);
      expect(appDataBloc.appData.previousFiles, [work]);
    });
  });

  for (final (name, home) in [
    ('first run', const OnboardingScreen()),
    ('places', const OpenVaultScreen()),
    ('creating', const CreateFile()),
    ('recent vaults', const SelectFileScreen(skipQuickUnlock: true)),
  ]) {
    group('$name fits', () {
      for (final (kind, size, scale, theme, locale) in [
        (
          'on a small phone',
          const Size(320, 568),
          1.0,
          authPassLightTheme,
          null,
        ),
        ('with large text', phone, 3.0, authPassLightTheme, null),
        (
          'with large text on a small phone',
          const Size(320, 568),
          3.0,
          authPassLightTheme,
          null,
        ),
        ('with large text on a desktop', desktop, 3.0, authPassDarkTheme, null),
        ('in a low window', const Size(700, 320), 1.0, authPassDarkTheme, null),
        (
          'from right to left',
          phone,
          1.0,
          authPassDarkTheme,
          const Locale('ar'),
        ),
      ]) {
        testWidgets(kind, (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(
            tester.platformDispatcher.clearTextScaleFactorTestValue,
          );
          await show(
            tester,
            home,
            size: size,
            theme: theme,
            locale: locale,
            appData: recentVaults([
              recentVault('A vault with quite a long name', '/a/b/c.kdbx'),
            ]),
          );
          expect(tester.takeException(), isNull);
        });
      }
    });
  }
}
