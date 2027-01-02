import 'dart:async';
import 'dart:io' show SocketException;
import 'dart:typed_data';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:clock/clock.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mockito/mockito.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';

import '../../util/main_app_util.dart';
import '../../util/test_util.dart';
import '../../util/test_util.mocks.dart';

class _FakeAnalyticsEvents extends Fake implements AnalyticsEvents {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeAnalytics extends Fake implements Analytics {
  @override
  final AnalyticsEvents events = _FakeAnalyticsEvents();
}

class _KdbxBloc extends MockKdbxBloc {
  @override
  bool isNewEntry(KdbxEntry? entry) => false;

  @override
  Object? backgroundRevision(KdbxFile? file) => null;

  @override
  bool discardUntouchedNewEntry(KdbxEntry? entry) => true;
}

/// Nobody should see the address.
const _address = 'cloud.example';

class _Cloud extends Fake implements AuthPassCloudProvider {
  @override
  Object? get signInMarker => null;

  /// Ends with the error once this completes.
  final lost = Completer<void>();

  /// What happens after that.
  Future<Uint8List> Function() answer = () =>
      throw const SocketException("Failed host lookup: '$_address'");

  Future<Uint8List> _answer() async {
    await lost.future;
    return await answer();
  }

  @override
  String get displayName => 'AuthPass Cloud';

  @override
  Future<Uint8List> loadAttachment(AuthPassExternalAttachment info) =>
      _answer();

