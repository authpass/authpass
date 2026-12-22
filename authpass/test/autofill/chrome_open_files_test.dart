import 'dart:io';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:autofill_shared/human_autofill_matcher.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../_tools/chrome_fill/main.dart'
    show ChromeWorkspace, PreviewVisibility;
import '../../_tools/chrome_fill/open_files.dart';
import '../../_tools/chrome_fill/pairing.dart';
import '../../_tools/chrome_fill/presence.dart';
import '../../_tools/chrome_fill/sample_files.dart';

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
