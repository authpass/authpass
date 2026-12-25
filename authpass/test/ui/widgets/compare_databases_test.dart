import 'dart:async';
import 'dart:typed_data';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/screens/compare_databases_screen.dart';
import 'package:authpass/ui/widgets/compare_databases.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';

import '../../util/kdbx3_fixture.dart';

typedef _Read = Future<KdbxFile?> Function();

class _Bloc extends Fake implements KdbxBloc {
  final changed = BehaviorSubject<OpenedKdbxFiles>.seeded(OpenedKdbxFiles({}));
  late _Read read;
  final passwords = <(String, Uint8List?)>[];
  late _Read readWithPassword;

  @override
  int lockEpoch = 0;

  void show(List<KdbxOpenedFile> files) => changed.add(
    OpenedKdbxFiles({
      for (final file in files) ...{
        file.fileSource: file,
      },
    }),
  );

  @override
  OpenedKdbxFiles get openedFiles => changed.value;

  @override
  ValueStream<OpenedKdbxFiles> get openedFilesChanged => changed.stream;

  @override
  Future<KdbxFile?> readForComparison(
    Uint8List bytes, {
    required KdbxFile open,
  }) => read();

  @override
  Future<KdbxFile?> readForComparisonWithPassword(
    Uint8List bytes, {
    required String password,
    Uint8List? keyFile,
  }) {
    passwords.add((password, keyFile));
    return readWithPassword();
  }
}

