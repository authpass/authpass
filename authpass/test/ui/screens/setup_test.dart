import 'dart:convert';
import 'dart:io' as io;

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass/ui/screens/new_vault_place_screen.dart';
import 'package:authpass/ui/screens/onboarding/onboarding.dart';
import 'package:authpass/ui/screens/open_vault_screen.dart';
import 'package:authpass/ui/screens/quick_unlock_offer.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/passphrase_card.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../util/clipboard_util.dart';
import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';
import '../../util/setup_util.dart';

const phone = Size(400, 900);
const desktop = Size(1200, 900);

void main() {
  final loc = AppLocalizationsEn();
  late SetupBloc bloc;
  late FakeAnalytics analytics;

  Future<void> show(
    WidgetTester tester,
    Widget home, {
    AppData? appData,
    Size size = phone,
    ThemeData? theme,
    Locale? locale,
    bool? statistics = false,
    Set<CloudStorageProvider> storages = const {},
  }) async {
    analytics = FakeAnalytics(enabled: statistics);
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
      analytics: analytics,
      storages: storages,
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
        tester.getTopLeft(find.text(loc.setupNew)).dy,
        lessThan(tester.getTopLeft(find.text(loc.setupOpen)).dy),
      );
      await tapText(tester, loc.setupNew);
      expect(find.byType(CreateFile), findsOneWidget);
    });

    testWidgets('says that steps are counted, and can stop it', (tester) async {
      await show(tester, const OnboardingScreen(), statistics: true);
      expect(find.text(loc.setupStatistics), findsOneWidget);
      await tapText(tester, loc.setupStatisticsOff);
      expect(analytics.enabled.value, isFalse);
      expect(find.text(loc.setupStatisticsIsOff), findsOneWidget);
      await tapText(tester, loc.setupStatisticsUndo);
      expect(analytics.enabled.value, isTrue);
    });

    for (final statistics in [null, false]) {
      testWidgets('says nothing if statistics are $statistics', (tester) async {
        await show(tester, const OnboardingScreen(), statistics: statistics);
        expect(find.text(loc.setupStatistics), findsNothing);
        expect(find.text(loc.setupStatisticsIsOff), findsNothing);
      });
    }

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

  for (final (kind, size) in [('phone', phone), ('desktop', desktop)]) {
    testWidgets('AuthPass Cloud is the first online place on a $kind', (
      tester,
    ) async {
      final clouds = {FakeCloud('Dropbox'), FakeWebDav(), FakeAuthPassCloud()};
      await show(
        tester,
        Provider<CloudStorageBloc>.value(
          value: FakeCloudStorage(clouds),
          child: const OpenVaultScreen(),
        ),
        size: size,
      );
      final places = [
        loc.databaseStorageDevice,
        'AuthPass Cloud',
        'Dropbox',
        loc.openVaultWebDav,
        loc.databaseStorageUrl,
      ].map((name) => tester.getTopLeft(find.text(name)).dy).toList();
      expect(places, [...places]..sort());
    });
  }

  group('creating', () {
    const strong = 'correct horse battery staple';

    Future<void> enter(
      WidgetTester tester,
      String password, [
      String? repeat,
    ]) async {
      final fields = find.byType(EditableText);
      await tester.enterText(fields.at(0), password);
      await tester.enterText(fields.at(1), repeat ?? password);
      await tester.pump();
    }

    List<String> words(WidgetTester tester) => tester
        .widget<PassphraseCard>(find.byType(PassphraseCard))
        .passphrase
        .words;

    /// Shows the words.
    Future<void> showWords(
      WidgetTester tester, {
      bool? statistics = false,
      AppData? appData,
    }) async {
      await show(
        tester,
        const CreateFile(),
        statistics: statistics,
        appData: appData,
      );
      await tester.runAsync(bloc.openVault);
    }

    /// Shows the page for an own password.
    Future<void> showCreate(WidgetTester tester) async {
      await showWords(tester);
      await tapText(tester, loc.passphraseOwn);
    }

    String? storedStep() =>
        (bloc.appDataBloc as FakeAppDataBloc).appData.onboardingStep;

    Finder createButton() => find.descendant(
      of: find.byKey(const ValueKey('createVault')),
      matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
    );

    Future<void> type(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(EditableText), text);
      await tester.pumpAndSettle();
    }

    testWidgets('typed words are copied as a secret', (tester) async {
      final copies = recordCopiesOnAndroid();
      await showWords(tester);
      await tapText(tester, loc.passphraseWritten);
      await type(tester, 'synthetic');
      await tester.longPressAt(
        tester.getTopLeft(find.byType(EditableText)) + const Offset(8, 8),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(copies, [('synthetic', isSecret: true)]);
    });

    testWidgets('five words are typed once, then the vault is there', (
      tester,
    ) async {
      await showWords(tester, statistics: true);
      final drawn = words(tester);
      for (final word in drawn) {
        expect(find.text(word), findsOneWidget);
      }
      expect(storedStep(), 'words');

      await tapText(tester, loc.passphraseWritten);
      expect(words(tester), drawn);
      expect(find.text('•••••'), findsNWidgets(5));
      expect(tester.widget<ButtonStyleButton>(createButton()).enabled, isFalse);
      expect(storedStep(), 'typeWords');

      await type(tester, '${drawn.first} zzz');
      expect(find.text(drawn.first), findsOneWidget);
      expect(find.text('•••••'), findsNWidgets(4));
      expect(find.text(loc.passphraseWrong(2)), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(bloc.created, isEmpty);

      // AuthPass would not open the vault with that later.
      await type(tester, drawn.join(' ').toUpperCase());
      expect(find.text(loc.passphraseInexact), findsOneWidget);
      expect(tester.widget<ButtonStyleButton>(createButton()).enabled, isFalse);

      await type(tester, drawn.join(' '));
      expect(find.text(loc.passphraseRight), findsOneWidget);
      await tapText(tester, loc.createVaultAction);
      expect(bloc.created, [('Personal', drawn.join(' '))]);
      expect(find.byType(QuickUnlockOffer), findsOneWidget);
      expect(storedStep(), 'quickUnlock');
      await tapText(tester, loc.quickUnlockNotNow);
      expect(storedStep(), isNull);
      expect(analytics.onboarding, [
        (OnboardingStep.words, OnboardingOutcome.seen),
        (OnboardingStep.words, OnboardingOutcome.done),
        (OnboardingStep.typeWords, OnboardingOutcome.seen),
        (OnboardingStep.typeWords, OnboardingOutcome.done),
        (OnboardingStep.quickUnlock, OnboardingOutcome.seen),
        (OnboardingStep.quickUnlock, OnboardingOutcome.later),
      ]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('the words can be looked at again, or be others', (
      tester,
    ) async {
      await showWords(tester);
      final first = words(tester);
      await tapText(tester, loc.passphraseOther);
      final drawn = words(tester);
      expect(drawn, isNot(first));

      await tapText(tester, loc.passphraseWritten);
      await tapText(tester, loc.passphraseShow);
      expect(find.text('•••••'), findsNothing);
      await tapText(tester, loc.passphraseHide);
      expect(find.text('•••••'), findsNWidgets(5));
      await type(tester, drawn.join(' '));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(bloc.created, hasLength(1));
      expect(
        analytics.onboarding,
        contains((OnboardingStep.typeWords, OnboardingOutcome.doneWithHelp)),
      );
    });

    testWidgets('back leads to the same words, then out', (tester) async {
      await show(tester, const OnboardingScreen());
      await tapText(tester, loc.setupNew);
      final drawn = words(tester);
      await tapText(tester, loc.passphraseWritten);
      await type(tester, drawn.first);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(loc.passphraseTitle), findsOneWidget);
      expect(words(tester), drawn);

      await tapText(tester, loc.passphraseWritten);
      expect(find.text(drawn.first), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(storedStep(), isNull);
      expect(
        analytics.onboarding.last,
        (OnboardingStep.words, OnboardingOutcome.back),
      );
    });

    testWidgets('an existing file asks for another name', (tester) async {
      await showWords(tester);
      bloc.exists = true;
      await tapText(tester, loc.passphraseWritten);
      final password = words(tester).join(' ');
      await type(tester, password);
      await tester.ensureVisible(find.text(loc.createVaultAction));
      await tester.tap(find.text(loc.createVaultAction));
      // The button shows progress behind the message, without an end.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(loc.databaseExistsError), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(bloc.created, isEmpty);
      final name = find.byType(EditableText).last;
      expect(tester.widget<EditableText>(name).focusNode.hasFocus, isTrue);
      await tester.enterText(name, 'Family');
      bloc.exists = false;
      await tapText(tester, loc.createVaultAction);
      expect(bloc.created, [('Family', password)]);
    });

    testWidgets('choosing an own password is counted', (tester) async {
      await showCreate(tester);
      await enter(tester, strong);
      await tapText(tester, loc.createVaultAction);
      expect(analytics.onboarding, [
        (OnboardingStep.words, OnboardingOutcome.seen),
        (OnboardingStep.words, OnboardingOutcome.own),
        (OnboardingStep.ownPassword, OnboardingOutcome.seen),
        (OnboardingStep.ownPassword, OnboardingOutcome.done),
        (OnboardingStep.quickUnlock, OnboardingOutcome.done),
      ]);
    });

    testWidgets('only the first vault is counted', (tester) async {
      await showWords(
        tester,
        statistics: true,
        appData: recentVaults([recentVault('Work', '/a/work.kdbx')]),
      );
      await tapText(tester, loc.passphraseWritten);
      expect(analytics.onboarding, isEmpty);
      expect(storedStep(), isNull);
    });

    for (final (count, others) in [
      (true, <OpenedFile>[]),
      (false, [recentVault('Work', '/a/work.kdbx')]),
    ]) {
      testWidgets('remembers what is left to do, first: $count', (
        tester,
      ) async {
        await showWords(tester, appData: recentVaults(others));
        final appDataBloc = bloc.appDataBloc as FakeAppDataBloc;
        // Creating a vault opens it, which adds it.
        appDataBloc.appData = appDataBloc.appData.rebuild(
          (b) => b.previousFiles.add(recentVault(bloc.source.uuid, '/new')),
        );
        await tapText(tester, loc.passphraseWritten);
        await type(tester, words(tester).join(' '));
        await tapText(tester, loc.createVaultAction);
        final setup = appDataBloc.appData
            .recentFileByUuid(bloc.source.uuid)!
            .setup!;
        expect(setup.isFirst, count);
        expect(setup.done, isEmpty);
      });
    }

    for (final wanted in [true, false]) {
      testWidgets(
        'the sheet comes first unless a fingerprint works: $wanted',
        (tester) async {
          await showWords(tester);
          final appDataBloc = bloc.appDataBloc as FakeAppDataBloc;
          appDataBloc.appData = appDataBloc.appData.rebuild(
            (b) => b.previousFiles.add(recentVault(bloc.source.uuid, '/new')),
          );
          await tapText(tester, loc.passphraseWritten);
          await type(tester, words(tester).join(' '));
          await tapText(tester, loc.createVaultAction);
          bool? paperFirst() => appDataBloc.appData
              .recentFileByUuid(bloc.source.uuid)!
              .setup!
              .paperFirst;
          expect(paperFirst(), isNull);
          await tapText(
            tester,
            wanted ? quickUnlockTexts(loc).title : loc.quickUnlockNotNow,
          );
          expect(find.byType(QuickUnlockOffer), findsNothing);
          expect(paperFirst(), wanted ? isNull : isTrue);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.android),
      );
    }

    group('then asks where to keep the vault', () {
      /// Creates a vault which is only on this device.
      Future<void> create(
        WidgetTester tester, {
        bool own = false,
        Set<CloudStorageProvider>? storages,
      }) async {
        await show(
          tester,
          const CreateFile(),
          storages: storages ?? {FakeCloud('Dropbox'), FakeWebDav()},
        );
        await tester.runAsync(() async {
          final folder = io.Directory.systemTemp.createTempSync('new_vault');
          addTearDown(() => folder.deleteSync(recursive: true));
          final file = KdbxFormat().create(kdbx3FixtureCredentials(), 'Vault');
          final local = io.File('${folder.path}/Vault.kdbx')
            ..writeAsBytesSync(await file.save());
          bloc.source = FileSourceLocal(
            FileSourceLocal.localFile(local.path),
            uuid: 'local',
            databaseName: 'Vault',
          );
          await bloc.openVault();
        });
        final appDataBloc = bloc.appDataBloc as FakeAppDataBloc;
        // Creating a vault opens it, which adds it.
        appDataBloc.appData = appDataBloc.appData.rebuild(
          (b) => b.previousFiles.add(recentVault('local', '/new')),
        );
        if (own) {
          await tapText(tester, loc.passphraseOwn);
          await enter(tester, strong);
        } else {
          await tapText(tester, loc.passphraseWritten);
          await type(tester, words(tester).join(' '));
        }
        await tapText(tester, loc.createVaultAction);
      }

      final page = find.byType(NewVaultPlaceScreen);

      testWidgets('after the offer to unlock it with a fingerprint', (
        tester,
      ) async {
        await create(tester);
        expect(find.byType(QuickUnlockOffer), findsOneWidget);
        expect(page, findsNothing);
        await tapText(tester, loc.quickUnlockNotNow);
        expect(page, findsOneWidget);
        await tapText(tester, loc.newVaultPlaceHere('other'));
        expect(page, findsNothing);
        expect(find.byType(MainAppScaffold), findsOneWidget);
        expect(
          // The offer is only counted once it is out of sight.
          analytics.onboarding.where(
            (event) => event.$1 == OnboardingStep.newVaultPlace,
          ),
          [
            (OnboardingStep.newVaultPlace, OnboardingOutcome.seen),
            (OnboardingStep.newVaultPlace, OnboardingOutcome.later),
          ],
        );
      });

      testWidgets('at once after an own password', (tester) async {
        await create(tester, own: true);
        expect(page, findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(page, findsNothing);
        expect(
          analytics.onboarding.last,
          (OnboardingStep.newVaultPlace, OnboardingOutcome.back),
        );
      });

      testWidgets('but not without any storage', (tester) async {
        await create(tester, own: true, storages: {});
        expect(find.byType(MainAppScaffold), findsOneWidget);
        expect(page, findsNothing);
      });
    });

    testWidgets('no step is kept without statistics', (tester) async {
      await showWords(tester);
      expect(storedStep(), isNull);
    });

    testWidgets('the name is only asked for on request', (tester) async {
      await showWords(tester);
      await tapText(tester, loc.passphraseWritten);
      expect(find.text(loc.createVaultNamedDevice('Personal')), findsOneWidget);
      await tapText(tester, loc.createVaultChangeName);
      await tester.enterText(find.byType(EditableText).last, 'Family');
      await tester.enterText(
        find.byType(EditableText).first,
        words(tester).join(' '),
      );
      await tester.pumpAndSettle();
      await tapText(tester, loc.createVaultAction);
      expect(bloc.created.single.$1, 'Family');
    });

    testWidgets('an own password says what to do with it', (tester) async {
      await showCreate(tester);
      expect(
        find.textContaining(loc.ownPasswordPaperDetails, findRichText: true),
        findsOneWidget,
      );
      expect(find.text(loc.passwordStrengthHint), findsOneWidget);
      await tapText(tester, loc.ownPasswordSuggest);
      expect(find.byType(PassphraseCard), findsOneWidget);
    });

    testWidgets('a weak password says why', (tester) async {
      await showCreate(tester);
      await enter(tester, 'password');
      expect(find.textContaining(loc.vaultPasswordWords), findsOneWidget);
      await enter(tester, strong);
      expect(find.textContaining(loc.vaultPasswordWords), findsNothing);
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

    /// Creates the vault with the words which were drawn.
    Future<void> createWithWords(WidgetTester tester) async {
      await tapText(tester, loc.passphraseWritten);
      await type(tester, words(tester).join(' '));
      await tapText(tester, loc.createVaultAction);
      expect(bloc.created, hasLength(1));
    }

    for (final wanted in [true, false]) {
      testWidgets('an own password asks for quick unlock with a switch, '
          '${wanted ? 'on' : 'off'}', (tester) async {
        await showCreate(tester);
        await enter(tester, strong);
        if (!wanted) {
          await tapText(tester, quickUnlockTexts(loc).title);
        }
        await tapText(tester, loc.createVaultAction);
        expect(bloc.created, [('Personal', strong)]);
        expect(find.byType(QuickUnlockOffer), findsNothing);
        expect(find.byType(MainAppScaffold), findsOneWidget);
        expect(bloc.quickUnlock.stored?.keys, wanted ? [bloc.source] : null);
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));
    }

    testWidgets('offers quick unlock on top of the vault', (tester) async {
      await showWords(tester);
      await createWithWords(tester);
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
      await showWords(tester);
      bloc.quickUnlock.fails = true;
      await createWithWords(tester);
      await tester.tap(find.text(quickUnlockTexts(loc).title));
      await tester.pumpAndSettle();
      expect(find.byType(QuickUnlockOffer), findsOneWidget);

      await tapText(tester, loc.quickUnlockNotNow);
      expect(find.byType(QuickUnlockOffer), findsNothing);
      expect(bloc.quickUnlock.stored, isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('the keyboard reaches the offer', (tester) async {
      await showWords(tester);
      await createWithWords(tester);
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
      await showWords(tester);
      bloc.quickUnlock.supported = false;
      await createWithWords(tester);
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

    testWidgets('of a newer version leave the others alone', (tester) async {
      final newer = work.rebuild(
        (b) => b
          ..sourceType = OpenedFilesSourceType.CloudStorage
          ..sourcePath = json.encode({
            OpenedFile.SOURCE_CLOUD_STORAGE_ID: 'WebDavProvider:5d0c',
            OpenedFile.SOURCE_CLOUD_STORAGE_DATA: {
              'id': '/dav/Office/work.kdbx',
              'name': 'work.kdbx',
              'path': '/Office/work.kdbx',
            },
          }),
      );
      final appData = recentVaults([family, newer]);
      await show(
        tester,
        const SelectFileScreen(skipQuickUnlock: true),
        appData: appData,
      );
      final appDataBloc = bloc.appDataBloc as FakeAppDataBloc
        ..appData = appData;
      expect(tester.takeException(), isNull);
      expect(find.text('Family'), findsOneWidget);

      await tapText(tester, 'Work');
      expect(find.text(loc.unknownStorageTitle), findsOneWidget);
      expect(find.text(loc.unknownStorageText('Work')), findsOneWidget);
      // It is no error, so there is nothing to report.
      expect(find.text(loc.dialogReportErrorForum), findsNothing);
      await tapText(tester, 'OK');
      expect(find.byType(CredentialsScreen), findsNothing);

      await tester.tap(find.byTooltip(loc.recentVaultDetails('Work')));
      await tester.pumpAndSettle();
      await tapText(tester, loc.removerecentfile);
      expect(tester.takeException(), isNull);
      expect(appDataBloc.appData.previousFiles, [family]);
    });
  });

  for (final (name, home, next) in [
    ('first run', const OnboardingScreen(), null),
    ('places', const OpenVaultScreen(), null),
    ('the words', const CreateFile(), null),
    (
      'typing the words',
      const CreateFile(),
      (AppLocalizations loc) => loc.passphraseWritten,
    ),
    (
      'an own password',
      const CreateFile(),
      (AppLocalizations loc) => loc.passphraseOwn,
    ),
    ('recent vaults', const SelectFileScreen(skipQuickUnlock: true), null),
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
            statistics: true,
          );
          if (next != null) {
            await tapText(
              tester,
              next(AppLocalizations.of(tester.element(find.byWidget(home)))),
            );
          }
          expect(tester.takeException(), isNull);
        });
      }
    });
  }
}
