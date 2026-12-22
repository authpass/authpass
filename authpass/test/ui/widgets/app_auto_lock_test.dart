import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/auto_lock.dart';
import 'package:authpass/bloc/deps.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/screens/locked_screen.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/app_auto_lock.dart';
import 'package:authpass/ui/widgets/lock_activity.dart';
import 'package:authpass/ui/widgets/mobile_file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
// Match the app's Material widgets.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart' show KdbxFile;
import 'package:mockito/mockito.dart' show verify, verifyNever, when;
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';

import '../../util/test_util.dart';
import '../../util/test_util.mocks.dart';

// The JavaScript test runner lacks ByteData.setUint64 for creating KDBX4.
// The widget only needs a distinct identity. The bloc verifies credentials.
class _BrowserVault extends Fake implements KdbxFile {}

class _SavingRecovery extends Fake implements VaultRecovery {
  _SavingRecovery(this.finishSave);

  final VoidCallback finishSave;

  @override
  bool get discoveryFailed => false;

  @override
  Future<List<RecoveryCopy>> seal() async {
    finishSave();
    return [];
  }
}

class _Deps extends Fake implements Deps {
  _Deps(this.kdbxBloc);

  @override
  final KdbxBloc kdbxBloc;

  @override
  final Analytics analytics = MockAnalytics();
}

