import 'dart:io';
import 'dart:typed_data';

import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/kdbx4_upgrade.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/manage_file.dart';
import 'package:authpass/ui/widgets/kdbx4_upgrade_dialog.dart';
import 'package:authpass/ui/widgets/savefile/save_database_copy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
// The package only creates new files as KDBX 4.
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_header.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';

import '../../util/kdbx4_upgrade_util.dart';
import '../../util/no_accounts_util.dart';
import '../../util/test_util.dart';

/// What the dialog needs, without any encryption.
class _FakeBloc extends Fake implements KdbxBloc {
  _FakeBloc(this.source, this.opened);

  final FileSource source;
  final KdbxOpenedFile opened;
  final original = Uint8List.fromList([1, 2, 3]);
  final upgraded = <Kdbx4UpgradePlan>[];
  var prepared = 0;
  Kdbx4UpgradeFailure? checkFailure;
  Kdbx4UpgradeFailure? upgradeFailure;

  @override
  MacAutofill? macAutofill;

  @override
  late final ValueStream<OpenedKdbxFiles> openedFilesChanged =
      BehaviorSubject.seeded(OpenedKdbxFiles({source: opened})).stream;

  @override
  KdbxOpenedFile? fileForFileSource(FileSource fileSource) => opened;

  @override
  FileSource? fileSourceForKdbxFile(KdbxFile file) => source;

  @override
  void checkKdbx4Upgrade(KdbxFile file) {
    if (checkFailure case final failure?) {
      throw Kdbx4UpgradeException(failure);
    }
  }

  @override
  Future<Kdbx4UpgradePlan> prepareKdbx4Upgrade(KdbxFile file) async {
    prepared++;
    return Kdbx4UpgradePlan(file: file, original: FileContent(original));
  }

  @override
  Future<int> upgradeToKdbx4(Kdbx4UpgradePlan plan) async {
    if (upgradeFailure case final failure?) {
      throw Kdbx4UpgradeException(failure);
    }
    upgraded.add(plan);
    return 123;
  }
}

