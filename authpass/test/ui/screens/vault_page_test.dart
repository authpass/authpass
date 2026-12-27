import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/master_password_rating.dart';
import 'package:authpass/bloc/kdbx/vault_protection.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/entry_view.dart';
import 'package:authpass/ui/screens/locked_screen.dart';
import 'package:authpass/ui/screens/manage_file.dart';
import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/ui/screens/settings/vault_settings.dart';
import 'package:authpass/ui/screens/vault/vault_passwords.dart';
import 'package:authpass/ui/widgets/primary_button.dart';
import 'package:authpass/utils/password_strength.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/fast_argon2.dart';
import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

class _NoQuickUnlock extends UntouchedQuickUnlock {
  @override
  Future<Map<FileSource, Credentials>> loadQuickUnlockFile(
    AppDataBloc appDataBloc,
  ) async => {};
}

void main() {
  final loc = AppLocalizationsEn();
  const masterPassword = 'uncle velvet anchor pickle';

  final format = KdbxFormat(FastArgon2());

  KdbxFile createFile({KeyFileCredentials? keyFile}) => format.create(
    KeyFileComposite(
      password: PasswordCredentials(ProtectedValue.fromString(masterPassword)),
      keyFile: keyFile,
    ),
    'Vault',
  );

  KdbxEntry add(
    KdbxFile file,
    String title,
    String password, {
    KdbxGroup? group,
  }) {
    final parent = group ?? file.body.rootGroup;
    final entry = KdbxEntry.create(file, parent)
      ..setString(KdbxKeyCommon.TITLE, PlainValue(title))
      ..setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromString(password),
      );
    parent.addEntry(entry);
    return entry;
  }

  /// Two shared passwords, one of them easy to guess, and what doesn't count.
  void fill(KdbxFile file) {
    add(file, 'Shop', 'k7Gq2vXw9TzR');
    add(file, 'Älteres', 'k7Gq2vXw9TzR');
    add(file, 'Bank', 'k7Gq2vXw9TzR');
    add(file, 'Router', 'password');
    add(file, 'Printer', 'password');
    add(file, 'Good', 'Zu4!pQ9x7LmV');
    add(file, 'Card', '1234');
    add(file, 'Other card', '1234');
    add(file, 'Nothing', '');
    add(file, 'Reference', '{REF:P@I:0123456789ABCDEF0123456789ABCDEF}');
    add(file, 'Same reference', '{REF:P@I:0123456789ABCDEF0123456789ABCDEF}');
    file.deleteEntry(add(file, 'Deleted', 'Zu4!pQ9x7LmV'));
  }

  List<String?> labels(List<KdbxEntry> entries) =>
      entries.map((entry) => entry.label).toList();

  group('a password', () {
    for (final (password, strength, weaknesses) in [
      (
        'Summer2024',
        PasswordStrength.weak,
        {PasswordWeakness.commonWords, PasswordWeakness.dates},
      ),
      ('Tr0ub4dor&3', PasswordStrength.fair, isEmpty),
      ('k7Gq2vXw9TzR', PasswordStrength.good, isEmpty),
      ('k7Gq2vXw9TzRm4Ls', PasswordStrength.strong, isEmpty),
      ('x' * 5000, PasswordStrength.weak, {PasswordWeakness.repeats}),
    ]) {
      final length = password.length;
      test('of $length characters is ${strength.name}', () {
        final rating = PasswordRating.of(password)!;
        expect(rating.strength, strength);
        expect(rating.length, length);
        expect(rating.weaknesses, weaknesses);
      });
    }

    test('has no rating if there is none', () {
      expect(PasswordRating.of(''), isNull);
    });
  });

  group('the master password', () {
    test('is rated until it changes', () async {
      final file = createFile();
      expect(MasterPasswordRating.of(file), isNull);
      await MasterPasswordRating.rate(file, masterPassword);
      expect(MasterPasswordRating.of(file)?.length, masterPassword.length);
      file.credentials = Credentials(ProtectedValue.fromString('other'));
      expect(MasterPasswordRating.of(file), isNull);
    });

    test('is compared together with the key file', () {
      final file = createFile(keyFile: KeyFileCredentials.random());
      expect(MasterPasswordRating.matches(file, masterPassword), isTrue);
      expect(MasterPasswordRating.matches(file, 'other'), isFalse);
      // After Quick Unlock, nobody knows the key file.
      file.credentials = HashCredentials(file.credentials.getHash());
      expect(MasterPasswordRating.matches(file, masterPassword), isFalse);
    });

    test('is known after Quick Unlock only once somebody types it', () {
      final file = createFile();
      file.credentials = HashCredentials(file.credentials.getHash());
      expect(MasterPasswordRating.isWithoutPassword(file), isFalse);
      expect(MasterPasswordRating.matches(file, masterPassword), isTrue);
    });
  });

  group('the passwords inside', () {
    test('are found if they are shared or easy to guess', () async {
      final file = createFile();
      fill(file);
      await VaultPasswords.prepare(file, isCanceled: () => false);
      final passwords = VaultPasswords.of(file);
      expect(passwords.shared.map(labels), [
        ['Älteres', 'Bank', 'Shop'],
        ['Printer', 'Router'],
      ]);
      expect(passwords.sharedCount, 5);
      expect(labels(passwords.easy), ['Printer', 'Router']);
    });

    test('are not looked at in one go', () async {
      final file = createFile();
      for (var number = 0; number < 1000; number++) {
        add(file, 'Entry $number', 'admin$number and some more words');
      }
      expect(VaultPasswords.ifFast(file), isNull);
      await VaultPasswords.prepare(file, isCanceled: () => false);
      // Loading the vault again replaces the values, but not the passwords.
      for (final entry in file.body.rootGroup.getAllEntries()) {
        entry.setString(
          KdbxKeyCommon.PASSWORD,
          ProtectedValue.fromString(
            entry.getString(KdbxKeyCommon.PASSWORD)!.getText()!,
          ),
        );
      }
      expect(VaultPasswords.ifFast(file)?.shared, isEmpty);
    });

    test('are looked at again after a change', () {
      final file = createFile();
      final entry = add(file, 'Router', 'password');
      expect(VaultPasswords.of(file).easy, [entry]);
      entry.setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromString('Zu4!pQ9x7LmV'),
      );
      expect(VaultPasswords.of(file).easy, isEmpty);
    });

    test('are counted without what was deleted', () {
      final file = createFile();
      fill(file);
      final work = file.createGroup(
        parent: file.body.rootGroup,
        name: 'Work',
      );
      add(file, 'Mail', 'Xo3?bR8w5NkT', group: work).setString(
        KdbxKey('otp'),
        ProtectedValue.fromString('otpauth://totp/Mail?secret=MZXW6YTB'),
      );
      final contents = VaultContents.of(file);
      expect(contents.entries, 12);
      expect(contents.groups, 1);
      expect(contents.codes, 1);
      expect(contents.deleted, 1);
    });
  });

  group('the page', () {
    const phone = Size(390, 844);
    const computer = Size(1280, 800);

    Future<UpgradeHarness> show(
      WidgetTester tester, {
      Size size = phone,
      double textScale = 1,
      void Function(KdbxFile file)? change,
      bool typed = false,
      bool readOnly = false,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final harness = (await tester.runAsync(() async {
        final file = createFile();
        (change ?? fill)(file);
        final harness = await UpgradeHarness.create(
          UpgradeFileSource(await file.save())..readOnly = readOnly,
          format: format,
          quickUnlock: _NoQuickUnlock(),
        );
        final KdbxBloc(:openFile, :openFileWithPassword) = harness.bloc;
        if (typed) {
          await openFileWithPassword(
            harness.source,
            password: masterPassword,
          ).last;
          // Another isolate rates it.
          while (MasterPasswordRating.of(harness.file) == null) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        } else {
          await openFile(harness.source, file.credentials).last;
        }
        return harness;
      }))!;
      await pumpMainApp(
        tester,
        harness.bloc,
        textScaler: TextScaler.linear(textScale),
      );
      AppNavigation.current!.showVault(harness.source);
      await tester.pumpAndSettle();
      return harness;
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    for (final (name, size) in [('phone', phone), ('computer', computer)]) {
      testWidgets('leads on a $name to the entries and back', (tester) async {
        await show(tester, size: size);
        expect(find.text(loc.vaultProtectedTitle), findsOneWidget);
        expect(find.text(loc.vaultSharedCount(2, 5)), findsOneWidget);
        expect(find.text(loc.vaultEasyExample(2, 'Printer')), findsOneWidget);

        await tap(tester, find.text(loc.vaultShared));
        expect(find.text(loc.vaultSharedGroup(3)), findsOneWidget);
        expect(find.text(loc.vaultSharedGroup(2)), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text(loc.vaultProtectedTitle), findsOneWidget);

        await tap(tester, find.text(loc.vaultEasy));
        await tap(tester, find.widgetWithText(ListTile, 'Router'));
        expect(find.byType(ManageFileScreen), findsNothing);
        expect(find.byType(EntryView), findsOneWidget);
        expect(AppNavigation.current!.section, AppSection.entries);
        // The rest of them is still there for later.
        expect(AppNavigation.current!.vaultPage, VaultPage.easy);
      });
    }

    testWidgets('goes back to where somebody was', (tester) async {
      await show(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ManageFileScreen), findsNothing);
      expect(AppNavigation.current!.section, AppSection.entries);

      AppNavigation.current!.showSettingsPage(SettingsPage.vaults);
      AppNavigation.current!.showSection(AppSection.settings);
      await tester.pumpAndSettle();
      await tap(
        tester,
        find
            .descendant(
              of: find.byType(VaultSettings),
              matching: find.byType(ListTile),
            )
            .first,
      );
      expect(find.byType(ManageFileScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(VaultSettings), findsOneWidget);
    });

    testWidgets('rates the right master password only', (tester) async {
      await show(
        tester,
        change: (file) {
          add(file, 'Good', 'Zu4!pQ9x7LmV');
          VaultProtection.light.applyTo(file);
        },
      );
      expect(find.text(loc.vaultStatusUnknown), findsOneWidget);
      await tap(tester, find.text(loc.vaultCheckPassword));
      await tester.enterText(find.byType(EditableText).last, 'password');
      await tap(tester, find.text(loc.vaultCheckAction));
      expect(find.text(loc.vaultCheckWrong), findsOneWidget);
      expect(find.text(loc.passwordStrengthWeak), findsNothing);

      await tester.enterText(find.byType(EditableText).last, masterPassword);
      await tester.pump();
      expect(find.text(loc.vaultCheckWrong), findsNothing);
      await tester.tap(find.text(loc.vaultCheckAction));
      // Another isolate rates it.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 1)),
      );
      await tester.pumpAndSettle();
      expect(find.text(loc.passwordStrengthStrong), findsOneWidget);
      await tap(
        tester,
        find.text(const DefaultMaterialLocalizations().closeButtonLabel),
      );
      expect(find.text(loc.vaultFineTitle), findsOneWidget);
      expect(find.text(loc.vaultStatusUnknown), findsNothing);
    });

    testWidgets('says what is next once the password is known', (tester) async {
      await show(tester, typed: true);
      expect(find.text(loc.vaultBetterTitle(3)), findsOneWidget);
      expect(find.text(loc.vaultProtectionAction), findsOneWidget);
      expect(find.text(loc.vaultSharedShow), findsOneWidget);
      expect(find.text(loc.vaultCheckPassword), findsNothing);
    });

    group('about guessing', () {
      final use = find.widgetWithText(
        PrimaryButton,
        loc.vaultProtectionUse(loc.vaultProtectionStandard),
      );

      /// Saving is a task which needs real time.
      Future<void> tapAndSave(WidgetTester tester, Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        for (var step = 0; step < 5; step++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      Future<UpgradeHarness> showProtection(
        WidgetTester tester, {
        Size size = phone,
        double textScale = 1,
        void Function(KdbxFile file)? change,
        bool readOnly = false,
      }) async {
        final harness = await show(
          tester,
          size: size,
          textScale: textScale,
          change: change,
          readOnly: readOnly,
        );
        await tap(tester, find.text(loc.vaultProtection));
        return harness;
      }

      Future<VaultProtection?> stored(
        WidgetTester tester,
        UpgradeHarness harness,
      ) async {
        final file = await tester.runAsync(
          () => format.read(harness.source.stored, harness.file.credentials),
        );
        return VaultProtection.of(file!);
      }

      testWidgets('leads to a stronger setting and back', (tester) async {
        final harness = await showProtection(tester);
        final before = VaultProtection.of(harness.file);
        expect(find.text(loc.vaultProtectionNow), findsOneWidget);
        expect(find.text(loc.vaultProtectionValues('1 MiB', 2)), findsOne);
        expect(find.text(loc.vaultProtectionWork('19')), findsOneWidget);
        expect(find.text(loc.vaultProtectionWork('96')), findsOneWidget);
        expect(find.text(loc.vaultProtectionFast('0.1')), findsNWidgets(3));
        expect(find.text(loc.vaultProtectionBack), findsNothing);

        await tapAndSave(tester, use);
        expect(await stored(tester, harness), VaultProtection.standard);
        expect(find.text(loc.vaultProtectionNow), findsNothing);
        expect(find.text(loc.vaultProtectionInUse), findsNWidgets(2));
        expect(find.text(loc.vaultProtectionRecommended), findsNothing);
        expect(find.text(loc.vaultProtectionSaved), findsOneWidget);
        expect(find.text(loc.vaultProtectionLess), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text(loc.vaultProtectionGood), findsOneWidget);
        expect(find.text(loc.vaultProtectionAction), findsNothing);

        await tap(tester, find.text(loc.vaultProtection));
        await tapAndSave(tester, find.text(loc.vaultProtectionBack));
        expect(await stored(tester, harness), before);
        expect(use, findsOneWidget);
      });

      testWidgets('keeps the setting if it was not saved', (tester) async {
        final harness = await showProtection(tester);
        harness.source.failWrite = true;
        await tapAndSave(tester, use);
        expect(find.text(loc.errorWhileSavingTitle), findsOneWidget);
        await tester.tap(find.byType(TextButton).last);
        await tester.pumpAndSettle();
        expect(find.text(loc.vaultProtectionNow), findsOneWidget);
        expect(find.text(loc.vaultProtectionSaved), findsNothing);
        expect(find.text(loc.vaultProtectionBack), findsNothing);
        expect(use, findsOneWidget);
      });

      testWidgets('never suggests less than there is', (tester) async {
        const strong = VaultProtection(
          memory: 128 * VaultProtection.mebibyte,
          rounds: 10,
          threads: 3,
        );
        await showProtection(tester, change: strong.applyTo);
        expect(find.text(loc.vaultProtectionRecommended), findsNothing);
        expect(find.text(loc.vaultProtectionLess), findsNWidgets(2));
        final button = tester.widget<PrimaryButton>(find.byType(PrimaryButton));
        expect(button.onPressed, isNull);
      });

      testWidgets('recommends more memory instead of many rounds', (
        tester,
      ) async {
        const rounds = VaultProtection(
          memory: VaultProtection.mebibyte,
          rounds: 500,
        );
        await showProtection(tester, change: rounds.applyTo);
        expect(find.text(loc.vaultProtectionRecommended), findsOneWidget);
        expect(find.text(loc.vaultProtectionMoreMemory), findsNWidgets(2));
        expect(find.text(loc.vaultProtectionLess), findsNothing);
        expect(tester.widget<PrimaryButton>(use).onPressed, isNotNull);
      });

      testWidgets('takes own values', (tester) async {
        final harness = await showProtection(tester);
        await tap(tester, find.text(loc.vaultProtectionOwn));
        await tap(tester, find.text(loc.vaultFormatMemory));
        await tap(tester, find.text('128 MiB').last);
        expect(find.text(loc.vaultProtectionMemoryWarning), findsOneWidget);
        await tap(tester, find.text(loc.vaultFormatRounds));
        await tap(tester, find.text('4').last);
        await tapAndSave(tester, find.text(loc.vaultProtectionUseValues));
        expect(
          await stored(tester, harness),
          const VaultProtection(
            memory: 128 * VaultProtection.mebibyte,
            rounds: 4,
          ),
        );
      });

      testWidgets('changes nothing which cannot be saved', (tester) async {
        await showProtection(tester, readOnly: true);
        expect(find.text(loc.databaseDoesNotSupportSaving), findsOneWidget);
        expect(find.byType(PrimaryButton), findsNothing);
        await tap(tester, find.text(loc.vaultProtectionLight));
        expect(tester.takeException(), isNull);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        // There is nothing to do about it here.
        expect(find.text(loc.vaultProtectionAction), findsNothing);
      });

      testWidgets('offers the upgrade for KDBX 3 first', (tester) async {
        final harness = (await tester.runAsync(
          () async => UpgradeHarness.open(await createKdbx3Fixture()),
        ))!;
        await pumpMainApp(tester, harness.bloc);
        AppNavigation.current!.showVault(harness.source);
        AppNavigation.current!.showVaultPage(VaultPage.protection);
        await tester.pumpAndSettle();
        expect(find.text(loc.vaultProtectionUpgrade), findsOneWidget);
        expect(find.text(loc.vaultProtectionStandard), findsNothing);
        expect(find.byType(PrimaryButton), findsOneWidget);
      });

      for (final (name, size) in [('phone', phone), ('computer', computer)]) {
        testWidgets('has room for large text on a $name', (tester) async {
          await showProtection(tester, size: size, textScale: 2.5);
          await tap(tester, find.text(loc.vaultProtectionOwn));
          expect(tester.takeException(), isNull);
          expect(find.text(loc.vaultFormatThreads), findsOneWidget);
        });
      }
    });

    testWidgets('changes the name', (tester) async {
      final harness = await show(tester);
      await tap(tester, find.text(loc.vaultNameAndColor));
      await tester.enterText(find.byType(EditableText).last, 'Family');
      await tester.pump();
      final save = find.text(
        const DefaultMaterialLocalizations().saveButtonLabel,
      );
      await tester.runAsync(() async {
        await tester.tap(save);
        await tester.pump();
        await Future<void>.delayed(const Duration(seconds: 1));
      });
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 2)),
      );
      await tester.pumpAndSettle();
      final vault = harness.bloc.openedFiles.values.single;
      expect(vault.kdbxFile.body.meta.databaseName.get(), 'Family');
      expect(find.byType(ManageFileScreen), findsOneWidget);
    });

    testWidgets('leads to the lock screen after the last vault', (
      tester,
    ) async {
      await show(tester);
      await tester.ensureVisible(find.text(loc.closeAndLockFile));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text(loc.closeAndLockFile));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      // The lock screen goes on to it, because there is no Quick Unlock.
      await tester.pump();
      await tester.pump();
      expect(find.byType(LockedScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    for (final standalone in [false, true]) {
      testWidgets('stays when its vault moves '
          '${standalone ? 'without' : 'with'} navigation', (tester) async {
        final harness = await show(tester);
        if (standalone) {
          await pumpMainApp(
            tester,
            harness.bloc,
            home: const PreferencesScreen(initialPage: SettingsPage.vaults),
          );
          await tap(tester, find.byType(ListTile).first);
        }
        expect(find.byType(ManageFileScreen), findsOneWidget);
        // Nobody tells the settings about it: before AuthPass gets to that,
        // it can wait for Quick Unlock.
        final moved = UpgradeFileSource(
          harness.source.stored,
          uuid: 'elsewhere',
        );
        await tester.runAsync(
          () => harness.bloc.saveAs(harness.opened, moved),
        );
        expect(harness.bloc.openedFiles.values.single.fileSource, moved);
        await tester.pumpAndSettle();
        expect(find.byType(ManageFileScreen), findsOneWidget);
        await tap(tester, find.text(loc.vaultEasy));
        expect(find.widgetWithText(ListTile, 'Router'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('checks many passwords in small steps', (tester) async {
      await show(
        tester,
        change: (file) {
          for (var number = 0; number < 400; number++) {
            add(file, 'Entry $number', 'admin$number and some more words');
          }
        },
      );
      AppNavigation.current!.showVaultPage(VaultPage.shared);
      await tester.pumpAndSettle();
      expect(find.text(loc.vaultSharedNone), findsOneWidget);
    });

    testWidgets('goes away with its vault', (tester) async {
      final harness = await show(tester);
      await tester.runAsync(
        () => harness.bloc.close(
          harness.bloc.openedFiles.values.single.kdbxFile,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ManageFileScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('has room for large text', (tester) async {
      await show(tester, size: const Size(320, 700), textScale: 2.5);
      expect(tester.takeException(), isNull);
      for (final page in VaultPage.values) {
        AppNavigation.current!.showVaultPage(page);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  });
}