void main() {
  final loc = AppLocalizationsEn();
  final format = KdbxFormat();
  final navigator = GlobalKey<NavigatorState>();
  final bytes = Uint8List(1);
  late Uint8List stored;
  late _Bloc bloc;
  late KdbxOpenedFile open;
  late KdbxFile picked;
  late AndroidCredentialLock lock;
  var pickedFiles = 0;
  Object? pickError;

  KdbxOpenedFile opened(String name, KdbxFile file) {
    final source = FileSourceLocal(
      FileSourceLocal.localFile('/data/$name.kdbx'),
      uuid: name,
    );
    return KdbxOpenedFile(
      fileSource: source,
      openedFile: OpenedFile(
        (b) => b
          ..lastOpenedAt = DateTime.utc(2026)
          ..uuid = name
          ..sourceType = OpenedFilesSourceType.Local
          ..sourcePath = source.displayPath
          ..name = name,
      ),
      kdbxFile: file,
      kdbxFileContent: FileContent(Uint8List(0)),
    );
  }

  setUpAll(() async {
    await initializeDateFormatting('en');
    stored = await createKdbx3Fixture();
  });

  setUp(() async {
    open = opened(
      'Private',
      await format.read(stored, kdbx3FixtureCredentials()),
    );
    picked = await format.read(stored, kdbx3FixtureCredentials());
    lock = AndroidCredentialLock();
    pickedFiles = 0;
    pickError = null;
    bloc = _Bloc()
      ..show([open])
      ..read = (() async => picked)
      ..readWithPassword = () async => picked;
  });

  tearDown(() {
    bloc.changed.close();
    lock.dispose();
  });

  KdbxEntry loginIn(KdbxFile file) => file.body.rootGroup
      .getAllEntries()
      .singleWhere((entry) => entry.label == 'Login');

  /// Taps on the action, like in the screen of the open file.
  Future<void> compare(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<KdbxBloc>.value(value: bloc),
          Provider<FormatUtils>.value(value: FormatUtils(locale: 'en')),
          Provider<CommonFields>.value(value: CommonFields(loc)),
          ListenableProvider<AndroidCredentialLock?>.value(value: lock),
        ],
        child: MaterialApp(
          navigatorKey: navigator,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => compareWithAnotherDatabase(
                  context,
                  kdbxBloc: bloc,
                  file: open,
                  runWithProgress: (task, label) => task(),
                  pickFile: (context) async {
                    pickedFiles++;
                    if (pickError case final error?) {
                      throw error;
                    }
                    return (name: 'backup.kdbx', bytes: bytes);
                  },
                ),
                child: const Text('compare'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('compare'));
    await tester.pumpAndSettle();
  }

  final screen = find.byType(CompareDatabasesScreen);

  /// Like Android, if the open database has unsaved changes.
  void lockAndKeepFiles() {
    lock.reset(forFilePicker: false, hasVault: true);
    bloc.lockEpoch++;
  }

  /// Completes once the [file] was disposed.
  Future<void> disposed(KdbxFile file) => file.dirtyObjectsChanged.drain();

  testWidgets('lists the differences, and the other way round', (
    tester,
  ) async {
    for (final file in [open.kdbxFile, picked]) {
      // The icon of the fixture is not a real image.
      loginIn(file).customIcon = null;
    }
    loginIn(open.kdbxFile).setString(
      KdbxKeyCommon.PASSWORD,
      ProtectedValue.fromString('newest synthetic'),
    );
    await compare(tester);
    expect(pickedFiles, 1);
    expect(screen, findsOneWidget);
    expect(find.text('backup.kdbx'), findsOneWidget);
    expect(find.text('Private'), findsOneWidget);
    expect(find.text(loc.compareDatabasesCount(1)), findsOneWidget);
    expect(find.text(loc.comparisonChangedEntries(1)), findsOneWidget);
    expect(find.textContaining('synthetic'), findsNothing);

    String shown() => tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.textSpan?.toPlainText() ?? text.data)
        .join('\n');
    await tester.tap(find.byTooltip(loc.entryFieldActionRevealField));
    await tester.pumpAndSettle();
    expect(shown(), contains('New:  newest synthetic\nOld:  new password'));

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('backup.kdbx'), lessThan(top('Private')));
    await tester.tap(find.byTooltip(loc.compareDatabasesSwap));
    await tester.pumpAndSettle();
    expect(top('Private'), lessThan(top('backup.kdbx')));
    expect(shown(), contains('New:  new password\nOld:  newest synthetic'));
  });

  testWidgets('says that there are no differences', (tester) async {
    await compare(tester);
    expect(find.text(loc.compareDatabasesNoDifferencesTitle), findsOneWidget);
    expect(find.text(loc.compareDatabasesNotCompared), findsOneWidget);
  });

  testWidgets('says that there is nothing in common', (tester) async {
    picked = format.create(kdbx3FixtureCredentials(), 'Synthetic');
    await compare(tester);
    expect(
      find.text(loc.compareDatabasesNothingInCommonTitle),
      findsOneWidget,
    );
    expect(find.text(loc.compareDatabasesEntries('Private')), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    expect(find.text(loc.compareDatabasesNoDifferencesTitle), findsNothing);
  });

  testWidgets('offers the other open databases', (tester) async {
    bloc.show([open, opened('Family', picked)]);
    await compare(tester);
    expect(pickedFiles, 0);
    expect(find.text(loc.compareDatabasesChoose('Private')), findsOneWidget);
    expect(find.text(loc.compareDatabasesChooseFile), findsOneWidget);

    await tester.tap(find.text('Family'));
    await tester.pumpAndSettle();
    expect(pickedFiles, 0);
    expect(screen, findsOneWidget);
    expect(find.text(loc.compareDatabasesNoDifferencesTitle), findsOneWidget);
  });

  testWidgets('can choose a file while others are open', (tester) async {
    bloc.show([open, opened('Family', picked)]);
    await compare(tester);
    await tester.tap(find.text(loc.compareDatabasesChooseFile));
    await tester.pumpAndSettle();
    expect(pickedFiles, 1);
    expect(find.text('backup.kdbx'), findsOneWidget);
  });

  group('with another password', () {
    setUp(() => bloc.read = () async => throw KdbxInvalidKeyException());

    Future<void> submit(WidgetTester tester, String password) async {
      await tester.enterText(find.byType(TextFormField), password);
      await tester.tap(find.text(loc.compareDatabasesCompare));
      await tester.pumpAndSettle();
    }

    testWidgets('asks until it is right', (tester) async {
      await compare(tester);
      expect(
        find.text(loc.compareDatabasesPasswordTitle('backup.kdbx')),
        findsOneWidget,
      );
      bloc.readWithPassword = () async => throw KdbxInvalidKeyException();
      await submit(tester, 'wrong');
      expect(find.text(loc.masterPasswordIncorrectValidator), findsOneWidget);
      expect(screen, findsNothing);

      bloc.readWithPassword = () async => picked;
      await tester.tap(find.text(loc.useKeyFile));
      await tester.pumpAndSettle();
      await submit(tester, 'right');
      expect(bloc.passwords, [('wrong', null), ('right', bytes)]);
      expect(screen, findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('can be canceled while the file is read', (tester) async {
      final reading = Completer<KdbxFile?>();
      await compare(tester);
      bloc.readWithPassword = () => reading.future;
      await tester.tap(find.text(loc.compareDatabasesCompare));
      await tester.pump();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      reading.complete(picked);
      await tester.pumpAndSettle();
      expect(screen, findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('forgets what was entered when the app is locked', (
      tester,
    ) async {
      final reading = Completer<KdbxFile?>();
      await compare(tester);
      bloc.readWithPassword = () => reading.future;
      await tester.enterText(find.byType(TextFormField), 'synthetic');
      await tester.tap(find.text(loc.compareDatabasesCompare));
      await tester.pump();
      lockAndKeepFiles();
      reading.complete(picked);
      await tester.pumpAndSettle();
      expect(screen, findsNothing);
      expect(find.text('synthetic'), findsNothing);
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('reports a key file which cannot be read', (tester) async {
      await compare(tester);
      pickError = Exception('synthetic path');
      await tester.tap(find.text(loc.useKeyFile));
      await tester.pumpAndSettle();
      expect(screen, findsNothing);
      expect(find.text(loc.compareDatabasesErrorTitle), findsOneWidget);
      expect(find.textContaining('synthetic'), findsNothing);
      // Only one error dialog can be open at a time, also across tests.
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
    });

    testWidgets('can be tried again after something covered it', (
      tester,
    ) async {
      final reading = Completer<KdbxFile?>();
      await compare(tester);
      bloc.readWithPassword = () => reading.future;
      await tester.tap(find.text(loc.compareDatabasesCompare));
      await tester.pump();
      unawaited(
        navigator.currentState!.push<void>(
          DialogRoute(
            context: navigator.currentContext!,
            builder: (_) => const Text('above'),
          ),
        ),
      );
      await tester.pump();
      reading.complete(picked);
      await tester.pump();
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(screen, findsNothing);

      // Read outside of the fake time, however long this machine needs.
      final again = await tester.runAsync(
        () => format.read(stored, kdbx3FixtureCredentials()),
      );
      bloc.readWithPassword = () async => again;
      await tester.tap(find.text(loc.compareDatabasesCompare));
      await tester.pumpAndSettle();
      expect(screen, findsOneWidget);
    });

    testWidgets('reports a file which cannot be read', (tester) async {
      await compare(tester);
      bloc.readWithPassword = () async =>
          throw KdbxCorruptedFileException('synthetic content');
      final logged = <String>[];
      final log = Logger.root.onRecord.listen(
        (record) => logged.add('$record ${record.error}'),
      );
      addTearDown(log.cancel);
      await submit(tester, 'right');
      expect(screen, findsNothing);
      expect(find.text(loc.compareDatabasesErrorTitle), findsOneWidget);
      // The text of the dialog can end up in the log and in error reports.
      for (final secret in ['synthetic', 'backup', 'Private', 'right']) {
        expect(find.textContaining(secret), findsNothing);
        expect(logged.join('\n'), isNot(contains(secret)));
      }
      expect(logged, isNotEmpty);
      // Only one error dialog can be open at a time, also across tests.
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
    });
  });

  testWidgets('does nothing if the app was locked while reading', (
    tester,
  ) async {
    bloc.read = () async => null;
    await compare(tester);
    expect(screen, findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  });

  group('closes', () {
    testWidgets('and drops only the chosen file', (tester) async {
      var openDropped = false;
      var pickedDropped = false;
      unawaited(disposed(open.kdbxFile).then((_) => openDropped = true));
      unawaited(disposed(picked).then((_) => pickedDropped = true));
      await compare(tester);
      expect(pickedDropped, isFalse);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(screen, findsNothing);
      expect(pickedDropped, isTrue);
      expect(openDropped, isFalse);
    });

    testWidgets('together with an open database', (tester) async {
      await compare(tester);
      bloc.show([]);
      await tester.pumpAndSettle();
      expect(screen, findsNothing);
      expect(find.text('compare'), findsOneWidget);
    });

    testWidgets('when a lock replaces all screens', (tester) async {
      await compare(tester);
      bloc.show([]);
      unawaited(
        navigator.currentState!.pushAndRemoveUntil<void>(
          MaterialPageRoute(builder: (_) => const Text('locked')),
          (_) => false,
        ),
      );
      await tester.pumpAndSettle();
      expect(screen, findsNothing);
      expect(find.text('locked'), findsOneWidget);
    });

    testWidgets('when a lock keeps the open database', (tester) async {
      var pickedDropped = false;
      unawaited(disposed(picked).then((_) => pickedDropped = true));
      await compare(tester);
      lockAndKeepFiles();
      await tester.pumpAndSettle();
      expect(screen, findsNothing);
      expect(pickedDropped, isTrue);
    });

    testWidgets('when locked just before it is built', (tester) async {
      var pickedDropped = false;
      unawaited(disposed(picked).then((_) => pickedDropped = true));
      final reading = Completer<KdbxFile?>();
      bloc.read = () => reading.future;
      await compare(tester);
      reading.complete(picked);
      // Pushes the screen, but does not build it yet.
      await tester.idle();
      expect(screen, findsNothing);
      lockAndKeepFiles();
      await tester.pump();
      expect(pickedDropped, isTrue);
      expect(find.text(loc.compareDatabasesNoDifferencesTitle), findsNothing);
      await tester.pumpAndSettle();
      expect(screen, findsNothing);
      expect(find.text('compare'), findsOneWidget);
    });

    testWidgets('but not when something else changes', (tester) async {
      await compare(tester);
      bloc.show([open, opened('Family', picked)]);
      await tester.pumpAndSettle();
      expect(screen, findsOneWidget);
    });
  });
}
