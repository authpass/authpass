import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/import/csv_table.dart';
import 'package:authpass/import/import_into_vault.dart';
import 'package:authpass/import/password_export.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/screens/import_passwords_screen.dart';
import 'package:authpass/ui/widgets/passphrase_card.dart';
import 'package:authpass/ui/widgets/password_input_field.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';

import '../util/kdbx3_fixture.dart';
import '../util/kdbx4_upgrade_util.dart';
import '../util/lock_util.dart';
import '../util/main_app_util.dart';
import '../util/setup_util.dart';

const _pathChannel = MethodChannel('plugins.flutter.io/path_provider');

const _export =
    'name,url,username,password,note\n'
    'Example,https://a.example,ann,secret-0042,private note\n'
    'Second,https://b.example,bob,secret-two,\n';

/// Chooses [bytes], or cancels without any.
class _Picker extends FileSelectorPlatform with MockPlatformInterfaceMixin {
  List<int>? bytes;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => switch (bytes) {
    final bytes? => XFile.fromData(
      Uint8List.fromList(bytes),
      path: '/synthetic/export.csv',
    ),
    null => null,
  };
}

/// Only fills the new file, and never opens it.
class _Bloc extends Fake implements KdbxBloc {
  @override
  final quickUnlockStorage = RecordingQuickUnlock();

  @override
  final appDataBloc = FakeAppDataBloc();

  KdbxFile? created;

  /// Creating a file waits for it.
  Future<void>? gate;

  @override
  Future<bool> enableQuickUnlock(FileSource source) async => true;

  @override
  Future<FileSource> createFile({
    required String password,
    required String databaseName,
    bool openAfterCreate = false,
    CloudStorageSaveTarget? target,
    void Function(KdbxFile file)? fill,
  }) async {
    final file = KdbxFormat().create(
      Credentials(ProtectedValue.fromString(password)),
      databaseName,
    );
    await gate;
    fill?.call(file);
    created = file;
    return UpgradeFileSource(Uint8List(0));
  }
}