void main() {
  const channel = MethodChannel('app.authpass/auto_lock');
  late MockKdbxBloc bloc;
  late BehaviorSubject<OpenedKdbxFiles> files;
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  setUp(() {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    files = BehaviorSubject.seeded(OpenedKdbxFiles({}));
    bloc = MockKdbxBloc();
    when(bloc.openedFilesChanged).thenAnswer((_) => files);
    when(bloc.openedFiles).thenAnswer((_) => files.value);
    when(bloc.openedFilesKdbx).thenAnswer(
      (_) => files.value.values.map((vault) => vault.kdbxFile).toList(),
    );
    when(bloc.preserveOnLock).thenReturn(true);
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await files.close();
  });

  KdbxOpenedFile vault(String name) {
    final source = FileSourceUrl(
      Uri.parse('https://example.invalid/$name.kdbx'),
      uuid: name,
    );
    final file = kIsWeb ? _BrowserVault() : TestUtil().createFile();
    when(bloc.verifyForResume(file, name, null)).thenReturn(true);
    return KdbxOpenedFile(
      fileSource: source,
      openedFile: OpenedFile.fromFileSource(source, name),
      kdbxFile: file,
      kdbxFileContent: FileContent(Uint8List(0)),
    );
  }

  Future<void> host(
    WidgetTester tester, {
    IdleTimeout timeout = IdleTimeout.oneMinute,
    Widget home = const Scaffold(body: Text('Editor')),
    Duration Function()? now,
    bool nativeSignals = false,
    VaultRecovery? recovery,
  }) async {
    final start = tester.binding.clock.now();
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<KdbxBloc>.value(value: bloc),
          Provider<Deps>.value(value: _Deps(bloc)),
        ],
        child: MaterialApp(
          navigatorKey: key,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (_, child) => AppAutoLock(
            navigatorKey: key,
            now: now ?? () => tester.binding.clock.now().difference(start),
            nativeSignals: nativeSignals,
            recovery: recovery,
            timeout: timeout,
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> platformEvent(WidgetTester tester, String method) async {
    final reply = messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(method)),
      null,
    );
    await tester.pumpAndSettle();
    expect(channel.codec.decodeEnvelope((await reply)!), isTrue);
  }

  Future<void> submit(WidgetTester tester, String password) async {
    await tester.enterText(find.byType(EditableText), password);
    await tester.ensureVisible(find.byKey(const ValueKey('continue')));
    await tester.tap(find.byKey(const ValueKey('continue')));
    await tester.pumpAndSettle();
  }

  test('old or invalid preferences default to five minutes', () {
    expect(AppData().idleTimeout, IdleTimeout.fiveMinutes);
    expect(
      AppData((b) => b.idleLockMinutes = 0).idleTimeout,
      IdleTimeout.fiveMinutes,
    );
    for (final timeout in IdleTimeout.values) {
      final data = AppData((b) => b.idleLockMinutes = timeout.storedMinutes);
      final saved = serializers.serializeWith(AppData.serializer, data);
      final read = serializers.deserializeWith(AppData.serializer, saved)!;
      expect(read.idleTimeout, timeout);
    }
  });

  testWidgets('pointer and keyboard renew the timer after the first open', (
    tester,
  ) async {
    await host(tester);
    final opened = vault('First');
    files.add(OpenedKdbxFiles({opened.fileSource: opened}));
    await tester.pump();
    await tester.pump(const Duration(seconds: 45));
    await tester.tap(find.text('Editor'));
    await tester.pump(const Duration(seconds: 45));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.pump(const Duration(seconds: 59));
    expect(find.text('Editor'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Editor'), findsNothing);
    expect(find.byType(CredentialsScreen), findsOneWidget);
    verifyNever(bloc.closeAllFiles(clearQuickUnlock: false));
  });

  testWidgets('a click arriving before a delayed timer is discarded', (
    tester,
  ) async {
    final opened = vault('First');
    files.add(OpenedKdbxFiles({opened.fileSource: opened}));
    var elapsed = Duration.zero;
    var taps = 0;
    await host(
      tester,
      now: () => elapsed,
      home: Scaffold(
        body: TextButton(onPressed: () => taps++, child: const Text('Open')),
      ),
    );
    elapsed = const Duration(minutes: 5);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(taps, 0);
    expect(find.byType(CredentialsScreen), findsOneWidget);
  });

  testWidgets('Never still resets verification for all retained vaults', (
    tester,
  ) async {
    final a = vault('First');
    final b = vault('Second');
    files.add(OpenedKdbxFiles({a.fileSource: a, b.fileSource: b}));
    await host(tester, timeout: IdleTimeout.never, nativeSignals: true);
    final activity = tester.element(find.text('Editor')).read<LockActivity>();
    await tester.pump(const Duration(hours: 1));
    expect(activity.allowCommand(), isTrue);
    await platformEvent(tester, 'lock');
    expect(find.textContaining('switched users'), findsOneWidget);
    expect(activity.allowCommand(), isFalse);
    await submit(tester, 'First');
    expect(find.text('Second'), findsOneWidget);
    when(bloc.preserveOnLock).thenReturn(false);
    await platformEvent(tester, 'lock');
    expect(find.text('First'), findsOneWidget);
    await submit(tester, 'First');
    await submit(tester, 'Second');
    expect(find.text('Editor'), findsOneWidget);
    expect(activity.allowCommand(), isTrue);
    verifyNever(bloc.closeAllFiles(clearQuickUnlock: false));
  });

  testWidgets('native wake checks elapsed sleep before acknowledging', (
    tester,
  ) async {
    final opened = vault('First');
    files.add(OpenedKdbxFiles({opened.fileSource: opened}));
    var elapsed = Duration.zero;
    await host(tester, now: () => elapsed, nativeSignals: true);
    elapsed = const Duration(seconds: 45);
    await platformEvent(tester, 'check');
    expect(find.text('Editor'), findsOneWidget);
    elapsed = const Duration(minutes: 1);
    await platformEvent(tester, 'check');
    expect(find.text('Editor'), findsNothing);
    expect(find.byType(CredentialsScreen), findsOneWidget);
  });

  testWidgets('clean files close with Quick Unlock intact', (tester) async {
    final opened = vault('First');
    files.add(OpenedKdbxFiles({opened.fileSource: opened}));
    when(bloc.preserveOnLock).thenReturn(false);
    when(bloc.hasQuickUnlockOpen()).thenReturn(true);
    when(bloc.closeAllFiles(clearQuickUnlock: false)).thenAnswer((_) async {
      files.add(OpenedKdbxFiles({}));
    });
    await host(tester);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.byType(LockedScreen), findsOneWidget);
    expect(find.textContaining('1 minute of inactivity'), findsOneWidget);
    expect(find.textContaining('in Preferences.'), findsOneWidget);
    expect(find.text('Change timeout'), findsNothing);
    expect(find.text('Editor', skipOffstage: false), findsNothing);
    verify(bloc.closeAllFiles(clearQuickUnlock: false)).called(1);
  });

  testWidgets('a save finishing during lock leaves no private snackbar', (
    tester,
  ) async {
    final opened = vault('First');
    files.add(OpenedKdbxFiles({opened.fileSource: opened}));
    when(bloc.hasQuickUnlockOpen()).thenReturn(true);
    late ScaffoldMessengerState scaffold;
    await host(
      tester,
      recovery: _SavingRecovery(() {
        scaffold.showSnackBar(const SnackBar(content: Text('Private vault')));
        files.add(OpenedKdbxFiles({}));
      }),
    );
    scaffold = ScaffoldMessenger.of(tester.element(find.text('Editor')));
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.byType(LockedScreen), findsOneWidget);
    expect(find.text('Private vault'), findsNothing);
  });

  testWidgets('without Quick Unlock the explanation stays until user action', (
    tester,
  ) async {
    final opened = vault('First');
    files.add(OpenedKdbxFiles({opened.fileSource: opened}));
    when(bloc.preserveOnLock).thenReturn(false);
    when(bloc.hasQuickUnlockOpen()).thenReturn(false);
    when(bloc.closeAllFiles(clearQuickUnlock: false)).thenAnswer((_) async {
      files.add(OpenedKdbxFiles({}));
    });
    await host(tester);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 minute of inactivity'), findsOneWidget);
    expect(find.text('Change timeout'), findsNothing);
    files.add(OpenedKdbxFiles({opened.fileSource: opened}));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Change timeout'), findsOneWidget);
  });

  testWidgets('sleep under Never cancels access without losing a draft', (
    tester,
  ) async {
    final opened = vault('First');
    files.add(OpenedKdbxFiles({opened.fileSource: opened}));
    await host(tester, timeout: IdleTimeout.never, nativeSignals: true);
    final context = tester.element(find.text('Editor'));
    final picker = MobileFilePicker(context);
    final activity = context.read<LockActivity>();
    final session = activity.autofillSession;
    expect(session, isNotNull);
    expect(picker.isCurrent, isTrue);
    var cancelled = false;
    activity.addListener(() => cancelled = activity.autofillSession == null);
    await platformEvent(tester, 'sleep');
    expect(cancelled, isTrue);
    expect(activity.autofillSession, isNull);
    expect(picker.isCurrent, isFalse);
    await platformEvent(tester, 'check');
    expect(find.textContaining('went to sleep'), findsOneWidget);
    expect(find.textContaining('changes are still open'), findsOneWidget);
    expect(find.textContaining('inactivity'), findsNothing);
    await submit(tester, 'First');
    expect(activity.autofillSession, isNotNull);
    expect(activity.autofillSession, isNot(same(session)));
    expect(find.text('Change timeout'), findsNothing);
  });

  testWidgets('Flutter alone covers a hidden app and checks on return', (
    tester,
  ) async {
    final opened = vault('First');
    files.add(OpenedKdbxFiles({opened.fileSource: opened}));
    var elapsed = Duration.zero;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    await host(tester, now: () => elapsed, timeout: IdleTimeout.fiveMinutes);
    final state = tester.state<AppAutoLockState>(find.byType(AppAutoLock));
    final activity = tester.element(find.text('Editor')).read<LockActivity>();
    state.didChangeAppLifecycleState(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.text('Editor'), findsOneWidget);
    elapsed = const Duration(minutes: 4);
    expect(activity.autofillSession, isNotNull);
    state.didChangeAppLifecycleState(AppLifecycleState.hidden);
    await tester.pump();
    expect(find.text('Editor'), findsNothing);
    expect(activity.allowCommand(), isFalse);
    elapsed = const Duration(minutes: 5);
    state.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(state.handleBack(), isTrue);
    expect(find.text('AuthPass locked automatically'), findsOneWidget);
    expect(find.textContaining('5 minutes of inactivity'), findsOneWidget);
    expect(find.text('Change timeout'), findsNothing);
    await submit(tester, 'First');
    expect(state.handleBack(), isFalse);
    expect(find.text('Editor'), findsOneWidget);
    expect(find.text('Change timeout'), findsOneWidget);
    expect(calls, isEmpty);
  });

  testWidgets('manual lock is not described as an automatic lock', (
    tester,
  ) async {
    final opened = vault('First');
    files.add(OpenedKdbxFiles({opened.fileSource: opened}));
    await host(tester);
    tester.element(find.text('Editor')).read<LockActivity>().lock();
    await tester.pumpAndSettle();
    expect(find.textContaining('changes are still open'), findsOneWidget);
    expect(find.text('AuthPass locked automatically'), findsNothing);
    await submit(tester, 'First');
    expect(find.text('Change timeout'), findsNothing);
  });

  testWidgets('user text alone starts expiry on the first prompt', (
    tester,
  ) async {
    await host(tester, home: const CreateFile());
    final password = find.byType(EditableText).last;
    await tester.enterText(password, 'synthetic');
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(password).controller.text, isEmpty);
    verify(bloc.cancelPendingUnlocks()).called(1);
    verifyNever(bloc.closeAllFiles(clearQuickUnlock: false));
  });
}
