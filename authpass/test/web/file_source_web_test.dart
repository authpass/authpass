@TestOn('browser')
library;

import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source_web.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/savefile/save_file_diag_button.dart';
import 'package:clock/clock.dart';
// Only this has the setter for a fake file picker.
// ignore: depend_on_referenced_packages
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
// The package only creates new files as KDBX 4.
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_header.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:web/web.dart' as web;

import '../util/test_util.dart';

class _Env extends TestEnv {
  _Env() : super(EnvSecretsFake(null));

  @override
  Future<AppInfo> getAppInfo() async => AppInfo(
    (b) => b
      ..appName = 'AuthPass'
      ..version = '0.0.0'
      ..buildNumber = 1
      ..packageName = 'test',
  );
}

class _Events extends Fake implements AnalyticsEvents {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Analytics extends Fake implements Analytics {
  @override
  final AnalyticsEvents events = _Events();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _CloudStorage extends Fake implements CloudStorageBloc {
  @override
  Set<CloudStorageProvider> get availableCloudStorage => {};
}

class _NoBiometrics extends Fake implements QuickUnlockStorage {
  @override
  Future<bool> supportsBiometricKeyStore() async => false;
}

/// Tests run without the plugin for the web.
class _Picker extends FileSelectorPlatform {
  _Picker(this.file);

