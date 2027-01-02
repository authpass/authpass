import 'dart:async';
import 'dart:io' as io;

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/import/csv_table.dart';
import 'package:authpass/import/password_export.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/locked_screen.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/primary_button.dart';
import 'package:authpass/ui/widgets/savefile/save_csv_export.dart';
import 'package:clock/clock.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../../util/fast_argon2.dart';
import '../../util/kdbx4_upgrade_util.dart';
import '../../util/main_app_util.dart';

const _pickerChannel = MethodChannel('design.codeux.file_picker_writable');
const _pathChannel = MethodChannel('plugins.flutter.io/path_provider');

class _NoQuickUnlock extends UntouchedQuickUnlock {
  @override
  Future<Map<FileSource, Credentials>> loadQuickUnlockFile(
    AppDataBloc appDataBloc,
  ) async => {};
}

/// Chooses [target] for a new file, and [keyFile] to open one.
class _Dialogs extends FileSelectorPlatform with MockPlatformInterfaceMixin {
  String? target;
  Uint8List? keyFile;

  /// Happens while the dialog for a new file is open.
  Future<void> Function()? meanwhile;
  final suggested = <String?>[];

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async {
    suggested.add(options.suggestedName);
    await meanwhile?.call();
    return target == null ? null : FileSaveLocation(target!);
  }

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => keyFile == null
      ? null
      : XFile.fromData(keyFile!, path: '/synthetic/my.key');
}

