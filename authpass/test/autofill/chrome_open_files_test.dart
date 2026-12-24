import 'dart:io';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/browser/main.dart'
    show ChromeWorkspace, PreviewVisibility;
import 'package:authpass/browser/open_files.dart';
import 'package:authpass/browser/pairing.dart';
import 'package:authpass/browser/pictures.dart';
import 'package:authpass/browser/presence.dart';
import 'package:authpass/browser/sample_files.dart';
import 'package:authpass/browser/settings.dart';
import 'package:authpass/browser/setup.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:autofill_shared/human_autofill_matcher.dart';
// Match the enclosing PreferencesScreen's Material and theme.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart' as ui;

class _Bloc extends Fake implements KdbxBloc {
  @override
  OpenedKdbxFiles openedFiles = OpenedKdbxFiles({});

  Future<void> publish(
    KdbxFile file, {
    String uuid = 'source',
    bool enabled = true,
  }) async {
    final source = FileSourceLocal(
      FileSourceLocal.localFile('sample.kdbx'),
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
    await bloc.publish(original, uuid: 'other');
    expect(await files.open(grant), isNull);
    await bloc.publish(sample());
    expect(grant.label, startsWith('Same name · sample.kdbx · '));
    expect(files.available.single.label, isNot(grant.label));
    expect(await files.open(grant), isNull);
    await bloc.publish(original, enabled: false);
    expect(files.available, isEmpty);
    await bloc.publish(original);
    expect(files.resolve(grant.name), grant);
    original.body.rootGroup.name.set('changed');
    expect(files.current({grant: original}), isFalse);
    expect(files.available, isEmpty);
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
      bloc.openedFiles = opened;
      demo.filesChanged(onlyAdded: OpenFiles.onlyAdded(empty, opened));
      expect(demo.requestedUnlock, isTrue);
      expect(await demo.unlock(), isTrue);
      expect(await waiting, isTrue);
      demo.lock();
      final cancelled = demo.requestUnlock();
      bloc.openedFiles = empty;
      demo.filesChanged(onlyAdded: OpenFiles.onlyAdded(opened, empty));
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
    },
  );

  testWidgets('Preferences exposes only an attached bridge', (tester) async {
    const app = Scaffold(body: ChromeSettingsTile());
    await tester.pumpWidget(const MaterialApp(home: app));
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
    await tester.tap(find.text('Back to AuthPass'));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
  });

  testWidgets('A missing helper needs explicit confirmation before repair', (
    tester,
  ) async {
    final demo = Demo(
      'run',
      'https://login.example.com',
      OpenFiles(_Bloc()),
      configured: false,
    );
    addTearDown(demo.dispose);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(demoChannel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'hostStatus' => 'installed',
        'registerHost' => 'stale',
        'repairHost' => 'installed',
        _ => fail('Unexpected method'),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(demoChannel, null));
    await tester.pumpWidget(
      ui.MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: ui.Scaffold(body: Setup(demo)),
      ),
    );
    await tester.pumpAndSettle();
    final register = find.text('Register helper');
    await tester.tap(register);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, ['hostStatus', 'registerHost']);
    await tester.tap(register);
    await tester.pumpAndSettle();
    expect(calls, ['hostStatus', 'registerHost', 'registerHost']);
    await tester.tap(
      find.widgetWithText(ui.FilledButton, 'Repair registration'),
    );
    await tester.pumpAndSettle();
    expect(calls, ['hostStatus', 'registerHost', 'registerHost', 'repairHost']);
    expect(find.textContaining('Helper registered.'), findsOneWidget);
  });

  group('Pair Chrome', () {
    // Register and repair can open a folder picker on Mac. Building the
    // panel, which happens at launch, may only ever read the status.
    Future<(Demo, List<String>)> open(
      WidgetTester tester,
      Map<String, String> replies,
    ) async {
      final bloc = _Bloc();
      await tester.runAsync(() => bloc.publish(sample()));
      final demo = Demo(
        'run',
        'https://login.example.com',
        OpenFiles(bloc),
        configured: true,
      );
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(demoChannel, (call) async {
        calls.add(call.method);
        if (call.method == 'openGuide') {
          return null;
        }
        return replies[call.method] ?? fail('Unexpected ${call.method}');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(demoChannel, null));
      // Also cancels the pairing timeout.
      addTearDown(demo.dispose);
      await tester.pumpWidget(
        ui.MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: ui.Scaffold(body: Setup(demo)),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, ['hostStatus']);
      expect(find.byType(ui.AlertDialog), findsNothing);
      return (demo, calls);
    }

    Future<void> pair(WidgetTester tester) async {
      await tester.tap(find.text('Pair Chrome'));
      await tester.pumpAndSettle();
    }

    testWidgets('starts at once with a registered helper', (tester) async {
      final (demo, calls) = await open(tester, {'hostStatus': 'installed'});
      await pair(tester);
      expect(calls, ['hostStatus', 'hostStatus', 'openGuide']);
      expect(demo.profile, isNotNull);
      expect(find.byType(ComparePicture), findsOneWidget);
      expect(find.textContaining('choose Options'), findsOneWidget);
    });

    testWidgets('registers a missing helper first', (tester) async {
      final (demo, calls) = await open(tester, {
        'hostStatus': 'missing',
        'registerHost': 'installed',
      });
      expect(find.textContaining('will first register'), findsOneWidget);
      await pair(tester);
      expect(calls, ['hostStatus', 'hostStatus', 'registerHost', 'openGuide']);
      expect(demo.profile, isNotNull);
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
      expect(calls.sublist(calls.length - 2), ['chooseHost', 'openGuide']);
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
      expect(calls.sublist(calls.length - 2), ['repairHost', 'openGuide']);
      expect(demo.profile, isNotNull);
    });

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

  test(
    'withdrawal leaves AuthPass visible after returning to a vault',
    () async {
      final visible = PreviewVisibility(true);
      addTearDown(visible.dispose);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(demoChannel, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(demoChannel, null));
      visible.toggle();
      await visible.dismissIfShown();
      expect(calls, isEmpty);
      visible.toggle();
      await visible.dismissIfShown();
      expect(calls, ['dismiss']);
    },
  );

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