  final XFile file;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => file;
}

/// What the browser hands over: a name and a `blob:` URL, but no path.
XFile _picked(Uint8List bytes, {String name = 'my-vault.kdbx'}) =>
    XFile.fromData(bytes, name: name);

/// The web half of [FileSource]. See `autofill_mirror_test.dart` for why this
/// has to run in a browser.
void main() {
  final bytes = Uint8List.fromList(utf8.encode('picked'));
  final edited = Uint8List.fromList(utf8.encode('edited'));
  final loc = AppLocalizationsEn();

  setUp(() => web.window.localStorage.clear());

  group('a file chosen in the browser', () {
    test('has the name of the file and its content', () async {
      final source = await FileSourceWeb.fromPickedFile(
        _picked(bytes),
        uuid: 'picked',
      );

      expect(source.displayName, 'my-vault');
      expect(source.displayPath, 'my-vault.kdbx');
      // The log contains this.
      expect(source.toString(), isNot(contains('my-vault')));
      expect((await source.content().last).content, bytes);
    });

    test('is not stored in the browser until it is saved', () async {
      final source = await FileSourceWeb.fromPickedFile(
        _picked(bytes),
        uuid: 'picked',
      );
      await source.contentPreCache();
      expect(FileSourceWeb.isStored('picked'), isFalse);

      await source.contentWrite(edited, metadata: null);

      expect(FileSourceWeb.isStored('picked'), isTrue);
      expect((await source.content().last).content, edited);
    });

    test('keeps its content and file name with another name', () async {
      final source = await FileSourceWeb.fromPickedFile(
        _picked(bytes),
        uuid: 'picked',
      );
      final renamed = source.copyWithDatabaseName('Family');

      expect(renamed.displayName, 'Family');
      expect(renamed.displayPath, 'my-vault.kdbx');
      expect((await renamed.content().last).content, bytes);
    });

    test('is an error to open again if it was never saved', () async {
      await expectLater(
        FileSourceWeb(databaseName: 'Family', uuid: 'viewed').content().last,
        throwsA(isA<LoadFileNotFoundException>()),
      );
    });

    test('is an error to save if the browser has no space', () async {
      final source = await FileSourceWeb.fromPickedFile(
        _picked(bytes),
        uuid: 'picked',
      );
      await expectLater(
        source.contentWrite(Uint8List(12 * 1024 * 1024), metadata: null),
        throwsA(isA<StorageException>()),
      );
      expect((await source.content().last).content, bytes);
    });
  });

  group('recent files', () {
    late AppDataBloc appDataBloc;

    setUp(() async {
      appDataBloc = AppDataBloc(_Env());
      await appDataBloc.update((b, _) => b.previousFiles.clear());
    });

    Future<FileSourceWeb> open(
      String uuid, {
      String fileName = 'my-vault.kdbx',
    }) async {
      final source = await FileSourceWeb.fromPickedFile(
        _picked(bytes, name: fileName),
        uuid: uuid,
      );
      await appDataBloc.openedFile(source, name: 'Family');
      return source;
    }

    Future<List<OpenedFile>> recent() async =>
        (await appDataBloc.load()).recentFiles.toList();

    test('keep the edited copy when the file is chosen again', () async {
      final first = await open('first');
      await first.contentWrite(edited, metadata: null);

      await open('second');

      final files = await recent();
      expect(files.map((f) => f.uuid), ['first']);
      final restored = files.single.toFileSource(_CloudStorage());
      expect(restored.displayName, 'Family');
      expect(restored.displayPath, 'my-vault.kdbx');
      expect((await restored.content().last).content, edited);
    });

    test('do not list files which cannot be opened again', () async {
      final kept = await open('kept');
      await kept.contentWrite(edited, metadata: null);
      for (var i = 0; i < 5; i++) {
        await open('viewed$i', fileName: 'viewed$i.kdbx');
      }

      expect((await recent()).map((f) => f.uuid), ['kept']);
    });

    test('list an open file once it is saved, however late', () async {
      final first = await open('first');
      await withClock(
        Clock.fixed(clock.now().add(const Duration(days: 365))),
        () => open('second'),
      );
      expect(await recent(), isEmpty);

      await first.contentWrite(edited, metadata: null);

      final restored = (await recent()).single.toFileSource(_CloudStorage());
      expect(restored.uuid, 'first');
      expect((await restored.content().last).content, edited);
    });

    /// Changes the app data like another tab, which this one does not notice.
    void updateInOtherTab(void Function(AppDataBuilder b) updates) {
      final storage = web.window.localStorage;
      final data = serializers.deserializeWith(
        AppData.serializer,
        jsonDecode(storage.getItem('AppData')!),
      )!;
      storage.setItem('AppData', jsonEncode(data.rebuild(updates).toJson()));
    }

    test('keep what another tab added, removed or changed', () async {
      await (await open('kept')).contentWrite(edited, metadata: null);
      await (await open('removed')).contentWrite(edited, metadata: null);
      final other = FileSourceWeb(databaseName: 'Other', uuid: 'other');
      await other.contentWrite(edited, metadata: null);
      updateInOtherTab(
        (b) => b
          ..theme = AppDataTheme.dark
          ..previousFiles.removeWhere((file) => file.uuid == 'removed')
          ..previousFiles.add(OpenedFile.fromFileSource(other, 'Other')),
      );

      await (await open('mine')).contentWrite(edited, metadata: null);

      expect((await recent()).map((f) => f.uuid), ['mine', 'other', 'kept']);
      expect((await appDataBloc.load()).theme, AppDataTheme.dark);
    });

    test('keep every one of several changes at once', () async {
      await Future.wait([
        for (var i = 0; i < 5; i++) ...[
          appDataBloc.openedFile(
            FileSourceWeb(databaseName: 'Family', uuid: 'file$i'),
            name: 'Family',
          ),
        ],
      ]);

      expect((await appDataBloc.load()).previousFiles, hasLength(5));
    });

    test('can be changed when the stored data is gone or broken', () async {
      await (await open('kept')).contentWrite(edited, metadata: null);
      for (final broken in [null, '', '{', '[]', '{"previousFiles":1}']) {
        if (broken == null) {
          web.window.localStorage.removeItem('AppData');
        } else {
          web.window.localStorage.setItem('AppData', broken);
        }

        await appDataBloc.update((b, _) => b.theme = AppDataTheme.light);

        expect((await recent()).map((f) => f.uuid), ['kept']);
      }
    });
  });

  test('a chosen vault can be opened, changed, saved and reopened', () async {
    final appDataBloc = AppDataBloc(_Env());
    await appDataBloc.update((b, _) => b.previousFiles.clear());
    KdbxBloc createBloc() => KdbxBloc(
      env: _Env(),
      appDataBloc: appDataBloc,
      analytics: _Analytics(),
      cloudStorageBloc: _CloudStorage(),
      quickUnlockStorage: _NoBiometrics(),
    );
    // First, because this makes the kdbx package work in a browser.
    final bloc = createBloc();
    final credentials = Credentials(ProtectedValue.fromString('synthetic'));
    final created = KdbxFormat().create(
      credentials,
      'Synthetic',
      header: KdbxHeader.createV3(),
    );
    // KDBX 3 compresses attachments on their own.
    final entry = KdbxEntry.create(created, created.body.rootGroup)
      ..setString(KdbxKeyCommon.TITLE, PlainValue('With attachment'));
    created.body.rootGroup.addEntry(entry);
    entry.createBinary(isProtected: false, name: 'note.txt', bytes: bytes);
    final source = await FileSourceWeb.fromPickedFile(
      _picked(await created.save()),
      uuid: 'vault',
    );

    final opened = await bloc.openFile(source, credentials).last;
    final file = opened.kdbxOpenedFile!.kdbxFile;
    bloc
        .createEntry(file: file)
        .setString(
          KdbxKeyCommon.TITLE,
          PlainValue('Added in the browser'),
        );
    await bloc.saveFile(file);

    final recent = (await appDataBloc.load()).previousFiles.single;
    final reopened = await createBloc()
        .openFile(recent.toFileSource(_CloudStorage()), credentials)
        .last;
    final entries = {
      for (final entry
          in reopened.kdbxOpenedFile!.kdbxFile.body.rootGroup.getAllEntries())
        entry.getString(KdbxKeyCommon.TITLE)?.getText(): entry,
    };
    expect(entries, contains('Added in the browser'));
    expect(
      entries['With attachment']!.binaryEntries.single.value.value,
      bytes,
    );
  });

  for (final (stored, downloaded) in [
    ('my-vault.kdbx', 'my-vault.kdbx'),
    ('Family 2.0', 'Family 2.0.kdbx'),
  ]) {
    testWidgets('Save In Local File downloads $stored', (tester) async {
      // Otherwise the browser running the tests saves the file.
      final downloads = <web.HTMLAnchorElement>[];
      final onClick = (web.Event event) {
        final target = event.target;
        if (target.isA<web.HTMLAnchorElement>()) {
          event.preventDefault();
          downloads.add(target! as web.HTMLAnchorElement);
        }
      }.toJS;
      web.document.addEventListener('click', onClick);
      addTearDown(() => web.document.removeEventListener('click', onClick));

      final cloudStorage = _CloudStorage();
      final bloc = KdbxBloc(
        env: _Env(),
        appDataBloc: AppDataBloc(_Env()),
        analytics: _Analytics(),
        cloudStorageBloc: cloudStorage,
        quickUnlockStorage: _NoBiometrics(),
      );
      final credentials = Credentials(ProtectedValue.fromString('synthetic'));
      final opened = (await tester.runAsync(() async {
        final vault = await KdbxFormat()
            .create(credentials, 'Synthetic', header: KdbxHeader.createV3())
            .save();
        final source = await FileSourceWeb.fromPickedFile(
          _picked(vault, name: stored),
          uuid: 'vault',
        );
        return (await bloc.openFile(source, credentials).last).kdbxOpenedFile;
      }))!;
      final file = opened.kdbxFile;
      file.body.meta.databaseName.set('Changed');

      Future<KdbxOpenedFile>? saving;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<KdbxBloc>.value(value: bloc),
            Provider<CloudStorageBloc>.value(value: cloudStorage),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SaveFileAsDialogButton(
                file: opened,
                includeLocal: true,
                onSave: (future) => saving = future,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(SaveFileAsDialogButton));
      await tester.pumpAndSettle();
      final copy = (await tester.runAsync(() async {
        await tester.tap(find.text(loc.saveAsEntryLocalFile));
        expect((await saving!).fileSource, opened.fileSource);
        final response = await web.window
            .fetch(downloads.single.href.toJS)
            .toDart;
        final bytes = (await response.arrayBuffer().toDart).toDart;
        return KdbxFormat().read(bytes.asUint8List(), credentials);
      }))!;
      await tester.pumpAndSettle();

      expect(downloads.single.download, downloaded);
      expect(copy.body.meta.databaseName.get(), 'Changed');
      expect(find.text(loc.saveAsEntryLocalFile), findsNothing);
      // The browser copy was not saved.
      expect(file.hasChangesToSave, isTrue);
      expect(FileSourceWeb.isStored('vault'), isFalse);
      expect(bloc.fileForKdbxFile(file).fileSource, opened.fileSource);
    });
  }

  testWidgets('a file on this device leads to the unlock screen', (
    tester,
  ) async {
    final picker = FileSelectorPlatform.instance;
    FileSelectorPlatform.instance = _Picker(_picked(bytes));
    addTearDown(() => FileSelectorPlatform.instance = picker);
    final appDataBloc = AppDataBloc(_Env());
    final cloudStorage = _CloudStorage();
    final analytics = _Analytics();
    final bloc = KdbxBloc(
      env: _Env(),
      appDataBloc: appDataBloc,
      analytics: analytics,
      cloudStorageBloc: cloudStorage,
      quickUnlockStorage: _NoBiometrics(),
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Env>.value(value: _Env()),
          Provider<AppData>.value(value: AppData()),
          Provider<AppDataBloc>.value(value: appDataBloc),
          Provider<CloudStorageBloc>.value(value: cloudStorage),
          Provider<Analytics>.value(value: analytics),
          Provider<KdbxBloc>.value(value: bloc),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SelectFileWidget(skipQuickUnlock: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.setupOpen));
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.databaseStorageDevice));
    await tester.pumpAndSettle();

    // The browser reads the file outside of the fake clock.
    final unlockScreen = find.byType(CredentialsScreen);
    for (var i = 0; unlockScreen.evaluate().isEmpty && i < 50; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(unlockScreen, findsOneWidget);
    expect(find.text('my-vault'), findsOneWidget);
    expect(find.text(loc.databaseStorageDevice), findsOneWidget);
    expect(find.text(loc.fileSavedInBrowserOnly), findsOneWidget);
  });
}
