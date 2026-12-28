import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/master_password_change.dart';
import 'package:authpass/ui/widgets/pick_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
// The package only creates new files as KDBX 4.
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_header.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../util/kdbx3_fixture.dart';
import '../../util/kdbx4_upgrade_util.dart';

/// Stores the hashes, like the real one.
class _QuickUnlock extends Fake implements QuickUnlockStorage {
  Map<String, Uint8List>? stored;

  @override
  Future<bool> supportsBiometricKeyStore() async => true;

  @override
  Future<void> updateQuickUnlockFile(
    Map<FileSource, Credentials> fileCredentials,
  ) async => stored = {
    for (final MapEntry(:key, :value) in fileCredentials.entries) ...{
      key.uuid: value.getHash(),
    },
  };
}

void main() {
  final loc = AppLocalizationsEn();
  const newPassword = 'new synthetic password';
  // The one of [kdbx3FixtureCredentials].
  final keyFile = utf8.encode('synthetic key file');

  Credentials changed({Uint8List? keyFile}) => Credentials.composite(
    ProtectedValue.fromString(newPassword),
    keyFile,
  );

  late Uint8List withKeyFile;
  late Uint8List withoutKeyFile;
  final passwordOnly = Credentials(ProtectedValue.fromString('synthetic'));

  setUpAll(() async {
    withKeyFile = await createKdbx3Fixture();
    withoutKeyFile = await KdbxFormat()
        .create(passwordOnly, 'Synthetic', header: KdbxHeader.createV3())
        .save();
  });

  late UpgradeHarness harness;
  late _QuickUnlock quickUnlock;
  var pickerOpened = 0;

  FakeAppDataBloc appData() => harness.bloc.appDataBloc as FakeAppDataBloc;

  /// Opens the database and submits a new master password.
  Future<void> submit(
    WidgetTester tester,
    Uint8List bytes,
    Credentials credentials, {
    PickedFile? picked,
    void Function(VaultSetupBuilder b)? setup,
  }) async {
    pickerOpened = 0;
    await tester.runAsync(() async {
      quickUnlock = _QuickUnlock();
      harness = await UpgradeHarness.create(
        UpgradeFileSource(bytes),
        quickUnlock: quickUnlock,
      );
      await harness.bloc
          .openFile(harness.source, credentials, addToQuickUnlock: true)
          .last;
    });
    if (setup != null) {
      appData().appData = AppData(
        (b) => b.previousFiles.add(
          OpenedFile((b) {
            b
              ..uuid = harness.source.uuid
              ..sourceType = OpenedFilesSourceType.Local
              ..sourcePath = '/vault.kdbx'
              ..name = 'Vault'
              ..setup.createdAt = DateTime.utc(2026);
            setup(b.setup);
          }),
        ),
      );
    }
    await tester.pumpWidget(
      Provider<KdbxBloc>.value(
        value: harness.bloc,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MasterPasswordChangeForm(
              fileSource: harness.source,
              file: harness.file,
              pickFile: (_) async {
                pickerOpened++;
                return picked;
              },
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField).last, newPassword);
    await tester.tap(find.text(loc.changeMasterPasswordFormSubmit));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> waitForMessage(WidgetTester tester, String message) async {
    for (var i = 0; i < 500 && find.text(message).evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.text(message), findsOneWidget);
  }

  Future<void> answer(WidgetTester tester, String button) async {
    expect(find.text(loc.changeMasterPasswordKeyFileTitle), findsOneWidget);
    await tester.tap(find.text(button));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  /// Quick unlock and [credentials] open what was stored, [others] do not.
  Future<void> expectStored(
    WidgetTester tester,
    Credentials credentials, {
    required List<Credentials> others,
  }) => tester.runAsync(() async {
    final stored = harness.source.written.single;
    (await KdbxFormat().read(stored, credentials)).dispose();
    for (final other in others) {
      await expectLater(
        KdbxFormat().read(stored, other),
        throwsA(isA<KdbxInvalidKeyException>()),
      );
    }
    final hash = quickUnlock.stored![harness.source.uuid]!;
    final reopened = await UpgradeHarness.create(UpgradeFileSource(stored));
    await reopened.bloc.openFile(reopened.source, HashCredentials(hash)).last;
    expect(reopened.file.body.rootGroup.name.get(), 'Synthetic');
  });

  void expectNothingChanged(Credentials credentials) {
    expect(harness.source.written, isEmpty);
    expect(harness.file.credentials.getHash(), credentials.getHash());
    expect(
      quickUnlock.stored![harness.source.uuid],
      credentials.getHash(),
    );
    // The form can be submitted again.
    expect(find.text(loc.changeMasterPasswordFormSubmit), findsOneWidget);
  }

  testWidgets('keeps the key file', (tester) async {
    await submit(tester, withKeyFile, kdbx3FixtureCredentials());
    await waitForMessage(tester, loc.changeMasterPasswordSuccess);
    await expectStored(
      tester,
      changed(keyFile: keyFile),
      others: [changed(), kdbx3FixtureCredentials()],
    );
    expect(pickerOpened, 0);
  });

  testWidgets('adds a password to a key file alone', (tester) async {
    final keyFileOnly = Credentials.composite(null, keyFile);
    final bytes = await tester.runAsync(
      () => KdbxFormat()
          .create(keyFileOnly, 'Synthetic', header: KdbxHeader.createV3())
          .save(),
    );
    await submit(tester, bytes!, keyFileOnly);
    await waitForMessage(tester, loc.changeMasterPasswordSuccess);
    await expectStored(
      tester,
      changed(keyFile: keyFile),
      others: [changed(), keyFileOnly],
    );
  });

  testWidgets('works without a key file', (tester) async {
    await submit(tester, withoutKeyFile, passwordOnly);
    await waitForMessage(tester, loc.changeMasterPasswordSuccess);
    await expectStored(tester, changed(), others: [passwordOnly]);
    expect(pickerOpened, 0);
  });

  testWidgets('says that the paper and copies have the old one', (
    tester,
  ) async {
    await submit(
      tester,
      withoutKeyFile,
      passwordOnly,
      setup: (b) => b
        ..paperAt = DateTime.utc(2026)
        ..practised = 4
        ..done.add('paper'),
    );
    await waitForMessage(tester, loc.oldPasswordTitle);
    expect(find.textContaining(loc.oldPasswordPaper), findsOneWidget);
    expect(find.textContaining(loc.oldPasswordCopies), findsOneWidget);
    // So a new sheet is suggested.
    final setup = appData().appData.previousFiles.single.setup!;
    expect(setup.paperAt, isNull);
    // And the new one has to be learned.
    expect(setup.practised, 0);
    expect(setup.practiseOff, isNull);
    expect(setup.practiseAt!.isAfter(DateTime.now()), isTrue);
  });

  testWidgets('says that a copy has the old one', (tester) async {
    await submit(
      tester,
      withoutKeyFile,
      passwordOnly,
      setup: (b) => b.copySavedAt = DateTime.utc(2026),
    );
    await waitForMessage(tester, loc.oldPasswordTitle);
    expect(find.text(loc.oldPasswordCopies), findsOneWidget);
  });

  group('after quick unlock', () {
    Credentials hashOf(Credentials credentials) =>
        HashCredentials(credentials.getHash());

    testWidgets('the key file can be chosen again', (tester) async {
      await submit(
        tester,
        withKeyFile,
        hashOf(kdbx3FixtureCredentials()),
        picked: (name: 'secret.keyx', bytes: keyFile),
        setup: (_) {},
      );
      expect(harness.source.written, isEmpty);
      await answer(tester, loc.changeMasterPasswordChooseKeyFile);
      await waitForMessage(
        tester,
        loc.changeMasterPasswordSuccessKeyFile('secret.keyx'),
      );
      // The password alone can't be checked after Quick Unlock.
      expect(
        appData().appData.previousFiles.single.setup!.practiseOff,
        isTrue,
      );
      await expectStored(
        tester,
        changed(keyFile: keyFile),
        others: [changed(), kdbx3FixtureCredentials()],
      );
    });

    testWidgets('it works without a key file', (tester) async {
      await submit(tester, withoutKeyFile, hashOf(passwordOnly));
      await answer(tester, loc.changeMasterPasswordNoKeyFile);
      await waitForMessage(tester, loc.changeMasterPasswordSuccess);
      await expectStored(tester, changed(), others: [passwordOnly]);
      expect(pickerOpened, 0);
    });

    testWidgets('it can be canceled', (tester) async {
      await submit(tester, withKeyFile, hashOf(kdbx3FixtureCredentials()));
      await answer(tester, 'Cancel');
      expectNothingChanged(kdbx3FixtureCredentials());
      expect(pickerOpened, 0);
    });

    testWidgets('no chosen file changes nothing', (tester) async {
      await submit(tester, withKeyFile, hashOf(kdbx3FixtureCredentials()));
      await answer(tester, loc.changeMasterPasswordChooseKeyFile);
      expect(pickerOpened, 1);
      expectNothingChanged(kdbx3FixtureCredentials());
    });
  });
}