void main() {
  final loc = AppLocalizationsEn();
  const masterPassword = 'uncle velvet anchor pickle';
  const secret = 'Zu4!pQ9x7LmV';
  final format = KdbxFormat(FastArgon2());
  final export = find.widgetWithText(PrimaryButton, loc.vaultExportAction);

  late io.Directory tempDir;
  late _Dialogs dialogs;

  setUp(() {
    tempDir = io.Directory.systemTemp.createTempSync('export_page');
    addTearDown(() => tempDir.deleteSync(recursive: true));
    final before = FileSelectorPlatform.instance;
    FileSelectorPlatform.instance = dialogs = _Dialogs();
    addTearDown(() => FileSelectorPlatform.instance = before);
  });

  void add(KdbxFile file, String title, String password) {
    final root = file.body.rootGroup;
    root.addEntry(
      KdbxEntry.create(file, root)
        ..setString(KdbxKeyCommon.TITLE, PlainValue(title))
        ..setString(
          KdbxKeyCommon.PASSWORD,
          ProtectedValue.fromString(password),
        ),
    );
  }

  Future<UpgradeHarness> show(
    WidgetTester tester, {
    String? password = masterPassword,
    KeyFileCredentials? keyFile,
    bool quickUnlock = false,
    void Function(KdbxFile file)? change,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final harness = (await tester.runAsync(() async {
      final credentials = KeyFileComposite(
        password: password == null
            ? null
            : PasswordCredentials(ProtectedValue.fromString(password)),
        keyFile: keyFile,
      );
      final file = format.create(credentials, 'Vault');
      if (change == null) {
        add(file, 'Bank', secret);
      } else {
        change(file);
      }
      final harness = await UpgradeHarness.create(
        UpgradeFileSource(await file.save()),
        format: format,
        quickUnlock: _NoQuickUnlock(),
      );
      await harness.bloc
          .openFile(
            harness.source,
            quickUnlock ? HashCredentials(credentials.getHash()) : credentials,
          )
          .last;
      return harness;
    }))!;
    await pumpMainApp(tester, harness.bloc);
    AppNavigation.current!.showVault(harness.source);
    await tester.pumpAndSettle();
    final tile = find.text(loc.vaultExport);
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    return harness;
  }

  /// Files need real time, and every step of writing one needs another round.
  Future<void> waitFor(
    WidgetTester tester,
    bool Function() isDone,
    Future<void> Function() next,
  ) async {
    for (var round = 0; round < 500 && !isDone(); round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await next();
    }
    expect(isDone(), isTrue);
  }

  /// Until there is a dialog, or the button can be used again.
  Future<void> tapAndWait(WidgetTester tester, Finder button) async {
    await tester.tap(button);
    await tester.pump();
    // A dialog with this button is gone afterwards.
    await tester.pump(const Duration(milliseconds: 500));
    await waitFor(
      tester,
      () =>
          find.byType(AlertDialog).evaluate().isNotEmpty ||
          tester.widget<PrimaryButton>(export).onPressed != null,
      () => tester.pump(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapExport(WidgetTester tester) async {
    await tester.ensureVisible(export);
    await tester.pumpAndSettle();
    await tapAndWait(tester, export);
  }

  Future<void> type(WidgetTester tester, String password) async {
    await tester.enterText(find.byType(EditableText).last, password);
    await tester.pump();
  }

  List<ExportedEntry> read(String path) => PasswordExport.of(
    CsvTable.decode(io.File(path).readAsBytesSync()),
  ).entries;

  testWidgets('warns, asks for the password and saves the file', (
    tester,
  ) async {
    final logs = <String>[];
    final subscription = Logger.root.onRecord.listen(
      (record) => logs.add('${record.message} ${record.error}'),
    );
    addTearDown(subscription.cancel);
    final target = dialogs.target = '${tempDir.path}/mine.csv';
    await show(tester);
    expect(find.text(loc.vaultExportUnencrypted), findsOneWidget);
    expect(find.text(loc.vaultExportNotInFile), findsOneWidget);
    expect(find.text(loc.keyFileLabel), findsNothing);

    for (final wrong in ['', 'wrong']) {
      await type(tester, wrong);
      await tapExport(tester);
      expect(find.text(loc.vaultCheckWrong), findsOneWidget);
    }
    expect(dialogs.suggested, isEmpty);

    await type(tester, masterPassword);
    expect(find.text(loc.vaultCheckWrong), findsNothing);
    await withClock(
      Clock.fixed(DateTime(2026, 12, 27)),
      () => tapExport(tester),
    );
    expect(dialogs.suggested, ['vault (2026-12-27).csv']);
    final entry = read(target).single;
    expect((entry.title, entry.password), ('Bank', secret));
    expect(find.text(loc.vaultExportDoneTitle), findsOneWidget);
    expect(find.text(loc.vaultExportDoneBody(1, 'mine.csv')), findsOneWidget);

    await tester.tap(
      find.text(const DefaultMaterialLocalizations().okButtonLabel),
    );
    await tester.pumpAndSettle();
    expect(AppNavigation.current!.vaultPage, VaultPage.overview);
    for (final private in [secret, masterPassword, 'mine.csv', 'Bank']) {
      expect(logs.where((line) => line.contains(private)), isEmpty);
    }
  });

  testWidgets('does nothing if somebody cancels', (tester) async {
    await show(tester);
    await type(tester, masterPassword);
    await tapExport(tester);
    expect(dialogs.suggested, hasLength(1));
    expect(find.text(loc.vaultExportDoneTitle), findsNothing);
    expect(find.text(loc.vaultExportFailed), findsNothing);
    // The next one has to type it again.
    await tapExport(tester);
    expect(find.text(loc.vaultCheckWrong), findsOneWidget);
    expect(dialogs.suggested, hasLength(1));
  });

  testWidgets('says if the file was not saved', (tester) async {
    dialogs.target = '${tempDir.path}/missing/mine.csv';
    await show(tester);
    await type(tester, masterPassword);
    await tapExport(tester);
    expect(find.text(loc.vaultExportFailed), findsOneWidget);
    expect(find.text(loc.vaultExportDoneTitle), findsNothing);
  });

  for (final (what, target, title) in [
    ('was saved', 'mine.csv', loc.vaultExportDoneTitle),
    ('was not saved', 'missing/mine.csv', loc.vaultExport),
  ]) {
    testWidgets('says that the file $what if the vault was locked meanwhile', (
      tester,
    ) async {
      dialogs.target = '${tempDir.path}/$target';
      final harness = await show(tester);
      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      // What AndroidVaultLock does.
      Future<void> lock() async {
        await harness.bloc.closeAllFiles(clearQuickUnlock: false);
        unawaited(
          navigator.pushAndRemoveUntil<void>(
            PageRouteBuilder<void>(
              settings: const RouteSettings(name: '/lock'),
              pageBuilder: (_, _, _) => const LockedScreen(),
            ),
            (_) => false,
          ),
        );
      }

      dialogs.meanwhile = lock;
      await type(tester, masterPassword);
      await tester.ensureVisible(export);
      await tester.pumpAndSettle();
      await tester.tap(export);
      // Nothing is drawn while another app is in front.
      await waitFor(tester, () {
        String? top;
        navigator.popUntil((route) {
          top = route.settings.name;
          return true;
        });
        return top!.startsWith('/dialog/');
      }, tester.idle);
      expect(io.File(dialogs.target!).existsSync(), what == 'was saved');
      await tester.pumpAndSettle();
      // Without Quick Unlock, the lock screen leads there on its own.
      expect(find.byType(SelectFileScreen), findsOneWidget);
      expect(export, findsNothing);
      expect(find.text(title), findsOneWidget);

      await lock();
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);

      // Back closes it as well as the button.
      if (what == 'was saved') {
        await tester.tap(
          find.text(const DefaultMaterialLocalizations().okButtonLabel),
        );
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SelectFileScreen), findsOneWidget);
    });
  }

  group('with a key file', () {
    final keyFile = Uint8List.fromList(List.generate(32, (i) => i));

    testWidgets('only asks for the password if it knows it', (tester) async {
      final target = dialogs.target = '${tempDir.path}/mine.csv';
      await show(tester, keyFile: KeyFileCredentials(keyFile));
      expect(find.text(loc.keyFileLabel), findsNothing);
      await type(tester, masterPassword);
      await tapExport(tester);
      expect(read(target), hasLength(1));
    });

    testWidgets('asks for both after Quick Unlock', (tester) async {
      final target = dialogs.target = '${tempDir.path}/mine.csv';
      await show(
        tester,
        keyFile: KeyFileCredentials(keyFile),
        quickUnlock: true,
      );
      await type(tester, masterPassword);
      await tapExport(tester);
      expect(find.text(loc.vaultExportWrong), findsOneWidget);
      expect(dialogs.suggested, isEmpty);

      dialogs.keyFile = keyFile;
      await tester.ensureVisible(find.text(loc.keyFileLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.keyFileLabel));
      await tester.pumpAndSettle();
      expect(find.text('my.key'), findsOneWidget);
      await tapExport(tester);
      expect(read(target), hasLength(1));
    });

    testWidgets('and no password asks for the key file again', (tester) async {
      final target = dialogs.target = '${tempDir.path}/mine.csv';
      await show(
        tester,
        password: null,
        keyFile: KeyFileCredentials(keyFile),
      );
      expect(find.text(loc.vaultExportConfirm), findsNothing);
      await tapExport(tester);
      expect(find.text(loc.vaultExportWrongKeyFile), findsOneWidget);
      expect(dialogs.suggested, isEmpty);

      dialogs.keyFile = keyFile;
      await tester.tap(find.text(loc.keyFileLabel));
      await tester.pumpAndSettle();
      await tapExport(tester);
      expect(read(target), hasLength(1));
    });
  });

  testWidgets('names what cannot be exported before it saves anything', (
    tester,
  ) async {
    final target = dialogs.target = '${tempDir.path}/mine.csv';
    await show(
      tester,
      change: (file) {
        add(file, 'Bank', secret);
        add(file, 'Broken', 'a\u0000b');
      },
    );
    await type(tester, masterPassword);
    await tapExport(tester);
    expect(find.text(loc.vaultExportLeftOutBody('Broken')), findsOneWidget);
    await tester.tap(
      find.text(const DefaultMaterialLocalizations().cancelButtonLabel),
    );
    await tester.pumpAndSettle();
    expect(dialogs.suggested, isEmpty);

    await type(tester, masterPassword);
    await tapExport(tester);
    await tapAndWait(tester, find.text(loc.vaultExportLeftOutAction));
    expect(read(target).single.title, 'Bank');
  });

  testWidgets('saves no file without any entry', (tester) async {
    dialogs.target = '${tempDir.path}/mine.csv';
    await show(tester, change: (file) => add(file, 'Broken', 'a\u0000b'));
    await type(tester, masterPassword);
    await tapExport(tester);
    expect(find.text(loc.vaultExportLeftOutBody('Broken')), findsOneWidget);
    expect(find.text(loc.vaultExportLeftOutAction), findsNothing);
    await tester.tap(
      find.text(const DefaultMaterialLocalizations().okButtonLabel),
    );
    await tester.pumpAndSettle();
    expect(dialogs.suggested, isEmpty);
  });

  testWidgets('has nothing to do for an empty vault', (tester) async {
    await show(tester, change: (_) {});
    expect(find.text(loc.vaultExportEmpty), findsOneWidget);
    expect(export, findsNothing);
  });

  group('on a phone', () {
    late UpgradeHarness harness;

    /// What the system is asked to copy, and what it answers.
    late Future<Object?> Function(io.File file) picker;

    // The path is only asked for once, so all of these use the same folder.
    late io.Directory temporary;
    setUpAll(() {
      temporary = io.Directory.systemTemp.createTempSync('export_temporary');
    });
    tearDownAll(() => temporary.deleteSync(recursive: true));

    setUp(() async {
      final before = CsvExportFile.usesFilePicker;
      CsvExportFile.usesFilePicker = true;
      addTearDown(() => CsvExportFile.usesFilePicker = before);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            ..setMockMethodCallHandler(
              _pathChannel,
              (_) async => temporary.path,
            )
            ..setMockMethodCallHandler(
              _pickerChannel,
              (call) => picker(
                io.File((call.arguments as Map)['path'] as String),
              ),
            );
      addTearDown(() {
        messenger
          ..setMockMethodCallHandler(_pathChannel, null)
          ..setMockMethodCallHandler(_pickerChannel, null);
      });
      final file = format.create(
        Credentials(ProtectedValue.fromString(masterPassword)),
        'Vault',
      );
      harness = await UpgradeHarness.create(
        UpgradeFileSource(await file.save()),
        format: format,
      );
      addTearDown(harness.bloc.dispose);
    });

    Future<({Enum result, String name})> save() async {
      final (:result, :name) = await CsvExportFile.save(
        kdbxBloc: harness.bloc,
        source: harness.source,
        bytes: Uint8List.fromList(secret.codeUnits),
        confirmButtonText: '',
      );
      return (result: result, name: name);
    }

    for (final (outcome, answer) in [
      (
        'saved',
        (io.File file) async => {
          'path': file.path,
          'identifier': 'content://synthetic',
          'persistable': 'true',
          'uri': 'content://synthetic',
          'fileName': 'chosen.csv',
        },
      ),
      ('canceled', (io.File file) async => null),
      (
        'failed',
        (io.File file) async =>
            throw PlatformException(code: 'FatalError', message: file.path),
      ),
    ]) {
      test('no temporary file stays behind once it $outcome', () async {
        late io.File temporaryFile;
        String? given;
        picker = (file) {
          temporaryFile = file;
          given = file.readAsStringSync();
          return answer(file);
        };
        final logs = <String>[];
        final subscription = Logger('save_csv_export').onRecord.listen(
          (record) => logs.add('${record.message} ${record.error}'),
        );
        addTearDown(subscription.cancel);
        final (:result, :name) = await save();
        expect(
          logs.where((line) => line.contains(temporaryFile.path)),
          isEmpty,
        );
        expect(given, secret);
        expect(result.name, outcome);
        if (outcome == 'saved') {
          expect(name, 'chosen.csv');
        }
        expect(temporaryFile.existsSync(), isFalse);
        expect(temporary.listSync(), isEmpty);
      });
    }

    test('what an ended app left can be deleted', () async {
      final asked = Completer<io.File>();
      final never = Completer<Object?>();
      picker = (file) {
        asked.complete(file);
        return never.future;
      };
      unawaited(save());
      final temporaryFile = await asked.future;
      expect(temporaryFile.existsSync(), isTrue);
      await CsvExportFile.deleteTemporaryFiles();
      expect(temporaryFile.existsSync(), isFalse);
      never.complete(null);
      await pumpEventQueue();
    });
  });
}
