import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/browser/desktop_browser.dart';
import 'package:authpass/browser/main.dart' show ChromeWorkspace;
import 'package:authpass/browser/open_files.dart';
import 'package:authpass/browser/pairing.dart';
import 'package:authpass/browser/panel.dart';
import 'package:authpass/browser/pictures.dart';
import 'package:authpass/browser/presence.dart';
import 'package:authpass/browser/request_screen.dart';
import 'package:authpass/browser/sample_files.dart';
import 'package:authpass/browser/settings.dart';
import 'package:autofill_shared/human_autofill_matcher.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_ui/material_ui.dart' as ui;
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';

class _Bloc extends Fake implements KdbxBloc {
  final _files = BehaviorSubject.seeded(OpenedKdbxFiles({}));

  @override
  MacAutofill? get macAutofill => null;

  @override
  Future<void> refreshAutofill() async {}

  @override
  OpenedKdbxFiles get openedFiles => _files.value;
  set openedFiles(OpenedKdbxFiles files) => _files.add(files);

  @override
  ValueStream<OpenedKdbxFiles> get openedFilesChanged => _files.stream;

  List<KdbxFile> openedFilesKdbxOf(OpenedKdbxFiles files) => [
    for (final opened in files.values) ...[opened.kdbxFile],
  ];

  Future<void> publish(
    KdbxFile file, {
    String uuid = 'source',
    String path = 'sample.kdbx',
    bool enabled = true,
  }) async {
    final source = FileSourceLocal(
      FileSourceLocal.localFile(path),
      uuid: uuid,
    );
    final content = FileContent(await file.save());
    openedFiles = OpenedKdbxFiles({
      source: KdbxOpenedFile(
        fileSource: source,
        openedFile: OpenedFile.fromFileSource(
          source,
          'Same name',
          (b) => b.autofillEnabled = enabled,
        ),
        kdbxFile: file,
        kdbxFileContent: content,
      ),
    });
  }
}

