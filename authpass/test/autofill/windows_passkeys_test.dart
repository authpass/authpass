import 'dart:async';

import 'package:authpass/autofill/windows_passkeys.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/widgets/windows_passkey_layer.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mockito/mockito.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';
import 'package:simple_json_persistence/simple_json_persistence.dart';

import '../util/test_util.dart';
import '../util/test_util.mocks.dart';
import 'recording_analytics.dart';

const _channel = MethodChannel('design.codeux.authpass/windows_passkeys');
const _site = 'example.com';

typedef _Args = Map<Object?, Object?>;

class _AppDataBloc extends Fake implements AppDataBloc {
  @override
  final store = _Store();
}

class _Store extends Fake implements SimpleJsonPersistenceWithDefault<AppData> {
  @override
  AppData get cachedValue => AppData();
}

/// Stands for passkey_channel.cpp.
class _Windows {
  _Windows(this.messenger) {
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      final args = call.arguments;
      switch (call.method) {
        case 'start':
          return available;
        case 'state':
          return state;
        case 'turnOn':
          state = 'waiting';
          return true;
        case 'turnOff':
          state = 'off';
          return true;
        case 'publish':
          published = ((args as _Args)['passkeys'] as List<Object?>)
              .cast<_Args>();
          return true;
        case 'verify':
          question = args as _Args;
          final answer = hello;
          if (answer != null) {
            unawaited(
              Future.microtask(
                () => send('checked', {'id': args['id'], 'outcome': answer}),
              ),
            );
          }
          return true;
        case 'finish':
          finished = args as _Args;
          return waits;
        case 'refuse':
          refused = (args as _Args)['reason'] as String;
          return true;
      }
      return null;
    });
  }

  final TestDefaultBinaryMessenger messenger;
  final calls = <String>[];
  bool available = true;
  String state = 'on';
  String? hello = 'verified';

  /// Whether the website still waits for an answer.
  bool waits = true;
  List<_Args>? published;
  _Args? question;
  _Args? finished;
  String? refused;

  Future<void> send(String method, Object? args) async {
    await messenger.handlePlatformMessage(
      _channel.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
      (_) {},
    );
  }
}