  @override
  Future<AuthPassExternalAttachment> createAttachment({
    required FileSourceCloudStorage fileSource,
    required Uint8List bytes,
  }) async {
    await _answer();
    return _info;
  }
}

final _info = AuthPassExternalAttachment(
  attachmentId: 'synthetic',
  secret: 'synthetic',
  format: AttachmentFormat.gzipChaCha7539,
  size: 1,
);

class _Files extends FileSelectorPlatform with MockPlatformInterfaceMixin {
  int saveDialogs = 0;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => XFile.fromData(Uint8List(3), path: '/synthetic/new.txt');

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async {
    saveDialogs++;
    return null;
  }
}

void main() {
  final loc = AppLocalizationsEn();
  final message = find.text(loc.noConnectionText('AuthPass Cloud'));
  late KdbxEntry entry;
  late _Cloud cloud;
  late FakeMailCloud account;
  late _Files files;

  setUpAll(() => initializeDateFormatting('en'));

  setUp(() {
    files = _Files();
    final previous = FileSelectorPlatform.instance;
    FileSelectorPlatform.instance = files;
    addTearDown(() => FileSelectorPlatform.instance = previous);
  });

  Future<void> showEntry(WidgetTester tester) async {
    // In here, so that it belongs to the clock of the test.
    cloud = _Cloud();
    account = FakeMailCloud(available: true);
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final file = TestUtil().createFile();
    entry = KdbxEntry.create(file, file.body.rootGroup);
    file.body.rootGroup.addEntry(entry);
    entry.createBinary(isProtected: false, name: 'a.txt', bytes: Uint8List(1));

    final source = FileSourceCloudStorage(
      provider: cloud,
      fileInfo: const {'id': 'synthetic', 'name': 'vault.kdbx'},
      uuid: AppDataBloc.createUuid(),
    );
    final bloc = _KdbxBloc();
    final openedFile = KdbxOpenedFile(
      fileSource: source,
      openedFile: OpenedFile(
        (b) => b
          ..lastOpenedAt = clock.now().toUtc()
          ..uuid = source.uuid
          ..sourceType = OpenedFilesSourceType.CloudStorage
          ..sourcePath = 'synthetic'
          ..name = 'vault',
      ),
      kdbxFile: file,
      kdbxFileContent: FileContent(Uint8List(0)),
    );
    when(bloc.fileForKdbxFile(any)).thenReturn(openedFile);
    when(bloc.openedFilesKdbx).thenReturn([file]);
    when(bloc.attachmentInfo(any)).thenReturn(_info);
    when(bloc.readAttachment(any)).thenAnswer(
      (_) => cloud.reach(() => cloud.loadAttachment(_info)),
    );
    when(bloc.attachmentProviderForFileSource(any)).thenAnswer(
      (_) async => AttachmentProviderAuthPassCloud(
        provider: cloud,
        fs: source,
      ),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Env>.value(value: await TestUtil.createEnv()),
          Provider<KdbxBloc>.value(value: bloc),
          ChangeNotifierProvider<AuthPassCloudBloc>.value(value: account),
          Provider.value(value: AppData()),
          Provider.value(value: OpenedKdbxFiles({source: openedFile})),
          Provider<Analytics>.value(value: _FakeAnalytics()),
          Provider.value(value: CommonFields(loc)),
          Provider.value(value: FormatUtils(locale: 'en')),
          Provider.value(value: KeyboardShortcutEvents()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(
                context,
              ).push(EntryDetailsScreen.route(entry: entry)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> expectMessage(WidgetTester tester) async {
    expect(find.text(loc.noConnectionTitle), findsOneWidget);
    expect(message, findsOneWidget);
    expect(find.textContaining(_address), findsNothing);
    // AuthPass only shows one of these at a time.
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(message, findsNothing);
  }

  for (final label in [
    loc.entryAttachmentOpenActionLabel,
    // Linux has no such button.
    if (!AuthPassPlatform.isLinux) ...[
      loc.entryAttachmentShareActionLabel,
    ],
    loc.entryAttachmentSaveActionLabel,
  ]) {
    testWidgets('"$label" says that there is no connection', (tester) async {
      await showEntry(tester);
      await tester.tap(find.text('a.txt'));
      await tester.pumpAndSettle();

      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(message, findsNothing);
      cloud.lost.complete();
      await tester.pumpAndSettle();

      await expectMessage(tester);
      expect(files.saveDialogs, 0);
    });
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('a.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.entryAttachmentSaveActionLabel));
    cloud.lost.complete();
    await tester.pumpAndSettle();
  }

  for (final (problem, text) in [
    (AttachmentProblem.missing, loc.attachmentMissing),
    (AttachmentProblem.changed, loc.attachmentChanged),
    (AttachmentProblem.unknownFormat, loc.attachmentUnknownFormat),
  ]) {
    testWidgets('says why it can\'t be opened: ${problem.name}', (
      tester,
    ) async {
      await showEntry(tester);
      cloud.answer = () => throw AttachmentUnavailableException(problem);
      await save(tester);

      expect(find.text(loc.attachmentUnavailableTitle), findsOneWidget);
      expect(find.text(text), findsOneWidget);
      expect(files.saveDialogs, 0);
    });
  }

  testWidgets('asks to sign in and then carries on', (tester) async {
    await showEntry(tester);
    cloud.answer = () async => account.tokenStatus == TokenStatus.confirmed
        ? Uint8List(1)
        : throw CloudSignInRequiredException();
    await save(tester);

    expect(find.text(loc.attachmentSignInBody), findsOneWidget);
    await tester.tap(find.text(loc.saveSignInButton));
    await tester.pumpAndSettle();
    expect(find.byType(AuthPassCloudAuthScreen), findsOneWidget);
    expect(files.saveDialogs, 0);
    account.signedIn = true;
    await tester.pumpAndSettle();

    expect(find.byType(AuthPassCloudAuthScreen), findsNothing);
    expect(files.saveDialogs, 1);
  });

  testWidgets('does nothing if somebody doesn\'t want to sign in', (
    tester,
  ) async {
    await showEntry(tester);
    cloud.answer = () => throw CloudSignInRequiredException();
    await save(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.byType(AuthPassCloudAuthScreen), findsNothing);
    expect(files.saveDialogs, 0);
  });

  testWidgets('adding one says that there is no connection', (tester) async {
    await showEntry(tester);
    await tester.tap(find.text(loc.editAction));
    await tester.pumpAndSettle();

    await tester.tap(find.text(loc.entryAddAttachment));
    cloud.lost.complete();
    await tester.pumpAndSettle();

    await expectMessage(tester);
    expect(entry.binaryEntries, hasLength(1));
  });

  testWidgets('says so even if the form was closed while adding one', (
    tester,
  ) async {
    await showEntry(tester);
    await tester.tap(find.text(loc.editAction));
    await tester.pumpAndSettle();

    await tester.tap(find.text(loc.entryAddAttachment));
    await tester.pumpAndSettle();
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(find.byType(EntryDetails), findsNothing);
    cloud.lost.complete();
    await tester.pumpAndSettle();

    await expectMessage(tester);
  });
}
