import 'dart:async';

import 'package:authpass/autofill/autofill_identities.dart';
import 'package:authpass/autofill/autofill_mirror.dart';
import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/browser/desktop_browser.dart';
import 'package:authpass/browser/open_files.dart';
import 'package:authpass/browser/page.dart';
import 'package:authpass/browser/pairing.dart';
import 'package:authpass/browser/panel.dart';
import 'package:authpass/browser/presence.dart';
import 'package:authpass/browser/request_screen.dart';
import 'package:authpass/browser/settings.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
// The package only creates new files as KDBX 4.
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_header.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_ui/material_ui.dart' as ui;
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';
import 'package:simple_json_persistence/simple_json_persistence.dart';

final loc = AppLocalizationsEn();

class _Bloc extends Fake implements KdbxBloc {
  _Bloc({bool mac = true})
    : macAutofill = mac
          ? const MacAutofill(appGroup: 'group.test', container: '')
          : null;

  final _files = BehaviorSubject.seeded(OpenedKdbxFiles({}), sync: true);

  @override
  final MacAutofill? macAutofill;

  @override
  final _Mirror autofillMirror = _Mirror();

  @override
  final _Identities autofillIdentities = _Identities();

  int refreshed = 0;

  @override
  Future<void> refreshAutofill() async => refreshed++;

  @override
  final AppDataBloc appDataBloc = _AppData();

  @override
  OpenedKdbxFiles get openedFiles => _files.value;

  @override
  ValueStream<OpenedKdbxFiles> get openedFilesChanged => _files.stream;

  void open(String name, {bool kdbx3 = false, bool autofill = true}) {
    final file = KdbxFormat().create(
      Credentials(ProtectedValue.fromString('synthetic')),
      name,
      header: kdbx3 ? KdbxHeader.createV3() : null,
    );
    addTearDown(file.dispose);
    final source = FileSourceLocal(
      FileSourceLocal.localFile('${name.toLowerCase()}.kdbx'),
      uuid: name,
    );
    _files.add(
      OpenedKdbxFiles({
        for (final MapEntry(:key, :value) in openedFiles.entries) ...{
          key: value,
        },
        source: KdbxOpenedFile(
          fileSource: source,
          openedFile: OpenedFile.fromFileSource(
            source,
            name,
            (b) => b.autofillEnabled = autofill,
          ),
          kdbxFile: file,
          kdbxFileContent: FileContent(Uint8List(0)),
        ),
      }),
    );
  }

  @override
  Future<KdbxOpenedFile> updateOpenedFile(
    KdbxOpenedFile file,
    OpenedFileUpdater updater,
  ) async {
    final updated = KdbxOpenedFile(
      fileSource: file.fileSource,
      openedFile: file.openedFile.rebuild(updater),
      kdbxFile: file.kdbxFile,
      kdbxFileContent: file.kdbxFileContent,
    );
    _files.add(
      OpenedKdbxFiles({
        for (final MapEntry(:key, :value) in openedFiles.entries) ...{
          key: key == file.fileSource ? updated : value,
        },
      }),
    );
    return updated;
  }
}

class _AppData extends Fake implements AppDataBloc {
  @override
  final SimpleJsonPersistenceWithDefault<AppData> store = _Store();
}

class _Store extends Fake implements SimpleJsonPersistenceWithDefault<AppData> {
  @override
  AppData? get cachedValue => null;

  @override
  Stream<AppData> get onValueChanged => const Stream.empty();
}

class _Mirror extends Fake implements AutofillMirror {
  int seconds = MacAutofill.defaultReuseSeconds;
  bool writable = true;

  @override
  Future<int> reuseSeconds() async => seconds;

  @override
  Future<void> setReuseSeconds(int seconds) async {
    if (!writable) {
      throw const FormatException();
    }
    this.seconds = seconds;
  }
}

class _Identities extends Fake implements AutofillIdentities {
  bool on = false;
  int opened = 0;

  @override
  Future<bool?> isEnabled() async => on;

  @override
  Future<bool> requestEnable() async => on = true;

  @override
  Future<void> openSettings() async => opened++;
}