void main() {
  final loc = AppLocalizationsEn();
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(io.Directory, KdbxBloc)> setUpStorage() async {
    final tempDir = io.Directory.systemTemp.createTempSync('import_passwords');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(_pathChannel, (_) async => tempDir.path);
    addTearDown(() {
      messenger.setMockMethodCallHandler(_pathChannel, null);
      tempDir.deleteSync(recursive: true);
    });
    final harness = await UpgradeHarness.create(
      UpgradeFileSource(await createKdbx3Fixture()),
    );
    addTearDown(harness.bloc.dispose);
    return (tempDir, harness.bloc);
  }

  test('nothing is stored if the import fails', () async {
    final (tempDir, bloc) = await setUpStorage();
    await expectLater(
      bloc.createFile(
        password: 'synthetic',
        databaseName: 'Imported',
        fill: (file) => throw StateError('synthetic'),
      ),
      throwsStateError,
    );
    expect(
      tempDir
          .listSync(recursive: true)
          .where((file) => file.path.contains('Imported')),
      isEmpty,
    );
  });

  test('a new vault is stored with everything in it', () async {
    final (tempDir, bloc) = await setUpStorage();
    final export = PasswordExport.of(CsvTable.parse(_export));

    await bloc.createFile(
      password: 'synthetic',
      databaseName: 'Imported',
      fill: (file) => importIntoVault(export, file),
    );

    final stored = tempDir
        .listSync(recursive: true)
        .whereType<io.File>()
        .singleWhere((file) => file.path.endsWith('Imported.kdbx'));
    final file = await KdbxFormat().read(
      stored.readAsBytesSync(),
      Credentials(ProtectedValue.fromString('synthetic')),
    );
    expect(
      file.body.rootGroup.getAllEntries().map(
        (entry) => entry.getString(KdbxKeyCommon.PASSWORD)!.getText(),
      ),
      ['secret-0042', 'secret-two'],
    );
  });

  test('nobody has to add a first login after an import', () async {
    final (_, bloc) = await setUpStorage();
    final export = PasswordExport.of(CsvTable.parse(_export));
    final source = await bloc.createFile(
      password: 'synthetic',
      databaseName: 'Imported',
      openAfterCreate: true,
      fill: (file) => importIntoVault(export, file),
    );
    final now = DateTime.utc(2026, 12, 27);
    final progress = SetupProgress.of(
      bloc.fileForFileSource(source)!,
      AppData(
        (b) => b.previousFiles.add(
          OpenedFile.fromFileSource(
            source,
            'Imported',
            (b) => b.setup.createdAt = now,
          ),
        ),
      ),
      autofillOn: null,
    )!;
    expect(progress.next(now), SetupTask.place);
  });

  group('screen', () {
    late _Picker picker;
    late _Bloc bloc;
    late AndroidCredentialLock lock;

    Future<void> show(WidgetTester tester, {Size? size}) async {
      final previous = FileSelectorPlatform.instance;
      FileSelectorPlatform.instance = picker = _Picker()
        ..bytes = utf8.encode(_export);
      addTearDown(() => FileSelectorPlatform.instance = previous);
      if (size != null) {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
      }
      bloc = _Bloc();
      lock = AndroidCredentialLock();
      addTearDown(lock.dispose);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<KdbxBloc>.value(value: bloc),
            Provider<Analytics>.value(value: FakeAnalytics()),
            Provider<AppDataBloc>.value(value: bloc.appDataBloc),
            Provider<AppData>.value(value: AppData()),
            ListenableProvider<AndroidCredentialLock?>.value(value: lock),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => importIntoNewVault(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    /// With an own password instead of the words.
    Future<void> create(WidgetTester tester) async {
      await tap(tester, loc.passphraseOwn);
      expect(
        find.text(loc.importPasswordsPending(2, 'export.csv')),
        findsOneWidget,
      );
      const password = 'correct horse battery staple';
      for (final field in [0, 1]) {
        await tester.enterText(
          find.byType(PasswordInputField).at(field),
          password,
        );
      }
      // What the page says about the password moves the button.
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(SetupButton));
      await tester.pump();
      await tester.tap(find.byType(SetupButton));
    }

    testWidgets('imports a file into a new vault', (tester) async {
      await show(tester);
      expect(find.text(loc.importPasswordsUnencrypted), findsOneWidget);
      await tap(tester, loc.importPasswordsChoose);

      expect(find.text(loc.importPasswordsFound(2)), findsOneWidget);
      expect(find.text('Chrome'), findsOneWidget);
      expect(find.text('Example'), findsOneWidget);
      expect(find.text('ann'), findsOneWidget);
      expect(find.textContaining('secret'), findsNothing);
      expect(find.textContaining('private'), findsNothing);
      await tap(tester, loc.importPasswordsContinue);

      expect(
        find.text(loc.importPasswordsPending(2, 'export.csv')),
        findsOneWidget,
      );
      await create(tester);
      // The progress indicator behind the dialog never settles.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text(loc.importPasswordsDoneTitle), findsOneWidget);
      expect(
        find.text(loc.importPasswordsDoneBody(2, 'export.csv')),
        findsOneWidget,
      );
      expect(bloc.created!.body.rootGroup.getAllEntries(), hasLength(2));
    });

    testWidgets('imports into a vault with words as the password', (
      tester,
    ) async {
      await show(tester);
      await tap(tester, loc.importPasswordsChoose);
      await tap(tester, loc.importPasswordsContinue);
      final passphrase = tester
          .widget<PassphraseCard>(find.byType(PassphraseCard))
          .passphrase;
      await tap(tester, loc.passphraseWritten);
      expect(
        find.text(loc.importPasswordsPending(2, 'export.csv')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('typeWords')),
        passphrase.password,
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text(loc.importPasswordsDoneTitle), findsOneWidget);
      expect(bloc.created!.body.rootGroup.getAllEntries(), hasLength(2));
    });

    testWidgets('a lock while typing the words drops the file', (tester) async {
      await show(tester);
      await tap(tester, loc.importPasswordsChoose);
      await tap(tester, loc.importPasswordsContinue);
      await tap(tester, loc.passphraseWritten);
      lock.reset(forFilePicker: false, hasVault: true);
      await tester.pumpAndSettle();
      expect(find.text(loc.importPasswordsDropped), findsOneWidget);

      await tap(tester, loc.importPasswordsAction);
      await tap(tester, loc.importPasswordsChoose);
      await tap(tester, loc.importPasswordsContinue);
      expect(find.byKey(const ValueKey('typeWords')), findsOneWidget);
      expect(
        find.text(loc.importPasswordsPending(2, 'export.csv')),
        findsOneWidget,
      );
    });

    testWidgets('explains why a file cannot be imported', (tester) async {
      await show(tester);
      final messages = <String>[];
      final subscription = Logger.root.onRecord.listen(
        (record) => messages.add('${record.message} ${record.error}'),
      );
      addTearDown(subscription.cancel);
      for (final (bytes, error) in [
        (
          latin1.encode('name,password\nCafé,secret'),
          loc.importPasswordsErrorNotText,
        ),
        (utf8.encode('name,password\n'), loc.importPasswordsErrorEmpty),
        (
          utf8.encode('name,password\nA,sec,ret\n'),
          loc.importPasswordsErrorLine(2),
        ),
        (
          utf8.encode('ann,secret\nbob,secret\n'),
          loc.importPasswordsErrorColumns,
        ),
      ]) {
        picker.bytes = bytes;
        await tap(tester, loc.importPasswordsChoose);
        expect(find.text(error), findsOneWidget);
        expect(find.textContaining('secret'), findsNothing);
      }
      expect(messages.where((message) => message.contains('sec')), isEmpty);
    });

    testWidgets('keeps the file if choosing another one is canceled', (
      tester,
    ) async {
      await show(tester);
      await tap(tester, loc.importPasswordsChoose);
      picker.bytes = null;
      await tap(tester, loc.importPasswordsChooseOther);
      expect(find.text(loc.importPasswordsFound(2)), findsOneWidget);

      // Android tells about leaving for the file picker like about a lock.
      lock.reset(forFilePicker: true, hasVault: false);
      await tester.pumpAndSettle();
      expect(find.text(loc.importPasswordsFound(2)), findsOneWidget);
    });

    testWidgets('drops everything when the app is locked', (tester) async {
      await show(tester);
      await tap(tester, loc.importPasswordsChoose);
      lock.reset(forFilePicker: false, hasVault: true);
      await tester.pumpAndSettle();
      expect(find.text('Example'), findsNothing);
      expect(find.text(loc.importPasswordsDropped), findsOneWidget);
      expect(find.text(loc.importPasswordsChoose), findsOneWidget);

      await tap(tester, loc.importPasswordsChoose);
      await tap(tester, loc.importPasswordsContinue);
      lock.reset(forFilePicker: false, hasVault: true);
      await tester.pumpAndSettle();
      expect(find.text(loc.importPasswordsDropped), findsOneWidget);

      // From here, the same file can be chosen again.
      await tap(tester, loc.importPasswordsAction);
      await tap(tester, loc.importPasswordsChoose);
      await tap(tester, loc.importPasswordsContinue);
      expect(find.text(loc.importPasswordsDropped), findsNothing);
      expect(
        find.text(loc.importPasswordsPending(2, 'export.csv')),
        findsOneWidget,
      );
    });

    testWidgets('a lock does not stop a vault which is being created', (
      tester,
    ) async {
      await show(tester);
      await tap(tester, loc.importPasswordsChoose);
      await tap(tester, loc.importPasswordsContinue);
      final gate = Completer<void>();
      bloc.gate = gate.future;
      await create(tester);
      await tester.pump();
      lock.reset(forFilePicker: false, hasVault: true);
      await tester.pump();
      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text(loc.importPasswordsDoneTitle), findsOneWidget);
      expect(find.text(loc.importPasswordsDropped), findsNothing);
      expect(bloc.created!.body.rootGroup.getAllEntries(), hasLength(2));
    });

    testWidgets('reminds of the file if a lock removed the page', (
      tester,
    ) async {
      await show(tester);
      await tap(tester, loc.importPasswordsChoose);
      await tap(tester, loc.importPasswordsContinue);
      final gate = Completer<void>();
      bloc.gate = gate.future;
      await create(tester);
      await tester.pump();
      // Another vault was open.
      lock.reset(forFilePicker: false, hasVault: true);
      showLockScreen(tester);
      await tester.pumpAndSettle();
      expect(find.byType(CreateFile), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();

      expect(bloc.created!.body.rootGroup.getAllEntries(), hasLength(2));
      expect(find.text(loc.importPasswordsDoneTitle), findsOneWidget);
      expect(
        find.text(loc.importPasswordsDoneBody(2, 'export.csv')),
        findsOneWidget,
      );
      showLockScreen(tester);
      await tester.pumpAndSettle();
      expect(find.text(loc.importPasswordsDoneTitle), findsOneWidget);

      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(LockScreen), findsOneWidget);
    });

    testWidgets('can still create an empty vault', (tester) async {
      await show(tester);
      await tap(tester, loc.importPasswordsChoose);
      await tap(tester, loc.importPasswordsContinue);
      await tester.tap(find.byTooltip(loc.importPasswordsRemove));
      await tester.pumpAndSettle();
      expect(find.text(loc.importPasswordsAction), findsOneWidget);
      expect(
        find.text(loc.importPasswordsPending(2, 'export.csv')),
        findsNothing,
      );
    });

    testWidgets('fits on a small phone with the keyboard open', (tester) async {
      await show(tester, size: const Size(320, 568));
      await tap(tester, loc.importPasswordsChoose);
      await tap(tester, loc.importPasswordsContinue);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byType(SetupButton));
      await tap(tester, loc.passphraseWritten);
      expect(tester.takeException(), isNull);
    });
  });
}
