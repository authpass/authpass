import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/browser/settings.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/manage_file.dart';
import 'package:authpass/ui/widgets/savefile/save_file_diag_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
// The package only creates new files as KDBX 4.
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_header.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mockito/mockito.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';

import '../../util/setup_util.dart';
import '../../util/test_util.dart';
import '../../util/test_util.mocks.dart';

const _email = 'user@example.com';

class _Cloud extends Fake with ChangeNotifier implements AuthPassCloudBloc {
  final accountEmail = Completer<String?>();

  @override
  Future<String?> loadAccountEmail() => accountEmail.future;
}

void main() {
  final loc = AppLocalizationsEn();

  FileSourceLocal picked(String uri) => FileSourceLocal(
    FileSourceLocal.localFile('/cache/vault.kdbx'),
    uuid: 'picked',
    filePickerIdentifier: json.encode({
      'identifier': 'synthetic',
      'persistable': 'true',
      'uri': uri,
      'fileName': 'vault.kdbx',
    }),
  );

  (FileSource, _Cloud) cloudFile() {
    final cloud = _Cloud();
    final provider = AuthPassCloudProvider(helper: CloudStorageHelperMock())
      ..authPassCloudBloc = cloud;
    final source = FileSourceCloudStorage(
      provider: provider,
      fileInfo: const {'id': 'file-token', 'name': 'vault.kdbx'},
      uuid: 'cloud',
    );
    return (source, cloud);
  }

  KdbxOpenedFile openedFile(FileSource source, {KdbxFile? file}) =>
      KdbxOpenedFile(
        fileSource: source,
        openedFile: OpenedFile(
          (b) => b
            ..lastOpenedAt = DateTime.utc(2026)
            ..uuid = source.uuid
            ..sourceType = OpenedFilesSourceType.CloudStorage
            ..sourcePath = 'fixture'
            ..name = 'fixture',
        ),
        kdbxFile: file ?? TestUtil().createFile(),
        kdbxFileContent: FileContent(Uint8List(0)),
      );

  Future<void> show(WidgetTester tester, FileSource source) async {
    final bloc = MockKdbxBloc();
    final opened = openedFile(source);
    when(bloc.fileForFileSource(any)).thenReturn(opened);
    when(bloc.macAutofill).thenReturn(null);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Env>.value(value: TestEnv(EnvSecretsFake(null))),
          Provider<KdbxBloc>.value(value: bloc),
          Provider<CloudStorageBloc>.value(value: FakeCloudStorage({})),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ManageFile(fileSource: source, onFileSourceChanged: (_) {}),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  group('The AutoFill switch', () {
    /// Shows the settings of a KDBX 3 or 4 database.
    Future<MockKdbxBloc> open(
      WidgetTester tester, {
      required bool mac,
      required bool chrome,
      bool kdbx3 = false,
    }) async {
      final source = FileSourceLocal(
        FileSourceLocal.localFile('/data/vault.kdbx'),
        uuid: 'local',
      );
      final file = KdbxFormat().create(
        Credentials(ProtectedValue.fromString('synthetic')),
        'vault',
        header: kdbx3 ? KdbxHeader.createV3() : null,
      );
      expect(file.header.version < KdbxVersion.V4, kdbx3);
      var opened = openedFile(source, file: file);
      final bloc = MockKdbxBloc();
      when(bloc.fileForFileSource(any)).thenAnswer((_) => opened);
      final files = BehaviorSubject.seeded(OpenedKdbxFiles({source: opened}));
      addTearDown(files.close);
      when(bloc.openedFilesChanged).thenAnswer((_) => files.stream);
      when(bloc.macAutofill).thenReturn(
        mac ? const MacAutofill(appGroup: 'group.test', container: '') : null,
      );
      when(bloc.updateOpenedFile(any, any)).thenAnswer((call) async {
        final [before as KdbxOpenedFile, update as OpenedFileUpdater] =
            call.positionalArguments;
        opened = KdbxOpenedFile(
          fileSource: source,
          openedFile: before.openedFile.rebuild(update),
          kdbxFile: file,
          kdbxFileContent: before.kdbxFileContent,
        );
        files.add(OpenedKdbxFiles({source: opened}));
        return opened;
      });
      final app = MultiProvider(
        providers: [
          Provider<Env>.value(value: TestEnv(EnvSecretsFake(null))),
          Provider<KdbxBloc>.value(value: bloc),
          Provider<CloudStorageBloc>.value(value: FakeCloudStorage({})),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ManageFile(fileSource: source, onFileSourceChanged: (_) {}),
          ),
        ),
      );
      await tester.pumpWidget(
        BrowserSettings(open: chrome ? () {} : null, child: app),
      );
      await tester.pump();
      return bloc;
    }

    bool isOn(WidgetTester tester) =>
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value;

    testWidgets('is missing where nothing fills', (tester) async {
      await open(tester, mac: false, chrome: false);
      expect(find.byType(SwitchListTile), findsNothing);
    });

    testWidgets('is there for Chrome alone, also with KDBX 3', (tester) async {
      await open(tester, mac: false, chrome: true, kdbx3: true);
      expect(find.text(loc.databaseAutofillChrome), findsOneWidget);
      final before = isOn(tester);
      await tester.ensureVisible(find.byType(SwitchListTile));
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(isOn(tester), !before);
    });

    testWidgets('follows the switch on the AutoFill page', (tester) async {
      final bloc = await open(tester, mac: false, chrome: true);
      expect(isOn(tester), isTrue);
      await bloc.updateOpenedFile(
        bloc.openedFilesChanged.value.values.single,
        (b) => b.autofillEnabled = false,
      );
      await tester.pumpAndSettle();
      expect(isOn(tester), isFalse);
    });

    testWidgets('says on a Mac that it includes Chrome', (tester) async {
      await open(tester, mac: true, chrome: true);
      expect(
        find.textContaining(loc.databaseAutofillAlsoChrome),
        findsOneWidget,
      );
    });

    testWidgets('does not mention Chrome without it', (tester) async {
      await open(tester, mac: true, chrome: false);
      expect(find.byType(SwitchListTile), findsOneWidget);
      expect(find.textContaining('Chrome'), findsNothing);
    });

    testWidgets('works for Chrome before the upgrade a Mac needs', (
      tester,
    ) async {
      await open(tester, mac: true, chrome: true, kdbx3: true);
      expect(find.text(loc.databaseAutofillOnlyChrome), findsOneWidget);
      final before = isOn(tester);
      await tester.ensureVisible(find.byType(SwitchListTile));
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(isOn(tester), !before);
    });

    testWidgets('offers only the upgrade without Chrome', (tester) async {
      final bloc = await open(tester, mac: true, chrome: false, kdbx3: true);
      expect(find.text(loc.databaseAutofillNeedsKdbx4), findsOneWidget);
      expect(isOn(tester), isFalse);
      verifyNever(bloc.updateOpenedFile(any, any));
    });
  });

  final accountLine = find.textContaining('Signed in');

  testWidgets('shows that a local file is on this device', (tester) async {
    final source = FileSourceLocal(
      FileSourceLocal.localFile('/data/vault.kdbx'),
      uuid: 'local',
    );
    await show(tester, source);

    expect(find.text(source.displayPath), findsOneWidget);
    expect(find.text('This device'), findsOneWidget);
    expect(accountLine, findsNothing);
  });

  testWidgets('adds the AuthPass Cloud account once it is known', (
    tester,
  ) async {
    final (source, cloud) = cloudFile();
    await show(tester, source);

    expect(find.text('vault.kdbx'), findsOneWidget);
    expect(find.text('AuthPass Cloud'), findsOneWidget);
    expect(accountLine, findsNothing);

    cloud.accountEmail.complete(_email);
    await tester.pumpAndSettle();
    expect(find.text('AuthPass Cloud'), findsOneWidget);
    expect(find.text('Signed in as $_email'), findsOneWidget);
  });

  testWidgets('shows only the storage without an account', (tester) async {
    final (source, cloud) = cloudFile();
    await show(tester, source);
    cloud.accountEmail.complete(null);
    await tester.pumpAndSettle();

    expect(find.text('AuthPass Cloud'), findsOneWidget);
    expect(accountLine, findsNothing);
  });

  testWidgets('shows and logs no details if the request fails', (tester) async {
    final logs = <LogRecord>[];
    final subscription = Logger.root.onRecord.listen(logs.add);
    addTearDown(subscription.cancel);
    final (source, cloud) = cloudFile();
    await show(tester, source);
    cloud.accountEmail.completeError(StateError('response for $_email'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('AuthPass Cloud'), findsOneWidget);
    expect(accountLine, findsNothing);
    expect(find.textContaining('StateError'), findsNothing);
    expect(
      logs.map((record) => '${record.message} ${record.error}'),
      allOf(
        contains(contains('Unable to load account name')),
        everyElement(isNot(contains(_email))),
      ),
    );
  });

  testWidgets('a save can finish after the screen was left', (tester) async {
    final source = FileSourceLocal(
      FileSourceLocal.localFile('/data/vault.kdbx'),
      uuid: 'local',
    );
    final bloc = MockKdbxBloc();
    final opened = openedFile(source);
    final openedFiles = BehaviorSubject<OpenedKdbxFiles>();
    addTearDown(openedFiles.close);
    when(bloc.macAutofill).thenReturn(null);
    when(bloc.openedFilesChanged).thenAnswer((_) => openedFiles.stream);
    when(bloc.fileForFileSource(any)).thenReturn(opened);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Env>.value(value: TestEnv(EnvSecretsFake(null))),
          Provider<KdbxBloc>.value(value: bloc),
          Provider<CloudStorageBloc>.value(value: FakeCloudStorage({})),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  Navigator.of(context).push(ManageFileScreen.route(source)),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final button = tester.widget<SaveFileAsDialogButton>(
      find.byType(SaveFileAsDialogButton),
    );
    final saving = Completer<KdbxOpenedFile>();
    button.onSave!(saving.future);
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(ManageFileScreen), findsNothing);

    saving.complete(opened);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('names the storage of URLs and picked files', () {
    final url = FileSourceUrl(
      Uri.parse('https://example.com/vault.kdbx'),
      uuid: 'url',
    );
    expect(url.storageName(loc), 'Web address');
    expect(
      picked(
        'content://com.android.externalstorage.documents/document/1',
      ).storageName(loc),
      'This device',
    );
    // Offered by the system file picker, but not stored on the device.
    expect(
      picked(
        'content://com.google.android.apps.docs.storage/document/1',
      ).storageName(loc),
      isNull,
    );
    expect(
      picked('file:///private/var/mobile/CloudDocs/vault.kdbx').storageName(
        loc,
      ),
      isNull,
    );
  });
}