void main() {
  late _FakeBloc bloc;
  late List<Uint8List> copies;
  late SaveCopyResult copyResult;

  setUp(() async {
    final source = UpgradeFileSource(Uint8List(0));
    final file = KdbxFormat().create(
      Credentials(ProtectedValue.fromString('synthetic')),
      'Synthetic',
      header: KdbxHeader.createV3(),
    );
    bloc = _FakeBloc(
      source,
      KdbxOpenedFile(
        fileSource: source,
        openedFile: await FakeAppDataBloc().openedFile(source, name: 'x'),
        kdbxFile: file,
        kdbxFileContent: FileContent(Uint8List(0)),
      ),
    );
    copies = [];
    copyResult = SaveCopyResult.saved;
  });

  Widget app(Widget body) => MultiProvider(
    providers: [
      Provider<Env>.value(value: TestEnv(EnvSecretsFake(null))),
      ...storageSelectorProviders(),
      Provider<KdbxBloc>.value(value: bloc),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: body),
    ),
  );

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => offerKdbx4Upgrade(
              context,
              kdbxBloc: bloc,
              file: bloc.opened.kdbxFile,
              runWithProgress: (task, label) => task(),
              saveCopy:
                  ({
                    required source,
                    required bytes,
                    required confirmButtonText,
                  }) async {
                    copies.add(bytes);
                    return copyResult;
                  },
            ),
            child: const Text('start'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pump();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  const copyFirst = 'Save a copy first';
  const withoutCopy = 'Upgrade without a copy';
  final success = find.textContaining('all 123 entries are unchanged');
  final question = find.text('Upgrade to KDBX 4?');

  testWidgets('saves a copy of the current file, then upgrades', (
    tester,
  ) async {
    await start(tester);
    await choose(tester, copyFirst);
    expect(copies.single, same(bloc.original));
    expect(bloc.upgraded, hasLength(1));
    expect(success, findsOneWidget);
  });

  testWidgets('upgrades without a copy', (tester) async {
    await start(tester);
    await choose(tester, withoutCopy);
    expect(copies, isEmpty);
    expect(bloc.upgraded, hasLength(1));
    expect(success, findsOneWidget);
  });

  testWidgets('does nothing when canceled', (tester) async {
    await start(tester);
    await choose(tester, 'Cancel');
    expect(question, findsNothing);
    expect(bloc.prepared, 0);
    expect(bloc.upgraded, isEmpty);
  });

  testWidgets('asks again if no place for the copy was chosen', (tester) async {
    copyResult = SaveCopyResult.canceled;
    await start(tester);
    await choose(tester, copyFirst);
    expect(bloc.upgraded, isEmpty);
    expect(question, findsOneWidget);
    await choose(tester, 'Cancel');
    expect(bloc.upgraded, isEmpty);
  });

  testWidgets('does not upgrade if the copy failed', (tester) async {
    copyResult = SaveCopyResult.failed;
    await start(tester);
    await choose(tester, copyFirst);
    expect(find.textContaining('copy could not be saved'), findsOneWidget);
    expect(bloc.upgraded, isEmpty);
  });

  testWidgets('does not accept the database itself as a copy', (tester) async {
    copyResult = SaveCopyResult.sameFile;
    await start(tester);
    await choose(tester, copyFirst);
    expect(find.textContaining('Choose another name'), findsOneWidget);
    expect(bloc.upgraded, isEmpty);
    await choose(tester, 'OK');
    expect(question, findsOneWidget);
  });

  testWidgets('says that unsaved changes come first', (tester) async {
    bloc.checkFailure = Kdbx4UpgradeFailure.unsavedChanges;
    await start(tester);
    expect(question, findsNothing);
    expect(find.textContaining('unsaved changes'), findsOneWidget);
  });

  for (final (failure, message) in [
    (Kdbx4UpgradeFailure.checkFailed, 'not the same as the original'),
    (Kdbx4UpgradeFailure.notSaved, 'could not be saved'),
  ]) {
    testWidgets('explains the failure $failure', (tester) async {
      bloc.upgradeFailure = failure;
      await start(tester);
      await choose(tester, withoutCopy);
      expect(find.text('Vault not upgraded'), findsOneWidget);
      expect(find.textContaining(message), findsOneWidget);
      expect(success, findsNothing);
    });
  }

  testWidgets('the button on the database screen asks first', (tester) async {
    await tester.pumpWidget(
      app(ManageFile(fileSource: bloc.source, onFileSourceChanged: (_) {})),
    );
    await tester.pump();
    await tester.ensureVisible(find.byIcon(AppIcons.upgrade));
    await tester.pump();
    await tester.tap(find.byIcon(AppIcons.upgrade));
    await tester.pumpAndSettle();
    expect(question, findsOneWidget);
    expect(bloc.upgraded, isEmpty);
    await choose(tester, withoutCopy);
    expect(bloc.upgraded, hasLength(1));
    expect(success, findsOneWidget);
  });

  testWidgets('the AutoFill row leads to the same question', (tester) async {
    bloc.macAutofill = const MacAutofill(appGroup: 'group.test', container: '');
    await tester.pumpWidget(
      app(ManageFile(fileSource: bloc.source, onFileSourceChanged: (_) {})),
    );
    await tester.pump();
    await choose(tester, 'AutoFill');
    expect(question, findsOneWidget);
    expect(bloc.upgraded, isEmpty);
  });

  group('writeDatabaseCopy', () {
    late Directory directory;
    late File vault;
    late FileSource source;
    final bytes = Uint8List.fromList([1, 2, 3]);

    setUp(() {
      directory = Directory.systemTemp.createTempSync('kdbx4-upgrade');
      addTearDown(() => directory.deleteSync(recursive: true));
      vault = File('${directory.path}/vault.kdbx')..writeAsBytesSync(bytes);
      source = FileSourceLocal(
        FileSourceLocal.localFile(vault.path),
        uuid: 'local',
      );
    });

    test('writes exactly the bytes', () async {
      final copy = File('${directory.path}/copy.kdbx');
      final result = await writeDatabaseCopy(copy, source, bytes);
      expect(result, SaveCopyResult.saved);
      expect(copy.readAsBytesSync(), bytes);
    });

    test('refuses the database, also through a link', () async {
      final link = Link('${directory.path}/link.kdbx')..createSync(vault.path);
      for (final path in [vault.path, link.path]) {
        final result = await writeDatabaseCopy(File(path), source, bytes);
        expect(result, SaveCopyResult.sameFile);
      }
    });
  });
}