void main() {
  late KdbxFile file;
  late MockKdbxBloc bloc;
  late BehaviorSubject<OpenedKdbxFiles> files;
  late _Windows windows;
  late WindowsPasskeys passkeys;
  late RecordingAnalytics analytics;
  late OpenedKdbxFiles opened;

  Passkey add(String username, {String site = _site, int handle = 1}) {
    final passkey = Passkey.generate(
      relyingParty: site,
      username: username,
      userHandle: Uint8List.fromList([handle]),
      algorithms: const [-7],
    );
    final root = file.body.rootGroup;
    final entry = KdbxEntry.create(file, root);
    KdbxPasskey.write(entry, passkey);
    root.addEntry(entry);
    return passkey;
  }

  /// Opens [kdbxFile], beside the vault of the test.
  (FileSource, KdbxOpenedFile) another(
    KdbxFile kdbxFile, {
    bool autofill = true,
  }) {
    final uuid = AppDataBloc.createUuid();
    final source = FileSourceUrl(
      Uri.parse('https://other.example/'),
      uuid: uuid,
    );
    final vault = KdbxOpenedFile(
      fileSource: source,
      openedFile: OpenedFile(
        (b) => b
          ..lastOpenedAt = DateTime.utc(2025)
          ..uuid = uuid
          ..sourceType = OpenedFilesSourceType.Url
          ..sourcePath = 'other'
          ..autofillEnabled = autofill
          ..name = 'Work',
      ),
      kdbxFile: kdbxFile,
      kdbxFileContent: FileContent(Uint8List(0)),
    );
    when(bloc.fileForKdbxFile(kdbxFile)).thenReturn(vault);
    return (source, vault);
  }

  setUp(() {
    file = TestUtil().createFile();
    bloc = MockKdbxBloc();
    analytics = RecordingAnalytics();
    when(bloc.analytics).thenReturn(analytics);
    final uuid = AppDataBloc.createUuid();
    final source = FileSourceUrl(
      Uri.parse('https://vault.example/'),
      uuid: uuid,
    );
    final vault = KdbxOpenedFile(
      fileSource: source,
      openedFile: OpenedFile(
        (b) => b
          ..lastOpenedAt = DateTime.utc(2025)
          ..uuid = uuid
          ..sourceType = OpenedFilesSourceType.Url
          ..sourcePath = 'fixture'
          ..name = 'Personal',
      ),
      kdbxFile: file,
      kdbxFileContent: FileContent(Uint8List(0)),
    );
    opened = OpenedKdbxFiles({source: vault});
    files = BehaviorSubject.seeded(opened);
    when(bloc.openedFiles).thenAnswer((_) => files.value);
    when(bloc.openedFilesChanged).thenAnswer((_) => files.stream);
    when(bloc.fileForKdbxFile(any)).thenReturn(vault);
    when(bloc.canAddSavedEntry(any)).thenReturn(true);
    when(bloc.refreshForSavedEntry(any)).thenAnswer((_) async => true);
    when(bloc.addSavedEntry(any, any)).thenAnswer((call) async {
      final root = file.body.rootGroup;
      final entry = KdbxEntry.create(file, root);
      (call.positionalArguments[1] as void Function(KdbxEntry))(entry);
      root.addEntry(entry);
      return true;
    });
    when(bloc.appDataBloc).thenReturn(_AppDataBloc());
  });

  tearDown(() => files.close());

  Future<void> start(WidgetTester tester) async {
    windows = _Windows(tester.binding.defaultBinaryMessenger);
    passkeys = WindowsPasskeys(bloc);
    addTearDown(passkeys.dispose);
    await passkeys.start();
    await tester.pumpWidget(
      Provider<KdbxBloc>.value(
        value: bloc,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (_, child) =>
              WindowsPasskeyLayer(passkeys: passkeys, child: child!),
          home: const Scaffold(body: Text('The app')),
        ),
      ),
    );
  }

  Future<void> ask(
    WidgetTester tester, {
    int id = 1,
    bool isNew = false,
    List<Uint8List> credentials = const [],
    List<int> algorithms = const [-7],
  }) async {
    await windows.send('request', {
      'id': id,
      'new': isNew,
      'site': _site,
      'username': isNew ? 'an\u202ena' : '',
      'userHandle': Uint8List.fromList(isNew ? [1, 2, 3] : []),
      'clientDataHash': Uint8List(32),
      'algorithms': <Object?>[...algorithms],
      'credentials': <Object?>[...credentials],
    });
    await settle(tester);
  }

  testWidgets('signs in with the only passkey after Windows Hello', (
    tester,
  ) async {
    final passkey = add('anna');
    add('bob', site: 'example.org');
    await start(tester);
    await ask(tester);
    expect(windows.calls, contains('show'));
    expect(windows.question?['username'], 'anna');
    expect(windows.question?['hint'], 'Sign in to example.com');
    final answer = windows.finished!;
    expect(analytics.settings[UsageSetting.passkeyProvider], isTrue);
    expect(analytics.answers, [
      (IntegrationAction.passkeySign, IntegrationResult.submitted),
    ]);
    expect(answer['credentialId'], passkey.credentialId);
    expect(answer['userHandle'], passkey.userHandle);
    final data = answer['authenticatorData'] as Uint8List;
    // Present, verified, eligible for a backup and backed up.
    expect(data[32], 0x1d);
    expect(answer['signature'], isNotEmpty);
    expect(passkeys.request, isNull);
    expect(windows.refused, isNull);
  });

  testWidgets('lets the person choose between passkeys', (tester) async {
    add('anna');
    final other = add('bob', handle: 2);
    await start(tester);
    await ask(tester);
    expect(find.text('example.com'), findsOneWidget);
    expect(windows.question, isNull);
    // Too early for a click which was meant for this.
    await tester.tap(find.text('bob'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(windows.question, isNull);
    await tester.tap(find.text('bob'));
    await settle(tester);
    expect(windows.finished?['credentialId'], other.credentialId);
  });

  testWidgets('only offers what the site accepts', (tester) async {
    add('anna');
    final other = add('bob', handle: 2);
    await start(tester);
    await ask(tester, credentials: [other.credentialId]);
    expect(windows.finished?['credentialId'], other.credentialId);
  });

  testWidgets('signs nothing without Windows Hello', (tester) async {
    add('anna');
    await start(tester);
    windows.hello = 'cancelled';
    await ask(tester);
    expect(windows.finished, isNull);
    expect(windows.refused, 'cancelled');

    windows.hello = 'failed';
    await ask(tester, id: 2);
    expect(windows.finished, isNull);
    expect(find.textContaining('Windows Hello couldn’t'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(windows.finished, isNull);
    expect(windows.refused, 'cancelled');
    expect(passkeys.request, isNull);
  });

  testWidgets('says so if there is no passkey', (tester) async {
    await start(tester);
    await ask(tester);
    expect(find.textContaining('No passkey for example.com'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(windows.refused, 'notFound');
  });

  testWidgets('waits for a vault without covering the app', (tester) async {
    final passkey = add('anna');
    files.add(OpenedKdbxFiles({}));
    await start(tester);
    await ask(tester);
    expect(find.textContaining('Open your vault'), findsOneWidget);
    expect(find.text('The app').hitTestable(), findsOneWidget);
    files.add(opened);
    await settle(tester);
    expect(windows.finished?['credentialId'], passkey.credentialId);
  });

  testWidgets('leads to a vault which is still locked', (tester) async {
    await start(tester);
    await ask(tester);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Open another vault'));
    await settle(tester);
    expect(find.text('The app').hitTestable(), findsOneWidget);
    // Only saved, not opened.
    files.add(opened);
    await settle(tester);
    expect(find.textContaining('Open your vault'), findsOneWidget);
    final passkey = add('anna');
    files.add(
      OpenedKdbxFiles({
        ...Map.fromEntries(opened.entries),
        FileSourceUrl(
          Uri.parse('https://other.example/'),
          uuid: AppDataBloc.createUuid(),
        ): opened.values.single,
      }),
    );
    await settle(tester);
    expect(windows.finished?['credentialId'], passkey.credentialId);
  });

  testWidgets('can be cancelled while Windows Hello asks', (tester) async {
    add('anna');
    await start(tester);
    windows.hello = null;
    await ask(tester);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(windows.finished, isNull);
    expect(windows.refused, 'cancelled');
  });

  testWidgets('stops when Windows gives up', (tester) async {
    files.add(OpenedKdbxFiles({}));
    await start(tester);
    await ask(tester, id: 7);
    // An older request can't end this one.
    await windows.send('cancelled', 6);
    await settle(tester);
    expect(passkeys.request, isNotNull);
    await windows.send('cancelled', 7);
    await settle(tester);
    expect(passkeys.request, isNull);
    expect(windows.finished, isNull);
  });

  testWidgets('saves a new passkey in the chosen vault', (tester) async {
    await start(tester);
    await ask(tester, isNew: true);
    expect(find.text('anna'), findsOneWidget);
    // One vault is still a choice, as on phones.
    expect(windows.question, isNull);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Personal'));
    await settle(tester);
    expect(windows.question?['hint'], 'Create a passkey for example.com');
    final entry = file.body.rootGroup.getAllEntries().single;
    final passkey = KdbxPasskey.read(entry)!;
    expect(passkey.userHandle, [1, 2, 3]);
    expect(entry.getString(KdbxPasskey.origin)?.getText(), 'windows');
    expect(
      windows.finished?['authenticatorData'],
      (await passkey.register(userVerified: true)).authenticatorData,
    );

    // The site knows this one.
    await ask(tester, id: 2, isNew: true, credentials: [passkey.credentialId]);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Personal'));
    await settle(tester);
    expect(windows.refused, isNull);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Close'));
    await settle(tester);
    expect(windows.refused, 'registered');
    expect(file.body.rootGroup.getAllEntries(), hasLength(1));
  });

  testWidgets('saves nothing without Windows Hello', (tester) async {
    await start(tester);
    windows.hello = null;
    await ask(tester, isNew: true);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Personal'));
    await tester.pump();
    await tester.pump();
    await windows.send('cancelled', 1);
    await settle(tester);
    verifyNever(bloc.addSavedEntry(any, any));
    expect(passkeys.request, isNull);
  });

  testWidgets('tells if the website missed its new passkey', (tester) async {
    await start(tester);
    windows.waits = false;
    await ask(tester, isNew: true);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Personal'));
    await settle(tester);
    expect(find.textContaining('is saved, but the website'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Close'));
    await settle(tester);
    expect(passkeys.request, isNull);
    expect(windows.refused, isNull);
    expect(analytics.answers, [
      (IntegrationAction.passkeyCreate, IntegrationResult.savedOnly),
    ]);
  });

  testWidgets('refuses broken requests and other algorithms', (tester) async {
    await start(tester);
    await windows.send('request', {'id': 3, 'site': _site});
    await settle(tester);
    expect(windows.refused, 'failed');
    windows.refused = null;
    for (final site in ['Example.com', 'moc.\u202eelpmaxe', '', 'a b']) {
      await windows.send('request', {
        'id': 4,
        'new': false,
        'site': site,
        'clientDataHash': Uint8List(32),
        'credentials': <Object?>[],
      });
      await settle(tester);
      expect(windows.refused, 'failed');
      windows.refused = null;
    }
    await ask(tester, isNew: true, algorithms: [-257]);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Personal'));
    await settle(tester);
    expect(windows.refused, 'notSupported');
    verifyNever(bloc.addSavedEntry(any, any));
  });

  testWidgets('gives Windows a list only while it is turned on', (
    tester,
  ) async {
    final passkey = add('anna');
    await start(tester);
    expect(windows.published, [
      {
        'site': _site,
        'username': 'anna',
        'credentialId': passkey.credentialId,
        'userHandle': passkey.userHandle,
      },
    ]);
    // Somebody turned it off in the settings of Windows.
    windows.state = 'waiting';
    await passkeys.refresh();
    expect(windows.published, isEmpty);
    windows
      ..state = 'on'
      ..published = null;
    // Locked, so the list has to stay.
    files.add(OpenedKdbxFiles({}));
    await passkeys.refresh();
    expect(windows.published, isNull);
    windows.published = null;
    // Opening a vault with other passkeys is enough.
    add('bob', handle: 2);
    files.add(opened);
    await settle(tester);
    expect(windows.published, hasLength(2));
    files.add(OpenedKdbxFiles({}));
    await passkeys.publish(everythingClosed: true);
    expect(windows.published, isEmpty);
    await passkeys.turnOff();
    expect(passkeys.state, WindowsPasskeyState.off);
  });

  testWidgets('keeps the vaults which are still locked in the list', (
    tester,
  ) async {
    add('anna');
    final personal = file;
    file = TestUtil().createFile();
    add('bob', handle: 2);
    final (source, work) = another(file);
    file = personal;
    final both = OpenedKdbxFiles({
      for (final vault in opened.values) ...{vault.fileSource: vault},
      source: work,
    });
    files.add(both);
    await start(tester);
    await settle(tester);
    Iterable<Object?> names() => windows.published!.map((it) => it['username']);
    expect(names(), unorderedEquals(['anna', 'bob']));

    files.add(OpenedKdbxFiles({}));
    await settle(tester);
    add('carla', handle: 3);
    files.add(opened);
    await settle(tester);
    expect(names(), unorderedEquals(['anna', 'bob', 'carla']));

    // Saved.
    await passkeys.publish();
    expect(names(), unorderedEquals(['anna', 'bob', 'carla']));

    // Closed, with nothing open afterwards.
    files.add(OpenedKdbxFiles({}));
    await passkeys.publish(closed: opened.values.single.openedFile.uuid);
    expect(names(), ['bob']);

    await passkeys.publish(everythingClosed: true);
    expect(windows.published, isEmpty);
  });

  testWidgets('a hidden vault leaves the list, the others stay', (
    tester,
  ) async {
    add('anna');
    final personal = file;
    file = TestUtil().createFile();
    add('bob', handle: 2);
    final (source, work) = another(file);
    file = personal;
    final both = OpenedKdbxFiles({
      for (final vault in opened.values) ...{vault.fileSource: vault},
      source: work,
    });
    files.add(both);
    await start(tester);
    await settle(tester);
    Iterable<Object?> names() => windows.published!.map((it) => it['username']);

    Future<void> lock() async {
      files.add(OpenedKdbxFiles({}));
      await settle(tester);
    }

    await lock();
    await passkeys.publish(hidden: work.openedFile.uuid);
    expect(names(), ['anna']);

    files.add(both);
    await settle(tester);
    expect(names(), unorderedEquals(['anna', 'bob']));
    // Still open, so it would stay in the list after a lock.
    await passkeys.publish(hidden: work.openedFile.uuid);
    expect(names(), ['anna']);
    await lock();
    expect(names(), ['anna']);
  });

  testWidgets('hiding a vault empties a list from before the start', (
    tester,
  ) async {
    files.add(OpenedKdbxFiles({}));
    await start(tester);
    windows.published = null;
    await passkeys.publish(hidden: 'unknown');
    expect(windows.published, isEmpty);
  });

  testWidgets('forgets the old place of a vault which was moved', (
    tester,
  ) async {
    add('anna');
    await start(tester);
    await settle(tester);
    final (source, moved) = another(file);
    files.add(OpenedKdbxFiles({source: moved}));
    await settle(tester);
    expect(windows.published!.map((it) => it['username']), ['anna']);
    // Deleted after moving.
    file.body.rootGroup.entries.single.removeString(KdbxPasskey.privateKey);
    files.add(OpenedKdbxFiles({source: moved}));
    await settle(tester);
    expect(windows.published, isEmpty);
  });

  testWidgets('never shows a protected username or title', (tester) async {
    add('hidden-a');
    add('hidden-b', handle: 2);
    final entries = file.body.rootGroup.entries;
    void protect(KdbxEntry entry, KdbxKey key, String text) =>
        entry.setString(key, ProtectedValue.fromString(text));
    protect(entries[0], KdbxPasskey.username, 'hidden-a');
    protect(entries[0], KdbxKeyCommon.USER_NAME, 'hidden-a');
    protect(entries[0], KdbxKeyCommon.TITLE, 'hidden-a');
    // The older name wins, also over a newer one which isn't protected.
    protect(entries[1], KdbxPasskey.legacyUsername, 'hidden-b');
    entries[1].setString(KdbxKeyCommon.TITLE, PlainValue('Work'));
    await start(tester);
    await settle(tester);
    expect(windows.published!.map((it) => it['username']), [_site, 'Work']);

    await ask(tester);
    expect(find.textContaining('hidden'), findsNothing);
    // It ignores clicks at first.
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Work'));
    await settle(tester);
    expect(windows.question!['username'], 'Work');
    expect(windows.finished!['username'], 'Work');
  });

  testWidgets('leaves out a vault without AutoFill', (tester) async {
    add('anna');
    final other = TestUtil().createFile();
    final personal = file;
    file = other;
    add('bob', handle: 2);
    file = personal;
    final (source, work) = another(other, autofill: false);
    files.add(
      OpenedKdbxFiles({
        for (final vault in opened.values) ...{vault.fileSource: vault},
        source: work,
      }),
    );
    await start(tester);
    await settle(tester);
    expect(windows.published!.map((it) => it['username']), ['anna']);
  });

  testWidgets('lists a passkey once, and none without a key', (tester) async {
    final passkey = add('anna');
    final root = file.body.rootGroup;
    final copy = KdbxEntry.create(file, root);
    KdbxPasskey.write(copy, passkey);
    root.addEntry(copy);
    add('bob', handle: 2);
    root.entries.last.removeString(KdbxPasskey.privateKey);
    await start(tester);
    expect(windows.published!.map((it) => it['username']), ['anna']);
  });

  testWidgets('does nothing where Windows has no providers', (tester) async {
    windows = _Windows(tester.binding.defaultBinaryMessenger)
      ..available = false;
    passkeys = WindowsPasskeys(bloc);
    addTearDown(passkeys.dispose);
    await passkeys.start();
    expect(passkeys.isAvailable, isFalse);
    expect(windows.calls, ['start']);
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 60));
  }
}