void main() {
  late _Bloc bloc;
  late PreviewVisibility visible;
  late List<String> calls;

  setUp(() {
    calls = [];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(demoChannel, (call) async {
      calls.add(call.method);
      return call.method == 'hostStatus' ? 'installed' : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(demoChannel, null));
  });

  /// The page with [open] databases, on a Mac unless [mac] is false.
  Future<Demo?> show(
    WidgetTester tester, {
    bool mac = true,
    bool chrome = false,
    bool on = false,
    bool shown = true,
    void Function(_Bloc)? open,
    Stream<AppData>? preferences,
  }) async {
    bloc = _Bloc(mac: mac)..autofillIdentities.on = on;
    (open ?? (bloc) => bloc.open('Personal'))(bloc);
    final files = OpenFiles(bloc);
    Demo? demo;
    if (chrome) {
      demo = Demo('run', 'https://login.example.com', files, configured: true);
      addTearDown(demo.dispose);
      files.watch(onFiles: demo.filesChanged, onContents: demo.contentsChanged);
    }
    visible = PreviewVisibility(shown);
    addTearDown(visible.dispose);
    await tester.pumpWidget(
      ChromePanel(demo, visible, files: files, appDataChanged: preferences),
    );
    await tester.pumpAndSettle();
    return demo;
  }

  /// A Mac where Chrome may use Personal and Work, but not Family.
  Future<Demo> paired(WidgetTester tester, {bool on = true}) async {
    bloc = _Bloc()..autofillIdentities.on = on;
    final files = OpenFiles(bloc);
    final demo = Demo(
      'run',
      'https://login.example.com',
      files,
      configured: true,
    );
    addTearDown(demo.dispose);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    await tester.runAsync(() async {
      bloc
        ..open('Personal')
        ..open('Work');
      for (final file in bloc.openedFiles.values.toList()) {
        await file.kdbxFile.save();
      }
      final scope = files.available.toSet();
      expect(scope, hasLength(2));
      messenger.setMockMethodCallHandler(demoChannel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'restore' => {
            'app': 'paired',
            'scope': scope.map((db) => db.name).join(','),
            'files': files.identity(scope),
            'frequency': 'recent',
            'configured': 'true',
          },
          'authenticate' => true,
          'elapsed' => 0,
          'hostStatus' => 'installed',
          // The Keychain refuses to store anything.
          'update' => false,
          _ => null,
        };
      });
      await demo.restore();
      bloc.open('Family');
      await bloc.openedFiles.values.last.kdbxFile.save();
    });
    files.watch(onFiles: demo.filesChanged, onContents: demo.contentsChanged);
    expect(demo.profile!.scope, hasLength(2));
    visible = PreviewVisibility(true);
    addTearDown(visible.dispose);
    await tester.pumpWidget(ChromePanel(demo, visible, files: files));
    await tester.pumpAndSettle();
    return demo;
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  String safari(String status) => 'Safari and other apps · $status';

  testWidgets('A Mac without Chrome shows only its own part', (tester) async {
    await show(
      tester,
      on: true,
      open: (bloc) => bloc
        ..open('Personal')
        ..open('Old', kdbx3: true)
        ..open('Off', autofill: false),
    );
    expect(find.text(safari('Ready')), findsOneWidget);
    expect(find.textContaining('Needs KDBX 4. Upgrade it'), findsOneWidget);
    // Without Chrome, a switch for the old one would do nothing.
    expect(find.byType(ui.Switch), findsNWidgets(2));
    expect(find.text(loc.autofillDatabaseOff), findsOneWidget);
    expect(find.text(loc.macAutofillOn), findsOneWidget);
    expect(find.textContaining('Chrome'), findsNothing);
    // Nothing asks for the helper of Chrome.
    expect(calls, isEmpty);

    await tap(tester, find.text('Off · off.kdbx'));
    expect(find.text(safari('Ready')), findsNWidgets(2));
    expect(find.text(loc.autofillDatabaseOff), findsNothing);
  });

  testWidgets('Without the Mac extension only Chrome is there', (tester) async {
    await show(tester, mac: false, chrome: true);
    expect(find.textContaining('Safari'), findsNothing);
    expect(find.text(loc.chromeConnect), findsOneWidget);
    expect(find.text('Personal · personal.kdbx'), findsOneWidget);
  });

  testWidgets('Turning it on for the Mac gives Chrome nothing', (tester) async {
    final demo = await show(tester, chrome: true);
    expect(find.text(loc.macAutofillOff), findsOneWidget);
    expect(find.text(safari(loc.autofillSystemOff)), findsOneWidget);
    expect(find.text(loc.macAutofillReuseTitle), findsNothing);

    await tap(tester, find.text(loc.macAutofillTurnOn));
    expect(bloc.autofillIdentities.on, isTrue);
    expect(find.text(loc.macAutofillOn), findsOneWidget);
    expect(find.text(safari('Ready')), findsOneWidget);
    expect(demo!.profile, isNull);
    expect(demo.states, isEmpty);
    expect(find.text(loc.chromeConnect), findsOneWidget);
    expect(calls.toSet(), {'hostStatus'});

    await tap(tester, find.text(loc.macAutofillSystemSettings));
    expect(bloc.autofillIdentities.opened, 1);
  });

  testWidgets('Turning it on for the Mac adds nothing to a paired Chrome', (
    tester,
  ) async {
    final demo = await paired(tester, on: false);
    final scope = demo.profile!.scope;
    await tap(tester, find.text(loc.macAutofillTurnOn));
    expect(find.text(safari('Ready')), findsNWidgets(3));
    expect(find.text('Chrome · Ready'), findsNWidgets(2));
    expect(find.text('Chrome · Not allowed'), findsOneWidget);
    expect(demo.profile!.scope, scope);
    expect(demo.locked, isTrue);
    expect(calls, isNot(contains('update')));
    expect(calls, isNot(contains('authenticate')));
  });

  testWidgets('A locked AuthPass does not claim that Safari has nothing', (
    tester,
  ) async {
    await paired(tester);
    // Locking closes every file, but keeps the encrypted copies.
    bloc._files.add(OpenedKdbxFiles({}));
    await tester.pumpAndSettle();
    expect(find.textContaining('Not open in AuthPass'), findsNWidgets(2));
    expect(find.textContaining('Safari and other apps ·'), findsNothing);
  });

  testWidgets('A closed database is off in Safari if everything is', (
    tester,
  ) async {
    await paired(tester, on: false);
    bloc._files.add(OpenedKdbxFiles({}));
    await tester.pumpAndSettle();
    expect(find.text(safari(loc.autofillSystemOff)), findsNWidgets(2));
  });

  testWidgets('A broken pairing is not called ready', (tester) async {
    final demo = await paired(tester);
    expect(find.text('Chrome · Ready'), findsNWidgets(2));
    await demo.remove(demo.profile!.scope.last);
    await tester.pumpAndSettle();
    expect(demo.storageError, isTrue);
    expect(find.text(loc.chromePairingUnavailable), findsOneWidget);
    expect(find.textContaining('Chrome · '), findsNothing);
    expect(find.text(loc.chromeRemoveDatabase), findsNothing);
    expect(find.text(safari('Ready')), findsNWidgets(3));
  });

  testWidgets('A request from Chrome is in view, wherever the page was left', (
    tester,
  ) async {
    final demo = await paired(tester);
    await tester.ensureVisible(find.text(loc.chromeDisconnect));
    await tester.pumpAndSettle();
    visible.value = false;
    await tester.pumpAndSettle();
    unawaited(demo.requestUnlock());
    visible.value = true;
    await tester.pumpAndSettle();
    expect(find.text(loc.chromeUnlock).hitTestable(), findsOneWidget);
  });

  testWidgets('Whoever comes from Chrome to pair it sees that first', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 700);
    addTearDown(tester.view.reset);
    final demo = (await show(tester, chrome: true))!;
    final pair = find.text(loc.chromePair).hitTestable();
    expect(pair, findsNothing);
    expect(demo.askForPairing(), isTrue);
    await tester.pumpAndSettle();
    expect(pair, findsOneWidget);
    // Only this time.
    visible.value = false;
    await tester.pumpAndSettle();
    visible.value = true;
    await tester.pumpAndSettle();
    expect(pair, findsNothing);
  });

  testWidgets('says what a database needs before Chrome can be paired', (
    tester,
  ) async {
    // It was never saved.
    await show(tester, mac: false, chrome: true);
    expect(find.text(loc.chromeDatabaseUnsaved), findsOneWidget);
    await tap(tester, find.text('Personal · personal.kdbx'));
    expect(find.text(loc.chromeTurnOnFirst), findsOneWidget);
    expect(find.text(loc.chromeOpenFirst), findsNothing);
  });

  testWidgets('follows System Settings, but only while it is open', (
    tester,
  ) async {
    await show(tester, shown: false);
    // The page is built when AuthPass starts.
    expect(bloc.refreshed, 0);
    visible.value = true;
    await tester.pumpAndSettle();
    expect(find.text(loc.macAutofillOff), findsOneWidget);

    bloc.autofillIdentities.on = true;
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(loc.macAutofillOn), findsOneWidget);
  });

  testWidgets('The time until Touch ID is asked again can be chosen', (
    tester,
  ) async {
    await show(tester, on: true);
    expect(find.text(loc.macAutofillSafariHelp), findsOneWidget);
    await tap(tester, find.text('1 minute'));
    await tester.tap(find.text(loc.reuseDisabled).last);
    await tester.pumpAndSettle();
    expect(bloc.autofillMirror.seconds, 0);
    expect(find.text(loc.reuseDisabled), findsOneWidget);

    bloc.autofillMirror.writable = false;
    await tap(tester, find.text(loc.reuseDisabled));
    await tester.tap(find.text('5 minutes').last);
    await tester.pumpAndSettle();
    expect(find.text(loc.timeoutUpdateFailed), findsOneWidget);
    // It shows what is stored.
    expect(find.text(loc.reuseDisabled), findsOneWidget);
  });

  testWidgets('The time can be chosen with the keyboard', (tester) async {
    await show(tester, on: true);
    for (var i = 0; ; i++) {
      expect(i, lessThan(10), reason: 'Tab never reaches the choice');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus!.context!;
      if (focused.findAncestorWidgetOfExactType<ui.DropdownButton<int>>() !=
          null) {
        break;
      }
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(bloc.autofillMirror.seconds, 300);
  });

  testWidgets('fits a narrow window with large text', (tester) async {
    tester.view.physicalSize = const Size(360, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final preferences = StreamController<AppData>();
    addTearDown(preferences.close);
    preferences.add(AppData((b) => b.themeFontSizeFactor = 2));
    // An overflow fails the test.
    await show(
      tester,
      chrome: true,
      preferences: preferences.stream,
      open: (bloc) => bloc
        ..open('Personal')
        ..open('Old', kdbx3: true),
    );
    await tap(tester, find.text(loc.macAutofillTurnOn));
    await tap(tester, find.text('1 minute'));
    await tester.tap(find.text('30 seconds').last);
    await tester.pumpAndSettle();
    expect(bloc.autofillMirror.seconds, 30);
  });

  group('Preferences', () {
    Future<void> tile(
      WidgetTester tester, {
      required bool mac,
      required bool? chrome,
    }) async {
      bloc = _Bloc(mac: mac)..open('Personal');
      final app = Provider<KdbxBloc>.value(
        value: bloc,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: AutofillSettingsTile()),
        ),
      );
      await tester.pumpWidget(
        switch (chrome) {
          null => app,
          final works => BrowserSettings(
            open: works ? () => calls.add('open') : null,
            failed: !works,
            child: app,
          ),
        },
      );
      await tester.pumpAndSettle();
    }

    testWidgets('has nothing where AutoFill has nothing to set', (
      tester,
    ) async {
      await tile(tester, mac: false, chrome: null);
      expect(find.byType(ListTile), findsNothing);
    });

    testWidgets('names what the page is about', (tester) async {
      await tile(tester, mac: true, chrome: true);
      final firefox = DesktopBrowser.firefox.available;
      expect(
        find.text(
          firefox ? loc.autofillPageMacBrowsers : loc.autofillPageMacChrome,
        ),
        findsOneWidget,
      );
      await tester.tap(find.byType(ListTile));
      expect(calls, ['open']);
      await tile(tester, mac: false, chrome: true);
      expect(
        find.text(firefox ? loc.autofillPageBrowsers : loc.autofillPageChrome),
        findsOneWidget,
      );
      await tile(tester, mac: false, chrome: false);
      expect(find.text(chromeUnavailable(loc)), findsOneWidget);
      expect(tester.widget<ListTile>(find.byType(ListTile)).enabled, isFalse);
    });

    testWidgets('opens and closes the page on a Mac without Chrome', (
      tester,
    ) async {
      await tile(tester, mac: true, chrome: null);
      expect(find.text(loc.autofillPageMac), findsOneWidget);
      await tester.tap(find.byType(ListTile));
      await tester.pumpAndSettle();
      expect(find.byType(AutofillPage), findsOneWidget);
      expect(find.text(loc.macAutofillOff), findsOneWidget);
      expect(find.textContaining('Chrome'), findsNothing);
      await tester.tap(find.byTooltip(loc.chromeBack));
      await tester.pumpAndSettle();
      expect(find.byType(AutofillPage), findsNothing);
      expect(find.byType(ListTile), findsOneWidget);
    });

    testWidgets('says why Chrome is missing if it should be there', (
      tester,
    ) async {
      await tile(tester, mac: true, chrome: false);
      await tester.tap(find.byType(ListTile));
      await tester.pumpAndSettle();
      expect(find.text(loc.macAutofillOff), findsOneWidget);
      expect(find.text(chromeUnavailable(loc)), findsOneWidget);
    });
  });
}