OpenedKdbxFiles together(OpenedKdbxFiles a, OpenedKdbxFiles b) =>
    OpenedKdbxFiles(Map.fromEntries([...a.entries, ...b.entries]));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  KdbxFile sample() {
    final file = KdbxFormat().create(
      Database.personal.credentials,
      'Same name',
    );
    addTearDown(file.dispose);
    return file;
  }

  test('chooser matches additional URLs and skips protected previews', () {
    final matcher = HumanAutofillMatcher(
      frameOrigin: 'https://login.example.com:8443',
    );
    final file = sample();
    final root = file.body.rootGroup;
    final entry = KdbxEntry.create(file, root)
      ..setString(KdbxKeyCommon.USER_NAME, PlainValue('synthetic'))
      ..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('demo'))
      ..setString(
        KdbxKeyCommon.URL,
        ProtectedValue.fromString('login.example.com:8443'),
      )
      ..setString(
        KdbxKey('KP2A_URL_1'),
        PlainValue('accounts.example.com:8443'),
      );
    root.addEntry(entry);
    expect(searchableEntries(root), [entry]);
    expect(matchingUrl(matcher, entry), 'accounts.example.com:8443');
    entry.setString(KdbxKey('KP2A_URL2'), PlainValue('login.example.com:8443'));
    expect(matchingUrl(matcher, entry), 'login.example.com:8443');
    // There is nothing to fill without a password.
    for (final empty in [PlainValue(''), ProtectedValue.fromString('')]) {
      entry.setString(KdbxKeyCommon.PASSWORD, empty);
      expect(searchableEntries(root), isEmpty);
    }
    entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('demo'));
    expect(searchableEntries(root), [entry]);
    entry.setString(
      KdbxKeyCommon.USER_NAME,
      ProtectedValue.fromString('hidden'),
    );
    expect(searchableEntries(root), isEmpty);
  });

  test('a grant follows the saved source and root, never its label', () async {
    final bloc = _Bloc();
    final files = OpenFiles(bloc);
    final original = sample();
    await bloc.publish(original);
    final grant = files.available.single;
    expect(await files.open(grant), same(original));
    await bloc.publish(original, uuid: 'other', path: 'copies/sample.kdbx');
    expect(await files.open(grant), isNull);
    // Choosing the same file again only gives it another ID.
    await bloc.publish(original, uuid: 'other');
    expect(await files.open(grant), same(original));
    await bloc.publish(sample());
    expect(grant.label, 'Same name · sample.kdbx');
    expect(files.available.single.label, grant.label);
    expect(files.available.single, isNot(grant));
    expect(await files.open(grant), isNull);
    await bloc.publish(original, enabled: false);
    expect(files.available, isEmpty);
    await bloc.publish(original);
    expect(files.resolve(grant.name), grant);
    original.body.rootGroup.name.set('changed');
    expect(files.current({grant: original}), isFalse);
    expect(files.available, isEmpty);
  });

  test('only databases with the same name show an identifier', () async {
    final bloc = _Bloc();
    final files = OpenFiles(bloc);
    await bloc.publish(sample());
    final first = bloc.openedFiles;
    await bloc.publish(sample(), uuid: 'other');
    bloc.openedFiles = together(first, bloc.openedFiles);
    final labels = files.available.map((db) => db.label).toSet();
    expect(labels, hasLength(2));
    expect(labels, everyElement(startsWith('Same name · sample.kdbx · ')));
  });

  test(
    'lock drops borrowed files and closing the vault cancels a pending fill',
    () async {
      final bloc = _Bloc();
      final files = OpenFiles(bloc);
      final file = sample();
      await bloc.publish(file);
      final grant = files.available.single;
      final channel = demoChannel;
      addTearDown(() => demoChannel = channel);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'restore':
            return {
              'scope': grant.name,
              'app': 'paired',
              'frequency': 'recent',
              'files': files.identity({grant}),
              'configured': 'true',
            };
          case 'authenticate':
            return true;
          case 'elapsed':
            return 0;
          case 'update':
            // The pairing had no name for the database yet.
            return true;
          default:
            fail('Unexpected method');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final demo = Demo(
        'run',
        'https://login.example.com:8443',
        files,
        configured: true,
      );
      addTearDown(demo.dispose);
      final opened = bloc.openedFiles;
      final empty = OpenedKdbxFiles({});
      bloc.openedFiles = empty;
      await demo.restore();
      expect(demo.locked, isTrue);
      expect(demo.available, isEmpty);
      final waiting = demo.requestUnlock();
      // Another database does not help, but it does not hurt either.
      await bloc.publish(sample(), uuid: 'other');
      demo.filesChanged();
      bloc.openedFiles = empty;
      demo.filesChanged();
      expect(demo.requestedUnlock, isTrue);
      expect(demo.ready, isFalse);
      bloc.openedFiles = opened;
      demo.filesChanged();
      expect(demo.ready, isTrue);
      expect(demo.requestedUnlock, isTrue);
      expect(await demo.unlock(), isTrue);
      expect(await waiting, isTrue);
      demo.lock();
      final cancelled = demo.requestUnlock();
      bloc.openedFiles = empty;
      demo.filesChanged();
      expect(await cancelled, isFalse);
      bloc.openedFiles = opened;
      expect(await files.open(grant), same(file));
      expect(await demo.unlock(), isTrue);
      final request = Request(demo.origin, 'both', []);
      demo.pending = request;
      bloc.openedFiles = OpenedKdbxFiles({});
      demo.filesChanged();
      expect(request.cancelled, isTrue);
      expect(await request.choice.future, isNull);
      expect(demo.locked, isTrue);
      expect(await demo.unlock(), isFalse);
      expect(demo.profile!.scope, {grant});
      expect(demo.fileError, isTrue);
      bloc.openedFiles = opened;
      demo.filesChanged();
      expect(demo.fileError, isFalse);
    },
  );

  test('asks to unlock once all paired vaults are open', () async {
    final bloc = _Bloc();
    final files = OpenFiles(bloc);
    await bloc.publish(sample());
    final first = bloc.openedFiles;
    await bloc.publish(sample(), uuid: 'other', path: 'other.kdbx');
    final both = together(first, bloc.openedFiles);
    bloc.openedFiles = both;
    final scope = files.available.toSet();
    expect(scope, hasLength(2));
    var asked = 0;
    final channel = demoChannel;
    addTearDown(() => demoChannel = channel);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'restore':
          return {
            'scope': scope.map((db) => db.name).join(','),
            'app': 'paired',
            'frequency': 'recent',
            'files': files.identity(scope),
            'configured': 'true',
          };
        case 'authenticate':
          asked++;
          return true;
        case 'elapsed':
          return 0;
        default:
          return true;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final demo = Demo(
      'run',
      'https://login.example.com:8443',
      files,
      configured: true,
    );
    addTearDown(demo.dispose);
    final closed = OpenedKdbxFiles({});
    void open(OpenedKdbxFiles now) {
      bloc.openedFiles = now;
      demo.filesChanged();
    }

    open(closed);
    await demo.restore();
    expect(demo.profile!.scope, scope);

    // AuthPass just started for this request.
    final waiting = demo.requestUnlock('https://shop.example');
    await demo.unlockFor(waiting);
    open(first);
    await pumpEventQueue();
    expect(demo.ready, isTrue);
    expect(asked, 0);
    open(both);
    expect(await waiting, isTrue);
    expect(asked, 1);

    // Never for a request that is over.
    open(closed);
    demo.lock();
    final over = demo.requestUnlock('https://shop.example');
    await demo.unlockFor(over);
    demo.lock();
    expect(await over, isFalse);
    open(both);
    await pumpEventQueue();
    expect(demo.locked, isTrue);
    expect(asked, 1);
  });

  group('with the lock of AuthPass', () {
    const origin = 'https://shop.example';
    late _Bloc bloc;
    late Demo demo;
    late OpenedKdbxFiles first;
    late OpenedKdbxFiles both;
    final closed = OpenedKdbxFiles({});
    late int asked;
    late int now;

    Future<void> open(OpenedKdbxFiles files) async {
      bloc.openedFiles = files;
      demo.filesChanged();
      await pumpEventQueue();
    }

    Future<void> start({String frequency = 'never'}) async {
      bloc = _Bloc();
      final files = OpenFiles(bloc);
      await bloc.publish(sample());
      first = bloc.openedFiles;
      await bloc.publish(sample(), uuid: 'other', path: 'other.kdbx');
      both = together(first, bloc.openedFiles);
      bloc.openedFiles = both;
      final scope = files.available.toSet();
      asked = now = 0;
      final channel = demoChannel;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'restore':
            return {
              'scope': scope.map((db) => db.name).join(','),
              'app': 'paired',
              'frequency': frequency,
              'files': files.identity(scope),
              'configured': 'true',
            };
          case 'authenticate':
            asked++;
            return true;
          case 'elapsed':
            return now;
          default:
            return true;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      demo = Demo(
        'run',
        'https://login.example.com:8443',
        files,
        configured: true,
        followsApp: true,
      );
      addTearDown(demo.dispose);
      bloc.openedFiles = closed;
      await demo.restore();
      await pumpEventQueue();
      expect(demo.locked, isTrue);
    }

    test('opening and closing vaults decides what the browser gets', () async {
      await start();
      await open(first);
      expect(demo.databases, hasLength(1));
      await open(both);
      expect(demo.databases, hasLength(2));
      await open(first);
      expect(demo.databases, hasLength(1));
      await open(closed);
      expect(demo.locked, isTrue);
      expect(asked, 0);
    });

    test('a waiting browser goes on once a vault is open', () async {
      await start();
      final request = demo.requestUnlock(origin);
      unawaited(demo.unlockFor(request));
      await pumpEventQueue();
      expect(demo.locked, isTrue);
      await open(first);
      expect(await request, isTrue);
      expect(demo.locked, isFalse);
      expect(asked, 0);
    });

    test(
      'a locked AuthPass gives nothing of a vault kept for an edit',
      () async {
        await start(frequency: 'recent');
        await open(both);
        final fill = demo.pending = Request(demo.origin, 'both', []);
        demo.appLocked = true;
        await pumpEventQueue();
        expect(demo.locked, isTrue);
        expect(demo.ready, isFalse);
        expect(fill.cancelled, isTrue);
        // Neither another change nor a request opens it.
        await open(both);
        final request = demo.requestUnlock(origin);
        await pumpEventQueue();
        expect(demo.locked, isTrue);
        expect(await demo.unlock(), isFalse);
        demo.appLocked = false;
        await pumpEventQueue();
        expect(await request, isTrue);
        expect(demo.databases, hasLength(2));
        // Whoever unlocked AuthPass was checked just now.
        expect(await demo.profile!.presence.fill(origin), isTrue);
        expect(asked, 0);
      },
    );

    test('the settings stay away from a locked AuthPass', () {
      final visible = PreviewVisibility(true);
      addTearDown(visible.dispose);
      visible.appLocked = true;
      expect(visible.value, isFalse);
      visible.toggle();
      visible.value = true;
      expect(visible.value, isFalse);
      visible.appLocked = false;
      expect(visible.value, isFalse);
      visible.toggle();
      expect(visible.value, isTrue);
    });

    test('only opening a vault counts as a check, not a change', () async {
      await start(frequency: 'recent');
      await open(first);
      now = const Duration(minutes: 14).inMilliseconds;
      await open(first);
      expect(await demo.profile!.presence.fill(origin), isTrue);
      expect(asked, 0);
      now = const Duration(minutes: 15).inMilliseconds;
      await open(first);
      expect(await demo.profile!.presence.fill(origin), isTrue);
      expect(asked, 1);
      // A lock forgets it, and the next opening counts again.
      await open(closed);
      await open(first);
      expect(await demo.profile!.presence.fill(origin), isTrue);
      expect(asked, 1);
    });

    test('an edit pauses a vault until it is saved', () async {
      await start();
      await open(first);
      final file = bloc.openedFilesKdbxOf(first).single;
      file.body.rootGroup.name.set('changed');
      await pumpEventQueue();
      expect(demo.locked, isTrue);
      await file.save();
      demo.contentsChanged();
      await pumpEventQueue();
      expect(demo.locked, isFalse);
      expect(asked, 0);
    });
  });

  testWidgets('Preferences exposes only an attached bridge', (tester) async {
    final app = Provider<KdbxBloc>.value(
      value: _Bloc(),
      child: const Scaffold(body: AutofillSettingsTile()),
    );
    await tester.pumpWidget(MaterialApp(home: app));
    expect(find.byType(ListTile), findsNothing);
    final panel = ValueNotifier<Widget?>(null);
    final visible = PreviewVisibility(false);
    addTearDown(visible.dispose);
    addTearDown(panel.dispose);
    await tester.pumpWidget(ChromeWorkspace(app, panel, visible));
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(find.byType(ListTile)).enabled, isFalse);
    panel.value = const Text('Browser settings');
    await tester.pumpAndSettle();
    expect(find.byType(TextButton), findsNothing);
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    expect(find.text('Browser settings'), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
    // The panel has its own way back.
    visible.value = false;
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
  });

  PreviewVisibility shown() {
    final visible = PreviewVisibility(true);
    addTearDown(visible.dispose);
    return visible;
  }

  group('A paired Chrome', () {
    Future<(Demo, _Bloc, List<String>)> restore(
      WidgetTester tester,
      Map<String, String> replies, {
      PreviewVisibility? visible,
      Stream<AppData>? preferences,
    }) async {
      final bloc = _Bloc();
      await tester.runAsync(() => bloc.publish(sample()));
      final files = OpenFiles(bloc);
      final grant = files.available.single;
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(demoChannel, (call) async {
        if (call.method == 'restore') {
          return {
            'scope': grant.name,
            'app': 'paired',
            'frequency': 'recent',
            'files': files.identity({grant}),
            'configured': 'true',
          };
        }
        if (call.method == 'verify') {
          return true;
        }
        calls.add(call.method);
        if (call.method == 'forget') {
          return true;
        }
        return replies[call.method] ?? fail('Unexpected ${call.method}');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(demoChannel, null));
      final demo = Demo(
        'run',
        'https://login.example.com',
        files,
        configured: true,
      );
      addTearDown(demo.dispose);
      await demo.restore();
      await tester.pumpWidget(
        ChromePanel(
          demo,
          visible ?? shown(),
          files: files,
          appDataChanged: preferences,
        ),
      );
      await tester.pumpAndSettle();
      return (demo, bloc, calls);
    }

    testWidgets('offers to register a missing helper after a confirmation', (
      tester,
    ) async {
      final (_, _, calls) = await restore(tester, {
        'hostStatus': 'missing',
        'registerHost': 'stale',
        'repairHost': 'installed',
      });
      final register = find.text('Register helper');
      await tester.tap(register);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(calls, ['hostStatus', 'registerHost']);
      await tester.tap(register);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(ui.FilledButton, 'Repair registration'),
      );
      await tester.pumpAndSettle();
      expect(calls, [
        'hostStatus',
        'registerHost',
        'registerHost',
        'repairHost',
      ]);
      expect(find.textContaining('Helper registered.'), findsOneWidget);
      expect(register, findsNothing);
    });

    testWidgets('tells what became of a new login until the next approval', (
      tester,
    ) async {
      final (demo, _, _) = await restore(tester, {'hostStatus': 'installed'});
      final saved = find.textContaining('The new login is saved');
      final failed = find.textContaining('couldn’t save the last change');
      expect(saved, findsNothing);
      expect(failed, findsNothing);
      demo.savedOnly = true;
      demo.lock();
      await tester.pumpAndSettle();
      expect(saved, findsOneWidget);
      expect(failed, findsNothing);
      demo.savedOnly = false;
      demo.saveFailed = true;
      demo.lock();
      await tester.pumpAndSettle();
      expect(saved, findsNothing);
      expect(failed, findsOneWidget);
    });

    testWidgets('leads to a closed database and continues once it is open', (
      tester,
    ) async {
      final visible = PreviewVisibility(false);
      addTearDown(visible.dispose);
      final (demo, bloc, _) = await restore(tester, {
        'hostStatus': 'installed',
      }, visible: visible);
      expect(find.text('Register helper'), findsNothing);
      expect(find.text('Unlock'), findsOneWidget);
      final files = bloc.openedFiles;
      bloc.openedFiles = OpenedKdbxFiles({});
      showRequests(demo, GlobalKey<NavigatorState>(), visible);
      final waiting = demo.requestUnlock('https://shop.example');
      await tester.pumpAndSettle();
      expect(visible.value, isTrue);
      expect(find.text('Unlock'), findsNothing);
      expect(find.textContaining('https://shop.example'), findsOneWidget);
      await tester.tap(find.text('Open vault'));
      expect(visible.value, isFalse);
      bloc.openedFiles = files;
      demo.filesChanged();
      await tester.pumpAndSettle();
      expect(visible.value, isTrue);
      expect(find.text('Unlock'), findsOneWidget);
      demo.lock();
      expect(await waiting, isFalse);
    });

    testWidgets('continues once unsaved changes are saved', (tester) async {
      final (demo, bloc, _) = await restore(tester, {
        'hostStatus': 'installed',
      });
      OpenFiles(bloc).watch(
        onFiles: demo.filesChanged,
        onContents: demo.contentsChanged,
      );
      final file = bloc.openedFiles.values.single.kdbxFile;
      file.body.rootGroup.name.set('Edited');
      await tester.pumpAndSettle();
      expect(find.text('Unlock'), findsNothing);
      final visible = PreviewVisibility(false);
      addTearDown(visible.dispose);
      showRequests(demo, GlobalKey<NavigatorState>(), visible);
      final waiting = demo.requestUnlock('https://shop.example');
      visible.value = false;
      await tester.runAsync(
        () => file.saveTo((bytes) async {
          // Like KdbxBloc, which announces the save while it still runs.
          bloc.openedFiles = together(bloc.openedFiles, OpenedKdbxFiles({}));
          await Future<void>.delayed(Duration.zero);
          expect(demo.ready, isFalse);
          return bytes;
        }),
      );
      await tester.pumpAndSettle();
      expect(demo.requestedUnlock, isTrue);
      expect(visible.value, isTrue);
      expect(find.text('Unlock'), findsOneWidget);
      // Editing again keeps the request, too.
      file.body.rootGroup.name.set('Edited again');
      await tester.pumpAndSettle();
      expect(demo.requestedUnlock, isTrue);
      expect(find.text('Unlock'), findsNothing);
      demo.lock();
      expect(await waiting, isFalse);
    });

    testWidgets('looks at the registration again when the settings open', (
      tester,
    ) async {
      final visible = PreviewVisibility(false);
      addTearDown(visible.dispose);
      final replies = {'hostStatus': 'installed'};
      final (_, _, calls) = await restore(tester, replies, visible: visible);
      replies['hostStatus'] = 'stale';
      visible.value = true;
      await tester.pumpAndSettle();
      expect(find.text('Register helper'), findsOneWidget);
      visible.value = false;
      await tester.pumpAndSettle();
      expect(calls, ['hostStatus', 'hostStatus']);
      // Registering would be refused.
      replies['hostStatus'] = 'blocked';
      visible.value = true;
      await tester.pumpAndSettle();
      expect(find.text('Register helper'), findsNothing);
      expect(find.textContaining('Remove registration'), findsOneWidget);
    });

    ui.ThemeData theme(WidgetTester tester) =>
        ui.Theme.of(tester.element(find.text('AutoFill')));

    testWidgets('follows the preferences of AuthPass', (tester) async {
      final preferences = StreamController<AppData>();
      addTearDown(preferences.close);
      await restore(tester, {
        'hostStatus': 'installed',
      }, preferences: preferences.stream);
      expect(theme(tester).brightness, Brightness.light);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpAndSettle();
      expect(theme(tester).brightness, Brightness.dark);
      preferences.add(
        AppData(
          (b) => b
            ..theme = AppDataTheme.light
            ..themeFontSizeFactor = 1.5
            ..themeVisualDensity = -2
            ..localeOverride = 'de',
        ),
      );
      await tester.pumpAndSettle();
      expect(theme(tester).brightness, Brightness.light);
      expect(theme(tester).visualDensity.vertical, -2);
      final page = tester.element(find.byType(ui.Scaffold));
      expect(MediaQuery.textScalerOf(page).scale(10), 15);
      expect(Localizations.localeOf(page), const Locale('de'));
    });

    testWidgets('closes with the arrow and can be disconnected while locked', (
      tester,
    ) async {
      final visible = shown();
      final (demo, _, calls) = await restore(tester, {
        'hostStatus': 'installed',
      }, visible: visible);
      await tester.tap(find.byTooltip('Back to AuthPass'));
      expect(visible.value, isFalse);
      // Also while locked.
      expect(demo.locked, isTrue);
      await tester.ensureVisible(find.text('Disconnect browser'));
      await tester.tap(find.text('Disconnect browser'));
      expect(calls, contains('forget'));
    });

    testWidgets('says that an extension installed by hand is outdated', (
      tester,
    ) async {
      final (demo, _, _) = await restore(tester, {'hostStatus': 'installed'});
      final update = find.text('Update the extension');
      Future<void> request(String version) async {
        final step = await demo.profile!.authorize(
          jsonEncode({
            'run': demo.run,
            'app': 'paired',
            'origin': demo.origin,
            'step': 'status',
            'nonce': version.padLeft(36, '0'),
            'manual': version,
          }),
          'valid',
        );
        expect(step, 'status');
        demo.contentsChanged();
        await tester.pumpAndSettle();
      }

      expect(update, findsNothing);
      await request('0.4.0');
      expect(update, findsOneWidget);
      // Chrome access stays usable.
      expect(find.text('Disconnect browser'), findsOneWidget);
      await request(extensionVersion);
      expect(update, findsNothing);
    });

    testWidgets('fits a narrow window with large text', (tester) async {
      tester.view.physicalSize = const Size(360, 500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final preferences = StreamController<AppData>();
      addTearDown(preferences.close);
      final (demo, _, _) = await restore(tester, {
        'hostStatus': 'missing',
      }, preferences: preferences.stream);
      preferences.add(AppData((b) => b.themeFontSizeFactor = 2));
      unawaited(demo.requestUnlock('https://a-long-website-name.example.com'));
      // An overflow fails the test.
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Disconnect browser'));
      demo.lock();
      await tester.pumpAndSettle();
    });
  });

  group('Pair Chrome', () {
    // Register and repair can open a folder picker on Mac. Building the
    // panel, which happens at launch, may only ever read the status.
    Future<(Demo, List<String>)> open(
      WidgetTester tester,
      Map<String, String> replies, {
      int databases = 1,
      List<String>? targets,
    }) async {
      final bloc = _Bloc();
      for (var i = 0; i < databases; i++) {
        final before = bloc.openedFiles;
        await tester.runAsync(() => bloc.publish(sample(), uuid: '$i'));
        bloc.openedFiles = together(before, bloc.openedFiles);
      }
      final files = OpenFiles(bloc);
      final demo = Demo(
        'run',
        'https://login.example.com',
        files,
        configured: true,
      );
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(demoChannel, (call) async {
        calls.add(call.method);
        if (targets != null && call.arguments is String) {
          targets.add('${call.method}:${call.arguments}');
        }
        if (call.method == 'openGuide' || call.method == 'forget') {
          return call.method == 'forget' ? replies['forget'] != 'failed' : null;
        }
        if (call.method == 'commit') {
          return 'promise';
        }
        if (call.method == 'offer') {
          return {'app': 'session', 'code': '5EF0EDDB'};
        }
        return replies[call.method] ?? fail('Unexpected ${call.method}');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(demoChannel, null));
      // Also cancels the pairing timeout.
      addTearDown(demo.dispose);
      await tester.pumpWidget(
        ChromePanel(demo, shown(), files: files),
      );
      await tester.pumpAndSettle();
      expect(calls, ['hostStatus']);
      // Pairing takes care of that.
      expect(find.text('Register helper'), findsNothing);
      expect(find.byType(ui.AlertDialog), findsNothing);
      return (demo, calls);
    }

    Future<void> pair(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Pair browser'));
      await tester.tap(find.text('Pair browser'));
      await tester.pumpAndSettle();
    }

    testWidgets('switching browsers reads only, then pairs the selected one', (
      tester,
    ) async {
      final targets = <String>[];
      final (demo, _) = await open(tester, {
        'hostStatus': 'missing',
        'registerHost': 'installed',
      }, targets: targets);
      await tester.ensureVisible(find.text('Chrome'));
      await tester.tap(find.text('Chrome'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Microsoft Edge').last);
      await tester.pumpAndSettle();
      expect(targets, ['hostStatus:chrome', 'hostStatus:edge']);
      await pair(tester);
      expect(targets.skip(2), [
        'hostStatus:edge',
        'registerHost:edge',
        'openGuide:edge',
        'hostStatus:edge',
      ]);
      expect(demo.profile!.browser.name, 'edge');
    });

    testWidgets('Firefox uses its own registration and setup instructions', (
      tester,
    ) async {
      final targets = <String>[];
      final (demo, _) = await open(tester, {
        'hostStatus': 'missing',
        'registerHost': 'installed',
      }, targets: targets);
      await tester.ensureVisible(find.text('Chrome'));
      await tester.tap(find.text('Chrome'));
      await tester.pumpAndSettle();
      const release = bool.fromEnvironment('AUTHPASS_FIREFOX_RELEASE');
      const preview = bool.fromEnvironment('AUTHPASS_FIREFOX_PREVIEW');
      if (!release && !preview) {
        expect(find.text('Firefox'), findsNothing);
        return;
      }
      await tester.tap(find.text('Firefox').last);
      await tester.pumpAndSettle();
      if (release) {
        expect(find.textContaining('about:debugging'), findsNothing);
        expect(find.textContaining('Firefox Add-ons'), findsOneWidget);
        await tester.ensureVisible(find.text('Get the extension'));
        await tester.tap(find.text('Get the extension'));
        await tester.pumpAndSettle();
      } else {
        expect(find.textContaining('about:debugging'), findsOneWidget);
      }
      expect(find.textContaining('Chrome Web Store'), findsNothing);
      await pair(tester);
      expect(targets, [
        'hostStatus:chrome',
        'hostStatus:firefox',
        if (release) ...['openGuide:firefox'],
        'hostStatus:firefox',
        'registerHost:firefox',
        'hostStatus:firefox',
      ]);
      expect(demo.profile!.browser.name, 'firefox');
      expect(find.textContaining('Firefox toolbar'), findsOneWidget);
    });

    if (DesktopBrowser.firefox.available) {
      testWidgets('Firefox asks before repairing only its registration', (
        tester,
      ) async {
        final targets = <String>[];
        final (demo, _) = await open(tester, {
          'hostStatus': 'stale',
          'registerHost': 'folder',
          'chooseHost': 'stale',
          'repairHost': 'installed',
        }, targets: targets);
        await tester.ensureVisible(find.text('Chrome'));
        await tester.tap(find.text('Chrome'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Firefox').last);
        await tester.pumpAndSettle();
        await pair(tester);
        expect(
          find.textContaining('Mozilla/NativeMessagingHosts'),
          findsOneWidget,
        );
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('all your Firefox profiles'),
          findsOneWidget,
        );
        expect(find.textContaining('Chrome, Edge and Brave'), findsNothing);
        expect(targets, isNot(contains('repairHost:firefox')));
        await tester.tap(
          find.widgetWithText(ui.FilledButton, 'Repair registration'),
        );
        await tester.pumpAndSettle();
        expect(targets, [
          'hostStatus:chrome',
          'hostStatus:firefox',
          'hostStatus:firefox',
          'registerHost:firefox',
          'chooseHost:firefox',
          'repairHost:firefox',
          'hostStatus:firefox',
        ]);
        expect(demo.profile!.browser, DesktopBrowser.firefox);
      });
    }

    testWidgets('starts at once with a registered helper', (tester) async {
      final (demo, calls) = await open(tester, {'hostStatus': 'installed'});
      await pair(tester);
      expect(calls.take(3), ['hostStatus', 'hostStatus', 'openGuide']);
      expect(demo.profile, isNotNull);
      expect(find.byType(ComparePicture), findsOneWidget);
      expect(find.textContaining('choose Options'), findsOneWidget);
    });

    testWidgets('registers a missing helper first', (tester) async {
      final (demo, calls) = await open(tester, {
        'hostStatus': 'missing',
        'registerHost': 'installed',
      });
      expect(find.text('Remove registration'), findsNothing);
      await pair(tester);
      expect(calls.take(4), [
        'hostStatus',
        'hostStatus',
        'registerHost',
        'openGuide',
      ]);
      expect(demo.profile, isNotNull);
    });

    testWidgets('can remove the helper when the pairing is stuck', (
      tester,
    ) async {
      final (demo, _) = await open(tester, {
        'hostStatus': 'installed',
        'forget': 'failed',
        'removeHost': 'removed',
      });
      await pair(tester);
      await tester.pump(const Duration(seconds: 91));
      await tester.pumpAndSettle();
      expect(demo.storageError, isTrue);
      // There is no Pair Chrome to choose.
      expect(find.textContaining('Pairing took too long.'), findsNothing);
      await tester.tap(find.text('Remove registration'));
      await tester.pumpAndSettle();
      expect(find.text('Helper registration removed.'), findsOneWidget);
    });

    testWidgets('explains the folder window with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final (_, calls) = await open(tester, {
        'hostStatus': 'missing',
        'registerHost': 'folder',
      });
      await tester.ensureVisible(find.text('Pair browser'));
      await pair(tester);
      // An overflow fails the test.
      expect(find.byType(FolderPicture), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(calls, isNot(contains('chooseHost')));
    });

    testWidgets('explains the folder window before it opens', (tester) async {
      final (demo, calls) = await open(tester, {
        'hostStatus': 'missing',
        'registerHost': 'folder',
        'chooseHost': 'installed',
      });
      await pair(tester);
      expect(find.byType(FolderPicture), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(calls, isNot(contains('chooseHost')));
      expect(demo.profile, isNull);
      await pair(tester);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      // The screen reads the status again when it changes.
      expect(calls, containsAllInOrder(['chooseHost', 'openGuide']));
      expect(demo.profile, isNotNull);
    });

    testWidgets('asks before taking over another copy', (tester) async {
      final (demo, calls) = await open(tester, {
        'hostStatus': 'stale',
        'registerHost': 'stale',
        'repairHost': 'installed',
      });
      await pair(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(calls, isNot(contains('repairHost')));
      expect(demo.profile, isNull);
      await pair(tester);
      await tester.tap(
        find.widgetWithText(ui.FilledButton, 'Repair registration'),
      );
      await tester.pumpAndSettle();
      expect(calls, containsAllInOrder(['repairHost', 'openGuide']));
      expect(demo.profile, isNotNull);
    });

    testWidgets('asks to update an extension that is too old to pair', (
      tester,
    ) async {
      final (demo, _) = await open(tester, {'hostStatus': 'installed'});
      await pair(tester);
      await demo.profile!.offer({
        'run': 'run',
        'signing': 'profile',
        'box': 'recipient',
      });
      demo.releaseSession();
      await tester.pumpAndSettle();
      expect(find.textContaining('can’t pair with AuthPass'), findsOneWidget);
      expect(find.text('Update the extension'), findsOneWidget);
      expect(demo.profile!.comparing, isFalse);
    });

    Future<void> compare(WidgetTester tester, Demo demo) async {
      await pair(tester);
      await demo.profile!.commit();
      await demo.profile!.offer({
        'run': 'run',
        'commitment': 'promise',
        'signing': 'profile',
        'box': 'recipient',
      });
      unawaited(demo.confirm(demo.profile!));
      await tester.pumpAndSettle();
      expect(find.text('5EF0 EDDB'), findsOneWidget);
    }

    VoidCallback? confirm(WidgetTester tester) => tester
        .widget<ui.FilledButton>(
          find.widgetWithText(ui.FilledButton, 'Codes match · Pair'),
        )
        .onPressed;

    testWidgets('selects the only database', (tester) async {
      final (demo, _) = await open(tester, {'hostStatus': 'installed'});
      expect(find.text('Remove registration'), findsOneWidget);
      await compare(tester, demo);
      expect(confirm(tester), isNotNull);
      await tester.tap(find.text('Same name · sample.kdbx'));
      await tester.pumpAndSettle();
      expect(confirm(tester), isNull);
      expect(find.text('Choose at least one vault.'), findsOneWidget);
    });

    testWidgets('leaves the choice between databases open', (tester) async {
      final (demo, _) = await open(tester, {
        'hostStatus': 'installed',
      }, databases: 2);
      await compare(tester, demo);
      expect(confirm(tester), isNull);
      expect(find.text('Choose at least one vault.'), findsOneWidget);
    });

    testWidgets('says that nobody answered in time', (tester) async {
      final (demo, _) = await open(tester, {'hostStatus': 'installed'});
      await pair(tester);
      await tester.pump(const Duration(seconds: 91));
      await tester.pumpAndSettle();
      expect(demo.profile, isNull);
      expect(find.textContaining('Pairing took too long.'), findsOneWidget);
      await pair(tester);
      expect(find.textContaining('Pairing took too long.'), findsNothing);
    });

    if (DesktopBrowser.firefox.available &&
        const bool.fromEnvironment('AUTHPASS_MSIX')) {
      testWidgets('Firefox explains recovery after Store reinstall', (
        tester,
      ) async {
        final (demo, calls) = await open(tester, {
          'hostStatus': 'blocked',
          'registerHost': 'failed',
        });
        await tester.ensureVisible(find.text('Chrome'));
        await tester.tap(find.text('Chrome'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Firefox').last);
        await tester.pumpAndSettle();
        await pair(tester);
        expect(find.textContaining('Microsoft Store update'), findsOneWidget);
        expect(calls, isNot(contains('repairHost')));
        expect(demo.profile, isNull);
      });
    }

    testWidgets('stops when registration fails', (tester) async {
      final (demo, _) = await open(tester, {
        'hostStatus': 'blocked',
        'registerHost': 'failed',
      });
      await pair(tester);
      expect(find.textContaining('Could not register'), findsOneWidget);
      expect(demo.profile, isNull);
    });
  });

  testWidgets('F6 leads to the back arrow, but not behind a dialog', (
    tester,
  ) async {
    final visible = shown();
    final files = OpenFiles(_Bloc());
    final demo = Demo(
      'run',
      'https://login.example.com',
      files,
      configured: true,
    );
    addTearDown(demo.dispose);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(demoChannel, (_) async => 'installed');
    addTearDown(() => messenger.setMockMethodCallHandler(demoChannel, null));
    final panel = ValueNotifier<Widget?>(
      ChromePanel(demo, visible, files: files),
    );
    addTearDown(panel.dispose);
    await tester.pumpWidget(
      ChromeWorkspace(const MaterialApp(home: Text('Vault')), panel, visible),
    );
    await tester.pumpAndSettle();
    unawaited(
      ui.showDialog<void>(
        context: visible.backFocus.context!,
        builder: (_) => const ui.AlertDialog(title: Text('Question')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f6);
    await tester.pumpAndSettle();
    expect(visible.backFocus.hasFocus, isFalse);
    ui.Navigator.of(visible.backFocus.context!).pop();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f6);
    await tester.pumpAndSettle();
    expect(visible.backFocus.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Vault'), findsOneWidget);
  });

  testWidgets('Keyboard switching works in both directions', (
    tester,
  ) async {
    final visible = PreviewVisibility(false);
    final panel = ValueNotifier<Widget?>(const MaterialApp(home: Text('Pair')));
    addTearDown(visible.dispose);
    addTearDown(panel.dispose);
    await tester.pumpWidget(
      ChromeWorkspace(
        const MaterialApp(home: Text('Vault')),
        panel,
        visible,
        showPreviewSwitch: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Vault'), findsOneWidget);
    final modifier = Platform.isMacOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.pumpAndSettle();
    expect(find.text('Pair'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
    expect(find.text('Vault'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.f6);
    await tester.pumpAndSettle();
    expect(visible.switchFocus.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Pair'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.text('Vault'), findsOneWidget);
  });

  test('live access rejects saved password-only demo grants', () async {
    final bloc = _Bloc();
    await bloc.publish(sample());
    final files = OpenFiles(bloc);
    final grant = files.available.single;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(demoChannel, (call) async {
      expect(call.method, 'restore');
      return {
        'scope': grant.name,
        'files': files.identity({grant}),
        'app': 'paired',
        'frequency': 'never',
        'configured': 'false',
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(demoChannel, null));
    final demo = Demo(
      'run',
      'https://login.example.com:8443',
      files,
      configured: false,
    );
    addTearDown(demo.dispose);
    await demo.restore();
    expect(demo.storageError, isTrue);
    expect(demo.profile, isNull);
    expect(demo.locked, isTrue);
  });

  test('live access cannot pair without device authentication', () {
    final demo = Demo(
      'run',
      'https://login.example.com:8443',
      OpenFiles(_Bloc()),
      configured: false,
    );
    addTearDown(demo.dispose);
    demo.start();
    expect(demo.profile, isNull);
  });
}
